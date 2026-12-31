extends RefCounted

# The old audio/volume key is in decibels. Keep its exact value across upgrades.
const CHANNELS := {
	"Master": ["volume", "Общая громкость", "Все звуки игры", -8.0],
	"Music": ["music", "Музыка", "Диски, кассеты, музыка по радио и у костра", 0.0],
	"Ambience": ["ambience", "Окружение", "Двигатель, дорога, погода и птицы", 0.0],
	"SFX": ["sfx", "Звуки действий", "Шаги, двери, инструменты, рация и меню", 0.0],
}
const CAMERA_FLAGS := {
	"invert_y_foot":"Инверсия Y пешком",
	"invert_y_car":"Инверсия Y в машине",
	"invert_x":"Инверсия X",
	"invert_stick_y":"Инверсия Y на геймпаде",
	"camera_shake_enabled":"Покачивание камеры",
	"simple_hands":"Полупрозрачные руки у приборов"
}

static func _camera_key(property: String) -> String:
	return "shake" if property == "camera_shake_enabled" else property

static func apply(game) -> void:
	game.voice.load_preferences(game.settings)
	for name: String in CHANNELS:
		var channel: Array = CHANNELS[name]
		set_db(name, float(game.settings.get_value("audio", channel[0], channel[3])))
	for property: String in CAMERA_FLAGS:
		game.car.set(property, bool(game.settings.get_value("camera", _camera_key(property), false)))
	game.car.mouse_sensitivity = clampf(float(game.settings.get_value("camera","sensitivity",1.0)),.1,3)
	game.car.stick_sensitivity = clampf(float(game.settings.get_value("camera","stick_sensitivity",1.0)),.1,3)
	game.car.handbrake_hold = bool(game.settings.get_value("controls","handbrake_hold",false))
	game.active_cooking = bool(game.settings.get_value("controls","active_cooking",true))

static func set_db(channel: String, db: float) -> void:
	var bus := AudioServer.get_bus_index(channel)
	if bus < 0: return
	var gain := clampf(db, -60.0, 0.0) if is_finite(db) else float(CHANNELS[channel][3])
	AudioServer.set_bus_volume_db(bus, gain)
	AudioServer.set_bus_mute(bus, gain <= -60.0)

static func _slider(game, id: String, title: String, value: float, limits: Vector3, change: Callable, percentage := false) -> HSlider:
	var header := HBoxContainer.new()
	game.body.add_child(header)
	var label := Label.new()
	label.text = game.tr(title)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	var number := Label.new()
	number.add_theme_color_override("font_color",game.AMBER)
	header.add_child(number)
	var slider := HSlider.new()
	slider.name = id
	slider.min_value = limits.x
	slider.max_value = limits.y
	slider.step = limits.z
	slider.value = value
	slider.custom_minimum_size.y = 22
	slider.focus_mode = Control.FOCUS_ALL
	slider.tooltip_text = label.text
	slider.add_theme_stylebox_override("slider",game.style(Color("#142521"),3))
	slider.add_theme_stylebox_override("grabber_area",game.style(Color("#dca85d"),3))
	slider.add_theme_stylebox_override("grabber_area_highlight",game.style(game.AMBER,3))
	var show_value := func(v:float):
		number.text = "%d %%" % roundi(v) if percentage else "%.1f ×" % v
	show_value.call(slider.value)
	slider.value_changed.connect(show_value)
	slider.value_changed.connect(change)
	game.body.add_child(slider)
	return slider

static func audio_page(game) -> void:
	game.line("Звук",28)
	for name: String in CHANNELS:
		var channel: Array = CHANNELS[name]
		var bus := AudioServer.get_bus_index(name)
		var percent := 0.0 if AudioServer.is_bus_mute(bus) else AudioServer.get_bus_volume_linear(bus)*100.0
		_slider(game,name,channel[1],percent,Vector3(0,100,1),func(v:float):
			var db := linear_to_db(v * .01) if v > 0 else -60.0
			set_db(name,db)
			game.preference("audio", channel[0],db),true)
		game.line(channel[2],13,Color("#bbcdc0"))
	game.button("Назад",game.show_page.bind("settings"))
	game.body.get_node("Master").grab_focus()

