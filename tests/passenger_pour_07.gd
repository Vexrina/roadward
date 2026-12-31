extends "res://tests/vehicle_care_07.gd"
## A real loopback client drives the E menu. Check the passenger inventory,
## driver inventory, tank and saved trip independently of the progress arc.

class SaveProbe extends "res://scripts/journey/journey.gd":
	var slot := "user://roadward-pour-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var writes := 0

	func save_game(_path: String = PERSIST_PATH, background := false) -> bool:
		writes += 1
		return super.save_game(slot,background)

var host
var guest
var peer: int
var key: String
var can
var driver_can

func _tank() -> float:
	return host.journey.fuel * host.car.config.tank_liters / 100.0

func _caught_up() -> bool:
	var local = guest.journey.inventory.can_at("hand")
	return (local and local.uid==can.uid and is_equal_approx(local.liters,can.liters)
		and is_equal_approx(host.journey.fuel,guest.journey.fuel)
		and host.journey.inventory.revision==guest.journey.inventory.revision)

func _check_save() -> void:
	var saved := SaveProbe.new()
	_check(host.journey.finish_save(),"Finish background save")
	if not saved.load_game(host.journey.slot):
		_check(false,"Load isolated co-op save")
		return
	var held = saved.inventory.with_passenger(key,saved.inventory.can_at.bind("hand"))
	_check(held and held.uid==can.uid and is_equal_approx(held.liters,can.liters),"Passenger keeps remaining fuel")
	_check(is_equal_approx(saved.fuel,host.journey.fuel),"Save contains the same tank level")

func _setup_case(site: String) -> bool:
	host = _game("Care")
	_display(host)
	host.journey = SaveProbe.new()
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var started := server.create_server(0,1)
	if not await _expect(func(): return started==OK,"Start loopback host",0): return false
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	host.journey.route_seed = SEED
	host.journey.fuel = 60.0
	if site=="approach":
		host.journey.route_pose = {"edge_id":"approach","arc_m":300.0,"direction":1,"lateral_m":0.0,"heading":0.0}
	host.begin()
	if site=="spring":
		var parking := _nearby(host.world.graph)
		var spring := await _park(host,parking.spring)
		if not await _expect(func(): return spring!=null,"Park by the generated spring",0): return false
	host.car.vehicle_state.handbrake = true
	guest = _game("Walker")
	_display(guest)
	var client := ENetMultiplayerPeer.new()
	var connected := client.create_client("127.0.0.1",server.host.get_local_port())
	guest.multiplayer.multiplayer_peer = client
	if not await _expect(func(): return connected==OK and guest.car.local_seat==1 and not guest.awaiting_snapshot,"Join at "+site,12000): return false
	peer = guest.multiplayer.get_unique_id()
	key = host.peer_keys[peer]
	var bag = host.journey.inventory
	bag.with_passenger(key,func():
		_check(bag.add("can_plastic_5",1,"hand"),"Passenger takes a 5 L can")
		can = bag.can_at("hand")
		can.liters = 5.0
	)
	host.publish_state()
	if not await _expect(_caught_up,"Passenger equipment"): return false
	guest.riders.send("hold/kit/pour/%d"%can.uid,"pour",host.car.global_position)
	if not await _expect(func(): return host.riders.last_command.get(peer)==guest.riders.command_id,"Seated request arrived"): return false
	_check(host.riders._pour.is_empty(),"Cannot pour from inside the cabin")
	guest.cabin_command("exit")
	if not await _expect(func(): return guest.car.on_foot and host.peer_walking(peer) and guest.car.doorway_elapsed>=guest.car.DOORWAY_SECONDS,"Passenger steps out"): return false
	await create_timer(.55).timeout
	return true

