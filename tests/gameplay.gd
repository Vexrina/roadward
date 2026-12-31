extends SceneTree

const Game = preload("res://scenes/main.tscn")
class StationJourney extends "res://scripts/journey/journey.gd":
	var slot := "user://station_test_%d.json" % OS.get_process_id()
	var refuse_save := false
	func save_game(path: String = "", background := false) -> bool:
		if refuse_save: return false
		return super.save_game(slot if path in ["",PERSIST_PATH] else path,background)
	func load_game(path: String = "") -> bool:
		return super.load_game(slot if path.is_empty() else path)

var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(value:bool, reason:String) -> void:
	if not value:
		failures += 1
		push_error(reason)

func _run() -> void:
	var game = Game.instantiate()
	game.journey = StationJourney.new()
	root.add_child(game)
	await process_frame
	check(game.page == "menu", "Startup menu missing")
	check(game.card.is_inside_tree() and game.body.get_child_count() >= 5, "Start menu did not finish building")
	game.show_page("settings")
	game.body.get_node("Sound").pressed.emit()
	check(game.body.find_children("*","HSlider",true,false).size()==4,"Audio mixer controls missing")
	game.show_page("settings")
	game.body.get_node("Controls").pressed.emit()
	check(game.body.find_children("*","HSlider",true,false).size()==2,"Mouse and gamepad controls missing")
	game.show_page("menu")
	var start_button = game.body.find_children("*","Button",true,false)[0]
	start_button.pressed.emit()
	check(game.playing, "Start button failed")
	check(not game.journey.prival_act.is_empty() and is_instance_valid(game.town),"Campaign arrival")
	game.journey.new_game(false)
	game.begin()
	await station_trip(game)
	game.journey.parts = 1
	game.journey.tires = 80
	game.journey.refuse_save = true
	game.local_action("service")
	check(game.journey.tires == 100 and game.feedback == game.tr("Не удалось сохранить поездку."),"Show save failure after servicing")
	game.journey.refuse_save = false
	game.journey.new_game(false)
	game.journey.route_seed = 107
	game.begin()
	var inventory_key := InputEventKey.new()
	inventory_key.pressed = true
	inventory_key.physical_keycode = KEY_TAB
	game._input(inventory_key)
	check(game.page == "field" and game.pack_text().contains(str(game.journey.water)), "Tab opens backpack")
	check(not game.menu_actions().has("explore"), "Bulk looting is disabled")
	game.journey.hydration = 45
	var bottles: int = game.journey.water
	game.take_action("drink")
	check(game.journey.water == bottles and game.page=="field","Cannot drink straight from the menu")
	var pack = game.journey.inventory
	pack.assign_slot(pack.first("water"),0)
	game._input(inventory_key)
	var select := InputEventKey.new()
	select.pressed = true
	select.physical_keycode = KEY_1
	game._input(select)
	var use := InputEventMouseButton.new()
	use.button_index = MOUSE_BUTTON_LEFT
	use.pressed = true
	game._input(use)
	check(game.page.is_empty() and game.car.driver.active_action == "drink", "Drinking from the held bottle starts a gesture")
	game.trail._physics_process(2.0)
	check(game.journey.water == bottles-1 and game.journey.hydration == 95, "Drink carried water")
	var lake: Vector2 = game.world._lake_for(Vector2i.ZERO)
	if not lake.is_finite():
		check(false, "Rescue fixture needs a lake in the starting cell")
		quit(1)
		return
	game.car.position = Vector3(lake.x,game.world.ground_height(lake.x,lake.y),lake.y)
	game.update_location()
	game._input(inventory_key)
	check(game.object_actions("backpack").has("rescue"), "Submerged car can radio for help with a full tank")
	game.take_action("rescue")
	game._input(inventory_key)
	check(not game.journey.vehicle_stranded and game.car.position.length() < 1, "Recover car from lake")
	check(game.journey.actions().has("talk"), "Missing starting NPC")
	game.journey.act("talk")
	game.journey.travel(250)
	game.car.reset_pose(game.journey.distance)
	game.show_page("journal")
	game.show_page("map")
	await process_frame
	game.field_tab = "collections"
	game.show_page("field")
	if DisplayServer.get_name() != "headless":
		var photo_key := "test_%d" % OS.get_process_id()
		var saved:bool = await game.Album.capture(root,game.hud,photo_key)
		check(saved,"Photo capture failed")
		var preview = game.Album.preview(photo_key)
		check(preview.texture != null and preview.texture.get_width()==640,"Album preview failed")
		preview.free()
		DirAccess.remove_absolute(game.Album.photo_path(photo_key))
	game.show_page("")
	for velocity:float in [25.0, -4.0]:
		game.car.speed = velocity
		var exit_key := InputEventKey.new()
		exit_key.physical_keycode = KEY_E
		exit_key.pressed = true
		game._input(exit_key)
		game._physics_process(1.0/60)
		check(absf(game.car.speed)>1 and not game.car.exit_pending,"Holding E must preserve momentum")
		exit_key.pressed = false
		game._input(exit_key)
		check(game.car.exit_pending and not game.car.on_foot, "Exit was not queued")
		game._physics_process(1.0/60)
		check(absf(game.car.speed) < absf(velocity) and not game.car.on_foot, "Expected gradual braking")
		for i in 240: game._physics_process(1.0/60)
		check(game.car.on_foot and not game.car.exit_pending and game.car.speed == 0.0, "Queued exit did not complete")
		press_e(game)
		check(not game.car.on_foot, "Could not reboard after automatic stop")
	check(game.car.toggle_foot(), "Could not exit")
	check(game.car.toggle_foot(), "Could not return")
	var frame_ms:Array[float] = []
	var last := Time.get_ticks_usec()
	var initial_nodes := get_node_count()
	for i in 240:
		# Accelerated traversal crosses a stream boundary every five frames.
		var meters := float(i)*25.0
		game.journey.distance = meters
		game.car.reset_pose(meters)
		game.world.update_world(meters,i/90,8.0+i/30.0)
		await process_frame
		var now := Time.get_ticks_usec()
		if i >= 20: frame_ms.append((now-last)/1000.0)
		last = now
	check(get_node_count() < initial_nodes+90, "Scene grew while streaming")
	frame_ms.sort()
	print("display=",DisplayServer.get_name()," adapter=",RenderingServer.get_video_adapter_name(),
		" frame_ms median=",snappedf(frame_ms[110],0.01)," p95=",snappedf(frame_ms[209],0.01)," max=",snappedf(frame_ms[-1],0.01),
		" engine_static_MiB=",snappedf(OS.get_static_memory_usage()/1048576.0,0.1),
		" video_reported_MiB=",snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0,0.1),
		" draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	if DisplayServer.get_name() != "headless":
		var image := root.get_texture().get_image()
		check(image != null and not image.is_empty(),"Missing rendered frame")
		if image: image.save_png(OS.get_environment("TEMP").path_join("roadward-render-check.png"))
	game.disconnect_game("")
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(game.journey.slot + suffix)
	game.free()
	# Allow the audio mixer to release queued playback instances on its own thread.
	if DisplayServer.get_name()!="headless": await create_timer(.25).timeout
	print("Integration failures: ",failures)
	quit(1 if failures else 0)

