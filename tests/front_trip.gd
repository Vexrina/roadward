extends "res://tests/camp_drive.gd"

const Climate := preload("res://scripts/world/environment_state.gd")
const FOLDER := "res://dist/front-trip/"

func scenario() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	game.journey.route_seed = 107
	game.begin()
	var point := Vector3(0,0,-9200)
	var edge: String = game.world.graph.legacy_edge(point,"main")
	var curve: Curve3D = game.world.graph.curves[edge]
	var arc := curve.get_closest_offset(point)
	point = curve.sample_baked(arc)
	var tangent := curve.sample_baked(arc+1)-point
	car.apply_route_pose({"edge_id":edge,"arc_m":arc,"heading":atan2(-tangent.x,-tangent.z),"direction":1,"lateral_m":0.0})
	car.cockpit = true
	game._physics_process(1.0/60)
	var pos := Vector2(point.x,point.z)
	var heading := Vector2(tangent.x,tangent.z).normalized()
	var at := 310.0
	var last_wet := 0.0
	var drops := false
	var dry := false
	var peak := 0.0
	var peak_at := 0.0
	var saved := false
	var warned := false
	var trace := FileAccess.open(FOLDER+"parking.csv", FileAccess.WRITE)
	trace.store_line("minute,cloud,precipitation,wetness,pressure_hpa,eta_min")
	for i in 1200:
		game.journey._advance_clock((at-game.journey.absolute_minutes())/60.0)
		game._physics_process(0.0)
		var state: Dictionary = game.world.environment_sample
		trace.store_csv_line(PackedStringArray([str(at),str(state.cloud_cover),str(state.precipitation),str(state.wetness),str(state.pressure_hpa),str(state.front_eta_minutes)]))
		if not warned and state.cirrus>.001:
			warned=true
			print("Warning at ",at," estimated arrival ",at+state.front_eta_minutes," edge ",edge," arc ",arc," XZ ",pos)
			await shot("warning")
		if not drops and state.precipitation>.01:
			drops=true
			print("First drops at ",at)
			await shot("drops")
			game.open_object("dashboard")
			game.take_action("forecast")
			require(game.page=="forecast" and car.forecast_text().contains("гПа"),"Dashboard radio forecast")
			game.show_page("inventory")
			game.take_action("forecast")
			require(game.page=="forecast","TAB radio forecast")
			game.show_page("")
		if state.wetness>peak:
			peak=state.wetness
			peak_at=at
		if not saved and state.precipitation>.1 and state.precipitation<.95 and state.wetness>.01:
			game.save_trip()
			game.journey = Trip.new()
			game.restore_trip()
			var restored: Dictionary = game.world.environment_sample
			require(absf(restored.wetness-state.wetness)<.001 and absf(restored.pressure_hpa-state.pressure_hpa)<.001,"Reload inside front")
			saved=true
		if drops and peak>.2 and last_wet>.001 and state.wetness<=.001:
			dry=true
			print("Peak wetness ",peak," at ",peak_at," dry at ",at)
			await shot("dry")
			break
		last_wet=state.wetness
		at+=1
	trace.close()
	require(warned and drops and saved and dry,"Complete stationary passage")
	game.journey._advance_clock((peak_at-game.journey.absolute_minutes())/60.0)
	for frame in 90:
		control("rw_gas",1)
		game._physics_process(1.0/60)
	control("rw_gas",0)
	await shot("moving")
	var along := Climate.sample(pos+heading*1000,107,peak_at,heading)
	var other := Climate.sample(pos-heading*1000,107,peak_at,-heading)
	print("Arrival in northbound vs southbound sample, one km: ",along.front_eta_minutes," / ",other.front_eta_minutes)
	require(absf(along.front_eta_minutes-other.front_eta_minutes)>1,"Turning changes arrival")
	for minute in range(1320, 1440*8):
		var hour := posmod(minute,1440)/60.0
		if hour>4 and hour<22: continue
		var night := Climate.sample(pos,107,minute,heading)
		if night.precipitation<.5: continue
		game.journey._advance_clock((minute-game.journey.absolute_minutes())/60.0)
		game._physics_process(0.0)
		game.refresh()
		await shot("night-rain")
		print("Night rain absolute minute ",minute," headlights ",car._lights[0].visible)
		require(car._lights[0].visible,"Headlights in night rain")
		return
	require(false,"Night rain within eight days")

func shot(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	for frame in 3: await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(FOLDER+label+".png")==OK,label)
