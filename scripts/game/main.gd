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
var target_m := 0.0
var target_heading := 0.0
var target_speed := 0.0
var remote_segment := "main"
var remote_stop_id := ""
var speaker: Node3D
var target_x := 0.0
var last_payload := {}
var look_state := [0, 0.0, "", "", 9.0, 0, ""]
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
	if next != "dialogue": speaker = null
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
			line("У костра", 28)
			line(journey.camp_dialogue(), 18)
			var replies: Dictionary = journey.camp_choices()
			var index := 1
			for id in replies:
				button("%d · %s" % [index, replies[id]], choose_reply.bind(id))
				index += 1
		"settings":
			line("В дороге", 30)
			line("W — газ, S — тормоз и задний ход, A/D — руль, пробел — тормоз. E — выйти или сесть. V — вид из салона. Двигайте мышью для обзора.")
			line("Пешком: WASD — идти, Shift — бег, Ctrl — присесть, пробел — прыжок. Tab — действия на стоянке, J — дневник, M — карта, Esc — меню.")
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
			var map := RouteMap.new()
			map.meters = remote_distance if passenger else journey.distance
			map.branch = remote_route if passenger else journey.route
			map.destination = -1 if passenger else journey.destination
			map.custom_minimum_size = Vector2(280,225)
			body.add_child(map)
			button("Вернуться в дорогу",show_page.bind(""))
		"journal", "actions", "album":
			line("Дневник" if next == "journal" else (ALBUMS[catalog] if next == "album" else "Стоянка"), 30)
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
				var available:Dictionary = remote_actions if passenger else menu_actions()
				for id in available:
					button(str(available[id]), take_action.bind(str(id)), entries)
			button("Вернуться в дорогу", show_page.bind(""))
	notice = line(feedback, 15, AMBER)
	var first := body.find_children("*","Button",true,false)
	if not first.is_empty(): first[0].grab_focus()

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
	world.world_seed = journey.route_seed
	car.reset_pose(journey.distance)
	car.position.x = journey.car_x
	car.rotation.y = journey.car_heading
	car._update_camera(1.0, false)
	world.update_world(journey.distance, journey.route, journey.hour)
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
	target_m = 0
	begin()

func take_action(id:String) -> void:
	if passenger:
		request_action.rpc_id(1, id)
	else:
		local_action(id)

func menu_actions() -> Dictionary:
	var choices: Dictionary = journey.actions()
	if journey.distance < 210.0:
		choices.erase("branch")
	if journey.current_stop_id == world.camp_id():
		choices.erase("rest")
	return choices

func update_location() -> void:
	journey.car_x = car.position.x
	journey.car_heading = car.rotation.y
	journey.segment_id = world.route_at(car.position, journey.segment_id)
	var position_to_check: Vector3 = car._camera.global_position if car.on_foot else car.global_position
	var near_camp := position_to_check.distance_to(world.camp_position()) <= 22.0
	journey.current_stop_id = world.camp_id() if near_camp else ""
	# Nina needs a separate trip to tune the radio between the last two visits.
	var away_on_trip: bool = not car.on_foot and car.traveled_length > 0 and not near_camp
	journey.camp_presence(world.camp_id(), not away_on_trip)

func choose_reply(id:String) -> void:
	if page != "dialogue": return
	if not is_instance_valid(speaker) or car._camera.global_position.distance_to(speaker.global_position) > 3.8:
		show_page("")
		return
	message(journey.camp_reply(id))
	if id != "leave" and not journey.save_game(): message("Не удалось сохранить поездку.")
	show_page("")
	refresh()

func local_action(id:String) -> void:
	if not menu_actions().has(id): return
	var can_capture:bool = id == "photo" and journey.actions().has(id)
	var result:String = journey.act(id)
	if can_capture:
		Album.capture(get_viewport(),hud,"%d/%d" % [journey.route,journey.stop_number()])
	if abs(car.distance - journey.distance) > 0.1: car.reset_pose(journey.distance)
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
	if menu_actions().has(id):
		peer_last_action[sender] = now
		local_action(id)
		action_feedback.rpc_id(sender, feedback)

@rpc("authority", "call_remote", "reliable")
func action_feedback(note:String) -> void:
	if passenger: message(note)

@rpc("authority", "call_remote", "unreliable_ordered")
func snapshot(m:float, x:float, speed_value:float, heading:float, route:int, hour:float, trip_seed:int, segment:String, stop_id:String) -> void:
	if not passenger: return
	world.world_seed = trip_seed
	remote_segment = segment
	remote_stop_id = stop_id
	target_m = m
	target_x = x
	target_speed = speed_value
	target_heading = heading
	remote_route = route
	remote_hour = hour
	

@rpc("authority", "call_remote", "reliable", 1)
func sync_details(status:String, choices:Dictionary, journal:String, appearance:Array, camp:Array) -> void:
	if not passenger: return
	look_state = appearance
	world.callv("set_camp",camp)
	remote_status = status
	var changed := choices != remote_actions
	remote_actions = choices
	remote_journal = journal
	if changed and page == "actions": show_page(page)

func appearance_data() -> Array:
	return [journey.paint_index, roundi(journey.dirt), journey.pet, journey.music, int(journey.hour), journey.interior_level, world.weather_name(journey.distance,journey.route)]

