extends SceneTree

const Model = preload("res://scripts/world/environment_state.gd")
const FOREST := Vector2(0,-9200)
const SEED := 107
var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)

func _initialize() -> void:
	var before := Model.sample(FOREST,SEED,375,Vector2.UP)
	check(before.biome == "Хвойный лес" and before.forecast_weather == Model.RAIN,"Reproducible forest rain")
	check(before.cirrus>0 and before.precipitation==0 and before.pressure_trend<0,"Advance warning on a dry road")
	var arrival: float = 375+before.front_eta_minutes
	var direction: Vector2 = before.front_direction
	var duration: float = before.transition_minutes
	var t0 := arrival + duration*2 # overcast -> drizzle
	var sky := Model.sample(FOREST,SEED,t0+duration*.15)
	var wind := Model.sample(FOREST,SEED,t0+duration*.30)
	var rain := Model.sample(FOREST,SEED,t0+duration*.52)
	var road := Model.sample(FOREST,SEED,t0+duration*.75)
	check(sky.cloud_cover>.78 and sky.sound==0 and sky.precipitation==0,"Cloud phase")
	check(wind.sound>0 and wind.precipitation==0 and wind.wetness==0,"Acoustic phase")
	check(rain.precipitation>0 and rain.wetness==0,"First drops before wet surface")
	check(road.precipitation>rain.precipitation and road.wetness>0,"Delayed wetness")
	var back := Model.sample(FOREST,SEED,t0+duration*.75)
	check(back == road,"Stopped clock freezes every channel")
	var skipped := Model.sample(FOREST,SEED,arrival + before.passage_minutes + 240)
	check(skipped.wetness==0 and skipped.precipitation==0,"Four-hour sleep after front dries road")
	check(Model.sample(FOREST+Vector2(35000,1200),SEED,t0) != road and Model.sample(FOREST,SEED,t0+duration*.75) == road,"Re-entry reproduces point including road history")
	var passed_at := snappedf(arrival+5.0,.25)
	var passed := Model.sample(FOREST,SEED,passed_at)
	check(absf((passed.front_position-before.front_position).dot(direction)-(passed_at-375)*before.front_speed)<.03,"Physical front displacement")
	var toward := Model.sample(FOREST,SEED,375,-direction)
	var away := Model.sample(FOREST,SEED,375,direction)
	check(toward.ahead_eta_minutes<before.front_eta_minutes and away.ahead_eta_minutes>before.front_eta_minutes,"Detour delays the encounter")
	var ahead := Model.sample(FOREST-direction*1000.0,SEED,375)
	check(absf(ahead.front_eta_minutes-toward.ahead_eta_minutes)<.001,"Ahead timing matches weather in that world point")
	var peak := 0.0
	var peak_time := 0.0
	var dry := 0.0
	var cleared := 0.0
	var drops := 0.0
	for tick in range(-480,4000):
		var time := snappedf(arrival,.25)+tick*.25
		var point := Model.sample(FOREST,SEED,time)
		if drops==0 and point.precipitation>0: drops=time
		if point.wetness>peak+.00001:
			peak=point.wetness
			peak_time=time
		if peak>.65 and cleared==0 and point.cloud_cover==0:
			cleared=time
			check(point.wetness>0,"Clearing sky above drying road")
		if cleared!=0 and dry==0 and point.wetness==0: dry=time
	check(absf(375+before.precipitation_eta_minutes-drops)<.26,"Forecast agrees with measured first drops")
	check(peak>.66 and dry>cleared,"Forest rain reaches expected peak then dries")
	for roll in [0,.15,.3,.5,.75,.9,.99]:
		check(Model._peak("Степь",roll,20) not in [Model.SNOW,Model.BLIZZARD,Model.FOG],"Steppe table")
		check(Model._peak("Хвойный лес",roll,20) not in [Model.DUST,Model.STORM,Model.SNOW],"Summer forest table")
		check(Model._peak("Хвойный лес",roll,-10) not in [Model.RAIN,Model.DRIZZLE],"Winter forest table")
	var found_fog := false
	var found_snow := false
	var found_ice := false
	for slot in range(160):
		var crossing := arrival + slot * Model.INTERVAL / Model.real_seconds_per_game_minute
		var onset := Model.sample(FOREST,SEED,crossing)
		var point := Model.sample(FOREST,SEED,crossing + onset.passage_minutes*.5)
		if point.weather==Model.FOG:
			found_fog = true
			check(point.precipitation==0 and point.wetness==0 and point.ice==0 and point.fog_density>.02,"Dry fog reduces visibility alone")
		if point.weather==Model.SNOW and Model._summer(crossing)<.25:
			found_snow = true
			check(point.temperature_c<0 and point.snow>0,"Freezing forest snowfall")
		for offset in range(0,800,15):
			var frozen := Model.sample(FOREST,SEED,crossing+offset)
			if frozen.temperature_c<0 and frozen.ice>.1 and frozen.wetness>0: found_ice = true
		if found_ice and found_fog and found_snow: break
	check(found_fog and found_snow,"Observed fog and winter snow in forecast calendar")
	check(found_ice,"Residual water freezes as the surface cools")
	var almost := Model.sample(FOREST,SEED,1439.999)
	var midnight := Model.sample(FOREST,SEED,1440.001)
	check(absf(almost.pressure_hpa-midnight.pressure_hpa)<.001 and absf(almost.cloud_cover-midnight.cloud_cover)<.001,"Continuous midnight")
	print("FOREST seed=",SEED," XZ=",FOREST," warning=",arrival-120," leading_edge=",arrival," transition=",duration," first_drops=",drops," peak=",peak," peak_time=",peak_time," clear=",cleared," dry=",dry," front_direction=",direction," speed_m_per_game_min=",before.front_speed)
	quit(1 if failed else 0)
