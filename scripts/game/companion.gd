extends Node3D
## The host simulates an independent walker in world space. The pet root
## stays under the body for the existing interpolated driver-pose snapshots.

const Life := preload("res://scripts/world/road_life.gd")
const Rig := preload("res://scripts/game/companion_model.gd")
const REACH := 3.2
const JUMP_TIME := .57
const SEARCH_RADIUS := 25.0
const ICONS := {"pat":"♡","feed":"◉","water":"♧","call":"↪","wait":"◇","search":"?","board":"↑","sit":"↓","fetch":"→"}
var game
var car
var model: Node3D
var rig: Rig
var _hint := Node3D.new()
var path := preload("res://scripts/game/companion_path.gd").new()
var mode := "wait"
var _kind := ""
var _owner := 1
var _yaw := 0.0
var _speed := 0.0
var _time := 0.0
var _rest := 0.0
var _gesture := ""
var _gesture_left := 0.0
var _jump := {}
var _exit_locked := false
var _search := {}
var _fetch := Vector3.INF
var _focus_until := 0.0
var _warned := false
var _wait_outside := false
var _fetch_until := 0.0

func setup(owner_game: Node) -> void:
	game = owner_game
	car = game.car
	model = car._pet_model
	model.add_child(_hint)
	_hint.position = Vector3(0,1.10,0)
	car.external_pet = true
	path.setup(self,car)

func release(peer: int) -> void:
	if _owner == peer: _owner = 1

func reset() -> void:
	_kind = ""
	_owner = 1
	_speed = 0.0
	_time = 0.0
	_rest = 0.0
	_gesture_left = 0.0
	_focus_until = 0.0
	_exit_locked = false
	_wait_outside = false
	_warned = false
	_jump.clear()
	_search.clear()
	_fetch = Vector3.INF
	path.reset()
	game.journey.set_meta("pet_simulation",true)

func _adopt(trip) -> void:
	_kind = trip.pet
	if is_instance_valid(rig): rig.free()
	for part: Node3D in model.get_children(): part.hide()
	rig = Rig.new()
	model.add_child(rig)
	rig.build(_kind.to_lower().contains("кот"))
	if game.passenger: return
	var state: Dictionary = trip.roadside_state
	state.pet_aboard = state.get("pet_aboard",not car.on_foot)
	state.pet_order = state.get("pet_order","stay" if state.get("stay",false) else "follow")
	_yaw = car.global_rotation.y
	if state.pet_aboard:
		global_position = car.pet_door().seat
		_exit_locked = true
	elif state.get("stay",false) and state.has("stay_x") and state.has("stay_z"):
		global_position = _ground(Vector3(state.stay_x,0,state.stay_z))
	elif state.has("pet_x") and state.has("pet_z"):
		global_position = _ground(Vector3(state.pet_x,0,state.pet_z))
	elif not car.on_foot:
		global_position = car.pet_door().entry
	elif is_instance_valid(game.town) and game.town.targets.has("pet") and game.town.targets.pet.global_position.distance_to(game.peer_position(1)) < 4:
		global_position = _ground(game.town.targets.pet.global_position)
	else:
		var feet: Vector3 = game.peer_position(1)
		var outward := Vector3.RIGHT if car.to_local(feet).x >= 0 else Vector3.LEFT
		global_position = _ground(feet+car.global_basis*(outward*.57+Vector3.BACK*.9))
	path.reset()

func _ground(point: Vector3) -> Vector3:
	point.y = game.world.ground_height(point.x,point.z)
	return point

