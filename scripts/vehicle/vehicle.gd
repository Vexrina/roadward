extends Node3D
## The chassis moves in world space. Its route address is an oriented edge,
## baked arc length and signed shoulder offset. Highway mileage is derived from Z.

const MAX_SPEED := 32.0
const REVERSE_SPEED := 5.0
const PAINT_COLORS := [Color("#bb934e"), Color("#628f84"), Color("#bc7054"), Color("#846678")]
var road_world: Node3D
var speed_limit_factor := 1.0
var mouse_sensitivity := 1.0
var camera_shake_enabled := false
const CHASE_PIVOT := Vector3(0, 1.12, 0)
var _rig := preload("res://scripts/vehicle/camera_rig.gd").new()
var _crouching := false
var _upgrades: Array[Node3D] = []
var _pet_model := Node3D.new()
var _pet_fur := StandardMaterial3D.new()
var _pet_kind := ""
var _rain_player: AudioStreamPlayer
var environment_sample := {}
var tire_condition := 100.0
var tire_type := "summer"
var _pressure_needle: Node3D
var _pressure_label := Label3D.new()
var _disc := ""
var _radio_beat := 0
var _beat_elapsed := 0.0
var _bass: AudioStreamPlayer
var _collision_query := PhysicsRayQueryParameters3D.new()
var _chassis_query := PhysicsShapeQueryParameters3D.new()
var driver = preload("res://scenes/driver/driver.tscn").instantiate()
var passenger_view := false
var return_to_exterior := false
var doorway_elapsed := 1.0
var doorway_from := Transform3D.IDENTITY
const DOORWAY_SECONDS := 0.32
var remote_driver: Dictionary = {}
var _steering_wheel := Node3D.new()
var _speed_needle: Node3D
var _rev_needle: Node3D
var _fuel_needle: Node3D
var tank_percent := 78.0
const Config = preload("res://scripts/vehicle/vehicle_config.gd")
@export var config: Config = preload("res://scripts/vehicle/wagon.tres")
const TREAD := 1.88
const DRIVER_EYE := Vector3(-0.44, 1.59, -0.10)
var _wheel_ray := PhysicsRayQueryParameters3D.new()
var _heights := PackedFloat32Array([0, 0, 0, 0])
var _loads := PackedFloat32Array([0, 0, 0, 0])
var _vertical_speed := 0.0
var _pitch_rate := 0.0
var _roll_rate := 0.0
var _spin := 0.0
var _head_y := 1.49
var actual_steer_angle := 0.0
var wheel_contacts := 0
const WHEELBASE := 2.6

var distance := 0.0:
	get:
		return maxf(0.0, -position.z)
	set(value):
		position.z = -maxf(0.0, value)
		_edge_id = ""
var _edge_id := ""
var _arc_m := 0.0
var _lateral_m := 0.0
var _direction := 1
var travel_budget := INF
var _road_distance := 0.0
var speed := 0.0
var on_foot := false
var exit_pending := false
var cockpit := false
var _active := false
var _steer := 0.0
var traveled_length := 0.0
var _look := Vector2.ZERO
var _walk_pos := Vector3.ZERO
var _jump_speed := 0.0
var _jump_held := false
var _body := Node3D.new()
var trunk_open := false
var cargo_tray: MeshInstance3D
var hatch: MeshInstance3D
var carried_can: Node3D
var cargo_can: Node3D
var _camera := Camera3D.new()
var _paint := StandardMaterial3D.new()
var _materials := {}
var _box_mesh := BoxMesh.new()
var _wheel_mesh := CylinderMesh.new()
var _wheels: Array[Node3D] = []
var _windows: Array[MeshInstance3D] = []
var _lights: Array[SpotLight3D] = []
var _engine: AudioStreamPlayer
var _radio: AudioStreamPlayer
var _radio_on := false

func _ready() -> void:
	_bind_gamepad()
	_box_mesh.size = Vector3.ONE
	_wheel_mesh.top_radius = 1.0
	_wheel_mesh.bottom_radius = 1.0
	_wheel_mesh.height = 1.0
	_wheel_mesh.radial_segments = 12
	_wheel_mesh.rings = 0
	_paint.albedo_color = Color("#628f84")
	_paint.roughness = 0.72
	add_child(_body)
	_build_car()
	_build_cabin()
	_wheel_ray.collision_mask = 4
	_collision_query.collision_mask = 2
	var hull := BoxShape3D.new()
	hull.size = Vector3(1.86, 1.12, 4.1)
	_chassis_query.shape = hull
	_chassis_query.collision_mask = 2
	_chassis_query.margin = 0.025
	add_child(_camera)
	add_child(_rig)
	_rig.attach(_camera, self)
	add_child(driver)
	carried_can = _can(_camera, Vector3(0.39,-0.28,-0.72))
	cargo_can = _can(_body, Vector3(0,1.36,1.89))
	_camera.fov = 64.0
	_camera.far = 600.0
	_camera.near = 0.07
	_camera.make_current()
	_update_camera(1.0, false)
	if DisplayServer.get_name() != "headless":
		_setup_audio()

func _setup_audio() -> void:
	_engine = AudioStreamPlayer.new()
	add_child(_engine)
	_engine.stream = _make_sound(false)
	_engine.volume_db = -36.0
	_radio = AudioStreamPlayer.new()
	add_child(_radio)
	_radio.stream = _make_sound(true)
	_radio.volume_db = -24.0
	_bass = AudioStreamPlayer.new()
	_bass.stream = _radio.stream
	add_child(_bass)
	_rain_player = AudioStreamPlayer.new()
	add_child(_rain_player)
	_rain_player.stream = _make_rain()
	_rain_player.volume_db = -36.0

func _material(hex: String) -> StandardMaterial3D:
	if not _materials.has(hex):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(hex)
		mat.roughness = 0.76
		_materials[hex] = mat
	return _materials[hex]

func _part(parent: Node3D, at: Vector3, size: Vector3, mat: Material, mesh: Mesh = null) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh if mesh else _box_mesh
	part.material_override = mat
	part.position = at
	part.scale = size
	parent.add_child(part)
	return part

func _can(parent: Node3D, at: Vector3) -> Node3D:
	var can := Node3D.new()
	parent.add_child(can)
	can.position = at
	var enamel := _material("#a84830")
	_part(can,Vector3.ZERO,Vector3(0.29,0.34,0.17),enamel)
	for x in [-0.08,0.08]:
		_part(can,Vector3(x,0.19,0),Vector3(0.03,0.07,0.06),enamel)
	_part(can,Vector3(0,0.23,0),Vector3(0.19,0.035,0.06),enamel)
	can.hide()
	return can

func show_cargo(held: bool, stored: bool) -> void:
	carried_can.visible = on_foot and held
	cargo_can.visible = trunk_open and stored
	hatch.rotation.x = -1.25 if trunk_open else 0.0
	hatch.position.y = 1.84 if trunk_open else 1.22

