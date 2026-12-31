extends RefCounted
## One bounded, sequence-aware playout buffer per speaker. Reordering ends
## when the mixer needs the next frame, never when the first packet arrives.

const Codec := preload("res://scripts/audio/voice_codec.gd")
const PREBUFFER_MS := 60
const EXPIRE_MS := 280
const WINDOW := 10
const TARGET := Codec.SAMPLES * 6
var channel := 0
var player
var last_at := 0
var played := 0
var first_output_ms := -1
var concealed := 0
var interference := 0.0
var _start := 0
var _next := -1
var _high := -1
var _running := false
var _frames := {}
var _playback: AudioStreamGeneratorPlayback
var _capacity := 0
var _tail := PackedFloat32Array()
var _loss := 0
var _previous := 0.0
var _bottom := 0.0
var _top := 0.0
var _noise := RandomNumberGenerator.new()

func setup(parent: Node3D, peer: int, station: int) -> void:
	channel = station
	if channel:
		player = AudioStreamPlayer.new()
		player.bus = &"Radio"
	else:
		player = AudioStreamPlayer3D.new()
		# The listener may be watching a chase camera several metres behind
		# the car. Compute gain from the characters, let the camera pan it.
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		player.bus = &"Voice"
		player.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var stream := AudioStreamGenerator.new()
	stream.mix_rate_mode = AudioStreamGenerator.MIX_RATE_CUSTOM
	stream.mix_rate = Codec.RATE
	stream.buffer_length = .11
	player.stream = stream
	_noise.seed = peer
	parent.add_child(player)

func stop() -> void:
	_frames.clear()
	_tail.clear()
	_playback = null
	if is_instance_valid(player):
		player.stop()
		player.queue_free()

func enqueue(serial: int, data: PackedByteArray, now: int) -> bool:
	if not Codec.valid(data) or _frames.has(serial): return false
	if serial <= _high-WINDOW or (_running and serial<_next): return false
	if _next<0 or serial>=_next+WINDOW or (now-last_at>150 and _frames.is_empty()):
		_frames.clear()
		_next = serial
		_start = now + PREBUFFER_MS
		_running = false
		_tail.clear()
		_loss = 0
		_previous = 0
	if not _running: _next = mini(serial,_next)
	_high = maxi(serial,_high)
	last_at = now
	_frames[serial] = data
	return true

func next_samples(now: int) -> PackedFloat32Array:
	if _frames.is_empty() or now<_start: return PackedFloat32Array()
	_running = true
	var samples := PackedFloat32Array()
	if _frames.has(_next):
		samples = Codec.decode(_frames[_next])
		_frames.erase(_next)
		_tail = samples
		_loss = 0
		played += 1
	else:
		# A later frame is already waiting. Fade a short echo into silence
		# instead of stalling every other player for a lost UDP packet.
		_loss += 1
		concealed += 1
		samples.resize(Codec.SAMPLES)
		samples.fill(0.0)
		if _loss<=2 and not _tail.is_empty():
			for i in Codec.SAMPLES:
				samples[i] = _tail[i]*maxf(0.0,1.0-.5*(_loss-1+i/float(Codec.SAMPLES)))
	_next += 1
	return samples

func stereo(input: PackedFloat32Array) -> PackedVector2Array:
	var stereo_frames := PackedVector2Array()
	stereo_frames.resize(input.size())
	var dropout := .23 if channel and _noise.randf() < interference*interference*.28 else 1.0
	for i in input.size():
		var value := input[i]
		if channel:
			# Narrow radio band with a weak carrier and weather-dependent hiss.
			_bottom += .115*(value-_bottom)
			_top += .74*(value-_top)
			var hiss := _noise.randf_range(-1,1)*(.003+.075*interference)
			value = clampf((_top-_bottom)*1.25*dropout+hiss,-.90,.90)
		if i<12: value = lerpf(_previous,value,(i+1)/12.0)
		stereo_frames[i] = Vector2(value,value)
	if input.size(): _previous = stereo_frames[-1].x
	return stereo_frames

func pump(now: int, mouth: Vector3, gain: float, static_level: float) -> void:
	if channel == 0: player.global_position = mouth
	player.volume_db = linear_to_db(maxf(.0001,gain))
	interference = clampf(static_level,0,1)
	if now<_start or _frames.is_empty(): return
	if not _playback:
		if not player.playing: player.play()
		if not player.has_stream_playback(): return
		_playback = player.get_stream_playback()
		_capacity = _playback.get_frames_available()
	var free := _playback.get_frames_available()
	while free>=Codec.SAMPLES and _capacity-free<TARGET and not _frames.is_empty():
		# Different output drivers request between one and several blocks at
		# once. Keep contiguous audio in the mixer, but leave a little time
		# for a late packet while it still has audio to play.
		if not _frames.has(_next) and _capacity-free>=Codec.SAMPLES and _high-_next<3 and now-last_at<40:
			break
		var pcm := next_samples(now)
		if pcm.is_empty() or not _playback.push_buffer(stereo(pcm)): break
		if first_output_ms < 0: first_output_ms = now
		free -= Codec.SAMPLES
