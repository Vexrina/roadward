extends Node3D

const PROMPTS := {
	"npc":"Радистка Нина · E — поговорить", "fire":"Костёр · E — отдохнуть 4 часа",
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

var action := ""
var kind := ""
var car
var journey
const HOSE_LENGTH := 7.5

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
	return PROMPTS.get(action, "")

func interact() -> void:
	match action:
		"fire":
			journey.act("rest")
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
