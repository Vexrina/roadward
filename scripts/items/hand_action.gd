extends RefCounted
## Both the prompt and the authoritative commit use the same physical checks.

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const Care := preload("res://scripts/items/vehicle_service.gd")
const RestStops := preload("res://scripts/world/rest_stops.gd")
const Actions := preload("res://scripts/items/item_actions.gd")
const Siphon := preload("res://scripts/items/siphon.gd")

static func _disabled(label: String) -> Dictionary:
	return {"verb":"", "label":label}

static func _action(verb: String, label: String, seconds: float, gesture: String) -> Dictionary:
	return {"verb":verb,"label":label,"seconds":seconds,"gesture":gesture}

static func _aim(origin: Vector3, direction: Vector3, target: Vector3, radius: float) -> bool:
	var eye := origin + Vector3.UP*1.5
	var offset := target - eye
	if offset.length_squared() > 3.5 * 3.5 or offset.dot(direction) <= 0.0: return false
	var projected := direction * offset.dot(direction)
	return offset.distance_squared_to(projected) <= radius*radius

static func _fishing_area(origin: Vector3) -> String:
	return "rod:%d:%d" % [floori(origin.x/20.0), floori(origin.z/20.0)]

static func _at_dock(game: Node, origin: Vector3, direction: Vector3) -> bool:
	for target in game.get_tree().get_nodes_in_group("roadward_interactable"):
		if target.kind != "fishing" or not game.is_ancestor_of(target): continue
		if target.is_visible_in_tree() and _aim(origin,direction,target.global_position,1.15): return true
	return false

static func _tree(game, tool: Stack, origin: Vector3, direction: Vector3) -> Dictionary:
	var eye := origin+Vector3.UP*1.5
	var ray := PhysicsRayQueryParameters3D.create(eye,eye+direction*3.5,2)
	var hit: Dictionary = game.car.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty(): return {}
	var id: String = hit.collider.get_meta("stop_id","")
	if not RestStops.tree_ready(game.journey,id,tool): return {}
	var offer := _action("clear_tree",game.journey.tr(RestStops.Definitions.tree.action),2.6,"repair")
	offer.site = id
	return offer

static func dismantle(trip, stack: Stack) -> Dictionary:
	if not stack or stack.place!="hand" or stack.badges or stack.heavy() or stack.canister(): return {}
	if stack.def.group not in ["material","part","tool"] or stack.id=="scrap": return {}
	return _action("salvage",trip.tr("Разобрать на лом"),1.2,"repair")

