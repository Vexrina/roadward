extends RefCounted

const Stable := preload("res://scripts/world/stable_hash.gd")
const Regions := preload("res://scripts/world/region_data.gd")
const Event := preload("res://scripts/world/road_event.gd")
const COSTS := {"food":"еда","meals":"похлёбка","water":"вода","scrap":"лом","parts":"деталь"}
const ALTERNATIVES := {
	"help_driver":"Поставили запасную деталь и завели мотор.",
	"call_driver":"Механик принял вызов по рации.",
	"barter":"Путники обменяли топливо на горячий ужин.",
	"yield_herd":"Заглушили двигатель и дождались, пока звери перейдут дорогу.",
}
const PET_LIMITS := {"water":100,"attention":100,"bowl":100,"food_bowl":100,"fetch_until":1e9,"search_until":1e9,"pat_until":1e9}
const PET_MODES := {
	"follow":"Идёт рядом", "wait":"Ждёт", "sit":"Сидит", "sleep":"Спит",
	"eat":"Ест", "drink":"Пьёт", "ride":"В машине", "search":"Ищет",
	"warn":"Насторожился", "jump":"Прыгает", "pat":"Ласкается", "run":"Бежит"
}
static var _events := {}

static func _static_init() -> void:
	for file in ResourceLoader.list_directory("res://data/events/"):
		if not file.ends_with(".tres"): continue
		var event := load("res://data/events/"+file) as Event
		if event: _events[str(event.id)] = event

static func _tr(key: String) -> String:
	return TranslationServer.translate(key)

static func restore_event(trip, address: String) -> void:
	if not trip or trip.events_done.has(address): return
	var edge := address.get_slice(":",3)
	var seed_value := address.get_slice(":",2)
	var alternatives := [edge]
	if edge.begins_with("upland/") and edge.get_file().begins_with("county"):
		for i in range(1,4): alternatives.append(edge.get_base_dir()+"/county%d" % i)
	for old_edge in alternatives:
		for kind in ["crossing","breakdown","barter"]:
			var old := "event:%s:%s:%s" % [kind,seed_value,old_edge]
			if old==address: continue
			if trip.events_done.has(old):
				trip.events_done[address] = trip.events_done[old]
				trip.events_done.erase(old)
			if trip.stop_visits.has(old):
				trip.stop_visits[address] = trip.stop_visits.get(address,0)+trip.stop_visits[old]
				trip.stop_visits.erase(old)
			if trip.signed_stop_id==old: trip.signed_stop_id = address
			var state: Dictionary = trip.roadside_state
			if state.has(old):
				state[address] = state[old]
				state.erase(old)
				var journal: Array = state.get("journal",[])
				var index := journal.find(old)
				if index>=0: journal[index] = address

static func valid_state(state: Variant) -> bool:
	if not state is Dictionary: return false
	for field in state:
		if not (field is String or field is StringName): return false
		var key := String(field)
		var value = state[field]
		if key in PET_LIMITS:
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(value) or value<0 or value>PET_LIMITS[key]: return false
		elif key=="journal":
			if not value is Array or value.size()>6: return false
			for address in value:
				if not address is String or not address.begins_with("event:") or not state.has(address): return false
		elif key in ["feeder", "stay", "pet_aboard"]:
			if not value is bool: return false
		elif key == "pet_mode":
			if not value is String or value not in PET_MODES: return false
		elif key == "pet_order":
			if not value is String or value not in ["follow","sit","stay","board"]: return false
		elif key in ["stay_x","stay_z","pet_x","pet_z"]:
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(value) or absf(value)>1e8: return false
		elif key.begins_with("find:"):
			if not is_same(value,true): return false
		elif key.begins_with("event:"):
			if not value is String or value.get_slice_count(":")!=2: return false
			var decision: String = value.get_slice(":",1)
			if decision not in ["help","observe"] and not ALTERNATIVES.has(decision): return false
			var id: String = value.get_slice(":",0)
			if not _events.has(id): return false
		else:
			return false
	return true

