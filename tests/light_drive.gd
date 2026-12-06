extends "res://tests/camp_drive.gd"

var folder := "res://dist/light-driver/"
func shot(label: String) -> void:
	for frame in 5: await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(folder + label + ".png") == OK, label)

func scenario() -> void:
	var baseline := "--baseline" in OS.get_cmdline_user_args()
	folder += "before/" if baseline else "after/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	game.journey.route_seed = 107
	game.begin()
	if not baseline: game.call("set_quality", 1, false)
	game.hud.hide()
	var view := Camera3D.new()
	game.add_child(view)
	view.position = Vector3(-9, 3.4, 12)
	view.look_at(Vector3(5,1,-7))
	view.current = true
	for hour in [6.25,12.0,18.0,23.0]:
		game.journey.hour = hour
		game.world.update_world(0,0,hour)
		game.refresh()
		await shot("station-%05.2f" % hour)
	car._camera.current = true
	view.queue_free()
	game.journey.hour = 12.0
	game.world.update_world(0,0,12.0)
	game.refresh()
	Engine.max_fps = 0
	var previous := Time.get_ticks_usec()
	var samples := PackedFloat64Array()
	for frame in 230:
		car._advance(1.0/60,0.8,0,0)
		car._update_camera(1.0/60,false)
		game.world.update_world(-car.position.z,0,12.0,car.position.x)
		var start := previous
		await RenderingServer.frame_post_draw
		previous = Time.get_ticks_usec()
		if frame >= 50: samples.append((previous-start)*0.001)
	samples.sort()
	print("BENCH ",root.size," ",RenderingServer.get_video_adapter_name()," ",RenderingServer.get_current_rendering_method()," median=",samples[90]," p95=",samples[170]," endpoint=",car.position)

	if not baseline:
		car.position = Vector3(0,game.world.ground_height(0,19),19)
		car.rotation.y = -0.22
		car._rest_suspension()
		car.cockpit = false
		game.journey.hour = 23.0
		game.world.update_world(-19,0,23)
		game.refresh()
		for step in 72:
			car._advance(1.0/60,0.65,0,0)
			car._update_camera(1.0/60,false)
			await RenderingServer.frame_post_draw
		require(car._lights[0].visible and car.speed > 0,"Headlights active on approach")
		await shot("approach-23.00")

		car.speed = 0
		car.toggle_foot()
		car._walk_pos += Vector3(.3,0,.2)
		game.journey._advance_clock(26.5)
		var saved_day: int = game.journey.game_day()
		var saved_hour: float = game.journey.hour
		var feet: Vector3 = car._walk_pos
		game.save_trip()
		game.journey = Trip.new()
		game.restore_trip()
		require(car.on_foot and car._walk_pos.distance_to(feet) < .001, "Walking driver restored")
		require(is_equal_approx(game.world.day_cycle.time_of_day,saved_hour/24.0) and game.world.last_game_day == saved_day, "Saved light restored")
