extends Node3D

const SIMULATION_RADIUS := 120.0
const STOP_TALKING := 4.4
const START_TALKING := 3.6
const WALK_SPEED := 1.15
const ACCELERATION := 3.5
const POSE_DELAY := 0.2
const FACE_DISTANCE := 0.2
const ARRIVAL := 0.025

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
var _snap_requested := true
var _speed := 0.0
var _walking := false
var _pose_timer := 0.0
var _blend := 0.0
var _tree: AnimationTree
static var _clips: AnimationLibrary

func _enter_tree() -> void:
	# A streamed chunk can enter the scene again with a different transform.
	_snap_requested = true
	distant_tick = 0.0

func use_navigation() -> void:
	agent = NavigationAgent3D.new()
	agent.radius = 0.32
	agent.path_desired_distance = 0.4
	agent.target_desired_distance = 0.1
	agent.max_speed = WALK_SPEED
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
	var far := _distance_squared() > SIMULATION_RADIUS * SIMULATION_RADIUS
	# A sleep, a time preview or a newly loaded chunk can span a whole shift.
	# Only the physics tick applies the new pose, including interpolation reset.
	if not assigned or far or preview or scheduled.distance_squared_to(target) > 64.0:
		_snap_requested = true
		distant_tick = 0.0
	scheduled = target
	assigned = true
	if _snap_requested and not is_physics_processing():
		# Off-line schedule previews also work when the simulation is paused.
		_physics_process(0.0)

func _distance_squared() -> float:
	var camera := get_viewport().get_camera_3d()
	return global_position.distance_squared_to(camera.global_position) if camera else 0.0

func _patrol(absolute_hour: float, distant: bool) -> Vector3:
	var shift := floori((absolute_hour-5.0)/6.0)+shift_offset
	var duty := posmod(shift,stations.size())
	var within := fposmod(absolute_hour-5.0,6.0)
	var next := (duty+1)%stations.size()
	if distant: phase = fposmod(within * 90.0, 1.0) * 8.0
	var cycle := phase / 8.0
	var walk := lerpf(0.5-0.5*cos(TAU*cycle),1.0,smoothstep(5.9,6.0,within))
	return stations[duty].lerp(stations[next],walk)

func _waypoint() -> Vector3:
	if not agent or position.distance_squared_to(scheduled) < 0.65 * 0.65:
		return scheduled
	var map := agent.get_navigation_map()
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return scheduled
	var destination: Vector3 = get_parent().to_global(Vector3(scheduled.x, 0, scheduled.z))
	if destination.distance_squared_to(agent.target_position) > 0.25:
		agent.target_position = destination
	var point: Vector3 = get_parent().to_local(agent.get_next_path_position())
	if agent.is_navigation_finished(): return scheduled
	return Vector3(point.x, scheduled.y, point.z)

func _face(toward: Vector3, rate: float, dt: float) -> void:
	if Vector2(toward.x, toward.z).length_squared() < FACE_DISTANCE * FACE_DISTANCE: return
	rotation.y = lerp_angle(rotation.y, atan2(toward.x, toward.z), 1.0 - exp(-rate * dt))

func _physics_process(dt: float) -> void:
	distant_tick -= dt
	if distant_tick > 0.0: return
	var nearby := _distance_squared()
	var far := nearby > SIMULATION_RADIUS * SIMULATION_RADIUS
	if stations.size() > 1:
		var now: float = site_world.trip.absolute_minutes()/60.0 if site_world and site_world.trip else Time.get_ticks_msec()/120000.0
		scheduled = _patrol(now, far)
		assigned = true
	if _snap_requested or far:
		if assigned: position = scheduled
		_snap_requested = false
		_speed = 0.0
		speaking = false
		reset_physics_interpolation()
		if far:
			distant_tick = 0.2
			return
		nearby = _distance_squared()
	var camera := get_viewport().get_camera_3d()
	var radius := STOP_TALKING if speaking else START_TALKING
	speaking = camera != null and nearby <= radius * radius
	var distance := position.distance_to(scheduled)
	if speaking:
		_speed = 0.0
		_face(get_parent().to_local(camera.global_position) - position, 4.0, dt)
	else:
		phase += dt
		if assigned and distance > ARRIVAL:
			var target := _waypoint()
			_face(target - position, 6.0, dt)
			var desired := minf(WALK_SPEED, sqrt(2.0 * ACCELERATION * distance))
			_speed = move_toward(_speed, desired, ACCELERATION * dt)
			position = position.move_toward(target, _speed * dt)
		else:
			_speed = 0.0
	_animate(_speed > 0.04, dt)

# The models are generated at runtime. All residents use the same local track
# names, so we share one clip library and only allocate a mixer close to camera.
static func _clip(walk: bool) -> Animation:
	var clip := Animation.new()
	clip.length = 0.92 if walk else 2.4
	clip.loop_mode = Animation.LOOP_LINEAR
	for limb in ["Leg0", "Leg1", "Arm0", "Arm1"]:
		var track := clip.add_track(Animation.TYPE_VALUE)
		clip.track_set_path(track, NodePath(limb + ":rotation:x"))
		clip.track_set_interpolation_type(track, Animation.INTERPOLATION_CUBIC)
		for i in 8:
			var wave := sin(TAU * i / 8.0)
			var value := 0.0
			if walk: value = wave * (0.46 if limb in ["Leg0", "Arm1"] else -0.46)
			elif limb == "Arm0": value = -0.34
			elif limb == "Arm1": value = -1.32 + 0.18 * wave
			clip.track_insert_key(track, i * clip.length / 8.0, value)
	return clip

func _create_tree() -> void:
	if not _clips:
		_clips = AnimationLibrary.new()
		_clips.add_animation("Idle", _clip(false))
		_clips.add_animation("Walk", _clip(true))
	for i in 2:
		arms[i].name = "Arm%d" % i
		legs[i].name = "Leg%d" % i
	var player := AnimationPlayer.new()
	add_child(player)
	player.add_animation_library("", _clips)
	var blend := AnimationNodeBlendTree.new()
	for id in ["Idle", "Walk"]:
		var motion := AnimationNodeAnimation.new()
		motion.animation = id
		blend.add_node(id, motion)
	blend.add_node("Move", AnimationNodeBlend2.new())
	blend.connect_node("Move", 0, "Idle")
	blend.connect_node("Move", 1, "Walk")
	blend.connect_node("output", 0, "Move")
	_tree = AnimationTree.new()
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_tree.tree_root = blend
	add_child(_tree)
	_tree.anim_player = _tree.get_path_to(player)
	_tree.active = true

func _animate(walking: bool, dt: float) -> void:
	if not _tree:
		if legs.size() != 2 or arms.size() != 2: return
		_create_tree()
	if walking == _walking:
		_pose_timer = 0.0
	else:
		_pose_timer += dt
		if _pose_timer >= POSE_DELAY:
			_walking = walking
			_pose_timer = 0.0
	_blend = move_toward(_blend, float(_walking), dt / POSE_DELAY)
	_tree.set("parameters/Move/blend_amount", _blend)
	_tree.advance(dt)
