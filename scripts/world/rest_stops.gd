extends RefCounted

const Regions := preload("res://scripts/world/region_sampler.gd")
const Stable := preload("res://scripts/world/stable_hash.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
const Definitions := {
	"tent":preload("res://scripts/world/rest/tent.tres"),
	"picnic":preload("res://scripts/world/rest/picnic.tres"),
	"memorial":preload("res://scripts/world/rest/memorial.tres"),
	"spring":preload("res://scripts/world/rest/spring.tres"),
	"van":preload("res://scripts/world/rest/van.tres"),
	"angler":preload("res://scripts/world/rest/angler.tres"),
	"busker":preload("res://scripts/world/rest/busker.tres"),
	"tree":preload("res://scripts/world/rest/tree.tres"),
	"rider":preload("res://scripts/world/rest/rider.tres"),
	"cache":preload("res://scripts/world/rest/cache.tres"),
}
const TREE_TOOLS := ["file","pliers","ratchet","wrench"]

static func _tr(key: String) -> String:
	return TranslationServer.translate(key)

static func event(id: String):
	return Definitions.get(id.get_slice(":",1))

# One pull-off every 4.5–8 km on the open road. The highway already has
# a postal address every 2.5 km, so only one in five sections gets a lay-by.
static func populate(graph, edge: String) -> void:
	var highway := edge.begins_with("trunk/")
	var detour := edge.begins_with("detour/")
	if highway and edge.get_slice("/",1).to_int()%5!=3: return
	var road: Curve3D = graph.curves[edge]
	var distance := road.get_point_position(0).distance_to(road.get_point_position(road.point_count-1))
	if not highway and not detour and distance<3300: return
	var length := road.get_baked_length()
	# Even the longest wilderness links have a choice every ten kilometres.
	# The margin includes stagger, the switchback check and both approaches.
	var count := maxi(1,ceili(length/7900.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(["pull-off",graph.seed_value,edge])
	var kind_keys := Definitions.keys()
	for i in count:
		var arc := (i+rng.randf_range(.43,.57))*length/count
		var side := 1 if rng.randi()&1 else -1
		var offset := rng.randf_range(36,47)
		var first := rng.randi_range(0,kind_keys.size()-1)
		var anchor := _opening(graph,edge,arc,offset*side)
		if not anchor.is_finite(): continue
		var biome: int = Regions.terrain_sample(Vector2(anchor.x,anchor.z),graph.seed_value,true).id
		for j in kind_keys.size():
			var key: String = kind_keys[(first+j)%kind_keys.size()]
			var definition = Definitions[key]
			if not definition.regions.is_empty() and not biome in definition.regions: continue
			var id := "rest:%s:%d:%s:%d" % [key,graph.seed_value,edge,i]
			graph._stop(id,edge,anchor)
			graph._turnout(id)
			break

static func _opening(graph, edge: String, arc: float, offset: float) -> Vector3:
	var road: Curve3D = graph.curves[edge]
	# Check both verges before shifting along the road. A switchback or
	# neighbouring road must not run through the parking bay or its driveway.
	for shift: float in [0.0,170.0,-170.0,315.0,-315.0]:
		var point := road.sample_baked(arc+shift)
		var right := point.direction_to(road.sample_baked(arc+shift+1)).cross(Vector3.UP)
		var clear := true
		for other: String in graph.edge_stops.get(edge,[]):
			if point.distance_squared_to(graph.stops[other])<220*220: clear = false
		if not clear: continue
		for side: int in [1,-1]:
			var anchor := point+right*offset*side
			clear = true
			for nearby: String in graph.local_edges(anchor,65,false):
				var lane: Curve3D = graph.curves[nearby]
				if anchor.distance_squared_to(lane.get_closest_point(anchor))<32*32:
					clear = false
					break
				var mid := anchor.lerp(point,.5)
				if nearby!=edge and mid.distance_squared_to(lane.get_closest_point(mid))<15*15:
					clear = false
					break
			if clear: return anchor
	return Vector3.INF

static func tree_ready(trip, id: String, tool) -> bool:
	return id.begins_with("rest:tree:") and not trip.events_done.has(id) and Definitions.tree.available(trip) \
		and tool != null and tool == trip.inventory.in_hand() and tool.id in TREE_TOOLS and tool.durability>0

# Only the host's completed hand gesture calls this, after confirming the log
# in front of the player a second time. No generic point-of-interest reward.
static func clear_tree(trip, id: String, tool) -> String:
	if not tree_ready(trip,id,tool): return ""
	if not Memory.add(trip,Definitions.tree.item): return _tr("В рюкзаке не хватает места.")
	tool.durability -= 1
	trip.inventory.revision += 1
	trip.events_done[id] = "clear"
	trip.record_stop_visit(id)
	return _tr(Definitions.tree.reply)

static func choices(trip) -> Dictionary:
	var id: String = trip.current_stop_id
	var entry = event(id)
	if not entry: return {}
	var local := id.get_slice(":",1)
	var choices := {}
	if local=="van" and entry.available(trip):
		choices["road/info"] = _tr("Посмотреть, сколько бензина осталось")
	if entry.available(trip) and local in ["tent","angler"]:
		choices["road/talk"] = _tr("Поговорить у костра") if local=="tent" else _tr("Спросить рыбака о дороге")
	if trip.events_done.has(id): return choices
	if not entry.available(trip): return {"road/info":_tr("Узнать часы работы")}
	if trip.coins+entry.coins<0:
		choices["road/info"] = _tr("Нужна одна монета")
		return choices
	choices["road/rest"] = _tr(entry.action)
	match local:
		"spring":
			if maxf(trip.dirt,trip.mud)>0: choices["road/info"] = _tr("Как помыть машину у родника")
		"tree":
			return {"road/info":_tr("Осмотреть завал")}
		"cache":
			if not trip.events_done.has(id+"/clue"):
				return {"road/info":_tr("Разобрать надпись на столбе")}
			if trip.events_done[id+"/clue"]=="pet": choices["road/rest"] = _tr("Проверить находку питомца")
		"rider":
			if trip.route_task.has("target"): return {}
	return choices

static func claim(trip, action: String) -> String:
	if action=="road/talk" or not choices(trip).has(action): return ""
	var id: String = trip.current_stop_id
	var key := id.get_slice(":",1)
	var entry = event(id)
	if action=="road/info":
		if key=="van":
			var left := preload("res://scripts/items/siphon.gd").remaining(trip,id)
			if left<=0: return _tr("В баке фургона пусто.")
			return _tr("В баке %.1f л бензина. Канистру в руки, шланг в руку или на пояс. Слева у лючка нажмите ЛКМ или RT.") % left
		if key=="cache":
			trip.events_done[id+"/clue"] = "note"
			trip.record_stop_visit(id)
			return _tr("«Отсчитай три шага от столба. Ищи под плоским камнем».")
		if key=="tree": return _tr("Возьмите в руку пассатижи, напильник, ключ или трещотку. Посмотрите на ствол и нажмите ЛКМ или RT.")
		if key=="spring": return _tr("Припаркуйтесь у родника. Возьмите губку или шланг и нажмите ЛКМ или RT у кузова. Вода из запаса не понадобится.")
		if not entry.available(trip): return _tr("Местные бывают здесь с %02d до %02d часов, когда нет сильного дождя.") % [entry.opens,entry.closes]
		return _tr("Приходи с монетой, и мы договоримся.")
	if key=="rider": return "" # The passenger boards when their route is accepted.
	var reply := _tr(entry.reply)
	if not entry.item.is_empty():
		var item: String = entry.item
		if key=="busker":
			item = "disc@%d" % posmod(Stable.of(id),Memory.Catalog.RECORDS.size())
		if not Memory.add(trip,item): return _tr("В рюкзаке не хватает места.")
	trip.coins += entry.coins
	if key=="memorial": trip.reputation += 1
	trip.events_done[id] = action
	trip.record_stop_visit(id)
	return reply
