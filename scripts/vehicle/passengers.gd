extends Node3D

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Person := preload("res://scenes/driver/driver.tscn")
const Appearance := preload("res://scripts/driver/appearance.gd")
const Service := preload("res://scripts/items/vehicle_service.gd")
var riders := {}
var seat := 0
var _driver_tag: Label3D
var _members := {}
var _tags := {}
var _occupied: Array[Rect2] = []
var _peers := {}
var _feet := {}
var _walking_targets := {}
var _config: Resource
var _local_id := 0

var hands: Array[Node3D] = []
var can_side := 0
var _heavy := ""
var driver_wheel_verb := ""

func set_hands(items: Array) -> void:
	for model in hands: model.free()
	hands.clear()
	can_side = 0
	_heavy = ""
	# A player joining mid-repair also receives the driver's held items.
	driver_wheel_verb = ""
	for id: String in items:
		var item := Catalog.definition(id)
		if not item or not item.scene: continue
		if driver_wheel_verb.is_empty(): driver_wheel_verb = Service.WHEEL_TOOLS.get(id,"")
		var model: Node3D = item.scene.instantiate()
		if "heavy" in item.tags: _heavy = id
		if "can" in item.tags: can_side = 1 if hands.is_empty() else -1
		model.hide()
		add_child(model)
		hands.append(model)

func align_hands(driver) -> void:
	var replacement: String = driver.wheel_tool.item
	for index in hands.size():
		var model := hands[index]
		var first_frame := not model.visible
		var replaced: bool = not replacement.is_empty() and model.get("model_id")==replacement
		if replaced: replacement = ""
		if driver.has_node("SiphonView"): replaced = true
		model.visible = driver.was_walking and driver.held_item==_heavy and not replaced
		if not model.visible: continue
		var side := 1 if index==0 else -1
		model.global_transform = driver.load_pose(side,side==can_side)
		if first_frame: model.reset_physics_interpolation()

# The local can already belongs to CargoView. Other players receive its
# model and hand in the reliable roster, without a private stack or UID.
func _sync_pour(actor, pour: Dictionary, local: bool) -> void:
	if pour.is_empty():
		actor.hold_pour(false)
		return
	if actor.pouring: return
	var item := Catalog.definition(pour.id)
	if not item or not item.scene or "can" not in item.tags: return
	actor.can_side = pour.side
	actor.carrying = "heavy" in item.tags
	actor.held_item = pour.id if actor.carrying else ""
	actor.hold_pour(true)
	if local: return
	if actor.has_node("PourCan"): actor.get_node("PourCan").free()
	var model: Node3D = item.scene.instantiate()
	model.name = "PourCan"
	model.hide()
	actor.add_child(model)

func _align_can(actor) -> void:
	var model: Node3D = actor.get_node_or_null("PourCan")
	if actor.active_action == "pour":
		if model:
			model.global_transform = actor.load_pose(actor.can_side,true)
			if not model.visible:
				model.show()
				model.reset_physics_interpolation()
		return
	actor.can_side = 0
	actor.carrying = false
	actor.held_item = ""
	if model: model.free()

func _tag(actor: Node3D, title: String) -> Label3D:
	var tag := Label3D.new()
	tag.text = title
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = Color("#fff3d3")
	tag.outline_modulate = Color("#162a26")
	tag.outline_size = 9
	tag.pixel_size = .003
	tag.font_size = 34
	tag.position.y = 2.26
	tag.visibility_range_end = 24
	tag.no_depth_test = true
	actor.add_child(tag)
	return tag

func _place_tag(car, actor, tag: Label3D, inside: bool) -> void:
	if inside:
		tag.hide()
		return
	var top: Vector3 = actor._joint(&"Head") + Vector3.UP*.38
	if not actor.was_walking and actor.board_time >= actor.BOARD_SECONDS:
		var line: Vector3 = car._body.to_global(Vector3(actor.position.x,car.config.roof_height+.16,actor.position.z))
		top.y = maxf(line.y,top.y)
	tag.global_position = top
	var distance: float = car._camera.global_position.distance_to(top)
	tag.visible = distance >= .75 and distance < 24.0
	if not tag.visible: return
	# Sublinear magnification keeps distant names legible while the projected
	# letters still shrink from 24 to 12 pixels on a 720-line display.
	var pixels := lerpf(24.0,12.0,smoothstep(1.0,23.0,distance))
	var span := 2.0*distance*tan(deg_to_rad(car._camera.fov*.5))
	tag.pixel_size = pixels*span/(720.0*tag.font_size*actor.global_basis.get_scale().y)
	_stack_name(car._camera,tag,pixels)

func _stack_name(camera: Camera3D, tag: Label3D, pixels: float) -> void:
	# Front and rear passengers often project to the same point above the
	# roof. Pack their labels in camera space without moving the avatars.
	var local := camera.to_local(tag.global_position)
	if local.z >= -.01: return
	var projected := 720.0 / (-2.0*local.z*tan(deg_to_rad(camera.fov*.5)))
	var center := Vector2(local.x,-local.y)*projected
	var extent := Vector2(maxf(2.6,.65*tag.text.length()),1.38)*pixels
	var area := Rect2(center-extent*.5,extent)
	for pass_index in _occupied.size():
		var rise := 0.0
		for earlier in _occupied:
			if area.intersects(earlier): rise = maxf(rise,area.end.y-earlier.position.y+2.0)
		if rise<=0.0: break
		area.position.y -= rise
	_occupied.append(area)
	tag.global_position += camera.global_basis.y*(center.y-area.get_center().y)/projected