func _build_car() -> void:
	var cream := _material("#e3d8b8")
	var metal := _material("#879387")
	var rubber := _material("#303a39")
	var glass := _material("#49605e")
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color.a = 0.26
	var lamp := _material("#ffe9a8")
	var tail := _material("#ae4439")
	var leather := _material("#9b6546")
	_part(_body, Vector3(0,0.55,0), Vector3(1.84,0.33,3.98), rubber)
	for side in [-1, 1]:
		_part(_body, Vector3(side * 0.925,0.83,0), Vector3(0.09,0.51,4.14), _paint)
	_part(_body, Vector3(0,0.83,-1.55), Vector3(1.81,0.51,1.04), _paint)
	_part(_body, Vector3(0,0.83,1.8), Vector3(1.81,0.51,0.54), _paint)
	_part(_body, Vector3(0,1.08,-1.47), Vector3(1.86,0.12,1.12), _paint)
	_part(_body, Vector3(0,1.82,0.36), Vector3(1.78,0.15,2.7), cream)
	cargo_tray = _part(_body, Vector3(0,1.16,1.89), Vector3(1.47,0.06,0.46), rubber)
	hatch = _part(_body, Vector3(0,1.19,1.90), Vector3(1.63,0.09,0.55), _paint)
	_part(_body, Vector3(0,1.09,2.0), Vector3(1.92,0.14,0.14), _paint)
	_windows.append(_part(_body, Vector3(0,1.43,1.67), Vector3(1.67,0.62,0.07), glass))
	var front := _part(_body, Vector3(0,1.44,-1.02), Vector3(1.68,0.66,0.06), glass)
	front.rotation.x = 0.29
	_windows.append(front)
	for side in [-1,1]:
		var x := float(side)
		for pillar in [-1.02,0.24,1.62]:
			var post := _part(_body, Vector3(x*0.86,1.43,pillar), Vector3(0.09,0.75,0.12), cream)
			if pillar < 0:
				post.rotation.x = 0.29
		for center in [-0.38,0.93]:
			_windows.append(_part(_body, Vector3(x*0.87,1.43,center), Vector3(0.05,0.59,1.15),glass))
		_part(_body, Vector3(x*0.98,0.9,0.22), Vector3(0.03,0.05,3.56), cream)
		_part(_body, Vector3(x*0.66,0.88,2.08), Vector3(0.35,0.18,0.06), tail)
		_part(_body, Vector3(x*0.68,0.89,-2.085), Vector3(0.4,0.19,0.05), lamp)
		_part(_body, Vector3(x*1.03,1.19,-0.83), Vector3(0.2,0.12,0.18), _paint)
		for axle in [-1.32,1.28]:
			var wheel := Node3D.new()
			_body.add_child(wheel)
			wheel.position = Vector3(x*0.94,0.4,axle)
			_wheels.append(wheel)
			var tire := _part(wheel, Vector3.ZERO, Vector3(0.39,0.23,0.39), rubber, _wheel_mesh)
			tire.rotation.z = PI/2.0
			var hub := _part(wheel, Vector3(x*0.12,0,0),Vector3(0.22,0.035,0.22), metal,_wheel_mesh)
			hub.rotation.z = PI/2.0
		var beam := SpotLight3D.new()
		beam.position = Vector3(x*0.65,0.9,-2.14)
		beam.rotation.x = -0.07
		beam.light_color = Color("#ffe4ac")
		beam.spot_range = 30.0
		beam.spot_angle = 33.0
		beam.light_energy = 1.35
		beam.visible = false
		_body.add_child(beam)
		_lights.append(beam)
	for end in [-2.12,2.12]:
		_part(_body, Vector3(0,0.58,end), Vector3(1.98,0.14,0.13), metal)
	_part(_body, Vector3(0,0.85,2.09), Vector3(0.53,0.17,0.04), cream)
	_part(_body, Vector3(0,1.08,-0.87), Vector3(1.74,0.16,0.3), rubber)
	# Roof rack with a canvas roll, a suitcase and two leather straps.
	for rail in [-0.70,0.70]:
		_part(_body, Vector3(rail,1.96,0.44), Vector3(0.055,0.12,1.55), metal)
	for crossbar in [-0.26,1.13]:
		_part(_body, Vector3(0,1.97,crossbar), Vector3(1.52,0.06,0.07), metal)
	_part(_body, Vector3(-0.2,2.13,0.65), Vector3(0.93,0.26,0.66), leather)
	for strap in [-0.49,0.10]:
		_part(_body, Vector3(strap,2.14,0.65),Vector3(0.045,0.27,0.68),rubber)
	var roll := _part(_body,Vector3(0.18,2.09,-0.11),Vector3(0.17,0.88,0.17),_material("#92875d"),_wheel_mesh)
	roll.rotation.z = PI/2.0

func set_paint(color: Color) -> void:
	_paint.albedo_color = color

func night_lights(enabled: bool) -> void:
	for beam in _lights:
		beam.visible = enabled

func set_radio(enabled: bool) -> void:
	_radio_on = enabled

func reset_pose(saved_distance: float) -> void:
	doorway_elapsed = DOORWAY_SECONDS
	return_to_exterior = false
	exit_pending = false
	trunk_open = false
	rotation.y = 0.0
	distance = saved_distance
	position.x = 0.0
	position.y = 0.0
	actual_steer_angle = 0.0
	_spin = 0.0
	_rest_suspension()
	speed = 0.0
	traveled_length = 0.0
	_steer = 0.0
	_body.rotation = Vector3.ZERO
	on_foot = false
	_look = Vector2.ZERO
	_walk_pos = Vector3.ZERO
	_jump_speed = 0.0
	_jump_held = false
	if road_world:
		restore_legacy_route("main")
	_update_camera(1.0, false)

func route_pose() -> Dictionary:
	return {"chassis_y": position.y, "pitch": _body.rotation.x, "roll": _body.rotation.z,
		"steer_angle": actual_steer_angle, "wheel_spin": _spin, "edge_id": _edge_id, "arc_m": _arc_m, "direction": _direction,
		"lateral_m": _lateral_m, "heading": rotation.y, "road_distance":_road_distance, "x":position.x, "z":position.z}

func _tangent(curve: Curve3D, arc: float) -> Vector3:
	return curve.sample_baked(maxf(0, arc - 0.25)).direction_to(
		curve.sample_baked(minf(curve.get_baked_length(), arc + 0.25)))

