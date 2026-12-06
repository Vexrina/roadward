extends Node3D

const JunctionMesh := preload("res://scripts/world/junction_mesh.gd")
const StopSite := preload("res://scripts/station/stop_site.gd")
var trip
var prival_enabled := false

func set_prival(value: bool) -> void:
	if value != prival_enabled:
		prival_enabled = value
		last_route = -2147483648

func _in_prival(x: float,z: float) -> bool:
	return prival_enabled and x >= 9 and x <= 65 and z >= -22 and z <= 40

func refresh_pickups() -> void:
	for item in get_tree().get_nodes_in_group("roadward_pickups"):
		if is_ancestor_of(item): item.sync(trip)

const RouteGraph := preload("res://scripts/world/route_graph.gd")
const RegionSampler := preload("res://scripts/world/region_sampler.gd")
const Weather := preload("res://scripts/world/environment_state.gd")
const CHUNK := 125
const BEHIND := 2
const AHEAD := 4
const BIOMES := RegionSampler.Profiles.NAMES
const POIS := RouteGraph.POIS

var chunks := {}
var shapes: Array[Mesh] = []
var earth_material := StandardMaterial3D.new()
var sun := DirectionalLight3D.new()
var atmosphere := Environment.new()
var ambience := preload("res://scripts/world/region_ambience.gd").new()
var road_material := ShaderMaterial.new()
var day_cycle := preload("res://scripts/world/lighting/day_cycle.gd").new()
var last_game_day := -1
var rain := MultiMeshInstance3D.new()
var last_route := -2147483648
var last_index := -2147483648
var last_weather := ""
var last_minute := -1
var rain_time := 0.0
var environment_sample := {}
var _visual_xz := Vector2.INF
var _visual_minute := -INF
var _visual_seed := -1
var graph := RouteGraph.new(107)
var endless := false
var stream_x := 0.0
func configure(seed_value: int, unbounded: bool) -> void:
	if endless!=unbounded and world_seed==seed_value:
		graph = RouteGraph.new(seed_value,1,unbounded)
		_junction_meshes.clear()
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
		_terrain_regions.clear()
		_stop_pads.clear()
		_lakes.clear()
		_stations.clear()
		_junction_planes.clear()
		_junction_meshes.clear()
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
	var env := WorldEnvironment.new()
	env.environment = atmosphere
	add_child(env)
	add_child(sun)
	env.add_child(day_cycle)
	env.add_child(ambience)
	road_material.shader = preload("res://scripts/world/road_surface.gdshader")
	day_cycle.setup(atmosphere, sun)
	_build_rain()
	update_world(0, 0, 9)

func region_at(xz: Vector2) -> Dictionary:
	return RegionSampler.sample(xz,world_seed)

func road_cover_at(xz: Vector2, edge_id: String) -> Dictionary:
	var cover: Dictionary = RegionSampler.terrain_sample(xz,world_seed).surfaces
	if graph.edge_name(edge_id)=="Трасса": return cover
	cover = cover.duplicate()
	cover["gravel"] = cover.get("gravel",0.0)+cover.get("asphalt",0.0)
	cover.erase("asphalt")
	return cover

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
			var radius := 22.0 if id == camp_id() else (12.0 if id.begins_with("event:") else 17.0)
			var anchor: Vector3 = graph.stops[id]
			if Vector2(point.x-anchor.x,point.z-anchor.z).length() <= radius:
				return id
	var number := roundi(-point.z/2500.0)
	if number>=0:
		var road_anchor := graph.highway_node(number*2)
		if Vector2(road_anchor.x-point.x,road_anchor.z-point.z).length()<80:
			var yard := station_transform(number).affine_inverse()*point
			if yard.x>=4 and yard.x<=26 and absf(yard.z)<=13:
				return "station:%d:%d/%d" % [world_seed,last_route,number]
	return ""

const GRID := 12.5
const LAKE_LEVEL := -2.0
const LAKE_CELL := 2400.0
var _heights := {}
var _terrain_regions := {}
var _terrain_cache_origin := Vector2.INF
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

func _grid_region(x: float,z: float) -> Dictionary:
	var key := Vector2(x,z)
	if not _terrain_regions.has(key): _terrain_regions[key] = RegionSampler.terrain_sample(key,world_seed)
	return _terrain_regions[key]

