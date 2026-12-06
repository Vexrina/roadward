extends "res://tests/camp_drive.gd"

# Same inputs, physics clock and fixed movie frame rate in all three runs.
func scenario() -> void:
	game.journey.route_seed = 107
	game.journey.hour = 8.5
	game.begin()
	game.hud.hide()
	car.apply_route_pose({"edge_id":"approach","arc_m":5.0,"lateral_m":0.0,"heading":0.0,"direction":1})
	car.cockpit = true
	car.set_process_unhandled_input(false)
	var tag := str(OS.get_cmdline_user_args()[0])
	car.camera_shake_enabled = tag == "before"
	car._look = Vector2.ZERO
	car._update_camera(1,false)
	car.speed = 9
	var csv := FileAccess.open("res://dist/prival/cabin-"+tag+".csv",FileAccess.WRITE)
	csv.store_line("tick,arc,speed,y,pitch,roll,seat_offset_y,cam_pitch,cam_y,hand_error")
	game.set_physics_process(true)
	for tick in 830:
		control("rw_gas",1.0 if tick >= 250 and tick < 560 else (0.32 if tick < 250 and car.speed < 9.0 else 0.0))
		brake(tick >= 560)
		await physics_frame
		var rel: Transform3D = car.physical_pose().affine_inverse()*car._camera.global_transform
		var err := maxf(car.driver.grip_error.x,car.driver.grip_error.y)
		csv.store_csv_line(PackedStringArray([str(tick),str(car._arc_m),str(car.speed),str(car.position.y),str(car._body.rotation.x),str(car._body.rotation.z),str(rel.origin.y-car.DRIVER_EYE.y),str(car._camera.global_rotation.x),str(car._camera.global_position.y),str(err)]))
	game.set_physics_process(false)
	brake(false)
	control("rw_gas",0)
	print("final arc ",car._arc_m," speed ",car.speed)


