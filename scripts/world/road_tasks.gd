extends RefCounted
## Local commissions have independent objectives, leaving the authored waybill intact.
## Positions along edges are kept as arc metres so the map can draw partial roads.

const Stable := preload("res://scripts/world/stable_hash.gd")
const RestStops := preload("res://scripts/world/rest_stops.gd")
const CONTACTS := ["noticeboard","traveler","npc","visit_stop","encounter"]
const NAMES := {
	"parcel":"Доставить посылку", "ride":"Подвезти попутчика", "find":"Отыскать полевой журнал",
	"parts":"Привезти запчасть", "photo":"Снять место для атласа", "tow":"Буксировать машину",
}
const FINISH := {
	"parcel":"Передать посылку", "ride":"Высадить попутчика", "find":"Забрать полевой журнал",
	"parts":"Передать запчасть", "photo":"Снять для дорожного атласа", "tow":"Отцепить машину на стоянке",
}

static func _tr(key: String) -> String:
	return TranslationServer.translate(key)

static func _count(value: Variant, maximum: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) and value >= 0 and value <= maximum and value == floor(value)

static func photo_name(id: String) -> String:
	var prefix := id.get_slice(":",0)
	if prefix=="rest":
		var definition = RestStops.event(id)
		if definition: return _tr(definition.title)
	if prefix=="station": return _tr("Стоянка №%s") % id.get_slice("/",1)
	if prefix=="camp": return _tr("Лагерь радистки")
	if prefix=="lookout": return _tr("Метеопост")
	if prefix=="lodge": return _tr(preload("res://scripts/station/place_names.gd").local_kind(id))
	return _tr("Дорожный атлас")

static func valid(data: Variant, depth := 0) -> bool:
	if depth>2: return false
	if not data is Dictionary or not _count(data.get("done",0),1000000): return false
	if not data.has("target"): return depth==0 and (data.is_empty() or (data.has("done") and data.size()==1))
	if not NAMES.has(data.get("kind")) or not _count(data.get("meters"),200000) or not _count(data.get("reward"),100): return false
	for field: String in ["target","origin","place"]:
		if not data.get(field) is String or data[field].is_empty() or data[field].length()>150: return false
	if data.origin==data.target or data.target.get_slice(":",0) not in ["station","camp","rest","lookout","lodge"]: return false
	if not data.get("route") is Array or data.route.is_empty() or data.route.size()>128: return false
	var connectors = data.get("turnout_m",0.0)
	if typeof(connectors) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(connectors) or connectors<0 or connectors>140: return false
	var meters := float(connectors)
	for leg in data.route:
		if not leg is Array or leg.size()!=3 or not leg[0] is String or leg[0].is_empty() or leg[0].length()>96: return false
		for i in [1,2]:
			if typeof(leg[i]) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(leg[i]) or leg[i]<0 or leg[i]>60000: return false
		meters += absf(leg[1]-leg[2])
	if absf(meters-data.meters)>1.0 or meters<1.0: return false
	if data.has("next") and (not valid(data.next,depth+1) or data.next.origin!=data.target): return false
	if data.has("towing") and (typeof(data.towing)!=TYPE_BOOL or data.kind!="tow"): return false
	return true

static func journal(trip) -> String:
	var task: Dictionary = trip.route_task
	if not task.has("target"): return ""
	var text := _tr("%s · %s · %.1f км · награда %d монет") % [_tr(NAMES[task.kind]),_tr(task.place),task.meters/1000.0,task.reward]
	if task.has("next"): text += _tr(" · затем %s") % _tr(task.next.place)
	return text

static func _vehicle_near(trip, graph, id: String) -> bool:
	var at := Vector2(trip.route_pose.get("x",trip.car_x),trip.route_pose.get("z",-trip.distance))
	var place: Vector3 = graph.stops.get(id,graph.station_position(id))
	var reach := 60.0 if id.begins_with("station:") else 23.0
	return place.is_finite() and at.distance_to(Vector2(place.x,place.z))<reach

