extends RefCounted

const Road := preload("res://scripts/world/world.gd")
const Climate := preload("res://scripts/world/environment_state.gd")
const SleepProfiles := preload("res://scripts/journey/sleep_profiles.gd")
const PrivalAct := preload("res://scripts/prival/prival_act.gd")
const STOP := 2500.0
const NEAR := 26.0
# Percentage points per metre. A full tank covers 125 km on a serviced engine.
const FUEL_RATE := 0.0008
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
const TIRE_NAMES := {"summer":"летние", "winter":"зимние", "offroad":"внедорожные"}
var tire_type := "summer"
var route_pose: Dictionary = {}
var observer_xz := Vector2.INF

func absolute_minutes() -> float:
	return game_day() * 1440.0 + hour * 60.0

func local_conditions() -> Dictionary:
	var xz := observer_xz if observer_xz.is_finite() else Vector2(route_pose.get("x", car_x), route_pose.get("z", -distance))
	return Climate.sample(xz, route_seed, absolute_minutes(), Vector2.ZERO)
var stop_visits: Dictionary = {}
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
var held_fuel := 0.0
var trunk_fuel := 0.0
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
var tires := 90.0
var dirt := 4.0
var energy := 85.0
var food := 3
var water := 3
var scrap := 2
var parts := 1
var meals := 0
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
var records: Array = []
var badges: Array = []
# Each explored stop occupies a single entry; scenery never enters a save.
var discoveries: Dictionary = {}
var photos: Dictionary = {}
var chapter := 0
var destination := -1
var arrived := false
var route_choices: Dictionary = {}
var save_version := 2
var interior_level := 0
var parcel_destination := -1
var parcel_origin := -1
var events_done: Dictionary = {}
var stop_changes := {}
var found_items := {}
var gathered: Dictionary = {}
var fishing_spot := ""
var hydration := 100.0
var satiety := 80.0
var restedness := 85.0
var good_sleep_until := 0.0
var prival_act: Dictionary = {}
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

func sleep_preview(place: String) -> Dictionary:
	# The companion follows the walker and rides in the cabin (vehicle.gd).
	_sleep_offer = SleepProfiles.estimate(place, local_conditions(), hour, satiety,
		restedness, not pet.is_empty(), not music.is_empty())
	if _sleep_offer.is_empty(): return {}
	_sleep_serial += 1
	_sleep_offer.id = _sleep_serial
	_sleep_offer.elapsed = elapsed
	_sleep_offer.satiety = satiety
	_sleep_offer.restedness = restedness
	_sleep_offer.pet = pet
	_sleep_offer.music = music
	return _sleep_offer.duplicate()

func sleep_cancel() -> void:
	_sleep_offer.clear()

func sleep_commit(id: int) -> bool:
	if _sleep_offer.is_empty() or _sleep_offer.id != id or _sleep_offer.elapsed != elapsed:
		return false
	# Another passenger can use shared supplies while the driver's preview is open.
	if _sleep_offer.satiety != satiety or _sleep_offer.restedness != restedness or _sleep_offer.pet != pet or _sleep_offer.music != music:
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
	return 1.0 - 0.25 * _need_deficit()

func accuracy_factor() -> float:
	return 1.0 - 0.30 * _need_deficit()

func walked(metres: float, running: bool) -> void:
	if not is_finite(metres) or metres <= 0: return
	var effort := metres * (1.7 if running else 1.0)
	satiety = maxf(0, satiety - effort * 0.0025)
	hydration = maxf(0, hydration - effort * 0.004)
	energy = clampf(energy - effort * 0.008, 0, 100.0 * stamina_factor())

