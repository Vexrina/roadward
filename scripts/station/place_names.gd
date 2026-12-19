extends RefCounted

const Stable := preload("res://scripts/world/stable_hash.gd")
const Regions := preload("res://scripts/world/region_data.gd")
const PREFIXES := [
	"Ново","Старо","Мало","Верхне","Нижне","Северо","Южно","Западно",
	"Восточно","Бело","Красно","Зелено","Черно","Светло","Высоко","Дальне",
]
const ROOTS := [
	"озёр","лес","реч","гор","ключ","поль","берег","лугов",
	"дуб","камыш","ив","рябин","кедр","берёз","сосн","ольх",
	"мост","травян","ветр","ручь","бугр","орех","песоч","лип",
	"брод","глин","солов","вяз","мельнич","бел","печ","пруд",
]
const ENDINGS := [
	"ное","ное","ье","ье","евое","е","овое","ое",
	"ово","овое","ово","ово","ово","ово","ово","ово",
	"овое","ое","ово","евое","овое","ово","ное","ово",
	"овое","ище","ёво","ово","ное","ово","ное","овое",
]

static func _tr(key: String) -> String:
	return TranslationServer.translate(key)

static func generate(address: String, biome: int) -> String:
	if address.ends_with(":farm"): return _tr("Старая Переправа")
	if address.ends_with(":valley"): return _tr("Рябиновка")
	var family := address.get_slice(":",0)
	var seed_value := address.get_slice(":",1).to_int()
	var location := address.get_slice(":",2)
	var number := location.to_int()
	var series := 6 if family=="lodge" else 7
	if family=="station":
		series = posmod(location.get_slice("/",0).to_int(),6)
		number = location.get_slice("/",1).to_int()
	# Adjacent addresses permute a full period before any name repeats.
	var index := posmod(number*137+posmod(Stable.of(seed_value),512),512)
	var root := index % ROOTS.size()
	var prefix: String = PREFIXES[floori(index/32.0)]
	var local: String = Regions.profile(biome).name_root
	var suffix: String = ["ое","ое","ое","ое","ое","ное","ое","ское","ое","ое"][biome]
	var base := _tr(ROOTS[root])+_tr(ENDINGS[root]) if root!=31 else (_tr(local)+_tr(suffix)).to_lower()
	var site: String = ["","Почта ","Разъезд ","Станция ","Кордон ","Ветка ","Двор ","Пост "][series]
	return (_tr(site) if site else "")+_tr(prefix)+base

static func local_kind(address: String) -> String:
	if address.ends_with(":farm") or address.ends_with(":valley"): return "Дом дорожника"
	var district := address.get_slice(":",2).to_int()
	var axis := Vector2(0,-1250*(district+1))
	var profile := preload("res://scripts/world/region_sampler.gd").sample(axis,address.get_slice(":",1).to_int())
	var pool: Dictionary = Regions.profile(profile.id).poi_pool
	var choices := {}
	for kind in ["Кафе","Ферма","Дом дорожника"]:
		if pool.has(kind): choices[kind] = pool[kind]
	return Regions.choose(choices,Stable.of(address)) if not choices.is_empty() else "Дом дорожника"
