extends Node

var grass: AudioStreamPlayer
var leaves: AudioStreamPlayer

func _ready() -> void:
	if DisplayServer.get_name()=="headless": return
	grass = AudioStreamPlayer.new()
	leaves = AudioStreamPlayer.new()
	for player: AudioStreamPlayer in [grass,leaves]:
		add_child(player)
		player.stream = _wind_loop(player==leaves)
		player.volume_db = -80
		player.play()

func mix(forest: float, wind: float, audible: bool) -> void:
	if not grass: return
	var strength := lerpf(0.035,0.22,wind) if audible else 0.0
	grass.volume_db = linear_to_db(maxf(0.0001,strength*sqrt(1.0-forest)))
	leaves.volume_db = linear_to_db(maxf(0.0001,strength*sqrt(forest)))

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
