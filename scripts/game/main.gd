extends Node3D

const Preferences := preload("res://scripts/ui/preferences.gd")
var riders := preload("res://scripts/network/riders.gd").new()
var timeline := preload("res://scripts/network/pose_buffer.gd").new()
var frames := preload("res://scripts/network/frame_report.gd").new()
var _last_probe := {}
var sync_screen := ColorRect.new()
var awaiting_snapshot := false
var sync_until := 0
var detail_tick := 0.0
const Motion := preload("res://scripts/network/motion_packet.gd")
const SNAPSHOT_INTERVAL := 1.0/30.0
var active_cooking := true
const Bindings := preload("res://scripts/ui/bindings.gd")
const SeatKeys := preload("res://scripts/network/seat_keys.gd")
var seat_keys := SeatKeys.new()
var peer_keys := {}
const Session := preload("res://scripts/network/session_code.gd")
var discovery := Session.new()
var playtest := preload("res://scripts/game/playtest.gd").new()
var audio := preload("res://scripts/audio/road_audio.gd").new()
var remap := ""
var stereo
const PlayerEditor := preload("res://scripts/ui/player_editor.gd")
var player_editor: Control
var trail := preload("res://scripts/game/trail.gd").new()
var voice := preload("res://scripts/network/voice_chat.gd").new()
var resume_host := false

const Station = preload("res://scripts/station/interaction.gd")
const World = preload("res://scripts/world/world.gd")
const Vehicle = preload("res://scripts/vehicle/vehicle.gd")
const Journey = preload("res://scripts/journey/journey.gd")
const RouteMap = preload("res://scripts/ui/route_map.gd")
const Album = preload("res://scripts/ui/photo_album.gd")
const FieldMenu = preload("res://scripts/ui/field_menu.gd")
const InteractionInput = preload("res://scripts/station/input_controller.gd")
var cabin_items = preload("res://scripts/journey/cabin_items.gd").new()
var interaction = InteractionInput.new()
var field_menu
var field_tab := "backpack"
var learned := {}
const SHARED_FIELDS := ["records","badges","photos","chapter","pet","pet_energy","destination","workshop","fuel","oil","dirt","mud","wheel_condition","wheel_pressure","tire_type","coins","arrived","endless","reputation","tokens"]
const Act = preload("res://scripts/prival/prival_act.gd")
const Town = preload("res://scripts/prival/prival_town.gd")
var town
var _parked_town
var place_id := ""
var place_target: Node3D
var place_reply := ""
var sleep_offer := {}
const PORT = 27844
const PAPER = Color("#f3ead5")
const AMBER = Color("#f6c477")
const PANEL = Color("#1b302df4")
var steam_trip = preload("res://scripts/network/steam_trip.gd").new()
var pending_invite := 0
var world = World.new()
var car = Vehicle.new()
var journey = Journey.new()
var hud := CanvasLayer.new()
var card := PanelContainer.new()
var body := VBoxContainer.new()
var road := Label.new()
var resources := Label.new()
var hint := Label.new()
var object_hint := Label.new()
var notice:Label
var address:LineEdit
var page := "menu"
var playing := false
var passenger := false
var host_active := false
var crew := {}
const COOP_SAVE := "user://roadward_coop.json"
var joining := false
var net_tick := 0.0
var hud_tick := 0.0
var last_snapshot := -1
var snapshot_sequence := 0
var remote_visits := {}
var remote_camp_known := false
var route_map
var target_speed := 0.0
var remote_segment := "main"
var remote_stop_id := ""
var speaker_chapter := 0
var dialogue_answer := ""
var speaker: Node3D
var last_payload := {}
var look_state := [0, 0.0, "", "", 9.0, 0, ""]
var context_kind := ""
var context_target: Node3D
const StopMemory = preload("res://scripts/station/stop_memory.gd")
const Catalog = preload("res://scripts/station/loot_catalog.gd")

var remote_find := {}
var story_title := ""
var story_text := ""
var remote_pack := ""
const OBJECT_ACTIONS := {
	"board":["paint","interior"],
	"dashboard":["rescue"],
	"traveler":["shop","buy_part","badge","sell","take_parcel","drop_parcel","adopt","help_driver","call_driver","barter","yield_herd","shelter","life_help","life_observe"],
	"npc":["badge","take_parcel","drop_parcel"],
	"counter":["shop","buy_part","sell"],
	"supplies":["shop","buy_part","sell"],
	"fire":["tea"], "stove":["tea"],
	"garden":["harvest"], "workbench":["craft","workshop","interior","tires_summer","tires_winter","tires_offroad","tires_allseason","tires_studded"],
	"noticeboard":["camp","garden","harvest","workshop","take_parcel","drop_parcel","shelter"],
	"visit_stop":["camp","take_parcel","drop_parcel"],
	"fishing":["cast_fishing","reel_deep","reel_surface"], "forage":["forage"],
	"encounter":["help_driver","call_driver","barter","yield_herd","shelter","life_help","life_observe"],
	"craft":["tea"], "pet":["adopt","feed","life_water","life_pat","life_search","life_fetch","life_call","life_stay","life_bowl","life_feeder"],
	"backpack":["photo","rescue"]
}
const OBJECT_NAMES := {
	"board":"Автомобиль", "dashboard":"Приборная панель", "traveler":"Путник", "npc":"Радистка",
	"counter":"Касса", "supplies":"Прилавок", "fire":"Костёр", "stove":"Печь",
	"garden":"Грядка", "workbench":"Верстак", "noticeboard":"Доска объявлений", "visit_stop":"Книга путников",
	"fishing":"Снасти", "forage":"Съедобные растения", "encounter":"Встреча в пути"
}
var remote_status := ""
var remote_actions := {}
var remote_journal := ""
var remote_route := 0
var remote_day := 0
var settings_path := "user://settings.cfg"
var quality := 1
var remote_hour := 9.0
var remote_distance := 0.0
var feedback := ""
var notice_seconds := 0.0
var settings := ConfigFile.new()
var peer_last_action := {}
var connection_time := 0.0
var autosave_time := 0.0

func _ready() -> void:
	add_child(audio)
	frames.measure_rtt.connect(_ping_driver)
	add_child(discovery)
	discovery.found.connect(_join_address)
	discovery.expired.connect(func(): disconnect_game("Поездка в локальной сети не найдена."))
	add_child(steam_trip)
	steam_trip.ready_to_play.connect(_steam_ready)
	steam_trip.problem.connect(disconnect_game)
	steam_trip.invited.connect(_steam_invite)
	world.trip = journey
	world.bind_car(car)
	world.wildlife_sound.connect(audio.wildlife_impact)
	add_child(world)
	car.road_world = world
	add_child(car)
	car._body.add_child(cabin_items)
	journey.new_game(false)
	add_child(hud)
	add_child(interaction)
	add_child(riders)
	riders.setup(self)
	add_child(trail)
	trail.setup(self)
	add_child(voice)
	voice.setup(self)
	car.vehicle_notice.connect(message)
	car.handbrake_wear.connect(func(amount:float):
		if not passenger:
			for i in [1,3]: journey.wheel_condition[i] = maxf(0,journey.wheel_condition[i]-amount))
	interaction.setup(resolve_interaction, execute_interaction)
	interaction.pour_finished.connect(_finish_pour)
	interaction.menu.visibility_changed.connect(func():
		car.set_process_unhandled_input(playing and page == "" and not interaction.is_menu_open()))
	var overlay := Control.new()
	overlay.theme = preload("res://scripts/ui/roadward_theme.tres")
	hud.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stripe := PanelContainer.new()
	overlay.add_child(stripe)
	stripe.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	stripe.add_theme_stylebox_override("panel", style(Color("#172923dd"), 12))
	var bar := HBoxContainer.new()
	stripe.add_child(bar)
	bar.add_child(road)
	road.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(resources)
	for l in [road, resources, hint]:
		l.add_theme_color_override("font_color", PAPER)
		l.add_theme_constant_override("outline_size", 4)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay.add_child(object_hint)
	object_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	object_hint.add_theme_color_override("font_color",PAPER)
	object_hint.add_theme_constant_override("outline_size",5)
	overlay.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	hint.offset_top = -88
	hint.offset_bottom = -12
	hint.offset_left = 22
	hint.offset_right = -22
	get_viewport().size_changed.connect(_navigator_layout)
	overlay.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	card.offset_left = 40
	card.offset_top = -232
	card.offset_right = 515
	card.offset_bottom = 240
	var card_style := style(PANEL, 20)
	card_style.shadow_size = 6
	card_style.shadow_color = Color("#171a1770")
	card.add_theme_stylebox_override("panel",card_style)
	card.add_child(body)
	overlay.add_child(sync_screen)
	sync_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sync_screen.color = Color("#132620ef")
	sync_screen.hide()
	var sync_title := Label.new()
	sync_screen.add_child(sync_title)
	sync_title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sync_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sync_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sync_title.add_theme_font_size_override("font_size",24)
	sync_title.add_theme_color_override("font_color",PAPER)
	sync_title.text = tr("Синхронизация поездки…")
	body.add_theme_constant_override("separation", 6)
	# Clients speak to the host only. The reliable crew list replaces Godot's
	# automatic peer relay, which can address an already closed ENet channel
	# when several passengers disconnect during the same poll.
	if multiplayer is SceneMultiplayer:
		(multiplayer as SceneMultiplayer).server_relay = false
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(func(): disconnect_game("Не удалось подключиться. Проверьте адрес хоста."))
	multiplayer.server_disconnected.connect(func(): disconnect_game("Связь с водителем прервана."))
	multiplayer.peer_disconnected.connect(_peer_left)
	world.update_world(0, 0, 9.0)
	settings.load(settings_path)
	Bindings.setup(settings)
	World.Weather.real_seconds_per_game_minute = float(settings.get_value("time","scale",2.0))
	set_quality(int(settings.get_value("graphics","quality",1)), false)
	Preferences.apply(self)
	show_page("menu")
	if DisplayServer.get_name() != "headless":
		steam_trip.initialize()
		var args := OS.get_cmdline_args()
		var marker := args.find("+connect_lobby")
		if marker >= 0 and marker + 1 < args.size():
			_steam_invite(args[marker + 1].to_int())

func set_quality(level:int, persist := true) -> void:
	quality = clampi(level,0,2)
	world.day_cycle.set_quality(quality)
	if persist: preference("graphics","quality",quality)

func set_volume(v:float, persist:bool=true) -> void:
	Preferences.set_db("Master",v)
	if persist: preference("audio","volume",v)

func preference(group:String, key:String, value:Variant) -> void:
	settings.set_value(group,key,value)
	settings.save(settings_path)

