extends SceneTree

const Vehicle = preload("res://scripts/vehicle/vehicle.gd")
var failures := PackedStringArray()

func _initialize() -> void:
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		push_error(label)

func _test() -> void:
	var car := Vehicle.new()
	root.add_child(car)
	if car._engine == null:
		car._setup_audio()
	_test_controls(car)
	car.reset_pose(250)
	for i in 200:
		car._advance(1.0/60.0,1.0,0.0,1)
		if cos(car.rotation.y) < -0.99: break
	check(cos(car.rotation.y) < -0.99, "Full steering turns car around")
	var turned_at := car.distance
	for i in 30: car._advance(1.0/60.0,1.0,0.0,0)
	check(car.distance < turned_at and car.speed > 0, "Forward gear returns along road")
	car.reset_pose(0)
	var nodes_before := car.find_children("*","",true,false).size()
	for i in 600:
		car._advance(1.0/60.0,1.0,0.0,0)
	check(is_equal_approx(car.speed, Vehicle.MAX_SPEED), "Maximum speed")
	check(is_equal_approx(car.position.z,-car.distance) and car.distance>200, "Travel coordinates")
	check(absf(car.position.x)<=Vehicle.ROAD_LIMIT, "Road bounds")
	var at_brake := car.distance
	for i in 180:
		car._advance(1.0/60.0,0.0,1.0,0)
	check(is_zero_approx(car.speed) and car.distance-at_brake<34, "Braking distance")
	car.toggle_foot()
	check(car.on_foot, "Exit")
	for i in 180:
		car._walk(1.0/60.0,Vector2.LEFT,false,false,false)
	check(car._walk_pos.x>=1.17,"Car blocks walker")
	car._walk(0.1,Vector2.ZERO,false,false,true)
	check(car._walk_pos.y>0, "Jump")
	for i in 3600:
		car._walk(1.0/60.0,Vector2.RIGHT,true,false,false)
	check(is_zero_approx(car._walk_pos.y), "Landing")
	check(car._walk_pos.length()<65.01 and not car.toggle_foot(), "Walking range and boarding distance")
	for i in 710:
		car._walk(1.0/60.0,Vector2.LEFT,true,false,false)
	check(car.toggle_foot() and not car.on_foot,"Return to car")
	car.reset_pose(450)
	check(car.distance==450 and car.position.z==-450 and is_zero_approx(car.position.x),"Restore pose")
	car._advance(0.1,1.0,0.0,0)
	var parked := car.distance
	car.drive(4.0,false)
	check(is_zero_approx(car.speed) and is_equal_approx(car.distance, parked), "Paused motion")
	car.cockpit = true
	car._update_camera(1.0,true)
	check(not car._windows[0].visible and car._camera.position.z<0, "Cockpit visibility")
	car.night_lights(true)
	check(car._lights[0].visible, "Headlights")
	car.sync_passenger(1900.0, 17.0, -2.0)
	check(car.distance==1900 and car.speed==17.0 and car.position.x==-2.0,"Passenger sync")
	car.set_paint(Color.RED)
	check(car._paint.albedo_color.is_equal_approx(Color.RED), "Vehicle customization")
	car.sync_appearance(2, 0, "Белая лайка", "Степь", 23, 3, "Дождь")
	check(car._pet_model.visible and car._upgrades[2].visible and car._radio_on and car._lights[1].visible, "Dog, cabin upgrades, music and night lighting")
	car.drive(0.016,true)
	check(car._radio.playing and car._bass.playing and car._rain_player.playing and car._engine.playing,"Audio mix enabled")
	var initial_note := car._radio.pitch_scale
	for i in 35:
		car.drive(1.0/60.0,true)
	check(car._radio_beat>=2 and not is_equal_approx(car._radio.pitch_scale,initial_note), "Musical sequence progresses")
	car.drive(0.016,false)
	check(not car._radio.playing and not car._rain_player.playing and not car._engine.playing,"Paused audio")
	var clean := car._paint.albedo_color
	car.sync_appearance(2, 97, "Чёрный кот", "", 11, 0)
	check(not car._radio_on and not car._upgrades[0].visible and not clean.is_equal_approx(car._paint.albedo_color), "Dirty paint and removed upgrades")
	check(car._pet_model.scale.x < 0.8, "Cat model")
	car.sync_appearance(2,0,"","",11)
	check(not car._pet_model.visible and not car._lights[0].visible, "Clear companion and day lighting")
	car.speed_limit_factor = 0.25
	for i in 300:
		car._advance(1.0/60.0,1.0,0.0,0)
	check(is_equal_approx(car.speed, Vehicle.MAX_SPEED*0.25), "Mechanical speed penalty")
	check(car._make_rain().data.size()==32000, "Bounded rain sound loop")
	car.reset_pose(0.0)
	car.toggle_foot()
	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1,3,7)
	collider.shape = shape
	wall.add_child(collider)
	root.add_child(wall)
	wall.position = Vector3(4.0,1.3,0)
	await physics_frame
	await physics_frame
	for i in 35:
		car._walk(1.0/60.0,Vector2(1,-1),true,false,false)
	check(car._walk_pos.x < 3.5 and car._walk_pos.z < -1.0,"Wall blocks and slides diagonal walker")
	wall.free()
	for music in [false,true]:
		var stream := car._make_sound(music)
		check(stream.data.size()==stream.loop_end*2 and stream.loop_end>0, "Bounded sound loop")
	check(car.find_children("*","",true,false).size()==nodes_before, "No node growth")
	car.free()
	if failures.is_empty():
		print("PASS vehicle drive, walk, camera, passenger, paint, lights, sound")
	quit(0 if failures.is_empty() else 1)