func _near(peer: int, direction: Vector3) -> bool:
	if not game.peer_walking(peer) or not model.visible or not is_instance_valid(rig): return false
	var state: Dictionary = game.journey.roadside_state
	if state.get("pet_aboard",false) or state.get("pet_mode","") == "jump": return false
	var eyes: Vector3 = game.peer_position(peer)+Vector3.UP*1.52
	if peer == (multiplayer.get_unique_id() if game.passenger else 1): eyes = car._camera.global_position
	var center := model.to_global(Vector3(0,.41,-.09))
	var offset := center-eyes
	if offset.length_squared()>REACH*REACH or offset.dot(direction) <= 0.0: return false
	if offset.cross(direction).length() > .46 + .045*offset.length(): return false
	var query := PhysicsRayQueryParameters3D.create(eyes,center,6)
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty(): return false
	var hull := car.config.hull_size as Vector3
	var bounds := AABB(Vector3(-hull.x*.5,0,-hull.z*.5),hull)
	return bounds.intersects_segment(car.to_local(eyes),car.to_local(center)) == null

func _options() -> Dictionary:
	var trip = game.journey
	var state: Dictionary = trip.roadside_state
	var options := {"pat":"Погладить"}
	if trip.food > 0 and trip.pet_energy < 99: options.feed = "Покормить · 1 еда"
	if trip.water > 0 and state.get("water",100) < 95: options.water = "Напоить · 1 вода"
	options.call = "Ко мне"
	options.wait = "Ждать здесь"
	if trip.pet_energy>=10 and state.get("water",100)>=10: options.search = "Искать"
	options.board = "В машину"
	options.sit = "Сидеть"
	if trip.pet_energy>=10 and state.get("water",100)>=10: options.fetch = "Апорт"
	if car.global_position.distance_to(model.global_position)<5:
		if trip.water>0 and state.get("bowl",0)<25: options.bowl = "Налить воды в миску"
		if trip.food>0 and state.get("food_bowl",0)<25: options.portion = "Насыпать корм"
		if not state.get("feeder",false) and trip.scrap>=2: options.feeder = "Собрать автопоилку · 2 лома"
	return options

func context(peer: int) -> Dictionary:
	if game.journey.pet.is_empty() or not _near(peer,-car._camera.global_basis.z.normalized()): return {}
	var actions := []
	var options := _options()
	for key: String in options:
		actions.append(game.descriptor("trail/pet/"+key,options[key],ICONS.get(key,"◇")))
	_focus_until = _time+.15
	return {"target":_hint,"kind":"companion","label":tr(game.journey.pet),"actions":actions}

func extend_actions(kind: String, actions: Array) -> void:
	if kind != "board" or game.journey.pet.is_empty(): return
	if not game.journey.roadside_state.get("pet_aboard",false) and model.global_position.distance_to(car.global_position)>4:
		actions.append(game.descriptor("trail/pet/whistle","Позвать спутника","♡"))

func _candidates(trip) -> Dictionary:
	var nearest := SEARCH_RADIUS*SEARCH_RADIUS
	var result := {}
	for marker in get_tree().get_nodes_in_group("roadward_pet_caches"):
		if not game.world.is_ancestor_of(marker) or not marker.has_method("reveal_pet_cache"): continue
		var key: String = marker.get_meta("cache_id","")
		if key.is_empty() or trip.events_done.has(key) or trip.events_done.has(key+"/clue"): continue
		var distance := global_position.distance_squared_to(marker.global_position)
		if distance < nearest:
			nearest = distance
			result = {"node":marker,"point":marker.global_position,"id":key}
	if result.is_empty():
		var at: Vector3 = trip.get_meta("pet_cache",Vector3.INF)
		var key: String = trip.get_meta("pet_cache_id","")
		if not key.is_empty() and not trip.roadside_state.has("find:"+key) and at.distance_squared_to(global_position)<nearest:
			result = {"point":at,"id":key}
	return result

func _command(state: Dictionary, peer: int, order: String) -> void:
	_owner = peer
	_search.clear()
	_fetch = Vector3.INF
	_gesture_left = 0.0
	_wait_outside = false
	state.pet_order = order
	state.stay = order in ["stay","sit"]
	state.erase("stay_x")
	state.erase("stay_z")
	if state.stay:
		state.stay_x = global_position.x
		state.stay_z = global_position.z
	_focus_until = 0.0
	_rest = 0.0
	path.reset()

