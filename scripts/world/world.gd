extends Node3D

const RouteGraph := preload("res://scripts/world/route_graph.gd")
const CHUNK := 125
const BEHIND := 2
const AHEAD := 4
const BIOMES := ["Степь", "Хвойный лес", "Смешанный лес", "Пустыня", "Болото", "Горы", "Пригород", "Малый город", "Заброшенная зона", "Побережье"]
const GROUND := ["b8ad73", "657c5c", "879355", "dba76f", "788567", "8e9781", "98a777", "8a987e", "99907a", "bdac86"]
const FOLIAGE := ["8e9959", "476d58", "828946", "83a077", "657e67", "637e69", "8c9d62", "749168", "85885a", "7e956d"]
const ASPHALT := [0, 5, 6, 7, 8, 9]
const POIS := ["Заправка", "Лагерь", "Смотровая", "Рыбацкий домик", "Гараж"]

var chunks := {}
var shapes: Array[Mesh] = []
var sun := DirectionalLight3D.new()
var atmosphere := Environment.new()
var sky_colors := ProceduralSkyMaterial.new()
var rain := MultiMeshInstance3D.new()
var last_route := -2147483648
var last_index := -2147483648
var last_weather := ""
var last_minute := -1
var rain_time := 0.0
var graph := RouteGraph.new(107)
var endless := false
var stream_x := 0.0
func configure(seed_value: int, unbounded: bool) -> void:
	if endless!=unbounded and world_seed==seed_value:
		graph = RouteGraph.new(seed_value,1,unbounded)
		last_route = -2147483648
	endless = unbounded
	world_seed = seed_value

var world_seed := 107:
	set(value):
		if value == world_seed:
			return
		world_seed = value
		graph = RouteGraph.new(value,1,endless)
		last_route = -2147483648
var camp: Node3D
var camp_distance := -1.0
var camp_route := 0
var camp_workshop := false
var camp_garden := false

func _ready() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 1.0
	var cube := BoxMesh.new()
	var needle := CylinderMesh.new()
	needle.radial_segments = 7
	needle.rings = 0
	needle.height = 1
	needle.top_radius = 0
	needle.bottom_radius = 0.5
	var stone := SphereMesh.new()
	stone.radial_segments = 7
	stone.rings = 3
	stone.height = 1
	stone.radius = 0.5
	shapes.assign([cube, needle, stone])
	for mesh in shapes:
		mesh.material = material
	var sky := Sky.new()
	sky.sky_material = sky_colors
	atmosphere.sky = sky
	atmosphere.background_mode = Environment.BG_SKY
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	atmosphere.ambient_light_color = Color("dce6e6")
	atmosphere.fog_enabled = true
	var env := WorldEnvironment.new()
	env.environment = atmosphere
	add_child(env)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 42
	add_child(sun)
	var ground := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = WorldBoundaryShape3D.new()
	ground.add_child(collision)
	add_child(ground)
	_build_rain()
	update_world(0, 0, 9)

static func biome_id(distance: float, route: int) -> int:
	return posmod(floori(maxf(0, distance) / 750.0) + route * 3, BIOMES.size())

static func biome_name(distance: float, route: int) -> String:
	return BIOMES[biome_id(distance, route)]

static func weather_name(distance: float, route: int) -> String:
	var region := floori(maxf(0, distance) / 500.0)
	if region == 0:
		return "Ясно"
	if biome_id(distance, route) == 3:
		return "Суховей"
	return ["Ясно", "Дождь", "Облачно", "Туман", "Ясно"][posmod(region + route, 5)]

static func poi_kind(index: int, route: int) -> String:
	return POIS[posmod(index + route, POIS.size())]

func route_at(point: Vector3, previous := "") -> String:
	return graph.nearest(point,previous)

func camp_id() -> String:
	return "camp:%s:0" % world_seed

func camp_road_x(meters: float) -> float:
	return graph.center_x(meters,"camp")

func camp_position() -> Vector3:
	return graph.stops[camp_id()]