func _raw_height(x: float,z: float) -> float:
	var radial := Vector2(x,z).length()
	var phase := float(world_seed%739)*0.013
	var waves := 0.5 + 0.25*sin(x/217+phase) + 0.25*cos(z/167+x/503)
	var hills := 8.0+38.0*waves*waves+4.0*sin(x/67+phase)*cos(z/89)
	var regional := _grid_region(x,z)
	var ridge := pow(1.0-absf(sin(x/415.0+0.6*cos(z/570.0)+phase)),2.0)
	hills *= float(regional.amplitude)
	hills += float(regional.mountains)*(70.0+190.0*ridge)
	hills += (float(regional.amplitude)-1.0)*4.0*sin((x+z)*float(regional.frequency))
	var lake := _lake_for(Vector2i(roundi(x/LAKE_CELL),roundi(z/LAKE_CELL)))
	if lake.is_finite():
		var shore := (Vector2(x,z)-lake)/Vector2(152,101)
		var r := shore.length()+0.065*sin(shore.y*3.1)
		var basin := lerpf(-9.0,3.0,smoothstep(0.28,1.3,r))
		hills = lerpf(basin,hills,smoothstep(1.15,4.0,r))
	return hills*smoothstep(45,180,radial)

var _stations := {}
var _junction_planes := {}
var _junction_meshes := {}

# Plan-view arc metres remain stable for existing saves. Evaluate elevation
# along the spline independently of both the terrain grid and streaming order.
func _design_height(p: Vector3) -> float:
	var radius := Vector2(p.x,p.z).length()
	var phase := float(world_seed%739)*0.013
	var waves := 0.5+0.25*sin(p.x/217+phase)+0.25*cos(p.z/167+p.x/503)
	var band := fposmod(radius/7500.0,10.0)
	var alpine := smoothstep(4.65,5.15,band)*(1.0-smoothstep(5.85,6.35,band))
	return (8+38*waves*waves+alpine*78)*smoothstep(45,340,radius)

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
		h = lerpf(_design_height(station),h,smoothstep(35,82,d))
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
			h = lerpf(_design_height(pad),h,smoothstep(29,67,d))
	# Cut the four corners of any coarse terrain cell crossed by a lane.
	var point := Vector3(x,0,z)
	var falloff: float = _grid_region(x,z).formation_falloff_m
	var nearest := falloff
	var near_edge := ""
	var formation := h
	for edge: String in graph.local_edges(point,falloff,false):
		var curve: Curve3D = graph.curves[edge]
		var center := curve.get_closest_point(point)
		var separation := point.distance_to(center)
		if separation < nearest:
			nearest = separation
			near_edge = edge
			formation = _design_height(center)
			if edge.ends_with("/bridge"):
				formation = minf(h,formation)
	# Keep the departure forecourt level with its pump and doorway.
	var cut_depth := lerpf(0.06,1.10,smoothstep(45,75,Vector2(x,z).length()))
	h = lerpf(formation-cut_depth,h,smoothstep(15,falloff,nearest))
	# A junction has a common road formation beneath its exterior shoulders.
	# Bring the terrain grid up to this grade through the turning area, then
	# feather it back to the usual deeper lane cut on the far approaches.
	if not near_edge.is_empty():
		for node: String in graph.endpoints[near_edge]:
			if graph.adjacency[node].size()<3: continue
			var offset: Vector3 = point-graph.nodes[node]
			var radius := offset.length()
			if radius>=40 or node=="station": continue
			var plane := _junction_plane(node)
			var grade := plane.y+offset.x*plane.x+offset.z*plane.z
			var cut := grade-0.09
			h = lerpf(cut,h,smoothstep(24,40,radius))
	_heights[key] = h
	return h

func _terrain_height(x: float,z: float) -> float:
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

func _terrain_mesh(node: Node3D,index: int) -> void:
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
			var turf: Color = _grid_region(ix*GRID,iz*GRID).ground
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
	_add_contact(land)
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

