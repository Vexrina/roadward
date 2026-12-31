extends "res://tests/driving_bench.gd"
## Logic only, never produce elapsed network reports or rendering percentiles.
## All four viewports share the fixed simulation clock. ENet uses loopback.

var machines: Array[Node] = []
var seats: Array[int] = []

func _machine(index: int) -> Node:
	var view := SubViewport.new()
	view.name = "FastDrive%d" % index
	view.own_world_3d = true
	root.add_child(view)
	set_multiplayer(SceneMultiplayer.new(),view.get_path())
	var scene := Game.instantiate()
	scene.name = "Game"
	scene.journey = Trip.new()
	var prefix := "user://fast-%d-%d" % [OS.get_process_id(),index]
	scene.journey.slot = prefix+".json"
	scene.settings_path = prefix+".cfg"
	scene.seat_keys.path = prefix+"-seat.cfg"
	view.add_child(scene)
	scene.set_quality(0,false)
	scene.car.handbrake_hold = true
	machines.append(scene)
	return scene

func _ready_to_drive() -> bool:
	if game.last_payload.size()!=3: return false
	for rider in machines.slice(1):
		if not rider.passenger or rider.awaiting_snapshot or rider.crew.size()!=4 or rider.car.local_seat<=0:
			return false
	return true

func _run() -> void:
	var options := OS.get_cmdline_user_args()
	if DisplayServer.get_name()!="headless" or "--network-report" in options or "--playtest" in options:
		push_error("Run the simulation headless without real-time reports")
		quit(2)
		return
	var crew := "--crew" in options
	var seconds := 1200
	for arg in options:
		if arg.begins_with("--seconds="): seconds = int(arg.get_slice("=",1))
	if seconds<5 or seconds>1800:
		push_error("Simulation length must be 5 to 1800 seconds")
		quit(2)
		return
	game = _machine(0)
	car = game.car
	var server := ENetMultiplayerPeer.new()
	if crew:
		# Each scene loads the local clock preference in _ready(). Restore
		# the shared night-rain scale after all four scenes have loaded.
		for i in range(1,4): _machine(i)
		server.set_bind_ip("127.0.0.1")
		if not require(server.create_server(0,3)==OK,"Start local crew"):
			await _finish()
			return
		game.multiplayer.multiplayer_peer = server
		game.host_active = true
		var driver: Dictionary = game._profile()
		driver.seat = -1
		game.crew = {1:driver}
	game.journey.new_game(false)
	if crew: game.journey.inventory.enable_coop(true)
	game.journey.route_seed = 107
	game.journey.vehicle_id = "wagon"
	game.World.Weather.real_seconds_per_game_minute = 5.0
	game.journey.hour = 22.0
	game.journey.elapsed = 39.75
	game.world.configure(107,false)
	var curve: Curve3D = game.world.graph.curves["main"]
	var point := curve.sample_baked(65)
	var ahead := curve.sample_baked(67)-point
	leg = 1
	game.journey.route_pose = {"edge_id":"main","arc_m":65.0,"lateral_m":0.0,"direction":1,"heading":atan2(-ahead.x,-ahead.z)}
	game.begin()
	if crew:
		game._sync_crew()
		for i in range(1,4):
			var rider := machines[i]
			var peer := ENetMultiplayerPeer.new()
			if not require(peer.create_client("127.0.0.1",server.host.get_local_port())==OK,"Start passenger"):
				await _finish()
				return
			rider.multiplayer.multiplayer_peer = peer
		var deadline := Time.get_ticks_msec()+30000
		while not _ready_to_drive() and Time.get_ticks_msec()<deadline: await process_frame
		if not require(_ready_to_drive(),"All three passengers joined"):
			await _finish()
			return
		for rider in machines.slice(1): seats.append(rider.car.local_seat)
		var sorted := seats.duplicate()
		sorted.sort()
		if not require(sorted==[1,2,3],"Distinct passenger seats"):
			await _finish()
			return
	await physics_frame
	car.speed = 25.0
	var rate := Engine.physics_ticks_per_second
	var origin: Vector3 = car.global_position
	var distance := 0.0
	var contacts := 4
	var wet := 0
	var cruise := 0
	var before := Engine.get_physics_frames()
	var start := Time.get_ticks_usec()
	for tick in seconds*rate:
		_steer()
		await physics_frame
		if not require(game.playing and not failed,"Drive uninterrupted"): break
		distance += car.traveled_length
		contacts = mini(contacts,car.wheel_contacts)
		if absf(car.speed-25.0)<=2: cruise += 1
		var climate: Dictionary = game.world.environment_sample
		if climate.get("precipitation",0.0)-climate.get("snowfall",0.0)>.2: wet += 1
		for i in seats.size():
			var rider := machines[i+1]
			if not require(rider.playing and rider.passenger and rider.crew.size()==4 and rider.car.local_seat==seats[i]
					and not rider.car.on_foot and rider.timeline.resyncs==0,"Seat and movement continuity"): break
		if (tick+1)%(rate*60)==0:
			print("SIM ",(tick+1)/rate," s · ",snappedf(distance/1000,.01)," km · wall ",snappedf((Time.get_ticks_usec()-start)*.000001,.01)," s")
	var wall := (Time.get_ticks_usec()-start)*.000001
	var ticks := Engine.get_physics_frames()-before
	var riders := []
	for rider in machines.slice(1):
		require(rider.last_snapshot>seconds*12,"Received motion over the full route")
		riders.append({"seat":rider.car.local_seat,"sequence":rider.last_snapshot,"resyncs":rider.timeline.resyncs})
	require(ticks==seconds*rate and contacts==4 and distance>seconds*15,"Full simulation on the road")
	require(wet>=mini(25,seconds)*rate*.7 and cruise>=seconds*rate*.5,"Rain and cruise on the route")
	print("SIMULATION ",JSON.stringify({"mode":"simulation","physics_hz":rate,"ticks":ticks,
		"simulated_seconds":float(ticks)/rate,"wall_seconds":wall,"speedup":float(ticks)/rate/wall,
		"travel_m":distance,"displacement_m":origin.distance_to(car.global_position),"min_wheel_contacts":contacts,
		"players":machines.size(),"riders":riders,"rain_s":float(wet)/rate,"cruise_s":float(cruise)/rate,
		"passed":not failed}))
	await _finish()

func _finish() -> void:
	for key in ["rw_left","rw_right","rw_gas","handbrake_toggle"]: control(key,0)
	machines.reverse()
	for scene in machines:
		scene.disconnect_game("")
		var view := scene.get_parent()
		set_multiplayer(null,view.get_path())
		view.free()
	await process_frame
	quit(1 if failed else 0)
