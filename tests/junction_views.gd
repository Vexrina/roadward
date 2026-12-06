extends "res://tests/camp_drive.gd"

const OUTPUT := "res://dist/stop-junction/"

func photograph(label: String) -> void:
	await RenderingServer.frame_post_draw
	var file := OUTPUT + label + ".png"
	require(root.get_texture().get_image().save_png(file) == OK, "Write " + file)
	print(label, " camera=", root.get_camera_3d().global_transform)

func scenario() -> void:
	game.journey.route_seed = 107
	game.journey.hour = 8.5
	game.begin()
	game.hud.hide()
	game.set_quality(1,false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var baseline := "before" if "--before" in OS.get_cmdline_user_args() else "after"
	for site: String in ["station","main4"]:
		var edge := "approach" if site == "station" else "trunk/3"
		var curve: Curve3D = game.world.graph.curves[edge]
		var arc := 38.0 if site == "station" else curve.get_baked_length()-17
		var point := curve.sample_baked(arc)
		var heading := point.direction_to(curve.sample_baked(arc+1))
		game.world.update_world(-point.z,0,8.5,point.x)
		car.reset_pose(-point.z)
		car.apply_route_pose({"edge_id":edge,"arc_m":arc,"heading":atan2(-heading.x,-heading.z),"direction":1,"lateral_m":0.0})
		var prefix := baseline+"-"+site+"-"
		car.cockpit = true
		car._update_camera(1,false)
		car._camera.make_current()
		await photograph(prefix+"driver")
		car.cockpit = false
		car._update_camera(1,false)
		var camera := Camera3D.new()
		root.add_child(camera)
		camera.position = car.position+Vector3(-3.5,4,7)
		camera.look_at(car.position+heading*4+Vector3.UP)
		camera.make_current()
		await photograph(prefix+"exterior")
		camera.position = car.position + heading*7 + Vector3.UP*76
		camera.look_at(camera.position+Vector3.DOWN,Vector3.FORWARD)
		await photograph(prefix+"overhead")
		camera.free()
