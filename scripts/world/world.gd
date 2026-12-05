extends Node3D

const StopSite := preload("res://scripts/station/stop_site.gd")
var trip

func refresh_pickups() -> void:
	for item in get_tree().get_nodes_in_group("roadward_pickups"):
		if is_ancestor_of(item): item.sync(trip)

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
var earth_material := StandardMaterial3D.new()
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
		_heights.clear()
		_stop_pads.clear()
		_lakes.clear()
		_stations.clear()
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
	earth_material.vertex_color_use_as_albedo = true
	earth_material.vertex_color_is_srgb = true
	earth_material.roughness = 1.0
	var grain := NoiseTexture2D.new()
	grain.width = 256
	grain.height = 256
	grain.seamless = true
	grain.noise = FastNoiseLite.new()
	grain.noise.frequency = 0.095
	var tones := Gradient.new()
	tones.colors = PackedColorArray([Color(0.65,0.65,0.65), Color.WHITE])
	grain.color_ramp = tones
	earth_material.albedo_texture = grain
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
	atmosphere.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	atmosphere.ambient_light_sky_contribution = 0.15
	atmosphere.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	atmosphere.ambient_light_color = Color("dce6e6")
	atmosphere.fog_enabled = true
	var env := WorldEnvironment.new()
	env.environment = atmosphere
	add_child(env)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 42
	add_child(sun)
	_build_rain()
	update_world(0, 0, 9)

static func biome_id(distance: float, route: int) -> int:
	return posmod(floori(maxf(0, distance) / 7500.0) + route * 3, BIOMES.size())

static func biome_name(distance: float, route: int) -> String:
	return BIOMES[biome_id(distance, route)]

static func weather_name(distance: float, route: int) -> String:
	var region := floori(maxf(0, distance) / 5000.0)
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
	var point: Vector3 = graph.stops[camp_id()]
	point.y = ground_height(point.x,point.z)
	return point

func stop_at(point: Vector3, edge_id: String) -> String:
	# A visitor can reach the same clearing from either road or on foot.
	var candidates: Array = graph.local_edges(point,30,false)
	if not candidates.has(edge_id): candidates.append(edge_id)
	for edge: String in candidates:
		for id: String in graph.edge_stops.get(edge,[]):
			var radius := 22.0 if id == camp_id() else 12.0
			var anchor: Vector3 = graph.stops[id]
			if Vector2(point.x-anchor.x,point.z-anchor.z).length() <= radius:
				return id
	return ""

const GRID := 12.5
const LAKE_LEVEL := -2.0
const LAKE_CELL := 2400.0
var _heights := {}
var _stop_pads := {}
var _lakes := {}

func _lake_for(cell: Vector2i) -> Vector2:
	if _lakes.has(cell): return _lakes[cell]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cell.x,world_seed,cell.y))
	var center := Vector2(cell)*LAKE_CELL + Vector2(rng.randf_range(-430,430),rng.randf_range(-430,430))
	if cell == Vector2i.ZERO: center = Vector2(-325,-230)
	for attempt in 8:
		var point := Vector3(center.x,0,center.y)
		var clear := true
		for edge: String in graph.local_edges(point,200):
			var curve: Curve3D = graph.curves[edge]
			if point.distance_to(curve.get_closest_point(point)) < 185:
				clear = false
				break
		if clear: break
		center = Vector2(cell)*LAKE_CELL + Vector2(rng.randf_range(-500,500),rng.randf_range(-500,500))
		if attempt == 7: center = Vector2.INF
	_lakes[cell] = center
	return center

