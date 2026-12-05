extends Node3D

const Station = preload("res://scripts/station/interaction.gd")
const World = preload("res://scripts/world/world.gd")
const Vehicle = preload("res://scripts/vehicle/vehicle.gd")
const Journey = preload("res://scripts/journey/journey.gd")
const RouteMap = preload("res://scripts/ui/route_map.gd")
const Album = preload("res://scripts/ui/photo_album.gd")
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
var remote_pack := ""
const OBJECT_ACTIONS := {
	"board":["service","wash","paint","interior","feed"],
	"dashboard":["music","rescue","feed"],
	"traveler":["shop","buy_part","badge","sell","take_parcel","drop_parcel","adopt","help_driver","call_driver","barter","yield_herd","shelter"],
	"npc":["badge","take_parcel","drop_parcel"],
	"counter":["shop","buy_part","sell"],
	"supplies":["shop","buy_part","sell"],
	"fire":["cook","tea","rest"], "stove":["cook","tea","rest"],
	"garden":["harvest"], "workbench":["craft","workshop","interior","service"],
	"noticeboard":["camp","garden","harvest","workshop","take_parcel","drop_parcel","shelter"],
	"visit_stop":["camp","take_parcel","drop_parcel"],
	"fishing":["cast_fishing","reel_deep","reel_surface"], "forage":["forage"],
	"encounter":["help_driver","call_driver","barter","yield_herd","shelter"],
	"backpack":["drink","eat","photo","rescue"]
}
const OBJECT_NAMES := {
	"board":"Автомобиль", "dashboard":"Приборная панель", "traveler":"Путник", "npc":"Радистка",
	"counter":"Касса", "supplies":"Прилавок", "fire":"Костёр", "stove":"Печь",
	"garden":"Грядка", "workbench":"Верстак", "noticeboard":"Доска объявлений", "visit_stop":"Книга путников",
	"fishing":"Снасти", "forage":"Съедобные растения", "encounter":"Встреча в пути"
}
var catalog := "records"
var sheet := 0
const ALBUMS := {"records":"Диски", "badges":"Значки", "memories":"Воспоминания", "photos":"Фотографии"}
var remote_status := ""
var remote_actions := {}
var remote_journal := ""
var remote_route := 0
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
	journey.new_game(false)
	add_child(hud)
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
	overlay.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -36
	overlay.add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	card.offset_left = 40
	card.offset_top = -232
	card.offset_right = 515
	card.offset_bottom = 240
	card.add_theme_stylebox_override("panel", style(PANEL, 20))
	card.add_child(body)
	body.add_theme_constant_override("separation", 6)
	multiplayer.peer_connected.connect(func(_id): last_payload.clear())
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(func(): disconnect_game("Не удалось подключиться. Проверьте адрес хоста."))
	multiplayer.server_disconnected.connect(func(): disconnect_game("Связь с водителем прервана."))
	multiplayer.peer_disconnected.connect(func(id): peer_last_action.erase(id))
	world.update_world(0, 0, 9.0)
	settings.load("user://settings.cfg")
	car.mouse_sensitivity = float(settings.get_value("camera","sensitivity",1.0))
	car.camera_shake_enabled = bool(settings.get_value("camera","shake",true))
	set_volume(float(settings.get_value("audio","volume",-8.0)),false)
	show_page("menu")
	if DisplayServer.get_name() != "headless":
		steam_trip.initialize()
		var args := OS.get_cmdline_args()
		var marker := args.find("+connect_lobby")
		if marker >= 0 and marker + 1 < args.size():
			_steam_invite(args[marker + 1].to_int())

func set_volume(v:float, persist:bool=true) -> void:
	AudioServer.set_bus_volume_db(0,v)
	AudioServer.set_bus_mute(0,v <= -60)
	if persist: preference("audio","volume",v)