func apply_route_pose(pose: Dictionary) -> void:
	if not road_world or not road_world.graph.ensure_edge(pose.get("edge_id", "")):
		return
	_edge_id = pose.edge_id
	var curve: Curve3D = road_world.graph.curves[_edge_id]
	_arc_m = clampf(pose.arc_m, 0, curve.get_baked_length())
	_lateral_m = pose.lateral_m
	rotation.y = pose.heading
	_direction = pose.direction
	if pose.has("x") and pose.has("z"):
		position = Vector3(pose.x,0,pose.z)
	else:
		position = curve.sample_baked(_arc_m) + _tangent(curve, _arc_m).cross(Vector3.UP) * _lateral_m
	_road_distance = pose.get("road_distance",absf(_lateral_m))
	position.y = pose.get("chassis_y", _floor_height(position))
	_body.rotation = Vector3(pose.get("pitch", 0.0), 0.0, pose.get("roll", 0.0))
	actual_steer_angle = pose.get("steer_angle", 0.0)
	_spin = pose.get("wheel_spin", 0.0)
	_rest_suspension()
	reset_physics_interpolation()

func restore_legacy_route(previous: String) -> void:
	var graph = road_world.graph
	_edge_id = graph.legacy_edge(position, previous)

	# Old saves and rescue store highway mileage. Sample the road at that mileage.
	if previous == "main":
		position.x = graph.center_x(-position.z,_edge_id)
	_track_road(position)
	position.y = _floor_height(position)
	_rest_suspension()

func _track_road(point: Vector3) -> void:
	point.y = 0.0
	_edge_id = road_world.graph.nearest(point,_edge_id)
	var curve: Curve3D = road_world.graph.curves[_edge_id]
	_arc_m = curve.get_closest_offset(point)
	var center := curve.sample_baked(_arc_m)
	var tangent := _tangent(curve, _arc_m)
	_lateral_m = (point-center).dot(tangent.cross(Vector3.UP))
	_road_distance = point.distance_to(center)
	_direction = 1 if (-basis.z).dot(tangent) >= 0 else -1

const DRIVER_DOOR := Vector3(-0.88, 0.0, -0.36)
const DOOR_LANDING := Vector3(-1.65, 0.0, -0.36)

func _door_path_clear(feet: Vector3) -> bool:
	var start := to_global(DRIVER_DOOR)
	start.y = _floor_height(start)
	var end := to_global(feet)
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.29
	capsule.height = 1.65
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 2
	query.shape = capsule
	query.transform.origin = start + Vector3.UP * .88
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(query,1).is_empty():
		return false
	query.motion = end - start
	return space.cast_motion(query)[0] >= 1.0

func toggle_foot() -> bool:
	if passenger_view:
		return false
	if not on_foot and not is_zero_approx(speed):
		exit_pending = true
		return true
	exit_pending = false
	var landing := DOOR_LANDING
	var point := to_global(landing)
	landing.y = _floor_height(point) - global_position.y
	if on_foot and (_walk_pos.x > -1.1 or Vector2(_walk_pos.x-landing.x, _walk_pos.z-landing.z).length() > 1.8):
		return false
	if not _door_path_clear(_walk_pos if on_foot else landing):
		return false
	if cockpit:
		doorway_from = _camera.global_transform
		doorway_elapsed = 0.0
	on_foot = not on_foot
	speed = 0.0
	traveled_length = 0.0
	_steer = 0.0
	if on_foot:
		_walk_pos = landing
	_jump_speed = 0.0
	trunk_open = false
	_look = Vector2.ZERO
	_update_camera(0, false)
	return true

func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	var switch_view: bool = event is InputEventKey and event.physical_keycode == KEY_V and event.pressed and not event.echo
	if (switch_view or event.is_action_pressed("rw_switch_camera")) and not on_foot:
		return_to_exterior = false
		cockpit = not cockpit
		_look = Vector2.ZERO
		_update_camera(1.0, false)
	elif event is InputEventMouseMotion:
		_rotate_view(event.relative * Vector2(0.005,0.004) * clampf(mouse_sensitivity,0.2,3.0))

