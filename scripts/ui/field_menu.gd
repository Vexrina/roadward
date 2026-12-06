extends VBoxContainer

signal tab_changed(id: String)

const RouteMap = preload("res://scripts/ui/route_map.gd")
const Album = preload("res://scripts/ui/photo_album.gd")
const TABS := {
	"backpack":"Рюкзак", "map":"Карта", "journal":"Дневник", "craft":"Крафт",
	"clothing":"Одежда и навыки", "collections":"Коллекции", "pet":"Питомец"
}
const COLLECTIONS := {"records":"Музыкальные записи", "badges":"Значки", "memories":"Воспоминания", "photos":"Фотографии"}
const INK := Color("#372e23")
const MUTED := Color("#66513b")
const PAPER := Color("#e8dcc1")

var game
var tab := "backpack"
var category := "records"
var sheet := 0
var map_view
var entries := VBoxContainer.new()
var navigation := HFlowContainer.new()
var tab_buttons := {}
var scroller := ScrollContainer.new()
var handwriting := SystemFont.new()

func setup(owner_game: Node, initial_tab: String = "backpack") -> void:
	game = owner_game
	handwriting.font_names = PackedStringArray(["Segoe Print", "Comic Sans MS", "Georgia"])
	add_theme_constant_override("separation", 8)
	navigation.add_theme_constant_override("h_separation", 4)
	navigation.add_theme_constant_override("v_separation", 4)
	add_child(navigation)
	for id: String in TABS:
		var b := _button(TABS[id], "tab_" + id, select_tab.bind(id), navigation)
		b.toggle_mode = true
		tab_buttons[id] = b
	var paper := PanelContainer.new()
	paper.add_theme_stylebox_override("panel", game.style(PAPER, 12))
	add_child(paper)
	paper.add_child(scroller)
	scroller.follow_focus = true
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.custom_minimum_size.y = minf(270.0, get_viewport_rect().size.y * 0.39)
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entries.add_theme_constant_override("separation", 7)
	scroller.add_child(entries)
	_button("Вернуться в дорогу", "close", game.show_page.bind(""), self)
	select_tab(initial_tab)

func _button(caption: String, key: String, callback: Callable, parent: Control) -> Button:
	var button := Button.new()
	button.text = caption
	button.set_meta("focus_key", key)
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_stylebox_override("normal", game.style(Color("#375047"), 8))
	button.add_theme_stylebox_override("hover", game.style(Color("#456255"), 8))
	button.add_theme_stylebox_override("pressed", game.style(Color("#865532"), 8))
	parent.add_child(button)
	button.pressed.connect(callback)
	return button

func _text(content: String, heading := false) -> Label:
	var label := Label.new()
	label.text = content
	if tab == "journal": label.add_theme_font_override("font",preload("res://scripts/ui/journal_font.tres"))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 23 if heading else 16)
	label.add_theme_color_override("font_color", INK if heading else MUTED)
	if heading: label.add_theme_font_override("font", handwriting)
	entries.add_child(label)
	return label

func select_tab(id: String) -> void:
	tab = id if TABS.has(id) else "backpack"
	_render()
	scroller.scroll_vertical = 0
	tab_buttons[tab].grab_focus()
	tab_changed.emit(tab)

func handle(event: InputEvent) -> bool:
	var direction := 0
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		if key == KEY_LEFT: direction = -1
		if key == KEY_RIGHT: direction = 1
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER: direction = -1
		if event.button_index == JOY_BUTTON_RIGHT_SHOULDER: direction = 1
	if direction == 0: return false
	var keys := TABS.keys()
	select_tab(keys[posmod(keys.find(tab) + direction, keys.size())])
	return true

func refresh() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var restore := focus != null and is_ancestor_of(focus)
	var focus_key := str(focus.get_meta("focus_key", "")) if restore else ""
	var scroll := scroller.scroll_vertical
	var has_map := is_instance_valid(map_view)
	if tab == "map" and has_map and game.journey.field_access("map"):
		_update_buttons()
		update_map()
		return
	_render()
	scroller.scroll_vertical = scroll
	if restore:
		for control in find_children("*", "Button", true, false):
			if control.get_meta("focus_key", "") == focus_key:
				control.grab_focus()
				return
		tab_buttons[tab].grab_focus()

