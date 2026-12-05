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
	var traveler := Node3D.new()
	root.add_child(traveler)
	var speaker = Station.bind_target(traveler, "traveler", car, journey)
	var stories := {}
	for chapter in journey.PEOPLE.size():
		journey.chapter = chapter
		require(speaker.interaction_prompt().contains(journey.PEOPLE[chapter]), "Traveler prompt identifies this speaker")
		stories[speaker.road_story(chapter)] = true
	require(stories.size() == journey.PEOPLE.size() and not stories.has(""), "Every story traveler can continue the conversation")
	traveler.free()
	var id := "lookout:%d:8" % SEED
	var edge := world.graph.stop_edge(id)
	var point: Vector3 = world.graph.stops[id]
	world.update_world(-point.z, 0, 9.0)
	car.position = point + Vector3(6,0,2)
	car.on_foot = true
	car._camera.global_position = point + Vector3(0,1.6,2.4)
	car._camera.look_at(point + Vector3.UP * 1.25)
	await physics_frame
	await physics_frame
	journey.current_stop_id = world.stop_at(car._camera.global_position, edge)
	var book = Station.select(car, journey)
	if require(book != null and book.action == "visit_stop", "A physical ray must hit the book at the saved stop ID"):
		require(book.interaction_prompt().contains("первую запись"), "First visit prompt")
		book.interact()
		require(journey.stop_visits.get(id) == 1 and book.feedback.contains("впервые"), "First signed visit")
		book.interact()
		require(journey.stop_visits.get(id) == 1 and book.feedback.contains("странице"), "Rereading the book does not add a visit")
		world.update_world(0,0,9.0)
		journey.signed_stop_id = ""
		await process_frame
		world.update_world(-point.z,0,9.0)
		await physics_frame
		await physics_frame
		book = Station.select(car, journey)
		if require(book != null and book.action == "visit_stop", "A streamed-in book restores its stop ID"):
			require(book.interaction_prompt().contains("возвращения"), "Return visit prompt")
			book.interact()
			require(journey.stop_visits.get(id) == 2 and book.feedback.contains("возвращение"), "Repeated visit remembered after unloading")
			print("Book ", id, " · ", book.feedback)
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