func _raw_height(x: float,z: float) -> float:
	var radial := Vector2(x,z).length()
	var phase := float(world_seed%739)*0.013
	var waves := 0.5 + 0.25*sin(x/217+phase) + 0.25*cos(z/167+x/503)
	var hills := 8.0+38.0*waves*waves+4.0*sin(x/67+phase)*cos(z/89)
	var band := fposmod(radial/7500.0+maxi(0,last_route)*3,10)
	var alpine := smoothstep(4.65,5.15,band)*(1.0-smoothstep(5.85,6.35,band))
	var ridge := pow(1.0-absf(sin(x/415.0+0.6*cos(z/570.0)+phase)),2.0)
	hills += alpine*(70.0+190.0*ridge)
	var lake := _lake_for(Vector2i(roundi(x/LAKE_CELL),roundi(z/LAKE_CELL)))
	if lake.is_finite():
		var shore := (Vector2(x,z)-lake)/Vector2(152,101)
		var r := shore.length()+0.065*sin(shore.y*3.1)
		var basin := lerpf(-9.0,3.0,smoothstep(0.28,1.3,r))
		hills = lerpf(basin,hills,smoothstep(1.15,4.0,r))
	return hills*smoothstep(45,180,radial)

var _stations := {}

func station_transform(number: int) -> Transform3D:
	if _stations.has(number): return _stations[number]
	var center := graph.highway_node(number*2)
	var edge := graph.legacy_edge(center,"main")
	var curve: Curve3D = graph.curves[edge]
	var arc := curve.get_closest_offset(center)
	var forward := curve.sample_baked(maxf(0,arc-3)).direction_to(curve.sample_baked(minf(curve.get_baked_length(),arc+3)))
	var yaw := atan2(-forward.x,-forward.z)
	var roads: Array = graph.local_edges(center,70,false)
	var best := Transform3D(Basis(Vector3.UP,yaw),center)
	var clearance := -INF
	# Keep the entire station yard clear of intersecting side roads.
	for shift: float in [0,22,-22,35,-35]:
		for turn: float in [0,PI]:
			var candidate := Transform3D(Basis(Vector3.UP,yaw+turn),center+forward*shift)
			var score := INF
			for dx: float in [8,14,20]:
				for dz: float in [-6,0,6]:
					var anchor := candidate*Vector3(dx,0,dz)
					for road: String in roads:
						var lane: Curve3D = graph.curves[road]
						score = minf(score,anchor.distance_to(lane.get_closest_point(anchor))-_road_width(road)*0.5)
			if score > clearance:
				best = candidate
				clearance = score
			if score>=2.0:
				_stations[number] = best
				return best
	_stations[number] = best
	return best

func _grid_height(ix: int,iz: int) -> float:
	var key := Vector2i(ix,iz)
	if _heights.has(key): return _heights[key]
	var x := ix*GRID
	var z := iz*GRID
	var h := _raw_height(x,z)
	var number := roundi(-z/2500.0)
	var station := graph.highway_node(number*2)
	var d := Vector2(station.x-x,station.z-z).length()
	if d < 145 and number>=0:
		station = station_transform(number)*Vector3(10,0,0)
		d = Vector2(station.x-x,station.z-z).length()
		h = lerpf(_raw_height(station.x,station.z),h,smoothstep(35,82,d))
	var sector := Vector2i(floori(x/125),floori(z/125))
	if not _stop_pads.has(sector):
		var pads: Array[Vector3] = []
		var center := Vector3(sector.x*125+62.5,0,sector.y*125+62.5)
		for edge: String in graph.local_edges(center,165,false):
			for id: String in graph.edge_stops.get(edge,[]):
				var place: Vector3 = graph.stops[id]
				if center.distance_squared_to(place) < 165*165: pads.append(place)
		_stop_pads[sector] = pads
	for pad: Vector3 in _stop_pads[sector]:
		d = Vector2(pad.x-x,pad.z-z).length()
		if d < 67:
			h = lerpf(_raw_height(pad.x,pad.z),h,smoothstep(29,67,d))
	_heights[key] = h
	return h

func ground_height(x: float,z: float) -> float:
	var ix := floori(x/GRID)
	var iz := floori(z/GRID)
	var fx := x/GRID-ix
	var fz := z/GRID-iz
	var a := _grid_height(ix,iz)
	var b := _grid_height(ix+1,iz+1)
	if fx>fz: return a*(1-fx)+_grid_height(ix+1,iz)*(fx-fz)+b*fz
	return a*(1-fz)+_grid_height(ix,iz+1)*(fz-fx)+b*fx

