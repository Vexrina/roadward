extends SceneTree

const Game := preload("res://scenes/main.tscn")
const Journey := preload("res://scripts/journey/journey.gd")
const Kitchen := preload("res://scripts/items/kitchen.gd")
const Motion := preload("res://scripts/items/cooking_motion.gd")
const Actions := preload("res://scripts/items/item_actions.gd")
const ROAST := "camp_roast"
class TestTrip extends "res://scripts/journey/journey.gd":
	func save_game(_path := PERSIST_PATH, _background := false) -> bool:
		return true

var failed := 0

func _init() -> void:
	call_deferred("_test")

func expect(ok: bool, label: String) -> bool:
	if not ok:
		push_error(label)
		failed += 1
	return ok

func _cook(id: String, rating: float, quality: String) -> float:
	var trip := Journey.new()
	var recipe: Kitchen.Recipe = Kitchen.recipes()[id]
	for ingredient: String in recipe.ingredients:
		trip.inventory.set_count(ingredient,recipe.ingredients[ingredient])
	var locations := {"table":Vector3.ONE,"fire":Vector3(4,1,1)}
	expect(Kitchen.begin_stages(trip,"table",Vector3.ONE,id,locations),"Start "+id)
	expect(not Kitchen.begin_stages(trip,"table",Vector3.ONE,id),"Reserve a single portion")
	expect(not Kitchen.at_station(trip.inventory.cooking,"table",Vector3.ZERO),"Different table")
	for i in recipe.steps.size():
		var before := trip.inventory.snapshot()
		expect(trip.inventory.restore(before),"Restore at each stage of "+id)
		var step := Kitchen.current_step(trip)
		var expected := "fire" if id==ROAST and i>=3 else "table"
		expect(step.action == recipe.steps[i] and step.tool and step.station == expected and step.seconds > 0,"Data-driven stage")
		var motion := Motion.new(step,false)
		if step.input != "hold": expect(motion.mode=="tap","Optional minigames")
		motion.advance(0.35)
		expect(not motion.finished(),"No instant completion")
		motion.advance(step.seconds)
		expect(motion.finished() and motion.rating()==-1.0,"Normal quality in automatic mode")
		expect(not Kitchen.finish_stage(trip,rating,false,expected,locations[expected]).is_empty(),"Progress "+id)
	expect(trip.inventory.cooking.is_empty(),"Clean cookware")
	var dish := trip.inventory.first(id)
	if not dish: return 0.0
	expect(dish.quality==quality,"Quality of "+id)
	expect(trip.inventory.restore(trip.inventory.snapshot()) and trip.inventory.first(id).quality==quality,"Persist quality")
	trip.satiety = 0.0
	Actions.eat(trip,trip.inventory.first(id))
	return trip.satiety + trip.inventory.mood + trip.inventory.bonus_until-trip.elapsed

func _motions() -> void:
	var recipe: Kitchen.Recipe = Kitchen.recipes().meals
	var step_count := 0
	for step in recipe.sequence("fire"):
		var clock := Motion.new(step,true)
		if clock.mode == "hold":
			clock.edge(false)
			expect(clock.finished() and clock.interrupted,"Hold release interrupts")
		if clock.mode not in ["rhythm","fire","stir"]: continue
		step_count += 1
		var unattended := Motion.new(step,true)
		var t := 0
		while not clock.finished():
			match clock.mode:
				"rhythm": clock.edge(t % 36 == 0)
				"stir": clock.edge(clock.meter <= 0.4)
				"fire": clock.edge(clock.meter <= 0.5)
			clock.advance(1.0/60)
			unattended.advance(1.0/60)
			t += 1
		expect(clock.rating() >= 0.8 and unattended.rating()<0.28,"Player controls "+step.input)
	expect(step_count == 3,"Three types of active input")

func _legacy() -> void:
	var trip := Journey.new()
	for id in ["kit/start/meals","kit/chop","kit/load"]:
		expect(trip.perform_field_action("craft",id),"Legacy cooking "+id)
	var bag := trip.inventory
	var before := [trip.food,trip.water,bag.usable_tool("pot").durability]
	expect(Kitchen.resume_legacy(trip,"oven",Vector3.ZERO),"Continue a pre-0.7 portion at an oven")
	expect(Kitchen.current_step(trip).action=="heat" and Kitchen.valid_state(bag.cooking),"Resume at the same stage")
	expect(before==[trip.food,trip.water,bag.usable_tool("pot").durability],"Do not charge twice for a loaded pot")
	expect(not Kitchen.resume_legacy(trip,"oven",Vector3.ZERO),"Convert exactly once")
	expect(not Kitchen.at_station(bag.cooking,"oven",Vector3.ONE*100),"Stationary ovens stay anchored")
	bag.cooking.station = "stove"
	expect(Kitchen.at_station(bag.cooking,"stove",Vector3.ONE*100),"On-board stove travels with the vehicle")