func _emote(action: String, seconds: float) -> void:
	_gesture = action
	_gesture_left = seconds
	_rest = 0.0

func perform(peer: int, action: String, direction: Vector3) -> Dictionary:
	var trip = game.journey
	if trip.pet.is_empty() or not game.peer_walking(peer) or not _jump.is_empty(): return {}
	var state: Dictionary = trip.roadside_state
	if action == "whistle":
		if state.get("pet_aboard",false) or game.peer_position(peer).distance_to(car.global_position)>4: return {}
		_command(state,peer,"follow")
		return {"changed":true,"note":tr("Спутник бежит на зов.")}
	if not _near(peer,direction) or not _options().has(action): return {}
	var note := ""
	match action:
		"pat","water","bowl","feeder":
			note = Life.perform(trip,"life_"+action)
			if action == "pat": _emote("pat",1.3)
			if action == "water": _emote("drink",2.0)
		"feed":
			trip.food -= 1
			trip.pet_energy = 100.0
			note = tr("Спутник доел порцию.")
			_emote("eat",2.1)
		"portion":
			trip.food -= 1
			state.food_bowl = 100.0
			note = tr("В миске свежий корм.")
		"call","sit","wait","board","fetch","search":
			var order: String = {"board":"board","wait":"stay","sit":"sit"}.get(action,"follow")
			_command(state,peer,order)
			match action:
				"board": note = tr("Спутник идёт к машине.") if car.pet_door().open else tr("Откройте дверь или багажник для спутника.")
				"wait","sit": note = tr("Спутник останется здесь.")
				"call": note = tr("Спутник бежит на зов.")
				"fetch":
					trip.pet_energy -= 5
					state.attention = 100.0
					_fetch = _ground(global_position+Vector3(direction.x,0,direction.z).normalized()*4.6)
					_fetch_until = _time+6
					note = tr("Спутник бросился за палкой.")
				"search":
					_search = _candidates(trip)
					if _search.is_empty():
						_emote("search",1.7)
						note = tr("Поблизости ничего не нашлось.")
					else:
						_search.until = _time+19.0
						trip.pet_energy -= 10
						note = tr("Спутник взял след.")
	if note.is_empty(): return {}
	if peer == 1: car.show_driver_action("collect" if action in ["feed","water","pat"] else "point")
	return {"changed":true,"note":note}

func _face(direction: Vector3, dt: float) -> void:
	if Vector2(direction.x,direction.z).length_squared()>.0004:
		_yaw = lerp_angle(_yaw,atan2(-direction.x,-direction.z),1-exp(-11.0*dt))

func _walk(target: Vector3, radius: float, dt: float, fire := Vector3.INF) -> bool:
	var delta := target-global_position
	delta.y = 0
	if delta.length() <= radius:
		_speed = 0
		_rest += dt
		return true
	var waypoint := path.next(global_position,target,fire,dt)
	var step := waypoint-global_position
	step.y = 0
	_speed = move_toward(_speed,clampf((delta.length()-radius)*2.1,1.25,5.2),dt*12.0)
	if step.length_squared()<.0001: _speed = 0.0
	else:
		_face(step,dt)
		global_position = _ground(global_position+step.limit_length(minf(_speed*dt,delta.length()-radius+.006)))
	_rest = 0.0
	mode = "run" if _speed>2.65 else ("follow" if _speed>.01 else "wait")
	return false

func _hold_door() -> void:
	# Only prolong a door that is already opening for an occupant. Manual
	# closures take priority and a nearby pet can never unlock a shut door.
	for door: Dictionary in car.vehicle_state.doors:
		if door.open and door.transfer > 0.0: door.transfer = maxf(door.transfer,.24)

func _leap(door: Dictionary, entering: bool) -> void:
	_jump = {"enter":entering,"from":global_position,"entry":door.entry,"t":0.0}
	_speed = 0
	mode = "jump"

