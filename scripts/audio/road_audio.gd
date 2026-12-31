extends Node

const Bank := preload("res://scripts/audio/sound_bank.gd")
const Gallery := preload("res://scripts/world/road_gallery.gd")
const FORECAST := {"Ясно":"clear","Облачно":"cloud","Пасмурно":"overcast","Морось":"drizzle",
	"Дождь":"rain","Ливень":"heavy","Гроза":"storm","Туман":"fog","Снег":"snow",
	"Метель":"blizzard","Суховей":"wind","Пыльная буря":"dust"}
const TIRES := ["asphalt","wet","snow","earth","gravel"]
const CUES := {
	"exit":"door","board":"door","open":"hatch","close":"hatch","collect":"pickup","take":"pickup","leave":"pickup",
	"refuel":"pour","pump":"pour","pour":"pour","fill":"pour","siphon":"pour","drink":"pour",
	"chop":"knife","stir":"pan","cook":"pan","service":"ratchet","repair":"ratchet","strap":"ratchet","spare":"ratchet","wash":"slush","patch":"ratchet","clear_tree":"ratchet","heat":"pan",
	"inflate":"ratchet","insulate":"pour","forecast":"static","radio":"dial","open_notebook":"pages","local_story":"pages","visit_stop":"pages"
}
const CAMP := {
	"embers": preload("res://assets/music/embers.ogg"),
	"camp_guitar": preload("res://assets/music/camp_guitar.ogg"),
}

const VOICES := 8
var _camp_voices: Array[AudioStreamPlayer3D] = []
var _camp_check := 0.0
var _voices: Array[AudioStreamPlayer3D] = []
var _layers := {}
var _report: AudioStreamPlayer
var _forecast := ""
var _tent := 0.0
var _tent_check := 0.0
var _splash_in := 0.0
var _submerged := false
var _skid_in := 0.0
var _last_foot := Vector3.INF
var _engine_on := false
var _bird_in := 6.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	if DisplayServer.get_name()=="headless": return
	setup()

func setup() -> void:
	if _report: return
	Bank.prepare()
	_report = AudioStreamPlayer.new()
	_report.bus = "Radio"
	_report.volume_db = -7.0
	add_child(_report)
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.max_distance = 42
		voice.unit_size = 3
		_voices.append(voice)
		add_child(voice)
	for clip: String in CAMP:
		var sound := AudioStreamPlayer3D.new()
		sound.bus = "Ambience" if clip == "embers" else "Music"
		sound.stream = CAMP[clip]
		sound.max_distance = 17
		sound.unit_size = 3
		sound.volume_db = -8.0 if clip == "embers" else -14.0
		sound.finished.connect(sound.play)
		_camp_voices.append(sound)
		add_child(sound)
	for cue in TIRES + ["roof","gust","river","canvas","hail","shutters","tunnel"]:
		var player := AudioStreamPlayer.new()
		player.bus = "Ambience"
		player.stream = Bank.loop(cue)
		_layers[cue] = player
		add_child(player)

func wildlife_impact(point: Vector3, strength: float) -> void:
	play("body_thump",point,lerpf(-14.0,-2.0,strength),"SFX",lerpf(1.35,.76,strength))

func play(cue: String, point: Vector3, gain := -10.0, bus := "SFX", pitch := 1.0) -> void:
	if _voices.is_empty(): return
	var priority := 0 if bus=="Ambience" else (1 if cue in ["step","grit","slush","click"] else 2)
	var voice: AudioStreamPlayer3D
	for candidate in _voices:
		if not candidate.playing:
			voice = candidate
			break
		if not voice or candidate.get_meta("priority")<voice.get_meta("priority"): voice = candidate
	if voice.playing and voice.get_meta("priority")>priority: return
	voice.set_meta("priority",priority)
	voice.stop()
	voice.bus = bus
	voice.stream = Bank.sounds[cue]
	voice.global_position = point
	voice.volume_db = gain
	voice.pitch_scale = pitch*_rng.randf_range(.94,1.05)
	voice.play()

