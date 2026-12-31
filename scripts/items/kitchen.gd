extends RefCounted

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Recipe := preload("res://scripts/items/recipe.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const STATIONS := {"fire":"Костёр","craft":"Походная плита","stove":"Плита в фургоне","oven":"Печь","table":"Столешница"}
const MAX_TRANSFER := 10.0
const POSITION_TOLERANCE := 0.6
const TOOLS := {"board":"Доска","pan":"Сковорода","pot":"Кастрюля","mug":"Кружка","knife":"Нож","stove":"Горелка"}
static var _recipes: Dictionary = {}

static func recipes() -> Dictionary:
	if _recipes.is_empty():
		var files := ResourceLoader.list_directory("res://data/recipes")
		files.sort()
		for file: String in files:
			if file.ends_with(".tres"):
				_recipes[file.get_basename()] = load("res://data/recipes/"+file)
	return _recipes

static func valid_state(state: Variant) -> bool:
	if not state is Dictionary: return false
	if state.is_empty(): return true
	if not recipes().has(state.get("dish")) or not STATIONS.has(state.get("station")): return false
	if not Stack.number(state.get("started"),0,1e9) or not Stack.number(state.get("distance"),0,1e9) or not state.get("stop") is String: return false
	var recipe: Recipe = recipes()[state.dish]
	if recipe.has_station_rules() and state.get("phase")!="stages": return false
	match state.get("phase"):
		"stages":
			if not _valid_locations(recipe,state): return false
			if not Stack.number(state.get("index"),0,recipe.steps.size()-1,true): return false
			if not Stack.number(state.get("graded"),0,state.index,true): return false
			return Stack.number(state.get("score"),0,state.graded)
		"raw": return recipe.chop or recipe.minutes > 0
		"cut": return recipe.chop and recipe.minutes > 0
		"loaded","heating": return recipe.minutes > 0
		"ready": return recipe.minutes == 0
	return false

static func _point(raw: Variant) -> Vector3:
	if not raw is Array or raw.size()!=3: return Vector3.INF
	for value in raw:
		if not Stack.number(value,-1e8,1e8): return Vector3.INF
	return Vector3(raw[0],raw[1],raw[2])

# Keep the original station and coordinates as the fallback for every step.
# Only additional fixed stations need new fields in the saved portion.
static func _valid_locations(recipe: Recipe, state: Dictionary) -> bool:
	var origin := _point(state.get("at"))
	if not origin.is_finite() or not state.get("places",{}) is Dictionary: return false
	var places: Dictionary = state.get("places",{})
	var order := recipe.stations(state.station)
	if order.is_empty() or order[0]!=state.station: return false
	var required := {}
	for station in order:
		if station==state.station: continue
		if station not in STATIONS or station in ["craft","stove"] or state.station in ["craft","stove"]: return false
		var destination := _point(places.get(station))
		if not destination.is_finite() or origin.distance_to(destination)>MAX_TRANSFER: return false
		required[station] = true
	return required.size()==places.size()

static func route_label(recipe: Recipe) -> String:
	if not recipe.has_station_rules(): return ""
	var titles := PackedStringArray()
	for station in recipe.stations("table"):
		titles.append(recipe.tr(STATIONS.get(station,station)))
	return " → ".join(titles)

static func ingredients(recipe: Recipe) -> String:
	var titles := PackedStringArray()
	for id: String in recipe.ingredients:
		var count: int = recipe.ingredients[id]
		titles.append(Catalog.label(id) + (" × %d" % count if count > 1 else ""))
	return ", ".join(titles)

static func _tools(recipe: Recipe, station: String) -> Array:
	var tools := [recipe.utensil]
	if recipe.chop:
		if recipe.utensil != "board": tools.append("board")
		tools.append("knife")
	for step in recipe.sequence(station):
		if step.station in ["craft","table"] and step.action=="heat" and "stove" not in tools: tools.append("stove")
		if not tools.has(step.tool): tools.append(step.tool)
	return tools

static func can_start(trip, station: String, recipe: Recipe, nearby := {}) -> bool:
	if recipe.has_station_rules():
		var order := recipe.stations(station)
		if order.is_empty() or order[0]!=station: return false
		for place in order:
			if place!=station and not nearby.has(place): return false
	for id: String in recipe.ingredients:
		if trip.inventory.amount(id) < recipe.ingredients[id]: return false
	for id: String in _tools(recipe,station):
		var tool: Stack = trip.inventory.usable_tool(id)
		if not tool: return false
	return true

static func _phase(trip) -> String:
	var state: Dictionary = trip.inventory.cooking
	if state.phase != "heating": return state.phase
	var recipe: Recipe = recipes()[state.dish]
	var minutes: float = (trip.elapsed - state.started) * 60.0
	if minutes >= recipe.minutes + 10 - 0.00001: return "burnt"
	if minutes >= recipe.minutes - 0.00001: return "ready"
	return "heating"

static func status(trip) -> String:
	var state: Dictionary = trip.inventory.cooking
	if state.is_empty(): return ""
	var phase := _phase(trip)
	if phase == "stages":
		var step := current_step(trip)
		return "%s · %s · %d/%d · %s" % [trip.tr(STATIONS[step.station]), Catalog.label(state.dish),
			int(state.index)+1, recipes()[state.dish].steps.size(), trip.tr(step.label)]
	var stage: String = trip.tr({"raw":"на доске","cut":"нарезано","loaded":"в посуде","ready":"готово","burnt":"подгорело","heating":"на огне"}[phase])
	if phase == "heating":
		stage += trip.tr(" · ещё %d мин") % ceili(recipes()[state.dish].minutes-(trip.elapsed-state.started)*60)
	return "%s · %s · %s" % [trip.tr(STATIONS[state.station]),Catalog.label(state.dish),stage]

static func choices(trip, station: String, actions: Dictionary) -> void:
	if station not in STATIONS or absf(trip.drive_speed) > 0.5: return
	if station == "stove" and not trip.vehicle_config.has_stove: return
	var bag = trip.inventory
	var state: Dictionary = bag.cooking
	if state.get("phase") == "stages":
		if station == "craft": actions["kit/clear"] = trip.tr("Оставить блюдо и освободить посуду")
		return
	if not state.is_empty() and station == "craft" and state.station == "fire" and (state.stop != trip.current_stop_id or absf(state.distance-trip.distance) > 26):
		actions["kit/clear"] = trip.tr("Оставить блюдо у костра")
		return
	if bag.carrying_fuel(): return
	if state.is_empty():
		for id: String in recipes():
			var recipe: Recipe = recipes()[id]
			if not recipe.has_station_rules() and can_start(trip,station,recipe):
				actions["kit/start/"+id] = Catalog.label(id)+" · "+ingredients(recipe)
		return
	if station != state.station: return
	if station == "fire" and (state.stop != trip.current_stop_id or absf(state.distance-trip.distance) > 26): return
	var recipe: Recipe = recipes()[state.dish]
	match _phase(trip):
		"raw","cut":
			if recipe.chop and state.phase == "raw": actions["kit/chop"] = trip.tr("Нарезать")
			else: actions["kit/load"] = trip.tr("В посуду · ")+trip.tr(TOOLS[recipe.utensil])
		"loaded": actions["kit/heat"] = trip.tr("Поставить на огонь")
		"heating": actions["kit/stir"] = trip.tr("Помешивать до готовности")
		"ready":
			actions["kit/serve"] = trip.tr("Переложить в посуду")
			if recipe.serve_in_thermos and bag.empty_thermos(): actions["kit/insulate"] = trip.tr("Перелить в термос")
	actions["kit/clear"] = trip.tr("Очистить посуду")

static func perform(trip, station: String, action: String) -> String:
	var bag = trip.inventory
	var state: Dictionary = bag.cooking
	var verb := action.get_slice("/",1)
	if verb == "start":
		var id := action.get_slice("/",2)
		var recipe: Recipe = recipes()[id]
		if recipe.has_station_rules(): return ""
		for ingredient in recipe.ingredients: bag.remove(ingredient,recipe.ingredients[ingredient])
		for tool in _tools(recipe,station): bag.usable_tool(tool).durability -= 1
		bag.cooking = {"dish":id,"station":station,"phase":"raw" if recipe.chop or recipe.minutes else "ready",
			"started":trip.elapsed,"stop":trip.current_stop_id,"distance":trip.distance}
		bag.revision += 1
		return status(trip)
	var recipe: Recipe = recipes()[state.dish]
	match verb:
		"chop":
			trip.item_animation = "chop"
			state.phase = "cut" if recipe.minutes else "ready"
		"load":
			state.phase = "loaded"
		"heat":
			state.phase = "heating"
			state.started = trip.elapsed
		"stir":
			trip.item_animation = "stir"
			trip._advance_clock(maxf(0,state.started + recipe.minutes/60.0 - trip.elapsed))
		"serve","insulate":
			var dish := Stack.new(state.dish)
			dish.insulated = verb == "insulate"
			if dish.insulated:
				bag.replace_contents(bag.empty_thermos(),dish)
			elif not bag.insert(dish,"pack"):
				return trip.tr("Освободите место в рюкзаке.")
			trip.item_animation = "pour"
			bag.cooking = {}
			return dish.summary()
		"clear":
			bag.cooking = {}
			bag.revision += 1
			return trip.tr("Посуда снова чистая.")
	bag.revision += 1
	return status(trip)

static func _step(state: Dictionary) -> Dictionary:
	if state.get("phase")!="stages": return {}
	return recipes()[state.dish].sequence(state.station)[int(state.index)]

static func location(state: Dictionary, station: String) -> Vector3:
	return _point(state.at if state.station==station else state.get("places",{}).get(station))

static func at_station(state: Dictionary, station: String, point: Vector3) -> bool:
	if not point.is_finite() or _step(state).get("station")!=station: return false
	# The built-in stove travels with the only car in the journey.
	if station == "stove": return true
	return point.distance_to(location(state,station)) < POSITION_TOLERANCE

static func guidance(trip, point: Vector3) -> String:
	var step := current_step(trip)
	if step.is_empty(): return ""
	var target := location(trip.inventory.cooking,step.station)
	return trip.tr("Дальше · %s, %d м. Подойдите и выберите «Продолжить готовку».") % [
		trip.tr(STATIONS[step.station]),roundi(point.distance_to(target))]

static func legacy_station(trip, station: String) -> bool:
	var state: Dictionary = trip.inventory.cooking
	if state.is_empty() or state.phase == "stages" or station not in STATIONS or station == "craft": return false
	if state.station == "craft": return true
	if state.station != station: return false
	return station != "fire" or (state.stop==trip.current_stop_id and absf(state.distance-trip.distance)<=26)

static func resume_legacy(trip, station: String, point: Vector3) -> bool:
	# Old saves already paid for the ingredients and the wear on their tools.
	if not point.is_finite() or not legacy_station(trip,station): return false
	var state: Dictionary = trip.inventory.cooking
	var recipe: Recipe = recipes()[state.dish]
	var phase := _phase(trip)
	var next: String = {"raw":"place","cut":"load","loaded":"heat","heating":"stir","ready":"serve","burnt":"serve"}.get(phase,"")
	var index := recipe.steps.find(next)
	if index<0: return false
	state.phase = "stages"
	state.station = station
	state.at = [point.x,point.y,point.z]
	state.index = index
	state.graded = 1 if phase=="burnt" else 0
	state.score = 0.0
	trip.inventory.revision += 1
	return true

static func begin_stages(trip, station: String, point: Vector3, id: String, nearby := {}) -> bool:
	var bag = trip.inventory
	if not bag.cooking.is_empty() or bag.carrying_fuel() or not point.is_finite(): return false
	if station not in STATIONS or station == "craft" or not recipes().has(id): return false
	if station == "stove" and not trip.vehicle_config.has_stove: return false
	var recipe: Recipe = recipes()[id]
	if not can_start(trip,station,recipe,nearby): return false
	var state := {"dish":id,"station":station,"at":[point.x,point.y,point.z],
		"phase":"stages","started":trip.elapsed,"distance":trip.distance,"stop":trip.current_stop_id,
		"index":0,"graded":0,"score":0.0}
	var places := {}
	for other in recipe.stations(station):
		if other==station: continue
		if not nearby.get(other) is Vector3: return false
		var destination: Vector3 = nearby[other]
		places[other] = [destination.x,destination.y,destination.z]
	if not places.is_empty(): state.places = places
	if not _valid_locations(recipe,state): return false
	# Consume exactly once. Save the station and index so leaving the overlay
	# cannot dupe ingredients and a reloaded pot resumes at the same step.
	for ingredient: String in recipe.ingredients:
		bag.remove(ingredient,recipe.ingredients[ingredient])
	for tool: String in _tools(recipe,station):
		bag.usable_tool(tool).durability -= 1
	bag.cooking = state
	bag.revision += 1
	return true

static func current_step(trip) -> Dictionary:
	return _step(trip.inventory.cooking)

static func quality(state: Dictionary) -> String:
	if state.get("graded",0) == 0: return "normal"
	var score: float = state.score / float(state.graded)
	if score >= 0.8: return "perfect"
	return "burned" if score < 0.28 else "normal"

static func finish_stage(trip, score: float, insulated := false, station := "", point := Vector3.INF) -> String:
	var bag = trip.inventory
	var state: Dictionary = bag.cooking
	var step := current_step(trip)
	if step.is_empty() or not is_finite(score): return ""
	if (state.has("places") or not station.is_empty()) and not at_station(state,station,point): return ""
	var recipe: Recipe = recipes()[state.dish]
	if step.action == "serve":
		var dish := Stack.new(state.dish)
		dish.quality = quality(state)
		if insulated and recipe.serve_in_thermos and bag.empty_thermos():
			dish.insulated = true
			bag.replace_contents(bag.empty_thermos(),dish)
		elif not bag.insert(dish,"pack"):
			return trip.tr("Освободите место в рюкзаке.")
		bag.cooking = {}
		return dish.summary()
	if step.input in ["rhythm","stir","fire"] and score >= 0:
		state.score += clampf(score,0,1)
		state.graded += 1
	if step.action == "wait":
		trip._advance_clock(maxf(0, state.started + recipe.minutes/60.0 - trip.elapsed))
	state.index += 1
	bag.revision += 1
	return status(trip)
