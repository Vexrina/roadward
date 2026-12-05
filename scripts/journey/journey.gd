extends RefCounted

const Road := preload("res://scripts/world/world.gd")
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
const RECORDS := ["Дорога на север", "Ночной дождь", "Степь", "Костёр", "Заброшенная станция", "Северное сияние", "Маленький город", "Пустыня", "Дождь по крыше", "Старый друг"]
const BADGES := ["Световой меч", "Чёрный кот", "Лук", "Миленькая крыска", "Плюшевый тараканчик", "Книга", "Всадник на тирексе", "Фрикаделька", "Дракончик", "Огонёк", "Лиса", "Кубик D20", "Черепок с зелёными глазами", "Помидор", "Семейники в сердечко", "Волчонок", "Оленёнок", "Ктулху", "Бокал вина", "Девочка-вампир", "Коза"]
const PAINT := ["Охра", "Бирюза", "Терракота", "Слива"]
const INTERIOR := ["Штатный салон", "Походный термос", "Горшок с мятой", "Гирлянда"]
const PAGE_SIZE := 6
const NEW_FIELDS := ["interior_level", "parcel_destination", "parcel_origin"]
const ACTIVITY_FIELDS := ["events_done", "gathered", "fishing_spot", "hydration"]
const SAVE_FIELDS := ["endless", "distance", "route", "hour", "fuel", "oil", "tires", "dirt", "energy", "food", "water", "scrap", "parts", "meals", "coins", "tokens", "reputation", "paint_index", "camp_distance", "camp_route", "workshop", "garden", "harvest_at", "elapsed", "pet", "pet_energy", "music", "records", "badges", "discoveries", "photos", "chapter", "destination", "arrived", "route_choices", "save_version"]
const PERSIST_PATH := "user://roadward_journey.json"

const ROUTE_FIELDS := ["route_seed", "segment_id", "car_x", "car_heading", "camp_stories", "route_pose", "stop_visits", "signed_stop_id", "odometer"]
var route_pose: Dictionary = {}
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

var endless := false
var distance := 0.0
var route := 0
var hour := 8.0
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
var gathered: Dictionary = {}
var fishing_spot := ""
var hydration := 100.0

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
	for field in SAVE_FIELDS + NEW_FIELDS + ACTIVITY_FIELDS + CARGO_FIELDS + ROUTE_FIELDS:
		set(field, fresh.get(field))
	current_stop_id = ""
	route_seed = randi_range(1, 2147483646)
	endless = is_endless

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

func _advance_clock(hours: float) -> void:
	elapsed += hours
	hour = fposmod(hour + hours, 24.0)

func remaining_range() -> float:
	return fuel / (FUEL_RATE * (1.18 if oil < 25.0 else 1.0))

func travel(meters: float, path_length: float = -1.0) -> float:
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
	energy = maxf(0.0, energy - length * 0.00055)
	hydration = maxf(0.0, hydration - length * 0.0009)
	pet_energy = maxf(0.0, pet_energy - length * 0.0007)
	_advance_clock(length / 5600.0)
	return moved

func speed_factor() -> float:
	var cautious := 0.6 if event_kind() in ["crossing", "weather"] else 1.0
	return cautious * (0.66 if tires < 25.0 else 1.0) * (0.85 if energy < 15.0 or hydration < 15.0 else 1.0)

func event_kind() -> String:
	if current_stop_id.begins_with("event:"):
		return "" if events_done.has(current_stop_id) else current_stop_id.get_slice(":",1)
	var stop := stop_number()
	if not at_stop() or stop == 0 or events_done.has(_stop_key()):
		return ""
	var at_m := stop * STOP
	var weather := Road.weather_name(at_m, route)
	if weather in ["Дождь", "Туман", "Суховей"] and (stop + route) % 2 == 0:
		return "weather"
	match Road.poi_kind(stop, route):
		"Гараж", "Заправка": return "breakdown"
		"Лагерь", "Рыбацкий домик": return "barter"
	if Road.biome_id(at_m, route) in [0, 1, 2, 4, 5]:
		return "crossing"
	return ""

func event_hint() -> String:
	match event_kind():
		"weather": return "%s. На площадке можно переждать непогоду." % Road.weather_name(stop_number() * STOP, route)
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
	elif Road.biome_id(stop_number() * STOP, route) in [1, 2, 4]:
		result.forage = "Собрать съедобные растения"

func actions() -> Dictionary:
	var result := {}
	_add_event_actions(result)
	if at_stop():
		var kind := posmod(stop_number() + route, 5)
		_add_stop_activities(result)
		if not discoveries.has(_stop_key()):
			result.explore = "Осмотреть стоянку"
		if not endless and not arrived:
			if chapter == PEOPLE.size():
				result.arrive = "Передать письмо в Северный Фонарь"
			elif destination < 0:
				result.talk = "Поговорить · %s" % PEOPLE[chapter]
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
	if meals > 0 and energy < 100.0:
		result.eat = "Съесть похлёбку"
	if scrap >= 2 or (scrap >= 1 and workshop and _at_camp()):
		result.craft = "Собрать запчасть"
	if parts > 0 and (oil < 95.0 or tires < 95.0):
		result.service = "Обслужить масло и шины · 1 деталь"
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
			energy = minf(100.0, energy + 8.0)
			return "Последний хвост скрылся в траве. Ты отдохнул в тишине, дорога свободна."
		"shelter":
			events_done[_stop_key()] = "weather"
			_advance_clock(0.5)
			energy = minf(100.0, energy + 12.0)
			if Road.weather_name(stop_number() * STOP, route) == "Дождь":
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
			_advance_clock(4.0)
			energy = 100.0
			if interior_level == 3:
				pet_energy = minf(100.0, pet_energy + 25.0) if not pet.is_empty() else 0.0
			return "Четыре часа у огня. Можно ехать дальше."
		"cook":
			food -= 1
			water -= 1
			meals += 1
			_advance_clock(0.3)
			return "Картофельная похлёбка готова и убрана в термос."
		"eat":
			meals -= 1
			energy = minf(100.0, energy + (50.0 if interior_level >= 1 else 40.0))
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
			energy = minf(100.0, energy + 25.0)
			_advance_clock(0.1)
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
	var state := {}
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
			fishing_spot = data.get("fishing_spot", "")
			for field in CARGO_FIELDS:
				set(field, float(data.get(field, 0)))
			route_seed = int(data.get("route_seed", 107))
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
			return true
	return false

func _valid_save(data: Variant) -> bool:
	if not data is Dictionary or (data.get("save_version") != 1 and data.get("save_version") != 2):
		return false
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
		for coord in ["x","z","road_distance"]:
			if pose.has(coord) and (typeof(pose[coord]) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(pose[coord])):
				return false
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
