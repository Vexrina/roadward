extends Node
## Journey hour is the only clock. Cloud drift and lunar phase survive save/load and pause.

const Palette = preload("res://scripts/world/lighting/palette.gd")
@export var palette: Palette = preload("res://scripts/world/lighting/day_palette.tres")
var environment: Environment
var sun: DirectionalLight3D
var moon := DirectionalLight3D.new()
var material := ShaderMaterial.new()
var time_of_day := 0.0
var quality := 1
var _last_sky_minute := -INF
var _last_sky := {}

func setup(target: Environment, light: DirectionalLight3D) -> void:
	environment = target
	sun = light
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	material.shader = preload("res://scripts/world/lighting/road_sky.gdshader")
	material.set_shader_parameter("cloud_noise", preload("res://scripts/world/lighting/cloud_noise.png"))
	sky.sky_material = material
	target.sky = sky
	target.background_mode = Environment.BG_SKY
	target.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	target.ambient_light_sky_contribution = 1.0
	target.fog_enabled = true
	target.fog_sky_affect = 0.0
	target.tonemap_mode = Environment.TONE_MAPPER_ACES
	target.tonemap_white = 4.0
	target.glow_intensity = 0.28
	target.glow_hdr_threshold = 1.05
	target.ssao_radius = 0.48
	target.ssao_intensity = 0.65
	moon.name = "Moonlight"
	moon.light_color = Color("#a6c0ee")
	add_child(moon)
	set_quality(quality)

func set_quality(level: int) -> void:
	quality = clampi(level, 0, 2)
	if environment == null: return
	material.set_shader_parameter("detail", quality)
	environment.glow_enabled = quality == 2
	environment.ssao_enabled = quality == 2
	environment.adjustment_enabled = quality > 0
	sun.shadow_enabled = quality > 0
	sun.directional_shadow_max_distance = 42.0 if quality == 1 else 72.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality == 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.shadow_enabled = quality == 2
	moon.directional_shadow_max_distance = 30.0

func _visible_change(next: Dictionary) -> bool:
	if _last_sky.is_empty(): return true
	# Avoid rebuilding the panorama for tiny changes in local weather. Driving,
	# gauges and wheel contacts still read every unrounded world sample.
	for key: String in ["cloud_cover","front_strength","front_spread","cirrus","precipitation","thunder"]:
		if absf(next[key]-_last_sky[key])>.003: return true
	return (
		absf(next.fog_density - _last_sky.fog_density) > .00003
		or next.front_bearing != _last_sky.front_bearing
		or next.fog_color.to_rgba32() != _last_sky.fog_color.to_rgba32()
		or next.light_tint.to_rgba32() != _last_sky.light_tint.to_rgba32()
	)

func sync(hour: float, game_day: int, weather: Variant) -> void:
	time_of_day = fposmod(hour,24.0)/24.0
	var minute := float(game_day)*1440.0+hour*60.0
	if weather is Dictionary and weather.has("front_bearing"):
		if absf(minute-_last_sky_minute)<.08 and not _visible_change(weather): return
		_last_sky = weather
		_last_sky_minute = minute
	else:
		_last_sky = {}

	var angle := TAU * (time_of_day - 0.25)
	var east := Vector3(0.65, 0.0, -0.76).normalized()
	var noon := Vector3(-east.z * 0.44, 0.90, east.x * 0.44).normalized()
	var solar_dir := (east*cos(angle) + noon*sin(angle)).normalized()
	var lunar_dir := -solar_dir
	sun.basis = Basis.looking_at(-solar_dir)
	moon.basis = Basis.looking_at(-lunar_dir)
	var t := time_of_day
	var state: Dictionary = weather if weather is Dictionary else {}
	# String presets remain available to the isolated lighting scene.
	if state.is_empty() and weather is String and weather != "Ясно":
		var preset = preload("res://scripts/world/environment_state.gd").profiles().get(weather)
		if preset:
			state = {"cloud_cover":preset.cloud_cover,"fog_color":preset.fog_color,
				"fog_density":preset.fog_density,"light_tint":preset.light_tint}
	var cover := float(state.get("cloud_cover",0))
	var haze: Color = state.get("fog_color",Color("#bac4c4"))
	var tint: Color = state.get("light_tint",Color.WHITE)
	var night := 1.0 - smoothstep(-0.19, 0.11, solar_dir.y)
	environment.tonemap_exposure = lerpf(0.52, 0.85, night)
	haze = haze.lerp(Color("#56647c"), night)
	var horizon := palette.horizon.sample(t).lerp(haze,cover*0.52+(0.05 if not state.is_empty() else 0.0))*tint
	var sun_color := palette.sunlight.sample(t)*tint
	var day_number := float(game_day) + t
	var phase := TAU * fposmod(day_number / 29.53 + 0.43, 1.0)
	sun.light_energy = palette.direct_energy.sample(t) * (1.0 - 0.50 * cover)
	sun.light_color = sun_color
	moon.light_energy = night * (0.12 + 0.09 * (1.0 - cos(phase)))
	environment.ambient_light_energy = palette.sky_energy.sample(t)
	environment.adjustment_saturation = lerpf(1.04, 0.90, night)
	environment.adjustment_contrast = lerpf(1.01, 0.96, night)
	environment.fog_light_color = horizon
	environment.fog_density = palette.mist.sample(t)+float(state.get("fog_density",0))
	material.set_shader_parameter("zenith", palette.zenith.sample(t).lerp(haze, cover * 0.58))
	material.set_shader_parameter("horizon", horizon)
	material.set_shader_parameter("cloud_base",palette.cloud_base.sample(t)*tint)
	material.set_shader_parameter("cloud_top", palette.cloud_top.sample(t))
	material.set_shader_parameter("sunlight", sun_color)
	material.set_shader_parameter("solar_direction", sun.basis.z)
	material.set_shader_parameter("lunar_direction", moon.basis.z)
	material.set_shader_parameter("phase_light", Vector2(sin(phase), -cos(phase)))
	material.set_shader_parameter("night", 1.0 - smoothstep(-0.19, -0.035, solar_dir.y))
	material.set_shader_parameter("overcast", cover)
	var direction: Vector2 = state.get("front_direction",Vector2.UP)
	var distance := day_number * float(state.get("front_speed",60.0)) / 35.0
	# A positive offset in the noise lookup moves clouds in the negative UV direction.
	var drift := -direction*distance
	material.set_shader_parameter("wind_offset",drift.posmod(1.0))
	material.set_shader_parameter("cirrus_offset",(drift*Vector2(.6,1.15)).posmod(1.0))
	material.set_shader_parameter("detail_offset",(drift*2.7).posmod(1.0))
	material.set_shader_parameter("cirrus_amount",state.get("cirrus",0.0))
	material.set_shader_parameter("rain_amount",state.get("precipitation",0.0))
	material.set_shader_parameter("front_spread",state.get("front_spread",0.0))
	material.set_shader_parameter("storm_amount",state.get("thunder",0.0))
	var flash := pow(maxf(0.0,cos(TAU*day_number*219.0)),40.0)
	material.set_shader_parameter("distant_flash",flash*float(state.get("thunder",0.0)))
	set_front(state.get("front_bearing",-direction),state.get("front_strength",0.0))

## Plan-view direction uses world X/Z. Strength is controlled by the active weather.
func set_front(direction: Vector2, strength: float) -> void:
	material.set_shader_parameter("front_direction", direction.normalized() if not direction.is_zero_approx() else Vector2.UP)
	material.set_shader_parameter("front_strength", clampf(strength, 0.0, 1.0))