func stop_at(point: Vector3, edge_id: String) -> String:
	for id: String in graph.edge_stops.get(edge_id,[]):
		var radius := 22.0 if id == camp_id() else 12.0
		if point.distance_to(graph.stops[id]) <= radius:
			return id
	return ""

# Reserve the full lateral sweep of the ridge and its turnouts for driving.
const DRIVE_HALF_WIDTH := 290.0
const MAX_HILL_RADIUS := 59.0

func update_world(distance: float, route: int, hour: float, car_x := 0.0) -> void:
	var index := floori(distance / CHUNK)
	var band := snappedf(car_x,1000)
	if index != last_index or route != last_route or band!=stream_x:
		var moved_sideways := band!=stream_x
		stream_x = band
		graph.ensure_area(Vector3(car_x,0,-distance),1000)
		for old: int in chunks.keys():
			if moved_sideways or route != last_route or old < index - BEHIND or old > index + AHEAD:
				chunks[old].free()
				chunks.erase(old)
		for next in range(index - BEHIND, index + AHEAD + 1):
			if not chunks.has(next):
				chunks[next] = _make_chunk(next, route)
		last_index = index
		last_route = route
		_sync_camp()
	var weather := weather_name(Vector2(car_x,distance).length(), route)
	var minute := floori(fposmod(hour, 24.0) * 60.0)
	if minute != last_minute or weather != last_weather:
		_light(hour, weather)
		last_minute = minute
		last_weather = weather
	rain.position.z = -distance
	rain.position.x = car_x

func _light(hour: float, weather: String) -> void:
	var altitude := sin((hour - 6.0) * TAU / 24.0)
	var daylight := smoothstep(-0.15, 0.45, altitude)
	var clear := weather == "Ясно"
	var horizon := Color("edc49a") if clear else Color("adbec1")
	var zenith := Color("73a9c2") if clear else Color("839da7")
	sky_colors.sky_top_color = Color("23364e").lerp(zenith, daylight)
	sky_colors.sky_horizon_color = Color("475571").lerp(horizon, daylight)
	sky_colors.ground_horizon_color = sky_colors.sky_horizon_color
	sky_colors.ground_bottom_color = Color("414643")
	sun.rotation_degrees = Vector3(-maxf(10, altitude * 58), -55 + 110 * cos(hour * TAU / 24), 0)
	sun.light_energy = lerpf(0.13, 1.05 if clear else 0.65, daylight)
	sun.light_color = Color("aec7ee").lerp(Color("ffdfa9"), daylight)
	atmosphere.ambient_light_energy = lerpf(0.42, 0.88, daylight)
	atmosphere.fog_light_color = sky_colors.sky_horizon_color
	atmosphere.fog_density = 0.017 if weather == "Туман" else (0.008 if not clear else 0.004)
	rain.visible = weather == "Дождь"

# Each shape uses a single draw batch per chunk; scenery stores no per-prop nodes.
func _put(batches: Array, shape: int, p: Vector3, size: Vector3, color: Color, yaw := 0.0, roll := 0.0) -> void:
	var basis := Basis.from_euler(Vector3(0, yaw, roll)).scaled_local(size)
	batches[shape].append([Transform3D(basis, p), color])

func _batch(mesh: Mesh, entries: Array) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = entries.size()
	for i in entries.size():
		batch.set_instance_transform(i, entries[i][0])
		batch.set_instance_color(i, entries[i][1])
	return batch

