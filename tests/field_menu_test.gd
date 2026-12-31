extends SceneTree

const Game = preload("res://scenes/main.tscn")
const FieldMenu = preload("res://scripts/ui/field_menu.gd")
class TestJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH, _background := false) -> bool:
		return true

var failures := 0

func _init() -> void:
	call_deferred("_run")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func contents(menu) -> String:
	var lines := PackedStringArray()
	for label: Label in menu.entries.find_children("*","Label",true,false):
		lines.append(label.text)
	return "\n".join(lines)

func _run() -> void:
	var game = Game.instantiate()
	game.journey = TestJourney.new()
	root.add_child(game)
	game.show_page("")
	game.card.show()
	var menu = FieldMenu.new()
	game.body.add_child(menu)
	menu.setup(game)
	var trip = game.journey
	expect(menu.tab_buttons.size() == 7, "Seven field tabs")
	var grid: GridContainer = menu.entries.find_children("*","GridContainer",true,false)[0]
	var cell: Button = grid.get_child(0)
	var first: int = cell.get_meta("uid")
	cell.pressed.emit()
	expect(menu.selected == first,"Select by grid cell")
	trip.inventory.move(trip.inventory.find(first),"belt")
	menu.refresh()
	expect(cell.is_inside_tree() and cell.get_meta("uid") != first,"Update existing grid in place")
	cell.pressed.emit()
	expect(menu.selected == cell.get_meta("uid"),"Refreshed cell selects its new item")
	var shortcut := InputEventKey.new()
	shortcut.physical_keycode = KEY_1
	shortcut.pressed = true
	expect(menu.handle(shortcut) and menu.selected == first,"Select belt item by number")
	shortcut.physical_keycode = KEY_4
	expect(not menu.handle(shortcut) and menu.selected == first,"Ignore empty belt slot")
	trip.inventory.move(trip.inventory.find(first),"pack")
	menu.tab_buttons.map.pressed.emit()
	expect(menu.map_view == null and contents(menu).contains("навигатор"), "Locked map explains required item")
	trip.paper_map = true
	trip.explored_edges = {"approach":true}
	menu.refresh()
	expect(menu.map_view != null and menu.map_view.shows_road("approach") and not menu.map_view.shows_road("camp"), "Paper map filters unknown roads")
	trip.navigator_location = "dashboard"
	trip.navigator_mode = "junctions"
	menu.refresh()
	expect(menu.map_view._navigation == "junctions" and menu.map_view.shows_road("camp"), "Navigator map switches projection")
	trip.paper_map = false
	trip.navigator_location = "missing"
	menu.update_map()
	expect(menu.map_view == null, "Map closes immediately if access is revoked")
	var bumper := InputEventJoypadButton.new()
	bumper.button_index = JOY_BUTTON_RIGHT_SHOULDER
	bumper.pressed = true
	expect(menu.handle(bumper) and menu.tab == "journal", "Synthetic bumper selects next tab")
	trip.notebook_location = "pack"
	menu.refresh()
	expect(contents(menu).contains(trip.journal_text()), "Notebook reads trip entries")
	trip.notebook_location = "shelf"
	menu.refresh()
	expect(contents(menu).contains("полке") and not contents(menu).contains(trip.journal_text()), "Shelf notebook closes field journal")
	var arrow := InputEventKey.new()
	arrow.physical_keycode = KEY_RIGHT
	arrow.pressed = true
	expect(menu.handle(arrow) and menu.tab == "craft", "Keyboard selects craft tab")
	var recipe_buttons: Array = menu.entries.find_children("*","Button",true,false)
	expect(not recipe_buttons.is_empty(), "Craft recipes use available journey actions")
	if not recipe_buttons.is_empty():
		recipe_buttons[0].grab_focus()
		var key: String = recipe_buttons[0].get_meta("focus_key")
		menu.refresh()
		expect(root.gui_get_focus_owner().get_meta("focus_key") == key, "Recipe focus survives refresh")
	menu.select_tab("collections")
	trip.records = ["Тестовая пластинка"]
	menu.refresh()
	expect(contents(menu).contains("Тестовая пластинка"), "Album uses journey collection")
	menu.select_tab("clothing")
	expect(contents(menu).contains("пока нет"), "Clothing empty state")
	trip.found_items = {"poncho":1}
	menu.refresh()
	expect(contents(menu).contains("Дождевик × 1"), "Owned clothing in wardrobe")
	menu.select_tab("pet")
	expect(contents(menu).contains("без спутника"), "Pet empty state")
	trip.pet = "Лиса"
	menu.refresh()
	expect(contents(menu).contains("Лиса"), "Pet status from trip")
	game.playing = true
	game.show_page("")
	var toggle := InputEventKey.new()
	toggle.physical_keycode = KEY_TAB
	for id: String in FieldMenu.TABS:
		toggle.pressed = true
		game._input(toggle)
		toggle.pressed = false
		game._input(toggle)
		expect(game.page == "field", "TAB opens field menu")
		game.field_menu.select_tab(id)
		toggle.pressed = true
		game._input(toggle)
		toggle.pressed = false
		game._input(toggle)
		expect(game.page.is_empty(), "TAB closes tab " + id)
	game.show_page("journal")
	expect(game.field_menu.tab == "journal" and contents(game.field_menu).contains("полке"), "Journal shortcut applies shelf lock")
	game.show_page("map")
	expect(game.field_menu.tab == "map" and game.field_menu.map_view == null, "Map shortcut applies missing-item lock")
	game.field_menu.select_tab("craft")
	game.take_action("kit/start/meals")
	expect(trip.inventory.cooking.is_empty(),"Cannot start a new recipe in TAB")
	# A 0.6 pot may still be open when the player loads their trip.
	expect(trip.perform_field_action("craft","kit/start/meals"),"Stage a legacy portion")
	game.field_menu.refresh()
	var chop: Button = game.field_menu._hold_button
	expect(chop != null,"Chop a prepared portion")
	if chop:
		chop.pressed.emit()
		expect(trip.inventory.cooking.phase == "raw","Click cannot bypass chopping")
		chop.button_down.emit()
		game.field_menu._process(0.5)
		chop.button_up.emit()
		expect(trip.inventory.cooking.phase == "raw","Interrupted chopping")
		var use := InputEventKey.new()
		use.physical_keycode = KEY_E
		use.pressed = true
		game._input(use)
		game.field_menu._process(1.05)
		use.pressed = false
		game._input(use)
		expect(trip.inventory.cooking.phase == "cut","Hold the interaction key to finish chopping")
	trip.paper_map = true
	await process_frame
	await process_frame
	var card_size: Vector2 = game.card.size
	game.field_menu.select_tab("map")
	await process_frame
	expect(game.card.size.x > card_size.x,"Expanded map")
	game.field_menu.select_tab("backpack")
	await process_frame
	await process_frame
	expect(game.card.size == card_size,"Restore field menu bounds after viewing the map")
	for id in ["coffee_cup","water","milk_coffee","juice","herbal_tea"]:
		if not trip.inventory.first(id): trip.inventory.add(id)
		game.show_page("inventory")
		var item = trip.inventory.first(id)
		var stock: int = trip.inventory.amount(id)
		game.take_action("kit/consume/%d"%item.uid)
		expect(game.page == "field" and trip.inventory.amount(id)==stock,"No consumption through the bag for "+id)
		game.show_page("")
		if item.belt_slot != 0: expect(trip.inventory.assign_slot(item,0),"Place "+id+" in quick slot")
		var draw := InputEventKey.new()
		draw.physical_keycode = KEY_1
		draw.pressed = true
		game._input(draw)
		var use_drink := InputEventMouseButton.new()
		use_drink.button_index = MOUSE_BUTTON_LEFT
		use_drink.pressed = true
		game._input(use_drink)
		game.car._update_camera(.1,false)
		var mug: bool = id in ["coffee_cup","milk_coffee","herbal_tea"]
		var driver = game.car.driver
		expect(driver.tools.mug.visible == mug and driver.bottle.visible != mug,"Switch mug and bottle for "+id)
		game.trail._physics_process(2)
		expect(trip.inventory.amount(id)==stock-1,"Consume exactly one "+id)
	game.queue_free()
	await process_frame
	print("Field menu checks: ", failures, " failures")
	quit(1 if failures else 0)
