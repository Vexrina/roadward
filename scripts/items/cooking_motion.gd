extends RefCounted
## Real-time motion. Only the host's clock and button edges affect quality.

const BEAT := 0.6
const WINDOW := 0.155
const LOW := 0.34
const HIGH := 0.75
var mode := ""
var duration := 0.0
var elapsed := 0.0
var meter := 0.5
var held := true
var interrupted := false
var hits := 0
var _last_beat := 0
var _misses := 0
var _balanced := 0.0

func _init(step: Dictionary, active: bool) -> void:
	duration = step.seconds
	mode = step.input if active or step.input == "hold" else "tap"

func edge(down: bool) -> void:
	if held == down or finished(): return
	held = down
	if mode == "hold" and not held: interrupted = true
	if not down: return
	if mode == "stir": meter = minf(1.0,meter+0.25)
	if mode == "rhythm":
		var beat := roundi(elapsed/BEAT)
		if beat > _last_beat and beat <= beats() and absf(beat*BEAT-elapsed) <= WINDOW:
			_last_beat = beat
			hits += 1
		else: _misses += 1

func beats() -> int:
	return maxi(1, floori((duration-WINDOW)/BEAT))

func advance(dt: float) -> void:
	if finished(): return
	var delta := minf(dt,duration-elapsed)
	elapsed += delta
	match mode:
		"stir": meter = maxf(0,meter-0.44*delta)
		"fire": meter = clampf(meter + (0.46 if held else -0.36)*delta,0.0,1.0)
		"rhythm": meter = fposmod(elapsed/BEAT+0.5,1.0)
	if meter >= LOW and meter <= HIGH: _balanced += delta

func finished() -> bool:
	return interrupted or elapsed >= duration

func rating() -> float:
	match mode:
		"rhythm": return clampf((hits - 0.4*_misses) / beats(),0.0,1.0)
		"stir","fire": return clampf(_balanced/duration,0.0,1.0)
	return -1.0
