extends RefCounted

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const STOCK := ["food","water","scrap","parts"]

static func _positive_integer(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) and value == floor(value) and value >= 1 and value <= 2147483647

static func valid_changes(value: Variant) -> bool:
	if not value is Dictionary: return false
	for key in value:
		if not key is String or not (key.begins_with("slot:") or key.begins_with("loot:")): return false
		var entry = value[key]
		if not entry is Dictionary or not _positive_integer(entry.get("rev")): return false
		if not entry.get("item") is String: return false
		if entry.item != "" and not Catalog.valid_item(entry.item): return false
	return true

static func valid_inventory(value: Variant) -> bool:
	if not value is Dictionary: return false
	for id in value:
		if not Catalog.valid_item(id) or id in STOCK or not _positive_integer(value[id]): return false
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
	var held: Dictionary = trip.found_items.duplicate()
	for id in STOCK:
		var count := int(trip.get(id))
		if count > 0: held[id] = count
	# Field collections from early journeys contain titles with no physical
	# format. Each translates to one CD until the player takes it out.
	for title in trip.records:
		var track := Catalog.RECORDS.find(title)
		if track < 0: continue
		var cd := "disc@%d" % track
		if not held.has(cd) and not held.has("cassette@%d" % track): held[cd] = 1
	return held

static func add(trip, id: String, amount: int = 1) -> void:
	if id in STOCK:
		trip.set(id, int(trip.get(id)) + amount)
		return
	if Catalog.is_media(id):
		var index := id.get_slice("@",1).to_int()
		var title: String = Catalog.RECORDS[index]
		if title in trip.records:
			# Materialize a legacy CD before adding another copy of this track.
			var cd := "disc@%d" % index
			if not trip.found_items.has(cd) and not trip.found_items.has("cassette@%d" % index):
				trip.found_items[cd] = 1
		else: trip.records.append(title)
	trip.found_items[id] = int(trip.found_items.get(id, 0)) + amount

static func _remove_one(trip, id: String) -> bool:
	var count: int = available(trip).get(id, 0)
	if count <= 0: return false
	if id in STOCK:
		trip.set(id, count - 1)
	elif count > 1:
		trip.found_items[id] = count - 1
	else:
		trip.found_items.erase(id)
		if Catalog.is_media(id):
			var index := id.get_slice("@",1).to_int()
			if not trip.found_items.has("disc@%d" % index) and not trip.found_items.has("cassette@%d" % index):
				var title: String = Catalog.RECORDS[index]
				trip.records.erase(title)
				if trip.music == title: trip.music = ""
	return true

static func take(trip, key: String, initial: String, old_key: String, legacy: String, expected: int, amount := 1) -> String:
	var rev := revision(trip, key)
	if expected != -1 and rev != expected: return ""
	var id := content(trip, key, initial, old_key, legacy)
	if id.is_empty() or not Catalog.valid_item(id): return ""
	add(trip, id, amount if rev == 0 else 1)
	trip.stop_changes[key] = {"item":"", "rev":rev + 1}
	return "В рюкзаке · " + Catalog.label(id)

static func leave(trip, key: String, initial: String, old_key: String, legacy: String, expected: int, id: String) -> String:
	var rev := revision(trip, key)
	if expected != -1 and rev != expected: return ""
	if not Catalog.valid_item(id) or not content(trip, key, initial, old_key, legacy).is_empty(): return ""
	if not _remove_one(trip, id): return ""
	trip.stop_changes[key] = {"item":id, "rev":rev + 1}
	return "Оставлено · " + Catalog.label(id)

static func pack_text(trip) -> String:
	var lines := PackedStringArray()
	var held := available(trip)
	for id: String in held:
		if id in STOCK: continue
		lines.append("%s × %d" % [Catalog.label(id), held[id]])
	lines.sort()
	return "\n".join(lines)

static func use(trip, id: String) -> String:
	if id in STOCK or not Catalog.valid_item(id) or not available(trip).has(id): return ""
	var group: String = Catalog.ITEMS[Catalog.base(id)][1]
	if group == "music":
		trip.music = Catalog.RECORDS[id.get_slice("@",1).to_int()]
		return "В плеере · " + trip.music
	if group in ["clothes","keepsake"] and not trip.at_stop() and trip.current_stop_id.is_empty():
		return "Обмен доступен на остановке."
	if group == "tool":
		if trip.scrap <= 0: return "Для ремонта нужен лом."
		trip.scrap -= 1
		trip.parts += 1
		return "В запасе появилась исправная деталь."
	_remove_one(trip, id)
	match group:
		"food","forage": trip.food += 1
		"drink": trip.water += 1
		"material": trip.scrap += 1
		"part": trip.parts += 1
		"keepsake": trip.tokens += 1
		"clothes": trip.coins += 2
	return "%s · %s" % [Catalog.label(id), {"food":"+1 еда","forage":"+1 еда","drink":"+1 вода","material":"+1 лом","part":"+1 деталь","keepsake":"+1 жетон","clothes":"+2 монеты"}[group]]