func _make_chunk(index: int, route: int) -> Node3D:
	var node := Node3D.new()
	node.position = graph.highway_node(index)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(index, route, world_seed))
	var biome := biome_id(Vector2(stream_x,index*CHUNK).length(), route)
	var turf := Color(GROUND[biome])
	var leaves := Color(FOLIAGE[biome])
	var batches := [[], [], []]
	if absf(stream_x)<6500: graph.strip_width(index)
	var corridor := 1350.0
	var local_x := stream_x-node.position.x
	_put(batches, 0, Vector3(local_x,-0.55,-62.5), Vector3(2*corridor+320,1,125), turf)
	# Every road crossing this strip lies within the navigable terrain corridor.
	var edges := graph.strip_edges(index,corridor,stream_x)
	var junctions := {}
	for id: String in edges:
		_road(batches,index,id,biome in ASPHALT and graph.edge_name(id) == "Трасса")
		for junction: String in graph.endpoints[id]:
			var center: Vector3 = graph.nodes[junction]
			if graph.adjacency[junction].size() >= 3 and floori(-center.z/CHUNK) == index:
				junctions[junction] = true
		for stop: String in graph.edge_stops.get(id,[]):
			var point: Vector3 = graph.stops[stop]
			if floori(-point.z/CHUNK) != index: continue
			if stop == camp_id(): _story_camp(node,batches,rng)
			elif stop.begins_with("event:"): _encounter(node,batches,stop,point-node.position,rng)
			else: _shelter(node,batches,stop,point-node.position)
	for junction: String in junctions:
		_fork_signs(node,batches,junction)
	if biome == 9 or biome == 4:
		_put(batches,0,Vector3(-60,-0.05,-62.5),Vector3(85,0.08,125),Color("739b9d"))
	for i in 7:
		var side := 1 if i % 2 == 0 else -1
		var height := rng.randf_range(24,62) if biome == 5 else rng.randf_range(10,38)
		_put(batches,2,Vector3(local_x+side*(corridor + MAX_HILL_RADIUS + rng.randf_range(3,60)),-4,-rng.randf_range(0,125)),Vector3(rng.randf_range(65,118),height,96),turf.darkened(rng.randf_range(0.04,0.22)),rng.randf_range(0,TAU))
	var density := 85 if biome in [1,2] else 30
	for i in density:
		var side := 1 if rng.randi() % 2 == 0 else -1
		var x := local_x+side*rng.randf_range(8,78)
		var z := -rng.randf_range(0.0,125.0)
		if (x > 0 and x < 30 and (z > -18 or z < -107)) or (biome in [4,9] and x < -18):
			continue
		var meters := index * CHUNK - z
		if meters >= RouteGraph.FORK-6 and meters <= RouteGraph.JOIN+6 and x > -10 and x < graph.camp_offset+17:
			continue
		var on_road := false
		var prop := Vector3(node.position.x+x,0,-meters)
		for id: String in graph.local_edges(prop,12,false):
			var curve: Curve3D = graph.curves[id]
			if prop.distance_to(curve.get_closest_point(prop)) < 12.0:
				on_road = true
				break
		if on_road:
			continue
		var h := rng.randf_range(2.7,9.0)
		var col := leaves.lightened(rng.randf_range(0.0,0.18))
		if biome in [1,2,5] and i%3 != 0:
			_put(batches,0,Vector3(x,h*0.18,z),Vector3(0.45,h*0.36,0.45),Color("6d5f48"))
			_put(batches,1,Vector3(x,h*0.53,z),Vector3(h*0.55,h*0.68,h*0.55),col.darkened(0.1))
			_put(batches,1,Vector3(x,h*0.79,z),Vector3(h*0.39,h*0.58,h*0.39),col)
		elif biome in [2,6,7] or (biome==0 and i%5==0):
			_put(batches,0,Vector3(x,h*0.25,z),Vector3(0.44,h*0.50,0.44),Color("776448"))
			_put(batches,2,Vector3(x,h*0.67,z),Vector3(h*0.71,h*0.72,h*0.71),col)
		else:
			_put(batches,2,Vector3(x,0.24,z),Vector3(h*0.42,h*0.21,h*0.38),col if i%2 else turf.darkened(0.14),h)
	for i in 3:
		var z := float(-13 - i * 41)
		var x := graph.center_x(index*CHUNK-z,"trunk/%d" % index)-node.position.x-6.4
		_put(batches,0,Vector3(x,0.53,z),Vector3(0.18,1.06,0.18),Color("e3dbc4"))
		_put(batches,0,Vector3(x,0.86,z+0.094),Vector3(0.14,0.15,0.014),Color("ce8358"))
	if index >= 0 and index % 2 == 0 and absf(local_x)<corridor:
		var kind := poi_kind(floori(index / 2.0), route)
		_landmark(batches, kind)
		_traveler(batches, Vector3(8.7,0,3.8), rng)
		_block(node, Vector3(8.7,0.87,3.8), Vector3(0.65,1.74,0.65),"traveler")
		if kind == "Лагерь":
			for tx in [12,17]:
				_block(node,Vector3(tx,0.95,-2),Vector3(2.4,1.9,2.4))
		elif kind == "Смотровая":
			_block(node,Vector3(15,0.6,0),Vector3(7,1.2,6))
		else:
			_block(node,Vector3(16,1.75,0),Vector3(6.6,3.5,7.6))
			if kind == "Заправка":
				_block(node,Vector3(12.37,1.55,1.7),Vector3(0.55,1.1,2.0),"counter")
				for pz in [-2.2,2.2]:
					_block(node,Vector3(9,0.82,pz),Vector3(1,1.6,0.8),"pump")
	if index >= 0:
		for i in rng.randi_range(1,3):
			var animal_x := rng.randf_range(8.5,20)
			if index <= 1:
				animal_x = -animal_x - 8.0
			_animal(batches, Vector3(animal_x,0,rng.randf_range(-106,-20)), biome)
	_display(node,batches)
	add_child(node)
	return node

