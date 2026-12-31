extends "res://scripts/world/chunk_geometry.gd"

const Practical := preload("res://scripts/world/lighting/practical_lights.gd")
const Geometry := preload("res://scripts/world/chunk_geometry.gd")
const Wildlife := preload("res://scripts/world/wildlife.gd")
const RoadLife := preload("res://scripts/world/road_life.gd")
const RoadTasks := preload("res://scripts/world/road_tasks.gd")
const HorizonBand := preload("res://scripts/world/horizon_band.gd")
const StopSite := preload("res://scripts/station/stop_site.gd")
const CompactPost := preload("res://scripts/station/compact_post.gd")
const RestSite := preload("res://scripts/world/rest_site.gd")
const Signals := preload("res://scripts/story/signal_site.gd")
const RoadLights := preload("res://scripts/story/northern_lights.gd")
var _signal_route := false
var _signals := RoadLights.new()
var trip
var _car: Node3D
var _party := preload("res://scripts/world/route_party.gd").new()
var walker_xz := Vector2.INF
var walker_visibility := 0.0
signal wildlife_hit(spawn: Vector3, point: Vector3, velocity: Vector3, strength: float)
signal wildlife_sound(point: Vector3, strength: float)

func replay_wildlife_hit(spawn: Vector3, point: Vector3, velocity: Vector3, strength: float) -> void:
	if not is_instance_valid(_car) or not _car.passenger_view: return
	_car.wildlife_impact(strength,0,0)
	wildlife_sound.emit(point,strength)
	# Spawn position is stable across stream timing and animation phases.
	for animal in get_tree().get_nodes_in_group("roadward_wildlife"):
		if animal.world != self: continue
		if animal.get_parent().to_global(animal.origin).distance_squared_to(spawn)<.01:
			animal.begin_impact(point,velocity)
			break

func bind_car(car: Node3D) -> void:
	_car = car

func configure(seed_value: int, unbounded: bool, legacy_stations := {}) -> void:
	super.configure(seed_value,unbounded,legacy_stations)
	_sync_posts()

func _sync_posts() -> void:
	var compact: bool = trip != null and trip.compact_posts
	var active: bool = trip != null and not trip.north.is_empty()
	if active!=_signal_route:
		_signal_route = active
		# Keep the clerk who just stamped the waybill alive until the driver
		# leaves. A late-joining client can already be beside a signal.
		if last_index>=37: last_route = -2147483648
	if active and trip.north.phase=="after":
		endless = true
		graph.endless = true
	if graph.compact_posts != compact:
		graph.compact_posts = compact
		last_route = -2147483648
	if last_route == -2147483648: _client_next_stream_ms = 0

func set_prival(value: bool) -> void:
	if value != prival_enabled:
		prival_enabled = value
		last_route = -2147483648

func refresh_pickups() -> void:
	for item in get_tree().get_nodes_in_group("roadward_pickups"):
		if is_ancestor_of(item): item.sync(trip)

const Weather := preload("res://scripts/world/environment_state.gd")
var chunks := {}
var shapes: Array[Mesh] = []
var earth_material := StandardMaterial3D.new()
var _north_band := HorizonBand.new()
var _south_band := HorizonBand.new()
var _band_dirty := false
var sun := DirectionalLight3D.new()
var atmosphere := Environment.new()
var ambience := preload("res://scripts/world/region_ambience.gd").new()
var road_material := ShaderMaterial.new()
var plant_material := ShaderMaterial.new()
var rooted_material := ShaderMaterial.new()
var _pole_material := ShaderMaterial.new()
var day_cycle := preload("res://scripts/world/lighting/day_cycle.gd").new()
var last_game_day := -1
var rain := MultiMeshInstance3D.new()
var last_weather := ""
var last_minute := -1
var rain_time := 0.0
var rain_shelter := 0.0
var environment_sample := {}
var _visual_xz := Vector2.INF
var _visual_minute := -INF
var _visual_seed := -1
var camp: Node3D
var camp_distance := -1.0
var camp_route := 0
var camp_workshop := false
var camp_garden := false

