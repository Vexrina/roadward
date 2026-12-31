extends "res://tests/camp_drive.gd"
## With -- --reverse, also approach every bay from the opposite direction.
## With -- --frequency, drive 25 km up the highway and 13 km south at 13 m/s.
## Measured on seed 107 at 24 physics steps/s, without stops or menu time:
## stations 5 to 10 took 17.21 minutes. Highway lay-bys were 8.24, 8.86 and
## 8.61 minutes apart. On the south road the interval was 8.08 minutes.

const SEED := 107
var _arrivals := {}
var _events: Array[float] = []

func scenario() -> void:
	game.journey.route_seed = SEED
	game.begin()
	car.handbrake_hold = true
	var graph = game.world.graph
	graph.local_edges(Vector3.ZERO,44000)
	if "--frequency" in OS.get_cmdline_user_args():
		await _measure()
		return
	var chosen := {}
	for id: String in graph.turnouts:
		var key := id.get_slice(":",1)
		if not chosen.has(key) or graph.stops[id].length()<graph.stops[chosen[key]].length():
			chosen[key] = id
	require(chosen.size()==10,"All parking variants")
	for id: String in chosen.values():
		await _drive(id,false)
		if "--reverse" in OS.get_cmdline_user_args(): await _drive(id,true)

func _drive(id: String, reverse: bool) -> void:
	var graph = game.world.graph
	var spur: Dictionary = graph.turnouts[id]
	var edge: String = graph.stop_edge(id)
	var primary: Curve3D = graph.curves[edge]
	var shape := Curve3D.new()
	shape.bake_interval = .5
	var side := -1 if reverse else 1
	var entry: float = spur.exit if reverse else spur.entry
	var leave: float = spur.entry if reverse else spur.exit
	for i in range(-25,0,2): shape.add_point(primary.sample_baked(entry+i*side))
	var path: PackedVector3Array = spur.path.duplicate()
	if reverse: path.reverse()
	for p in path: shape.add_point(p)
	for i in range(2,27,2): shape.add_point(primary.sample_baked(leave+i*side))
	var bay := shape.get_closest_offset(spur.parking)
	var heading := shape.get_point_position(0).direction_to(shape.get_point_position(1))
	# Only the initial position is set. Steering, engine and brakes do the rest.
	car.apply_route_pose({"edge_id":edge,"arc_m":entry-25*side,"direction":side,
		"lateral_m":0,"heading":atan2(-heading.x,-heading.z)})
	game.journey.distance = car.distance
	game.world.update_world(-car.position.z,0,12.,car.position.x)
	game._physics_process(1./60)
	await process_frame
	await physics_frame
	var max_error := 0.0
	var parked := false
	var returned := false
	for tick in 2300:
		var point := Vector3(car.position.x,0,car.position.z)
		var arc := shape.get_closest_offset(point)
		var error := point.distance_to(shape.sample_baked(arc))
		max_error = maxf(max_error,error)
		if error>4: break
		var goal := shape.get_baked_length() if parked else bay
		var delta := shape.sample_baked(minf(goal+.7,arc+3.1))-point
		var steer := -angle_difference(car.rotation.y,atan2(-delta.x,-delta.z))*3.4
		control("rw_left",-steer)
		control("rw_right",steer)
		var left := goal-arc
		var stopping: bool = left<maxf(.4,car.speed*car.speed/12.)
		brake(stopping or absf(car.speed)>4.8)
		control("rw_gas",1 if not stopping else 0)
		game._physics_process(1./24)
		if tick%60==0: await process_frame
		if left>=.9 or absf(car.speed)>=.08: continue
		if parked:
			returned = true
			break
		parked = require(game.world.stop_at(car.position,edge)==id and point.distance_to(spur.parking)<1.5,"Park at "+id)
		if not parked: break
	for action in ["rw_left","rw_right","rw_gas","rw_brake"]: control(action,0)
	brake(false)
	print("Drive ",id," reversed=",reverse," parked=",parked," returned=",returned," max offset %.2f m" % max_error)
	require(parked and returned and max_error<1.6,"Rejoin the road "+id)

func _sample(edge: String, arc: float, tick: int) -> void:
	var minutes := tick/(24.0*60.0)
	var graph = game.world.graph
	var road: Curve3D = graph.curves[edge]
	if edge.begins_with("trunk/"):
		var section := edge.get_slice("/",1).to_int()
		var number := section>>1
		if section%2==0 and not _arrivals.has(number):
			_arrivals[number] = minutes
			print("Station ",number," compact=",graph.compact_station(0,number)," at %.2f min" % minutes)
		if section==19 and arc>road.get_baked_length()-1 and not _arrivals.has(10):
			_arrivals[10] = minutes
	for id: String in graph.edge_stops.get(edge,[]):
		if not id.begins_with("rest:") or _arrivals.has(id): continue
		if arc<road.get_closest_offset(graph.stops[id]): continue
		_arrivals[id] = minutes
		if not _events.is_empty():
			var elapsed := minutes-_events[-1]
			print(id," after %.2f min" % elapsed)
			require(elapsed>=5 and elapsed<=10,"Event frequency "+id)
		_events.append(minutes)

func _measure() -> void:
	var graph = game.world.graph
	var leg := ["approach","main"]
	for i in range(1,20):
		leg.append("trunk/%d"%i)
		graph.ensure_edge(leg[-1])
	if not await follow(leg,0.,graph.curves["trunk/19"].get_baked_length()-.35,false,false,_sample): return
	if not require(_arrivals.has_all([5,10]) and _events.size()>=4,"Highway sample"): return
	var elapsed: float = _arrivals[10]-_arrivals[5]
	print("Full service interval %.2f min" % elapsed)
	require(elapsed>=15 and elapsed<=20,"Full service frequency")
	_events.clear()
	var edge := "tile/0/0/south"
	var lane: Curve3D = graph.curves[edge]
	var heading := lane.sample_baked(2)-lane.sample_baked(1)
	car.apply_route_pose({"edge_id":edge,"arc_m":1.0,"direction":1,"lateral_m":0,"heading":atan2(-heading.x,-heading.z)})
	game.journey.distance = car.distance
	game._physics_process(1./60)
	if not await follow([edge],1.,lane.get_baked_length()-50.,false,false,_sample): return
	require(_events.size()>=2,"Rural road sample")
