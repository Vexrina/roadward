extends "res://tests/network.gd"

const Station := preload("res://scripts/station/interaction.gd")
const TEST_PORT := 27848

func _person(game, point: Vector3):
	var body := StaticBody3D.new()
	body.collision_layer = 2
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(.35,.8,.35)
	shape.shape = box
	body.add_child(shape)
	game.add_child(body)
	body.global_position = point
	return Station.Target.attach(body,"traveler")

func _test() -> void:
	var host := _game("Driver")
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var listening := server.create_server(TEST_PORT,1)
	if not await _expect(func(): return listening==OK,"Start local test",0): return
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	host.journey.route_seed = 107
	host.begin()
	var guest := _game("Passenger")
	var client := ENetMultiplayerPeer.new()
	var connected := client.create_client("127.0.0.1",TEST_PORT)
	if not await _expect(func(): return connected == OK,"Attach local client",0): return
	guest.multiplayer.multiplayer_peer = client
	if not await _expect(func(): return guest.car.local_seat==1 and not guest.awaiting_snapshot,"Initial rider state",12000): return
	var peer: int = guest.multiplayer.get_unique_id()
	guest.cabin_command("exit")
	if not await _expect(func(): return guest.car.on_foot and host.peer_walking(peer),"Passenger exits independently"): return
	await create_timer(1.05).timeout
	var baggage = host.journey.inventory.first("water")
	var revision: int = host.journey.inventory.revision
	guest.request_action.rpc_id(1,"backpack","kit/move/%d/hand"%baggage.uid,revision)
	await create_timer(.14).timeout
	if not await _expect(func(): return host.journey.inventory.revision==revision and baggage.place=="trunk","No remote trunk access while on foot",0): return
	var start: Vector3 = host.peer_position(peer)
	var local: Vector3 = guest.car._walk_pos
	for step in 12:
		guest.car._walk_pos.x += signf(local.x)*.06
		await create_timer(.025).timeout
	if not await _expect(func(): return host.peer_position(peer).distance_to(start)>.52 and not host.car.on_foot,"Walk independently"): return
	var correct: Vector3 = host.peer_position(peer)
	guest.riders.walk.rpc_id(1,guest.crew[peer].transition,correct+Vector3.RIGHT*100,0.0,false)
	await create_timer(.12).timeout
	if not await _expect(func(): return host.peer_position(peer).distance_to(correct)<.4,"Reject invalid displacement",0): return
	var point := correct + Vector3(signf(local.x)*1.25,1.4,0)
	_person(host,point)
	var speaker = _person(guest,point)
	await physics_frame
	await physics_frame
	guest.car._camera.look_at(point)
	var context: Dictionary = guest.resolve_interaction()
	if not await _expect(func(): return context.get("target")==speaker,"Passenger selects nearby traveler",0): return
	guest.execute_interaction(context,"traveler")
	if not await _expect(func(): return guest.page=="dialogue" and guest.dialogue_choices().has("road_story") and host.page=="","Host authorizes local conversation"): return
	guest.choose_reply("road_story")
	if not await _expect(func(): return not guest.dialogue_answer.is_empty(),"Local dialogue answer",0): return
	guest.choose_reply("leave")
	guest.riders.send("open","open",host.car.hatch.global_position)
	await create_timer(.2).timeout
	if not await _expect(func(): return not host.car.trunk_open,"Cannot open hatch from side",0): return
	# Walk around the back. The driver has never aimed there or created the hatch marker.
	var end := Vector3(0,local.y,3.0)
	for goal in [Vector3(guest.car._walk_pos.x,local.y,3.0),end]:
		for i in 45:
			guest.car._walk_pos = guest.car._walk_pos.move_toward(goal,.09)
			await create_timer(.018).timeout
			if guest.car._walk_pos.distance_to(goal) < .15: break
	await create_timer(.2).timeout
	guest.riders.send("open","open",guest.car.hatch.global_position)
	if not await _expect(func(): return host.car.trunk_open and guest.car.trunk_open,"Passenger opens hatch while driver remains seated"): return
	if not await _expect(func(): return not host.car.on_foot and not host.journey.current_stop_id.begins_with("rest:"),"No driver movement",0): return
	guest.disconnect_game("")
	host.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	print("PASS independent passenger movement, host validation, conversation and hatch")
	quit()
