extends Node3D

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Person := preload("res://scenes/driver/driver.tscn")
var riders := {}
var seat := 0
var _driver_tag: Label3D
var _members := {}
var _tags: Array[Label3D] = []
var _config: Resource

var hands: Array[Node3D] = []
var can_side := 0
var _heavy := ""

func set_hands(items: Array) -> void:
	for model in hands: model.free()
	hands.clear()
	can_side = 0
	_heavy = ""
	for id: String in items:
		var item := Catalog.definition(id)
		if not item or not item.scene: continue
		var model: Node3D = item.scene.instantiate()
		if "heavy" in item.tags: _heavy = id
		if "can" in item.tags: can_side = 1 if hands.is_empty() else -1
		model.hide()
		add_child(model)
		hands.append(model)

func align_hands(driver) -> void:
	for index in hands.size():
		var model := hands[index]
		var first_frame := not model.visible
		model.visible = driver.was_walking and driver.held_item==_heavy
		if not model.visible: continue
		var side := 1 if index==0 else -1
		model.global_transform = driver.load_pose(side,side==can_side)
		if first_frame: model.reset_physics_interpolation()

func _tag(actor: Node3D, title: String) -> Label3D:
	var tag := Label3D.new()
	tag.text = title
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = Color("#fff3d3")
	tag.pixel_size = .003
	tag.font_size = 34
	tag.position.y = 2.26
	tag.visibility_range_end = 24
	tag.no_depth_test = true
	actor.add_child(tag)
	return tag

func sync(car, members: Dictionary, local_id: int) -> void:
	if car.config == _config and members == _members: return
	_config = car.config
	_members = members.duplicate(true)
	_tags.clear()
	if _driver_tag:
		_driver_tag.free()
		_driver_tag = null
	for rider in riders.values(): rider.free()
	riders.clear()
	seat = 0
	for peer: int in members:
		var entry: Dictionary = members[peer]
		if peer==1:
			if local_id!=1:
				_driver_tag = _tag(car.driver,entry.title)
				car.driver.dress(entry.look,entry.get("outfit",{}))
			continue
		var index: int = entry.seat
		if index<0 or index>=car.config.passenger_seats.size(): continue
		var actor = Person.instantiate()
		add_child(actor)
		actor.top_level = false
		actor.position = car.config.passenger_seats[index]
		actor.scale = Vector3.ONE*.91
		actor.dress(entry.look,entry.get("outfit",{}))
		actor.sit_passenger()
		riders[index] = actor
		if peer==local_id: seat = index
		else: _tags.append(_tag(actor,entry.title))

func eye_offset(car) -> Vector3:
	var inside: bool = car.cockpit and not car.on_foot
	if _driver_tag: _driver_tag.visible = not inside
	for index: int in riders:
		riders[index].visible = not (inside and car.passenger_view and index==seat)
	for tag in _tags: tag.visible = not inside
	if not car.passenger_view: return Vector3.ZERO
	return car.config.passenger_seats[seat] - car.config.driver_seat
