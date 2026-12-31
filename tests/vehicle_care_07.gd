extends "res://tests/network.gd"
## Play through the main input controller in an actual generated parking bay.
## Only the initial positions and inventory are fixtures. Gesture time runs
## through the real physics loop, with no direct calls to the repair logic.
const Appearance = preload("res://scripts/driver/appearance.gd")
const Site = preload("res://scripts/world/rest_site.gd")
const SEED := 107
var _capture := ("--screenshots" in OS.get_cmdline_user_args() or "--capture" in OS.get_cmdline_user_args()) and DisplayServer.get_name()!="headless"

func _key(game, code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = down
		game._input(event)

func _use(game) -> void:
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		game._input(event)

func _aim(game, point: Vector3) -> void:
	var car = game.car
	var view: Vector3 = car.global_basis.inverse()*car._camera.global_position.direction_to(point)
	car._look = Vector2(atan2(-view.x,-view.z),asin(view.y))
	car._camera.look_at(point)
	game.refresh()

func _at(game, point: Vector3, target: Vector3) -> void:
	var pos: Vector3 = game.car.to_global(point)
	pos.y = game.world.ground_height(pos.x,pos.z)
	game.car._walk_pos = game.car.to_local(pos)
	await physics_frame
	await physics_frame
	_aim(game,target)
	await physics_frame

func _nearby(graph) -> Dictionary:
	graph.local_edges(Vector3.ZERO,44000)
	var chosen := {}
	for id: String in graph.turnouts:
		var key := id.get_slice(":",1)
		if key not in ["spring","tree"]: continue
		if not chosen.has(key) or graph.stops[id].length()<graph.stops[chosen[key]].length(): chosen[key]=id
	return chosen

func _park(game, id: String) -> Site:
	# The last automatic save can be from mid-entry. Preserve the current
	# vehicle state when teleporting to a new stop via begin().
	game._save()
	var graph = game.world.graph
	var edge: String = graph.stop_edge(id)
	var parking: Vector3 = graph.turnouts[id].parking
	var road: Curve3D = graph.curves[edge]
	var arc := road.get_closest_offset(parking)
	var forward := road.sample_baked(arc-1).direction_to(road.sample_baked(arc+1))
	game.journey.route_pose = {"edge_id":edge,"arc_m":arc,"heading":atan2(-forward.x,-forward.z),
		"direction":1,"lateral_m":(parking-road.sample_baked(arc)).dot(forward.cross(Vector3.UP)),"x":parking.x,"z":parking.z}
	game.begin()
	game.car.vehicle_state.handbrake = true
	await process_frame
	await physics_frame
	await physics_frame
	for chunk in game.world.chunks.values():
		for node in chunk.get_children():
			if node is Site and node.site_id==id: return node
	return null

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)

func _primary(game) -> String:
	var context: Dictionary = game.resolve_interaction()
	if context.is_empty() or context.actions.is_empty(): return ""
	return context.actions.front().id

func _exit_driver(game) -> bool:
	_key(game,KEY_E)
	return await _expect(func(): return game.car.on_foot and game.car.driver.board_time>=.6 and game.car.doorway_elapsed>=game.car.DOORWAY_SECONDS,"E gets the driver out",4000)

func _wheel(game, index: int) -> void:
	var wheel: Node3D = game.car._wheels[index]
	var side := 1.0 if index>=2 else -1.0
	await _at(game,Vector3(side*1.57,0,wheel.position.z),wheel.to_global(Vector3.RIGHT*(.14*side)))