static func definition(id: String) -> Event:
	return _events.get(id)

static func choose(address: String, region: int, hour: float, sky: String) -> Event:
	var kind := address.get_slice(":",1)
	var pool: Dictionary = Regions.profile(region).event_pool
	var options := {}
	for key: String in pool:
		var template := definition(key)
		if template.scene_kind == kind and template.matches(region,hour,sky):
			options[key] = pool[key]
	var selected := Regions.choose(options,Stable.of(address))
	return definition(selected) if not selected.is_empty() else null

static func _current(trip) -> Event:
	var address: String = trip.current_stop_id
	if not address.begins_with("event:") or trip.events_done.has(address): return null
	var active: Dictionary = trip.get_meta("roadside_events",{})
	if active.has(address): return active[address]
	var climate: Dictionary = trip.local_conditions()
	return choose(address,climate.id,trip.hour,climate.weather)

static func abandoned_van(trip) -> bool:
	var template := _current(trip)
	return template != null and template.id==&"abandoned_van"

static func event_hint(trip) -> String:
	var template := _current(trip)
	if template: return "%s. %s" % [template.tr(template.title),template.tr(template.setup)]
	return ""

static func dress(site, address: String, trip) -> Event:
	if not trip or trip.events_done.has(address): return null
	var pos: Vector3 = site._map_point(Vector3.ZERO)
	var climate: Dictionary = site.world.Weather.sample(Vector2(pos.x,pos.z),trip.route_seed,trip.absolute_minutes())
	var template := choose(address,climate.id,trip.hour,climate.weather)
	if not template: return null
	var active: Dictionary = trip.get_meta("roadside_events",{})
	active[address] = template
	trip.set_meta("roadside_events",active)
	site.tree_exiting.connect(func(): active.erase(address),CONNECT_ONE_SHOT)
	template.furnish(site)
	var marker := Vector3(-1.5,0,1.9)
	site.box(marker+Vector3.UP*0.73,Vector3(0.1,1.46,0.1),site.WOOD)
	site.box(marker+Vector3.UP*1.35,Vector3(1.75,0.53,0.13),site.METAL)
	for side in [-1,1]:
		site.wall_label(marker+Vector3(0,1.35,side*0.07),0.0 if side==1 else PI,template.tr(template.title),0.0033)
	if template.id == &"letter":
		site.box(marker+Vector3(0,0.93,0.07),Vector3(0.3,0.36,0.02),site.CREAM)
	if template.id in [&"campfire",&"guitar",&"roadside_swap"]:
		for i in 7:
			site.box(Vector3(1.4+cos(i*TAU/7)*0.43,0.08,sin(i*TAU/7)*0.43),Vector3(0.23,0.16,0.22),site.METAL)

	return template

static func add_actions(trip, result: Dictionary) -> void:
	var template := _current(trip)
	if template:
		if template.cost.is_empty() or trip.inventory.amount(template.cost)>0:
			result.life_help = template.tr(template.action) + ("" if template.cost.is_empty() else " · "+template.tr(COSTS[template.cost]))
		result.life_observe = _tr("Отметить в дневнике")
	if trip.pet.is_empty(): return
	var state: Dictionary = trip.roadside_state
	if trip.water>0:
		if state.get("water",100)<95: result.life_water = _tr("Напоить · 1 вода")
		if state.get("bowl",0)<25: result.life_bowl = _tr("Наполнить миску · 1 вода")
	if not state.get("feeder",false) and trip.scrap>=2: result.life_feeder = _tr("Собрать автопоилку · 2 лома")
	result.life_pat = _tr("Погладить")
	if state.get("stay",false):
		result.life_call = _tr("Ко мне")
	else:
		result.life_stay = _tr("Ждать у машины")
	if trip.pet_energy>=10 and state.get("water",100)>=10:
		if state.get("fetch_until",0)<=trip.elapsed: result.life_fetch = _tr("Апорт")
		var cache_id := _nearby_cache(trip)
		if not cache_id.is_empty() and not state.has("find:"+cache_id):
			result.life_search = _tr("Искать")

