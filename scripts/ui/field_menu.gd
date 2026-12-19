extends VBoxContainer

signal tab_changed(id: String)

const Bindings := preload("res://scripts/ui/bindings.gd")
const Icons := preload("res://scripts/items/icons.gd")
const Kitchen := preload("res://scripts/items/kitchen.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const Driver := preload("res://scenes/driver/driver.tscn")
const RouteMap = preload("res://scripts/ui/route_map.gd")
const Album = preload("res://scripts/ui/photo_album.gd")
const TABS := {
	"backpack":"Рюкзак", "map":"Карта", "journal":"Дневник", "craft":"Крафт",
	"clothing":"Экипировка", "collections":"Коллекции", "pet":"Питомец"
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
var handwriting := preload("res://scripts/ui/journal_font.tres")
var selected := 0
var _belt := PackedInt32Array([0,0,0,0])
var shop_open := false
var _fullscreen := false
var _old_rect: Rect2
var _controls := {}
var _used := {}
var _label_index := 0
var _cursor := 0
var _preview
var _hold_button: Button
var _minute := -1
var _chopping := false
var _held := 0.0
const CHOP_HINT := "Нарезать · удерживайте кнопку"

func setup(owner_game: Node, initial_tab: String = "backpack") -> void:
	game = owner_game
	get_viewport().size_changed.connect(_resize)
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

func _existing(key: String) -> Control:
	_used[key] = true
	if not _controls.has(key): return null
	var control: Control = _controls[key]
	if control.get_index() != _cursor: entries.move_child(control,_cursor)
	_cursor += 1
	return control

func _register(key: String, control: Control) -> void:
	_controls[key] = control
	_used[key] = true
	entries.add_child(control)
	if control.get_index() != _cursor: entries.move_child(control,_cursor)
	_cursor += 1

func _resize() -> void:
	var size_px := get_viewport_rect().size
	if _fullscreen:
		game.card.position = Vector2(12,12)
		game.card.size = size_px - Vector2(24,24)
		scroller.custom_minimum_size.y = maxf(120,size_px.y - 218)
	else:
		scroller.custom_minimum_size.y = minf(270,size_px.y * 0.39)
	if is_instance_valid(map_view): map_view.custom_minimum_size.y = scroller.custom_minimum_size.y - 44

func _set_fullscreen(value: bool) -> void:
	if value == _fullscreen: return
	if value: _old_rect = game.card.get_rect()
	_fullscreen = value
	if not value:
		game.card.position = _old_rect.position
		game.card.size = _old_rect.size
		game.card.set_deferred("size",_old_rect.size)
	_resize()

func _exit_tree() -> void:
	if _fullscreen and is_instance_valid(game.card): _set_fullscreen(false)

func _button(caption: String, key: String, callback: Callable, parent: Control) -> Button:
	if not caption.is_empty(): caption = tr(caption)
	if parent == entries:
		var old := _existing(key) as Button
		if old:
			if old.text != caption and (not _chopping or old != _hold_button): old.text = caption
			old.tooltip_text = caption
			return old
	var button := Button.new()
	button.text = caption
	button.set_meta("focus_key", key)
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_stylebox_override("normal", game.style(Color("#375047"), 8))
	button.add_theme_stylebox_override("hover", game.style(Color("#456255"), 8))
	button.add_theme_stylebox_override("pressed", game.style(Color("#865532"), 8))
	if parent == entries:
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.tooltip_text = caption
		_register(key,button)
	else:
		parent.add_child(button)
	if callback.is_valid(): button.pressed.connect(callback)
	return button

func _text(content: String, heading := false) -> Label:
	if not content.is_empty(): content = tr(content)
	var key := "%s_label_%d" % [tab,_label_index]
	_label_index += 1
	var old := _existing(key) as Label
	if old:
		if old.text != content: old.text = content
		return old
	var label := Label.new()
	label.text = content
	if tab == "journal": label.add_theme_font_override("font",preload("res://scripts/ui/journal_font.tres"))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 23 if heading else (20 if tab == "journal" else 16))
	label.add_theme_color_override("font_color", INK if heading else MUTED)
	if heading: label.add_theme_font_override("font", handwriting)
	_register(key,label)
	return label

func select_tab(id: String) -> void:
	_cancel_chop()
	tab = id if TABS.has(id) else "backpack"
	_render()
	scroller.scroll_vertical = 0
	tab_buttons[tab].grab_focus()
	tab_changed.emit(tab)

func _begin_chop() -> void:
	if _chopping: return
	_chopping = true
	_held = 0

func _cancel_chop() -> void:
	_chopping = false
	if is_instance_valid(_hold_button): _hold_button.text = tr(CHOP_HINT)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_cancel_chop()

func _process(delta: float) -> void:
	if tab in ["craft","backpack"] and game and not game.passenger:
		var minute := floori(game.journey.elapsed*60)
		if _minute != minute:
			_minute = minute
			if tab == "backpack" or not game.journey.inventory.cooking.is_empty(): refresh()
	if not _chopping: return
	if not is_instance_valid(_hold_button) or not _hold_button.is_visible_in_tree():
		_cancel_chop()
		return
	_held += delta
	_hold_button.text = tr("Нарезаем · %d%%") % mini(100,roundi(_held*100))
	if _held >= 1.0:
		_cancel_chop()
		game.take_action("kit/chop")

func handle(event: InputEvent) -> bool:
	if tab == "craft" and is_instance_valid(_hold_button) and _hold_button.is_inside_tree() and Bindings.matches(event,"rw_use"):
		if event.is_pressed(): _begin_chop()
		else: _cancel_chop()
		return true
	var direction := 0
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		if tab == "backpack" and key >= KEY_1 and key <= KEY_4 and not Bindings.matches(event,"rw_field") and not Bindings.matches(event,"rw_menu"):
			var uid := _belt[key-KEY_1]
			if uid:
				_choose_item(uid)
				scroller.scroll_vertical = 0
				return true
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
	if restore and get_viewport().gui_get_focus_owner() != focus:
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
		b.text = ("◇ " if locked else "") + tr(TABS[id])
		b.tooltip_text = _locked_reason(id) if locked else ""

func _locked_reason(id: String) -> String:
	if id == "map": return tr("Для карты нужна бумажная карта или навигатор.")
	if game.journey.notebook_location == "shelf":
		return tr("Блокнот лежит на полке в салоне. Откройте его там или возьмите в рюкзак.")
	return tr("Чтобы читать дневник в пути, положите блокнот в рюкзак.")

func _render() -> void:
	_used.clear()
	_cursor = 0
	_label_index = 0
	if tab != "map" or not game.journey.field_access("map"): map_view = null
	_populate()
	for key in _controls.keys():
		if _used.has(key): continue
		var child: Control = _controls[key]
		entries.remove_child(child)
		child.queue_free()
		_controls.erase(key)
	_set_fullscreen(tab == "map" and game.journey.field_access("map"))

func _populate() -> void:
	_update_buttons()
	_text(TABS[tab], true)
	if tab in ["map", "journal"] and not game.journey.field_access(tab):
		_text(_locked_reason(tab))
		return
	match tab:
		"backpack":
			_backpack()
		"map":
			if game.world.prival_enabled: _button("План Привала","prival_map",game.show_page.bind("prival_map"),entries)
			map_view = _existing("view")
			if not map_view:
				map_view = RouteMap.new()
				map_view.custom_minimum_size.y = scroller.custom_minimum_size.y - 44
				_register("view",map_view)
			update_map()
		"journal":
			_text(game.remote_journal if game.passenger else game.journey.journal_text())
		"craft":
			_craft()
		"clothing":
			_wardrobe()
		"collections":
			_collections()
		"pet":
			if game.journey.pet.is_empty():
				_text("Вы пока путешествуете без спутника.")
			else:
				_text(tr(game.journey.pet) + " · " + game.journey.RoadLife.pet_status(game.journey))
				_action_buttons(game.object_actions("pet"))

func _action_buttons(choices: Dictionary) -> void:
	for id: String in choices:
		if id == "kit/chop":
			var chop := _button(CHOP_HINT,"action_kit/chop",Callable(),entries)
			if not is_instance_valid(_hold_button) or chop != _hold_button:
				_hold_button = chop
				chop.button_down.connect(_begin_chop)
				chop.button_up.connect(_cancel_chop)
				chop.mouse_exited.connect(_cancel_chop)
			continue
		var b := _button(choices[id], "action_" + id, game.take_action.bind(id), entries)
		if id.begins_with("kit/start/"):
			var recipe: String = id.get_slice("/",2)
			b.text = tr("%s · %d мин") % [game.Catalog.label(recipe),Kitchen.recipes()[recipe].minutes]

func _collections() -> void:
	var group := _existing("album")
	if not group:
		group = HFlowContainer.new()
		_register("album",group)
		for id: String in COLLECTIONS:
			var b := _button(COLLECTIONS[id], "album_" + id, _show_collection.bind(id, 0), group)
			b.toggle_mode = true
	for button in group.get_children(): button.set_pressed_no_signal(button.get_meta("focus_key") == "album_"+category)
	var pages: int = game.journey.collection_pages(category)
	sheet = clampi(sheet, 0, pages - 1)
	var titles: Array = game.journey.badges if category == "badges" else game.journey.records
	if category in ["badges","records"] and not titles.is_empty():
		var key := "%s_grid_%d_%s" % [category,sheet,str(titles)]
		if not _existing(key):
			var grid := GridContainer.new()
			grid.columns = 3
			_register(key,grid)
			var start: int = sheet * game.journey.PAGE_SIZE
			for i in range(start, mini(start + game.journey.PAGE_SIZE,titles.size())):
				var cell := VBoxContainer.new()
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				grid.add_child(cell)
				var cover := TextureRect.new()
				cover.texture = Icons.badge(game.journey.BADGES.find(titles[i])) if category == "badges" else Icons.record(game.journey.RECORDS.find(titles[i]))
				cover.custom_minimum_size.y = 72
				cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				cell.add_child(cover)
				var title := Label.new()
				title.text = tr(titles[i])
				title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				title.add_theme_color_override("font_color",INK)
				cell.add_child(title)
	else:
		_text(game.journey.collection_text(category, sheet))
	if category == "photos" and not game.passenger:
		var keys: Array = game.journey.photos.keys()
		var start: int = sheet * game.journey.PAGE_SIZE
		for i in range(start, mini(start + game.journey.PAGE_SIZE, keys.size())):
			if not _existing("photo_"+str(keys[i])): _register("photo_"+str(keys[i]),Album.preview(str(keys[i])))
	if sheet > 0: _button("Назад", "previous_%s_%d"%[category,sheet], _show_collection.bind(category, sheet - 1), entries)
	if sheet + 1 < pages: _button("Дальше", "next_%s_%d"%[category,sheet], _show_collection.bind(category, sheet + 1), entries)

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

func _choose_item(uid: int) -> void:
	selected = 0 if selected == uid else uid
	refresh()

func _item_grid(grid_key: String, occupied: PackedInt32Array, side: int) -> void:
	var bag = game.journey.inventory
	if not _existing(grid_key):
		var grid := GridContainer.new()
		grid.columns = side
		_register(grid_key,grid)
		for i in occupied.size():
			var cell := _button("","%s_cell_%d"%[grid_key,i],Callable(),grid)
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.add_theme_constant_override("icon_max_width",21)
			cell.add_theme_constant_override("h_separation",3)
			cell.add_theme_font_size_override("font_size",13)
			cell.clip_text = true
			cell.custom_minimum_size.y = 29
			cell.pressed.connect(func(): _choose_item(cell.get_meta("uid")))
	for i in occupied.size():
		var b: Button = _controls[grid_key].get_child(i)
		var stack: Stack = bag.find(occupied[i]) if occupied[i] else null
		if b.get_meta("uid",-1) != occupied[i]:
			b.set_meta("uid",occupied[i])
			b.disabled = not stack
			b.toggle_mode = stack != null
		var caption := "×%d"%stack.count if stack else ""
		if grid_key == "belt": caption = str(i+1) + (" · "+caption if stack else "")
		if b.text != caption: b.text = caption
		var icon: Texture2D = Icons.item(stack.def.group) if stack else null
		if b.icon != icon: b.icon = icon
		var summary := stack.summary() if stack else ""
		if b.tooltip_text != summary: b.tooltip_text = summary
		if b.toggle_mode: b.set_pressed_no_signal(selected == occupied[i])

func _backpack() -> void:
	var bag = game.journey.inventory
	var side: int = bag.pack_size()
	_text(tr("На себе %.1f кг  ·  в машине %.1f кг") % [bag.carried_mass(),bag.cargo_mass()])
	_item_grid("bag_%d"%side,bag.layout(side),side)
	_belt.fill(0)
	var slot := 0
	for stack: Stack in bag.stacks:
		if stack.place == "belt":
			_belt[slot] = stack.uid
			slot += 1
	if slot:
		_text(tr(bag.PLACES.belt))
		_item_grid("belt",_belt,4)
	var current: Stack = bag.find(selected)
	var available: Dictionary = game.object_actions("backpack")
	if current:
		_text(current.summary())
		for key: String in available:
			if key == "use_"+current.id or (key.begins_with("kit/") and key.get_slice("/",2).to_int() == selected):
				_button(available[key],"selected_"+key,game.take_action.bind(key),entries)
	if not current: _text("Выберите ячейку или предмет в списке.")
	for stack: Stack in bag.stacks:
		if stack.place in ["pack","hand","belt","legacy"]:
			_button(stack.summary(),"stack_%d"%stack.uid,_choose_item.bind(stack.uid),entries)
		elif bag.cabin_storage(stack.place):
			var caption: String = tr(bag.PLACES[stack.place])+" · "+stack.summary()
			_button(caption,"stack_%d"%stack.uid,_choose_item.bind(stack.uid),entries)
	_text(game.remote_pack if game.passenger else game.pack_text())
	var trip = game.journey
	_text(tr("Шины · %s · норма %.2f бар") % [tr(trip.TIRE_NAMES[trip.tire_type]),trip.vehicle_config.tire_pressure_bar],true)
	for wheel in [0,2,1,3]:
		_text(trip.wheel_status(wheel))
	for id: String in available:
		if not id.begins_with("kit/") and not id.begins_with("use_"):
			_button(available[id],"action_"+id,game.take_action.bind(id),entries)

func _toggle_shop() -> void:
	shop_open = not shop_open
	refresh()
	scroller.scroll_vertical = 0

func _craft() -> void:
	var choices: Dictionary = game.object_actions("craft")
	choices.erase("cook")
	var status := Kitchen.status(game.journey)
	if status: _text(status)
	if game.journey.inventory.carrying_fuel(): _text("Перед готовкой оставьте канистру в машине.")
	var goods := {}
	for id: String in choices.keys():
		if id.begins_with("kit/buy/"):
			goods[id] = choices[id]
			choices.erase(id)
	if goods and not status:
		_button("Вернуться к рецептам" if shop_open else "Прилавок · продукты и снаряжение","market",_toggle_shop,entries)
		if shop_open:
			_action_buttons(goods)
			return
	if choices.is_empty(): _text("Сейчас нет доступных рецептов.")
	_action_buttons(choices)
	if not status:
		_text("Книга рецептов",true)
		for id: String in Kitchen.recipes():
			var recipe: Kitchen.Recipe = Kitchen.recipes()[id]
			_text(tr("%s · %s · %d мин\n%s") % [game.Catalog.label(id),tr(Kitchen.TOOLS[recipe.utensil]),recipe.minutes,Kitchen.ingredients(recipe)])

static func mannequin(frame: SubViewportContainer) -> Node:
	frame.custom_minimum_size.y = 156
	frame.stretch = true
	var stage := SubViewport.new()
	stage.own_world_3d = true
	stage.transparent_bg = true
	frame.add_child(stage)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35,155,0)
	stage.add_child(sun)
	var camera := Camera3D.new()
	camera.position = Vector3(-0.88,1.08,-2.14)
	stage.add_child(camera)
	camera.look_at(Vector3(0,0.94,0))
	camera.fov = 49
	var actor := Driver.instantiate()
	stage.add_child(actor)
	stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	return actor

func _wardrobe() -> void:
	var bag = game.journey.inventory
	if not _existing("mannequin"):
		var frame := SubViewportContainer.new()
		_register("mannequin",frame)
		_preview = mannequin(frame)
	_preview.dress(game.journey.appearance,bag.outfit())
	_preview.stand_for_preview()
	_preview.get_viewport().render_target_update_mode = SubViewport.UPDATE_ONCE
	_text(tr("Тепло %d%% · дождь %d%% · ветер %d%%") % [100*bag.protection("warmth"),100*bag.protection("rain"),100*bag.protection("wind")])
	_text(tr("Заметность издалека %d%%") % roundi(100*bag.protection("visibility")))
	var clothing := PackedStringArray()
	for stack: Stack in bag.stacks:
		if stack.def.equip_slot: clothing.append("%s · %s" % [tr(bag.PLACES.get(stack.place,stack.place)),stack.summary()])
	_text("В рюкзаке пока нет одежды." if clothing.is_empty() else "\n".join(clothing))
	_action_buttons(game.object_actions("clothing"))
