extends SceneTree

const Vehicle = preload("res://scripts/vehicle/vehicle.gd")
const Model = preload("res://scripts/world/environment_state.gd")
const FOREST := Vector2(0,-9200)
var failed := false

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)

func brake_run(car: Node3D, state: Dictionary) -> float:
	car.reset_pose(0)
	car.set_environment_sample(state,90)
	car.speed = 20.0
	for tick in 600:
		car._advance(1.0/60,0,1,0)
		if is_zero_approx(car.speed): break
	check(is_zero_approx(car.speed) and car.wheel_contacts==4,"Complete stop on all four tires")
	return -car.position.z

func _run() -> void:
	var track := StaticBody3D.new()
	track.collision_layer = 4
	var collider := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(12,.4,100)
	collider.shape = slab
	track.add_child(collider)
	root.add_child(track)
	track.position = Vector3(0,-.2,-25)
	await physics_frame
	await physics_frame
	var car := Vehicle.new()
	root.add_child(car)
	var dry := Model.sample(FOREST,107,375,Vector2.UP)
	var rain := {}
	var drying := {}
	var fog := {}
	for minute in range(375,1375):
		var state := Model.sample(FOREST,107,minute,Vector2.UP)
		if rain.is_empty() and state.wetness>=.66: rain = state
		if not rain.is_empty() and state.precipitation==0 and state.wetness>.15 and state.wetness<.40:
			drying = state
			break
	for slot in range(160):
		var state := Model.sample(FOREST,107,375+dry.front_eta_minutes+slot*Model.INTERVAL/Model.real_seconds_per_game_minute+180,Vector2.UP)
		if state.weather==Model.FOG and state.wetness==0:
			fog = state
			break
	if rain.is_empty() or drying.is_empty() or fog.is_empty():
		push_error("Missing weather scenario")
		quit(1)
		return
	var results: Array[float] = []
	for state: Dictionary in [dry,rain,drying,fog]:
		results.append(brake_run(car,state))
		print("20 m/s -> 0; asphalt, tires 90%; ",state.weather," wetness ",state.wetness," grip ",car.contact_grip(0)," distance m ",results[-1])
	check(results[0] > 22 and results[0]<25,"Emergency brake within 8–9 m/s² at 20 m/s")
	check(results[1]>results[2] and results[2]>results[0] and is_equal_approx(results[0],results[3]),"Wet, drying, dry and dry fog braking order")
	for row: Array in [[{"wetness":1.0/3},.85],[{"wetness":2.0/3},.70],[{"wetness":1.0},.55],[{"snow":1.0},.50],[{"ice":1.0},.30]]:
		car.set_environment_sample(row[0])
		check(is_equal_approx(car.contact_grip(0),row[1]),"GDD contact coefficient")
	car.set_environment_sample({"snow":1.0},90,"winter")
	check(car.contact_grip(0)>.6,"Winter tread on snow")
	car.set_environment_sample({},90,"offroad")
	check(car.contact_grip(1)>car.config.dirt_grip and car.contact_grip(0)<1,"Off-road tread on dirt and asphalt")
	car.set_environment_sample(rain,0)
	check(car.contact_grip(0)<.6 and car.contact_grip(1)<car.contact_grip(0),"Worn tires and dirt reduce adhesion")
	car.set_environment_sample(dry,90)
	check(car.forecast_text().contains(dry.forecast_weather) and car.forecast_text().contains("падает") and car._pressure_label.text.ends_with("↓"),"Instrument and radio agree on approach")
	print(car.forecast_text())
	car.free()
	track.free()
	quit(1 if failed else 0)