func sync(car, members: Dictionary, local_id: int) -> void:
	if car.config == _config and members == _members and local_id == _local_id: return
	# Local stand-ins may omit a look. Reject malformed remote looks before
	# touching any already displayed traveller or seat assignment.
	for entry: Variant in members.values():
		if not entry is Dictionary or not entry.get("look") is Dictionary: return
		if not entry.look.is_empty() and not Appearance.valid(entry.look): return
	_config = car.config
	_local_id = local_id
	_members = members.duplicate(true)
	if _driver_tag and (local_id == 1 or not members.has(1)):
		_driver_tag.free()
		_driver_tag = null
	# Appearance changes and movement packets must not recreate every avatar.
	for index: int in riders.keys():
		var peer: int = _peers[index]
		if not members.has(peer) or members[peer].seat != index or index >= car.config.passenger_seats.size():
			riders[index].free()
			riders.erase(index)
			_tags.erase(index)
			_peers.erase(index)
			_feet.erase(index)
			_walking_targets.erase(index)
	seat = 0
	car.local_seat = 0
	for index in range(1,4): car.vehicle_state.seat_occupants[index] = 0
	for peer: int in members:
		var entry: Dictionary = members[peer]
		if peer==1:
			car.driver.fireside = entry.get("fireside",{})
			if local_id!=1:
				if not _driver_tag: _driver_tag = _tag(car.driver,entry.title)
				_driver_tag.text = entry.title
				car.driver.dress(entry.look,entry.get("outfit",{}))
			continue
		var index: int = entry.seat
		if index<0 or index>=mini(3,car.config.passenger_seats.size()): continue
		if not riders.has(index):
			var rider = Person.instantiate()
			add_child(rider)
			rider.passenger_seat = index
			rider.position = car.config.passenger_seats[index]
			rider.scale = Vector3.ONE*.91
			rider.sit_passenger()
			rider.reset_physics_interpolation()
			riders[index] = rider
			_peers[index] = peer
		var actor = riders[index]
		actor.fireside = entry.get("fireside",{})
		_sync_pour(actor,entry.get("pour",{}),peer==local_id)
		if actor.config != car.config: actor.configure(car.config)
		actor.dress(entry.look,entry.get("outfit",{}))
		if peer==local_id:
			seat = index
			car.local_seat = index + 1
			if _tags.has(index):
				_tags[index].free()
				_tags.erase(index)
		else:
			if not _tags.has(index): _tags[index] = _tag(actor,entry.title)
			_tags[index].text = entry.title
		if entry.get("walking",false):
			# The packet position is relative to the car at receipt. Keep the
			# person on the ground while the car moves between two packets.
			var point: Vector3 = entry.position if entry.has("position") else car.seat_landing(index+1)
			_walking_targets[index] = car.to_global(point)
		else:
			_walking_targets.erase(index)
			car.vehicle_state.seat_occupants[index+1] = peer

func update_poses(car, dt: float) -> void:
	for index: int in riders:
		var peer: int = _peers[index]
		var local := peer == _local_id
		var rider = riders[index]
		var entry: Dictionary = _members[peer]
		var walking: bool = car.on_foot if local else entry.get("walking",false)
		var target: Vector3 = car.to_global(car._walk_pos) if local else _walking_targets.get(index,car.global_position)
		var yaw: float = car.rotation.y + car._look.x if local else entry.get("yaw",car.rotation.y)
		var crouch: bool = car._crouching if local else entry.get("crouch",false)
		var feet: Vector3 = _feet.get(index,target)
		if not local and walking and rider.was_walking and feet.distance_squared_to(target) < 16.0:
			feet = feet.lerp(target,1.0-exp(-15*dt))
		else:
			feet = target
		_feet[index] = feet
		car.vehicle_state.seat_occupants[index+1] = 0 if walking else peer
		rider.look = car._look if local else entry.get("view",Vector2.ZERO)
		rider.doorway = car.seat_entry(index + 1)
		rider.door_delay = car.transfer_delay(index + 1)
		if walking and not rider.active_action.is_empty(): car._prepare_service(rider,dt,car.to_local(feet))
		rider.sync_pose(dt,car._body,car._steering_wheel,walking,feet,yaw,crouch,local and (walking or car.cockpit))
		if rider.can_side: _align_can(rider)
		if not walking and rider.board_time >= rider.BOARD_SECONDS:
			# Preserve exact local anchors even at kilometre-scale world coordinates.
			rider.position = car.config.passenger_seats[index]

func _height_factor(car) -> float:
	var person = riders[seat] if car.passenger_view and riders.has(seat) else car.driver
	return person.wardrobe._body.y

func walk_eye_height(car, crouched: bool) -> float:
	return (1.08 if crouched else 1.65)*_height_factor(car)

func eye_offset(car) -> Vector3:
	var inside: bool = car.cockpit and not car.on_foot
	_occupied.clear()
	if _driver_tag: _place_tag(car,car.driver,_driver_tag,inside)
	for index: int in riders:
		riders[index].visible = not (inside and car.passenger_view and index==seat)
		if _tags.has(index): _place_tag(car,riders[index],_tags[index],inside)
	var lift := Vector3.UP*clampf((_height_factor(car)-1.0)*.47,-.035,.014 if car.config.roof_height<=1.85 else .035)
	if not car.passenger_view or seat >= car.config.passenger_seats.size(): return lift
	return car.config.passenger_seats[seat] - car.config.driver_seat + lift
