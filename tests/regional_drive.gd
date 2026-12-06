extends "res://tests/branch_trip.gd"

func scenario() -> void:
	game.journey.route_seed = SEED
	game.begin()
	var graph = game.world.graph
	var leg := ["upland/14/1/county2","upland/26/1/link2","upland/26/1/county3"]
	for edge: String in leg: graph.ensure_edge(edge)
	var first: Curve3D = graph.curves[leg[0]]
	var arc := first.get_baked_length()-180
	var forward := first.sample_baked(arc+1)-first.sample_baked(arc)
	car.apply_route_pose({"edge_id":leg[0],"arc_m":arc,"direction":1,"lateral_m":0,
		"heading":atan2(-forward.x,-forward.z)})
	game.journey.distance = car.distance
	game._physics_process(1.0/60)
	if not await follow(leg,arc,160): return
	toggle_map()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	for tick in 6: game.route_map._gui_input(wheel)
	var pan := InputEventMouseMotion.new()
	pan.button_mask = MOUSE_BUTTON_MASK_LEFT
	pan.relative = Vector2(165,0)
	game.route_map._gui_input(pan)
	await process_frame
	if "--capture-map" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		require(root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://dist/Roadward-regional-map.png"))==OK,"Save regional map")
	print("Regional drive ",history," at ",car.position)