func water_depth(x: float,z: float) -> float:
	return maxf(0,LAKE_LEVEL-ground_height(x,z))

func _terrain_mesh(node: Node3D,index: int,turf: Color) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(earth_material)
	var first_x := roundi(stream_x/GRID)-50
	var wet := false
	for row in 11:
		for col in 101:
			var ix := first_x+col
			var iz := -(index+1)*10+row
			var h := _grid_height(ix,iz)
			wet = wet or h<LAKE_LEVEL
			var stone := smoothstep(80,175,h)
			var color := turf.lerp(Color("93938a"),stone)
			if h < 1 and h != 0: color = color.lerp(Color("b2a380"),0.38)
			surface.set_uv(Vector2(ix,iz)*0.46)
			surface.set_color(color.darkened(0.29))
			surface.add_vertex(Vector3(ix*GRID,h,iz*GRID)-node.position)
	for row in 10:
		for col in 100:
			var a := row*101+col
			for i in [a,a+1,a+102,a,a+102,a+101]: surface.add_index(i)
	surface.generate_normals()
	var land := MeshInstance3D.new()
	land.mesh = surface.commit()
	node.add_child(land)
	if wet:
		var water := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(1250,CHUNK)
		var water_material := StandardMaterial3D.new()
		water_material.albedo_color = Color("527f86")
		water_material.roughness = 0.25
		plane.material = water_material
		water.mesh = plane
		water.position = Vector3(stream_x,LAKE_LEVEL,-(index+0.5)*CHUNK)-node.position
		node.add_child(water)

