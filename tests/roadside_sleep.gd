extends "res://tests/camp_drive.gd"

func scenario() -> void:
	await compare_prival_beds()
	if failed: return
	game.journey.new_game(true)
	game.journey.route_seed = 107
	game.begin()
	car.on_foot = true
	var pending := ["chair","bed","tent"]
	for n in range(5):
		var anchor: Vector3 = game.world.graph.highway_node(n * 2)
		game.world.update_world(-anchor.z,0,game.journey.hour,anchor.x)
		await physics_frame
		await physics_frame
		for target in get_nodes_in_group("roadward_interactable"):
			if target.kind not in pending or not target.is_visible_in_tree() or target.get_parent().is_queued_for_deletion(): continue
			if not aim_at_sleeping_place(target): continue
			var start: float = game.journey.elapsed
			press_e()
			if not require(game.page == "sleep" and game.journey.elapsed == start, "E previews "+target.kind): return
			var place: String = game.sleep_offer.place
			var hours: float = game.sleep_offer.hours
			if not require(place == target.kind, "Physical sleep profile"): return
			var esc := InputEventKey.new()
			esc.pressed = true
			esc.physical_keycode = KEY_ESCAPE
			game._input(esc)
			if not require(game.page == "" and game.journey.elapsed == start, "Escape cancels sleep"): return
			press_e()
			game.body.find_child("ConfirmSleep",true,false).pressed.emit()
			if not require(is_equal_approx(game.journey.elapsed,start + hours), "Commit "+place): return
			if not finish_sleep(place): return
			pending.erase(place)
			print("confirmed roadside ",place," at ",target.global_position," +",hours,"h")
			if pending.is_empty(): return
	require(pending.is_empty(), "Missing E interaction for "+str(pending))

func finish_sleep(place: String) -> bool:
	var action := "rest" if place=="chair" else "sleep" if place=="car" else "sleep_"+place
	if not require(car.driver.active_action==action,"Sleep pose for "+place): return false
	var feet: Vector3 = car._walk_pos
	for tick in 60:
		car._update_camera(.05,false)
		if tick==27 and action.begins_with("sleep_"):
			if not require(car.driver.sleep_blend>.95 and game.resolve_interaction().is_empty(),"Lie down before interacting again"): return false
	return require(car.driver.active_action.is_empty() and car._walk_pos==feet,"Wake up at the original position")

func aim_at_sleeping_place(target: Node3D) -> bool:
	var at := target.global_position
	for i in 12:
		var feet := at + Vector3(1.35,0,0).rotated(Vector3.UP, i * TAU / 12)
		feet.y = game.world.ground_height(feet.x,feet.z)
		car._walk_pos = car.to_local(feet)
		car._update_camera(0,false)
		aim(at)
		if game.Station.select(car,game.journey) == target: return true
	return false

func compare_prival_beds() -> void:
	game.start_trip(false)
	car.position = game.town.landmarks.parking
	car.rotation = Vector3.ZERO
	car._rest_suspension()
	car._update_camera(1,false)
	await physics_frame
	await physics_frame
	var gains := []
	for place: String in ["car","tent","bed"]:
		var j = game.journey
		j.hour = 22
		j.elapsed = 0
		j.satiety = 80
		j.hydration = 80
		j.restedness = 20
		j.energy = 20
		if place == "car":
			car.on_foot = false
		else:
			car.on_foot = true
			if not require(aim_at_sleeping_place(game.town.targets[place]), "Target town "+place): return
		game.update_environment(j.route,j.hour,j.game_day())
		var temperature: float = j.local_conditions().temperature_c
		if place == "car":
			var e := InputEventKey.new()
			e.physical_keycode = KEY_E
			e.pressed = true
			game._input(e)
			game.interaction._process(0.5)
			var wheel = game.interaction.menu
			var index: int = wheel.actions.find_custom(func(a): return a.id == "sleep/car")
			if not require(wheel.visible and index >= 0,"Cabin sleep in E wheel"): return
			var pointer := InputEventMouseMotion.new()
			pointer.relative = Vector2.RIGHT.rotated(-PI/2 + TAU * (index + 0.5) / wheel.count()) * 125
			pointer.position = wheel.size / 2 + pointer.relative
			game._input(pointer)
			e.pressed = false
			game._input(e)
		else: press_e()
		if not require(game.page == "sleep" and game.sleep_offer.place == place, "Opened E confirmation for "+place): return
		var expected: float = game.sleep_offer.after
		game.body.find_child("ConfirmSleep",true,false).pressed.emit()
		if not require(is_equal_approx(j.restedness,expected) and game.page == "", "Forecast matches wake-up for "+place): return
		if not finish_sleep(place): return
		print("Prival E ",place," at 22:00 outside=%.2fC hours=%.2f restedness=20 -> %.2f stamina=%.2f wake=%.2f" % [
			temperature,j.elapsed,j.restedness,j.energy,j.hour])
		gains.append(j.restedness)
	require(gains[0] < gains[1] and gains[1] < gains[2], "Town berths yield successively deeper sleep")
