extends Node3D
## World-space orbit pivot. First-person views use a separate head anchor so the
## spring arm shortening against the car door cannot affect a seated driver.

const CHASE_OFFSET := Vector3(0, 2.38, 7.45)
const GROUND_MASK := 4
const CAMERA_MASK := 2 | GROUND_MASK
const CLEARANCE := 0.5
const LOOK_DELAY := 2.5

var chase_offset := CHASE_OFFSET
var pivot := Vector3.UP * 1.12
var ignored_markers: Array[RID] = []
var arm := SpringArm3D.new()
var _camera: Camera3D
var _vehicle: Node3D
var _excluded: Array[RID] = []
var _floor_ray := PhysicsRayQueryParameters3D.new()
var _sweep := PhysicsShapeQueryParameters3D.new()
var _idle := 0.0

func attach(camera: Camera3D, vehicle: Node3D) -> void:
	name = "CameraPivot"
	top_level = true
	_camera = camera
	_vehicle = vehicle
	var sphere := SphereShape3D.new()
	sphere.radius = CLEARANCE
	arm.name = "SpringArm3D"
	arm.shape = sphere
	arm.margin = 0.04
	arm.collision_mask = CAMERA_MASK
	add_child(arm)
	for collider in vehicle.find_children("*", "CollisionObject3D", true, false):
		_excluded.append((collider as CollisionObject3D).get_rid())
	if vehicle is CollisionObject3D:
		_excluded.append((vehicle as CollisionObject3D).get_rid())
	for rid in _excluded:
		arm.add_excluded_object(rid)
	_floor_ray.collision_mask = GROUND_MASK
	_floor_ray.exclude = _excluded
	_sweep.shape = sphere
	_sweep.collision_mask = CAMERA_MASK
	_sweep.exclude = _excluded

func ignore_markers(markers: Array[RID]) -> void:
	for rid in ignored_markers: arm.remove_excluded_object(rid)
	ignored_markers = markers
	for rid in markers: arm.add_excluded_object(rid)
	_sweep.exclude = _excluded + ignored_markers

func note_look_input() -> void:
	_idle = 0.0

func update_view(dt: float, enabled: bool, on_foot: bool, cockpit: bool,
		look: Vector2, speed: float, pose: Transform3D, head: Vector3,
		walking_eye: Vector3, road_world: Node3D, shake: bool, distance_m: float, kick := 0.0) -> Vector2:
	var velocity := absf(speed)
	var yaw := pose.basis.get_euler().y
	if on_foot or cockpit:
		if _camera.get_parent() != _vehicle:
			_camera.reparent(_vehicle, false)
		arm.set_physics_process_internal(false)
		_idle = 0.0
		var eye := walking_eye if on_foot else head
		var pitch := clampf(look.y, -deg_to_rad(89.0), deg_to_rad(89.0))
		if not on_foot:
			pitch -= 0.23 + kick*.047
			if enabled and shake:
				eye.y += sin(fmod(distance_m, TAU) * 2.0) * minf(velocity * 0.00006, 0.0015)
		_camera.global_transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw + look.x, 0)), eye)
	else:
		if enabled:
			_idle += dt
			if _idle >= LOOK_DELAY and velocity > 1.0:
				var rate := lerpf(0.8, 3.2, clampf(velocity / 32.0, 0.0, 1.0))
				look *= exp(-dt * rate)
		if _camera.get_parent() != arm:
			_camera.reparent(arm, false)
			_camera.transform = Transform3D.IDENTITY
			arm.set_physics_process_internal(true)
		_orbit(pose.origin + pivot, yaw, look - Vector2(0,kick*.022), road_world)
	var fov_goal := 72.0 if on_foot else 68.0 + minf(velocity, 32.0) * 0.14
	_camera.fov = lerpf(_camera.fov, fov_goal, 1.0 - exp(-dt * 5.0))
	return look

func _orbit(center: Vector3, yaw: float, look: Vector2, road_world: Node3D) -> void:
	var offset := chase_offset.rotated(Vector3.RIGHT, -look.y).rotated(Vector3.UP, yaw + look.x)
	var target := center + offset
	var space := get_world_3d().direct_space_state
	_floor_ray.from = Vector3(target.x, maxf(target.y, center.y) + 32.0, target.z)
	_floor_ray.to = Vector3(target.x, minf(target.y, center.y) - 48.0, target.z)
	var hit := space.intersect_ray(_floor_ray)
	var floor_y := -INF
	if not hit.is_empty():
		floor_y = hit.position.y
	elif road_world and road_world.has_method("surface_at"):
		# Streaming may remove a collision body before the replacement enters the space.
		floor_y = road_world.surface_at(target.x, target.z).height
	target.y = maxf(target.y, floor_y + CLEARANCE + arm.margin)
	offset = target - center
	global_transform = Transform3D(Basis.looking_at(-offset.normalized(), Vector3.UP), center)
	arm.spring_length = offset.length()
	# Also solve this pose immediately. View switches, teleports and passenger
	# snapshots can occur after SpringArm's internal physics tick for the frame.
	_sweep.transform = Transform3D(Basis.IDENTITY, center)
	_sweep.motion = offset
	var fractions := space.cast_motion(_sweep)
	_camera.position = Vector3.BACK * maxf(0.0, arm.spring_length * fractions[0] - arm.margin)
