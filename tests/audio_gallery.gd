extends SceneTree

const World := preload("res://scripts/world/world.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
const Audio := preload("res://scripts/audio/road_audio.gd")
const Target := preload("res://scripts/station/interaction_target.gd")
const EDGE := "trunk/16"
var errors := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)

func _check_ambience(ambience) -> void:
	if not ambience.grass:
		ambience.grass = AudioStreamPlayer.new()
		ambience.leaves = AudioStreamPlayer.new()
		ambience.add_child(ambience.grass)
		ambience.add_child(ambience.leaves)
	ambience.mix(.5,.5,true)
	check(is_equal_approx(ambience.grass.volume_db,ambience.leaves.volume_db),"Equal-power midpoint")
	ambience.mix(1.0+1e-12,.5,true)
	check(is_equal_approx(ambience.grass.volume_db,-80.0) and ambience.leaves.volume_db>-80,"Forest boundary")
	ambience.mix(-1e-12,.5,true)
	check(is_equal_approx(ambience.leaves.volume_db,-80.0) and ambience.grass.volume_db>-80,"Grassland boundary")

func _run() -> void:
	var world := World.new()
	world.configure(107,true)
	root.add_child(world)
	_check_ambience(world.ambience)
	var car := Vehicle.new()
	car.road_world = world
	root.add_child(car)
	if not car._engine: car._setup_audio()
	var mixer := Audio.new()
	root.add_child(mixer)
	mixer.setup()
	for bus in ["Master","SFX","Music","Ambience","Radio","Voice"]:
		check(AudioServer.get_bus_index(bus)>=0,bus)
	check(world.graph.ensure_edge(EDGE),"Reach mountain highway")
	var curve: Curve3D = world.graph.curves[EDGE]
	var points := curve.get_baked_points()
	var middle := points.size()>>1
	var center := curve.get_closest_offset(points[middle])
	world.update_world(-points[middle].z,0,12,points[middle].x)
	await physics_frame
	check(Audio.Gallery.eligible(world,EDGE,points),"Gallery location")
	var pillars := 0
	for collider in world.find_children("Gallery","StaticBody3D",true,false):
		pillars += collider.get_shape_owners().size()
	check(pillars==28,"All gallery supports have collision shapes")
	var half := world._road_width(EDGE)*.5
	var gap := INF
	var minimum := INF
	for i in range(middle-7,middle+7):
		var a: Array = world._cross_section(points,i,half,EDGE)[0]
		var b: Array = world._cross_section(points,i+1,half,EDGE)[0]
		var parts := [[]]
		check(Audio.Gallery.append_span(world,parts,Vector3.ZERO,EDGE,points,i,half,a,b,5),"Roof span")
		for index in [0,3]:
			var span: Transform3D = parts[0][index][0]
			minimum = minf(minimum,span.origin.y-span.basis.y.length()*.5-world.ground_height(span.origin.x,span.origin.z))
		for index in [1,2]:
			var wall: Transform3D = parts[0][index][0]
			var plan := Vector3(wall.origin.x,0,wall.origin.z)
			gap = minf(gap,curve.get_closest_point(plan).distance_to(plan)-wall.basis.x.length()*.5-half)
	check(minimum>5 and gap>.5,"Roof and pillars outside road envelope")
	var begin := center-78.0
	var tangent := car._tangent(curve,begin)
	car.apply_route_pose({"edge_id":EDGE,"arc_m":begin,"direction":1,"lateral_m":0.0,"heading":atan2(-tangent.x,-tangent.z)})
	var weather: Dictionary = world.environment_sample.duplicate()
	weather.temperature_c = -12
	weather.precipitation = .7
	weather.wetness = .6
	weather.snowfall = 0.0
	weather.thunder = .4
	mixer.update(car,weather,.1,12)
	check(mixer._voices.any(func(v): return v.stream==Audio.Bank.sounds.cold),"Cold ignition")
	check(mixer._layers.roof.playing and mixer._layers.hail.playing,"Hail and roof")
	car.speed = 14
	var contact := 4
	var sheltered := false
	for tick in 950:
		var goal := curve.sample_baked(car._arc_m+9)
		var heading := car.position.direction_to(goal)
		var steer := -angle_difference(car.rotation.y,atan2(-heading.x,-heading.z))*2
		car._advance(1/60.0,float(car.speed<14),float(car.speed>15),clampf(steer,-1,1))
		car._update_camera(1/60.0,true)
		contact = mini(contact,car.wheel_contacts)
		if tick%4==0:
			mixer.update(car,weather,4/60.0,12)
			if car.shelter==1.0 and not sheltered:
				sheltered = mixer._layers.tunnel.playing and not mixer._layers.roof.playing
				if DisplayServer.get_name()!="headless":
					for frame in 6: await RenderingServer.frame_post_draw
					DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://dist/light-06"))
					root.get_texture().get_image().save_png("res://dist/light-06/gallery.png")
		if car._arc_m>center+78: break
	check(contact==4 and car._arc_m>center+78,"Physical traversal")
	check(sheltered and not mixer._layers.tunnel.playing and mixer._layers.roof.playing,"Enter and exit shelter")
	print("seed 107 ",EDGE," center ",center," clearance ",minimum," shoulder ",gap," contacts ",contact)
	for key: String in Audio.FORECAST:
		weather.ahead_weather = key
		mixer.update(car,weather,.08,12)
		mixer.action("forecast",car.position)
		check(mixer._report.stream==Audio.Bank.sounds["forecast_"+Audio.FORECAST[key]] and mixer._report.stream.get_length()>1,"Spoken forecast "+key)
	mixer.stop()
	for i in Audio.VOICES: mixer.play("keys",car.position)
	mixer.play("birds",car.position,-15,"Ambience")
	check(mixer._voices.all(func(v): return v.stream==Audio.Bank.sounds.keys),"High priority wins")
	car.on_foot = true
	var tent := Node3D.new()
	root.add_child(tent)
	tent.position = car.position
	Target.attach(tent,"tent")
	mixer.update(car,weather,.4,12)
	check(mixer._layers.canvas.playing,"Rain on tent")
	car._walk_pos.x = -12.0
	mixer.update(car,weather,.4,12)
	check(not mixer._layers.canvas.playing,"Leave tent")
	for wet: float in [.22,.65,1.0]:
		car.set_environment_sample({"sound":wet})
		car._update_sound(true,.1)
		var clip := "drizzle" if wet<.4 else "rain" if wet<.8 else "downpour"
		check(car._rain_player.stream==Audio.Bank.sounds[clip],"Precipitation "+clip)
	car.set_environment_sample({"sound":1.0,"snowfall":.7,"precipitation":.7})
	car._update_sound(true,.1)
	check(not car._rain_player.playing,"No rain during snowfall")
	var near := Node3D.new()
	var far := Node3D.new()
	for fire in [near, far]:
		root.add_child(fire)
		preload("res://scripts/world/lighting/practical_lights.gd").attach(fire,"fire")
	near.position = Vector3(0,300,0)
	far.position = near.position+Vector3.RIGHT*5
	mixer._near_camp(near.position)
	check(mixer._camp_voices.size()==2 and mixer._camp_voices.all(func(v): return v.playing and v.global_position==near.position),"Only nearest camp is audible")
	near.hide()
	mixer._near_camp(near.position)
	check(mixer._camp_voices.all(func(v): return v.global_position==far.position),"Ignore hidden camp")
	near.free()
	far.free()
	mixer._near_camp(Vector3(0,300,0))
	check(mixer._camp_voices.all(func(v): return not v.playing),"No lingering camp sound")
	car.on_foot = false
	for cabin in [true,false]:
		car.cockpit = cabin
		car._advance(.05,1,0,0)
		car._update_sound(true,.05)
		check(car._engine.stream==Audio.Bank.sounds["engine_in" if cabin else "engine_out"] and car._load_sound.playing,"Engine load")
	car._update_sound(false,.05)
	mixer.stop()
	await create_timer(.25).timeout
	tent.free()
	mixer.free()
	car.free()
	world.free()
	await create_timer(.3).timeout
	print("Audio and gallery failures ", errors)
	quit(1 if errors else 0)
