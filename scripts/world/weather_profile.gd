class_name WeatherProfile
extends Resource
## Values at the settled end of a transition. Wetness is normalized to a downpour.
@export var label: String
@export_range(0, 1) var cloud_cover: float
@export var fog_density: float
@export var fog_color: Color
@export var light_tint: Color
@export_range(0, 1) var precipitation: float
@export_range(0, 1) var wind: float
@export var temperature_delta: float
@export_range(0, 1) var wetness: float
@export_range(0, 1) var snow: float

static func make(title: String, cloud: float, fog: float, haze: Color, light: Color,
		drops: float, breeze: float, cooling: float, water: float, powder := 0.0) -> WeatherProfile:
	var profile := WeatherProfile.new()
	profile.label = title
	profile.cloud_cover = cloud
	profile.fog_density = fog
	profile.fog_color = haze
	profile.light_tint = light
	profile.precipitation = drops
	profile.wind = breeze
	profile.temperature_delta = cooling
	profile.wetness = water
	profile.snow = powder
	return profile
