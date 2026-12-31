extends SceneTree

const Game = preload("res://scenes/main.tscn")
class Trip extends "res://scripts/journey/journey.gd":
	var slot := "user://camp_drive_%d.json" % OS.get_process_id()
	func save_game(path: String = "", background := false) -> bool:
		return super.save_game(slot if path in ["",PERSIST_PATH] else path,background)
	func load_game(path: String = "") -> bool:
		return super.load_game(slot if path.is_empty() else path)

var game
var car
var failed := false

func _init() -> void:
	call_deferred("_run")

func require(ok: bool, label: String) -> bool:
	if not ok:
		push_error("%s at %s, page=%s" % [label, car.position, game.page])
		failed = true
	return ok

func press_e() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.pressed = true
	game._input(event)
	event.pressed = false
	game._input(event)

func control(action: String, strength: float) -> void:
	if strength > 0:
		Input.action_press(action, minf(strength, 1))
	else:
		Input.action_release(action)

var braking := false

func brake(down: bool) -> void:
	if down == braking: return
	braking = down
	var event := InputEventKey.new()
	event.physical_keycode = KEY_SPACE
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

var history: Array[String] = []

# Follow the same baked road lines as the map. Only game controls move the car.
# Each leg can run backwards along its curves, independently of gearbox choice.
func follow(ids: Array, from_arc: float, to_arc: float, backwards := false, reverse_gear := false, sample := Callable()) -> bool:
	var graph = game.world.graph
	var index := 0
	var gear := -1.0 if reverse_gear else 1.0
	var sign_arc := -1.0 if backwards else 1.0
	var observed: Array = []
	var checkpoint: Vector3 = car.position
	for tick in 180000:
		var id: String = ids[index]
		var curve: Curve3D = graph.curves[id]
		var arc := curve.get_closest_offset(car.position)
		if sample.is_valid(): sample.call(id,arc,tick)
		var end := to_arc if index == ids.size()-1 else (0.0 if backwards else curve.get_baked_length())
		var left := (end-arc)*sign_arc
		var ahead := clampf(absf(car.speed)*0.45+3,4,9)
		var speed_cap := 13.0
		var target := curve.sample_baked(clampf(arc+ahead*sign_arc,0,curve.get_baked_length()))
		if index+1 < ids.size() and left < 32:
			var next: Curve3D = graph.curves[ids[index+1]]
			var join := curve.sample_baked(end)
			var incoming := curve.sample_baked(end-10*sign_arc).direction_to(join)
			var outgoing := join.direction_to(next.sample_baked(next.get_baked_length()-10 if backwards else 10))
			var angle := incoming.angle_to(outgoing)
			if angle > 0.4:
				speed_cap = lerpf(3.0,10.0,1.0-clampf(angle/PI,0,1))
			if left < ahead:
				target = next.sample_baked(next.get_baked_length()-(ahead-left) if backwards else ahead-left)
				if left < 0.8: index += 1
		var delta: Vector3 = (target-Vector3(car.position.x,0,car.position.z))*gear
		var steer := -angle_difference(car.rotation.y,atan2(-delta.x,-delta.z))*gear*2
		control("rw_left",-steer)
		control("rw_right",steer)
		if id == ids[-1] and left < 30:
			speed_cap = minf(speed_cap, sqrt(maxf(0.0, left) * 6.0))
		var stopping: bool = id == ids[-1] and left < 0.45
		if absf(steer)>0.8: speed_cap = minf(speed_cap,4.0)
		brake(stopping or absf(car.speed)>speed_cap)
		control("rw_gas",1 if gear>0 and not stopping else 0)
		control("rw_brake",1 if gear<0 and not stopping else 0)
		game._physics_process(1.0/24)
		var actual: String = game.journey.segment_id
		if actual not in observed: observed.append(actual)
		if history.is_empty() or history[-1] != actual: history.append(actual)
		if tick%60 == 0: await process_frame
		if stopping and absf(car.speed)<0.05: break
		if tick%600 == 599:
			if car.position.distance_to(checkpoint)<0.2 or Vector3(car.position.x,0,car.position.z).distance_to(target)>20 or game.journey.fuel<=0:
				print("Leg interrupted tick=",tick," target=",id," arc=",arc," left=",left," speed=",car.speed," position=",car.position," delta=",delta," steer=",steer," motion=",car.position.distance_to(checkpoint)," water=",game.world.water_depth(car.position.x,car.position.z))
				break
			checkpoint = car.position
	for action in ["rw_left","rw_right","rw_gas","rw_brake"]: control(action,0)
	brake(false)
	var last: Curve3D = graph.curves[ids[-1]]
	print("Leg ",ids," observed=",observed," pose=",car.route_pose()," fuel=",game.journey.fuel)
	for id in ids:
		if not require(id in observed,"Missed road "+str(id)): return false
	return require(Vector3(car.position.x,0,car.position.z).distance_to(last.sample_baked(to_arc))<4 and absf(car.speed)<0.2,"Park at end of leg")