func preference(group:String, key:String, value:Variant) -> void:
	settings.set_value(group,key,value)
	settings.save("user://settings.cfg")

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
	if next != "dialogue":
		speaker = null
		dialogue_answer = ""
	page = next
	var free_look := playing and next == ""
	car.set_process_unhandled_input(free_look)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if free_look else Input.MOUSE_MODE_VISIBLE
	card.visible = next != ""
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
		"dialogue":
			var greeting: String
			if speaker.kind == "traveler":
				var story: bool = not journey.endless and speaker_chapter < journey.PEOPLE.size()
				line(journey.PEOPLE[speaker_chapter] if story else "Путник",28)
				greeting = journey.REQUESTS[speaker_chapter] if story else "Доброго пути!"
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
			line("В дороге", 30)
			line("W — газ, S — тормоз и задний ход, A/D — руль, пробел — тормоз. E — выйти или сесть. V — вид из салона. Двигайте мышью для обзора.")
			line("Пешком: WASD — идти, Shift — бег, Ctrl — присесть, пробел — прыжок. E — взаимодействие, F — действия у предмета, I или Tab — рюкзак, J — дневник, M — карта, Esc — меню.")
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
		"map":
			line("Карта дороги", 30)
			route_map = RouteMap.new()
			route_map.branch = remote_route if passenger else journey.route
			route_map.destination = -1 if passenger else journey.destination
			route_map.custom_minimum_size = Vector2(650,355).min(get_viewport().get_visible_rect().size*0.68)
			body.add_child(route_map)
			update_map()
			button("Вернуться в дорогу",show_page.bind(""))
		"journal", "actions", "inventory", "album":
			var titles := {"journal":"Дневник","album":ALBUMS[catalog],"inventory":"Рюкзак"}
			line(titles.get(next,OBJECT_NAMES.get(context_kind,"Взаимодействие")),30)
			var sc := ScrollContainer.new()
			sc.custom_minimum_size.y = 236
			body.add_child(sc)
			var entries := VBoxContainer.new()
			entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sc.add_child(entries)
			if next == "journal":
				var l := Label.new()
				l.text = remote_journal if passenger else journey.journal_text()
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				entries.add_child(l)
				button("Карта дороги",show_page.bind("map"),entries)
				if not passenger:
					for key in ALBUMS:
						button(ALBUMS[key], open_album.bind(key,0), entries)
			elif next == "album":
				var l := Label.new()
				l.text = journey.collection_text(catalog,sheet)
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				entries.add_child(l)
				if catalog == "photos":
					var keys:Array = journey.photos.keys()
					for index in range(sheet*6,mini(sheet*6+6,keys.size())):
						entries.add_child(Album.preview(str(keys[index])))
				if sheet > 0: button("Назад", open_album.bind(catalog,sheet-1), entries)
				if sheet+1 < journey.collection_pages(catalog): button("Дальше",open_album.bind(catalog,sheet+1), entries)
				button("В дневник",show_page.bind("journal"), entries)
			else:
				if next == "inventory":
					var contents := Label.new()
					contents.text = remote_pack if passenger else pack_text()
					entries.add_child(contents)
				var available := object_actions("backpack" if next == "inventory" else context_kind)
				if available.is_empty() and next == "actions":
					var empty := Label.new()
					empty.text = "Сейчас здесь нечего делать."
					entries.add_child(empty)
				for id in available:
					button(str(available[id]), take_action.bind(str(id)), entries)
			button("Вернуться в дорогу", show_page.bind(""))
	notice = line(feedback, 15, AMBER)
	var first := body.find_children("*","Button",true,false)
	if not first.is_empty(): first[0].grab_focus()

func update_map() -> void:
	if page == "map" and is_instance_valid(route_map):
		var edge: String = remote_segment if passenger else journey.segment_id
		var visits: Dictionary = remote_visits if passenger else journey.stop_visits
		var camp_known: bool = remote_camp_known if passenger else journey.camp_stories.has(world.camp_id())
		route_map.set_route(world.graph, car.global_position, car.rotation.y, edge, visits, camp_known)

func open_album(key:String, index:int) -> void:
	catalog = key
	sheet = index
	show_page("album")