func style(color:Color, margin:int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(4)
	box.content_margin_left = margin
	box.content_margin_right = margin
	box.content_margin_top = margin * 0.65
	box.content_margin_bottom = margin * 0.65
	return box

func line(s:String, size:int = 16, color:Color = PAPER) -> Label:
	var label := Label.new()
	label.text = tr(s)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	body.add_child(label)
	return label

func button(s:String, call:Callable, parent:Control = body) -> Button:
	var b := Button.new()
	b.text = tr(s)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("normal", style(Color("#345149"), 9))
	b.add_theme_stylebox_override("hover", style(Color("#49665a"), 9))
	b.pressed.connect(call)
	parent.add_child(b)
	return b

func _choice(title: String, options: Array, current: int, change: Callable) -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	var label := Label.new()
	label.text = tr(title)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var select := OptionButton.new()
	for option in options: select.add_item(tr(str(option)))
	select.select(clampi(current,0,options.size()-1))
	select.item_selected.connect(change)
	row.add_child(select)

func _select_key(action: String) -> void:
	remap = action
	message("Нажмите новую клавишу")

func _day_length(index: int) -> void:
	World.Weather.real_seconds_per_game_minute = [1.0,2.0,5.0][index]
	preference("time","scale",World.Weather.real_seconds_per_game_minute)

func _binding(action: String) -> String:
	return OS.get_keycode_string(settings.get_value("keys",action,Bindings.DEFAULTS[action]))

func _navigator_layout() -> void:
	if page!="navigator" or not is_instance_valid(route_map): return
	card.position = Vector2(12,12)
	card.size = get_viewport().get_visible_rect().size - Vector2(24,24)

func show_page(next:String) -> void:
	var leaving_navigator := page=="navigator" and next!="navigator"
	if not remap.is_empty() and page=="bindings" and next!="bindings": message("")
	remap = ""
	if next in ["inventory","journal","map"]:
		field_tab = "backpack" if next == "inventory" else next
		next = "field"
	if next == "shelf" and not cabin_access("open_notebook"): next = ""
	if next == "navigator" and not cabin_access("open_navigator"): next = ""
	if page == "sleep" and next != "sleep":
		journey.sleep_cancel()
		sleep_offer.clear()
	interaction.cancel()
	field_menu = null
	if is_instance_valid(player_editor):
		player_editor.hide()
		player_editor.queue_free()
		player_editor = null
	stereo = null
	car.music_preview = playing
	route_map = null
	if next != "dialogue":
		speaker = null
		dialogue_answer = ""
	page = next
	if next != "": voice.stop_talking()
	var free_look := playing and next == ""
	car.set_process_unhandled_input(free_look)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if free_look else Input.MOUSE_MODE_VISIBLE
	card.visible = next != ""
	object_hint.hide()
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	if leaving_navigator:
		card.offset_left = 40
		card.offset_top = -232
		card.offset_right = 515
		card.offset_bottom = 240
	if next == "": return
	match next:
		"menu":
			line("ROADWARD     /     ДНЕВНИК ПУТНИКА", 14, AMBER)
			line("Дальняя дорога", 38)
			if not playing:
				line("«Если найдёшь Северный Фонарь — передай, что мы не забыли».", 18)
			if pending_invite and not playing:
				button("Принять приглашение Steam", _steam_start.bind(false,pending_invite))
			if playing:
				if host_active:
					var code := str(steam_trip.session_code) if steam_trip.lobby else discovery.code
					if not code.is_empty():
						button(tr("Код поездки · %s") % code,func(): DisplayServer.clipboard_set(code); message("Код скопирован."))
				if host_active and steam_trip.lobby:
					button("Пригласить друга в Steam",steam_trip.invite_friends)
					button("Скопировать номер лобби",func(): DisplayServer.clipboard_set(str(steam_trip.lobby)); message("Номер скопирован."))
				button("Вернуться в дорогу", show_page.bind(""))
				if not passenger:
					button("Сохранить поездку", save_trip)
				button("Завершить поездку", finish_trip)
			else:
				button("По письму на север", start_trip.bind(false))
				button("Бесконечная дорога", start_trip.bind(true))
				button("Водитель и машина",show_page.bind("player"))
				button("Продолжить сохранённую поездку", restore_trip)
				button("Вместе в дорогу", show_page.bind("network"))
			button("Управление и настройки", show_page.bind("settings"))
		"player":
			card.hide()
			player_editor = PlayerEditor.new()
			card.get_parent().add_child(player_editor)
			player_editor.setup(self)
		"bindings": Preferences.bindings_page(self)
		"sleep":
			line("Ночлег",30)
			line(sleep_offer.summary,18)
			button("Устроиться на ночлег",confirm_sleep).name = "ConfirmSleep"
			button("Спать до бодрости",func():
				sleep_offer = journey.sleep_preview(sleep_offer.place,true)
				show_page("sleep"))
			button("Передумать",show_page.bind(""))
		"prival_map":
			var sheet := TextureRect.new()
			sheet.texture = load("res://assets/prival/prival_map.png")
			sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			sheet.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			sheet.custom_minimum_size = get_viewport().get_visible_rect().size * Vector2(.64,.62)
			body.add_child(sheet)
			button("Свернуть план",show_page.bind(""))
		"north": Journey.NorthPanel.render(self)
		"prival":
			line(place_target.interaction_title(Station.context(car,journey)),26)
			var words: String = town.schedule_text(journey.hour) if place_id=="square" else Act.greeting(journey,place_id)
			line(place_reply if not place_reply.is_empty() else words,18)
			if place_id == "square": button("Развернуть план Привала",show_page.bind("prival_map"))
			var choices := Act.options(journey,place_id)
			for id in choices:
				button(choices[id],choose_prival.bind(id)).name = "Reply_"+str(id)
			button("Закончить",show_page.bind(""))
		"local_story":
			line(story_title,28)
			line(story_text,18)
			button("Закрыть",show_page.bind(""))
		"dialogue":
			var greeting: String
			if speaker.kind == "traveler":
				var story: bool = not journey.endless and journey.north.is_empty() and speaker_chapter < journey.PEOPLE.size()
				var nameplate: String = journey.PEOPLE[speaker_chapter] if story else "Путник"
				var role := str(speaker.get_parent().get_meta("resident_role",""))
				if (world.prival_enabled or Act.waybill_pending(journey)) and speaker_chapter == 0:
					nameplate = "Дежурный почты" if Act.waybill_pending(journey) and journey.stop_number()==1 else "Путник"
				if not role.is_empty(): nameplate = tr(nameplate)+" · "+tr(role)
				line(nameplate,28)
				greeting = journey.REQUESTS[speaker_chapter] if story else "Доброго пути!"
				if (world.prival_enabled or Act.waybill_pending(journey)) and speaker_chapter == 0:
					greeting = Act.waybill_greeting(journey) if Act.waybill_pending(journey) else "Доброго пути!"
			else:
				line("Радистка Нина",28)
				greeting = journey.camp_dialogue()
			line(greeting if dialogue_answer.is_empty() else dialogue_answer,18)
			var replies: Dictionary = dialogue_choices()
			var index := 1
			for id in replies:
				button("%d · %s" % [index, tr(replies[id])], choose_reply.bind(id))
				index += 1
		"settings": Preferences.settings_page(self)
		"audio": Preferences.audio_page(self)
		"voice": Preferences.voice_page(self)
		"stereo":
			stereo = preload("res://scripts/ui/stereo.gd").new()
			body.add_child(stereo)
			stereo.setup(self)
		"controls": Preferences.controls_page(self)
		"network":
			line("Совместная поездка", 30)
			line("Подключитесь по коду поездки или примите приглашение в Steam.")
			button("Создать поездку в Steam",_steam_start.bind(true,0))
			address = LineEdit.new()
			address.placeholder_text = tr("Код из 6 символов или номер лобби")
			body.add_child(address)
			button("Войти в Steam",_join_steam_code)
			button("Продолжить поездку в Steam",_resume_steam)
			button("Прямое подключение по IP",show_page.bind("lan"))
			button("Назад",cancel_join)
		"lan":
			line("Прямое подключение",30)
			line("До четырёх человек в одной машине. Хост ведёт, пассажиры помогают на остановках. Для прямого подключения нужен доступ к UDP-порту 27844.")
			address = LineEdit.new()
			address.placeholder_text = tr("Код из 6 символов или IP-адрес")
			body.add_child(address)
			button("Вести машину • создать игру", start_host)
			button("Продолжить поездку в сети",_resume_lan)
			button("Сесть пассажиром • подключиться", join_host)
			button("Назад", cancel_join)
		"field":
			field_menu = FieldMenu.new()
			body.add_child(field_menu)
			field_menu.tab_changed.connect(func(id):
				field_tab = id
				audio.play("pages",car._camera.global_position,-18))
			field_menu.setup(self,field_tab)
		"shelf":
			line("Блокнот на полке",28)
			var scroll := ScrollContainer.new()
			scroll.custom_minimum_size.y = minf(270,get_viewport().get_visible_rect().size.y*0.39)
			body.add_child(scroll)
			var entry := Label.new()
			entry.name = "JournalEntry"
			entry.text = remote_journal if passenger else journey.journal_text()
			entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			entry.add_theme_font_override("font",preload("res://scripts/ui/journal_font.tres"))
			scroll.add_child(entry)
			button("Закрыть",show_page.bind(""))
		"navigator":
			line("Навигатор",28)
			route_map = RouteMap.new()
			route_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_navigator_layout()
			body.add_child(route_map)
			route_map.set_navigation(journey.navigator_mode)
			update_map()
			var modes := HBoxContainer.new()
			body.add_child(modes)
			for id in journey.field_actions("navigator"):
				button(journey.field_actions("navigator")[id], dispatch_action.bind("navigator",id), modes)
			button("Закрыть",show_page.bind(""))
		"forecast":
			line("Радиосводка",30)
			line(car.forecast_text())
			button("Закрыть",show_page.bind(""))
		"actions":
			line(OBJECT_NAMES.get(context_kind,"Взаимодействие"),30)
			if context_kind == "encounter": line(journey.event_hint(),18)
			if context_kind == "dashboard":
				line("").name = "DashboardStatus"
				line("").name = "DashboardMotion"
				if passenger:
					button("Выйти из машины",func():
						show_page("")
						cabin_command("exit")).name = "PassengerExit"
				button("Музыка  ·  диски и кассеты",show_page.bind("stereo")).name = "Records"
				_refresh_dashboard()
			var options := object_actions(context_kind)
			for id in options:
				button(options[id],take_action.bind(id))
			button("Вернуться в дорогу",show_page.bind(""))
	notice = line(feedback, 15, AMBER)
	var first := body.find_children("*","Button",true,false)
	if next not in ["field","audio","voice","controls"] and not first.is_empty(): first[0].grab_focus()

func _refresh_dashboard() -> void:
	var status := body.get_node_or_null("DashboardStatus") as Label
	if not status: return
	status.text = remote_status if passenger else journey.status_text()
	var speed: float = target_speed if passenger else car.speed
	body.get_node("DashboardMotion").text = tr("%d км/ч   ·   %.2f км от АЗС") % [roundi(absf(speed)*3.6),car.position.length()/1000]

func update_map() -> void:
	if page == "field" and is_instance_valid(field_menu):
		field_menu.update_map()
		route_map = field_menu.map_view
	if is_instance_valid(route_map):
		route_map.prival = world.prival_enabled
		route_map.set_waybill(Act.waybill_pending(journey))
		route_map.set_north(journey)
		route_map.branch = remote_route if passenger else journey.route
		route_map.destination = journey.destination
		if world.prival_enabled:
			route_map.square_position = world.station_transform(0)*Vector3(Town.SQUARE.x,0,Town.SQUARE.y)
	if page == "navigator" and is_instance_valid(route_map):
		var edge: String = remote_segment if passenger else journey.segment_id
		var visits: Dictionary = remote_visits if passenger else journey.stop_visits
		var camp_known: bool = remote_camp_known if passenger else journey.camp_stories.has(world.camp_id())
		route_map.set_route(world.graph, car.global_position, car.rotation.y, edge, visits, camp_known, journey.route_task)

func message(s:String) -> void:
	feedback = tr(s)
	notice_seconds = 5.0
	if is_instance_valid(notice): notice.text = feedback

func start_trip(endless:bool) -> void:
	journey.new_game(endless)
	if not host_active and not passenger: journey.inventory.starter_belt()
	var model := str(settings.get_value("player","vehicle_id","wagon"))
	journey.vehicle_id = model if Vehicle.Config.available().has(model) else "wagon"
	for id: String in Catalog.STARTER_RECORDS:
		if journey.inventory.add(id,1,"shelf"):
			journey.inventory.first(id,false).secured = true
			journey.records.append(Catalog.RECORDS[id.get_slice("@",1).to_int()])
	journey.appearance = Appearance.from_settings(settings)
	if not endless and not host_active and not passenger:
		journey.route_seed = 107
		Act.start(journey,settings.get_value("story","relay_key",false))
		world.configure(journey.route_seed,false)
		var lane: Curve3D = world.graph.curves["south/station"]
		var point := lane.sample_baked(55.0)
		var forward := point.direction_to(lane.sample_baked(53.0))
		journey.route_pose = {"edge_id":"south/station","arc_m":55.0,"direction":-1,"lateral_m":0.0,"heading":atan2(-forward.x,-forward.z)}
	elif not endless and host_active:
		Act.start_convoy(journey,true)
	begin()
	if host_active and Act.waybill_pending(journey): message("Почта у экипажа. Покажите накладную дежурному на первой станции.")
	elif not journey.prival_act.is_empty(): message("Письмо Веры привело тебя в Привал за вещами дяди. Его дом за площадью.")

func begin() -> void:
	field_tab = "backpack"
	riders.reset()
	timeline.clear()
	car.passenger_view = passenger
	car.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF if passenger else Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	car.remote_driver.clear()
	if is_instance_valid(town): town.free()
	if is_instance_valid(_parked_town): _parked_town.free()
	world.set_prival(not passenger and not host_active and not journey.prival_act.is_empty())
	world.trip = journey
	awaiting_snapshot = passenger
	sync_screen.visible = passenger
	if passenger:
		# Do not generate the local player's random road while waiting for the host's seed.
		connection_time = 0.0
		car.configure_trip(journey)
		car.reset_pose(0.0)
		car.local_seat = 0
		_start_presentation()
		return
	world.configure(journey.route_seed,journey.endless,journey.legacy_stations)
	car.configure_trip(journey)
	car.reset_pose(journey.distance)
	car.local_seat = 0
	car.position.x = journey.car_x
	car.rotation.y = journey.car_heading
	if not journey.route_pose.is_empty() and not world.graph.ensure_edge(journey.route_pose.edge_id) and journey.route_pose.has("x") and journey.route_pose.has("z"):
		var point := Vector3(journey.route_pose.x,0,journey.route_pose.z)
		var nearest := ""
		var distance := INF
		for road_id: String in world.graph.local_edges(point,20000):
			var curve: Curve3D = world.graph.curves[road_id]
			var gap := point.distance_squared_to(curve.get_closest_point(point))
			if gap<distance:
				distance = gap
				nearest = road_id
		if not nearest.is_empty():
			var curve: Curve3D = world.graph.curves[nearest]
			journey.route_pose = {"edge_id":nearest,"arc_m":curve.get_closest_offset(point),"heading":journey.car_heading,"direction":1,"lateral_m":0.0}
	if journey.route_pose.is_empty() or not world.graph.ensure_edge(journey.route_pose.edge_id):
		car.restore_legacy_route(journey.segment_id)
	else:
		car.apply_route_pose(journey.route_pose)
		car.restore_driver(journey.route_pose)
	journey.distance = car.distance
	update_environment(journey.route, journey.hour, journey.game_day(),true)
	# Resolve regional radio only after restoring the route's weather and biome.
	if not journey.vehicle_state.is_empty():
		car.apply_vehicle_snapshot(journey.vehicle_state)
		var playing_record := car.playback_state()
		playing_record.seconds = journey.playback_seconds
		if playing_record.playing or not playing_record.title.is_empty() or playing_record.seconds>0.0:
			car.apply_playback_state(playing_record)
	if not journey.route_pose.has("chassis_y"):
		# Older slots store plan coordinates. Seat the chassis on the rebuilt road.
		car.position.y = world.ground_height(car.position.x, car.position.z)
		car._rest_suspension()
	car._update_camera(1.0, false)
	car.reset_physics_interpolation()
	world.refresh_pickups()
	update_location()
	_start_presentation()

func _start_presentation() -> void:
	playing = true
	var role := "client" if passenger else "host" if host_active else "solo"
	var transport := "offline" if role == "solo" else "steam" if steam_trip.lobby else "enet"
	frames.begin(role,transport)
	trail.reset()
	voice.reset()
	playtest.begin(role)
	if not awaiting_snapshot: playtest.observe(self)
	autosave_time = 0
	message("")
	show_page("")
	refresh()
	car.warm_headlights()

func restore_trip() -> void:
	if journey.load_game(): begin()
	else: message("Не удалось открыть сохранение.")

func _save(background := false) -> bool:
	if passenger: return false
	journey.vehicle_state = car.vehicle_snapshot()
	journey.playback_seconds = car.playback_state().seconds
	return journey.save_game(COOP_SAVE if host_active else Journey.PERSIST_PATH,background)

func _finish_pour() -> void:
	if not playing: return
	if passenger:
		riders.release_hold()
		return
	playtest.record("use",journey.current_stop_id)
	audio.action("pour",car.global_position)
	if car.driver.pouring: car.driver.hold_pour(false)
	else: car.show_driver_action("pour")
	if not _save(): message("Не удалось сохранить поездку.")
	refresh()

func save_trip() -> void:
	if not passenger: update_location()
	message("Поездка сохранена." if _save() else "Не удалось записать сохранение.")

func finish_trip() -> void:
	if playing and not passenger and not _save():
		message("Не удалось сохранить поездку.")
		return
	disconnect_game("")

func _steam_invite(id:int) -> void:
	if id <= 0 or joining or id == steam_trip.lobby: return
	pending_invite = id
	if playing:
		message("Получено приглашение Steam. Завершите поездку, чтобы принять его.")
	else:
		show_page("menu")

func _join_steam_code() -> void:
	if joining: return
	var code := address.text.strip_edges().to_upper()
	if not Session.valid(code):
		_steam_start(false,code.to_int())
		return
	joining = true
	connection_time = 0
	steam_trip.join_code(code)

func _resume_steam() -> void:
	if joining: return
	resume_host = true
	_steam_start(true,0)

func _resume_lan() -> void:
	if joining: return
	resume_host = true
	start_host()

const Appearance := preload("res://scripts/driver/appearance.gd")

func _profile() -> Dictionary:
	return Appearance.profile(settings)

func _release_player(id: int) -> void:
	_last_probe.erase(id)
	riders.release(id)
	trail.release(id)
	voice.release(id)
	peer_last_action.erase(id)
	peer_keys.erase(id)
	last_payload.erase(id)

func _peer_left(id: int) -> void:
	_release_player(id)
	if crew.erase(id): car.passengers.sync(car,crew,1)

@rpc("any_peer","call_remote","reliable")
func request_seat(protocol := "") -> void:
	var peer := multiplayer.get_remote_sender_id()
	if protocol!=Session.PROTOCOL:
		if host_active: multiplayer.multiplayer_peer.disconnect_peer(peer)
		return
	if host_active and playing and not crew.has(peer):
		offer_seat.rpc_id(peer,journey.inventory.trip_id)

@rpc("authority","call_remote","reliable")
func offer_seat(trip_id: String) -> void:
	if not passenger or not SeatKeys.valid(trip_id): return
	var profile := _profile()
	join_seat.rpc_id(1,profile.title,profile.look,seat_keys.read(trip_id))

@rpc("authority","call_remote","reliable")
func remember_seat(trip_id: String, key: String) -> void:
	if not passenger: return
	if not seat_keys.remember(trip_id,key):
		message(tr("Не удалось сохранить данные для возврата в поездку."))
	request_snapshot.rpc_id(1)

@rpc("any_peer","call_remote","reliable")
func join_seat(title: String, look: Dictionary, key: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not host_active or not playing or crew.has(peer) or title.length()>18 or not Appearance.valid(look): return
	look = Appearance.normalize(look)
	if not key.is_empty() and not SeatKeys.valid(key): return
	if key in peer_keys.values():
		multiplayer.multiplayer_peer.disconnect_peer(peer)
		return
	var free := [0,1,2]
	for member: Dictionary in crew.values(): free.erase(member.seat)
	if free.is_empty(): return
	var seat: int = free[0]
	title = title.strip_escapes().strip_edges()
	if title.is_empty(): title = tr("Пассажир %d") % (seat+1)
	if key.is_empty() or not journey.inventory.has_passenger(key): key = SeatKeys.issue()
	if not journey.inventory.register_passenger(key):
		multiplayer.multiplayer_peer.disconnect_peer(peer)
		return
	peer_keys[peer] = key
	crew[peer] = {"title":title,"seat":seat,"look":look}
	_sync_crew()
	remember_seat.rpc_id(peer,journey.inventory.trip_id,key)

func _sync_crew() -> void:
	crew[1].look = journey.appearance
	crew[1].outfit = journey.inventory.outfit()
	for peer: int in peer_keys:
		crew[peer].outfit = journey.inventory.passenger_outfit(peer_keys[peer])
	riders.sync(riders.poses())

func _begin_host() -> void:
	host_active = true
	var profile := _profile()
	profile.seat = -1
	if profile.title.is_empty(): profile.title = tr("Водитель")
	crew = {1:profile}
	if resume_host:
		resume_host = false
		if not journey.load_game(COOP_SAVE):
			disconnect_game("Не удалось открыть сохранение.")
			return
		journey.inventory.enable_coop(false)
		begin()
	else:
		start_trip(false)
		journey.inventory.enable_coop(true)
	_sync_crew()

func _steam_start(driver:bool, id:int) -> void:
	if joining or playing: return
	if not driver and id <= 0:
		message("Введите номер лобби.")
		return
	if not driver: frames.join_started()
	joining = true
	connection_time = 0
	pending_invite = 0
	message("Подключаемся к Steam…")
	if driver: steam_trip.create_trip()
	else: steam_trip.join_trip(id)

func _steam_ready(peer:MultiplayerPeer, driver:bool) -> void:
	multiplayer.multiplayer_peer = peer
	if driver:
		joining = false
		_begin_host()
		if host_active: message(tr("Код поездки · %s") % steam_trip.session_code)
	else:
		connection_time = 0

func disconnect_game(note:String) -> void:
	playtest.finish()
	frames.finish()
	awaiting_snapshot = false
	sync_screen.hide()
	journey.finish_save()
	audio.stop()
	voice.reset()
	discovery.close()
	resume_host = false
	joining = false
	passenger = false
	host_active = false
	playing = false
	riders.reset()
	timeline.clear()
	_last_probe.clear()
	peer_last_action.clear()
	peer_keys.clear()
	last_payload.clear()
	crew.clear()
	car.passengers.sync(car,crew,1)
	car.passengers.set_hands([])
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	steam_trip.leave()
	World.Weather.real_seconds_per_game_minute = float(settings.get_value("time","scale",2.0))
	feedback = tr(note)
	show_page("menu")

func cancel_join() -> void:
	disconnect_game("")

func start_host() -> void:
	if joining: return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 3) != OK:
		resume_host = false
		message("Не удалось открыть порт.")
		return
	multiplayer.multiplayer_peer = peer
	_begin_host()
	if host_active and discovery.host(): message(tr("Код поездки · %s") % discovery.code)

func join_host() -> void:
	if joining: return
	frames.join_started()
	var addr := address.text.strip_edges()
	if Session.valid(addr.to_upper()):
		joining = discovery.search(addr.to_upper())
		connection_time = 0
		message("Ищем поездку…" if joining else "Ошибка подключения")
		return
	_join_address(addr)

func _join_address(addr: String) -> void:
	joining = false
	if addr.is_empty():
		message("Введите IP-адрес водителя.")
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(addr, PORT) != OK:
		message("Проверьте адрес водителя.")
		return
	joining = true
	connection_time = 0
	multiplayer.multiplayer_peer = peer
	message("Подключаемся…")

func _connected() -> void:
	joining = false
	passenger = true
	journey.new_game(false)
	remote_actions.clear()
	remote_find.clear()
	remote_distance = 0
	last_snapshot = -1
	remote_visits.clear()
	remote_camp_known = false
	begin()
	request_seat.rpc_id(1,Session.PROTOCOL)

func take_action(id:String) -> void:
	var kind := context_kind if page == "actions" else field_tab
	if page == "actions" and kind != "dashboard":
		if not is_instance_valid(context_target) or Station.select(car,journey) != context_target: return
	elif page != "actions" and page != "field": return
	dispatch_action(kind,id)

func cabin_access(id:String) -> bool:
	return playing and not car.on_foot and journey.field_actions("dashboard").has(id)

func dispatch_action(kind:String,id:String) -> void:
	if not object_actions(kind).has(id): return
	if id.begins_with("kit/salvage/"):
		show_page("")
		trail._send("salvage",id.get_slice("/",2).to_int())
		return
	if page!="":
		playtest.action(id,journey.current_stop_id)
		audio.action(id,car._camera.global_position)
	if id == "forecast":
		show_page("forecast")
		return
	if passenger:
		request_action.rpc_id(1,kind,id,journey.inventory.revision)
	else:
		apply_action(kind,id)

func apply_action(kind:String,id:String, local := true) -> void:
	if id.begins_with("road/"):
		var photo: String = journey.route_task.get("target","") if id == "road/finish" and journey.route_task.get("kind") == "photo" else ""
		var reply := World.RoadTasks.perform(journey,world.graph,kind,id)
		if reply.is_empty(): return
		playtest.road_task(journey.route_task,journey.current_stop_id)
		if not photo.is_empty(): Album.capture(get_viewport(),hud,photo)
		message(reply)
		if not _save(): message("Не удалось сохранить поездку.")
		show_page("")
		refresh()
		return
	if kind == "backpack" and id.begins_with("use_"):
		message(StopMemory.use(journey,id.trim_prefix("use_")))
		if not _save(): message("Не удалось сохранить поездку.")
		if page == "field": field_menu.refresh()
		refresh()
		return
	if journey.field_actions(kind).has(id):
		var changed: bool = journey.perform_field_action(kind,id)
		if not journey.item_feedback.is_empty(): message(journey.item_feedback)
		if not changed: return
		if local and not journey.item_animation.is_empty():
			if page=="field" and id.begins_with("kit/consume/"): show_page("")
			car.show_driver_action(journey.item_animation,id)
		elif local and id in ["open_navigator","open_notebook","kit/heat","kit/load"]:
			car.driver.play_action(id)
		if id in ["open_navigator","open_notebook"]:
			show_page("navigator" if id == "open_navigator" else "shelf")
		else:
			if not _save(): message("Не удалось сохранить поездку.")
			if page == "field": field_menu.refresh()
			else: show_page(page)
		refresh()
	else: local_action(id)

func pack_text() -> String:
	var contents := PackedStringArray([journey.needs_text(),
		tr("Продукты  ×%d      Вода  ×%d      Похлёбка  ×%d") % [journey.food,journey.water,journey.meals],
		tr("Лом  ×%d      Запчасти  ×%d") % [journey.scrap,journey.parts],
		tr("Монеты  ×%d      Жетоны  ×%d") % [journey.coins,journey.tokens],
		tr("Фотоаппарат  ·  Походная рация")
	])
	if journey.held_fuel > 0: contents.append(tr("В руках канистра · %.1f%% бака") % journey.held_fuel)
	if journey.parcel_destination >= 0: contents.append(tr("Посылка до остановки №%d") % journey.parcel_destination)
	if journey.field_pack_slots() > 0: contents.append(journey.field_pack_text())
	var cargo := Act.cargo_text(journey)
	if not cargo.is_empty(): contents.append(cargo)
	var finds: String = StopMemory.pack_text(journey)
	if not finds.is_empty(): contents.append(finds)
	return "\n".join(contents)

func object_actions(kind:String) -> Dictionary:
	var source: Dictionary = remote_actions if passenger else menu_actions()
	var choices := {}
	for id in OBJECT_ACTIONS.get(kind, []):
		if source.has(id): choices[id] = source[id]
	choices.merge(journey.field_actions(kind))
	for option: String in choices.keys():
		if option in ["kit/wash","kit/heat","kit/load","cast_fishing","feed","service"] or option.begins_with("kit/consume/") or option.begins_with("kit/start/"):
			choices.erase(option)
	choices.merge(World.RoadTasks.actions(journey,world.graph,kind))
	if kind == "backpack":
		var held = journey.inventory.in_hand()
		if not trail.Hand.dismantle(journey,held).is_empty():
			choices["kit/salvage/%d"%held.uid] = tr("Разобрать на лом · ")+Catalog.label(held.id)
		for item_id: String in journey.found_items:
			if Catalog.is_media(item_id): choices["use_"+item_id] = Catalog.label(item_id)+" · "+Catalog.purpose(item_id)
	if passenger: choices.erase("rescue")
	if kind in ["dashboard","backpack"]: choices.forecast = tr("Рация · прогноз по курсу")
	return choices

func open_object(kind:String, target:Node3D = null) -> void:
	context_kind = kind
	context_target = target
	show_page("actions")

func menu_actions() -> Dictionary:
	var choices: Dictionary = journey.actions()
	choices.erase("explore")
	choices.erase("branch")
	return choices

func update_location() -> void:
	journey.car_x = car.position.x
	journey.vehicle_stranded = world.water_depth(car.position.x,car.position.z) > 0.9
	journey.car_heading = car.rotation.y
	journey.route_pose = car.route_pose()
	if car.on_foot:
		journey.route_pose.merge(car.walking_save())
	journey.segment_id = journey.route_pose.edge_id
	journey.record_explored_edge(journey.segment_id)
	var position_to_check: Vector3 = car._camera.global_position if car.on_foot else car.global_position
	journey.walking_station = walking_station_at(position_to_check) if car.on_foot else -2
	journey.current_stop_id = world.stop_at(position_to_check, journey.segment_id)
	if journey.signed_stop_id != journey.current_stop_id:
		journey.signed_stop_id = ""
	var near_camp: bool = journey.current_stop_id == world.camp_id()
	# Nina needs a separate trip to tune the radio between the last two visits.
	var away_on_trip: bool = not car.on_foot and car.traveled_length > 0 and not near_camp
	journey.camp_presence(world.camp_id(), not away_on_trip)

func walking_station_at(point: Vector3) -> int:
	var number := maxi(0,roundi(-point.z/Journey.STOP))
	var station: Vector3 = world.station_transform(number)*Vector3(10,0,0)
	return number if Vector2(point.x-station.x,point.z-station.z).length() <= Journey.NEAR else -1

func dialogue_choices() -> Dictionary:
	if passenger: return riders.replies
	return available_replies(speaker.kind,speaker_chapter)

func available_replies(kind: String, chapter_at_start: int) -> Dictionary:
	if kind != "traveler": return journey.camp_choices()
	var choices := {}
	if world.prival_enabled and not journey.prival_act.get("cargo",false): return {"leave":tr("До встречи.")}
	if Act.waybill_pending(journey):
		if journey.stop_number()==1 and journey.actions().has("deliver"):
			choices.deliver = tr("Показать сопроводительный лист")
		else:
			choices.road_story = tr("Как вам дорога?")
		choices.leave = tr("До встречи.")
		return choices
	var available: Dictionary = journey.actions()
	for id: String in ["talk","deliver"]:
		if chapter_at_start == journey.chapter and available.has(id): choices[id] = tr("Я помогу.") if id == "talk" else available[id]
	choices.road_story = tr("Как вам дорога?")
	choices.leave = tr("До встречи.")
	return choices

func choose_reply(id:String) -> void:
	if page != "dialogue": return
	if not is_instance_valid(speaker) or car._camera.global_position.distance_to(speaker.global_position) > 3.8:
		show_page("")
		return
	if id == "leave":
		car.driver.play_action("wave")
		show_page("")
	elif id == "road_story" and speaker.kind == "traveler":
		car.driver.play_action("read")
		dialogue_answer = speaker.road_story(speaker_chapter,journey)
		show_page("dialogue")
	elif dialogue_choices().has(id):
		if passenger:
			riders.send("reply/"+id,speaker.kind,speaker.global_position)
			return
		dialogue_answer = journey.act(id) if speaker.kind == "traveler" else journey.camp_reply(id)
		if not _save(): message("Не удалось сохранить поездку.")
		show_page("dialogue")
	refresh()

func local_action(id:String, animate_driver := true) -> void:
	if not menu_actions().has(id): return
	var can_capture:bool = id == "photo" and journey.actions().has(id)
	var result:String = journey.act(id)
	if can_capture:
		Album.capture(get_viewport(),hud,"%d/%d" % [journey.route,journey.stop_number()])
	if id == "rescue": car.reset_pose(journey.distance)
	message(result)
	if playing:
		update_location()
		if not _save(): message(tr("Не удалось сохранить поездку."))
	if animate_driver and id in ["eat","drink","rest","tea"]:
		show_page("")
		car.show_driver_action(id)
	else:
		if animate_driver: car.driver.play_action(id)
		if page == "field": field_menu.refresh()
		else: show_page(page)
	refresh()


@rpc("any_peer", "call_remote", "reliable")
func request_action(kind:String,id:String,revision:int) -> void:
	if not host_active or not playing or revision<0 or kind.length()>256 or id.length()>64: return
	var sender := multiplayer.get_remote_sender_id()
	if not peer_keys.has(sender): return
	var now := Time.get_ticks_msec()
	if now - int(peer_last_action.get(sender,-1000)) < 30: return
	if kind.begins_with("slot:"):
		if id=="collect": _collect_shared(kind,revision,sender)
		return
	if revision!=journey.inventory.revision: return
	if id == "rescue": return
	if peer_walking(sender):
		if kind in ["dashboard","navigator"] or id.begins_with("use_"): return
		if kind=="backpack" and id.begins_with("kit/move/"):
			var bag = journey.inventory
			var shared = bag.find(id.get_slice("/",2).to_int())
			# Shared stacks are visible outside the passenger's private profile.
			# On foot the player must use the actual container within reach.
			if bag.cabin_storage(id.get_slice("/",3)) or (shared and bag.cabin_storage(shared.place)): return
	if id.begins_with("use_") and not Catalog.is_media(id.trim_prefix("use_")): return
	if kind not in ["backpack","dashboard","navigator","craft","clothing"]: return
	if id in ["eat","drink","feed","cook","tea","service","kit/wash","kit/heat","kit/load"] or id.begins_with("kit/consume/") or id.begins_with("kit/start/"): return
	if kind == "navigator" and not journey.field_actions("dashboard").has("open_navigator"): return
	if absf(car.speed)>0.5 and id not in ["open_notebook","open_navigator","nav_course","nav_junctions","nav_marks"]: return
	if id in ["open_notebook","open_navigator"]:
		if kind != "dashboard" or not journey.field_actions(kind).has(id): return
		peer_last_action[sender] = now
		open_cabin_page.rpc_id(sender,id)
		return
	var result: Dictionary = journey.inventory.with_passenger(peer_keys[sender],_act_for_rider.bind(kind,id))
	if result.is_empty(): return
	peer_last_action[sender] = now
	if id == "photo": riders.take_photo.rpc_id(sender,"%d/%d" % [journey.route,journey.stop_number()])
	if id == "rescue": car.reset_pose(journey.distance)
	update_location()
	_finish_rider_action(sender,result.note)

func _act_for_rider(kind: String, id: String) -> Dictionary:
	if id.begins_with("kit/salvage/"): return {}
	if not object_actions(kind).has(id) or id == "forecast": return {}
	if kind == "backpack" and id.begins_with("use_"):
		return {"note":StopMemory.use(journey,id.trim_prefix("use_"))}
	if journey.field_actions(kind).has(id):
		if not journey.perform_field_action(kind,id): return {}
		return {"note":journey.item_feedback}
	return {"note":journey.act(id)}

func _remember_relay_key() -> void:
	if journey.north.get("ending")=="relay" and not settings.get_value("story","relay_key",false):
		preference("story","relay_key",true)

func _finish_rider_action(sender: int, note: String) -> void:
	_remember_relay_key()
	if not _save(): message(tr("Не удалось сохранить поездку."))
	_sync_crew()
	if page == "field": field_menu.refresh()
	refresh()
	action_feedback.rpc_id(sender,note)

@rpc("authority","call_remote","reliable")
func open_cabin_page(id:String) -> void:
	if passenger and cabin_access(id): show_page("navigator" if id == "open_navigator" else "shelf")

@rpc("authority", "call_remote", "reliable")
func action_feedback(note:String) -> void:
	if passenger and page=="north" and Journey.NorthPanel.receive(self,note): return
	if passenger: message(note)

# A passenger can help with the find the driver is actually examining.
# The same ray, slot identity and revision are checked again on the host.
func _shared_target() -> Node3D:
	if not playing or not car.on_foot or page != "" or absf(car.speed)>0.5: return null
	var target = Station.select(car,journey)
	if not target or target.kind!="pickup" or target.get_parent().item.is_empty(): return null
	return target

func shared_find() -> Dictionary:
	var target := _shared_target()
	if not target: return {}
	var slot = target.get_parent()
	return {"key":slot.key,"revision":slot.revision(journey),"label":slot.label(journey)}

func _collect_shared(key: String, revision: int, sender: int) -> void:
	var target := _shared_target()
	if not target: return
	var slot = target.get_parent()
	if slot.key!=key or slot.revision(journey)!=revision: return
	peer_last_action[sender] = Time.get_ticks_msec()
	var collect := Callable(target,"interact").bind(Station.context(car,journey),"collect/%d"%revision)
	var note: String = journey.inventory.with_passenger(peer_keys[sender],collect)
	_finish_rider_action(sender,note)

func route_snapshot() -> Dictionary:
	snapshot_sequence += 1
	# Use simulation time so two physics ticks processed in one frame remain evenly spaced.
	var stamp := float(Engine.get_physics_frames())/Engine.physics_ticks_per_second
	return {"sequence":snapshot_sequence, "stamp":stamp,"riders":riders.poses(), "seed":journey.route_seed, "endless":journey.endless,"pose":car.route_pose(),
		"stop_id":journey.current_stop_id, "distance":journey.distance, "speed":car.speed,
		"route":journey.route, "hour":journey.hour,"day":journey.game_day(),
		"clock_scale":World.Weather.real_seconds_per_game_minute,"absolute_minutes":journey.absolute_minutes(),"elapsed":journey.elapsed,"driver":car.driver_state()}

func trip_details(peer: int) -> Dictionary:
	if not peer_keys.has(peer): return {}
	var details: Dictionary = journey.inventory.with_passenger(peer_keys[peer],_rider_details.bind(peer,shared_find()))
	var hands := []
	if car.on_foot:
		for stack in journey.inventory.stacks:
			if stack.place == "hand": hands.append(stack.id.get_slice("@",0))
	details.hands = hands
	return details

func _rider_details(peer: int, find: Dictionary) -> Dictionary:
	var equipment: Dictionary = journey.field_snapshot()
	equipment.appearance = crew[peer].look.duplicate()
	for stack: Dictionary in equipment.inventory.stacks:
		if stack.has("freshness"): stack.freshness = ceilf(stack.freshness*1000.0)/1000.0
		if stack.has("temperature"): stack.temperature = snappedf(stack.temperature,.1)
	equipment.inventory.mood = snappedf(equipment.inventory.mood,.01)
	var shared := {}
	for key in SHARED_FIELDS: shared[key] = journey.get(key)
	shared.dirt = roundf(journey.dirt)
	shared.mud = roundf(journey.mud)
	for key in ["energy","satiety","hydration","restedness"]:
		shared[key] = snappedf(journey.get(key),0.1)
	return {"crew":riders.roster(),"find":find,"stop_changes":journey.stop_changes.duplicate(true),"found_items":journey.found_items.duplicate(),"equipment":equipment,"shared":shared.duplicate(true),"camp":[journey.camp_distance,journey.camp_route,journey.workshop,journey.garden],
		"discoveries":journey.discoveries.duplicate(), "gathered":journey.gathered.duplicate(), "pack":pack_text(), "status":journey.status_text(), "choices":menu_actions() if absf(car.speed)<0.5 else {},
		"journal":journey.journal_text(), "look":appearance_data(), "visits":journey.stop_visits.duplicate(),
		"legacy_stations":journey.legacy_stations,"compact_posts":journey.compact_posts,
		"vehicle":car.vehicle_snapshot(),"route_task":journey.route_task.duplicate(true),"north":journey.north.duplicate(true),
		"events_done":journey.events_done.duplicate(true),
		"camp_known":journey.camp_stories.has(world.camp_id())}

@rpc("any_peer", "call_remote", "reliable")
func request_snapshot() -> void:
	var peer := multiplayer.get_remote_sender_id()
	if host_active and peer_keys.has(peer):
		last_payload[peer] = trip_details(peer)
		var initial: Dictionary = last_payload[peer].duplicate()
		initial.playback = car.playback_state()
		initial_snapshot.rpc_id(peer,route_snapshot(),initial)

static func _changed_fields(previous: Dictionary, current: Dictionary) -> Dictionary:
	var patch := {}
	for field in current:
		if not previous.has(field) or previous[field] != current[field]:
			patch[field] = current[field]
	return patch

func _send_snapshots() -> void:
	_send_motion()
	send_details()

func _send_motion() -> void:
	var state := Motion.encode(route_snapshot())
	for peer: int in last_payload:
		motion.rpc_id(peer,state)

func publish_state() -> void:
	if passenger or not playing: return
	refresh()
	if host_active: send_details()
	if not _save(true): message("Не удалось сохранить поездку.")

func send_details() -> void:
	if not host_active or not playing: return
	_sync_crew()
	for peer: int in last_payload:
		var details := trip_details(peer)
		var patch := _changed_fields(last_payload[peer],details)
		if patch.is_empty(): continue
		if patch.has("shared"):
			patch.shared = _changed_fields(last_payload[peer].shared,details.shared)
			if patch.shared.has("dirt"): patch.shared.mud = details.shared.mud
		# Deliver the stopped pose atomically with the local seat change. An
		# unreliable sample may be delayed or lost while the driver brakes.
		if patch.has("crew") and patch.crew.has(peer):
			var prior: Dictionary = last_payload[peer].crew.get(peer,{})
			if prior.get("transition",0) != patch.crew[peer].get("transition",0):
				patch.seat_pose = route_snapshot()
		if patch.has("vehicle") and patch.vehicle.music != last_payload[peer].vehicle.music:
			patch.playback = car.playback_state()
		last_payload[peer] = details
		sync_details.rpc_id(peer,patch)

@rpc("authority", "call_remote", "reliable", 1)
func initial_snapshot(state: Dictionary, details: Dictionary) -> void:
	if not passenger: return
	journey.legacy_stations = details.get("legacy_stations",{})
	journey.compact_posts = details.get("compact_posts",false)
	awaiting_snapshot = false
	var equipment := details.duplicate()
	equipment.erase("vehicle")
	equipment.erase("playback")
	sync_details(equipment)
	timeline.clear()
	last_snapshot = -1
	snapshot(state)
	sync_details({"vehicle":details.vehicle,"playback":details.playback})
	frames.seated()

func _ping_driver(sent_us: int) -> void:
	if passenger and not awaiting_snapshot: measure_link.rpc_id(1,sent_us)

# Only enabled by --network-report on the measuring peer. The echo contains
# the caller's monotonic clock alone and is limited to one reply per half second.
@rpc("any_peer","call_remote","unreliable")
func measure_link(sent_us: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not host_active or not peer_keys.has(peer) or sent_us<=0: return
	var now := Time.get_ticks_msec()
	if now-int(_last_probe.get(peer,-500))<500: return
	_last_probe[peer] = now
	echo_link.rpc_id(peer,sent_us)

@rpc("authority","call_remote","unreliable")
func echo_link(sent_us: int) -> void:
	if passenger: frames.pong(sent_us)

@rpc("authority", "call_remote", "unreliable_ordered")
func motion(rows: Array) -> void:
	if not passenger or awaiting_snapshot: return
	var state := Motion.decode(rows)
	if not state.is_empty(): snapshot(state)

func snapshot(state: Dictionary) -> void:
	if not passenger or awaiting_snapshot or state.sequence <= last_snapshot: return
	last_snapshot = state.sequence
	frames.received(state.sequence)
	if state.get("clock_scale") in [1.0,2.0,5.0] and World.Weather.real_seconds_per_game_minute!=state.clock_scale:
		World.Weather.real_seconds_per_game_minute = state.clock_scale
	var first := timeline.samples.is_empty()
	if first or world.world_seed != state.seed or world.endless != state.endless:
		world.configure(state.seed,state.endless,journey.legacy_stations)
	var resync := timeline.push(state,car.global_position)
	remote_segment = state.pose.edge_id
	remote_stop_id = state.stop_id
	remote_distance = state.distance
	target_speed = state.speed
	remote_route = state.route
	remote_hour = state.hour
	remote_day = state.get("day",0)
	if state.has("absolute_minutes"):
		remote_day = floori(state.absolute_minutes/1440.0)
		remote_hour = fposmod(state.absolute_minutes,1440.0)/60.0
	journey.route_seed = state.seed
	journey.current_stop_id = state.stop_id
	journey.endless = state.endless
	journey.route = remote_route
	journey.distance = remote_distance
	journey.drive_speed = absf(target_speed)
	journey.hour = remote_hour
	journey.elapsed = state.get("elapsed",remote_day*24.0+remote_hour)
	journey.route_pose = state.pose
	if resync:
		sync_screen.show()
		_present_pose(state,true)
		update_environment(remote_route,remote_hour,remote_day,true)
		car._update_camera(1.0,false)
		car.reset_physics_interpolation()
		sync_until = Time.get_ticks_msec() + (80 if first else 300)

func _present_pose(state: Dictionary, teleport: bool) -> void:
	var feet: Vector3 = car.to_global(car._walk_pos) if car.on_foot else Vector3.ZERO
	var facing: float = car.rotation.y + car._look.x
	car.apply_route_pose(state.pose,teleport)
	if car.on_foot:
		car._walk_pos = car.to_local(feet)
		car._look.x = wrapf(facing-car.rotation.y,-PI,PI)
	car.remote_driver = state.driver
	journey.set_meta("driver_prone",state.driver.get("frozen",false))
	if not state.get("riders",{}).is_empty(): riders.sync(state.riders)

func _process(delta: float) -> void:
	if not playing or awaiting_snapshot: return
	if sync_screen.visible and Time.get_ticks_msec() >= sync_until: sync_screen.hide()
	frames.frame(target_speed if passenger else car.speed, last_snapshot if passenger else snapshot_sequence, timeline.resyncs,
		page=="" and not car.on_foot and not interaction.is_menu_open() and not sync_screen.visible)
	if passenger and not timeline.samples.is_empty():
		var frame := timeline.sample(delta)
		_present_pose(frame,false)
		car.sync_passenger_pose(frame.speed,page == "" and not interaction.is_holding(),delta)
		riders.local_tick(delta)
		if car.on_foot:
			var feet: Vector3 = car.to_global(car._walk_pos)
			journey.current_stop_id = world.stop_at(feet,remote_segment)
			journey.walking_station = walking_station_at(feet)
		else: journey.walking_station = -2
		update_environment(remote_route,remote_hour,remote_day)
	playtest.observe(self)

@rpc("authority", "call_remote", "reliable", 1)
func sync_details(details: Dictionary) -> void:
	if not passenger: return
	var reconfigure := false
	if details.has("equipment"):
		reconfigure = journey.vehicle_id != details.equipment.vehicle_id or journey.appearance!=details.equipment.appearance
		if not journey.apply_field_snapshot(details.equipment): return
		if reconfigure: car.configure_trip(journey)
	if details.has("vehicle"):
		car.apply_vehicle_snapshot(details.vehicle)
		journey.music = car.playback_state().title
	if details.has("playback"): car.apply_playback_state(details.playback)
	if details.has("route_task"): journey.route_task = details.route_task
	if details.has("north"):
		journey.north = details.north
		_remember_relay_key()
	if details.has("events_done"): journey.events_done = details.events_done
	if details.has("hands"): car.passengers.set_hands(details.hands)
	if details.has("seat_pose"):
		var stop: Dictionary = details.seat_pose
		snapshot(stop)
		# Present through the moment of the door animation before converting
		# the passenger's local landing into a fixed point on the ground.
		if timeline.cursor < stop.stamp and not timeline.samples.is_empty():
			timeline.cursor = minf(stop.stamp,timeline.samples.back().stamp)
			_present_pose(timeline.sample(0.0),false)
	if details.has("crew"):
		for id: int in crew:
			if not details.crew.has(id): _release_player(id)
		crew = details.crew
		riders.sync({})
	if details.has("shared"):
		for key in SHARED_FIELDS + ["energy","satiety","hydration","restedness"]:
			if details.shared.has(key): journey.set(key,details.shared[key])
	var pickups_changed := false
	for field in ["stop_changes","found_items","discoveries","gathered"]:
		if details.has(field):
			journey.set(field,details[field])
			pickups_changed = true
	if pickups_changed: world.refresh_pickups()
	if details.has("camp"): world.callv("set_camp",details.camp)
	look_state = details.get("look",look_state)
	remote_find = details.get("find",remote_find)
	remote_status = details.get("status",remote_status)
	remote_pack = details.get("pack",remote_pack)
	remote_actions = details.get("choices",remote_actions)
	remote_journal = details.get("journal",remote_journal)
	remote_visits = details.get("visits",remote_visits)
	remote_camp_known = details.get("camp_known",remote_camp_known)
	var changed := details.has("choices") or details.has("pack") or details.has("equipment")
	if page == "field" and (changed or details.has("shared") or details.has("north")): field_menu.refresh()
	elif page=="north" and details.has("north"): show_page("north")
	elif page in ["actions","navigator","shelf"] and changed: show_page(page)
	elif page == "actions" and context_kind == "dashboard": _refresh_dashboard()

func appearance_data() -> Array:
	return [journey.paint_index, roundi(journey.dirt), journey.pet, journey.music, floorf(journey.hour*60.0)/60.0, journey.interior_level, world.last_weather, roundi(journey.fuel)]

func update_environment(route:int, hour:float, day:int, initial := false) -> void:
	var observer: Vector3 = car.to_global(car._walk_pos) if car.on_foot else car.global_position
	var forward: Vector3 = -car.global_basis.z
	var heading := Vector2(forward.x,forward.z)
	world.rain_shelter = 0.0 if initial else car.shelter
	if initial: world.update_world(-observer.z,route,hour,observer.x,day,heading)
	elif passenger: world.stream_client(-observer.z,route,hour,observer.x,day,heading)
	else: world.stream_world(-observer.z,route,hour,observer.x,day,heading)
	if world.prival_enabled:
		var near_town := Vector2(observer.x,observer.z).length() < (420.0 if is_instance_valid(town) else 330.0)
		if near_town:
			if is_instance_valid(_parked_town):
				town = _parked_town
				_parked_town = null
				town.process_mode = Node.PROCESS_MODE_INHERIT
				town.show()
			if not is_instance_valid(town):
				town = Town.new()
				world.add_child(town)
				town.setup(world,journey,car)
				preload("res://scripts/prival/roadside.gd").furnish(town)
			town.update_hour(hour)
		elif is_instance_valid(town):
			town.hide()
			town.process_mode = Node.PROCESS_MODE_DISABLED
			_parked_town = town
			town = null
	journey.observer_xz = Vector2(observer.x,observer.z)
	world.walker_xz = Vector2.INF
	world.walker_visibility = 0.0
	if passenger and car.remote_driver.get("walking",false):
		var walker: Vector3 = car.to_global(car.remote_driver.position)
		world.walker_xz = Vector2(walker.x,walker.z)
		world.walker_visibility = car.remote_driver.get("visibility",0.0)
	elif car.on_foot:
		world.walker_xz = journey.observer_xz
		world.walker_visibility = journey.inventory.protection("visibility")
	car.set_environment_sample(world.environment_sample,journey.tires,journey.tire_type)

func refresh() -> void:
	cabin_items.sync(car,journey)
	if page == "actions" and context_kind == "dashboard": _refresh_dashboard()
	if page == "stereo" and is_instance_valid(stereo): stereo.refresh()
	update_map()
	if playing:
		car.callv("sync_appearance", look_state if passenger else appearance_data())
		if not passenger:
			car.show_cargo(journey.held_fuel > 0, journey.trunk_fuel > 0)
			car.speed_limit_factor = journey.speed_factor()
			world.set_camp(journey.camp_distance,journey.camp_route,journey.workshop,journey.garden)
	var heading:float = wrapf(rad_to_deg(-car.rotation.y),0,360)
	road.text = "%s %03d°" % [tr(["С","СВ","В","ЮВ","Ю","ЮЗ","З","СЗ"][roundi(heading/45)%8]),roundi(heading)%360]
	var warnings := PackedStringArray()
	if journey.fuel < 20: warnings.append(tr("Мало топлива"))
	if journey.oil < 25: warnings.append(tr("Проверьте масло"))
	if journey.tires < 25: warnings.append(tr("Износ шин"))
	resources.text = "   ·   ".join(warnings)
	hint.text = ""
	object_hint.hide()
	if playing and page == "":
		var context := resolve_interaction()
		if not context.is_empty():
			if context.actions.size():
				var primary: Dictionary = context.actions[0]
				hint.text = "%s  %s" % [primary.icon,tr(primary.label)]
				if not learned.has(context.kind):
					hint.text += "   ·   %s / Y" % _binding("rw_use")
					if context.actions.size()>1: hint.text += tr(" Удерживайте для выбора")
			else: hint.text = tr(context.label)
		if not context.is_empty() and car.on_foot and not interaction.is_menu_open():
			var point: Vector3 = context.get("point",context.target.global_position)
			if not car._camera.is_position_behind(point):
				object_hint.text = hint.text
				object_hint.reset_size()
				var bounds := get_viewport().get_visible_rect().size
				object_hint.position = (car._camera.unproject_position(point) + Vector2(12,-36)).clamp(Vector2.ZERO,(bounds-object_hint.size).max(Vector2.ZERO))
				object_hint.show()
				hint.text = ""
		if not learned.has("field"):
			if not hint.text.is_empty(): hint.text += "    ·    "
			hint.text += tr("%s / X · Полевое меню") % _binding("rw_field").to_upper()
		if feedback != "": hint.text += "\n" + feedback

func _physics_process(delta:float) -> void:
	if awaiting_snapshot:
		connection_time += delta
		if connection_time > 15: disconnect_game("Не удалось получить состояние поездки.")
		return
	if notice_seconds > 0 and page == "":
		notice_seconds -= delta
		if notice_seconds <= 0: feedback = ""
	if joining:
		connection_time += delta
		if connection_time > 10: disconnect_game("Водитель не ответил.")
	if playing and not passenger:
		car.driver.hold_pour(interaction._pouring)
		var was_exiting:bool = car.exit_pending
		car.travel_budget = journey.remaining_range()
		var step:float = car.drive(delta,page in ["","dialogue"] and (journey.fuel > 0 or car.on_foot or car.exit_pending), page == "" and not interaction.is_menu_open())
		if was_exiting and not car.exit_pending:
			if car.on_foot:
				face_car()
				playtest.exited(journey.current_stop_id)
			else: message("Водительская дверь заблокирована.")
		journey.drive_speed = absf(car.speed)
		if not car.on_foot and car.traveled_length > 0:
			journey.travel(step,car.traveled_length,false)
		if page in ["","dialogue","actions","field","forecast","navigator","shelf"]:
			journey._advance_clock(delta/(60.0*World.Weather.real_seconds_per_game_minute))

		update_location()
		update_environment(journey.route, journey.hour, journey.game_day())
		if not journey.finish_save(false): message(tr("Не удалось сохранить поездку."))
		autosave_time += delta
		if autosave_time >= 60:
			autosave_time = 0
			_save(true)
		if host_active and crew.size()>1:
			riders.host_tick()
			net_tick += delta
			detail_tick += delta
			if net_tick >= SNAPSHOT_INTERVAL:
				net_tick = fmod(net_tick,SNAPSHOT_INTERVAL)
				_send_motion()
			if detail_tick >= .1:
				detail_tick = fmod(detail_tick,.1)
				send_details()
	elif not playing: car.drive(delta,false)
	if page == "dialogue" and (not is_instance_valid(speaker) or car._camera.global_position.distance_to(speaker.global_position) > 3.8):
		show_page("")
	hud_tick += delta
	if hud_tick >= 1.0/16.0:
		if playing: audio.update(car,world.environment_sample,hud_tick,journey.hour)
		hud_tick = 0
		refresh()

func face_car() -> void:
	car._look = Vector2(atan2(car._walk_pos.x, car._walk_pos.z), -0.22)
	car._update_camera(0, false)
	message("")

func _notification(what:int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and playing and not passenger:
		_save()

func _exit_tree() -> void:
	playtest.finish()
	frames.finish()
	journey.finish_save()

func peer_seat(peer: int) -> int:
	if peer == 1: return 0
	return int(crew[peer].seat)+1 if crew.has(peer) else -1

func peer_walking(peer: int) -> bool:
	if not passenger and peer == 1: return car.on_foot
	if passenger and peer == multiplayer.get_unique_id(): return car.on_foot
	if passenger and peer == 1: return car.remote_driver.get("walking",false)
	return crew.get(peer,{}).get("walking",false)

func peer_position(peer: int) -> Vector3:
	var seat := peer_seat(peer)
	if seat < 0: return Vector3.INF
	if not peer_walking(peer): return car.to_global(car.seat_position(seat))
	if not passenger and peer != 1: return riders.walkers[peer].point
	if passenger and peer != multiplayer.get_unique_id():
		var data: Dictionary = car.remote_driver if peer == 1 else crew[peer]
		return car.to_global(data.get("position",Vector3.ZERO))
	return car.to_global(car._walk_pos)

func cabin_command(id: String) -> void:
	if not playing: return
	if id=="exit": playtest.request_exit(journey.current_stop_id,target_speed if passenger else car.speed)
	audio.action(id,car.global_position)
	riders.send(id)

func descriptor(id:String,label:String,icon:String) -> Dictionary:
	return {"id":id,"label":tr(label),"icon":icon}

func _transfer_choices() -> Array:
	var choices := []
	if not (passenger or host_active): return choices
	var me := multiplayer.get_unique_id()
	if trail.held(me).is_empty(): return choices
	for other: int in crew:
		if me != other and peer_position(me).distance_to(peer_position(other)) <= 3.5:
			choices.append(descriptor("transfer/%d"%other,tr("Передать · %s")%crew[other].title,"↪"))
	return choices

func resolve_interaction() -> Dictionary:
	if not playing or page != "" or car.exit_pending: return {}
	if trail._using.get("verb","")=="siphon": return {}
	if not passenger and car.driver.active_action.begins_with("sleep_"): return {}
	if car.by_fire():
		return {"target":car,"kind":"chair","label":tr("У костра"),"actions":[descriptor("fireside/stand","Встать","↥")],
			"point":car.local_actor().fireside.point+Vector3.UP*.5}
	var target:Node = car
	var kind := "dashboard"
	var title := tr("Приборная панель")
	var actions := []
	var transfers := _transfer_choices()
	var vehicle_options: Dictionary = car.vehicle_actions(car.local_seat,car.on_foot,car._walk_pos)
	var aimed_part: String = car.aimed_vehicle_action(vehicle_options)
	# On a moving entry camera the reticle sweeps over several cabin controls.
	# Anchor the short second press on the car for the duration of boarding.
	var keep_open: bool = vehicle_options.has("vehicle/keep_open")
	if keep_open: vehicle_options.erase("vehicle/keep_open")
	if not car.on_foot:
		if passenger and not remote_find.is_empty():
			actions.append(descriptor("assist/%d/%s"%[remote_find.revision,remote_find.key],tr("Взять вместе · %s") % remote_find.label,"＋"))
		if not passenger:
			actions.append(descriptor("exit","Остановиться и выйти","◇"))
			if absf(car.speed)<0.1: actions.append(descriptor("sleep/car","Отдохнуть в машине","☾"))
		actions.append(descriptor("panel","Панель и выход" if passenger else "Открыть панель","◇"))
		if passenger:
			actions.append(descriptor("exit","Остановиться и выйти" if absf(car.speed)>.05 else "Выйти из машины","↪"))
			if journey.field_access("map"): actions.append(descriptor("map","Открыть карту","◇"))
		actions.append(descriptor("stereo","Диски и кассеты","♫"))
	else:
		var pet_context := trail.pet_context()
		if not pet_context.is_empty():
			pet_context.actions.append_array(transfers)
			return pet_context
		target = Station.select(car,journey)
		var near_seat: bool = car._walk_pos.distance_to(car.seat_landing(car.local_seat)) < 1.8
		if passenger and near_seat and (not target or target.kind=="board"):
			target = Station.bind_target(car,"board",car,journey)
		if not target or target.kind=="board":
			var part: Node3D = car.aimed_service_part()
			if part:
				var wheel: int = car._wheels.find(part)
				if wheel>=0:
					actions.append(descriptor("inspect_wheel/%d"%wheel,journey.wheel_status(wheel),"◇"))
				elif not passenger and vehicle_options.has("vehicle/hood"):
					actions.append(descriptor("vehicle/hood",vehicle_options["vehicle/hood"],"◇"))
				if not actions.is_empty():
					title = tr("Автомобиль") if wheel<0 else tr(journey.WHEEL_NAMES[wheel])
					return {"target":part,"kind":"board","label":title,"actions":actions}
		if not is_instance_valid(target):
			if vehicle_options.is_empty():
				if transfers.is_empty(): return {}
				var recipient := int(transfers[0].id.get_slice("/",1))
				return {"target":car,"kind":"handoff","label":tr("Передача предмета"),"actions":transfers,
					"point":peer_position(recipient)+Vector3.UP}
			target = Station.bind_target(car,"board",car,journey)
		kind = target.kind
		var ctx := Station.context(car,journey)
		actions = target.get_actions(ctx)
		if kind == "board" and not near_seat: actions = actions.filter(func(a): return a.id != "board")
		if passenger:
			# A nearby seat is selectable even when looking away from the car.
			# Only a real body hit may offer the timed transfer.
			actions = actions.filter(func(a): return not a.id.begins_with("sleep/") and (kind=="pour" or not a.has("transfer")))
		if passenger or host_active:
			for option: Dictionary in actions:
				if not option.has("transfer"): continue
				option.transfer = riders.transfer_fuel.bind(option.id)
				option.wait_for_host = passenger
		var prompt: String = target.interaction_prompt(ctx) if actions.is_empty() else ""
		title = tr(OBJECT_NAMES[kind]) if OBJECT_NAMES.has(kind) else target.interaction_title(ctx)
		if kind == "visit_stop" and target.stop_id == "lodge:%d:farm"%journey.route_seed and not Act.options(journey,"farm_mail").is_empty():
			actions.push_front(descriptor("prival/farm_mail","Передать почту Веры","✉"))
		if actions.is_empty() and not prompt.is_empty(): actions.append(descriptor("inspect",prompt,"◇"))
	var available := object_actions(kind)
	if kind in ["dashboard","board","open","close","take","store","pour","full_can"]:
		if kind in ["open","close"]: vehicle_options.erase("vehicle/trunk")
		if kind not in ["pour","full_can"]:
			for id: String in vehicle_options:
				var entry := descriptor(id,vehicle_options[id],"◇")
				if aimed_part == id and kind in ["board","dashboard"] and not (kind=="board" and actions.any(func(a): return a.id=="board")):
					actions.push_front(entry)
				else: actions.append(entry)
	actions.append_array(transfers)
	for choice: Dictionary in actions: available.erase(choice.id)
	if kind=="pump" and target.action_for(Station.context(car,journey))=="far":
		for option: String in available.keys():
			if option.begins_with("kit/fill/"): available.erase(option)
	var aimed := ""
	if kind == "dashboard":
		aimed = cabin_items.aimed_action(car._camera,car._vehicle_targets.get(aimed_part))
	if aimed == "stereo":
		target = cabin_items.rack
		actions = actions.filter(func(a): return a.id != "stereo")
		actions.push_front(descriptor("stereo","Диски и кассеты","♫"))
	for id in available:
		if id.begins_with("kit/pour/"): continue # Never reconstruct a hold as a tap.
		var entry := descriptor(id,available[id],"◇")
		if id == aimed:
			target = cabin_items.notebook if aimed == "open_notebook" else cabin_items.navigator
			actions.push_front(entry)
		else: actions.append(entry)
	if keep_open:
		var keep := descriptor("vehicle/keep_open","Оставить дверь открытой","◇")
		if aimed.is_empty() and aimed_part.is_empty():
			target = car
			actions.push_front(keep)
		else:
			actions.append(keep)
	trail.extend_actions(kind,actions)
	return {"target":target,"kind":kind,"label":title,"actions":actions}

func execute_interaction(context:Dictionary,id:String) -> void:
	var current := resolve_interaction()
	if current.is_empty() or current.target != context.target or current.kind != context.kind: return
	if not current.actions.any(func(a): return a.id == id): return
	learned[current.kind] = true
	playtest.record("use",journey.current_stop_id)
	playtest.action(id,journey.current_stop_id)
	if id=="exit": playtest.request_exit(journey.current_stop_id,target_speed if passenger else car.speed)
	audio.action(id,current.target.global_position)
	var selected = current.target
	if id=="fireside/stand":
		riders.send(id)
		return
	if id=="fireside/sit" and not passenger:
		message(riders.sit(1,selected))
		send_details()
		return
	if id.begins_with("inspect_wheel/"):
		var info: String = journey.wheel_status(id.get_slice("/",1).to_int())
		if trail.held(trail._local()) not in preload("res://scripts/items/vehicle_service.gd").WHEEL_TOOLS:
			info += "\n" + tr("Возьмите в руку заплатку, запаску или насос и нажмите ЛКМ или RT.")
		message(info)
		return
	if id.begins_with("vehicle/") or id.begins_with("transfer/") or (passenger and id in ["exit","board"]):
		riders.send(id)
		return
	if id.begins_with("trail/"):
		trail.interact(current,id)
		return
	if passenger and id.begins_with("assist/") and not remote_find.is_empty():
		request_action.rpc_id(1,remote_find.key,"collect",remote_find.revision)
		return
	if id=="north/open":
		place_target = selected
		place_reply = ""
		show_page("north")
		return
	if passenger and car.on_foot:
		if id == "inspect": message(selected.interaction_prompt(Station.context(car,journey)))
		else:
			if id in ["traveler","npc"]: speaker = selected
			riders.send(id,current.kind,selected.global_position)
		return
	if id.begins_with("sleep/"):
		open_sleep(id.get_slice("/",1), car if id=="sleep/car" else selected)
		return
	if id.begins_with("prival/"):
		place_target = selected
		place_id = id.get_slice("/",1)
		if Town.NAMES.has(place_id): car.driver.play_action("greet")
		place_reply = ""
		show_page("prival")
		return
	match id:
		"exit":
			if not car.toggle_foot(): message("Водительская дверь заблокирована.")
			elif car.on_foot:
				face_car()
				playtest.exited(journey.current_stop_id)
			else: message("Тормозим для выхода…")
		"inspect": message(selected.interaction_prompt(Station.context(car,journey)))
		"panel": open_object("dashboard")
		"map": show_page("map")
		"stereo": show_page("stereo")
		_:
			if selected.has_method("get_actions") and selected.get_actions(Station.context(car,journey)).any(func(a): return a.id == id):
				journey.item_animation = ""
				var reply: String = selected.interact(Station.context(car,journey),id)
				if id == "board": update_location()
				if not reply.is_empty() and selected.kind!="local_story": message(reply)
				if not journey.item_animation.is_empty(): car.show_driver_action(journey.item_animation,id)
				elif id!="board": car.driver.play_action(id)
				match selected.kind:
					"npc","traveler":
						speaker = selected
						speaker_chapter = journey.chapter
						show_page("dialogue")
					"encounter":
						if id=="encounter": open_object("encounter",selected)
					"local_story":
						story_title = str(selected.get_parent().get_meta("title","Местная история"))
						story_text = reply
						show_page("local_story")
				if not _save(): message("Не удалось сохранить поездку.")
			else: dispatch_action(current.kind,id)
	refresh()

func choose_prival(id: String) -> void:
	if page != "prival": return
	if not is_instance_valid(place_target) or Station.select(car,journey) != place_target:
		show_page("")
		return
	var result := Act.perform(journey,place_id,id)
	if result.is_empty(): return
	car.driver.play_action(id)
	place_reply = result
	update_location()
	update_environment(journey.route,journey.hour,journey.game_day())
	if not _save(): message("Не удалось сохранить поездку.")
	show_page("prival")
	refresh()

func open_sleep(place: String, target: Node3D) -> void:
	if passenger or not is_instance_valid(target): return
	if place=="van" and not car.bed_available(): return
	place_target = target
	sleep_offer = journey.sleep_preview(place)
	if not sleep_offer.is_empty(): show_page("sleep")

func confirm_sleep() -> void:
	if page != "sleep" or passenger: return
	var reachable: bool = is_instance_valid(place_target) and (Station.select(car,journey) == place_target if car.on_foot else place_target == car and absf(car.speed)<0.1)
	if sleep_offer.place=="van" and not car.bed_available(): reachable = false
	if reachable and journey.sleep_commit(sleep_offer.id):
		update_environment(journey.route,journey.hour,journey.game_day())
		car.show_sleep(sleep_offer.place,place_target)
		update_location()
		if not _save(): message("Не удалось сохранить поездку.")
	show_page("")
	refresh()

func _input(event:InputEvent) -> void:
	if awaiting_snapshot:
		if event.is_action_pressed("rw_menu"): disconnect_game("Подключение отменено.")
		return
	if page == "player" and is_instance_valid(player_editor) and player_editor.handle(event): return
	if not remap.is_empty() and event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
		get_viewport().set_input_as_handled()
		if code==KEY_ESCAPE and remap!="rw_menu":
			message("")
			show_page("bindings")
			return
		if Bindings.reserved(code):
			message("Клавиша занята движением или выбором предмета.")
			return
		for action in Bindings.DEFAULTS:
			if action in ["rw_jump","handbrake_toggle"] and remap in ["rw_jump","handbrake_toggle"]: continue
			if action!=remap and settings.get_value("keys",action,Bindings.DEFAULTS[action])==code:
				message("Клавиша занята")
				return
		Bindings.assign(remap,code)
		preference("keys",remap,code)
		message("")
		show_page("bindings")
		return
	if playing and voice.handle(event):
		get_viewport().set_input_as_handled()
		return
	if playing and page=="" and car.by_fire():
		var rising := event.is_action_pressed("rw_jump")
		if event is InputEventKey and event.pressed and not event.echo:
			rising = rising or (event.physical_keycode if event.physical_keycode else event.keycode) in [KEY_A,KEY_W,KEY_S,KEY_D]
		if event is InputEventJoypadMotion and event.axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y] and absf(event.axis_value)>.45:
			rising = true
		if rising:
			riders.send("fireside/stand")
			get_viewport().set_input_as_handled()
			return
	if playing and not car.by_fire() and trail.handle(event):
		get_viewport().set_input_as_handled()
		return
	if playing and page == "" and interaction.handle(event):
		get_viewport().set_input_as_handled()
		return
	if page == "field" and is_instance_valid(field_menu) and field_menu.handle(event):
		get_viewport().set_input_as_handled()
		return
	var key:int
	if event is InputEventJoypadButton and event.pressed:
		key = {JOY_BUTTON_START:KEY_ESCAPE,JOY_BUTTON_X:KEY_TAB}.get(event.button_index,0)
	elif event is InputEventKey and event.pressed and not event.echo:
		key = event.physical_keycode if event.physical_keycode else event.keycode
	else: return
	if Bindings.matches(event,"rw_field") and playing and page not in ["menu","settings","network","lan","audio","voice","controls","bindings","player"]:
		if page!="field": playtest.record("field",journey.current_stop_id)
		learned.field = true
		show_page("" if page == "field" else "field")
	elif Bindings.matches(event,"rw_menu"):
		if page in ["audio","voice","controls","bindings"]: show_page("settings")
		elif page == "settings": show_page("menu")
		elif page in ["lan","network"]: cancel_join()
		elif playing and page != "": show_page("")
		else: show_page("menu")
	elif page == "dialogue" and key >= KEY_1 and key <= KEY_9:
		var replies: Array = dialogue_choices().keys()
		if key - KEY_1 < replies.size(): choose_reply(replies[key - KEY_1])
	else: return
	get_viewport().set_input_as_handled()
	refresh()