static func actions(trip, graph, kind: String) -> Dictionary:
	if kind not in CONTACTS or trip.current_stop_id.is_empty() or graph.seed_value!=trip.route_seed: return {}
	var rest: bool = trip.current_stop_id.begins_with("rest:")
	var choices := RestStops.choices(trip) if rest and kind=="encounter" else {}
	var rider: bool = trip.current_stop_id.begins_with("rest:rider:")
	if rider and not _vehicle_near(trip,graph,trip.current_stop_id):
		choices.erase("road/rest")
	var task: Dictionary = trip.route_task
	if task.has("target"):
		if trip.current_stop_id == task.target:
			if task.kind=="parts" and trip.parts<1: return choices
			if task.kind in ["tow","ride"] and not _vehicle_near(trip,graph,task.target): return choices
			var label := _tr(FINISH[task.kind])
			if task.kind=="tow" and not task.get("towing",false): label = _tr("Прицепить машину к фургону")
			if task.has("next"): label += _tr(" · дальше %s") % _tr(task.next.place)
			choices["road/finish"] = label
		elif kind=="noticeboard": choices["road/cancel"] = _tr("Отказаться от поручения")
		return choices
	if rest and (not rider or not choices.has("road/rest")): return choices
	var offered := offer(trip,graph)
	if offered.is_empty(): return {}
	if offered.kind=="ride" and not _vehicle_near(trip,graph,trip.current_stop_id): return {}
	var label := _tr("%s · %s · %.1f км") % [_tr(NAMES[offered.kind]),_tr(offered.place),offered.meters/1000.0]
	if offered.has("next"): label += _tr(" · затем %s") % _tr(offered.next.place)
	return {"road/take":label}

static func perform(trip, graph, kind: String, id: String) -> String:
	if not actions(trip,graph,kind).has(id): return ""
	var task: Dictionary = trip.route_task
	var done := int(task.get("done",0))
	match id:
		"road/talk": return _directions(trip,graph)
		"road/take":
			trip.route_task = offer(trip,graph).duplicate(true)
			if trip.current_stop_id.begins_with("rest:rider:"):
				trip.events_done[trip.current_stop_id] = "ride"
				trip.record_stop_visit(trip.current_stop_id)
			return journal(trip)
		"road/finish":
			if task.kind=="parts" and not trip.inventory.remove("parts"): return ""
			if task.kind=="photo": trip.photos[task.target] = true
			trip.record_stop_visit(task.target)
			if task.has("next"):
				trip.route_task = task.next.duplicate(true)
				return journal(trip)
			trip.coins += int(task.reward)
			trip.reputation += 1
			trip.route_task = {"done":done+1}
			return _tr("Поручение выполнено · %d монет") % task.reward
		"road/cancel":
			trip.route_task = {"done":done}
			return _tr("Поручение возвращено на доску объявлений.")
	return RestStops.claim(trip,id)

# A resident can tell you about a real, reachable place even after trading
# or when you have no coins. Hearing a tip does not claim that place.
static func _directions(trip, graph) -> String:
	var here: String = trip.current_stop_id
	var marker := here+"/talk"
	var visited: bool = trip.events_done.has(marker)
	var nearby := reachable(graph,here,trip.route,12000.0)
	var dest: String = trip.events_done.get(marker,"")
	if dest.is_empty() or not nearby.has(dest):
		var best := INF
		for id: String in nearby:
			var cost: float = nearby[id].meters
			if trip.stop_visits.has(id): cost+=8000
			if id.begins_with("rest:tree:"): cost+=6000
			if cost<best:
				best = cost
				dest = id
	if not nearby.has(dest): return _tr("Присаживайся. Сегодня здесь тихо, даже с дороги почти ничего не слышно.")
	var route: Dictionary = nearby[dest]
	route.origin = here
	_connect_parking(graph,route)
	trip.events_done[marker] = dest
	if not visited: trip.record_stop_visit(here)
	var leg: Array = route.route[0]
	var road: Curve3D = graph.curves[leg[0]]
	var camp: Vector3 = graph.stops[here]
	var at := road.get_closest_offset(camp)
	var base := road.sample_baked(at)
	var right := camp.direction_to(base).cross(Vector3.UP)
	var along := base.direction_to(road.sample_baked(at+signf(leg[2]-leg[1])))
	var turn := _tr("направо") if right.dot(along)>0 else _tr("налево")
	var start := _tr("Из лагеря выезжай %s.") if here.begins_with("rest:tent:") else _tr("От пруда поверни %s.")
	return (start % turn)+" "+_tr("До остановки «%s» по дороге %.1f км.") % [_tr(graph.stop_name(dest)),route.meters/1000.0]

static func offer(trip, graph) -> Dictionary:
	var done := int(trip.route_task.get("done",0))
	var origin: String = trip.current_stop_id
	var key := [trip.route_seed,trip.route,origin,done,graph.compact_posts,graph.legacy_stations.hash()]
	if graph.get_meta(&"offer_key",[]) != key:
		graph.set_meta(&"offer_key",key)
		graph.set_meta(&"offer",generate(graph,origin,trip.route,done,trip.stop_visits,origin.begins_with("rest:rider:")))
	return graph.get_meta(&"offer",{})