func message(s:String) -> void:
	feedback = s
	notice_seconds = 5.0
	if is_instance_valid(notice): notice.text = s

func start_trip(endless:bool) -> void:
	journey.new_game(endless)
	begin()

func begin() -> void:
	world.trip = journey
	world.configure(journey.route_seed,journey.endless)
	car.reset_pose(journey.distance)
	car.position.x = journey.car_x
	car.rotation.y = journey.car_heading
	if journey.route_pose.is_empty() or not world.graph.ensure_edge(journey.route_pose.edge_id):
		car.restore_legacy_route(journey.segment_id)
	else:
		car.apply_route_pose(journey.route_pose)
	journey.distance = car.distance
	car._update_camera(1.0, false)
	world.update_world(-car.position.z, journey.route, journey.hour, car.position.x)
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
	remote_actions.clear()
	remote_distance = 0
	last_snapshot = -1
	remote_visits.clear()
	remote_camp_known = false
	begin()
	request_snapshot.rpc_id(1)

func take_action(id:String) -> void:
	if page == "actions":
		if context_kind != "dashboard" and (not is_instance_valid(context_target) or Station.select(car,journey) != context_target):
			show_page("")
			return
		if not object_actions(context_kind).has(id): return
	elif page == "inventory" and not object_actions("backpack").has(id): return
	if passenger:
		request_action.rpc_id(1, id)
	else:
		local_action(id)

func pack_text() -> String:
	var contents := PackedStringArray([
		"Продукты  ×%d      Вода  ×%d      Похлёбка  ×%d" % [journey.food,journey.water,journey.meals],
		"Лом  ×%d      Запчасти  ×%d" % [journey.scrap,journey.parts],
		"Монеты  ×%d      Жетоны  ×%d" % [journey.coins,journey.tokens],
		"Фотоаппарат  ·  Походная рация"
	])
	if journey.held_fuel > 0: contents.append("В руках канистра · %.1f%% бака" % journey.held_fuel)
	if journey.parcel_destination >= 0: contents.append("Посылка до остановки №%d" % journey.parcel_destination)
	return "\n".join(contents)

func object_actions(kind:String) -> Dictionary:
	var source: Dictionary = remote_actions if passenger else menu_actions()
	var choices := {}
	for id in OBJECT_ACTIONS.get(kind, []):
		if source.has(id): choices[id] = source[id]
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
	journey.segment_id = journey.route_pose.edge_id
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

func local_action(id:String) -> void:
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
	show_page(page)
	refresh()