func drive_to(goal: float, branch: bool) -> void:
	var graph = game.world.graph
	var route := ["approach","camp" if branch else "main","trunk/1","road/2","road/3","road/4","shelter/4"]
	var start := 0
	var finish := 0
	for i in route.size():
		var curve: Curve3D = graph.curves[route[i]]
		var end := -curve.get_point_position(curve.point_count-1).z
		if car.distance > end: start = i+1
		if goal > end: finish = i+1
	var backwards: bool = goal < car.distance
	var roads: Array = route.slice(mini(start,finish),maxi(start,finish)+1)
	if backwards: roads.reverse()
	var edge: String = roads.back()
	var target := Vector3(graph.center_x(goal,edge),0,-goal)
	var arc: float = graph.curves[edge].get_closest_offset(target)
	await follow(roads,0,arc,backwards,backwards)
	require(absf(car.distance-goal)<1.5,"Drive to %.1f" % goal)
	print("Drive ",goal," reached ",car.position," segment ",game.journey.segment_id)

func walk_to(feet: Vector3) -> void:
	var target: Vector3 = car.to_local(feet)
	var origin: Vector3 = car._walk_pos
	# Walk around the parked wagon when the destination is across the cabin.
	if origin.x * target.x < 0 and absf(target.x) > 1.2:
		var crossing_z := lerpf(origin.z, target.z, -origin.x / (target.x - origin.x))
		if absf(crossing_z) < 2.7:
			var end_z := 2.9 if origin.z + target.z >= 0 else -2.9
			await walk_leg(car.to_global(Vector3(signf(origin.x) * 1.7, 0, end_z)))
			await walk_leg(car.to_global(Vector3(signf(target.x) * 1.7, 0, end_z)))
	await walk_leg(feet)

func walk_leg(feet: Vector3) -> void:
	feet.y = game.world.ground_height(feet.x,feet.z)
	for i in 440:
		var delta: Vector3 = car.to_local(feet) - car._walk_pos
		if Vector2(delta.x,delta.z).length() < 0.16: break
		car._look.x = atan2(-delta.x, -delta.z)
		control("rw_forward", 1)
		game._physics_process(1.0 / 24)
		if i % 10 == 0: await process_frame
	control("rw_forward", 0)
	require(car.to_global(car._walk_pos).distance_to(feet) < 0.3, "Walk to %s" % feet)

func person_center(kind: String, near: Vector3) -> Vector3:
	var found := near
	var best := INF
	for target in game.get_tree().get_nodes_in_group("roadward_interactable"):
		var body: Node3D = target.get_parent()
		if body.get_meta("interaction","")!=kind: continue
		var d := body.global_position.distance_squared_to(near)
		if d<best:
			found = body.global_position
			best = d
	return found

func aim(point: Vector3) -> void:
	car._camera.look_at(point)
	car._look = Vector2(car._camera.rotation.y,car._camera.rotation.x)
	game.refresh()

func approach_traveler() -> void:
	var post := Vector3(8.7,1.3,3.8)
	await walk_to(Vector3(6,0,3.8))
	await walk_to(person_center("traveler",post)+Vector3.LEFT*1.9)
	aim(person_center("traveler",post))

func talk(npc: Vector3) -> bool:
	await walk_to(person_center("npc",npc) + Vector3.LEFT * 1.9)
	aim(person_center("npc",npc))
	press_e()
	return require(game.page == "dialogue", "E opens conversation")

func board() -> void:
	await walk_to(car.to_global(Vector3(-2.2,0,0.4)))
	aim(car.to_global(Vector3(0,1.1,0)))
	press_e()
	require(not car.on_foot, "Board car")

func _run() -> void:
	game = Game.instantiate()
	game.journey = Trip.new()
	root.add_child(game)
	await process_frame
	game.journey.new_game(false)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): game.journey.route_seed = arg.get_slice("=",1).to_int()
	print("Drive seed ",game.journey.route_seed)
	game.begin()
	game.set_physics_process(false)
	car = game.car
	# The route follower holds the brake while correcting its speed.
	car.handbrake_hold = true
	await scenario()
	game.disconnect_game("")
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(game.journey.slot + suffix)
	game.free()
	if DisplayServer.get_name() != "headless": await create_timer(.25).timeout
	print("Camp driving scenario ", "FAILED" if failed else "PASS", " display=", DisplayServer.get_name())
	quit(1 if failed else 0)

