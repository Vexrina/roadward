extends VBoxContainer
## Personal inventory. The grid and belt only hold stack UIDs. The host resolves
## every move against the live inventory, including drag-and-drop operations.

const Stack := preload("res://scripts/items/item_stack.gd")
const Icons := preload("res://scripts/items/icons.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const GROUPS := {
	"Все вещи": [], "Еда": ["food","ingredient"], "Вода": ["drink"],
	"Инструменты": ["tool"], "Материалы": ["material","part"],
	"Одежда": ["clothes"], "Прочее": ["keepsake","music","container","furniture","badge"]
}
const GREEN := Color("#31524c")
const LIGHT := Color("#647d6c")
const ACCENT := Color("#97522b")
const INK := Color("#372e23")
const DESC := {
	"sponge":"Нацельтесь на кузов. Для мойки понадобятся ведро и вода.",
	"hose":"Мойка кузова или слив бензина. У фургона возьмите канистру в руки, шланг в руку или на пояс и нажмите ЛКМ или RT.",
	"rod":"Забросьте у берега. На мостках прислушайтесь к подсказке о глубине.",
	"wrench":"Подойдите к открытому капоту с запчастью для обслуживания.",
	"ratchet":"Подойдите к открытому капоту с запчастью для обслуживания.",
	"scrap":"Возьмите в руку пассатижи, напильник, шило или отвёртки и нажмите ЛКМ или RT, чтобы собрать запчасть.",
	"parts":"Запчасть расходуется при обслуживании машины."
}

var menu
var game
var search := LineEdit.new()
var filter := OptionButton.new()
var order := OptionButton.new()
var weight := Label.new()
var grid := GridContainer.new()
var belt := GridContainer.new()
var header := Label.new()
var detail := Label.new()
var description := Label.new()
var actions := VBoxContainer.new()
var external := GridContainer.new()
var extra_header := Label.new()
var _controls := {}
var _confirm := ""
var _choices := {}
var _side := 0

func setup(field: Control) -> void:
	menu = field
	game = menu.game
	add_theme_constant_override("separation", 9)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	search.placeholder_text = tr("Найти в рюкзаке")
	search.clear_button_enabled = true
	search.size_flags_horizontal = SIZE_EXPAND_FILL
	search.add_theme_stylebox_override("normal", game.style(Color("#fffae9"), 8))
	search.add_theme_color_override("font_color", INK)
	search.add_theme_color_override("font_placeholder_color", Color("#7d6a53"))
	search.add_theme_color_override("caret_color", INK)
	toolbar.add_child(search)
	search.text_changed.connect(_filter)
	for id in GROUPS: filter.add_item(tr(id))
	for label in ["По ячейкам","По названию","По массе","По свежести"]: order.add_item(tr(label))
	for button in [filter, order]:
		button.add_theme_stylebox_override("normal", game.style(GREEN, 8))
		button.add_theme_stylebox_override("hover", game.style(LIGHT, 8))
		button.add_theme_font_size_override("font_size", 15)
		toolbar.add_child(button)
		button.item_selected.connect(_filter)
	_label(weight, self, 15)
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", 16)
	add_child(halves)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.24
	halves.add_child(left)
	left.add_child(grid)
	_label(Label.new(),left,15).text = tr("Пояс · перетащите вещь в ячейку")
	left.add_child(belt)
	belt.columns = Stack.BELT_SIZE
	for i in Stack.BELT_SIZE: _cell(belt, i)
	var sheet := PanelContainer.new()
	sheet.add_theme_stylebox_override("panel",game.style(Color("#f7edd6"),12))
	sheet.size_flags_horizontal = SIZE_EXPAND_FILL
	halves.add_child(sheet)
	var right := VBoxContainer.new()
	sheet.add_child(right)
	_label(header,right,19)
	_label(detail,right,15)
	_label(description,right,15)
	description.add_theme_color_override("font_color", Color("#775335"))
	right.add_child(actions)
	_label(extra_header,self,15)
	extra_header.text = tr("В руках и в машине")
	external.columns = 2
	add_child(external)

func _label(control: Label, parent: Control, pixels: int) -> Label:
	control.add_theme_font_size_override("font_size",pixels)
	control.add_theme_color_override("font_color",INK)
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(control)
	return control

func _filter(_value: Variant) -> void:
	_update_grid()