func _wash(game, site: Site) -> bool:
	var car = game.car
	var trip = game.journey
	var bag = trip.inventory
	if not await _exit_driver(game): return false
	var source: Node3D
	for child in site.get_children():
		if child.get_meta("stop_id","")==site.site_id:
			source = child
			break
	if not await _expect(func(): return is_instance_valid(source),"Generated spring has a real water target",0): return false
	await _at(game,car.to_local(source.global_position-site.global_basis.x*1.76),source.global_position)
	_key(game,KEY_E)
	_check(game.page=="actions" and game.object_actions("encounter").has("road/info"),"E offers spring information")
	_check(not game.object_actions("encounter").has("road/wash") and not game.object_actions("board").has("kit/wash"),"No instant wash menu")
	game.dispatch_action("encounter","road/info")
	_check(game.page=="" and trip.water==0 and trip.dirt==40 and trip.mud==48,"Read the instructions without taking water or washing")
	var feet := Vector3(-1.85,0,1.10)
	var body: Vector3 = car.to_global(Vector3(0,1.1,1.05))
	await _at(game,feet,body)
	_use(game)
	_check(game.trail._pending.is_empty() and not bag.in_hand(),"No wash with empty hands")
	_key(game,KEY_1)
	var sponge = bag.in_hand()
	if not await _expect(func(): return sponge and sponge.id=="sponge","First belt slot equips the sponge",0): return false
	var durability: int = sponge.durability
	_aim(game,car.to_global(Vector3(-5,1.1,1.05)))
	_use(game)
	_check(game.trail._pending.is_empty() and sponge.durability==durability,"Must look at the body")
	_aim(game,body)
	# A layer-2 obstruction between the character and the body must block it.
	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(.10,1.2,.9)
	shape.shape = box
	wall.add_child(shape)
	car.add_child(wall)
	wall.position = Vector3(-1.40,1.25,1.10)
	await physics_frame
	await physics_frame
	_use(game)
	_check(game.trail._pending.is_empty(),"No washing through an obstruction")
	wall.free()
	await physics_frame
	await physics_frame
	_use(game)
	var task: Dictionary = game.trail._pending.get(1,{})
	if not await _expect(func(): return task.get("verb")=="wash" and task.site==site.site_id,"Start spring wash",0): return false
	await create_timer(.30).timeout
	_check(car.driver.active_action=="wash" and game.trail._using.get("verb")=="wash" and trip.dirt==40,"Gesture before cleaning")
	_key(game,KEY_TAB)
	var move := "kit/move/%d/belt"%sponge.uid
	_check(game.page=="field" and game.object_actions("backpack").has(move),"Put the sponge away through TAB")
	game.dispatch_action("backpack",move)
	_key(game,KEY_TAB)
	if not await _expect(func(): return game.trail._pending.is_empty(),"Interrupted after stowing the tool"): return false
	_check(sponge.place=="belt" and sponge.durability==durability and trip.dirt==40 and trip.mud==48,"Stowing cancels without cost")
	_key(game,KEY_1)
	_aim(game,body)
	_use(game)
	_check(game.trail._pending.has(1),"Restart wash when equipped")
	await create_timer(.35).timeout
	await _at(game,Vector3(-6,0,1.10),body)
	if not await _expect(func(): return game.trail._pending.is_empty(),"Outside washing range"): return false
	_check(sponge.durability==durability and trip.dirt==40 and not trip.events_done.has(site.site_id+"/wash"),"Walking away leaves dirt and durability intact")
	await _at(game,feet,body)
	_use(game)
	if not await _expect(func(): return trip.dirt==0 and trip.mud==0,"Wash with the held sponge at the spring"): return false
	_check(sponge.durability==durability-1 and trip.water==0 and not bag.first("wash_bucket"),"Spring replaces both stored water and bucket")
	_check(trip.events_done.has(site.site_id+"/wash") and not trip.events_done.has(site.site_id),"Bottling is still available")
	_use(game)
	_check(game.trail._pending.is_empty() and sponge.durability==durability-1,"A clean car does not spend the tool again")
	_key(game,KEY_1)
	print("Verified E, empty hands, obstructed ray, interruption and clean body at ",site.site_id)
	return true

func _patch(game) -> bool:
	var car = game.car
	var trip = game.journey
	var bag = trip.inventory
	var conditions := [86.0,87.0,45.0,34.0]
	trip.wheel_condition = conditions.duplicate()
	var pressure: Array = trip.wheel_pressure.duplicate()
	var patch = bag.find(bag.belt_slots()[1])
	var reserve = bag.first("tire_patch")
	_check(reserve!=patch and reserve.place=="pack","Separate spare patch in backpack")
	await _wheel(game,2)
	_check(_primary(game)=="inspect_wheel/2","Target the right front wheel")
	_key(game,KEY_E)
	_use(game)
	_check(not bag.in_hand() and game.trail._pending.is_empty() and trip.wheel_condition==conditions,"Inspection and empty click never consume a patch")
	_key(game,KEY_2)
	_key(game,KEY_E)
	_check(bag.in_hand()==patch and trip.wheel_condition==conditions,"E only inspects even with a patch in hand")
	_use(game)
	_check(car.driver.active_action=="wheel" and car.driver.service_wheel==2,"Animate repair at the selected wheel")
	await create_timer(.46).timeout
	_check(patch.count==1 and trip.wheel_condition==conditions,"Do not apply before animation finishes")
	await _wheel(game,3)
	if not await _expect(func(): return game.trail._pending.is_empty(),"No retargeting to a second wheel"): return false
	_check(trip.wheel_condition==conditions and bag.in_hand()==patch,"Moving to the rear cancels without consuming")
	await _wheel(game,2)
	_use(game)
	if not await _expect(func(): return trip.wheel_condition[2]==70,"Patch right front tyre"): return false
	conditions[2] = 70.0
	_check(trip.wheel_condition==conditions and trip.wheel_pressure==pressure,"No change to the other wheels or pressure")
	_check(not bag.find(patch.uid) and bag.find(reserve.uid)==reserve,"Consume the equipped exact UID once")
	await _at(game,car.seat_landing(0),car.to_global(Vector3(0,1.08,0)))
	_key(game,KEY_E)
	return await _expect(func(): return not car.on_foot,"Return to the driver's seat")

