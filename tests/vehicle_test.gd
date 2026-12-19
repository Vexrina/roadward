extends SceneTree

const Vehicle = preload("res://scripts/vehicle/vehicle.gd")
const Journey = preload("res://scripts/journey/journey.gd")
class TestRoad extends Node3D:
	var graph = preload("res://scripts/world/route_graph.gd").new(107, 1)
	var grade := 0.0
	var lake_depth := 0.0
	func ground_height(_x: float, z: float) -> float:
		return -z * grade
	func water_depth(_x: float, _z: float) -> float:
		return lake_depth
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
	for i in 300:
		car.speed = 4.0
		car._advance(1.0/60.0,0.0,0.0,1)
		if cos(car.rotation.y) < -0.99: break
	check(cos(car.rotation.y) < -0.99, "Full steering turns car around")
	var turned_at := car.distance
	for i in 30: car._advance(1.0/60.0,1.0,0.0,0)
	check(car.distance < turned_at and car.speed > 0, "Forward gear returns along road")
	car.reset_pose(0)
	var nodes_before := car.find_children("*","",true,false).size()
	var to_hundred := 0.0
	for i in 720:
		car._advance(1.0/60.0,1.0,0.0,0)
		if to_hundred == 0 and car.speed*3.6 >= 100: to_hundred = (i+1)/60.0
	check(to_hundred >= 8.0 and to_hundred <= 12.0, "0–100 km/h in 8–12 s")
	check(is_equal_approx(car.speed, car.config.top_speed_mps), "Maximum speed")
	check(is_equal_approx(car.position.z,-car.distance) and car.distance>200, "Travel coordinates")
	check(absf(car.position.x) < 0.01, "Straight-line tracking")
	var at_brake := car.distance
	for i in 270:
		car._advance(1.0/60.0,0.0,1.0,0)
	check(is_zero_approx(car.speed) and car.distance-at_brake > 56 and car.distance-at_brake < 64, "Dry emergency stopping distance from 115 km/h")
	car.toggle_foot()
	check(car.on_foot, "Exit")
	for i in 180:
		car._walk(1.0/60.0,Vector2.RIGHT,false,false,false)
	check(car._walk_pos.x<=-1.17,"Car blocks walker")
	car._walk(0.1,Vector2.ZERO,false,false,true)
	check(car._walk_pos.y>0, "Jump")
	for i in 3600:
		car._walk(1.0/60.0,Vector2.LEFT,true,false,false)
	check(is_zero_approx(car._walk_pos.y), "Landing")
	check(car._walk_pos.length()>300 and not car.toggle_foot(), "Walking beyond shoulder and boarding distance")
	for i in 3600:
		car._walk(1.0/60.0,Vector2.RIGHT,true,false,false)
	check(car.toggle_foot() and not car.on_foot,"Return to car")
	car.reset_pose(450)
	check(car.distance==450 and car.position.z==-450 and is_zero_approx(car.position.x),"Restore pose")
	car._advance(0.1,1.0,0.0,0)
	var parked := car.distance
	car.drive(4.0,false)
	check(is_zero_approx(car.speed) and is_equal_approx(car.distance, parked), "Paused motion")
	car.cockpit = true
	car._update_camera(1.0,true)
	check(not car._windows[0].visible and car.to_local(car._camera.global_position).distance_to(car.DRIVER_EYE) < 0.15, "Driver eye position")
	car.night_lights(true)
	check(car._lights[0].visible, "Headlights")
	car.sync_passenger(1900.0, 17.0, -2.0)
	check(car.distance==1900 and car.speed==17.0 and car.position.x==-2.0,"Passenger sync")
	car.set_paint(Color.RED)
	check(car._paint.albedo_color.is_equal_approx(Color.RED), "Vehicle customization")
	car.set_environment_sample({"sound":0.65})
	car.sync_appearance(2, 0, "Белая лайка", "Степь", 23, 3, "Дождь")
	check(car._pet_model.visible and car._upgrades[2].visible and car._radio_on and car._lights[1].visible, "Dog, cabin upgrades, music and night lighting")
	car.drive(0.016,true)
	check(car._music.playing and car._music.stream is AudioStreamOggVorbis and car._rain_player.playing and car._engine.playing,"Audio mix enabled")
	var initial_track := car._music.stream
	car._music.finished.emit()
	check(car._track==1 and car._music.stream!=initial_track and car._music.playing, "Album advances to a distinct track")
	car.drive(0.016,false)
	check(car._music.stream_paused and not car._rain_player.playing and not car._engine.playing,"Paused audio")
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
	wall.position = Vector3(-4.0,1.3,0)
	await physics_frame
	await physics_frame
	for i in 35:
		car._walk(1.0/60.0,Vector2(-1,-1),true,false,false)
	check(car._walk_pos.x > -3.5 and car._walk_pos.z < -1.0,"Wall blocks and slides diagonal walker")
	car.reset_pose(0.0)
	car.rotation.y = PI/2
	for i in 120:
		car._advance(1.0/60,1,0,0)
	check(car.position.x < -0.3 and car.position.x > -1.5 and car.speed < 0.2,"Bumper stops at wall (x=%f, v=%f)" % [car.position.x,car.speed])
	wall.free()
	for music in [false,true]:
		var stream := car._make_sound(music)
		check(stream.data.size()==stream.loop_end*2 and stream.loop_end>0, "Bounded sound loop")
	check(car.find_children("*","",true,false).size()==nodes_before, "No node growth")
	test_route_motion(car)
	await test_suspension(car)
	car.free()
	# Let the audio mixer release queued playbacks after the vehicle leaves the tree.
	await create_timer(0.25).timeout
	if failures.is_empty():
		print("PASS vehicle drive, walk, camera, passenger, paint, lights, sound")
	quit(0 if failures.is_empty() else 1)