func _road_width(id: String) -> float:
	return 8.7 if graph.edge_name(id) == "Трасса" else 6.8

func _road(b: Array, index: int, id: String, paved: bool) -> void:
	var curve: Curve3D = graph.curves[id]
	var length := curve.get_baked_length()
	var steps := ceili(length/4.0)
	var width := _road_width(id)
	var surface := Color("565856") if paved else Color("ad8d65")
	var origin := graph.highway_node(index)
	for i in steps:
		var a := curve.sample_baked(i*length/steps)
		var c := curve.sample_baked((i+1)*length/steps)
		var mid := (a+c)*0.5
		if floori(-mid.z/CHUNK) != index: continue
		mid -= origin
		mid.y = 0.012 if width > 8 else 0.003
		var heading := atan2(a.x-c.x,a.z-c.z)
		var span := a.distance_to(c)
		_put(b,0,mid-Vector3.UP*0.02,Vector3(width+1.5,0.03,span+0.3),Color("ad9f83"),heading)
		_put(b,0,mid,Vector3(width,0.015,span+0.22),surface,heading)
		if paved and i%3 == 1:
			_put(b,0,mid+Vector3.UP*0.012,Vector3(0.13,0.012,span),Color("e5cf93"),heading)

func _outward(junction: String,id: String,meters: float) -> Vector3:
	var curve: Curve3D = graph.curves[id]
	var arc := meters if graph.endpoints[id][0] == junction else curve.get_baked_length()-meters
	return curve.sample_baked(arc)

