extends SceneTree

class TestJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH, _background := false) -> bool:
		return true

## Run twice with the same temporary settings path, first with --set, then without.
func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var game = load("res://scenes/main.tscn").instantiate()
	game.settings_path = args[0]
	game.journey = TestJourney.new()
	root.add_child(game)
	await process_frame
	if "--set" in args:
		game.set_quality(2)
		for i in 12: await RenderingServer.frame_post_draw
		game.free()
		quit()
		return
	game.start_trip(false)
	game.set_physics_process(false)
	var ok: bool = game.quality == 2 and game.world.sun.shadow_enabled
	game.car.cockpit = true
	game.car._update_camera(1.0,false)
	game.hud.hide()
	for i in 12: await RenderingServer.frame_post_draw
	ok = ok and game.car.driver.skeleton.get_bone_count() == 17
	ok = ok and root.get_texture().get_image().save_png(args[1]) == OK
	print("Exported cabin, restored high profile: ",ok," ",RenderingServer.get_video_adapter_name())
	game.free()
	quit(0 if ok else 1)