func update_world(distance: float, route: int, hour: float, car_x := 0.0, game_day := 0, heading := Vector2.UP) -> void:
	var index := floori(distance / CHUNK)
	var band := snappedf(car_x,250)
	if index != last_index or route != last_route or band!=stream_x:
		var moved_sideways := band!=stream_x
		var reset_world := last_route==-2147483648
		var changed_route := route!=last_route
		last_route = route
		stream_x = band
		# Terrain samples depend on seed and world coordinates. Reuse shared
		# vertices across chunk seams and overlapping lateral stream windows.
		var observer := Vector2(car_x,-distance)
		if reset_world or observer.distance_squared_to(_terrain_cache_origin)>1500*1500 or _heights.size()>35000:
			_heights.clear()
			_terrain_regions.clear()
			_stop_pads.clear()
			_lakes.clear()
			_stations.clear()
			_junction_planes.clear()
			_junction_meshes.clear()
			_terrain_cache_origin = observer
		graph.local_edges(Vector3(car_x,0,-distance),1200)
		for old: int in chunks.keys():
			var station_changed := changed_route and old>=0 and old%20==0
			if moved_sideways or reset_world or station_changed or old < index - BEHIND or old > index + AHEAD:
				for key: Vector2i in _chunk_cells.get(old,{}):
					var kept: Array = []
					for face: Array in _patches[key]:
						if face[6] != old: kept.append(face)
					if kept.is_empty(): _patches.erase(key)
					else: _patches[key] = kept
				_chunk_cells.erase(old)
				chunks[old].free()
				chunks.erase(old)
		for next in range(index - BEHIND, index + AHEAD + 1):
			if not chunks.has(next):
				chunks[next] = _make_chunk(next, route)
		last_index = index
		last_route = route
		_sync_camp()
	var xz := Vector2(car_x,-distance)
	var minutes := game_day*1440.0+hour*60.0
	environment_sample = Weather.sample(xz,world_seed,minutes,heading)
	rain.position.x = car_x
	rain.position.z = -distance
	if _visual_seed==world_seed and absf(minutes-_visual_minute)<0.03 and xz.distance_squared_to(_visual_xz)<4.0: return
	_visual_seed = world_seed
	_visual_minute = minutes
	_visual_xz = xz
	day_cycle.sync(hour,game_day,environment_sample)
	road_material.set_shader_parameter("wetness",environment_sample.wetness)
	ambience.mix(environment_sample.forest_sound,environment_sample.wind,is_visible_in_tree())
	last_weather = environment_sample.weather
	last_game_day = game_day
	last_minute = floori(hour*60.0)
	rain.visible = environment_sample.precipitation>0.01
	rain.multimesh.visible_instance_count = roundi(rain.multimesh.instance_count*clampf(environment_sample.precipitation,0,1))
	rain.scale = Vector3(1,0.65 if environment_sample.snowfall>0.05 else 1.0,1)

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
	rng.seed = hash(Vector3i(index, 71, world_seed))

	var batches := [[], [], []]
	var corridor := 625.0
	var local_x := stream_x-node.position.x
	_terrain_mesh(node,index)
	# Every road crossing this strip lies within the navigable terrain corridor.
	var edges := graph.local_edges(Vector3(stream_x,0,-(index+0.5)*CHUNK),corridor+CHUNK,false)
	var roads := SurfaceTool.new()
	_chunk_cells[index] = {}
	var trim := SurfaceTool.new()
	trim.begin(Mesh.PRIMITIVE_TRIANGLES)
	trim.set_material(shapes[0].material)
	roads.begin(Mesh.PRIMITIVE_TRIANGLES)
	roads.set_material(road_material)
	var has_roads := false
	var junctions := {}
	var clearings: Array[Vector3] = []
	for id: String in edges:
		has_roads = _road(roads,trim,node.position,index,id,batches) or has_roads
	for id: String in edges:
		for junction: String in graph.endpoints[id]:
			var center: Vector3 = graph.nodes[junction]
			if graph.adjacency[junction].size() >= 3 and floori(-center.z/CHUNK) == index:
				junctions[junction] = true
		for stop: String in graph.edge_stops.get(id,[]):
			var point: Vector3 = graph.stops[stop]
			var at_distance := -point.z
			if not stop.begins_with("event:") and at_distance>index*CHUNK-20 and at_distance<(index+1)*CHUNK+20:
				clearings.append(point)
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
		_add_contact(lanes,index)
		var details_mesh := trim.commit()
		if details_mesh and details_mesh.get_surface_count()>0:
			var details := MeshInstance3D.new()
			details.mesh = details_mesh
			node.add_child(details)
	for junction: String in junctions:
		_fork_signs(node,batches,junction)
	const CANDIDATES := 90
	var woods := StaticBody3D.new()
	woods.collision_layer = 2
	woods.collision_mask = 0
	var trunks := CylinderShape3D.new()
	trunks.radius = 0.22
	trunks.height = 2.4
	var sector := roundi(stream_x/250.0)
	for i in 5*CANDIDATES:
		var column := sector-2+floori(i/float(CANDIDATES))
		if i%CANDIDATES==0: rng.seed = hash(Vector3i(column,index,world_seed))
		var x := column*250.0+rng.randf_range(-125,125)-node.position.x
		var z := -rng.randf_range(0.0,125.0)
		var regional := RegionSampler.terrain_sample(Vector2(node.position.x+x,node.position.z+z),world_seed)
		if rng.randf()*CANDIDATES>=float(regional.density): continue
		var biome := RegionSampler.choose_region(regional,rng.randf())
		var leaves: Color = regional.foliage
		var turf: Color = regional.ground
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
		if _in_prival(prop.x,prop.z): continue
		var in_yard := false
		for place in clearings:
			if prop.distance_squared_to(place)<19*19:
				in_yard = true
				break
		if in_yard: continue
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
		var flora: String = RegionSampler.Profiles.profile(biome).flora
		var conifer := flora in ["mixed","conifer"] and i%3!=0
		var broadleaf := flora in ["mixed","deciduous"] or (flora=="grass" and i%5==0)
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
		rng.seed = hash(Vector3i(index,93,world_seed))
		for i in rng.randi_range(1,3):
			var animal_x := rng.randf_range(8.5,20)
			if index <= 1:
				animal_x = -animal_x - 8.0
			var animal_z := rng.randf_range(-106,-20)
			if _in_prival(node.position.x+animal_x,node.position.z+animal_z): continue
			var regional := region_at(Vector2(node.position.x+animal_x,node.position.z+animal_z))
			_animal(batches, Vector3(animal_x,ground_height(node.position.x+animal_x,node.position.z+animal_z),animal_z),RegionSampler.choose_region(regional,rng.randf()))
	_display(node,batches)
	add_child(node)
	return node

