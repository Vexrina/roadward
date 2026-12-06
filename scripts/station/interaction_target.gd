extends Node3D

const PROMPTS := {
	"npc":"Радистка Нина · E — поговорить", "fire":"Костёр · E — устроиться на ночлег",
	"bed":"Кровать · E — устроиться на ночлег", "chair":"Скамья · E — прилечь",
	"tent":"Палатка со спальником · E — устроиться на ночлег",
	"pump":"Колонка · E — заправить до +50% за 3 монеты",
	"poor_pump":"Колонка · не хватает монет (нужно 3)",
	"far":"Колонка · подъедьте ближе (3 монеты за заправку)",
	"full":"Колонка · бак полон", "full_can":"Бак полон · канистра в руках",
	"buy":"Касса · E — купить канистру на 25% бака за 4 монеты",
	"poor_counter":"Касса · не хватает монет (нужно 4)",
	"occupied":"Касса · у вас уже есть канистра",
	"open":"Багажник · E — открыть", "close":"Крышка багажника · E — закрыть",
	"store":"Багажник · E — положить канистру", "take":"Канистра · E — достать канистру",
	"pour":"Машина · E — долить бензин из канистры", "board":"Машина · E — сесть"
}

const Memory = preload("res://scripts/station/stop_memory.gd")
const Catalog = preload("res://scripts/station/loot_catalog.gd")
const Act = preload("res://scripts/prival/prival_act.gd")

var action := ""
var kind := ""
var feedback := ""
var stop_id := ""
var car
var journey
const HOSE_LENGTH := 7.5

func road_story(chapter: int) -> String:
	if journey.endless:
		return "Если увидишь дым у дороги, загляни к костру. Там всегда найдётся место."
	match chapter:
		0: return "Письма теперь везут попутками. Эту сумку мне вчера передал водитель у колонки."
		1: return "Прислушивайся к мотору. На трассе ремень меняют у обочины, а в мастерской хотя бы руки можно согреть."
		2: return "Я снимаю окна по дороге домой. Видишь тёплый свет и сразу вспоминаешь, кто там живёт."
		3: return "У костра гитара быстро остывает. Первую песню обычно играю, пока чайник закипает."
		4: return "Лучше всего слышно после заката. Записываю позывные карандашом, даже когда узнаю голос."
	return "В Северном Фонаре всегда спрашивают, кого ты встретил по дороге."

static func attach(object: Node3D, kind_name: String):
	var component = object.get_node_or_null("InteractionTarget")
	if component == null:
		component = new()
		component.name = "InteractionTarget"
		object.add_child(component)
	component.kind = kind_name
	return component

func select(vehicle, trip) -> void:
	car = vehicle
	journey = trip
	action = kind
	match kind:
		"visit_stop", "encounter":
			stop_id = str(get_parent().get_meta("stop_id", ""))
			if stop_id.is_empty() or stop_id != journey.current_stop_id:
				action = ""
		"pump":
			if car.global_position.distance_to(global_position) > HOSE_LENGTH:
				action = "far"
			elif journey.fuel >= 100:
				action = "full"
			elif journey.coins < journey.PUMP_PRICE:
				action = "poor_pump"
		"counter":
			action = "buy" if journey.coins >= journey.CAN_PRICE else "poor_counter"
			if journey.held_fuel > 0:
				action = "occupied"

func _ready() -> void:
	add_to_group("roadward_interactable")

func interaction_prompt() -> String:
	if action == "local_story": return str(get_parent().get_meta("title","Местная история")) + " · E — прочитать"
	if action == "pickup":
		if get_parent().item.is_empty(): return "Пустой контейнер · E — оставить вещь"
		return get_parent().label(journey) + " · E — подобрать"
	if action=="encounter": return car.road_world.graph.stop_name(stop_id)+" · E — осмотреться"
	if action == "visit_stop":
		if journey.signed_stop_id == stop_id:
			return "Книга путников · E — перечитать свою запись"
		if journey.stop_visits.has(stop_id):
			return "Знакомая остановка · E — вписать дату возвращения"
		return "Книга путников · E — оставить первую запись"
	if kind == "traveler":
		var title: String = journey.PEOPLE[journey.chapter] if not journey.endless and journey.chapter < journey.PEOPLE.size() else "Путник"
		if not journey.prival_act.is_empty() and not journey.prival_act.cargo:
			title = "Путник"
		elif Act.waybill_pending(journey):
			title = "Дежурный почты" if journey.at_stop() and journey.stop_number() == 1 else "Путник"
		return title + " · E — поговорить"
	return PROMPTS.get(action, "")

