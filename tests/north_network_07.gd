extends "res://tests/network.gd"
## ENet over loopback. Guest actions go through the public controller, a
## signed-in seat, the server walk/visibility checks and the personal bag.
const North := preload("res://scripts/story/northern_route.gd")
const Paths := preload("res://tests/prival_paths.gd")
var host
var guest
var peer := 0
var network := ENetMultiplayerPeer.new()
var machine_paths: Array[String] = []
var held_ticks := 0

class PrivateSlot extends "res://scripts/journey/journey.gd":
	var slot := "user://north-net-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	func save_game(_path: String = PERSIST_PATH, background := false) -> bool:
		return super.save_game(slot,background)
	func load_game(_path: String = PERSIST_PATH) -> bool:
		return super.load_game(slot)

func _machine(label: String):
	var screen := SubViewport.new()
	screen.name = label
	screen.size = Vector2i(1280,720)
	screen.own_world_3d = true
	root.add_child(screen)
	branches.append(screen.get_path())
	set_multiplayer(SceneMultiplayer.new(),screen.get_path())
	var g := Game.instantiate()
	g.name = "Game"
	g.journey = PrivateSlot.new()
	g.settings_path = g.journey.slot+".cfg"
	g.seat_keys.path = g.journey.slot+".seat"
	for suffix in ["",".cfg",".seat",".bak",".tmp"]: machine_paths.append(g.journey.slot+suffix)
	screen.add_child(g)
	return g

func _finalize() -> void:
	for path in machine_paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _park(n: int) -> void:
	var j = host.journey
	var id := "trunk/%d"%(n*2-1)
	host.world.graph.ensure_edge(id)
	var curve: Curve3D = host.world.graph.curves[id]
	var arc := curve.get_baked_length()-6
	var point := curve.sample_baked(arc)
	var dir := point.direction_to(curve.sample_baked(arc+1.))
	j.distance = -point.z
	j.car_x = point.x
	j.car_heading = atan2(-dir.x,-dir.z)
	j.route_pose = {"edge_id":id,"arc_m":arc,"heading":j.car_heading,"direction":1,"lateral_m":0.}
	j.segment_id = id
	host.begin()
	host.set_physics_process(false)
	await physics_frame
	await physics_frame

func _join(label: String) -> bool:
	guest = _machine(label)
	var channel := ENetMultiplayerPeer.new()
	var result := channel.create_client("127.0.0.1",network.host.get_local_port())
	if not await _expect(func(): return result==OK,"Start local test passenger",0): return false
	guest.multiplayer.multiplayer_peer = channel
	if not await _expect(func(): return guest.passenger and not guest.awaiting_snapshot and guest.journey.north==host.journey.north and guest.car.local_seat>0,"Initial shared northbound trip",10000): return false
	peer = guest.multiplayer.get_unique_id()
	guest.cabin_command("exit")
	if not await _expect(func(): return guest.car.on_foot and host.peer_walking(peer),"Passenger exits at post"): return false
	guest.set_process(false)
	guest.set_physics_process(false)
	held_ticks = 6
	await physics_frame
	return true

func _leave() -> bool:
	guest.disconnect_game("")
	return await _expect(func(): return not host.peer_keys.has(peer) and not host.riders.walkers.has(peer),"No orphan passenger")

func _walk_leg(to: Vector3, kind: String) -> bool:
	# Use the passenger controller, its collision checks and the game's own
	# 20 Hz unreliable channel. Keep reporting the actual stance while idle,
	# including when ENet throttles after synchronously building the world.
	var car = guest.car
	var from: Vector3 = car.to_global(car._walk_pos)
	var deadline := Time.get_ticks_msec()+11000+ceili(from.distance_to(to)*350.)
	var next := Time.get_ticks_msec()
	while Time.get_ticks_msec()<deadline:
		if Time.get_ticks_msec()<next:
			await process_frame
			continue
		next = Time.get_ticks_msec()+50
		var offset: Vector3 = car.to_local(to)-car._walk_pos
		offset.y = 0.
		var local := offset.rotated(Vector3.UP,-car._look.x)
		car._walk(.05,(Vector2(local.x,local.z)/.265).limit_length(),true,false,false)
		# Deliberately lose the first 300 ms of footsteps after each exit.
		if held_ticks>0: held_ticks-=1
		else: guest.riders.local_tick(.05)
		await process_frame
		var position: Vector3 = car.to_global(car._walk_pos)
		if position.distance_to(to)<.036 and host.peer_position(peer).distance_to(position)<.04: return true
	var packet: ENetPacketPeer = guest.multiplayer.multiplayer_peer.get_peer(1)
	print("Unconfirmed walk ",kind," from ",from," to ",to," client ",car.to_global(car._walk_pos)," host ",host.peer_position(peer)," throttle ",packet.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE), " rtt ",packet.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	return await _expect(func(): return false,"Authoritative walking near "+kind,0)