func _road_width(id: String) -> float:
	return 8.7 if graph.edge_name(id) == "Трасса" else 6.8

const SHOULDER := 6.0
const CONTACT_LAYER := 4
const PATCH_CELL := 16.0
var _patches := {}
var _chunk_cells := {}

# Persist the rendered faces in a small chunk-local spatial index; physics
# uses the same ArrayMesh. At junctions select the uppermost contact.
func _sample_face(result: Dictionary, point: Vector2, tri: Array) -> void:
	var a: Vector3 = tri[0]
	var b: Vector3 = tri[1]
	var c: Vector3 = tri[2]
	var ab := Vector2(b.x-a.x,b.z-a.z)
	var bc := Vector2(c.x-b.x,c.z-b.z)
	var ca := Vector2(a.x-c.x,a.z-c.z)
	# Include shared edges and endpoints. The built-in strict triangle test
	# rejects some exact vertices, including the departure point.
	if ab.cross(point-Vector2(a.x,a.z)) < -0.0001: return
	if bc.cross(point-Vector2(b.x,b.z)) < -0.0001: return
	if ca.cross(point-Vector2(c.x,c.z)) < -0.0001: return
	var n: Vector3 = tri[3]
	var y := a.y-(n.x*(point.x-a.x)+n.z*(point.y-a.z))/n.y
	if y >= result.height:
		result["height"] = y
		result["normal"] = n
		result["edge_id"] = tri[4]
		result["bank"] = tri[5]

const ROAD_STRIPS := [[0,1],[1,2],[2,5],[5,6],[6,7]]
const QUAD_FACES := [[0,2,1],[0,3,2]]

# A restored car, book, or tripod can query a destination before the
# corresponding scene exists. Evaluate just the potentially covering spans.
func _unloaded_surface(result: Dictionary, p: Vector2) -> void:
	var center := Vector3(p.x,0,p.y)
	for edge: String in graph.local_edges(center,12,false):
		var curve: Curve3D = graph.curves[edge]
		if center.distance_squared_to(curve.get_closest_point(center)) > 144: continue
		var points := curve.get_baked_points()
		var half := _road_width(edge)*0.5
		for i in points.size()-1:
			var start := points[i]
			var end := points[i+1]
			if p.x<minf(start.x,end.x)-12 or p.x>maxf(start.x,end.x)+12: continue
			if p.y<minf(start.z,end.z)-12 or p.y>maxf(start.z,end.z)+12: continue
			var patch = _junction_span(edge,i,points)
			if patch != null:
				for tri: Array in patch: _sample_face(result,p,tri)
				continue
			var a := _cross_section(points,i,half,edge)
			var b := _cross_section(points,i+1,half,edge)
			var bank: float = (a[1]+b[1])*0.5
			for lane: Array in ROAD_STRIPS:
				var l: int = lane[0]
				var r: int = lane[1]
				var quad := [a[0][l],a[0][r],b[0][r],b[0][l]]
				for face: Array in QUAD_FACES:
					var v0: Vector3 = quad[face[0]]
					var v1: Vector3 = quad[face[1]]
					var v2: Vector3 = quad[face[2]]
					var n := (v2-v0).cross(v1-v0).normalized()
					if n.y>0.001: _sample_face(result,p,[v0,v1,v2,n,edge,bank])

