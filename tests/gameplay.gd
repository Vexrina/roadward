extends SceneTree

const Game = preload("res://scenes/main.tscn")
var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(value:bool, reason:String) -> void:
	if not value:
		failures += 1
		push_error(reason)

func _run() -> void:
	var game = Game.instantiate()
	root.add_child(game)
	await process_frame
	check(game.page == "menu", "Startup menu missing")
	check(game.card.is_inside_tree() and game.body.get_child_count() >= 5, "Start menu did not finish building")
	game.show_page("settings")
	check(game.body.find_children("*","HSlider",true,false).size()==2,"Settings controls missing")
	game.show_page("menu")
	var start_button = game.body.find_children("*","Button",true,false)[0]
	start_button.pressed.emit()
	check(game.playing, "Start button failed")
	game.show_page("actions")
	check(game.journey.actions().has("talk"), "Missing starting NPC")
	game.journey.act("talk")
	game.journey.travel(250)
	game.car.reset_pose(game.journey.distance)
	game.show_page("journal")
	game.show_page("map")
	await process_frame
	game.open_album("records",0)
	if DisplayServer.get_name() != "headless":
		var photo_key := "test_%d" % OS.get_process_id()
		var saved:bool = await game.Album.capture(root,game.hud,photo_key)
		check(saved,"Photo capture failed")
		var preview = game.Album.preview(photo_key)
		check(preview.texture != null and preview.texture.get_width()==640,"Album preview failed")
		preview.free()
		DirAccess.remove_absolute(game.Album.photo_path(photo_key))
	game.show_page("")
	for velocity:float in [25.0, -4.0]:
		game.car.speed = velocity
		var exit_key := InputEventKey.new()
		exit_key.physical_keycode = KEY_E
		exit_key.pressed = true
		game._input(exit_key)
		check(game.car.exit_pending and not game.car.on_foot, "Exit was not queued")
		game._physics_process(1.0/60)
		check(absf(game.car.speed) < absf(velocity) and not game.car.on_foot, "Expected gradual braking")
		for i in 150: game._physics_process(1.0/60)
		check(game.car.on_foot and not game.car.exit_pending and game.car.speed == 0.0, "Queued exit did not complete")
		game._input(exit_key)
		check(not game.car.on_foot, "Could not reboard after automatic stop")
	check(game.car.toggle_foot(), "Could not exit")
	check(game.car.toggle_foot(), "Could not return")
	var frame_ms:Array[float] = []
	var last := Time.get_ticks_usec()
	var initial_nodes := get_node_count()
	for i in 240:
		# Accelerated traversal crosses a stream boundary every five frames.
		var meters := float(i)*25.0
		game.journey.distance = meters
		game.car.reset_pose(meters)
		game.world.update_world(meters,i/90,8.0+i/30.0)
		await process_frame
		var now := Time.get_ticks_usec()
		if i >= 20: frame_ms.append((now-last)/1000.0)
		last = now
	check(get_node_count() < initial_nodes+90, "Scene grew while streaming")
	frame_ms.sort()
	print("display=",DisplayServer.get_name()," adapter=",RenderingServer.get_video_adapter_name(),
		" frame_ms median=",snappedf(frame_ms[110],0.01)," p95=",snappedf(frame_ms[209],0.01)," max=",snappedf(frame_ms[-1],0.01),
		" engine_static_MiB=",snappedf(OS.get_static_memory_usage()/1048576.0,0.1),
		" video_reported_MiB=",snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0,0.1),
		" draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	if DisplayServer.get_name() != "headless":
		var image := root.get_texture().get_image()
		check(image != null and not image.is_empty(),"Missing rendered frame")
		if image: image.save_png(OS.get_environment("TEMP").path_join("roadward-render-check.png"))
	game.disconnect_game("")
	game.free()
	print("Integration failures: ",failures)
	quit(1 if failures else 0)
