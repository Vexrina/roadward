extends SceneTree

const World := preload("res://scripts/world/world.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
const Practical := preload("res://scripts/world/lighting/practical_lights.gd")
const Climate := preload("res://scripts/world/environment_state.gd")
var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	for seconds: float in [1,2,5]:
		Climate.real_seconds_per_game_minute = seconds
		for i in 40:
			var minute := float(i)*Climate.INTERVAL/seconds
			var sample := Climate.sample(Vector2.ZERO,107,minute,Vector2.UP)
			var again := Climate.sample(Vector2(5,-5),107,minute+.0625,Vector2.UP)
			check(is_same(sample,again) and sample.is_read_only(),"Immutable weather cell")
			check(sample.speed_mps>=3 and sample.speed_mps<=8,"Front velocity")
			var length: float = sample.passage_minutes*seconds
			var transition: float = sample.transition_minutes*seconds
			check(length >= 719.99 and length <= 1500.01 and transition>=120 and transition<=300,"Front timing")
			var next := Climate.sample(Vector2.ZERO,107,minute+Climate.INTERVAL/seconds)
			check(next.front_id == sample.front_id+1,"One front per real hour")
	Climate.real_seconds_per_game_minute = Climate.REAL_SECONDS_PER_GAME_MINUTE
	var world := World.new()
	root.add_child(world)
	var car := Vehicle.new()
	car.road_world = world
	root.add_child(car)
	car.reset_pose(0)
	var cycle := world.day_cycle
	for day in [0,24]:
		for hour in ([4.5,21.0] if day==0 else [8.5,16.0]):
			cycle.sync(hour,day,"Ясно")
			check(absf(cycle.sun.basis.z.y)<.01,"Seasonal horizon")
	for phase in [0.0,.25,.5,.75]:
		var days := fposmod(phase-.43,1.0)*29.53
		cycle.sync(fposmod(days,1.0)*24.0,floori(days),"Ясно")
		check(absf(cycle.sun.basis.z.dot(cycle.moon.basis.z)-cos(TAU*phase))<.0001,"Lunar phase separation")
	var targets := Node3D.new()
	world.add_child(targets)
	targets.global_position = car._camera.global_position
	for i in 10:
		var body := Node3D.new()
		targets.add_child(body)
		body.position.x = i*.35
		Practical.attach(body,"fire" if i==0 else "pump")
	cycle.sync(12.0,0,"Ясно")
	cycle._process(.2)
	for light in targets.find_children("*","OmniLight3D",true,false):
		check(not light.visible,"No dynamic outdoor light in daylight")
	cycle.sync(23.0,0,"Ясно")
	car.night_lights(true)
	cycle._process(.2)
	var emitting := 2
	for light in cycle._local_lights:
		if light.light_energy > 0 and light.is_visible_in_tree(): emitting += 1
	check(emitting==6,"Six practical and vehicle lights")
	var fire: OmniLight3D = targets.get_child(0).find_children("*","OmniLight3D",true,false)[0]
	var before := fire.light_energy
	cycle._process(.051)
	check(fire.light_energy!=before and absf(fire.light_energy/1.55-1.0)<=.18,"Bounded fire flicker")
	targets.free()
	car.night_lights(false)
	if DisplayServer.get_name() != "headless":
		var destination := ProjectSettings.globalize_path("res://dist/light-06")
		DirAccess.make_dir_recursive_absolute(destination)
		car._camera.reparent(car,false)
		car._camera.global_position = car.global_position+Vector3(-5,3.8,7.8)
		car._camera.look_at(car.global_position+Vector3(1,.98,-2))
		car._camera.make_current()
		for hour: float in [4.75,12.0,20.75]:
			for weather: String in ["Ясно","Облачно","Дождь"]:
				cycle.sync(hour,0,weather)
				for frame in 15: await RenderingServer.frame_post_draw
				var img := root.get_texture().get_image()
				check(img.save_png(destination.path_join("%.2f-%s.png"%[hour,weather]))==OK,"Lighting capture")
	print("Seasonal lighting failures: ", failures)
	car.free()
	world.free()
	await create_timer(.25).timeout
	quit(1 if failures else 0)
