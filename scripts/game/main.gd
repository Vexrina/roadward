extends Node3D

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
const SHARED_FIELDS := ["records","badges","photos","chapter","pet","pet_energy","destination","workshop","fuel","oil","tires","tire_type","scrap","parts","food","water","meals","coins"]
const Act = preload("res://scripts/prival/prival_act.gd")
const Town = preload("res://scripts/prival/prival_town.gd")
var town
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
	"board":["service","wash","paint","interior","feed"],
	"dashboard":["music","rescue","feed"],
	"traveler":["shop","buy_part","badge","sell","take_parcel","drop_parcel","adopt","help_driver","call_driver","barter","yield_herd","shelter"],
	"npc":["badge","take_parcel","drop_parcel"],
	"counter":["shop","buy_part","sell"],
	"supplies":["shop","buy_part","sell"],
	"fire":["cook","tea"], "stove":["cook","tea"],
	"garden":["harvest"], "workbench":["craft","workshop","interior","service","tires_summer","tires_winter","tires_offroad"],
	"noticeboard":["camp","garden","harvest","workshop","take_parcel","drop_parcel","shelter"],
	"visit_stop":["camp","take_parcel","drop_parcel"],
	"fishing":["cast_fishing","reel_deep","reel_surface"], "forage":["forage"],
	"encounter":["help_driver","call_driver","barter","yield_herd","shelter"],
	"craft":["craft","cook","tea"], "pet":["feed"],
	"backpack":["drink","eat","photo","rescue"]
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
	add_child(steam_trip)
	steam_trip.ready_to_play.connect(_steam_ready)
	steam_trip.problem.connect(disconnect_game)
	steam_trip.invited.connect(_steam_invite)
	world.trip = journey
	add_child(world)
	car.road_world = world
	add_child(car)
	car._body.add_child(cabin_items)
	journey.new_game(false)
	add_child(hud)
	add_child(interaction)
	interaction.setup(resolve_interaction, execute_interaction)
	interaction.menu.visibility_changed.connect(func():
		car.set_process_unhandled_input(playing and page == "" and not interaction.is_menu_open()))
	var overlay := Control.new()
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
	hint.offset_top = -36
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
	body.add_theme_constant_override("separation", 6)
	multiplayer.peer_connected.connect(func(_id): last_payload.clear())
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(func(): disconnect_game("Не удалось подключиться. Проверьте адрес хоста."))
	multiplayer.server_disconnected.connect(func(): disconnect_game("Связь с водителем прервана."))
	multiplayer.peer_disconnected.connect(func(id): peer_last_action.erase(id))
	world.update_world(0, 0, 9.0)
	settings.load(settings_path)
	set_quality(int(settings.get_value("graphics","quality",1)), false)
	car.mouse_sensitivity = float(settings.get_value("camera","sensitivity",1.0))
	car.camera_shake_enabled = bool(settings.get_value("camera","shake",false))
	set_volume(float(settings.get_value("audio","volume",-8.0)),false)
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
	AudioServer.set_bus_volume_db(0,v)
	AudioServer.set_bus_mute(0,v <= -60)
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
	label.text = s
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	body.add_child(label)
	return label

func button(s:String, call:Callable, parent:Control = body) -> Button:
	var b := Button.new()
	b.text = s
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("normal", style(Color("#345149"), 9))
	b.add_theme_stylebox_override("hover", style(Color("#49665a"), 9))
	b.pressed.connect(call)
	parent.add_child(b)
	return b