func _use_key(game, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_E
	e.pressed = pressed
	game._input(e)

func _open(game) -> bool:
	_aim(game,game.car.to_global(Vector3(0,1,0)))
	_use_key(game,true)
	return await _expect(func(): return game.interaction.is_menu_open(),"Open radial menu on the body")

func _choose(game) -> void:
	var wheel = game.interaction.menu
	var index: int = wheel.actions.find_custom(func(a): return a.id.begins_with("kit/pour/"))
	_check(index>=0 and wheel.actions[index].get("hold_time",0)>0 and wheel.actions[index].has("transfer"),"Timed pour sector")
	_key(game,KEY_1+index)
	_check(wheel.chosen_id().begins_with("kit/pour/"),"Select pour with the keyboard")

func _measure(game, source) -> bool:
	_aim(game,game.car.to_global(Vector3(0,1,0)))
	var fuel := _tank()
	_key(game,KEY_E)
	await create_timer(.15).timeout
	_check(_tank()==fuel and source.liters==5.0,"Tap does not pour")
	if not await _open(game): return false
	var writes: int = host.journey.writes
	_choose(game)
	await create_timer(.85).timeout
	_check(_tank()-fuel > .55 and _tank()-fuel < 1.05 and host.journey.writes==writes,"Metered before release without mid-stream saves")
	if game==guest:
		var actor = host.car.passengers.riders[0]
		var model = actor.get_node_or_null("PourCan")
		_check(actor.pouring and model and model.is_visible_in_tree() and model.global_basis.y.y<0 and not actor.bottle.visible,"Driver sees the passenger tipping the can")
		_check(guest.car.local_actor().pouring and guest.car.carried_can.global_basis.y.y<0,"Local can follows the hand")
	_use_key(game,false)
	if not await _expect(func(): return _caught_up() and host.riders._pour.is_empty(),"Replicate release and remaining litres"): return false
	var amount := _tank()-fuel
	_check(amount>.68 and amount<1.05 and is_equal_approx(source.liters+amount,5.0),"About 1 L/s, fuel conserved")
	_check(host.journey.writes==writes+1,"Save partial transfer once on release")
	_check_save()
	await create_timer(.2).timeout
	_check(is_equal_approx(amount,_tank()-fuel),"No extra fuel after release")
	print("  ",game.get_parent().name," · ",amount," L · remaining ",source.liters," L")
	return true

func _reject_invalid() -> bool:
	var fuel := _tank()
	var revision: int = host.journey.inventory.revision
	var action := "kit/pour/%d"%can.uid
	var begin := "hold/"+action
	var point: Vector3 = host.car.global_position
	var feet: Vector3 = host.peer_position(peer)
	var rider = guest.riders
	var server = host.riders
	# Replay, wrong command number, stale inventory, wrong can, one-shot
	# protocol, arbitrary point and an obstructed but nearby body panel.
	for revision_pair in [[rider.command_id,revision],[-1,revision],[rider.command_id+1,-1],[rider.command_id+2,revision-1]]:
		rider.request.rpc_id(1,"pour",begin,revision_pair[0],revision_pair[1],point)
	rider.command_id += 2
	rider.send("hold/kit/pour/%d"%driver_can.uid,"pour",point)
	rider.send(action,"pour",point)
	rider.send("pour","pour",point)
	rider.send(begin,"pour",point+Vector3.RIGHT)
	server._world_request(peer,"pour",action,point)
	if not await _expect(func(): return server.last_command[peer]==rider.command_id,"All invalid commands delivered"): return false
	_check(server._pour.is_empty() and _tank()==fuel,"Stale or forged commands never start a transfer")
	can.fuel_type = "diesel"
	rider.send(begin,"pour",point)
	if not await _expect(func(): return server.last_command[peer]==rider.command_id,"Wrong fuel request arrived"): return false
	_check(server._pour.is_empty(),"Host checks the fuel type independently")
	can.fuel_type = "petrol"
	_check(not server._find_target("pour",point,point+Vector3.RIGHT*6),"Server checks reach to the panel")
	host.car.speed = 2.0
	_check(not server._find_target("pour",point,feet),"No pouring on the move")
	host.car.speed = 0.0
	var wall := StaticBody3D.new()
	wall.collision_layer = 4
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(.08,2,2)
	shape.shape = box
	wall.add_child(shape)
	host.add_child(wall)
	wall.global_position = host.car.to_global(Vector3(1.3,1.1,-.36))
	await physics_frame
	await physics_frame
	rider.send(begin,"pour",point)
	if not await _expect(func(): return server.last_command[peer]==rider.command_id,"Blocked request arrived"): return false
	_check(server._pour.is_empty() and not server._find_target("pour",point,feet),"A wall between player and panel blocks the action")
	wall.free()
	await physics_frame
	rider.send(begin,"pour",point)
	if not await _expect(func(): return not server._pour.is_empty(),"Unobstructed hold accepted"): return false
	var serial: int = rider.command_id
	await create_timer(.15).timeout
	rider.confirm_hold.rpc_id(1,serial,serial,false)
	rider.confirm_hold.rpc_id(1,serial-1,serial+1,true)
	if not await _expect(func(): return server._pour.is_empty(),"No fresh input expires the hold"): return false
	rider.command_id += 2
	rider.confirm_hold.rpc_id(1,serial,rider.command_id,true)
	await create_timer(.15).timeout
	_check(_tank()==fuel and host.journey.inventory.revision==revision,"No transfer on start, replay or expired release")
	# Even many fresh commands in one tick cannot buy extra time.
	rider.send(begin,"pour",point)
	if not await _expect(func(): return not server._pour.is_empty(),"Begin after timeout"): return false
	serial = rider.command_id
	var start_tick: int = server._pour.tick
	await create_timer(.14).timeout
	for i in 24:
		rider.command_id += 1
		rider.confirm_hold.rpc_id(1,serial,rider.command_id,i==23)
	if not await _expect(func(): return server._pour.is_empty() and _caught_up(),"Burst complete"): return false
	var elapsed := float(Engine.get_physics_frames()-start_tick)/Engine.physics_ticks_per_second
	_check(_tank()>fuel and _tank()-fuel<=elapsed+.0001,"Burst capped at one litre per host second")
	return true

func _interrupt() -> bool:
	for change_item in [false,true]:
		if not await _open(guest): return false
		_choose(guest)
		var before := _tank()
		if not await _expect(func(): return _tank()>before,"Start a partial transfer"): return false
		var bag = host.journey.inventory
		if change_item:
			bag.with_passenger(key,func(): _check(bag.move(can,"pack"),"Stow the can mid-pour"))
		else:
			_aim(guest,guest.car.to_global(Vector3(4,1,0)))
			_check(not guest.resolve_interaction().get("actions",[]).any(func(a): return a.id.begins_with("kit/pour/")),"No pour through nearby seat fallback")
		if not await _expect(func(): return host.riders._pour.is_empty() and not guest.interaction.is_holding(),"Loss of aim or inventory change cancels on both peers"): return false
		_use_key(guest,false)
		var stopped := _tank()
		await create_timer(.3).timeout
		_check(_tank()==stopped,"No continuation after cancellation")
		if change_item:
			bag.with_passenger(key,func(): _check(bag.move(can,"hand"),"Return the same can"))
			host.publish_state()
		if not await _expect(_caught_up,"Keep the partial volumes"): return false
	return true

func _compete() -> bool:
	host.journey.fuel = 99.0
	host.publish_state()
	if not await _expect(_caught_up,"Almost full tank"): return false
	var total: float = _tank()+can.liters+driver_can.liters
	var kept: float = driver_can.liters
	if not await _open(host) or not await _open(guest): return false
	_choose(guest)
	if not await _expect(func(): return not host.riders._pour.is_empty(),"Passenger holds the filler"): return false
	_choose(host)
	if not await _expect(func(): return _caught_up() and host.journey.fuel==100 and not guest.interaction.is_holding(),"Stop automatically when full"): return false
	_use_key(host,false)
	_use_key(guest,false)
	_check(kept==driver_can.liters and is_equal_approx(_tank()+can.liters+driver_can.liters,total),"Two contenders, one last portion")
	_check(not guest.resolve_interaction().get("actions",[]).any(func(a): return a.id.begins_with("kit/pour/")),"No pour at a full tank")
	guest.riders.send("hold/kit/pour/%d"%can.uid,"pour",host.car.global_position)
	await create_timer(.15).timeout
	_check(host.riders._pour.is_empty() and is_equal_approx(_tank()+can.liters+driver_can.liters,total),"Host refuses a full tank")
	return true

func _drop_connection() -> bool:
	host.journey.fuel = 60.0
	var bag = host.journey.inventory
	can.liters = .19
	bag.revision += 1
	host.publish_state()
	if not await _expect(_caught_up,"A small remainder in the can"): return false
	if not await _open(guest): return false
	var before := _tank()
	_choose(guest)
	if not await _expect(func(): return can.liters==0 and _caught_up() and not guest.interaction.is_holding(),"Automatic stop when empty"): return false
	_use_key(guest,false)
	_check(is_equal_approx(_tank()-before,.19),"The last 190 ml reach the tank exactly once")
	_check(bag.move(driver_can,"pack"),"Driver puts away their can")
	bag.with_passenger(key,func():
		_check(bag.move(can,"pack") and bag.add("can_metal_20",1,"hand"),"Passenger lifts a two-handed can")
		can = bag.can_at("hand")
		can.liters = 12.0
	)
	host.publish_state()
	if not await _expect(_caught_up,"Ready for disconnect"): return false
	if _capture:
		await _at(host,Vector3(2.8,0,1.8),host.car.to_global(Vector3(1.48,1.15,-.36)))
		host.message("")
	if not await _open(guest): return false
	before = _tank()
	_choose(guest)
	if not await _expect(func(): return _tank()>before,"Start before disconnect"): return false
	_check(host.car.passengers.riders[0].carrying and guest.car.local_actor().carrying,"Both views use the two-handed grip")
	if _capture: await create_timer(.76).timeout
	await _shot(guest,host,"passenger-pour")
	guest.disconnect_game("")
	if not await _expect(func(): return host.crew.size()==1 and host.riders._pour.is_empty(),"Release the filler on disconnect"): return false
	_check(is_equal_approx(_tank()-before+can.liters,12.0),"Connection loss conserves fuel")
	_check_save()
	return true

func _test() -> void:
	for site in ["start","approach","spring"]:
		if not await _setup_case(site): return
		print("Pour ",site," ",host.car.global_position)
		if not await _measure(guest,can): return
		_check(host.journey.inventory.add("can_plastic_5",1,"hand"),"Driver's own can")
		driver_can = host.journey.inventory.can_at("hand")
		driver_can.liters = 5.0
		host.publish_state()
		if not await _exit_driver(host): return
		await create_timer(.55).timeout
		if not await _measure(host,driver_can): return
		if site=="start":
			if not await _reject_invalid(): return
			if not await _interrupt(): return
			if not await _compete(): return
			if not await _drop_connection(): return
		else: guest.disconnect_game("")
		host.disconnect_game("")
		for suffix in ["",".bak"]:
			var path: String = host.journey.slot+suffix
			if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
		for path in branches:
			set_multiplayer(null,path)
			root.get_node(path).free()
		branches.clear()
		await create_timer(.25).timeout
	print("Passenger pour 0.7 · ","FAIL" if failed else "PASS")
	quit(1 if failed else 0)
