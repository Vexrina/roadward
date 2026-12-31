extends RefCounted
## A van owns a small, shared reserve. A passenger's inventory view only
## supplies the tools. The driver's location and tank play no part in it.

const Stack := preload("res://scripts/items/item_stack.gd")
const LITRES := 5.0
const REACH := 3.5

static func mark(world, batch: Array, body: StaticBody3D, filler: Vector3) -> void:
	# Both van variants face local -Z. Only the actual van collider is a source.
	body.set_meta("fuel_port",filler-body.position)
	world._put(batch,0,filler,Vector3(.048,.22,.21),Color("d9a95a"))
	world._put(batch,2,filler+Vector3.LEFT*.025,Vector3(.067,.164,.16),Color("302f2c"))
	world._put(batch,0,filler+Vector3.LEFT*.058,Vector3(.026,.04,.119),Color("a39c83"))

static func remaining(trip, site: String) -> float:
	if site.begins_with("rest:van:"):
		# Old saves paid fuel directly into the car instead of giving the relay.
		if trip.events_done.get(site,"")=="road/drain": return 0.0
	elif site.begins_with("event:breakdown:"):
		if trip.events_done.has(site): return 0.0
		var active: Dictionary = trip.get_meta("roadside_events",{})
		if not active.get(site) or active[site].id!=&"abandoned_van": return 0.0
	else: return 0.0
	var left = trip.gathered.get("hose:"+site,LITRES)
	# The original one-shot event wrote true. Never treat it as one litre.
	if typeof(left) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(left): return 0.0
	return clampf(left,0,LITRES)

static func target(car, origin: Vector3, direction: Vector3) -> StaticBody3D:
	if not origin.is_finite() or not direction.is_normalized(): return null
	var eye := origin+Vector3.UP*1.5
	var ray := PhysicsRayQueryParameters3D.create(eye,eye+direction*REACH,6)
	var hit: Dictionary = car.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or not hit.collider.has_meta("fuel_port"): return null
	return hit.collider

static func _hint(label: String) -> Dictionary:
	return {"verb":"","label":label}

static func _offer(trip, item: Stack, site: String) -> Dictionary:
	var bag = trip.inventory
	if not item or item!=bag.in_hand() or (item.id!="hose" and not item.canister()): return {}
	var left := remaining(trip,site)
	if left<=0: return _hint(trip.tr("В баке фургона пусто."))
	var can: Stack = bag.can_at("hand")
	if not can: return _hint(trip.tr("Возьмите канистру в руки"))
	if can.fuel_type!="petrol" or bag.fuel_type!=can.fuel_type:
		return _hint(trip.tr("Нужна канистра для бензина"))
	var amount := minf(left,can.capacity()-can.liters)
	if amount<=0: return _hint(trip.tr("Канистра полна"))
	# A 20 l can needs both hands to carry. Draw the hose from the belt
	# while the can is lowered. A hose left in shared cargo is out of reach.
	var hose: Stack
	for stack: Stack in bag.stacks:
		if stack.place=="hand" and stack!=can and stack.id!="hose":
			return _hint(trip.tr("Освободите руку для шланга"))
		if stack.id!="hose" or stack.place not in ["hand","belt"]: continue
		if not hose or stack.place=="hand" or hose.durability<=0: hose = stack
		if stack.place=="hand": break
	if not hose: return _hint(trip.tr("Возьмите шланг в руку или на пояс"))
	if hose.durability<=0: return _hint(trip.tr("Почините шланг на верстаке"))
	return {"verb":"siphon","gesture":"siphon","site":site,"can":can.uid,"hose":hose.uid,
		"amount":amount,"seconds":.8+amount,"can_id":can.id,
		"label":trip.tr("Слить шлангом в канистру · %.1f л") % amount}

static func plan(game, item: Stack, origin: Vector3, direction: Vector3) -> Dictionary:
	var body := target(game.car,origin,direction)
	if not body: return {}
	var tap := body.to_global(body.get_meta("fuel_port"))
	var offset := body.to_local(origin)
	if offset.x>-.6 or tap.distance_to(origin+Vector3.UP) > REACH:
		return _hint(game.journey.tr("Подойдите к лючку на левом борту фургона"))
	var offer := _offer(game.journey,item,body.get_meta("stop_id",""))
	offer.tap = tap
	return offer

static func complete(trip, item: Stack, offer: Dictionary) -> String:
	var site: String = offer.get("site","")
	var now := _offer(trip,item,site)
	if now.get("verb","")!="siphon": return ""
	for field in ["can","hose","amount"]:
		if now[field]!=offer.get(field): return ""
	var bag = trip.inventory
	var can: Stack = bag.find(now.can)
	var hose: Stack = bag.find(now.hose)
	var left := maxf(0,remaining(trip,site)-now.amount)
	trip.gathered["hose:"+site] = left if left>0 else true
	can.liters = minf(can.capacity(),can.liters+now.amount)
	hose.durability -= 1
	bag.revision += 1
	trip.item_animation = "siphon"
	trip.record_stop_visit(site)
	return trip.tr("В канистре %.1f из %.0f л · в фургоне осталось %.1f л") % [can.liters,can.capacity(),left]