func _bind_gamepad() -> void:
	_bind_axis("rw_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_axis("rw_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_axis("rw_forward", JOY_AXIS_LEFT_Y, -1.0)
	_bind_axis("rw_back", JOY_AXIS_LEFT_Y, 1.0)
	_bind_axis("rw_look_left", JOY_AXIS_RIGHT_X, -1.0)
	_bind_axis("rw_look_right", JOY_AXIS_RIGHT_X, 1.0)
	_bind_axis("rw_look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_bind_axis("rw_look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_bind_axis("rw_gas", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_bind_axis("rw_brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_bind_button("rw_run", JOY_BUTTON_LEFT_STICK)
	_bind_button("rw_crouch", JOY_BUTTON_B)
	_bind_button("rw_jump", JOY_BUTTON_A)
	_bind_button("rw_switch_camera", JOY_BUTTON_RIGHT_STICK)

func _bind_axis(action: StringName, axis: JoyAxis, direction: float) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.15)
	var event := InputEventJoypadMotion.new()
	event.device = -1
	event.axis = axis
	event.axis_value = direction
	InputMap.action_add_event(action,event)

func _bind_button(action: StringName, button: JoyButton) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	InputMap.action_add_event(action,event)

func _rotate_view(amount: Vector2) -> void:
	_rig.note_look_input()
	_look.x = wrapf(_look.x - amount.x, -PI, PI)
	var limit := deg_to_rad(89.0) if on_foot else 0.8
	_look.y = clampf(_look.y - amount.y, -limit, limit)

func _pad_look(dt: float) -> void:
	var stick := Input.get_vector("rw_look_left","rw_look_right","rw_look_up","rw_look_down",0.15)
	if not stick.is_zero_approx():
		_rotate_view(stick * Vector2(2.7,1.9) * dt)

func _key(key: Key) -> bool:
	return Input.is_physical_key_pressed(key)

func drive(delta: float, enabled: bool, look_enabled := true) -> float:
	_active = enabled
	traveled_length = 0.0
	var dt := clampf(delta, 0.0, 0.1)
	var moved := 0.0
	if enabled and look_enabled:
		_pad_look(dt)
	if not enabled:
		speed = 0.0
		traveled_length = 0.0
	elif exit_pending:
		moved = _advance(dt, 0.0, 1.0, 0.0)
		if is_zero_approx(speed):
			toggle_foot()
	elif on_foot:
		var step := Vector2(float(_key(KEY_D))-float(_key(KEY_A)), float(_key(KEY_S))-float(_key(KEY_W)))
		step += Input.get_vector("rw_left","rw_right","rw_forward","rw_back",0.15)
		_crouching = _key(KEY_CTRL) or Input.is_action_pressed("rw_crouch")
		_walk(dt, step, _key(KEY_SHIFT) or Input.is_action_pressed("rw_run"), _crouching, _key(KEY_SPACE) or Input.is_action_pressed("rw_jump"))
	else:
		var turn := float(_key(KEY_D) or _key(KEY_RIGHT))-float(_key(KEY_A) or _key(KEY_LEFT))
		turn = clampf(turn + Input.get_axis("rw_left","rw_right"),-1.0,1.0)
		var gas := maxf(float(_key(KEY_W) or _key(KEY_UP)), Input.get_action_strength("rw_gas"))
		var reverse := maxf(float(_key(KEY_S) or _key(KEY_DOWN)), Input.get_action_strength("rw_brake"))
		moved = _advance(dt, gas, float(_key(KEY_SPACE)), turn, reverse)
	_update_camera(dt, enabled and look_enabled)
	_update_sound(enabled, dt)
	return moved

func physical_pose() -> Transform3D:
	return _body.global_transform

func smoothed_head() -> Vector3:
	var head := physical_pose() * DRIVER_EYE
	# Filter wheel vibration while keeping the eye inside the seat's head clearance on grades.
	head.y += clampf(_head_y-head.y, -0.002, 0.002)
	return head

func _rest_suspension() -> void:
	_vertical_speed = 0.0
	_pitch_rate = 0.0
	_roll_rate = 0.0
	_head_y = (physical_pose() * DRIVER_EYE).y

func _floor_height(point: Vector3) -> float:
	if road_world and road_world.has_method("surface_at"):
		return road_world.surface_at(point.x, point.z, _edge_id).height
	return road_world.ground_height(point.x, point.z) if road_world else 0.0

func _wheel_contact_height(point: Vector3) -> float:
	_wheel_ray.from = point + Vector3.UP
	_wheel_ray.to = point - Vector3.UP * config.suspension_travel
	var hit := get_world_3d().direct_space_state.intersect_ray(_wheel_ray)
	if not hit.is_empty():
		return hit.position.y
	# Chunks can be pending during restore. Query the same world surface so
	# crossing into a pending chunk cannot drop a wheel through the floor.
	return _floor_height(point)

func _sample_wheels() -> void:
	wheel_contacts = 0
	var droop := config.suspension_travel * 0.5
	var deflections := PackedFloat32Array()
	for i in 4:
		var wheel := _wheels[i]
		var point := _body.to_global(Vector3(wheel.position.x, 0.0, wheel.position.z))
		_heights[i] = _wheel_contact_height(point)
		deflections.append(_heights[i] - point.y)
	# Damp suspension travel relative to the moving contact patch.
	var grade := ((_heights[0]+_heights[2])-(_heights[1]+_heights[3])) / (2.0*WHEELBASE)
	for i in 4:
		var wheel := _wheels[i]
		var deflection := deflections[i]
		wheel.position.y = config.wheel_radius + clampf(deflection, -droop, droop)
		if deflection < -droop:
			_loads[i] = 0.0
			continue
		wheel_contacts += 1
		var point_speed := _vertical_speed - grade * speed - wheel.position.z * _pitch_rate + wheel.position.x * _roll_rate
		_loads[i] = maxf(0.0, config.mass_kg * 9.81 / 4.0
			+ deflection * config.spring_n_per_m - config.damping_ns_per_m * point_speed)

func _integrate_springs(dt: float, acceleration: float, lateral_accel: float) -> void:
	var lift := 0.0
	var pitch_moment := 0.0
	var roll_moment := 0.0
	for i in 4:
		lift += _loads[i]
		pitch_moment -= (_wheels[i].position.z + 0.02) * _loads[i]
		roll_moment += _wheels[i].position.x * _loads[i]
	for i in 2:
		if _loads[i] > 0 and _loads[i+2] > 0:
			roll_moment += config.anti_roll_n_per_m * (_wheels[i+2].position.y - _wheels[i].position.y) * TREAD
	var lever := config.mass_kg * config.center_of_mass_height
	_vertical_speed += (lift / config.mass_kg - 9.81) * dt
	position.y += _vertical_speed * dt
	_pitch_rate += (pitch_moment + acceleration * lever) / (config.mass_kg * 1.45) * dt
	_roll_rate += (roll_moment + lateral_accel * lever) / (config.mass_kg * 0.72) * dt
	_body.rotation.x = clampf(_body.rotation.x + _pitch_rate * dt, -0.75, 0.75)
	_body.rotation.z = clampf(_body.rotation.z + _roll_rate * dt, -0.65, 0.65)
	_head_y = lerpf(_head_y, (physical_pose() * DRIVER_EYE).y, 1.0 - exp(-dt * 14.0))

func _orient_wheels() -> void:
	for wheel in _wheels:
		var angle := -actual_steer_angle if wheel.position.z < 0.0 else 0.0
		wheel.basis = Basis(Vector3.UP, angle) * Basis(Vector3.RIGHT, _spin)
	_steering_wheel.rotation.z = -actual_steer_angle * 4.2

func set_environment_sample(state: Dictionary, tires := 100.0, installed_tires := "summer") -> void:
	environment_sample = state
	tire_condition = clampf(tires,0,100)
	tire_type = installed_tires
	var pressure: float = state.get("pressure_hpa",1018.0)
	var trend: float = state.get("pressure_trend",0.0)
	if _pressure_needle:
		_pressure_needle.rotation.z = lerpf(2.18,-2.18,clampf((pressure-995.0)/40.0,0,1))
		_pressure_label.text = "%d %s" % [roundi(pressure), "↓" if trend < -.15 else ("↑" if trend > .15 else "→")]

func forecast_text() -> String:
	if not environment_sample.has("front_direction"): return "Ожидаем сводку."
	var state := environment_sample
	var motion: Vector2 = state.front_direction
	var compass := ["С","СВ","В","ЮВ","Ю","ЮЗ","З","СЗ"]
	var bearing: String = compass[posmod(roundi(atan2(motion.x,-motion.y)/(PI/4)),8)]
	var trend := "падает" if state.pressure_trend < -.15 else ("растёт" if state.pressure_trend > .15 else "стабильно")
	return "Давление %d гПа, %s. Фронт идёт на %s. Здесь %s, прогноз — %s. В километре по курсу %s, прогноз — %s." % [
		roundi(state.pressure_hpa),trend,bearing,_arrival_text(state.front_eta_minutes),state.forecast_weather,
		_arrival_text(state.ahead_eta_minutes),state.ahead_weather]

func _arrival_text(minutes: float) -> String:
	return "кромка прошла" if minutes <= 0 else "передний край через %d мин" % ceili(minutes)

func contact_grip(offroad: float) -> float:
	var cover_grip := config.dry_grip
	var loose := offroad
	if road_world and road_world.has_method("road_cover_at"):
		var covers: Dictionary = road_world.road_cover_at(Vector2(position.x,position.z),_edge_id)
		loose = lerpf(1.0-float(covers.get("asphalt",0.0)),1.0,offroad)
		cover_grip = (config.dry_grip * float(covers.get("asphalt",0.0)) + .80 * float(covers.get("gravel",0.0))
			+ config.dirt_grip * float(covers.get("dirt",0.0)) + .48 * float(covers.get("sand",0.0)))
	var wet: float = environment_sample.get("wetness",0.0)
	var snow: float = environment_sample.get("snow",0.0)
	var ice: float = environment_sample.get("ice",0.0)
	var film := minf(1.0-.45*wet,minf(1.0-.50*snow,1.0-.70*ice))
	var rubber := lerpf(.70,1.0,clampf(tire_condition/75.0,0,1))
	if tire_type == "winter":
		rubber *= lerpf(.96,1.35,maxf(snow,ice))
	elif tire_type == "offroad":
		rubber *= lerpf(.94,1.22,loose)
	return lerpf(cover_grip,config.dirt_grip,offroad)*film*rubber

func _advance(dt: float, throttle: float, brake: float, steer: float, reverse: float = 0.0) -> float:
	var remaining := dt
	var before := distance
	var distance_rolled := 0.0
	var budget := travel_budget
	while remaining > 0.000001:
		var step := minf(remaining, 1.0 / 60.0)
		travel_budget = maxf(0.0, budget - distance_rolled)
		_drive_step(step, throttle, brake, steer, reverse)
		distance_rolled += traveled_length
		remaining -= step
	travel_budget = budget
	traveled_length = distance_rolled
	return distance - before

func _drive_step(dt: float, throttle: float, brake: float, steer: float, reverse: float) -> void:
	var limit := clampf(speed_limit_factor, 0.0, 1.0)
	var offroad := smoothstep(3.6, 6.0, _road_distance) if road_world else 0.0
	var grip := contact_grip(offroad)
	_sample_wheels()
	var front := (float(_loads[0] > 0) + float(_loads[2] > 0)) * 0.5
	var rear := (float(_loads[1] > 0) + float(_loads[3] > 0)) * 0.5
	var grade := ((_heights[0] + _heights[2]) - (_heights[1] + _heights[3])) / (2.0 * WHEELBASE)
	var old_speed := speed
	var pedal := throttle - reverse
	var depth: float = road_world.water_depth(position.x,position.z) if road_world else 0.0
	var braking := brake > 0.0 or (throttle > 0.0 and reverse > 0.0) or speed * pedal < 0.0
	var resistance := lerpf(0.35, 1.8, offroad) + 0.00085 * speed * speed + depth*3.0
	if wheel_contacts == 0:
		pass # Free flight preserves horizontal momentum.
	elif depth > 0.9:
		# Water stalls the engine. Momentum carries the chassis down the bed.
		speed = move_toward(speed,0.0,dt*(1.9+absf(speed)*0.48)*minf(depth,2.4))
	elif braking:
		speed = move_toward(speed, 0.0, ((config.front_brake_n * front + config.rear_brake_n * rear) / config.mass_kg * grip * maxf(brake, maxf(throttle, reverse)) + resistance) * dt)
	else:
		var torque := config.torque_curve.sample_baked(_engine_revs() / 6000.0)
		var drive_force := config.engine_force_n * torque / config.mass_kg if pedal >= 0.0 else 4.0
		speed += (drive_force * pedal * grip * rear - 9.81 * sin(atan(grade))) * dt
		speed = move_toward(speed, 0.0, resistance * dt)
		var top_speed := MAX_SPEED * limit * lerpf(1.0, 0.68, offroad)
		if speed > top_speed:
			speed = maxf(top_speed, minf(speed, old_speed - 2.6 * dt))
		speed = maxf(speed, -REVERSE_SPEED * limit)
	_steer = move_toward(_steer, steer, dt * config.steer_rate)
	var roll := signf(speed) * minf(absf(speed) * dt, travel_budget)
	# Bicycle kinematics with a tyre-friction limit on cornering acceleration.
	var max_curve := 9.81 * grip / maxf(1.0, speed * speed)
	var steering_limit := lerpf(config.max_steer_low, config.max_steer_high, minf(absf(speed) / config.steer_speed_ref, 1.0))
	var curvature := clampf(tan(_steer * deg_to_rad(steering_limit)) / WHEELBASE, -max_curve, max_curve)
	curvature *= front
	actual_steer_angle = atan(curvature * WHEELBASE)
	var yaw_step := -roll * curvature
	var mid_heading := rotation.y + yaw_step * 0.5
	rotation.y = wrapf(rotation.y + yaw_step, -PI, PI)
	var before := position
	var motion := Vector3.FORWARD.rotated(Vector3.UP, mid_heading)
	var point := before + motion * roll
	if is_inside_tree() and not is_zero_approx(roll):
		_chassis_query.transform = Transform3D(Basis(Vector3.UP, mid_heading), before + Vector3.UP)
		# Jolt tolerates shallow overlap. Probe ahead even when just starting
		# from rest so successive centimetre steps cannot creep through a wall.
		var clearance := 0.1
		var probe_length := absf(roll) + clearance
		_chassis_query.motion = motion * signf(roll) * probe_length
		var fractions := get_world_3d().direct_space_state.cast_motion(_chassis_query)
		if not fractions.is_empty() and fractions[0] < 1.0:
			var allowed := clampf((fractions[0] * probe_length - clearance) / absf(roll), 0.0, 1.0)
			point = before.lerp(point, allowed)
			rotation.y = mid_heading - yaw_step * 0.5 + yaw_step * allowed
			speed = 0.0
	if road_world:
		if _edge_id.is_empty() or point != before:
			_track_road(point)
	position = point
	traveled_length = before.distance_to(position)
	if travel_budget < INF and traveled_length >= travel_budget:
		speed = 0.0
	var acceleration := (speed - old_speed) / maxf(dt, 0.001)
	_integrate_springs(dt, clampf(acceleration, -12, 8), curvature * speed * speed)
	_spin = fposmod(_spin - signf(roll) * traveled_length / config.wheel_radius, TAU)
	_orient_wheels()

func _walk(dt: float, input_axis: Vector2, run: bool, crouch: bool, jump: bool) -> void:
	var direction := Vector3(input_axis.x,0,input_axis.y).limit_length(1.0).rotated(Vector3.UP,_look.x)
	var stride := 2.8
	if crouch:
		stride = 1.45
	elif run:
		stride = 5.3
	var trip = road_world.trip if road_world and "trip" in road_world else null
	if trip:
		stride *= trip.walk_factor()
		if run: stride *= trip.stamina_factor()
	var previous := _walk_pos
	var step := direction * stride * dt
	if not step.is_zero_approx():
		# Slide against a cabin wall even when approaching its corner diagonally.
		var horizontal_step := Vector3(step.x, 0, 0)
		if _can_step(horizontal_step):
			_walk_pos += horizontal_step
		var forward_step := Vector3(0, 0, step.z)
		if _can_step(forward_step):
			_walk_pos += forward_step
	if absf(_walk_pos.x)<1.17 and absf(_walk_pos.z)<2.33:
		if absf(previous.x)>=1.17:
			_walk_pos.x = previous.x
		else:
			_walk_pos.z = previous.z
	if trip: trip.walked(Vector2(_walk_pos.x-previous.x,_walk_pos.z-previous.z).length(),run)
	var floor_y := 0.0
	if road_world:
		var feet := to_global(_walk_pos)
		floor_y = road_world.ground_height(feet.x,feet.z)-position.y
	if jump and not _jump_held and _walk_pos.y <= floor_y+0.001 and not crouch:
		_jump_speed = 4.4
	_jump_held = jump
	_jump_speed -= 13.0*dt
	_walk_pos.y = maxf(floor_y,_walk_pos.y+_jump_speed*dt)
	if _walk_pos.y <= floor_y+0.001:
		_jump_speed = 0.0

func _update_camera(dt: float, enabled: bool) -> void:
	if not _camera.is_inside_tree():
		return
	if return_to_exterior and (on_foot or driver.active_action.is_empty()):
		cockpit = false
		return_to_exterior = false
	var seated_inside := not on_foot and cockpit
	_speed_needle.rotation.z = lerpf(2.18, -2.18, clampf(absf(speed) * 3.6 / 120.0, 0, 1))
	_rev_needle.rotation.z = lerpf(2.18, -2.18, _engine_revs() / 6000.0)
	_fuel_needle.rotation.z = lerpf(2.18, -2.18, clampf(tank_percent / 100.0, 0, 1))
	_position_pet()
	for panel in _windows:
		panel.visible = not seated_inside
	var eye_height := 1.08 if _crouching else 1.65
	_look = _rig.update_view(dt, enabled, on_foot, cockpit, _look, speed,
		physical_pose(), smoothed_head() + (physical_pose().basis.x * 0.88 if passenger_view else Vector3.ZERO), to_global(_walk_pos + Vector3.UP * eye_height),
		road_world, camera_shake_enabled, distance)
	if doorway_elapsed < DOORWAY_SECONDS:
		doorway_elapsed = minf(doorway_elapsed + dt, DOORWAY_SECONDS)
		var weight := smoothstep(0, DOORWAY_SECONDS, doorway_elapsed)
		_camera.global_transform = doorway_from.interpolate_with(_camera.global_transform,weight)
	var pose := remote_driver if passenger_view else driver_state()
	driver.sync_pose(dt, _body, _steering_wheel, pose.get("walking",false),
		to_global(pose.get("position",Vector3.ZERO)), pose.get("yaw", rotation.y),
		pose.get("crouch",false), (on_foot or cockpit) and not passenger_view)

func show_driver_action(id: String) -> void:
	driver.play_action(id)
	if not on_foot and not cockpit:
		return_to_exterior = true
		cockpit = true
		_look = Vector2.ZERO
	_update_camera(0,false)

func walking_save() -> Dictionary:
	return {"foot_x":_walk_pos.x,"foot_y":_walk_pos.y,"foot_z":_walk_pos.z,
		"look_yaw":_look.x,"look_pitch":_look.y,"crouched":_crouching}

func restore_driver(pose: Dictionary) -> void:
	if not pose.has("foot_x"): return
	on_foot = true
	_walk_pos = Vector3(pose.foot_x,pose.foot_y,pose.foot_z)
	_look = Vector2(pose.look_yaw,pose.look_pitch)
	_crouching = pose.get("crouched",false)
	driver.initialized = false

func driver_state() -> Dictionary:
	return {"walking":on_foot,"position":_walk_pos,"yaw":rotation.y + _look.x,"crouch":_crouching}

func _make_sound(music: bool) -> AudioStreamWAV:
	var sample_rate := 16000
	var seconds := 1
	var pcm := PackedByteArray()
	pcm.resize(seconds*sample_rate*2)
	for i in range(sample_rate*seconds):
		var t := float(i)/sample_rate
		var value: float
		if music:
			var envelope := minf(t * 85.0, 1.0) * exp(-t * 5.2)
			var phase := TAU * 220.0 * t
			value = (sin(phase) + 0.33*sin(phase*2.0) + 0.12*sin(phase*3.0))*envelope*0.32
		else:
			value = sin(TAU*48.0*t+0.57*sin(TAU*24.0*t))*0.46 + sin(TAU*96.0*t)*0.14
		pcm.encode_s16(i*2, int(value*30000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = sample_rate
	sound.data = pcm
	sound.loop_mode = AudioStreamWAV.LOOP_DISABLED if music else AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = sample_rate*seconds
	return sound

func _update_sound(enabled: bool, dt: float) -> void:
	if _engine == null:
		return
	var strength: float = environment_sample.get("sound", 0.0)
	var raining := enabled and strength > 0.001
	if raining != _rain_player.playing:
		if raining:
			_rain_player.play()
		else:
			_rain_player.stop()
	_rain_player.volume_db = (-24.0 if on_foot else -32.0) + linear_to_db(maxf(strength,0.001))
	var engine_on := enabled and not on_foot
	if engine_on != _engine.playing:
		if engine_on:
			_engine.play()
		else:
			_engine.stop()
	_engine.pitch_scale = 0.65 + _engine_revs() / 3500.0
	_engine.volume_db = -37.0 + absf(speed)*0.28
	if enabled and _radio_on:
		_beat_elapsed -= dt
		if _beat_elapsed <= 0.0:
			_play_radio_beat()
	else:
		_radio.stop()
		_bass.stop()
	_radio.volume_db = -23.0 if not on_foot else -31.0 - minf(_walk_pos.length(),20.0)
	_bass.volume_db = _radio.volume_db - 5.0

func _play_radio_beat() -> void:
	# Two sample voices cover all discs. Each disc has a fixed key, tempo and picking pattern.
	const CHORD_ROOTS := [0, 5, 9, 7]
	const PICK := [0, 7, 12, 4, 7, 12, 16, 7]
	var seed_value := _disc.hash()
	var chord: int = CHORD_ROOTS[posmod(floori(_radio_beat / 8.0) + seed_value % 4, 4)]
	var key_offset := seed_value % 7 - 3
	var pick: int = PICK[posmod(_radio_beat * (1 if seed_value % 2 == 0 else 3) + seed_value % 8, 8)]
	if chord == 9 and pick in [4,16]:
		pick -= 1
	_radio.pitch_scale = pow(2.0, (key_offset + chord + pick) / 12.0)
	_radio.play()
	if _radio_beat % 4 == 0:
		_bass.pitch_scale = pow(2.0, (key_offset + chord - 12) / 12.0)
		_bass.play()
	_radio_beat = (_radio_beat + 1) % 32
	_beat_elapsed += 0.28 + (seed_value % 10)*0.023

func sync_passenger(meters: float, mps: float, lateral: float, look_enabled := true, heading := 0.0) -> void:
	var dt := clampf(get_process_delta_time(), 0.0, 0.1)
	var smoothing := 1.0 - exp(-dt * 15.0)
	if absf(distance - meters) > 15.0:
		distance = meters
		position.x = lateral
	else:
		distance = lerpf(distance, meters, smoothing)
		position.x = lerpf(position.x, lateral, smoothing)
	rotation.y = lerp_angle(rotation.y,heading,smoothing)
	sync_passenger_pose(mps, look_enabled)

func sync_passenger_pose(mps: float, look_enabled := true) -> void:
	var dt := clampf(get_process_delta_time(), 0.0, 0.1)
	speed = clampf(mps, -REVERSE_SPEED, MAX_SPEED)
	on_foot = false
	_active = look_enabled
	if look_enabled: _pad_look(dt)
	_orient_wheels()
	_update_camera(dt, look_enabled)
	_update_sound(true, dt)

func _can_step(step: Vector3) -> bool:
	if step.is_zero_approx() or not is_inside_tree():
		return true
	var origin := to_global(_walk_pos + Vector3.UP * 0.88)
	_collision_query.from = origin
	_collision_query.to = origin + global_basis * (step + step.normalized() * 0.25)
	return get_world_3d().direct_space_state.intersect_ray(_collision_query).is_empty()

func _engine_revs() -> float:
	var velocity := absf(speed)
	var gear := clampi(floori(velocity / 7.0), 0, 4)
	return minf(6000.0, 900.0 + velocity * [440.0, 254.0, 175.0, 137.0, 115.0][gear])

func _dial_text(gauge: Node3D, at: Vector3, value: String, pixel: float) -> void:
	var label := Label3D.new()
	label.text = value
	label.pixel_size = pixel
	label.font_size = 34
	label.outline_size = 0
	label.modulate = Color("#e0d9c0")
	gauge.add_child(label)
	label.position = at

func _instrument(at: Vector3, radius: float, caption: String) -> Node3D:
	var gauge := Node3D.new()
	_body.add_child(gauge)
	gauge.position = at
	var bezel := _part(gauge, Vector3.ZERO, Vector3(radius,0.026,radius), _material("#a7ae9f"), _wheel_mesh)
	bezel.rotation.x = PI * 0.5
	var face := _part(gauge,Vector3(0,0,0.014),Vector3(radius*0.91,0.008,radius*0.91),_material("#25302d"),_wheel_mesh)
	face.rotation.x = PI * 0.5
	var ivory := _material("#eee5c8")
	for i in 9:
		var angle := lerpf(2.18, -2.18, i / 8.0)
		var mark := _part(gauge, Vector3(-sin(angle)*radius*0.77,cos(angle)*radius*0.77,0.021),
			Vector3(radius*0.055,radius*0.18,0.003),ivory)
		mark.rotation.z = angle
	var marks := ["0","30","60","90","120"] if caption == "km/h" else ["0","","3","","6"]
	if caption == "гПа":
		marks = ["995","","1015","","1035"]
	if caption == "БАК":
		marks = ["П","","½","","ПОЛ"]
	for i in marks.size():
		if marks[i] == "":
			continue
		var angle := lerpf(2.18,-2.18,i/4.0)
		_dial_text(gauge,Vector3(-sin(angle)*radius*0.55,cos(angle)*radius*0.55,0.023),marks[i],radius*0.0048)
	_dial_text(gauge,Vector3(0,-radius*0.41,0.022),caption,radius*0.005)
	var needle := Node3D.new()
	gauge.add_child(needle)
	_part(needle,Vector3(0,radius*0.34,0.025),Vector3(radius*0.065,radius*0.68,0.003),_material("#f4aa68"))
	return needle

func _build_driving_controls() -> void:
	var vinyl := _material("#3a4039")
	var wood := _material("#865539")
	var trim := _material("#c9c4a8")
	var fabric := _material("#937653")
	_part(_body,Vector3(0,1.11,-0.83),Vector3(1.72,0.27,0.39),vinyl)
	_part(_body,Vector3(0,1.14,-0.625),Vector3(1.67,0.15,0.021),wood)
	_speed_needle = _instrument(Vector3(-0.43,1.227,-0.601),0.107,"km/h")
	_rev_needle = _instrument(Vector3(-0.62,1.20,-0.604),0.071,"rpm")
	_fuel_needle = _instrument(Vector3(-0.26,1.20,-0.604),0.058,"БАК")
	_part(_body,Vector3(-0.44,1.12,-0.54),Vector3(0.066,0.075,0.17),vinyl)
	_pressure_needle = _instrument(Vector3(-0.09,1.21,-0.596),0.075,"гПа")
	_body.add_child(_pressure_label)
	_pressure_label.position = Vector3(-0.09,1.12,-0.59)
	_pressure_label.pixel_size = .00045
	_pressure_label.font_size = 34
	_pressure_label.modulate = Color("#eee5c8")
	_body.add_child(_steering_wheel)
	_steering_wheel.position = Vector3(-0.44,1.19,-0.465)
	_steering_wheel.rotation.x = -0.31
	var rim := TorusMesh.new()
	rim.inner_radius = 0.154
	rim.outer_radius = 0.178
	rim.rings = 32
	rim.ring_segments = 8
	_part(_steering_wheel,Vector3.ZERO,Vector3.ONE,vinyl,rim).rotation.x = PI/2
	for angle in [-1.4,1.4,PI]:
		var spoke := _part(_steering_wheel,Vector3(-sin(angle)*0.085,cos(angle)*0.085,0),Vector3(0.023,0.16,0.021),trim)
		spoke.rotation.z = angle
	_part(_steering_wheel,Vector3.ZERO,Vector3(0.095,0.052,0.04),wood)
	_part(_body,Vector3(0.04,1.125,-0.607),Vector3(0.27,0.1,0.025),vinyl)
	_part(_body,Vector3(0.04,1.138,-0.591),Vector3(0.16,0.026,0.008),_material("#a7af86"))
	for x in [-0.069,0.147]:
		var knob := _part(_body,Vector3(x,1.125,-0.58),Vector3(0.017,0.028,0.017),trim,_wheel_mesh)
		knob.rotation.x = PI/2
	for x in [0.29,0.65]:
		for i in 4:
			_part(_body,Vector3(x,1.18 + i*0.012,-0.607),Vector3(0.2,0.006,0.014),vinyl)
	_part(_body,Vector3(0.46,1.035,-0.619),Vector3(0.51,0.1,0.019),wood)
	_part(_body,Vector3(0.46,1.056,-0.602),Vector3(0.079,0.014,0.018),trim)
	_part(_body,Vector3(0,0.805,-0.12),Vector3(0.23,0.2,0.78),vinyl)
	_part(_body,Vector3(0,0.98,-0.32),Vector3(0.022,0.21,0.022),trim).rotation.x = -0.18
	_part(_body,Vector3(0,1.09,-0.34),Vector3(0.067,0.06,0.065),wood)
	for x in [-0.59,-0.43,-0.31]:
		_part(_body,Vector3(x,0.78,-0.78),Vector3(0.068,0.1,0.027),vinyl).rotation.x = -0.39
	for side in [-1,1]:
		var x := float(side)*0.44
		_part(_body,Vector3(x,0.86,0.12),Vector3(0.66,0.22,0.62),fabric)
		_part(_body,Vector3(x,1.12,0.40),Vector3(0.65,0.53,0.13),fabric).rotation.x = 0.10
		_part(_body,Vector3(x,1.48,0.44),Vector3(0.34,0.19,0.14),fabric)
		for pleat in range(-2,3):
			_part(_body,Vector3(x + pleat*0.10,1.13,0.325),Vector3(0.012,0.43,0.009),wood).rotation.x = 0.10
		for door_z in [-0.36,0.89]:
			_part(_body,Vector3(side*0.87,0.96,door_z),Vector3(0.06,0.35,1.09),wood)
			_part(_body,Vector3(side*0.80,0.97,door_z),Vector3(0.10,0.065,0.40),vinyl)
			_part(_body,Vector3(side*0.82,1.072,door_z-0.18),Vector3(0.03,0.031,0.13),trim)
	_part(_body,Vector3(0,0.88,1.04),Vector3(1.55,0.22,0.56),fabric)
	_part(_body,Vector3(0,1.13,1.35),Vector3(1.55,0.48,0.15),fabric)
	_part(_body,Vector3(0,1.71,-0.79),Vector3(0.035,0.11,0.034),vinyl)
	_part(_body,Vector3(0,1.66,-0.78),Vector3(0.28,0.085,0.036),vinyl)
	_part(_body,Vector3(0,1.66,-0.757),Vector3(0.25,0.065,0.012),_material("#8eaaa8"))

func _build_cabin() -> void:
	_build_driving_controls()
	for i in 3:
		var upgrade := Node3D.new()
		_body.add_child(upgrade)
		upgrade.visible = false
		_upgrades.append(upgrade)
	var steel := _material("#b1b8ae")
	var bottle := _material("#a6593c")
	_part(_upgrades[0], Vector3(-0.02,1.27,-0.87),Vector3(0.07,0.22,0.07),bottle,_wheel_mesh)
	_part(_upgrades[0], Vector3(-0.02,1.41,-0.87),Vector3(0.067,0.06,0.067),steel,_wheel_mesh)
	_part(_upgrades[1], Vector3(0.35,1.21,-0.92),Vector3(0.09,0.12,0.09),bottle,_wheel_mesh)
	for side in [-1,0,1]:
		var leaf := _part(_upgrades[1],Vector3(0.35+0.035*side,1.33,-0.92), Vector3(0.056,0.14,0.045),_material("#779663"))
		leaf.rotation.z = -side*0.52
	var amber := _material("#ffc46c")
	amber.emission_enabled = true
	amber.emission = Color("#ffc46c")
	for i in 8:
		var sag := sin(float(i)*PI/7.0)*0.07
		_part(_upgrades[2], Vector3(-0.73+i*0.21,1.72-sag,-0.95),Vector3(0.23,0.012,0.015), _material("#424848"))
		_part(_upgrades[2], Vector3(-0.73+i*0.21,1.69-sag,-0.95),Vector3(0.043,0.052,0.045), amber)
	_body.add_child(_pet_model)
	_pet_model.visible = false
	_pet_fur.roughness = 0.95
	_part(_pet_model, Vector3(0,0.27,0.09), Vector3(0.34,0.48,0.41),_pet_fur)
	_part(_pet_model, Vector3(0,0.59,-0.07), Vector3(0.37,0.31,0.32),_pet_fur)
	_part(_pet_model, Vector3(0,0.53,-0.24), Vector3(0.19,0.12,0.16),_material("#927e69"))
	var dark := _material("#292928")
	_part(_pet_model, Vector3(0,0.56,-0.33), Vector3(0.095,0.06,0.035), dark)
	for side in [-1,1]:
		var ear := _part(_pet_model, Vector3(0.12*side,0.79,-0.03),Vector3(0.12,0.18,0.12),_pet_fur)
		ear.rotation.z = -0.22*side
		_part(_pet_model,Vector3(0.108*side,0.62,-0.235),Vector3(0.046,0.046,0.028),dark)
		_part(_pet_model,Vector3(0.11*side,0.09,-0.12),Vector3(0.10,0.17,0.21),_pet_fur)
	var tail := _part(_pet_model,Vector3(0.16,0.33,0.32),Vector3(0.11,0.34,0.16),_pet_fur)
	tail.rotation.x = 0.52

func _position_pet() -> void:
	if _pet_model.visible:
		if on_foot:
			_pet_model.position = _walk_pos + Vector3(1.05,0,0.55).rotated(Vector3.UP,_look.x)
			_pet_model.position.y = _walk_pos.y
			_pet_model.rotation.y = _look.x
		else:
			_pet_model.position = Vector3(0.43,0.94,-0.04)
			_pet_model.rotation.y = 0.26

func sync_appearance(paint_index: int, dirt: float, pet: String, music: String, hour: float, interior_level: int = 0, weather: String = "Ясно", fuel_percent: float = 78.0) -> void:
	tank_percent = fuel_percent
	var paint: Color = PAINT_COLORS[posmod(paint_index, PAINT_COLORS.size())]
	set_paint(paint.lerp(Color("#897860"), clampf(dirt / 100.0,0.0,1.0)*0.77))
	if _pet_kind != pet:
		_pet_kind = pet
		_pet_model.visible = not pet.is_empty()
		var cat := pet.to_lower().contains("кот")
		_pet_fur.albedo_color = Color("#514b4c") if cat else Color("#dcdbcb")
		_pet_model.scale = Vector3.ONE*(0.68 if cat else 0.88)
		_position_pet()
	for i in _upgrades.size():
		_upgrades[i].visible = i < interior_level

	if _disc != music:
		_disc = music
		set_radio(not music.is_empty())
		_radio_beat = 0
		_beat_elapsed = 0.0
	night_lights(hour < 6.0 or hour >= 19.0 or weather == "Туман")

func _make_rain() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 604
	var pcm := PackedByteArray()
	pcm.resize(32000)
	var low := 0.0
	for i in 16000:
		low = lerpf(low,rng.randf_range(-1,1),0.23)
		var fade := clampf(minf(i,15999-i)/80.0,0.0,1.0)
		pcm.encode_s16(i*2,int(low*fade*27000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = 16000
	sound.data = pcm
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = 16000
	return sound