const ICONS := {
	"npc":"☏", "traveler":"☏", "fire":"☀", "pump":"◈", "buy":"¤",
	"bed":"☀", "chair":"☀", "tent":"☀",
	"open":"↥", "close":"↧", "store":"↓", "take":"↑", "pour":"◉", "board":"↪",
	"local_story":"✎", "pickup":"＋", "visit_stop":"✎", "encounter":"◇"
}

func get_actions() -> Array:
	if not ICONS.has(action): return []
	if action == "fire":
		return [{"id":"sleep/ground","label":"Лечь у костра","icon":ICONS.fire}]
	if action in ["bed","chair","tent"]:
		return [{"id":"sleep/"+action,"label":"Устроиться на ночлег","icon":ICONS[action]}]
	if action == "pickup":
		var slot = get_parent()
		if not slot.is_visible_in_tree(): return []
		var rev: int = slot.revision(journey)
		if not slot.item.is_empty():
			return [{"id":"collect/%d"%rev, "label":"Подобрать · " + slot.label(journey), "icon":"＋"}]
		var choices := []
		if slot.depositable():
			for item_id: String in Memory.available(journey):
				choices.append({"id":"leave/%d/%s"%[rev,item_id], "label":"Оставить · "+Catalog.label(item_id), "icon":"↓"})
		return choices
	var prompt := interaction_prompt()
	var primary := {"id":action, "label":prompt.get_slice(" · E — ",1).capitalize(), "icon":ICONS[action]}
	if action == "pour": primary.hold_time = 1.0
	return [primary]

func interact(player = null, action_id: String = "") -> void:
	if car == null or journey == null or (player != null and player != car): return
	var expected := action if action_id.is_empty() else action_id
	select(car, journey)
	if action == "pickup":
		if expected == "pickup" and action_id.is_empty() and not get_parent().item.is_empty():
			expected = "collect/%d"%get_parent().revision(journey)
		if not get_actions().any(func(a): return a.id == expected): return
		var rev := expected.get_slice("/",1).to_int()
		if expected.begins_with("collect/"):
			feedback = get_parent().collect(journey,rev)
		else:
			feedback = get_parent().leave(journey,expected.get_slice("/",2),rev)
		return
	if action != expected or get_actions().is_empty(): return
	match action:
		"local_story":
			var id := str(get_parent().get_meta("stop_id",""))
			if not id.is_empty() and journey.current_stop_id == id: journey.record_stop_visit(id)
			feedback = str(get_parent().get_meta("story",""))
		"visit_stop":
			var already_signed: bool = journey.signed_stop_id == stop_id
			var count: int = journey.record_stop_visit(stop_id)
			var place: String = car.road_world.graph.stop_name(stop_id)
			if already_signed:
				feedback = "%s. На этой странице ваша запись №%d." % [place, count]
			elif count == 1:
				feedback = "%s. Вы впервые расписались в книге путников." % place
			else:
				feedback = "%s. Вы нашли свою подпись и отметили возвращение. Визитов: %d." % [place, count]
		"npc":
			journey.begin_camp_conversation()
		"pump":
			journey.coins -= journey.PUMP_PRICE
			journey.fuel = minf(100, journey.fuel + 50)
		"buy":
			journey.coins -= journey.CAN_PRICE
			journey.held_fuel = journey.CAN_CAPACITY
			journey.record_camp_purchase()
		"open":
			car.trunk_open = true
			return
		"close":
			car.trunk_open = false
			return
		"store":
			journey.trunk_fuel = journey.held_fuel
			journey.held_fuel = 0
		"take":
			journey.held_fuel = journey.trunk_fuel
			journey.trunk_fuel = 0
		"pour":
			var amount := minf(100 - journey.fuel, journey.held_fuel)
			journey.fuel += amount
			journey.held_fuel -= amount
		"board":
			car.toggle_foot()
			return
		_: return
