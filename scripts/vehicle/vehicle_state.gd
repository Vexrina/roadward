extends Resource
## Per-car state. Only targets cross the reliable channel. The visual angles
## advance locally, so receiving a repeated snapshot never restarts a motion.
const DOOR_TIME := 0.4
const ENTRY_TIME := 0.6
const OPEN_ANGLE := 1.15
const START_TIME := 0.65
const LIGHTS := ["off", "low", "high"]
const WIPERS := ["off", "intermittent", "fast"]
const IGNITION := ["off", "accessory", "on", "starting"]
const ENGINE := ["off", "idle", "running", "stalled"]
const PET_BENCH := 4

var doors: Array[Dictionary] = []
# Four crew seats plus a pet's place in the middle of the rear bench.
var seat_occupants := [1, 0, 0, 0, 0]
var windows := [0.0, 0.0, 0.0, 0.0]
var window_targets := [false, false, false, false]
var ignition := "on"
var engine := "idle"
var starter_left := 0.0
var handbrake := false
var gear := 0 # -1 = reverse, 0 = neutral
var coolant_c := 24.0
var shift_left := 0.0
var lights := "off"
var automatic_lights := true
var wipers := "off"
var trunk := false
var hood := false
var fuel_cap := false
var tray := false
var music := {"media_id":"", "playing":false, "track":0, "serial":0, "format":"disc"}

func _init() -> void:
	for i in 4:
		doors.append({"state":"closed", "angle":0.0, "open":false, "auto_close":false, "transfer":0.0})

func set_door(index: int, open: bool, transfer := false) -> void:
	var door := doors[index]
	door.open = open
	door.auto_close = open and transfer
	door.transfer = ENTRY_TIME + DOOR_TIME * (1.0 - door.angle / OPEN_ANGLE) if door.auto_close else 0.0
	if open:
		door.state = "open" if door.angle >= OPEN_ANGLE else "opening"
	else:
		door.state = "closed" if door.angle <= 0.0 else "closing"

func keep_open(index: int) -> bool:
	if index<0 or index>=doors.size(): return false
	var door := doors[index]
	if not door.open or not door.auto_close or door.transfer<=0.0: return false
	# Keep the timer until everyone crosses the sill. A manual close must
	# not catch the passenger just because they cancelled the auto-close.
	door.auto_close = false
	return true

func advance(dt: float, authority: bool, can_start: bool) -> void:
	for i in 4:
		var door := doors[i]
		if door.transfer > 0.0:
			door.transfer = maxf(0.0, door.transfer - dt)
			if authority and door.auto_close and door.transfer == 0.0: set_door(i, false)
		if door.state in ["opening", "closing"]:
			var target := OPEN_ANGLE if door.open else 0.0
			door.angle = move_toward(door.angle, target, OPEN_ANGLE * dt / DOOR_TIME)
			if is_equal_approx(door.angle, target):
				door.angle = target
				door.state = "open" if door.open else "closed"
		windows[i] = move_toward(windows[i], float(window_targets[i]), dt * 1.3)
	if authority and ignition == "starting":
		starter_left = maxf(0.0, starter_left - dt)
		if starter_left == 0.0:
			ignition = "on"
			engine = "idle" if can_start else "stalled"

func turn_key(target: String) -> void:
	ignition = target
	if target == "off": music.playing = false
	engine = "off"
	gear = 0
	shift_left = 0.0
	starter_left = START_TIME if target == "starting" else 0.0

func revs(speed: float, cfg: VehicleConfig) -> float:
	if engine not in ["idle", "running"]:
		return cfg.idle_rpm * .42 if ignition == "starting" else 0.0
	return clampf(cfg.revs_in_gear(speed, gear), cfg.idle_rpm, cfg.redline_rpm)

