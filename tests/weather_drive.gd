extends "res://tests/camp_drive.gd"

const Model = preload("res://scripts/world/environment_state.gd")
const OUTPUT := "res://dist/weather-drive/"
const SEED := 107

func clock_at(minutes: float) -> void:
	game.journey.elapsed = minutes-375.0
	game.journey.hour = fposmod(minutes,1440)/60.0
	game.update_environment(0,game.journey.hour,floori(minutes/1440))
	car.night_lights(game.journey.hour>=19 or game.journey.hour<6)

func pose(edge: String, arc: float, reverse := false) -> void:
	var road: Curve3D = game.world.graph.curves[edge]
	var p := road.sample_baked(arc)
	var tangent := p.direction_to(road.sample_baked(arc+1))
	if reverse: tangent = -tangent
	game.world.update_world(-p.z,0,game.journey.hour,p.x,game.journey.game_day())
	car.position = Vector3(p.x,game.world.ground_height(p.x,p.z)+.42,p.z)
	car.rotation.y = atan2(-tangent.x,-tangent.z)
	car._edge_id = edge
	car.cockpit = true
	car._look = Vector2(0,0.12)
	car._camera.make_current()
	car.speed = 0.0
	car._rest_suspension()
	for i in 45:
		car._advance(1.0/60,0,1.0,0)
		car._update_camera(1.0/60,false)

func take(label: String, minutes: float) -> Dictionary:
	clock_at(minutes)
	for i in 12: await RenderingServer.frame_post_draw
	var point := Vector2(car.position.x,car.position.z)
	var heading := Vector2(-car.basis.z.x,-car.basis.z.z)
	var state := Model.sample(point,SEED,minutes,heading)
	var rendered_cover: float = game.world.day_cycle.material.get_shader_parameter("overcast")
	var bearing: Vector2 = game.world.day_cycle.material.get_shader_parameter("front_direction")
	require(absf(rendered_cover-state.cloud_cover)<.006 and bearing.dot(state.front_bearing)>.999,"Rendered sky follows local front for "+label)
	require(game.world.rain.visible==(state.precipitation>.01),"Rendered precipitation follows state for "+label)
	print("SHOT ",label," edge=",car._edge_id," xz=",point," minutes=",minutes," speed=",car.speed," front=",state.front_id," ETA=",state.front_eta_minutes," ahead ETA=",state.ahead_eta_minutes," cover=",state.cloud_cover," rain=",state.precipitation," wet=",state.wetness)
	require(root.get_texture().get_image().save_png(OUTPUT+label+".png")==OK,label)
	return state

func scenario() -> void:
	if not require(DisplayServer.get_name()!="headless","A rendered view is required"): return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	game.journey.route_seed = SEED
	game.begin()
	game.set_quality(1,false)
	game.hud.hide()
	pose("trunk/7",470.0)
	var point := Vector2(car.position.x,car.position.z)
	var start := Model.sample(point,SEED,400)
	var arrival := 400.0+float(start.front_eta_minutes)
	var now := arrival-44.0
	for tick in 240:
		car._advance(1.0/60,.72,0,0)
		car._update_camera(1.0/60,false)
		now += 1.0/(60.0*Model.real_seconds_per_game_minute)
		clock_at(now)
		if tick%5==0: await RenderingServer.frame_post_draw
	var moving := await take("01_approach",now)
	require(car.speed>2 and moving.front_strength>0 and moving.precipitation==0,"Dry approach with a visible front")
	for tick in 220:
		car._advance(1.0/60,0,1,0)
		car._update_camera(1.0/60,false)
	pose("shelter/8",game.world.graph.curves["shelter/8"].get_baked_length()-6,true)
	var parked := Vector2(car.position.x,car.position.z)
	var waiting := await take("02_parked_warning",now)
	game.hud.show()
	game.open_object("dashboard")
	game.take_action("forecast")
	require(game.page=="forecast" and car.forecast_text().contains("Дождь"),"Driver opens matching forecast on radio")
	for frame in 8: await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(OUTPUT+"02_radio.png")==OK,"Radio screenshot")
	game.show_page("")
	game.hud.hide()
	var at_car := now+float(waiting.front_eta_minutes)
	var drops := await take("03_parked_rain",at_car+float(waiting.transition_minutes)*4.0+5.0)
	require(waiting.front_id==drops.front_id and drops.precipitation>0 and Vector2(car.position.x,car.position.z)==parked,"Same moving front reaches a stationary car")
	var lingering := await take("04_parked_clearing",at_car+float(waiting.passage_minutes))
	require(lingering.wetness>0 and lingering.precipitation==0,"Parked after last drops")
	# The lookout spur doubles back toward the south. Observe both headings at the same time.
	var return_arc: float = game.world.graph.curves["shelter/8"].get_baked_length()-40
	pose("shelter/8",return_arc)
	var outbound := await take("05_spur_out",now)
	pose("shelter/8",return_arc,true)
	var inbound := await take("06_spur_return",now)
	require(absf(outbound.ahead_eta_minutes-inbound.ahead_eta_minutes)>5,"Turning changes the forecast along the next kilometre")
	pose("trunk/7",470)
	for tick in range(0,14*1440,3):
		var time := 1320.0+tick
		if fposmod(time,1440)>240 and fposmod(time,1440)<1320: continue
		var candidate := Model.sample(Vector2(car.position.x,car.position.z),SEED,time)
		if candidate.precipitation>.45:
			var night := await take("07_night_rain",time)
			require(car._lights[0].visible and night.wetness>.24,"Night road in rain with headlights")
			return
	require(false,"Nighttime rain found in two weeks")