func _transition_save() -> void:
	var trip := Journey.new()
	trip.new_game(true)
	var bag := trip.inventory
	var table := Vector3(20,1,-2500)
	var fire := Vector3(18,1,-2496)
	var pan := bag.usable_tool("pan").durability
	var amounts := [trip.food,trip.water]
	var before := bag.snapshot()
	expect(not Kitchen.begin_stages(trip,"table",table,ROAST),"No fire at this table")
	expect(not Kitchen.begin_stages(trip,"fire",fire,ROAST,{"table":table}),"Start at a table")
	expect(not Kitchen.begin_stages(trip,"table",table,ROAST,{"fire":fire+Vector3.RIGHT*100}),"No distant fires")
	expect(before==bag.snapshot(),"No missing supplies when the destination is absent")
	expect(Kitchen.begin_stages(trip,"table",table,ROAST,{"fire":fire}),"Start roast")
	for i in 3:
		expect(not Kitchen.finish_stage(trip,1.0,false,"table",table).is_empty(),"Finish preparation step")
	expect(Kitchen.at_station(bag.cooking,"fire",fire) and Kitchen.status(trip).contains("Костёр"),"Current step changes location")
	var saved := bag.snapshot()
	for location in [{},{"fire":[17.0,1.0,-2100.0]},{"fire":[0,INF,0]},{"fire":[1,2]}, {"fire":[18,1,-2496],"table":[20,1,-2500]}]:
		var invalid := saved.duplicate(true)
		invalid.cooking.places = location
		expect(not bag.restore(invalid),"Reject invalid saved station coordinates")
	expect(saved==bag.snapshot(),"Invalid restore is atomic")
	var path := "user://cooking-transition-%d.json"%OS.get_process_id()
	var reloaded := Journey.new()
	expect(trip.save_game(path) and reloaded.load_game(path),"Reload while walking to the fire")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(path+suffix)
	var state := reloaded.inventory.cooking
	expect(Kitchen.current_step(reloaded).get("action")=="heat" and Kitchen.at_station(state,"fire",fire),"Keep the exact destination")
	expect(not Kitchen.at_station(state,"table",table),"Do not heat at the original table")
	expect(Kitchen.finish_stage(reloaded,1,false,"fire",fire+Vector3.RIGHT*2).is_empty(),"No progress at another fire")
	expect(Kitchen.finish_stage(reloaded,1).is_empty(),"No unattended movement between stations")
	expect(not Kitchen.finish_stage(reloaded,1,false,"fire",fire).is_empty(),"Continue at the paired fire")
	expect(reloaded.perform_field_action("craft","kit/clear") and reloaded.inventory.cooking.is_empty(),"Abandon one shared portion")
	expect(not reloaded.perform_field_action("craft","kit/clear") and reloaded.inventory.amount(ROAST)==0,"No second cancellation or free dish")
	expect(reloaded.food==amounts[0]-1 and reloaded.water==amounts[1]-1 and reloaded.inventory.usable_tool("pan").durability==pan-1,
		"Charge ingredients and wear only once across reload and cancellation")

func _capture(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png("user://"+name+".png") == OK,"Capture "+name)

func _press(game, down: bool) -> void:
	var use := InputEventKey.new()
	use.physical_keycode = game.settings.get_value("keys","rw_use",KEY_E)
	use.pressed = down
	game._input(use)

