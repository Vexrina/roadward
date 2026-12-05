extends RefCounted

const Target := preload("res://scripts/station/interaction_target.gd")
const PROMPTS := Target.PROMPTS

static func bind_target(object: Node3D, action: String, car, journey) -> Node3D:
	var component = Target.attach(object, action)
	component.select(car, journey)
	return component

const REACH := 3.2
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
		PhysicsRayQueryParameters3D.create(eye, end, 2))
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
		return bind_target(car, "board", car, journey)
	if hit.is_empty(): return null
	var object: Node3D = hit.collider
	var component = object.get_node_or_null("InteractionTarget")
	if component != null and component.is_in_group("roadward_interactable"):
		component.select(car, journey)
		return component
	return null

static func target(car, journey) -> String:
	var selected = select(car, journey)
	return selected.action if selected else ""

static func interact(car, journey) -> bool:
	var selected = select(car, journey)
	if not selected:
		return false
	selected.interact()
	return selected.action in ["buy", "pump", "take", "store", "pour", "fire", "visit_stop", "pickup"]
