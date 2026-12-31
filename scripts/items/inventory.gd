extends RefCounted

const SeatKeys := preload("res://scripts/network/seat_keys.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const STOCK := ["food","water","parts","scrap","meals"]
const PLACES := {"pack":"Рюкзак","hand":"Руки","belt":"Пояс","worn":"Надето","trunk":"Багажник",
	"roof":"Крыша","cabin":"Салон","rear":"Задний держатель","side":"Боковой держатель",
	"shelf":"Полка","fridge":"Холодильник","cabinet":"Шкафчик","toolbox":"Инструменты","kit":"Кухня","legacy":"Старый груз"}
const KITCHEN := ["knife","board","pan","pot","mug","stove"]
var stacks: Array[Stack] = []
var revision := 1
var next_uid := 1
var cargo_points: Dictionary = {}
var cargo_capacity: Dictionary = {}
var bicycle_mounts: Dictionary = {}
var tank_liters := 40.0
var fuel_type := "petrol"
var mood := 0.0
var bonus_until := 0.0
var cooking: Dictionary = {}
var _mass_revision := -1
var _cargo_kg := 0.0
var _personal_kg := 0.0
var _center := Vector3.ZERO
var trip_id := ""
var cooperative := false
var _profiles := {}
var _owner := ""
var _remote_pins: Array = []

func enable_coop(new_trip: bool) -> void:
	cooperative = true
	if trip_id.is_empty(): trip_id = SeatKeys.issue()
	if new_trip:
		for stack in stacks:
			if stack.place == "pack" and stack.id in STOCK: move(stack,"trunk")

func has_passenger(key: String) -> bool:
	return not key.is_empty() and _profiles.has(key)

func is_passenger() -> bool:
	return not _owner.is_empty() or (cooperative and trip_id.is_empty())

func in_passenger_view() -> bool:
	return not _owner.is_empty()

func cabin_storage(place: String) -> bool:
	return cargo_points.has(place) and (place in ["cabinet","shelf"] or (cooperative and place in ["trunk","cabin"]))

func register_passenger(key: String) -> bool:
	if not cooperative or not SeatKeys.valid(key): return false
	if _profiles.has(key): return true
	if _profiles.size() >= 4096: return false
	var empty: Array[Stack] = []
	_profiles[key] = empty
	return true

# Only synchronous host operations may access another passenger's view.
func with_passenger(key: String, operation: Callable) -> Variant:
	if not _owner.is_empty() or not has_passenger(key): return null
	var driver := stacks
	var previous_revision := revision
	var personal: Array[Stack] = []
	var rider: Array[Stack] = _profiles[key]
	var visible := rider.duplicate()
	for stack in driver:
		if stack.place == "kit" or stack.place in cargo_points: visible.append(stack)
		else: personal.append(stack)
	_profiles[""] = personal
	_profiles[key] = []
	_owner = key
	stacks = visible
	_mass_revision = -1
	var result = operation.call()
	if revision != previous_revision:
		rider.clear()
		for stack in stacks:
			if stack.place == "kit" or stack.place in cargo_points: personal.append(stack)
			else: rider.append(stack)
		driver = personal
	_profiles[key] = rider
	_profiles.erase("")
	_owner = ""
	stacks = driver
	_mass_revision = -1
	return result

func passenger_outfit(key: String) -> Dictionary:
	return _outfit(_profiles.get(key,[]))

func reserved_pins() -> Array:
	var result := _remote_pins.duplicate()
	for personal: Array in _profiles.values():
		for stack: Stack in personal: result.append_array(stack.badges)
	return result

func has_any_copy(id: String) -> bool:
	if first(id,false): return true
	for personal: Array in _profiles.values():
		for stack: Stack in personal:
			if stack.id == id: return true
	return false

func configure(config: Resource) -> void:
	_mass_revision = -1
	cargo_points = config.cargo_points
	cargo_capacity = config.cargo_capacity
	bicycle_mounts = config.bicycle_mounts
	tank_liters = config.tank_liters
	fuel_type = config.fuel_type

func setup() -> void:
	for id in KITCHEN: add(id,1,"kit")
	var supplies := {"food":3,"water":3,"scrap":2,"parts":1}
	for id in supplies: set_count(id,supplies[id])

func starter_belt() -> void:
	for id in ["food", "water"]:
		var supply := first(id)
		if supply and supply.place == "pack": move(supply, "belt")

func belt_slots() -> PackedInt32Array:
	var slots := PackedInt32Array()
	slots.resize(Stack.BELT_SIZE)
	for stack in stacks:
		if stack.belt_slot >= 0: slots[stack.belt_slot] = stack.uid
	return slots

func in_hand(key: String = _owner) -> Stack:
	# Passenger keys never come from the client. Only the host knows them.
	var source: Array = stacks if key == _owner else _profiles.get(key, [])
	var fallback: Stack
	for stack: Stack in source:
		if stack.place != "hand": continue
		if stack.belt_slot >= 0: return stack
		if not fallback: fallback = stack
	return fallback

func select_slot(index: int) -> bool:
	if index < 0 or index >= Stack.BELT_SIZE: return false
	var current := in_hand()
	var item := find(belt_slots()[index])
	if not item: return false
	if current and current.belt_slot >= 0:
		current.place = "belt"
	elif not fits(item, "hand"):
		return false
	if item != current: item.place = "hand"
	revision += 1
	return true

func assign_slot(stack: Stack, index: int) -> bool:
	if not stack or stack not in stacks or stack.place not in ["pack", "hand", "belt"]: return false
	if index < 0 or index >= Stack.BELT_SIZE or stack.belt_slot == index: return false
	if stack.def.volume != Vector3i.ONE or stack.canister() or stack.heavy(): return false
	# Both items occupy a single cell, so a full pack can still swap with a
	# full belt without an intermediate empty cell or changing either UID.
	var other := find(belt_slots()[index])
	if other:
		if stack.belt_slot < 0: other.place = stack.place
		other.belt_slot = stack.belt_slot
	if stack.belt_slot < 0: stack.place = "belt"
	stack.belt_slot = index
	revision += 1
	return true

func transfer_hand(sender: String, receiver: String) -> Stack:
	if not cooperative or is_passenger() or sender == receiver: return null
	if (sender and not has_passenger(sender)) or (receiver and not has_passenger(receiver)): return null
	var item := in_hand(sender)
	if not item: return null
	var destination: Array = stacks if receiver.is_empty() else _profiles[receiver]
	var free := 2
	for held: Stack in destination:
		if held.place != "hand": continue
		if held.canister() and item.canister(): return null
		free -= 2 if held.heavy() else 1
	if free < (2 if item.heavy() else 1): return null
	var source: Array = stacks if sender.is_empty() else _profiles[sender]
	source.erase(item)
	item.belt_slot = -1
	destination.append(item)
	revision += 1
	return item

func pack_size() -> int:
	for stack in stacks:
		if stack.place == "worn" and stack.def.equip_slot == "back":
			return 6 if stack.id == "expedition_pack" else 5
	return 4

func layout(size: int, skip: Stack = null, extra: Stack = null) -> PackedInt32Array:
	var items: Array[Stack] = []
	for stack in stacks:
		if stack != skip and stack.place == "pack": items.append(stack)
	if extra: items.append(extra)
	var cells := _place_items(size,items)
	if not cells.is_empty(): return cells
	# Keep existing layouts whenever possible. Pack 2×2 before 1×2 before single cells on retry.
	items.sort_custom(func(a: Stack,b: Stack):
		var left := a.def.volume.x*a.def.volume.y
		var right := b.def.volume.x*b.def.volume.y
		return left > right if left != right else a.uid < b.uid)
	return _place_items(size,items)

func _place_items(size: int, items: Array[Stack]) -> PackedInt32Array:
	var cells := PackedInt32Array()
	cells.resize(size * size)
	for stack in items:
		var vol := stack.def.volume
		var fits := false
		for index in cells.size():
			if index % size + vol.x > size or index + (vol.y-1)*size + vol.x > cells.size(): continue
			fits = true
			for dx in vol.x:
				for dy in vol.y:
					if cells[index + dx + dy*size]: fits = false
			if not fits: continue
			for dx in vol.x:
				for dy in vol.y: cells[index + dx + dy*size] = stack.uid if stack.uid else -1
			break
		if not fits: return PackedInt32Array()
	return cells

func find(uid: int) -> Stack:
	for stack in stacks:
		if stack.uid == uid: return stack
	return null

func first(id: String, usable := true) -> Stack:
	for stack in stacks:
		if stack.id == id and (not usable or stack.freshness > 0): return stack
	return null

func amount(id: String, usable := true) -> int:
	var total := 0
	for stack in stacks:
		if stack.id == id and (not usable or stack.freshness > 0): total += stack.count
	return total

func found() -> Dictionary:
	var result := {}
	for stack in stacks:
		if stack.id in STOCK or not Catalog.valid_item(stack.id) or stack.place == "worn": continue
		result[stack.id] = int(result.get(stack.id,0)) + stack.count
	return result

func replace_found(items: Dictionary) -> void:
	if found() == items: return
	for stack in stacks.duplicate():
		if stack.id not in STOCK and Catalog.valid_item(stack.id) and stack.place != "worn": stacks.erase(stack)
	for id in items:
		if Catalog.valid_item(id): set_count(id, int(items[id]))
	revision += 1

func set_count(id: String, value: int) -> void:
	var diff := value - amount(id)
	if diff < 0: remove(id,-diff)
	elif diff > 0 and not add(id,diff): add(id,diff,"legacy")

func free_hand_slots() -> int:
	var free := 2
	for stack in stacks:
		if stack.place == "hand": free -= 2 if stack.heavy() else 1
	return free

static func _cells(size: Vector3i) -> int:
	return size.x * size.y * size.z

func cabin_fill() -> float:
	var capacity := _cells(cargo_capacity.get("cabin",Vector3i.ZERO))
	if capacity <= 0: return 0.0
	var used := 0
	for stack in stacks:
		if stack.place == "cabin": used += _cells(stack.def.volume)
	return minf(1.0, float(used)/capacity)

func fits(stack: Stack, place: String) -> bool:
	if stack.place == place and stack in stacks: return true
	var bicycle := stack.id == "bicycle"
	if bicycle and place != "hand" and not bicycle_mounts.has(place): return false
	match place:
		"pack":
			if stack.heavy(): return false
			var side := 4 if stack.place == "worn" and stack.def.equip_slot == "back" else pack_size()
			return not layout(side,stack,stack).is_empty()
		"worn":
			if not stack.def.equip_slot: return false
			for other in stacks:
				if other.place == "worn" and other.def.equip_slot == stack.def.equip_slot: return false
			return true
		"belt":
			return stack.def.volume == Vector3i.ONE and not stack.canister() and not stack.heavy() and (stack.belt_slot >= 0 or belt_slots().has(0))
		"hand": return free_hand_slots() >= (2 if stack.heavy() else 1) and not (stack.canister() and can_at(place))
		"legacy": return true
		"kit": return stack.id in KITCHEN
	if not cargo_capacity.has(place) or not cargo_points.has(place): return false
	if place in ["rear","side"] and not stack.canister() and stack.id != "spare_wheel" and not bicycle: return false
	if place == "cabinet" and stack.canister(): return false
	if place == "fridge" and stack.def.group not in ["food","ingredient","drink"]: return false
	if place == "toolbox" and stack.def.group not in ["tool","part","material"]: return false
	var cap: Vector3i = cargo_capacity[place]
	var box := stack.def.volume
	if box.x > cap.x or box.y > cap.y or box.z > cap.z: return false
	var used := _cells(box)
	for other in stacks:
		if other.place != place: continue
		if bicycle or other.id == "bicycle": return false
		used += _cells(other.def.volume)
		if place == "trunk" and stack.canister() and other.canister(): return false
	return used <= _cells(cap)

func move(stack: Stack, place: String, strap := false) -> bool:
	if not stack or stack not in stacks or not fits(stack,place): return false
	if strap and not cargo_points.has(place): return false
	if place == "belt":
		if stack.belt_slot < 0: stack.belt_slot = belt_slots().find(0)
	else: stack.belt_slot = -1
	stack.place = place
	stack.offset = Vector3.ZERO
	stack.secured = strap
	revision += 1
	return true

func insert(stack: Stack, place: String) -> bool:
	if not stack or not stack.def or stack in stacks: return false
	stack.uid = next_uid
	if not fits(stack,place): return false
	next_uid += 1
	stack.belt_slot = belt_slots().find(0) if place == "belt" else -1
	stack.place = place
	stacks.append(stack)
	revision += 1
	return true

func add(id: String, count := 1, place := "pack") -> bool:
	var def := Catalog.definition(id)
	if not def or count <= 0 or count > 4096: return false
	if (id.contains("@") or Catalog.is_media(id)) and not Catalog.valid_item(id): return false
	var original_revision := revision
	var added := []
	var merged := {}
	for stack in stacks:
		if stack.insulated or stack.id != id or stack.place != place or stack.count >= def.stack_max or stack.freshness < 0.999 or stack.quality != "normal": continue
		if not def.temperature.is_empty() and not is_equal_approx(stack.temperature,def.temperature.initial): continue
		var amount_added := mini(count,def.stack_max - stack.count)
		merged[stack] = stack.count
		stack.count += amount_added
		count -= amount_added
		if count == 0: break
	while count > 0:
		var stack := Stack.new(id)
		stack.count = mini(count,def.stack_max)
		if not insert(stack,place):
			for item in added: stacks.erase(item)
			for item in merged: item.count = merged[item]
			next_uid -= added.size()
			revision = original_revision
			return false
		added.append(stack)
		count -= stack.count
	revision += 1
	return true

func empty_thermos() -> Stack:
	for stack in stacks:
		if stack.id == "empty_thermos" and stack.place in ["pack","hand","belt"]: return stack
	return null

func replace_contents(container: Stack, replacement: Stack) -> void:
	replacement.uid = container.uid
	replacement.place = container.place
	replacement.belt_slot = container.belt_slot
	replacement.secured = container.secured
	replacement.offset = container.offset
	stacks[stacks.find(container)] = replacement
	revision += 1

func consume_serving(stack: Stack) -> void:
	if stack.insulated or stack.id == "thermos":
		replace_contents(stack,Stack.new("empty_thermos"))
	else: consume(stack)

func consume(stack: Stack, count := 1) -> bool:
	if not stack or stack not in stacks or count < 1 or stack.count < count: return false
	stack.count -= count
	if stack.count == 0: stacks.erase(stack)
	revision += 1
	return true

func remove(id: String, count := 1) -> bool:
	if count <= 0 or amount(id) < count: return false
	while count > 0:
		var stack := first(id)
		var taken := mini(count,stack.count)
		consume(stack,taken)
		count -= taken
	return true

func cargo_transform(stack: Stack, place: String) -> Transform3D:
	if stack.id == "bicycle": return bicycle_mounts[place]
	return Transform3D(Basis.IDENTITY,cargo_points[place])

func _weigh() -> void:
	if _mass_revision == revision: return
	_mass_revision = revision
	_cargo_kg = 0.0
	_personal_kg = 0.0
	_center = Vector3.ZERO
	for stack in stacks:
		var kg := stack.mass()
		if stack.place in cargo_points:
			_cargo_kg += kg
			_center += (cargo_transform(stack,stack.place).origin + stack.offset) * kg
		elif stack.place == "legacy":
			_cargo_kg += kg
		elif stack.place != "kit":
			_personal_kg += kg
	_center /= maxf(.01,_cargo_kg)

func cargo_mass() -> float:
	_weigh()
	return _cargo_kg

func cargo_center() -> Vector3:
	_weigh()
	return _center

func carried_mass() -> float:
	_weigh()
	return _personal_kg

func can_run() -> bool:
	for stack in stacks:
		if stack.place == "hand" and stack.heavy(): return false
	return carried_mass() <= 28.0

func pace() -> float:
	return (1.0 if can_run() else 0.72) * clampf(1.0 - (carried_mass()-pack_size()*3.5)*0.024,0.6,1)

func can_at(place: String) -> Stack:
	for stack in stacks:
		if stack.place == place and stack.canister(): return stack
	return null

func fuel_percent(place: String) -> float:
	var can := can_at(place)
	return can.liters * 100.0 / tank_liters if can else 0.0

func set_fuel_percent(place: String, percent: float) -> void:
	var can := can_at(place)
	if percent <= 0:
		if can: consume(can)
		return
	var liters := percent * tank_liters * 0.01
	if not can:
		can = Stack.new("can_plastic_10" if tank_liters <= 40.0 else "can_plastic_20")
		if not insert(can,place): return
	can.liters = minf(liters,can.capacity())
	can.fuel_type = fuel_type
	revision += 1

func impact(acceleration: Vector3, wetness: float) -> void:
	for stack in stacks.duplicate():
		if stack.secured or not cargo_points.has(stack.place): continue
		if stack.place == "roof" and acceleration.length() > lerpf(24,16,clampf(wetness,0,1)):
			consume(stack, stack.count)
			continue
		if stack.place == "cabin" and stack.canister() and acceleration.length() > 10:
			stack.liters = maxf(0,stack.liters - 0.05)
		stack.offset = (stack.offset - acceleration * 0.009).limit_length(0.25)
		revision += 1

func odor() -> bool:
	for stack in stacks:
		if stack.place == "cabin" and stack.canister() and not stack.secured and stack.liters > 0: return true
	return false

func carrying_fuel() -> bool:
	for stack in stacks:
		if stack.place in ["hand","pack","belt"] and stack.canister(): return true
	return false

func usable_tool(id: String) -> Stack:
	for stack in stacks:
		if stack.id == id and stack.durability > 0: return stack
	return null

func outfit() -> Dictionary:
	return _outfit(stacks)

func _outfit(items: Array) -> Dictionary:
	var result := {}
	for stack: Stack in items:
		if stack.place == "worn":
			result[stack.def.equip_slot] = {"id":stack.id,"color":stack.color,"trim":stack.trim,"badges":stack.badges.duplicate()}
	return result

func protection(kind: String) -> float:
	var total := 0.0
	for stack in stacks:
		if stack.place == "worn" and stack.durability > 0: total += float(stack.def.get(kind))
	return minf(1,total)

func advance(hours: float, ambient: float) -> void:
	_age(stacks,hours,ambient)
	for personal: Array in _profiles.values():
		if not personal.is_empty(): _age(personal,hours,ambient)
	mood = maxf(0,mood-hours)

func _age(items: Array, hours: float, ambient: float) -> void:
	var cool := false
	for item: Stack in items:
		if item.id == "coolbag" and item.place == "pack":
			cool = true
			break
	for stack: Stack in items:
		if not stack.spoils() and stack.def.temperature.is_empty(): continue
		var cold := stack.place == "fridge" or (stack.place == "pack" and cool)
		var fresh := stack.freshness
		stack.age(hours,minf(ambient,5) if cold else ambient,cold)
		if fresh > 0 and stack.freshness == 0: revision += 1

func _records(items: Array) -> Array:
	var records := []
	for stack: Stack in items: records.append(stack.serialize())
	return records

func snapshot(for_save := false) -> Dictionary:
	var data := {"stacks":_records(stacks),"next_uid":next_uid,"revision":revision,"cooking":cooking.duplicate(true),
		"mood":mood,"bonus_until":bonus_until}
	if cooperative:
		if for_save:
			data.trip_id = trip_id
			data.passengers = {}
			for key: String in _profiles: data.passengers[key] = _records(_profiles[key])
		else:
			data.reserved_pins = reserved_pins()
	return data

func _valid_layout(entries: Array[Stack]) -> bool:
	var belt := {}
	var drawn := false
	for stack in entries:
		if stack.belt_slot < 0: continue
		if belt.has(stack.belt_slot): return false
		belt[stack.belt_slot] = true
		if stack.place == "hand":
			if drawn: return false
			drawn = true
	# 0.6 kept up to four belt items in stack order, without slot indices.
	for stack in entries:
		if stack.place != "belt" or stack.belt_slot >= 0: continue
		for slot in Stack.BELT_SIZE:
			if belt.has(slot): continue
			belt[slot] = true
			stack.belt_slot = slot
			break
		if stack.belt_slot < 0: return false
	var previous := stacks
	stacks = []
	for worn in [true,false]:
		for stack in entries:
			if (stack.place == "worn") != worn: continue
			if not fits(stack,stack.place) or (stack.secured and not cargo_points.has(stack.place)):
				stacks = previous
				return false
			stacks.append(stack)
	stacks = previous
	return true

func restore(data: Variant, from_save := false, unlocked: Array = []) -> bool:
	if not data is Dictionary or not data.get("stacks") is Array or data.stacks.size() > 4096: return false
	if not Stack.number(data.get("next_uid"),1,2147483647,true) or not Stack.number(data.get("revision"),1,2147483647,true): return false
	if not Stack.number(data.get("mood"),0,100) or not Stack.number(data.get("bonus_until"),0,1e9): return false
	if not preload("res://scripts/items/kitchen.gd").valid_state(data.get("cooking")): return false
	if data.has("passengers") != data.has("trip_id"): return false
	if data.has("trip_id") and (not from_save or not SeatKeys.valid(data.trip_id)): return false
	if data.has("reserved_pins") and (from_save or not data.reserved_pins is Array): return false
	var passengers = data.get("passengers",{})
	if not passengers is Dictionary or passengers.size() > 4096: return false
	var ids := {}
	var pins := {}
	var utensils := {}
	for pin in data.get("reserved_pins",[]):
		if not Stack.number(pin,0,20,true) or pins.has(int(pin)): return false
		pins[int(pin)] = true
	var loaded := {}
	var groups := {"":data.stacks}
	for key in passengers:
		if not SeatKeys.valid(key) or not passengers[key] is Array: return false
		groups[key] = passengers[key]
	for key: String in groups:
		var entries: Array[Stack] = []
		if ids.size() + groups[key].size() > 4096: return false
		for record in groups[key]:
			if not record is Dictionary or not record.get("id") is String: return false
			var stack := Stack.new(record.id)
			if not stack.restore(record) or stack.uid >= data.next_uid or ids.has(stack.uid): return false
			if not key.is_empty() and stack.place not in ["pack","hand","belt","worn","legacy"]: return false
			if not PLACES.has(stack.place) and not cargo_points.has(stack.place): return false
			if stack.offset and not cargo_points.has(stack.place): return false
			if stack.place == "kit":
				if utensils.has(stack.id): return false
				utensils[stack.id] = true
			for pin in stack.badges:
				if pins.has(pin) or (from_save and pin not in unlocked): return false
				pins[pin] = true
			ids[stack.uid] = true
			entries.append(stack)
		if not _valid_layout(entries): return false
		loaded[key] = entries
	stacks = loaded[""]
	loaded.erase("")
	_profiles = loaded
	trip_id = data.get("trip_id","")
	_remote_pins = data.get("reserved_pins",[]).duplicate()
	cooperative = not trip_id.is_empty() or data.has("reserved_pins")
	_mass_revision = -1
	next_uid = int(data.next_uid)
	revision = int(data.revision)
	mood = data.mood
	bonus_until = data.bonus_until
	cooking = data.cooking.duplicate(true)
	return true
