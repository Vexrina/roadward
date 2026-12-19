extends RefCounted

const Stable := preload("res://scripts/world/stable_hash.gd")
const Regions := preload("res://scripts/world/region_sampler.gd")

const LEGACY_STATIONS := ["Заправка", "Лагерь", "Смотровая", "Рыбацкий домик", "Гараж"]
const LAYOUT_SCALE := 10.0
const FORK := 450.0
const CAMP := 1150.0
const JOIN := 1850.0
const CELL := 1250.0
const DISTRICT := 15000.0
const RADIUS := 960000.0
const ENCOUNTERS := {"breakdown":"Машина у обочины","barter":"Костёр путников","crossing":"Звериная тропа"}
var endless: bool
var _tiles := {}
var _layouts: Array[Dictionary] = []
var _layout_rng := RandomNumberGenerator.new()
var seed_value: int
var camp_offset: float
var main_offset: float
var curves := {}
var endpoints := {}
var nodes := {}
var adjacency := {}
var stops := {}
var legacy_stations := {}
var edge_stops := {}
var _stop_edges := {}
var _cells := {}
var _bounds := {}
var _strip_width := {}
var _districts := {}
var last_candidate_count := 0
var _trunk_end: int

func _init(world_seed: int, regions := 1, unbounded := false) -> void:
	endless = unbounded
	seed_value = world_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	camp_offset = rng.randf_range(240.0,300.0)
	main_offset = -rng.randf_range(20.0,32.0)
	_add("approach","station","fork",Vector3.ZERO,Vector3(0,0,-FORK))
	for id: String in ["main","camp"]:
		var curve := Curve3D.new()
		var offset := camp_offset if id == "camp" else main_offset
		var handle := Vector3(0,0,(CAMP-FORK)/3)
		var fork_handle := Vector3(offset*0.43,0,-handle.z)
		if id == "camp": fork_handle = Vector3(offset*0.9,0,-70)
		curve.add_point(Vector3(0,0,-FORK),Vector3.ZERO,fork_handle)
		curve.add_point(Vector3(offset,0,-CAMP),handle,-handle)
		curve.add_point(Vector3(0,0,-JOIN),Vector3(fork_handle.x,0,handle.z))
		_register(id,"fork","join",curve)
	_stop("camp:%d:0" % world_seed,"camp",Vector3(camp_offset+6,0,-CAMP))
	_add("trunk/1","join","main/2",Vector3(0,0,-JOIN),Vector3(0,0,-2500))
	_trunk_end = 2+regions*12
	_layout_rng.state = rng.state
	for region in regions:
		_build_district(2+region*12)

func _layout(rng: RandomNumberGenerator, first: int) -> Dictionary:
	var layout := {"side":1 if rng.randi_range(0,1) else -1,
		"loop":2 if first==2 else rng.randi_range(1,3),
		"dead":6 if first==2 else rng.randi_range(5,8),"widths":[]}
	for i in 10: layout.widths.append(rng.randf_range(42,65))
	return layout

func _build_district(first: int) -> void:
	if _districts.has(first): return
	if not endless and first*CELL>RADIUS: return
	_districts[first] = true
	var layout: Dictionary
	if first >= 770:
		var rng := RandomNumberGenerator.new()
		rng.seed = Stable.of(Vector2i(seed_value,first))
		layout = _layout(rng,first)
	else:
		var region := floori((first-2)/12.0)
		while _layouts.size()<=region:
			_layouts.append(_layout(_layout_rng,2+12*_layouts.size()))
		layout = _layouts[region]
	for i in range(first,first+12): _trunk(i)
	_region(layout,first)
	_link_district(first)
	_outer_roads(first)
	for next in [first,first+12]:
		if _districts.has(next) and _districts.has(next-12):
			_join_districts(next)

