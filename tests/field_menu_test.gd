extends SceneTree

const Game = preload("res://scenes/main.tscn")
const FieldMenu = preload("res://scripts/ui/field_menu.gd")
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
	root.add_child(game)
	game.show_page("")
	game.card.show()
	var menu = FieldMenu.new()
	game.body.add_child(menu)
	menu.setup(game)
	var trip = game.journey
	expect(menu.tab_buttons.size() == 7, "Seven field tabs")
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
	game.queue_free()
	await process_frame
	print("Field menu checks: ", failures, " failures")
	quit(1 if failures else 0)