func test_suspension(car: Vehicle) -> void:
	# A raised layer-4 deck catches the rays two metres above the test ground.
	var deck := StaticBody3D.new()
	deck.collision_layer = 4
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(30, 0.2, 160)
	collider.shape = shape
	deck.add_child(collider)
	root.add_child(deck)
	deck.position = Vector3(0, 1.9, -60)
	await physics_frame
	await physics_frame
	car.reset_pose(0.0)
	car.position.y = 3.5
	for i in 12:
		car._advance(1.0 / 60.0, 1.0, 0.0, 1.0)
	check(car.wheel_contacts == 0 and is_zero_approx(car.speed) and car.position.y < 3.5,
		"Airborne wheels receive no traction and the sprung mass falls")
	for i in 180:
		car._advance(1.0 / 60.0, 0.0, 1.0, 0.0)
	check(car.wheel_contacts == 4 and absf(car.position.y - 2.0) < 0.015,
		"Four contact rays settle on the visible test deck")
	for i in 180:
		car._advance(1.0 / 60.0, 1.0, 0.0, 0.0)
	var launch := car.speed
	var brake_at := car.distance
	for i in 180:
		car._advance(1.0 / 60.0, 0.0, 1.0, 0.0)
	var stopping := car.distance - brake_at
	check(launch > 10.0 and launch < 12.5 and car.speed == 0.0 and stopping > 6.0 and stopping < 9.0,
		"Deck acceleration and emergency stop")
	var radii: Array[float] = []
	for entry_speed: float in [4.0, 20.0]:
		car.reset_pose(45.0)
		car.position.y = 2.0
		for i in 60:
			car.speed = entry_speed
			car._advance(1.0 / 60.0, 0.0, 0.0, 1.0)
		radii.append(Vehicle.WHEELBASE / tan(car.actual_steer_angle))
		check(is_equal_approx(car._steering_wheel.rotation.z, -car.actual_steer_angle * 4.2)
			and is_equal_approx(car._wheels[0].basis.x.z, sin(car.actual_steer_angle)),
			"Cabin and front axle display the effective steering angle")
	check(radii[1] > 4.0 * radii[0], "High-speed turning radius reflects available tyre grip")
	car.reset_pose(45)
	car.position.y = 2.0
	car.speed = -2.0
	var old_spin := car._spin
	car._advance(1.0 / 60.0, 0, 0, 0)
	check(is_equal_approx(angle_difference(old_spin, car._spin), car.traveled_length / car.config.wheel_radius),
		"Reverse tyre rotation follows signed travel")
	print("Ray suspension: 3 s launch %.2f m/s; stop %.2f m; turn radii at 4/20 m/s %.2f/%.2f m" % [
		launch, stopping, radii[0], radii[1]])
	deck.free()