static func plan(game, stack: Stack, origin: Vector3, direction: Vector3, walking: bool) -> Dictionary:
	if not stack or stack.place != "hand" or not origin.is_finite() or not direction.is_normalized(): return {}
	var trip = game.journey
	var car = game.car
	if stack.freshness <= 0.0: return _disabled(trip.tr("Испорчено"))
	if stack.def.durability > 0 and stack.durability <= 0: return _disabled(trip.tr("Нужен ремонт на верстаке"))
	var verb: String = stack.def.use.get("action","")
	if verb in ["eat","drink"]:
		var gesture: String = stack.def.use.get("animation",verb)
		return _action(verb, trip.tr("Есть" if verb == "eat" else "Пить"), 1.65 if gesture == verb else 1.85, gesture)
	if Catalog.is_media(stack.id):
		if walking: return _disabled(trip.tr("Сядьте в машину"))
		return _action("record",trip.tr("Поставить в плеер"),1.1,"collect")
	if stack.def.group == "keepsake":
		if not trip.at_stop() and trip.current_stop_id.is_empty(): return _disabled(trip.tr("Обмен на остановке"))
		if walking and origin.distance_to(car.global_position)>32: return _disabled(trip.tr("Подойдите к машине"))
		return _action("exchange",trip.tr("Обменять на жетон"),1.1,"collect")
	if walking and (stack.id=="hose" or stack.canister()):
		var siphon := Siphon.plan(game,stack,origin,direction)
		if not siphon.is_empty(): return siphon
	if stack.id in Care.WHEEL_TOOLS or stack.id in Care.WASH_TOOLS:
		return Care.plan(game,stack,origin,direction,walking)
	if walking and stack.id in RestStops.TREE_TOOLS:
		var tree := _tree(game,stack,origin,direction)
		if not tree.is_empty(): return tree
	if stack.def.group == "part" and stack.id != "parts" and Catalog.valid_item(stack.id):
		return _action("spares",trip.tr("В запас деталей"),1.1,"collect")
	if stack.def.group == "material" and stack.id != "scrap":
		return dismantle(trip,stack)
	if stack.id in ["pliers","file","awl","drivers"]:
		if trip.scrap < 1: return _disabled(trip.tr("Нужен лом"))
		return _action("make_part",trip.tr("Собрать запчасть"),2.0,"repair")
	if stack.id not in ["wrench","ratchet","rod"]: return {}
	if not walking: return _disabled(trip.tr("Выйдите из машины"))
	if stack.id == "rod":
		var activities: Dictionary = trip.actions()
		if activities.has("cast_fishing") and _at_dock(game,origin,direction):
			return _action("cast",trip.tr("Забросить"),1.4,"point")
		if activities.has("reel_surface"): return _disabled(trip.tr("Выберите глубину у мостков"))
		if trip.gathered.has(_fishing_area(origin)): return _disabled(trip.tr("Здесь больше не клюёт"))
		if absf(direction.y)>.94 or direction.y>.4 or not game.world.can_fish(origin,direction):
			return _disabled(trip.tr("Посмотрите на мостки" if activities.has("cast_fishing") else "Посмотрите на воду"))
		return _action("fish",trip.tr("Забросить"),3.2,"point")
	if absf(car.speed)>0.1: return _disabled(trip.tr("Остановите машину"))
	if stack.id in ["wrench","ratchet"]:
		if not _aim(origin,direction,car.to_global(Vector3(0,1.05,-1.7)),1.0):
			return _disabled(trip.tr("Подойдите к капоту"))
		if not car.vehicle_state.hood: return _disabled(trip.tr("Откройте капот"))
		if trip.parts < 1: return _disabled(trip.tr("Нужна запчасть"))
		if not trip.actions().has("service"): return _disabled(trip.tr("Машина исправна"))
		return _action("service",trip.tr("Чинить"),2.8,"service")
	return {}

static func apply(game, stack: Stack, verb: String, origin: Vector3, offer := {}) -> String:
	var trip = game.journey
	var bag = trip.inventory
	match verb:
		"eat","drink":
			return Actions.eat(trip,stack)
		"exchange":
			if not bag.consume(stack): return ""
			trip.tokens += 1
			return trip.tr("Получен жетон.")
		"spares","salvage":
			if not bag.consume(stack): return ""
			if verb == "spares": trip.parts += 1
			else: trip.scrap += 1
			return trip.tr("Получена запчасть." if verb == "spares" else "Получен лом · 1")
		"make_part":
			stack.durability -= 1
			trip.scrap -= 1
			trip.parts += 1
			return trip.tr("В запасе появилась исправная деталь.")
		"wash","patch","inflate","spare":
			return Care.complete(trip,stack,offer)
		"siphon":
			return Siphon.complete(trip,stack,offer)
		"clear_tree":
			return RestStops.clear_tree(trip,offer.get("site",""),stack)
		"service","cast":
			stack.durability -= 1
			bag.revision += 1
			return trip.act("service" if verb == "service" else "cast_fishing")
		"fish":
			if not bag.add("fish"): return trip.tr("Освободите место в рюкзаке.")
			stack.durability -= 1
			trip.gathered[_fishing_area(origin)] = true
			trip._advance_clock(0.1)
			return trip.tr("Улов · рыба × 1")
		"record":
			var title: String = Catalog.RECORDS[stack.id.get_slice("@",1).to_int()]
			if not game.car.play_record(title,0,Catalog.base(stack.id)): return trip.tr("Плеер не прочитал запись.")
			trip.music = title
			return trip.tr("В плеере · ") + title
	return ""
