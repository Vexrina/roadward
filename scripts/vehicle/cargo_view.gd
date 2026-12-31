extends Node3D

const Target = preload("res://scripts/station/interaction_target.gd")
const Cabinet = preload("res://scenes/vehicle/cabinet.tscn")
const Parts = preload("res://scripts/station/loot_prop.gd")
var markers: Array[StaticBody3D] = []
var cargo := Node3D.new()
var trunk := Node3D.new()
var held := Node3D.new()
var ghost: Node3D
var carried_can: Node3D
var can_rest := Transform3D.IDENTITY
var cargo_can: Node3D
var _config: Resource
var _hand
var _inventory
var _models := {}
var _racks := {}
var _revision := -1
var _trunk_count := 0
var _walking := false
var _open := false

func _ready() -> void:
	add_child(cargo)
	trunk.hide()
	cargo.add_child(trunk)

func configure(config: Resource, camera: Camera3D) -> void:
	if not held.is_inside_tree(): camera.add_child(held)
	for marker in markers: marker.free()
	markers.clear()
	for rack in _racks.values(): rack.free()
	_racks.clear()
	_walking = false
	_open = false
	_config = config
	_revision = -1
	for place: String in config.cargo_points:
		var point: Vector3 = config.cargo_points[place]
		match place:
			"trunk":
				point.x -= .36
				point.z = config.hull_size.z*.5 + .09
			"toolbox","rear": point.z = config.hull_size.z*.5 + .09
			"shelf","cabin","fridge","cabinet": point.x = config.hull_size.x*.5 + .07
			"roof": point.x = -config.hull_size.x*.5
		_target(point,"cargo_"+place)
		if config.bicycle_mounts.has(place): _rack(place,config.bicycle_mounts[place])
	if config.has_bed: _target(config.bed+Vector3(-.47,.27,0),"van")
	if config.has_stove: _target(config.stove+Vector3(.46,.19,0),"stove")

func _rack(place: String, mount: Transform3D) -> void:
	var rail := Parts.new()
	add_child(rail)
	rail.transform = mount
	var direction := 1.0 if place == "side" else -1.0
	rail.box(Vector3(0,-.52,0),Vector3(1.46,.047,.124),Parts.STEEL)
	for x in [-.5,.5]:
		rail.box(Vector3(x,-.52,direction*.18),Vector3(.068,.056,.42),Parts.INK)
		rail.box(Vector3(x,-.49,-direction*.063),Vector3(.29,.084,.02),Parts.RED)
	rail.hide()
	_racks[place] = rail

func _target(point: Vector3, kind: String) -> void:
	var body := StaticBody3D.new()
	body.name = kind
	body.position = point
	body.collision_layer = 0
	body.collision_mask = 0
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(.3,.26,.29)
	collider.shape = box
	body.add_child(collider)
	if kind == "cargo_cabinet": body.add_child(Cabinet.instantiate())
	Target.attach(body,kind)
	add_child(body)
	markers.append(body)

func display(inventory, walking: bool, camera: Camera3D, trunk_open: bool, lid_clear := true) -> void:
	# Cargo targets are immediately usable. Show the tray contents only
	# when the visible lid has finished moving out of the way.
	trunk.visible = trunk_open and lid_clear
	if _walking != walking or _open != trunk_open:
		for marker in markers:
			var active := walking and (marker.name != &"cargo_trunk" or trunk_open)
			marker.collision_layer = 2 if active else 0
		_walking = walking
		_open = trunk_open
	held.visible = walking
	if _inventory != inventory or inventory.revision != _revision:
		_inventory = inventory
		_revision = inventory.revision
		_update_items()
	if ghost:
		ghost.visible = false
		if not walking or not _models[_hand].visible: return
		var forward := -camera.global_basis.z
		var best := cos(deg_to_rad(20))
		for marker in markers:
			if not marker.collision_layer: continue
			var place := String(marker.name).trim_prefix("cargo_")
			if place=="trunk" and not trunk.visible: continue
			if not _config.cargo_points.has(place): continue
			var offset := marker.global_position-camera.global_position
			var alignment := offset.normalized().dot(forward)
			if offset.length_squared() > 10 or alignment < best: continue
			if not inventory.fits(_hand,place): continue
			best = alignment
			ghost.transform = inventory.cargo_transform(_hand,place)
			if place=="trunk" and _config.trunk_shelf_y>0:
				_place_on_shelf(ghost,_trunk_count)
			ghost.visible = true

