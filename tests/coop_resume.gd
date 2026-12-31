extends SceneTree

const SeatKeys := preload("res://scripts/network/seat_keys.gd")

class TestHost extends "res://scripts/game/main.gd":
	# Keep _resume_lan and _begin_host intact, without advertising this test
	# as a real LAN session or competing for the default game port.
	func start_host() -> void:
		var server := ENetMultiplayerPeer.new()
		server.set_bind_ip("127.0.0.1")
		if server.create_server(0,3)!=OK: return
		multiplayer.multiplayer_peer = server
		_begin_host()

class ClockLog extends "res://scripts/game/playtest.gd":
	var now_ms := 0
	func _ticks() -> int: return now_ms

class TestJourney extends "res://scripts/journey/journey.gd":
	var slot := "user://test-coop-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var writes: Array[String] = []
	var reads: Array[String] = []

	func save_game(path: String = PERSIST_PATH, background := false) -> bool:
		writes.append(path)
		return super.save_game(slot,background)

	func load_game(path: String = PERSIST_PATH) -> bool:
		reads.append(path)
		return super.load_game(slot)

var failed := false

func _init() -> void:
	call_deferred("_test")

func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true

func _check_log(logbook, expected: Array) -> Array:
	if "--playtest" not in OS.get_cmdline_user_args():
		_check(logbook._log == null, "Unexpected telemetry")
		return []
	if logbook._log == null:
		_check(false,"Missing playtest CSV")
		return []
	var path: String = logbook._log.get_path()
	logbook.finish()
	var file := FileAccess.open(path,FileAccess.READ)
	_check(file.get_csv_line() == PackedStringArray(["elapsed_seconds","event","stop_type","detail","task_no","distance_m","duration_seconds"]), "CSV header")
	var elapsed := 0.0
	var rows := []
	for entry: String in expected+["finish/"]:
		var row := file.get_csv_line()
		_check(row.size()==7 and row[0].to_float()>=elapsed and row[1]+"/"+row[2]==entry, "Expected "+entry+", got "+str(row))
		if row.size()==7:
			_check(not str(row).contains("PrivateName"),"No user-controlled identifiers")
			elapsed = row[0].to_float()
			rows.append(row)
	_check(file.get_position()==file.get_length(),"Unexpected event")
	file.close()
	DirAccess.remove_absolute(path)
	return rows

func _sample(game, seconds: float, z: float, speed: float, site := "") -> void:
	var logbook: ClockLog = game.playtest
	logbook.now_ms = roundi(seconds*1000)
	game.car.global_position = Vector3(0,0,z)
	game.car.speed = speed
	game.journey.current_stop_id = site
	logbook.observe(game)

func _protocol(game) -> void:
	# Check both real input paths, then advance only the recorder's clock.
	var book := ClockLog.new()
	game.playtest = book
	game.passenger = false
	game.start_trip(false)
	var trip = game.journey
	trip.current_stop_id = ""
	var tab := InputEventKey.new()
	tab.physical_keycode = game.settings.get_value("keys","rw_field",KEY_TAB)
	tab.pressed = true
	game._input(tab)
	game.show_page("")
	game.car.speed = 8.0
	book.now_ms = 1000
	game.execute_interaction(game.resolve_interaction(),"exit")
	_check(game.car.exit_pending and not game.car.on_foot,"Request waits for braking")
	book.now_ms = 2600
	game.car.speed = 0.0
	game._physics_process(1.0/60)
	_check(game.car.on_foot and not game.car.exit_pending,"Exit completed after braking")
	book.observe(game)
	game.car.on_foot = false
	_sample(game,3,-150,8)
	_sample(game,4,-40,8)
	trip.prival_act.cargo = true
	trip.destination = 1
	_sample(game,5,-45,8)
	_sample(game,10,-100,8)
	game.page = "menu"
	_sample(game,12,-160,0)
	_sample(game,21,-160,0)
	game.page = ""
	_sample(game,23,-185,5)
	_sample(game,24,-186,0)
	_sample(game,26,-187,0)
	_sample(game,28,-197,5)
	var first := "station:107:0/1"
	_sample(game,130,-2500,0,first)
	_sample(game,133,-2500,0,first)
	_sample(game,134,-2508,2)
	_sample(game,135,-2510,0)
	_sample(game,140,-2510,0)
	_sample(game,144,-2550,7)
	var site := "station:107:0/2"
	game.world.graph.legacy_stations["0/2"] = true
	_sample(game,270,-5000,0,site)
	_sample(game,273,-5000,0,site)
	_sample(game,274,-5000,0,site)
	for id in ["fireside/sit","road/talk","photo","trail/wash","trail/make_part","kit/start/PrivateName"]:
		book.action(id,site)
	book.record("PrivateName","PrivateName:17")
	book.record("field","PrivateName:17")
	trip.route_task = {"target":"rest:PrivateName","kind":"photo","meters":2100,"done":10,"next":{"meters":2600}}
	_sample(game,280,-5000,0,site)
	_sample(game,315,-6000,9)
	_sample(game,400,-7000,0,trip.route_task.target)
	_sample(game,404,-7000,0,trip.route_task.target)
	trip.route_task = {"target":"camp:PrivateName","kind":"parcel","meters":2600,"done":10}
	_sample(game,405,-7000,0,"rest:PrivateName")
	trip.route_task = {"done":11}
	_sample(game,590,-9600,0,"camp:PrivateName")
	trip.route_task = {"target":"station:107:0/2","kind":"ride","meters":3000,"done":11}
	_sample(game,600,-9600,0,"camp:PrivateName")
	trip.route_task = {"done":11}
	_sample(game,630,-9600,0,"camp:PrivateName")
	var rows := _check_log(book,["start/","field/","use/","exit_request/","exit/","depart/","stop/station","stop/station",
		"view/station","sit/station","talk/station","photo/station","wash/station","craft/station","cook/station","field/",
		"task_start/station","stop/rest","photo/rest","task_leg/rest","task_done/camp","task_start/camp","task_cancel/camp"])
	if rows.size()==24:
		_check(rows[3][3]=="brake" and rows[4][0]=="2.60" and rows[4][6]=="1.60","Measure request and actual exit separately")
		_check(rows[5][3]=="prival" and rows[5][0]=="10.00","Ignore the local errand before departure")
		_check(rows[6][3]=="story" and rows[7][3]=="candidate" and rows[7][6]=="3.00","Separate compulsory and possible voluntary stops")
		_check(rows[16][4]=="11" and rows[16][5]=="4700" and rows[17][3]=="task","Distance across both legs and task stop")
		_check(rows[19][6]=="125.00" and rows[20][6]=="310.00" and rows[22][6]=="30.00","One timer per assignment")
	trip.route_task = {"target":"station:107:0/9","kind":"ride","meters":3000,"done":11}
	book.begin()
	_sample(game,635,-9600,0)
	trip.route_task = {"done":12}
	_sample(game,650,-9600,0)
	rows = _check_log(book,["start/","task_resume/","task_done/"])
	if rows.size()==4: _check(rows[2][6].is_empty(),"No invented duration after loading an old slot")
	game.disconnect_game("")

