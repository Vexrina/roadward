extends "res://tests/camp_drive.gd"
## Real-time acceptance drive. Game physics and rendering run on their normal clocks.
const ROUTE := ["approach","camp","trunk/1","road/2","road/3","road/4","road/5","road/6","road/7","road/8"]
var output := "res://dist/ride-107/%d" % OS.get_process_id()

func scenario() -> void:
	if not require(DisplayServer.get_name() != "headless", "Graphical display required"): return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	game.journey.route_seed = 107
	game.begin()
	game.set_physics_process(true)
	var started := Time.get_ticks_msec()
	var trace := FileAccess.open(output+"/ride.csv", FileAccess.WRITE)
	trace.store_line("seconds,edge,arc_m,lateral_m,speed_mps,view,camera_clearance_m,car_y_m,fps,roll_deg,pitch_deg,wheel_contacts")
	var next_sample := 0
	var manual := "--manual" in OS.get_cmdline_user_args()
	var leg := 0
	var last_seam := 0
	var shots := 0
	var fastest := 0.0
	var min_clearance := INF
	var driven := 0.0
	var flat_seconds := 0.0
	var total_physics := 0.0
	while Time.get_ticks_msec()-started < 600000:
		await physics_frame
		var elapsed := (Time.get_ticks_msec()-started)*0.001
		if not manual:
			var curve: Curve3D = game.world.graph.curves[ROUTE[leg]]
			var arc := curve.get_closest_offset(Vector3(car.position.x,0,car.position.z))
			var ahead := clampf(absf(car.speed)*0.5+3,4,10)
			var remaining := curve.get_baked_length()-arc
			var target := curve.sample_baked(minf(arc+ahead,curve.get_baked_length()))
			if remaining < ahead and leg+1 < ROUTE.size():
				var next: Curve3D = game.world.graph.curves[ROUTE[leg+1]]
				target = next.sample_baked(ahead-remaining)
				if remaining < 0.8: leg += 1
			# Ease onto the right shoulder and back along the straight approach.
			if leg == 0 and arc > 225 and arc < 350:
				target.x += 5.2 * pow(sin(PI*(arc-225)/125),2)
			var delta: Vector3 = target-car.global_position
			var steer: float = -angle_difference(car.rotation.y,atan2(-delta.x,-delta.z))*2
			control("rw_left",-steer)
			control("rw_right",steer)
			var cap := 5.0 if remaining < 48 or arc < 25 or absf(steer)>0.7 else (14.0 if car.cockpit else 11.0)
			control("rw_gas",1.0 if car.speed < cap else 0.0)
			brake(car.speed > cap+1)
			var inside := int(elapsed/55)%2 == 1
			if car.cockpit != inside:
				var key := InputEventKey.new()
				key.physical_keycode = KEY_V
				key.pressed = true
				car._unhandled_input(key)
		var p: Vector3 = car._camera.global_position
		var clearance: float = p.y-game.world.surface_at(p.x,p.z).height
		min_clearance = minf(min_clearance,clearance)
		fastest = maxf(fastest,car.speed)
		driven += car.traveled_length
		total_physics += 1.0/Engine.physics_ticks_per_second
		if absf(car.speed)<0.2: flat_seconds += 1.0/Engine.physics_ticks_per_second
		var seam := floori(-car.position.z/game.world.CHUNK)
		if seam != last_seam:
			if shots < 4 or (seam % 13 == 0 and shots < 9):
				await RenderingServer.frame_post_draw
				var file := output+"/seam-%03d.png" % seam
				require(root.get_texture().get_image().save_png(file)==OK,"Save "+file)
				shots += 1
			last_seam = seam
		if elapsed >= next_sample:
			var attitude: Vector3 = car.physical_pose().basis.get_euler()
			trace.store_csv_line(PackedStringArray([str(elapsed),car._edge_id,str(car._arc_m),
				str(car._lateral_m),str(car.speed),"cabin" if car.cockpit else "exterior",
				str(clearance),str(car.position.y),str(Engine.get_frames_per_second()),
				str(rad_to_deg(attitude.z)),str(rad_to_deg(attitude.x)),str(car.wheel_contacts)]))
			next_sample += 1
			if next_sample % 30 == 1:
				trace.flush()
				print("t=",snappedf(elapsed,0.1)," route=",car._edge_id," arc=",snappedf(car._arc_m,0.1)," travelled=",snappedf(driven,0.1))
	trace.close()
	print("wall_s=",(Time.get_ticks_msec()-started)*0.001," physics_s=",total_physics," driven_m=",driven," stopped_s=",flat_seconds," max_mps=",fastest," min_camera_clearance_m=",min_clearance," images=",shots)
	require(driven>3000 and flat_seconds<10 and min_clearance>0 and shots>=4,"Continuous drive and camera clearance")