func _place_on_shelf(model: Node3D, index: int) -> void:
	# Loot origins vary, from a bottle's centre to the foot of a pack.
	# Cache the distance to the base for the moving placement preview too.
	if not model.has_meta("shelf_offset"):
		var offset := 0.0
		for part in model.get_children():
			if part is MeshInstance3D and part.name!=&"CargoBelt":
				var bounds: AABB = part.transform*part.get_aabb()
				offset = maxf(offset,-bounds.position.y)
		model.set_meta("shelf_offset",offset)
	# Fill from the centre out, then use the second row behind the first.
	const COLUMNS := [0.0,.27,-.27,.51,-.51]
	var row := floori(float(index)/COLUMNS.size())
	model.position.x += COLUMNS[index%COLUMNS.size()]
	model.position.z -= .04 + .25*(row%2)
	model.position.y = _config.trunk_shelf_y + model.get_meta("shelf_offset") + floori(row*.5)*.16

func _update_items() -> void:
	var previous := _models
	var previous_hand = _hand
	_models = {}
	carried_can = null
	cargo_can = null
	_hand = null
	var counts := {}
	for rack in _racks.values(): rack.hide()
	for stack in _inventory.stacks:
		if stack.place == "cabinet": continue
		var hand: bool = stack.place == "hand"
		if not hand and not _config.cargo_points.has(stack.place): continue
		if not stack.def.scene: continue
		var parent := held if hand else trunk if stack.place=="trunk" else cargo
		var model: Node3D = previous.get(stack)
		if model:
			previous.erase(stack)
			if model.get_parent()!=parent: model.reparent(parent,false)
		else:
			model = stack.def.scene.instantiate()
			parent.add_child(model)
		_models[stack] = model
		var index: int = counts.get(stack.place,0)
		counts[stack.place] = index+1
		var strap := model.get_node_or_null("CargoBelt")
		if strap: strap.visible = stack.secured
		elif stack.secured: _belt(model,stack.id == "bicycle")
		if hand:
			model.transform = Transform3D(Basis.IDENTITY,Vector3(.33 if index == 0 else -.33,-.33,-.67))
			if stack.canister():
				carried_can = model
				can_rest = model.transform
			if stack.id == "bicycle": model.position = Vector3(0,-.59,-.98)
			if not _hand: _hand = stack
			continue
		model.transform = _inventory.cargo_transform(stack,stack.place)
		if stack.id == "bicycle": _racks[stack.place].show()
		if stack.canister() and stack.place == "trunk":
			cargo_can = model
		if stack.place=="trunk" and _config.trunk_shelf_y>0:
			_place_on_shelf(model,index)
			model.position += Vector3(stack.offset.x,maxf(0,stack.offset.y),stack.offset.z)
		else:
			model.position += stack.offset
			if stack.canister() and stack.place=="trunk": model.position.y += .14
			model.position += Vector3((index%3)*.18, floori(index/3.0)*.16,0)
	_trunk_count = counts.get("trunk",0)
	for removed in previous.values(): removed.free()
	if _hand == previous_hand: return
	if ghost: ghost.free()
	ghost = null
	if not _hand: return
	ghost = _hand.def.scene.instantiate()
	cargo.add_child(ghost)
	var tint := StandardMaterial3D.new()
	tint.albedo_color = Color(.47,1.0,.73,.45)
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.no_depth_test = true
	for mesh in ghost.find_children("*","MeshInstance3D",true,false): mesh.material_override = tint

func _belt(model: Node3D, bicycle: bool) -> void:
	var strap := MeshInstance3D.new()
	strap.name = "CargoBelt"
	var belt := BoxMesh.new()
	belt.size = Vector3(.043,.58,.13) if bicycle else Vector3(.033,.32,.21)
	var fabric := StandardMaterial3D.new()
	fabric.albedo_color = Color("#805032")
	belt.material = fabric
	strap.mesh = belt
	strap.position = Vector3(-.11,.013,0) if bicycle else Vector3.UP*.12
	model.add_child(strap)
