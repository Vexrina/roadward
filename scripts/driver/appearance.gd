extends RefCounted
## Compact, primitive-only profile shared by ConfigFile, JSON and the crew RPC.
## Height is measured in centimetres. The other continuous controls are
## offsets from a chosen preset in the inclusive interval [-1, 1].
const BODY := [Vector3.ONE,Vector3(.92,.97,.94),Vector3(1.09,1,1.08),Vector3(.98,1.045,.98),Vector3(1.12,.97,1.14),Vector3(1.08,1.05,1.08)]
const FACE := [Vector3.ONE,Vector3(1.06,.96,1),Vector3(.95,1.05,.96),Vector3(1.1,1,1.09),Vector3(.96,.96,1),Vector3(1,1.08,1.02),Vector3(1.08,1.06,1),Vector3(.94,1,1.05)]
const PALETTES := {
	"skin":["#e8ae81","#ecc49e","#cb8c66","#b47757","#915941","#694130"],
	"hair":["#503322","#272322","#7b5136","#b76434","#d3ae71","#9b9792"],
	"iris":["#6b452a","#376057","#496a82","#878248","#805831","#454a59"],
	"jacket":["#496761","#516f8d","#9b6040","#785672","#96743e","#53535a"]}
const LEGACY := ["body","face","skin","hair"]
const FEATURES := ["build","jaw","eyes","nose","brow","mouth","skin_light","skin_warmth","hair_light","hair_warmth","iris_light","jacket_light"]
const MIN_CM := 155.0
const MAX_CM := 196.0

static func defaults() -> Dictionary:
	return {"body":0,"face":0,"skin":0,"hair":0,"iris":0,"jacket":0,"cap":1,"haircut":0,"beard":1,
		"height":175.0,"build":0.0,"jaw":0.0,"eyes":0.0,"nose":0.0,"brow":0.0,"mouth":0.0,
		"skin_light":0.0,"skin_warmth":0.0,"hair_light":0.0,"hair_warmth":0.0,"iris_light":0.0,"jacket_light":0.0}

static func _acceptable(key: String, value: Variant) -> bool:
	if typeof(value) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(value): return false
	if key == "height": return value >= MIN_CM and value <= MAX_CM
	if key in FEATURES: return value >= -1.0 and value <= 1.0
	var count := 8 if key == "face" else 2 if key == "cap" else 3 if key in ["beard","haircut"] else 6
	# Old saves use JSON numbers even for integer presets.
	return value >= 0 and value < count and value == int(value)

static func valid(value: Variant) -> bool:
	if not value is Dictionary: return false
	var fields: Array = LEGACY if value.size() == LEGACY.size() else defaults().keys()
	if value.size() != fields.size(): return false
	for key: String in fields:
		if not _acceptable(key,value.get(key)): return false
	return true

static func preset_height(body: int) -> float:
	return roundf(175.0 * BODY[body].y)

## Recover individual local preferences. Validate complete remote/save data
## with valid() first, so an invalid record is never partially accepted.
static func normalize(value: Variant) -> Dictionary:
	var result := defaults()
	if not value is Dictionary: return result
	for key: String in result:
		if not _acceptable(key,value.get(key)): continue
		if result[key] is int: result[key] = int(value[key])
		else: result[key] = float(value[key])
	if not _acceptable("height",value.get("height")):
		result.height = preset_height(result.body)
	return result

static func from_settings(settings: ConfigFile) -> Dictionary:
	var values := {}
	for key: String in defaults():
		if settings.has_section_key("player",key): values[key] = settings.get_value("player",key)
	return normalize(values)

static func profile(settings: ConfigFile) -> Dictionary:
	var nickname := str(settings.get_value("player","nickname","")).strip_escapes().strip_edges().left(18)
	return {"title":nickname,"look":from_settings(settings)}

static func color(look: Dictionary, key: String) -> Color:
	var base := Color(PALETTES[key][look[key]])
	var warmth := float(look.get(key+"_warmth",0.0))
	var level := float(look[key+"_light"])
	var tone := Color.from_hsv(fposmod(base.h - warmth * .036,1.0),
		clampf(base.s + warmth * .10,0.0,.90),base.v)
	return tone.lightened(level*.30) if level >= 0.0 else tone.darkened(-level*.38)

static func proportions(look: Dictionary) -> Vector3:
	var shape: Vector3 = BODY[look.body]
	return Vector3(shape.x*(1.0+.11*look.build),look.height/175.0,shape.z*(1.0+.13*look.build))
