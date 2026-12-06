class_name RegionData
extends Resource

# Shared immutable profiles. Numeric ids match the legacy biome catalogue.
const NAMES := ["Степь", "Хвойный лес", "Смешанный лес", "Пустыня", "Болото", "Горы", "Пригород", "Малый город", "Заброшенная зона", "Побережье"]
const GROUND := ["b8ad73","657c5c","879355","dba76f","788567","8e9781","98a777","8a987e","99907a","bdac86"]
const LEAVES := ["8e9959","476d58","828946","83a077","657e67","637e69","8c9d62","749168","85885a","7e956d"]
const HAZE := ["c3c0ab","97aba9","b0bab0","ceb895","9baba3","b2bdc9","b9b8ad","afb2ad","aaa69d","abc2c4"]
const SURFACES := ["asphalt","gravel","gravel","sand","dirt","asphalt","asphalt","asphalt","asphalt","asphalt"]
const DENSITY := [28,90,81,18,40,35,48,20,19,25]
const RELIEF := [1.0,1.12,1.06,0.82,0.62,1.45,0.84,0.75,0.89,0.72]
const FAUNA := ["fox","deer","deer","fox","heron","deer","fox","fox","fox","heron"]
const FLORA := ["grass","conifer","mixed","scrub","reeds","conifer","deciduous","deciduous","scrub","reeds"]
const SETTLED := [0.20,0.14,0.24,0.06,0.08,0.10,0.78,1.0,0.12,0.38]
static var profiles := []

@export var id: int
@export var biome: String
@export var ground: Color
@export var foliage: Color
@export var fog_color: Color
@export var light_tint: Color
@export var density: float
@export var amplitude: float
@export var frequency: float
@export var civilization: float
@export var formation_falloff_m: float
@export var surface: String
@export var flora: String
@export var fauna: String
@export var music: String
@export var forest_sound: float
@export var weather_table: String
@export var roadside: Dictionary
@export var poi_pool: PackedStringArray
@export var event_pool: PackedStringArray
@export var secondary_biomes: PackedStringArray

static func profile(index: int):
	if profiles.is_empty():
		for i in NAMES.size():
			var r = new()
			r.id = i
			r.biome = NAMES[i]
			r.ground = Color(GROUND[i])
			r.foliage = Color(LEAVES[i])
			r.fog_color = Color(HAZE[i])
			r.light_tint = Color.WHITE.lerp(r.fog_color,0.16)
			r.density = DENSITY[i]
			r.amplitude = RELIEF[i]
			r.frequency = 0.006+float(i%3)*0.0007
			r.civilization = SETTLED[i]
			r.formation_falloff_m = 42.0 if i!=5 else 52.0
			r.surface = SURFACES[i]
			r.fauna = FAUNA[i]
			r.flora = FLORA[i]
			r.forest_sound = 1.0 if i in [1,2] else 0.18 if i in [5,6] else 0.0
			r.music = "Лесное радио" if i in [1,2] else "Дорожное радио"
			r.weather_table = NAMES[i]
			r.secondary_biomes = PackedStringArray([NAMES[(i+1)%NAMES.size()]])
			r.roadside = {"highway":"markers","local":r.flora}
			r.poi_pool = PackedStringArray(["Заправка","Гараж"] if r.civilization>0.5 else ["Лагерь","Смотровая"])
			r.event_pool = PackedStringArray(["barter","breakdown"] if r.civilization>0.5 else ["crossing","breakdown"])
			profiles.append(r)
	return profiles[index]
