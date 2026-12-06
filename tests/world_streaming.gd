extends SceneTree

const World := preload("res://scripts/world/world.gd")
var failed := false

func _init() -> void:
	call_deferred("_benchmark" if "--benchmark" in OS.get_cmdline_user_args() else "_test")

# Run with a real renderer, --resolution 1280x720 --disable-vsync -- --benchmark.
func _benchmark() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The rendering benchmark requires a display")
		quit(1)
		return
	var world := World.new()
	root.add_child(world)
	var camera := Camera3D.new()
	camera.far = 600
	root.add_child(camera)
	camera.make_current()
	var frame_ms: Array[float] = []
	var max_calls := 0
	var max_video := 0.0
	var max_ram := 0.0
	var previous := Time.get_ticks_usec()
	for i in 420:
		var distance := floori(maxi(0, i-60)/36.0)*750.0 + fposmod(i,36)*0.45
		world.update_world(distance,0,9.0)
		camera.position = Vector3(2.2,3.8,8-distance)
		camera.look_at(Vector3(0,0.95,-12-distance))
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i >= 60:
			frame_ms.append((now-previous)/1000.0)
			max_calls = maxi(max_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			max_video = maxf(max_video, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
			max_ram = maxf(max_ram, Performance.get_monitor(Performance.MEMORY_STATIC))
		previous = now
	frame_ms.sort()
	print("GPU: ", RenderingServer.get_video_adapter_name(), " | ", root.size, " | ", RenderingServer.get_current_rendering_method())
	print("360 road frames: median %.2f ms; p95 %.2f ms; maximum %.2f ms; maximum draw calls %d; highest reported GPU %.1f MiB, static engine allocator %.1f MiB" % [frame_ms[180],frame_ms[341],frame_ms.back(),max_calls,max_video/1048576.0,max_ram/1048576.0])
	camera.free()
	world.free()
	quit()

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true

func test_graph(graph: RefCounted) -> void:
	var exit_curve: Curve3D = graph.curves["road/2"]
	var origin := exit_curve.sample_baked(0)
	var heading := origin.direction_to(exit_curve.sample_baked(15))
	var displacement := exit_curve.sample_baked(exit_curve.get_baked_length())-origin
	check(heading.angle_to(Vector3.FORWARD)>deg_to_rad(70),"Ridge exit requires a real turn")
	check(absf(displacement.x)>100 and absf(displacement.x)>2*absf(displacement.z),"Side road travels across the highway bearing")
	check(absf(graph.nodes["main/7"].x-graph.nodes["main/13"].x)>150,"Highway sweeps across the region")
	print("Ridge turn %.1f degrees; lateral %.1f m, forward %.1f m" % [rad_to_deg(heading.angle_to(Vector3.FORWARD)),displacement.x,-displacement.z])
	var visited := {"station":true}
	var frontier := ["station"]
	while not frontier.is_empty():
		var node: String = frontier.pop_back()
		for edge: String in graph.adjacency[node]:
			var pair: Array = graph.endpoints[edge]
			var neighbor: String = pair[1] if pair[0] == node else pair[0]
			if not visited.has(neighbor):
				visited[neighbor] = true
				frontier.append(neighbor)
	check(visited.size() == graph.nodes.size(),"All road nodes reachable from station")
	for id: String in graph.stops:
		if not (id.begins_with("lookout:") or id.begins_with("lodge:")): continue
		var edge: String = graph.stop_edge(id)
		var tip: String = graph.endpoints[edge][1]
		if edge in ["station/farm","station/valley"]:
			var anchor: Vector3 = graph.stops[id]
			var road: Curve3D = graph.curves[edge]
			check(visited.has(tip) and absf(road.get_closest_point(anchor).distance_to(anchor)-7.5)<0.05,"Reachable roadside lodge "+id)
		else:
			check(visited.has(tip) and graph.adjacency[tip].size() == 1,"Reachable dead end "+id)
	var current := "main/2"
	for edge: String in ["road/2","road/3","road/4","shelter/4","loop/2","trunk/6","trunk/5","trunk/4","trunk/3","trunk/2"]:
		var ends: Array = graph.endpoints[edge]
		check(current in ends,"Continuous loop at "+edge)
		current = ends[1] if ends[0] == current else ends[0]
	check(current=="main/2","Back to loop origin")
	var other := World.RouteGraph.new(graph.seed_value,64,true)
	check(graph.endpoints == other.endpoints and graph.stops == other.stops,"Identical seed, nodes and stops")
	for edge: String in graph.curves:
		var curve: Curve3D = graph.curves[edge]
		var copy: Curve3D = other.curves[edge]
		for i in curve.point_count:
			check(curve.get_point_position(i)==copy.get_point_position(i) and curve.get_point_in(i)==copy.get_point_in(i) and curve.get_point_out(i)==copy.get_point_out(i),"Reproducible Bezier "+edge)
	other = World.RouteGraph.new(graph.seed_value+1,64,true)
	check(other.nodes != graph.nodes and other.endpoints != graph.endpoints,"Different seeds give different topology and layout")
	var large := World.RouteGraph.new(graph.seed_value,256,true)
	var p: Vector3 = graph.nodes["ridge/9"]
	check(graph.local_edges(p,160) == large.local_edges(p,160),"Fourfold graph growth preserves local geometry")
	check(graph.last_candidate_count == large.last_candidate_count and large.last_candidate_count < 40,"Bounded number of spatial candidates")
	print("Graph: ",graph.curves.size()," / ",large.curves.size()," edges; ",visited.size()," reachable nodes; local candidates ",large.last_candidate_count)
	for first in [14,158,758,794,1538]:
		for side in [-1,1]:
			var prefix := "upland/%d/%d/" % [first,side]
			check(graph.ensure_edge(prefix+"through"),"Interdistrict road loads by saved ID")
			var village: Vector3 = graph.nodes[prefix+"village"]
			check(absf(village.x-graph.highway_node(first+6).x)>=899,"Wide road network beyond station")
			var strip := floori(-village.z/graph.CELL)
			check(graph.strip_edges(strip,graph.strip_width(strip),graph.highway_node(strip).x).has(prefix+"hill"),"Outer road included in streamed terrain")
			check(graph.nodes[prefix+"village"]==large.nodes[prefix+"village"],"Regional layout independent of initial graph size")
			var settlement := prefix+"settlement3"
			check(graph.adjacency[settlement].size()>=2 and absf(graph.nodes[settlement].x-graph.highway_node(first+6).x)>3000,"Connected roads over three kilometres from highway")

func test_radius() -> void:
	var story := World.RouteGraph.new(107)
	var infinite := World.RouteGraph.new(107,1,true)
	for direction in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK,Vector3(1,0,1).normalized()]:
		var point: Vector3 = direction*930000
		var roads := story.local_edges(point,18000)
		check(not roads.is_empty(),"Roads near story border "+str(direction))
		story.connect_to_camp(point)
		var seen := {"station":true}
		var queue := ["station"]
		while not queue.is_empty():
			var junction: String = queue.pop_back()
			for road: String in story.adjacency[junction]:
				for other: String in story.endpoints[road]:
					if not seen.has(other):
						seen[other] = true
						queue.append(other)
		if not roads.is_empty(): check(seen.has(story.endpoints[roads[0]][0]),"Reach 930 km from station in direction "+str(direction))
		check(story.local_edges(direction*1010000,15000).is_empty(),"Story radius in all directions")
		check(not infinite.local_edges(direction*1010000,18000).is_empty(),"Endless travel beyond story border")
	var saved_edge := "tile/-35/24/south"
	var restored := World.RouteGraph.new(107)
	check(restored.ensure_edge(saved_edge) and story.ensure_edge(saved_edge),"Restore by distant edge ID")
	var id: String = restored.edge_stops.get(saved_edge,[""])[0]
	# This cell puts its encounter on the east arm.
	var event_edge := "tile/-35/24/east" if id.is_empty() else saved_edge
	id = restored.edge_stops[event_edge][0]
	check(story.stops[id]==restored.stops[id],"Event regeneration independent of approach order")
	print("Radial generation: four compass directions and diagonal, 930 km / 1010 km, persistent event ",id)

func test_contacts(world: Node3D) -> void:
	var peak_gap := 0.0
	var max_bank := 0.0
	var samples := 0
	var remembered := {}
	check(absf(world.ground_height(0,0)) < 0.001,"Station junction elevation")
	for leg: Array in [["approach",125.0],["camp",0.0],["camp",185.0],["road/2",480.0],["south/mill/bridge",0.0],["south/mill/bridge",32.0],["approach",125.0]]:
		var id: String = leg[0]
		var curve: Curve3D = world.graph.curves[id]
		var arc: float = leg[1]
		var point := curve.sample_baked(arc)
		var before: float = world.ground_height(point.x,point.z)
		world.update_world(-point.z,0,9,point.x)
		await physics_frame
		check(absf(before-world.ground_height(point.x,point.z)) < 0.001,"Loaded and unloaded height at "+id)
		await physics_frame
		var right := point.direction_to(curve.sample_baked(arc+1)).cross(Vector3.UP)
		for offset: float in [-13,-7,-3,0,2,7,13]:
			for shift: float in [-0.21,0.0,0.21]:
				var sample := point+right*offset+Vector3.BACK*shift
				var surface: Dictionary = world.surface_at(sample.x,sample.z,id)
				var top := Vector3(sample.x,surface.height+10,sample.z)
				var ray := PhysicsRayQueryParameters3D.create(top,top-Vector3.UP*20,4)
				var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
				check(not hit.is_empty(),"Missing ground collider at "+str(sample))
				if hit.is_empty(): continue
				peak_gap = maxf(peak_gap,absf(hit.position.y-surface.height))
				max_bank = maxf(max_bank,absf(surface.bank))
				check(hit.normal.dot(surface.normal)>0.98,"Road/terrain contact normal mismatch at "+str(sample))
				samples += 1
		if id=="approach":
			var data: Dictionary = world.surface_at(point.x,point.z,id)
			if not remembered.is_empty(): check(data==remembered,"Road surface changed on return")
			remembered = data
	check(peak_gap < 0.02,"Rendered mesh and physical contact differ by "+str(peak_gap))
	check(max_bank < deg_to_rad(5.01) and max_bank>0.0001,"Signed bank profile outside expected range")
	print("Surface checks: ",samples," rays, peak gap ",peak_gap," m, sampled bank ",rad_to_deg(max_bank)," degrees")

func _test() -> void:
	var world := World.new()
	root.add_child(world)
	check(world.graph._districts.size()==1,"Start builds only the initial northern district")
	test_radius()
	test_graph(World.RouteGraph.new(world.world_seed,64,true))
	await test_contacts(world)
	var signs: Array[float] = []
	world.update_world(400,0,9)
	for chunk: Node3D in world.chunks.values():
		for label in chunk.find_children("*","Label3D",false,false):
			if "\n" in label.text:
				var meters: float = -label.global_position.z
				if meters >= 0 and meters <= 500 and absf(label.global_position.x)<15: signs.append(meters)
	signs.sort()
	check(signs.size() == 1,"First fork marked before the 450 m junction")
	if signs.size() == 2:
		check(signs[1]-signs[0] > 150,"Overlapping sign clusters on the starting highway")
	print("Starting highway sign positions (m): ",signs)
	var expected := world.AHEAD + world.BEHIND + 1
	var camp_point := world.camp_position()
	var stop_id := world.camp_id()
	var branch := Vector3(world.camp_road_x(1150),0,-1150)
	check(world.route_at(branch,"main") == "camp","Side road projection at camp")
	check(world.route_at(Vector3(0,0,-1150),"camp") == "main","Trunk road projection")
	check(world.route_at(Vector3(0,0,-450.1),"main") == "main","Junction continuity")
	check(is_zero_approx(world.camp_road_x(450)) and is_zero_approx(world.camp_road_x(1850)),"Continuous junctions")
	world.world_seed += 1
	check(world.camp_id() != stop_id and world.camp_position() != camp_point,"Seed changes branch layout and identity")
	world.world_seed -= 1
	world.update_world(0,0,9)
	var initial: MultiMesh = world.chunks[0].find_children("*","MultiMeshInstance3D",false,false)[0].multimesh
	var first := initial.get_instance_transform(initial.instance_count - 1)
	var initial_count := initial.instance_count
	initial = null
	var peak_usec := 0
	var start := Time.get_ticks_usec()
	for i in 200:
		var before := Time.get_ticks_usec()
		world.update_world(i * world.CHUNK, 0, fposmod(i * 0.83,24))
		peak_usec = maxi(peak_usec, Time.get_ticks_usec() - before)
		check(world.chunks.size() == expected, "Unbounded chunk count")
		check(world.get_child_count() == expected + 3, "Orphan chunk retained")
	check(not world.chunks.has(0), "Old chunk retained")
	world.update_world(0,0,9)
	check(world.camp_position() == camp_point and world.camp_id() == stop_id,"Camp persisted across streaming")
	var shelf: Vector3 = world.graph.stops["lookout:107:8"]
	check(world.stop_at(shelf,"shelter/8") == "lookout:107:8" and world.stop_at(shelf,"road/8") == "lookout:107:8","Reach a stop from off-road")
	world.update_world(-shelf.z,0,9,shelf.x)
	var cabinet := false
	for active: Node3D in world.chunks.values():
		for body in active.find_children("*","StaticBody3D",false,false):
			cabinet = cabinet or body.get_meta("stop_id","") == "lookout:107:8"
		for label in active.find_children("*","Label3D",false,false):
			if "\n" in label.text:
				var point: Vector3 = label.global_position
				point.y = 0
				for road: String in world.graph.local_edges(point,12):
					var curve: Curve3D = world.graph.curves[road]
					check(point.distance_to(curve.get_closest_point(point)) > world._road_width(road)*0.5+3.1,"Sign over road or gravel shoulder")
	check(cabinet,"Physical destination streams into its clearing")
	world.update_world(0,0,9)
	var regenerated: MultiMesh = world.chunks[0].find_children("*","MultiMeshInstance3D",false,false)[0].multimesh
	check(regenerated.instance_count == initial_count, "Regenerated prop count changed")
	check(regenerated.get_instance_transform(initial_count-1).is_equal_approx(first), "Regenerated transform changed")
	var seen := {}
	for x in range(-9,10):
		for z in range(-9,10):
			seen[world.region_at(Vector2(x,z)*14000).id] = true
	check(seen.size()==10,"All region profiles are reachable")
	var rain_hour := -1.0
	for minute in range(0,1440,3):
		if world.Weather.sample(Vector2(0,-7800),107,minute).precipitation>0.15:
			rain_hour = minute/60.0
			break
	check(rain_hour>=0,"Known front reaches forest")
	world.update_world(7800,0,rain_hour)
	check(world.rain.visible,"Rain activates during front")
	var intensity: float = world.environment_sample.precipitation
	world.update_world(7800,1,rain_hour)
	check(is_equal_approx(world.environment_sample.precipitation,intensity),"Route label independent of local weather")
	world.update_world(5000,0,12)
	var energy := world.sun.light_energy
	world.update_world(5000,0,0)
	check(world.sun.light_energy<energy,"Night light failed")
	world.update_world(5000,1,12)
	world.set_camp(5000,1,true,true)
	check(world.camp != null and world.camp.find_children("*","StaticBody3D",false,false).size()==3, "Camp furniture missing")
	var saved_id := world.camp.get_instance_id()
	world.set_camp(5000,1,true,true)
	check(world.camp.get_instance_id() == saved_id, "Unchanged camp was rebuilt")
	world.update_world(12000,1,12)
	check(world.camp == null, "Distant camp not unloaded")
	world.update_world(5000,1,12)
	check(world.camp != null, "Camp not restored")
	await physics_frame
	await physics_frame
	var people := world.find_children("*","AnimatableBody3D",true,false)
	if people.is_empty(): people = world.find_children("*","StaticBody3D",true,false)
	check(people.any(func(body): return body.get_meta("interaction","")=="traveler"),"Traveler body missing")
	var lake: Vector2 = world._lake_for(Vector2i.ZERO)
	check(lake.is_finite() and world.water_depth(lake.x,lake.y)>1.5,"A drivable lake basin near departure")
	var car := preload("res://scripts/vehicle/vehicle.gd").new()
	root.add_child(car)
	car.road_world = world
	world.update_world(120,0,9)
	car.position = Vector3(0,world.ground_height(0,-120),-120)
	car.rotation.y = PI/2
	for tick in 650: car._advance(1.0/60,1,0,0)
	check(car.position.x < -25,"Drive through the former shoulder limit")
	var saved: Dictionary = car.route_pose()
	var departed := car.position
	car.reset_pose(0)
	car.apply_route_pose(saved)
	check(car.position.is_equal_approx(departed),"Restore off-road position")
	car.position = Vector3(lake.x,world.ground_height(lake.x,lake.y),lake.y)
	car.speed = 8
	car._advance(1.0/60,1,0,0)
	check(car.speed>0 and car.speed<8,"Water slows a moving chassis")
	for tick in 240: car._advance(1.0/60,1,0,0)
	check(car.speed == 0,"Engine stalls in deep water")
	car.free()
	var highland := false
	for x in range(-5,6):
		for z in range(-5,6):
			var p := Vector2(x,z)*world.RegionSampler.SPACING
			if world.region_at(p).mountains<0.99: continue
			world.update_world(-p.y,0,9,p.x)
			if world.ground_height(p.x,p.y)>50:
				highland = true
				break
		if highland: break
	check(highland,"Mountain profile raises terrain away from highways")
	print("World streaming: 200 chunks, ", expected, " active; elapsed ", (Time.get_ticks_usec()-start)/1000, " ms; peak chunk step ",peak_usec," us")
	world.free()
	quit(1 if failed else 0)

