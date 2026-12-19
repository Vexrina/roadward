extends Node3D

const TITLES := {
	"npc":"Радистка Нина", "fire":"Костёр", "bed":"Кровать", "chair":"Скамья",
	"tent":"Палатка со спальником", "pump":"Колонка", "buy":"Касса",
	"open":"Багажник", "close":"Крышка багажника", "store":"Багажник",
	"take":"Канистра", "pour":"Машина", "board":"Машина", "van":"Фургон",
}
const VERBS := {
	"npc":"Поговорить", "traveler":"Поговорить", "local_story":"Прочитать", "encounter":"Осмотреться",
	"fire":"Устроиться на ночлег", "bed":"Устроиться на ночлег", "chair":"Прилечь",
	"tent":"Устроиться на ночлег", "pump":"Заправить до +50% за 3 монеты",
	"buy":"Купить канистру на 25% бака за 4 монеты", "open":"Открыть", "close":"Закрыть",
	"store":"Положить канистру", "take":"Достать канистру", "pour":"Долить бензин из канистры",
	"board":"Сесть", "van":"Лечь в фургоне",
}
const PROMPTS := {
	"poor_pump":"Колонка · не хватает монет (нужно 3)",
	"far":"Колонка · подъедьте ближе (3 монеты за заправку)",
	"full":"Колонка · бак полон", "full_can":"Бак полон · канистра в руках",
	"poor_counter":"Касса · не хватает монет (нужно 4)",
	"occupied":"Касса · у вас уже есть канистра",
}

const Memory = preload("res://scripts/station/stop_memory.gd")
const Catalog = preload("res://scripts/station/loot_catalog.gd")
const Act = preload("res://scripts/prival/prival_act.gd")

var kind := ""
var stop_id: String:
	get: return str(get_parent().get_meta("stop_id",""))
const HOSE_LENGTH := 7.5

func road_story(chapter: int, journey) -> String:
	if get_parent().has_meta("resident_story"): return str(get_parent().get_meta("resident_story"))
	if journey.endless:
		return tr("Если увидишь дым у дороги, загляни к костру. Там всегда найдётся место.")
	match chapter:
		0: return tr("Письма теперь везут попутками. Эту сумку мне вчера передал водитель у колонки.")
		1: return tr("Прислушивайся к мотору. На трассе ремень меняют у обочины, а в мастерской хотя бы руки можно согреть.")
		2: return tr("Я снимаю окна по дороге домой. Видишь тёплый свет и сразу вспоминаешь, кто там живёт.")
		3: return tr("У костра гитара быстро остывает. Первую песню обычно играю, пока чайник закипает.")
		4: return tr("Лучше всего слышно после заката. Записываю позывные карандашом, даже когда узнаю голос.")
	return tr("В Северном Фонаре всегда спрашивают, кого ты встретил по дороге.")

static func attach(object: Node3D, kind_name: String):
	var component = object.get_node_or_null("InteractionTarget")
	if component == null:
		component = new()
		component.name = "InteractionTarget"
		object.add_child(component)
	component.kind = kind_name
	return component

func action_for(ctx: Dictionary) -> String:
	var car = ctx.car
	var journey = ctx.journey
	var action := kind
	match kind:
		"van":
			if not car.bed_available(): return ""
		"visit_stop", "encounter":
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
			if journey.inventory.can_at("hand") or journey.inventory.free_hand_slots()<(2 if journey.vehicle_config.tank_liters>40 else 1):
				action = "occupied"

	return action

func _ready() -> void:
	add_to_group("roadward_interactable")

func interaction_title(ctx: Dictionary) -> String:
	var journey = ctx.journey
	if kind.begins_with("cargo_"):
		var place := kind.trim_prefix("cargo_")
		return tr(journey.inventory.PLACES.get(place,place))
	match kind:
		"local_story": return str(get_parent().get_meta("title",tr("Местная история")))
		"pickup": return tr("Пустой контейнер") if get_parent().item.is_empty() else get_parent().label(journey)
		"encounter":
			if journey.RoadLife.abandoned_van(journey): return tr("Брошенный фургон")
			return tr(ctx.car.road_world.graph.stop_name(stop_id))
		"visit_stop":
			if journey.signed_stop_id!=stop_id and journey.stop_visits.has(stop_id): return tr("Знакомая остановка")
			return tr("Книга путников")
		"traveler":
			if Act.waybill_pending(journey):
				if journey.at_stop() and journey.stop_number()==1: return tr("Дежурный почты")
			elif (journey.prival_act.is_empty() or journey.prival_act.cargo) and not journey.endless and journey.chapter < journey.PEOPLE.size():
				return tr(journey.PEOPLE[journey.chapter])
			return str(get_parent().get_meta("resident_name",tr("Путник")))
		"counter": return tr("Касса")
		"full_can": return tr("Машина")
	return tr(TITLES[kind]) if TITLES.has(kind) else ""

func _verb(action: String, journey) -> String:
	if action == "visit_stop":
		if journey.signed_stop_id == stop_id: return tr("Перечитать свою запись")
		if journey.stop_visits.has(stop_id): return tr("Вписать дату возвращения")
		return tr("Оставить первую запись")
	if action == "pickup":
		return tr("Оставить вещь") if get_parent().item.is_empty() else tr("Подобрать")
	return tr(VERBS[action]) if VERBS.has(action) else ""