func show_page(next:String) -> void:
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
	route_map = null
	if next != "dialogue":
		speaker = null
		dialogue_answer = ""
	page = next
	var free_look := playing and next == ""
	car.set_process_unhandled_input(free_look)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if free_look else Input.MOUSE_MODE_VISIBLE
	card.visible = next != ""
	object_hint.hide()
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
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
				button("Продолжить сохранённую поездку", restore_trip)
				button("Вместе в дорогу", show_page.bind("network"))
			button("Управление и настройки", show_page.bind("settings"))
		"sleep":
			line("Ночлег",30)
			line(sleep_offer.summary,18)
			button("Устроиться на ночлег",confirm_sleep).name = "ConfirmSleep"
			button("Передумать",show_page.bind(""))
		"prival_map":
			var sheet := TextureRect.new()
			sheet.texture = load("res://assets/prival/prival_map.png")
			sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			sheet.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			sheet.custom_minimum_size = get_viewport().get_visible_rect().size * Vector2(.64,.62)
			body.add_child(sheet)
			button("Свернуть план",show_page.bind(""))
		"prival":
			line(place_target.interaction_prompt().get_slice(" · ",0),26)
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
				var story: bool = not journey.endless and speaker_chapter < journey.PEOPLE.size()
				var nameplate: String = journey.PEOPLE[speaker_chapter] if story else "Путник"
				var role := str(speaker.get_parent().get_meta("resident_role",""))
				if world.prival_enabled and speaker_chapter == 0:
					nameplate = "Дежурный почты" if Act.waybill_pending(journey) and journey.stop_number()==1 else "Путник"
				if not role.is_empty(): nameplate += " · " + role
				line(nameplate,28)
				greeting = journey.REQUESTS[speaker_chapter] if story else "Доброго пути!"
				if world.prival_enabled and speaker_chapter == 0:
					greeting = Act.waybill_greeting(journey) if Act.waybill_pending(journey) else "Доброго пути!"
			else:
				line("Радистка Нина",28)
				greeting = journey.camp_dialogue()
			line(greeting if dialogue_answer.is_empty() else dialogue_answer,18)
			var replies: Dictionary = dialogue_choices()
			var index := 1
			for id in replies:
				button("%d · %s" % [index, replies[id]], choose_reply.bind(id))
				index += 1
		"settings":
			line("Качество графики")
			var profiles := OptionButton.new()
			for title in ["Низкое","Среднее","Высокое"]: profiles.add_item(title)
			profiles.select(quality)
			profiles.item_selected.connect(set_quality)
			body.add_child(profiles)
			line("В дороге", 30)
			line("W — газ, S — тормоз и задний ход, A/D — руль, пробел — тормоз. E — выйти или сесть. V — вид из салона. Двигайте мышью для обзора.")
			line("Пешком: WASD — идти, Shift — бег, Ctrl — присесть, пробел — прыжок. E — основное действие, удержание E — выбор мышью или правым стиком, Tab — полевое меню, Esc — меню.")
			line("Общая громкость")
			var volume := HSlider.new()
			volume.min_value = -60
			volume.max_value = 0
			volume.value = AudioServer.get_bus_volume_db(0)
			volume.value_changed.connect(set_volume)
			body.add_child(volume)
			line("Чувствительность обзора")
			var sensitivity := HSlider.new()
			sensitivity.min_value = 0.2
			sensitivity.max_value = 3.0
			sensitivity.step = 0.1
			sensitivity.value = car.mouse_sensitivity
			sensitivity.value_changed.connect(func(v): car.mouse_sensitivity=v; preference("camera","sensitivity",v))
			body.add_child(sensitivity)
			var shake := CheckButton.new()
			shake.text = "Покачивание камеры"
			shake.button_pressed = car.camera_shake_enabled
			shake.toggled.connect(func(v): car.camera_shake_enabled=v; preference("camera","shake",v))
			body.add_child(shake)
			button("Назад", show_page.bind("menu"))
		"network":
			line("Совместная поездка", 30)
			line("Запустите Steam на обоих компьютерах. Водитель создаёт поездку, затем приглашает друзей из меню Esc.")
			button("Создать поездку в Steam",_steam_start.bind(true,0))
			address = LineEdit.new()
			address.placeholder_text = "Номер лобби от друга"
			body.add_child(address)
			button("Войти по номеру лобби",func(): _steam_start(false,address.text.strip_edges().to_int()))
			button("Прямое подключение по IP",show_page.bind("lan"))
			button("Назад",cancel_join)
		"lan":
			line("Прямое подключение",30)
			line("До четырёх человек в одной машине. Хост ведёт, пассажиры помогают на остановках. Для прямого подключения нужен доступ к UDP-порту 27844.")
			address = LineEdit.new()
			address.placeholder_text = "IP-адрес водителя"
			body.add_child(address)
			button("Вести машину • создать игру", start_host)
			button("Сесть пассажиром • подключиться", join_host)
			button("Назад", cancel_join)
		"field":
			field_menu = FieldMenu.new()
			body.add_child(field_menu)
			field_menu.tab_changed.connect(func(id): field_tab = id)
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
			route_map.custom_minimum_size = Vector2(570,305).min(get_viewport().get_visible_rect().size*0.62)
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
			if context_kind == "dashboard":
				line(remote_status if passenger else journey.status_text())
				var speed:float = target_speed if passenger else car.speed
				line("%d км/ч   ·   %.2f км от АЗС" % [roundi(absf(speed)*3.6),car.position.length()/1000])
			for id in object_actions(context_kind):
				button(object_actions(context_kind)[id],take_action.bind(id))
			button("Вернуться в дорогу",show_page.bind(""))
	notice = line(feedback, 15, AMBER)
	var first := body.find_children("*","Button",true,false)
	if next != "field" and not first.is_empty(): first[0].grab_focus()

