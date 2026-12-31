extends RefCounted

const Icons := preload("res://scripts/items/icons.gd")
const Appearance := preload("res://scripts/driver/appearance.gd")
const Portrait := preload("res://scripts/driver/portrait.gd")
const SURFACES := {"torso":["Canvas","Yoke","Pocket"],"legs":["Denim"],"feet":["Boot"],"face":["Kerchief"]}
const HIP_Y := .92
static var _neck: ArrayMesh
var _slots := {}
var _look := {}
var _source := {}
var _clothes := {}
var _face := Vector3.ONE
var _body := Vector3.ONE
var fitted := Vector3.ONE
var portrait: MeshInstance3D

func update(actor, look: Dictionary, outfit: Dictionary) -> void:
	if portrait and _source == look and _clothes == outfit: return
	if actor._hand_fade > 0.0: actor._fade_hands(0.0)
	var refresh_head: bool = not portrait or _source != look or _clothes.get("head") != outfit.get("head")
	_source = look.duplicate()
	_look = Appearance.normalize(look)
	_clothes = outfit.duplicate(true)
	_body = Appearance.proportions(_look)
	_face = Appearance.FACE[_look.face]
	if refresh_head: _fit_head(actor,outfit)
	var jacket := Appearance.color(_look,"jacket")
	var skin := Appearance.color(_look,"skin")
	var colors := {"Skin":skin,"Cheek":skin.lerp(Color("#bb6047"),.11),
		"Canvas":jacket,"Yoke":jacket.darkened(.29),"Pocket":jacket.lightened(.11)}
	for garment in SURFACES:
		if outfit.has(garment):
			for cloth in SURFACES[garment]:
				var trim: Color = outfit[garment].get("trim",Color.TRANSPARENT)
				colors[cloth] = trim if trim.a and cloth == "Yoke" else outfit[garment].color
				if cloth == "Pocket": colors[cloth] = colors[cloth].lightened(.11)
	for model in actor._body_meshes + [actor.heads[0]]:
		for index in model.mesh.get_surface_count():
			var base := model.mesh.surface_get_material(index) as StandardMaterial3D
			var material := base.resource_name.get_slice(".",0)
			if not colors.has(material):
				model.set_surface_override_material(index,null)
				continue
			var copy := base.duplicate() as StandardMaterial3D
			copy.albedo_color = colors[material]
			# The body contains only palms and fingers. Leave the neck alone.
			if outfit.has("hands") and model != actor.heads[0] and material in ["Skin","Cheek"]:
				copy.albedo_color = outfit.hands.color
			model.set_surface_override_material(index,copy)
	for slot in _slots.values():
		for item in slot.get_children(): item.free()
	for key in outfit: _dress_piece(actor,key,outfit[key])
	actor.seated_cached = false
	apply(actor)

func _fit_head(actor, outfit: Dictionary) -> void:
	if not portrait:
		# Keep the GLB's skinned neck and kerchief, replacing only the rigid
		# facial geometry. Never mutate the mesh shared by other people.
		var old: MeshInstance3D = actor.heads[0]
		if not _neck:
			_neck = ArrayMesh.new()
			for i in old.mesh.get_surface_count():
				var material := old.mesh.surface_get_material(i)
				if material.resource_name.get_slice(".",0) not in ["Skin","Kerchief"]: continue
				var data := old.mesh.surface_get_arrays(i)
				var above_neck := false
				for vertex: Vector3 in data[Mesh.ARRAY_VERTEX]:
					if vertex.y > 1.55:
						above_neck = true
						break
				if above_neck: continue
				if material.resource_name.get_slice(".",0) == "Skin":
					var neck: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
					for j in neck.size():
						var taper := 1.0-.23*smoothstep(1.46,1.53,neck[j].y)
						neck[j] *= Vector3(taper,1.0,taper)
					data[Mesh.ARRAY_VERTEX] = neck
				_neck.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
				_neck.surface_set_material(_neck.get_surface_count()-1,material)
		old.mesh = _neck
		var joint := BoneAttachment3D.new()
		joint.name = "FaceAnchor"
		actor.skeleton.add_child(joint)
		joint.bone_name = &"Head"
		portrait = MeshInstance3D.new()
		portrait.name = "PortraitMesh"
		joint.add_child(portrait)
		actor.heads.append(portrait)
	var hat := Appearance.color(_look,"jacket") if _look.cap else Color.TRANSPARENT
	var visor := hat.darkened(.35)
	if outfit.has("head"):
		hat = outfit.head.color
		visor = outfit.head.get("trim",Color.TRANSPARENT)
		if not visor.a: visor = hat.darkened(.3)
	portrait.mesh = Portrait.new().build(_look,hat,visor)

