class_name EnvironmentState
extends RefCounted
## Pure world-space forecast. A front's normal points in its direction of travel.
## Positive signed age means the leading edge has crossed the observer.
const Profile = preload("res://scripts/world/weather_profile.gd")
const Regions = preload("res://scripts/world/region_sampler.gd")
const Stable := preload("res://scripts/world/stable_hash.gd")
const REAL_SECONDS_PER_GAME_MINUTE := 2.0
const INTERVAL := 3600.0
const DRY_SECONDS := 420.0
const HOLD := 60.0
const CELL_METERS := 25.0
const CACHE_SIZE := 96
static var _samples := {}
static var _lock := Mutex.new()
static var real_seconds_per_game_minute := REAL_SECONDS_PER_GAME_MINUTE:
	set(value):
		_lock.lock()
		real_seconds_per_game_minute = clampf(value, 1.0, 5.0)
		_samples.clear()
		_lock.unlock()
const CLEAR := "Ясно"
const CLOUD := "Облачно"
const OVERCAST := "Пасмурно"
const DRIZZLE := "Морось"
const RAIN := "Дождь"
const HEAVY := "Ливень"
const STORM := "Гроза"
const FOG := "Туман"
const SNOW := "Снег"
const BLIZZARD := "Метель"
const WIND := "Суховей"
const DUST := "Пыльная буря"

# Each ordered path is the permitted sequence of neighboring states for this system.
# Reverse travel down the same path clears the system after its trailing edge.
const PATHS := {
	CLEAR:[CLEAR], CLOUD:[CLEAR,CLOUD], WIND:[CLEAR,WIND], DUST:[CLEAR,WIND,DUST],
	FOG:[CLEAR,CLOUD,FOG], DRIZZLE:[CLEAR,CLOUD,OVERCAST,DRIZZLE],
	RAIN:[CLEAR,CLOUD,OVERCAST,DRIZZLE,RAIN],
	HEAVY:[CLEAR,CLOUD,OVERCAST,DRIZZLE,RAIN,HEAVY],
	STORM:[CLEAR,CLOUD,OVERCAST,DRIZZLE,RAIN,HEAVY,STORM],
	SNOW:[CLEAR,CLOUD,OVERCAST,SNOW], BLIZZARD:[CLEAR,CLOUD,OVERCAST,SNOW,BLIZZARD],
}
# Peak event weights and mean summer/winter surface temperatures (degrees Celsius).
# Snow entries are eligible only in freezing weather, liquid entries only above freezing.
const CLIMATES := {
	"Степь":[{CLOUD:24,WIND:38,DUST:4,DRIZZLE:7,RAIN:3,STORM:2},25.0,-6.0],
	"Хвойный лес":[{FOG:14,CLOUD:6,DRIZZLE:15,RAIN:38,SNOW:35},17.0,-13.0],
	"Смешанный лес":[{CLOUD:10,DRIZZLE:12,RAIN:36,FOG:10,HEAVY:5,SNOW:22},20.0,-8.0],
	"Пустыня":[{CLOUD:8,WIND:45,DUST:21},34.0,12.0],
	"Болото":[{FOG:31,DRIZZLE:26,RAIN:19,SNOW:12},19.0,-5.0],
	"Горы":[{CLOUD:12,FOG:16,RAIN:16,HEAVY:6,SNOW:30,BLIZZARD:7},10.0,-18.0],
	"Пригород":[{CLOUD:22,DRIZZLE:22,RAIN:16,FOG:7,SNOW:12},23.0,-3.0],
	"Малый город":[{CLOUD:28,DRIZZLE:16,RAIN:15,FOG:6,SNOW:10},24.0,-2.0],
	"Заброшенная зона":[{CLOUD:18,DRIZZLE:20,RAIN:16,FOG:8,SNOW:13},21.0,-5.0],
	"Побережье":[{CLOUD:12,DRIZZLE:18,RAIN:24,HEAVY:7,STORM:3,FOG:19},19.0,4.0],
}
static var _profiles: Dictionary = {}
static var _seeds := {}
static var _bands := {}
static var _summer_weights := {}
static var _winter_weights := {}

