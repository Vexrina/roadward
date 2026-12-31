extends RefCounted
## Both the radial menu and the host use the same permission and reach checks.
const State := preload("res://scripts/vehicle/vehicle_state.gd")
const DOOR_NAMES := ["Водительская дверь","Передняя правая дверь","Задняя левая дверь","Задняя правая дверь"]

static func _can_reach(car, feet: Vector3, local: Vector3) -> bool:
	var eye := feet + Vector3.UP*1.35
	if eye.distance_squared_to(local) > 2.2*2.2: return false
	var ray := PhysicsRayQueryParameters3D.create(car.to_global(eye), car.to_global(local), 2)
	ray.exclude = car._collision_query.exclude
	return car.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

static func _door_action(car, out: Dictionary, index: int) -> void:
	var door: Dictionary = car.vehicle_state.doors[index]
	if door.transfer > 0.0: return
	var toggle := "Закрыть" if door.open else "Открыть"
	out["vehicle/door/%d"%index] = "%s · %s" % [DOOR_NAMES[index], toggle]

static func available(car, seat: int, walking: bool, feet: Vector3) -> Dictionary:
	var out := {}
	if seat < 0 or seat > mini(car.config.passenger_seats.size(),3): return out
	var state: State = car.vehicle_state
	var parked := absf(car.speed) <= .1
	if walking:
		if not parked or not feet.is_finite(): return out
		for i in mini(4,car.config.passenger_seats.size()+1):
			var entry: Vector3 = car.seat_entry(i)
			if feet.x * signf(entry.x) > .85 and absf(feet.z - entry.z) < 1.65 and _can_reach(car,feet,entry+Vector3.UP*1.12):
				_door_action(car,out,i)
		var front: float = car.config.hull_size.z * .5
		if feet.z < -front+.3 and _can_reach(car, feet, Vector3(0,1.08,-front)):
			out["vehicle/hood"] = "Закрыть капот" if state.hood else "Открыть капот"
		if feet.z > front-.3 and _can_reach(car, feet, Vector3(0,1.22,front)):
			out["vehicle/trunk"] = "Закрыть багажник" if state.trunk else "Открыть багажник"
		if feet.x < -.95 and feet.z > .7 and _can_reach(car, feet, Vector3(-.99,.99,1.79)):
			out["vehicle/fuel_cap"] = "Закрыть лючок бака" if state.fuel_cap else "Открыть лючок бака"
		return out
	if parked:
		var door := state.doors[seat]
		if door.auto_close and door.transfer>0.0: out["vehicle/keep_open"] = "Оставить дверь открытой"
		else: _door_action(car,out,seat)
	out["vehicle/window/%d"%seat] = "Поднять стекло" if state.window_targets[seat] else "Опустить стекло"
	if seat == 0:
		if parked:
			match state.ignition:
				"off": out["vehicle/accessory"] = "Ключ · Аксессуары"
				"accessory": out["vehicle/ignition"] = "Включить зажигание"
				"on":
					if state.engine in ["off", "stalled"]: out["vehicle/start"] = "Завести двигатель"
			if state.ignition != "off": out["vehicle/stop"] = "Выключить зажигание"
		out["vehicle/handbrake"] = "Снять с ручника" if state.handbrake else "Затянуть ручник"
		out["vehicle/lights"] = {"off":"Включить ближний свет", "low":"Включить дальний свет", "high":"Выключить фары"}[state.lights]
		if not state.automatic_lights: out["vehicle/auto_lights"] = "Фары · Автоматически"
		out["vehicle/wipers"] = {"off":"Дворники · С паузой", "intermittent":"Дворники · Быстро", "fast":"Выключить дворники"}[state.wipers]
	if state.ignition != "off":
		out["vehicle/radio"] = "Выключить магнитолу" if state.music.playing else "Включить магнитолу"
		if state.music.playing or not state.music.media_id.is_empty():
			out["vehicle/next_track"] = "Следующий трек"
			out["vehicle/prev_track"] = "Предыдущий трек"
		out["vehicle/tray"] = "Задвинуть лоток" if state.tray else "Выдвинуть лоток"
	return out

static func perform(car, id: String, seat: int, walking: bool, feet: Vector3) -> bool:
	if car.passenger_view or not available(car,seat,walking,feet).has(id): return false
	var state: State = car.vehicle_state
	match id.get_slice("/",1):
		"keep_open": return state.keep_open(seat)
		"door":
			var index := id.get_slice("/",2).to_int()
			if not state.doors[index].open and not car.can_use_door(index,car.seat_landing(index)): return false
			state.set_door(index,not state.doors[index].open)
		"window": state.window_targets[seat] = not state.window_targets[seat]
		"accessory": state.turn_key("accessory")
		"ignition": state.turn_key("on")
		"start": state.turn_key("starting")
		"stop":
			state.turn_key("off")
			car.set_radio(false)
		"handbrake": state.handbrake = not state.handbrake
		"lights":
			state.automatic_lights = false
			state.lights = State.LIGHTS[(State.LIGHTS.find(state.lights)+1) % State.LIGHTS.size()]
			car._sync_lights()
		"auto_lights":
			state.automatic_lights = true
			car.night_lights(car._night)
		"wipers": state.wipers = State.WIPERS[(State.WIPERS.find(state.wipers)+1) % State.WIPERS.size()]
		"radio":
			state.tray = false
			car.set_radio(not state.music.playing)
		"prev_track","next_track":
			if not car._skip_track(-1 if id == "vehicle/prev_track" else 1): return false
			state.tray = false
		"tray":
			state.tray = not state.tray
			if state.tray: car.set_radio(false)
		"hood": state.hood = not state.hood
		"trunk": state.trunk = not state.trunk
		"fuel_cap": state.fuel_cap = not state.fuel_cap
		_: return false
	return true
