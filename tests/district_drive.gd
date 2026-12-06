extends "res://tests/branch_trip.gd"

func scenario() -> void:
	game.journey.route_seed = SEED
	game.begin()
	toggle_map()
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if "--capture-map" in OS.get_cmdline_user_args():
			var path := ProjectSettings.globalize_path("res://dist/Roadward-route-map.png")
			require(root.get_texture().get_image().save_png(path)==OK,"Save in-game map")
	toggle_map()
	if not await follow(["south/station"],0,150,false,true): return
	if not require(car.position.z>125 and game.world.last_index<0,"Road and terrain continue behind the station"): return
	if not await follow(["south/station"],150,0,true): return
	var crossing := ["station/valley","mill/street","mill/post","mill/return","mill/fields","market_road/2","market_road/3"]
	var exit: Curve3D = game.world.graph.curves[crossing[-1]]
	if not await follow(crossing,0,exit.get_baked_length()-6): return
	require(game.world.graph.adjacency["main/4"].size()==4,"Cross highway at four-way junction")
	print("District crossing ",history)
