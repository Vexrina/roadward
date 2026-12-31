extends Control
## Draft edits are local until the user presses Done. Closing with Escape
## cannot change the car or identity used by the next multiplayer session.
const Appearance := preload("res://scripts/driver/appearance.gd")
const Preview := preload("res://scripts/ui/appearance_preview.gd")
const Option := preload("res://scripts/ui/appearance_option.gd")
const Vehicles := preload("res://scripts/vehicle/vehicle_config.gd")
const INK := Color("#192f2b")
const PAPER := Color("#f3ead5")
const MUTED := Color("#b2c7b9")
const AMBER := Color("#f6c477")
const PANEL := Color("#1c342f")
const TABS := ["Водитель","Лицо","Цвета"]
const COLORS := ["skin","hair","iris","jacket"]
const TITLES := ["Кожа","Волосы","Глаза","Куртка"]
const BODY_NAMES := ["Обычное","Стройное","Широкоплечее","Высокое","Коренастое","Крупное"]
const FACE_NAMES := ["Овальное","Округлое","Узкое","Квадратное","Компактное","Вытянутое","Широкое","Треугольное"]
const PALETTE_NAMES := {
	"skin":["Персиковый","Светлый","Медовый","Тёплый","Бронзовый","Тёмный"],
	"hair":["Каштановый","Чёрный","Русый","Медный","Светлый","Седой"],
	"iris":["Карие","Зелёные","Голубые","Ореховые","Янтарные","Серые"],
	"jacket":["Хвоя","Озеро","Терракота","Вереск","Охра","Графит"]}
var game
var look := {}
var preview := Preview.new()
var nickname := LineEdit.new()
var vehicle := OptionButton.new()
var done: Button
var current := 0
var palette := 0
var sliders := {}
var _main := HBoxContainer.new()
var _pages := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _header: Label
var _tabs: Array[Button] = []
var _choices := {}
var _values := {}
var _status: Label
var _vehicles: Dictionary
var _vehicle_id: String
var _name: String