func needs_text() -> String:
	var text := "Сытость %d%% · Вода в организме %d%% · Бодрость %d%%\nВыносливость %d/%d" % [
		roundi(satiety), roundi(hydration), roundi(restedness), roundi(energy), roundi(100 * stamina_factor())]
	if _need_deficit() > 0.005:
		text += "\nШаг %d%% · точность %d%%" % [roundi(100 * walk_factor()), roundi(100 * accuracy_factor())]
	if elapsed < good_sleep_until: text += "\nПосле уютной ночёвки хорошее настроение."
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
			return "Слышишь тишину? Передатчик цел, а генератор встал. Купишь полную канистру на АЗС?"
		RadioStory.NEED_FUEL:
			return "На АЗС продают канистры за четыре монеты. Мне нужна одна полная для генератора."
		RadioStory.BOUGHT_FUEL:
			return "Привёз бензин? Пока работает генератор, я смогу поймать северную почту." if _has_full_can() else "Мне нужна полная канистра. Купи её у кассы и привези сюда."
		RadioStory.REPAIRING:
			return "Пока ты в дороге, я настрою антенну. Заезжай после следующего выезда."
		RadioStory.ON_AIR:
			return "Ответили! На севере записали наши позывные. Вот твои шесть монет и жетон радиста."
	return "В эфире Северная почта. Твой позывной здесь помнят."

func camp_choices() -> Dictionary:
	var choices := {}
	match _radio_stage():
		RadioStory.INTRO: choices.accept = "Привезу канистру."
		RadioStory.BOUGHT_FUEL:
			if _has_full_can(): choices.deliver = "Забирай канистру."
		RadioStory.ON_AIR: choices.reward = "Рад, что связь вернулась. Спасибо!"
	choices.leave = "До встречи, Нина."
	choices.ask = "Кого ты пытаешься услышать?"
	return choices

func camp_reply(choice: String) -> String:
	if active_camp_id.is_empty() or not camp_choices().has(choice):
		return ""
	match choice:
		"ask":
			return "Северную почту. Раньше брат выходил на связь каждый вечер, когда почтовая машина проходила перевал."
		"accept":
			camp_stories[active_camp_id] = RadioStory.NEED_FUEL
			return "В дневнике новое поручение Нины."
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
			return "Связь с Северной почтой восстановлена. Получено 6 монет и жетон радиста."
	return ""

func new_game(is_endless: bool) -> void:
	var fresh: RefCounted = get_script().new()
	for field in SAVE_FIELDS + NEW_FIELDS + ACTIVITY_FIELDS + CARGO_FIELDS + ROUTE_FIELDS + FIELD_FIELDS:
		set(field, fresh.get(field))
	for field in ["satiety","restedness","good_sleep_until","prival_act"]:
		set(field, fresh.get(field))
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
	var choices := {}
	match kind:
		"noticeboard":
			if not paper_map: choices.take_paper_map = "Взять бумажную карту"
			if notebook_location == "missing": choices.take_notebook = "Взять дорожный блокнот"
		"counter":
			if navigator_location == "missing" and coins >= NAVIGATOR_PRICE:
				choices.buy_navigator = "Купить навигатор · %d монет" % NAVIGATOR_PRICE
		"dashboard":
			if notebook_location == "pack": choices.shelve_notebook = "Положить блокнот на полку"
			if notebook_location == "shelf":
				choices.open_notebook = "Открыть блокнот на полке"
				choices.pack_notebook = "Убрать блокнот в рюкзак"
			if navigator_location == "pack": choices.mount_navigator = "Закрепить навигатор"
			if navigator_location == "dashboard": choices.open_navigator = "Открыть навигатор"
		"navigator":
			if navigator_location == "dashboard":
				return {"nav_course":"Курс", "nav_junctions":"Ближайшие перекрёстки", "nav_marks":"Отметки"}
	return choices

func perform_field_action(kind: String, id: String) -> bool:
	if not field_actions(kind).has(id): return false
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
	if paper_map: items.append("Бумажная карта")
	if navigator_location == "pack": items.append("Навигатор")
	if notebook_location == "pack": items.append("Дорожный блокнот")
	if items.is_empty(): return ""
	return "Полевые предметы (%d сл.) · %s" % [field_pack_slots(), ", ".join(items)]

