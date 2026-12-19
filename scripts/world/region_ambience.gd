extends Node

const Bank := preload("res://scripts/audio/sound_bank.gd")
const LOOPS := ["wind","grass","leaves","pines","surf","frogs","echo","streets","sand"]
var layers := {}
var grass: AudioStreamPlayer
var leaves: AudioStreamPlayer

func _ready() -> void:
	if DisplayServer.get_name()=="headless": return
	setup()

func setup() -> void:
	if not layers.is_empty(): return
	Bank.prepare()
	for cue: String in LOOPS:
		var player := AudioStreamPlayer.new()
		player.bus = "Ambience"
		add_child(player)
		player.stream = Bank.loop(cue)
		if not player.stream: player.stream = _wind_loop(cue in ["leaves","pines"])
		player.volume_db = -80
		layers[cue] = player
	grass = layers.grass
	leaves = layers.leaves

static func strength(cue: String, state: Dictionary, daylight: float) -> float:
	var weight: float = state.ambience.get(cue,0.0)
	if weight<=0: return 0
	var level := lerpf(.035,.18,state.wind)
	match cue:
		"wind": level *= .54
		"surf": level = .11+.05*state.wind
		"streets": level = lerpf(.025,.088,daylight)
		"frogs": level = .104*(1.0-daylight)*smoothstep(4,14,state.temperature_c)
		"sand": level = .17*smoothstep(.15,.85,state.wind)
		"echo": level *= .78
	return level*sqrt(weight)

func sync(state: Dictionary, daylight: float, audible: bool) -> void:
	if layers.is_empty(): return
	if state.ambience.is_empty():
		mix(state.forest_sound,state.wind,audible)
		return
	for cue: String in LOOPS:
		var gain := strength(cue,state,daylight) if audible else 0.0
		var player: AudioStreamPlayer = layers[cue]
		if gain<=.0001:
			if player.playing: player.stop()
			continue
		player.volume_db = linear_to_db(gain)
		if not player.playing: player.play()

func mix(forest: float, wind: float, audible: bool) -> void:
	if not grass: return
	for player: AudioStreamPlayer in layers.values():
		if player!=grass and player!=leaves: player.stop()
		elif audible and not player.playing: player.play()
	forest = clampf(forest,0.0,1.0)
	var gain := lerpf(0.035,0.22,wind) if audible else 0.0
	grass.volume_db = linear_to_db(maxf(0.0001,gain*sqrt(1.0-forest)))
	leaves.volume_db = linear_to_db(maxf(0.0001,gain*sqrt(forest)))

func _wind_loop(forest: bool) -> AudioStreamWAV:
	const RATE := 12000
	const LENGTH := RATE*4
	var rng := RandomNumberGenerator.new()
	rng.seed = 164 if forest else 711
	var pcm := PackedByteArray()
	pcm.resize(LENGTH*2)
	var gust := 0.0
	var rustle := 0.0
	for i in LENGTH:
		var noise := rng.randf_range(-1,1)
		gust = lerpf(gust,noise,0.035)
		rustle = lerpf(rustle,noise,0.36)
		var pulse := 0.65+0.35*sin(TAU*i/LENGTH)
		var sound := (rustle-gust)*0.45*pulse if forest else gust*1.5*pulse
		var fade := clampf(minf(i,LENGTH-1-i)/120.0,0,1)
		pcm.encode_s16(i*2,roundi(clampf(sound*fade,-1,1)*32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = LENGTH
	stream.data = pcm
	return stream
