extends SceneTree

const World = preload("res://scripts/world/world.gd")
const Vehicle = preload("res://scripts/vehicle/vehicle.gd")
const Journey = preload("res://scripts/journey/journey.gd")
const Station = preload("res://scripts/station/interaction.gd")
const RouteMap = preload("res://scripts/ui/route_map.gd")
const SEED := 107

var failed := false

func _init() -> void:
	call_deferred("_run")

func require(result: bool, description: String) -> bool:
	if not result:
		push_error(description)
		failed = true
	return result

func _run() -> void:
	var world := World.new()
	world.world_seed = SEED
	root.add_child(world)
	var car := Vehicle.new()
	car.road_world = world
	root.add_child(car)
	var journey := Journey.new()
	journey.new_game(false)
	world.trip = journey
	await physics_frame
	await physics_frame
	var physics := car.get_world_3d().direct_space_state
	var entrance := PhysicsRayQueryParameters3D.create(Vector3(11.5,0.88,-1.62), Vector3(15,0.88,-1.62),2)
	require(physics.intersect_ray(entrance).is_empty(),"Station doorway gives access to the interior")
	entrance.from = Vector3(11.5,0.88,-3.3)
	entrance.to = Vector3(15,0.88,-3.3)
	require(not physics.intersect_ray(entrance).is_empty(),"Wall beside the entrance remains solid")
	car.position = Vector3(8, world.ground_height(8, -3.3), -3.3)
	car._look = Vector2(PI/2, -0.22)
	car._update_camera(0.0, false)
	var eye := car._camera.global_position
	entrance.from = Vector3(11.5,eye.y,eye.z)
	entrance.to = Vector3(15,eye.y,eye.z)
	var wall := physics.intersect_ray(entrance)
	require(not wall.is_empty() and eye.x > car.position.x and wall.position.x-eye.x >= 0.49,
		"Exterior camera keeps half a metre in front of station wall")
	print("Station wall: car ", car.position, " camera ", eye, " wall ", wall.get("position"))
	car.reset_pose(0.0)
	var pickup_key := ""
	for item in get_nodes_in_group("roadward_pickups"):
		if item.item != "food" or item.legacy_key != "0/0": continue
		car._camera.global_position = item.global_position+Vector3(-1.3,0.75,0)
		car._camera.look_at(item.global_position)
		var selected = Station.select(car,journey)
		if require(selected != null and selected.kind == "pickup", "Interior food can be picked up by aiming at the can"):
			var previous := journey.food
			var ctx := Station.context(car,journey)
			var action: String = selected.get_actions(ctx)[0].id
			selected.interact(ctx,action)
			selected.interact(ctx,action)
			require(journey.food == previous+1 and not item.visible and item.collision_layer == 0,"Each physical supply is claimed exactly once")
			pickup_key = item.key
		break
	require(not pickup_key.is_empty(),"Food exists in the starting station")
	var checked_traveler := false
	for target in get_nodes_in_group("roadward_interactable"):
		if target.kind != "traveler": continue
		var resident = target.get_parent().get_parent()
		if resident.get_parent().site_id!="station:%d:0/0" % SEED: continue
		car._camera.global_position = resident.global_position+Vector3(-8,1.65,0)
		var before_target: Vector3 = target.global_position
		var before: Vector3 = resident.position
		for i in 240: resident._physics_process(1.0/60)
		require(before.distance_to(resident.position)>0.5,"Resident walks between activity points with the conversation target")
		require(before_target.distance_to(target.global_position)>0.5,"Conversation target follows the resident")
		checked_traveler = true
		break
	require(checked_traveler,"Starting station has a traveler")
	var traveler := Node3D.new()
	root.add_child(traveler)
	var speaker = Station.bind_target(traveler, "traveler", car, journey)
	var stories := {}
	for chapter in journey.PEOPLE.size():
		journey.chapter = chapter
		require(speaker.interaction_prompt(Station.context(car,journey)).contains(journey.PEOPLE[chapter]), "Traveler prompt identifies this speaker")
		stories[speaker.road_story(chapter,journey)] = true
	require(stories.size() == journey.PEOPLE.size() and not stories.has(""), "Every story traveler can continue the conversation")
	traveler.free()
	var id := "lookout:%d:8" % SEED
	var edge := world.graph.stop_edge(id)
	var point: Vector3 = world.graph.stops[id]
	world.update_world(-point.z, 0, 9.0, point.x)
	point.y = world.ground_height(point.x,point.z)
	car.position = point + Vector3(6,0,2)
	car.on_foot = true
	car._update_camera(0.0, false)
	car._camera.global_position = point + Vector3(0,1.6,2.4)
	car._camera.look_at(point + Vector3.UP * 1.25)
	await physics_frame
	await physics_frame
	journey.current_stop_id = world.stop_at(car._camera.global_position, edge)
	var reply := ""
	var book = Station.select(car, journey)
	if require(book != null and book.kind == "visit_stop", "A physical ray must hit the book at the saved stop ID"):
		require(book.interaction_prompt(Station.context(car,journey)).contains("первую запись"), "First visit prompt")
		reply = book.interact(Station.context(car,journey),"visit_stop")
		require(journey.stop_visits.get(id) == 1 and reply.contains("впервые"), "First signed visit")
		reply = book.interact(Station.context(car,journey),"visit_stop")
		require(journey.stop_visits.get(id) == 1 and reply.contains("странице"), "Rereading the book does not add a visit")
		world.update_world(0,0,9.0)
		for item in get_nodes_in_group("roadward_pickups"):
			if item.key == pickup_key: require(not item.visible and item.collision_layer == 0,"Claimed supplies stay gone after streaming")
		journey.signed_stop_id = ""
		await process_frame
		world.update_world(-point.z,0,9.0,point.x)
		await physics_frame
		await physics_frame
		book = Station.select(car, journey)
		if require(book != null and book.kind == "visit_stop", "A streamed-in book restores its stop ID"):
			require(book.interaction_prompt(Station.context(car,journey)).contains("возвращения"), "Return visit prompt")
			reply = book.interact(Station.context(car,journey),"visit_stop")
			require(journey.stop_visits.get(id) == 2 and reply.contains("возвращение"), "Repeated visit remembered after unloading")
			print("Book ", id, " · ", reply)
	var map := RouteMap.new()
	map.size = Vector2(435,270)
	root.add_child(map)
	map.set_route(world.graph, point, PI, edge, journey.stop_visits, true)
	var current_edge := edge
	var toward := ""
	var trail := []
	while map._route_home.has(current_edge):
		toward = map._route_home[current_edge]
		trail.append(current_edge)
		var following := ""
		for other: String in world.graph.adjacency[toward]:
			if other != current_edge and map._route_home.has(other) and map._route_home[other] != toward:
				following = other
				break
		current_edge = following
		if not require(trail.size() <= 30, "Map directions form a loop"): break
	require(toward in world.graph.endpoints.camp, "Map directions reach the familiar camp through connected exits")
	require(map._visits.get(id) == 2 and is_equal_approx(map._heading, PI), "Map shows visits and world heading")
	await process_frame
	map.free()
	car.free()
	world.free()
	print("Stop and return map ", "FAILED" if failed else "PASS")
	quit(1 if failed else 0)