func update_map() -> void:
	if page == "field" and is_instance_valid(field_menu):
		field_menu.update_map()
		route_map = field_menu.map_view
	if is_instance_valid(route_map): route_map.prival = world.prival_enabled
	if page == "navigator" and is_instance_valid(route_map):
		var edge: String = remote_segment if passenger else journey.segment_id
		var visits: Dictionary = remote_visits if passenger else journey.stop_visits
		var camp_known: bool = remote_camp_known if passenger else journey.camp_stories.has(world.camp_id())
		route_map.set_route(world.graph, car.global_position, car.rotation.y, edge, visits, camp_known)

func message(s:String) -> void:
	feedback = s
	notice_seconds = 5.0
	if is_instance_valid(notice): notice.text = s

func start_trip(endless:bool) -> void:
	journey.new_game(endless)
	if not endless and not host_active and not passenger:
		journey.route_seed = 107
		Act.start(journey)
		world.configure(journey.route_seed,false)
		var lane: Curve3D = world.graph.curves["south/station"]
		var point := lane.sample_baked(55.0)
		var forward := point.direction_to(lane.sample_baked(53.0))
		journey.route_pose = {"edge_id":"south/station","arc_m":55.0,"direction":-1,"lateral_m":0.0,"heading":atan2(-forward.x,-forward.z)}
	begin()
	if not journey.prival_act.is_empty(): message("Письмо Веры привело тебя в Привал за вещами дяди. Его дом за площадью.")

func begin() -> void:
	field_tab = "backpack"
	car.passenger_view = passenger
	car.remote_driver.clear()
	if is_instance_valid(town): town.free()
	world.set_prival(not passenger and not host_active and not journey.prival_act.is_empty())
	world.trip = journey
	world.configure(journey.route_seed,journey.endless)
	car.reset_pose(journey.distance)
	car.position.x = journey.car_x
	car.rotation.y = journey.car_heading
	if journey.route_pose.is_empty() or not world.graph.ensure_edge(journey.route_pose.edge_id):
		car.restore_legacy_route(journey.segment_id)
	else:
		car.apply_route_pose(journey.route_pose)
		if not passenger: car.restore_driver(journey.route_pose)
	journey.distance = car.distance
	update_environment(journey.route, journey.hour, journey.game_day())
	if not journey.route_pose.has("chassis_y"):
		# Older slots store plan coordinates. Seat the chassis on the rebuilt road.
		car.position.y = world.ground_height(car.position.x, car.position.z)
		car._rest_suspension()
	car._update_camera(1.0, false)
	world.refresh_pickups()
	if not passenger: update_location()
	playing = true
	autosave_time = 0
	message("")
	show_page("")
	refresh()

func restore_trip() -> void:
	if journey.load_game(): begin()
	else: message("Не удалось открыть сохранение.")

func save_trip() -> void:
	if not passenger: update_location()
	message("Поездка сохранена." if journey.save_game() else "Не удалось записать сохранение.")

func finish_trip() -> void:
	if playing and not passenger and not journey.save_game():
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

func _steam_start(driver:bool, id:int) -> void:
	if joining or playing: return
	if not driver and id <= 0:
		message("Введите номер лобби.")
		return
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
		host_active = true
		start_trip(false)
		message("Поездка создана. Esc → Пригласить друга в Steam.")
	else:
		connection_time = 0

func disconnect_game(note:String) -> void:
	joining = false
	passenger = false
	host_active = false
	playing = false
	peer_last_action.clear()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	steam_trip.leave()
	feedback = note
	show_page("menu")

func cancel_join() -> void:
	disconnect_game("")

func start_host() -> void:
	if joining: return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, 3) != OK:
		message("Не удалось открыть порт.")
		return
	multiplayer.multiplayer_peer = peer
	host_active = true
	start_trip(false)

func join_host() -> void:
	if joining: return
	var addr := address.text.strip_edges()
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
	request_snapshot.rpc_id(1)