static func profiles() -> Dictionary:
	if not _profiles.is_empty():
		return _profiles
	var haze := Color("#bac4c4")
	var cool := Color("#d3dfed")
	var dust := Color("#ddb480")
	_profiles = {
		CLEAR:Profile.make(CLEAR,0,0,haze,Color.WHITE,0,.08,0,0),
		CLOUD:Profile.make(CLOUD,.44,.0007,haze,Color.WHITE,0,.18,-.5,0),
		OVERCAST:Profile.make(OVERCAST,.78,.002,haze,cool,0,.28,-1,0),
		DRIZZLE:Profile.make(DRIZZLE,.84,.0035,haze,cool,.22,.33,-1.5,1.0/3),
		RAIN:Profile.make(RAIN,.94,.006,haze,cool,.65,.51,-2,2.0/3),
		HEAVY:Profile.make(HEAVY,1,.013,haze,cool,1,.75,-3,1),
		STORM:Profile.make(STORM,1,.014,Color("#9da5b3"),cool,1,1,-4,1),
		FOG:Profile.make(FOG,.58,.028,Color("#d4d9d4"),cool,0,.03,-1,0),
		SNOW:Profile.make(SNOW,.87,.008,Color("#cfd8e3"),cool,.52,.34,-1,0,1),
		BLIZZARD:Profile.make(BLIZZARD,1,.024,Color("#d5dce3"),cool,1,.97,-4,0,1),
		WIND:Profile.make(WIND,.13,.001,dust,Color("#fff2dd"),0,.70,2,0),
		DUST:Profile.make(DUST,.28,.018,dust,Color("#ffdda8"),0,.96,4,0),
	}
	return _profiles

