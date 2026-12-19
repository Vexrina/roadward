extends SceneTree

const Driver := preload("res://scenes/driver/driver.tscn")
var failed := 0

func _init() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	if not condition:
		push_error(label)
		failed += 1

func _vehicle_gestures() -> void:
	var car := preload("res://scripts/vehicle/vehicle.gd").new()
	var trip := preload("res://scripts/journey/journey.gd").new()
	root.add_child(car)
	car.configure_trip(trip)
	car.reset_pose(0)
	var driver = car.driver
	check(driver.belt.visible and car.driver_state().visibility==0,"Belt fastened in the car")
	driver.play_action("shift")
	car._update_camera(.1,false)
	car._update_camera(.1,false)
	check(car._gear_lever.position.is_equal_approx(driver.lever_position()) and car._gear_lever.position!=car.config.gear_lever,"Shift lever follows gesture")
	check(driver.hand_centers[1].distance_to(car._gear_lever.global_position)<.065 and driver.grip_error.x<.018,"Right hand shifts while left holds wheel")
	for i in 5: car._update_camera(.1,false)
	check(car._gear_lever.position==car.config.gear_lever and driver.grip_error.length()<.018,"Hands return to wheel")
	car.on_foot = true
	car._walk_pos = Vector3(-2,0,0)
	for i in 10: car._update_camera(.1,false)
	check(not driver.belt.visible,"Remove belt on exit")
	check(trip.inventory.add("can_metal_20",1,"hand"),"Lift heavy fuel can")
	car._sync_payload()
	for i in 8:
		car._walk_pos.z -= .04
		car._update_camera(.016,false)
		var center: Vector3 = driver.hand_centers[0].lerp(driver.hand_centers[1],.5)
		check(driver.carrying and car.carried_can.global_position.distance_to(center)<.001,"Heavy load stays between hands")
	driver.hold_pour(true)
	for i in 22: car._update_camera(.1,false)
	check(driver.active_action=="pour" and not driver.bottle.visible and car.carried_can.global_basis.y.y<0,"Sustained pour with the real can")
	var remote = Driver.instantiate()
	root.add_child(remote)
	var state := car.driver_state()
	remote.sync_remote_action(state)
	check(remote.active_action=="pour" and remote.pouring and remote.carrying,"Passenger receives gesture")
	var serial: int = remote.action_serial
	remote.sync_remote_action(state)
	check(remote.action_serial==serial,"No replay on repeated snapshot")
	remote.free()
	driver.hold_pour(false)
	for i in 12: car._update_camera(.1,false)
	check(driver.active_action.is_empty() and car.carried_can.global_basis.y.y>.99,"Return fuel can upright")
	trip.inventory.remove("can_metal_20")
	car._sync_payload()
	car._update_camera(.1,false)
	check(not driver.carrying and car._cargo.held.transform==Transform3D.IDENTITY,"Release heavy object")
	for can_first in [true,false]:
		for id in (["can_plastic_5","hose"] if can_first else ["hose","can_plastic_5"]):
			check(trip.inventory.add(id,1,"hand"),"Lift "+id)
		car._sync_payload()
		var hose: Node3D = car._cargo._models[trip.inventory.first("hose")]
		var rest := hose.transform
		driver.hold_pour(true)
		for i in 9: car._update_camera(.1,false)
		var handle := car.carried_can.to_global(Vector3(-.04,.176,0))
		check(not driver.carrying and handle.distance_to(driver.hand_centers[1 if can_first else 0])<.001,"Light can stays in its own hand")
		check(hose.transform==rest and car._cargo.held.transform==Transform3D.IDENTITY,"Second item stays upright")
		driver.hold_pour(false)
		for i in 11: car._update_camera(.1,false)
		check(car.carried_can.transform==car._cargo.can_rest,"Return light can to hand")
		trip.inventory.remove("hose")
		trip.inventory.remove("can_plastic_5")
	car.free()

func _sleep_poses() -> void:
	var car := preload("res://scripts/vehicle/vehicle.gd").new()
	var trip := preload("res://scripts/journey/journey.gd").new()
	trip.vehicle_id = "van"
	root.add_child(car)
	car.configure_trip(trip)
	car.reset_pose(0)
	var driver = car.driver
	car.show_sleep("car",car)
	for i in 14: car._update_camera(.1,false)
	check(driver.sleep_blend==0 and driver.belt.visible,"Sleep upright on car seat")
	car.reset_pose(0)
	car.on_foot = true
	car._walk_pos = Vector3(-1.7,0,1.3)
	for i in 10: car._update_camera(.1,false)
	var standing: Transform3D = driver.global_transform
	var camera := car._camera.global_transform
	var remote = Driver.instantiate()
	root.add_child(remote)
	var bed := Node3D.new()
	root.add_child(bed)
	bed.global_position = Vector3(-3,.64,1.25)
	bed.rotation.y = 1.24
	for place in ["van","ground","bed","tent"]:
		car.show_sleep(place,bed)
		for i in 14: car._update_camera(.1,false)
		var hip: Vector3 = driver._joint(&"Hips")
		check(driver.sleep_blend>.99 and absf(hip.y-driver._joint(&"Head").y)<.1,"Recline "+place)
		if place=="van":
			check(car._bed.to_local(hip).distance_to(Vector3(0,.24,-.03))<.015,"Rest above van mattress")
		elif place=="ground": check(absf(hip.y-.15)<.02,"Ground level")
		else:
			remote.sync_remote_action(car.driver_state())
			check(remote.has_sleep_surface and remote.sleep_surface==driver.sleep_surface and hip.distance_to(bed.global_position)<.3,"Remote bed anchor "+place)
		for i in 16: car._update_camera(.1,false)
		check(driver.global_transform.is_equal_approx(standing) and car._camera.global_transform.is_equal_approx(camera),"Return to walking view "+place)
	car.show_driver_action("wheel","kit/inflate/2")
	remote.sync_remote_action(car.driver_state())
	check(remote.service_wheel==2,"Selected wheel in snapshot")
	remote.free()
	bed.free()
	car.free()

