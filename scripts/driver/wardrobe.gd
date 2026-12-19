extends RefCounted

const Icons := preload("res://scripts/items/icons.gd")
const SURFACES := {"torso":["Canvas","Yoke"],"legs":["Denim"],"feet":["Boot"]}
const BODY := [Vector3.ONE,Vector3(.92,.97,.94),Vector3(1.09,1,1.08),Vector3(.98,1.045,.98),Vector3(1.12,.97,1.14),Vector3(1.08,1.05,1.08)]
const FACE := [Vector3.ONE,Vector3(1.06,.96,1),Vector3(.95,1.05,.96),Vector3(1.1,1,1.09),Vector3(.96,.96,1),Vector3(1,1.08,1.02),Vector3(1.08,1.06,1),Vector3(.94,1,1.05)]
const SKIN := ["#e8ae81","#ecc49e","#cb8c66","#b47757","#915941","#694130"]
const HAIR := ["#503322","#272322","#7b5136","#b76434","#d3ae71","#9b9792"]

var _slots := {}
var _look := {}
var _clothes := {}
var _face := Vector3.ONE
var _body := Vector3.ONE

func update(actor, look: Dictionary, outfit: Dictionary) -> void:
	if _look == look and _clothes == outfit: return
	_look = look.duplicate()
	_clothes = outfit.duplicate(true)
	_body = BODY[posmod(int(look.get("body",0)),BODY.size())]
	_face = FACE[posmod(int(look.get("face",0)),FACE.size())]
	var colors := {
		"Skin": Color(SKIN[posmod(int(look.get("skin",0)),SKIN.size())]),
		"Hair": Color(HAIR[posmod(int(look.get("hair",0)),HAIR.size())])}
	for garment in SURFACES:
		if outfit.has(garment):
			for cloth in SURFACES[garment]:
				var trim: Color = outfit[garment].get("trim",Color.TRANSPARENT)
				colors[cloth] = trim if trim.a and cloth == "Yoke" else outfit[garment].color
	for mesh in actor.get_node("Mannequin").find_children("Driver*","MeshInstance3D",true,false):
		for index in mesh.mesh.get_surface_count():
			var base: Material = mesh.mesh.surface_get_material(index)
			var material := base.resource_name.get_slice(".",0)
			if not colors.has(material):
				mesh.set_surface_override_material(index,null)
				continue
			var copy := base.duplicate() as StandardMaterial3D
			copy.albedo_color = colors[material]
			mesh.set_surface_override_material(index,copy)
	for slot in _slots.values():
		for item in slot.get_children(): item.free()
	for key in outfit:
		var piece: Dictionary = outfit[key]
		var color: Color = piece.color
		var trim: Color = piece.get("trim",Color.TRANSPARENT)
		var point: Node3D
		var center := Vector3.ZERO
		match key:
			"head":
				point = _slot(actor,&"Head")
				_box(point,Vector3(0,.202,0),Vector3(.285,.084,.294),color)
				_box(point,Vector3(0,.161,-.145),Vector3(.26,.021,.18),trim if trim.a else color.darkened(.15))
				center = Vector3(0,.197,-.148)
			"face":
				point = _slot(actor,&"Neck")
				_box(point,Vector3(0,.025,0),Vector3(.287,.107,.285),color)
				_box(point,Vector3(-.052,-.08,-.143),Vector3(.09,.22,.038),trim if trim.a else color)
			"torso":
				point = _slot(actor,&"Chest")
				_box(point,Vector3(0,.022,0),Vector3(.439,.452,.31),color)
				_box(point,Vector3(0,.022,-.159),Vector3(.016,.44,.012),trim if trim.a else color.lightened(.23))
				center = Vector3(.105,.103,-.164)
			"back":
				point = _slot(actor,&"Chest")
				_box(point,Vector3(0,-.013,.231),Vector3(.392,.44,.229),color)
				_box(point,Vector3(0,.09,.358),Vector3(.37,.191,.056),trim if trim.a else color.darkened(.16))
				center = Vector3(0,.084,.392)
			"hands","feet","legs":
				for side in ["_L","_R"]:
					var bone := StringName(String({"hands":"Hand","feet":"Foot","legs":"Thigh"}[key])+side)
					point = _slot(actor,bone)
					if key == "hands":
						_box(point,Vector3(0,.06,0),Vector3(.097,.168,.104),color)
					elif key == "feet":
						_box(point,Vector3(0,.054,.03),Vector3(.162,.24,.14),color)
					else:
						_box(point,Vector3(0,.2,0),Vector3(.188,.36,.19),color)
					if trim.a:
						var width := .106 if key == "hands" else .171 if key == "feet" else .199
						_box(point,Vector3(0,.01,0),Vector3(width,.042,width),trim)
		if not point: continue
		var sign_z := 1 if key=="back" else -1
		for i in mini(6,piece.badges.size()):
			var badge := Sprite3D.new()
			badge.texture = Icons.badge(piece.badges[i])
			badge.pixel_size = .037/badge.texture.get_width()
			badge.position = center+Vector3((i%3-1)*.046,.021-floori(i/3.0)*.043,0)
			badge.rotation.y = 0 if sign_z==1 else PI
			point.add_child(badge)
	actor.seated_cached = false
	apply(actor)

func apply(actor) -> void:
	actor.skeleton.set_bone_pose_scale(actor.bones[&"Head"],_face)
	actor.get_node("Mannequin").scale = _body

func _slot(actor, bone: StringName) -> BoneAttachment3D:
	if _slots.has(bone): return _slots[bone]
	var slot := BoneAttachment3D.new()
	actor.skeleton.add_child(slot)
	slot.bone_name = bone
	_slots[bone] = slot
	return slot

func visible_to_owner(own_eyes: bool, seated: bool) -> void:
	for bone in [&"Head",&"Neck"]:
		if _slots.has(bone): _slots[bone].visible = not own_eyes
	if _slots.has(&"Chest"):
		for item in _slots[&"Chest"].get_children():
			if item.position.z > .19: item.visible = not seated

func _box(parent: Node3D, offset: Vector3, size: Vector3, tint: Color) -> void:
	var model := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = tint
	cloth.roughness = .92
	shape.material = cloth
	model.mesh = shape
	model.position = offset
	parent.add_child(model)
