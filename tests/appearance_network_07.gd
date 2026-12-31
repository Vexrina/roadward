extends "res://tests/network.gd"
## Four separate SceneMultiplayer branches use loopback and an OS-selected
## port. No discovery, saved trip or shared test port is required.
const Appearance := preload("res://scripts/driver/appearance.gd")
const FOLDER := "user://appearance-07"
const NAMES := ["Лев","Яна","Степан","Ника"]
const PRESETS := [
	{"body":5,"height":186.0,"build":.26,"face":1,"jaw":.5,"beard":1,"jacket":1},
	{"body":1,"height":162.0,"build":-.72,"face":7,"haircut":1,"hair":3,"skin":1,"beard":0,"cap":0,"iris":1,"jacket":3,"mouth":.58},
	{"body":4,"height":196.0,"build":.82,"face":3,"skin":5,"beard":2,"hair":1,"iris":3,"jacket":4},
	{"body":2,"height":155.0,"build":-.53,"face":2,"skin":2,"hair":4,"haircut":2,"cap":0,"beard":0,"iris":2,"jacket":2}]
var profiles := {}
var cameras := false

func _machine(index: int):
	var game = _game("Avatar%d"%index)
	var profile := Appearance.normalize(PRESETS[index])
	game.settings.set_value("player","nickname",NAMES[index])
	for field in profile: game.settings.set_value("player",field,profile[field])
	if cameras:
		game.set_quality(1,false)
		game.get_parent().size = Vector2i(1280,720)
		game.get_parent().render_target_update_mode = SubViewport.UPDATE_DISABLED
	return game

func _member_matches(game, peer: int) -> bool:
	if not game.crew.has(peer): return false
	var member: Dictionary = game.crew[peer]
	var actor = game.car.driver if peer==1 else game.car.passengers.riders.get(member.seat)
	if not actor or not actor.wardrobe.portrait: return false
	var expected: Dictionary = profiles[peer]
	if member.title!=expected.title: return false
	if not Appearance.valid(member.look) or not Appearance.valid(actor.wardrobe._look): return false
	for field: String in expected.look:
		if not is_equal_approx(member.look[field],expected.look[field]): return false
		if not is_equal_approx(actor.wardrobe._look[field],expected.look[field]): return false
	return true

func _all_match(game) -> bool:
	if game.crew.size()!=4 or game.car.passengers.riders.size()!=3: return false
	for peer: int in profiles:
		if not _member_matches(game,peer): return false
	var me: int = game.multiplayer.get_unique_id()
	for key in profiles[me].look:
		if not is_equal_approx(game.journey.appearance[key],profiles[me].look[key]): return false
	return true

func _tags_ok(machine) -> bool:
	var car = machine.car
	var people = car.passengers
	var local_id: int = machine.multiplayer.get_unique_id()
	if (people._driver_tag==null)!=(local_id==1): return false
	if people._driver_tag and people._driver_tag.text!=NAMES[0]: return false
	for s: int in people.riders:
		var id: int = people._peers[s]
		if people._tags.has(s)==(local_id==id): return false
		if id!=local_id and people._tags[s].text!=profiles[id].title: return false
	return true