func _ready() -> void:
	_builder = Geometry.new()
	_trunk_shape.radius = 0.22
	_trunk_shape.height = 2.4
	_pole_shape.radius = .145
	_pole_shape.height = 7.0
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
	Models.append(shapes,_builder._line)
	_pole_material.shader = preload("res://scripts/world/painted_wood.gdshader")
	var env := WorldEnvironment.new()
	env.environment = atmosphere
	add_child(env)
	env.add_child(_signals)
	for band in [_north_band,_south_band]:
		band.material_override = earth_material
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		env.add_child(band)
	add_child(sun)
	env.add_child(day_cycle)
	env.add_child(ambience)
	road_material.shader = preload("res://scripts/world/road_surface.gdshader")
	plant_material.shader = preload("res://scripts/world/foliage.gdshader")
	rooted_material.shader = plant_material.shader
	rooted_material.set_shader_parameter("rooted",true)
	day_cycle.setup(atmosphere, sun)
	_build_rain()
	update_world(0, 0, 9)
	Practical.warm_up(self)


signal chunk_ready(key: Vector2i, timings: Dictionary)

@export var max_chunks_per_frame := 2
@export var stream_budget_usec := 4000
var stream_peak_usec := 0
var stream_over_budget := 0
var _builder: Geometry
var _job := -1
var _requested := {}
var _active := {}
var _pending: Array[Vector2i] = []
var _building: Array = []
var _pool := {}
var _frame := -1
var _added := 0
var _spent := 0
var _assembly := Callable()
var _assembly_frame := -1
var _assembling: Node3D
var _north := true
var _async := false
var _client_next_stream_ms := 0
var _trunk_shape := CylinderShape3D.new()
var _pole_shape := CylinderShape3D.new()

func _exit_tree() -> void:
	_party.clear()
	_finish_job(false)
	if _assembling: _assembling.free()
	_assembly = Callable()
	if is_instance_valid(_builder): _builder.free()
	for bucket: Array in _pool.values():
		for node: Node in bucket: node.free()
	_pool.clear()

func _recycle(node: Node, type: String) -> void:
	if not _pool.has(type): _pool[type] = []
	if _pool[type].size()>=12: return
	node.get_parent().remove_child(node)
	_pool[type].append(node)

func _take(type: String):
	if _pool.has(type) and not _pool[type].is_empty(): return _pool[type].pop_back()
	match type:
		"batch": return MultiMeshInstance3D.new()
		"lamp": return OmniLight3D.new()
		"contact": return StaticBody3D.new()
	return Node3D.new()

func _remove_chunk(index: int) -> void:
	if not chunks.has(index): return
	for key: Vector2i in _chunk_cells.get(index,{}):
		var kept: Array = []
		for face: Array in _patches[key]:
			if face[6] != index: kept.append(face)
		if kept.is_empty(): _patches.erase(key)
		else: _patches[key] = kept
	_chunk_cells.erase(index)
	var old: Node3D = chunks[index]
	_active.erase(old.get_meta("key"))
	chunks.erase(index)
	_band_dirty = true
	for part in old.get_children():
		if part is MultiMeshInstance3D:
			part.multimesh = null
			_recycle(part,"batch")
		elif part is OmniLight3D:
			_recycle(part,"lamp")
		elif part is MeshInstance3D and part.get_child_count() and part.get_child(0).has_meta("contact"):
			var body := part.get_child(0)
			body.get_child(0).shape = null
			_recycle(body,"contact")
	if old == _assembling:
		_assembly = Callable()
		_assembling = null
	else:
		remove_child(old)
	old.free()

func update_world(distance: float, route: int, hour: float, car_x := 0.0, game_day := 0, heading := Vector2.UP) -> void:
	_client_next_stream_ms = 0
	_environment(distance,hour,car_x,game_day,heading)
	_schedule(distance,route,car_x,heading,false)

func stream_world(distance: float, route: int, hour: float, car_x := 0.0, game_day := 0, heading := Vector2.UP) -> void:
	_environment(distance,hour,car_x,game_day,heading)
	_schedule(distance,route,car_x,heading,true)
	_pump_stream()