func setup(owner_game) -> void:
	game = owner_game
	name = "PlayerEditor"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var profile := Appearance.profile(game.settings)
	look = profile.look
	_name = profile.title
	_vehicles = Vehicles.available()
	_vehicle_id = str(game.settings.get_value("player","vehicle_id","wagon"))
	if not _vehicles.has(_vehicle_id): _vehicle_id = "wagon"
	var shade := ColorRect.new()
	shade.color = Color("#13231fe8")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_main)
	_main.add_theme_constant_override("separation",0)
	var left := _column(1.0,Color("#263f39"),12)
	left.add_theme_constant_override("separation",10)
	left.add_child(preview)
	preview.size_flags_vertical = SIZE_EXPAND_FILL
	preview.setup()
	preview.signature(_name)
	var tools := _row(left)
	tools.name = "CameraTools"
	_button(tools,"Влево",preview.turn.bind(-.42),"Повернуть влево")
	_button(tools,"Вправо",preview.turn.bind(.42),"Повернуть вправо")
	_button(tools,"В рост",preview.close_up.bind(false),"В полный рост")
	_button(tools,"Портрет",preview.close_up.bind(true),"Крупный план лица")
	_button(tools,"−",preview.closer.bind(-.18),"Отдалить").add_theme_font_size_override("font_size",19)
	_button(tools,"+",preview.closer.bind(.18),"Приблизить").add_theme_font_size_override("font_size",19)
	var right := _column(1.03,PANEL,24)
	right.add_theme_constant_override("separation",13)
	var heading := _row(right)
	_header = _label(heading,"Водитель и машина",28)
	_header.size_flags_horizontal = SIZE_EXPAND_FILL
	_label(heading,"01  /  03",14,AMBER).name = "Counter"
	var tabs := _row(right)
	tabs.name = "Tabs"
	for index in TABS.size():
		var tab := _button(tabs,TABS[index],select_tab.bind(index))
		tab.toggle_mode = true
		_tabs.append(tab)
	right.add_child(_scroll)
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.add_child(_pages)
	_pages.size_flags_horizontal = SIZE_EXPAND_FILL
	_pages.add_theme_constant_override("separation",9)
	_status = _label(right,"Выбор сохранится для новых поездок.",14,MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var footer := _row(right)
	footer.name = "Actions"
	_button(footer,"Отмена",_cancel)
	_button(footer,"Сбросить",_reset,"Вернуть исходную внешность")
	done = _button(footer,"Готово",_save)
	done.name = "Save"
	done.size_flags_stretch_ratio = 1.24
	done.add_theme_stylebox_override("normal",_style(AMBER))
	done.add_theme_stylebox_override("hover",_style(AMBER.lightened(.13)))
	for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		done.add_theme_color_override(key,INK)
	nickname.name = "Nickname"
	nickname.max_length = 18
	nickname.placeholder_text = tr("Как вас называть в дороге?")
	nickname.text = _name
	nickname.text_changed.connect(_rename)
	vehicle.name = "Vehicle"
	for title in _vehicles.values(): vehicle.add_item(tr(title))
	vehicle.select(_vehicles.keys().find(_vehicle_id))
	vehicle.item_selected.connect(func(index: int): _vehicle_id = _vehicles.keys()[index])
	for field in [nickname,vehicle]:
		field.size_flags_horizontal = SIZE_EXPAND_FILL
		field.custom_minimum_size.y = 40
		field.add_theme_stylebox_override("normal",_style(Color("#304b43")))
		field.add_theme_color_override("font_color",PAPER)
	resized.connect(_layout)
	_layout()
	select_tab(0)

func _layout() -> void:
	# The project uses canvas_items/expand. In small custom windows scale the
	# complete sheet, keeping its footer fixed and only the controls scrollable.
	if not _main.is_inside_tree() or size.x < 1 or size.y < 1: return
	var target := Vector2(clampf(size.x-72,940,1210),clampf(size.y-48,600,820))
	var factor := minf(1.0,minf(size.x/target.x,size.y/target.y))
	_main.scale = Vector2.ONE*factor
	_main.size = target
	_main.position = ((size-target*factor)*.5).round()

func _style(bg: Color, margin := 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(6)
	style.content_margin_top = margin
	style.content_margin_bottom = margin
	style.content_margin_left = margin
	style.content_margin_right = margin
	return style

func _column(weight: float, color: Color, inset: int) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = weight
	panel.add_theme_stylebox_override("panel",_style(color,inset))
	_main.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	return column

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",7)
	parent.add_child(row)
	return row

func _label(parent: Control, title: String, pixels := 16, pigment := PAPER) -> Label:
	var label := Label.new()
	label.text = tr(title)
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",pigment)
	parent.add_child(label)
	return label

func _button(parent: Control, title: String, action: Callable, tip := "") -> Button:
	var button := Button.new()
	button.text = tr(title)
	if not tip.is_empty():
		button.tooltip_text = tr(tip)
		button.accessibility_name = button.tooltip_text
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 40
	button.add_theme_stylebox_override("normal",_style(Color("#345149")))
	button.add_theme_stylebox_override("hover",_style(Color("#486a5d")))
	button.add_theme_stylebox_override("pressed",_style(AMBER))
	button.add_theme_stylebox_override("hover_pressed",_style(AMBER.lightened(.13)))
	button.add_theme_color_override("font_pressed_color",INK)
	button.add_theme_color_override("font_hover_pressed_color",INK)
	button.add_theme_color_override("font_hover_color",PAPER)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _rename(new_name: String) -> void:
	_name = new_name
	preview.signature(new_name)

func _reset() -> void:
	look = Appearance.defaults()
	select_tab(current)

func _cancel() -> void:
	game.show_page("menu")

func _save() -> void:
	if not Appearance.valid(look): return
	var settings: ConfigFile = game.settings
	var previous := settings.encode_to_text()
	for key in look: settings.set_value("player",key,look[key])
	settings.set_value("player","nickname",nickname.text.strip_escapes().strip_edges())
	settings.set_value("player","vehicle_id",_vehicle_id)
	if settings.save(game.settings_path) != OK:
		settings.clear()
		settings.parse(previous)
		_status.text = tr("Не удалось сохранить настройки. Попробуйте ещё раз.")
		_status.add_theme_color_override("font_color",AMBER)
		return
	game.show_page("menu")

func handle(event: InputEvent) -> bool:
	# The parent handles remappable menu keys in _input, before LineEdit
	# processes text. Suppress those shortcuts without swallowing typed text.
	if not visible or not nickname.has_focus(): return false
	if event is InputEventKey and event.pressed and event.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER]:
		nickname.release_focus()
		get_viewport().set_input_as_handled()
	return event is InputEventKey

func select_tab(index: int) -> void:
	if index < 0 or index >= TABS.size(): return
	current = index
	for i in _tabs.size(): _tabs[i].set_pressed_no_signal(i == index)
	_header.get_parent().get_node("Counter").text = "%02d  /  03" % (index+1)
	# Keep these two fields alive, including the caret and unsaved draft.
	for persistent: Control in [nickname,vehicle]:
		if persistent.get_parent(): persistent.get_parent().remove_child(persistent)
	sliders.clear()
	_choices.clear()
	_values.clear()
	for child in _pages.get_children():
		_pages.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	match current:
		0: _body_controls()
		1: _face_controls()
		2: _color_controls()
	preview.close_up(index == 1 or (index == 2 and COLORS[palette] != "jacket"))
	preview.dress(look)

func _exit_tree() -> void:
	for field: Control in [nickname,vehicle]:
		if is_instance_valid(field) and not field.get_parent(): field.free()

func _body_controls() -> void:
	for field in [nickname,vehicle]:
		var row := _row(_pages)
		_label(row,"Имя" if field == nickname else "Машина",16,MUTED).custom_minimum_size.x = 112
		row.add_child(field)
	_options("body","Телосложение",BODY_NAMES)
	_slider("height","Рост")
	_slider("build","Комплекция")

func _face_controls() -> void:
	_options("face","Форма лица",FACE_NAMES)
	_slider("jaw","Ширина челюсти")
	_slider("eyes","Расстояние между глазами")
	_slider("nose","Длина носа")
	_slider("brow","Высота бровей")
	_slider("mouth","Улыбка")
	_dropdown("beard","Растительность",["Без бороды и усов","Усы","Борода и усы"])

func _color_controls() -> void:
	var row := _row(_pages)
	row.name = "ColorGroups"
	for i in COLORS.size():
		var choice := _button(row,TITLES[i],select_palette.bind(i))
		choice.toggle_mode = true
		choice.set_pressed_no_signal(i == palette)
	var key: String = COLORS[palette]
	_options(key,"Оттенок",PALETTE_NAMES[key])
	_slider(key+"_light","Яркость")
	if key in ["skin","hair"]: _slider(key+"_warmth","Теплота")
	if key == "hair": _dropdown("haircut","Причёска",["Короткая","Каре","Хвост"])
	var cap := CheckButton.new()
	cap.name = "Cap"
	cap.text = tr("Носить кепку")
	cap.button_pressed = look.cap == 1
	cap.custom_minimum_size.y = 38
	cap.toggled.connect(func(enabled: bool):
		look.cap = int(enabled)
		preview.dress(look))
	_pages.add_child(cap)

func _dropdown(key: String, title: String, options: Array) -> void:
	var row := _row(_pages)
	_label(row,title).size_flags_horizontal = SIZE_EXPAND_FILL
	var choice := OptionButton.new()
	choice.name = key.capitalize()
	choice.size_flags_horizontal = SIZE_EXPAND_FILL
	for option: String in options: choice.add_item(tr(option))
	choice.select(look[key])
	choice.item_selected.connect(func(index: int):
		look[key] = index
		preview.dress(look))
	choice.add_theme_stylebox_override("normal",_style(Color("#345149"),6))
	row.add_child(choice)

func select_palette(index: int) -> void:
	if index < 0 or index >= COLORS.size(): return
	palette = index
	select_tab(2)

func _caption(title: String, key: String) -> void:
	var row := _row(_pages)
	var label := _label(row,title,16,PAPER)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	var value := _label(row,"",15,AMBER)
	_values[key] = value

func _options(key: String, title: String, names: Array) -> void:
	_caption(title,key)
	var row := _row(_pages)
	row.name = key.capitalize()
	_choices[key] = []
	for i in names.size():
		var choice := Option.new()
		choice.setup(key,i,tr(names[i]))
		choice.pressed.connect(_pick.bind(key,i))
		choice.set_pressed_no_signal(look[key] == i)
		_choices[key].append(choice)
		row.add_child(choice)
	_values[key].text = tr(names[look[key]])

func _pick(key: String, index: int) -> void:
	look[key] = index
	for option: Option in _choices[key]:
		option.set_pressed_no_signal(option.index == index)
	_values[key].text = _choices[key][index].tooltip_text
	if key == "body":
		look.height = Appearance.preset_height(index)
		look.build = 0.0
		_sync_slider("height")
		_sync_slider("build")
	elif key == "face":
		for field in ["jaw","eyes","nose","brow","mouth"]:
			look[field] = 0.0
			_sync_slider(field)
	preview.dress(look)

func _slider(key: String, title: String) -> void:
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation",1)
	_pages.add_child(group)
	var row := _row(group)
	_label(row,title).size_flags_horizontal = SIZE_EXPAND_FILL
	_values[key] = _label(row,"",16,AMBER)
	var slider := HSlider.new()
	slider.name = key.capitalize().replace(" ","")
	slider.accessibility_name = tr(title)
	slider.custom_minimum_size.y = 27
	slider.scrollable = false
	slider.min_value = Appearance.MIN_CM if key == "height" else -1.0
	slider.max_value = Appearance.MAX_CM if key == "height" else 1.0
	slider.step = .1 if key == "height" else .01
	slider.add_theme_stylebox_override("slider",_style(Color("#42645b"),3))
	slider.add_theme_stylebox_override("grabber_area",_style(AMBER,3))
	slider.add_theme_stylebox_override("grabber_area_highlight",_style(AMBER.lightened(.13),3))
	group.add_child(slider)
	sliders[key] = slider
	_sync_slider(key)
	slider.value_changed.connect(func(value: float):
		look[key] = value
		_sync_slider(key)
		preview.dress(look))

func _sync_slider(key: String) -> void:
	sliders[key].set_value_no_signal(look[key])
	if key=="height":
		_values[key].text = tr("%s см") % String.num(look[key],1).replace(".",",")
	else:
		var number := roundi(look[key]*100.0)
		_values[key].text = "%+d"%number if number else "0"