func _cell(parent: GridContainer, index: int) -> Button:
	var button := Button.new()
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size.y = 42
	button.toggle_mode = true
	button.add_theme_constant_override("icon_max_width", 26)
	button.add_theme_constant_override("h_separation", 3)
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_stylebox_override("normal", game.style(GREEN, 4))
	button.add_theme_stylebox_override("hover", game.style(LIGHT, 4))
	button.add_theme_stylebox_override("pressed", game.style(ACCENT, 4))
	button.add_theme_stylebox_override("hover_pressed", game.style(ACCENT.lightened(0.1), 4))
	button.add_theme_stylebox_override("disabled", game.style(Color("#cbbd9f"), 4))
	button.add_theme_color_override("font_disabled_color", Color("#655b48"))
	var slot := index if parent == belt else -1
	button.set_meta("focus_key", "%s_%d" % [parent.name,index])
	button.set_meta("uid", 0)
	button.set_drag_forwarding(_drag.bind(button), _can_drop.bind(slot), _drop.bind(slot))
	button.pressed.connect(_pick.bind(button, slot))
	parent.add_child(button)
	return button

func _pick(cell: Button, slot: int) -> void:
	_confirm = ""
	var uid: int = cell.get_meta("uid")
	if not uid and slot >= 0 and menu.selected:
		var id := "kit/slot/%d/%d" % [menu.selected, slot]
		if _choices.has(id): game.take_action(id)
		cell.set_pressed_no_signal(false)
	elif uid: menu._choose_item(uid)

func _drag(_at: Vector2, cell: Button) -> Variant:
	var uid: int = cell.get_meta("uid")
	var stack: Stack = game.journey.inventory.find(uid)
	if not stack: return null
	var preview := Button.new()
	preview.text = Catalog.label(stack.id)
	preview.modulate.a = 0.88
	preview.add_theme_stylebox_override("normal", game.style(GREEN, 9))
	cell.set_drag_preview(preview)
	return {"uid":uid,"revision":game.journey.inventory.revision}

func _drop_key(data: Dictionary, slot: int) -> String:
	return "kit/slot/%d/%d" % [data.uid,slot] if slot >= 0 else "kit/move/%d/pack" % data.uid

func _can_drop(_at: Vector2, data: Variant, slot: int) -> bool:
	if not data is Dictionary or not data.get("uid") is int: return false
	if data.get("revision") != game.journey.inventory.revision: return false
	return _choices.has(_drop_key(data,slot))

func _drop(at: Vector2, data: Variant, slot: int) -> void:
	if not _can_drop(at,data,slot): return
	menu.selected = data.uid
	game.take_action(_drop_key(data,slot))

func _update_grid() -> void:
	var bag = game.journey.inventory
	var side: int = bag.pack_size()
	if side != _side:
		_side = side
		grid.columns = side
		for cell in grid.get_children(): cell.free()
		for i in side * side: _cell(grid, i)
	var allowed: Array = GROUPS.values()[filter.selected]
	var query := search.text.strip_edges()
	var view: Array[Stack] = bag.stacks.filter(func(s: Stack) -> bool:
		return (s.place == "pack" and (allowed.is_empty() or s.def.group in allowed)
			and (query.is_empty() or Catalog.label(s.id).findn(query) >= 0)))
	match order.selected:
		1: view.sort_custom(func(a,b): return Catalog.label(a.id).naturalnocasecmp_to(Catalog.label(b.id)) < 0)
		2: view.sort_custom(func(a,b): return a.mass() > b.mass())
		3: view.sort_custom(func(a,b): return a.freshness < b.freshness)
	var cells: PackedInt32Array = bag._place_items(side,view)
	if cells.is_empty():
		# Sorted rectangles may not fit. Keep the physical layout in that case.
		cells = bag.layout(side)
		for i in cells.size():
			if bag.find(cells[i]) not in view: cells[i] = 0
	_update_cells(grid, cells)
	menu._belt = bag.belt_slots()
	_update_cells(belt, menu._belt)

func _update_cells(parent: GridContainer, cells: PackedInt32Array) -> void:
	var multiple := {}
	for index in cells.size():
		var cell: Button = parent.get_child(index)
		var uid := cells[index]
		var stack: Stack = game.journey.inventory.find(uid) if uid else null
		var caption := ""
		var icon: Texture2D
		if stack and not multiple.has(uid):
			multiple[uid] = true
			icon = Icons.for_stack(stack)
			if stack.count > 1: caption = "×%d" % stack.count
		elif stack: caption = "·"
		if parent == belt:
			caption = str(index+1)
			if stack and stack.place == "hand": caption += " ✓"
		var tip := stack.summary() if stack else ""
		if cell.get_meta("uid") != uid: cell.set_meta("uid",uid)
		if cell.text != caption: cell.text = caption
		if cell.tooltip_text != tip: cell.tooltip_text = tip
		if cell.icon != icon: cell.icon = icon
		cell.disabled = not stack and (parent != belt or not _choices.has("kit/slot/%d/%d" % [menu.selected,index]))
		cell.set_pressed_no_signal(uid != 0 and uid == menu.selected)