func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _button(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _physical_key(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _test_controls(car: Vehicle) -> void:
	car.reset_pose(0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.1)
	car.drive(0.1,true)
	check(is_zero_approx(car.speed), "Trigger deadzone")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.5)
	car.drive(0.1,true)
	var half_gas := car.speed
	car.reset_pose(0.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(JOY_AXIS_LEFT_X, 1.0)
	for i in 12:
		car.drive(0.1,true)
	check(half_gas > 0.0 and half_gas < 0.7 and car.speed > 5.0 and car.position.x > 0.0,"Analog acceleration and steering")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	for i in 12:
		car.drive(0.1,true)
		if is_zero_approx(car.speed):
			break
	check(is_zero_approx(car.speed), "Trigger brake")
	car.reset_pose(265.0)
	for i in 40:
		car.drive(0.1,true)
	check(car.distance < 251.0 and is_equal_approx(car.speed,-Vehicle.REVERSE_SPEED), "Reverse to missed stop via LT")
	car.distance = 0.04
	var last_step := car.drive(0.1,true)
	check(is_equal_approx(last_step,-0.04) and car.distance == 0.0 and car.speed == 0.0, "Reverse clamps distance and signed step")
	check(car.drive(0.1,true) == 0.0, "Reverse cannot leave start")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	car.distance = 30.0
	_physical_key(KEY_S,true)
	check(car.drive(0.1,true) < 0.0, "Keyboard S reverses")
	_physical_key(KEY_S,false)
	_physical_key(KEY_SPACE,true)
	for i in 15:
		car.drive(0.1,true)
	check(car.speed == 0.0 and car.drive(0.1,true) == 0.0, "Space only brakes")
	_physical_key(KEY_SPACE,false)
	_button(JOY_BUTTON_RIGHT_STICK,true)
	_button(JOY_BUTTON_RIGHT_STICK,false)
	check(car.cockpit, "Stick click enters cockpit")
	_axis(JOY_AXIS_RIGHT_X,0.8)
	car.drive(0.1,true)
	check(absf(car._look.x)>0.1,"Analog orbit")
	_axis(JOY_AXIS_RIGHT_X,0.0)
	var mouse := InputEventMouseMotion.new()
	mouse.button_mask = 0
	mouse.relative = Vector2(30,0)
	car._look = Vector2.ZERO
	car.mouse_sensitivity = 2.0
	car._unhandled_input(mouse)
	check(is_equal_approx(car._look.x,-0.3),"Mouse sensitivity")
	car.cockpit = false
	for yaw in [0.0, PI / 2, PI]:
		car._look = Vector2(yaw, 0)
		car._update_camera(0.016,true)
		var center_ray := car._camera.global_position.direction_to(car.to_global(Vector3(0, 1.12, 0)))
		check(center_ray.dot(-car._camera.global_basis.z) > 0.99999, "Orbit aims at vehicle center")
	car.cockpit = true
	car.mouse_sensitivity = 1.0
	car.distance = 1.0
	car.speed = 18.0
	car.camera_shake_enabled = true
	car._update_camera(0.1,true)
	var shake_y := car._camera.position.y
	car.camera_shake_enabled = false
	car._update_camera(0.1,true)
	check(not is_equal_approx(shake_y,car._camera.position.y),"Disable camera shake")
	car.toggle_foot()
	for i in 15: car.drive(0.1,true)
	check(car.on_foot, "Finish braking before walking")
	_axis(JOY_AXIS_LEFT_Y,-0.1)
	var before := car._walk_pos
	car.drive(0.1,true)
	check(car._walk_pos.is_equal_approx(before),"Walking stick deadzone")
	_axis(JOY_AXIS_LEFT_Y,-1.0)
	_button(JOY_BUTTON_LEFT_STICK,true)
	car.drive(0.1,true)
	var running := before.z - car._walk_pos.z
	_button(JOY_BUTTON_LEFT_STICK,false)
	_button(JOY_BUTTON_B,true)
	car.drive(0.1,true)
	check(running > 0.5 and is_equal_approx(car._camera.position.y,1.08),"Run and crouch on foot")
	_button(JOY_BUTTON_B,false)
	_button(JOY_BUTTON_A,true)
	car.drive(0.1,true)
	check(car._walk_pos.y>0, "Gamepad jump")
	_button(JOY_BUTTON_A,false)
	_axis(JOY_AXIS_LEFT_Y,0.0)
	car.cockpit = false
	car.reset_pose(0.0)