func _test() -> void:
	_legacy()
	_transition_save()
	expect(Kitchen.recipes().size()>=25 and Kitchen.recipes().has(ROAST),"Existing dishes plus the roast")
	for id: String in Kitchen.recipes():
		expect(_cook(id,-1.0,"normal")>0.0,"All recipes edible "+id)
	var perfect := _cook("meals",1.0,"perfect")
	var normal := _cook("meals",-1.0,"normal")
	var burned := _cook("meals",0.0,"burned")
	expect(perfect > normal and normal > burned and burned > 0,"Quality affects bonuses, never loses a portion")
	_motions()
	var game = Game.instantiate()
	game.journey = TestTrip.new()
	root.add_child(game)
	game.start_trip(true)
	game.set_physics_process(false)
	var session = game.trail.kitchen
	session.set_physics_process(false)
	var car = game.car
	var trip = game.journey
	car.on_foot = true
	trip.inventory.add("potato")
	trip.inventory.add("egg")
	trip.inventory.add("herbs")
	await physics_frame
	await physics_frame
	var ctx := {}
	for target in get_nodes_in_group("roadward_interactable"):
		if target.kind not in ["fire","stove","supplies"] or not target.is_visible_in_tree(): continue
		if target.global_position.distance_to(car.global_position) > 40.0: continue
		for i in 8:
			var eye: Vector3 = target.global_position+Vector3.UP*0.8+Vector3.LEFT.rotated(Vector3.UP,i*TAU/8)*1.6
			car._walk_pos = car.to_local(eye-Vector3.UP*1.52)
			car._camera.global_position = eye
			car._camera.look_at(target.global_position)
			var probe: Dictionary = game.resolve_interaction()
			if probe.get("target") != target or not session._reachable(1,target): continue
			if probe.actions.any(func(a): return a.id == "trail/cook"):
				ctx = probe
				break
		if ctx: break
	expect(not ctx.is_empty(),"An actual nearby station offers cooking")
	if ctx:
		game.execute_interaction(ctx,"trail/cook")
		expect(game.page == "trail_kitchen","Open physical kitchen")
		await _capture("recipes")
		var panel = session.panel
		panel.selected = panel.options.find("meals")
		expect(panel.selected >= 0,"Choose a dish")
		_press(game,true)
		_press(game,false)
		var count := 0
		while not trip.inventory.cooking.is_empty() and count < 10:
			var step := Kitchen.current_step(trip)
			if step.input == "hold":
				_press(game,true)
				_press(game,false)
				session._physics_process(0.1)
				expect(Kitchen.current_step(trip).action == step.action,"Hold action can be retried")
			_press(game,true)
			session._physics_process(0.3)
			if step.input == "rhythm": await _capture("chop")
			session._physics_process(step.seconds)
			_press(game,false)
			count += 1
		expect(count > 3 and game.page == "" and trip.inventory.amount("meals")==1,"E advances and serves one dish")
	await _camp_play(game)
	game.queue_free()
	await process_frame
	await _coop_camp()
	print("Cooking %d dishes, controls, save, quality, camp transfer and ENet guest: %d failures" % [Kitchen.recipes().size(),failed])
	quit(1 if failed else 0)

func _linked_camp(game) -> Dictionary:
	var stations := {}
	if not is_instance_valid(game.world.camp): return stations
	for body in game.world.camp.get_children():
		var marker = body.get_node_or_null("InteractionTarget")
		if marker: stations[marker.kind] = marker
	return stations

func _aim_at(game, station: Node3D) -> Dictionary:
	var peer: int = game.multiplayer.get_unique_id() if game.passenger else 1
	for direction in 12:
		var eye := station.global_position+Vector3.UP*.93+Vector3.LEFT.rotated(Vector3.UP,(direction+9)*TAU/12)*1.87
		game.car._walk_pos = game.car.to_local(eye-Vector3.UP*1.52)
		game.car._camera.global_position = eye
		game.car._camera.look_at(station.global_position)
		var look := eye.direction_to(station.global_position)
		game.car._look = Vector2(atan2(-look.x,-look.z)-game.car.rotation.y,asin(look.y))
		var ctx: Dictionary = game.resolve_interaction()
		if ctx.get("target")!=station or not game.trail.kitchen._reachable(peer,station): continue
		if ctx.actions.any(func(a): return a.id=="trail/cook"): return ctx
	return {}

