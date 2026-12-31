extends RefCounted

const RoadLife := preload("res://scripts/world/road_life.gd")
const ItemActions := preload("res://scripts/items/item_actions.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const VehicleModel := preload("res://scripts/vehicle/vehicle_config.gd")
const PlaceNames := preload("res://scripts/station/place_names.gd")
const Road := preload("res://scripts/world/world.gd")
const Climate := preload("res://scripts/world/environment_state.gd")
const SleepProfiles := preload("res://scripts/journey/sleep_profiles.gd")
const PrivalAct := preload("res://scripts/prival/prival_act.gd")
const North := preload("res://scripts/story/northern_route.gd")
const NorthPanel := preload("res://scripts/story/north_panel.gd")
const STOP := 2500.0
const NEAR := 26.0
const OIL_RATE := 0.00028
const TIRE_RATE := 0.00036
const PEOPLE := ["Вера, почтальон", "Макар, механик", "Ася, фотограф", "Лев, музыкант", "Нина, радистка"]
const REQUESTS := [
	"Письмо промокло, но адрес цел. Отвези его на следующую стоянку.",
	"За следующим столбиком ждут ремень вентилятора. Отдай одну запчасть.",
	"В старом альбоме пропал целый разворот. Сделай снимок на следующей стоянке.",
	"У ребят на севере концерт под открытым небом. Привези им горячий ужин.",
	"Отвези позывной на следующую станцию. Передай: «Мы всё ещё в пути».",
]
const MEMORIES := [
	"Открытка с печатью Северной почты",
	"Карта мастерских Макара",
	"Снимок горящего окна",
	"Билет на концерт у дороги",
	"Позывной Северного Фонаря",
]
const StopMemory := preload("res://scripts/station/stop_memory.gd")
const RECORDS = preload("res://scripts/station/loot_catalog.gd").RECORDS
const BADGES := ["Световой меч", "Чёрный кот", "Лук", "Миленькая крыска", "Плюшевый тараканчик", "Книга", "Всадник на тирексе", "Фрикаделька", "Дракончик", "Огонёк", "Лиса", "Кубик D20", "Черепок с зелёными глазами", "Помидор", "Семейники в сердечко", "Волчонок", "Оленёнок", "Ктулху", "Бокал вина", "Девочка-вампир", "Коза"]
const PAINT := ["Охра", "Бирюза", "Терракота", "Слива"]
const INTERIOR := ["Штатный салон", "Походный термос", "Горшок с мятой", "Гирлянда"]
const PAGE_SIZE := 6
const NEW_FIELDS := ["interior_level", "parcel_destination", "parcel_origin"]
const ACTIVITY_FIELDS := ["stop_changes", "found_items", "events_done", "gathered", "fishing_spot", "hydration"]
const SAVE_FIELDS := ["endless", "distance", "route", "hour", "fuel", "oil", "tires", "dirt", "energy", "food", "water", "scrap", "parts", "meals", "coins", "tokens", "reputation", "paint_index", "camp_distance", "camp_route", "workshop", "garden", "harvest_at", "elapsed", "pet", "pet_energy", "music", "records", "badges", "discoveries", "photos", "chapter", "destination", "arrived", "route_choices", "save_version"]
const PERSIST_PATH := "user://roadward_journey.json"

const ROUTE_FIELDS := ["route_seed", "segment_id", "car_x", "car_heading", "camp_stories", "route_pose", "stop_visits", "signed_stop_id", "odometer", "tire_type"]
const TIRE_NAMES := {"summer":"летние", "winter":"зимние","studded":"зимние с шипами","allseason":"всесезонные", "offroad":"внедорожные"}
# Matches the chassis order, left front/rear then right front/rear.
const WHEEL_NAMES := ["Переднее левое","Заднее левое","Переднее правое","Заднее правое"]
const WHEEL_CODES := ["ПЛ","ЗЛ","ПП","ЗП"]
var wheel_condition := [90.0,90.0,90.0,90.0]
var wheel_pressure := [2.2,2.2,2.2,2.2]
var wheel_load := [1.0,1.0,1.0,1.0]
var inventory := Inventory.new()
var vehicle_config: Resource = preload("res://scripts/vehicle/wagon.tres"):
	set(value):
		if vehicle_config != value: wheel_pressure.fill(value.tire_pressure_bar)
		vehicle_config = value
		inventory.configure(value)
var vehicle_id := "wagon":
	set(value):
		if not VehicleModel.available().has(value): return
		var path := "res://scripts/vehicle/%s.tres" % value
		if not ResourceLoader.exists(path): return
		vehicle_id = value
		vehicle_config = load(path)
const Appearance := preload("res://scripts/driver/appearance.gd")
var appearance := Appearance.defaults()
var tire_pressure: float:
	get: return wheel_pressure.min()
	set(value): wheel_pressure.fill(value)
var drive_speed := 0.0
var loose_surface := 0.0
var surface_wetness := 0.0
var item_feedback := ""
var item_animation := ""
var roadside_state := {}
var tire_type := "summer"

func _init() -> void:
	inventory.configure(vehicle_config)
	inventory.setup()

func pour_fuel(seconds: float, uid: int) -> float:
	var can := inventory.can_at("hand")
	if not can or can.uid != uid or can.fuel_type != inventory.fuel_type: return 0.0
	if not is_finite(seconds) or seconds <= 0 or fuel >= 100: return 0.0
	var space := (100.0-fuel)*inventory.tank_liters/100.0
	var amount := minf(seconds,minf(can.liters,space))
	if amount <= 0: return 0.0
	can.liters = maxf(0,can.liters-amount)
	fuel = minf(100.0,fuel+amount*100.0/inventory.tank_liters)
	inventory.revision += 1
	return amount

func move_can(place: String) -> bool:
	return inventory.move(inventory.can_at("hand" if place == "trunk" else "trunk"),place)

func item_options(kind: String) -> Array:
	return ItemActions.options(self,kind)

var route_pose: Dictionary = {}
var observer_xz := Vector2.INF
var _conditions := {}
var _conditions_xz := Vector2.INF
var _conditions_minutes := -1.0
var _conditions_seed := -1
var _conditions_scale := -1.0

func absolute_minutes() -> float:
	return game_day() * 1440.0 + hour * 60.0

func local_conditions() -> Dictionary:
	var xz := observer_xz if observer_xz.is_finite() else Vector2(route_pose.get("x", car_x), route_pose.get("z", -distance))
	var minutes := absolute_minutes()
	if _conditions_xz!=xz or _conditions_minutes!=minutes or _conditions_seed!=route_seed or _conditions_scale!=Climate.real_seconds_per_game_minute:
		_conditions_xz = xz
		_conditions_minutes = minutes
		_conditions_seed = route_seed
		_conditions_scale = Climate.real_seconds_per_game_minute
		_conditions = Climate.sample(xz,route_seed,minutes)
	return _conditions
var stop_visits: Dictionary = {}
var legacy_stations := {}
# Preserve the original roadside layout of pre-0.7 saves.
var compact_posts := false
var signed_stop_id := ""
var odometer := 0.0
var route_seed := 107
var segment_id := "main"
var vehicle_stranded := false
# -2 uses the vehicle pose, -1 means the walker is outside any highway stop.
var walking_station := -2
var current_stop_id := ""
var car_x := 0.0
var car_heading := 0.0
var last_path_length := 0.0
var held_fuel: float:
	get: return inventory.fuel_percent("hand")
	set(value): inventory.set_fuel_percent("hand",value)
var trunk_fuel: float:
	get: return inventory.fuel_percent("trunk")
	set(value): inventory.set_fuel_percent("trunk",value)
var camp_stories: Dictionary = {}
var active_camp_id := ""
enum RadioStory { INTRO, NEED_FUEL, BOUGHT_FUEL, REPAIRING, ON_AIR, COMPLETE }

const CARGO_FIELDS := ["held_fuel", "trunk_fuel"]
const PUMP_PRICE := 3
const CAN_PRICE := 4
const CAN_CAPACITY := 25.0
const NAVIGATOR_PRICE := 6
const FIELD_FIELDS := ["paper_map", "notebook_location", "navigator_location", "navigator_mode", "explored_edges"]
var paper_map := false
var notebook_location := "missing"
var navigator_location := "missing"
var navigator_mode := "course"
var explored_edges: Dictionary = {}

var endless := false
var distance := 0.0
var route := 0
var hour := 6.25
var fuel := 78.0
var oil := 85.0
var tires: float:
	get: return wheel_condition.min()
	set(value): wheel_condition.fill(value)
var mud := 0.0
var dirt := 4.0:
	set(value):
		if value < dirt and dirt > 0.0: mud *= value / dirt
		dirt = value
var energy := 85.0
var food: int:
	get: return inventory.amount("food")
	set(value): inventory.set_count("food",value)
var water: int:
	get: return inventory.amount("water")
	set(value): inventory.set_count("water",value)
var scrap: int:
	get: return inventory.amount("scrap")
	set(value): inventory.set_count("scrap",value)
var parts: int:
	get: return inventory.amount("parts")
	set(value): inventory.set_count("parts",value)
var meals: int:
	get: return inventory.amount("meals")
	set(value): inventory.set_count("meals",value)
var coins := 12
var tokens := 0
var reputation := 0
var paint_index := 0
var camp_distance := 0.0
var camp_route := 0
var workshop := false
var garden := false
var harvest_at := 0.0
var elapsed := 0.0
var pet := ""
var pet_energy := 0.0
var music := ""
var vehicle_state := {}
var route_task := {}
var playback_seconds := 0.0
var records: Array = []
var badges: Array = []
# Each explored stop occupies a single entry; scenery never enters a save.
var discoveries: Dictionary = {}
var photos: Dictionary = {}
var chapter := 0
var destination := -1
var arrived := false
var route_choices: Dictionary = {}
var save_version := 4
const SaveJob := preload("res://scripts/journey/save_job.gd")
var _pending_save: SaveJob
var _recovered_path := ""
var interior_level := 0
var parcel_destination := -1
var parcel_origin := -1
var events_done: Dictionary = {}
var stop_changes := {}
var found_items: Dictionary:
	get: return inventory.found()
	set(value): inventory.replace_found(value)
var gathered: Dictionary = {}
var fishing_spot := ""
var hydration := 100.0
var satiety := 80.0
var restedness := 85.0
var good_sleep_until := 0.0
var prival_act: Dictionary = {}
var north: Dictionary = {}
var _sleep_serial := 0
var _sleep_offer: Dictionary = {}

func needs_snapshot() -> Dictionary:
	return {"satiety":satiety, "hydration":hydration, "restedness":restedness,
		"good_sleep_until":good_sleep_until}

func _valid_needs(value: Variant) -> bool:
	if not value is Dictionary: return false
	for field in ["satiety","hydration","restedness","good_sleep_until"]:
		var number = value.get(field)
		if typeof(number) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(number) or number < 0:
			return false
		if field != "good_sleep_until" and number > 100: return false
	return true

func sleep_preview(place: String, until_rested := false) -> Dictionary:
	if place == "ground" and inventory.carrying_fuel():
		sleep_cancel()
		return {}
	var climate := local_conditions()
	if place in ["ground","chair","tent"]:
		climate = climate.duplicate()
		climate.wind *= 1.0-inventory.protection("wind")
		climate.precipitation *= 1.0-inventory.protection("rain")
	_sleep_offer = SleepProfiles.estimate(place, climate, hour, satiety,
		restedness, not pet.is_empty(), not music.is_empty(), hydration, inventory.protection("warmth"),
		inventory.odor(), until_rested, inventory.cabin_fill())
	if _sleep_offer.is_empty(): return {}
	_sleep_serial += 1
	_sleep_offer.id = _sleep_serial
	_sleep_offer.elapsed = elapsed
	_sleep_offer.satiety = satiety
	_sleep_offer.hydration = hydration
	_sleep_offer.restedness = restedness
	_sleep_offer.pet = pet
	_sleep_offer.music = music
	_sleep_offer.revision = inventory.revision
	return _sleep_offer.duplicate()

func sleep_cancel() -> void:
	_sleep_offer.clear()

func sleep_commit(id: int) -> bool:
	if _sleep_offer.is_empty() or _sleep_offer.id != id or _sleep_offer.elapsed != elapsed:
		return false
	# Another passenger can use shared supplies while the driver's preview is open.
	if _sleep_offer.revision != inventory.revision or _sleep_offer.hydration != hydration or _sleep_offer.satiety != satiety or _sleep_offer.restedness != restedness or _sleep_offer.pet != pet or _sleep_offer.music != music:
		sleep_cancel()
		return false
	var offer := _sleep_offer
	_sleep_offer = {}
	_advance_clock(offer.hours, true)
	restedness = offer.after
	energy = minf(100.0 * stamina_factor(), energy + offer.hours * 11.0 * offer.quality)
	if offer.place in ["van","camper"] and offer.quality >= 0.85:
		good_sleep_until = elapsed + 6.0
	if not pet.is_empty():
		pet_energy = minf(100.0, pet_energy + offer.hours * 4.0)
	return true

func _need_deficit() -> float:
	return 1.0 - smoothstep(0, 35, minf(satiety, minf(hydration, restedness)))

func stamina_factor() -> float:
	return 1.0 - 0.50 * _need_deficit()

func walk_factor() -> float:
	return (1.0 - 0.25 * _need_deficit()) * inventory.pace()

func accuracy_factor() -> float:
	return 1.0 - (0.20 if inventory.bonus_until > elapsed else 0.30) * _need_deficit()

func walked(metres: float, running: bool) -> void:
	if not is_finite(metres) or metres <= 0: return
	var effort := metres * (1.7 if running else 1.0)
	satiety = maxf(0, satiety - effort * 0.0025)
	hydration = maxf(0, hydration - effort * 0.004)
	energy = clampf(energy - effort * 0.008, 0, 100.0 * stamina_factor())

func needs_text() -> String:
	var text := tr("Сытость %d%% · Вода в организме %d%% · Бодрость %d%%\nВыносливость %d/%d") % [
		roundi(satiety), roundi(hydration), roundi(restedness), roundi(energy), roundi(100 * stamina_factor())]
	if _need_deficit() > 0.005:
		text += tr("\nШаг %d%% · точность %d%%") % [roundi(100 * walk_factor()), roundi(100 * accuracy_factor())]
	if inventory.mood > 0: text += tr("\nНастроение +%d") % ceili(inventory.mood)
	if inventory.bonus_until > elapsed: text += tr(" · точность выше ещё %.1f ч") % (inventory.bonus_until-elapsed)
	if elapsed < good_sleep_until: text += tr("\nПосле уютной ночёвки хорошее настроение.")
	return text

func camp_presence(id: String, nearby: bool) -> void:
	active_camp_id = id
	if not nearby and _radio_stage() == RadioStory.REPAIRING:
		camp_stories[id] = RadioStory.ON_AIR

func _radio_stage() -> int:
	return int(camp_stories.get(active_camp_id, RadioStory.INTRO))

func begin_camp_conversation() -> void:
	if not active_camp_id.is_empty() and not camp_stories.has(active_camp_id):
		camp_stories[active_camp_id] = RadioStory.INTRO

func record_camp_purchase() -> void:
	if _radio_stage() == RadioStory.NEED_FUEL:
		camp_stories[active_camp_id] = RadioStory.BOUGHT_FUEL

func _has_full_can() -> bool:
	return held_fuel >= CAN_CAPACITY or trunk_fuel >= CAN_CAPACITY

func camp_dialogue() -> String:
	match _radio_stage():
		RadioStory.INTRO:
			return tr("Слышишь тишину? Передатчик цел, а генератор встал. Купишь полную канистру на АЗС?")
		RadioStory.NEED_FUEL:
			return tr("На АЗС продают канистры за четыре монеты. Мне нужна одна полная для генератора.")
		RadioStory.BOUGHT_FUEL:
			return tr("Привёз бензин? Пока работает генератор, я смогу поймать северную почту.") if _has_full_can() else tr("Мне нужна полная канистра. Купи её у кассы и привези сюда.")
		RadioStory.REPAIRING:
			return tr("Пока ты в дороге, я настрою антенну. Заезжай после следующего выезда.")
		RadioStory.ON_AIR:
			return tr("Ответили! На севере записали наши позывные. Вот твои шесть монет и жетон радиста.")
	return tr("В эфире Северная почта. Твой позывной здесь помнят.")

func camp_choices() -> Dictionary:
	var choices := {}
	match _radio_stage():
		RadioStory.INTRO: choices.accept = tr("Привезу канистру.")
		RadioStory.BOUGHT_FUEL:
			if _has_full_can(): choices.deliver = tr("Забирай канистру.")
		RadioStory.ON_AIR: choices.reward = tr("Рад, что связь вернулась. Спасибо!")
	choices.leave = tr("До встречи, Нина.")
	choices.ask = tr("Кого ты пытаешься услышать?")
	return choices

func camp_reply(choice: String) -> String:
	if active_camp_id.is_empty() or not camp_choices().has(choice):
		return ""
	match choice:
		"ask":
			return tr("Северную почту. Раньше брат выходил на связь каждый вечер, когда почтовая машина проходила перевал.")
		"accept":
			camp_stories[active_camp_id] = RadioStory.NEED_FUEL
			return tr("В дневнике новое поручение Нины.")
		"deliver":
			if held_fuel >= CAN_CAPACITY:
				held_fuel = 0
			else:
				trunk_fuel = 0
			camp_stories[active_camp_id] = RadioStory.REPAIRING
			return camp_dialogue()
		"reward":
			camp_stories[active_camp_id] = RadioStory.COMPLETE
			coins += 6
			tokens += 1
			reputation += 1
			return tr("Связь с Северной почтой восстановлена. Получено 6 монет и жетон радиста.")
	return ""

func new_game(is_endless: bool) -> void:
	finish_save()
	var fresh: RefCounted = get_script().new()
	inventory = fresh.inventory
	vehicle_state = {}
	route_task = {}
	playback_seconds = 0.0
	roadside_state = {}
	legacy_stations = {}
	compact_posts = true
	vehicle_id = fresh.vehicle_id
	appearance = fresh.appearance
	tire_pressure = vehicle_config.tire_pressure_bar
	wheel_load.fill(1.0)
	loose_surface = 0.0
	surface_wetness = 0.0
	mud = 0.0
	drive_speed = 0.0
	for field in SAVE_FIELDS + NEW_FIELDS + ACTIVITY_FIELDS + ROUTE_FIELDS + FIELD_FIELDS:
		if field not in Inventory.STOCK and field != "found_items": set(field, fresh.get(field))
	for field in ["satiety","restedness","good_sleep_until","prival_act","north"]:
		set(field, fresh.get(field))
	walking_station = -2
	sleep_cancel()
	current_stop_id = ""
	observer_xz = Vector2.INF
	route_seed = randi_range(1, 2147483646)
	endless = is_endless

func field_access(tab: String) -> bool:
	match tab:
		"map": return paper_map or navigator_location != "missing"
		"journal": return notebook_location == "pack"
	return true

func record_explored_edge(edge: String) -> void:
	if not edge.is_empty():
		explored_edges[edge] = true

func field_actions(kind: String) -> Dictionary:
	var choices := ItemActions.choices(self,kind)
	match kind:
		"noticeboard":
			if not paper_map: choices.take_paper_map = tr("Взять бумажную карту")
			if notebook_location == "missing": choices.take_notebook = tr("Взять дорожный блокнот")
		"counter":
			if navigator_location == "missing" and coins >= NAVIGATOR_PRICE:
				choices.buy_navigator = tr("Купить навигатор · %d монет") % NAVIGATOR_PRICE
		"dashboard":
			if notebook_location == "pack": choices.shelve_notebook = tr("Положить блокнот на полку")
			if notebook_location == "shelf":
				choices.open_notebook = tr("Открыть блокнот на полке")
				choices.pack_notebook = tr("Убрать блокнот в рюкзак")
			if navigator_location == "pack": choices.mount_navigator = tr("Закрепить навигатор")
			if navigator_location == "dashboard": choices.open_navigator = tr("Открыть навигатор")
		"navigator":
			if navigator_location == "dashboard":
				return {"nav_course":tr("Курс"), "nav_junctions":tr("Ближайшие перекрёстки"), "nav_marks":tr("Отметки")}
	return choices

func perform_field_action(kind: String, id: String) -> bool:
	item_feedback = ""
	item_animation = ""
	if not field_actions(kind).has(id): return false
	if id.begins_with("kit/"):
		item_feedback = ItemActions.perform(self,kind,id)
		return not item_feedback.is_empty()
	match id:
		"take_paper_map": paper_map = true
		"take_notebook", "pack_notebook": notebook_location = "pack"
		"buy_navigator":
			coins -= NAVIGATOR_PRICE
			navigator_location = "pack"
		"mount_navigator": navigator_location = "dashboard"
		"shelve_notebook": notebook_location = "shelf"
		"nav_course", "nav_junctions", "nav_marks": navigator_mode = id.trim_prefix("nav_")
	return true

func field_pack_slots() -> int:
	return int(paper_map) + int(navigator_location == "pack") + int(notebook_location == "pack")

func field_pack_text() -> String:
	var items := PackedStringArray()
	if paper_map: items.append(tr("Бумажная карта"))
	if navigator_location == "pack": items.append(tr("Навигатор"))
	if notebook_location == "pack": items.append(tr("Дорожный блокнот"))
	if items.is_empty(): return ""
	return tr("Полевые предметы (%d сл.) · %s") % [field_pack_slots(), ", ".join(items)]

func field_snapshot(include_inventory := true) -> Dictionary:
	var state := {"paper_map":paper_map, "notebook_location":notebook_location, "navigator_location":navigator_location,
		"navigator_mode":navigator_mode, "explored_edges":explored_edges.duplicate()}
	if include_inventory:
		state.inventory = inventory.snapshot()
		state.vehicle_id = vehicle_id
		state.appearance = appearance.duplicate()
		state.roadside_state = roadside_state.duplicate(true)
	return state

func _valid_field_snapshot(value: Variant) -> bool:
	if not value is Dictionary or not value.get("paper_map") is bool: return false
	if value.get("notebook_location") not in ["missing","pack","shelf"]: return false
	if value.get("navigator_location") not in ["missing","pack","dashboard"]: return false
	if value.get("navigator_mode") not in ["course","junctions","marks"]: return false
	if not value.get("explored_edges") is Dictionary: return false
	for edge in value.explored_edges:
		if not edge is String or edge.is_empty() or not is_same(value.explored_edges[edge], true): return false
	return true

func apply_field_snapshot(value: Dictionary) -> bool:
	if not _valid_field_snapshot(value): return false
	if value.has("inventory"):
		if not VehicleModel.available().has(value.get("vehicle_id")): return false
		if not RoadLife.valid_state(value.get("roadside_state",{})) or not _valid_appearance(value.get("appearance")): return false
		var candidate := Inventory.new()
		candidate.configure(load("res://scripts/vehicle/%s.tres" % value.vehicle_id))
		if not candidate.restore(value.inventory): return false
		vehicle_id = value.vehicle_id
		inventory = candidate
		appearance = Appearance.normalize(value.appearance)
		roadside_state = value.get("roadside_state",{}).duplicate(true)
	for field in FIELD_FIELDS:
		set(field, value[field])
	explored_edges = explored_edges.duplicate()
	return true

func stop_number() -> int:
	if walking_station >= 0: return walking_station
	return roundi(distance / STOP)

func station_kind() -> String:
	return Road.RouteGraph.station_kind(route_seed,route,stop_number(),legacy_stations)

func record_stop_visit(id: String) -> int:
	if id.is_empty():
		return 0
	if signed_stop_id != id:
		stop_visits[id] = int(stop_visits.get(id, 0)) + 1
		signed_stop_id = id
	return int(stop_visits[id])

func _on_highway() -> bool:
	var edge := str(route_pose.get("edge_id", "main"))
	return route_pose.get("road_distance",0.0) < NEAR and (edge in ["approach", "main"] or edge.begins_with("trunk/")) and route_pose.get("z",0) < NEAR

func at_stop() -> bool:
	if walking_station != -2: return walking_station >= 0
	return _on_highway() and absf(distance - stop_number() * STOP) <= NEAR

func _at_camp() -> bool:
	if walking_station != -2: return walking_station >= 0 and walking_station * STOP == camp_distance and route == camp_route
	return _on_highway() and route == camp_route and absf(distance - camp_distance) <= NEAR

func _stop_key() -> String:
	if current_stop_id.begins_with("event:"): return current_stop_id
	return "%d/%d" % [route, stop_number()]

func game_day() -> int:
	# Recover the original departure hour from both persisted clocks, including legacy slots.
	var departure := fposmod(snappedf(hour - elapsed, 0.000001), 24.0)
	return floori((elapsed + departure + 0.0000001) / 24.0)

var _food_time := -1
var _food_seed := -1
var _food_position := Vector2.INF
var _food_temperature := 20.0

func _food_ambient() -> float:
	var interval := floori(absolute_minutes()/15.0)
	var pos := observer_xz if observer_xz.is_finite() else Vector2(car_x,-distance)
	if _food_seed != route_seed or _food_time != interval or pos.distance_squared_to(_food_position) >= 10000:
		_food_position = pos
		_food_time = interval
		_food_seed = route_seed
		_food_temperature = local_conditions().temperature_c
	return _food_temperature

func _advance_clock(hours: float, sleeping := false) -> void:
	if not is_finite(hours) or hours <= 0: return
	var remaining := hours
	while remaining > 0.0:
		var step := minf(remaining,0.25-fposmod(hour,0.25))
		inventory.advance(step,_food_ambient())
		hour = fposmod(hour+step,24.0)
		elapsed += step
		remaining -= step
	RoadLife.advance(self,hours)
	satiety = maxf(0.0, satiety - hours * (1.2 if sleeping else 2.8))
	hydration = maxf(0.0, hydration - hours * (1.35 if sleeping else 3.2))
	if not sleeping:
		restedness = maxf(0.0, restedness - hours * 3.0)
		energy = minf(energy, 100.0 * stamina_factor())

func _fuel_rate() -> float:
	var rate: float = vehicle_config.fuel_rate(drive_speed,inventory.cargo_mass())
	return rate * (1.18 if oil < 25.0 else 1.0)

func remaining_range() -> float:
	return fuel / _fuel_rate()

func wheel_status(index: int) -> String:
	return tr("%s · %.0f%% · %.2f бар") % [tr(WHEEL_NAMES[index]),wheel_condition[index],wheel_pressure[index]]

func _wear_wheels(length: float, load_factor: float) -> void:
	var wear: float = length * vehicle_config.tire_wear_per_m * load_factor * (1.0 + loose_surface*.55)
	for i in 4:
		var error := maxf(0.0, absf(wheel_pressure[i]-vehicle_config.tire_pressure_bar)-.05)
		var amount: float = wear*wheel_load[i]
		wheel_condition[i] = maxf(0.0,wheel_condition[i]-amount*(1.0+error*.4))
		wheel_pressure[i] = maxf(0.0,wheel_pressure[i]-amount*.005)

func travel(meters: float, path_length: float = -1.0, advance_time := true) -> float:
	last_path_length = 0.0
	var requested := absf(meters) if path_length < 0 else path_length
	if not is_finite(meters) or not is_finite(requested) or requested <= 0.0:
		return 0.0
	var rate := _fuel_rate()
	var length := minf(requested, fuel / rate)
	if path_length < 0 and meters < 0:
		length = minf(length,distance)
	last_path_length = length
	odometer += length
	var moved := maxf(-distance, meters * length / requested)
	distance += moved
	if not fishing_spot.is_empty() and (not at_stop() or fishing_spot != _stop_key()):
		fishing_spot = ""
	fuel = maxf(0.0, fuel - length * rate)
	oil = maxf(0.0, oil - length * OIL_RATE)
	var load_factor: float = 1.0 + inventory.cargo_mass()/vehicle_config.mass_kg
	_wear_wheels(length,load_factor)
	var deposit := length * lerpf(.001,.0035,loose_surface)
	var muddy_share := surface_wetness * lerpf(.25,1.0,loose_surface)
	var buildup := minf(100.0-dirt,deposit)
	dirt += buildup
	mud = minf(dirt,mud+buildup*muddy_share)
	if deposit>buildup:
		mud = lerpf(mud,100.0*muddy_share,1.0-exp(-(deposit-buildup)/100.0))
	restedness = maxf(0.0, restedness - length * 0.00035)
	hydration = maxf(0.0, hydration - length * 0.0009)
	energy = clampf(energy - length * 0.00055, 0, 100.0 * stamina_factor())
	pet_energy = maxf(0.0, pet_energy - length * 0.0007)
	if advance_time: _advance_clock(length / 5600.0)
	return moved

func speed_factor() -> float:
	var cautious := 0.6 if event_kind() in ["crossing", "weather"] else 1.0
	return cautious * (0.66 if tires < 25.0 else 1.0) * (1.0 - 0.15 * _need_deficit())

func event_kind() -> String:
	if current_stop_id.begins_with("event:"):
		return "" if events_done.has(current_stop_id) else current_stop_id.get_slice(":",1)
	var stop := stop_number()
	if not at_stop() or stop == 0 or events_done.has(_stop_key()):
		return ""
	var state := local_conditions()
	if (state.precipitation > 0.1 or state.weather in ["Туман","Суховей","Пыльная буря"]) and (stop + route) % 2 == 0:
		return "weather"
	match station_kind():
		"Гараж", "Заправка": return "breakdown"
		"Лагерь", "Рыбацкий домик": return "barter"
	if state.id in [0, 1, 2, 4, 5]:
		return "crossing"
	return ""

func event_hint() -> String:
	var detail := RoadLife.event_hint(self)
	if not detail.is_empty(): return detail
	match event_kind():
		"weather": return tr("%s. На площадке можно переждать непогоду.") % tr(local_conditions().weather)
		"crossing": return tr("Животные переходят дорогу. Пропусти их у обочины.")
		"barter": return tr("Путники предлагают канистру бензина в обмен на горячий ужин.")
		"breakdown": return tr("У водителя сломалась машина. Нужна запчасть или помощь по рации.")
	return ""

func _fish_bites_deep() -> bool:
	return (stop_number() + route * 2) % 2 == 0

func _add_event_actions(result: Dictionary) -> void:
	match event_kind():
		"breakdown":
			if RoadLife.abandoned_van(self): return
			if parts > 0:
				result.help_driver = tr("Починить машину попутчика · 1 деталь")
			result.call_driver = tr("Вызвать механику подмогу по рации")
		"barter":
			if meals > 0 and fuel < 100.0:
				result.barter = tr("Обменять похлёбку на бензин")
		"crossing": result.yield_herd = tr("Заглушить двигатель и пропустить животных")
		"weather": result.shelter = tr("Укрыться на стоянке на полчаса")

func _add_stop_activities(result: Dictionary, kind: String) -> void:
	if gathered.has(_stop_key()):
		return
	if kind == "Рыбацкий домик":
		if fishing_spot == _stop_key():
			result.reel_deep = tr("Провести блесну у дна")
			result.reel_surface = tr("Провести блесну у поверхности")
		else:
			result.cast_fishing = tr("Забросить удочку с мостков")
	elif Road.RouteGraph.station_biome(route_seed,stop_number()) in [1, 2, 4]:
		result.forage = tr("Собрать съедобные растения")

func actions() -> Dictionary:
	var result := {}
	_add_event_actions(result)
	RoadLife.add_actions(self,result)
	if at_stop():
		var kind := station_kind()
		_add_stop_activities(result,kind)
		if not discoveries.has(_stop_key()):
			result.explore = tr("Осмотреть стоянку")
		if not endless and not arrived and chapter < PEOPLE.size() and (north.is_empty() or north.phase=="waybill") and (prival_act.is_empty() or prival_act.cargo):
			if destination < 0:
				result.talk = tr("Поговорить · %s") % tr(PEOPLE[chapter])
			elif PrivalAct.waybill_pending(self):
				if stop_number() == 1: result.deliver = tr("Показать сопроводительный лист")
			elif stop_number() >= destination:
				result.deliver = tr("Завершить поручение")
		if not photos.has(_stop_key()):
			result.photo = tr("Снять для альбома")
		if fuel < 96.0 and coins >= 3 and kind in ["Заправка","Гараж"]:
			result.refuel = tr("Заправить бак · 3 монеты")
		if not route_choices.has(str(stop_number())):
			result.branch = tr("Свернуть на соседнюю дорогу")
		if coins >= 3 and kind in ["Заправка","Лагерь","Рыбацкий домик","Кафе","Ферма"]:
			result.shop = tr("Купить продукты и воду · 3 монеты")
		if coins >= 5 and kind in ["Заправка","Гараж"]:
			result.buy_part = tr("Купить запчасть · 5 монет")
		if tokens > 0 and badges.size() < BADGES.size():
			result.badge = tr("Обменять жетон на значок")
		if endless:
			if parcel_destination < 0 and stop_number() != parcel_origin:
				result.take_parcel = tr("Взять почту для путников")
			elif parcel_destination >= 0 and stop_number() >= parcel_destination:
				result.drop_parcel = tr("Доставить почту")
		if scrap >= 2:
			result.sell = tr("Продать лом · 2 ед.")
		if pet.is_empty() and stop_number() > 0 and food > 0:
			result.adopt = tr("Угостить спутника и взять с собой")
		if coins >= 2:
			result.paint = tr("Перекрасить кузов · 2 монеты")
	if _at_camp():
		if interior_level >= 2 and water > 0 and energy < 100.0:
			result.tea = tr("Заварить мятный чай · 1 вода")
		if interior_level < 3 and scrap >= 2 and coins >= 4:
			result.interior = tr("Обустроить салон · %s (2 лома, 4 монеты)") % tr(INTERIOR[interior_level + 1])
		if not workshop and scrap >= 3:
			result.workshop = tr("Построить верстак · 3 лома")
		if not garden and water >= 1 and food >= 1:
			result.garden = tr("Посадить картофель")
		if garden and elapsed >= harvest_at:
			result.harvest = tr("Собрать картофель")
	elif at_stop():
		result.camp = tr("Перенести постоянный лагерь")
	if not inventory.carrying_fuel(): result.rest = tr("Отдохнуть у костра")
	if water > 0 and hydration < 95.0:
		result.drink = tr("Напиться из фляги · 1 вода")
	if food > 0 and water > 0 and not inventory.carrying_fuel() and inventory.cooking.is_empty():
		result.cook = tr("Сварить похлёбку")
	if meals > 0 and (satiety < 100.0 or energy < 100.0 * stamina_factor()):
		result.eat = tr("Съесть похлёбку")
	if scrap >= 2 or (scrap >= 1 and workshop and _at_camp()):
		result.craft = tr("Собрать запчасть")
	if parts > 0 and (oil < 95.0 or tires < 95.0 or tire_pressure < vehicle_config.tire_pressure_bar-.05 or wheel_pressure.max() > vehicle_config.tire_pressure_bar+.05):
		result.service = tr("Обслужить масло и шины · 1 деталь")
	if parts > 0:
		for kind: String in TIRE_NAMES:
			if kind != tire_type and kind in vehicle_config.tire_types:
				result["tires_" + kind] = tr("Установить %s шины · 1 деталь") % tr(TIRE_NAMES[kind])
	if not pet.is_empty() and food > 0 and pet_energy < 90.0:
		result.feed = tr("Покормить спутника")
	if not records.is_empty():
		result.music = tr("Переключить CD")
	if vehicle_stranded or fuel < 15.0 or energy < 10.0:
		result.rescue = tr("Вызвать помощь до лагеря")
	return result

func act(action: String) -> String:
	if not actions().has(action):
		return tr("Сейчас это действие недоступно.")
	if action.begins_with("life_"): return RoadLife.perform(self,action)
	if current_stop_id.begins_with("event:") and action in RoadLife.ALTERNATIVES:
		RoadLife.record_alternative(self,action)
	match action:
		"help_driver", "call_driver":
			events_done[_stop_key()] = "breakdown"
			reputation += 1
			if action == "call_driver":
				_advance_clock(0.5)
				return tr("Механик отозвался по рации. Пока ждали, водитель рассказал о дороге. Доверие +1.")
			parts -= 1
			coins += 6
			return tr("Мотор ожил. Водитель оставил шесть монет и записал твой позывной.")
		"barter":
			events_done[_stop_key()] = "barter"
			meals -= 1
			var top_up := minf(100.0 - fuel, 25.0)
			fuel += top_up
			return tr("Ужин согрел путников. В бак добавлено %.0f%% топлива.") % top_up
		"yield_herd":
			events_done[_stop_key()] = "crossing"
			_advance_clock(0.15)
			energy = minf(100.0 * stamina_factor(), energy + 8.0)
			return tr("Последний хвост скрылся в траве. Ты отдохнул в тишине, дорога свободна.")
		"shelter":
			var collecting_rain: bool = local_conditions().precipitation > 0.1 and local_conditions().temperature_c > 0
			events_done[_stop_key()] = "weather"
			_advance_clock(0.5)
			energy = minf(100.0 * stamina_factor(), energy + 12.0)
			if collecting_rain:
				water += 1
				dirt = maxf(0.0, dirt - 15.0)
				return tr("Переждал под навесом, набрал дождевой воды. С кузова смыло пыль.")
			return tr("Ты отдохнул под навесом. Водитель впереди показывает безопасный выезд.")
		"cast_fishing":
			fishing_spot = _stop_key()
			_advance_clock(0.1)
			return _fishing_clue()
		"reel_deep", "reel_surface":
			fishing_spot = ""
			_advance_clock(0.1)
			if (action == "reel_deep") != _fish_bites_deep():
				return tr("Блесна прошла мимо. Можно забросить ещё раз.")
			gathered[_stop_key()] = true
			food += 2
			return tr("Две рыбы в садке. Их хватит на две порции похлёбки.")
		"forage":
			gathered[_stop_key()] = true
			food += 1
			_advance_clock(0.2)
			return tr("В корзине порция съедобных растений для походной кухни.")
		"drink":
			water -= 1
			hydration = minf(100.0, hydration + 50.0)
			return tr("Прохладная вода освежила в дороге.")
		"explore":
			discoveries[_stop_key()] = true
			scrap += 2
			food += 1
			water += 1
			if pet_energy > 35.0:
				scrap += 1
			var disc: String = RECORDS[posmod(stop_number() + route * 3, RECORDS.size())]
			if disc not in records:
				records.append(disc)
				return tr("В ящике нашлись лом, продукты, вода и диск «%s».") % tr(disc)
			return tr("Из старого ящика удалось достать лом, продукты и воду.")
		"talk":
			destination = stop_number() + 1
			return "%s: «%s»" % [tr(PEOPLE[chapter]), tr(REQUESTS[chapter])]
		"deliver":
			var waybill := PrivalAct.waybill_pending(self)
			match chapter:
				1:
					if parts == 0:
						return tr("Механик ждёт одну запчасть. Её можно сделать из лома.")
					parts -= 1
				2:
					if not photos.has(_stop_key()):
						return tr("Сначала сделай здесь снимок для Аси.")
				3:
					if meals == 0:
						return tr("Сначала приготовь похлёбку у костра.")
					meals -= 1
			coins += 6
			tokens += 1
			reputation += 1
			chapter += 1
			destination = -1
			if waybill or prival_act.get("cargo",false):
				North.begin(self,"prival" if prival_act.get("cargo",false) else "convoy")
				return tr("Дежурный поставил штамп на сопроводительном листе Веры. Ящик остаётся у тебя. В путевой кассе выдали 6 монет и жетон. На стоянке №2 у фонаря ждёт Зоя.")
			if chapter==PEOPLE.size():
				North.begin(self,"letters")
				return tr("Пять писем вложены в последний ящик дяди. Нина запечатала его и нарисовала на карте первый фонарь. На стоянке №2 тебя ждёт Зоя.")
			return tr("В дневнике — %s. За помощь тебе дали 6 монет и жетон.") % tr(MEMORIES[chapter - 1])
		"photo":
			photos[_stop_key()] = true
			return tr("В альбом добавлена отметка стоянки №%d.") % stop_number()
		"branch":
			fishing_spot = ""
			route = 1 - route
			route_choices[str(stop_number())] = route
			return tr("На карте отмечен поворот. Следующий участок — по другой дороге.")
		"refuel":
			coins -= 3
			fuel = minf(100.0, fuel + 50.0)
			return tr("Бак пополнен.")
		"shop":
			coins -= 3
			food += 2
			water += 2
			return tr("В рюкзак добавлены две порции продуктов и две бутылки воды.")
		"buy_part":
			coins -= 5
			parts += 1
			return tr("Механик передал запасную деталь.")
		"badge":
			tokens -= 1
			var badge: String = BADGES[BADGES.find_custom(func(pin): return pin not in badges)]
			badges.append(badge)
			return tr("На странице коллекций новый значок «%s».") % tr(badge)
		"take_parcel":
			parcel_origin = stop_number()
			parcel_destination = parcel_origin + 2
			return tr("Посылка в рюкзаке. Получатель ждёт со стоянки №%d.") % parcel_destination
		"drop_parcel":
			parcel_origin = stop_number()
			parcel_destination = -1
			coins += 5
			tokens += 1
			reputation += 1
			return tr("Почта доставлена. Получено 5 монет и памятный жетон.")
		"sell":
			scrap -= 2
			coins += 4
			return tr("Торговец оставил четыре монеты.")
		"adopt":
			food -= 1
			pet = "Белая лайка" if stop_number() % 2 else "Чёрный кот"
			pet_energy = 100.0
			return tr("%s устраивается рядом. Сытый спутник помогает искать вещи.") % tr(pet)
		"feed":
			food -= 1
			pet_energy = 100.0
			return tr("Миска пуста. Спутник довольно жмурится.")
		"paint":
			coins -= 2
			paint_index = (paint_index + 1) % PAINT.size()
			return tr("Цвет машины — %s.") % tr(PAINT[paint_index])
		"camp":
			camp_distance = stop_number() * STOP
			camp_route = route
			return tr("Лагерь перенесён. Сюда приедет помощь по рации.")
		"rest":
			# Direct simulation callers use the same physical profile as the E confirmation.
			var offer := sleep_preview("ground")
			sleep_commit(offer.id)
			return offer.summary
		"cook":
			food -= 1
			water -= 1
			meals += 1
			_advance_clock(0.3)
			return tr("Картофельная похлёбка готова и убрана в термос.")
		"eat":
			ItemActions.eat(self,inventory.first("meals"))
			return tr("Горячая еда вернула силы.")
		"craft":
			scrap -= 1 if workshop and _at_camp() else 2
			parts += 1
			return tr("Запасная деталь готова.")
		"service":
			parts -= 1
			oil = 100.0
			tires = 100.0
			tire_pressure = vehicle_config.tire_pressure_bar
			return tr("Масло заменено, шины подкачаны.")
		"tires_summer", "tires_winter", "tires_offroad", "tires_studded", "tires_allseason":
			tire_type = action.trim_prefix("tires_")
			parts -= 1
			tires = 100.0
			tire_pressure = vehicle_config.tire_pressure_bar
			return tr("Установлены %s шины.") % tr(TIRE_NAMES[tire_type])
		"workshop":
			scrap -= 3
			workshop = true
			return tr("Верстак готов. В лагере на деталь уходит вдвое меньше лома.")
		"interior":
			scrap -= 2
			coins -= 4
			interior_level += 1
			return [tr("Похлёбка из термоса теперь восстанавливает больше сил."), tr("Мята на приборной панели. В лагере теперь можно заварить чай."), tr("Под гирляндой спутник отдыхает вместе с тобой.")][interior_level - 1]
		"tea":
			water -= 1
			_advance_clock(0.1)
			hydration = minf(100.0, hydration + 20.0)
			energy = minf(100.0 * stamina_factor(), energy + 25.0)
			return tr("Свежая мята согрела чай. Восстановлено до 25 сил.")
		"garden":
			water -= 1
			food -= 1
			garden = true
			harvest_at = elapsed + 8.0
			return tr("Через восемь игровых часов можно будет собрать картофель.")
		"harvest":
			food += 3
			harvest_at = elapsed + 8.0
			return tr("Три порции картофеля убраны в запас.")
		"music":
			var next := records.find(music) + 1
			music = str(records[next]) if next < records.size() else ""
			return tr("Плеер выключен.") if music.is_empty() else tr("В плеере — «%s».") % tr(music)
		"rescue":
			fishing_spot = ""
			distance = camp_distance
			route = camp_route
			coins = maxi(0, coins - 3)
			scrap = maxi(0, scrap - 1)
			fuel = maxf(50.0, fuel)
			energy = 75.0
			hydration = maxf(hydration, 60.0)
			_advance_clock(2.0)
			return tr("Попутчик довёз машину до лагеря и оставил полбака. Часть груза ушла на дорогу.")
	return ""

func status_text() -> String:
	return tr("Бак %d%%   Масло %d%%   Шины %d%%   Силы %d%%") % [roundi(fuel), roundi(oil), roundi(tires), roundi(energy)]

func _fishing_clue() -> String:
	return tr("Леска дрожит у самого дна.") if _fish_bites_deep() else tr("На поверхности идут круги.")

func journal_text() -> String:
	var objective := tr("Свободная дорога") if endless else tr("Доставить письмо в Северный Фонарь")
	if destination >= 0:
		objective = tr("%s · стоянка №%d и дальше\n%s") % [tr(PEOPLE[chapter]), destination, tr(REQUESTS[chapter])]
	elif not endless and chapter < PEOPLE.size():
		objective += tr("\nНайти собеседника на стоянке: %s.") % tr(PEOPLE[chapter])
	if not north.is_empty():
		objective = North.journal(self)
	elif not prival_act.is_empty():
		var entry := PrivalAct.journal(self)
		objective = entry + "\n\n" + objective if prival_act.cargo and not PrivalAct.waybill_pending(self) else entry
	if parcel_destination >= 0:
		objective += tr("\nПосылка: передать на стоянке №%d или дальше.") % parcel_destination
	var assignment := Road.RoadTasks.journal(self)
	if not assignment.is_empty(): objective += "\n\n" + assignment
	var roadside := event_hint()
	if camp_stories.has(active_camp_id):
		objective += tr("\nНина, лагерь у развилки · ") + camp_dialogue()
	if not roadside.is_empty():
		objective += "\n" + roadside
	if fishing_spot == _stop_key():
		objective += "\n" + _fishing_clue()
	if hydration < 35.0:
		objective += tr("\nПора попить из фляги.")
	var notes := PackedStringArray()
	for i in chapter:
		notes.append("%s — %s" % [tr(PEOPLE[i]), tr(MEMORIES[i])])
	for id: String in stop_visits:
		var title: String = {"lodge":"Дом дорожника", "lookout":"Метеопост", "camp":"Лагерь радистки"}.get(id.get_slice(":",0), "")
		if id.begins_with("lodge:"): title = PlaceNames.local_kind(id)
		if id.begins_with("event:"): title = Road.RouteGraph.ENCOUNTERS.get(id.get_slice(":",1), "")
		if not title.is_empty(): notes.append(tr("%s · визитов: %d") % [tr(title), int(stop_visits[id])])
	if not notes.is_empty():
		objective += tr("\n\nДорожные записи\n") + "\n".join(notes)
	return tr("%s\n\nМонеты %d · Жетоны %d · Доверие %d\nЛом %d · Детали %d · Еда %d · Вода %d · Похлёбка %d\nЛагерь %.2f км · Снимки %d · Диски %d\nСалон: %s · Спутник: %s") % [objective, coins, tokens, reputation, scrap, parts, food, water, meals, camp_distance / 1000.0, photos.size(), records.size(), tr(INTERIOR[interior_level]), tr("пока один") if pet.is_empty() else tr(pet)] + RoadLife.notes(self)

func _collection_size(category: String) -> int:
	match category:
		"records": return records.size()
		"badges": return badges.size()
		"memories": return chapter + north.get("pages",[]).size()
		"photos": return photos.size()
	return 0

func collection_pages(category: String) -> int:
	return maxi(1, ceili(float(_collection_size(category)) / PAGE_SIZE))

func collection_text(category: String, page: int = 0) -> String:
	var total := _collection_size(category)
	if total == 0:
		return tr("Пока нет записей.")
	var start := clampi(page, 0, collection_pages(category) - 1) * PAGE_SIZE
	var lines := PackedStringArray()
	var locations: Array = photos.keys() if category == "photos" else []
	for i in range(start, mini(start + PAGE_SIZE, total)):
		match category:
			"records": lines.append("♫  %s" % tr(records[i]))
			"badges": lines.append("◇  %s" % tr(badges[i]))
			"memories":
				if i<chapter: lines.append("%s — %s" % [tr(PEOPLE[i]), tr(MEMORIES[i])])
				else: lines.append(North.memory(north,i-chapter))
			"photos":
				if ":" in str(locations[i]):
					lines.append(Road.RoadTasks.photo_name(str(locations[i])))
					continue
				var place := str(locations[i]).split("/")
				if place.size() == 2:
					lines.append(tr("Стоянка №%s · %.2f км · дорога %d") % [place[1], place[1].to_int() * STOP / 1000.0, place[0].to_int() + 1])
	return "\n".join(lines)

func finish_save(wait := true) -> bool:
	if not _pending_save: return true
	if not wait and not WorkerThreadPool.is_task_completed(_pending_save.task): return true
	WorkerThreadPool.wait_for_task_completion(_pending_save.task)
	var job := _pending_save
	_pending_save = null
	if job.succeeded and job.preserve_backup: _recovered_path = ""
	return job.succeeded

func save_game(path: String = PERSIST_PATH, background := false) -> bool:
	finish_save()
	var state := {"field_kit":field_snapshot(false),"needs":needs_snapshot(),"prival_act":prival_act,"north":north,
		"vehicle_state":vehicle_state,"route_task":route_task,"playback_seconds":playback_seconds,
		"vehicle_id":vehicle_id,"appearance":appearance,"tire_pressure":tire_pressure,
		"wheel_condition":wheel_condition,"wheel_pressure":wheel_pressure,"mud":mud,
		"roadside_state":roadside_state,"inventory":inventory.snapshot(true),"legacy_stations":legacy_stations,
		"compact_posts":compact_posts}
	for field in SAVE_FIELDS + NEW_FIELDS + ACTIVITY_FIELDS + ROUTE_FIELDS:
		if field not in Inventory.STOCK and field != "found_items": state[field] = get(field)
	var job := SaveJob.new(path,_recovered_path == path)
	if background:
		job.submit(state)
		_pending_save = job
		return true
	job.write(state)
	if job.succeeded and job.preserve_backup: _recovered_path = ""
	return job.succeeded

func load_game(path: String = PERSIST_PATH) -> bool:
	finish_save()
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(candidate))
		if data is Dictionary and not StopMemory.expand(data): continue
		var loaded := Inventory.new()
		if _valid_save(data,loaded):
			_recovered_path = path if candidate != path else ""
			inventory = loaded
			vehicle_id = data.get("vehicle_id","wagon")
			appearance = Appearance.normalize(data.get("appearance"))
			tire_pressure = data.get("tire_pressure",vehicle_config.tire_pressure_bar)
			wheel_load.fill(1.0)
			loose_surface = 0.0
			surface_wetness = 0.0
			roadside_state = data.get("roadside_state",{})
			item_feedback = ""
			item_animation = ""
			drive_speed = 0.0
			if data.save_version < 3:
				for id in Inventory.KITCHEN: inventory.add(id,1,"kit")
				for id in Inventory.STOCK: inventory.set_count(id,int(data[id]))
				found_items = data.get("found_items",{})
				inventory.set_fuel_percent("hand",float(data.get("held_fuel",0)))
				inventory.set_fuel_percent("trunk",float(data.get("trunk_fuel",0)))
			for field in SAVE_FIELDS:
				if field not in Inventory.STOCK: set(field,data[field])
			mud = data.get("mud",0.0)
			if data.has("wheel_condition"):
				wheel_condition = data.wheel_condition
				wheel_pressure = data.wheel_pressure
			# Early prototype saves predate camp furnishings and postal contracts.
			interior_level = int(data.get("interior_level", 0))
			parcel_origin = int(data.get("parcel_origin", -1))
			parcel_destination = int(data.get("parcel_destination", -1))
			events_done = data.get("events_done", {})
			gathered = data.get("gathered", {})
			stop_changes = data.get("stop_changes", {})
			fishing_spot = data.get("fishing_spot", "")
			route_seed = int(data.get("route_seed", 107))
			tire_type = data.get("tire_type", "summer")
			observer_xz = Vector2.INF
			segment_id = data.get("segment_id", "main")
			car_x = float(data.get("car_x", 0.0))
			car_heading = float(data.get("car_heading", 0.0))
			camp_stories = data.get("camp_stories", {})
			route_pose = data.get("route_pose", {})
			vehicle_state = data.get("vehicle_state",{})
			route_task = data.get("route_task",{})
			playback_seconds = data.get("playback_seconds",0.0)
			stop_visits = data.get("stop_visits", {})
			signed_stop_id = data.get("signed_stop_id", "")
			odometer = data.get("odometer", data.distance)
			if save_version == 1:
				distance *= Road.RouteGraph.LAYOUT_SCALE
				camp_distance *= Road.RouteGraph.LAYOUT_SCALE
				car_x *= Road.RouteGraph.LAYOUT_SCALE
				if not route_pose.is_empty():
					route_pose.arc_m *= Road.RouteGraph.LAYOUT_SCALE

			compact_posts = data.get("compact_posts",false)
			legacy_stations = data.legacy_stations if data.has("legacy_stations") else StopMemory.legacy_stations(self)
			save_version = 4
			current_stop_id = ""
			hydration = data.get("hydration", 100.0)
			var saved_needs: Dictionary = data.get("needs", {})
			satiety = saved_needs.get("satiety", 80.0)
			hydration = saved_needs.get("hydration", hydration)
			restedness = saved_needs.get("restedness", energy)
			good_sleep_until = saved_needs.get("good_sleep_until", 0.0)
			prival_act = data.get("prival_act", {})
			north = North.restore(data.north) if data.save_version>=4 else {}
			sleep_cancel()
			if data.has("field_kit"):
				apply_field_snapshot(data.field_kit)
			else:
				# Before physical items every saved trip could consult both pages.
				paper_map = true
				notebook_location = "pack"
				navigator_location = "missing"
				navigator_mode = "course"
				explored_edges = {"approach":true}
				record_explored_edge(segment_id)
				if not camp_stories.is_empty(): record_explored_edge("camp")
				for id: String in stop_visits:
					match id.get_slice(":",0):
						"lodge": record_explored_edge("road/" + id.get_slice(":",2))
						"lookout": record_explored_edge("shelter/" + id.get_slice(":",2))
						"event": record_explored_edge(id.get_slice(":",3))
						"camp": record_explored_edge("camp")
			if data.save_version<4: North.migrate(self)
			return true
	return false