func field_snapshot() -> Dictionary:
	return {"paper_map":paper_map, "notebook_location":notebook_location, "navigator_location":navigator_location,
		"navigator_mode":navigator_mode, "explored_edges":explored_edges.duplicate()}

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
	for field in FIELD_FIELDS:
		set(field, value[field])
	explored_edges = explored_edges.duplicate()
	return true

func stop_number() -> int:
	if walking_station >= 0: return walking_station
	return roundi(distance / STOP)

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

func _advance_clock(hours: float, sleeping := false) -> void:
	if not is_finite(hours) or hours <= 0: return
	elapsed += hours
	hour = fposmod(hour + hours, 24.0)
	satiety = maxf(0.0, satiety - hours * (1.2 if sleeping else 2.8))
	hydration = maxf(0.0, hydration - hours * (1.35 if sleeping else 3.2))
	if not sleeping:
		restedness = maxf(0.0, restedness - hours * 3.0)
		energy = minf(energy, 100.0 * stamina_factor())

func remaining_range() -> float:
	return fuel / (FUEL_RATE * (1.18 if oil < 25.0 else 1.0))

func travel(meters: float, path_length: float = -1.0, advance_time := true) -> float:
	last_path_length = 0.0
	var requested := absf(meters) if path_length < 0 else path_length
	if not is_finite(meters) or not is_finite(requested) or requested <= 0.0:
		return 0.0
	var rate := FUEL_RATE * (1.18 if oil < 25.0 else 1.0)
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
	tires = maxf(0.0, tires - length * TIRE_RATE)
	dirt = minf(100.0, dirt + length * 0.001)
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
	match Road.poi_kind(stop, route):
		"Гараж", "Заправка": return "breakdown"
		"Лагерь", "Рыбацкий домик": return "barter"
	if state.id in [0, 1, 2, 4, 5]:
		return "crossing"
	return ""

func event_hint() -> String:
	match event_kind():
		"weather": return "%s. На площадке можно переждать непогоду." % local_conditions().weather
		"crossing": return "Животные переходят дорогу. Пропусти их у обочины."
		"barter": return "Путники предлагают канистру бензина в обмен на горячий ужин."
		"breakdown": return "У водителя сломалась машина. Нужна запчасть или помощь по рации."
	return ""

func _fish_bites_deep() -> bool:
	return (stop_number() + route * 2) % 2 == 0

func _add_event_actions(result: Dictionary) -> void:
	match event_kind():
		"breakdown":
			if parts > 0:
				result.help_driver = "Починить машину попутчика · 1 деталь"
			result.call_driver = "Вызвать механику подмогу по рации"
		"barter":
			if meals > 0 and fuel < 100.0:
				result.barter = "Обменять похлёбку на бензин"
		"crossing": result.yield_herd = "Заглушить двигатель и пропустить животных"
		"weather": result.shelter = "Укрыться на стоянке на полчаса"

func _add_stop_activities(result: Dictionary) -> void:
	if gathered.has(_stop_key()):
		return
	var kind := Road.poi_kind(stop_number(), route)
	if kind == "Рыбацкий домик":
		if fishing_spot == _stop_key():
			result.reel_deep = "Провести блесну у дна"
			result.reel_surface = "Провести блесну у поверхности"
		else:
			result.cast_fishing = "Забросить удочку с мостков"
	elif local_conditions().id in [1, 2, 4]:
		result.forage = "Собрать съедобные растения"

