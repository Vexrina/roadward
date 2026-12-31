extends RefCounted

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Climate := preload("res://scripts/world/environment_state.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const STOCK := ["food","water","scrap","parts"]

static func _station_key(key: String) -> bool:
	if key.get_slice_count("/")!=2 or key.get_slice("/",0) not in ["0","1"]: return false
	var index := key.get_slice("/",1)
	return index.is_valid_int() and index.to_int()>=0 and str(index.to_int())==index

static func valid_legacy_stations(value: Variant) -> bool:
	if not value is Dictionary: return false
	for key in value:
		if not key is String or not _station_key(key) or not is_same(value[key],true): return false
	return true

static func legacy_stations(trip) -> Dictionary:
	var known := {}
	var prefix := "station:%d:" % trip.route_seed
	for entries in [trip.stop_visits,trip.stop_changes,trip.gathered,trip.events_done,trip.photos,trip.discoveries]:
		for key: String in entries:
			var address := key.trim_prefix("slot:").trim_prefix("loot:")
			if address.begins_with(prefix): address = address.get_slice(":",2)
			if _station_key(address): known[address] = true
	if _station_key(trip.fishing_spot): known[trip.fishing_spot] = true
	if trip.camp_distance>0: known["%d/%d" % [trip.camp_route,roundi(trip.camp_distance/trip.STOP)]] = true
	var z: float = trip.route_pose.get("z",-trip.distance)
	if trip.route_pose.has("foot_z"):
		z += (Vector3(trip.route_pose.foot_x,0,trip.route_pose.foot_z).rotated(Vector3.UP,trip.car_heading)).z
	var number := roundi(-z/trip.STOP)
	if number>=0 and absf(z+number*trip.STOP)<80.0: known["%d/%d" % [trip.route,number]] = true
	known.erase("0/0")
	return known

static func _positive_integer(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) and value == floor(value) and value >= 1 and value <= 2147483647

static func valid_changes(value: Variant) -> bool:
	if not value is Dictionary: return false
	for key in value:
		if not key is String or not (key.begins_with("slot:") or key.begins_with("loot:")): return false
		if key.length() <= 5 or key.ends_with(":") or key.begins_with("slot::"): return false
		var entry = value[key]
		if not entry is Dictionary or not _positive_integer(entry.get("rev")): return false
		if not entry.get("item") is String: return false
		if entry.item != "" and not Catalog.valid_item(entry.item): return false
		if entry.has("left") != entry.has("stack"): return false
		if entry.has("stack"):
			if not entry.stack is Dictionary or entry.item == "" or entry.stack.get("id") != entry.item: return false
			if not Stack.number(entry.get("left"),0,1e9): return false
			var stack := Stack.new(entry.item)
			if not stack.restore(entry.stack) or stack.count != 1 or stack.badges: return false
			if stack.place not in ["pack","hand","belt","legacy"] or stack.secured or stack.offset: return false
	return true

static func valid_inventory(value: Variant) -> bool:
	if not value is Dictionary: return false
	for id in value:
		if not Catalog.valid_item(id) or id in STOCK or not _positive_integer(value[id]) or value[id] > 4096: return false
	return true

# Untouched slots use their deterministic draw. Old discoveries emptied all
# four original props; individual old loot keys emptied just their own prop.
static func content(trip, key: String, initial: String, old_key: String, discovery: String) -> String:
	if trip == null: return initial
	if trip.stop_changes.has(key): return trip.stop_changes[key].item
	if trip.gathered.has(key) or (not old_key.is_empty() and trip.gathered.has(old_key)): return ""
	if not discovery.is_empty() and trip.discoveries.has(discovery): return ""
	return initial

static func revision(trip, key: String) -> int:
	return int(trip.stop_changes.get(key, {}).get("rev",0)) if trip != null else 0

static func available(trip) -> Dictionary:
	var held := {}
	for stack: Stack in trip.inventory.stacks:
		if stack.place in ["pack","belt","hand","legacy"] and Catalog.valid_item(stack.id) and not stack.badges:
			held[stack.id] = int(held.get(stack.id,0)) + stack.count
	# Field collections from early journeys contain titles with no physical
	# format. Each translates to one CD until the player takes it out.
	for title in trip.records:
		var track := Catalog.RECORDS.find(title)
		if track < 0: continue
		var cd := "disc@%d" % track
		if not trip.inventory.has_any_copy(cd) and not trip.inventory.has_any_copy("cassette@%d" % track): held[cd] = 1
	return held

static func _add_media(trip, id: String) -> void:
	var index := id.get_slice("@",1).to_int()
	var title: String = Catalog.RECORDS[index]
	if title not in trip.records: trip.records.append(title)

static func add(trip, id: String, amount: int = 1) -> bool:
	if not Catalog.valid_item(id) or amount < 1: return false
	if Catalog.is_media(id):
		var index := id.get_slice("@",1).to_int()
		var cd := "disc@%d" % index
		if Catalog.RECORDS[index] in trip.records and not trip.inventory.has_any_copy(cd) and not trip.inventory.has_any_copy("cassette@%d" % index):
			trip.inventory.set_count(cd,1)
	if not trip.inventory.add(id,amount): return false
	if Catalog.is_media(id): _add_media(trip,id)
	return true

static func _age_at_stop(trip, stack: Stack, hours: float) -> void:
	if hours<=0 or (not stack.spoils() and stack.def.temperature.is_empty()): return
	var position: Vector2 = trip.observer_xz
	if not position.is_finite(): position = Vector2(trip.car_x,-trip.distance)
	var steps := clampi(ceili(hours*4),1,12)
	var span := hours/steps
	for i in steps:
		var at: float = trip.absolute_minutes()-(steps-i-.5)*span*60
		var weather := Climate.sample(position,trip.route_seed,maxf(0,at))
		stack.age(span,weather.temperature_c,false)

static func take(trip, key: String, initial: String, old_key: String, legacy: String, expected: int, amount := 1) -> String:
	var rev := revision(trip,key)
	if expected != -1 and rev != expected: return ""
	var id := content(trip,key,initial,old_key,legacy)
	if id.is_empty() or not Catalog.valid_item(id): return ""
	var entry: Dictionary = trip.stop_changes.get(key,{})
	if entry.has("stack"):
		var stack := Stack.new(id)
		if not stack.restore(entry.stack): return ""
		_age_at_stop(trip,stack,maxf(0,trip.elapsed-entry.left))
		if not trip.inventory.insert(stack,"pack"): return trip.tr("Освободите место в рюкзаке.")
		if Catalog.is_media(id): _add_media(trip,id)
	elif not add(trip,id,amount if rev == 0 else 1):
		return trip.tr("Освободите место в рюкзаке.")
	trip.stop_changes[key] = {"item":"", "rev":rev + 1}
	return trip.tr("В рюкзаке · ") + Catalog.label(id)

static func leave(trip, key: String, initial: String, old_key: String, legacy: String, expected: int, id: String) -> String:
	var rev := revision(trip,key)
	if expected != -1 and rev != expected: return ""
	if not Catalog.valid_item(id) or not content(trip,key,initial,old_key,legacy).is_empty(): return ""
	if not available(trip).has(id): return ""
	if Catalog.is_media(id) and not trip.inventory.first(id): trip.inventory.set_count(id,1)
	for stack: Stack in trip.inventory.stacks:
		if stack.id != id or stack.place not in ["pack","belt","hand","legacy"] or stack.badges: continue
		var state := stack.serialize()
		state.count = 1
		if not trip.inventory.consume(stack): return ""
		if Catalog.is_media(id):
			var index := id.get_slice("@",1).to_int()
			if not trip.inventory.has_any_copy("disc@%d" % index) and not trip.inventory.has_any_copy("cassette@%d" % index):
				trip.records.erase(Catalog.RECORDS[index])
				if trip.music == Catalog.RECORDS[index]: trip.music = ""
		trip.stop_changes[key] = {"item":id,"rev":rev+1,"stack":state,"left":trip.elapsed}
		return trip.tr("Оставлено · ") + Catalog.label(id)
	return ""

static func pack_text(trip) -> String:
	var bag = trip.inventory
	var lines := PackedStringArray([trip.tr("Рюкзак %d×%d · на себе %.1f кг · багаж %.1f кг") % [bag.pack_size(),bag.pack_size(),bag.carried_mass(),bag.cargo_mass()]])
	if not bag.can_run(): lines.append(trip.tr("С тяжёлым грузом можно идти только шагом."))
	if bag.odor(): lines.append(trip.tr("В салоне пахнет бензином. Закрепите канистру."))
	for stack: Stack in bag.stacks:
		if stack.place in ["pack","kit","worn"]: continue
		lines.append("%s · %s%s" % [trip.tr(bag.PLACES.get(stack.place,stack.place)),stack.summary(),trip.tr(" · ремень") if stack.secured else ""])
	return "\n".join(lines)

static func use(trip, id: String) -> String:
	if id in STOCK or not Catalog.valid_item(id) or not available(trip).has(id): return ""
	var group: String = Catalog.ITEMS[Catalog.base(id)][1]
	if group == "music":
		trip.music = Catalog.RECORDS[id.get_slice("@",1).to_int()]
		return trip.tr("В плеере · ") + trip.tr(trip.music)
	var stack: Stack
	for candidate: Stack in trip.inventory.stacks:
		if candidate.id == id and candidate.place in ["pack","belt","hand","legacy"] and candidate.freshness > 0 and not candidate.badges:
			stack = candidate
			break
	if not stack: return trip.tr("Срок годности истёк.")
	if group == "clothes":
		if not trip.inventory.move(stack,"worn"): return trip.tr("Сначала снимите одежду с этого места.")
		return trip.tr("Надето · ") + Catalog.label(id)
	if group == "keepsake" and not trip.at_stop() and trip.current_stop_id.is_empty(): return trip.tr("Обмен доступен на остановке.")
	if group == "tool":
		if trip.scrap <= 0: return trip.tr("Для ремонта нужен лом.")
		if stack.durability <= 0: return trip.tr("Сначала почините инструмент на верстаке.")
		stack.durability -= 1
		trip.scrap -= 1
		trip.parts += 1
		return trip.tr("В запасе появилась исправная деталь.")
	trip.inventory.consume_serving(stack)
	match group:
		"food","forage": trip.food += 1
		"drink": trip.water += 1
		"material": trip.scrap += 1
		"part": trip.parts += 1
		"keepsake": trip.tokens += 1
	return "%s · %s" % [Catalog.label(id), {"food":trip.tr("+1 еда"),"forage":trip.tr("+1 еда"),"drink":trip.tr("+1 вода"),"material":trip.tr("+1 лом"),"part":trip.tr("+1 деталь"),"keepsake":trip.tr("+1 жетон")}[group]]

# Bit positions are persisted. Append new slots at the end.
const SLOT_ORDER := ["rack_music","table_tin","bench_flask","tool_box","visitor_boot","porch_bin","hedge_cache","exchange_tray",
	"counter_left","counter_right","window_pot","floor_bag","lower_stack","side_basket"]

static func compact(state: Dictionary) -> void:
	var masks := {}
	var remaining := {}
	var gathered: Dictionary = state.get("gathered",{})
	for key: String in state.stop_changes:
		if gathered.has(key):
			if is_same(gathered,state.gathered): gathered = gathered.duplicate()
			gathered.erase(key)
		var entry: Dictionary = state.stop_changes[key]
		var bit := SLOT_ORDER.find(key.rsplit(":",true,1)[-1])
		if bit < 0 or entry.rev != 1 or entry.item != "" or not key.begins_with("slot:") or key.rfind(":") <= 5:
			remaining[key] = entry
			continue
		var site := key.substr(5,key.rfind(":")-5)
		masks[site] = int(masks.get(site,0)) | (1 << bit)
	state.stop_changes = remaining
	if state.has("gathered"): state.gathered = gathered
	if masks: state.empty_slots = masks

static func expand(state: Dictionary) -> bool:
	if not state.has("empty_slots"): return true
	if not state.empty_slots is Dictionary or not state.get("stop_changes") is Dictionary: return false
	for site in state.empty_slots:
		var mask = state.empty_slots[site]
		if not site is String or not site or not _positive_integer(mask) or mask >= (1 << SLOT_ORDER.size()): return false
		for bit in SLOT_ORDER.size():
			if int(mask) & (1 << bit):
				var key := "slot:%s:%s" % [site,SLOT_ORDER[bit]]
				if state.stop_changes.has(key): return false
				state.stop_changes[key] = {"item":"","rev":1}
	state.erase("empty_slots")
	return true