func _run() -> void:
	var body := Node3D.new()
	root.add_child(body)
	body.rotation.y = 1.21
	body.position = Vector3(15, 5, -32)
	var wheel := Node3D.new()
	body.add_child(wheel)
	wheel.position = Vector3(-.44,1.19,-.465)
	wheel.rotation.x = -.31
	var driver = Driver.instantiate()
	body.add_child(driver)
	var feet := Vector3(18,5,-32)
	for angle in [0.0, -deg_to_rad(34)*4.2, deg_to_rad(34)*4.2]:
		wheel.rotation.z = angle
		driver.sync_pose(0.016, body, wheel, false, feet, 1.21, false, true)
		print("Wheel ", rad_to_deg(angle), " degrees; L/R palm error(m) ", driver.grip_error)
		check(driver.grip_error.x < .018 and driver.grip_error.y < .018, "Both palms on wheel")
		var nearest := Geometry3D.get_closest_points_between_segments(driver._joint("Forearm_L"),driver._joint("Hand_L"),driver._joint("Forearm_R"),driver._joint("Hand_R"))
		check(nearest[0].distance_to(nearest[1]) > .072, "Crossed forearms maintain separate axes")
		var eye := body.to_global(Vector3(-.44,1.59,-.10))
		for side in ["_L", "_R"]:
			var segment := Geometry3D.get_closest_point_to_segment(eye,driver._joint("UpperArm"+side),driver._joint("Forearm"+side))
			check(segment.distance_to(eye) > .14, "Upper sleeve clears cockpit camera")
	check(not driver.heads.is_empty(), "Head mesh found")
	for part: MeshInstance3D in driver.find_children("DriverBody*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(index)
			check(not material.resource_name.begins_with("Kerchief"),"Scarf is on own-camera hidden mesh")
			if material.resource_name.begins_with("Skin"):
				var arrays := part.mesh.surface_get_arrays(index)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				for vertex_index: int in arrays[Mesh.ARRAY_INDEX]:
					check(vertices[vertex_index].y < 1.30,"Visible body skin contains only hands")
	for head in driver.heads:
		check(head.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "Own head hidden")
	driver.sync_pose(.016, body, wheel, false, feet, 1.21, false, false)
	for head in driver.heads:
		check(head.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "External silhouette includes head")
	driver.sync_pose(1,body,wheel,true,feet,1.21,false,true)
	check(driver.board_time == 0.0, "Exit transition begins")
	for frame in 40: driver.sync_pose(.016,body,wheel,true,feet,1.21,false,true)
	check(driver.global_position.distance_to(feet) < .15, "Walking body at local feet")
	driver.sync_pose(.05,body,wheel,true,feet,1.21,true,true)
	check(driver.posture_drop>0 and driver.posture_drop<.47,"Partial crouch")
	for frame in 5: driver.sync_pose(.05,body,wheel,true,feet,1.21,true,true)
	check(is_equal_approx(driver.posture_drop,.47),"Full crouch")
	for frame in 5: driver.sync_pose(.05,body,wheel,true,feet,1.21,false,true)
	check(is_zero_approx(driver.posture_drop),"Rise to standing")
	for id in ["greet","wave","point","life_pat","life_water","life_call","open_notebook","kit/heat","sleep","service","repair"]:
		driver.play_action(id)
		for i in 8: driver.sync_pose(.08,body,wheel,true,feet,1.21,false,true)
		check(not driver.active_action.is_empty() and driver.hand_centers[1].is_finite(),"Gesture "+id)
	var goal: Vector3 = driver._joint(&"UpperArm_R")+driver.global_basis.x.normalized()*.4
	driver._solve(&"UpperArm_R",&"Forearm_R",&"Hand_R",goal,Vector3.RIGHT)
	check(driver._joint(&"Hand_R").distance_to(goal)<.002,"Parallel pole fallback reaches wrist target")
	for action in ["eat","drink","rest"]:
		driver.play_action(action)
		for frame in 38: driver.sync_pose(.016,body,wheel,true,feet,1.21,false,true)
		check(driver.active_action == action, "Gesture holds for " + action)
		check(driver.bowl.visible == (action == "eat"), "Bowl visibility")
		check(driver.bottle.visible == (action == "drink"), "Flask visibility")
		for frame in 150: driver.sync_pose(.016,body,wheel,true,feet,1.21,false,true)
		check(driver.active_action.is_empty(), "Gesture completed")
	body.free()
	_vehicle_gestures()
	_sleep_poses()
	print("Driver checks: ", failed, " failures")
	quit(1 if failed else 0)
