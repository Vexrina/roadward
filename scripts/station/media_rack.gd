extends Node3D

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
const Prop := preload("res://scripts/station/loot_prop.gd")
var _signature := -1
var _formats := {}

func _ready() -> void:
	name = "MediaRack"
	position = Vector3(0.47, 1.035, -0.575)
	var tray := Prop.new()
	tray.box(Vector3.DOWN*0.035,Vector3(0.45,0.023,0.17),Prop.INK)
	for x in [-0.214,0,0.214]:
		tray.box(Vector3(x,0,0),Vector3(0.012,0.075,0.16),Prop.STEEL)
	add_child(tray)
	for format: String in ["disc","cassette"]:
		var model := Prop.new()
		model.scale = Vector3.ONE*0.64
		model.rotation.x = 0.36
		model.position = Vector3(-0.109 if format == "disc" else 0.109,0.0,0.026)
		model.build(format + "@0")
		_formats[format] = model
		model.hide()
		add_child(model)

func sync(trip) -> void:
	if _formats.is_empty(): return
	var signature: int = hash([trip.records, trip.found_items])
	if signature == _signature: return
	_signature = signature
	for model in _formats.values(): model.hide()
	for id: String in Memory.available(trip):
		var format := Catalog.base(id)
		if _formats.has(format): _formats[format].show()