func interaction_prompt(ctx: Dictionary = {}) -> String:
	var action := action_for(ctx)
	if PROMPTS.has(action): return tr(PROMPTS[action])
	var verb := _verb(action,ctx.journey)
	if verb.is_empty(): return ""
	return interaction_title(ctx) + " · " + verb

const ICONS := {
	"npc":"☏", "traveler":"☏", "fire":"☀", "pump":"◈", "buy":"¤",
	"bed":"☀", "chair":"☀", "tent":"☀",
	"open":"↥", "close":"↧", "store":"↓", "take":"↑", "pour":"◉", "board":"↪",
	"local_story":"✎", "pickup":"＋", "visit_stop":"✎", "encounter":"◇"
}

func get_actions(ctx: Dictionary = {}) -> Array:
	var action := action_for(ctx)
	var journey = ctx.journey
	var options := _primary(action,ctx)
	if action in ["occupied","poor_counter","poor_pump","full"]:
		options.append({"id":"inspect","label":interaction_prompt(ctx),"icon":"◇"})
	if action not in ["far",""] and (kind in ["fire","stove","pump","counter","store","take","open","close","board","pour","workbench","encounter","supplies"] or kind.begins_with("cargo_")):
		var additional: Array = journey.item_options(kind)
		if action == "pour" and additional.any(func(item): return item.id.begins_with("kit/pour/")): options.clear()
		options.append_array(additional)
	return options

func _primary(action: String,ctx: Dictionary) -> Array:
	var journey = ctx.journey
	if action == "van": return [{"id":"sleep/van","label":_verb(action,journey),"icon":"☀"}]
	if not ICONS.has(action): return []
	if action == "fire":
		if journey.inventory.carrying_fuel():
			return [{"id":"inspect","label":tr("Уберите канистру подальше от костра"),"icon":ICONS.fire}]
		return [{"id":"sleep/ground","label":tr("Лечь у костра"),"icon":ICONS.fire}]
	if action in ["bed","chair","tent"]:
		return [{"id":"sleep/"+action,"label":tr("Устроиться на ночлег"),"icon":ICONS[action]}]
	if action == "pickup":
		var slot = get_parent()
		if not slot.is_visible_in_tree(): return []
		var rev: int = slot.revision(journey)
		if not slot.item.is_empty():
			return [{"id":"collect/%d"%rev, "label":tr("Подобрать · %s") % slot.label(journey), "icon":"＋"}]
		var choices := []
		if slot.depositable():
			for item_id: String in Memory.available(journey):
				choices.append({"id":"leave/%d/%s"%[rev,item_id], "label":tr("Оставить · %s") % Catalog.label(item_id), "icon":"↓"})
		return choices
	var primary := {"id":action, "label":_verb(action,journey), "icon":ICONS[action]}
	if action == "pour": primary.hold_time = minf(journey.held_fuel,100-journey.fuel)*journey.vehicle_config.tank_liters/100.0
	return [primary]

func interact(ctx: Dictionary, action_id: String) -> String:
	var car = ctx.car
	var journey = ctx.journey
	if ctx.get("passenger",false) or not is_instance_valid(car) or journey == null: return ""
	if not get_actions(ctx).any(func(a): return a.id == action_id): return ""
	var action := action_for(ctx)
	if action == "pickup":
		var rev := action_id.get_slice("/",1).to_int()
		if rev<0: return ""
		if action_id.begins_with("collect/"): return get_parent().collect(journey,rev)
		return get_parent().leave(journey,action_id.get_slice("/",2),rev)
	if action != action_id:
		if journey.perform_field_action(kind,action_id): return journey.item_feedback
		return ""
	var feedback := ""
	match action:
		"local_story":
			var id := str(get_parent().get_meta("stop_id",""))
			if not id.is_empty() and journey.current_stop_id == id: journey.record_stop_visit(id)
			feedback = str(get_parent().get_meta("story",""))
		"visit_stop":
			var already_signed: bool = journey.signed_stop_id == stop_id
			var count: int = journey.record_stop_visit(stop_id)
			var place := tr(car.road_world.graph.stop_name(stop_id))
			if already_signed:
				feedback = tr("%s. На этой странице ваша запись №%d.") % [place, count]
			elif count == 1:
				feedback = tr("%s. Вы впервые расписались в книге путников.") % place
			else:
				feedback = tr("%s. Вы нашли свою подпись и отметили возвращение. Визитов: %d.") % [place, count]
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
			return ""
		"close":
			car.trunk_open = false
			return ""
		"store":
			journey.move_can("trunk")
		"take":
			journey.move_can("hand")
		"pour":
			var amount := minf(100 - journey.fuel, journey.held_fuel)
			journey.fuel += amount
			var can = journey.inventory.can_at("hand")
			can.liters = maxf(0,can.liters-amount*journey.vehicle_config.tank_liters/100)
			journey.inventory.revision += 1
		"board":
			car.toggle_foot()
			return ""
		_: return ""
	return feedback