func action(id: String, point: Vector3) -> void:
	if id == "trail/pet/pat":
		play("pet_stroke",point,-14,"SFX")
		return
	if id in ["trail/pet/warn","trail/pet/cat_warn"]:
		play("dog" if id == "trail/pet/warn" else "cat_hiss",point,-11,"SFX")
		return
	var verb := id.get_slice("/",0)
	if verb in ["kit","vehicle","trail"]: verb = id.get_slice("/",1)
	var cue: String = CUES.get(verb,"click")
	match verb:
		"salvage","make_part": cue = "ratchet"
		"door": cue = "door"
		"hood","trunk","fuel_cap": cue = "hatch"
		"handbrake": cue = "ratchet"
		"start","ignition": cue = "keys"
		"next_track","prev_track","record": cue = "dial"
		"fish","cast": cue = "splash"
		"eat","item","transfer": cue = "pickup"
	play(cue,point,-18 if cue=="click" else -10,"Radio" if cue in ["dial","static"] else "SFX")
	if verb=="forecast" and _report and FORECAST.has(_forecast):
		_report.stream = Bank.sounds["forecast_"+FORECAST[_forecast]]
		_report.play()

func stop() -> void:
	if _report: _report.stop()
	_forecast = ""
	_tent = 0.0
	_tent_check = 0.0
	_submerged = false
	for player in _layers.values(): player.stop()
	for voice in _voices: voice.stop()
	for voice in _camp_voices: voice.stop()
	_camp_check = 0.0
	_engine_on = false
	_last_foot = Vector3.INF

func _mix(cue: String, strength: float, pitch := 1.0) -> void:
	var layer: AudioStreamPlayer = _layers[cue]
	if strength<.001:
		if layer.playing: layer.stop()
		return
	layer.pitch_scale = pitch
	layer.volume_db = linear_to_db(strength)
	if not layer.playing: layer.play()

func _near_tent(foot: Vector3) -> float:
	var gain := 0.0
	for target in get_tree().get_nodes_in_group("roadward_interactable"):
		if target.kind != "tent" and not ("town_id" in target and target.town_id=="tent"): continue
		var distance := foot.distance_to(target.global_position)
		gain = maxf(gain,1.0-smoothstep(1.0,4.0,distance))
	return gain

func _near_camp(listener: Vector3) -> void:
	var closest := 17.0 * 17.0
	var point := Vector3.INF
	for source: Node3D in get_tree().get_nodes_in_group("roadward_camp_sounds"):
		if not source.is_visible_in_tree(): continue
		var distance := listener.distance_squared_to(source.global_position)
		if distance < closest:
			closest = distance
			point = source.global_position
	for voice in _camp_voices:
		if point.is_finite():
			voice.global_position = point
			if not voice.playing: voice.play()
		elif voice.playing: voice.stop()

static func _step(car, listener: Vector3, state: Dictionary) -> String:
	if state.wetness>.4 or state.snow>.3: return "slush"
	var surface: Dictionary = car.road_world.surface_at(listener.x,listener.z,car._edge_id)
	if not surface.on_road: return "grit"
	var cover: Dictionary = car.road_world.road_cover_at(Vector2(listener.x,listener.z),surface.edge_id)
	return "step" if cover.get("asphalt",0)>.5 else "grit"

# Keep the world-space mask in sync with road_surface.gdshader.
static func _grain(p: Vector2) -> float:
	var cell := (p.floor()*Vector2(.1031,.0973)).posmod(1)
	return fposmod(cell.dot(Vector2(cell.y,cell.x)+Vector2.ONE*19.19)*(cell.x+cell.y),1)

static func _film(xz: Vector2,wet: float) -> float:
	var cell := xz*Vector2(.37,.26)
	var k := cell.floor()
	var w := cell-k
	var x := smoothstep(0,1,w.x)
	var hollows := lerpf(lerpf(_grain(k),_grain(k+Vector2.RIGHT),x),
		lerpf(_grain(k+Vector2.DOWN),_grain(k+Vector2.ONE),x),smoothstep(0,1,w.y))
	return wet*smoothstep(1.04-wet*.5,1.05-wet*.34,hollows)

static func animal_call(state: Dictionary, daylight: float, roll: float) -> String:
	var layers: Dictionary = state.get("ambience",{})
	var warm := smoothstep(4,17,state.temperature_c)
	var weights := {
		"birds":daylight,
		"insects":daylight*warm*.42,
		"crickets":(1.0-daylight)*warm,
		"owl":(1.0-daylight)*.6,
		"dog":.32,
	}
	var sum := 0.0
	for cue: String in weights:
		weights[cue] *= layers.get(cue,0.0)
		sum += weights[cue]
	var threshold := roll*maxf(1.0,sum)
	for cue: String in weights:
		threshold -= weights[cue]
		if threshold<0: return cue
	return ""