func _jump_tick(state: Dictionary, door: Dictionary, dt: float) -> void:
	_hold_door()
	var entering: bool = _jump.enter
	if not door.open or door.entry.distance_squared_to(_jump.entry)>.26 or absf(car.speed)>.2:
		# Return to the side we started from if the opening is obstructed.
		_jump.aborted = true
	var retreat: bool = _jump.get("aborted",false)
	_jump.t = clampf(_jump.t+dt/JUMP_TIME*(-1 if retreat else 1),0,1)
	var t: float = _jump.t
	var goal: Vector3 = door.seat if entering else _jump.entry
	var start: Vector3 = _jump.from if entering else door.seat
	global_position = start.lerp(goal,t)+Vector3.UP*.44*sin(t*PI)
	_face(goal-start,dt)
	mode = "jump"
	if t>=1 or (t<=0 and retreat):
		state.pet_aboard = entering != retreat
		_exit_locked = state.pet_aboard
		_jump.clear()
		if state.pet_aboard: _command(state,_owner,"follow")
		else: _wait_outside = not game.peer_walking(_owner)

func _inside(trip, state: Dictionary, door: Dictionary, dt: float) -> void:
	var parked := absf(car.speed)<.05
	if not parked or not door.open: _exit_locked = false
	var opening_for_rider: bool = car.vehicle_state.doors.any(func(d): return d.transfer>0)
	if parked and door.open and not _exit_locked and (game.peer_walking(_owner) or not opening_for_rider):
		_leap(door,false)
		return
	var thirsty: bool = state.get("water",100)<60
	if thirsty and state.get("feeder",false) and state.get("bowl",0)<=0 and trip.water>0:
		trip.water -= 1
		state.bowl = 100.0
	var drink: bool = thirsty and state.get("bowl",0)>0
	var eat: bool = trip.pet_energy < 60 and state.get("food_bowl",0)>0
	if parked and (drink or eat or _gesture_left>0):
		var near: Vector3 = car._body.to_global(Vector3(.38,.73,.02))
		global_position = global_position.move_toward(near,dt*1.25)
		_yaw = lerp_angle(_yaw,car.global_rotation.y,1-exp(-9*dt))
		if global_position.distance_squared_to(near)>.002:
			mode = "follow"
			return
		if _gesture_left<=0:
			if drink:
				var amount := minf(state.bowl,100.0-state.water)
				state.bowl -= amount
				state.water += amount
			else:
				var amount := minf(state.food_bowl,100.0-trip.pet_energy)
				state.food_bowl -= amount
				trip.pet_energy += amount
			_emote("drink" if drink else "eat",2.2)
		mode = _gesture
		return
	global_position = global_position.move_toward(door.seat,dt*1.25) if parked else door.seat
	_yaw = lerp_angle(_yaw,car.global_rotation.y+.13,1-exp(-9*dt))
	mode = "sleep" if parked and (trip.hour<6 or trip.hour>=21 or trip.pet_energy<20) else "ride"

func _seek(trip, state: Dictionary, dt: float, fire: Vector3) -> void:
	if _time >= _search.until:
		_search.clear()
		return
	if not _walk(_search.point,1.0 if _search.has("node") else .77,dt,fire):
		mode = "search"
		return
	var key: String = _search.id
	if is_instance_valid(_search.get("node")):
		_search.node.reveal_pet_cache(trip)
		game.message("Спутник указывает на тайник.")
	elif not _search.has("node") and not state.has("find:"+key):
		state["find:"+key] = true
		trip.scrap += 1
		game.message("Под доской нашлась железка. Лом +1.")
	_search.clear()
	_emote("search",2.0)
	game.publish_state()