func _surface(x: float,z: float) -> Dictionary:
	var result := {"height":_terrain_height(x,z)}
	var key := Vector2i(floori(x/PATCH_CELL),floori(z/PATCH_CELL))
	var point := Vector2(x,z)
	var index := floori(-z/CHUNK)
	if absf(x-stream_x)>610 or not _chunk_cells.has(index-1) or not _chunk_cells.has(index+1) or not _chunk_cells.has(index):
		_unloaded_surface(result,point)
	# Courtyards and buildings contribute their contact while their owner is loaded.
	for tri: Array in _patches.get(key,[]): _sample_face(result,point,tri)
	return result

func ground_height(x: float,z: float) -> float:
	return _surface(x,z).height

func surface_at(x: float,z: float,edge_hint := "") -> Dictionary:
	var result := _surface(x,z)
	var point := Vector3(x,0,z)
	var edge: String = result.get("edge_id","")
	result["on_road"] = not edge.is_empty()
	if edge.is_empty():
		edge = graph.nearest(point,edge_hint)
		var ix := floori(x/GRID)
		var iz := floori(z/GRID)
		var a := _grid_height(ix,iz)
		var b := _grid_height(ix+1,iz+1)
		var hx := _grid_height(ix+1,iz)
		var hz := _grid_height(ix,iz+1)
		if x/GRID-ix > z/GRID-iz:
			result["normal"] = Vector3(a-hx,GRID,hx-b).normalized()
		else:
			result["normal"] = Vector3(hz-b,GRID,a-hz).normalized()
		result["bank"] = 0.0
	result["edge_id"] = edge
	result["arc_m"] = graph.curves[edge].get_closest_offset(point)
	return result

func _add_contact(visual: MeshInstance3D, chunk := -2147483648) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = CONTACT_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	if chunk==-2147483648:
		shape.shape = visual.mesh.create_trimesh_shape()
	else:
		# Jolt quantizes each concave mesh in its own local bounds. Give road
		# triangles meeting the strip boundary a centimetre of coplanar
		# contact overlap so a ray exactly along an east-west seam hits.
		var faces := visual.mesh.get_faces()
		var origin_z: float = visual.get_parent().position.z
		var north := -(chunk+1)*CHUNK-origin_z
		var south := -chunk*CHUNK-origin_z
		for i in range(0,faces.size(),3):
			var n := (faces[i+1]-faces[i]).cross(faces[i+2]-faces[i])
			if absf(n.y)<0.00001: continue
			for j in range(i,i+3):
				var v := faces[j]
				var dz := -0.02 if absf(v.z-north)<0.0001 else (0.02 if absf(v.z-south)<0.0001 else 0.0)
				if dz!=0:
					v.y -= dz*n.z/n.y
					v.z += dz
					faces[j] = v
		var collider := ConcavePolygonShape3D.new()
		collider.set_faces(faces)
		shape.shape = collider
	body.add_child(shape)
	visual.add_child(body)

func _quad(mesh: SurfaceTool, origin: Vector3, verts: Array, color: Color, index: int, id := "", bank := 0.0, end_color := Color.TRANSPARENT, clip := false) -> bool:
	var drawn := false
	for indices: Array in QUAD_FACES:
		var a: Vector3 = verts[indices[0]]
		var b: Vector3 = verts[indices[1]]
		var c: Vector3 = verts[indices[2]]
		var normal := (c-a).cross(b-a).normalized()
		var colors := []
		var uv := []
		for corner: int in indices:
			colors.append(end_color if corner>=2 and end_color.a>0 else color)
			uv.append(Vector2(0 if corner in [0,3] else 1,0 if corner<=1 else 1))
		var face := [a,b,c,normal,id,bank,colors[0],colors[1],colors[2],false,uv]
		var faces := JunctionMesh.clip_to_chunk(face,index,CHUNK) if clip else [face]
		for part: Array in faces:
			for j in 3:
				if id.is_empty(): mesh.set_normal(normal)
				mesh.set_uv(part[10][j])
				mesh.set_color(part[6+j])
				mesh.add_vertex(part[j]-origin)
			drawn = true
			if not id.is_empty() and normal.y>0.001:
				_index_face([part[0],part[1],part[2],normal,id,bank,index],index)
	return drawn