static func _record(trip, template: Event, decision: String) -> void:
	var address: String = trip.current_stop_id
	trip.record_stop_visit(address)
	if not template: return
	var journal: Array = trip.roadside_state.get_or_add("journal",[])
	journal.erase(address)
	journal.append(address)
	if journal.size()>6: journal.pop_front()
	trip.roadside_state[address] = str(template.id)+":"+decision
	if template.once: trip.events_done[address] = template.scene_kind

static func record_alternative(trip, action: String) -> void:
	_record(trip,_current(trip),action)

static func _resolve(trip, help: bool) -> String:
	var template := _current(trip)
	if not template: return ""
	if help and not template.cost.is_empty():
		if not trip.inventory.remove(template.cost): return ""
	_record(trip,template,"help" if help else "observe")
	if not help: return template.tr("Дневник · %s. %s") % [template.tr(template.title),template.tr(template.setup)]
	trip._advance_clock(template.minutes/60.0)
	match template.reward:
		"coins": trip.coins += 4
		"reputation": trip.reputation += 1
		"tokens": trip.tokens += 1
		"fuel": trip.fuel = minf(100,trip.fuel+15)
		"rest": trip.restedness = minf(100,trip.restedness+6)
		"food","water","parts": trip.inventory.set_count(template.reward,trip.inventory.amount(template.reward)+1)
	return template.tr(template.outcome)

static func perform(trip, action: String) -> String:
	var valid := {}
	add_actions(trip,valid)
	if not valid.has(action): return ""
	var state: Dictionary = trip.roadside_state
	match action:
		"life_help","life_observe": return _resolve(trip,action=="life_help")
		"life_water":
			trip.water -= 1
			state.water = 100.0
			return _tr("Фляга опустела. Спутник довольно облизывается.")
		"life_bowl":
			trip.water -= 1
			state.bowl = 100.0
			return _tr("В миске свежая вода.")
		"life_feeder":
			trip.scrap -= 2
			state.feeder = true
			return _tr("Автопоилка подаёт воду из запасов машины.")
		"life_stay":
			state.stay = true
			state.pet_order = "stay"
			return _tr("Спутник ждёт у двери.")
		"life_call":
			state.stay = false
			state.pet_order = "follow"
			return _tr("Спутник бежит на зов.")
		"life_pat":
			state.attention = 100.0
			state.pat_until = trip.elapsed+0.03
			return _tr("Спутник жмётся к ладони.")
		"life_fetch":
			trip.pet_energy -= 5.0
			state.attention = 100.0
			state.stay = false
			state.fetch_until = trip.elapsed+0.06
			return _tr("Спутник бросился за палкой.")
		"life_search":
			state["find:"+_nearby_cache(trip)] = true
			state.stay = false
			state.search_until = trip.elapsed+0.05
			trip.pet_energy -= 10.0
			trip.scrap += 1
			return _tr("Под старой доской нашлась железка. Лом +1.")
	return ""

static func advance(trip, hours: float) -> void:
	if trip.pet.is_empty(): return
	var state: Dictionary = trip.roadside_state
	state.water = maxf(0,state.get("water",100.0)-hours*4.0)
	state.attention = maxf(0,state.get("attention",100.0)-hours*1.8)
	# Live companions must get to the tray first. Retain the old calculation
	# when advancing a trip without a physical world.
	var simulated: bool = trip.get_meta("pet_simulation",false)
	if not simulated and state.water<60 and state.get("feeder",false) and state.get("bowl",0)<=0 and trip.water>0:
		trip.water -= 1
		state.bowl = 100.0
	if not simulated and state.water<60 and state.get("bowl",0)>0:
		var amount := minf(state.bowl,100.0-state.water)
		state.water += amount
		state.bowl -= amount
	trip.pet_energy = maxf(0.0,trip.pet_energy-hours*(3.0 if minf(state.water,state.attention)<20 else 1.0))