static func _station(graph, number: int, branch: int) -> String:
	return "station:%d:%d/%d" % [graph.seed_value,branch,number]

static func _record(offers: Dictionary, target: String, metres: float, route: Array) -> void:
	# Traffic incidents disappear when resolved and cannot be permanent addresses.
	if route.is_empty() or target.begins_with("event:"): return
	if not offers.has(target) or metres < offers[target].meters:
		offers[target] = {"target":target,"meters":roundi(metres),"route":route}

# Dijkstra starts at the stop itself. Both directions of the same approach
# compete, and the final leg ends at the gate rather than at a distant junction.
static func reachable(graph, origin: String, branch: int, limit: float) -> Dictionary:
	var start: Vector3 = graph.stops.get(origin,graph.station_position(origin))
	if not start.is_finite(): return {}
	graph.local_edges(start,limit)
	var offers := {}
	var frontier := []
	var cost := {}
	var paths := {}
	if origin.begins_with("station:"):
		var number := origin.get_slice("/",1).to_int()
		var node := "station" if number==0 else "main/%d" % (number*2)
		if not graph.adjacency.has(node): return {}
		cost[node] = 0.0
		paths[node] = []
		frontier.append(node)
	else:
		var edge: String = graph.stop_edge(origin)
		if not graph.curves.has(edge): return {}
		var curve: Curve3D = graph.curves[edge]
		var arc := curve.get_closest_offset(start)
		for index in 2:
			var node: String = graph.endpoints[edge][index]
			var end := 0.0 if index==0 else curve.get_baked_length()
			cost[node] = absf(end-arc)
			paths[node] = [[edge,arc,end]]
			frontier.append(node)
		for target: String in graph.edge_stops[edge]:
			var end := curve.get_closest_offset(graph.stops[target])
			if target!=origin and absf(arc-end)<=limit: _record(offers,target,absf(arc-end),[[edge,arc,end]])
	while not frontier.is_empty():
		var best := 0
		for i in range(1,frontier.size()):
			if cost[frontier[i]]<cost[frontier[best]]: best = i
		var node: String = frontier.pop_at(best)
		var distance: float = cost[node]
		if distance>limit: break
		if node=="station" or (node.begins_with("main/") and node.get_slice("/",1).to_int()%2==0):
			var number := 0 if node=="station" else node.get_slice("/",1).to_int() >> 1
			_record(offers,_station(graph,number,branch),distance,paths[node])
		for edge: String in graph.adjacency[node]:
			var curve: Curve3D = graph.curves[edge]
			var length := curve.get_baked_length()
			var forward: bool = graph.endpoints[edge][0]==node
			var start_arc := 0.0 if forward else length
			for target: String in graph.edge_stops.get(edge,[]):
				if target==origin: continue
				var end := curve.get_closest_offset(graph.stops[target])
				var metres := distance+absf(end-start_arc)
				if metres<=limit: _record(offers,target,metres,paths[node]+[[edge,start_arc,end]])
			var next: String = graph.endpoints[edge][1 if forward else 0]
			if distance+length>limit or cost.get(next,INF)<=distance+length: continue
			cost[next] = distance+length
			paths[next] = paths[node]+[[edge,start_arc,length-start_arc]]
			if not next in frontier: frontier.append(next)
	offers.erase(origin)
	for id: String in offers.keys():
		if offers[id].meters<300: offers.erase(id)
	return offers

static func _is_spur(graph, id: String) -> bool:
	var edge: String = graph.stop_edge(id)
	if edge.is_empty(): return false
	if edge=="camp" or edge.begins_with("loop/") or edge.begins_with("detour/"): return true
	return graph.adjacency[graph.endpoints[edge][1]].size()==1

static func _connect_parking(graph, task: Dictionary) -> void:
	var extra := 0.0
	for leaving: bool in [true,false]:
		var id: String = task.origin if leaving else task.target
		if not graph.turnouts.has(id): continue
		var spur: Dictionary = graph.turnouts[id]
		# Several candidates can share a Dijkstra prefix. Moving the first
		# endpoint to a parking exit must not move any other route.
		var index := 0 if leaving else -1
		var leg: Array = task.route[index].duplicate()
		task.route[index] = leg
		var exit: bool = leaving==(leg[2]>leg[1])
		leg[1 if leaving else 2] = spur.exit if exit else spur.entry
		extra += spur.outbound if exit else spur.inbound
	if extra<=0.0: return
	task.turnout_m = extra
	for leg: Array in task.route: extra += absf(leg[2]-leg[1])
	task.meters = roundi(extra)