func _update_buttons() -> void:
	for id: String in TABS:
		var b: Button = tab_buttons[id]
		b.set_pressed_no_signal(id == tab)
		var locked: bool = id in ["map","journal"] and not game.journey.field_access(id)
		b.text = ("◇ " if locked else "") + str(TABS[id])
		b.tooltip_text = _locked_reason(id) if locked else ""

func _locked_reason(id: String) -> String:
	if id == "map": return "Для карты нужна бумажная карта или навигатор."
	if game.journey.notebook_location == "shelf":
		return "Блокнот лежит на полке в салоне. Откройте его там или возьмите в рюкзак."
	return "Чтобы читать дневник в пути, положите блокнот в рюкзак."

func _render() -> void:
	for child in entries.get_children():
		entries.remove_child(child)
		child.queue_free()
	map_view = null
	_update_buttons()
	_text(TABS[tab], true)
	if tab in ["map", "journal"] and not game.journey.field_access(tab):
		_text(_locked_reason(tab))
		return
	match tab:
		"backpack":
			_text(game.remote_pack if game.passenger else game.pack_text())
			_action_buttons(game.object_actions("backpack"))
		"map":
			if game.world.prival_enabled: _button("План Привала","prival_map",game.show_page.bind("prival_map"),entries)
			map_view = RouteMap.new()
			map_view.custom_minimum_size.y = scroller.custom_minimum_size.y - 44
			entries.add_child(map_view)
			update_map()
		"journal":
			_text(game.remote_journal if game.passenger else game.journey.journal_text())
		"craft":
			var choices: Dictionary = game.object_actions("craft")
			if choices.is_empty(): _text("Сейчас нет доступных рецептов.")
			_action_buttons(choices)
		"clothing":
			var clothing := PackedStringArray()
			for id: String in game.journey.found_items:
				if game.Catalog.ITEMS[game.Catalog.base(id)][1] == "clothes":
					clothing.append("%s × %d" % [game.Catalog.label(id),game.journey.found_items[id]])
			clothing.sort()
			_text("В рюкзаке пока нет одежды." if clothing.is_empty() else "\n".join(clothing))
		"collections":
			_collections()
		"pet":
			if game.journey.pet.is_empty():
				_text("Вы пока путешествуете без спутника.")
			else:
				_text("%s · Запас сил %d%%" % [game.journey.pet, roundi(game.journey.pet_energy)])
				_action_buttons(game.object_actions("pet"))

func _action_buttons(choices: Dictionary) -> void:
	for id: String in choices:
		_button(choices[id], "action_" + id, game.take_action.bind(id), entries)

func _collections() -> void:
	var group := HFlowContainer.new()
	entries.add_child(group)
	for id: String in COLLECTIONS:
		var b := _button(COLLECTIONS[id], "album_" + id, _show_collection.bind(id, 0), group)
		b.toggle_mode = true
		b.set_pressed_no_signal(category == id)
	var pages: int = game.journey.collection_pages(category)
	sheet = clampi(sheet, 0, pages - 1)
	_text(game.journey.collection_text(category, sheet))
	if category == "photos" and not game.passenger:
		var keys: Array = game.journey.photos.keys()
		var start: int = sheet * game.journey.PAGE_SIZE
		for i in range(start, mini(start + game.journey.PAGE_SIZE, keys.size())):
			entries.add_child(Album.preview(str(keys[i])))
	if sheet > 0: _button("Назад", "previous", _show_collection.bind(category, sheet - 1), entries)
	if sheet + 1 < pages: _button("Дальше", "next", _show_collection.bind(category, sheet + 1), entries)

func _show_collection(id: String, page_index: int) -> void:
	category = id
	sheet = page_index
	refresh()

func update_map() -> void:
	if not is_instance_valid(map_view): return
	if not game.journey.field_access("map"):
		refresh()
		return
	var trip = game.journey
	if trip.navigator_location == "missing":
		map_view.set_paper(trip.explored_edges)
	else:
		map_view.set_navigation(trip.navigator_mode)
	map_view.branch = game.remote_route if game.passenger else trip.route
	map_view.destination = trip.destination
	var edge: String = game.remote_segment if game.passenger else trip.segment_id
	var visits: Dictionary = game.remote_visits if game.passenger else trip.stop_visits
	var known: bool = game.remote_camp_known if game.passenger else trip.camp_stories.has(game.world.camp_id())
	map_view.set_route(game.world.graph, game.car.global_position, game.car.rotation.y, edge, visits, known)
