extends SceneTree

const World := preload("res://scripts/world/world.gd")
const Town := preload("res://scripts/prival/prival_town.gd")
const Journey := preload("res://scripts/journey/journey.gd")
const Act := preload("res://scripts/prival/prival_act.gd")
const Wild := preload("res://scripts/world/wildlife.gd")
const Life := preload("res://scripts/world/road_life.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _init() -> void:
	call_deferred("_test")

func _bear_encounter(car: Vehicle, world: World, trip: Journey) -> void:
	var dt := 0.02
	car.position = Vector3(0,world.ground_height(0,-2500),-2500)
	car.on_foot = true
	car._walk_pos = Vector3(-3,0,0)
	car._crouching = true
	trip.drive_speed = 0
	trip.music = ""
	trip.observer_xz = Vector2(-3,-2500)
	trip.route_pose = car.route_pose()
	for i in 55:
		car._walk(dt,Vector2.ZERO,false,true,false)
		car._update_camera(dt,false)
	var feet := car.to_global(car._walk_pos)
	check(is_equal_approx(car._camera.global_position.y-feet.y,1.08),"Ordinary crouch stays upright")
	Wild.spawn(world,world,feet+Vector3.FORWARD*6,0,101,"bear")
	var bear = get_nodes_in_group("roadward_wildlife").back()
	bear.set_physics_process(false)
	var max_drop := 0.0
	for i in 80:
		bear._physics_process(dt)
		car._walk(dt,Vector2.ZERO,false,true,false)
		var before := car._camera.global_position.y
		car._update_camera(dt,false)
		max_drop = maxf(max_drop,absf(before-car._camera.global_position.y))
		if i==15: check(bear.reaction=="warn" and car.driver_state().prone==0,"A brief crouch is not prone")
	var pose := car.driver_state()
	var eye_height := car._camera.global_position.y-feet.y
	check(max_drop<0.09 and eye_height>0.1 and eye_height<0.4,"Smooth descent to ground level")
	check(car._camera.global_position.distance_to(car.driver.eye_position())<0.001,"Camera at the driver's eyes")
	check(bear.reaction=="idle" and pose.prone==1 and absf(car.driver.global_basis.y.y)<0.02,"Bear ignores a prone driver")
	for i in 28:
		car._walk(dt,Vector2.LEFT,false,true,false)
		car._update_camera(dt,false)
	bear._physics_process(dt)
	check(car.driver_state().prone==0 and bear.reaction=="warn","Walking ends the protective pose")
	car.remote_driver = pose
	car.on_foot = false
	car.passenger_view = true
	car.cockpit = true
	for i in 30: car._update_camera(dt,false)
	check(car.driver.prone_blend==1 and absf(car.driver.global_basis.y.y)<0.02,"Passenger sees the driver's prone pose")
	car.passenger_view = false
	car.on_foot = true
	car.cockpit = false
	car.remote_driver.clear()
	for i in 80:
		bear._physics_process(dt)
		car._walk(dt,Vector2.ZERO,false,true,false)
		car._update_camera(dt,false)
	check(car.driver_state().prone==1,"Driver can lie down again")
	bear.free()
	trip.observer_xz = Vector2.INF
	for i in 3: await physics_frame
	for i in 28:
		car._walk(dt,Vector2.ZERO,false,true,false)
		car._update_camera(dt,false)
	check(car.driver_state().prone==0 and not trip.get_meta("driver_prone",false),"Danger passed while holding crouch")
	car._crouching = false
	car._walk_pos = Vector3.ZERO
	car.on_foot = false

func _test() -> void:
	check(Life.valid_state({&"water":70, &"stay":true, "attention":82.0}),"Pet state accepts network and JSON field names")
	check(not Life.valid_state({&"water":101}) and not Life.valid_state({&"stay":1}) and not Life.valid_state({1:0}),"Reject malformed pet fields")
	check(Wild.response("fox",10,0,false,false,false,false)=="idle","Quiet observer outside fox range")
	check(Wild.response("fox",10,0,false,false,false,false,.7)=="flee","Bright clothes extend fox range")
	check(Wild.response("bear",16,0,false,false,false,false,.7)=="warn","Bright clothes extend bear range")
	check(Wild.response("bear",16,0,false,false,false,true,.7)=="idle","Freezing still protects a visible driver")
	var trip := Journey.new()
	trip.new_game(false)
	trip.route_seed = 107
	Act.start(trip)
	var world := World.new()
	world.trip = trip
	world.set_prival(true)
	root.add_child(world)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(10,3,14)
	camera.make_current()
	world.update_world(0,0,9)
	var props := {}
	for event in Life._events.values():
		if event.prop=="none": continue
		var decor := World.StopSite.new()
		decor.world = world
		event.furnish(decor)
		check(decor.batches.any(func(batch): return not batch.is_empty()),"Event scenery "+str(event.id))
		props[event.prop] = true
		decor.free()
	check(props.size()==12,"Twelve sets of event props")
	var town := Town.new()
	world.add_child(town)
	town.setup(world,trip,null)
	for actor in town.actors.values(): actor.set_physics_process(false)
	await physics_frame
	await physics_frame
	await physics_frame
	var resident = town.actors.vera
	check(town.background.size()==2,"Background residents")
	check(NavigationServer3D.map_get_iteration_id(resident.agent.get_navigation_map())>0,"Navigation is ready")
	var at_post: Vector3 = resident.position
	var maximum := 0.0
	for i in 601:
		var old: Vector3 = resident.position
		trip.hour = 10.5+i/1200.0
		town.update_hour(trip.hour)
		resident._physics_process(0.1)
		maximum = maxf(maximum,resident.position.distance_to(old))
	check(maximum<=0.166,"Nearby movement limited by walking speed")
	check(resident.position.distance_to(at_post)>20,"Moves across town")
	check(resident.position.distance_to(town.post_heights.station)<0.3,"Arrival at station")
	camera.position = Vector3(250,3,0)
	trip.hour = 16.75
	town.update_hour(trip.hour)
	var distant: Vector3 = resident.position
	check(distant.distance_to(town.post_heights.station)>5,"Schedule advances outside simulation")
	camera.position = Vector3(10,3,14)
	town.update_hour(trip.hour)
	resident._physics_process(1.0/60)
	check(resident.position.distance_to(distant)<0.04,"No jump entering simulation")
	print("Maximum resident movement in 100 ms = ",maximum," m")
	var animals := get_nodes_in_group("roadward_wildlife")
	check(not animals.is_empty(),"Visible wildlife population")
	for species: String in Wild.SPECIES:
		Wild.spawn(world,world,Vector3(24,0,36),0,100,species)
		var animal = get_nodes_in_group("roadward_wildlife").back()
		trip.observer_xz = Vector2(animal.position.x+1,animal.position.z)
		trip.drive_speed = 10
		animal._physics_process(0.1)
		check(animal.reaction=="flee" and animal.position.distance_to(animal.origin)>0.1,"Reaction in scene "+species)
	town.free()
	world.set_prival(false)
	var edge := "tile/0/0/south"
	check(world.graph.ensure_edge(edge),"Encounter road")
	var id: String = world.graph.edge_stops[edge][0]
	var point: Vector3 = world.graph.stops[id]
	trip.observer_xz = Vector2(point.x,point.z)
	trip.current_stop_id = id
	world.update_world(-point.z,0,trip.hour,point.x)
	var targets := get_nodes_in_group("roadward_interactable").filter(func(t): return t.kind=="encounter" and t.stop_id==id)
	check(targets.size()==1,"Encounter target")
	check(trip.actions().has("life_observe") and not Life.event_hint(trip).is_empty(),"Encounter choices")
	trip.act("life_observe")
	world.update_world(2500,0,trip.hour,0)
	trip.walking_station = 1
	trip.food = 2
	var dogs := get_nodes_in_group("roadward_interactable").filter(func(t): return t.kind=="pet")
	if dogs.size()==1: dogs[0].interact({"journey":trip},"adopt")
	check(trip.pet=="Белая лайка" and trip.food==1,"Adopt white Laika at first stop")
	var car := Vehicle.new()
	root.add_child(car)
	car.road_world = world
	car.configure_trip(trip)
	car.night_lights(true)
	var beam: SpotLight3D = car._lights[0]
	check(Wild.in_beam(beam,beam.to_global(Vector3.FORWARD*10)),"Light inside headlight beam")
	check(not Wild.in_beam(beam,beam.to_global(Vector3.BACK*10)),"No light behind car")
	car.night_lights(false)
	check(not Wild.in_beam(beam,beam.to_global(Vector3.FORWARD*10)),"Switched-off headlight")
	await _bear_encounter(car,world,trip)
	var stops := get_nodes_in_group("roadward_stop_sites").filter(func(site): return site.has_meta("pet_cache"))
	check(not stops.is_empty(),"Hidden stop cache")
	if not stops.is_empty():
		var site = stops[0]
		var stash: Vector3 = site.to_global(site.get_meta("pet_cache"))
		car.position = stash-Vector3.RIGHT*2
		car.on_foot = true
		trip.observer_xz = Vector2(car.position.x,car.position.z)
		car.sync_appearance(0,0,trip.pet,"",9)
		check(car._body.has_node("PetBowls"),"Cabin bowls ready")
		check(trip.actions().has("life_search"),"Pet signals hidden cache")
		var scrap: int = trip.scrap
		trip.act("life_search")
		check(trip.scrap==scrap+1 and not trip.actions().has("life_search"),"Dig up cache once")
		trip.act("life_stay")
		car._position_pet()
		var before_move := car._pet_model.global_position
		car.on_foot = false
		car.position += Vector3.RIGHT*12
		car.rotation.y = PI
		car._position_pet()
		car.on_foot = true
		car._position_pet()
		var after_move := car._pet_model.global_position
		check(after_move.distance_to(before_move)>8 and absf(car.to_local(after_move).x-1.6)<0.02,"Stay command follows the parked car between stops")
		car.sync_appearance(0,0,"","",9)
		check(not car._body.get_node("PetBowls").visible,"Bowls leave with pet")
	car.free()
	trip.walking_station = -1
	world.update_world(-point.z,0,trip.hour,point.x)
	check(not trip.actions().has("life_observe"),"No duplicate after streaming")
	print("Live encounters ",targets.size(),", active wildlife ",animals.size(),", failures=",failures)
	world.free()
	camera.free()
	quit(1 if failures>0 else 0)