static func _roll(seed_value: int, stream: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(Vector2i(seed_value,stream))
	return rng.randf()

static func _climate(name: String) -> String:
	var index := Regions.Profiles.NAMES.find(name)
	if index < 0: return name
	return Regions.Profiles.profile(index).weather_table

static func _peak(region: String, roll: float, temperature: float) -> String:
	var cache := _winter_weights if temperature<=0 else _summer_weights
	if not cache.has(region):
		var options: Dictionary = CLIMATES[region][0]
		var thresholds := {}
		var total := 0.0
		for key: String in options:
			if key in [SNOW, BLIZZARD] and temperature > 0: continue
			if key in [DRIZZLE,RAIN,HEAVY,STORM] and temperature <= 0: continue
			total += options[key]
			thresholds[key] = total
		for key: String in thresholds: thresholds[key] /= total
		cache[region] = thresholds
	var weights: Dictionary = cache[region]
	for key: String in weights:
		if roll <= weights[key]: return key
	return CLOUD

static func _band(seed_value: int, index: int) -> Array:
	var key := Vector2i(seed_value,index)
	if not _bands.has(key):
		if _bands.size() >= 96: _bands.clear()
		_bands[key] = [_roll(seed_value,index*13+57),lerpf(120,300,_roll(seed_value,index*13+58))]
	return _bands[key]

static func _summer(minutes: float) -> float:
	return .5+.5*cos(TAU*minutes/(48.0*1440.0))

static func _diurnal(minutes: float) -> float:
	return 1.8*cos(TAU*(minutes/1440.0-.60))

static func _envelope(age: float) -> float:
	return smoothstep(-510.0, 120.0, age) * (1.0-smoothstep(360.0, 1360.0, age))

static func _timing(peak: String, base: float) -> Vector2:
	var transitions: int = 2*(PATHS[peak].size()-1)
	var duration := minf(base, (1500.0-HOLD)/maxi(1,transitions))
	return Vector2(duration, maxf(HOLD, 720.0-duration*transitions))

static func _state_at(path: Array, age: float, duration: float, hold: float) -> Dictionary:
	var count := path.size()-1
	var arrival := count*duration
	var rising := clampf(age/duration, 0, count)
	var falling := clampf((age-arrival-hold)/duration, 0, count)
	var outbound := age > arrival+hold
	var index := floori(falling if outbound else rising)
	var source := count-index if outbound else index
	var target := maxi(0,source-1) if outbound else mini(count,source+1)
	var blend := (falling if outbound else rising)-index
	var a: Profile = _profiles[path[source]]
	var b: Profile = _profiles[path[target]]
	var sky := smoothstep(0,.4,blend)
	var wind := smoothstep(.2,.6,blend)
	var rain := smoothstep(.4,.8,blend)
	var water := smoothstep(.6,1,blend)
	var wet := lerpf(a.wetness,b.wetness,water)
	var snow := lerpf(a.snow,b.snow,water)
	# Remaining water from previous states decays in absolute time even if no chunk is loaded.
	if outbound:
		for step in range(count,0,-1):
			var since := age - (arrival+hold+(count-step+.6)*duration)
			if since < 0: break
			var retention := 1.0-smoothstep(0,DRY_SECONDS,since)
			var past: Profile = _profiles[path[step]]
			wet = maxf(wet,past.wetness*retention)
			snow = maxf(snow,past.snow*retention)
	return {"weather":a.label if rain<.5 else b.label, "cloud_cover":lerpf(a.cloud_cover,b.cloud_cover,sky),
		"wind":lerpf(a.wind,b.wind,wind), "sound":lerpf(a.precipitation,b.precipitation,wind),
		"precipitation":lerpf(a.precipitation,b.precipitation,rain),
		"snowfall":lerpf(a.precipitation*a.snow,b.precipitation*b.snow,rain), "wetness":wet, "snow":snow,
		"temperature_delta":lerpf(a.temperature_delta,b.temperature_delta,sky),
		"fog_density":lerpf(a.fog_density,b.fog_density,sky), "fog_color":a.fog_color.lerp(b.fog_color,sky),
		"light_tint":a.light_tint.lerp(b.light_tint,sky), "thunder":lerpf(float(a.label==STORM),float(b.label==STORM),sky)}

static func sample(xz: Vector2, seed_value: int, absolute_minutes: float, heading := Vector2.ZERO) -> Dictionary:
	var cell := Vector2i((xz/CELL_METERS).round())
	var tick := roundi(absolute_minutes*4.0)
	var direction := 0 if heading.is_zero_approx() else posmod(roundi(heading.angle()*180.0/PI),360)+1
	var key := Vector4i(seed_value,cell.x,cell.y,tick)
	_lock.lock()
	if not _samples.has(key):
		if _samples.size() >= CACHE_SIZE:
			for oldest in _samples:
				_samples.erase(oldest)
				break
		_samples[key] = {}
	var courses: Dictionary = _samples[key]
	if not courses.has(direction):
		var course := Vector2.ZERO if direction == 0 else Vector2.from_angle(deg_to_rad(direction-1))
		var sample_now := _sample_at(Vector2(cell)*CELL_METERS,seed_value,tick*.25,course)
		sample_now.make_read_only()
		courses[direction] = sample_now
	var entry: Dictionary = courses[direction]
	_lock.unlock()
	return entry

static func _sample_at(xz: Vector2, seed_value: int, absolute_minutes: float, heading: Vector2) -> Dictionary:
	var scale := real_seconds_per_game_minute
	var region: Dictionary = Regions.sample(xz,seed_value)
	# The normal and speed stay fixed for a seed. Parallel bands have distinct event strengths.
	if not _seeds.has(seed_value):
		if _seeds.size() >= 32: _seeds.clear()
		var angle := lerpf(-.92,.92,_roll(seed_value,11))
		_seeds[seed_value] = [Vector2(sin(angle),cos(angle)),lerpf(3,8,_roll(seed_value,12)),2220.0+210.0*_roll(seed_value,13)]
	var geometry: Array = _seeds[seed_value]
	var direction: Vector2 = geometry[0]
	var speed: float = geometry[1]
	var phase: float = absolute_minutes*scale-geometry[2]-xz.dot(direction)/speed
	var band := floori((phase+1600.0)/INTERVAL)
	var age := phase-band*INTERVAL
	var parameters := _band(seed_value,band)
	var roll: float = parameters[0]
	var duration: float = parameters[1]
	var at_passage := absolute_minutes-age/scale
	# Sample the season at passage to keep the event type stable throughout a front.
	# Ambient temperature itself follows the continuous solar and seasonal cycles.
	var summer := _summer(at_passage)
	var day_temp := _diurnal(at_passage)
	var summer_now := _summer(absolute_minutes)
	var day_temp_now := _diurnal(absolute_minutes)
	var sampled: Dictionary = region.duplicate()
	sampled.ambience = Regions.Profiles.ambient_layers(region.weights)
	profiles()
	var totals := {"cloud_cover":0.0,"fog_density":0.0,"precipitation":0.0,"wind":0.0,"sound":0.0,
		"wetness":0.0,"snow":0.0,"snowfall":0.0,"ice":0.0,"temperature_c":0.0,"thunder":0.0}
	var fog_color := Color(0,0,0,1)
	var tint := Color(0,0,0,1)
	for name: String in region.weights:
		var w: float = region.weights[name]
		var table := _climate(name)
		var climate: Array = CLIMATES[table]
		var temperature := lerpf(climate[2],climate[1],summer)+day_temp
		var peak := _peak(table,roll,temperature)
		var timing := _timing(peak,duration)
		var data := _state_at(PATHS[peak],age,timing.x,timing.y)
		var air := lerpf(climate[2],climate[1],summer_now)+day_temp_now+float(data.temperature_delta)
		for key: String in totals:
			if key == "ice": totals[key] += w*data.wetness*(1.0-smoothstep(-2,0,air))
			elif key == "temperature_c": totals[key] += w*(air)
			else: totals[key] += w*data[key]
		fog_color += Color(data.fog_color)*w
		tint += Color(data.light_tint)*w
		if name == region.biome:
			sampled.weather = data.weather
			sampled.forecast_weather = peak
	# Continuous local gusts and haze within one cloud band. Advection uses the
	# same world velocity as the front and freezes with the absolute clock.
	var advected := xz-direction*speed*absolute_minutes*scale
	var gust := sin(advected.x*.00067+seed_value*.173)*cos(advected.y*.00091-seed_value*.137)
	totals.wind = clampf(totals.wind*(1.0+.12*gust),0,1)
	totals.fog_density *= 1.0+.08*gust
	sampled.merge(totals,true)
	fog_color.a = 1
	tint.a = 1
	sampled.fog_color = fog_color.lerp(region.get("fog_color",fog_color),.32)
	sampled.light_tint = tint * region.get("light_tint", Color.WHITE)
	# Between systems the visible weather is clear. Forecast the next leading edge
	# once the previous system (including its longest cloud train) has passed.
	if age>1900.0:
		age -= INTERVAL
		band += 1
		var table := _climate(region.biome)
		var forecast_climate: Array = CLIMATES[table]
		var crossing := absolute_minutes-age/scale
		var air := lerpf(forecast_climate[2],forecast_climate[1],_summer(crossing))+_diurnal(crossing)
		sampled.forecast_weather = _peak(table,_band(seed_value,band)[0],air)
	sampled.front_id = band
	sampled.front_direction = direction
	sampled.front_speed = speed * scale
	sampled.speed_mps = speed
	sampled.front_position = xz+direction*age*speed
	sampled.front_bearing = direction if age>=0 else -direction
	sampled.front_spread = 1.0-smoothstep(0,100,absf(age))
	sampled.front_strength = smoothstep(-460,0,age)*(1.0-smoothstep(360,1200,age))
	sampled.cirrus = smoothstep(-580,-220,age)*(1.0-smoothstep(0,260,age))
	sampled.front_eta_minutes = -age / scale
	var ahead_point := ((xz+heading*1000.0)/CELL_METERS).round()*CELL_METERS
	sampled.ahead_eta_minutes = (-age + (ahead_point-xz).dot(direction)/speed) / scale
	sampled.ahead_weather = sampled.forecast_weather
	if not heading.is_zero_approx():
		var ahead := Regions.sample(ahead_point,seed_value)
		var table := _climate(ahead.biome)
		var climate: Array = CLIMATES[table]
		var crossing: float = absolute_minutes+sampled.ahead_eta_minutes
		var temperature := lerpf(climate[2],climate[1],_summer(crossing))+_diurnal(crossing)
		sampled.ahead_weather = _peak(table,_band(seed_value,band)[0],temperature)
	var dropping := [DRIZZLE,RAIN,HEAVY,STORM,SNOW,BLIZZARD]
	var next_duration: float = _band(seed_value,band)[1]
	var timing := _timing(sampled.forecast_weather,next_duration)
	var until_drops := 2.4*timing.x/scale
	var until_ahead := 2.4*_timing(sampled.ahead_weather,next_duration).x/scale
	sampled.precipitation_eta_minutes = sampled.front_eta_minutes+until_drops if sampled.forecast_weather in dropping else null
	sampled.ahead_precipitation_eta_minutes = sampled.ahead_eta_minutes+until_ahead if sampled.ahead_weather in dropping else null
	sampled.pressure_hpa = 1018.0-13.0*_envelope(age)
	sampled.pressure_trend = -13.0*(_envelope(age+0.5)-_envelope(age-0.5))*60.0*scale
	sampled.transition_minutes = timing.x/scale
	sampled.hold_minutes = timing.y/scale
	sampled.passage_minutes = (timing.y + 2.0*(PATHS[sampled.forecast_weather].size()-1)*timing.x)/scale
	return sampled
