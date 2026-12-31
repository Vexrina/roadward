extends RefCounted
## Independent mono IMA ADPCM blocks. Each packet starts with the first PCM16
## sample and its step index, so a dropped packet cannot desync its successor.

const RATE := 16000
const MILLIS := 20
const SAMPLES := 320
const BYTES := 164
const INDEX := [-1,-1,-1,-1,2,4,6,8]
const STEPS := [
	7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31,34,37,41,45,50,55,60,66,73,80,
	88,97,107,118,130,143,157,173,190,209,230,253,279,307,337,371,408,449,494,
	544,598,658,724,796,876,963,1060,1166,1282,1411,1552,1707,1878,2066,2272,
	2499,2749,3024,3327,3660,4026,4428,4871,5358,5894,6484,7132,7845,8630,
	9493,10442,11487,12635,13899,15289,16818,18500,20350,22385,24623,27086,29794,32767
]

# Two low-pass sections before decimation suppress aliasing above 8 kHz.
class LowPass:
	var scale := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var z1 := 0.0
	var z2 := 0.0

	func setup(rate: float, q: float) -> void:
		var k := tan(PI*6600.0/rate)
		var norm := 1.0 / (1.0 + k/q + k*k)
		scale = k*k * norm
		a1 = 2.0 * (k*k - 1.0) * norm
		a2 = (1.0 - k/q + k*k) * norm
		z1 = 0.0
		z2 = 0.0

	func filter(x: float) -> float:
		var scaled := scale*x
		var y := scaled+z1
		z1 = 2.0*scaled+z2-a1*y
		z2 = scaled-a2*y
		return y

var _low := LowPass.new()
var _high := LowPass.new()
var _size := 0
var _previous := 0.0
var _high_pass := 0.0
var peak := 0.0

func mono(input: PackedVector2Array, gain: float) -> PackedFloat32Array:
	var count := input.size()
	peak = 0.0
	if count < 160 or count > 3840: return PackedFloat32Array()
	if count != _size and count>SAMPLES:
		_low.setup(count*50.0,.541196)
		_high.setup(count*50.0,1.306563)
	_size = count
	var pcm := PackedFloat32Array()
	pcm.resize(count)
	for i in count:
		var frame := input[i]
		var value := (frame.x+frame.y)*0.5 if frame.is_finite() else 0.0
		pcm[i] = _high.filter(_low.filter(value)) if count>SAMPLES else value
	var result := PackedFloat32Array()
	result.resize(SAMPLES)
	var ratio := count/float(SAMPLES)
	for i in SAMPLES:
		var at := i*ratio
		var base := int(at)
		var value := lerpf(pcm[base],pcm[mini(count-1,base+1)],at-base)
		# Remove input DC and low-frequency microphone rumble.
		_high_pass = value-_previous+.967*_high_pass
		_previous = value
		result[i] = clampf(_high_pass*gain,-1.0,1.0)
		peak = maxf(peak,absf(result[i]))
	return result

static func _delta(code: int, step: int) -> int:
	var diff := step >> 3
	if code & 4: diff += step
	if code & 2: diff += step >> 1
	if code & 1: diff += step >> 2
	return -diff if code & 8 else diff

static func encode(pcm: PackedFloat32Array) -> PackedByteArray:
	var packet := PackedByteArray()
	if pcm.size() != SAMPLES: return packet
	packet.resize(BYTES)
	packet.fill(0)
	var sample := clampi(roundi(pcm[0]*32767.0),-32768,32767)
	var index := 0
	var slope := absi(roundi(pcm[1]*32767.0)-sample)
	while index < 88 and STEPS[index]<slope: index += 1
	packet.encode_s16(0,sample)
	packet[2] = index
	# Byte 3 and the unused high nibble of the final byte remain zero.
	for i in SAMPLES-1:
		var diff := clampi(roundi(pcm[i+1]*32767.0),-32768,32767)-sample
		var code := 8 if diff<0 else 0
		diff = absi(diff)
		var step: int = STEPS[index]
		if diff >= step:
			diff -= step
			code |= 4
		if diff >= step>>1:
			diff -= step>>1
			code |= 2
		if diff >= step>>2: code |= 1
		sample = clampi(sample+_delta(code,step),-32768,32767)
		index = clampi(index+INDEX[code & 7],0,88)
		packet[4+(i>>1)] |= code<<((i&1)*4)
	return packet

static func valid(packet: PackedByteArray) -> bool:
	return packet.size()==BYTES and packet[2]<=88 and packet[3]==0 and packet[BYTES-1]<16

static func decode(packet: PackedByteArray) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	if not valid(packet): return result
	result.resize(SAMPLES)
	var sample := packet.decode_s16(0)
	var index := int(packet[2])
	result[0] = sample/32768.0
	for i in SAMPLES-1:
		var code := (packet[4+(i>>1)]>>((i&1)*4)) & 15
		sample = clampi(sample+_delta(code,STEPS[index]),-32768,32767)
		index = clampi(index+INDEX[code & 7],0,88)
		result[i+1] = sample/32768.0
	return result
