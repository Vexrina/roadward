class_name RegionData
extends Resource

const NAMES := ["Степь", "Хвойный лес", "Смешанный лес", "Пустыня", "Болото", "Горы", "Пригород", "Малый город", "Заброшенная зона", "Побережье"]
const PATHS := ["steppe", "taiga", "mixed", "desert", "marsh", "mountains", "suburb", "town", "abandoned", "coast"]
static var _profiles: Array = []
static var _mutex := Mutex.new()

@export var id: int
@export var biome: String
@export var secondary_biomes: PackedStringArray
@export var ground: Color
@export var foliage: Color
@export var fog_color: Color
@export var light_tint: Color
@export var shoulder: Color
@export var density: float
@export var amplitude: float
@export var frequency: float
@export var formation_falloff_m: float
@export var surface: String
@export var secondary_surfaces: Dictionary
@export var wear: float
@export var flora: String
@export var fauna: String
@export var flora_weights: Dictionary
@export var flora_seasons: Dictionary
@export var flora_night: Dictionary
@export var fauna_weights: Dictionary
@export var civilization: float
@export var decay_m: float
@export var music: String
@export var albums: PackedInt32Array
@export var ambience: PackedStringArray
@export var forest_sound: float
@export var weather_table: String
@export var roadside: Dictionary
@export var poi_pool: Dictionary
@export var event_pool: Dictionary
@export var story_pool: Resource
@export var residents: PackedStringArray
@export var resident_roles: PackedStringArray
@export var resident_shifts := PackedInt32Array([0,1,2,3])
@export var name_root: String

# Day zero is midsummer, with 12 days between seasonal peaks.
static func seasons(day: float) -> Vector4:
	var phase := fposmod(day,48.0)/12.0
	var current := floori(phase)
	var blend := smoothstep(0,1,phase-current)
	var weights := Vector4.ZERO
	weights[current] = 1.0-blend
	weights[(current+1)%4] = blend
	return weights

static func ambient_layers(regions: Dictionary) -> Dictionary:
	var levels := {}
	for biome_name: String in regions:
		var index := NAMES.find(biome_name)
		if index<0: continue
		for cue: String in profile(index).ambience:
			levels[cue] = levels.get(cue,0.0)+regions[biome_name]
	return levels

static func profile(index: int):
	_mutex.lock()
	if _profiles.is_empty():
		for path: String in PATHS:
			_profiles.append(load("res://data/regions/%s.tres" % path))
	var result = _profiles[index]
	_mutex.unlock()
	return result

static func neighbors(a: int, b: int) -> bool:
	return a == b or NAMES[b] in profile(a).secondary_biomes or NAMES[a] in profile(b).secondary_biomes

static func choose(pool: Dictionary, seed_value: int) -> String:
	var count := 0
	for weight: int in pool.values(): count += weight
	if count <= 0: return ""
	var roll := posmod(seed_value, count)
	for key: String in pool:
		roll -= int(pool[key])
		if roll < 0: return key
	return ""
