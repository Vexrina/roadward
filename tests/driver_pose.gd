extends SceneTree

const Driver := preload("res://scenes/driver/driver.tscn")
var failed := 0

func _init() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	if not condition:
		push_error(label)
		failed += 1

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
	for action in ["eat","drink","rest"]:
		driver.play_action(action)
		for frame in 38: driver.sync_pose(.016,body,wheel,true,feet,1.21,false,true)
		check(driver.active_action == action, "Gesture holds for " + action)
		check(driver.bowl.visible == (action == "eat"), "Bowl visibility")
		check(driver.bottle.visible == (action == "drink"), "Flask visibility")
		for frame in 150: driver.sync_pose(.016,body,wheel,true,feet,1.21,false,true)
		check(driver.active_action.is_empty(), "Gesture completed")
	body.free()
	print("Driver checks: ", failed, " failures")
	quit(1 if failed else 0)