func _test() -> void:
	var game := TestHost.new()
	game.name = "Roadward"
	var journey := TestJourney.new()
	game.journey = journey
	root.add_child(game)
	game.settings.set_value("player","vehicle_id","van")
	game.start_host()
	_check(game.host_active and game.playing,"Host did not start")
	var seed_value := journey.route_seed
	journey.inventory.add("cap")
	var trip_id := journey.inventory.trip_id
	var seat := SeatKeys.issue()
	var keys := SeatKeys.new()
	keys.path = journey.slot + ".cfg"
	_check(keys.remember(trip_id,seat) and journey.inventory.register_passenger(seat),"Record seat for this trip")
	journey.inventory.with_passenger(seat,journey.inventory.add.bind("jacket",1,"worn"))
	_check(journey.inventory.move(journey.inventory.first("water"),"pack"),"Driver claims starter water")
	game.playtest.action("life_feeder","camp:21")
	game.playtest.action("life_bowl","camp:21")
	game.playtest.action("kit/start/meals","camp:21")
	game.playtest.action("kit/wash","station:4")
	_check_log(game.playtest,["start/","craft/camp","cook/camp","wash/station"])
	game.finish_trip()
	_check(journey.writes == [game.COOP_SAVE] and not game.playing,"Host save slot")
	journey.new_game(false)
	_check(journey.inventory.first("cap")==null,"Fixture still has a cap")
	game._resume_lan()
	_check(game.host_active and game.playing and journey.reads == [game.COOP_SAVE],"Resume slot")
	_check(journey.route_seed==seed_value and journey.vehicle_id=="van" and journey.inventory.first("cap")!=null,"Restored state")
	var reconnect := SeatKeys.new()
	reconnect.path = keys.path
	var saved_seat := reconnect.read(journey.inventory.trip_id)
	_check(saved_seat == seat and journey.inventory.passenger_outfit(saved_seat).has("torso"),"Reconnect to passenger inventory after host resume")
	_check(journey.inventory.first("water").place == "pack" and journey.inventory.amount("water")==3,"Resume without moving or duplicating supplies")
	_check(reconnect.read(SeatKeys.issue()).is_empty(),"Keep other trips separate")
	_check_log(game.playtest,["start/"])
	game.disconnect_game("")
	game.passenger = true
	_check(not game._save() and journey.writes.size()==1,"Passenger wrote a save")
	_protocol(game)
	game.free()
	for suffix in ["",".bak",".tmp",".cfg"]:
		if FileAccess.file_exists(journey.slot+suffix): DirAccess.remove_absolute(journey.slot+suffix)
	await process_frame
	if not failed: print("PASS host resume, separate slot, passenger save guard, playtest CSV")
	quit(1 if failed else 0)
