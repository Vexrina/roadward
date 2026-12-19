extends Node3D

var stations := PackedVector3Array()
var site_world
var shift_offset := 0
var phase := 0.0
var arms: Array[Node3D] = []
var legs: Array[Node3D] = []
var agent: NavigationAgent3D
var scheduled := Vector3.ZERO
var assigned := false
var speaking := false
var distant_tick := 0.0

func use_navigation() -> void:
	agent = NavigationAgent3D.new()
	agent.radius = 0.32
	agent.path_desired_distance = 0.4
	agent.target_desired_distance = 0.1
	agent.max_speed = 1.65
	add_child(agent)

func patrol_navigation() -> void:
	var bounds := AABB(stations[0],Vector3.ZERO)
	for point in stations: bounds = bounds.expand(point)
	bounds = bounds.grow(0.35)
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([
		Vector3(bounds.position.x,0,bounds.position.z),Vector3(bounds.end.x,0,bounds.position.z),
		Vector3(bounds.end.x,0,bounds.end.z),Vector3(bounds.position.x,0,bounds.end.z)])
	mesh.add_polygon(PackedInt32Array([0,1,2,3]))
	var region := NavigationRegion3D.new()
	region.navigation_mesh = mesh
	get_parent().add_child(region)
	use_navigation()

func follow_schedule(target: Vector3, preview := false) -> void:
	var far := _distance_squared()>120.0*120.0
	if not assigned or far or preview:
		position = target
	scheduled = target
	assigned = true

func _distance_squared() -> float:
	var camera := get_viewport().get_camera_3d()
	return global_position.distance_squared_to(camera.global_position) if camera else 0.0

func _patrol(absolute_hour: float, distant: bool) -> Vector3:
	var shift := floori((absolute_hour-5.0)/6.0)+shift_offset
	var duty := posmod(shift,stations.size())
	var within := fposmod(absolute_hour-5.0,6.0)
	var next := (duty+1)%stations.size()
	var cycle := within*90.0 if distant else phase/8.0
	var walk := lerpf(0.5-0.5*cos(TAU*cycle),1.0,smoothstep(5.9,6.0,within))
	return stations[duty].lerp(stations[next],walk)

func _physics_process(dt: float) -> void:
	distant_tick -= dt
	if distant_tick>0: return
	var nearby := _distance_squared()
	var far := nearby>120.0*120.0
	if far: distant_tick = 0.2
	if site_world and site_world.trip and stations.size()>1:
		var now: float = site_world.trip.absolute_minutes()/60.0
		scheduled = _patrol(now,far)
		if not assigned or far: position = scheduled
		assigned = true
	elif not assigned and stations.size()>1:
		var now := Time.get_ticks_msec()/120000.0
		scheduled = _patrol(now,far)
		if far: position = scheduled
	if far: return
	var camera := get_viewport().get_camera_3d()
	speaking = camera!=null and nearby<=3.9*3.9
	phase += dt
	var walking := not speaking and position.distance_squared_to(scheduled)>0.0001
	if walking:
		var target := scheduled
		if agent and position.distance_to(target)>0.65 and NavigationServer3D.map_get_iteration_id(agent.get_navigation_map())>0:
			var destination: Vector3 = get_parent().to_global(Vector3(target.x,0,target.z))
			if destination.distance_squared_to(agent.target_position)>0.25: agent.target_position = destination
			if not agent.is_navigation_finished():
				var waypoint: Vector3 = get_parent().to_local(agent.get_next_path_position())
				target = Vector3(waypoint.x,scheduled.y,waypoint.z)
		var toward := target-position
		position = position.move_toward(target,dt*1.65)
		rotation.y = lerp_angle(rotation.y,atan2(toward.x,toward.z),minf(dt*6.0,1.0))
	elif speaking:
		var listener: Vector3 = get_parent().to_local(camera.global_position)-position
		rotation.y = lerp_angle(rotation.y,atan2(listener.x,listener.z),minf(dt*4.0,1.0))
	for i in legs.size():
		var stride := sin(phase*7.0)*(0.46 if i==0 else -0.46) if walking else 0.0
		legs[i].rotation.x = stride
		arms[i].rotation.x = -stride if walking else (-1.32+0.18*sin(phase*2.6) if i==1 else -0.34)