# The client renders the filtered vehicle pose. Update weather and keep the
# outstanding worker moving between requests. A turn in place must not swap
# the whole north/south preload corridor every time heading.y crosses zero.
func stream_client(distance: float, route: int, hour: float, car_x := 0.0, game_day := 0, heading := Vector2.UP) -> void:
	_environment(distance,hour,car_x,game_day,heading)
	_sync_posts()
	var now := Time.get_ticks_msec()
	if now >= _client_next_stream_ms and (floori(distance/CHUNK)!=last_index or snappedf(car_x,250)!=stream_x or route!=last_route):
		_client_next_stream_ms = now+250
		_schedule(distance,route,car_x,heading,true)
	_pump_stream()

func _schedule(distance: float, route: int, car_x: float, heading: Vector2, background: bool) -> void:
	_sync_posts()
	var index := floori(distance / CHUNK)
	var band := snappedf(car_x,250)
	var north := heading.y<=0
	if index==last_index and route==last_route and band==stream_x and north==_north and background==_async: return
	var reset := last_route==-2147483648
	if not background: _finish_job(false)
	_async = background
	_north = north
	last_route = route
	last_index = index
	stream_x = band
	var observer := Vector2(car_x,-distance)
	if reset or observer.distance_squared_to(_terrain_cache_origin)>1500*1500 or _heights.size()>35000:
		_heights.clear()
		_terrain_regions.clear()
		_stop_pads.clear()
		_lakes.clear()
		_stations.clear()
		_junction_planes.clear()
		_terrain_cache_origin = observer
	graph.local_edges(Vector3(car_x,0,-distance),1200)
	_requested.clear()
	_pending.clear()
	for delta: int in [0,1,2,-1,3,4,-2]:
		var next := index+(delta if north or not background else -delta)
		var key := Vector2i(roundi(band/250),next)
		var spec := [key,world_seed,endless,prival_enabled,background and delta>2,route if next%20==0 else 0,graph.compact_posts]
		_requested[key] = spec
		if (reset or _active.get(key,[])!=spec) and _building!=spec: _pending.append(key)
	for old: int in chunks.keys():
		if reset or not _requested.has(Vector2i(roundi(band/250),old)): _remove_chunk(old)
	if _assembling:
		var key: Vector2i = _assembling.get_meta("key")
		if _active.get(key)!=_requested.get(key): _remove_chunk(key.y)
	if not background:
		while _assembly.is_valid(): _resume_assembly()
		for key in _pending:
			_builder.prepare(key,world_seed,endless,prival_enabled,false)
			_install(_requested[key])
		_pending.clear()
	_sync_camp()

func streaming() -> bool:
	return _job!=-1 or _assembly.is_valid() or not _pending.is_empty()

func _finish_job(install: bool) -> void:
	if _job==-1: return
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	if install and _requested.get(_building[0],[])==_building:
		_install(_building)
		_added += 1
		_sync_camp()
	_building = []

func _defer_assembly(node: Node3D, next: Callable) -> void:
	_assembling = node
	_assembly = next
	_assembly_frame = _frame

func _resume_assembly() -> void:
	var step := _assembly
	_assembly = Callable()
	_assembling = null
	step.call()

func _pump_stream() -> void:
	if not _async or not streaming(): return
	if Engine.get_process_frames()!=_frame:
		_frame = Engine.get_process_frames()
		_spent = 0
		_added = 0
	if _spent>=stream_budget_usec or _added>=max_chunks_per_frame: return
	var start := Time.get_ticks_usec()
	if _assembly.is_valid():
		if _assembly_frame == _frame: return
		_resume_assembly()
	elif _job!=-1 and WorkerThreadPool.is_task_completed(_job):
		_finish_job(true)
	if _job==-1 and not _pending.is_empty():
		var key: Vector2i = _pending.pop_front()
		_building = _requested[key]
		_job = WorkerThreadPool.add_task(_builder.prepare.bind(key,world_seed,endless,prival_enabled,_building[4]),false,"Roadward terrain")
	_spent += Time.get_ticks_usec()-start
	stream_peak_usec = maxi(stream_peak_usec,_spent)
	if _spent>stream_budget_usec: stream_over_budget += 1

