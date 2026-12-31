extends "res://tests/vehicle_care_07.gd"
## Real input, generated van, two inventories, one authoritative reserve.
const Siphon := preload("res://scripts/items/siphon.gd")

func _test() -> void:
	var game := _game("Care")
	_display(game)
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var started := server.create_server(0,1)
	if not await _expect(func(): return started==OK,"Loopback server",0): return
	game.multiplayer.multiplayer_peer = server
	game._begin_host()
	var trip = game.journey
	trip.route_seed = SEED
	trip.hour = 12.0
	trip.endless = true
	trip.fuel = 60.0
	var bag = trip.inventory
	_check(bag.add("can_plastic_5",1,"hand"),"Driver's can")
	var can = bag.can_at("hand")
	can.liters = 3.0
	game.begin()
	var graph = game.world.graph
	graph.local_edges(Vector3.ZERO,44000)
	var id := ""
	for address: String in graph.turnouts:
		if address.begins_with("rest:van:") and (id.is_empty() or graph.stops[id].length()>graph.stops[address].length()):
			id = address
	if not await _expect(func(): return not id.is_empty(),"Van turnout",0): return
	var site := await _park(game,id)
	if not await _expect(func(): return site and trip.current_stop_id==id,"Van is loaded"): return
	var target: StaticBody3D
	for child in site.get_children():
		if child.has_meta("fuel_port"): target = child
	if not await _expect(func(): return target!=null,"Fuel filler",0): return
	var tap := target.to_global(target.get_meta("fuel_port"))
	var feet := tap-site.global_basis.x*1.36
	var guest := _game("Walker")
	_display(guest)
	var client := ENetMultiplayerPeer.new()
	var result := client.create_client("127.0.0.1",server.host.get_local_port())
	guest.multiplayer.multiplayer_peer = client
	if not await _expect(func(): return result==OK and guest.car.local_seat==1 and not guest.awaiting_snapshot,"Join at van",12000): return
	var peer: int = guest.multiplayer.get_unique_id()
	if not await _exit_driver(game): return
	await _at(game,game.car.to_local(feet),tap)
	var fuel: float = trip.fuel
	_use(game)
	_check(game.trail._pending.is_empty() and can.liters==3,"No hose, no action")
	game.apply_action("encounter","road/drain")
	_check(trip.fuel==fuel and not trip.events_done.has(id),"No menu drain")
	_check(bag.add("hose",1,"hand"),"Hose in the second hand")
	var hose = bag.first("hose")
	var wear: int = hose.durability
	game.publish_state()
	await physics_frame
	_aim(game,tap)
	_use(game)
	if not await _expect(func(): return game.trail._pending.has(1) and guest.car.driver.has_node("SiphonView"),"Start hose across peers"): return
	await _at(game,game.car.to_local(feet-site.global_basis.x*5),tap)
	if not await _expect(func(): return not game.trail._pending.has(1) and not guest.car.driver.has_node("SiphonView"),"Walk away cancels on both screens"): return
	_check(hose.durability==wear and can.liters==3 and Siphon.remaining(trip,id)==5,"Cancelled siphon loses nothing")
	await _at(game,game.car.to_local(feet),tap)
	_use(game)
	if not await _expect(func(): return game.trail._pending.has(1),"Start again"): return
	_check(bag.move(hose,"pack"),"Stow during the gesture")
	if not await _expect(func(): return not game.trail._pending.has(1) and not game.car.driver.has_node("SiphonView"),"Inventory change cancels siphon"): return
	_check(can.liters==3 and hose.durability==wear and bag.move(hose,"hand"),"Re-equip hose")
	game.publish_state()
	_aim(game,tap)
	_use(game)
	if not await _expect(func(): return game.trail._pending.has(1) and guest.car.driver.has_node("SiphonView"),"Driver starts a partial transfer"): return
	await create_timer(1.0).timeout
	_check(can.liters==3 and hose.durability==wear and not game.car._cargo.carried_can.visible,"Fuel is committed after the gesture, no duplicate can")
	await _shot(guest,game,"siphon-driver")
	if not await _expect(func(): return can.liters==5 and Siphon.remaining(guest.journey,id)==3,"Two litres to driver, three left"): return
	_check(hose.durability==wear-1 and trip.fuel==fuel and game.car._cargo.carried_can.visible,"One use of the driver's hose, car tank unchanged")
	_check(bag.move(can,"pack") and bag.move(hose,"pack"),"Driver stows the full can and hose")
	var key: String = game.peer_keys[peer]
	bag.with_passenger(key,func():
		_check(bag.add("hose",1,"belt") and bag.add("can_metal_20",1,"hand"),"Two-handed passenger can and belt hose")
	)
	game.publish_state()
	if not await _expect(func(): return guest.journey.inventory.can_at("hand")!=null,"Passenger equipment"): return
	guest.cabin_command("exit")
	if not await _expect(func(): return guest.car.on_foot and game.peer_walking(peer) and guest.car.doorway_elapsed>=guest.car.DOORWAY_SECONDS,"Passenger exit"): return
	await _at(game,game.car.to_local(feet-site.global_basis.x*.58-site.global_basis.z*1.98),tap-site.global_basis.x*.79-Vector3.UP*.14)
	# Place the test passenger on the accessible side, preserving host authority.
	feet.y = game.world.ground_height(feet.x,feet.z)
	game.riders.walkers[peer].point = feet
	await _at(guest,guest.car.to_local(feet),tap)
	if not await _expect(func(): return guest.trail._prompt.contains("шлангом") and game.peer_position(peer).distance_to(feet)<.5,"Passenger aims at the same van"): return
	guest.request_action.rpc_id(1,"encounter","road/drain",guest.journey.inventory.revision)
	await create_timer(.15).timeout
	_check(trip.fuel==fuel and Siphon.remaining(trip,id)==3,"Legacy network drain rejected")
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 1.0
	guest._input(trigger)
	var actor = game.car.passengers.riders[0]
	if not await _expect(func(): return game.trail._pending.has(peer) and actor.has_node("SiphonView") and guest.car.local_actor().has_node("SiphonView"),"Passenger trigger starts siphon"): return
	bag.with_passenger(key,func():
		_check(bag.move(bag.first("hose"),"pack"),"Passenger stows hose")
	)
	game.publish_state()
	if not await _expect(func(): return not game.trail._pending.has(peer) and not actor.has_node("SiphonView") and not guest.car.local_actor().has_node("SiphonView"),"Passenger cancellation clears both views"): return
	_check(guest.journey.inventory.can_at("hand").liters==0 and Siphon.remaining(trip,id)==3,"Remainder intact after passenger cancellation")
	bag.with_passenger(key,func():
		_check(bag.move(bag.first("hose"),"belt"),"Passenger re-equips hose")
	)
	game.publish_state()
	if not await _expect(func(): return guest.journey.inventory.revision==bag.revision,"Belt update arrives"): return
	trigger.axis_value = 0.0
	guest._input(trigger)
	trigger.axis_value = 1.0
	guest._input(trigger)
	if not await _expect(func(): return game.trail._pending.has(peer) and actor.has_node("SiphonView"),"Retry with the trigger"): return
	await create_timer(1.55).timeout
	_check(actor.active_action=="siphon" and actor.get_node("SiphonView").is_visible_in_tree(),"Driver sees passenger working")
	_check(guest.resolve_interaction().is_empty(),"No unrelated prompts over the transfer")
	await _shot(guest,game,"siphon-passenger")
	if not await _expect(func(): return guest.journey.inventory.can_at("hand").liters==3 and Siphon.remaining(trip,id)==0,"Passenger collects just the remainder",6000): return
	_check(guest.journey.inventory.first("hose").durability==wear-1 and hose.durability==wear-1 and can.liters==5 and trip.fuel==fuel,"Independent inventories, fixed five-litre supply")
	_use(guest)
	await create_timer(.25).timeout
	_check(not game.trail._pending.has(peer) and not actor.has_node("SiphonView"),"No duplicate claim")
	guest.disconnect_game("")
	game.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	await create_timer(.3).timeout
	print("Siphon 0.7 · ",id," · 2 + 3 litres · ","FAIL" if failed else "PASS")
	quit(1 if failed else 0)
