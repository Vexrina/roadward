extends "res://tests/network.gd"

func _use(guest, id: String) -> bool:
	var ctx: Dictionary = guest.resolve_interaction()
	if ctx.is_empty() or not ctx.actions.any(func(a): return a.id == id):
		print("Context ",guest.playing," passenger=",guest.passenger," pending=",guest.car.exit_pending," page=",guest.page," seat=",guest.car.seat_landing(guest.car.local_seat)," car=",guest.car.global_position," walk=",guest.car._walk_pos," speed=",guest.car.speed," sequence=",guest.last_snapshot," cursor=",guest.timeline.cursor," notice=",guest.feedback)
		push_error("Missing %s for seat %d at %s: %s"%[id,guest.car.local_seat,guest.car._walk_pos,ctx])
		quit(1)
		return false
	guest.execute_interaction(ctx,id)
	return true

func _test() -> void:
	var host := _game("Driver")
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var started := server.create_server(0,3)
	if not await _expect(func(): return started==OK,"Start loopback server",0): return
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	host.journey.route_seed = 107
	host.begin()
	# Exercise the exact live field names, including all optional transforms and three walkers.
	var state: Dictionary = host.route_snapshot()
	state.driver.pet_pose = Transform3D.IDENTITY
	state.driver.service_wheel = 1
	state.driver.sleep_surface = Transform3D.IDENTITY
	for id in [335521,335522,335523]:
		state.riders[id] = {"position":Vector3(2,.5,1),"yaw":1.5,"crouch":false,"transition":3}
	var rows: Array = host.Motion.encode(state)
	var bytes := var_to_bytes(rows).size()
	print("Full motion payload ",bytes," bytes, named payload ",var_to_bytes(state).size())
	if not await _expect(func(): return host.Motion.decode(rows)==state and bytes<1200,"Complete single datagram",0): return
	if not await _expect(func(): return host.Motion.decode(rows.slice(1)).is_empty(),"Reject short motion data",0): return
	var clients := []
	for i in 3:
		var guest := _game("Guest%d"%i)
		var peer_link := ENetMultiplayerPeer.new()
		var result := peer_link.create_client("127.0.0.1",server.host.get_local_port())
		if not await _expect(func(): return result==OK,"Start guest",0): return
		guest.multiplayer.multiplayer_peer = peer_link
		clients.append(guest)
	if not await _expect(func(): return clients.all(func(c): return c.passenger and c.crew.size()==4 and c.car.local_seat>0),"All riders have a seat",15000): return
	var stress := "--stress" in OS.get_cmdline_user_args()
	if not stress:
		for machine in [host]+clients:
			if not machine.car._music: machine.car._setup_audio()
	var first = clients[0]
	var seat: int = first.car.local_seat
	var peer: int = first.multiplayer.get_unique_id()
	if not _use(first,"stereo"): return
	first.stereo.selector.item_selected.emit(1)
	first.stereo._play(2)
	if not await _expect(func(): return host.journey.music=="The Hour of the Wolf" and clients.all(func(c): return c.car.playback_state().index==2 and c.car.playback_state().playing),"Passenger plays a cassette for the car"): return
	first.stereo._skip(1)
	if not await _expect(func(): return clients.all(func(c): return c.car.playback_state().index==3),"Passenger skips a track"): return
	first.stereo._toggle()
	if not await _expect(func(): return clients.all(func(c): return not c.car.playback_state().playing),"Passenger pauses the player"): return
	if not stress:
		first.stereo.refresh()
		first.stereo.progress_bar.value = 37
		first.stereo._seek()
		if not await _expect(func(): return ([host]+clients).all(func(c): return not c.car.playback_state().playing and absf(c.car.playback_state().seconds-37)<.15),"Seek together while paused"): return
	first.stereo._radio()
	if not await _expect(func(): return host.journey.music.is_empty() and clients.all(func(c): return c.car.playback_state().title.is_empty() and c.car.playback_state().playing),"Return all listeners to radio"): return
	first.show_page("")
	var window := "vehicle/window/%d"%seat
	if not _use(first,window): return
	if not await _expect(func(): return host.car.vehicle_state.window_targets[seat] and clients.all(func(c): return c.car.vehicle_state.window_targets[seat]),"Only own window"): return
	var revision: int = first.riders.command_id
	for old in [-1,0,revision-1,revision]:
		first.riders.request.rpc_id(1,"car",window,old,first.journey.inventory.revision,Vector3.ZERO)
	first.cabin_command("vehicle/handbrake")
	first.cabin_command("vehicle/window/0")
	await create_timer(.2).timeout
	if not await _expect(func(): return host.car.vehicle_state.window_targets[seat] and not host.car.vehicle_state.window_targets[0] and not host.car.vehicle_state.handbrake,"Reject replay, forged driver and invalid revision",0): return
	# Movement must brake the shared car before the passenger leaves.
	host.car.speed = 7.0
	if not _use(first,"exit"): return
	if not await _expect(func(): return host.car.passenger_brake and not host.peer_walking(peer),"Wait for secured stop"): return
	if not await _expect(func(): return first.car.on_foot and absf(host.car.speed)<.1,"Exit after braking"): return
	await create_timer(1.05).timeout
	if not await _expect(func(): return first.car.to_global(first.car._walk_pos).distance_to(host.car.to_global(host.car.seat_landing(seat)))<.15,"Passenger steps down at the stopped door",0): return
	if not _use(first,"board"): return
	if not await _expect(func(): return not first.car.on_foot,"Re-entry after rolling stop"): return
	if not await _expect(func(): return first.resolve_interaction().actions.front().id=="vehicle/keep_open","Second E offers to leave the door open"): return
	clients[1].cabin_command("vehicle/keep_open")
	await create_timer(.11).timeout
	if not await _expect(func(): return host.car.vehicle_state.doors[seat].auto_close,"Other riders cannot override this door",0): return
	if not _use(first,"vehicle/keep_open"): return
	if not await _expect(func(): return not host.car.vehicle_state.doors[seat].auto_close and clients.all(func(c): return not c.car.vehicle_state.doors[seat].auto_close),"Opening intent reaches every peer"): return
	await create_timer(1.1).timeout
	if not await _expect(func(): return host.car.vehicle_state.doors[seat].state=="open" and clients.all(func(c): return c.car.vehicle_state.doors[seat].state=="open"),"After boarding the chosen door stays open",0): return
	if not _use(first,"vehicle/door/%d"%seat): return
	if not await _expect(func(): return host.car.vehicle_state.doors[seat].state=="closed","Passenger closes the door again"): return
	var laps := 100 if stress else 2
	var complete := 0
	for lap in laps:
		for guest in clients:
			var id: int = guest.multiplayer.get_unique_id()
			var own: int = guest.car.local_seat
			if not _use(guest,"exit"): return
			if not await _expect(func(): return guest.car.on_foot and host.peer_walking(id) and clients.all(func(c): return c.peer_walking(id)),"All peers observe exit"): return
			if not await _expect(func(): return host.car.vehicle_state.doors[own].open and not host.car.on_foot,"Passenger opens their own door"): return
			if stress or lap == 0: await create_timer(1.05).timeout
			if not _use(guest,"board"): return
			if not await _expect(func(): return not host.peer_walking(id) and clients.all(func(c): return not c.peer_walking(id)),"All peers observe boarding"): return
			if not await _expect(func(): return host.car.vehicle_state.seat_occupants[own]==id and guest.car.local_seat==own,"Original seat preserved"): return
			complete += 1
			if stress: await create_timer(1.05).timeout
		if lap%10==9: print("Passed ",complete," passenger cycles")
	var stale: int = first.riders.command_id
	first.riders.request.rpc_id(1,"car","exit",stale,first.journey.inventory.revision,Vector3.ZERO)
	await create_timer(.3).timeout
	if not await _expect(func(): return not host.peer_walking(peer) and not first.car.on_foot,"Stale exit ignored",0): return
	# All game RPCs go through the driver. Close the three connections
	# before the next host poll to catch sends to a dead ENet control channel.
	for guest in clients:
		if not await _expect(func(): return guest.multiplayer.get_peers() == PackedInt32Array([1]) and guest.crew.size()==4, "Only the driver is a transport peer",0): return
	for guest in clients: guest.disconnect_game("")
	if not await _expect(func(): return host.crew.size()==1 and host.last_payload.is_empty() and host.peer_keys.is_empty() and host.multiplayer.get_peers().is_empty(),"Release all riders in one poll"): return
	host.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	if not stress: await create_timer(.25).timeout
	print("Passengers PASS · ",complete," full round trips + moving exit, media and stale request checks")
	quit()
