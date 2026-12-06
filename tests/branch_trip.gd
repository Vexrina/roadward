extends "res://tests/camp_drive.gd"

const SEED := 107

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._input(event)

func toggle_map() -> void:
	if game.page == "field":
		key(KEY_TAB)
	else:
		game.journey.perform_field_action("noticeboard","take_paper_map")
		game.field_tab = "map"
		key(KEY_TAB)
		game.update_map()

func sign_book(stop_id: String) -> bool:
	var point: Vector3 = game.world.graph.stops[stop_id]
	point.y = game.world.ground_height(point.x,point.z)
	press_e()
	var beside: Vector3 = point.direction_to(car.position)
	await walk_to(point + beside*2)
	aim(point+Vector3.UP*1.25)
	press_e()
	print("E ",stop_id," ",game.feedback)
	return require(game.journey.stop_visits.get(stop_id,0)>0,"Sign station book with E")

func board_near_door() -> void:
	await walk_to(car.to_global(Vector3(-2.2,0,0.4)))
	aim(car.to_global(Vector3(0,1.1,0)))
	press_e()
	require(not car.on_foot,"Enter driver door")

func read_home_map() -> Array:
	toggle_map()
	await process_frame
	var roads: Array = game.route_map._route_home.keys()
	print("Map arrows home ",roads)
	toggle_map()
	return roads

func scenario() -> void:
	game.journey.route_seed = SEED
	game.begin()
	var graph = game.world.graph
	var stop_id := "lookout:%d:8" % SEED
	var edge: String = graph.stop_edge(stop_id)
	var end := (graph.curves[edge] as Curve3D).get_baked_length()-3
	print("Branch trip seed=",SEED," display=",DisplayServer.get_name())
	var camp_arc := (graph.curves.camp as Curve3D).get_closest_offset(game.world.camp_position())
	if not await follow(["approach","camp"],0,camp_arc): return
	press_e()
	if not await talk(game.world.camp_position()): return
	game.choose_reply("ask")
	game.choose_reply("leave")
	await board()
	var outward := ["camp","trunk/1","road/2","road/3","road/4","road/5","road/6","road/7","road/8",edge]
	if not await follow(outward,camp_arc,end): return
	if not await sign_book(stop_id): return
	await board_near_door()
	var saved: Dictionary = car.route_pose()
	game.save_trip()
	game.finish_trip()
	game.world.update_world(0,0,9)
	game.journey = Trip.new()
	game.restore_trip()
	if not require(car.route_pose().edge_id==edge and absf(car.route_pose().arc_m-saved.arc_m)<0.02 and game.journey.stop_visits.get(stop_id,0)==1,"Restore unloaded far stop"): return
	if not await follow([edge],end,end-42,true,true): return
	if not await follow([edge],end-42,end): return
	if not await sign_book(stop_id): return
	if not require(game.journey.stop_visits[stop_id]==2,"Second visit"): return
	await board_near_door()
	var home := await read_home_map()
	if not require(home.has("road/5"),"Map leads back to fork on ridge"): return
	if not await follow(home.slice(0,home.find("road/5")+1),end,0,true,true): return
	var loop_curve: Curve3D = graph.curves["loop/2"]
	if not await follow(["shelter/4","loop/2"],0,loop_curve.get_baked_length()): return
	if not await follow(["trunk/6"],125,60,true,true): return
	home = await read_home_map()
	home.append("camp")
	if not await follow(home,60,camp_arc,true,true): return
	if not require(game.journey.current_stop_id==game.world.camp_id(),"Return to familiar camp"): return
	print("Returned ",game.world.camp_id()," via ",history)
