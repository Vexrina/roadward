extends SceneTree

const Game := preload("res://scenes/main.tscn")

# Route the host's automatic post-action save away from the player's slot.
class TestJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH) -> bool:
		return true

var failed := false
var branches: Array[NodePath] = []

func _init() -> void:
	call_deferred("_test")

func _game(label: String) -> Node:
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.own_world_3d = true
	root.add_child(viewport)
	branches.append(viewport.get_path())
	set_multiplayer(SceneMultiplayer.new(), viewport.get_path())
	var game := Game.instantiate()
	game.journey = TestJourney.new()
	game.name = "Game"
	viewport.add_child(game)
	return game

func _expect(condition: Callable, message: String, timeout_ms := 4000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not condition.call():
		push_error(message)
		failed = true
		quit(1)
		return false
	return true

func _test() -> void:
	var host := _game("Driver")
	host.start_host()
	host.journey.route_seed = 107
	host.begin()
	var rain_edge: String = host.world.graph.legacy_edge(Vector3(0,0,-9200),"main")
	var road: Curve3D = host.world.graph.curves[rain_edge]
	var arc_rain := road.get_closest_offset(Vector3(0,0,-9200))
	host.car.apply_route_pose({"edge_id":rain_edge,"arc_m":arc_rain,"direction":1,"heading":0.0,"lateral_m":0.0})
	host.journey._advance_clock((520.0-host.journey.absolute_minutes())/60.0)
	host._physics_process(0.0)
	host.journey.hydration = 50
	if not host.host_active:
		push_error("Could not start ENet server")
		quit(1)
		return
	var clients: Array[Node] = []
	for i in 3:
		var guest := _game("Passenger%d" % i)
		guest.show_page("lan")
		guest.address.text = "127.0.0.1"
		guest.join_host()
		clients.append(guest)
	await _expect(func(): return host.multiplayer.get_peers().size() == 3, "Host did not admit three passengers")
	for guest in clients:
		await _expect(func(): return guest.passenger and guest.remote_actions.has("drink"), "Missing initial authoritative snapshot")
		if not await _expect(func(): return wet_snapshot_matches(host,guest), "Late passenger rain mismatch"): return
	clients[2].cancel_join()
	await _expect(func(): return host.multiplayer.get_peers().size()==2,"Rain disconnect")
	clients[2].show_page("lan")
	clients[2].address.text="127.0.0.1"
	clients[2].join_host()
	if not await _expect(func(): return wet_snapshot_matches(host,clients[2]),"Rain reconnect mismatch"): return
	print("Rain host ",host.world.environment_sample.wetness," passenger ",clients[2].world.environment_sample.wetness)
	host.car.reset_pose(0)
	host.journey.distance=0
	host.update_location()
	host.journey._advance_clock(40)
	# Stage the drink after the long time skip; thirst now advances with the clock.
	host.journey.hydration = 55.0
	host.car.toggle_foot()
	if not await _expect(func(): return (clients[1].remote_day == host.journey.game_day() and
			absf(clients[1].remote_hour-host.journey.hour)<0.002 and
			clients[1].car.driver.was_walking and not clients[1].car.on_foot),
			"Passenger sees the host on foot at host time"): return
	host.car.toggle_foot()
	clients[0].show_page("inventory")
	clients[0].take_action("drink")
	if not await _expect(func(): return host.journey.hydration > 99 and host.journey.water == 2, "Passenger action did not reach host"): return
	for guest in clients:
		if not await _expect(func(): return (not guest.remote_actions.has("drink") and guest.journey.water == 2
				and guest.journey.hydration > 99), "Host action did not propagate to all passengers"): return
	# Sleep through the same cabin action used by the radial menu, then observe
	# the shared clock, forecast, needs and bottle count on all three peers.
	var before: float = host.journey.elapsed
	host.execute_interaction(host.resolve_interaction(), "sleep/car")
	if not await _expect(func(): return host.page == "sleep" and host.journey.elapsed == before, "Host previews sleep"): return
	var duration: float = host.sleep_offer.hours
	host.body.find_child("ConfirmSleep",true,false).pressed.emit()
	for guest in clients:
		if not await _expect(func(): return (guest.journey.elapsed >= before + duration - 0.001
				and guest.remote_day == host.journey.game_day() and absf(guest.remote_hour - host.journey.hour) < 0.002
				and absf(guest.journey.restedness - host.journey.restedness) < 0.12
				and absf(guest.journey.hydration - host.journey.hydration) < 0.12
				and guest.journey.water == 2 and guest.world.last_weather == host.world.last_weather),
				"Sleep result reaches all passengers"): return
	print("Host cabin sleep ",duration," h, three passengers day ",host.journey.game_day()+1," hour ",host.journey.hour)
	# Use the passenger input path and let the host authorize the shelf action.
	host.journey.perform_field_action("noticeboard","take_notebook")
	var rider: Node = clients[1]
	if not await _expect(func(): return rider.journey.notebook_location == "pack", "Notebook missing on passenger"): return
	var y := InputEventJoypadButton.new()
	y.button_index = JOY_BUTTON_Y
	y.pressed = true
	rider._input(y)
	y.pressed = false
	rider._input(y)
	if not await _expect(func(): return rider.page == "actions" and rider.context_kind == "dashboard","Passenger Y opens dashboard"): return
	rider.take_action("shelve_notebook")
	if not await _expect(func(): return rider.journey.notebook_location == "shelf" and host.journey.notebook_location == "shelf","Host did not authorize shelf placement"): return
	await create_timer(0.35).timeout
	rider.take_action("open_notebook")
	if not await _expect(func(): return rider.page == "shelf" and host.page == "", "Shelf should open only on requesting passenger"): return
	rider.show_page("journal")
	if not await _expect(func(): return rider.page == "field" and not rider.journey.field_access("journal"),"Passenger bypassed journal lock"): return
	await create_timer(0.35).timeout
	rider.request_action.rpc_id(1,"noticeboard","take_paper_map")
	await create_timer(0.4).timeout
	if not await _expect(func(): return not host.journey.paper_map,"Host accepted roadside action from seated passenger"): return
	host.journey.travel(88)
	host.car.reset_pose(host.journey.distance)
	await _expect(func(): return abs(clients[1].remote_distance - 88) < 0.1, "Vehicle distance out of sync")
	var stop_id := "lookout:%s:8" % host.world.world_seed
	var edge: String = host.world.graph.stop_edge(stop_id)
	var curve: Curve3D = host.world.graph.curves[edge]
	var arc := curve.get_baked_length() - 3
	var tangent := curve.sample_baked(arc + 1) - curve.sample_baked(arc)
	var pose := {"edge_id":edge, "arc_m":arc, "direction":-1, "lateral_m":1.3,
		"heading":atan2(tangent.x,tangent.z)}
	host.car.apply_route_pose(pose)
	host.journey.distance = host.car.distance
	host.journey.stop_visits[stop_id] = 2
	host.update_location()
	if not await _expect(func(): return host.journey.current_stop_id == stop_id, "Far stop fixture outside stop"): return
	for guest in clients:
		if not await _expect(func(): return matches_host(host,guest,stop_id), "Passenger far branch mismatch"): return
	print("Before reconnect ",host.car.route_pose()," stop=",stop_id," passenger=",clients[0].car.route_pose())
	clients[0].cancel_join()
	await _expect(func(): return host.multiplayer.get_peers().size() == 2, "Peer slot not released", 12000)
	clients[0].show_page("lan")
	clients[0].address.text = "127.0.0.1"
	clients[0].join_host()
	if not await _expect(func(): return matches_host(host,clients[0],stop_id), "Rejoin far branch mismatch"): return
	print("After reconnect ",clients[0].car.route_pose()," stop=",clients[0].remote_stop_id)
	host.journey.endless = true
	host.world.configure(host.world.world_seed,true)
	edge = "tile/0/70/south"
	if not await _expect(func(): return host.world.graph.ensure_edge(edge),"Endless southern road missing"): return
	stop_id = host.world.graph.edge_stops[edge][0]
	curve = host.world.graph.curves[edge]
	pose.edge_id = edge
	pose.arc_m = curve.get_closest_offset(host.world.graph.stops[stop_id])
	host.car.apply_route_pose(pose)
	host.journey.distance = host.car.distance
	host.journey.stop_visits[stop_id] = 2
	host.update_location()
	if not await _expect(func(): return clients[1].world.endless and matches_host(host,clients[1],stop_id),"Passenger must generate the same event beyond the story radius"): return
	host.disconnect_game("")
	await _expect(func(): return not clients[2].playing and clients[2].page == "menu", "Host disconnect stranded passenger", 12000)
	for guest in clients:
		guest.disconnect_game("")
	for path in branches:
		set_multiplayer(null, path)
		root.get_node(path).free()
	print("ENet host and three passengers: ", "FAILED" if failed else "PASS")
	quit(1 if failed else 0)

func matches_host(host, guest, id: String) -> bool:
	if not guest.passenger or guest.remote_stop_id != id or guest.remote_visits.get(id,0) != 2:
		return false
	var a: Dictionary = host.car.route_pose()
	var b: Dictionary = guest.car.route_pose()
	return (host.world.world_seed == guest.world.world_seed and a.edge_id == b.edge_id
		and a.direction == b.direction and absf(a.arc_m-b.arc_m) < 0.02
		and absf(a.lateral_m-b.lateral_m) < 0.02 and absf(angle_difference(a.heading,b.heading)) < 0.001
		and host.car.position.distance_to(guest.car.position) < 0.02)

func wet_snapshot_matches(host, guest) -> bool:
	var h: Dictionary = host.world.environment_sample
	var g: Dictionary = guest.world.environment_sample
	return guest.passenger and guest.last_snapshot>=0 and h.precipitation>.15 and h.wetness>.2 and g.weather==h.weather and absf(g.wetness-h.wetness)<.002 and absf(g.pressure_hpa-h.pressure_hpa)<.02 and guest.world.world_seed==host.world.world_seed
