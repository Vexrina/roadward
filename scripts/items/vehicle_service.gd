extends RefCounted
## Physical service actions. Only the host chooses a wheel or a water source.
## The same plan is computed from the actor's current position at both ends
## of the gesture, including for a passenger standing outside the car.

const Stack := preload("res://scripts/items/item_stack.gd")
const WHEEL_TOOLS := {"tire_patch":"patch","spare_wheel":"spare","air_pump":"inflate"}
const WASH_TOOLS := ["sponge","hose"]

static func _hint(label: String) -> Dictionary:
	return {"verb":"","label":label}

static func _visible(car, eye: Vector3, point: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(eye,point,6)
	ray.exclude = car._collision_query.exclude
	return car.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

static func _wheel(car, eye: Vector3, direction: Vector3) -> int:
	# Use the outside face, not the closest wheel in the whole vehicle.
	var local: Vector3 = car._body.to_local(eye)
	var side := signf(local.x)
	if absf(local.x) < car.config.track_m*.5+.1: return -1
	var index := (2 if side>0 else 0)+(1 if local.z>0 else 0)
	if index >= car._wheels.size(): return -1
	var wheel: Node3D = car._wheels[index]
	var point := wheel.to_global(Vector3(side*.14,0,0))
	var offset := point-eye
	var depth := offset.dot(direction)
	if depth<=0 or depth>2.25 or (offset-direction*depth).length()>.41: return -1
	return index if _visible(car,eye,point) else -1

static func wheel_offer(trip, stack: Stack, wheel: int) -> Dictionary:
	if not stack or stack!=trip.inventory.in_hand() or not WHEEL_TOOLS.has(stack.id): return {}
	if wheel < 0 or wheel >= 4: return _hint(trip.tr("Подойдите к колесу и посмотрите на него"))
	var verb: String = WHEEL_TOOLS[stack.id]
	var condition: float = trip.wheel_condition[wheel]
	var name: String = trip.tr(trip.WHEEL_NAMES[wheel])
	var label: String
	match verb:
		"inflate":
			if stack.durability<=0: return _hint(trip.tr("Нужен ремонт насоса"))
			var target: float = trip.vehicle_config.tire_pressure_bar
			var pressure: float = trip.wheel_pressure[wheel]
			if absf(pressure-target)<.005: return _hint(trip.tr("Давление в норме"))
			label = trip.tr("Накачать · %s · %.2f → %.2f бар") % [name,pressure,target]
		"patch":
			if condition>=80: return _hint(trip.tr("Заплатка не нужна"))
			label = trip.tr("Поставить заплатку · %s · %.0f%%") % [name,condition]
		"spare":
			if condition>=100: return _hint(trip.tr("Колесо исправно"))
			label = trip.tr("Заменить колесо · %s") % name
	return {"verb":verb,"label":label,"seconds":2.4,"gesture":"wheel","wheel":wheel}

static func wash_offer(trip, stack: Stack, spring: String) -> Dictionary:
	if not stack or stack!=trip.inventory.in_hand() or stack.id not in WASH_TOOLS or stack.durability<=0: return {}
	if maxf(trip.dirt,trip.mud)<=0.0: return _hint(trip.tr("Кузов чистый"))
	if spring.is_empty():
		if trip.water<=0: return _hint(trip.tr("Нужна вода или родник"))
		if stack.id=="sponge" and not trip.inventory.usable_tool("wash_bucket"): return _hint(trip.tr("Нужно ведро"))
	elif not spring.begins_with("rest:spring:"): return {}
	var label: String = trip.tr("Мыть · вода из родника") if not spring.is_empty() else trip.tr("Мыть · 1 вода")
	return {"verb":"wash","label":label,"seconds":1.95,"gesture":"wash","site":spring}

static func plan(game, stack: Stack, origin: Vector3, direction: Vector3, walking: bool) -> Dictionary:
	var trip = game.journey
	var car = game.car
	if not walking: return _hint(trip.tr("Выйдите из машины"))
	if absf(car.speed)>.1: return _hint(trip.tr("Остановите машину"))
	var eye := origin + Vector3.UP*1.5
	if WHEEL_TOOLS.has(stack.id):
		return wheel_offer(trip,stack,_wheel(car,eye,direction))
	var hull: Vector3 = car.config.hull_size
	var box := AABB(Vector3(-hull.x*.5,0,-hull.z*.5),Vector3(hull.x,2.1,hull.z)).grow(.12)
	var hit = box.intersects_segment(car.to_local(eye),car.to_local(eye+direction*3.2))
	if hit == null or not _visible(car,eye,car.to_global(hit)):
		return _hint(trip.tr("Посмотрите на кузов"))
	var site: String = game.world.stop_at(car.global_position,trip.segment_id)
	return wash_offer(trip,stack,site if site.begins_with("rest:spring:") else "")

static func complete(trip, stack: Stack, offer: Dictionary) -> String:
	# The caller has just rechecked both aim and station on the host. Consume
	# this exact stack, even when another copy is earlier in the cargo list.
	var bag = trip.inventory
	if not stack or stack!=bag.in_hand(): return ""
	var verb: String = offer.get("verb","")
	if verb=="wash":
		var spring: String = offer.get("site","")
		if wash_offer(trip,stack,spring).get("verb","")!="wash": return ""
		if spring.is_empty():
			if stack.id=="sponge": bag.usable_tool("wash_bucket").durability -= 1
			trip.water -= 1
		else:
			if not trip.events_done.has(spring+"/wash"):
				trip.events_done[spring+"/wash"] = "wash"
				trip.record_stop_visit(spring)
		stack.durability -= 1
		bag.revision += 1
		trip.dirt = 0.0
		trip.mud = 0.0
		trip.item_animation = "wash"
		return trip.tr("Машина отмыта родниковой водой.") if not spring.is_empty() else trip.tr("Кузов, стёкла и фары чистые.")
	var wheel: int = offer.get("wheel",-1)
	if verb.is_empty() or wheel_offer(trip,stack,wheel).get("verb","")!=verb: return ""
	if verb=="inflate":
		stack.durability -= 1
		bag.revision += 1
	elif not bag.consume(stack):
		return ""
	elif verb=="patch":
		trip.wheel_condition[wheel] = minf(80,trip.wheel_condition[wheel]+25)
	else:
		trip.wheel_condition[wheel] = 100.0
	if verb!="patch": trip.wheel_pressure[wheel] = trip.vehicle_config.tire_pressure_bar
	trip.item_animation = "wheel"
	return trip.wheel_status(wheel)