func _index_face(tri: Array, index: int) -> void:
	var a: Vector3 = tri[0]
	var b: Vector3 = tri[1]
	var c: Vector3 = tri[2]
	var low := a.min(b).min(c)/PATCH_CELL
	var high := a.max(b).max(c)/PATCH_CELL
	for cx in range(floori(low.x),floori(high.x)+1):
		for cz in range(floori(low.z),floori(high.z)+1):
			var cell := Vector2i(cx,cz)
			if not _patches.has(cell): _patches[cell] = []
			_patches[cell].append(tri)
			_chunk_cells[index][cell] = true

func _junction_span(id: String, span: int, points: PackedVector3Array, chunk := -2147483648):
	for end in 2:
		var center := points[0 if end==0 else -1]
		if points[span].distance_squared_to(center)>350*350: continue
		var node: String = graph.endpoints[id][end]
		var count: int = graph.adjacency[node].size()
		if count<3: continue
		if not _junction_meshes.has(node) or _junction_meshes[node].spans.size()!=count:
			_junction_meshes[node] = JunctionMesh.build(self,node)
		var patch = _junction_meshes[node]
		if patch.spans[id].has(span):
			if chunk==-2147483648: return patch.spans[id][span]
			return patch.chunk_spans[id][span].get(chunk,[])
	return null

# Project all joining strips onto the through-road grade near their common node.
# Outside the throat each branch recovers its own crossfall and shoulder.
func _junction_axis(node: String) -> Vector3:
	var center: Vector3 = graph.nodes[node]
	var roads: Array = graph.adjacency[node].duplicate()
	roads.sort()
	var axis := Vector3.ZERO
	for id: String in roads:
		if id.begins_with("trunk/") or id in ["main","approach"]:
			var v := center.direction_to(_outward(node,id,8.0))
			axis += -v if axis.dot(v)<0 else v
	if axis.is_zero_approx(): axis = center.direction_to(_outward(node,roads[0],8.0))
	return axis.normalized()

func _junction_plane(node: String) -> Vector3:
	if _junction_planes.has(node): return _junction_planes[node]
	var center: Vector3 = graph.nodes[node]
	var axis := _junction_axis(node)
	var gradient := (_design_height(center+axis*4)-_design_height(center-axis*4))/8.0
	var plane := Vector3(axis.x*gradient,_design_height(center),axis.z*gradient)
	_junction_planes[node] = plane
	return plane

func _cross_section(points: PackedVector3Array, i: int, half: float, id: String) -> Array:
	var p := points[i]
	var prev := points[maxi(i-1,0)]
	var next := points[mini(i+1,points.size()-1)]
	var tangent := prev.direction_to(next)
	# Miter the meeting highway ends to a single line, including their outer shoulders.
	if (i==0 or i==points.size()-1) and (id.begins_with("trunk/") or id in ["main","approach"]):
		var junction: String = graph.endpoints[id][0 if i==0 else 1]
		if graph.adjacency[junction].size()>=3:
			var axis := _junction_axis(junction)
			tangent = -axis if axis.dot(tangent)<0 else axis
	var right := tangent.cross(Vector3.UP).normalized()
	var angle := 0.0
	if i > 0 and i+1 < points.size():
		var curvature := (p.direction_to(next)-prev.direction_to(p)).dot(right)/maxf(0.1,prev.distance_to(next)*0.5)
		var end_fade := smoothstep(8,28,minf(p.distance_to(points[0]),p.distance_to(points[-1])))
		angle = clampf(-curvature*32,-deg_to_rad(5),deg_to_rad(5))*end_fade
	right.y = tan(angle)
	p.y = _design_height(p)
	var node := ""
	var plan := points[i]
	var end := 0 if plan.distance_squared_to(points[0])<plan.distance_squared_to(points[-1]) else 1
	var center: Vector3 = points[0 if end==0 else -1]
	if plan.distance_squared_to(center)<36*36:
		var candidate: String = graph.endpoints[id][end]
		if graph.adjacency[candidate].size()>=3: node = candidate
	var plane := Vector3.ZERO if node.is_empty() else _junction_plane(node)
	var trunk := id.begins_with("trunk/") or id in ["approach","main"]
	var strip := []
	for offset: float in [-half-SHOULDER,-half-SHOULDER*0.5,-half,-0.07,0.07,half,half+SHOULDER*0.5,half+SHOULDER]:
		var v := p+right*offset
		if absf(offset)>half:
			v.y = lerpf(v.y,_terrain_height(v.x,v.z)+0.012,smoothstep(half,half+SHOULDER,absf(offset)))
		if not node.is_empty():
			var dx := v.x-center.x
			var dz := v.z-center.z
			var influence := 1.0-smoothstep(12,26,Vector2(dx,dz).length())
			var layer := (0.0 if trunk else -0.016) - (0.024 if absf(offset)>half else 0.0)
			v.y = lerpf(v.y,plane.y+plane.x*dx+plane.z*dz+layer,influence)
		strip.append(v)
	return [strip,angle]

