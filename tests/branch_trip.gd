extends "res://tests/camp_drive.gd"

const SEED := 107
var history: Array[String] = []

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._input(event)

# Follow the same baked road lines as the map. Only game controls move the car.
# Each leg can run backwards along its curves, independently of gearbox choice.
func follow(ids: Array, from_arc: float, to_arc: float, backwards := false, reverse_gear := false) -> bool:
	var graph = game.world.graph
	var index := 0
	var gear := -1.0 if reverse_gear else 1.0
	var sign_arc := -1.0 if backwards else 1.0
	var observed: Array = []
	for tick in 48000:
		var id: String = ids[index]
		var curve: Curve3D = graph.curves[id]
		var arc := curve.get_closest_offset(car.position)
		var end := to_arc if index == ids.size()-1 else (0.0 if backwards else curve.get_baked_length())
		var left := (end-arc)*sign_arc
		var ahead := clampf(absf(car.speed)*0.45+3,4,9)
		var target := curve.sample_baked(clampf(arc+ahead*sign_arc,0,curve.get_baked_length()))
		if index+1 < ids.size() and left < ahead:
			var next: Curve3D = graph.curves[ids[index+1]]
			target = next.sample_baked(next.get_baked_length()-(ahead-left) if backwards else ahead-left)
			if left < 0.8:
				index += 1
		var delta: Vector3 = (target-car.position)*gear
		var steer := -angle_difference(car.rotation.y,atan2(-delta.x,-delta.z))*gear*2
		control("rw_left",-steer)
		control("rw_right",steer)
		var stopping: bool = id == ids[-1] and left < car.speed*car.speed/32+0.35
		brake(stopping or absf(car.speed)>13)
		control("rw_gas",1 if gear>0 and not stopping else 0)
		control("rw_brake",1 if gear<0 and not stopping else 0)
		game._physics_process(1.0/60)
		var actual: String = game.journey.segment_id
		if actual not in observed: observed.append(actual)
		if history.is_empty() or history[-1] != actual: history.append(actual)
		if tick%60 == 0: await process_frame
		if stopping and absf(car.speed)<0.05: break
		if tick%600 == 599 and (car.position.distance_to(target)>20 or game.journey.fuel<=0): break
	for action in ["rw_left","rw_right","rw_gas","rw_brake"]: control(action,0)
	brake(false)
	var last: Curve3D = graph.curves[ids[-1]]
	print("Leg ",ids," observed=",observed," pose=",car.route_pose()," fuel=",game.journey.fuel)
	for id in ids:
		if not require(id in observed,"Missed road "+str(id)): return false
	return require(car.position.distance_to(last.sample_baked(to_arc))<4 and absf(car.speed)<0.2,"Park at end of leg")

func sign_book(stop_id: String) -> bool:
	var point: Vector3 = game.world.graph.stops[stop_id]
	press_e()
	var beside: Vector3 = point.direction_to(car.position)
	await walk_to(point + beside*2)
	aim(point+Vector3.UP*1.25)
	press_e()
	print("E ",stop_id," ",game.feedback)
	return require(game.journey.stop_visits.get(stop_id,0)>0,"Sign station book with E")

func board_near_door() -> void:
	var side := signf(car._walk_pos.x)
	await walk_to(car.to_global(Vector3(side*2.2,0,0.4)))
	aim(car.to_global(Vector3(0,1.1,0)))
	press_e()
	require(not car.on_foot,"Enter nearest door")

func read_home_map() -> Array:
	key(KEY_M)
	await process_frame
	var roads: Array = game.route_map._route_home.keys()
	print("Map arrows home ",roads)
	key(KEY_M)
	return roads

func scenario() -> void:
	game.journey.route_seed = SEED
	game.begin()
	var graph = game.world.graph
	var stop_id := "lookout:%d:8" % SEED
	var edge: String = graph.stop_edge(stop_id)
	var end := (graph.curves[edge] as Curve3D).get_baked_length()-3
	print("Branch trip seed=",SEED," display=",DisplayServer.get_name())
	var camp_arc := (graph.curves.camp as Curve3D).get_closest_offset(game.world.camp_position())
	if not await follow(["approach","camp"],0,camp_arc): return
	press_e()
	if not await talk(game.world.camp_position()): return
	game.choose_reply("ask")
	game.choose_reply("leave")
	await board()
	var outward := ["camp","trunk/1","road/2","road/3","road/4","road/5","road/6","road/7","road/8",edge]
	if not await follow(outward,camp_arc,end): return
	if not await sign_book(stop_id): return
	await board_near_door()
	var saved: Dictionary = car.route_pose()
	game.save_trip()
	game.finish_trip()
	game.world.update_world(0,0,9)
	game.journey = Trip.new()
	game.restore_trip()
	if not require(car.route_pose().edge_id==edge and absf(car.route_pose().arc_m-saved.arc_m)<0.02 and game.journey.stop_visits.get(stop_id,0)==1,"Restore unloaded far stop"): return
	if not await follow([edge],end,end-42,true,true): return
	if not await follow([edge],end-42,end): return
	if not await sign_book(stop_id): return
	if not require(game.journey.stop_visits[stop_id]==2,"Second visit"): return
	await board_near_door()
	var home := await read_home_map()
	if not require(home.has("road/5"),"Map leads back to fork on ridge"): return
	if not await follow(home.slice(0,home.find("road/5")+1),end,0,true,true): return
	var loop_curve: Curve3D = graph.curves["loop/2"]
	if not await follow(["shelter/4","loop/2"],0,loop_curve.get_baked_length()): return
	if not await follow(["trunk/6"],125,60,true,true): return
	home = await read_home_map()
	home.append("camp")
	if not await follow(home,60,camp_arc,true,true): return
	if not require(game.journey.current_stop_id==game.world.camp_id(),"Return to familiar camp"): return
	print("Returned ",game.world.camp_id()," via ",history)