static func voice_page(game) -> void:
	var voice = game.voice
	game.line("Голос и рация",28)
	for id: String in ["microphone","listen"]:
		var toggle := CheckButton.new()
		toggle.name = id
		toggle.text = game.tr("Микрофон при удержании клавиши" if id == "microphone" else "Слышать других игроков")
		toggle.button_pressed = voice.options[id]
		toggle.toggled.connect(func(enabled: bool): voice.change(id,enabled))
		game.body.add_child(toggle)
	_slider(game,"VoiceVolume","Громкость речи и рации",voice.options.volume,Vector3(0,100,1),func(v: float):
		voice.change("volume",roundi(v)),true)
	_slider(game,"VoiceGain","Усиление микрофона",voice.options.gain,Vector3(.5,2,.1),func(v: float):
		voice.change("gain",v))
	var channels := [game.tr("Выключена")]
	for i in range(1,voice.CHANNELS+1): channels.append("%d  ·  %s" % [i,voice.frequency(i)])
	game._choice("Частота рации",channels,voice.options.channel,func(i: int): voice.change("channel",i))
	game.line(game.tr("Удерживайте %s для разговора рядом, %s для рации. Клавиша %s включает и выключает чужие голоса.") %
		[game._binding("rw_voice"),game._binding("rw_walkie"),game._binding("rw_voice_mute")],15,game.AMBER)
	game.line(game.tr("Рядом вас слышно до %d м. Рацию слышат все на той же частоте в пределах %d м.") %
		[voice.TALK_RANGE,voice.RADIO_RANGE],14)
	game.line("Микрофон работает только в совместной поездке. Игра не сохраняет речь.",14,Color("#bbcdc0"))
	game.button("Назначение клавиш",game.show_page.bind("bindings"))
	game.button("Назад",game.show_page.bind("settings"))
	game.body.get_node("microphone").grab_focus()

static func bindings_page(game) -> void:
	game.line("Назначение клавиш",26)
	var grid: GridContainer
	for i in game.Bindings.LABELS.size():
		var action: String = game.Bindings.DEFAULTS.keys()[i]
		if i == 0 or action == "rw_voice":
			if i: game.line("Голос и рация",17,game.AMBER)
			grid = GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation",6)
			grid.add_theme_constant_override("v_separation",6)
			game.body.add_child(grid)
		var key: String = game._binding(action)
		var binding: Button = game.button("",game._select_key.bind(action),grid)
		binding.name = action
		binding.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		binding.custom_minimum_size.y = 39
		binding.tooltip_text = game.tr(game.Bindings.LABELS[i])+" · "+key
		binding.accessibility_name = binding.tooltip_text
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		binding.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,9)
		var title := Label.new()
		title.text = game.tr(game.Bindings.LABELS[i])
		title.add_theme_font_size_override("font_size",15)
		title.clip_text = true
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(title)
		var shortcut := Label.new()
		shortcut.add_theme_color_override("font_color",game.AMBER)
		shortcut.text = key
		row.add_child(shortcut)
	game.line("Выберите действие и нажмите новую клавишу.",14,Color("#bbcdc0"))
	game.button("Назад",game.show_page.bind("settings"))

static func controls_page(game) -> void:
	game.line("Управление",28)
	_slider(game,"Mouse","Чувствительность мыши",game.car.mouse_sensitivity,Vector3(.1,3,.1),func(v):
		game.car.mouse_sensitivity = v
		game.preference("camera","sensitivity",v))
	_slider(game,"Stick","Чувствительность стика",game.car.stick_sensitivity,Vector3(.1,3,.1),func(v):
		game.car.stick_sensitivity = v
		game.preference("camera","stick_sensitivity",v))
	for property: String in CAMERA_FLAGS:
		var toggle := CheckButton.new()
		toggle.name = property
		toggle.text = game.tr(CAMERA_FLAGS[property])
		toggle.button_pressed = game.car.get(property)
		toggle.toggled.connect(func(enabled:bool):
			game.car.set(property,enabled)
			game.preference("camera",_camera_key(property),enabled))
		game.body.add_child(toggle)
	game._choice("Ручник",["Переключение","Удержание"],int(game.car.handbrake_hold),func(index):
		game.car.handbrake_hold = index==1
		game.preference("controls","handbrake_hold",game.car.handbrake_hold))
	game._choice("Режим готовки",["Активный","Автоматический"],int(not game.active_cooking),func(index):
		game.active_cooking = index==0
		game.preference("controls","active_cooking",game.active_cooking))
	game.button("Назад",game.show_page.bind("settings"))
	game.body.get_node("Mouse").grab_focus()

static func settings_page(game) -> void:
	game.line("Настройки",28)
	game.button("Звук",game.show_page.bind("audio")).name = "Sound"
	game.button("Голос и рация",game.show_page.bind("voice")).name = "Voice"
	game.button("Управление",game.show_page.bind("controls")).name = "Controls"
	game.button("Назначение клавиш",game.show_page.bind("bindings"))
	game._choice("Качество графики",["Низкое","Среднее","Высокое"],game.quality,game.set_quality)
	game._choice("Игровые сутки",["24 мин","48 мин","2 часа"],[1.0,2.0,5.0].find(game.World.Weather.real_seconds_per_game_minute),game._day_length)
	game.line(game.tr("W/S — газ и тормоз, A/D — руль. %s — ручник. %s — выйти или сесть. %s — сменить камеру.") % [game._binding("handbrake_toggle"),game._binding("rw_use"),game._binding("rw_switch_camera")],14)
	game.line(game.tr("Пешком WASD — идти, %s — бег, %s — присесть, %s — прыжок. Удерживайте %s для выбора. %s — полевое меню, %s — меню.") % [game._binding("rw_run"),game._binding("rw_crouch"),game._binding("rw_jump"),game._binding("rw_use"),game._binding("rw_field"),game._binding("rw_menu")],14)
	game.button("Назад",game.show_page.bind("menu"))