func press_e(game) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.pressed = true
	game._input(event)
	event.pressed = false
	game._input(event)

func aim(game, feet: Vector3, object: Vector3) -> void:
	var car = game.car
	car._walk_pos = car.to_local(feet)
	car._update_camera(0,false)
	car._camera.look_at(object)
	game.refresh()

func station_trip(game) -> void:
	var car = game.car
	var trip = game.journey
	# Approach the next station along the shoulder and brake from cruising speed.
	trip.distance = 0
	car.reset_pose(trip.distance)
	car.position.x = 4
	car.speed = 16
	press_e(game)
	for i in 120: game._physics_process(1.0/60)
	check(car.on_foot and car.speed == 0, "One E brakes and exits")
	await physics_frame
	await physics_frame
	car.position.z = 0
	var pump := Vector3(9,1.2,-2.2)
	aim(game,pump + Vector3(-2,-1.2,0),pump)
	check(game.Station.target(car,trip) == "pump","Pump in reach")
	var balance: int = trip.coins
	press_e(game)
	check(trip.fuel == 100 and trip.coins == balance-3,"Fill at pump")
	press_e(game)
	check(trip.coins == balance-3,"Full tank costs nothing")
	trip.fuel = 30
	trip.coins = 0
	press_e(game)
	check(trip.fuel == 30 and trip.coins == 0,"Pump needs payment")
	trip.coins = balance
	car.position.x = -4
	aim(game,pump + Vector3(-2,-1.2,0),pump)
	press_e(game)
	check(game.Station.target(car,trip) == "far" and trip.coins == balance and trip.fuel == 30,"Hose range")
	car.position.x = 4
	var counter := Vector3(12.37,1.3,1.7)
	aim(game,counter + Vector3(-1.6,-1.3,0),counter)
	trip.coins = 0
	press_e(game)
	check(trip.held_fuel == 0,"Counter needs payment")
	trip.coins = balance
	press_e(game)
	press_e(game)
	check(trip.coins == balance-4 and trip.held_fuel == 25 and car.carried_can.visible,"Buy exactly one can")
	var rear: Vector3 = car.position + Vector3(0,0,3.8)
	aim(game,rear,car.position + Vector3(0,1.1,2))
	press_e(game)
	check(car.trunk_open and trip.trunk_fuel == 0,"Open hatch separately")
	aim(game,rear,car.hatch.global_position)
	press_e(game)
	check(not car.trunk_open and trip.held_fuel == 25,"Close while carrying can")
	aim(game,rear,car.hatch.global_position)
	press_e(game)
	aim(game,rear,car.cargo_tray.global_position)
	press_e(game)
	check(car.trunk_open and trip.trunk_fuel == 25 and trip.held_fuel == 0,"Stow can")
	aim(game,car.to_global(Vector3(-2.2,0,0)),car.to_global(Vector3(0,1.1,0)))
	game.update_location()
	check(trip.route_pose.has("foot_x"),"Driver is outside before boarding")
	press_e(game)
	check(not car.on_foot,"Board through driver's door")
	var boarded := StationJourney.new()
	check(boarded.load_game() and not boarded.route_pose.has("foot_x"),"Boarding saves a seated pose immediately")
	trip.travel(250)
	car.reset_pose(trip.distance)
	check(trip.save_game(),"Save after driving")
	game.journey = StationJourney.new()
	game.restore_trip()
	trip = game.journey
	check(trip.trunk_fuel == 25 and trip.held_fuel == 0,"Load cargo into fresh journey")
	press_e(game)
	aim(game,car.position + Vector3(0,0,3.8),car.position + Vector3(0,1.1,2))
	press_e(game)
	rear = car.position + Vector3(0,0,3.8)
	aim(game,rear,car.cargo_tray.global_position + Vector3(0.55,0,0))
	press_e(game)
	check(trip.trunk_fuel == 25 and car.trunk_open,"Looking beside can leaves it alone")
	aim(game,rear,car.hatch.global_position)
	press_e(game)
	check(trip.trunk_fuel == 25 and not car.trunk_open,"Close loaded trunk")
	aim(game,rear,car.hatch.global_position)
	press_e(game)
	aim(game,rear,car.cargo_can.global_position)
	press_e(game)
	check(car.trunk_open and trip.trunk_fuel == 0 and trip.held_fuel == 25,"Retrieve can on road")
	aim(game,car.position + Vector3(2.2,0,0),car.position + Vector3(0,1.1,0))
	var fuel_before: float = trip.fuel
	press_e(game)
	check(trip.fuel == fuel_before and trip.held_fuel == 25,"Tap must not pour fuel")
	var hold := InputEventKey.new()
	hold.physical_keycode = KEY_E
	hold.pressed = true
	game._input(hold)
	var seconds: float = minf(25,100-fuel_before)*trip.vehicle_config.tank_liters/100
	game.interaction._process(1.5)
	var partial: float = fuel_before + 150.0/trip.vehicle_config.tank_liters
	check(is_equal_approx(trip.fuel,partial) and game.interaction.is_holding(),"Pour takes one second per litre")
	hold.pressed = false
	game._input(hold)
	var saved := StationJourney.new()
	check(saved.load_game() and is_equal_approx(saved.fuel,partial) and is_equal_approx(saved.inventory.can_at("hand").liters,8.5),"Save partial pour on release")
	aim(game,car.position + Vector3(2.2,0,0),car.position + Vector3(0,1.1,0))
	hold.pressed = true
	game._input(hold)
	game.interaction._process(seconds-1.5)
	hold.pressed = false
	game._input(hold)
	check(is_equal_approx(trip.fuel,minf(100,fuel_before+25)) and is_equal_approx(trip.held_fuel,maxf(0,fuel_before-75)),"Pour at car")
	for suffix in ["",".bak"]:
		DirAccess.remove_absolute(trip.slot + suffix)
