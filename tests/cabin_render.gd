extends "res://tests/camp_drive.gd"

# Physics poses update at 60 Hz. Probe the interpolated transforms on render frames.
func scenario() -> void:
	game.journey.route_seed = 107
	game.journey.hour = 8.5
	game.begin()
	car.apply_route_pose({"edge_id":"approach","arc_m":3.0,"lateral_m":0.0,"heading":0.0,"direction":1})
	car.cockpit = true
	car.set_process_unhandled_input(false)
	car._look = Vector2.ZERO
	car.camera_shake_enabled = false
	car._update_camera(1,false)
	car.reset_physics_interpolation()
	car.speed = 9
	game.set_physics_process(true)
	var previous := Vector3.ZERO
	var stationary := 0
	var seat_error := 0.0
	var max_grip_error := 0.0
	var wheel_start := Transform3D.IDENTITY
	var driver_start := Vector3.ZERO
	var wheel_drift := 0.0
	var driver_drift := 0.0
	for frame in 248:
		await process_frame
		control("rw_gas",.32 if car.speed<9 else 0)
		var eye: Transform3D = car._camera.get_global_transform_interpolated()
		var wheel: Transform3D = eye.affine_inverse()*car._steering_wheel.get_global_transform_interpolated()
		var pose: Transform3D = car._body.get_global_transform_interpolated()
		var torso: Vector3 = eye.affine_inverse()*car.driver.get_global_transform_interpolated().origin
		if frame == 40:
			wheel_start = wheel
			driver_start = torso
		elif frame > 40:
			if eye.origin.distance_to(previous)<.001: stationary+=1
			seat_error=maxf(seat_error,eye.origin.distance_to(pose*car.DRIVER_EYE))
			max_grip_error=maxf(max_grip_error,maxf(car.driver.grip_error.x,car.driver.grip_error.y))
			wheel_drift=maxf(wheel_drift,wheel.origin.distance_to(wheel_start.origin))
			driver_drift=maxf(driver_drift,torso.distance_to(driver_start))
		previous = eye.origin
	print("render=90 physics=60 flat z=",car.position.z," samples=207 stalled_frames=",stationary,
		" eye_seat_m=",seat_error," wheel_drift_m=",wheel_drift," torso_drift_m=",driver_drift," palm_error_m=",max_grip_error)
	if "--baseline" not in OS.get_cmdline_user_args():
		require(stationary==0 and seat_error<.0022 and max_grip_error<.018,"Coherent interpolated cockpit")
		require(wheel_drift<.003 and driver_drift<.003,"Flat-road wheel and torso remain steady")
	control("rw_gas",0)
	game.set_physics_process(false)