func _mesh(node: Node3D, arrays: Array, mat: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	visual.mesh = mesh
	visual.layers |= Practical.SCENERY
	visual.material_override = mat
	node.add_child(visual)
	return visual

func _install(spec: Array) -> void:
	var start := Time.get_ticks_usec()
	var packet := _builder.prepared
	var key: Vector2i = packet.key
	var index := key.y
	_remove_chunk(index)
	for cell: Vector2i in packet.patches:
		if not _patches.has(cell): _patches[cell] = []
		_patches[cell].append_array(packet.patches[cell])
	_chunk_cells[index] = packet.cells.duplicate()
	for junction: String in packet.junctions:
		if _builder._junction_meshes.has(junction):
			if _junction_meshes.size()>=48: _junction_meshes.erase(_junction_meshes.keys()[0])
			_junction_meshes[junction] = _builder._junction_meshes[junction]
	var node := Node3D.new()
	node.set_meta("key",key)
	node.position = packet.origin
	var land := _mesh(node,packet.land[0],earth_material)
	HorizonBand.remember(node,packet.land[0])
	if packet.land[1]:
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
	var lanes: MeshInstance3D
	if not packet.road.is_empty(): lanes = _mesh(node,packet.road,road_material)
	if not packet.trim.is_empty() and packet.trim[Mesh.ARRAY_VERTEX]!=null: _mesh(node,packet.trim,shapes[0].material)
	var contacts := Time.get_ticks_usec()
	if not packet.far:
		Gallery.add_collision(node,packet.batches[0])
		_add_contact(land,packet.land_faces)
		if lanes: _add_contact(lanes,packet.lane_faces)
		if not packet.trunks.is_empty() or not packet.line[0].is_empty():
			var woods := StaticBody3D.new()
			woods.collision_layer = 2
			woods.collision_mask = 0
			for trunk: Vector3 in packet.trunks:
				var owner_id := woods.create_shape_owner(woods)
				woods.shape_owner_add_shape(owner_id,_trunk_shape)
				woods.shape_owner_set_transform(owner_id,Transform3D(Basis.IDENTITY,trunk))
			for pole: Array in packet.line[0]:
				var owner_id := woods.create_shape_owner(woods)
				woods.shape_owner_add_shape(owner_id,_pole_shape)
				woods.shape_owner_set_transform(owner_id,(pole[0] as Transform3D).translated(Vector3.UP*3.5))
			node.add_child(woods)
	packet.timings.collision = Time.get_ticks_usec()-contacts
	for loc: Vector3 in packet.lamps:
		var lamp: OmniLight3D = _take("lamp")
		lamp.set_meta(&"roadside",true)
		lamp.light_cull_mask = Practical.SCENERY
		lamp.visible = false
		lamp.position = loc
		lamp.light_color = Color("ffdfa2")
		lamp.light_energy = 1.65
		lamp.omni_range = 10
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 24
		lamp.distance_fade_length = 6
		node.add_child(lamp)
	for board: Array in packet.posters:
		var signboard := Label3D.new()
		signboard.position = board[0]
		signboard.rotation.y = board[1]
		signboard.text = tr(board[2])
		signboard.pixel_size = .008
		signboard.font_size = 34
		node.add_child(signboard)
	packet.timings.geometry = Time.get_ticks_usec()-start
	chunks[index] = node
	_active[key] = spec
	var split: bool = _async and not packet.far and abs(index-last_index)>=2
	if split:
		_defer_assembly(node,_populate.bind(node,packet,true))
	else:
		_populate(node,packet,false)

func _populate(node: Node3D, packet: Dictionary, split: bool) -> void:
	var index: int = packet.key.y
	var batches: Array = packet.batches
	var rng := RandomNumberGenerator.new()
	var local_x := stream_x-node.position.x
	var corridor := 625.0
	var route := last_route
	var stop_start := Time.get_ticks_usec()
	var steps: Array[Callable] = []
	for stop: String in packet.stops:
		if packet.far: continue
		var point: Vector3 = graph.stops[stop]
		point.y = ground_height(point.x,point.z)
		if stop == camp_id(): _story_camp(node,batches,rng)
		elif stop.begins_with("event:"): _encounter(node,batches,stop,point-node.position,rng)
		elif stop.begins_with("rest:"):
			var rest := RestSite.new()
			rest.build(self,node,stop,point-node.position)
		else: _shelter(node,batches,stop,point-node.position,steps)
	if not packet.far:
		for junction: String in packet.junctions: _fork_signs(node,batches,junction)
	if not packet.far and index >= 0 and index % 20 == 0 and absf(local_x) < corridor:
		var number := floori(index / 20.0)
		var layout := station_transform(number)
		var anchor := layout.origin
		anchor.y = ground_height(anchor.x,anchor.z)
		if graph.compact_station(route,number):
			var post := CompactPost.new()
			post.world = self
			post.transform = Transform3D(layout.basis,anchor-node.position)
			node.add_child(post)
			post.queue_post(steps,route,number)
		else:
			var site = StopSite.create(self,node,anchor-node.position)
			site.basis = layout.basis
			site.queue_landmark(steps,graph.station_name(route,number),route,number)
		if _signal_route and Signals.belongs(number,trip.north):
			var signal_site := Signals.new()
			signal_site.name = "SignalSite"
			signal_site.world = self
			signal_site.transform = Transform3D(layout.basis,anchor-node.position)
			node.add_child(signal_site)
			signal_site.queue_signal(steps,number)
	packet.timings.sites = 0
	_build_sites(node,packet,split,steps,stop_start)

func _build_sites(node: Node3D, packet: Dictionary, split: bool, steps: Array[Callable], start := 0) -> void:
	var did_work := start != 0
	if not did_work: start = Time.get_ticks_usec()
	while not steps.is_empty():
		if did_work and split and _async and _spent+Time.get_ticks_usec()-start>=stream_budget_usec:
			packet.timings.sites += Time.get_ticks_usec()-start
			_defer_assembly(node,_build_sites.bind(node,packet,split,steps))
			return
		var step: Callable = steps.pop_front()
		step.call()
		did_work = true
	var elapsed := Time.get_ticks_usec()-start
	packet.timings.sites += elapsed
	if split and _async and _spent+elapsed>=stream_budget_usec:
		_defer_assembly(node,_spawn_animals.bind(node,packet,split))
	else:
		_spawn_animals(node,packet,split)

func _spawn_animals(node: Node3D, packet: Dictionary, split: bool) -> void:
	var animals_start := Time.get_ticks_usec()
	var index: int = packet.key.y
	var rng := RandomNumberGenerator.new()
	var local_x := stream_x-node.position.x
	var corridor := 625.0
	if not packet.far and index >= 0 and absf(local_x)<corridor:
		rng.seed = Stable.of(Vector3i(index,93,world_seed))
		for i in rng.randi_range(1,3):
			var animal_x := rng.randf_range(8.5,20)
			if index <= 1:
				animal_x = -animal_x - 8.0
			var animal_z := rng.randf_range(-106,-20)
			if _in_prival(node.position.x+animal_x,node.position.z+animal_z): continue
			var regional := region_at(Vector2(node.position.x+animal_x,node.position.z+animal_z))
			var point := Vector3(animal_x,ground_height(node.position.x+animal_x,node.position.z+animal_z),animal_z)
			Wildlife.spawn(self,node,point,RegionSampler.choose_region(regional,rng.randf()),rng.randi())
	packet.timings.animals = Time.get_ticks_usec()-animals_start
	if split and _async:
		_defer_assembly(node,_mount.bind(node,packet))
	else:
		_mount(node,packet)

func _mount(node: Node3D, packet: Dictionary) -> void:
	var mount_start := Time.get_ticks_usec()
	_display(node,packet.batches)
	_display(node,packet.plants,plant_material)
	_display(node,packet.line,null,Models.POLE)
	add_child(node)
	_band_dirty = true
	packet.timings.mount = Time.get_ticks_usec()-mount_start

	var costs: Dictionary = packet.timings
	costs.scene = costs.geometry + costs.sites + costs.animals + costs.mount
	chunk_ready.emit(packet.key,costs)


func _environment(distance: float, hour: float, car_x: float, game_day: int, heading: Vector2) -> void:
	var xz := Vector2(car_x,-distance)
	var minutes := game_day*1440.0+hour*60.0
	environment_sample = Weather.sample(xz,world_seed,minutes,heading)
	rain.position.x = car_x
	rain.position.z = -distance
	if last_game_day==game_day and _visual_seed==world_seed and absf(minutes-_visual_minute)<0.03 and xz.distance_squared_to(_visual_xz)<4.0: return
	_visual_seed = world_seed
	_visual_minute = minutes
	_visual_xz = xz
	day_cycle.sync(hour,game_day,environment_sample)
	road_material.set_shader_parameter("wetness",environment_sample.wetness)
	var daylight := smoothstep(-.05,.08,sun.basis.z.y)
	var season := RegionSampler.Profiles.seasons(game_day+hour/24.0)
	for material in [plant_material,rooted_material]:
		material.set_shader_parameter("seasons",season)
		material.set_shader_parameter("daylight",daylight)
	ambience.sync(environment_sample,daylight,is_visible_in_tree())
	last_weather = environment_sample.weather
	last_game_day = game_day
	last_minute = floori(hour*60.0)
	var amount := clampf(environment_sample.precipitation*(1.0-rain_shelter),0,1)
	rain.visible = amount>0.01
	rain.multimesh.visible_instance_count = roundi(rain.multimesh.instance_count*amount)
	rain.scale = Vector3(1,0.65 if environment_sample.snowfall>0.05 else 1.0,1)

# Each shape uses a single draw batch per chunk; scenery stores no per-prop nodes.
func _batch(mesh: Mesh, entries: Array, seasonal := false) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = seasonal
	batch.mesh = mesh
	batch.instance_count = entries.size()
	for i in entries.size():
		batch.set_instance_transform(i, entries[i][0])
		batch.set_instance_color(i, entries[i][1])
		if seasonal: batch.set_instance_custom_data(i,entries[i][2])
	return batch

func _add_contact(visual: MeshInstance3D, faces: PackedVector3Array) -> void:
	var body: StaticBody3D = _take("contact")
	body.set_meta("contact",true)
	body.collision_layer = CONTACT_LAYER
	body.collision_mask = 0
	var shape: CollisionShape3D = body.get_child(0) if body.get_child_count() else CollisionShape3D.new()
	var collider := ConcavePolygonShape3D.new()
	collider.set_faces(faces)
	shape.shape = collider
	if not shape.get_parent(): body.add_child(shape)
	visual.add_child(body)

func _fork_signs(node: Node3D,b: Array,junction: String) -> void:
	var center: Vector3 = graph.nodes[junction]
	if absf(center.x-stream_x)>570: return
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
		var details := graph.branch_info(exit_id,junction,last_route)
		var distance := tr("%d м") % roundi(details.meters) if details.meters<1000 else tr("%.1f км") % (details.meters/1000.0)
		lines.append("%s  %s  %s · %s" % [arrow,tr(details.name),distance,tr(details.hint)])
	var board_height := maxf(1.35,lines.size()*.48+.20)
	_put(b,0,p-Vector3.UP*1.18+forward*.13,Vector3(.16,2.45,.14),Color("846646"),yaw)
	_put(b,0,p,Vector3(4.7,board_height,0.14),Color("315e56"),yaw)
	var label := Label3D.new()
	label.double_sided = false
	label.position = p-forward*0.09
	label.rotation.y = yaw
	label.text = "\n".join(lines)
	label.font_size = 46
	var widest := 1.0
	for line in lines:
		widest = maxf(widest,ThemeDB.fallback_font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,label.font_size).x)
	label.pixel_size = minf(.007,4.4/widest)
	label.outline_size = 0
	node.add_child(label)

