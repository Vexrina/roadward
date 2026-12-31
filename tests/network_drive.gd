extends "res://tests/driving_bench.gd"

## Compare the same seed and section in independent processes. Use --network-report.
## --solo runs a driver without passengers. --server waits for --client on loopback.
## --crew starts at 22:00 in a natural rain front, with three independent riders.
const PORT := 27846
const DELAY_PORT := 27847

class DriveJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH, _background := false) -> bool:
		return true

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var client := "--client" in args
	var server := "--server" in args
	var crew := "--crew" in args
	var duration := 30
	for arg in args:
		if arg.begins_with("--seconds="): duration = clampi(int(arg.get_slice("=",1)),5,1200 if crew else 300)
	game = Game.instantiate()
	game.journey = DriveJourney.new()
	game.seat_keys.path = "user://network-drive-%d.cfg"%OS.get_process_id()
	game.settings_path = "user://network-drive-%d-settings.cfg"%OS.get_process_id()
	root.add_child(game)
	game.set_quality(0,false)
	car = game.car
	car.handbrake_hold = true
	var peer := ENetMultiplayerPeer.new()
	var connecting := Time.get_ticks_msec()
	if client:
		game.frames.join_started()
		var port := DELAY_PORT if "--delayed" in args else PORT
		if peer.create_client("127.0.0.1",port) != OK: return _fail("Cannot start client")
		game.multiplayer.multiplayer_peer = peer
	else:
		peer.set_bind_ip("127.0.0.1")
		if peer.create_server(PORT,3 if crew else 1) != OK: return _fail("Loopback server is unavailable")
		game.multiplayer.multiplayer_peer = peer
		game.host_active = true
		var driver: Dictionary = game._profile()
		driver.seat = -1
		game.crew = {1:driver}
		game.journey.new_game(false)
		game.journey.inventory.enable_coop(true)
		game.journey.route_seed = 107
		game.journey.vehicle_id = "wagon"
		if crew:
			# Minutes 2760..3000 on map 107. Only change the starting clock
			# and the supported scale, leaving the full weather model enabled.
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
		game._sync_crew()
		print("Network drive ready")
	var until := Time.get_ticks_msec()+30000
	while (client and (game.last_snapshot<0 or game.awaiting_snapshot)) or (server and game.last_payload.size()<(3 if crew else 1)):
		if Time.get_ticks_msec() > until: return _fail("Timeout waiting for connection")
		await process_frame
	var joined_ms := Time.get_ticks_msec()-connecting
	while client and crew and (game.crew.size()<4 or game.target_speed<10):
		if Time.get_ticks_msec() > until: return _fail("Timeout waiting for the full car")
		await process_frame
	if not client:
		car.speed = 25.0
		physics_frame.connect(_steer)
	await create_timer(2.0).timeout
	# Timers fire after _process, while process_frame fires before it. Take the
	# baseline at the same point as every sample or frame one reuses the last
	# rendered client pose (the host has already advanced in its physics tick).
	await process_frame
	game.frames.begin("client" if client else "host" if server else "solo","enet")
	var samples := PackedFloat64Array()
	var last := Time.get_ticks_usec()
	var start := last
	var previous: Vector3 = car.global_position
	var largest_step := 0.0
	var longest_us := 0
	var longest_at_us := 0
	var stationary := 0
	var rain_us := 0
	var night_us := 0
	var cruising_us := 0
	var next_report := 60
	var roster_size: int = game.crew.size()
	var max_sequence_gap := 0
	var previous_sequence: int = game.last_snapshot
	var origin: Vector3 = car.global_position
	while last-start < duration*1000000:
		await process_frame
		var now := Time.get_ticks_usec()
		if now-last>longest_us:
			longest_us = now-last
			longest_at_us = now-start
		samples.append((now-last)*.001)
		if (now-start)<duration*1000000:
			var climate: Dictionary = game.world.environment_sample
			var hour: float = game.remote_hour if client else game.journey.hour
			var speed: float = game.target_speed if client else car.speed
			if hour>=21 or hour<5: night_us+=now-last
			if climate.get("precipitation",0.0)-climate.get("snowfall",0.0)>.2: rain_us+=now-last
			if speed>23.0: cruising_us+=now-last
			roster_size = mini(roster_size,game.crew.size())
			if client:
				max_sequence_gap = maxi(max_sequence_gap,game.last_snapshot-previous_sequence-1)
				previous_sequence = game.last_snapshot
		if crew and now-start>=next_report*1000000:
			print("CREW ",next_report," s. km=",snappedf(car.global_position.distance_to(origin)/1000,.01),
				" rain_s=",roundi(rain_us*.000001)," roster=",roster_size," resyncs=",game.timeline.resyncs)
			next_report+=60
		var step: float = car.global_position.distance_to(previous)
		if step<.0001: stationary += 1
		largest_step = maxf(largest_step,step)
		previous = car.global_position
		last = now
		if not game.playing or failed: return _fail("Lost drive")
	# process_frame precedes Main._process. The first CSV timestamp can be
	# later than start, so wait for a complete measured interval on this peer.
	if "--network-report" in args:
		while game.frames.elapsed_us() < duration*1000000:
			if not game.playing or failed or Time.get_ticks_usec()-last > 3000000:
				return _fail("Incomplete frame report")
			await process_frame
	game.frames.finish()
	samples.sort()
	var meters: float = car.global_position.distance_to(origin)
	var resyncs: int = game.timeline.resyncs
	var role := "client" if client else "server" if server else "solo"
	print("NETWORK ",JSON.stringify({"mode":role,"frames":samples.size(),"p50_ms":samples[ceili(.50*samples.size())-1],
		"p95_ms":samples[ceili(.95*samples.size())-1],"max_ms":samples[-1],"distance_m":meters,
		"resyncs":resyncs,"sequence":game.last_snapshot if client else game.snapshot_sequence,
		"connected_ms":joined_ms if client else 0,"minimum_players":roster_size,
		"night_s":night_us*.000001,"rain_s":rain_us*.000001,"cruise_s":cruising_us*.000001,
		"max_sequence_gap":max_sequence_gap,"end_position":[car.position.x,car.position.z],
		"max_frame_at_s":longest_at_us*.000001,"max_step_m":largest_step,"still_frames":stationary}))
	if meters < minf(duration*15.0,500.0) or resyncs>0: return _fail("Insufficient movement or resynchronisation")
	if client and game.last_snapshot < duration*12: return _fail("Too few motion packets")
	if crew:
		if night_us<duration*980000 or rain_us<mini(duration,25)*700000: return _fail("Missed the night rain front")
		if roster_size!=4: return _fail("A player left the crew early")
		if meters<duration*15.0 or cruising_us<duration*500000: return _fail("Not cruising")
	if server: await create_timer(3.0).timeout
	elif client and crew: await create_timer(1.0).timeout
	else: await process_frame
	if not client: physics_frame.disconnect(_steer)
	if FileAccess.file_exists(game.seat_keys.path): DirAccess.remove_absolute(game.seat_keys.path)
	game.disconnect_game("")
	game.free()
	await process_frame
	quit()

func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