const COVER_COLORS := {"asphalt":Color("565856"),"gravel":Color("aa967e"),"dirt":Color("927555"),"sand":Color("c0a37c")}
func _cover_color(weights: Dictionary) -> Color:
	var color := Color(0,0,0,0)
	for kind: String in weights: color += COVER_COLORS[kind]*float(weights[kind])
	return color

func _road(mesh: SurfaceTool, trim: SurfaceTool, origin: Vector3, index: int, id: String,batches: Array = []) -> bool:
	var curve: Curve3D = graph.curves[id]
	var points := curve.get_baked_points()
	var half := _road_width(id)*0.5
	var shoulder := Color("ad9f83")
	var drawn := false
	var previous := []
	for i in points.size()-1:
		var mid := (points[i]+points[i+1])*0.5
		if -mid.z < index*CHUNK-24 or -mid.z > (index+1)*CHUNK+24 or absf(mid.x-stream_x)>640:
			previous = []
			continue
		var patch = _junction_span(id,i,points,index)
		var min_z := minf(points[i].z,points[i+1].z)-half-SHOULDER
		var max_z := maxf(points[i].z,points[i+1].z)+half+SHOULDER
		if min_z > -index*CHUNK or max_z < -(index+1)*CHUNK or (patch!=null and patch.is_empty()):
			previous = []
			continue
		var clip := min_z < -(index+1)*CHUNK or max_z > -index*CHUNK
		var cover_a := road_cover_at(Vector2(points[i].x,points[i].z),id)
		var cover_b := road_cover_at(Vector2(points[i+1].x,points[i+1].z),id)
		var surface := _cover_color(cover_a)
		var surface_end := _cover_color(cover_b)
		var start := previous if not previous.is_empty() else _cross_section(points,i,half,id)
		previous = _cross_section(points,i+1,half,id)
		var a: Array = start[0]
		var b: Array = previous[0]
		var bank: float = (start[1]+previous[1])*0.5
		if not batches.is_empty() and patch == null and floori(-mid.z/CHUNK)==index and i>=4 and i+5<points.size():
			_roadside(batches,origin,id,i,half,bank,a,b)
		if patch != null:
			drawn = true
			for tri: Array in patch:
				for corner in 3:
					mesh.set_color(tri[6+corner])
					mesh.set_uv(Vector2(0.5,0.5))
					mesh.add_vertex(tri[corner]-origin)
				_index_face([tri[0],tri[1],tri[2],tri[3],id,0.0,index],index)
		else:
			for lane: Array in ROAD_STRIPS:
				var l: int = lane[0]
				var r: int = lane[1]
				drawn = _quad(mesh,origin,[a[l],a[r],b[r],b[l]],surface if l==2 else shoulder,index,id,bank,surface_end if l==2 else shoulder,clip) or drawn
			for side: int in [0,7]:
				_quad(trim,origin,[a[side],b[side],b[side]-Vector3.UP*0.55,a[side]-Vector3.UP*0.55],shoulder,index,"",0.0,Color.TRANSPARENT,clip)
		if float(cover_a.get("asphalt",0.0))>0.01 and i%3==1:
			var lift := Vector3.UP*0.012
			var marks := [a[3].lerp(b[3],0.25),a[4].lerp(b[4],0.25),a[4].lerp(b[4],0.75),a[3].lerp(b[3],0.75)]
			var complete := true
			var uncut = _junction_span(id,i,points) if patch!=null else null
			for j in 4:
				var v: Vector3 = marks[j]
				if patch != null:
					var contact := {"height":-INF}
					for tri: Array in uncut:
						if not tri[9]: _sample_face(contact,Vector2(v.x,v.z),tri)
					if not is_finite(contact.height):
						complete = false
						break
					v.y = contact.height
				marks[j] = v+lift
			var wear := 0.72 + 0.28 * float(posmod(hash(Vector3i(world_seed,id.hash(),floori(i/5.0))),101))/100.0
			var paint := surface.lerp(Color("e5cf93"),float(cover_a.get("asphalt",0.0))*wear)
			if complete:
				_quad(trim,origin,marks,paint,index,"",0.0,Color.TRANSPARENT,clip)
	return drawn