func _walk(target: Node3D) -> bool:
	var start: Vector3 = host.peer_position(peer)
	var path = Paths.new(guest.world,guest.car)
	path.bounds = Rect2(start.x-85,start.z-85,170,170)
	var way: PackedVector3Array = path.path_to(start,target)
	if not await _expect(func(): return not way.is_empty(),"Walkable approach to "+target.kind,0): return false
	for turn in way:
		if not await _walk_leg(turn,target.kind): return false
	start = guest.car.to_global(guest.car._walk_pos)
	guest.car._camera.global_position = start+Vector3.UP*1.55
	guest.car._camera.look_at(target.global_position)
	var aimed: Dictionary = guest.resolve_interaction()
	if not await _expect(func(): return aimed.get("target")==target,"Aim at "+target.kind,0): return false
	guest.execute_interaction(aimed,aimed.actions[0].id)
	return true

func _guest_action(n: int, role: String, key: String, phase: String) -> bool:
	var local = guest.world.chunks[n*20].get_node("SignalSite")
	var target = local._objects[role]
	if not await _walk(target): return false
	var button: Button = guest.body.get_node_or_null("North_"+key)
	if not await _expect(func(): return guest.page=="north" and is_instance_valid(button),"Available passenger reply "+key,0): return false
	if key=="listen":
		# A stale player cannot advance the story, and can retry from the
		# same conversation once their view of the inventory is current.
		guest.journey.inventory.revision+=1
		button.pressed.emit()
		guest.journey.inventory.revision-=1
		if not await _expect(func(): return guest.place_reply==guest.Journey.NorthPanel.RETRY and host.journey.north.phase=="meet","Timeout without unauthorized story advance",6500): return false
		button = guest.body.get_node_or_null("North_"+key)
		if not await _expect(func(): return is_instance_valid(button),"Retry option restored",0): return false
	button.pressed.emit()
	if key=="relay":
		var confirm: Button = guest.body.get_node_or_null("Confirm_relay")
		if not await _expect(func(): return is_instance_valid(confirm) and not host.journey.arrived,"Final choice not committed on preview",0): return false
		confirm.pressed.emit()
	if not await _expect(func(): return host.journey.north.phase==phase and guest.journey.north==host.journey.north,"Shared phase "+phase+" after "+key): return false
	if not await _expect(func(): return guest.page=="north" and guest.place_reply!=guest.Journey.NorthPanel.WAITING and not guest.place_reply.is_empty(),"Full reply stays in the passenger dialogue"): return false
	guest.show_page("")
	return true

