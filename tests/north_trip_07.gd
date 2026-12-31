extends "res://tests/prival_trip.gd"
## Play through all three acts using the driver's camera, doors, E, dialogue
## buttons and the save menu. --drive also travels every interstation metre.
const North := preload("res://scripts/story/northern_route.gd")
var drive := "--drive" in OS.get_cmdline_user_args()
var capture := "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless"
var address := 0
var goal := "relay"
var target_site

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--end="): goal = arg.get_slice("=",1)
	OUT = "user://north-trip-%d/"%OS.get_process_id()
	ACT_SLOT = OUT+"restart.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	game = Game.instantiate()
	game.journey = Trip.new()
	game.journey.slot = OUT+"journey.json"
	game.settings_path = OUT+"test-settings.cfg"
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	car = game.car
	# This test deliberately advances the driver many fixed ticks per
	# rendered frame, then aims a camera between those synthetic ticks.
	car._camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	car.handbrake_hold = true
	await scenario()
	game.disconnect_game("")
	for path in [ACT_SLOT,game.settings_path,game.journey.slot,game.journey.slot+".tmp",game.journey.slot+".bak"]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	game.free()
	if DisplayServer.get_name()!="headless": await create_timer(.35).timeout
	await process_frame
	print("NORTH TRIP 07 ", "FAILED" if failed else "PASS"," drive=",drive," ending=",goal," display=",DisplayServer.get_name())
	quit(1 if failed else 0)

func walk_leg(feet: Vector3) -> void:
	# In a long haul the traveller tires. Keep each straight line within
	# the input helper's per-leg timeout even in the final mountain yards.
	var first: Vector3 = car.to_global(car._walk_pos)
	var count := ceili(first.distance_to(feet)/13.) if address>0 else 1
	for i in count:
		await super.walk_leg(first.lerp(feet,float(i+1)/count))
		if failed: return

func clip_frames(_count: int) -> void:
	pass

func open_target(id: String) -> bool:
	if not await super.open_target(id): return false
	if id=="square":
		if not require(game.town._pass_labels[0].text.contains("°C"),"Pass temperature on the square"): return false
		if capture:
			key(KEY_ESCAPE)
			await shot_act("pass-temperature")
			press_e()
			if not require(game.page=="prival" and game.place_id==id,"Reopen square"): return false
	return true

func shot_act(label: String) -> void:
	if not capture: return
	await process_frame
	await RenderingServer.frame_post_draw
	var dir := "res://dist/story/%d/"%root.size.x
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	require(root.get_texture().get_image().save_png(dir+label+".png")==OK,"Save "+label)

func _travel(number: int) -> bool:
	var graph = game.world.graph
	var roads := ["approach","main"] if address==0 else []
	for i in range(maxi(1,address*2-1),number*2):
		var id := "trunk/%d"%i
		if not require(graph.ensure_edge(id),"Trunk segment "+id): return false
		roads.append(id)
	var last: String = roads.back()
	var road: Curve3D = graph.curves[last]
	var arc := road.get_baked_length()-6
	if drive:
		if not await follow(roads,0.,arc): return false
		for i in 200:
			if not game.world.streaming(): break
			await process_frame
	else:
		var j = game.journey
		# Let the normal boarding animation close the driver's door before
		# restoring at the next lay-by in the short test.
		for i in 45: game._physics_process(1./30.)
		j.vehicle_state = car.vehicle_snapshot()
		var point := road.sample_baked(arc)
		var heading := point.direction_to(road.sample_baked(arc+1.))
		j.distance = -point.z
		j.car_x = point.x
		j.car_heading = atan2(-heading.x,-heading.z)
		j.route_pose = {"edge_id":last,"arc_m":arc,"lateral_m":0.0,"direction":1,"heading":j.car_heading}
		j.segment_id = last
		game.begin()
	for i in 4: await physics_frame
	address = number
	print("POST ",address," mileage ",game.journey.odometer," fuel ",game.journey.fuel," clock ",game.journey.hour)
	press_e()
	if not require(car.on_foot,"Exit at station %d"%address): return false
	paths = Paths.new(game.world,car)
	paths.bounds = Rect2(car.position.x-95,car.position.z-95,190,190)
	if address==1: return true
	target_site = game.world.chunks[address*20].get_node_or_null("SignalSite")
	if not require(is_instance_valid(target_site),"A physical signal stands at %d"%address): return false
	var role := "depot" if number>North.Book.BEACON else "person"
	var too_far: Dictionary = target_site._objects[role].request(game.Station.context(car,game.journey),"north/listen")
	if not require(too_far.is_empty(),"Cannot talk remotely from the car door"): return false
	look_at_world(target_site.to_global(Vector3(0,5 if number==North.Book.BEACON else 2,0)))
	await shot_act("turn-%d"%number)
	return true

func _stamp() -> bool:
	var desk: Node3D
	for t in get_nodes_in_group("roadward_interactable"):
		if t.kind=="traveler" and t.global_position.distance_to(car.global_position)<55:
			desk = t
			break
	if not require(is_instance_valid(desk),"Physical clerk at station one"): return false
	if not await walk_aim(desk): return false
	press_e()
	if not require(game.page=="dialogue" and game.dialogue_choices().has("deliver"),"Postal reply"): return false
	if not await click(menu_button("1 · Показать сопроводительный лист")): return false
	if not require(game.journey.north.get("phase")=="meet" and game.journey.prival_act.cargo,"Stamped, still sealed"): return false
	await shot_act("waybill")
	key(KEY_ESCAPE)
	return await enter_car()