# Reference pace from the design. Distances include both parking spurs.
const METRES_PER_MINUTE := 15.0*60.0
const SHORT := Vector2(2,5)*METRES_PER_MINUTE
const MEDIUM := Vector2(10,15)*METRES_PER_MINUTE

# Don't send an early passenger down a road whose only short commission
# would be to return immediately to the same stop.
static func _onward(graph, origin: String, previous: String, branch: int, visited: Dictionary) -> bool:
	var nearby := reachable(graph,origin,branch,5000.0)
	for id: String in nearby:
		if id==previous or visited.has(id): continue
		var candidate: Dictionary = nearby[id]
		candidate.origin = origin
		_connect_parking(graph,candidate)
		if candidate.meters>=SHORT.x and candidate.meters<=SHORT.y: return true
	return false

static func _leg(graph, origin: String, branch: int, done: int, kind: String, avoid := "", towing := false, visited := {}) -> Dictionary:
	# At 15 m/s these bands correspond to a few minutes, a longer drive,
	# and the outlying districts. Pick among reachable road distances only.
	var limit := 5000.0 if done<3 else (15000.0 if done<10 else 33000.0)
	var options := reachable(graph,origin,branch,limit)
	# A player can explore the wilderness before their first assignment.
	# Never strand a hitchhiker if the next address is beyond the starter radius.
	var remote := options.is_empty() and limit<15000.0 and origin.begins_with("rest:")
	if remote:
		limit = 15000.0
		options = reachable(graph,origin,branch,limit)
	if options.is_empty(): return {}
	var candidates := options.keys()
	candidates.sort()
	var best := INF
	var result := {}
	# Give the atlas two opportunities per ten jobs. A wilderness origin
	# may have no loop in range for the last commission of a group.
	var prefer_spur := done%5==4 and not towing
	# Start with a short leg between towns, then take the player off the
	# main road. Sending a parcel to a cache before returning to the same
	# village gave the first three tasks almost identical routes.
	var prefer_side := (done in [1,2] if done<3 else done%2==0 or prefer_spur) and not towing
	var band := SHORT if done<3 else MEDIUM
	var ideal := lerpf(band.x,band.y,.45) if done<10 else minf(24000.0,8800.0+done*520.0)
	var smallest_miss := INF
	for id: String in candidates:
		var order: Dictionary = options[id]
		order.origin = origin
		_connect_parking(graph,order)
		# Prefer a playable duration over a preferred road type. Some remote
		# hitchhikers have no address in the band, so rank by the nearest miss.
		var miss := 0.0
		if done<10: miss = absf(order.meters-clampf(order.meters,band.x,band.y))
		if miss>smallest_miss: continue
		var side: bool = not id.begins_with("station:") and graph.road_class(graph.stop_edge(id))!="highway"
		var score := absf(order.meters-ideal)/limit + posmod(Stable.of([origin,id,done]),1000)/3500.0
		if visited.has(id): score+=2.75 if done<10 else .37
		if kind in ["parcel","ride","parts"] and id.begins_with("rest:") and id.get_slice(":",1) not in ["tent","angler","busker","rider"]: score+=2.35 if done<10 else .5
		if prefer_side!=side: score+=2.0
		if done==1 and miss==0.0 and not _onward(graph,id,origin,branch,visited): score+=6.0
		if prefer_spur and not _is_spur(graph,id): score+=4.0
		if id==avoid: score+=8.0
		if towing and not id.begins_with("station:"): score+=10.0
		if kind=="tow" and not towing and id.begins_with("rest:van:"): score-=1.5
		if remote: score = order.meters
		if miss==smallest_miss and score>=best: continue
		smallest_miss = miss
		result = order
		best = score
	result.kind = kind
	result.done = done
	result.place = graph.stop_name(result.target)
	result.reward = 3+ceili(result.meters/3000.0)
	if towing: result.towing = true
	return result

static func generate(graph, origin: String, branch: int, done: int, visited := {}, rider := false) -> Dictionary:
	var kind: String = ["parcel","ride","find","parts","photo"][done%5]
	if done>=12 and done%6==5: kind = "tow"
	if rider: kind = "ride"
	var first := _leg(graph,origin,branch,done,kind,"",false,visited)
	if first.is_empty() or rider or (kind!="tow" and (done<10 or done%3!=1)): return first
	var second_kind := "tow" if kind=="tow" else ("find" if kind=="parcel" else "parcel")
	var second := _leg(graph,first.target,branch,done,second_kind,origin,kind=="tow",visited)
	if second.is_empty():
		if kind=="tow": first.kind = "parcel"
		return first
	first.reward += second.reward
	second.reward = first.reward
	first.next = second
	return first