static func pet_status(trip) -> String:
	var state: Dictionary = trip.roadside_state
	var warning := _tr("Спутник насторожился, рядом зверь.\n") if trip.get_meta("wildlife_until",0)>Time.get_ticks_msec() else ""
	if not _nearby_cache(trip).is_empty(): warning += _tr("Спутник чует тайник под доской. Попроси его искать.\n")
	var mode := _tr(PET_MODES.get(state.get("pet_mode","follow"),"Идёт рядом"))
	var water := _tr("Автопоилка") if state.get("feeder",false) else _tr("Миска с водой")
	return mode+"\n"+warning+_tr("Сытость %d · вода %d · внимание %d\n%s %d%% · корм %d%%") % [trip.pet_energy,state.get("water",100),state.get("attention",100),water,state.get("bowl",0),state.get("food_bowl",0)]

static func _nearby_cache(trip) -> String:
	var at: Vector3 = trip.get_meta("pet_cache",Vector3.INF)
	if not at.is_finite() or trip.observer_xz.distance_squared_to(Vector2(at.x,at.z))>25: return ""
	var address: String = trip.get_meta("pet_cache_id","")
	return "" if trip.roadside_state.has("find:"+address) else address

static func _sense(car,trip,pet: Node3D) -> void:
	var now := Time.get_ticks_msec()
	if now<trip.get_meta("pet_scan",0): return
	trip.set_meta("pet_scan",now+300)
	var fire := Vector3.INF
	var cache := Vector3.INF
	var nearest := 18.0*18.0
	var best := ""
	for site in pet.get_tree().get_nodes_in_group("roadward_stop_sites"):
		if not site.has_meta("pet_cache") or not car.road_world.is_ancestor_of(site): continue
		if site.plan.type=="Лагерь":
			var flame: Vector3 = site.to_global(site.plan.center+Vector3(-4.4,0.48,2.7))
			if flame.distance_squared_to(pet.global_position)<16: fire = flame
		if trip.roadside_state.has("find:"+site.site_id): continue
		var point: Vector3 = site.to_global(site.get_meta("pet_cache"))
		var distance := point.distance_squared_to(pet.global_position)
		if distance<nearest:
			nearest = distance
			cache = point
			best = site.site_id
	if is_instance_valid(car.road_world.camp) and car.road_world.camp.global_position.distance_squared_to(pet.global_position)<16:
		fire = car.road_world.camp.global_position
	trip.set_meta("pet_fire",fire)
	trip.set_meta("pet_cache",cache)
	trip.set_meta("pet_cache_id",best)

static func _bowls(car,pet: Node3D,state: Dictionary) -> void:
	if not pet.has_meta("bowls"):
		var tray := Node3D.new()
		tray.name = "PetBowls"
		pet.get_parent().add_child(tray)
		tray.position = Vector3(0.47,0.71,-0.43)
		var steel = car._material("#899191")
		for x in [-0.12,0.12]:
			car._part(tray,Vector3(x,0,0),Vector3(0.1,0.07,0.1),steel,car._wheel_mesh)
		var water = car._part(tray,Vector3(-0.12,0.036,0),Vector3(0.085,0.008,0.085),car._material("#75aeba"),car._wheel_mesh)
		var food = car._part(tray,Vector3(0.12,0.036,0),Vector3(0.085,0.008,0.085),car._material("#ae734c"),car._wheel_mesh)
		var bottle = car._part(tray,Vector3(-0.12,0.13,-0.12),Vector3(0.06,0.3,0.06),car._material("#56878c"),car._wheel_mesh)
		pet.visibility_changed.connect(func(): tray.visible = pet.visible)
		pet.set_meta("bowls",[water,bottle,food])
	var bowls: Array = pet.get_meta("bowls")
	bowls[0].visible = state.get("bowl",0)>0
	bowls[1].visible = state.get("feeder",false)
	bowls[2].visible = state.get("food_bowl",0)>0