func scenario() -> void:
	var npc: Vector3 = game.world.camp_position()
	var id: String = game.world.camp_id()
	press_e()
	await approach_traveler()
	press_e()
	if not require(game.page == "dialogue" and game.dialogue_choices().has("talk"),"Speak to Vera by looking and pressing E"): return
	game.choose_reply("talk")
	if not require(game.journey.destination >= 0,"Accept Vera errand"): return
	if not require(game.page == "dialogue" and game.body.get_child(1).text.contains(game.journey.REQUESTS[0]),"Vera answers above choices"): return
	game.choose_reply("road_story")
	if not require(game.page == "dialogue" and game.body.get_child(1).text == game.speaker.road_story(0,game.journey),"Continue talking to Vera"): return
	game.choose_reply("leave")
	await board()
	await drive_to(-npc.z,true)
	if not require(game.journey.segment_id == "camp","Physical fork"): return
	press_e()
	if not await talk(npc): return
	await walk_to(npc + Vector3(-2,0,6))
	if not require(game.page == "", "Walking away closes dialogue"): return
	if not await talk(npc): return
	game.choose_reply("ask")
	if not require(game.page == "dialogue" and game.body.get_child(1).text.begins_with("Северную почту."),"Nina answers above choices without closing"): return
	game.choose_reply("accept")
	game.choose_reply("leave")
	await walk_to(npc + Vector3(-2,0,-2.5))
	await walk_to(npc + Vector3(2,0,-2.5))
	aim(npc + Vector3(3,0.4,-1))
	var hour: float = game.journey.hour
	var prediction: Dictionary = game.journey.sleep_preview("ground")
	game.journey.sleep_cancel()
	press_e()
	if not require(game.page == "sleep" and game.journey.hour == hour,"Review campfire sleep before committing"): return
	game.body.find_child("ConfirmSleep", true, false).pressed.emit()
	if not require(is_equal_approx(game.journey.hour, fposmod(hour + prediction.hours, 24))
			and is_equal_approx(game.journey.restedness,prediction.after),"Rest at campfire"): return
	await walk_to(npc + Vector3(-2,0,-2.5))
	if game.page == "dialogue": game.choose_reply("leave")
	await board()
	await drive_to(1,true)
	press_e()
	var counter := Vector3(12.37,1.55,1.7)
	await walk_to(Vector3(6,0,0))
	await walk_to(Vector3(10.7,0,0))
	await walk_to(Vector3(10.7,0,1.7))
	aim(counter)
	press_e()
	if not require(game.journey.held_fuel > 0,"Buy errand can"): return
	await walk_to(car.to_global(Vector3(2.2,0,3.8)))
	await walk_to(car.to_global(Vector3(0,0,3.8)))
	aim(car.hatch.global_position)
	press_e()
	aim(car.cargo_tray.global_position)
	press_e()
	if not require(game.journey.trunk_fuel > 0,"Load can"): return
	await walk_to(car.to_global(Vector3(2.2,0,3.8)))
	await board()
	await drive_to(-npc.z,true)
	game.save_trip()
	game.journey = Trip.new()
	game.restore_trip()
	if not require(game.journey.segment_id == "camp" and game.world.camp_id() == id and game.journey.trunk_fuel > 0,"Reload branch and cargo"): return
	press_e()
	if not await talk(npc): return
	game.choose_reply("deliver")
	if game.page == "dialogue": game.choose_reply("leave")
	await board()
	await drive_to(7450,true)
	if not require(game.journey.segment_id == "shelter/4" and Vector3(car.position.x,0,car.position.z).distance_to(game.world.graph.curves["shelter/4"].get_closest_point(car.position))<4,"Drive to outer turnout"): return
	if not require(not game.world.chunks.has(0),"Camp unloaded"): return
	await drive_to(-npc.z,true)
	press_e()
	if not await talk(npc): return
	var balance: int = game.journey.coins
	game.choose_reply("reward")
	if game.page == "dialogue": game.choose_reply("leave")
	if not require(game.journey.coins == balance + 6,"Reward after return"): return
	if not await talk(npc): return
	require(not game.journey.camp_choices().has("reward"),"Reward cannot repeat")
	game.choose_reply("leave")
	await board()
	await drive_to(1,true)
	await drive_to(-npc.z,false)
	require(game.journey.segment_id == "main","Straight branch")
