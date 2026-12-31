extends SceneTree
## Route geometry, assignments, persistence and host/client presentation.
const World := preload("res://scripts/world/world.gd")
const Graph := preload("res://scripts/world/route_graph.gd")
const Tasks := preload("res://scripts/world/road_tasks.gd")
const Map := preload("res://scripts/ui/route_map.gd")
const Trip := preload("res://scripts/journey/journey.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
var failed := false
var min_angle := 180.0
var max_ratio := 0.0
var min_ratio := INF
var longest_gap := 0.0
var turnoffs := 0
var highway_gap := 0.0
var forks := 0
var side_total := 0
var spur_total := 0
var quick_total := 0
var medium_total := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)

func _run() -> void:
	for index in 40: _highway_density(Graph.new(index*1729+107,6))
	print("Populated roads, ",forks," decisions on 40 maps, two within %.1f m" % highway_gap)
	var seeds := [107,10,616,233,2007,341,90,48000]
	if "--balance" in OS.get_cmdline_user_args():
		for n in 102:
			if n not in seeds: seeds.append(n)
	for seed_value: int in seeds:
		var graph := Graph.new(seed_value,2)
		graph.local_edges(Vector3.ZERO,44000)
		_network(graph)
		_wilderness(graph)
		_jobs(graph)
	print("Task timing at 15 m/s: ",quick_total," short, ",medium_total," medium. ",side_total," side destinations, ",spur_total," dead ends or loops out of ",seeds.size()*30)
	print("Min angle %.2f degrees, bypasses %.1f to %.1f percent longer" % [min_angle,(min_ratio-1)*100,(max_ratio-1)*100])
	check(min_angle>=35,"Fork separation")
	check(min_ratio>=1.2 and max_ratio<=1.6,"Relative lengths")
	print("Wilderness return loops ",turnoffs," longest distance without a choice %.1f m" % longest_gap)
	check(turnoffs>100 and longest_gap<=10000,"Decision every 10 km away from town")
	check(not Tasks.valid({"target":"x"}),"Reject truncated commission")
	check(not Tasks.valid({"done":-1}),"Reject negative completion count")
	await _play()
	print("Routes and local missions ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)

# Counting forks per district misses sparse stretches straddling a boundary.
# Check every sliding 10 km window between the starting station and station 37.
# Only real graph branches count here, never a return from a parking bay.
func _highway_density(graph: Graph) -> void:
	var arc := 0.0
	var penultimate := 0.0
	var previous := 0.0
	for i in range(-1,74):
		var id := "approach" if i==-1 else "main" if i==0 else "trunk/%d"%i
		arc += graph.curves[id].get_baked_length()
		var node: String = graph.endpoints[id][1]
		if graph.adjacency[node].size()<3: continue
		highway_gap = maxf(highway_gap,arc-penultimate)
		check(arc-penultimate<=10000,"Two junctions per 10 km at %d/%s" % [graph.seed_value,node])
		penultimate = previous
		previous = arc
		forks += 1
	check(arc-penultimate<=10000,"Last stretch of populated road")
	for id: String in graph.curves:
		if not id.begins_with("detour/") or id.get_slice_count("/")!=3: continue
		var idx := id.get_slice("/",1).to_int()+id.get_slice("/",2).to_int()
		var ratio: float = graph.curves[id].get_baked_length()/graph.curves["trunk/%d"%idx].get_baked_length()
		min_ratio = minf(min_ratio,ratio)
		max_ratio = maxf(max_ratio,ratio)
		for node: String in graph.endpoints[id]: _angles(graph,node)

func _angles(graph: Graph, node: String) -> void:
	var directions: Array[Vector3] = []
	for edge: String in graph.adjacency[node]:
		var curve: Curve3D = graph.curves[edge]
		var meters := 15.0 if node==graph.endpoints[edge][0] else curve.get_baked_length()-15
		var vector: Vector3 = graph.nodes[node].direction_to(curve.sample_baked(meters))
		for other in directions: min_angle = minf(min_angle,rad_to_deg(vector.angle_to(other)))
		directions.append(vector)

func _network(graph: Graph) -> void:
	var classes := {}
	for node: String in graph.adjacency:
		var roads: Array = graph.adjacency[node]
		if roads.size()<3: continue
		_angles(graph,node)
		for edge: String in roads:
			classes[graph.road_class(edge)] = true
	check(classes.has_all(["highway","country","forest","serpentine"]),"Four road classes")
	for edge: String in ["main","camp","detour/2","shelter/8","station/valley"]:
		var info := graph.branch_info(edge,graph.endpoints[edge][0])
		check(info.has_all(["class","risk","events","reward","services"]) and info.meters>0 and not info.name.is_empty() and not info.hint.is_empty(),"Sign "+edge)
		var placed: Array = graph.edge_stops.get(edge,[])
		check(info.events==placed.filter(func(id): return id.begins_with("event:")).size(),"Encounter count "+edge)
		check(info.lay_bys==placed.filter(func(id): return id.begins_with("rest:")).size(),"Lay-by count "+edge)
	check(graph.branch_info("shelter/8","ridge/9").dead_end,"Lookout at the end of spur")
	var ratios := [graph.curves.camp.get_baked_length()/graph.curves.main.get_baked_length()]
	for first: int in [2,14]:
		var distance := 0.0
		var forks := 0
		for i in range(first,first+12):
			distance += graph.curves["trunk/%d"%i].get_baked_length()
			if graph.adjacency["main/%d"%i].size()>=3: forks+=1
		check(forks*10000.0/distance>=2,"Highway decisions per 10 km")
		var direct: float = graph.curves["trunk/%d"%(first+8)].get_baked_length()+graph.curves["trunk/%d"%(first+9)].get_baked_length()
		ratios.append(graph.curves["detour/%d"%first].get_baked_length()/direct)
	for ratio: float in ratios:
		min_ratio = minf(min_ratio,ratio)
		max_ratio = maxf(max_ratio,ratio)

func _wilderness(graph: Graph) -> void:
	for id: String in graph.turnouts:
		var spur: Dictionary = graph.turnouts[id]
		turnoffs += 1
		var ratio: float = (spur.inbound+spur.outbound)/(spur.exit-spur.entry)
		check(ratio>=1.2 and ratio<=1.6,"Gravel bypass length "+id)
		var lane: Curve3D = graph.curves[graph.stop_edge(id)]
		for side: int in [-1,1]:
			var arc: float = spur.entry if side<0 else spur.exit
			var point := lane.sample_baked(arc)
			var ahead := point.direction_to(lane.sample_baked(arc-side*10.0))
			var turn := point.direction_to(spur.path[3 if side<0 else -4])
			check(rad_to_deg(ahead.angle_to(turn))>=35,"Entrance at "+id)
	# Chain degree-two waypoints together. A simple change of edge ID
	# does not count as a decision. Stay inside the fully generated circle.
	for start: String in graph.adjacency:
		if graph.nodes[start].length()>30000 or graph.adjacency[start].size()<3: continue
		for edge: String in graph.adjacency[start]:
			var node := start
			var key := edge
			var distance := 0.0
			var seen := {}
			while not seen.has(key):
				seen[key] = true
				var span: float = graph.curves[key].get_baked_length()
				var forward: bool = graph.endpoints[key][0]==node
				var arcs := [span]
				for id: String in graph.edge_stops.get(key,[]):
					if not graph.turnouts.has(id): continue
					var spur: Dictionary = graph.turnouts[id]
					arcs.append(spur.entry if forward else span-spur.exit)
					arcs.append(spur.exit if forward else span-spur.entry)
				arcs.sort()
				var prev := 0.0
				for arc: float in arcs:
					distance += arc-prev
					longest_gap = maxf(longest_gap,distance)
					prev = arc
					if arc!=span: distance = 0.0
				node = graph.endpoints[key][1 if forward else 0]
				var exits: Array = graph.adjacency[node]
				if exits.size()!=2 or graph.nodes[node].length()>39000: break
				key = exits[0] if exits[1]==key else exits[1]

# Compare the actual junctions used by navigation. The straight-line distance
# to a stop is a diagonal across the grass and can exceed 61 m on a bend.
func _approach(graph: Graph, id: String, leg: Array, leaving: bool) -> Vector3:
	var center: Vector3 = graph.stops.get(id,graph.station_position(id))
	if not graph.turnouts.has(id): return center
	var spur: Dictionary = graph.turnouts[id]
	var outbound: bool = leaving==(leg[2]>leg[1])
	var path: PackedVector3Array = spur.path
	check(leg[0]==graph.stop_edge(id) and absf(leg[1 if leaving else 2]-(spur.exit if outbound else spur.entry))<0.01,"Correct fork "+id)
	check(path[path.size()>>1].distance_to(center)<6.5,"Parking within walking distance "+id)
	return path[-1 if outbound else 0]

func _jobs(graph: Graph) -> void:
	# Rural lay-bys can be the first contact of a new trip.
	for id: String in graph.stops.keys():
		if not id.begins_with("rest:rider:"): continue
		var ride := Tasks.generate(graph,id,0,0,{},true)
		check(ride.get("kind")=="ride" and ride.get("origin")==id and Tasks.valid(ride),"First passenger in the wilderness "+id)
	var origin := "station:%d:0/0" % graph.seed_value
	var side := 0
	var spurs := 0
	var multi := 0
	var kinds := {}
	var visits := {}
	for i in 30:
		var task := Tasks.generate(graph,origin,0,i,visits)
		check(Tasks.valid(task) and task.has("target"),"Reachable assignment from "+origin)
		if not task.has("target"): return
		kinds[task.kind] = true
		if i<10:
			var minutes: float = task.meters / 900.0
			var quick := i<3
			var in_band := (minutes>=2 and minutes<=5) if quick else (minutes>=10 and minutes<=15)
			check(in_band,"Timing seed %d job %d: %.2f min" % [graph.seed_value,i+1,minutes])
			if quick:
				check(not visits.has(task.target),"Distinct first destinations")
				quick_total += int(in_band)
			else: medium_total += int(in_band)
		if i<10: check(task.kind!="tow" and not task.has("next"),"Later chains only")
		if not task.target.begins_with("station:") and graph.road_class(graph.stop_edge(task.target))!="highway": side+=1
		if Tasks._is_spur(graph,task.target): spurs+=1
		if task.has("next"): multi+=1
		var leg: Dictionary = task
		while leg.has("target"):
			visits[leg.target] = true
			var point := _approach(graph,leg.origin,leg.route.front(),true)
			var meters: float = leg.get("turnout_m",0)
			var tolerance := 0.1 if graph.turnouts.has(leg.origin) else 12.0
			for arc: Array in leg.route:
				var curve: Curve3D = graph.curves[arc[0]]
				check(point.distance_to(curve.sample_baked(arc[1]))<tolerance,"Connected path "+arc[0])
				meters += absf(arc[2]-arc[1])
				tolerance = 0.1
				point = curve.sample_baked(arc[2])
			var end := _approach(graph,leg.target,leg.route.back(),false)
			tolerance = 0.1 if graph.turnouts.has(leg.target) else 12.0
			check(point.distance_to(end)<tolerance and not leg.target.begins_with("event:"),"Permanent destination "+leg.target)
			check(absf(meters-leg.meters)<=0.51,"Distance including parking "+leg.target)
			origin = leg.target
			leg = leg.get("next",{})
	side_total += side
	spur_total += spurs
	check(side>=10 and spurs>=3,"Side roads and rewarded spurs")
	check(kinds.size()==6 and multi>0,"Six jobs and multi-stop routes")
	print("Seed ",graph.seed_value," of 30 jobs side=",side," dead end/loop=",spurs," chained=",multi)

func _play() -> void:
	var world := World.new()
	world.world_seed = 107
	var trip := Trip.new()
	trip.route_seed = 107
	var car := Vehicle.new()
	car.road_world = world
	world.bind_car(car)
	world.trip = trip
	root.add_child(world)
	root.add_child(car)
	car.reset_pose(0.0)
	var graph = world.graph
	var board := Map.new()
	root.add_child(board)
	board.size = Vector2(940,620)
	board.set_paper({})
	trip.current_stop_id = "station:107:0/0"
	var origin: String = trip.current_stop_id
	check(Tasks.actions(trip,graph,"noticeboard").has("road/take"),"Offer at board")
	check(not Tasks.perform(trip,graph,"noticeboard","road/take").is_empty(),"Accept commission")
	var task: Dictionary = trip.route_task
	var coins: int = trip.coins
	check(Tasks.perform(trip,graph,"noticeboard","road/finish").is_empty() and trip.coins==coins,"No remote reward")
	board.set_route(graph,Vector3.ZERO,0.0,"approach",{},false,task)
	await process_frame
	check(board._task_paths.size()==task.route.size() and board._task_target.is_finite(),"Draw partial route on paper")
	check(not board._get_tooltip(board._screen(Vector3(0,0,-103),Rect2(0,0,940,578))).is_empty(),"Hover on known road")
	trip.current_stop_id = task.target
	check(not Tasks.perform(trip,graph,"encounter","road/finish").is_empty() and trip.coins==coins+task.reward,"Claim local reward")
	check(Tasks.perform(trip,graph,"encounter","road/finish").is_empty(),"Reward exactly once")
	trip.current_stop_id = origin
	trip.route_task = Tasks.generate(graph,origin,0,1)
	await process_frame
	await process_frame
	check(is_instance_valid(world._party.passenger),"Show a rider in the van")
	trip.route_task = Tasks.generate(graph,origin,0,17)
	check(trip.route_task.kind=="tow" and trip.route_task.has("next"),"Tow requires pickup")
	var target: String = trip.route_task.target
	var place: Vector3 = graph.stops.get(target,graph.station_position(target))
	trip.current_stop_id = target
	check(Tasks.perform(trip,graph,"encounter","road/finish").is_empty(),"Cannot tow without the car")
	trip.car_x = place.x
	trip.distance = -place.z
	check(not Tasks.perform(trip,graph,"encounter","road/finish").is_empty() and trip.route_task.get("towing",false),"Attach tow")
	trip.car_x = 0
	trip.distance = 0
	var path := "user://roadward-commissions-%d.json" % OS.get_process_id()
	check(trip.save_game(path),"Save tow")
	var restored := Trip.new()
	check(restored.load_game(path) and restored.route_task==JSON.parse_string(JSON.stringify(trip.route_task)),"Restore tow and path")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	for i in 4:
		car.position.z = -i*1.5
		await process_frame
	check(is_instance_valid(world._party.wreck) and world._party._attached,"Show the towed car")
	var offset: Vector3 = world._party.wreck.global_position-car.global_position
	check(offset.z>4 and offset.z<9,"Hitch length")
	trip.route_task = {}
	await process_frame
	await process_frame
	check(not is_instance_valid(world._party.wreck),"Detach on completion or cancellation")
	world.stream_client(130,0,11.,0.,0,Vector2.UP)
	check(world.last_index==1,"Stream client when crossing")
	world.stream_client(251,0,11.,0.,0,Vector2.DOWN)
	check(world.last_index==1,"Throttle repeat request")
	world._client_next_stream_ms = 0
	world.stream_client(251,0,11.,0.,0,Vector2.DOWN)
	check(world.last_index==2,"Catch up after throttle")
	board.free()
	car.free()
	world.free()
	await process_frame