func update_world(distance: float, route: int, hour: float, car_x := 0.0) -> void:
	var index := floori(distance / CHUNK)
	var band := snappedf(car_x,250)
	if index != last_index or route != last_route or band!=stream_x:
		var moved_sideways := band!=stream_x
		var changed_route := route!=last_route
		last_route = route
		stream_x = band
		_heights.clear()
		_stop_pads.clear()
		if changed_route:
			_lakes.clear()
			_stations.clear()
		graph.local_edges(Vector3(car_x,0,-distance),1200)
		for old: int in chunks.keys():
			if moved_sideways or changed_route or old < index - BEHIND or old > index + AHEAD:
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
	var horizon := Color("edc49a").lerp(Color("aec9d4"),smoothstep(0.1,0.65,altitude)) if clear else Color("adbec1")
	var zenith := Color("73a9c2") if clear else Color("839da7")
	sky_colors.sky_top_color = Color("23364e").lerp(zenith, daylight)
	sky_colors.sky_horizon_color = Color("475571").lerp(horizon, daylight)
	sky_colors.ground_horizon_color = sky_colors.sky_horizon_color
	sky_colors.ground_bottom_color = Color("414643")
	sun.rotation_degrees = Vector3(-maxf(10, altitude * 58), -55 + 110 * cos(hour * TAU / 24), 0)
	sun.light_energy = lerpf(0.13, 0.78 if clear else 0.54, daylight)
	sun.light_color = Color("aec7ee").lerp(Color("fff0d9"), daylight)
	atmosphere.ambient_light_energy = lerpf(0.34, 0.60, daylight)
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
	node.position = graph.highway_node(index * CHUNK / RouteGraph.CELL)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(index, route, world_seed))
	var biome := biome_id(Vector2(stream_x,index*CHUNK).length(), route)
	var turf := Color(GROUND[biome])
	var leaves := Color(FOLIAGE[biome])
	var batches := [[], [], []]
	var corridor := 625.0
	var local_x := stream_x-node.position.x
	_terrain_mesh(node,index,turf)
	# Every road crossing this strip lies within the navigable terrain corridor.
	var edges := graph.local_edges(Vector3(stream_x,0,-(index+0.5)*CHUNK),corridor+CHUNK,false)
	var roads := SurfaceTool.new()
	roads.begin(Mesh.PRIMITIVE_TRIANGLES)
	roads.set_material(shapes[0].material)
	var has_roads := false
	var junctions := {}
	for id: String in edges:
		has_roads = _road(roads,node.position,index,id,biome in ASPHALT and graph.edge_name(id) == "Трасса") or has_roads
		for junction: String in graph.endpoints[id]:
			var center: Vector3 = graph.nodes[junction]
			if graph.adjacency[junction].size() >= 3 and floori(-center.z/CHUNK) == index:
				junctions[junction] = true
		for stop: String in graph.edge_stops.get(id,[]):
			var point: Vector3 = graph.stops[stop]
			if floori(-point.z/CHUNK) != index or absf(point.x-stream_x)>corridor: continue
			point.y = ground_height(point.x,point.z)
			if stop == camp_id(): _story_camp(node,batches,rng)
			elif stop.begins_with("event:"): _encounter(node,batches,stop,point-node.position,rng)
			else: _shelter(node,batches,stop,point-node.position)
	if has_roads:
		roads.generate_normals()
		var lanes := MeshInstance3D.new()
		lanes.mesh = roads.commit()
		node.add_child(lanes)
	for junction: String in junctions:
		_fork_signs(node,batches,junction)
	var density := 90 if biome in [1,2] else 28
	var woods := StaticBody3D.new()
	woods.collision_layer = 2
	woods.collision_mask = 0
	var trunks := CylinderShape3D.new()
	trunks.radius = 0.22
	trunks.height = 2.4
	var sector := roundi(stream_x/250.0)
	for i in 5*density:
		var column := sector-2+floori(i/float(density))
		if i%density==0: rng.seed = hash(Vector3i(column,index,world_seed+route))
		var x := column*250.0+rng.randf_range(-125,125)-node.position.x
		var z := -rng.randf_range(0.0,125.0)
		if (x > 0 and x < 30 and (z > -18 or z < -107)) or (biome in [4,9] and x < -18):
			continue
		var meters := index * CHUNK - z
		var number := roundi(meters/2500.0)
		var base := graph.highway_node(number*2)
		if number>=0 and absf(meters+base.z)<65 and absf(node.position.x+x-base.x)<65:
			var yard := station_transform(number).affine_inverse()*Vector3(node.position.x+x,0,-meters)
			if yard.x>3 and yard.x<24 and absf(yard.z)<12: continue
		if meters >= RouteGraph.FORK-6 and meters <= RouteGraph.JOIN+6 and x > -10 and x < graph.camp_offset+17:
			continue
		var on_road := false
		var prop := Vector3(node.position.x+x,0,-meters)
		for id: String in graph.local_edges(prop,12,false):
			var curve: Curve3D = graph.curves[id]
			if prop.distance_to(curve.get_closest_point(prop)) < 12.0:
				on_road = true
				break
		if on_road or water_depth(prop.x,prop.z)>0:
			continue
		var h := rng.randf_range(2.7,9.0)
		var y := ground_height(prop.x,prop.z)
		var col := leaves.lightened(rng.randf_range(0.0,0.18))
		var conifer := biome in [1,2,5] and i%3!=0
		var broadleaf := biome in [2,6,7] or (biome==0 and i%5==0)
		if conifer or broadleaf:
			var owner_id := woods.create_shape_owner(woods)
			woods.shape_owner_add_shape(owner_id,trunks)
			woods.shape_owner_set_transform(owner_id,Transform3D(Basis.IDENTITY,Vector3(x,y+1.2,z)))
		if conifer:
			_put(batches,0,Vector3(x,y+h*0.18,z),Vector3(0.45,h*0.36,0.45),Color("6d5f48"))
			_put(batches,1,Vector3(x,y+h*0.53,z),Vector3(h*0.55,h*0.68,h*0.55),col.darkened(0.1))
			_put(batches,1,Vector3(x,y+h*0.79,z),Vector3(h*0.39,h*0.58,h*0.39),col)
		elif broadleaf:
			_put(batches,0,Vector3(x,y+h*0.25,z),Vector3(0.44,h*0.50,0.44),Color("776448"))
			_put(batches,2,Vector3(x,y+h*0.67,z),Vector3(h*0.71,h*0.72,h*0.71),col)
		else:
			_put(batches,2,Vector3(x,y+0.24,z),Vector3(h*0.42,h*0.21,h*0.38),col if i%2 else turf.darkened(0.14),h)
	if woods.get_shape_owners().is_empty(): woods.free()
	else: node.add_child(woods)
	for i in 3:
		var z := float(-13 - i * 41)
		var m := index*CHUNK-z
		if m < 0 or absf(local_x)>corridor or (not endless and m>RouteGraph.RADIUS-RouteGraph.CELL): continue
		var edge := graph.legacy_edge(Vector3(0,0,-m),"main")
		var x := graph.center_x(m,edge)-node.position.x-6.4
		var y := ground_height(node.position.x+x,-m)
		_put(batches,0,Vector3(x,y+0.53,z),Vector3(0.18,1.06,0.18),Color("e3dbc4"))
		_put(batches,0,Vector3(x,y+0.86,z+0.094),Vector3(0.14,0.15,0.014),Color("ce8358"))
	if index >= 0 and index % 20 == 0 and absf(local_x) < corridor:
		var number := floori(index / 20.0)
		var layout := station_transform(number)
		var anchor := layout.origin
		anchor.y = ground_height(anchor.x,anchor.z)
		var site = StopSite.create(self,node,anchor-node.position)
		site.basis = layout.basis
		site.landmark(poi_kind(number,route),route,number)
		site.finish()
	if index >= 0 and absf(local_x)<corridor:
		for i in rng.randi_range(1,3):
			var animal_x := rng.randf_range(8.5,20)
			if index <= 1:
				animal_x = -animal_x - 8.0
			var animal_z := rng.randf_range(-106,-20)
			_animal(batches, Vector3(animal_x,ground_height(node.position.x+animal_x,node.position.z+animal_z),animal_z), biome)
	_display(node,batches)
	add_child(node)
	return node

