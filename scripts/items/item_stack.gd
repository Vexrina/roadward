extends RefCounted

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const ItemDef := preload("res://scripts/items/item_def.gd")
const BELT_SIZE := 6
const QUALITY := {"normal":"Обычно", "perfect":"Идеально", "burned":"Подгорело"}

var uid: int
var id: String
var def: ItemDef
var count := 1
var place := "pack"
# A drawn stack keeps its slot reserved until stowed, given away or consumed.
var belt_slot := -1
var quality := "normal"
var freshness := 1.0
var temperature := 20.0
var durability := 0
var insulated := false
var liters := 0.0
var fuel_type := "petrol"
var secured := false
var offset := Vector3.ZERO
var color := Color("#597978")
var trim := Color.TRANSPARENT
var badges: Array[int] = []

func _init(item_id: String) -> void:
	id = item_id
	def = Catalog.definition(item_id)
	if not def: return
	durability = def.durability
	temperature = def.temperature.get("initial", 20.0)
	color = {"cap":Color("#515778"),"mittens":Color("#ac583c"),"poncho":Color("#e2ae53"),
		"boots":Color("#663927"),"gloves":Color("#aaaa95"),"scarf":Color("#a83a33")}.get(id,color)

func mass() -> float:
	var tare := Catalog.definition("empty_thermos").mass_kg if insulated else 0.0
	return def.mass_kg * count + tare + liters * (0.84 if fuel_type == "diesel" else 0.74)

func spoils() -> bool:
	return not def.perishable.is_empty()

func canister() -> bool:
	return "can" in def.tags

func capacity() -> float:
	return float(def.use.get("liters",0))

func heavy() -> bool:
	return "heavy" in def.tags

func age(hours: float, ambient: float, chilled: bool) -> void:
	if not def.temperature.is_empty():
		var rate: float = def.temperature.cooling / (5.0 if insulated else 1.0)
		temperature = lerpf(ambient, temperature, exp(-hours * rate))
	if spoils():
		var factor := clampf(pow(2.0, (ambient - 20.0) / 15.0), 0.25, 4.0)
		if chilled: factor *= float(def.perishable.cold_factor)
		freshness = maxf(0, freshness - hours * factor / float(def.perishable.shelf_life_h))

func summary() -> String:
	var info := tr("%s × %d · %.2f кг") % [Catalog.label(id),count,mass()]
	if "dish" in def.tags: info += " · " + tr(QUALITY[quality])
	if spoils(): info += " · %d%%" % ceili(freshness*100) if freshness > 0 else tr(" · испорчено")
	if not def.temperature.is_empty(): info += " · %.0f °C" % temperature
	if insulated: info += tr(" · в термосе")
	if def.durability: info += " · %d/%d" % [durability,def.durability]
	if canister(): info += tr(" · %.1f л") % liters
	return info

func serialize() -> Dictionary:
	var data := {"id":id,"count":count,"uid":uid,"place":place}
	if belt_slot >= 0: data.belt_slot = belt_slot
	if quality != "normal": data.quality = quality
	if spoils(): data.freshness = freshness
	if not def.temperature.is_empty():
		data.temperature = temperature
		data.insulated = insulated
	if def.durability: data.durability = durability
	if canister():
		data.liters = liters
		data.fuel_type = fuel_type
	if def.equip_slot:
		data.color = color.to_html(false)
		if trim.a: data.trim = trim.to_html(false)
		data.badges = badges.duplicate()
	if secured: data.secured = true
	if offset: data.offset = [offset.x,offset.y,offset.z]
	return data

static func number(v: Variant, minimum: float, maximum: float, integral := false) -> bool:
	return typeof(v) in [TYPE_INT,TYPE_FLOAT] and is_finite(v) and v >= minimum and v <= maximum and (not integral or v == floor(v))

func restore(data: Dictionary) -> bool:
	if not def or (id.contains("@") or Catalog.is_media(id)) and not Catalog.valid_item(id): return false
	if data.get("id") != id: return false
	if not canister() and (data.has("liters") or data.has("fuel_type")): return false
	if not def.equip_slot and (data.has("badges") or data.has("color") or data.has("trim")): return false
	if not def.durability and data.has("durability"): return false
	if not spoils() and data.has("freshness"): return false
	if def.temperature.is_empty() and (data.has("temperature") or data.has("insulated")): return false
	if not number(data.get("count"),1,def.stack_max,true) or not number(data.get("uid"),1,2147483647,true): return false
	if not data.get("place") is String or not data.get("secured",false) is bool: return false
	place = data.place
	if data.has("belt_slot"):
		if place not in ["hand", "belt"] or def.volume != Vector3i.ONE or canister() or heavy(): return false
		if not number(data.belt_slot, 0, BELT_SIZE - 1, true): return false
		belt_slot = int(data.belt_slot)
	if data.has("quality"):
		if "dish" not in def.tags or not data.quality is String or not QUALITY.has(data.quality): return false
		quality = data.quality
	uid = int(data.uid)
	count = int(data.count)
	secured = data.get("secured",false)
	if data.has("offset"):
		if secured or not data.offset is Array or data.offset.size() != 3: return false
		for coord in data.offset:
			if not number(coord,-0.5,0.5): return false
		offset = Vector3(data.offset[0],data.offset[1],data.offset[2])
	if spoils():
		if not number(data.get("freshness"),0,1): return false
		freshness = data.freshness
	if not def.temperature.is_empty():
		if not number(data.get("temperature"),-100,200) or not data.get("insulated") is bool: return false
		temperature = data.temperature
		insulated = data.insulated
		if insulated and (count != 1 or def.group != "drink" or "dish" not in def.tags): return false
	if def.durability:
		var remaining = data.get("durability",def.durability if "service" in def.tags else null)
		if not number(remaining,0,def.durability,true): return false
		durability = int(remaining)
	if canister():
		if not number(data.get("liters"),0,capacity()) or data.get("fuel_type") not in ["petrol","diesel"]: return false
		liters = data.liters
		fuel_type = data.fuel_type
	if def.equip_slot:
		if not data.get("color") is String or data.color.length() != 6 or not data.color.is_valid_html_color(): return false
		if data.has("trim"):
			if not data.trim is String or data.trim.length() != 6 or not data.trim.is_valid_html_color(): return false
			trim = Color(data.trim)
		if not data.get("badges") is Array or data.badges.size() > 6: return false
		if not data.badges.is_empty() and def.equip_slot not in ["head","torso","back"]: return false
		for badge in data.badges:
			if not number(badge,0,20,true) or int(badge) in badges: return false
			badges.append(int(badge))
		color = Color(data.color)
	return true
