extends VBoxContainer

const Bank := preload("res://scripts/audio/sound_bank.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Icons := preload("res://scripts/items/icons.gd")
const Rack := preload("res://scripts/station/media_rack.gd")
var game
var selector := OptionButton.new()
var cover := TextureRect.new()
var lines := VBoxContainer.new()
var timer := Label.new()
var pause: Button
var radio: Button
var progress_bar := HSlider.new()
var seek_timer := Timer.new()
var seeking := false
var seek_track := ""
var selected := ""
var media := {}
var last_track := -2
var last_revision := -1

func setup(owner_game) -> void:
	game = owner_game
	Bank.prepare()
	name = "Stereo"
	custom_minimum_size.x = 435
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation",12)
	add_child(heading)
	cover.custom_minimum_size = Vector2(58,58)
	cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	heading.add_child(cover)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(info)
	var caption := Label.new()
	caption.text = tr("ЗАПИСИ В МАШИНЕ")
	caption.add_theme_font_size_override("font_size",13)
	caption.add_theme_color_override("font_color",game.AMBER)
	info.add_child(caption)
	selector.name = "Record"
	selector.fit_to_longest_item = false
	selector.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(selector)
	selector.item_selected.connect(_browse)
	add_child(lines)
	progress_bar.custom_minimum_size.y = 22
	progress_bar.step = 1.0
	progress_bar.tooltip_text = tr("Перемотка записи")
	progress_bar.add_theme_stylebox_override("grabber_area",game.style(game.AMBER,3))
	progress_bar.add_theme_stylebox_override("grabber_area_highlight",game.style(game.AMBER,3))
	progress_bar.add_theme_stylebox_override("slider",game.style(Color("#142521"),3))
	progress_bar.drag_started.connect(func():
		seeking = true
		seek_timer.stop())
	progress_bar.drag_ended.connect(func(changed: bool):
		seeking = false
		if changed: _seek())
	progress_bar.value_changed.connect(func(_value: float):
		if not seeking and progress_bar.editable: seek_timer.start())
	add_child(progress_bar)
	seek_timer.one_shot = true
	seek_timer.wait_time = .18
	seek_timer.timeout.connect(_seek)
	add_child(seek_timer)
	timer.clip_text = true
	timer.add_theme_font_size_override("font_size",14)
	add_child(timer)
	var buttons := HBoxContainer.new()
	add_child(buttons)
	var previous: Button = game.button("Назад",_skip.bind(-1),buttons)
	pause = game.button("Играть",_toggle,buttons)
	var next: Button = game.button("Вперёд",_skip.bind(1),buttons)
	for b: Button in [previous,pause,next]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var footer := HBoxContainer.new()
	add_child(footer)
	radio = game.button("Радио",_radio,footer)
	radio.name = "Radio"
	radio.tooltip_text = tr("Вынуть запись и вернуться к местной радиостанции")
	var close: Button = game.button("Закрыть",game.show_page.bind(""),footer)
	for b: Button in [radio,close]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	refresh()

func _browse(idx: int) -> void:
	selected = media.keys()[idx] if idx >= 0 else ""
	for old in lines.get_children():
		lines.remove_child(old)
		old.queue_free()
	last_track = -2
	if selected == "":
		cover.texture = null
		var text := Label.new()
		text.text = tr("Найдите диск или кассету на остановке.")
		lines.add_child(text)
		return
	var album_id := selected.get_slice("@",1).to_int()
	cover.texture = Icons.record(album_id)
	var album = Bank.albums[album_id]
	if not album: return
	for i in album.tracks.size():
		var row := HBoxContainer.new()
		lines.add_child(row)
		var track: Button = game.button("%02d   %s" % [i+1,album.track_title(i)],_play.bind(i),row)
		track.name = "Song"
		track.tooltip_text = album.track_title(i)
		track.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		track.size_flags_horizontal = SIZE_EXPAND_FILL
		track.add_theme_font_size_override("font_size",14)
		var length := Label.new()
		length.text = _time(album.tracks[i].get_length())
		length.add_theme_font_size_override("font_size",14)
		row.add_child(length)

func _play(index: int) -> void:
	if not selected.is_empty():
		game.cabin_command("record/%s/%d" % [selected,index])

func _current(state: Dictionary) -> bool:
	return selected != "" and state.title == Catalog.RECORDS[selected.get_slice("@",1).to_int()]

func _skip(direction: int) -> void:
	if not _current(game.car.playback_state()):
		_play(0 if direction>0 else lines.get_child_count()-1)
	else:
		game.cabin_command("vehicle/next_track" if direction>0 else "vehicle/prev_track")

func _toggle() -> void:
	if _current(game.car.playback_state()): game.cabin_command("vehicle/radio")
	else: _play(0)

func _radio() -> void:
	if game.car.vehicle_state.ignition == "off":
		if not game.passenger: game.cabin_command("vehicle/accessory")
	else: game.cabin_command("record/radio")

func _seek() -> void:
	seek_timer.stop()
	if seek_track.is_empty() or not progress_bar.editable: return
	game.cabin_command("seek/%s/%d"%[seek_track,roundi(progress_bar.value)])

static func _time(seconds: float) -> String:
	return "%d:%02d" % [floori(seconds/60.0),int(seconds)%60]

func refresh() -> void:
	var state: Dictionary = game.car.playback_state()
	if last_revision != game.journey.inventory.revision:
		last_revision = game.journey.inventory.revision
		var records := Rack.collection(game.journey)
		if records != media or selector.item_count == 0:
			media = records
			selector.clear()
			var pick := -1
			for id: String in media:
				if id == selected or (selected == "" and Catalog.RECORDS[id.get_slice("@",1).to_int()] == state.title):
					pick = selector.item_count
				selector.add_item(Catalog.label(id))
			if not media.is_empty(): pick = maxi(0,pick)
			selector.select(pick)
			_browse(pick)
	var powered: bool = game.car.vehicle_state.ignition != "off"
	for control in pause.get_parent().get_children(): control.disabled = media.is_empty() or not powered
	for row in lines.get_children():
		var song := row.get_node_or_null("Song")
		if song: song.disabled = not powered
	radio.text = tr("Радио") if powered else tr("Ключ · Аксессуары")
	radio.disabled = not powered and (game.passenger or absf(game.car.speed)>.05)
	radio.tooltip_text = tr("Вынуть запись и вернуться к местной радиостанции") if powered else tr("Подать питание на магнитолу")
	var current := int(state.index) if _current(state) else -1
	if current != last_track:
		last_track = current
		for i in lines.get_child_count():
			var row := lines.get_child(i).get_node_or_null("Song")
			if row:
				row.add_theme_color_override("font_color",game.AMBER if i == current else game.PAPER)
				row.add_theme_stylebox_override("normal",game.style(Color("#426259") if i == current else Color("#29443e"),9))
	pause.text = tr("Пауза") if current >= 0 and state.playing else tr("Играть")
	progress_bar.editable = powered and not state.title.is_empty()
	if not powered:
		timer.text = tr("Попросите водителя включить питание.") if game.passenger else tr("Поверните ключ в положение «Аксессуары».")
		return
	var index := Catalog.RECORDS.find(state.title)
	var album = Bank.albums[index] if index >= 0 else null
	if album and int(state.index) < album.tracks.size():
		var marker := "%d/%d/%d"%[index,state.index,game.car.vehicle_state.music.serial]
		if marker != seek_track:
			seek_timer.stop()
			seek_track = marker
			progress_bar.set_value_no_signal(0)
			progress_bar.max_value = album.tracks[state.index].get_length()
		var preview := seeking or not seek_timer.is_stopped()
		if not preview: progress_bar.set_value_no_signal(state.seconds)
		var time: float = progress_bar.value if preview else state.seconds
		timer.text = "%s / %s   ·   %s" % [_time(time),_time(progress_bar.max_value),album.track_title(state.index)]
	else:
		seek_track = ""
		seek_timer.stop()
		progress_bar.set_value_no_signal(0)
		timer.text = tr("Радио") if state.playing else tr("Выберите дорожку для воспроизведения")