func _encounter(node: Node3D,b: Array,id: String,p: Vector3,_rng: RandomNumberGenerator) -> void:
	RoadLife.restore_event(trip,id)
	if trip and trip.events_done.has(id): return
	var site = StopSite.create(self,node,p)
	var event := RoadLife.dress(site,id,trip)
	var target: StaticBody3D
	match id.get_slice(":",1):
		"crossing":
			var region := region_at(Vector2(node.position.x+p.x,node.position.z+p.z))
			var kind := str(event.id) if event else "deer"
			if kind in ["pups","lost_dog"]: kind = "dog"
			if kind == "flock": kind = "sheep"
			if kind not in Wildlife.SPECIES: kind = "deer"
			Wildlife.spawn(self,node,p,region.id,Stable.of(id),kind)
			_put(b,0,p+Vector3.UP*0.75,Vector3(0.1,1.5,0.1),Color("#735846"))
			_put(b,0,p+Vector3.UP*1.35,Vector3(0.73,0.60,0.09),Color("#b8643b"))
			target = _block(node,p+Vector3.UP*0.9,Vector3(0.8,1.8,0.8),"encounter")
		"barter":
			target = site.resident(Vector3.ZERO,"encounter",PackedVector3Array([Vector3(0,0,-1.7),Vector3(-1,0,-0.5)]),Color("ae7d57"))
			_put(b,1,p+Vector3(1.4,0.45,0),Vector3(0.7,0.9,0.7),Color("e68847"))
		"breakdown":
			var chassis := p+Vector3(2.4,0.65,0)
			if event and event.id==&"abandoned_van":
				target = _block(node,chassis+Vector3.UP*.43,Vector3(1.76,1.96,3.8),"encounter")
				preload("res://scripts/items/siphon.gd").mark(self,b,target,chassis+Vector3(-.87,.22,.71))
				_put(b,0,chassis+Vector3(0,1.02,.52),Vector3(1.72,1.4,2.82),Color("9b7557"))
				_put(b,0,chassis+Vector3(-.875,.6,1),Vector3(.035,.31,.43),Color("eae0ca"))
			else:
				target = site.resident(Vector3.ZERO,"encounter",PackedVector3Array([Vector3(0,0,2.4),Vector3(2.4,0,2.5)]),Color("638b90"))
			_put(b,0,chassis,Vector3(1.7,0.65,3.8),Color("9b7557"))
			_put(b,0,chassis+Vector3.UP*0.62,Vector3(1.5,0.8,1.8),Color("687a77"))
			for x in [-0.85,0.85]:
				for z in [-1.15,1.15]:
					_put(b,2,chassis+Vector3(x,-0.28,z),Vector3(0.35,0.68,0.68),Color("343937"))
	if target: target.set_meta("stop_id",id)
	site.finish()