func _fork_signs(node: Node3D,b: Array,junction: String) -> void:
	var center: Vector3 = graph.nodes[junction]
	# One board where the outward route splits. A downstream merge needs none.
	var approach := ""
	var exits := 0
	for edge: String in graph.adjacency[junction]:
		if graph.endpoints[edge][0] == junction:
			exits += 1
		else:
			approach = edge
	if exits < 2 or approach.is_empty(): return
	var anchor := Vector3.INF
	var forward := Vector3.ZERO
	for meters: int in [20,30,40]:
		var shoulder := _outward(junction,approach,meters)
		forward = (_outward(junction,approach,meters-1)-shoulder).normalized()
		for side: int in [1,-1]:
			var point := shoulder + forward.cross(Vector3.UP)*8.5*side
			var clear := true
			for road: String in graph.local_edges(point,12,false):
				var curve: Curve3D = graph.curves[road]
				# Half the board (2.35 m), the gravel shoulder and a margin.
				if point.distance_to(curve.get_closest_point(point)) < _road_width(road)*0.5+3.6:
					clear = false
					break
			if clear:
				anchor = point
				break
		if anchor.is_finite(): break
	if not anchor.is_finite(): return
	var right := forward.cross(Vector3.UP)
	var p := anchor + Vector3.UP*2.35 - node.position
	var yaw := atan2(-forward.x,-forward.z)
	var lines := PackedStringArray()
	for exit_id: String in graph.adjacency[junction]:
		if exit_id == approach: continue
		var out := (_outward(junction,exit_id,15)-center).normalized()
		var turn := rad_to_deg(atan2(right.dot(out),forward.dot(out)))
		var arrow := "↑"
		if absf(turn) >= 60: arrow = "→" if turn>0 else "←"
		elif absf(turn) >= 14: arrow = "↗" if turn>0 else "↖"
		lines.append(arrow+"  "+graph.edge_name(exit_id))
	_put(b,0,p-Vector3.UP*1.05,Vector3(0.16,2.5,0.2),Color("846646"),yaw)
	_put(b,0,p,Vector3(4.7,1.35,0.14),Color("315e56"),yaw)
	var label := Label3D.new()
	label.double_sided = false
	label.position = p-forward*0.09
	label.rotation.y = yaw
	label.text = "\n".join(lines)
	label.font_size = 46
	label.pixel_size = 0.007
	label.outline_size = 0
	node.add_child(label)

func _encounter(node: Node3D,b: Array,id: String,p: Vector3,rng: RandomNumberGenerator) -> void:
	match id.get_slice(":",1):
		"crossing":
			_animal(b,p,1)
			_animal(b,p+Vector3(1.7,0,1.4),1)
		"barter":
			_traveler(b,p,rng)
			_put(b,1,p+Vector3(1.4,0.45,0),Vector3(0.7,0.9,0.7),Color("e68847"))
		"breakdown":
			_traveler(b,p,rng)
			var chassis := p+Vector3(2.4,0.65,0)
			_put(b,0,chassis,Vector3(1.7,0.65,3.8),Color("9b7557"))
			_put(b,0,chassis+Vector3.UP*0.62,Vector3(1.5,0.8,1.8),Color("687a77"))
			for x in [-0.85,0.85]:
				for z in [-1.15,1.15]:
					_put(b,2,chassis+Vector3(x,-0.28,z),Vector3(0.35,0.68,0.68),Color("343937"))
	var target := _block(node,p+Vector3.UP*0.9,Vector3(0.8,1.8,0.8),"encounter")
	target.set_meta("stop_id",id)

func _shelter(node: Node3D,b: Array,id: String,p: Vector3) -> void:
	# Leave the turning circle open. A roofed logbook cabinet sits on its rim.
	_put(b,0,p-Vector3.UP*0.025,Vector3(15,0.07,15),Color("b19e7f"))
	var out := Vector3.RIGHT*signf(p.x)
	if id.begins_with("lookout:"):
		var mast := p+out*3.2+Vector3.BACK*2
		_put(b,0,mast+Vector3.UP*3.3,Vector3(0.18,6.6,0.18),Color("8b938b"))
		for i in 4:
			var ring := 0.84-0.13*i
			var color := Color("bd553b") if i%2 == 0 else Color("f6dcad")
			_put(b,2,mast+out*(0.25+i*0.41)+Vector3.UP*(6.4-0.11*i),Vector3(0.72,ring,ring),color)
	else:
		var hut := p+out*5.2
		_put(b,0,hut+Vector3.UP*1.35,Vector3(3.8,2.7,4.4),Color("87644c"))
		_put(b,0,hut+Vector3.UP*2.85,Vector3(4.5,0.35,5),Color("576967"))
		_put(b,0,hut-out*1.92+Vector3.UP*1.45,Vector3(0.06,0.88,1.3),Color("d9b06f"))
		_block(node,hut+Vector3.UP*1.35,Vector3(3.8,2.7,4.4))
	_put(b,0,p+Vector3.UP*0.82,Vector3(0.28,1.64,0.30),Color("785b46"))
	_put(b,0,p+Vector3.UP*1.35,Vector3(1.35,0.72,0.7),Color("496e6c"))
	_put(b,0,p+Vector3.UP*1.78,Vector3(1.62,0.15,0.94),Color("a96e49"))
	var body := _block(node,p+Vector3.UP*1.25,Vector3(1.45,1.1,0.83),"visit_stop")
	body.set_meta("stop_id",id)
	var label := Label3D.new()
	label.position = p+Vector3.UP*2.1
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.text = graph.stop_name(id)
	label.pixel_size = 0.006
	node.add_child(label)