func _road_width(id: String) -> float:
	return 8.7 if graph.edge_name(id) == "Трасса" else 6.8

func _ribbon(mesh: SurfaceTool, origin: Vector3, a: Vector3, b: Vector3, ra: Vector3, rb: Vector3, half: float, lift: float, color: Color) -> void:
	var vertices := [a-ra*half,a+ra*half,b+rb*half,b-rb*half]
	for i in 4:
		var p: Vector3 = vertices[i]
		p.y = ground_height(p.x,p.z)+lift
		vertices[i] = p-origin
	for i in [0,2,1,0,3,2]:
		mesh.set_color(color)
		mesh.add_vertex(vertices[i])

func _road(mesh: SurfaceTool, origin: Vector3, index: int, id: String, paved: bool) -> bool:
	var curve: Curve3D = graph.curves[id]
	var points := curve.get_baked_points()
	var width := _road_width(id)
	var surface := Color("565856") if paved else Color("ad8d65")
	var drawn := false
	for i in points.size()-1:
		var a := points[i]
		var b := points[i+1]
		var mid := (a+b)*0.5
		if floori(-mid.z/CHUNK)!=index or absf(mid.x-stream_x)>640: continue
		var ra := points[maxi(0,i-1)].direction_to(b).cross(Vector3.UP)
		var rb := a.direction_to(points[mini(points.size()-1,i+2)]).cross(Vector3.UP)
		_ribbon(mesh,origin,a,b,ra,rb,width*0.5+0.78,0.10,Color("ad9f83"))
		_ribbon(mesh,origin,a,b,ra,rb,width*0.5,0.14 if width>8 else 0.125,surface)
		if paved and i%3==1:
			_ribbon(mesh,origin,a.lerp(b,0.25),a.lerp(b,0.75),ra,rb,0.07,0.175,Color("e5cf93"))
		drawn = true
	return drawn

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
	anchor.y = ground_height(anchor.x,anchor.z)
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

