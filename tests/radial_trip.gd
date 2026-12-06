extends "res://tests/branch_trip.gd"

func scenario() -> void:
	game.journey.route_seed = SEED
	game.begin()
	var graph = game.world.graph
	var edge := "tile/0/0/south"
	if not require(graph.ensure_edge(edge),"Southern road available at station"): return
	var id: String = graph.edge_stops[edge][0]
	var point: Vector3 = graph.stops[id]
	point.y = game.world.ground_height(point.x,point.z)
	var arc: float = graph.curves[edge].get_closest_offset(point)
	game.journey.meals = 1
	if not await follow(["south/station",edge],0,arc,false,true): return
	press_e()
	if car.to_local(point).x<0:
		await walk_to(car.to_global(Vector3(2.2,0,3.8)))
		await walk_to(car.to_global(Vector3(-2.2,0,3.8)))
	# A roadside trader can walk away from the map pin before we arrive.
	var encounter
	for target in get_nodes_in_group("roadward_interactable"):
		if target.kind=="encounter" and target.get_parent().get_meta("stop_id","")==id:
			encounter = target
			break
	if not require(is_instance_valid(encounter),"Southern encounter loaded"): return
	point = encounter.global_position
	await walk_to(point+point.direction_to(car.position)*2.1)
	aim(encounter.global_position)
	press_e()
	if not require(game.page=="actions" and game.journey.current_stop_id==id,"E opens the southern encounter"): return
	var kind: String = game.journey.event_kind()
	var action: String = {"barter":"barter","breakdown":"call_driver","crossing":"yield_herd"}[kind]
	if not require(game.menu_actions().has(action),"Encounter offers matching action"): return
	game.take_action(action)
	game.save_trip()
	game.journey = Trip.new()
	game.restore_trip()
	if not require(car.route_pose().edge_id==edge and game.journey.events_done.get(id)==kind and not game.menu_actions().has(action),"Restore southern encounter exactly once"): return
	print("Southern encounter ",id," at ",point," resolved by ",action)
	toggle_map()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	for tick in 6: game.route_map._gui_input(wheel)
	await process_frame
	if "--capture-map" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		require(root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://dist/Roadward-southern-map.png"))==OK,"Save southern map")