func _story_camp(node: Node3D,b: Array,rng: RandomNumberGenerator) -> void:
	var p := camp_position()
	_put(b,0,p+Vector3(2,-0.025,0),Vector3(12,0.08,13),Color("baa588"))
	_traveler(b,p,rng)
	_block(node,p+Vector3.UP*0.9,Vector3(0.75,1.8,0.65),"npc")
	var fire := p+Vector3(3,0,-1)
	for i in 8:
		var angle := i*TAU/8
		_put(b,2,fire+Vector3(sin(angle)*0.6,0.12,cos(angle)*0.6),Vector3(0.45,0.3,0.4),Color("736b5e"))
	_put(b,1,fire+Vector3.UP*0.45,Vector3(0.8,0.95,0.8),Color("f39549"))
	_block(node,fire+Vector3.UP*0.4,Vector3(1.25,0.8,1.25),"fire")
	for z in [-4,4]:
		var tent := p+Vector3(5,1.25,z)
		_put(b,1,tent,Vector3(3.9,2.5,4.1),Color("b67e50"))
		_block(node,tent,Vector3(2,2.5,2))

func _display(node: Node3D, batches: Array) -> void:
	for i in batches.size():
		if batches[i].is_empty():
			continue
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = _batch(shapes[i], batches[i])
		node.add_child(inst)

func _block(parent: Node3D, point: Vector3, size: Vector3, action := "") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.set_meta("interaction", action)
	if not action.is_empty():
		preload("res://scripts/station/interaction_target.gd").attach(body, action)
	body.collision_layer = 2
	body.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = size
	var collider := CollisionShape3D.new()
	collider.shape = box
	body.position = point
	body.add_child(collider)
	parent.add_child(body)
	return body

func _traveler(b: Array, p: Vector3, rng: RandomNumberGenerator) -> void:
	var coat: Color = [Color("c27e53"), Color("528486"), Color("9b7058"), Color("728459")][rng.randi_range(0,3)]
	for s in [-1,1]:
		_put(b,0,p+Vector3(s*0.13,0.45,0),Vector3(0.18,0.70,0.19),Color("495756"))
		_put(b,0,p+Vector3(s*0.13,0.10,0.05),Vector3(0.20,0.19,0.33),Color("57453b"))
		_put(b,0,p+Vector3(s*0.31,1.08,0),Vector3(0.17,0.56,0.18),coat.darkened(0.06),0,s*0.12)
	_put(b,0,p+Vector3(0,1.11,0),Vector3(0.48,0.66,0.30),coat)
	_put(b,0,p+Vector3(0,1.46,0),Vector3(0.36,0.12,0.34),Color("ceab6d"))
	_put(b,2,p+Vector3(0,1.65,0),Vector3(0.38,0.42,0.36),Color("c59876"))
	_put(b,2,p+Vector3(0,1.82,0),Vector3(0.44,0.20,0.41),coat.darkened(0.36))
	_put(b,0,p+Vector3(0,1.78,0.13),Vector3(0.4,0.06,0.30),coat.darkened(0.36))
	_put(b,0,p+Vector3(0,1.12,-0.23),Vector3(0.43,0.52,0.22),Color("776749"))

