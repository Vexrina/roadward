extends "res://scripts/station/interaction_target.gd"
## One collision body per story object. Both local interface and RPC use
## request(), so neither the waybill nor a dialogue button can finish a trip.
const North := preload("res://scripts/story/northern_route.gd")
const LABELS := {
	"book":"Синяя книга путников", "lamp":"Реле сигнальной лампы",
	"supply":"Ящик с запчастями", "wheel":"Пульт Северного Фонаря",
	"case":"Ящик дяди", "depot":"Дальняя почта"
}

var number := -1
var place := ""

func _ready() -> void:
	if visible: super._ready()

func set_available(active: bool) -> void:
	# The desk remains solid before the box is put on it. A direct ray
	# checks group membership, so hiding the label alone is insufficient.
	visible = active
	if not is_inside_tree() or active==is_in_group("roadward_interactable"): return
	if active: add_to_group("roadward_interactable")
	else: remove_from_group("roadward_interactable")

func setup(address: int, role: String) -> void:
	name = "InteractionTarget"
	kind = "north"
	number = address
	place = role

func _person(state: Dictionary) -> String:
	if number==North.Book.BEACON:
		return North.successor(state) if state.get("ending")=="relay" else tr("Миля")
	return tr(North.Book.SIGNALS[North.Book.POSTS.find(number)].person)

func interaction_title(ctx: Dictionary) -> String:
	if place=="person": return _person(ctx.journey.north)
	if place=="work": return tr(North.Book.SIGNALS[North.Book.POSTS.find(number)].work_at)
	return tr(LABELS.get(place,"Северная почта"))

func action_for(_ctx: Dictionary) -> String:
	return "north/open"

func interaction_prompt(ctx: Dictionary = {}) -> String:
	return interaction_title(ctx) if ctx.has("journey") else tr("Северная почта")

func get_actions(ctx: Dictionary = {}) -> Array:
	var verb := tr("Заговорить") if place=="person" else tr("Осмотреть")
	return [{"id":"north/open","label":verb+" · "+interaction_prompt(ctx),"icon":"✎" if place=="book" else "◇"}]

func request(ctx: Dictionary, id: String) -> Dictionary:
	if not id.begins_with("north/") or not ctx.get("authority",false) or not is_visible_in_tree() or is_queued_for_deletion(): return {}
	var car = ctx.car
	if not is_instance_valid(car) or car.passenger_view or (not car.on_foot and not ctx.passenger): return {}
	var world = car.road_world
	if not is_instance_valid(world) or world.trip!=ctx.journey or not world.is_ancestor_of(self): return {}
	var offset: Vector3 = world.station_transform(number).affine_inverse()*global_position
	if not offset.is_finite() or offset.x<6 or offset.x>32 or absf(offset.z)>29: return {}
	var eye: Vector3 = ctx.position+Vector3.UP*1.52
	if not eye.is_finite() or eye.distance_to(global_position)>3.85: return {}
	var result := North.perform(ctx.journey,number,place,id.trim_prefix("north/"),ctx.position)
	if result.is_empty(): return {}
	return {"note":result}

func interact(ctx: Dictionary, action_id: String) -> String:
	return request(ctx,action_id).get("note","")