func _shelter(node: Node3D,b: Array,id: String,p: Vector3,steps: Array[Callable]) -> void:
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
	site.queue_shelter(steps,id)
	_put(b,0,p+Vector3.UP*0.82,Vector3(0.28,1.64,0.30),Color("785b46"))
	_put(b,0,p+Vector3.UP*1.35,Vector3(1.35,0.72,0.7),Color("496e6c"))
	_put(b,0,p+Vector3.UP*1.78,Vector3(1.62,0.15,0.94),Color("a96e49"))
	var body := _block(node,p+Vector3.UP*1.25,Vector3(1.45,1.1,0.83),"visit_stop")
	body.set_meta("stop_id",id)
	var label := Label3D.new()
	label.position = p+Vector3.UP*2.1
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.text = tr(graph.stop_name(id))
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

func _display(node: Node3D, batches: Array, material: ShaderMaterial = null, offset := 0) -> void:
	for i in batches.size():
		if batches[i].is_empty():
			continue
		var inst: MultiMeshInstance3D = _take("batch")
		var shape := i+offset
		inst.layers |= Practical.SCENERY
		inst.material_override = material
		# The GLB importer builds simplified meshes. Keep the nearest strip
		# detailed, then switch the more distant stands before the horizon.
		inst.lod_bias = 1.0
		if shape in [Models.PINE,Models.BUSH,Models.SCRUB]:
			inst.material_override = rooted_material
			inst.lod_bias = .18
		if shape==Models.POLE: inst.material_override = _pole_material
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if shape==Models.WIRE else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		inst.multimesh = _batch(shapes[shape],batches[i],material!=null)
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
		Practical.attach(body, action)
	return body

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
	_pump_stream()
	if trip and is_instance_valid(_car): _party.sync(self,_car)
	_signals.sync(self,_car)
	if _band_dirty:
		_band_dirty = false
		var first: Node3D
		var last: Node3D
		for index: int in chunks:
			var chunk: Node3D = chunks[index]
			if not chunk.is_inside_tree(): continue
			if first==null or chunk.position.z<first.position.z: first = chunk
			if last==null or chunk.position.z>last.position.z: last = chunk
		_north_band.sync(first,true,world_seed)
		_south_band.sync(last,false,world_seed)
	if rain.visible:
		rain_time = fposmod(rain_time + delta * (2.1 if environment_sample.get("snowfall",0.0)>0.05 else 9.0), 3.0)
		rain.position.y = ground_height(rain.position.x,rain.position.z)-rain_time