func _dress_piece(actor, key: String, piece: Dictionary) -> void:
	# Jackets, gloves, trousers and boots follow the rigged fabric surfaces.
	# Only independent layers and badges need separate bone attachments.
	var color: Color = piece.color
	var trim: Color = piece.get("trim",Color.TRANSPARENT)
	var point: Node3D
	var center := Vector3.ZERO
	match key:
		"head":
			point = _slot(actor,&"Head")
			center = Vector3(0,.177,-.117)
		"face":
			point = _slot(actor,&"Neck")
			center = Vector3(0,-.015,-.10)
		"torso":
			point = _slot(actor,&"Chest")
			center = Vector3(.093,.069,-.138)
		"back":
			point = _slot(actor,&"Chest")
			_box(point,Vector3(0,-.013,.231),Vector3(.392,.44,.229),color)
			_box(point,Vector3(0,.09,.358),Vector3(.37,.191,.056),trim if trim.a else color.darkened(.16))
			center = Vector3(0,.084,.392)
		"hands","feet","legs":
			for side in ["_L","_R"]:
				var bone := StringName(String({"hands":"Hand","feet":"Foot","legs":"Thigh"}[key])+side)
				point = _slot(actor,bone)
				if trim.a:
					var width := .106 if key == "hands" else .171 if key == "feet" else .199
					_box(point,Vector3(0,.01,0),Vector3(width,.042,width),trim)
			center = Vector3(0,.08,-.10)
	if not point: return
	var sign_z := 1 if key=="back" else -1
	var badges: Array = piece.get("badges",[])
	for i in mini(6,badges.size()):
		var badge := Sprite3D.new()
		badge.texture = Icons.badge(badges[i])
		badge.pixel_size = .037/badge.texture.get_width()
		badge.position = center+Vector3((i%3-1)*.046,.021-floori(i/3.0)*.043,0)
		badge.rotation.y = 0 if sign_z==1 else PI
		point.add_child(badge)

func apply(actor, seated := 0.0) -> void:
	# Centre the seated body at the pelvis while fitting tall travellers under
	# the roof. Interpolate through the doorway without moving the actor root.
	var clearance := 1.024 if actor.config.roof_height <= 1.85 else 1.095
	var seated_size := _body.clamp(Vector3(.90,.93,.91),Vector3(1.15,clearance,1.13))
	fitted = _body.lerp(seated_size,seated)
	var mannequin: Node3D = actor.get_node("Mannequin")
	mannequin.scale = fitted
	mannequin.position.y = HIP_Y*(1.0-fitted.y)*seated
	# A wider coat should not stretch the ears or pull the eyes apart.
	var factor := Vector3.ONE.lerp(fitted,.32)
	actor.skeleton.set_bone_pose_scale(actor.bones[&"Head"],_face*factor/fitted)

func local_point(point: Vector3, seated: float) -> Vector3:
	return point*fitted + Vector3.UP*HIP_Y*(1.0-fitted.y)*seated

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

func fade_gloves(fade: float) -> void:
	for bone in [&"Hand_L", &"Hand_R"]:
		if _slots.has(bone):
			for part in _slots[bone].get_children():
				if part is MeshInstance3D:
					var material := part.mesh.material as StandardMaterial3D
					material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if fade > 0 else BaseMaterial3D.TRANSPARENCY_DISABLED
					material.albedo_color.a = 1.0-fade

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
