extends RefCounted

const DIR := "res://assets/sounds/"
const Catalog := preload("res://scripts/station/loot_catalog.gd")
static var sounds := {}
static var albums := []

static func prepare() -> void:
	if not sounds.is_empty(): return
	sounds.body_thump = _body_thump()
	for file in ResourceLoader.list_directory(DIR):
		if file.ends_with(".ogg"): sounds[file.get_basename()] = load(DIR+file)
	for index in Catalog.RECORDS.size():
		var album_path := "res://assets/music/album_%02d.tres" % index
		albums.append(load(album_path) if ResourceLoader.exists(album_path) else null)

static func _body_thump() -> AudioStreamWAV:
	# Damped panel resonance with a short, dull attack. Build once per bank.
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 22050
	var pcm := PackedByteArray()
	pcm.resize(2*8820)
	var rng := RandomNumberGenerator.new()
	rng.seed = 107
	var low := 0.0
	for i in 8820:
		var t := float(i)/wave.mix_rate
		low = lerpf(low,rng.randf_range(-1,1),.31)
		var body := sin(TAU*(61*t+.88*(1.0-exp(-t*48))))*.65*exp(-t*15)
		var attack := low*.65*exp(-t*54)+.21*sin(TAU*139*t)*exp(-t*24)
		pcm.encode_s16(i*2,roundi(clampf((body+attack)*minf(1,t*900),-1,1)*30000))
	wave.data = pcm
	return wave

static func loop(cue: String) -> AudioStreamOggVorbis:
	var clip: AudioStreamOggVorbis = sounds.get(cue)
	if clip: clip.loop = true
	return clip
