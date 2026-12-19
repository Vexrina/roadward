extends "res://tests/camp_drive.gd"

const OUTPUT := "res://dist/lighting/"

func frame(label := "") -> Image:
	for i in 12: await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image()
	if not label.is_empty(): require(result.save_png(OUTPUT + label + ".png") == OK, label)
	return result

func differing_pixels(first: Image, second: Image) -> int:
	var changed := 0
	for y in range(0, first.get_height(), 3):
		for x in range(0, first.get_width(), 3):
			var a := first.get_pixel(x,y)
			var b := second.get_pixel(x,y)
			if maxf(absf(a.r-b.r),maxf(absf(a.g-b.g),absf(a.b-b.b))) >= 0.0039: changed += 1
	return changed

func scenario() -> void:
	if not require(DisplayServer.get_name() != "headless", "Graphical display required"): return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	game.journey.route_seed = 107
	game.begin()
	game.hud.hide()
	game.process_mode = Node.PROCESS_MODE_DISABLED
	game.journey.hour = 23.0
	game.world.update_world(0, 0, 23.0)
	game.world.day_cycle.set_quality(2)
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()
	var site: Transform3D = game.world.station_transform(0)
	camera.position = site * Vector3(3.0, 2.25, 8.0)
	camera.look_at(site * Vector3(12.0, 1.65, 0))
	await frame("station_lamp_window_2300_high")
	# Measure the active compatibility post-processes against exactly the same scene.
	var env: Environment = game.world.atmosphere
	var reference := await frame()
	env.glow_enabled = false
	var glow_pixels := differing_pixels(reference, await frame())
	env.glow_enabled = true
	require(glow_pixels > 0, "Glow changes rendered pixels")
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		env.ssao_enabled = false
		var ao_pixels := differing_pixels(reference, await frame())
		env.ssao_enabled = true
		require(ao_pixels > 0, "SSAO changes rendered pixels in Forward+")
	else:
		require(not env.ssao_enabled, "SSAO disabled on unsupported renderers")
	car.transform = Transform3D(site.basis, site * Vector3(0, 0.45, 22.0))
	camera.position = site * Vector3(0.0, 1.45, 19.7)
	camera.look_at(site * Vector3(3.8, 0.6, 3.0))
	car.night_lights(true)
	var beams := await frame("station_approach_2300_high")
	car.night_lights(false)
	require(differing_pixels(beams, await frame()) > 0, "Headlights illuminate forecourt approach")
	var camp: Vector3 = game.world.camp_position()
	game.world.update_world(-camp.z, 0, 23.0, camp.x)
	camera.position = camp + Vector3(-2.2, 1.7, 4.5)
	camera.look_at(camp + Vector3(2.4, 0.78, -1.0))
	await frame("campfire_2300_high")