func _valid_appearance(value: Variant) -> bool:
	return Appearance.valid(value)

func _valid_save(data: Variant, candidate: Inventory = Inventory.new()) -> bool:
	if not data is Dictionary or not Inventory.Stack.number(data.get("save_version"),1,4,true): return false
	if not VehicleModel.available().has(data.get("vehicle_id","wagon")): return false
	if not Inventory.Stack.number(data.get("tire_pressure",2.2),0,5): return false
	if data.has("wheel_condition") or data.has("wheel_pressure"):
		for key in ["wheel_condition","wheel_pressure"]:
			if not data.get(key) is Array or data[key].size()!=4: return false
			for value in data[key]:
				if not Inventory.Stack.number(value,0,100 if key=="wheel_condition" else 5): return false
	if not RoadLife.valid_state(data.get("roadside_state",{})): return false
	if not Road.RoadTasks.valid(data.get("route_task",{})): return false
	if not Inventory.Stack.number(data.get("playback_seconds",0),0,86400): return false
	var vehicle = data.get("vehicle_state",{})
	if not vehicle is Dictionary: return false
	if not vehicle.is_empty():
		if not preload("res://scripts/vehicle/vehicle_state.gd").new().apply(vehicle): return false
		var song: Dictionary = vehicle.music
		if not song.media_id.is_empty() and not song.media_id in RECORDS: return false
		if not Inventory.Stack.number(song.track,0,4,true): return false
	if not data.get("compact_posts",false) is bool: return false
	if not StopMemory.valid_legacy_stations(data.get("legacy_stations",{})): return false
	if data.has("appearance") and not _valid_appearance(data.appearance): return false
	if data.save_version >= 3:
		var config := load("res://scripts/vehicle/%s.tres" % data.get("vehicle_id","wagon"))
		candidate.configure(config)
		if not data.get("badges") is Array: return false
		var unlocked: Array = data.badges.map(func(pin): return BADGES.find(pin))
		if not candidate.restore(data.get("inventory"),true,unlocked): return false
		if candidate.cooking.get("station") == "stove" and not config.has_stove: return false
		if not candidate.cooking.is_empty() and (not Inventory.Stack.number(data.get("elapsed"),0,1e9) or candidate.cooking.started > data.elapsed): return false
		for id in Inventory.STOCK:
			if data.has(id) and candidate.amount(id) != data[id]: return false
	else:
		for id in Inventory.STOCK:
			if not Inventory.Stack.number(data.get(id),0,4096,true): return false
	if not TIRE_NAMES.has(data.get("tire_type","summer")): return false
	if data.has("needs") and not _valid_needs(data.needs): return false
	if not PrivalAct.valid_state(data.get("prival_act", {})): return false
	if not StopMemory.valid_changes(data.get("stop_changes", {})) or not StopMemory.valid_inventory(data.get("found_items", {})): return false
	if not Inventory.Stack.number(data.get("elapsed"),0,1e9): return false
	for entry in data.get("stop_changes",{}).values():
		if entry.get("left",0) > data.elapsed: return false
	if data.has("field_kit") and (not _valid_field_snapshot(data.field_kit) or data.field_kit.has("inventory")): return false
	for field in SAVE_FIELDS:
		if field in Inventory.STOCK: continue
		if not data.has(field):
			return false
		var value = data[field]
		var expected := typeof(get(field))
		if expected in [TYPE_INT, TYPE_FLOAT]:
			if typeof(value) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(value)):
				return false
			if expected == TYPE_INT and value != floor(value):
				return false
		elif typeof(value) != expected:
			return false
	for field in ["fuel", "oil", "tires", "energy", "dirt", "pet_energy"]:
		if data[field] < 0 or data[field] > 100:
			return false
	if not Inventory.Stack.number(data.get("mud",0.0),0,data.dirt): return false
	for field in ["distance", "camp_distance", "elapsed", "harvest_at", "coins", "tokens", "reputation"]:
		if data[field] < 0:
			return false
	if data.hour < 0 or data.hour >= 24 or data.route < 0 or data.route > 1 or data.camp_route < 0 or data.camp_route > 1:
		return false
	if data.chapter < 0 or data.chapter > PEOPLE.size() or data.paint_index < 0 or data.paint_index >= PAINT.size():
		return false
	if data.destination < -1 or (data.destination >= 0 and data.chapter == PEOPLE.size()):
		return false
	if data.save_version>=4 and not North.valid(data.get("north"),data,PEOPLE.size()): return false
	if data.records.size() > RECORDS.size() or data.badges.size() > BADGES.size(): return false
	for disc in data.records:
		if disc not in RECORDS or data.records.count(disc) > 1: return false
	for badge in data.badges:
		if badge not in BADGES or data.badges.count(badge) > 1: return false
	for key in NEW_FIELDS:
		if data.has(key) and (typeof(data[key]) not in [TYPE_FLOAT, TYPE_INT] or data[key] != floor(data[key])):
			return false
	if data.get("interior_level", 0) < 0 or data.get("interior_level", 0) > 3 or data.get("parcel_origin", -1) < -1 or data.get("parcel_destination", -1) < -1:
		return false
	if not data.get("events_done", {}) is Dictionary or not data.get("gathered", {}) is Dictionary or not data.get("fishing_spot", "") is String:
		return false
	for field in CARGO_FIELDS:
		var amount = data.get(field, 0)
		if typeof(amount) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(amount) or amount < 0 or amount > CAN_CAPACITY:
			return false
	if not data.get("segment_id", "main") is String or not data.get("camp_stories", {}) is Dictionary:
		return false
	var pose = data.get("route_pose", {})
	if not pose is Dictionary or not data.get("signed_stop_id", "") is String or not data.get("stop_visits", {}) is Dictionary:
		return false
	if not pose.is_empty():
		if not pose.get("edge_id") is String or pose.edge_id.is_empty():
			return false
		if typeof(pose.get("direction")) not in [TYPE_INT, TYPE_FLOAT] or absf(pose.direction) != 1.0:
			return false
		for key in ["arc_m", "lateral_m", "heading"]:
			if typeof(pose.get(key)) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(pose[key]):
				return false
		if pose.has("x") != pose.has("z"):
			return false
		for coord in ["x","z","road_distance","chassis_y","pitch","roll","steer_angle","wheel_spin"]:
			if pose.has(coord) and (typeof(pose[coord]) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(pose[coord])):
				return false
		if pose.has("foot_x"):
			for coord in ["foot_x","foot_y","foot_z","look_yaw","look_pitch"]:
				if typeof(pose.get(coord)) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(pose[coord]):
					return false
			if typeof(pose.get("crouched",false)) != TYPE_BOOL: return false
		if pose.arc_m < 0:
			return false
	for visits in data.get("stop_visits", {}).values():
		if typeof(visits) not in [TYPE_INT, TYPE_FLOAT] or visits != floor(visits) or visits < 1:
			return false
	var saved_odometer = data.get("odometer", 0.0)
	if typeof(saved_odometer) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(saved_odometer) or saved_odometer < 0:
		return false
	for saved_stage in data.get("camp_stories", {}).values():
		if typeof(saved_stage) not in [TYPE_FLOAT, TYPE_INT] or saved_stage != floor(saved_stage) or saved_stage < RadioStory.INTRO or saved_stage > RadioStory.COMPLETE:
			return false
	for field in ["route_seed", "car_x", "car_heading"]:
		var number = data.get(field, 0)
		if field == "route_seed" and not Inventory.Stack.number(number,-2147483648,2147483647,true): return false
		if typeof(number) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(number):
			return false
	var hydration_value = data.get("hydration", 100.0)
	if typeof(hydration_value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(hydration_value) or hydration_value < 0 or hydration_value > 100:
		return false
	return true