## Return true once per shift. The downshift threshold and lockout prevent
## repeated gestures when coasting around a gear boundary.
func shift(dt: float, speed: float, pedal: float, cfg: VehicleConfig) -> bool:
	shift_left = maxf(0.0, shift_left - dt)
	if engine not in ["idle", "running"]:
		gear = 0
		return false
	engine = "idle" if absf(speed) < .1 and absf(pedal) < .01 else "running"
	var next := gear
	if absf(speed) < .01:
		next = int(signf(pedal))
	elif speed < 0:
		next = -1
	elif gear <= 0:
		next = 1
	elif shift_left == 0.0:
		var rpm := cfg.revs_in_gear(speed, gear)
		if gear < cfg.gear_ratios.size() and rpm >= cfg.upshift_rpm:
			next += 1
		elif gear > 1 and rpm < cfg.downshift_rpm and cfg.revs_in_gear(speed, gear - 1) < cfg.upshift_rpm:
			next -= 1
	if next == gear: return false
	var shifting := gear != 0 and next != 0
	gear = next
	shift_left = cfg.shift_time_s if shifting else 0.0
	return shifting

func snapshot() -> Dictionary:
	var openings := []
	var automatic := []
	for door in doors:
		openings.append(door.open)
		automatic.append(door.auto_close)
	return {"doors":openings, "auto_close":automatic, "windows":window_targets.duplicate(), "ignition":ignition,
		"engine":engine, "gear":gear, "handbrake":handbrake, "lights":lights,
		"automatic_lights":automatic_lights, "wipers":wipers, "trunk":trunk,
		"hood":hood, "fuel_cap":fuel_cap, "tray":tray, "music":music.duplicate()}

## Occupants are bound to live peers by the crew roster, never a saved game.
func apply(data: Dictionary) -> bool:
	if data.is_empty(): return false
	for field in ["doors", "windows"]:
		var values = data.get(field)
		if not values is Array or values.size() != 4: return false
		for value in values:
			if not value is bool: return false
	# Save the intent, never a frame of the animation. Manual openings stay
	# open after loading, while a door used for boarding closes on its own.
	var automatic = data.get("auto_close",[false,false,false,false])
	if not automatic is Array or automatic.size() != 4: return false
	for i in 4:
		if not automatic[i] is bool or (automatic[i] and not data.doors[i]): return false
	for field in ["handbrake", "automatic_lights", "trunk", "hood", "fuel_cap", "tray"]:
		if not data.get(field) is bool: return false
	if data.get("lights") not in LIGHTS or data.get("wipers") not in WIPERS: return false
	if data.get("ignition") not in IGNITION or data.get("engine") not in ENGINE: return false
	if data.ignition != "on" and data.engine != "off": return false
	# Save files are JSON, so integral fields may arrive as floats.
	if not _integer_in_range(data.get("gear"), -1, 5): return false
	var media = data.get("music")
	if not media is Dictionary or not media.get("media_id") is String or not media.get("playing") is bool: return false
	if not _integer_in_range(media.get("track"), 0, 65535): return false
	if not _integer_in_range(media.get("serial",0), 0, 2147483647): return false
	if media.get("format","disc") not in ["disc","cassette"]: return false
	if data.ignition == "off" and media.playing: return false
	for i in 4:
		if data.doors[i] and not automatic[i] and doors[i].open:
			doors[i].auto_close = false
		elif doors[i].open != data.doors[i] or doors[i].auto_close != automatic[i]:
			set_door(i, data.doors[i], automatic[i])
		window_targets[i] = data.windows[i]
	if ignition != data.ignition: turn_key(data.ignition)
	engine = data.engine
	gear = int(data.gear)
	handbrake = data.handbrake
	lights = data.lights
	automatic_lights = data.automatic_lights
	wipers = data.wipers
	trunk = data.trunk
	hood = data.hood
	fuel_cap = data.fuel_cap
	tray = data.tray
	music = {"media_id":media.media_id, "playing":media.playing, "track":int(media.track),
		"serial":int(media.get("serial", 0)), "format":media.get("format","disc")}
	return true

static func _integer_in_range(value: Variant, minimum: int, maximum: int) -> bool:
	return typeof(value) in [TYPE_FLOAT,TYPE_INT] and value >= minimum and value <= maximum and value == int(value)
