extends SceneTree

const Game := preload("res://scenes/main.tscn")
const Journey := preload("res://scripts/journey/journey.gd")
const Keys := preload("res://scripts/network/seat_keys.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const Hand := preload("res://scripts/items/hand_action.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
class TestTrip extends "res://scripts/journey/journey.gd":
	func save_game(_path := PERSIST_PATH, _background := false) -> bool:
		return true

var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _inventory() -> void:
	var trip := Journey.new()
	var bag := trip.inventory
	bag.starter_belt()
	for id in ["sponge","rod","wrench","bread"]: check(bag.add(id,1,"belt"), "Slot for " + id)
	check(not bag.add("wire",1,"belt"), "Six slots exactly")
	var food := bag.first("food")
	var water := bag.first("water")
	var old := bag.snapshot()
	for item in old.stacks: item.erase("belt_slot")
	var clone := Journey.new().inventory
	check(clone.restore(old) and clone.belt_slots() == bag.belt_slots(), "Stable migration from unnumbered 0.6 belt")
	check(bag.select_slot(0) and food.place == "hand" and bag.belt_slots()[0] == food.uid, "Draw and reserve")
	check(not bag.add("wire",1,"belt"), "Drawing does not free the slot")
	check(bag.select_slot(1) and water.place == "hand" and food.place == "belt", "Stow previous item")
	check(bag.assign_slot(food,1) and bag.belt_slots()[0] == water.uid, "Swap belt positions")
	check(bag.assign_slot(bag.first("parts"),0) and water.place == "pack", "Swap against pack")
	check(clone.restore(bag.snapshot()) and clone.belt_slots() == bag.belt_slots(), "Persist belt")
	var bad := bag.snapshot()
	var slot: Array = bad.stacks.filter(func(item): return item.get("belt_slot",-1)==1)
	slot[0].belt_slot = 0
	check(not clone.restore(bad) and clone.belt_slots() == bag.belt_slots(), "Reject duplicate slot atomically")
	bag.enable_coop(false)
	var left := Keys.issue()
	var right := Keys.issue()
	check(bag.register_passenger(left) and bag.register_passenger(right), "Personal inventories")
	check(bag.select_slot(1) and bag.transfer_hand("",left) == food, "Driver to rider")
	check(not bag.find(food.uid) and bag.in_hand(left) == food and food.belt_slot < 0, "One owner, no duplicate belt")
	check(bag.transfer_hand(left,right) == food and not bag.in_hand(left), "Rider to rider")
	check(bag.with_passenger(right,func(): return bag.in_hand() == food and bag.in_hand(right) == food and not bag.in_hand("")), "Nested ownership queries keep the driver and passenger separate")
	check(clone.restore(bag.snapshot(true),true) and clone.in_hand(right).uid == food.uid, "Save and restore personal transfer")
	check(bag.transfer_hand(right,"") == food and bag.find(food.uid) == food, "Return to driver")

func _capture(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	for tick in 4: await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	check(frame.save_png("user://"+name+".png") == OK, "Save screenshot "+name)

func _run() -> void:
	_inventory()
	var game = Game.instantiate()
	game.journey = TestTrip.new()
	root.add_child(game)
	game.start_trip(true)
	game.set_physics_process(false)
	game.trail.set_physics_process(false)
	var trip: TestTrip = game.journey
	var bag := trip.inventory
	for id in ["sponge","wrench","bread","egg","wire","fish","thermos","cap","spark_plug"]: bag.add(id)
	game.show_page("field")
	var menu = game.field_menu
	var panel = menu._controls.pack_panel
	var wire := bag.first("wire")
	var recycle := "kit/salvage/%d"%wire.uid
	check(not game.object_actions("backpack").has(recycle) and not game.object_actions("craft").has("craft"),"No direct recycling or part assembly from pack")
	check(not trip.perform_field_action("backpack",recycle),"Legacy salvage cannot bypass held item")
	var sponge := bag.first("sponge")
	var drag := {"uid":sponge.uid,"revision":bag.revision}
	check(panel._can_drop(Vector2.ZERO,drag,2), "Move from pack to a specific slot")
	panel._drop(Vector2.ZERO,drag,2)
	check(bag.belt_slots()[2] == sponge.uid and not panel._can_drop(Vector2.ZERO,drag,3), "Drop once, block stale drag")
	for button: Button in menu.entries.find_children("*","Button",true,false):
		check(not button.text.contains("Съесть") and not button.text.contains("Выпить"), "TAB has no consumption")
	panel.search.text = "рыб"
	panel._update_grid()
	check(panel.grid.get_child(0).get_meta("uid") == bag.first("fish").uid, "Search Russian titles")
	panel.search.text = ""
	panel.filter.select(3)
	panel._update_grid()
	check(panel.grid.get_child(0).get_meta("uid") == bag.first("wrench").uid, "Tool category")
	panel.filter.select(0)
	panel.order.select(2)
	panel._update_grid()
	await _capture("pack")
	trip.notebook_location = "pack"
	menu.select_tab("journal")
	await _capture("notebook")
	check(menu._controls.notebook._pages.size()==2,"Journal opens as notebook pages")
	game.show_page("")
	var car = game.car
	car.on_foot = true
	car._walk_pos = Vector3(-1.85,0,0)
	car._update_camera(0,false)
	trip.satiety = 42.0
	var key := InputEventKey.new()
	key.physical_keycode = KEY_1
	key.pressed = true
	game._input(key)
	check(game.trail.held(1) == "food" and bag.first("food").place == "hand", "Keyboard selects first slot")
	await _capture("belt")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var stock := trip.food
	game._input(click)
	game.trail._physics_process(0.5)
	check(trip.food == stock and game.trail._pending.has(1), "Action takes time")
	game.trail._physics_process(1.3)
	check(trip.satiety > 42 and trip.food == stock-1, "Use once from hand")
	click.button_index = MOUSE_BUTTON_WHEEL_DOWN
	game._input(click)
	check(game.trail.held(1) == "water", "Wheel selects next slot")
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 0.9
	trip.hydration = 22
	game._input(trigger)
	game._input(trigger)
	game.trail._animate(.84)
	check(is_instance_valid(game.trail._liquid) and game.trail._liquid.scale.y < .65, "Visible water level drops during a sip")
	await _capture("drinking")
	game.trail._physics_process(2.0)
	check(trip.hydration > 22 and trip.water == 2, "RT edge drinks once")
	var arrow := InputEventJoypadButton.new()
	arrow.button_index = JOY_BUTTON_DPAD_RIGHT
	arrow.pressed = true
	game._input(arrow)
	check(game.trail.held(1) == "sponge", "D-pad selects next slot")
	bag.add("wash_bucket",1,"trunk")
	trip.dirt = 47.0
	trip.mud = 11.0
	var feet: Vector3 = car.to_global(car._walk_pos)
	var direction: Vector3 = car.global_basis.x
	check(Hand.plan(game,sponge,feet,direction,true).verb == "wash", "Aim at dirty car")
	check(Hand.plan(game,sponge,feet,-direction,true).verb == "", "Looking away prevents washing")
	game.trail._receive(1,"use",sponge.uid,direction)
	game.trail._physics_process(2.1)
	check(trip.dirt == 0 and trip.mud == 0 and trip.water == 1, "Wash from a held sponge")
	var key_stack := bag.first("wrench")
	bag.assign_slot(key_stack,3)
	bag.select_slot(3)
	car._walk_pos = Vector3(0,0,-3.0)
	direction = car.global_basis.z
	feet = car.to_global(car._walk_pos)
	trip.oil = 45
	check(Hand.plan(game,key_stack,feet,direction,true).verb == "", "Open the hood first")
	car.vehicle_state.hood = true
	game.trail._receive(1,"use",key_stack.uid,direction)
	game.trail._physics_process(3.0)
	check(trip.oil == 100 and trip.parts == 0, "Repair with a wrench and parts")
	bag.select_slot(0)
	game.trail._receive(1,"use",bag.first("food").uid,direction)
	bag.revision += 1
	game.trail._physics_process(2)
	check(trip.food == stock-1, "Changed inventory cancels stale completion")
	bag.select_slot(0)
	for id in ["spark_plug","wire","postcard","pliers"]:
		if not bag.first(id): bag.add(id)
		var supply := bag.first(id)
		check(supply and bag.move(supply,"hand"),"Take "+id)
		if not supply: continue
		var before := [trip.parts,trip.scrap,trip.tokens]
		if id == "postcard": trip.current_stop_id = "camp:test"
		game.trail._receive(1,"use",supply.uid,direction)
		game.trail._physics_process(2.5)
		match id:
			"spark_plug": check(trip.parts==before[0]+1,"Reclaim a spare part")
			"wire": check(trip.scrap==before[1]+1,"Salvage material")
			"postcard": check(trip.tokens==before[2]+1,"Exchange keepsake")
			"pliers":
				check(trip.parts==before[0]+1 and trip.scrap==before[1]-1,"Make a part with a real tool")
				game.show_page("inventory")
				# Changing tabs rebuilds the pack panel after the old one is freed.
				var current_panel = game.field_menu._controls.pack_panel
				var action := "kit/salvage/%d"%supply.uid
				var metal := trip.scrap
				current_panel._action(action)
				check(not game.trail._pending.has(1),"Confirm dismantling a tool")
				current_panel._action(action)
				game.trail._physics_process(.3)
				check(game.page=="" and game.trail._pending.has(1) and trip.scrap==metal,"Show held tool before dismantling")
				game.trail._physics_process(1.0)
				check(trip.scrap==metal+1 and not bag.first("pliers"),"Dismantle held tool once")
	car.on_foot = false
	for id in ["disc@24","cassette@25"]:
		var medium := bag.first(id)
		check(medium and medium.place == "shelf","Find "+id+" on the shelf")
		if not medium: continue
		var original := medium.uid
		var draw := "kit/move/%d/hand" % original
		trip.walking_station = -1
		check(not game.object_actions("backpack").has(draw),"Shelf cannot be accessed on foot with TAB")
		trip.walking_station = -2
		game.show_page("inventory")
		var drawer = game.field_menu._controls.pack_panel
		var media_cell := "personal_%d" % original
		check(drawer._controls.has(media_cell),"Show "+id+" in the seated TAB view")
		if drawer._controls.has(media_cell): drawer._controls[media_cell].pressed.emit()
		if drawer._controls.has(draw): drawer._controls[draw].pressed.emit()
		check(medium.place == "hand","Draw "+id+" from the shelf")
		game.show_page("")
		game.trail._receive(1,"use",original,direction)
		game.trail._physics_process(1.3)
		check(car.vehicle_state.music.format == id.get_slice("@",0) and car.vehicle_state.music.media_id==trip.RECORDS[id.get_slice("@",1).to_int()], "Insert in correct player")
		game.show_page("inventory")
		game.take_action("kit/move/%d/shelf" % original)
		game.show_page("")
		check(bag.find(original)==medium and medium.place=="shelf" and medium.secured,"Return physical copy to shelf")
		check(bag.move(medium,"hand") and bag.assign_slot(medium,4) and bag.select_slot(4),"Draw from belt")
		var key_id: String = "test-rack-"+id
		check(not Memory.leave(trip,key_id,"","","",0,id).is_empty() and not bag.find(original),"Leave medium on rack")
		check(not Memory.take(trip,key_id,"","","",1).is_empty() and bag.amount(id)==1 and bag.first(id).place=="pack","Recover original copy without duplicating media")
	trip.route_seed = 107
	trip.route = 0
	trip.walking_station = 3
	trip.current_stop_id = "station:107:0/3"
	car.on_foot = true
	var dock := Node3D.new()
	game.add_child(dock)
	dock.global_position = feet + Vector3(0,.7,-2.0)
	preload("res://scripts/station/interaction_target.gd").attach(dock,"fishing")
	check(bag.add("rod",1,"hand"),"Hold fishing rod")
	var rod := bag.first("rod")
	var aimed := (feet+Vector3.UP*1.5).direction_to(dock.global_position)
	check(Hand.plan(game,rod,feet,-aimed,true).verb != "cast", "Turn towards the jetty to cast")
	check(Hand.plan(game,rod,feet,aimed,true).verb == "cast", "Look at the fishing station")
	game.trail._receive(1,"use",rod.uid,aimed)
	game.trail._physics_process(1.5)
	check(trip.actions().has("reel_surface") and rod.durability==rod.def.durability-1,"Dock cast unlocks lure depth and spends durability")
	game.queue_free()
	await process_frame
	# Allow the audio mixer to release queued playback instances on its own thread.
	if DisplayServer.get_name()!="headless": await create_timer(.25).timeout
	print("Quick belt, hand actions and passenger transfers: %d failures" % failures)
	quit(1 if failures else 0)