func take_action(id:String) -> void:
	var kind := context_kind if page == "actions" else field_tab
	if page == "actions" and kind != "dashboard":
		if not is_instance_valid(context_target) or Station.select(car,journey) != context_target: return
	elif page != "actions" and page != "field": return
	dispatch_action(kind,id)

func cabin_access(id:String) -> bool:
	return playing and (passenger or not car.on_foot) and journey.field_actions("dashboard").has(id)

func dispatch_action(kind:String,id:String) -> void:
	if not object_actions(kind).has(id): return
	if id == "forecast":
		show_page("forecast")
		return
	if passenger:
		request_action.rpc_id(1,kind,id)
	else:
		apply_action(kind,id)

func apply_action(kind:String,id:String) -> void:
	if kind == "backpack" and id.begins_with("use_"):
		message(StopMemory.use(journey,id.trim_prefix("use_")))
		if not journey.save_game(): message("Не удалось сохранить поездку.")
		if page == "field": field_menu.refresh()
		refresh()
		return
	if journey.field_actions(kind).has(id):
		if not journey.perform_field_action(kind,id): return
		if id in ["open_navigator","open_notebook"]:
			show_page("navigator" if id == "open_navigator" else "shelf")
		else:
			if not journey.save_game(): message("Не удалось сохранить поездку.")
			if page == "field": field_menu.refresh()
			else: show_page(page)
		refresh()
	else: local_action(id)

func pack_text() -> String:
	var contents := PackedStringArray([journey.needs_text(),
		"Продукты  ×%d      Вода  ×%d      Похлёбка  ×%d" % [journey.food,journey.water,journey.meals],
		"Лом  ×%d      Запчасти  ×%d" % [journey.scrap,journey.parts],
		"Монеты  ×%d      Жетоны  ×%d" % [journey.coins,journey.tokens],
		"Фотоаппарат  ·  Походная рация"
	])
	if journey.held_fuel > 0: contents.append("В руках канистра · %.1f%% бака" % journey.held_fuel)
	if journey.parcel_destination >= 0: contents.append("Посылка до остановки №%d" % journey.parcel_destination)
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
	if kind == "backpack":
		for item_id: String in journey.found_items:
			choices["use_"+item_id] = Catalog.label(item_id)+" · "+Catalog.purpose(item_id)
	if kind in ["dashboard","backpack"]: choices.forecast = "Рация · прогноз по курсу"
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
	journey.walking_station = -2
	if car.on_foot:
		var number := maxi(0,roundi(-position_to_check.z/Journey.STOP))
		var station: Vector3 = world.station_transform(number)*Vector3(10,0,0)
		journey.walking_station = number if Vector2(position_to_check.x-station.x,position_to_check.z-station.z).length() <= Journey.NEAR else -1
	journey.current_stop_id = world.stop_at(position_to_check, journey.segment_id)
	if journey.signed_stop_id != journey.current_stop_id:
		journey.signed_stop_id = ""
	var near_camp: bool = journey.current_stop_id == world.camp_id()
	# Nina needs a separate trip to tune the radio between the last two visits.
	var away_on_trip: bool = not car.on_foot and car.traveled_length > 0 and not near_camp
	journey.camp_presence(world.camp_id(), not away_on_trip)

func dialogue_choices() -> Dictionary:
	if speaker.kind != "traveler": return journey.camp_choices()
	var choices := {}
	if world.prival_enabled and not journey.prival_act.get("cargo",false): return {"leave":"До встречи."}
	if Act.waybill_pending(journey):
		if journey.stop_number()==1 and journey.actions().has("deliver"):
			choices.deliver = "Показать сопроводительный лист"
		choices.leave = "До встречи."
		return choices
	var available: Dictionary = journey.actions()
	for id: String in ["talk","deliver","arrive"]:
		if speaker_chapter == journey.chapter and available.has(id): choices[id] = "Я помогу." if id == "talk" else available[id]
	choices.road_story = "Как вам дорога?"
	choices.leave = "До встречи."
	return choices

