extends RefCounted

const Kitchen := preload("res://scripts/items/kitchen.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const MARKET := ["egg","potato","herbs","coffee","carrot","milk","bread","honey","berries","fish","oats","nuts","pears","rusks",
	"hikers_pack","expedition_pack","boots","jacket","spray","coolbag","hose","empty_thermos",
	"wash_bucket","sponge","air_pump","spare_wheel","tire_patch","bicycle"]
const COLORS := [Color("#ac5035"),Color("#e7ab54"),Color("#417769"),Color("#356399"),Color("#854c75")]

static func _move(actions: Dictionary, stack: Stack, target: String, label: String) -> void:
	actions["kit/move/%d/%s" % [stack.uid,target]] = stack.tr(label) + " · " + Catalog.label(stack.id)

static func _clothes(trip, actions: Dictionary, stack: Stack) -> void:
	var bag = trip.inventory
	var title := Catalog.label(stack.id)
	if stack.place == "worn":
		if bag.fits(stack,"pack"): _move(actions,stack,"pack","Снять")
		if bag.usable_tool("spray"):
			actions["kit/dye/%d"%stack.uid] = trip.tr("Перекрасить · ") + title
			actions["kit/trim/%d"%stack.uid] = trip.tr("Окрасить отделку · ") + title
		if stack.def.equip_slot in ["head","torso","back"]:
			for pin: String in trip.badges:
				var index: int = trip.BADGES.find(pin)
				if index < 0: continue
				if index in stack.badges:
					actions["kit/unpin/%d/%d"%[stack.uid,index]] = trip.tr("Снять · ") + trip.tr(pin)
				elif stack.badges.size() < 6 and index not in bag.reserved_pins() and not bag.stacks.any(func(s): return index in s.badges):
					actions["kit/pin/%d/%d"%[stack.uid,index]] = "%s · %s" % [title,trip.tr(pin)]
	elif stack.place in ["pack","hand","belt"]:
		if bag.fits(stack,"worn"): _move(actions,stack,"worn","Надеть")
		if trip.at_stop() and stack.badges.is_empty() and bag.stacks.any(func(s): return s != stack and s.def.equip_slot == stack.def.equip_slot):
			actions["kit/sell/%d"%stack.uid] = trip.tr("Продать · %s · %d мон.") % [title,stack.def.value]

static func _backpack(trip, actions: Dictionary, stack: Stack) -> void:
	var bag = trip.inventory
	if absf(trip.drive_speed) <= 0.5 and (trip.walking_station == -2 or bag.is_passenger()):
		if bag.cabin_storage(stack.place) and bag.fits(stack,"hand"):
			_move(actions,stack,"hand","Забрать")
		if stack.place == "hand":
			for place: String in bag.cargo_points:
				if bag.cabin_storage(place) and bag.fits(stack,place): _move(actions,stack,place,bag.PLACES[place])
	if stack.place not in ["pack","belt","hand","legacy"]: return
	for target: String in ["pack","belt","hand"]:
		if stack.place != target and bag.fits(stack,target):
			_move(actions,stack,target,bag.PLACES.get(target,target))
	var title := Catalog.label(stack.id)
	if stack.freshness <= 0:
		actions["kit/discard/%d"%stack.uid] = trip.tr("Выбросить · ")+title
		if trip.pet: actions["kit/feed/%d"%stack.uid] = trip.tr("Покормить спутника · ")+title
		if trip.garden and trip._at_camp(): actions["kit/compost/%d"%stack.uid] = trip.tr("Удобрить грядку · ")+title
	elif stack.def.use.get("action") in ["eat","drink"]:
		actions["kit/consume/%d"%stack.uid] = (trip.tr("Выпить · ") if stack.def.use.action == "drink" else trip.tr("Съесть · "))+title

static func _cargo(trip, actions: Dictionary, place: String) -> void:
	var bag = trip.inventory
	if not bag.cargo_points.has(place): return
	for stack: Stack in bag.stacks:
		if stack.place == "hand" and bag.fits(stack,place):
			_move(actions,stack,place,"Положить")
			actions["kit/strap/%d/%s"%[stack.uid,place]] = trip.tr("Закрепить · ")+Catalog.label(stack.id)
		elif stack.place == place:
			if bag.fits(stack,"hand"): _move(actions,stack,"hand","Забрать")
			if not stack.secured: actions["kit/strap/%d/%s"%[stack.uid,place]] = trip.tr("Притянуть · ")+Catalog.label(stack.id)