func update(car, state: Dictionary, delta: float, _hour: float) -> void:
	if _voices.is_empty() or state.is_empty(): return
	var p: Vector3 = car.global_position
	var listener: Vector3 = car.to_global(car._walk_pos) if car.on_foot else p
	_camp_check -= delta
	if _camp_check <= 0:
		_near_camp(listener)
		_camp_check = .25
	var speed := absf(car.speed)
	var water: float = car.road_world.water_depth(p.x,p.z)
	var engine: bool = car.vehicle_state.engine in ["idle","running"] and car.tank_percent>0 and water<.9
	_forecast = state.get("ahead_weather",state.get("forecast_weather",""))
	if engine!=_engine_on:
		_engine_on = engine
		if engine:
			play("keys",p,-16)
			play("cold" if state.temperature_c<0 else "start",p,-10,"Ambience")
		elif not car.on_foot: play("stall",p,-9,"Ambience")
	if car.on_foot:
		if listener.distance_squared_to(_last_foot)>.56:
			if _last_foot.is_finite():
				play(_step(car,listener,state),listener,-17)
			_last_foot = listener
	else: _last_foot = Vector3.INF
	var road := "earth"
	if car._road_distance<4.2:
		var cover: Dictionary = car.road_world.road_cover_at(Vector2(p.x,p.z),car._edge_id)
		road = "asphalt" if cover.get("asphalt",0)>.5 else ("gravel" if cover.get("gravel",0)>.5 else "earth")
	_skid_in -= delta
	if speed>13 and absf(car.actual_steer_angle)>.12 and _skid_in<=0 and road=="asphalt":
		play("squeak",p,-15,"Ambience")
		_skid_in = .5
	var wet: float = state.wetness
	var snow: float = state.snow
	_splash_in -= delta
	var puddle: bool = wet>.1 and snow<.1 and car._road_distance<4.2 and _film(Vector2(p.x,p.z),wet)>.1
	var submerged := water>.025 or puddle
	if submerged and not _submerged and speed>3 and _splash_in<=0:
		play("splash",p,-16+minf(8,speed*.3),"Ambience")
		_splash_in = .6
	_submerged = submerged
	var intensity := clampf(speed/24.0,0,1)*(.13 if car.cockpit else .2)
	for cue in TIRES:
		var share := (1-wet)*(1-snow) if cue==road else 0.0
		if cue=="wet": share = wet*(1-snow)
		if cue=="snow": share = snow
		_mix(cue,share*intensity,.76+speed*.022)
	var shelter := Gallery.enclosure(car.road_world,car._edge_id,car._arc_m,car._road_distance) if not car.on_foot else 0.0
	car.shelter = shelter
	_mix("tunnel",shelter*(.024+.22*intensity+.006*speed),.76+speed*.015)
	var rain := maxf(0,state.precipitation-state.get("snowfall",0.0))*(1-shelter)
	_mix("roof",rain*.13 if not car.on_foot else 0.0)
	_mix("hail",state.thunder*rain*.12)
	_tent_check -= delta
	if car.on_foot and rain>.01 and _tent_check<=0:
		_tent = _near_tent(listener)
		_tent_check = .25
	_mix("canvas",rain*.24*_tent if car.on_foot else 0.0)
	var town: bool = car._trip != null and car._trip.at_stop()
	var shutters := 1.0 if town else sqrt(float(state.get("ambience",{}).get("shutters",0.0)))
	_mix("shutters",maxf(0,state.wind-.6)*.18*shutters)
	_mix("gust",state.wind*clampf(listener.y/150.0,0,1)*.25*(1-shelter))
	_mix("river",.14 if water>.025 or car._edge_id.ends_with("/river") or car._edge_id.ends_with("/bridge") else 0.0)
	_bird_in -= delta
	if _bird_in<=0:
		_bird_in = _rng.randf_range(8,28)
		var daylight := smoothstep(-.05,.08,car.road_world.sun.basis.z.y)
		var cue := animal_call(state,daylight,_rng.randf())
		if cue: play(cue,listener+Vector3(_rng.randf_range(-10,10),3,-6),-10,"Ambience")