func _outer_roads(first: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(Vector3i(seed_value,first,36))
	var ridge_side := signf(nodes["ridge/%d" % (first+1)].x-highway_node(first).x)
	for side: int in [-1,1]:
		var prefix := "upland/%d/%d/" % [first,side]
		var near := prefix+"pass"
		var far := prefix+"crossing"
		var outer := prefix+"village"
		var a := highway_node(first+3)+Vector3(side*rng.randf_range(490,730),0,rng.randf_range(-100,100))*LAYOUT_SCALE
		var b := highway_node(first+9)+Vector3(side*rng.randf_range(450,810),0,rng.randf_range(-105,105))*LAYOUT_SCALE
		var c := highway_node(first+6)+Vector3(side*rng.randf_range(900,1300),0,rng.randf_range(-170,170))*LAYOUT_SCALE
		var inner_a := "ridge/%d" % (first+2) if side==ridge_side else "market/%d" % first
		var inner_b := "ridge/%d" % (first+8) if side==ridge_side else "valley/%d" % (first+8)
		_add(prefix+"out",inner_a,near,nodes[inner_a],a)
		_add(prefix+"square",near,outer,a,c)
		_add(prefix+"hill",outer,far,c,b)
		_add(prefix+"in",far,inner_b,b,nodes[inner_b])
		if rng.randf()<0.65:
			_add(prefix+"shortcut",near,far,a,b)
		if first==2:
			var town := "orchard" if side==ridge_side else "mill"
			_add(prefix+"town",town+"/inn",near,nodes[town+"/inn"],a)
		# Continue the transverse road through outer settlements. Their links
		# to the next district form north/south routes far from the highway.
		var previous := outer
		for column in range(1,4):
			var site := prefix+"settlement%d" % column
			var position := highway_node(first+6)+Vector3(
				side*(1120+column*750+rng.randf_range(-220,220)),0,rng.randf_range(-470,470))*LAYOUT_SCALE
			_add(prefix+"county%d" % column,previous,site,nodes[previous],position)
			previous = site
		_add_encounter(prefix+"out")
		_add_encounter(prefix+"county%d" % rng.randi_range(1,3))

# The valley and ridge both continue across district boundaries. East–west
# roads meet the highway at shared nodes so a crossing is a drivable choice.
func _link_district(first: int) -> void:
	var ridge := "ridge/%d" % (first+1)
	var side := signf(nodes[ridge].x-highway_node(first).x)
	var near := "valley/%d" % first
	var market := "market/%d" % first
	var far := "valley/%d" % (first+8)
	var near_pos := highway_node(first)+Vector3(-side*185,0,85)*LAYOUT_SCALE
	var market_pos := highway_node(first+2)+Vector3(-side*225,0,55)*LAYOUT_SCALE
	var far_pos := highway_node(first+8)+Vector3(-side*155,0,-40)*LAYOUT_SCALE
	_add("valley_lane/%d" % first,near,market,near_pos,market_pos)
	var valley := Curve3D.new()
	var middle := market_pos.lerp(far_pos,0.5)+Vector3(side*85,0,0)*LAYOUT_SCALE
	valley.add_point(market_pos,Vector3.ZERO,Vector3(side*48,0,-88)*LAYOUT_SCALE)
	valley.add_point(middle,Vector3(0,0,105)*LAYOUT_SCALE,Vector3(0,0,-105)*LAYOUT_SCALE)
	valley.add_point(far_pos,Vector3(side*52,0,85)*LAYOUT_SCALE)
	_register("valley_lane/%d" % (first+1),market,far,valley)
	var crossing := "main/%d" % (first+2)
	var east := "ridge/%d" % (first+2)
	_add("market_road/%d" % first,market,crossing,market_pos,nodes[crossing])
	_add("market_road/%d" % (first+1),crossing,east,nodes[crossing],nodes[east])
	if first == 2:
		_add("station/valley","station",near,Vector3.ZERO,near_pos)
		var farm := Vector3(side*146,0,-86)*LAYOUT_SCALE
		_add("station/farm","station","farm",Vector3.ZERO,farm)
		for place: String in ["farm","valley"]:
			var edge := "station/"+place
			var lane: Curve3D = curves[edge]
			var arc := 130.0 if place=="farm" else 155.0
			var p := lane.sample_baked(arc)
			var right := p.direction_to(lane.sample_baked(arc+1)).cross(Vector3.UP)
			# Put each courtyard on the side facing away from the highway.
			if right.x*p.x<0: right = -right
			_stop("lodge:%d:%s" % [seed_value,place],edge,p+right*7.5)

		_add("farm/ridge","farm",ridge,farm,nodes[ridge])
		_town_roads(side,"farm",ridge,"orchard")
		_town_roads(-side,near,market,"mill")
		var south := Vector3(side*55,0,205)*LAYOUT_SCALE
		_add("south/station","station","south",Vector3.ZERO,south)
		for town: String in ["mill","orchard"]:
			var square := town+"/square"
			var river := Vector3(nodes[square].x*0.83,0,2700 if town=="mill" else 1950)
			_add("south/"+town,"south","south/"+town,south,river)
			_add("south/"+town+"/bridge","south/"+town,square,river,nodes[square])

func _join_districts(first: int) -> void:
	var ridge := "ridge/%d" % (first+1)
	var near := "valley/%d" % first
	var side := signf(nodes[ridge].x-highway_node(first).x)
	var previous_valley := "valley/%d" % (first-4)
	var previous_ridge := "ridge/%d" % (first-3)
	var valley_end := near
	var ridge_end := ridge
	if signf(nodes[previous_valley].x-highway_node(first-4).x) == side:
		valley_end = ridge
		ridge_end = near
	_add("district/west/%d" % first,previous_valley,valley_end,nodes[previous_valley],nodes[valley_end])
	_add("district/east/%d" % first,previous_ridge,ridge_end,nodes[previous_ridge],nodes[ridge_end])
	for flank: int in [-1,1]:
		var a := "upland/%d/%d/crossing" % [first-12,flank]
		var b := "upland/%d/%d/pass" % [first,flank]
		_add("upland/%d/%d/through" % [first,flank],a,b,nodes[a],nodes[b])
		var previous := "upland/%d/%d/" % [first-12,flank]
		var next := "upland/%d/%d/" % [first,flank]
		for column in range(1,4):
			var site := "settlement%d" % column
			_add(next+"link%d" % column,previous+site,next+site,nodes[previous+site],nodes[next+site])
		var diagonal := 1+posmod(Stable.of(Vector3i(seed_value,first,flank)),2)
		var from := previous+"settlement%d" % diagonal
		var to := next+"settlement%d" % (diagonal+1)
		_add(next+"diagonal",from,to,nodes[from],nodes[to])

# Across the starting plain, settlements are connected by two east–west
# roads. Each village has a second way out, independent of the highway.
func _town_roads(side: float, inner: String, outer: String, town: String) -> void:
	var square := town+"/square"
	var bridge := town+"/bridge"
	var square_pos := Vector3(side*408,0,-103 if town=="mill" else -155)*LAYOUT_SCALE
	var bridge_pos := Vector3(side*535,0,-385 if town=="mill" else -445)*LAYOUT_SCALE
	var inn := town+"/inn"
	var inn_pos := Vector3(side*795,0,-235 if town=="mill" else -175)*LAYOUT_SCALE
	_add(town+"/street",inner,square,nodes[inner],square_pos)
	_add(town+"/river",square,bridge,square_pos,bridge_pos)
	_add(town+"/fields",bridge,outer,bridge_pos,nodes[outer])
	_add(town+"/post",square,inn,square_pos,inn_pos)
	_add(town+"/return",inn,bridge,inn_pos,bridge_pos)
	_add_encounter(town+"/fields")

func _trunk(i: int) -> void:
	var id := "trunk/%d" % i
	if not curves.has(id):
		_add(id,"main/%d" % i,"main/%d" % (i+1),highway_node(i),highway_node(i+1))

func highway_node(i: float) -> Vector3:
	return _highway_node(i,seed_value)

static func _highway_node(i: float, world_seed: int) -> Vector3:
	var m := CELL*i/LAYOUT_SCALE
	var sweep := sin((m-500)*TAU/1500.0)*smoothstep(250,500,m)
	var phase := float(posmod(world_seed,997))*TAU/997
	var uplands := (630*sin(m/730+phase)+380*sin(m/430+phase*2))*smoothstep(1250,2200,m)
	return Vector3(sweep*(85 if world_seed%2 else -85)+uplands,0,-m)*LAYOUT_SCALE

func ensure_edge(id: String) -> bool:
	if curves.has(id): return true
	var parts := id.split("/")
	if parts.size()==4 and parts[0]=="tile" and parts[1].is_valid_int() and parts[2].is_valid_int():
		_build_tile(Vector2i(parts[1].to_int(),parts[2].to_int()))
		return curves.has(id)
	for part in parts:
		if part.is_valid_int() and part.to_int() >= _trunk_end:
			_ensure_range(part.to_int()-1,part.to_int()+1)
			return curves.has(id)
	if not id.begins_with("trunk/"): return false
	var i := id.get_slice("/",1).to_int()
	if i < _trunk_end or id != "trunk/%d" % i: return false
	_ensure_range(i,i)
	return curves.has(id)

func _region(layout: Dictionary, first: int) -> void:
	var origin: Vector3 = nodes["main/%d" % first]
	var previous := "main/%d" % first
	var side: int = layout.side
	var loop_turn: int = layout.loop
	var dead_turn: int = layout.dead
	for i in 10:
		var n := first+i
		var next := highway_node(n+1)
		var width: float = layout.widths[i]
		next.x += LAYOUT_SCALE*side*(width + 72*(1+sin(i*0.86))*0.5)
		if i == 0:
			next = origin + Vector3(side*(94+width*0.25),0,-40)*LAYOUT_SCALE
		var junction := "ridge/%d" % (n+1)
		if i == 0:
			var turn := Curve3D.new()
			turn.add_point(origin,Vector3.ZERO,Vector3(side*39,0,-4)*LAYOUT_SCALE)
			turn.add_point(next,Vector3(-side*24,0,20)*LAYOUT_SCALE)
			_register("road/%d" % n,previous,junction,turn)
		else:
			_add("road/%d" % n,previous,junction,origin,next)
		if i == loop_turn or i == dead_turn:
			var spur := next + Vector3(side*650,0,480 if i == dead_turn else -CELL)
			var spur_node := "spur/%d" % n
			var edge := "shelter/%d" % n
			if i == dead_turn:
				# Enter off the ridge at a shallow angle, then double back
				# towards the ridge's previous kilometre on the final approach.
				var curve := Curve3D.new()
				curve.add_point(next,Vector3.ZERO,Vector3(side*13,0,-18)*LAYOUT_SCALE)
				curve.add_point(spur,Vector3(-side*2,0,-38)*LAYOUT_SCALE)
				_register(edge,junction,spur_node,curve)
			else:
				_add(edge,junction,spur_node,next,spur)
			if i == loop_turn:
				_add("loop/%d" % first,spur_node,"main/%d" % (n+3),spur,highway_node(n+3))
			else:
				_stop("lookout:%d:%d" % [seed_value,n],edge,spur+Vector3(side*4.8,0,0))
		origin = next
		previous = junction
	_stop("lodge:%d:%d" % [seed_value,first+9],"road/%d" % (first+9),origin+Vector3(side*5,0,-2))

func _stop(id: String, edge: String, point: Vector3) -> void:
	if not curves.has(edge): return
	stops[id] = point
	_stop_edges[id] = edge
	edge_stops[edge] = [id]

func _add_encounter(edge: String) -> void:
	if not curves.has(edge): return
	var curve: Curve3D = curves[edge]
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(Vector2i(Stable.of(edge),seed_value))
	var length := curve.get_baked_length()
	var trial := curve.sample_baked(length*0.5)
	var biome := posmod(floori(trial.length()/7500),10)
	var kind := "crossing" if biome in [1,2,4] else ("barter" if rng.randf()<0.5 else "breakdown")
	# A broken vehicle or trading camp sits near a junction; wildlife uses the wooded stretch.
	var arc := length*rng.randf_range(0.35,0.65) if kind=="crossing" else minf(length*0.2,rng.randf_range(300,750))
	var point := curve.sample_baked(arc)
	var right := point.direction_to(curve.sample_baked(arc+1)).cross(Vector3.UP)
	_stop("event:%s:%d:%s" % [kind,seed_value,edge],edge,point+right*7)

func _tile_node(cell: Vector2i) -> String:
	return "south" if cell==Vector2i.ZERO else "village/%d/%d" % [cell.x,cell.y]

func _tile_position(cell: Vector2i) -> Vector3:
	if cell==Vector2i.ZERO: return nodes.south
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(Vector3i(seed_value,cell.x,cell.y))
	var x := cell.x*DISTRICT+LAYOUT_SCALE*rng.randf_range(-220,220)
	if cell.y<0: x += highway_node(-cell.y*12).x
	return Vector3(x,0,cell.y*DISTRICT+LAYOUT_SCALE*rng.randf_range(-220,220))

func _valid_tile(cell: Vector2i) -> bool:
	return cell.y>=0 or absi(cell.x)>=3

func _build_tile(cell: Vector2i) -> void:
	if _tiles.has(cell) or not _valid_tile(cell): return
	var start := _tile_position(cell)
	if not endless and start.length()>RADIUS: return
	_tiles[cell] = true
	var prefix := "tile/%d/%d/" % [cell.x,cell.y]
	var a := _tile_node(cell)
	for step: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		if step==Vector2i.ONE and posmod(Stable.of(Vector3i(seed_value,cell.x,cell.y)),3)!=0: continue
		var next := cell+step
		if not _valid_tile(next): continue
		var direction := "east" if step==Vector2i.RIGHT else ("south" if step==Vector2i.DOWN else "pass")
		_add(prefix+direction,a,_tile_node(next),start,_tile_position(next))
		if direction==("south" if posmod(cell.x+cell.y,2)==0 else "east"):
			_add_encounter(prefix+direction)
	if cell.y==0 and absi(cell.x)==1:
		var town := "mill" if signf(nodes["mill/inn"].x)==signi(cell.x) else "orchard"
		_add(prefix+"town",town+"/inn",a,nodes[town+"/inn"],start)
	if cell.y<0 and absi(cell.x)==3:
		var first := 2+12*(-cell.y-1)
		_build_district(first)
		var gate := "upland/%d/%d/settlement3" % [first,signi(cell.x)]
		if nodes.has(gate): _add(prefix+"gate",gate,a,nodes[gate],start)

func ensure_area(point: Vector3, radius: float) -> void:
	var row := roundi(point.z/DISTRICT)
	var shift := highway_node(-row*12).x if row<0 else 0.0
	var column := roundi((point.x-shift)/DISTRICT)
	var reach := 1+ceili(radius/DISTRICT)
	for y in range(row-reach,row+reach+1):
		for x in range(column-reach,column+reach+1):
			_build_tile(Vector2i(x,y))

func connect_to_camp(point: Vector3) -> void:
	# After restoring a distant save, generate the connecting corridor only
	# when the player actually requests directions to the familiar camp.
	var steps := maxi(1,ceili(point.length()/DISTRICT))
	for i in range(steps+1):
		var sample := point*(float(i)/steps)
		ensure_area(sample,0)
		if absf(sample.x)<55000:
			var index := floori(-sample.z/CELL)
			_ensure_range(index-8,index+8)

func stop_edge(id: String) -> String:
	return _stop_edges.get(id,"")

func station_position(id: String) -> Vector3:
	var parts := id.split(":")
	if parts.size()!=3 or parts[0]!="station" or parts[1]!=str(seed_value): return Vector3.INF
	var location := parts[2].split("/")
	if location.size()!=2 or not location[0].is_valid_int() or not location[1].is_valid_int(): return Vector3.INF
	return highway_node(location[1].to_int()*2)

static func station_biome(world_seed: int, number: int) -> int:
	var point := _highway_node(number*2,world_seed)
	return Regions.terrain_sample(Vector2(point.x,point.z),world_seed).id

static func station_kind(world_seed: int, route: int, number: int, legacy: Dictionary) -> String:
	if number==0 and route==0: return "Заправка"
	var key := "%d/%d" % [route,number]
	if legacy.has(key): return LEGACY_STATIONS[posmod(number+route,LEGACY_STATIONS.size())]
	var pool: Dictionary = Regions.Profiles.profile(station_biome(world_seed,number)).poi_pool
	return Regions.Profiles.choose(pool,Stable.of("station:%d:%s" % [world_seed,key]))

func station_name(route: int, number: int) -> String:
	return station_kind(seed_value,route,number,legacy_stations)

func stop_name(id: String) -> String:
	if id.begins_with("station:") and station_position(id).is_finite():
		var pair := id.get_slice(":",2).split("/")
		return station_name(pair[0].to_int(),pair[1].to_int())
	if id.begins_with("event:"): return ENCOUNTERS.get(id.get_slice(":",1),"")
	match id.get_slice(":",0):
		"camp": return "Лагерь радистки"
		"lookout": return "Метеопост"
		"lodge": return preload("res://scripts/station/place_names.gd").local_kind(id)
	return ""

func edge_name(id: String) -> String:
	if id.begins_with("tile/"): return "Межпоселковая дорога"
	if id.begins_with("upland/"): return "Нагорная дорога"
	if edge_stops.has(id) and id not in ["station/farm","station/valley"]:
		return stop_name(edge_stops[id][0])
	if id.begins_with("road/"): return "Дорога по гребню"
	if id.begins_with("south/"): return "Старая почтовая дорога"
	if id.begins_with("mill/"): return "Мельничная дорога"
	if id.begins_with("orchard/"): return "Дорога через сады"
	if id.begins_with("market_road/"): return "Рыночная дорога"
	if id.begins_with("valley_lane/") or id == "station/valley": return "Дорога по долине"
	if id.begins_with("district/"): return "Межпоселковая дорога"
	if id == "station/farm" or id == "farm/ridge": return "Фермерская дорога"
	if id.begins_with("loop/") or id.begins_with("shelter/"): return "Кольцо к трассе"
	return "Трасса"

func _add(id: String, a: String, b: String, start: Vector3, end: Vector3) -> void:
	var curve := Curve3D.new()
	var delta := end-start
	var handle := Vector3(delta.x*0.18,0,delta.z/3)
	if id.begins_with("upland/") or id.begins_with("tile/"):
		var bends := RandomNumberGenerator.new()
		bends.seed = Stable.of(Vector2i(seed_value,Stable.of(id)))
		var crosswise := delta.normalized().cross(Vector3.UP)
		var bend := minf(1300,delta.length()*0.16)
		curve.add_point(start,Vector3.ZERO,delta/3+crosswise*bends.randf_range(-bend,bend))
		curve.add_point(end,-delta/3+crosswise*bends.randf_range(-bend,bend))
		_register(id,a,b,curve)
		return
	var ridge := id.begins_with("road/")
	var highway := id.begins_with("trunk/") and id != "trunk/1"
	if ridge or highway:
		# A separate RNG keeps junctions and stops stable when the bends change.
		var bends := RandomNumberGenerator.new()
		var section := id.get_slice("/",1).to_int()
		bends.seed = Stable.of(Vector3i(seed_value, section, int(ridge)))
		var side := 1.0 if section % 2 == 0 else -1.0
		var offset := bends.randf_range(14,22) if ridge else bends.randf_range(8,14)
		var t := bends.randf_range(0.43,0.57)
		var apex := start.lerp(end,t) + Vector3.RIGHT*side*offset*LAYOUT_SCALE
		curve.add_point(start,Vector3.ZERO,handle*t)
		curve.add_point(apex,-delta*t/3,delta*(1-t)/3)
		curve.add_point(end,-handle*(1-t))
		_register(id,a,b,curve)
		return
	# Branch away beyond the station forecourt so its pumps stay accessible.
	var departure := Vector3(0,0,handle.z) if a=="station" else handle
	curve.add_point(start,Vector3.ZERO,departure)
	curve.add_point(end,-handle)
	_register(id,a,b,curve)

func _register(id: String, a: String, b: String, curve: Curve3D) -> void:
	nodes[a] = curve.get_point_position(0)
	nodes[b] = curve.get_point_position(curve.point_count-1)
	if not endless:
		for i in curve.point_count:
			var p := curve.get_point_position(i)
			for q: Vector3 in [p,p+curve.get_point_in(i),p+curve.get_point_out(i)]:
				if q.length()>RADIUS-16: return
	curve.bake_interval = 8.0
	curves[id] = curve
	endpoints[id] = [a,b]
	for node: String in [a,b]:
		if not adjacency.has(node): adjacency[node] = []
		adjacency[node].append(id)
	# A cubic lies inside its control hull. Index even edges that double back.
	var bounds := Rect2(Vector2(nodes[a].x,nodes[a].z),Vector2.ZERO)
	for i in curve.point_count:
		var p := curve.get_point_position(i)
		for q: Vector3 in [p,p+curve.get_point_in(i),p+curve.get_point_out(i)]:
			bounds = bounds.expand(Vector2(q.x,q.z))
	_bounds[id] = bounds
	for index in range(floori(-bounds.end.y/CELL)-1,floori(-bounds.position.y/CELL)+1):
		var center := highway_node(index).x
		var width := maxf(absf(bounds.position.x-center),absf(bounds.end.x-center))+24
		_strip_width[index] = maxf(_strip_width.get(index,0.0),width)
	for x in range(floori(bounds.position.x/CELL),floori(bounds.end.x/CELL)+1):
		for z in range(floori(bounds.position.y/CELL),floori(bounds.end.y/CELL)+1):
			var cell := Vector2i(x,z)
			if not _cells.has(cell): _cells[cell] = []
			_cells[cell].append(id)

func _ensure_range(lo: int, hi: int) -> void:
	if hi < _trunk_end: return
	for district in range(maxi(0,floori((maxi(lo,_trunk_end)-2)/12.0)-1),floori((hi-2)/12.0)+2):
		_build_district(2+12*district)

func strip_width(index: int) -> float:
	_ensure_range(index,index)
	return _strip_width.get(index,0.0)

func local_edges(point: Vector3, radius: float, expand := true) -> Array:
	if expand: ensure_area(point,radius)
	var xy := Vector2(point.x,point.z)
	var bounds := Rect2(xy-Vector2.ONE*radius,Vector2.ONE*radius*2)
	if expand and absf(point.x)<55000+radius:
		_ensure_range(floori(-bounds.end.y/CELL)-1,ceili(-bounds.position.y/CELL)+1)
	var lo := Vector2i((bounds.position/CELL).floor())
	var hi := Vector2i((bounds.end/CELL).floor())
	var candidates: Array
	if lo==hi:
		candidates = _cells.get(lo,[])
	else:
		var found := {}
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				for id: String in _cells.get(Vector2i(x,z),[]):
					found[id] = true
		candidates = found.keys()
	last_candidate_count = candidates.size()
	var result := []
	for id: String in candidates:
		var box: Rect2 = _bounds[id]
		if xy.distance_squared_to(xy.clamp(box.position,box.end)) <= radius*radius:
			result.append(id)
	return result

func strip_edges(index: int, width: float, center_x_m: float) -> Array:
	var found := {}
	for x in range(floori((center_x_m-width)/CELL),floori((center_x_m+width)/CELL)+1):
		for id: String in _cells.get(Vector2i(x,-index-1),[]):
			found[id] = true
		# Include an east–west road lying exactly on the northern boundary.
		for id: String in _cells.get(Vector2i(x,-index),[]):
			found[id] = true
	return found.keys()

func legacy_edge(point: Vector3, previous: String) -> String:
	var meters := -point.z
	if previous != "" and previous != "main" and ensure_edge(previous):
		var bounds: Rect2 = _bounds[previous]
		if point.z >= bounds.position.y and point.z <= bounds.end.y: return previous
	if meters < FORK: return "approach"
	if meters <= JOIN: return "main"
	var i := maxi(1,floori(meters/CELL))
	if not endless: i = mini(i,floori(RADIUS/CELL)-1)
	while i>1 and not ensure_edge("trunk/%d" % i): i -= 1
	return "trunk/%d" % i

func nearest(point: Vector3, previous: String) -> String:
	point.y = 0
	var winner := previous if curves.has(previous) else "approach"
	var best := INF
	for id: String in local_edges(point,40,false):
		var curve: Curve3D = curves[id]
		var error := point.distance_to(curve.get_closest_point(point))
		if id == previous: error -= 0.3
		if error < best:
			best = error
			winner = id
	return winner

# Compatibility for callers following an old longitudinal waypoint.
func center_x(meters: float, id: String) -> float:
	if not curves.has(id): return 0
	var curve: Curve3D = curves[id]
	for i in curve.point_count-1:
		var start := curve.get_point_position(i)
		var end := curve.get_point_position(i+1)
		if meters >= minf(-start.z,-end.z) and meters <= maxf(-start.z,-end.z):
			var lo := 0.0
			var hi := 1.0
			for step in 13:
				var mid := (lo+hi)*0.5
				if (-curve.sample(i,mid).z < meters) == (end.z < start.z): lo = mid
				else: hi = mid
			if is_equal_approx(meters,-start.z): return start.x
			if is_equal_approx(meters,-end.z): return end.x
			return curve.sample(i,(lo+hi)*0.5).x
	return 0
