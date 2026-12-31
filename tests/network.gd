extends SceneTree

const Game := preload("res://scenes/main.tscn")

# Route the host's automatic post-action save away from the player's slot.
class TestJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH, _background := false) -> bool:
		return true

var failed := false
var branches: Array[NodePath] = []
var seat_paths: Array[String] = []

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
	game.seat_keys.path = "user://roadward-seat-test-%d-%s.cfg" % [OS.get_process_id(),label]
	seat_paths.append(game.seat_keys.path)
	game.name = "Game"
	viewport.add_child(game)
	return game

func _finalize() -> void:
	for path in seat_paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)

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
	host.journey.legacy_stations = {"0/4":true}
	host.journey.compact_posts = false
	host.begin()
	var rain_edge: String = host.world.graph.legacy_edge(Vector3(0,0,-9200),"main")
	var road: Curve3D = host.world.graph.curves[rain_edge]
	var arc_rain := road.get_closest_offset(Vector3(0,0,-9200))
	host.car.apply_route_pose({"edge_id":rain_edge,"arc_m":arc_rain,"direction":1,"heading":0.0,"lateral_m":0.0})
	var wet_minute := -1
	for minute in range(540,540+1440*8,5):
		var weather: Dictionary = host.world.Weather.sample(Vector2(host.car.position.x,host.car.position.z),107,minute)
		if weather.precipitation>.2 and weather.wetness>.3:
			wet_minute = minute
			break
	if not await _expect(func(): return wet_minute>=0,"No wet weather in fixture",0): return
	host.journey._advance_clock((wet_minute-host.journey.absolute_minutes())/60.0)
	host._physics_process(0.0)
	host.journey.hydration = 50
	host.journey.wheel_condition = [78.0,82.0,90.0,94.0]
	host.journey.wheel_pressure = [2.05,2.1,2.15,2.2]
	host.journey.dirt = 64
	host.journey.mud = 28
	if not host.host_active:
		push_error("Could not start ENet server")
		quit(1)
		return
	var clients: Array[Node] = []
	for i in 3:
		var guest := _game("Passenger%d" % i)
		guest.show_page("lan")
		guest.address.text = host.discovery.code if i==0 else "127.0.0.1"
		guest.join_host()
		clients.append(guest)
	await _expect(func(): return host.multiplayer.get_peers().size() == 3, "Host did not admit three passengers")
	for guest in clients:
		await _expect(func(): return guest.passenger and guest.remote_actions.has("drink"), "Missing initial authoritative snapshot")
		if not await _expect(func(): return not guest.journey.compact_posts and guest.world.graph.station_name(0,4)=="Гараж" and guest.world.graph.station_name(0,7)==host.world.graph.station_name(0,7),"Passenger sees migrated and regional stations"): return
		if not await _expect(func(): return wet_snapshot_matches(host,guest), "Late passenger rain mismatch"): return
		if not await _expect(func(): return wheels_match(host,guest), "Initial per-wheel state"): return
		if not await _expect(func(): return guest.journey.dirt==64 and guest.journey.mud==28,"Host mud and dust"): return
	var guest_id: int = clients[0].multiplayer.get_unique_id()
	clients[0].open_object("dashboard")
	var before_service: Dictionary = host.trip_details(guest_id)
	host.journey.dirt = 63
	if not await _expect(func(): return clients[0].journey.dirt==63 and clients[0].journey.mud==28,"Rounded mud survives partial cleaning"): return
	host.journey.wheel_pressure[2] = 2.3
	host.journey.wheel_condition[0] = 96.0
	var after_service: Dictionary = host.trip_details(guest_id)
	var patch: Dictionary = host._changed_fields(before_service,after_service)
	if not await _expect(func(): return patch.has("shared") and not patch.has("equipment") and not patch.has("crew"),"Tire service skips unchanged backpacks and crew",0): return
	if not await _expect(func(): return host._changed_fields({"find":{"key":"food"}},{"find":{}})=={"find":{}},"Removing the last find sends an empty map",0): return
	if not await _expect(func(): return clients.all(func(c): return wheels_match(host,c)), "Replicate individual tire service"): return
	if not await _expect(func(): return clients[0].body.get_node("DashboardStatus").text == host.journey.status_text(),"Update open dashboard after tire service"): return
	clients[0].show_page("")
	if not await _expect(func(): return host.car.passengers.riders.size()==3 and clients.all(func(c): return c.car.passengers.riders.size()==3),"Four visible seats"): return
	var seats := {}
	for guest in clients:
		var slot: int = guest.car.passengers.seat
		seats[slot] = true
		var actor = guest.car.passengers.riders[slot]
		if not await _expect(func(): return actor.position == guest.car.config.passenger_seats[slot],"Seat in vehicle coordinates"): return
	if not await _expect(func(): return seats.size()==3,"Distinct passenger positions"): return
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
	host.journey.pet = "Белая лайка"
	host.journey.pet_energy = 100.0
	host.journey.inventory.add("poncho",1,"worn")
	host.journey.inventory.add("bicycle",1,"hand")
	host.car.toggle_foot()
	if not await _expect(func(): return (clients[1].remote_day == host.journey.game_day() and
			absf(clients[1].remote_hour-host.journey.hour)<0.002 and
			clients[1].car.driver.was_walking and not clients[1].car.on_foot),
			"Passenger sees the host on foot at host time"): return
	if not await _expect(func(): return clients.all(func(c): return is_equal_approx(c.world.walker_visibility,.7) and c.world.walker_xz.distance_to(host.world.walker_xz)<.1),"Passengers see the driver raincoat and position"): return
	if not await _expect(func(): return clients.all(_sees_bicycle),"Visible bicycle in driver hands without passenger inventory copy"): return
	host.journey.inventory.consume(host.journey.inventory.first("bicycle"))
	host.journey.inventory.add("hose",1,"hand")
	host.journey.inventory.add("can_plastic_5",1,"hand")
	if not await _expect(func(): return clients.all(func(c): return c.car.passengers.hands.size()==2 and c.car.driver.can_side==-1 and c.car.passengers.hands[1].visible),"Passengers see the smaller can in the left hand"): return
	for id in ["hose","can_plastic_5"]: host.journey.inventory.consume(host.journey.inventory.first(id))
	if not await _expect(func(): return clients.all(func(c): return c.car.passengers.hands.is_empty()),"Released load vanishes"): return
	var pet: Node3D = host.car._pet_model
	if not await _expect(func(): return pet.position.y<0.5 and _pet_matches(host,clients),"All passengers see the pet on foot"): return
	host.journey.act("life_stay")
	if not await _expect(func(): return absf(host.car.to_local(pet.global_position).x-1.6)<0.02 and _pet_matches(host,clients),"Pet waits by passenger door"): return
	host.journey.act("life_call")
	if not await _expect(func(): return pet.position.x<1.0 and _pet_matches(host,clients),"Pet returns to driver"): return
	host.journey.set_meta("driver_prone",true)
	if not await _expect(func(): return clients.all(func(c): return c.journey.get_meta("driver_prone",false)),"Passengers receive bear protection state"): return
	host.car.toggle_foot()
	host.journey.inventory.consume(host.journey.inventory.first("poncho"))
	if not await _expect(func(): return clients.all(func(c): return c.world.walker_visibility==0 and not c.world.walker_xz.is_finite() and not c.journey.get_meta("driver_prone",false)),"Boarding hides driver from wildlife"): return
	if not await _expect(func(): return pet.position.y>0.8 and _pet_matches(host,clients),"Pet boards behind occupied passenger seat"): return
	host.journey.pet = ""
	host.journey.pet_energy = 0.0
	if not await _expect(func(): return clients.all(func(c): return not c.car._pet_model.visible and not c.car.remote_driver.has("pet_pose")),"Removing companion clears network pose"): return
	clients[0].show_page("inventory")
	var drinker = clients[0]
	var bottle: int = drinker.journey.inventory.first("water").uid
	drinker.request_action.rpc_id(1,"backpack","drink",drinker.journey.inventory.revision)
	await create_timer(.15).timeout
	if not await _expect(func(): return host.journey.hydration < 56 and host.journey.water==3,"Reject instant drink without bottle",0): return
	drinker.take_action("kit/move/%d/hand"%bottle)
	if not await _expect(func(): return drinker.journey.inventory.in_hand()!=null and drinker.journey.inventory.in_hand().uid==bottle,"Claim shared bottle"): return
	drinker.show_page("")
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 1.0
	drinker._input(trigger)
	if not await _expect(func(): return host.journey.hydration > 99 and drinker.journey.water==2,"Passenger drinks from hand"): return
	drinker.show_page("inventory")
	drinker.take_action("kit/move/%d/trunk"%bottle)
	if not await _expect(func(): return host.journey.water==2, "Return unused bottles to shared stock"): return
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
	# Convoys now depart with a waybill, map and notebook. Simulate an
	# unequipped stop before checking the host's grip on shared equipment.
	if not await _expect(func(): return host.journey.paper_map and clients.all(func(c): return c.journey.paper_map and c.journey.north.get("phase")=="waybill"),"Initial convoy shares its map and waybill"): return
	host.journey.paper_map = false
	host.journey.notebook_location = "missing"
	host.send_details()
	if not await _expect(func(): return clients.all(func(c): return not c.journey.paper_map and c.journey.notebook_location=="missing"),"Remove initial equipment for the access check"): return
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
	rider.request_action.rpc_id(1,"noticeboard","take_paper_map",rider.journey.inventory.revision)
	await create_timer(0.4).timeout
	if not await _expect(func(): return not host.journey.paper_map,"Host accepted roadside action from seated passenger"): return
	if not await _test_personal_gear(host,clients,rider): return
	rider.show_page("")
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
	var rider_key: String = host.peer_keys[rider.multiplayer.get_unique_id()]
	rider.cancel_join()
	if not await _expect(func(): return host.multiplayer.get_peers().size()==2,"Equipped passenger disconnects"): return
	rider.show_page("lan")
	rider.address.text = "127.0.0.1"
	rider.join_host()
	if not await _expect(func(): return rider.passenger and rider.journey.inventory.outfit().has("torso") and matches_host(host,rider,stop_id),"Restore equipped passenger on reconnect"): return
	if not await _expect(func(): return host.peer_keys.get(rider.multiplayer.get_unique_id())==rider_key,"Resume the same private inventory"): return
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

