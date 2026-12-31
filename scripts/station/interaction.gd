extends RefCounted

const Target := preload("res://scripts/station/interaction_target.gd")
const PROMPTS := Target.PROMPTS

static func context(car, journey, player_id := 0, feet := Vector3.INF, held := "") -> Dictionary:
	if player_id == 0:
		player_id = car.multiplayer.get_unique_id() if car.passenger_view and car.is_inside_tree() else 1
	if not feet.is_finite() and car.is_inside_tree():
		feet = car.to_global(car._walk_pos) if car.on_foot else car.global_position
	if held.is_empty():
		var item = journey.inventory.in_hand()
		if item: held = item.id
	return {"car":car,"journey":journey,"passenger":player_id!=1,"authority":not car.passenger_view,
		"player_id":player_id,"position":feet,"held":held}

static func bind_target(object: Node3D, action: String, _car, _journey) -> Node3D:
	var key := "Target_"+action
	if object.has_node(key): return object.get_node(key)
	var component := Target.new()
	component.kind = action
	component.name = key
	object.add_child(component)
	return component

const REACH := 3.2
const CONE_ANGLE := deg_to_rad(25.0)
const CAR_BOUNDS := AABB(Vector3(-0.99,0.38,-2.08),Vector3(1.98,1.48,4.16))

static func hits_mesh(part: MeshInstance3D, eye: Vector3, end: Vector3) -> bool:
	return part.get_aabb().intersects_segment(part.to_local(eye), part.to_local(end)) != null

# The walking camera is in vehicle space, so the same box follows every heading.
static func select(car, journey) -> Node3D:
	var camera: Camera3D = car._camera
	var eye := camera.global_position
	var ray := -camera.global_basis.z
	var end := eye + ray * REACH
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(eye, end, 6))
	if not hit.is_empty():
		end = hit.position
	if not hit.is_empty() and car.is_ancestor_of(hit.collider):
		var marker = hit.collider.get_node_or_null("InteractionTarget")
		if marker and (marker.kind in ["van","stove"] or marker.kind.begins_with("cargo_")):
			if not marker.get_actions(context(car,journey)).is_empty(): return marker
	var contact = CAR_BOUNDS.intersects_segment(car.to_local(eye), car.to_local(end))
	if car.to_local(eye).z > 2.08 and (contact == null or contact.z > 2.06):
		if hits_mesh(car.hatch, eye, end):
			return bind_target(car.hatch, "close" if car.trunk_open else "open", car, journey)
		if car.trunk_open:
			if journey.trunk_fuel > 0 and journey.held_fuel == 0:
				for part in car.cargo_can.get_children():
					if part is MeshInstance3D and hits_mesh(part, eye, end): return bind_target(car.cargo_can, "take", car, journey)
			if journey.trunk_fuel == 0 and journey.held_fuel > 0 and hits_mesh(car.cargo_tray, eye, end):
				return bind_target(car.cargo_tray, "store", car, journey)
	if contact != null:
		if contact.z > 2.06:
			if not car.trunk_open: return bind_target(car.hatch, "open", car, journey)
			return null
		if journey.held_fuel > 0:
			return bind_target(car, "full_can" if journey.fuel >= 100 else "pour", car, journey)
		if car.to_local(eye).x < 0 and contact.x < -0.9:
			return bind_target(car, "board", car, journey)
		return null
	if not hit.is_empty():
		var component = hit.collider.get_node_or_null("InteractionTarget")
		if component != null and component.is_in_group("roadward_interactable"):
			return component
	return cone_target(car, journey, eye, ray)

static func cone_target(car, journey, eye: Vector3, forward: Vector3) -> Node3D:
	var space: PhysicsDirectSpaceState3D = car.get_world_3d().direct_space_state
	var cone_cos := cos(CONE_ANGLE*journey.accuracy_factor())
	var sphere := SphereShape3D.new()
	sphere.radius = REACH
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform.origin = eye
	query.collision_mask = 2
	var candidates := []
	var ctx := context(car,journey)
	for hit in space.intersect_shape(query,64):
		var body = hit.collider
		if car.is_ancestor_of(body) or body.is_queued_for_deletion() or not body.is_visible_in_tree(): continue
		var component = body.get_node_or_null("InteractionTarget")
		if component == null or not component.is_in_group("roadward_interactable"): continue
		var point: Vector3 = component.global_position
		var offset := point-eye
		var distance := offset.length()
		if distance <= 0.001 or distance >= REACH or offset.dot(forward) < distance*cone_cos: continue
		if CAR_BOUNDS.intersects_segment(car.to_local(eye),car.to_local(point)) != null: continue
		if component.action_for(ctx) in ["","far","full","poor_pump"]: continue
		candidates.append([distance,component])
	candidates.sort_custom(func(a,b): return a[0]<b[0])
	for i in mini(5,candidates.size()):
		var component: Node3D = candidates[i][1]
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye,component.global_position,6))
		if hit.is_empty() or hit.collider == component.get_parent(): return component
	return null

static func target(car, journey) -> String:
	var selected = select(car, journey)
	return selected.action_for(context(car,journey)) if selected else ""

static func interact(car, journey) -> bool:
	var selected = select(car, journey)
	if not selected: return false
	var ctx := context(car,journey)
	var actions: Array = selected.get_actions(ctx)
	if actions.is_empty(): return false
	selected.interact(ctx,actions[0].id)
	return true