func actions() -> Dictionary:
	var result := {}
	_add_event_actions(result)
	if at_stop():
		var kind := posmod(stop_number() + route, 5)
		_add_stop_activities(result)
		if not discoveries.has(_stop_key()):
			result.explore = "Осмотреть стоянку"
		if not endless and not arrived and (prival_act.is_empty() or prival_act.cargo):
			if chapter == PEOPLE.size():
				result.arrive = "Передать письмо в Северный Фонарь"
			elif destination < 0:
				result.talk = "Поговорить · %s" % PEOPLE[chapter]
			elif PrivalAct.waybill_pending(self):
				if stop_number() == 1: result.deliver = "Показать сопроводительный лист"
			elif stop_number() >= destination:
				result.deliver = "Завершить поручение"
		if not photos.has(_stop_key()):
			result.photo = "Снять для альбома"
		if fuel < 96.0 and coins >= 3 and kind == 4:
			result.refuel = "Заправить бак · 3 монеты"
		if not route_choices.has(str(stop_number())):
			result.branch = "Свернуть на соседнюю дорогу"
		if coins >= 3 and kind in [0, 1, 3]:
			result.shop = "Купить продукты и воду · 3 монеты"
		if coins >= 5 and kind in [0, 4]:
			result.buy_part = "Купить запчасть · 5 монет"
		if tokens > 0 and badges.size() < BADGES.size():
			result.badge = "Обменять жетон на значок"
		if endless:
			if parcel_destination < 0 and stop_number() != parcel_origin:
				result.take_parcel = "Взять почту для путников"
			elif parcel_destination >= 0 and stop_number() >= parcel_destination:
				result.drop_parcel = "Доставить почту"
		if scrap >= 2:
			result.sell = "Продать лом · 2 ед."
		if pet.is_empty() and stop_number() > 0 and food > 0:
			result.adopt = "Угостить спутника и взять с собой"
		if coins >= 2:
			result.paint = "Перекрасить кузов · 2 монеты"
	if _at_camp():
		if interior_level >= 2 and water > 0 and energy < 100.0:
			result.tea = "Заварить мятный чай · 1 вода"
		if interior_level < 3 and scrap >= 2 and coins >= 4:
			result.interior = "Обустроить салон · %s (2 лома, 4 монеты)" % INTERIOR[interior_level + 1]
		if not workshop and scrap >= 3:
			result.workshop = "Построить верстак · 3 лома"
		if not garden and water >= 1 and food >= 1:
			result.garden = "Посадить картофель"
		if garden and elapsed >= harvest_at:
			result.harvest = "Собрать картофель"
	elif at_stop():
		result.camp = "Перенести постоянный лагерь"
	result.rest = "Отдохнуть у костра"
	if water > 0 and hydration < 95.0:
		result.drink = "Напиться из фляги · 1 вода"
	if food > 0 and water > 0:
		result.cook = "Сварить похлёбку"
	if meals > 0 and (satiety < 100.0 or energy < 100.0 * stamina_factor()):
		result.eat = "Съесть похлёбку"
	if scrap >= 2 or (scrap >= 1 and workshop and _at_camp()):
		result.craft = "Собрать запчасть"
	if parts > 0 and (oil < 95.0 or tires < 95.0):
		result.service = "Обслужить масло и шины · 1 деталь"
	if parts > 0:
		for kind: String in TIRE_NAMES:
			if kind != tire_type:
				result["tires_" + kind] = "Установить %s шины · 1 деталь" % TIRE_NAMES[kind]
	if water > 0 and dirt >= 5.0:
		result.wash = "Вымыть машину · 1 вода"
	if not pet.is_empty() and food > 0 and pet_energy < 90.0:
		result.feed = "Покормить спутника"
	if not records.is_empty():
		result.music = "Переключить CD"
	if vehicle_stranded or fuel < 15.0 or energy < 10.0:
		result.rescue = "Вызвать помощь до лагеря"
	return result

