extends RefCounted

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Recipe := preload("res://scripts/items/recipe.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const STATIONS := {"fire":"Костёр","craft":"Походная плита","stove":"Плита в фургоне"}
const TOOLS := {"board":"Доска","pan":"Сковорода","pot":"Кастрюля","mug":"Кружка"}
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
	match state.get("phase"):
		"raw": return recipe.chop or recipe.minutes > 0
		"cut": return recipe.chop and recipe.minutes > 0
		"loaded","heating": return recipe.minutes > 0
		"ready": return recipe.minutes == 0
	return false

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
	if station == "craft" and recipe.minutes > 0: tools.append("stove")
	return tools

static func can_start(trip, station: String, recipe: Recipe) -> bool:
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
	var stage: String = trip.tr({"raw":"на доске","cut":"нарезано","loaded":"в посуде","ready":"готово","burnt":"подгорело","heating":"на огне"}[phase])
	if phase == "heating":
		stage += trip.tr(" · ещё %d мин") % ceili(recipes()[state.dish].minutes-(trip.elapsed-state.started)*60)
	return "%s · %s · %s" % [trip.tr(STATIONS[state.station]),Catalog.label(state.dish),stage]

static func choices(trip, station: String, actions: Dictionary) -> void:
	if station not in STATIONS or absf(trip.drive_speed) > 0.5: return
	if station == "stove" and not trip.vehicle_config.has_stove: return
	var bag = trip.inventory
	var state: Dictionary = bag.cooking
	if not state.is_empty() and station == "craft" and state.station == "fire" and (state.stop != trip.current_stop_id or absf(state.distance-trip.distance) > 26):
		actions["kit/clear"] = trip.tr("Оставить блюдо у костра")
		return
	if bag.carrying_fuel(): return
	if state.is_empty():
		for id: String in recipes():
			var recipe: Recipe = recipes()[id]
			if can_start(trip,station,recipe):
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