func _at(role: String, id: String) -> bool:
	var trip = game.journey
	var target: Node3D = target_site._objects[role]
	if not await walk_aim(target): return false
	press_e()
	if not require(game.page=="north" and game.place_target==target,"E opens "+role+" at "+str(address)): return false
	var ctx: Dictionary = game.Station.context(car,trip)
	ctx.authority = false
	if not require(target.request(ctx,"north/"+id).is_empty(),"Reject client-side commit"): return false
	if id in ["listen","help","open",goal]: await shot_act("%d-%s"%[address,id])
	if not await click(game.body.get_node_or_null("North_"+id)): return false
	if North.Book.ENDINGS.has(id):
		if not require(not trip.arrived and not trip.endless,"Final choice needs confirmation"): return false
		if not await click(menu_button("Посмотреть другие варианты")): return false
		if not require(not trip.arrived,"Backing out is safe"): return false
		if not await click(game.body.get_node_or_null("North_"+id)): return false
		if not await click(game.body.get_node_or_null("Confirm_"+id)): return false
	var saved := Trip.new()
	var loaded := saved.load_game(trip.slot)
	if not loaded or saved.north!=trip.north: print("autosave ",loaded," ",trip.north," loaded ",saved.north)
	if not require(loaded and saved.north==trip.north,"Autosave immediately after "+id): return false
	if not require(game.page=="north" and not game.place_reply.is_empty(),"Story feedback for "+id): return false
	for child in game.body.get_children():
		if child is Button and not require(child.get_global_rect().end.y<=game.get_viewport().get_visible_rect().size.y,"Reachable button "+child.name+" at "+id): return false
	if id in ["light","work","open","sign",goal]: await shot_act("%d-after-%s"%[address,id])
	key(KEY_ESCAPE)
	return require(game.page=="","Leave panel after "+id)

func _page(i: int) -> bool:
	var trip = game.journey
	if not await _at("person","listen"): return false
	if not await _at("supply","prepare"): return false
	if not await _at("lamp","light"): return false
	if not require(North.lit_count(trip.north)==i+1 and target_site.lit.visible,"Luminous glass and route"): return false
	var choice: String = ["help","trade","pass","help","trade","help"][i]
	if not await _at("person",choice): return false
	if choice=="help":
		if not await _at("work","work"): return false
		if not await _at("person","thank"): return false
		if not require(target_site.change.visible and not target_site.pending.visible,"Changed site remains"): return false
	if not await _at("book","sign"): return false
	var expected := North.artifact(trip.north,i).to_lower()
	if not require(trip.north.pages.size()==i+1 and trip.journal_text().to_lower().contains(expected),"Memento saved"): return false
	if i in [0,5]:
		key(KEY_TAB)
		game.field_menu.select_tab("journal")
		await shot_act("journal-%d"%address)
		game.field_menu.select_tab("map")
		for _i in 12: await process_frame
		var sheet = game.field_menu.map_view
		if not require(sheet.get_global_rect().end.y<=game.field_menu.scroller.get_global_rect().end.y+1,"Map legend fits on the page"): return false
		await shot_act("map-%d"%address)
		key(KEY_TAB)
	if i==0:
		if not await _at("person","visit"): return false
		if not require(not North.options(trip,address,"person").has("visit"),"One tea per day"): return false
	return await enter_car()

func scenario() -> void:
	if not require(North.Book.ENDINGS.has(goal),"Known finale"): return
	await prival_depart(false)
	if failed: return
	if not await click(menu_button("Завершить поездку")): return
	await prival_depart(true)
	if failed: return
	if not await _travel(1) or not await _stamp(): return
	for i in North.Book.POSTS.size():
		if not await _travel(North.station(i)) or not await _page(i): return
	if not await _travel(North.Book.BEACON): return
	if not require(not target_site._objects.case.is_visible_in_tree() and not target_site._case_box.visible,"No duplicate box while it is in transit"): return
	if not await _at("person","deliver"): return
	var j = game.journey
	if not require(j.prival_act.delivered and not j.prival_act.cargo and not j.arrived,"Hand-over without ending"): return
	if not require(target_site._case_box.visible and target_site.pending.visible,"Sealed case put on the table"): return
	if not await _at("case","open") or not await _at("wheel",goal): return
	if not require(j.arrived and j.endless and j.north.ending==goal and game.world.graph.endless,"An altered world remains playable"): return
	if not require(target_site.lit.visible==(goal!="road"),"Chosen home for the lens"): return
	if not require(is_instance_valid(game.world._signals._mobile)==(goal=="road"),"A mobile lamp only on the continuing vehicle"): return
	if not await enter_car(): return
	if not await _travel(30) or not await _at("depot","parcel"): return
	if not require(j.north.parcels.has("30") and North.options(j,30,"depot").is_empty(),"Beyond the ending there are finite post bags"): return
	if goal!="relay": return
	key(KEY_ESCAPE)
	if not await click(menu_button("Завершить поездку")): return
	if not await click(menu_button("По письму на север")): return
	if not require(j.prival_act.get("key",false) and j.north.is_empty(),"Start a fresh journey with the key"): return
	await physics_frame
	paths = Paths.new(game.world,car)
	game._physics_process(1./60)
	if not await waypoint(Vector2(2.6,47),false,true): return
	if not await park() or not await task("home","letter"): return
	await shot_act("key-slot")
	if not await task("home","unlock"): return
	await shot_act("return-key")
	if not require(game.town._drawer.position.z>0,"Drawer slides open"): return
	require(j.prival_act.get("cache",false) and j.inventory.amount("wire")>0 and not game.Act.options(j,"home").has("unlock"),"Physical key opens the family mailbox once")