func act(action: String) -> String:
	if not actions().has(action):
		return "Сейчас это действие недоступно."
	if current_stop_id.begins_with("event:") and action in ["help_driver","call_driver","barter","yield_herd"]:
		record_stop_visit(current_stop_id)
	match action:
		"help_driver", "call_driver":
			events_done[_stop_key()] = "breakdown"
			reputation += 1
			if action == "call_driver":
				_advance_clock(0.5)
				return "Механик отозвался по рации. Пока ждали, водитель рассказал о дороге. Доверие +1."
			parts -= 1
			coins += 6
			return "Мотор ожил. Водитель оставил шесть монет и записал твой позывной."
		"barter":
			events_done[_stop_key()] = "barter"
			meals -= 1
			var top_up := minf(100.0 - fuel, 25.0)
			fuel += top_up
			return "Ужин согрел путников. В бак добавлено %.0f%% топлива." % top_up
		"yield_herd":
			events_done[_stop_key()] = "crossing"
			_advance_clock(0.15)
			energy = minf(100.0 * stamina_factor(), energy + 8.0)
			return "Последний хвост скрылся в траве. Ты отдохнул в тишине, дорога свободна."
		"shelter":
			var collecting_rain: bool = local_conditions().precipitation > 0.1 and local_conditions().temperature_c > 0
			events_done[_stop_key()] = "weather"
			_advance_clock(0.5)
			energy = minf(100.0 * stamina_factor(), energy + 12.0)
			if collecting_rain:
				water += 1
				dirt = maxf(0.0, dirt - 15.0)
				return "Переждал под навесом, набрал дождевой воды. С кузова смыло пыль."
			return "Ты отдохнул под навесом. Водитель впереди показывает безопасный выезд."
		"cast_fishing":
			fishing_spot = _stop_key()
			_advance_clock(0.1)
			return _fishing_clue()
		"reel_deep", "reel_surface":
			fishing_spot = ""
			_advance_clock(0.1)
			if (action == "reel_deep") != _fish_bites_deep():
				return "Блесна прошла мимо. Можно забросить ещё раз."
			gathered[_stop_key()] = true
			food += 2
			return "Две рыбы в садке. Их хватит на две порции похлёбки."
		"forage":
			gathered[_stop_key()] = true
			food += 1
			_advance_clock(0.2)
			return "В корзине порция съедобных растений для походной кухни."
		"drink":
			water -= 1
			hydration = minf(100.0, hydration + 50.0)
			return "Прохладная вода освежила в дороге."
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
				return "В ящике нашлись лом, продукты, вода и диск «%s»." % disc
			return "Из старого ящика удалось достать лом, продукты и воду."
		"talk":
			destination = stop_number() + 1
			return "%s: «%s»" % [PEOPLE[chapter], REQUESTS[chapter]]
		"deliver":
			var waybill := PrivalAct.waybill_pending(self)
			match chapter:
				1:
					if parts == 0:
						return "Механик ждёт одну запчасть. Её можно сделать из лома."
					parts -= 1
				2:
					if not photos.has(_stop_key()):
						return "Сначала сделай здесь снимок для Аси."
				3:
					if meals == 0:
						return "Сначала приготовь похлёбку у костра."
					meals -= 1
			coins += 6
			tokens += 1
			reputation += 1
			chapter += 1
			destination = -1
			if waybill: return "Дежурный поставил штамп на сопроводительном листе Веры. Ящик остаётся у тебя. В путевой кассе выдали 6 монет и жетон."
			return "В дневнике — %s. За помощь тебе дали 6 монет и жетон." % MEMORIES[chapter - 1]
		"arrive":
			arrived = true
			endless = true
			return "Северный Фонарь отвечает: «Мы тоже помним». Письмо доставлено. Впереди свободная дорога."
		"photo":
			photos[_stop_key()] = true
			return "В альбом добавлена отметка стоянки №%d." % stop_number()
		"branch":
			fishing_spot = ""
			route = 1 - route
			route_choices[str(stop_number())] = route
			return "На карте отмечен поворот. Следующий участок — по другой дороге."
		"refuel":
			coins -= 3
			fuel = minf(100.0, fuel + 50.0)
			return "Бак пополнен."
		"shop":
			coins -= 3
			food += 2
			water += 2
			return "В рюкзак добавлены две порции продуктов и две бутылки воды."
		"buy_part":
			coins -= 5
			parts += 1
			return "Механик передал запасную деталь."
		"badge":
			tokens -= 1
			var badge: String = BADGES[badges.size()]
			badges.append(badge)
			return "На странице коллекций новый значок «%s»." % badge
		"take_parcel":
			parcel_origin = stop_number()
			parcel_destination = parcel_origin + 2
			return "Посылка в рюкзаке. Получатель ждёт со стоянки №%d." % parcel_destination
		"drop_parcel":
			parcel_origin = stop_number()
			parcel_destination = -1
			coins += 5
			tokens += 1
			reputation += 1
			return "Почта доставлена. Получено 5 монет и памятный жетон."
		"sell":
			scrap -= 2
			coins += 4
			return "Торговец оставил четыре монеты."
		"adopt":
			food -= 1
			pet = "Белая лайка" if stop_number() % 2 else "Чёрный кот"
			pet_energy = 100.0
			return "%s устраивается рядом. Сытый спутник помогает искать вещи." % pet
		"feed":
			food -= 1
			pet_energy = 100.0
			return "Миска пуста. Спутник довольно жмурится."
		"paint":
			coins -= 2
			paint_index = (paint_index + 1) % PAINT.size()
			return "Цвет машины — %s." % PAINT[paint_index]
		"camp":
			camp_distance = stop_number() * STOP
			camp_route = route
			return "Лагерь перенесён. Сюда приедет помощь по рации."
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
			return "Картофельная похлёбка готова и убрана в термос."
		"eat":
			meals -= 1
			satiety = minf(100.0, satiety + 45.0)
			energy = minf(100.0 * stamina_factor(), energy + (50.0 if interior_level >= 1 else 40.0))
			return "Горячая еда вернула силы."
		"craft":
			scrap -= 1 if workshop and _at_camp() else 2
			parts += 1
			return "Запасная деталь готова."
		"service":
			parts -= 1
			oil = 100.0
			tires = 100.0
			return "Масло заменено, шины подкачаны."
		"tires_summer", "tires_winter", "tires_offroad":
			tire_type = action.trim_prefix("tires_")
			parts -= 1
			tires = 100.0
			return "Установлены %s шины." % TIRE_NAMES[tire_type]
		"wash":
			water -= 1
			dirt = 0.0
			return "Кузов и стёкла снова чистые."
		"workshop":
			scrap -= 3
			workshop = true
			return "Верстак готов. В лагере на деталь уходит вдвое меньше лома."
		"interior":
			scrap -= 2
			coins -= 4
			interior_level += 1
			return ["Похлёбка из термоса теперь восстанавливает больше сил.", "Мята на приборной панели. В лагере теперь можно заварить чай.", "Под гирляндой спутник отдыхает вместе с тобой."][interior_level - 1]
		"tea":
			water -= 1
			_advance_clock(0.1)
			hydration = minf(100.0, hydration + 20.0)
			energy = minf(100.0 * stamina_factor(), energy + 25.0)
			return "Свежая мята согрела чай. Восстановлено до 25 сил."
		"garden":
			water -= 1
			food -= 1
			garden = true
			harvest_at = elapsed + 8.0
			return "Через восемь игровых часов можно будет собрать картофель."
		"harvest":
			food += 3
			harvest_at = elapsed + 8.0
			return "Три порции картофеля убраны в запас."
		"music":
			var next := records.find(music) + 1
			music = str(records[next]) if next < records.size() else ""
			return "Плеер выключен." if music.is_empty() else "В плеере — «%s»." % music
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
			return "Попутчик довёз машину до лагеря и оставил полбака. Часть груза ушла на дорогу."
	return ""