func _camp_play(game) -> void:
	var trip: Journey = game.journey
	trip.workshop = true
	game.refresh()
	await physics_frame
	await physics_frame
	var camp := _linked_camp(game)
	expect(camp.has_all(["workbench","fire"]),"Actual camp has a workbench and fire")
	if not camp.has_all(["workbench","fire"]): return
	var kitchen = game.trail.kitchen
	var table := _aim_at(game,camp.workbench)
	expect(not table.is_empty() and kitchen.nearby(camp.workbench).get("fire")==camp.fire.global_position,"Camp station pair")
	if table.is_empty(): return
	game.active_cooking = false
	camp.fire.hide()
	kitchen.open(camp.workbench)
	expect(ROAST not in kitchen.panel.options,"No roast when the campfire is unavailable")
	kitchen.close()
	camp.fire.show()
	game.execute_interaction(table,"trail/cook")
	var panel = kitchen.panel
	expect(panel!=null and ROAST in panel.options,"Choose roast at this workbench")
	if not panel or ROAST not in panel.options: return
	panel.selected = panel.options.find(ROAST)
	panel.queue_redraw()
	await _capture("roast-recipe")
	_press(game,true)
	_press(game,false)
	for i in 3:
		if i==2: await _capture("roast-next")
		_press(game,true)
		kitchen._physics_process(5.0)
		_press(game,false)
	expect(game.page=="" and game.feedback.contains("Костёр"),"Automatic handoff frees movement and points to the fire")
	await _capture("roast-transfer")
	kitchen.open(camp.workbench)
	expect(game.page=="" and game.feedback.contains("Костёр"),"Cannot heat at the workbench")
	game.field_tab = "craft"
	game.show_page("field")
	await _capture("roast-tab")
	game.show_page("")
	var hearth := _aim_at(game,camp.fire)
	expect(not hearth.is_empty(),"Fire is reachable through E")
	if hearth.is_empty(): return
	game.execute_interaction(hearth,"trail/cook")
	expect(game.page==kitchen.PAGE and Kitchen.current_step(trip).action=="heat","Continue at the real fire")
	await _capture("roast-fire")
	if DisplayServer.get_name()!="headless":
		expect(root.get_visible_rect().grow(1).encloses(game.card.get_global_rect()),"Kitchen fits after closing TAB")
	_press(game,true)
	var before := trip.inventory.snapshot()
	game.car._walk_pos += Vector3.RIGHT*10
	kitchen._physics_process(5.0)
	_press(game,false)
	expect(trip.inventory.snapshot()==before and kitchen.panel.motion==null,"Walking away cancels the gesture without advancing")
	game.car._walk_pos -= Vector3.RIGHT*10
	for i in 5:
		_press(game,true)
		kitchen._physics_process(5.0)
		_press(game,false)
	expect(game.page=="" and trip.inventory.cooking.is_empty() and trip.inventory.amount(ROAST)==1,"Serve one roast after the walk")
	kitchen.open(camp.fire)
	expect(ROAST not in kitchen.panel.options,"No preparation recipe at the fire")
	kitchen.close()

	# Exercise the other generated pair, the table under a road pavilion.
	trip.route_seed = 107
	trip.legacy_stations = {"0/1":true}
	game.world.configure(107,false,trip.legacy_stations)
	var station := "station:107:0/1"
	var anchor: Vector3 = game.world.graph.station_position(station)
	game.world.update_world(-anchor.z,0,9.,anchor.x)
	await physics_frame
	await physics_frame
	var sites := get_nodes_in_group("roadward_stop_sites").filter(func(site): return site.site_id==station)
	expect(sites.size()==1 and sites[0].plan.type=="Лагерь","Generated camp station")
	if sites.size()!=1: return
	var pair := {}
	for body in sites[0].get_children():
		var marker = body.get_node_or_null("InteractionTarget")
		if marker and marker.kind in ["supplies","fire"]: pair[marker.kind] = marker
	expect(pair.has_all(["supplies","fire"]),"Pavilion and campfire exist")
	if not pair.has_all(["supplies","fire"]): return
	expect(kitchen.nearby(pair.supplies).get("fire")==pair.fire.global_position,"Road camp pair in the same site")
	expect(not _aim_at(game,pair.supplies).is_empty() and not _aim_at(game,pair.fire).is_empty(),"Both road stations can be selected")

func _member(label: String) -> Node:
	var view := SubViewport.new()
	view.name = label
	view.own_world_3d = true
	root.add_child(view)
	set_multiplayer(SceneMultiplayer.new(),view.get_path())
	var game = Game.instantiate()
	game.name = "Game"
	game.journey = TestTrip.new()
	game.seat_keys.path = "user://test-cook-%d-%s.cfg"%[OS.get_process_id(),label]
	view.add_child(game)
	game.active_cooking = false
	game.set_process_input(false)
	return game

func _wait_until(condition: Callable, label: String, timeout_ms := 4000) -> bool:
	var until := Time.get_ticks_msec()+timeout_ms
	while not condition.call() and Time.get_ticks_msec()<until: await process_frame
	var ok: bool = condition.call()
	expect(ok,label)
	return ok

func _coop_camp() -> void:
	var host = _member("CookDriver")
	var guest = _member("CookGuest")
	await _guest_roast(host,guest)
	var playback := preload("res://tests/audio_release.gd").new(root)
	for game in [guest,host]:
		var view: SubViewport = game.get_viewport()
		game.disconnect_game("")
		if FileAccess.file_exists(game.seat_keys.path): DirAccess.remove_absolute(game.seat_keys.path)
		set_multiplayer(null,view.get_path())
		view.free()
	expect(await playback.released(self),"Mixer released both camp sessions")