func _animal(b: Array, p: Vector3, biome: int) -> void:
	var large := biome in [1,2,5]
	var size := 1.0 if large else 0.53
	var coat := Color("a18165") if large else Color("be7950")
	if biome in [4,9]:
		_put(b,2,p+Vector3(0,0.75,0),Vector3(0.33,0.41,0.73),Color("d4d4c6"))
		_put(b,0,p+Vector3(0,1.10,0.22),Vector3(0.10,0.57,0.13),Color("cdcebd"))
		_put(b,2,p+Vector3(0,1.43,0.26),Vector3(0.20,0.19,0.23),Color("c5cecb"))
		_put(b,0,p+Vector3(0,1.41,0.42),Vector3(0.09,0.07,0.25),Color("a58b5e"))
		for s in [-1,1]:
			_put(b,0,p+Vector3(s*0.08,0.36,0),Vector3(0.035,0.72,0.035),Color("705f4d"))
		return
	for x in [-0.16,0.16]:
		for z in [-0.41,0.40]:
			_put(b,0,p+Vector3(x,0.31,z)*size,Vector3(0.11,0.65,0.12)*size,coat.darkened(0.2))
	_put(b,2,p+Vector3(0,0.8,0)*size,Vector3(0.54,0.62,1.25)*size,coat)
	_put(b,2,p+Vector3(0,1.10,0.55)*size,Vector3(0.33,0.64,0.42)*size,coat)
	_put(b,2,p+Vector3(0,1.43,0.74)*size,Vector3(0.36,0.35,0.53)*size,coat)
	for s in [-1,1]:
		_put(b,1,p+Vector3(s*0.12,1.65,0.60)*size,Vector3(0.15,0.29,0.16)*size,coat.darkened(0.17),0,-s*0.31)
	if not large:
		_put(b,2,p+Vector3(0,0.68,-0.77)*size,Vector3(0.28,0.32,0.82)*size,coat.lightened(0.17))

func set_camp(distance: float, route: int, workshop: bool, garden: bool) -> void:
	if distance == camp_distance and route == camp_route and workshop == camp_workshop and garden == camp_garden:
		return
	camp_distance = distance
	camp_route = route
	camp_workshop = workshop
	camp_garden = garden
	if camp:
		camp.free()
		camp = null
	_sync_camp()

func _sync_camp() -> void:
	var nearby := chunks.has(floori(camp_distance / CHUNK))
	if not nearby or camp_route != last_route or camp_distance < 0:
		if camp:
			camp.free()
			camp = null
		return
	if camp:
		return
	camp = Node3D.new()
	camp.position = Vector3(graph.center_x(camp_distance,graph.legacy_edge(Vector3(0,0,-camp_distance),"main"))-10,0,-camp_distance)
	var b := [[],[],[]]
	var wood := Color("987451")
	_put(b,0,Vector3(-1,0.35,1.35),Vector3(2.4,0.31,0.5),wood)
	for x in [-1.88,-0.12]:
		_put(b,0,Vector3(x,0.16,1.35),Vector3(0.33,0.32,0.41),wood.darkened(0.24))
	for i in 8:
		var a := i*TAU/8
		_put(b,2,Vector3(sin(a)*0.63,0.14,cos(a)*0.63),Vector3(0.48,0.33,0.42),Color("838071"),a)
	_put(b,1,Vector3(0,0.48,0),Vector3(0.64,0.86,0.62),Color("e68847"))
	_put(b,1,Vector3(-0.15,0.35,0.13),Vector3(0.31,0.61,0.31),Color("f7c362"))
	if camp_workshop:
		_put(b,0,Vector3(-2,1.04,-2),Vector3(2.8,0.16,1.4),wood)
		for x in [-3.1,-0.9]:
			for z in [-2.5,-1.5]:
				_put(b,0,Vector3(x,0.5,z),Vector3(0.15,1,0.15),wood)
		_put(b,0,Vector3(-2.8,1.32,-2),Vector3(0.61,0.42,0.39),Color("5b7174"))
		_block(camp,Vector3(-2,0.58,-2),Vector3(2.8,1.16,1.4))
	if camp_garden:
		_put(b,0,Vector3(-4,0.04,3),Vector3(2.7,0.11,2.7),Color("756249"))
		for i in 9:
			_put(b,2,Vector3(-4.75+(i%3)*0.75,0.22,2.25+floori(i/3.0)*0.75),Vector3(0.46,0.48,0.46),Color("7d9354"),i)
	_display(camp,b)
	add_child(camp)

