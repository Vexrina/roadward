extends "res://tests/camp_drive.gd"

func send_key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	game._input(event)

func tap(code: Key) -> void:
	send_key(code,true)
	send_key(code,false)

func journal_shows(fragment: String) -> bool:
	var labels: Array = game.field_menu.entries.find_children("*","Label",true,false)
	return labels.any(func(label: Label): return label.is_visible_in_tree() and label.text.contains(fragment))

func radial_action(id: String) -> bool:
	var available: Array = game.resolve_interaction().get("actions",[])
	var index := available.find_custom(func(a): return a.id == id)
	if not require(index >= 0, "Offered action %s among %s" % [id,available]): return false
	send_key(KEY_E,true)
	game.interaction._process(0.35)
	var wheel = game.interaction.menu
	if not require(wheel.visible,"Radial menu for %s" % id): return false
	while index >= wheel.page_start(wheel.page+1):
		var scroll := InputEventMouseButton.new()
		scroll.button_index = MOUSE_BUTTON_WHEEL_DOWN
		scroll.pressed = true
		game._input(scroll)
	var angle: float = (index-wheel.page_start(wheel.page)+0.5)*TAU/wheel.count()-PI/2
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2.from_angle(angle)*110
	motion.position = wheel.size / 2 + motion.relative
	game._input(motion)
	if not require(wheel.chosen_id()==id,"Mouse highlights %s" % id): return false
	await process_frame
	send_key(KEY_E,false)
	return true

func open_shelf() -> bool:
	if not car.cockpit:
		var view := InputEventKey.new()
		view.physical_keycode = KEY_V
		view.pressed = true
		car._unhandled_input(view)
	aim(game.cabin_items.notebook.global_position)
	var ctx: Dictionary = game.resolve_interaction()
	if not require(not ctx.is_empty() and ctx.actions[0].id=="open_notebook","Aim at physical notebook"): return false
	press_e()
	return require(game.page=="shelf" and not car.on_foot,"E opens shelf notebook in seat")

func scenario() -> void:
	press_e()
	if not require(car.on_foot, "Exit the parked wagon"): return
	await approach_traveler()
	press_e()
	if not require(game.page=="dialogue","Speak to Vera"): return
	game.choose_reply("talk")
	game.choose_reply("leave")
	if not require(game.journey.destination>=0,"Vera's errand recorded"): return
	var record: String = game.journey.REQUESTS[0]
	await walk_to(Vector3(6,0,6.8))
	aim(person_center("noticeboard",Vector3(8,1.65,6.8))+Vector3.LEFT*0.36)
	if not await radial_action("take_paper_map"): return
	if not await radial_action("take_notebook"): return
	tap(KEY_TAB)
	if not require(game.page=="field","TAB opens field menu"): return
	game.field_menu.tab_buttons.journal.pressed.emit()
	if not require(journal_shows(record),"Errand in field journal"): return
	game.field_menu.tab_buttons.map.pressed.emit()
	if not require(is_instance_valid(game.field_menu.map_view),"Map from paper item"): return
	await process_frame
	tap(KEY_TAB)
	await walk_to(Vector3(6,0,0))
	await walk_to(Vector3(10.7,0,0))
	await walk_to(Vector3(10.7,0,1.7))
	aim(Vector3(12.37,1.55,1.7))
	if not await radial_action("buy_navigator"): return
	await walk_to(Vector3(6,0,1.7))
	await walk_to(Vector3(5,0,3))
	await board()
	if not await radial_action("mount_navigator"): return
	if not await radial_action("shelve_notebook"): return
	if not require(not car.on_foot and game.journey.notebook_location=="shelf","Shelve without exiting wagon"): return
	if not open_shelf(): return
	if not require(game.body.find_child("JournalEntry",true,false).text.contains(record),"Shelf shows the same errand"): return
	tap(KEY_ESCAPE)
	aim(game.cabin_items.navigator.global_position)
	press_e()
	if not require(game.page=="navigator","E opens the mounted navigator"): return
	await process_frame
	if not require(game.card.size.x>=root.get_visible_rect().size.x-25,"Dashboard map fills viewport"): return
	for id in ["nav_junctions","nav_marks","nav_course"]:
		var caption: String = game.journey.field_actions("navigator")[id]
		var buttons: Array = game.body.find_children("*","Button",true,false)
		var choice := buttons.find_custom(func(b): return b.text == caption)
		if not require(choice >= 0,"Navigator mode button "+id): return
		buttons[choice].pressed.emit()
		if not require(game.route_map._navigation == id.trim_prefix("nav_"),"Map shows selected mode"): return
	tap(KEY_ESCAPE)
	await drive_to(70,true)
	game.save_trip()
	game.journey = Trip.new()
	game.restore_trip()
	if not require(game.journey.paper_map and game.journey.explored_edges.has(game.journey.segment_id),"Paper map remembers driven road"): return
	if not open_shelf(): return
	if not require(game.body.find_child("JournalEntry",true,false).text.contains(record),"Journal restored after driving and reload"): return
	tap(KEY_TAB)
	game.field_menu.tab_buttons.journal.pressed.emit()
	if not require(journal_shows("полке") and not journal_shows(record),"Field journal explains shelf access"): return
	game.field_menu.tab_buttons.map.pressed.emit()
	if not require(is_instance_valid(game.field_menu.map_view),"Map still accessible after reload"): return
	await process_frame
	if DisplayServer.get_name() != "headless":
		var frame := root.get_texture().get_image()
		require(frame != null and not frame.is_empty(),"Field map renders in main viewport")
	tap(KEY_TAB)
	print("Field trip: exit, Vera, noticeboard radial actions, TAB, shelf E, driving, save/load, map and journal. Display ",DisplayServer.get_name())