func _encounter(node: Node3D,b: Array,id: String,p: Vector3,_rng: RandomNumberGenerator) -> void:
	var site = StopSite.create(self,node,p)
	var target: StaticBody3D
	match id.get_slice(":",1):
		"crossing":
			_animal(b,p,1)
			_animal(b,p+Vector3(1.7,0,1.4),1)
			target = _block(node,p+Vector3.UP*0.9,Vector3(0.8,1.8,0.8),"encounter")
		"barter":
			target = site.resident(Vector3.ZERO,"encounter",PackedVector3Array([Vector3(0,0,-1.7),Vector3(-1,0,-0.5)]),Color("ae7d57"))
			_put(b,1,p+Vector3(1.4,0.45,0),Vector3(0.7,0.9,0.7),Color("e68847"))
		"breakdown":
			target = site.resident(Vector3.ZERO,"encounter",PackedVector3Array([Vector3(0,0,2.4),Vector3(2.4,0,2.5)]),Color("638b90"))
			var chassis := p+Vector3(2.4,0.65,0)
			_put(b,0,chassis,Vector3(1.7,0.65,3.8),Color("9b7557"))
			_put(b,0,chassis+Vector3.UP*0.62,Vector3(1.5,0.8,1.8),Color("687a77"))
			for x in [-0.85,0.85]:
				for z in [-1.15,1.15]:
					_put(b,2,chassis+Vector3(x,-0.28,z),Vector3(0.35,0.68,0.68),Color("343937"))
	if target: target.set_meta("stop_id",id)
	site.finish()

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
	var site = StopSite.create(self,node,p)
	site.rotation.y = PI if out.x < 0 else 0
	site.room(Vector3(7.5,0,0),"Лесной приют")
	site.pickup(Vector3(9.4,1.18,1.5),"food",id)
	site.pickup(Vector3(6.7,0.12,4.2),"scrap",id)
	site.resident(Vector3(0.2,0,-2.6),"traveler",PackedVector3Array([Vector3(2.1,0,0),Vector3(2,0,-1.7)]),Color("9b7058"))
	site.finish()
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

func _story_camp(node: Node3D,b: Array,_rng: RandomNumberGenerator) -> void:
	var p := camp_position()-node.position
	_put(b,0,p+Vector3(2,-0.025,0),Vector3(12,0.08,13),Color("baa588"))
	var site = StopSite.create(self,node,p)
	site.resident(Vector3.ZERO,"npc",PackedVector3Array([Vector3(1.6,0,-0.6),Vector3(0.85,0,2.4)]),Color("627e84"))
	site.box(Vector3(0.9,0.73,3.55),Vector3(1.65,0.16,0.8),Color("977255"),true)
	for x in [0.23,1.57]: site.box(Vector3(x,0.34,3.55),Vector3(0.14,0.68,0.64),Color("796247"))
	site.box(Vector3(1.2,1.02,3.56),Vector3(0.62,0.42,0.35),Color("495f59"))
	site.box(Vector3(1.44,1.63,3.56),Vector3(0.035,0.89,0.035),Color("9dada1"))
	site.pickup(Vector3(0.38,1.02,3.5),"water",camp_id())
	site.finish()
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
	camp.position.y = ground_height(camp.position.x,camp.position.z)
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
	_block(camp,Vector3(0,0.38,0),Vector3(0.92,0.76,0.92),"fire")
	if camp_workshop:
		_put(b,0,Vector3(-2,1.04,-2),Vector3(2.8,0.16,1.4),wood)
		for x in [-3.1,-0.9]:
			for z in [-2.5,-1.5]:
				_put(b,0,Vector3(x,0.5,z),Vector3(0.15,1,0.15),wood)
		_put(b,0,Vector3(-2.8,1.32,-2),Vector3(0.61,0.42,0.39),Color("5b7174"))
		_block(camp,Vector3(-2,0.58,-2),Vector3(2.8,1.16,1.4),"workbench")
	if camp_garden:
		_put(b,0,Vector3(-4,0.04,3),Vector3(2.7,0.11,2.7),Color("756249"))
		for i in 9:
			_put(b,2,Vector3(-4.75+(i%3)*0.75,0.22,2.25+floori(i/3.0)*0.75),Vector3(0.46,0.48,0.46),Color("7d9354"),i)
		_block(camp,Vector3(-4,0.24,3),Vector3(2.6,0.48,2.6),"garden")
	_display(camp,b)
	add_child(camp)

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
		rain.position.y = ground_height(rain.position.x,rain.position.z)-rain_time