func _display(game) -> void:
	var profiles := {
		"Care":{"height":181.0,"body":3,"cap":1,"beard":1,"jacket":1},
		"Walker":{"height":164.0,"body":1,"face":7,"haircut":1,"hair":3,"cap":0,"beard":0,"jacket":3},
		"Witness":{"height":190.0,"body":4,"face":3,"hair":1,"skin":3,"beard":2,"jacket":4},
	}
	var look := Appearance.normalize(profiles[String(game.get_parent().name)])
	for field in look: game.settings.set_value("player",field,look[field])
	if DisplayServer.get_name()=="headless": return
	var viewport: SubViewport = game.get_parent()
	viewport.size = Vector2i(1280,720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	game.set_quality(1,false)

func _shot(guest, host, label: String, observer = null) -> void:
	if not _capture: return
	var directory := ProjectSettings.globalize_path("user://vehicle-care-07")
	DirAccess.make_dir_recursive_absolute(directory)
	# The driver stands beside the wheel using the normal game camera.
	for f in 3: await RenderingServer.frame_post_draw
	for game in [guest,host,observer]:
		if not game: continue
		var image: Image = game.get_parent().get_texture().get_image()
		var name := ("guest-" if game==guest else "host-" if game==host else "observer-")+label+".png"
		_check(image.save_png(directory.path_join(name))==OK,"Save "+name)

func _viewers_ready(players: Array, id: String) -> bool:
	for player in players:
		var actor = player.car.driver
		if actor.active_action!="wheel" or actor.wheel_tool.item!=id or not is_instance_valid(actor.wheel_tool.model): return false
		if not actor.wheel_tool.model.is_visible_in_tree() or actor.tools.wrench.is_visible_in_tree(): return false
		for model in player.car.passengers.hands:
			if model.is_visible_in_tree() and model.model_id==id: return false
	return true

func _released(players: Array) -> bool:
	for player in players:
		var actor = player.car.driver
		if is_instance_valid(actor.wheel_tool.model) or actor.active_action=="wheel": return false
	return true

func _reordered_motion(actor) -> void:
	# Reliable item changes and interpolated motion arrive independently.
	var state := {"gesture":"wheel","gesture_serial":8,"service_wheel":2}
	actor.remote_wheel_tool(8,"inflate")
	actor.sync_remote_action(state)
	_check(actor.wheel_tool.item=="air_pump","Notice before motion")
	actor.stop_wheel(8)
	state.gesture_serial = 9
	actor.sync_remote_action(state)
	actor.remote_wheel_tool(9,"patch")
	_check(actor.wheel_tool.item=="tire_patch","Notice after motion")
	actor.stop_wheel(9)
	actor.remote_wheel_tool(10,"spare")
	actor.stop_wheel(10)
	state.gesture_serial = 10
	actor.sync_remote_action(state,0,"spare")
	_check(not is_instance_valid(actor.wheel_tool.model) and actor.active_action.is_empty(),"Late motion cannot restart a cancelled repair")
	actor.reset_remote_gesture()

func _driver_tools(game, guest, observer) -> bool:
	# Change places so both passengers can see a driver's wheel gesture.
	var trip = game.journey
	var bag = trip.inventory
	var players := [game,guest,observer]
	_key(guest,KEY_1)
	await _at(guest,Vector3(2.33,0,-3.45),guest.car.to_global(Vector3(1.38,.95,-1.43)))
	await _wheel(game,2)
	trip.wheel_condition[2] = 45.0
	trip.wheel_pressure[2] = 1.25
	for id in ["tire_patch","air_pump","spare_wheel"]:
		var equipped: bool = bag.move(bag.first(id),"hand") if id=="tire_patch" else bag.add(id,1,"hand")
		if not await _expect(func(): return equipped and bag.in_hand().id==id,"Driver equips "+id,0): return false
		game.publish_state()
		var item = bag.in_hand()
		var uses: int = item.durability
		if not await _expect(func(): return guest.car.passengers.hands.size()==1 and guest.car.passengers.hands[0].model_id==id,"Reliable held item "+id): return false
		_use(game)
		if not await _expect(func(): return _viewers_ready(players,id),"All three see exactly one "+id): return false
		if id=="spare_wheel":
			await create_timer(.30).timeout
			await _wheel(game,3)
			if not await _expect(func(): return not game.trail._pending.has(1) and _released(players),"Walking away puts down the spare on every peer",1200): return false
			_check(bag.in_hand()==item and trip.wheel_condition[2]==70,"Interrupted spare remains available")
			await _wheel(game,2)
			_use(game)
			if not await _expect(func(): return _viewers_ready(players,id),"Restart the spare replacement"): return false
		await create_timer(.78).timeout
		_check(_viewers_ready(players,id),"Only the chosen mesh follows the hands")
		_check(not game.car._cargo._models[item].is_visible_in_tree(),"No second "+id+" in front of camera")
		for player in players:
			var actor = player.car.driver
			var right: Vector3 = actor.hand_centers[1]
			var model: Node3D = actor.wheel_tool.model
			if not is_instance_valid(model):
				_check(false,"Missing tool "+id)
				continue
			match id:
				"tire_patch":
					_check(model.global_position.distance_to(right)<.085,"Patch against the right palm")
				"air_pump":
					_check(model.get_child(2).global_position.distance_to(right)<.016,"Hand follows the moving pump handle")
				"spare_wheel":
					var midpoint: Vector3 = actor.hand_centers[0].lerp(right,.5)
					_check(model.global_position.distance_to(midpoint)<.015 and absf(model.global_basis.y.y)<.22,"Upright spare held at both sides")
		await _shot(guest,game,"driver-"+id,observer)
		if not await _expect(func(): return not game.trail._pending.has(1) and _released(players),"Put away "+id): return false
		match id:
			"tire_patch":
				_check(trip.wheel_condition[2]==70 and not bag.in_hand(),"The driver's patch was applied")
			"air_pump":
				_check(item.durability==uses-1 and trip.wheel_pressure[2]==trip.vehicle_config.tire_pressure_bar,"Inflated tyre")
				_check(bag.move(item,"pack"),"Stow the pump")
			"spare_wheel":
				_check(trip.wheel_condition[2]==100 and not bag.in_hand(),"New wheel installed")
	print("Verified patch, animated pump, two-handed spare and cancellation on three peers")
	return true

func _guest(game, port: int) -> bool:
	var guest := _game("Walker")
	_display(guest)
	var client := ENetMultiplayerPeer.new()
	if client.create_client("127.0.0.1",port)!=OK:
		_check(false,"Create local passenger")
		return false
	guest.multiplayer.multiplayer_peer = client
	if not await _expect(func(): return guest.car.local_seat==1 and not guest.awaiting_snapshot,"Join at the spring",12000): return false
	var observer := _game("Witness")
	_display(observer)
	var witness := ENetMultiplayerPeer.new()
	var result := witness.create_client("127.0.0.1",port)
	observer.multiplayer.multiplayer_peer = witness
	if not await _expect(func(): return result==OK and observer.car.local_seat==2 and not observer.awaiting_snapshot,"Third player joins",12000): return false
	observer.cabin_command("exit")
	if not await _expect(func(): return observer.car.on_foot and observer.car.doorway_elapsed>=observer.car.DOORWAY_SECONDS,"Third player outside"): return false
	await _at(observer,Vector3(2.26,0,.24),observer.car.to_global(Vector3(1.38,.95,-1.43)))
	var peer: int = guest.multiplayer.get_unique_id()
	var key: String = game.peer_keys[peer]
	var trip = game.journey
	var bag = trip.inventory
	var driver_sponge = bag.first("sponge")
	var kept: int = driver_sponge.durability
	bag.with_passenger(key,func():
		bag.add("sponge",1,"belt")
		bag.add("tire_patch",1,"belt")
	)
	trip.dirt = 36.0
	trip.mud = 47.0
	trip.wheel_condition[2] = 45.0
	game.publish_state()
	if not await _expect(func(): return guest.journey.dirt==36 and guest.journey.inventory.first("tire_patch"),"Passenger inventory"): return false
	var uses: int = guest.journey.inventory.first("sponge").durability
	guest.cabin_command("exit")
	if not await _expect(func(): return guest.car.on_foot and game.peer_walking(peer) and guest.car.doorway_elapsed>=guest.car.DOORWAY_SECONDS,"Passenger exit"): return false
	# The driver now observes the passenger from the other end of the fender.
	if not await _exit_driver(game): return false
	await _at(game,Vector3(2.33,0,-3.45),game.car.to_global(Vector3(1.38,.95,-1.43)))
	await _wheel(guest,2)
	# The fixture moved the guest in one tick. The reliable tool request
	# can otherwise overtake the next 20 Hz walking update on channel 2.
	if not await _expect(func(): return game.peer_position(peer).distance_to(guest.peer_position(peer))<.05,"Host sees passenger at the wheel"): return false
	_key(guest,KEY_2)
	if not await _expect(func(): return game.trail.held(peer)=="tire_patch" and guest.trail._prompt.contains("заплатку"),"Passenger aims a patch"): return false
	_check(_primary(guest)=="inspect_wheel/2","E takes priority over boarding next to passenger door")
	_key(guest,KEY_E)
	if not await _expect(func(): return guest.feedback.contains("Переднее правое") and guest.car.on_foot and game.peer_walking(peer),"Passenger reads right tyre condition"): return false
	var actor = game.car.passengers.riders[0]
	var local = guest.car.local_actor()
	var before: Vector3 = actor.hand_centers[1]
	_use(guest)
	if not await _expect(func(): return game.trail._pending.has(peer) and guest.trail._using.get("verb")=="patch","Passenger starts patch"): return false
	await create_timer(.76).timeout
	_check(actor.active_action=="wheel" and actor.service_wheel==2 and local.active_action=="wheel","Both views show a wheel repair")
	_check(actor.hand_centers[1].distance_to(before)>.1 and trip.wheel_condition[2]==45,"Host sees moving hand before the repair applies")
	_check(is_instance_valid(guest.trail._model) and not guest.trail._model.is_visible_in_tree(),"No floating local patch")
	for person in [actor,local,observer.car.passengers.riders[0]]:
		_check(person.wheel_tool.item=="tire_patch" and person.wheel_tool.model.is_visible_in_tree(),"All players see the patch")
		_check(not person.tools.wrench.is_visible_in_tree(),"No duplicate tool with the patch")
	await _shot(guest,game,"wheel",observer)
	if not await _expect(func(): return trip.wheel_condition[2]==70 and guest.journey.wheel_condition[2]==70 and observer.journey.wheel_condition[2]==70 and not guest.journey.inventory.first("tire_patch"),"Passenger repair reaches both peers"): return false
	_check(not is_instance_valid(actor.wheel_tool.model) and not is_instance_valid(local.wheel_tool.model) and not is_instance_valid(observer.car.passengers.riders[0].wheel_tool.model),"Patch removed in all views")
	_check(bag.amount("tire_patch")==1 and not bag.in_hand(),"The driver's spare patch stays in place")
	_aim(guest,guest.car.to_global(Vector3(0,1.14,-.96)))
	_key(guest,KEY_1)
	if not await _expect(func(): return game.trail.held(peer)=="sponge" and guest.trail._prompt.contains("родника"),"Passenger spring wash available"): return false
	before = actor.hand_centers[1]
	_use(guest)
	if not await _expect(func(): return game.trail._pending.has(peer) and guest.trail._using.get("verb")=="wash","Passenger starts wash"): return false
	await create_timer(.70).timeout
	_check(actor.active_action=="wash" and local.active_action=="wash" and trip.dirt==36,"Both views show washing during the stroke")
	_check(actor.hand_centers[1].distance_to(before)>.10 and actor.tools.sponge.is_visible_in_tree(),"Moving sponge in remote hand")
	_check(guest.trail._grip==local.tools.sponge and is_instance_valid(guest.trail._model),"Local inventory sponge follows the hand")
	for prop in local.tools.sponge.get_children(): _check(not prop.is_visible_in_tree(),"No duplicate sponge in local hand")
	await _shot(guest,game,"wash",observer)
	if not await _expect(func(): return trip.dirt==0 and guest.journey.dirt==0 and guest.journey.inventory.first("sponge").durability==uses-1,"Passenger wash reaches both peers"): return false
	_check(driver_sponge.durability==kept and trip.water==0 and trip.mud==0,"Only the passenger's sponge pays the cost")
	if not await _driver_tools(game,guest,observer): return false
	observer.disconnect_game("")
	if not await _expect(func(): return game.crew.size()==2 and guest.crew.size()==2,"Witness left"): return false
	guest.disconnect_game("")
	await _at(game,game.car.seat_landing(0),game.car.to_global(Vector3(0,1.08,0)))
	_key(game,KEY_E)
	if not await _expect(func(): return not game.car.on_foot and game.car.vehicle_state.doors[0].state=="closed","Driver boards after watching the passenger"): return false
	print("Verified ENet inspection, motion in both views and separate inventories")
	return await _expect(func(): return game.crew.size()==1,"Passenger left")

func _tree(game, id: String) -> bool:
	var site := await _park(game,id)
	if not await _expect(func(): return site and is_instance_valid(site._prop_body),"Generated log is present"): return false
	if not await _exit_driver(game): return false
	var trip = game.journey
	var bag = trip.inventory
	var target: Vector3 = site._prop_body.global_position
	await _at(game,game.car.to_local(target+site.global_basis.x*1.6),target)
	_key(game,KEY_E)
	_check(game.page=="actions" and game.object_actions("encounter").has("road/info"),"E only offers information at a fallen tree")
	game.dispatch_action("encounter","road/info")
	_use(game)
	_check(not bag.in_hand() and game.trail._pending.is_empty() and not trip.events_done.has(id),"No clearing an obstacle empty-handed")
	_key(game,KEY_3)
	var wrench = bag.in_hand()
	if not await _expect(func(): return wrench and wrench.id=="wrench","Third belt slot holds a wrench",0): return false
	var uses: int = wrench.durability
	var chains: int = bag.amount("chain")
	_use(game)
	_check(game.trail._pending.get(1,{}).get("verb")=="clear_tree" and game.car.driver.active_action=="repair","Tool starts a real tree-clearing gesture")
	_check(site._prop.visible and site._prop_body.collision_layer!=0,"Log initially blocks passage")
	if not await _expect(func(): return trip.events_done.get(id)=="clear" and not site._prop.visible and site._prop_body.collision_layer==0,"Remove visible log and collision after the gesture",5000): return false
	_use(game)
	_check(game.trail._pending.is_empty() and wrench.durability==uses-1 and bag.amount("chain")==chains+1,"One tool use and one reward per obstruction")
	print("Verified E, tool gesture, collision removal and one reward at ",id)
	return true

func _test() -> void:
	var game := _game("Care")
	_display(game)
	_reordered_motion(game.car.driver)
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var started := server.create_server(0,2)
	if not await _expect(func(): return started==OK,"Create loopback host",0): return
	game.multiplayer.multiplayer_peer = server
	game._begin_host()
	var trip = game.journey
	trip.route_seed = SEED
	trip.hour = 13
	trip.endless = true
	trip.vehicle_id = "van"
	trip.dirt = 40.0
	trip.mud = 48.0
	trip.water = 0
	trip.inventory.add("tire_patch")
	trip.inventory.add("sponge",1,"belt")
	trip.inventory.add("tire_patch",1,"belt")
	trip.inventory.add("wrench",1,"belt")
	game.begin()
	var chosen := _nearby(game.world.graph)
	if not await _expect(func(): return chosen.has("spring") and chosen.has("tree"),"Generated spring and tree",0): return
	var spring := await _park(game,chosen.spring)
	if not await _expect(func(): return spring and trip.current_stop_id==spring.site_id,"Parked inside the generated spring turn-out"): return
	if not await _wash(game,spring): return
	if not await _patch(game): return
	if not await _expect(func(): return game.car.doorway_elapsed>=game.car.DOORWAY_SECONDS,"Driver seated again"): return
	if not await _guest(game,server.host.get_local_port()): return
	if not await _tree(game,chosen.tree): return
	var playback := preload("res://tests/audio_release.gd").new(root)
	game.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	_check(await playback.released(self),"Mixer released all three sessions")
	print("Vehicle care 0.7 ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
