extends RefCounted

const Stable := preload("res://scripts/world/stable_hash.gd")
const ItemDef := preload("res://scripts/items/item_def.gd")
const RECORDS := ["Дорога на север", "Ночной дождь", "Степь", "Костёр", "Заброшенная станция", "Северное сияние", "Маленький город", "Пустыня", "Дождь по крыше", "Старый друг",
	"Поезд на восток", "Суховей", "Лесное озеро", "Сентябрь", "Медный блюз", "Шёпот трав",
	"Пока все спят", "Колёса и звёзды", "Полдень в Привале", "По следам метели", "Клуб у вокзала",
	"Морская почта", "Лисья тропа", "Обратно домой",
	"The First Small Turning", "The Hour of the Wolf"]
# Append-only indices: 0.6 saves identify individual copies by format@index.
const STARTER_RECORDS := ["disc@24", "cassette@25"]

# The first value is the label in the pack. The second selects placement,
# appearance and use. Stable English keys are part of the save format.
const ITEMS := {
	"food": ["Банка консервов", "food"], "rusks": ["Ржаные сухари", "food"],
	"honey": ["Липовый мёд", "food"], "oats": ["Овсяные хлопья", "food"],
	"berries": ["Сушёная черника", "forage"], "nuts": ["Кедровые орехи", "forage"],
	"fish": ["Вяленая рыба", "food"], "pears": ["Сушёные груши", "forage"],
	"water": ["Бутылка воды", "drink"], "thermos": ["Термос с чаем", "drink"],
	"juice": ["Яблочный сок", "drink"], "mineral": ["Минеральная вода", "drink"],
	"scrap": ["Металлический лом", "material"], "wire": ["Медная проволока", "material"],
	"tin": ["Лист жести", "material"], "brackets": ["Стальные уголки", "material"],
	"chain": ["Обрезок цепи", "material"], "hinges": ["Дверные петли", "material"],
	"parts": ["Запасная деталь", "part"], "fan_belt": ["Ремень вентилятора", "part"],
	"spark_plug": ["Свеча зажигания", "part"], "bulb": ["Лампа фары", "part"],
	"relay": ["Реле стартера", "part"], "fuses": ["Коробочка предохранителей", "part"],
	"wrench": ["Накидной ключ", "tool"], "ratchet": ["Трещотка", "tool"],
	"pliers": ["Пассатижи", "tool"], "file": ["Напильник", "tool"],
	"awl": ["Сапожное шило", "tool"], "drivers": ["Набор отвёрток", "tool"],
	"postcard": ["Почтовая открытка", "keepsake"], "compass": ["Латунный компас", "keepsake"],
	"brooch": ["Янтарная брошь", "keepsake"], "watch": ["Карманные часы", "keepsake"],
	"scarf": ["Шерстяной шарф", "clothes"], "gloves": ["Рабочие рукавицы", "clothes"],
	"cap": ["Кепка машиниста", "clothes"], "mittens": ["Вязаные варежки", "clothes"],
	"patch": ["Джинсовая заплата", "clothes"], "poncho": ["Дождевик", "clothes"],
	"disc": ["Компакт-диск", "music"], "cassette": ["Кассета", "music"],
}
const TAGS := {
	"food":["shelf","crate","awning","trunk","counter"], "forage":["bushes","crate","awning","window"],
	"drink":["shelf","crate","awning","trunk","window","counter"], "material":["crate","trunk","awning","floor"],
	"part":["crate","trunk","shelf","counter","floor"], "tool":["crate","trunk","awning","floor"],
	"keepsake":["shelf","trunk","window","counter"], "clothes":["crate","awning","trunk","floor"], "music":["media_rack"]
}
const LOCAL := {
	"Гараж":["tool","part","material"], "Заправка":["part","drink","food"],
	"Лагерь":["forage","clothes","tool"], "Смотровая":["keepsake","clothes"],
	"Рыбацкий домик":["food","forage","tool"], "Метеопост":["tool","clothes","keepsake"],
	"Дом дорожника":["material","part","food"], "Кафе":["food","drink"], "Ферма":["forage","food"]
}
const BIOMES := [
	["food","drink"], ["forage","tool"], ["forage","food"], ["drink","clothes"],
	["forage","clothes"], ["part","clothes"], ["keepsake","drink"], ["keepsake","food"],
	["material","part"], ["tool","food"]
]
const PURPOSE := {
	"food":"Добавить в запас еды", "forage":"Добавить в запас еды",
	"drink":"Перелить в запас воды", "material":"Разобрать на лом",
	"part":"Уложить в запас деталей", "tool":"Починить деталь из лома",
	"keepsake":"Обменять на жетон у путника", "clothes":"Надеть",
	"music":"Поставить в плеер"
}

static var _definitions: Dictionary = {}

static func definition(id: String) -> ItemDef:
	var key := base(id)
	if not _definitions.has(key):
		if not key.is_valid_identifier() or key.length() > 48: return null
		var path := "res://data/items/%s.tres" % key
		if not ResourceLoader.exists(path): return null
		_definitions[key] = load(path) as ItemDef
	return _definitions[key]

static func base(id: String) -> String:
	return id.get_slice("@", 0)

static func is_media(id: String) -> bool:
	return base(id) in ["disc","cassette"]

static func valid_item(value: Variant) -> bool:
	if not value is String or not ITEMS.has(base(value)): return false
	if not is_media(value): return ITEMS.has(value)
	if value.get_slice_count("@") != 2: return false
	var index: String = value.get_slice("@", 1)
	return index == str(index.to_int()) and index.to_int() >= 0 and index.to_int() < RECORDS.size()

static func label(id: String) -> String:
	if not ITEMS.has(base(id)):
		var data := definition(id)
		return data.title() if data else ""
	if is_media(id) and valid_item(id):
		return "%s «%s»" % [definition(id).title(), definition(id).tr(RECORDS[id.get_slice("@",1).to_int()])]
	return definition(id).title()

static func purpose(id: String) -> String:
	return definition(id).tr(PURPOSE[ITEMS[base(id)][1]]) if ITEMS.has(base(id)) else ""

static func roll(site: String, slot: String, tag: String, context: Dictionary) -> String:
	if tag == "exchange": return ""
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of("loot1/" + site + "/" + slot)
	var civilization := clampf(context.civilization, 0.0, 1.0)
	var empty_chance := lerpf(0.35, 0.12, civilization)
	if not context.inhabited: empty_chance += 0.22
	if tag != "media_rack" and rng.randf() < empty_chance: return ""
	var local_groups: Array = LOCAL.get(context.kind, [])
	var regional: Array = BIOMES[clampi(context.biome, 0, BIOMES.size()-1)]
	var pool := PackedStringArray()
	var weights := PackedFloat32Array()
	for id: String in ITEMS:
		var group: String = ITEMS[id][1]
		if tag not in TAGS[group]: continue
		var weight := 1.0
		if group in local_groups: weight *= 2.4
		if group in regional: weight *= 1.8
		if group in ["food","drink","keepsake"]: weight *= 0.55 + civilization
		if not context.inhabited and group in ["part","material"]: weight *= 2.2
		pool.append(id)
		weights.append(weight)
	if pool.is_empty(): return ""
	var result := pool[rng.rand_weighted(weights)]
	if is_media(result): result += "@%d" % rng.randi_range(0, RECORDS.size()-1)
	return result