static func _fuel(trip, actions: Dictionary, kind: String) -> void:
	var bag = trip.inventory
	var can: Stack = bag.can_at("hand")
	if kind == "counter" and not can:
		for material in ["plastic","metal"]:
			for liters in [5,10,20]:
				var id := "can_%s_%d" % [material,liters]
				var def := Catalog.definition(id)
				if trip.coins >= def.value and bag.fits(Stack.new(id),"hand"):
					actions["kit/can/"+id] = trip.tr("%s · %d мон.") % [def.title(),def.value]
	if not can or can.fuel_type != bag.fuel_type: return
	if kind == "pump" and can.liters < can.capacity() and trip.coins >= trip.PUMP_PRICE:
		actions["kit/fill/%d"%can.uid] = trip.tr("Наполнить · %d мон.") % trip.PUMP_PRICE
	if kind in ["board","pour"] and can.liters > 0 and trip.fuel < 100:
		actions["kit/pour/%d"%can.uid] = trip.tr("Перелить в бак")
	if kind == "encounter" and trip.RoadLife.abandoned_van(trip) and bag.usable_tool("hose") and can.liters < can.capacity() and not trip.gathered.has("hose:"+trip._stop_key()):
		actions["kit/siphon/%d"%can.uid] = trip.tr("Набрать шлангом")

static func _tire_actions(trip, actions: Dictionary) -> void:
	var spare: Stack = trip.inventory.first("spare_wheel")
	var patch: Stack = trip.inventory.first("tire_patch")
	var pump: Stack = trip.inventory.usable_tool("air_pump")
	if not spare and not patch and not pump: return
	var target: float = trip.vehicle_config.tire_pressure_bar
	for i in [0,2,1,3]:
		var condition: float = trip.wheel_condition[i]
		var pressure: float = trip.wheel_pressure[i]
		var code: String = trip.tr(trip.WHEEL_CODES[i])
		var wheel: String = trip.tr(trip.WHEEL_NAMES[i])
		if spare and condition < 100:
			actions["kit/spare/%d"%i] = trip.tr("Запаска %s · %s · %.0f%%") % [code,wheel,condition]
		if patch and condition < 80:
			actions["kit/patch/%d"%i] = trip.tr("Заплатка %s · %s · %.0f%%") % [code,wheel,condition]
		if pump and absf(pressure-target)>=.005:
			actions["kit/inflate/%d"%i] = trip.tr("Насос %s · %s · %.2f → %.2f бар") % [code,wheel,pressure,target]

static func choices(trip, kind: String) -> Dictionary:
	var actions := {}
	var bag = trip.inventory
	if kind in ["craft","fire","stove"]: Kitchen.choices(trip,kind,actions)
	if kind in ["pump","counter","pour","board","encounter"]: _fuel(trip,actions,kind)
	if kind in ["store","take"]:
		var can: Stack = bag.can_at("hand" if kind == "store" else "trunk")
		if can and not can.secured and bag.fits(can,"trunk"):
			actions["kit/strap/%d/trunk"%can.uid] = trip.tr("Закрепить · ")+Catalog.label(can.id)
	if kind.begins_with("cargo_"): _cargo(trip,actions,kind.trim_prefix("cargo_"))
	if kind in ["board","cargo_toolbox","workbench"]:
		if trip.dirt > 0 and trip.water and bag.usable_tool("sponge") and bag.usable_tool("wash_bucket"):
			actions["kit/wash"] = trip.tr("Вымыть губкой · 1 вода")
		_tire_actions(trip,actions)
	if kind in ["backpack","clothing","craft","workbench"]:
		for stack: Stack in bag.stacks:
			if kind == "clothing" and stack.def.equip_slot: _clothes(trip,actions,stack)
			if kind == "backpack": _backpack(trip,actions,stack)
			if kind == "workbench" or (kind == "craft" and trip.workshop and trip._at_camp()):
				if stack.durability < stack.def.durability and trip.scrap > 0:
					actions["kit/repair/%d"%stack.uid] = trip.tr("Починить · ")+Catalog.label(stack.id)
	if kind in ["supplies","counter"] or (kind == "craft" and trip.at_stop()):
		for id: String in MARKET:
			var def := Catalog.definition(id)
			if trip.coins < def.value: continue
			if id == "bicycle":
				var bicycle := Stack.new(id)
				if bag.is_passenger() or not bag.fits(bicycle,"hand"): continue
				if not bag.bicycle_mounts.keys().any(func(place): return bag.fits(bicycle,place)): continue
			actions["kit/buy/"+id] = trip.tr("%s · %d мон.") % [def.title(),def.value]
	return actions