func _test() -> void:
	network.set_bind_ip("127.0.0.1")
	var started := network.create_server(0,3)
	if not await _expect(func(): return started==OK,"Start loopback",0): return
	host = _machine("NorthDriver")
	host.multiplayer.multiplayer_peer = network
	host._begin_host()
	host.journey.route_seed = 107
	# _begin_host chose a random map. Park on the fixture's actual first
	# edge, not its randomly mirrored counterpart.
	host.world.configure(host.journey.route_seed,false)
	await _park(1)
	if not await _join("PostalPassenger"): return
	if not await _expect(func(): return guest.Act.waybill_pending(guest.journey) and guest.journey.paper_map,"Manifest replicated before first stop"): return
	var clerk
	for target in get_nodes_in_group("roadward_interactable"):
		if target.kind=="traveler" and guest.is_ancestor_of(target) and target.global_position.distance_to(guest.car.global_position)<55:
			clerk = target
			break
	if not await _expect(func(): return is_instance_valid(clerk),"Physical clerk",0): return
	if not await _walk(clerk): return
	if not await _expect(func(): return guest.page=="dialogue" and guest.dialogue_choices().has("deliver"),"Postal reply over ENet"): return
	guest.choose_reply("deliver")
	if not await _expect(func(): return host.journey.north.phase=="meet" and guest.journey.north==host.journey.north,"Clerk accepted passenger's waybill"): return
	if not await _leave(): return
	await _park(2)
	if not await _join("LampPassenger"): return
	var local = guest.world.chunks[40].get_node("SignalSite")
	guest.riders.send("north/listen","north",local._objects.person.global_position)
	await create_timer(.2).timeout
	if not await _expect(func(): return host.journey.north.phase=="meet","Cannot speak from a distance",0): return
	if not await _guest_action(2,"person","listen","repair"): return
	var bag = host.journey.inventory
	bag.with_passenger(host.peer_keys[peer],func(): return bag.add("wire",1,"hand"))
	host.publish_state()
	if not await _expect(func(): return guest.journey.inventory.amount("wire")==1,"Passenger sees own part"): return
	if not await _guest_action(2,"lamp","light","answer"): return
	if not await _expect(func(): return guest.journey.inventory.amount("wire")==0 and guest.journey.explored_edges.has("trunk/5") and local.lit.visible,"Part spent and map disclosed on same client"): return
	guest.riders.send("north/relay","north",local._objects.lamp.global_position)
	await create_timer(.2).timeout
	if not await _expect(func(): return not host.journey.arrived and host.journey.north.phase=="answer","Wrong physical target cannot commit ending",0): return
	if not await _guest_action(2,"person","help","work"): return
	if not await _guest_action(2,"work","work","thanks"): return
	if not await _guest_action(2,"person","thank","book"): return
	if not await _guest_action(2,"book","sign","meet"): return
	if not await _expect(func(): return guest.remote_journal.contains("Пять минут") and guest.journey.tokens==host.journey.tokens and guest.journey.reputation==host.journey.reputation,"Signed journal and reward shared"): return
	if not await _leave(): return
	# Intervening offline posts have full input coverage in north_trip_07.
	# Here test a new peer joining at the lighthouse from the host's save.
	for i in range(1,6):
		var n := North.station(i)
		var center: Vector3 = host.world.graph.highway_node(n*2)
		for a in [["person","listen"],["supply","prepare"],["lamp","light"],["person","pass"],["book","sign"]]:
			var note := North.perform(host.journey,n,a[0],a[1],center)
			if not await _expect(func(): return not note.is_empty(),"Set up intervening post",0): return
	await _park(28)
	if not await _join("Lightkeeper"): return
	if not await _expect(func(): return guest.journey.north.pages.size()==6 and guest.journey.explored_edges.has("trunk/55"),"Late join restores all six letters"): return
	if not await _guest_action(28,"person","deliver","sealed"): return
	if not await _guest_action(28,"case","open","beacon"): return
	if not await _guest_action(28,"wheel","relay","after"): return
	if not await _expect(func(): return guest.journey.arrived and guest.journey.endless and guest.remote_journal.contains("Зоя"),"Passenger saw the friend's epilogue"): return
	var saved := PrivateSlot.new()
	saved.slot = host.journey.slot
	if not await _expect(func(): return saved.load_game() and saved.north==host.journey.north and saved.endless and saved.arrived,"Host autosaved passenger ending",0): return
	for participant in [host,guest]:
		var settings := ConfigFile.new()
		if not await _expect(func(): return settings.load(participant.settings_path)==OK and settings.get_value("story","relay_key",false),"Persistent key at both seats",0): return
	if not await _leave(): return
	guest.start_trip(false)
	if not await _expect(func(): return guest.journey.prival_act.get("key",false) and guest.journey.north.is_empty(),"Passenger takes their own key into Prival",0): return
	guest.disconnect_game("")
	host.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	await process_frame
	print("NORTH NETWORK 07 PASS passenger stamp, repair, six-page snapshot, chosen keeper and persistent keys")
	quit()
