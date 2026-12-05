extends SceneTree

const Game = preload("res://scenes/main.tscn")
class Trip extends "res://scripts/journey/journey.gd":
	var slot := "user://camp_drive_%d.json" % OS.get_process_id()
	func save_game(path: String = "") -> bool:
		return super.save_game(slot if path.is_empty() else path)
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

func drive_to(goal: float, branch: bool) -> void:
	var direction := signf(goal - car.distance)
	for i in 20000:
		var remaining: float = direction * (goal - car.distance)
		var sample: float = car.distance + direction * 3
		var x: float = game.world.camp_road_x(sample) if branch and sample >= 45 and sample <= 185 else 0
		if branch and sample >= 250 and sample < 750:
			for edge: String in ["road/2","road/3","road/4","shelter/4"]:
				var curve: Curve3D = game.world.graph.curves[edge]
				if sample <= -curve.get_point_position(curve.point_count-1).z:
					x = game.world.graph.center_x(sample,edge)
					break
		var heading := -atan2((x - car.position.x) * direction, 3.0)
		var steer := -angle_difference(car.rotation.y, heading) * direction * 2
		control("rw_left", -steer)
		control("rw_right", steer)
		var slowing: bool = remaining < car.speed * car.speed / 32.0 + 0.3
		brake(slowing)
		control("rw_gas", 1 if direction > 0 and not slowing else 0)
		control("rw_brake", 1 if direction < 0 and not slowing else 0)
		game._physics_process(1.0 / 60)
		if i % 30 == 0: await process_frame
		if remaining < 0.7 and absf(car.speed) < 0.15: break
	for action in ["rw_left", "rw_right", "rw_gas", "rw_brake"]: control(action, 0)
	brake(false)
	require(absf(car.distance - goal) < 1.0, "Drive to %.1f" % goal)
	print("Drive ", goal, " reached ", car.position, " segment ", game.journey.segment_id)

func walk_to(feet: Vector3) -> void:
	for i in 440:
		var delta: Vector3 = car.to_local(feet) - car._walk_pos
		if Vector2(delta.x,delta.z).length() < 0.16: break
		car._look.x = atan2(-delta.x, -delta.z)
		control("rw_forward", 1)
		game._physics_process(1.0 / 60)
		if i % 10 == 0: await process_frame
	control("rw_forward", 0)
	require(car.to_global(car._walk_pos).distance_to(feet) < 0.3, "Walk to %s" % feet)

func aim(point: Vector3) -> void:
	car._camera.look_at(point)
	car._look = Vector2(car._camera.rotation.y,car._camera.rotation.x)
	game.refresh()

func talk(npc: Vector3) -> bool:
	await walk_to(npc + Vector3.LEFT * 1.9)
	aim(npc + Vector3.UP * 1.2)
	press_e()
	return require(game.page == "dialogue", "E opens conversation")

func board() -> void:
	await walk_to(car.to_global(Vector3(2.2,0,0.4)))
	aim(car.to_global(Vector3(0,1.1,0)))
	press_e()
	require(not car.on_foot, "Board car")

func _run() -> void:
	game = Game.instantiate()
	game.journey = Trip.new()
	root.add_child(game)
	await process_frame
	game.start_trip(false)
	game.set_physics_process(false)
	car = game.car
	await scenario()
	game.disconnect_game("")
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(game.journey.slot + suffix)
	game.free()
	print("Camp driving scenario ", "FAILED" if failed else "PASS", " display=", DisplayServer.get_name())
	quit(1 if failed else 0)

func scenario() -> void:
	var npc: Vector3 = game.world.camp_position()
	var id: String = game.world.camp_id()
	press_e()
	await walk_to(Vector3(6,0,3.8))
	aim(Vector3(8.7,1.3,3.8))
	press_e()
	if not require(game.page == "dialogue" and game.dialogue_choices().has("talk"),"Speak to Vera by looking and pressing E"): return
	game.choose_reply("talk")
	if not require(game.journey.destination >= 0,"Accept Vera errand"): return
	if not require(game.page == "dialogue" and game.body.get_child(1).text.contains(game.journey.REQUESTS[0]),"Vera answers above choices"): return
	game.choose_reply("road_story")
	if not require(game.page == "dialogue" and game.body.get_child(1).text == game.speaker.road_story(0),"Continue talking to Vera"): return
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
	press_e()
	if not require(is_equal_approx(game.journey.hour, fposmod(hour + 4, 24)) and game.journey.energy == 100,"Rest at campfire"): return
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
	await drive_to(745,true)
	if not require(game.journey.segment_id == "shelter/4" and car.position.distance_to(game.world.graph.curves["shelter/4"].get_closest_point(car.position))<4,"Drive to outer turnout"): return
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