func _capture(machine, label: String, from: Vector3, to: Vector3, fov: float) -> void:
	if not cameras: return
	var viewport: SubViewport = machine.get_parent()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var car = machine.car
	machine.hud.hide()
	var camera: Camera3D = car._camera
	if camera.get_parent()!=car: camera.reparent(car,false)
	camera.fov = fov
	camera.position = from
	camera.look_at(car.to_global(to))
	camera.reset_physics_interpolation()
	car.passengers.eye_offset(car)
	for i in 6: await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image.is_empty() or image.save_png(FOLDER.path_join(label+".png"))!=OK:
		push_error("Cannot save "+label)
		failed = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _test() -> void:
	cameras = DisplayServer.get_name()!="headless" and "--screenshots" in OS.get_cmdline_user_args()
	if cameras: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var started := server.create_server(0,3)
	if not await _expect(func(): return started==OK,"Start loopback",0): return
	var host = _machine(0)
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	host.journey.route_seed = 107
	host.journey.hour = 13.0
	host.begin()
	profiles[1] = host._profile()
	var guests := []
	for i in range(1,4):
		var guest = _machine(i)
		var client := ENetMultiplayerPeer.new()
		if i==1: guest.multiplayer.connected_to_server.disconnect(guest._connected)
		var result := client.create_client("127.0.0.1",server.host.get_local_port())
		if not await _expect(func(): return result==OK,"Start guest",0): return
		guest.multiplayer.multiplayer_peer = client
		if i==1:
			if not await _expect(func(): return client.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED,"Wait for seat offer"): return
			var invalid := Appearance.defaults()
			invalid.height = 300.0
			guest.join_seat.rpc_id(1,"Invalid",invalid,"")
			invalid.height = 174.0
			invalid.face = 2.5
			guest.join_seat.rpc_id(1,"Invalid",invalid,"")
			invalid.face = 3
			invalid.skin_warmth = NAN
			guest.join_seat.rpc_id(1,"Invalid",invalid,"")
			await create_timer(.2).timeout
			if not await _expect(func(): return host.crew.size()==1 and host.peer_keys.is_empty(),"Reject invalid profiles before reserving a seat",0): return
			guest._connected()
		if not await _expect(func(): return guest.passenger and guest.car.local_seat>0,"Guest joins after validation",12000): return
		profiles[guest.multiplayer.get_unique_id()] = guest._profile()
		guests.append(guest)
	var machines := [host]+guests
	if not await _expect(func(): return machines.all(_all_match),"Each peer sees four matching avatars",15000): return
	if not await _expect(func(): return machines.all(_tags_ok),"Own name hidden, all other names match"): return
	if cameras:
		host.set_physics_process(false)
		await _capture(host,"06-seats",Vector3(0,1.93,6.70),Vector3(0,1.24,.0),48)
		await _capture(host,"07-cabin",Vector3(.0,1.51,-.82),Vector3(0,1.39,.07),62)
		host.set_physics_process(true)
	var first: int = guests[0].multiplayer.get_unique_id()
	var seat: int = host.crew[first].seat
	var actor = host.car.passengers.riders[seat]
	var head: Mesh = actor.wardrobe.portrait.mesh
	var bag = host.journey.inventory
	bag.with_passenger(host.peer_keys[first],func(): return bag.add("jacket",1,"worn"))
	host.publish_state()
	if not await _expect(func(): return machines.all(func(g): return g.car.passengers.riders[seat].wardrobe._clothes.has("torso")),"Personal clothing on every peer",8000): return
	for guest in guests: guest.cabin_command("exit")
	if not await _expect(func(): return guests.all(func(g): return g.car.on_foot) and host.riders.walkers.size()==3,"Three passengers get out",8000): return
	for guest in guests: guest.car._look.x = PI
	await create_timer(1.3).timeout
	if not await _expect(func(): return machines.all(_all_match) and actor.was_walking and actor.board_time>=actor.BOARD_SECONDS,"Outfits and facial geometry survive exit"): return
	if not await _expect(func(): return actor==host.car.passengers.riders[seat] and actor.wardrobe.portrait.mesh==head,"Keep the same rig and mesh on motion updates",0): return
	if cameras:
		guests[0].car._walk_pos.x += 1.25
		await create_timer(.65).timeout
	for machine in machines:
		machine.set_physics_process(false)
		machine.set_process(false)
	var car = host.car
	var people = car.passengers
	var tag: Label3D = people._tags[seat]
	var sizes := []
	for dist in [2.0,12.0,23.0,28.0]:
		car._camera.global_position = tag.global_position+Vector3.BACK*dist
		people.eye_offset(car)
		sizes.append(tag.pixel_size/dist)
	if not await _expect(func(): return sizes[0]>sizes[1] and sizes[1]>sizes[2] and not tag.visible,"Distance-dependent labels and far culling",0): return
	await _capture(host,"04-crew",Vector3(.44,1.50,5.1),Vector3(.53,1.12,.25),43)
	await _capture(host,"05-walking",Vector3(3.05,1.45,3.8),Vector3(1.95,1.00,.41),43)
	if cameras: print("Co-op captures in ",ProjectSettings.globalize_path(FOLDER))
	for guest in guests: guest.disconnect_game("")
	host.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	await process_frame
	print("Appearance 0.7 loopback host and three passengers: ","FAILED" if failed else "PASS")
	quit(1 if failed else 0)