static func options(trip, kind: String) -> Array:
	var result := []
	var actions := choices(trip,kind)
	for id: String in actions:
		var option := {"id":id,"label":actions[id],"icon":"↓"}
		match id.get_slice("/",1):
			"chop","strap","inflate","patch","spare","wash": option.hold_time = 1.0
			"pour":
				option.hold_time = minf(trip.inventory.can_at("hand").liters,(100-trip.fuel)*trip.inventory.tank_liters/100)
				option.transfer = trip.pour_fuel.bind(id.get_slice("/",2).to_int())
		result.append(option)
	return result

static func eat(trip, stack: Stack) -> String:
	var effects := stack.def.use
	trip.item_animation = effects.get("animation",effects.action)
	trip.satiety = minf(100,trip.satiety+float(effects.get("satiety",0)))
	trip.hydration = minf(100,trip.hydration+float(effects.get("hydration",0)))
	trip.inventory.mood = minf(100,trip.inventory.mood+float(effects.get("mood",0)))
	if effects.has("bonus_h"):
		trip.inventory.bonus_until = trip.elapsed + effects.bonus_h
		trip.energy = minf(100*trip.stamina_factor(),trip.energy+(50.0 if trip.interior_level else 40.0))
	trip.inventory.consume_serving(stack)
	return trip.tr("Вкусно · ")+Catalog.label(stack.id)

static func perform(trip, kind: String, action: String) -> String:
	var bag = trip.inventory
	var verb := action.get_slice("/",1)
	var arg := action.get_slice("/",2)
	var value := action.get_slice("/",3)
	var stack: Stack = bag.find(arg.to_int())
	match verb:
		"start","chop","load","heat","stir","serve","insulate","clear":
			return Kitchen.perform(trip,kind,action)
		"buy","can":
			var def := Catalog.definition(arg)
			var in_hand := verb == "can" or "heavy" in def.tags
			if not bag.add(arg,1,"hand" if in_hand else "pack"): return trip.tr("Недостаточно места.")
			if verb == "can": bag.can_at("hand").fuel_type = bag.fuel_type
			trip.coins -= def.value
			return trip.tr("Куплено · ")+def.title()
		"wash":
			bag.usable_tool("sponge").durability -= 1
			bag.usable_tool("wash_bucket").durability -= 1
			trip.water -= 1
			trip.dirt = 0.0
			trip.item_animation = "wash"
			return trip.tr("Кузов, стёкла и фары чистые.")
		"inflate","spare","patch":
			if arg not in ["0","1","2","3"]: return ""
			var wheel := arg.to_int()
			if verb == "spare":
				bag.remove("spare_wheel")
				trip.wheel_condition[wheel] = 100.0
			elif verb == "patch":
				bag.remove("tire_patch")
				trip.wheel_condition[wheel] = minf(80,trip.wheel_condition[wheel]+25)
			else:
				bag.usable_tool("air_pump").durability -= 1
				bag.revision += 1
			if verb != "patch": trip.wheel_pressure[wheel] = trip.vehicle_config.tire_pressure_bar
			trip.item_animation = "wheel"
			return trip.wheel_status(wheel)
		"move","strap":
			if not bag.move(stack,value,verb == "strap"): return trip.tr("Недостаточно места.")
			return "%s · %s" % [trip.tr(bag.PLACES.get(value,value)),Catalog.label(stack.id)]
		"consume": return eat(trip,stack)
		"discard","feed","compost","sell":
			bag.consume_serving(stack)
			if verb == "feed": trip.pet_energy = minf(100,trip.pet_energy+15)
			if verb == "compost": trip.harvest_at = maxf(trip.elapsed,trip.harvest_at-2)
			if verb == "sell": trip.coins += stack.def.value
		"pin": stack.badges.append(value.to_int())
		"unpin": stack.badges.erase(value.to_int())
		"dye","trim":
			var spray: Stack = bag.usable_tool("spray")
			spray.durability -= 1
			if not spray.durability: bag.consume(spray)
			if verb == "trim":
				stack.trim = COLORS[(COLORS.find(stack.trim if stack.trim.a else stack.color)+1)%COLORS.size()]
			else:
				stack.color = COLORS[(COLORS.find(stack.color)+1)%COLORS.size()]
		"repair":
			trip.scrap -= 1
			stack.durability = stack.def.durability
			trip.item_animation = "repair"
		"fill":
			trip.coins -= trip.PUMP_PRICE
			stack.liters = stack.capacity()
			trip.record_camp_purchase()
		"siphon":
			trip.item_animation = "pour"
			bag.usable_tool("hose").durability -= 1
			stack.liters = minf(stack.capacity(),stack.liters+5)
			trip.gathered["hose:"+trip._stop_key()] = true
		"pour":
			trip.pour_fuel(stack.liters,stack.uid)
			trip.item_animation = "pour"
			return stack.summary()
		_: return ""
	bag.revision += 1
	return stack.summary()
