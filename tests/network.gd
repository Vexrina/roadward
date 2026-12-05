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
		await _expect(func(): return guest.passenger and guest.remote_actions.has("explore"), "Missing initial authoritative snapshot")
	clients[0].take_action("explore")
	await _expect(func(): return host.journey.discoveries.size() == 1, "Passenger action did not reach host")
	for guest in clients:
		await _expect(func(): return not guest.remote_actions.has("explore"), "Host action did not propagate to all passengers")
	host.journey.travel(88)
	host.car.reset_pose(host.journey.distance)
	await _expect(func(): return abs(clients[1].remote_distance - 88) < 0.1, "Vehicle distance out of sync")
	# Move the authoritative test vehicle onto the physical siding and verify the
	# clients reconstruct its seed, segment and persistent stop at a snapshot.
	var camp: Vector3 = host.world.camp_position()
	host.journey.travel(-camp.z - host.journey.distance)
	host.car.reset_pose(host.journey.distance)
	host.car.position.x = host.world.camp_road_x(-camp.z)
	for guest in clients:
		if not await _expect(func(): return guest.world.camp_id() == host.world.camp_id() and absf(guest.car.position.x - host.car.position.x) < 0.1 and guest.world.route_at(guest.car.position, "main") == "camp", "Passenger branch or camp differs"): return
		if not await _expect(func(): return guest.remote_segment == "camp" and guest.remote_stop_id == host.world.camp_id() and not guest.remote_actions.has("rest"), "Passenger stop or camp actions differ"): return
	clients[0].cancel_join()
	await _expect(func(): return host.multiplayer.get_peers().size() == 2, "Peer slot not released", 12000)
	clients[0].show_page("lan")
	clients[0].address.text = "127.0.0.1"
	clients[0].join_host()
	await _expect(func(): return clients[0].passenger and abs(clients[0].remote_distance + camp.z) < 0.1, "Rejoining passenger did not recover current trip")
	host.disconnect_game("")
	await _expect(func(): return not clients[2].playing and clients[2].page == "menu", "Host disconnect stranded passenger", 12000)
	for guest in clients:
		guest.disconnect_game("")
	for path in branches:
		set_multiplayer(null, path)
		root.get_node(path).free()
	print("ENet host and three passengers: ", "FAILED" if failed else "PASS")
	quit(1 if failed else 0)
