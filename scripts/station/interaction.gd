extends RefCounted

const Target := preload("res://scripts/station/interaction_target.gd")
const PROMPTS := Target.PROMPTS

static func bind_target(object: Node3D, action: String, car, journey) -> Node3D:
	var component = Target.attach(object, action)
	component.select(car, journey)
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
			component.select(car, journey)
			return component
	return cone_target(car, journey, eye, ray)

static func cone_target(car, journey, eye: Vector3, forward: Vector3) -> Node3D:
	var selected: Node3D = null
	var closest := REACH
	var space: PhysicsDirectSpaceState3D = car.get_world_3d().direct_space_state
	var cone_cos := cos(CONE_ANGLE*journey.accuracy_factor())
	for component in car.get_tree().get_nodes_in_group("roadward_interactable"):
		var body = component.get_parent()
		if not body is CollisionObject3D or car.is_ancestor_of(body): continue
		if body.get_world_3d() != car.get_world_3d(): continue
		if body.is_queued_for_deletion() or not body.is_visible_in_tree() or not (body.collision_layer & 2): continue
		var point: Vector3 = component.global_position
		var offset := point - eye
		var distance := offset.length()
		if distance <= 0.001 or distance >= closest or offset.dot(forward) < distance*cone_cos: continue
		if CAR_BOUNDS.intersects_segment(car.to_local(eye),car.to_local(point)) != null: continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye,point,6))
		if not hit.is_empty() and hit.collider != body: continue
		component.select(car,journey)
		if component.action in ["", "far", "full", "poor_pump"]: continue
		selected = component
		closest = distance
	return selected

static func target(car, journey) -> String:
	var selected = select(car, journey)
	return selected.action if selected else ""

static func interact(car, journey) -> bool:
	var selected = select(car, journey)
	if not selected:
		return false
	selected.interact()
	return selected.action in ["buy", "pump", "take", "store", "pour", "fire", "visit_stop", "pickup"]
