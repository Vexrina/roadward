extends "res://tests/camp_drive.gd"
## Follow each added forest bypass from the highway back to it. The game,
## including its normal steering and tyre contact, moves the vehicle.
var max_drift := 0.0
var meters := 0.0
var last_point := Vector3.ZERO
var highest_step := 0.0

func _measure_road(id: String, arc: float, _tick: int) -> void:
	var road: Curve3D = game.world.graph.curves[id]
	var flat := Vector3(car.position.x,0,car.position.z)
	var at := road.sample_baked(arc)
	if arc>12.0 and arc<road.get_baked_length()-12.0:
		max_drift = maxf(max_drift,flat.distance_to(at))
	meters += car.position.distance_to(last_point)
	highest_step = maxf(highest_step,absf(car.position.y-last_point.y))
	last_point = car.position

func _wet_grip(id: String) -> float:
	var curve: Curve3D = game.world.graph.curves[id]
	var arc := curve.get_baked_length()*.5
	var point := curve.sample_baked(arc)
	car.apply_route_pose({"edge_id":id,"arc_m":arc,"lateral_m":0.0,"direction":1,
		"x":point.x,"z":point.z,"heading":0.0})
	car.set_environment_sample({"wetness":.7})
	return car.contact_grip(0.0)

func _loop(id: String, backwards: bool) -> void:
	var graph = game.world.graph
	var index := id.get_slice("/",1).to_int()+id.get_slice("/",2).to_int()
	var edges := ["trunk/%d"%(index-1),id,"trunk/%d"%(index+1)]
	if backwards: edges.reverse()
	for edge: String in edges:
		if not require(graph.ensure_edge(edge),"Load "+edge): return
	var first: Curve3D = graph.curves[edges[0]]
	var last: Curve3D = graph.curves[edges[2]]
	var start := 61.0 if backwards else first.get_baked_length()-61.0
	var end := last.get_baked_length()-64.0 if backwards else 64.0
	var point := first.sample_baked(start)
	var direction := point.direction_to(first.sample_baked(start+(-2.0 if backwards else 2.0)))
	game.world.update_world(-point.z,0,game.journey.hour,point.x)
	car.apply_route_pose({"edge_id":edges[0],"arc_m":start,"lateral_m":0.0,"direction":-1 if backwards else 1,
		"x":point.x,"z":point.z,"heading":atan2(-direction.x,-direction.z)})
	car.speed = 0.0
	car.handbrake_hold = true
	last_point = car.position
	await process_frame
	await follow(edges,start,end,backwards,false,_measure_road)

func scenario() -> void:
	game.journey.route_seed = 107
	game.begin()
	var graph = game.world.graph
	# Keep the old valley road and its IDs alongside the extra loops.
	graph.local_edges(Vector3.ZERO,63000)
	var ids := []
	for id: String in graph.curves:
		if id.begins_with("detour/") and id.get_slice_count("/")==3: ids.append(id)
	ids.sort()
	if not require(not ids.is_empty(),"A real scenic loop on seed 107"): return
	for id: String in ids:
		var parallel := "trunk/%d"%(id.get_slice("/",1).to_int()+id.get_slice("/",2).to_int())
		var road := _wet_grip(parallel)
		var track := _wet_grip(id)
		print("Wet grip ",parallel," ",road," vs ",id," ",track)
		require(track<road,"Earth surface on forest alternative")
		for backwards in [false,true]:
			await _loop(id,backwards)
			if failed: return
	print("Forest bypasses ",ids.size()," each way, metres=",meters," worst lane drift=",max_drift," largest vertical step=",highest_step)
	require(max_drift<3.0 and highest_step<.4,"Vehicle stays on the road")