@rpc("any_peer", "call_remote", "reliable")
func request_action(id:String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var now := Time.get_ticks_msec()
	if not host_active or abs(car.speed) > 0.5 or id.length() > 64 or now - int(peer_last_action.get(sender,-1000)) < 350: return
	if id in OBJECT_ACTIONS.backpack + OBJECT_ACTIONS.dashboard and menu_actions().has(id):
		peer_last_action[sender] = now
		local_action(id)
		action_feedback.rpc_id(sender, feedback)

@rpc("authority", "call_remote", "reliable")
func action_feedback(note:String) -> void:
	if passenger: message(note)

func route_snapshot() -> Dictionary:
	snapshot_sequence += 1
	return {"sequence":snapshot_sequence, "seed":journey.route_seed, "endless":journey.endless,"pose":car.route_pose(),
		"stop_id":journey.current_stop_id, "distance":journey.distance, "speed":car.speed,
		"route":journey.route, "hour":journey.hour}

func trip_details() -> Dictionary:
	return {"camp":[journey.camp_distance,journey.camp_route,journey.workshop,journey.garden],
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

@rpc("authority", "call_remote", "reliable", 1)
func sync_details(details: Dictionary) -> void:
	if not passenger: return
	look_state = details.look
	if journey.gathered != details.gathered or journey.discoveries != details.discoveries:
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
	if changed and page in ["actions","inventory"]: show_page(page)

func appearance_data() -> Array:
	return [journey.paint_index, roundi(journey.dirt), journey.pet, journey.music, int(journey.hour), journey.interior_level, world.weather_name(car.position.length(),journey.route), roundi(journey.fuel)]

func refresh() -> void:
	update_map()
	var m:float = remote_distance if passenger else journey.distance
	var r:int = remote_route if passenger else journey.route
	var radius_m: float = car.position.length()
	road.text = "ДАЛЬНЯЯ ДОРОГА    /    %s    ·    %.2f км от АЗС" % [world.biome_name(radius_m,r), radius_m / 1000.0]
	if playing:
		var segment: String = remote_segment if passenger else journey.segment_id
		var stop_id: String = remote_stop_id if passenger else journey.current_stop_id
		if stop_id == world.camp_id(): road.text += "    ·    Лагерь радистки"
		elif stop_id != "": road.text += "    ·    " + world.graph.stop_name(stop_id)
		elif segment == "camp": road.text += "    ·    Дорога к лагерю"
		car.callv("sync_appearance", look_state if passenger else appearance_data())
		if not passenger:
			car.show_cargo(journey.held_fuel > 0, journey.trunk_fuel > 0)
			car.speed_limit_factor = journey.speed_factor()
			world.set_camp(journey.camp_distance,journey.camp_route,journey.workshop,journey.garden)
		var speed_value:float = target_speed if passenger else car.speed
		road.text += "    ·    %d км/ч" % roundi(absf(speed_value)*3.6)
	resources.text = remote_status if passenger else journey.status_text()
	hint.text = ""
	if playing and page == "":
		hint.text = "Пассажир     ·     F  Панель     ·     I  Рюкзак экипажа     ·     J  Дневник" if passenger else "WASD  Движение     ·     E  Остановиться и выйти     ·     F  Панель     ·     I  Рюкзак     ·     J  Дневник     ·     Esc  Меню"
		if not passenger and car.on_foot:
			var selected = Station.select(car, journey)
			hint.text = selected.interaction_prompt() if selected else "Осмотритесь · наведите взгляд на объект"
			if selected and OBJECT_NAMES.has(selected.kind) and not object_actions(selected.kind).is_empty():
				if hint.text.is_empty(): hint.text = OBJECT_NAMES[selected.kind] + " · E — осмотреть"
				else: hint.text += "     ·     F — действия"
			elif selected and hint.text.is_empty(): hint.text = OBJECT_NAMES.get(selected.kind, "Осмотреть") + " · E"
			if journey.held_fuel > 0: hint.text += "     ·     Канистра %.1f%%" % journey.held_fuel
			if feedback != "": hint.text += "     ·     " + feedback
		elif feedback != "": hint.text = feedback
		elif not passenger and journey.vehicle_stranded: hint.text = "Мотор залит водой · I — достать рацию и вызвать помощь"
		elif not passenger and journey.segment_id == "camp":
			if journey.current_stop_id == world.camp_id():
				hint.text = "Лагерь радистки    ·    E — остановиться и выйти"
			else:
				hint.text += "     ·     До костра %d м" % roundi(car.global_position.distance_to(world.camp_position()))
		elif not passenger and (journey.segment_id in ["approach","main"] or journey.segment_id.begins_with("trunk/")):
			var ahead:float = ceilf(m/journey.STOP)*journey.STOP
			var stop:int = roundi(ahead/journey.STOP)
			hint.text += "     ·     %s через %d м" % [world.poi_kind(stop,r),roundi(ahead-m)]

func _physics_process(delta:float) -> void:
	if notice_seconds > 0 and page == "":
		notice_seconds -= delta
		if notice_seconds <= 0: feedback = ""
	if joining:
		connection_time += delta
		if connection_time > 10: disconnect_game("Водитель не ответил.")
	if playing and passenger:
		car.sync_passenger_pose(target_speed,page == "")
		var observer: Vector3 = car.to_global(car._walk_pos) if car.on_foot else car.position
		world.update_world(-observer.z,remote_route,remote_hour,observer.x)
	elif playing:
		var was_exiting:bool = car.exit_pending
		car.travel_budget = journey.remaining_range()
		var step:float = car.drive(delta,page in ["","dialogue"] and (journey.fuel > 0 or car.on_foot or car.exit_pending))
		if was_exiting and car.on_foot: face_car()
		if not car.on_foot and car.traveled_length > 0:
			journey.travel(step,car.traveled_length)

		update_location()
		if page == "dialogue" and (not is_instance_valid(speaker) or car._camera.global_position.distance_to(speaker.global_position) > 3.8):
			show_page("")
		var observer: Vector3 = car.to_global(car._walk_pos) if car.on_foot else car.position
		world.update_world(-observer.z,journey.route,journey.hour,observer.x)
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
	car._look = Vector2(PI/2, -0.22)
	car._update_camera(0, false)
	message("")

func _notification(what:int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and playing and not passenger:
		journey.save_game()

func _input(event:InputEvent) -> void:
	var key:int
	if event is InputEventJoypadButton and event.pressed:
		key = {JOY_BUTTON_START:KEY_ESCAPE,JOY_BUTTON_Y:KEY_E,JOY_BUTTON_LEFT_SHOULDER:KEY_F,JOY_BUTTON_X:KEY_TAB,JOY_BUTTON_BACK:KEY_J}.get(event.button_index,0)
	elif event is InputEventKey and event.pressed and not event.echo:
		key = event.physical_keycode
	else: return
	if page == "dialogue":
		if key == KEY_ESCAPE:
			show_page("")
		elif key >= KEY_1 and key <= KEY_9:
			var replies: Array = dialogue_choices().keys()
			if key - KEY_1 < replies.size(): choose_reply(replies[key - KEY_1])
		else: return
		get_viewport().set_input_as_handled()
		return
	if key not in [KEY_ESCAPE,KEY_TAB,KEY_I,KEY_F,KEY_J,KEY_M,KEY_E]: return
	if page in ["lan","network"] and key != KEY_ESCAPE: return
	match key:
		KEY_ESCAPE:
			if page in ["lan","network"]: cancel_join()
			elif page == "menu" and playing: show_page("")
			elif playing and page != "": show_page("")
			else: show_page("menu")
		KEY_TAB, KEY_I:
			if playing and page in ["","inventory"]:
				show_page("" if page == "inventory" else "inventory")
				get_viewport().set_input_as_handled()
		KEY_F:
			if playing and page == "":
				if passenger or not car.on_foot: open_object("dashboard")
				else:
					var selected = Station.select(car,journey)
					if selected and OBJECT_NAMES.has(selected.kind): open_object(selected.kind,selected)
		KEY_M:
			if playing and page in ["","map"]: show_page("" if page == "map" else "map")
		KEY_J:
			if playing and page in ["","journal"]: show_page("" if page == "journal" else "journal")
		KEY_E:
			if playing and not passenger and page == "":
				if car.on_foot:
					var selected = Station.select(car,journey)
					if selected:
						selected.interact()
						if selected.action in ["npc","traveler"]:
							speaker = selected
							speaker_chapter = journey.chapter
							show_page("dialogue")
						elif selected.action in ["visit_stop","pickup"]:
							message(selected.feedback)
							if not journey.save_game(): message("Не удалось сохранить поездку.")
						elif selected.action == "encounter":
							message(journey.event_hint() if journey.event_kind()!="" else "Вы уже помогли здесь.")
							open_object("encounter",selected)
						elif selected.kind in ["stove","supplies","noticeboard","workbench","fishing","forage","garden"]:
							open_object(selected.kind,selected)
						elif selected.action in ["buy","pump","take","store","pour","fire"] and not journey.save_game():
							message("Не удалось сохранить поездку.")
				elif not car.exit_pending:
					car.toggle_foot()
					if car.on_foot: face_car()
					else: message("Тормозим для выхода…")
				get_viewport().set_input_as_handled()
	refresh()

