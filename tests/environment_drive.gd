extends "res://tests/camp_drive.gd"

func scenario() -> void:
	if not require(DisplayServer.get_name() != "headless", "Compatibility viewport required"): return
	game.journey.route_seed = 107
	game.begin()
	game.set_quality(1, false)
	game.hud.hide()
	game.journey.hour = 12.0
	var samples := PackedFloat64Array()
	var start := car.position as Vector3
	var previous := Time.get_ticks_usec()
	for i in 230:
		car._advance(1.0 / 60, 0.8, 0, 0)
		car._update_camera(1.0 / 60, false)
		game.world.update_world(-car.position.z, 0, 12.0, car.position.x)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i >= 50: samples.append((now - previous) * 0.001)
		previous = now
	samples.sort()
	print("GPU=", RenderingServer.get_video_adapter_name(), " renderer=", RenderingServer.get_current_rendering_method(),
		" viewport=", root.size, " start=", start, " end=", car.position, " median_ms=", samples[90], " p95_ms=", samples[170])