func _outside(trip, state: Dictionary, door: Dictionary, dt: float) -> void:
	Life._sense(car,trip,model)
	var fire: Vector3 = trip.get_meta("pet_fire",Vector3.INF)
	var owner_at: Vector3 = game.peer_position(_owner)
	var seated: bool = not game.peer_walking(_owner)
	var order: String = state.pet_order
	if not seated or not door.open: _wait_outside = false
	if _wait_outside:
		mode = "wait"
		return
	if _gesture_left > 0.0:
		_speed = 0
		mode = _gesture
		return
	if state.get("stay",false):
		var here: Vector3 = car.to_global(Vector3(1.6,0,0))
		if state.has("stay_x"): here = Vector3(state.stay_x,global_position.y,state.stay_z)
		if _walk(here,.012,dt,fire):
			mode = "sit" if order=="sit" else "wait"
			if _rest>7 and (trip.hour<6 or trip.hour>=21 or trip.pet_energy<20): mode = "sleep"
		return
	if order=="board" or seated:
		if absf(car.speed)>.2:
			_speed = 0.0
			mode = "wait"
			return
		if door.open and global_position.distance_squared_to(door.entry)<36: _hold_door()
		if _walk(door.entry,.095,dt,fire):
			if door.open: _leap(door,true)
			else: mode = "wait"
		return
	if not _search.is_empty():
		_seek(trip,state,dt,fire)
		return
	if _fetch.is_finite():
		if _time >= _fetch_until or _walk(_fetch,.3,dt,fire): _fetch = Vector3.INF
		return
	if _time<_focus_until or _walk(owner_at,1.19,dt,fire):
		_speed = 0
		_face(owner_at-global_position,dt)
		mode = "sit" if _rest>3.5 else "wait"
		if _rest>14 and (trip.hour<6 or trip.hour>=21 or trip.pet_energy<20): mode = "sleep"

func _physics_process(dt: float) -> void:
	if not game or not game.playing: return
	var trip = game.journey
	if trip.pet.is_empty():
		if not _kind.is_empty(): reset()
		return
	if _kind != trip.pet: _adopt(trip)
	var state: Dictionary = trip.roadside_state
	Life._bowls(car,model,state)
	var storm: bool = game.world.last_weather in ["Гроза","Ливень","Метель"]
	if game.passenger:
		mode = state.get("pet_mode","wait")
		var speed := 4.4 if mode=="run" else (1.55 if mode in ["follow","search"] else 0.0)
		rig.pose(mode,speed,dt,storm,car._radio_on)
		return
	_time += dt
	_gesture_left = maxf(0.0,_gesture_left-dt)
	var door: Dictionary = car.pet_door()
	if not _jump.is_empty(): _jump_tick(state,door,dt)
	elif state.pet_aboard: _inside(trip,state,door,dt)
	else: _outside(trip,state,door,dt)
	var danger: bool = trip.get_meta("wildlife_until",0)>Time.get_ticks_msec()
	if danger and mode!="jump":
		mode = "warn"
		if not _warned:
			game.message("Спутник насторожился. Рядом зверь.")
			game.audio.action("trail/pet/cat_warn" if _kind.to_lower().contains("кот") else "trail/pet/warn",global_position)
	_warned = danger
	state.pet_mode = mode
	# Save the last outdoor position as well as a commanded waiting spot.
	# Avoid sending new reliable equipment snapshots every animation frame.
	if not state.pet_aboard and _jump.is_empty():
		var previous := Vector2(state.get("pet_x",INF),state.get("pet_z",INF))
		if previous.distance_squared_to(Vector2(global_position.x,global_position.z)) > (2.25 if _speed>0 else .0025):
			state.pet_x = global_position.x
			state.pet_z = global_position.z
	var size := .68 if _kind.to_lower().contains("кот") else .88
	var basis := Basis(Vector3.UP,_yaw)
	if mode=="ride":
		basis = car._body.global_basis.orthonormalized()*Basis(Vector3.UP,.13)*Basis(Vector3.BACK,sin(_time*3.1)*.025)
	model.global_transform = Transform3D(basis.scaled(Vector3.ONE*size),global_position)
	rig.pose(mode,_speed,dt,storm,car._radio_on)