# Shoulder points already carry the bank and height of this road segment.
func _roadside(batches: Array, origin: Vector3, id: String, span: int, half: float, bank: float, a: Array, b: Array) -> void:
	var highway := half>4
	var period := 6 if highway else 15
	var rail := absf(bank)>deg_to_rad(3.0) or id.ends_with("/river")
	if not rail and posmod(span+id.hash()+world_seed,period)!=0: return
	var side := 1 if bank>0 else 6
	var base: Vector3 = (a[side]+b[side])*0.5
	if _in_prival(base.x,base.z): return
	var flat := Vector3(base.x,0,base.z)
	for stop: String in graph.edge_stops.get(id,[]):
		if flat.distance_squared_to(graph.stops[stop])<24*24: return
	for other: String in graph.local_edges(flat,12,false):
		if other == id: continue
		var curve: Curve3D = graph.curves[other]
		if flat.distance_to(curve.get_closest_point(flat))<_road_width(other)*.5+4: return
	if rail:
		var delta: Vector3 = b[side]-a[side]
		var beam := Basis.looking_at(delta.normalized(),Vector3.UP).scaled_local(Vector3(.14,.28,delta.length()+.04))
		batches[0].append([Transform3D(beam,base-origin+Vector3.UP*.88),Color("939da0")])
	var paint := Color("dedbc9") if highway or rail else Color("8c735a")
	_put(batches,0,base-origin+Vector3.UP*.48,Vector3(.15,.96,.15),paint)
	if rail: return
	_put(batches,0,base-origin+Vector3.UP*.78,Vector3(.16,.15,.16),Color("ba613e"))
	# Small groups stay on the outer gravel verge below a driver's sight line.
	var verge: Vector3 = (a[0 if side==1 else 7]+b[0 if side==1 else 7])*.5
	var region := RegionSampler.terrain_sample(Vector2(verge.x,verge.z),world_seed)
	var roll := float(posmod(hash(Vector3i(world_seed,span,id.hash())),1000))/1000.0
	var flora: String = RegionSampler.Profiles.profile(RegionSampler.choose_region(region,roll)).flora
	var tuft := .65 if flora=="reeds" else (.16 if flora=="scrub" else .28)
	var tangent: Vector3 = a[side].direction_to(b[side])
	for i in 3:
		var pos := verge-origin+tangent*(i-1)*.43
		_put(batches,1,pos+Vector3.UP*tuft*.5,Vector3(.23,tuft,.19),region.foliage,roll*TAU)
		if flora in ["grass","deciduous"] and roll>.45:
			_put(batches,2,pos+Vector3.UP*tuft,Vector3(.11,.065,.09),Color("edc87e"))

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
	var center: Vector3 = graph.stops[id]
	var road: Curve3D = graph.curves[graph.stop_edge(id)]
	var out := center-road.get_closest_point(center)
	out.y = 0
	if out.is_zero_approx(): out = Vector3.RIGHT
	var site = StopSite.create(self,node,p)
	site.rotation.y = atan2(-out.z,out.x)
	if id.begins_with("lookout:"):
		var mast: Vector3 = p+site.basis*Vector3(8,0,9)
		_put(b,0,mast+Vector3.UP*3.3,Vector3(0.18,6.6,0.18),Color("8b938b"))
		for i in 4:
			var ring := 0.84-0.13*i
			var color := Color("bd553b") if i%2 == 0 else Color("f6dcad")
			_put(b,2,mast+site.basis.x*(0.25+i*0.41)+Vector3.UP*(6.4-0.11*i),Vector3(0.72,ring,ring),color)
	site.shelter(id)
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
	if not prival_enabled or trip.prival_act.get("cargo",false):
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
		_block(node,tent,Vector3(2,2.5,2),"tent")
		_put(b,0,tent+Vector3(0,-1.15,1.4),Vector3(.85,.2,1.4),Color("6d8984"))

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
	if action in ["fire", "pump"]:
		preload("res://scripts/world/lighting/practical_lights.gd").attach(body, action)
	return body

func _animal(b: Array, p: Vector3, biome: int) -> void:
	var species: String = RegionSampler.Profiles.profile(biome).fauna
	var large := species=="deer"
	var size := 1.0 if large else 0.53
	var coat := Color("a18165") if large else Color("be7950")
	if species=="heron":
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
		rain_time = fposmod(rain_time + delta * (2.1 if environment_sample.get("snowfall",0.0)>0.05 else 9.0), 3.0)
		rain.position.y = ground_height(rain.position.x,rain.position.z)-rain_time