func _guest_roast(host, guest) -> void:
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var started := server.create_server(0,3)
	if not expect(started==OK,"Start host on an available loopback port"): return
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	host.journey.workshop = true
	host.refresh()
	var client := ENetMultiplayerPeer.new()
	started = client.create_client("127.0.0.1",server.host.get_local_port())
	if not expect(started==OK,"Join cooking session"): return
	guest.multiplayer.multiplayer_peer = client
	if not await _wait_until(func(): return guest.playing and not guest.awaiting_snapshot and _linked_camp(guest).has_all(["workbench","fire"]),"Same camp on both peers",12000): return
	var id: int = guest.multiplayer.get_unique_id()
	guest.cabin_command("exit")
	if not await _wait_until(func(): return host.peer_walking(id) and guest.car.on_foot,"Guest leaves the car"): return
	# Fix pose samples at the two real stations. All kitchen commands, input
	# edges and inventory snapshots still travel over ENet.
	for game in [host,guest]:
		game.set_physics_process(false)
		game.set_process(false)
		game.trail.kitchen.set_physics_process(false)
	var camp := _linked_camp(guest)
	var kitchen = guest.trail.kitchen
	var authority = host.trail.kitchen
	var bag = host.journey.inventory
	var trip: Journey = guest.journey
	var table := _aim_at(guest,camp.workbench)
	if not expect(not table.is_empty(),"Passenger can reach the workbench"): return
	host.riders.walkers[id].point = guest.peer_position(id)
	guest.execute_interaction(table,"trail/cook")
	if not await _wait_until(func(): return is_instance_valid(kitchen.panel) and ROAST in kitchen.panel.options,"Shared pantry and linked stations"): return
	kitchen.panel.selected = kitchen.panel.options.find(ROAST)
	var supplies := [bag.amount("food"),bag.amount("water")]
	_press(guest,true)
	_press(guest,false)
	if not await _wait_until(func(): return trip.inventory.cooking.get("dish")==ROAST and bag.cooking==trip.inventory.cooking,"Reserve the same pot for both players"): return
	# Outdated clients cannot restart a stage using a stale bag revision.
	kitchen._serial += 1
	kitchen.request.rpc_id(1,"step","",camp.workbench.global_position,"table",false,bag.revision-1,kitchen._serial)
	if not await _wait_until(func(): return not kitchen.panel.notice.is_empty(),"Reject old workbench snapshot"): return
	expect(authority._job.is_empty() and bag.cooking.index==0,"Stale input leaves the portion unchanged")
	for stage in 8:
		if stage==3:
			if not await _wait_until(func(): return guest.page=="" and guest.feedback.contains("Костёр"),"Client receives handoff"): return
			kitchen._serial += 1
			kitchen.request.rpc_id(1,"step","",camp.workbench.global_position,"table",false,bag.revision,kitchen._serial)
			if not await _wait_until(func(): return authority._received.get(id)==kitchen._serial,"Receive an attempt at the old station"): return
			expect(authority._job.is_empty() and bag.cooking.index==3,"Host refuses heat at the workbench")
			var hearth := _aim_at(guest,camp.fire)
			if not expect(not hearth.is_empty(),"Client finds the assigned campfire"): return
			guest.execute_interaction(hearth,"trail/cook")
			var real: Vector3 = guest.peer_position(id)
			host.riders.walkers[id].point = real+Vector3.RIGHT*9
			_press(guest,true)
			if not await _wait_until(func(): return not kitchen.panel.motion and not kitchen.panel.notice.is_empty(),"Host rejects a remote cook"): return
			expect(authority._job.is_empty() and bag.cooking.index==3,"No remote progress")
			host.riders.walkers[id].point = real
			_press(guest,true)
			if not await _wait_until(func(): return not authority._job.is_empty(),"Start near the correct fire"): return
			host.riders.walkers[id].point += Vector3.RIGHT*10
			authority._physics_process(5.0)
			if not await _wait_until(func(): return not kitchen.panel.motion,"Interrupt after the player leaves"): return
			expect(bag.cooking.index==3,"No completion from a distance")
			host.riders.walkers[id].point = real
		_press(guest,true)
		if not await _wait_until(func(): return not authority._job.is_empty(),"Host starts guest stage %d"%stage): return
		authority._physics_process(5.0)
		if not await _wait_until(func(): return trip.inventory.revision==bag.revision and (guest.page=="" or not kitchen.panel.motion),"Replicate stage %d"%stage): return
		_press(guest,false)
	expect(bag.cooking.is_empty() and trip.inventory.cooking.is_empty() and guest.page=="","Everyone sees a clean pan")
	expect(bag.amount(ROAST)==0 and trip.inventory.amount(ROAST)==1,"Only the guest receives a serving")
	expect([bag.amount("food")+1,bag.amount("water")+1]==supplies,"Pay once for both stations")