static func pose_pet(car, trip) -> void:
	var pet: Node3D = car._pet_model
	var state: Dictionary = trip.roadside_state
	_bowls(car,pet,state)
	if car.passenger_view and car.remote_driver.has("pet_pose"):
		pet.transform = car.remote_driver.pet_pose
		return
	var asleep: bool = not car.on_foot and (trip.hour<6 or trip.hour>=21 or trip.pet_energy<20)
	var weather: String = car.road_world.last_weather
	var clock := Time.get_ticks_msec()*0.001
	pet.rotation.x = 0.0
	pet.rotation.z = 0.0
	if trip.get_meta("wildlife_until",0)>Time.get_ticks_msec():
		pet.rotation.y += sin(clock*7.0)*0.4
		pet.rotation.x = -0.16
	elif asleep:
		pet.rotation.z = PI*0.4
		pet.position.y -= 0.07
	elif state.get("pat_until",0)>trip.elapsed:
		pet.rotation.z = sin(clock*6)*0.24
	elif not trip.music.is_empty():
		pet.rotation.x = sin(clock*7)*0.08
	elif weather in ["Гроза","Метель","Ливень"]:
		pet.rotation.x = 0.23
	if not car.on_foot: return
	_sense(car,trip,pet)
	var fire: Vector3 = trip.get_meta("pet_fire",Vector3.INF)
	var cache: Vector3 = trip.get_meta("pet_cache",Vector3.INF)
	if state.get("stay",false):
		pet.global_position = car.to_global(Vector3(1.6,0,0))
	elif state.get("fetch_until",0)>trip.elapsed:
		var progress := 1.0-clampf((state.fetch_until-trip.elapsed)/0.06,0,1)
		pet.position += Vector3.FORWARD.rotated(Vector3.UP,car._look.x)*sin(progress*PI)*4
		if progress>0.5: pet.rotation.y += PI
	elif state.get("search_until",0)>trip.elapsed:
		pet.rotation.x = 0.6
		pet.position += Vector3(cos(clock*2),0,sin(clock*2))*1.6
	elif fire.is_finite() or cache.is_finite():
		var target := fire if fire.is_finite() else cache
		var offset: Vector3 = pet.get_parent().to_local(target)-pet.position
		offset.y = 0
		pet.rotation.y = atan2(-offset.x,-offset.z)
		if fire.is_finite():
			pet.rotation.x = -0.07
			if offset.length()<1.55: pet.position -= offset.normalized()*(1.55-offset.length())
		else:
			pet.rotation.x = 0.32
			pet.position += offset.limit_length(1.25)
	var point := pet.global_position
	var sample: Vector3 = pet.get_meta("pet_ground",Vector3.INF)
	var now := Time.get_ticks_msec()
	if now>=pet.get_meta("pet_ground_until",0) or Vector2(point.x-sample.x,point.z-sample.z).length_squared()>0.1*0.1:
		point.y = car.road_world.ground_height(point.x,point.z)
		pet.set_meta("pet_ground",point)
		pet.set_meta("pet_ground_until",now+250)
	else:
		point.y = sample.y
	pet.global_position = point

static func notes(trip) -> String:
	var entries := PackedStringArray()
	for address: String in trip.roadside_state.get("journal",[]):
		var memory: String = trip.roadside_state[address]
		var event := definition(memory.get_slice(":",0))
		if not event: continue
		var decision := memory.get_slice(":",1)
		var detail: String = ALTERNATIVES.get(decision,event.outcome if decision=="help" else event.setup)
		entries.append("%s · %s" % [event.tr(event.title),event.tr(detail)])
	return "" if entries.is_empty() else _tr("\n\nВстречи в пути\n")+"\n".join(entries)