func status_text() -> String:
	return "Бак %d%%   Масло %d%%   Шины %d%%   Силы %d%%" % [roundi(fuel), roundi(oil), roundi(tires), roundi(energy)]

func _fishing_clue() -> String:
	return "Леска дрожит у самого дна." if _fish_bites_deep() else "На поверхности идут круги."

func journal_text() -> String:
	var objective := "Свободная дорога" if endless else "Доставить письмо в Северный Фонарь"
	if destination >= 0:
		objective = "%s · стоянка №%d и дальше\n%s" % [PEOPLE[chapter], destination, REQUESTS[chapter]]
	elif not endless and chapter < PEOPLE.size():
		objective += "\nНайти собеседника на стоянке: %s." % PEOPLE[chapter]
	if not prival_act.is_empty():
		var entry := PrivalAct.journal(self)
		objective = entry + "\n\n" + objective if prival_act.cargo and not PrivalAct.waybill_pending(self) else entry
	if parcel_destination >= 0:
		objective += "\nПосылка: передать на стоянке №%d или дальше." % parcel_destination
	var roadside := event_hint()
	if camp_stories.has(active_camp_id):
		objective += "\nНина, лагерь у развилки · " + camp_dialogue()
	if not roadside.is_empty():
		objective += "\n" + roadside
	if fishing_spot == _stop_key():
		objective += "\n" + _fishing_clue()
	if hydration < 35.0:
		objective += "\nПора попить из фляги."
	var notes := PackedStringArray()
	for i in chapter:
		notes.append("%s — %s" % [PEOPLE[i], MEMORIES[i]])
	for id: String in stop_visits:
		var title: String = {"lodge":"Дом дорожника", "lookout":"Метеопост", "camp":"Лагерь радистки"}.get(id.get_slice(":",0), "")
		if id.begins_with("event:"): title = Road.RouteGraph.ENCOUNTERS.get(id.get_slice(":",1), "")
		if not title.is_empty(): notes.append("%s · визитов: %d" % [title, int(stop_visits[id])])
	if not notes.is_empty():
		objective += "\n\nДорожные записи\n" + "\n".join(notes)
	return "%s\n\nМонеты %d · Жетоны %d · Доверие %d\nЛом %d · Детали %d · Еда %d · Вода %d · Похлёбка %d\nЛагерь %.2f км · Снимки %d · Диски %d\nСалон: %s · Спутник: %s" % [objective, coins, tokens, reputation, scrap, parts, food, water, meals, camp_distance / 1000.0, photos.size(), records.size(), INTERIOR[interior_level], "пока один" if pet.is_empty() else pet]

