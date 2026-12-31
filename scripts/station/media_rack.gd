extends Node3D

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
const Prop := preload("res://scripts/station/loot_prop.gd")
var _signature := -1
var _formats := {}
var _mounted := {}
const Icons := preload("res://scripts/items/icons.gd")

func _ready() -> void:
	name = "MediaRack"
	var tray := Prop.new()
	tray.box(Vector3.DOWN*.035,Vector3(.45,.023,.17),Prop.INK)
	for x in [-.214,0,.214]:
		tray.box(Vector3(x,0,0),Vector3(.012,.075,.16),Prop.STEEL)
	add_child(tray)
	for format: String in ["disc","cassette"]:
		var group := Node3D.new()
		group.name = format
		_formats[format] = group
		group.hide()
		add_child(group)

static func collection(trip) -> Dictionary:
	var media := {}
	for id: String in Memory.available(trip):
		if Catalog.is_media(id): media[id] = true
	for stack in trip.inventory.stacks:
		if stack.place in ["shelf","cabin","cabinet"] and Catalog.is_media(stack.id):
			media[stack.id] = true
	return media

func sync(trip) -> void:
	if _formats.is_empty(): return
	var signature := hash([trip.records, trip.inventory.revision,trip.music])
	if signature == _signature: return
	_signature = signature
	var held := collection(trip)
	for id: String in _mounted.keys():
		if not held.has(id):
			_mounted[id].free()
			_mounted.erase(id)
	var count := {"disc":0,"cassette":0}
	for id: String in held:
		var format := Catalog.base(id)
		if not _formats.has(format): continue
		var track := id.get_slice("@",1).to_int()
		var current: bool = trip.music == Catalog.RECORDS[track]
		if not _mounted.has(id):
			var model := Prop.new()
			model.build(id)
			var art := Sprite3D.new()
			art.texture = Icons.record(track)
			art.pixel_size = .00187 if format == "disc" else .00133
			art.position = Vector3(0,.044,0)
			art.rotation.x = -PI*.5
			model.add_child(art)
			_formats[format].add_child(model)
			_mounted[id] = model
		var slot: int = count[format]
		var case: Node3D = _mounted[id]
		case.scale = Vector3(.43,.15,.43)
		case.rotation = Vector3(.24,0,-PI*.5)
		case.position = Vector3((-.198 if format == "disc" else .018)+slot*.0072,.061 if current else .033,.05 if current else 0)
		count[format] += 1
	for format: String in count:
		_formats[format].visible = count[format] > 0
