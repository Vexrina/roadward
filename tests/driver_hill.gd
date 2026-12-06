extends "res://tests/camp_drive.gd"

const DT := 1.0 / 30.0

func scenario() -> void:
	game.journey.route_seed = 107
	game.begin()
	car.cockpit = true
	car.camera_shake_enabled = false
	var edge: String = game.world.graph.legacy_edge(Vector3(0,0,-160),"main")
	var curve: Curve3D = game.world.graph.curves[edge]
	var start := curve.get_closest_offset(Vector3(0,0,-160))
	var tangent: Vector3 = car._tangent(curve,start)
	var heading := atan2(-tangent.x,-tangent.z)
	car.apply_route_pose({"edge_id":edge,"arc_m":start,"heading":heading,"direction":1,"lateral_m":0})
	car._update_camera(1,false)
	print("Uphill seed 107 edge ",edge," arc ",start," start ",car.position)
	var initial: Vector3 = car.position
	var worst := 0.0
	var csv := PackedStringArray(["frame,x,y,z,speed,body_pitch,eye_y,camera_y,driver_y"])
	for frame in 135:
		var arc := curve.get_closest_offset(Vector3(car.position.x,0,car.position.z))
		var goal := curve.sample_baked(arc+5)
		var steer := -angle_difference(car.rotation.y,atan2(car.position.x-goal.x,car.position.z-goal.z))*2.0
		car._advance(DT,1.0 if frame<85 else 0.0,1.0 if frame>=85 else 0.0,clampf(steer,-1,1))
		car._look = Vector2(.7*sin(frame*.06),-.65*sin(frame*.025))
		car._update_camera(DT,true)
		var seat: Vector3 = car.physical_pose()*car.DRIVER_EYE
		worst = maxf(worst,absf(car.smoothed_head().y-seat.y))
		csv.append("%d,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f"%[frame,car.position.x,car.position.y,car.position.z,car.speed,car._body.rotation.x,seat.y,car._camera.global_position.y,car.driver.global_position.y])
		await process_frame
	print("Climb ",car.position.y-initial.y," m, maximum eye lag ",worst," m")
	var tag := "before" if "--baseline" in OS.get_cmdline_user_args() else "after"
	var folder := "res://dist/ride-fixes"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var output := FileAccess.open(folder+"/driver-"+tag+".csv",FileAccess.WRITE)
	output.store_string("\n".join(csv))
	require(car.position.y>initial.y+.3,"Climb while accelerating")
	if tag=="after": require(worst<=.026,"Eye remains within seated clearance")

	if tag=="after":
		for direction in [0.0,PI]: await check_door(direction,initial)
		for segment in [[0.0,PI],[160.0,PI]]:
			car.reset_pose(segment[0])
			car.rotation.y=segment[1]
			var first_y: float=car.position.y
			for tick in 65:
				car._advance(DT,1,0,0)
				car._update_camera(DT,true)
				require(absf(car._camera.global_position.y-(car.physical_pose()*car.DRIVER_EYE).y)<.027,"Eye clearance on flat and descent")
			print("Control grade height change ",car.position.y-first_y)
		car.toggle_foot()
		for tick in 120: car.drive(DT,true)
		require(car.on_foot and car._walk_pos.x<0 and is_zero_approx(car.speed),"Automatic stop then left exit")

func check_door(heading: float, point: Vector3) -> void:
	var pose: Dictionary = car.route_pose()
	pose.x = point.x
	pose.z = point.z
	pose.heading = heading
	pose.erase("chassis_y")
	car.apply_route_pose(pose)
	car.speed = 0
	car.cockpit = true
	car._update_camera(1,false)
	require(car.toggle_foot(),"Exit driver door")
	var last := 0.0
	for tick in 36:
		car._update_camera(1.0/60,false)
		var x: float = car.to_local(car._camera.global_position).x
		require(x<=last+.002,"Camera moves left during exit")
		require(car.to_local(car.driver.global_position).x<0,"Driver stays on left")
		last=x
	var feet: Vector3 = car.to_global(car._walk_pos)
	require(absf(feet.y-game.world.ground_height(feet.x,feet.z))<.002,"Feet on surface")
	require(car._walk_pos.x < -1.2,"Left side")
	require(car.toggle_foot(),"Board from left")
	for tick in 36: car._update_camera(1.0/60,false)
	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var box := BoxShape3D.new()
	box.size=Vector3(.4,2,2)
	var collider := CollisionShape3D.new()
	collider.shape=box
	wall.add_child(collider)
	game.add_child(wall)
	wall.global_transform=Transform3D(car.global_basis,car.to_global(Vector3(-1.3,.9,-.36)))
	await physics_frame
	await physics_frame
	require(not car.toggle_foot() and not car.on_foot,"Blocked driver door keeps occupants seated")
	wall.free()
	car.passenger_view=true
	require(not car.toggle_foot(),"Passenger remains seated")
	car._update_camera(1,false)
	require(car.to_local(car._camera.global_position).x>.2,"Passenger eye on right")
	for head in car.driver.heads:
		require(head.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"Passenger sees driver's head")
	car.passenger_view=false
