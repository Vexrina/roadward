extends StaticBody3D

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
const Prop := preload("res://scripts/station/loot_prop.gd")
const Target := preload("res://scripts/station/interaction_target.gd")
var key: String
var item: String
var record_index: int
var legacy_key: String
var tag: String
var _old_key: String
var _original: String
var _initialized := false
var _displayed := "unbuilt"
var _prop: Node3D

static func make_slot(site_id: String, slot_id: String, placement: String, context: Dictionary,
		old_item := "", discovery := "", fixed_item := ""):
	var object = new()
	object.key = "slot:%s:%s" % [site_id, slot_id]
	object.tag = placement
	if not old_item.is_empty():
		object._old_key = "loot:%s:%s" % [site_id, old_item]
		object.legacy_key = discovery
	object._original = fixed_item if not fixed_item.is_empty() else Catalog.roll(site_id, slot_id, placement, context)
	object._initialized = true
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.39,0.25,0.34) if object.depositable() else Vector3(0.30,0.23,0.27)
	collider.shape = shape
	object.add_child(collider)
	if object.depositable():
		# A shallow open sorting tray stays at the same target after a claim.
		var tray := Prop.new()
		tray.box(Vector3.DOWN*0.115, Vector3(0.42,0.026,0.37), Color("#645444"))
		for side in [-1,1]:
			tray.box(Vector3(0,-0.075,side*0.173),Vector3(0.42,0.08,0.028),Prop.STEEL)
			tray.box(Vector3(side*0.197,-0.075,0),Vector3(0.027,0.08,0.34),Prop.STEEL)
		object.add_child(tray)
	object.collision_mask = 0
	Target.attach(object, "pickup")
	object.add_to_group("roadward_pickups")
	object.sync(null)
	return object

func depositable() -> bool:
	return tag in ["exchange","crate","trunk"]

func revision(trip) -> int:
	return Memory.revision(trip, key)

func sync(trip) -> void:
	# Story sites built by earlier callers assign their four fields directly.
	if not _initialized:
		_original = item
		if Catalog.is_media(item) and not Catalog.valid_item(item):
			_original = "%s@%d" % [item, posmod(record_index, Catalog.RECORDS.size())]
		_initialized = true
	item = Memory.content(trip, key, _original, _old_key, legacy_key)
	visible = not item.is_empty() or depositable()
	collision_layer = 2 if visible else 0
	if tag.is_empty() or item == _displayed: return
	_displayed = item
	if is_instance_valid(_prop):
		remove_child(_prop)
		_prop.queue_free()
		_prop = null
	if not item.is_empty():
		_prop = Catalog.definition(item).scene.instantiate()
		_prop.model_id = item
		add_child(_prop)

func label(_trip) -> String:
	if not item.is_empty(): return Catalog.label(item)
	return tr({"exchange":"Ящик обмена","trunk":"Пустой багажник","crate":"Пустой ящик"}.get(tag, "Пусто"))

func collect(trip, expected_rev: int = -1) -> String:
	if trip == null: return ""
	sync(trip)
	var count := 2 if tag.is_empty() and _original == "scrap" else 1
	var result := Memory.take(trip, key, _original, _old_key, legacy_key, expected_rev, count)
	sync(trip)
	return result

func leave(trip, id: String, expected_rev: int = -1) -> String:
	if trip == null or not depositable(): return ""
	var result := Memory.leave(trip, key, _original, _old_key, legacy_key, expected_rev, id)
	sync(trip)
	return result