func _landmark(b: Array, kind: String) -> void:
	var wood := Color("977255")
	var trim := Color("ebe1be")
	var paint := Color("b6624c")
	_put(b,0,Vector3(13,-0.032,0),Vector3(17,0.08,21),Color("b8a185"))
	_put(b,0,Vector3(6,1.25,8),Vector3(0.21,2.5,0.22),wood)
	_put(b,0,Vector3(6,2.1,8),Vector3(2.2,0.85,0.18),Color("356d6b"))
	_put(b,0,Vector3(6,2.1,8.10),Vector3(1.45,0.12,0.04),trim)
	if kind == "Лагерь":
		for x in [12,17]:
			_put(b,1,Vector3(x,1.3,-2),Vector3(4,2.6,4),Color("bd8358"))
		_put(b,2,Vector3(10,0.20,3),Vector3(1.3,0.5,1.3),Color("63584d"))
		_put(b,1,Vector3(10,0.65,3),Vector3(0.66,1.1,0.67),Color("ffb454"))
	elif kind == "Смотровая":
		_put(b,0,Vector3(15,1,0),Vector3(7,0.4,6),wood)
		for x in [12,18]:
			for z in [-2.7,2.7]:
				_put(b,0,Vector3(x,1.0,z),Vector3(0.3,2.1,0.3),wood)
			_put(b,0,Vector3(x,2,0),Vector3(0.14,0.15,5.7),trim)
		for i in 4:
			_put(b,0,Vector3(15,i*0.13+0.1,4.7-i*0.45),Vector3(2.3,0.3+i*0.23,0.5),wood)
	else:
		_put(b,0,Vector3(16,1.75,0),Vector3(6.6,3.5,7.6),Color("799895") if kind=="Гараж" else wood)
		for side in [-1,1]:
			_put(b,0,Vector3(16+side*1.76,3.93,0),Vector3(3.95,0.27,8.2),paint,0,-side*0.29)
		_put(b,0,Vector3(12.66,1.29,-1.7),Vector3(0.12,2.58,1.55),Color("526863"))
		_put(b,0,Vector3(12.63,1.93,1.7),Vector3(0.12,1.35,2.05),trim)
		_put(b,0,Vector3(12.54,1.93,1.7),Vector3(0.1,1.12,1.8),Color("889ea5"))
		if kind == "Заправка":
			_put(b,0,Vector3(12.36,1.05,1.7),Vector3(0.62,0.12,2.1),trim)
			_put(b,0,Vector3(12.36,1.23,1.7),Vector3(0.42,0.26,0.5),Color("354944"))
			_put(b,0,Vector3(9,3.36,0),Vector3(4.5,0.4,7),paint)
			for z in [-2.2,2.2]:
				_put(b,0,Vector3(9,1.58,z),Vector3(0.17,3.16,0.17),trim)
				_put(b,0,Vector3(9,0.82,z),Vector3(1,1.6,0.8),paint)
				_put(b,0,Vector3(8.48,1.18,z),Vector3(0.07,0.52,0.68),trim)

func _build_rain() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 192
	var drops := [[],[],[]]
	for i in 160:
		_put(drops,0,Vector3(rng.randf_range(-10,10),rng.randf_range(0,13),rng.randf_range(-16,9)),Vector3(0.015,0.47,0.015),Color("c3d6db"),0,-0.15)
	rain.multimesh = _batch(shapes[0], drops[0])
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rain)

func _process(delta: float) -> void:
	if rain.visible:
		rain_time = fposmod(rain_time + delta * 9.0, 3.0)
		rain.position.y = -rain_time