func _collection_size(category: String) -> int:
	match category:
		"records": return records.size()
		"badges": return badges.size()
		"memories": return chapter
		"photos": return photos.size()
	return 0

func collection_pages(category: String) -> int:
	return maxi(1, ceili(float(_collection_size(category)) / PAGE_SIZE))

func collection_text(category: String, page: int = 0) -> String:
	var total := _collection_size(category)
	if total == 0:
		return "Пока нет записей."
	var start := clampi(page, 0, collection_pages(category) - 1) * PAGE_SIZE
	var lines := PackedStringArray()
	var locations: Array = photos.keys() if category == "photos" else []
	for i in range(start, mini(start + PAGE_SIZE, total)):
		match category:
			"records": lines.append("♫  %s" % records[i])
			"badges": lines.append("◇  %s" % badges[i])
			"memories": lines.append("%s — %s" % [PEOPLE[i], MEMORIES[i]])
			"photos":
				var place := str(locations[i]).split("/")
				if place.size() == 2:
					lines.append("Стоянка №%s · %.2f км · дорога %d" % [place[1], place[1].to_int() * STOP / 1000.0, place[0].to_int() + 1])
	return "\n".join(lines)

func save_game(path: String = PERSIST_PATH) -> bool:
	var state := {"field_kit":field_snapshot(),"needs":needs_snapshot(),"prival_act":prival_act}
	for field in SAVE_FIELDS + NEW_FIELDS + ACTIVITY_FIELDS + CARGO_FIELDS + ROUTE_FIELDS:
		state[field] = get(field)
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(state))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return false
	var backup := path + ".bak"
	if FileAccess.file_exists(path):
		if DirAccess.rename_absolute(path, backup) != OK:
			return false
	if DirAccess.rename_absolute(path + ".tmp", path) == OK:
		return true
	if FileAccess.file_exists(backup):
		DirAccess.rename_absolute(backup, path)
	return false

