extends RefCounted

# Duration in hours, recovery per hour and properties of the physical berth.
const PLACES := {
	"ground": {"label":"Земля у костра","hours":3.5,"rate":5.5,"insulation":0.0,"quiet":0.10,"shade":0.0,"furniture":0.0},
	"chair": {"label":"Кресло","hours":3.75,"rate":5.8,"insulation":0.50,"quiet":0.35,"shade":0.35,"furniture":0.20},
	"car": {"label":"Сиденье легковой машины","hours":5.0,"rate":6.2,"insulation":0.45,"quiet":0.45,"shade":0.40,"furniture":0.25},
	"tent": {"label":"Палатка со спальником","hours":7.5,"rate":9.2,"insulation":0.65,"quiet":0.30,"shade":0.65,"furniture":0.45},
	"van": {"label":"Спальное место в фургоне","hours":8.0,"rate":14.0,"insulation":0.74,"quiet":0.65,"shade":0.82,"furniture":0.80},
	"camper": {"label":"Койка кемпера","hours":8.25,"rate":14.0,"insulation":0.80,"quiet":0.70,"shade":0.85,"furniture":0.90},
	"bed": {"label":"Кровать в доме","hours":9.0,"rate":15.0,"insulation":0.94,"quiet":0.85,"shade":0.90,"furniture":1.0},
}

static func estimate(place: String, climate: Dictionary, hour: float, satiety: float,
		restedness: float, nearby_pet: bool, music_on: bool) -> Dictionary:
	if not PLACES.has(place): return {}
	var p: Dictionary = PLACES[place]
	var temperature := lerpf(climate.temperature_c, 19.0, p.insulation)
	var thermal := clampf((absf(temperature - 19.0) - 5.0) / 22.0, 0, 1)
	var noise := clampf(0.18 + 0.6 * climate.wind + 0.22 * climate.precipitation, 0, 1) * (1.0 - float(p.quiet))
	if music_on and place in ["car","van","camper"]: noise = minf(1, noise + 0.4)
	var daylight := clampf(sin((hour - 6.0) * TAU / 24.0), 0, 1)
	var light := daylight * (1.0 - float(p.shade))
	var hunger := 1.0 - smoothstep(0, 55, satiety)
	var quality := clampf(0.92 + 0.08 * float(p.furniture) + (0.055 if nearby_pet else 0.0)
		- 0.24 * thermal - 0.16 * noise - 0.12 * light - 0.18 * hunger, 0.42, 1.05)
	var hours := snappedf(float(p.hours) * (0.8 + 0.2 * quality), 0.25)
	var after := minf(100.0, restedness + hours * float(p.rate) * quality)
	var wake := posmod(roundi((hour + hours) * 60), 1440)
	var summary := "%s · %.2f ч, подъём в %02d:%02d\nБодрость %d → %d%%" % [
		p.label, hours, floori(wake / 60.0), wake % 60, roundi(restedness), roundi(after)]
	summary += "\nВоздух у постели %+d °C · %s · %s" % [roundi(temperature),
		"шумно" if noise > 0.35 else "тихо", "светло" if light > 0.35 else "темно"]
	if hunger > 0.15: summary += " · мешает голод"
	if nearby_pet: summary += " · спутник рядом"
	return {"place":place,"label":p.label,"hours":hours,"gain":after-restedness,
		"after":after,"quality":quality,"summary":summary}
