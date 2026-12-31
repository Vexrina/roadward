extends "res://tests/network.gd"
## Real, loaded tent. A passenger shares a bench with the driver without sleeping.
const Site := preload("res://scripts/world/rest_site.gd")
const Tasks := preload("res://scripts/world/road_tasks.gd")
const FOLDER := "user://fireside-07/"

func _site(game, id: String):
	for chunk in game.world.chunks.values():
		for place in chunk.get_children():
			if place is Site and place.site_id==id: return place
	return null

func _aim(game, point: Vector3) -> String:
	game.car._camera.look_at(point)
	game.car._look = Vector2(game.car._camera.rotation.y, game.car._camera.rotation.x)
	var options: Array = game.resolve_interaction().get("actions",[])
	return options[0].id if not options.is_empty() else ""

func _input_key(game, key := KEY_E) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	for pressed in [true,false]:
		event.pressed = pressed
		game._input(event)

func _picture(game, label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	var vp: SubViewport = game.get_viewport()
	vp.size = Vector2i(1280,720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i in 6: await RenderingServer.frame_post_draw
	var result := vp.get_texture().get_image().save_png(FOLDER+label+".png")
	if result!=OK: push_error("Could not save fireside image")
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _test() -> void:
	var host := _game("Driver")
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var listening := server.create_server(0,2)
	if not await _expect(func(): return listening==OK,"Listen on loopback",0): return
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	var trip = host.journey
	trip.route_seed = 107
	trip.hour = 11.0
	host.begin()
	var graph = host.world.graph
	graph.local_edges(Vector3.ZERO,44000)
	var id := ""
	for candidate: String in graph.stops:
		if not candidate.begins_with("rest:tent:"): continue
		if id.is_empty() or graph.stops[candidate].length()<graph.stops[id].length(): id = candidate
	if not await _expect(func(): return not id.is_empty(),"Tent in the world",0): return
	var edge: String = graph.stop_edge(id)
	var parking: Vector3 = graph.turnouts[id].parking
	var arc: float = graph.curves[edge].get_closest_offset(parking)
	host.world.update_world(-parking.z,0,trip.hour,parking.x)
	host.car.apply_route_pose({"edge_id":edge,"arc_m":arc,"direction":1,"heading":0.0,"lateral_m":0.0,"x":parking.x,"z":parking.z})
	host.update_location()
	if not await _expect(func(): return _site(host,id)!=null and trip.current_stop_id==id,"Driver at a tent "+id): return
	var site = _site(host,id)
	var seats := []
	for body in site.get_children():
		if body.get_meta("fireside",false): seats.append(body.get_node("InteractionTarget"))
	if not await _expect(func(): return seats.size()==2,"Two places at the fire",0): return
	for tick in range(24,92):
		trip.hour = tick*.25
		if Tasks.RestStops.event(id).available(trip): break
	trip.coins = 0
	var tip := Tasks.perform(trip,graph,"encounter","road/talk")
	var place: String = trip.events_done.get(id+"/talk","")
	if not await _expect(func(): return not place.is_empty() and tip.contains(graph.stop_name(place)) and trip.coins==0 and not trip.events_done.has(id),"Talk for free about a real road",0): return
	var count: int = trip.stop_visits[id]
	if not await _expect(func(): return Tasks.perform(trip,graph,"encounter","road/talk")==tip and trip.stop_visits[id]==count,"Repeat the hint without more visits",0): return
	trip.coins = 1
	var before: float = trip.energy
	var exchange := Tasks.perform(trip,graph,"encounter","road/rest")
	if not await _expect(func(): return not exchange.is_empty() and trip.coins==0 and trip.energy==before and trip.inventory.first("thermos")!=null,"Trade without resting",0): return
	if not await _expect(func(): return Tasks.perform(trip,graph,"encounter","road/talk")==tip and not Tasks.actions(trip,graph,"encounter").has("road/rest"),"Conversation after one purchase",0): return
	var guest := _game("Passenger")
	var client := ENetMultiplayerPeer.new()
	var result := client.create_client("127.0.0.1",server.host.get_local_port())
	if not await _expect(func(): return result==OK,"Attach passenger",0): return
	guest.multiplayer.multiplayer_peer = client
	if not await _expect(func(): return guest.car.local_seat==1 and not guest.awaiting_snapshot and _site(guest,id)!=null,"Guest loaded the same camp",14000): return
	var peer: int = guest.multiplayer.get_unique_id()
	guest.cabin_command("exit")
	if not await _expect(func(): return guest.car.on_foot and host.peer_walking(peer),"Passenger exits"): return
	var exited: bool = host.car.toggle_foot()
	if not await _expect(func(): return exited and host.car.on_foot,"Driver exits",0): return
	await create_timer(1.15).timeout
	# Fixture placement beside the bench. From here on use the actual selection
	# ray, normal E press, reliable command and replicated character poses.
	var a: Vector3 = site.to_global(Vector3(-.36,0,4.0))
	var b: Vector3 = site.to_global(Vector3(.76,0,4.0))
	a.y = host.world.ground_height(a.x,a.z)
	b.y = host.world.ground_height(b.x,b.z)
	host.car._walk_pos = host.car.to_local(a)
	host.riders.walkers[peer].point = b
	guest.car._walk_pos = guest.car.to_local(b)
	await create_timer(.25).timeout
	var first: Vector3 = seats[0].global_position
	var second: Vector3 = seats[1].global_position
	var hour: float = trip.hour
	var action := _aim(host,first)
	if not await _expect(func(): return action=="fireside/sit","E targets bench on host: "+action,0): return
	_input_key(host)
	if not await _expect(func(): return host.car.by_fire() and guest.car.driver.sit_weight>.98,"Driver sits for both peers"): return
	var selected := _aim(guest,first)
	if not await _expect(func(): return selected=="fireside/sit","Guest can target the occupied cushion: "+selected,0): return
	_input_key(guest)
	await create_timer(.25).timeout
	if not await _expect(func(): return not guest.car.by_fire() and not host.crew[peer].has("fireside"),"A shared cushion cannot be double booked",0): return
	selected = _aim(guest,second)
	if not await _expect(func(): return selected=="fireside/sit","Guest targets other seat "+selected,0): return
	_input_key(guest)
	if not await _expect(func(): return guest.car.by_fire() and guest.car.local_actor().sit_weight>.98 and host.car.passengers.riders[0].sit_weight>.98,"Two people sitting across ENet"): return
	var eye: Vector3 = host.car._camera.global_position
	if not await _expect(func(): return eye.y-first.y>.72 and eye.y-first.y<1.28 and trip.hour-hour<.12 and host.page=="" and guest.page=="","Seated eye height, no shared sleep or fast-forward",0): return
	await _picture(host,"view")
	if DisplayServer.get_name()!="headless":
		# Use another player's view. The first-person actor hides its own head.
		var observer := _game("Walker")
		var link := ENetMultiplayerPeer.new()
		if link.create_client("127.0.0.1",server.host.get_local_port())!=OK:
			push_error("Cannot join as a late observer")
			quit(1)
			return
		observer.multiplayer.multiplayer_peer = link
		if not await _expect(func(): return observer.car.local_seat==2 and not observer.awaiting_snapshot and _site(observer,id)!=null and observer.car.driver.sit_weight>.98 and observer.car.passengers.riders[0].sit_weight>.98,"A late arrival sees both sitters",16000): return
		observer.cabin_command("exit")
		if not await _expect(func(): return observer.car.on_foot,"Late arrival exits the car"): return
		await create_timer(1.05).timeout
		var point: Vector3 = site.to_global(Vector3(-2.2,0,-.55))
		point.y = host.world.ground_height(point.x,point.z)
		host.riders.walkers[observer.multiplayer.get_unique_id()].point = point
		observer.car._walk_pos = observer.car.to_local(point)
		await create_timer(.25).timeout
		_aim(observer,site.to_global(Vector3(.15,1.04,2.1)))
		observer.hud.hide()
		await create_timer(.18).timeout
		var first_hip: Vector3 = observer.car.driver._joint(&"Hips")
		var second_hip: Vector3 = observer.car.passengers.riders[0]._joint(&"Hips")
		if not await _expect(func(): return first_hip.distance_to(first)<.45 and second_hip.distance_to(second)<.45,"Both travellers visible on their original seats",0): return
		await _picture(observer,"bench")
		observer.disconnect_game("")
	_input_key(guest,KEY_W)
	_input_key(host)
	if not await _expect(func(): return not host.car.by_fire() and not guest.car.by_fire() and guest.car.driver.sit_weight==0 and host.car.passengers.riders[0].sit_weight==0,"Stand up with E or movement"): return
	if not await _expect(func(): return host.peer_position(1).distance_to(a)<.3 and host.peer_position(peer).distance_to(b)<.3,"Both return to safe standing positions",0): return
	print("Camp ",id," · ",tip," · seated height ",eye.y-first.y+.25)
	guest.disconnect_game("")
	host.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	await process_frame
	if DisplayServer.get_name()!="headless": await create_timer(.35).timeout
	print("PASS free directions, tea for one coin, two seats, co-op and exit")
	quit()