func load_game(path: String = PERSIST_PATH) -> bool:
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(candidate))
		if _valid_save(data):
			for field in SAVE_FIELDS:
				set(field, data[field])
			# Early prototype saves predate camp furnishings and postal contracts.
			interior_level = int(data.get("interior_level", 0))
			parcel_origin = int(data.get("parcel_origin", -1))
			parcel_destination = int(data.get("parcel_destination", -1))
			events_done = data.get("events_done", {})
			gathered = data.get("gathered", {})
			stop_changes = data.get("stop_changes", {})
			found_items = data.get("found_items", {})
			fishing_spot = data.get("fishing_spot", "")
			for field in CARGO_FIELDS:
				set(field, float(data.get(field, 0)))
			route_seed = int(data.get("route_seed", 107))
			tire_type = data.get("tire_type", "summer")
			observer_xz = Vector2.INF
			segment_id = data.get("segment_id", "main")
			car_x = float(data.get("car_x", 0.0))
			car_heading = float(data.get("car_heading", 0.0))
			camp_stories = data.get("camp_stories", {})
			route_pose = data.get("route_pose", {})
			stop_visits = data.get("stop_visits", {})
			signed_stop_id = data.get("signed_stop_id", "")
			odometer = data.get("odometer", data.distance)
			if save_version == 1:
				distance *= Road.RouteGraph.LAYOUT_SCALE
				camp_distance *= Road.RouteGraph.LAYOUT_SCALE
				car_x *= Road.RouteGraph.LAYOUT_SCALE
				if not route_pose.is_empty():
					route_pose.arc_m *= Road.RouteGraph.LAYOUT_SCALE
				save_version = 2
			current_stop_id = ""
			hydration = data.get("hydration", 100.0)
			var saved_needs: Dictionary = data.get("needs", {})
			satiety = saved_needs.get("satiety", 80.0)
			hydration = saved_needs.get("hydration", hydration)
			restedness = saved_needs.get("restedness", energy)
			good_sleep_until = saved_needs.get("good_sleep_until", 0.0)
			prival_act = data.get("prival_act", {})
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
			return true
	return false

func _valid_save(data: Variant) -> bool:
	if not data is Dictionary or (data.get("save_version") != 1 and data.get("save_version") != 2):
		return false
	if not TIRE_NAMES.has(data.get("tire_type","summer")): return false
	if data.has("needs") and not _valid_needs(data.needs): return false
	if not PrivalAct.valid_state(data.get("prival_act", {})): return false
	if not StopMemory.valid_changes(data.get("stop_changes", {})) or not StopMemory.valid_inventory(data.get("found_items", {})): return false
	if data.has("field_kit") and not _valid_field_snapshot(data.field_kit): return false
	for field in SAVE_FIELDS:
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
	for field in ["distance", "camp_distance", "elapsed", "harvest_at", "food", "water", "scrap", "parts", "meals", "coins", "tokens", "reputation"]:
		if data[field] < 0:
			return false
	if data.hour < 0 or data.hour >= 24 or data.route < 0 or data.route > 1 or data.camp_route < 0 or data.camp_route > 1:
		return false
	if data.chapter < 0 or data.chapter > PEOPLE.size() or data.paint_index < 0 or data.paint_index >= PAINT.size():
		return false
	if data.destination < -1 or (data.destination >= 0 and data.chapter == PEOPLE.size()):
		return false
	for disc in data.records:
		if disc not in RECORDS:
			return false
	for badge in data.badges:
		if badge not in BADGES:
			return false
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
		if typeof(number) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(number):
			return false
	var hydration_value = data.get("hydration", 100.0)
	if typeof(hydration_value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(hydration_value) or hydration_value < 0 or hydration_value > 100:
		return false
	return true