func test_route_motion(car: Vehicle) -> void:
	var road := TestRoad.new()
	car.road_world = road
	car.speed_limit_factor = 1.0
	road.grade = -0.21
	car.reset_pose(0.0)
	car._body.rotation.x = atan(road.grade)
	var previous_weather := car.environment_sample
	car.environment_sample = {"wetness":1.0}
	for tick in 180: car._advance(1.0/60,0,0,0,1.0)
	check(car.speed < -.5 and car.position.z > 1, "Reverse hill start on a wet approach")
	car.environment_sample = previous_weather
	road.grade = -0.09
	car.reset_pose(0.0)
	var min_contacts := 4
	for tick in 240:
		car.speed = 15.0
		car._advance(1.0/60,0,0,0)
		if tick >= 60:
			min_contacts = mini(min_contacts, car.wheel_contacts)
	check(min_contacts == 4, "Suspension keeps four contacts on sustained nine percent descent")
	road.grade = 0.0
	var j := Journey.new()
	# Produced by the save_game writer from the v0.2.0 tag.
	check(j.load_game("res://tests/fixtures/journey_v020.json"), "Load real v0.2.0 save")
	car.reset_pose(j.distance)
	car.position.x = j.car_x
	car.rotation.y = j.car_heading
	car.restore_legacy_route(j.segment_id)
	check(car.route_pose().edge_id == "camp" and car.position.distance_to(Vector3(250,0,-1150)) < 0.1
		and is_equal_approx(car.rotation.y, -0.3) and j.trunk_fuel == 25 and j.camp_stories["camp:107:0"] == 2,
		"Migrate v0.2.0 camp position, heading, cargo and conversation")
	var curve: Curve3D = road.graph.curves["shelter/8"]
	var arc := curve.get_baked_length() * 0.55
	var tangent := car._tangent(curve, arc)
	car.apply_route_pose({"edge_id":"shelter/8", "arc_m":arc, "direction":1,
		"lateral_m":0.0, "heading":atan2(-tangent.x,-tangent.z)})
	j.distance = car.distance
	var initial_fuel := j.fuel
	var initial_rate := j.vehicle_config.fuel_rate(0.0,j.inventory.cargo_mass()) as float
	var initial_oil := j.oil
	var initial_tires := j.tires
	var tire_rate: float = Journey.TIRE_RATE * (1.0+j.inventory.cargo_mass()/j.vehicle_config.mass_kg)
	var initial_odometer := j.odometer
	var previous := car.position
	var measured := 0.0
	for gear: int in [1,-1]:
		car.speed = gear * 4.0
		for i in 375:
			var pose := car.route_pose()
			var target := curve.sample_baked(clampf(pose.arc_m + gear * 3, 0, curve.get_baked_length()))
			var bearing := car.position.direction_to(target) * gear
			var steer := -gear * angle_difference(car.rotation.y, atan2(-bearing.x, -bearing.z)) * 2
			car.speed = gear * 4.0
			var moved := car._advance(1.0/60, 0, 0, clampf(steer, -1, 1))
			measured += previous.distance_to(car.position)
			previous = car.position
			j.travel(moved, car.traveled_length)
		if gear == 1:
			check(car.route_pose().arc_m > arc + 22 and car.distance < -curve.sample_baked(arc).z,
				"Independent branch advances in arc while highway coordinate decreases (arc=%f, distance=%f from %f, edge=%s)" % [car.route_pose().arc_m,car.distance,-curve.sample_baked(arc).z,car.route_pose().edge_id])
	check(absf(car.route_pose().arc_m - arc) < 1 and car.route_pose().direction == 1,
		"Reverse gear retraces arc while vehicle keeps facing B")
	check(measured > 45 and is_equal_approx(j.odometer - initial_odometer, measured)
		and is_equal_approx(initial_fuel - j.fuel, measured * initial_rate)
		and is_equal_approx(initial_oil - j.oil, measured * Journey.OIL_RATE)
		and is_equal_approx(initial_tires - j.tires, measured * tire_rate), "Curve and reverse odometer, fuel and loaded tyre wear")
	j.route_pose = car.route_pose()
	j.record_stop_visit("lookout:107:8")
	var slot := "user://roadward_route_pose_%d.json" % OS.get_process_id()
	check(j.save_game(slot), "Save far branch")
	var restored := Journey.new()
	check(restored.load_game(slot), "Reload far branch")
	car.reset_pose(0)
	car.apply_route_pose(restored.route_pose)
	check(car.position.distance_to(previous) < 0.02 and car.route_pose().edge_id == "shelter/8"
		and restored.stop_visits["lookout:107:8"] == 1 and restored.trunk_fuel == 25, "Restore pose, cargo and visits")
	check(restored.save_game(slot) and j.load_game(slot) and j.route_pose == restored.route_pose
		and is_equal_approx(j.odometer, restored.odometer), "Second save and reload preserves new format")
	for suffix in ["", ".bak"]:
		if FileAccess.file_exists(slot + suffix): DirAccess.remove_absolute(slot + suffix)
	car.reset_pose(22)
	car.speed = 3.0
	for i in 700:
		car.speed = 3.0
		car._advance(1.0/60,0,0,1)
		if cos(car.rotation.y) < -0.995: break
	check(car.route_pose().direction == -1 and cos(car.rotation.y) < -0.995, "Shoulder permits physical U-turn")
	var before := car.route_pose()
	car._advance(0.1,1,0,0)
	check(car.route_pose().arc_m < before.arc_m, "Forward gear travels toward A")
	car.apply_route_pose({"edge_id":"trunk/2", "arc_m":3, "direction":-1, "lateral_m":-1, "heading":PI})
	for i in 120:
		car.speed = 4
		car._advance(1.0/60,0,0,0)
	check(car.route_pose().edge_id == "trunk/1" and car.route_pose().direction == -1,
		"Oncoming vehicle takes connected southbound exit")
	for i in 120:
		car.speed = -4
		car._advance(1.0/60,0,0,0)
	check(car.route_pose().edge_id == "trunk/2" and car.route_pose().direction == -1
		and absf(car.route_pose().arc_m - 3) < 0.1, "Reverse gear crosses junction in opposite direction")
	road.graph._add("crossing", "isolated/a","isolated/b", Vector3(-5,0,-20),Vector3(5,0,-20))
	car.reset_pose(17)
	for i in 90:
		car.speed = 4
		car._advance(1.0/60,0,0,0)
	check(car.route_pose().edge_id == "approach" and car.route_pose().arc_m > 22,
		"Intersecting geometry without a node cannot transfer vehicle")
	car.reset_pose(150)
	car.rotation.y = -PI/2
	for i in 1050:
		car._advance(1.0/60,1,0,0)
	check(car.position.x > 100 and car._road_distance > 20 and car.speed < Vehicle.MAX_SPEED * 0.70,
		"Car can leave the asphalt and sustain a reduced cross-country speed (x=%f, offset=%f, v=%f)" % [car.position.x,car._road_distance,car.speed])
	var wild_pose := car.route_pose()
	var wild_position := car.position
	car.reset_pose(0)
	car.apply_route_pose(wild_pose)
	check(car.position.distance_to(wild_position) < 0.01,"Restore off-road location")
	car.reset_pose(150)
	car.speed = 8.0
	for i in 60:
		car._advance(1.0/60,0,0,0)
	var coast := car.speed
	road.grade = 0.18
	car.reset_pose(150)
	car.speed = 8.0
	for i in 60:
		car._advance(1.0/60,0,0,0)
	check(car.speed < coast - 1.0 and car._body.rotation.x > 0.12 and car.position.y > 27,
		"Grade slows the car and pitches the chassis uphill")
	road.lake_depth = 1.2
	var lake_position := car.position
	for i in 240:
		car._advance(1.0/60,1,0,0)
	check(car.speed == 0 and car.position.distance_to(lake_position) > 0.1,"Flooded vehicle coasts to a stop below waterline")
	var settled := car.position
	car._advance(1.0/60,1,0,0)
	check(car.position.is_equal_approx(settled),"Flooded engine cannot restart underwater")
	car.road_world = null
	road.free()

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
	check(half_gas > 0.0 and half_gas < 0.7 and car.speed > 4.2 and car.speed < 4.75 and car.position.x > 0.0,"Analog acceleration and steering")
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
	check(is_equal_approx(last_step,-0.04) and car.distance == 0.0 and car.position.z > 0, "Reverse continues south of the starting station")
	check(car.drive(0.1,true) == 0.0 and car.traveled_length > 0.0, "Odometer counts travel beyond the highway origin")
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
	var eye := car.smoothed_head()
	car.camera_shake_enabled = false
	car._update_camera(0.1,true)
	check(car._camera.global_position.distance_to(eye) < 0.13, "Seated camera tracks the damped head")
	car.toggle_foot()
	for i in 22: car.drive(0.1,true)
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
	check(running > 0.5 and absf(car.to_local(car._camera.global_position).y - 1.08) < 0.02,"Run and crouch on foot")
	_button(JOY_BUTTON_B,false)
	_button(JOY_BUTTON_A,true)
	car.drive(0.1,true)
	check(car._walk_pos.y>0, "Gamepad jump")
	_button(JOY_BUTTON_A,false)
	_axis(JOY_AXIS_LEFT_Y,0.0)
	car.cockpit = false
	car.reset_pose(0.0)