func _explain(stack: Stack) -> String:
	if stack.freshness <= 0.0: return tr("Испорчено. Можно выбросить или отправить в компост.")
	if DESC.has(stack.id): return tr(DESC[stack.id])
	var use := stack.def.use
	if use.get("action") in ["eat","drink"]:
		var effects := PackedStringArray()
		if use.get("satiety",0): effects.append(tr("Сытость +%d") % use.satiety)
		if use.get("hydration",0): effects.append(tr("Вода +%d") % use.hydration)
		if use.get("mood",0): effects.append(tr("Настроение +%d") % use.mood)
		return " · ".join(effects) + "\n" + tr("Возьмите в руку и нажмите ЛКМ или RT.")
	if stack.def.group == "ingredient": return tr("Ингредиент. Выберите рецепт у плиты, костра или столешницы.")
	if stack.def.group == "clothes": return tr("Примерьте вещь на вкладке «Одежда».")
	if stack.def.group == "music":
		if stack.place == "shelf": return tr("Возьмите запись с полки в остановленной машине. К плееру можно обратиться и через E в салоне.")
		return tr("В салоне нажмите ЛКМ с записью в руке. На стоянке можно вернуть её на полку.")
	return Catalog.purpose(stack.id)

func _action(id: String) -> void:
	if id.get_slice("/",1) in ["discard","salvage"] and _confirm != id:
		_confirm = id
		refresh()
		return
	_confirm = ""
	game.take_action(id)

func _sync_buttons(parent: Control, visible_buttons: Dictionary) -> void:
	for existing in parent.get_children():
		var key: String = existing.get_meta("focus_key")
		if not visible_buttons.has(key):
			parent.remove_child(existing)
			existing.queue_free()
			_controls.erase(key)
	for key: String in visible_buttons:
		var button: Button = _controls.get(key)
		var caption: String = visible_buttons[key]
		if not button:
			var uid := key.get_slice("_",1).to_int()
			var callback: Callable = _action.bind(key) if parent == actions else menu._choose_item.bind(uid)
			button = menu._button(caption,key,callback,parent)
			button.size_flags_horizontal = SIZE_EXPAND_FILL
			button.clip_text = true
			button.custom_minimum_size.y = 31
			if parent == external:
				button.set_meta("uid",uid)
				button.add_theme_font_size_override("font_size", 14)
				button.add_theme_constant_override("icon_max_width", 22)
				button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				button.set_drag_forwarding(_drag.bind(button),Callable(),Callable())
			_controls[key] = button
		if button.text != caption: button.text = caption
		button.tooltip_text = _choices.get(key,caption)
		if parent == external:
			var stack: Stack = game.journey.inventory.find(button.get_meta("uid"))
			if stack:
				button.tooltip_text = stack.summary()
				button.icon = Icons.for_stack(stack)

func refresh() -> void:
	var bag = game.journey.inventory
	_choices = game.object_actions("backpack")
	var item: Stack = bag.find(menu.selected)
	if not item: menu.selected = 0
	_update_grid()
	var mass: float = bag.carried_mass()
	weight.text = tr("На себе %.1f / 28 кг   ·   Багаж %.1f кг") % [mass,bag.cargo_mass()]
	if not bag.can_run(): weight.text += tr("   ·   Перегруз, только шагом")
	weight.add_theme_color_override("font_color", INK if bag.can_run() else ACCENT)
	var buttons := {}
	if item:
		header.text = Catalog.label(item.id)
		detail.text = item.summary().trim_prefix(header.text).strip_edges()
		detail.text += "\n" + tr(bag.PLACES.get(item.place,item.place)) + "   ·   %d×%d" % [item.def.volume.x,item.def.volume.y]
		description.text = _explain(item)
		for key: String in _choices:
			if not key.begins_with("kit/") or key.get_slice("/",2).to_int() != item.uid: continue
			var verb := key.get_slice("/",1)
			if verb in ["consume","feed","slot"]: continue
			var caption: String = _choices[key].get_slice(" · ",0)
			if verb == "move":
				var target := key.get_slice("/",3)
				caption = tr({"belt":"На пояс","hand":"В руки","pack":"В рюкзак","shelf":"На полку"}.get(target,caption))
			if _confirm == key: caption += tr(" · подтвердить")
			buttons[key] = caption
	else:
		header.text = tr("Под рукой")
		detail.text = tr("Выберите вещь в сетке. Перетащите её на пояс или в рюкзак.")
		description.text = tr("1–6, колесо мыши или крестовина выбирают предмет. Повторное нажатие убирает его.")
	_sync_buttons(actions,buttons)
	var extras := {}
	for stack: Stack in bag.stacks:
		if stack.place in ["hand","legacy"] or (game.journey.walking_station == -2 and bag.cabin_storage(stack.place)):
			var name_text := Catalog.label(stack.id) if Catalog.is_media(stack.id) else stack.summary()
			extras["personal_%d"%stack.uid] = tr(bag.PLACES[stack.place])+" · "+name_text
	_sync_buttons(external,extras)
	extra_header.visible = not extras.is_empty()
	external.visible = extra_header.visible