func choose_reply(id:String) -> void:
	if page != "dialogue": return
	if not is_instance_valid(speaker) or car._camera.global_position.distance_to(speaker.global_position) > 3.8:
		show_page("")
		return
	if id == "leave":
		show_page("")
	elif id == "road_story" and speaker.kind == "traveler":
		dialogue_answer = speaker.road_story(speaker_chapter)
		show_page("dialogue")
	elif dialogue_choices().has(id):
		dialogue_answer = journey.act(id) if speaker.kind == "traveler" else journey.camp_reply(id)
		if not journey.save_game(): message("Не удалось сохранить поездку.")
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
		journey.save_game()
	if animate_driver and id in ["eat","drink","rest","tea"]:
		show_page("")
		car.show_driver_action(id)
	elif page == "field": field_menu.refresh()
	else: show_page(page)
	refresh()


@rpc("any_peer", "call_remote", "reliable")
func request_action(kind:String,id:String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var now := Time.get_ticks_msec()
	if not host_active or not playing or id.length() > 64 or now - int(peer_last_action.get(sender,-1000)) < 250: return
	if kind not in ["backpack","dashboard","navigator","craft","pet"] or not object_actions(kind).has(id): return
	if kind == "navigator" and not journey.field_actions("dashboard").has("open_navigator"): return
	if absf(car.speed)>0.5 and id not in ["open_notebook","open_navigator","nav_course","nav_junctions","nav_marks"]: return
	peer_last_action[sender] = now
	if id in ["open_notebook","open_navigator"]:
		open_cabin_page.rpc_id(sender,id)
		return
	if journey.field_actions(kind).has(id) or (kind == "backpack" and id.begins_with("use_")): apply_action(kind,id)
	else: local_action(id,false)
	action_feedback.rpc_id(sender, feedback)

@rpc("authority","call_remote","reliable")
func open_cabin_page(id:String) -> void:
	if passenger and cabin_access(id): show_page("navigator" if id == "open_navigator" else "shelf")

@rpc("authority", "call_remote", "reliable")
func action_feedback(note:String) -> void:
	if passenger: message(note)

# A passenger can help with the find the driver is actually examining.
# The same ray, slot identity and revision are checked again on the host.
func shared_find() -> Dictionary:
	if not playing or not car.on_foot or page != "" or absf(car.speed)>0.5: return {}
	var target = Station.select(car,journey)
	if not target or target.kind != "pickup": return {}
	var slot = target.get_parent()
	if slot.item.is_empty(): return {}
	return {"key":slot.key,"revision":slot.revision(journey),"label":slot.label(journey)}

@rpc("any_peer","call_remote","reliable")
func request_find(key: String, revision: int) -> void:
	if not host_active or key.length()>256: return
	var offer := shared_find()
	if offer.get("key","") != key or offer.get("revision",-1) != revision or offer.is_empty(): return
	var target = Station.select(car,journey)
	target.interact(car,"collect/%d"%revision)
	if not journey.save_game(): message("Не удалось сохранить поездку.")
	action_feedback.rpc_id(multiplayer.get_remote_sender_id(),target.feedback)

func route_snapshot() -> Dictionary:
	snapshot_sequence += 1
	return {"sequence":snapshot_sequence, "seed":journey.route_seed, "endless":journey.endless,"pose":car.route_pose(),
		"stop_id":journey.current_stop_id, "distance":journey.distance, "speed":car.speed,
		"route":journey.route, "hour":journey.hour,"day":journey.game_day(),
		"absolute_minutes":journey.absolute_minutes(),"elapsed":journey.elapsed,"driver":car.driver_state()}

func trip_details() -> Dictionary:
	var shared := {}
	for key in SHARED_FIELDS: shared[key] = journey.get(key)
	for key in ["energy","satiety","hydration","restedness"]:
		shared[key] = snappedf(journey.get(key),0.1)
	return {"find":shared_find(),"stop_changes":journey.stop_changes.duplicate(true),"found_items":journey.found_items.duplicate(),"equipment":journey.field_snapshot(),"shared":shared.duplicate(true),"camp":[journey.camp_distance,journey.camp_route,journey.workshop,journey.garden],
		"discoveries":journey.discoveries.duplicate(), "gathered":journey.gathered.duplicate(), "pack":pack_text(), "status":journey.status_text(), "choices":menu_actions() if absf(car.speed)<0.5 else {},
		"journal":journey.journal_text(), "look":appearance_data(), "visits":journey.stop_visits.duplicate(),
		"camp_known":journey.camp_stories.has(world.camp_id())}

@rpc("any_peer", "call_remote", "reliable")
func request_snapshot() -> void:
	if host_active:
		initial_snapshot.rpc_id(multiplayer.get_remote_sender_id(), route_snapshot(), trip_details())

@rpc("authority", "call_remote", "reliable", 1)
func initial_snapshot(state: Dictionary, details: Dictionary) -> void:
	snapshot(state)
	sync_details(details)

@rpc("authority", "call_remote", "unreliable_ordered")
func snapshot(state: Dictionary) -> void:
	if not passenger or state.sequence <= last_snapshot: return
	last_snapshot = state.sequence
	world.configure(state.seed,state.endless)
	car.apply_route_pose(state.pose)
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
	journey.route = remote_route
	journey.distance = remote_distance
	journey.hour = remote_hour
	journey.elapsed = state.get("elapsed",remote_day*24.0+remote_hour)
	update_environment(remote_route, remote_hour, remote_day)
	car.remote_driver = state.get("driver",{})

@rpc("authority", "call_remote", "reliable", 1)
func sync_details(details: Dictionary) -> void:
	if not passenger: return
	var equipment_changed:bool = journey.field_snapshot() != details.equipment
	journey.apply_field_snapshot(details.equipment)
	var shared_changed := false
	for key in SHARED_FIELDS + ["energy","satiety","hydration","restedness"]:
		if not details.shared.has(key): continue
		if journey.get(key) != details.shared[key]: shared_changed = true
		journey.set(key,details.shared[key])
	look_state = details.look
	remote_find = details.get("find",{})
	var changes: Dictionary = details.get("stop_changes",{})
	var finds: Dictionary = details.get("found_items",{})
	if journey.stop_changes != changes or journey.found_items != finds or journey.gathered != details.gathered or journey.discoveries != details.discoveries:
		journey.stop_changes = changes
		journey.found_items = finds
		journey.discoveries = details.discoveries
		journey.gathered = details.gathered
		world.refresh_pickups()
	world.callv("set_camp",details.camp)
	remote_status = details.status
	var changed: bool = details.choices != remote_actions or details.pack != remote_pack
	remote_pack = details.pack
	remote_actions = details.choices
	remote_journal = details.journal
	remote_visits = details.visits
	remote_camp_known = details.camp_known
	if page == "field" and (changed or shared_changed or equipment_changed): field_menu.refresh()
	elif page in ["actions","navigator","shelf"] and (changed or equipment_changed): show_page(page)

func appearance_data() -> Array:
	return [journey.paint_index, roundi(journey.dirt), journey.pet, journey.music, int(journey.hour), journey.interior_level, world.last_weather, roundi(journey.fuel)]

func update_environment(route:int, hour:float, day:int) -> void:
	var observer: Vector3 = car.to_global(car._walk_pos) if car.on_foot else car.global_position
	var forward: Vector3 = -car.global_basis.z
	var heading := Vector2(forward.x,forward.z)
	world.update_world(-observer.z, route, hour, observer.x, day, heading)
	if world.prival_enabled:
		var near_town := Vector2(observer.x,observer.z).length() < (420.0 if is_instance_valid(town) else 330.0)
		if near_town:
			if not is_instance_valid(town):
				town = Town.new()
				world.add_child(town)
				town.setup(world,journey,car)
				preload("res://scripts/prival/roadside.gd").furnish(town)
			town.update_hour(hour)
		elif is_instance_valid(town): town.free()
	journey.observer_xz = Vector2(observer.x,observer.z)
	car.set_environment_sample(world.environment_sample,journey.tires,journey.tire_type)

func refresh() -> void:
	cabin_items.sync(car,journey)
	update_map()
	if playing:
		car.callv("sync_appearance", look_state if passenger else appearance_data())
		if not passenger:
			car.show_cargo(journey.held_fuel > 0, journey.trunk_fuel > 0)
			car.speed_limit_factor = journey.speed_factor()
			world.set_camp(journey.camp_distance,journey.camp_route,journey.workshop,journey.garden)
	var heading:float = wrapf(rad_to_deg(-car.rotation.y),0,360)
	road.text = "%s %03d°" % [["С","СВ","В","ЮВ","Ю","ЮЗ","З","СЗ"][roundi(heading/45)%8],roundi(heading)%360]
	var warnings := PackedStringArray()
	if journey.fuel < 20: warnings.append("Мало топлива")
	if journey.oil < 25: warnings.append("Проверьте масло")
	if journey.tires < 25: warnings.append("Износ шин")
	resources.text = "   ·   ".join(warnings)
	hint.text = ""
	object_hint.hide()
	if playing and page == "":
		var context := resolve_interaction()
		if not context.is_empty():
			if context.actions.size():
				var primary: Dictionary = context.actions[0]
				hint.text = "%s  %s" % [primary.icon,primary.label]
				if not learned.has(context.kind):
					hint.text += "   ·   E / Y"
					if context.actions.size()>1: hint.text += " Удерживайте для выбора"
			else: hint.text = context.label
		if not context.is_empty() and car.on_foot and not passenger and not interaction.is_menu_open():
			var point: Vector3 = context.target.global_position
			if not car._camera.is_position_behind(point):
				object_hint.text = hint.text
				object_hint.reset_size()
				var bounds := get_viewport().get_visible_rect().size
				object_hint.position = (car._camera.unproject_position(point) + Vector2(12,-36)).clamp(Vector2.ZERO,(bounds-object_hint.size).max(Vector2.ZERO))
				object_hint.show()
				hint.text = ""
		if not learned.has("field"): hint.text += "    ·    TAB / X · Полевое меню"
		if feedback != "": hint.text += "    ·    " + feedback

func _physics_process(delta:float) -> void:
	if notice_seconds > 0 and page == "":
		notice_seconds -= delta
		if notice_seconds <= 0: feedback = ""
	if joining:
		connection_time += delta
		if connection_time > 10: disconnect_game("Водитель не ответил.")
	if playing and passenger:
		car.sync_passenger_pose(target_speed,page == "" and not interaction.is_holding())
	elif playing:
		var was_exiting:bool = car.exit_pending
		car.travel_budget = journey.remaining_range()
		var step:float = car.drive(delta,page in ["","dialogue"] and (journey.fuel > 0 or car.on_foot or car.exit_pending), page == "" and not interaction.is_menu_open())
		if was_exiting and not car.exit_pending:
			if car.on_foot: face_car()
			else: message("Водительская дверь заблокирована.")
		if not car.on_foot and car.traveled_length > 0:
			journey.travel(step,car.traveled_length,false)
		if page in ["","dialogue","actions","field","forecast","navigator","shelf"]:
			# One game minute per five real seconds, including parking and walking.
			journey._advance_clock(delta / 300.0)

		update_location()
		if page == "dialogue" and (not is_instance_valid(speaker) or car._camera.global_position.distance_to(speaker.global_position) > 3.8):
			show_page("")
		update_environment(journey.route, journey.hour, journey.game_day())
		autosave_time += delta
		if autosave_time >= 60:
			autosave_time = 0
			journey.save_game()
		net_tick += delta
		if host_active and net_tick >= 0.2:
			net_tick = 0
			if not multiplayer.get_peers().is_empty():
				snapshot.rpc(route_snapshot())
				var details := trip_details()
				if details != last_payload:
					last_payload = details
					sync_details.rpc(details)
	else: car.drive(delta,false)
	hud_tick += delta
	if hud_tick >= 0.2:
		hud_tick = 0
		refresh()

func face_car() -> void:
	car._look = Vector2(atan2(car._walk_pos.x, car._walk_pos.z), -0.22)
	car._update_camera(0, false)
	message("")

func _notification(what:int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and playing and not passenger:
		journey.save_game()

func descriptor(id:String,label:String,icon:String) -> Dictionary:
	return {"id":id,"label":label,"icon":icon}

func resolve_interaction() -> Dictionary:
	if not playing or page != "" or car.exit_pending: return {}
	var target:Node = car
	var kind := "dashboard"
	var title := "Приборная панель"
	var actions := []
	if passenger or not car.on_foot:
		if passenger and not remote_find.is_empty():
			actions.append(descriptor("assist/%d/%s"%[remote_find.revision,remote_find.key],"Взять вместе · "+str(remote_find.label),"＋"))
		if not passenger:
			actions.append(descriptor("exit","Остановиться и выйти","◇"))
			if absf(car.speed)<0.1: actions.append(descriptor("sleep/car","Отдохнуть в машине","☾"))
		actions.append(descriptor("panel","Открыть панель","◇"))
	else:
		target = Station.select(car,journey)
		if not is_instance_valid(target): return {}
		kind = target.kind
		title = OBJECT_NAMES.get(kind,target.interaction_prompt().get_slice(" · ",0))
		actions = target.get_actions()
		if kind == "visit_stop" and target.stop_id == "lodge:%d:farm"%journey.route_seed and not Act.options(journey,"farm_mail").is_empty():
			actions.push_front(descriptor("prival/farm_mail","Передать почту Веры","✉"))
		if actions.is_empty() and not target.interaction_prompt().is_empty():
			actions.append(descriptor("inspect",target.interaction_prompt(),"◇"))
	var available := object_actions(kind)
	var aimed: String = cabin_items.aimed_action(car._camera) if kind == "dashboard" else ""
	for id in available:
		var entry := descriptor(id,available[id],"◇")
		if id == aimed:
			target = cabin_items.notebook if aimed == "open_notebook" else cabin_items.navigator
			actions.push_front(entry)
		else: actions.append(entry)
	return {"target":target,"kind":kind,"label":title,"actions":actions}

func execute_interaction(context:Dictionary,id:String) -> void:
	var current := resolve_interaction()
	if current.is_empty() or current.target != context.target or current.kind != context.kind: return
	if not current.actions.any(func(a): return a.id == id): return
	learned[current.kind] = true
	var selected = current.target
	if passenger and id.begins_with("assist/") and not remote_find.is_empty():
		request_find.rpc_id(1,remote_find.key,remote_find.revision)
		return
	if id.begins_with("sleep/"):
		open_sleep(id.get_slice("/",1), car if id=="sleep/car" else selected)
		return
	if id.begins_with("prival/"):
		place_target = selected
		place_id = id.get_slice("/",1)
		place_reply = ""
		show_page("prival")
		return
	match id:
		"exit":
			if not car.toggle_foot(): message("Водительская дверь заблокирована.")
			elif car.on_foot: face_car()
			else: message("Тормозим для выхода…")
		"inspect": message(selected.interaction_prompt())
		"panel": open_object("dashboard")
		_:
			if selected.has_method("get_actions") and selected.get_actions().any(func(a): return a.id == id):
				var before_rest: float = journey.elapsed
				selected.interact(car,id)
				if id == "fire" and journey.elapsed > before_rest: car.show_driver_action("rest")
				match selected.action:
					"npc","traveler":
						speaker = selected
						speaker_chapter = journey.chapter
						show_page("dialogue")
					"encounter": open_object("encounter",selected)
					"local_story":
						story_title = str(selected.get_parent().get_meta("title","Местная история"))
						story_text = selected.feedback
						show_page("local_story")
					"visit_stop","pickup": message(selected.feedback)
				if not journey.save_game(): message("Не удалось сохранить поездку.")
			else: dispatch_action(current.kind,id)
	refresh()

func choose_prival(id: String) -> void:
	if page != "prival": return
	if not is_instance_valid(place_target) or Station.select(car,journey) != place_target:
		show_page("")
		return
	var result := Act.perform(journey,place_id,id)
	if result.is_empty(): return
	place_reply = result
	update_location()
	update_environment(journey.route,journey.hour,journey.game_day())
	if not journey.save_game(): message("Не удалось сохранить поездку.")
	show_page("prival")
	refresh()

func open_sleep(place: String, target: Node3D) -> void:
	if passenger or not is_instance_valid(target): return
	place_target = target
	sleep_offer = journey.sleep_preview(place)
	if not sleep_offer.is_empty(): show_page("sleep")

func confirm_sleep() -> void:
	if page != "sleep" or passenger: return
	var reachable: bool = is_instance_valid(place_target) and (Station.select(car,journey) == place_target if car.on_foot else place_target == car and absf(car.speed)<0.1)
	if reachable and journey.sleep_commit(sleep_offer.id):
		update_environment(journey.route,journey.hour,journey.game_day())
		car.show_driver_action("rest")
		update_location()
		if not journey.save_game(): message("Не удалось сохранить поездку.")
	show_page("")
	refresh()

func _input(event:InputEvent) -> void:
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
	if key == KEY_TAB and playing and page not in ["menu","settings","network","lan"]:
		learned.field = true
		show_page("" if page == "field" else "field")
	elif key == KEY_ESCAPE:
		if page in ["lan","network"]: cancel_join()
		elif playing and page != "": show_page("")
		else: show_page("menu")
	elif page == "dialogue" and key >= KEY_1 and key <= KEY_9:
		var replies: Array = dialogue_choices().keys()
		if key - KEY_1 < replies.size(): choose_reply(replies[key - KEY_1])
	else: return
	get_viewport().set_input_as_handled()
	refresh()
