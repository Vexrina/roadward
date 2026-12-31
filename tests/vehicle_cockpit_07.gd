extends SceneTree
## Run with a graphical Godot build. Optional user argument is the output folder.
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
var car: Vehicle
var output := "user://vehicle-07"
var failures := 0

func _init() -> void:
	call_deferred("_run")

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _capture(label: String) -> void:
	car.reset_physics_interpolation()
	car._camera.reset_physics_interpolation()
	for i in 3: await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(output.path_join(label+".png")) == OK, "Save "+label)

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("A graphical display is required to capture the cabin.")
		quit(2)
		return
	var options := OS.get_cmdline_user_args()
	if not options.is_empty(): output = options[0]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#91b5ca")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#efece3")
	environment.environment.ambient_light_energy = .83
	root.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-1.04,-.48,0)
	sun.light_energy = .74
	root.add_child(sun)
	car = Vehicle.new()
	root.add_child(car)
	var road := Node3D.new()
	root.add_child(road)
	car._part(road,Vector3(0,-.055,0),Vector3(900,.1,900),car._material("#758a54"))
	car._part(road,Vector3(0,-.015,0),Vector3(9,.03,800),car._material("#62666c"))
	for i in 18:
		car._part(road,Vector3(-1.9,.012,-6*i-3),Vector3(.1,.02,3),car._material("#eddbab"))
	car.cockpit = true
	car.reset_pose(0)
	car._look = Vector2.ZERO
	car.sync_appearance(1,0,"","",13,0,"Ясно",59)
	car.set_environment_sample({"pressure_hpa":1019.0})
	car.speed = 20
	car.vehicle_state.gear = 3
	car.vehicle_state.lights = "low"
	car._sync_lights()
	for degrees in [0,90,-90]:
		car.actual_steer_angle = deg_to_rad(degrees)/4.2
		car._orient_wheels()
		car._update_camera(.1,false)
		_check(car.driver.grip_error.length()<.018,"Palm contact at %d°" % degrees)
		await _capture("cockpit_%d" % degrees)
	car.simple_hands = true
	car._look = Vector2(0,-.3)
	car._update_camera(.1,false)
	await _capture("cockpit_simple")
	car._look = Vector2.ZERO
	car.speed = 0
	car.vehicle_state.gear = 0
	car.vehicle_state.handbrake = true
	car._update_camera(.1,false)
	environment.environment.ambient_light_energy = .09
	sun.light_energy = .04
	environment.environment.background_color = Color("#142236")
	await _capture("cockpit_night")
	environment.environment.ambient_light_energy = .83
	sun.light_energy = .74
	environment.environment.background_color = Color("#91b5ca")
	car.cockpit = false
	car.vehicle_state.set_door(0,true)
	for i in 5: car._update_camera(.1,false)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 46.0
	camera.make_current()
	camera.position = Vector3(-4.5,2.4,-3.6)
	camera.look_at(Vector3(-.25,1.05,0))
	await _capture("wagon_door")
	car.vehicle_state.set_door(0,false)
	car.on_foot = true
	car._walk_pos = Vector3(-3.1,0,-.8)
	var pump := preload("res://scripts/station/interaction_target.gd").new()
	pump.kind = "pump"
	root.add_child(pump)
	pump.add_to_group("roadward_interactable")
	pump.position = Vector3(-3.3,1.05,.5)
	car._part(pump,Vector3(0,-.1,0),Vector3(.68,1.9,.7),car._material("#985239"))
	car._part(pump,Vector3(.35,.25,0),Vector3(.04,.31,.52),car._material("#ddd3ae"))
	car.driver.play_action("pump")
	for i in 8: car._update_camera(.1,false)
	camera.position = Vector3(-2.6,1.59,3.2)
	camera.look_at(Vector3(-1.25,.84,1.76))
	await _capture("fuel_nozzle")
	pump.free()
	car.free()
	print("Cockpit checks failed: ", failures, ", images at ", ProjectSettings.globalize_path(output))
	quit(1 if failures else 0)