func refresh() -> void:
	var m:float = remote_distance if passenger else journey.distance
	var r:int = remote_route if passenger else journey.route
	road.text = "ДАЛЬНЯЯ ДОРОГА    /    %s    ·    %.2f км" % [world.biome_name(m,r), m / 1000.0]
	if playing:
		var segment: String = remote_segment if passenger else journey.segment_id
		var stop_id: String = remote_stop_id if passenger else journey.current_stop_id
		if stop_id == world.camp_id(): road.text += "    ·    Лагерь радистки"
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
		hint.text = "Пассажир     ·     Tab  Стоянка     ·     J  Дневник" if passenger else "WASD  Движение     ·     E  Остановиться и выйти     ·     Tab  Стоянка     ·     J  Дневник     ·     Esc  Меню"
		if not passenger and car.on_foot:
			var selected = Station.select(car, journey)
			hint.text = selected.interaction_prompt() if selected else "Осмотритесь · наведите взгляд на объект"
			if journey.held_fuel > 0: hint.text += "     ·     Канистра %.1f%%" % journey.held_fuel
			if feedback != "": hint.text += "     ·     " + feedback
		elif feedback != "": hint.text = feedback
		elif not passenger and journey.segment_id == "camp":
			if journey.current_stop_id == world.camp_id():
				hint.text = "Лагерь радистки    ·    E — остановиться и выйти"
			else:
				hint.text += "     ·     До костра %d м" % roundi(car.global_position.distance_to(world.camp_position()))
		elif not passenger:
			var ahead:float = ceilf(m/250.0)*250.0
			var stop:int = roundi(ahead/250)
			hint.text += "     ·     %s через %d м" % [world.poi_kind(stop,r),roundi(ahead-m)]

func _physics_process(delta:float) -> void:
	if notice_seconds > 0 and page == "":
		notice_seconds -= delta
		if notice_seconds <= 0: feedback = ""
	if joining:
		connection_time += delta
		if connection_time > 10: disconnect_game("Водитель не ответил.")
	if playing and passenger:
		remote_distance = target_m if abs(target_m-remote_distance)>12 else lerpf(remote_distance,target_m, minf(1,delta*14))
		car.sync_passenger(remote_distance,target_speed,target_x,page == "",target_heading)
		world.update_world(remote_distance,remote_route,remote_hour)
	elif playing:
		var was_exiting:bool = car.exit_pending
		var before: Vector3 = car.position
		var step:float = car.drive(delta,page in ["","dialogue"] and (journey.fuel > 0 or car.on_foot or car.exit_pending))
		if was_exiting and car.on_foot: face_car()
		if not car.on_foot and car.traveled_length > 0:
			journey.travel(step,car.traveled_length)
			if journey.last_path_length < car.traveled_length:
				car.position.x = lerpf(before.x,car.position.x,journey.last_path_length / car.traveled_length)
				car.distance = journey.distance
				car.speed = 0
		update_location()
		if page == "dialogue" and (not is_instance_valid(speaker) or car._camera.global_position.distance_to(speaker.global_position) > 3.8):
			show_page("")
		world.update_world(journey.distance,journey.route,journey.hour)
		autosave_time += delta
		if autosave_time >= 60:
			autosave_time = 0
			journey.save_game()
		net_tick += delta
		if host_active and net_tick >= 0.2:
			net_tick = 0
			if not multiplayer.get_peers().is_empty():
				var choices:Dictionary = menu_actions() if abs(car.speed)<0.5 else {}
				snapshot.rpc(journey.distance,car.position.x,car.speed,car.rotation.y,journey.route,journey.hour,journey.route_seed,journey.segment_id,journey.current_stop_id)
				var appearance := appearance_data()
				var camp := [journey.camp_distance,journey.camp_route,journey.workshop,journey.garden]
				var details := {"camp":camp,"status":journey.status_text(),"choices":choices,"journal":journey.journal_text(),"look":appearance}
				if details != last_payload:
					last_payload = details
					sync_details.rpc(details.status,choices,details.journal,appearance,camp)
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
		key = {JOY_BUTTON_START:KEY_ESCAPE,JOY_BUTTON_Y:KEY_E,JOY_BUTTON_X:KEY_TAB,JOY_BUTTON_BACK:KEY_J}.get(event.button_index,0)
	elif event is InputEventKey and event.pressed and not event.echo:
		key = event.physical_keycode
	else: return
	if page == "dialogue":
		if key == KEY_ESCAPE:
			show_page("")
		elif key >= KEY_1 and key <= KEY_9:
			var replies: Array = journey.camp_choices().keys()
			if key - KEY_1 < replies.size(): choose_reply(replies[key - KEY_1])
		else: return
		get_viewport().set_input_as_handled()
		return
	if key not in [KEY_ESCAPE,KEY_TAB,KEY_J,KEY_M,KEY_E]: return
	if page in ["lan","network"] and key != KEY_ESCAPE: return
	match key:
		KEY_ESCAPE:
			if page in ["lan","network"]: cancel_join()
			elif page == "menu" and playing: show_page("")
			else: show_page("menu")
		KEY_TAB:
			if playing:
				if page == "actions": show_page("")
				elif page == "" and (passenger or abs(car.speed)<1): show_page("actions")
				elif page == "": message("Для стоянки остановите машину.")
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
						if selected.action == "npc":
							speaker = selected
							show_page("dialogue")
						elif selected.action in ["buy","pump","take","store","pour","fire"] and not journey.save_game():
							message("Не удалось сохранить поездку.")
				elif not car.exit_pending:
					car.toggle_foot()
					if car.on_foot: face_car()
					else: message("Тормозим для выхода…")
				get_viewport().set_input_as_handled()
	refresh()