func _pet_matches(host, clients: Array) -> bool:
	for guest in clients:
		var pet: Node3D = guest.car._pet_model
		var snapshot: Dictionary = guest.car.remote_driver
		if not pet.visible or not snapshot.has("pet_pose") or snapshot.walking!=host.car.on_foot: return false
		if not pet.transform.is_equal_approx(snapshot.pet_pose): return false
		if pet.global_position.distance_to(host.car._pet_model.global_position)>0.02: return false
	return true

func _sees_bicycle(guest) -> bool:
	var models = guest.car.passengers.hands
	var driver = guest.car.driver
	if models.size()!=1 or not models[0].visible or driver.held_item!="bicycle": return false
	var center: Vector3 = driver.hand_centers[0].lerp(driver.hand_centers[1],.5)
	return models[0].to_global(Vector3(.085,.275,0)).distance_to(center)<.001 and guest.journey.inventory.first("bicycle")==null

func wheels_match(host, guest) -> bool:
	for i in 4:
		if not is_equal_approx(host.journey.wheel_condition[i],guest.journey.wheel_condition[i]): return false
		if not is_equal_approx(host.journey.wheel_pressure[i],guest.journey.wheel_pressure[i]): return false
	return true

func _test_personal_gear(host,clients: Array,rider) -> bool:
	var bag = host.journey.inventory
	var old_revision: int = rider.journey.inventory.revision
	bag.add("bicycle",1,"hand")
	var bike = bag.first("bicycle")
	if not await _expect(func(): return bike!=null,"Carry bicycle",0): return false
	bag.move(bike,"rear",true)
	bag.add("cap")
	var driver_cap: int = bag.first("cap").uid
	bag.add("jacket",1,"trunk")
	var transfer: int = bag.first("jacket").uid
	if not await _expect(func(): return clients.all(func(c): return c.journey.inventory.find(transfer)!=null),"All passengers see shared luggage"): return false
	if not await _expect(func(): return clients.all(func(c): return c.journey.inventory.find(driver_cap)==null),"Driver pack remains private"): return false
	if not await _expect(func(): return clients.all(func(c): return c.journey.inventory.find(bike.uid)!=null and c.journey.inventory.find(bike.uid).secured),"Mounted bicycle replicated"): return false
	rider.request_action.rpc_id(1,"backpack","kit/move/%d/hand"%bike.uid,rider.journey.inventory.revision)
	await create_timer(.35).timeout
	if not await _expect(func(): return bag.find(bike.uid)==bike and bike.place=="rear","Passenger cannot reach an exterior rack"): return false
	rider.show_page("inventory")
	var take := "kit/move/%d/hand" % transfer
	rider.request_action.rpc_id(1,"backpack",take,old_revision)
	await create_timer(.35).timeout
	if not await _expect(func(): return bag.find(transfer).place=="trunk","Reject stale shared transfer"): return false
	rider.request_action.rpc_id(1,"clothing","kit/move/%d/worn"%driver_cap,rider.journey.inventory.revision)
	await create_timer(.35).timeout
	if not await _expect(func(): return bag.find(driver_cap).place=="pack","Reject forged driver item ID"): return false
	rider.take_action(take)
	if not await _expect(func(): return rider.journey.inventory.find(transfer)!=null and rider.journey.inventory.find(transfer).place=="hand" and bag.find(transfer)==null,"Move trunk item to private hand"): return false
	if not await _expect(func(): return clients[0].journey.inventory.find(transfer)==null and clients[2].journey.inventory.find(transfer)==null,"Private hand hidden from others"): return false
	await create_timer(.35).timeout
	rider.field_menu.select_tab("clothing")
	rider.take_action("kit/move/%d/worn"%transfer)
	var actor_id: int = rider.multiplayer.get_unique_id()
	if not await _expect(func(): return rider.journey.inventory.outfit().has("torso") and host.crew[actor_id].outfit.has("torso"),"Equip a personal jacket"): return false
	if not await _expect(func(): return clients[0].car.passengers._members[actor_id].outfit.has("torso") and clients[0].journey.inventory.outfit().is_empty(),"Visible jacket without sharing the item"): return false
	if not await _expect(func(): return bag.outfit().is_empty() and not host.trip_details(actor_id).equipment.inventory.has("passengers"),"No private roster in passenger packet"): return false
	await create_timer(.35).timeout
	rider.show_page("inventory")
	var shared_food: int = bag.first("food").uid
	rider.take_action("kit/move/%d/hand"%shared_food)
	if not await _expect(func(): return rider.journey.inventory.find(shared_food)!=null and rider.journey.inventory.find(shared_food).place=="hand" and bag.find(shared_food)==null,"Claim stock from boot"): return false
	await create_timer(.35).timeout
	rider.take_action("kit/move/%d/belt"%shared_food)
	if not await _expect(func(): return rider.journey.inventory.find(shared_food).place=="belt" and bag.find(shared_food)==null,"Personal belt"): return false
	await create_timer(.35).timeout
	rider.take_action("kit/move/%d/hand"%shared_food)
	if not await _expect(func(): return rider.journey.inventory.find(shared_food).place=="hand","Take food off belt"): return false
	await create_timer(.35).timeout
	rider.take_action("kit/move/%d/cabinet"%shared_food)
	if not await _expect(func(): return bag.find(shared_food)!=null and clients.all(func(c): return c.journey.inventory.find(shared_food)!=null and c.journey.inventory.find(shared_food).place=="cabinet"),"Cabinet shared across seats"): return false
	await create_timer(.35).timeout
	rider.take_action("kit/move/%d/hand"%shared_food)
	if not await _expect(func(): return rider.journey.inventory.find(shared_food).place=="hand" and bag.find(shared_food)==null,"Retrieve food from cabinet"): return false
	await create_timer(.35).timeout
	rider.take_action("kit/move/%d/trunk"%shared_food)
	return await _expect(func(): return bag.find(shared_food)!=null and clients.all(func(c): return c.journey.inventory.find(shared_food)!=null and c.journey.inventory.find(shared_food).place=="trunk"),"Return the same stock to everyone")
