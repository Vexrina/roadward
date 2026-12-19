extends SceneTree

const Game := preload("res://scenes/main.tscn")
const SeatKeys := preload("res://scripts/network/seat_keys.gd")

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

func _check_log(logbook, expected: Array) -> void:
	if "--playtest" not in OS.get_cmdline_user_args():
		_check(logbook._log == null, "Unexpected telemetry")
		return
	if logbook._log == null:
		_check(false,"Missing playtest CSV")
		return
	var path: String = logbook._log.get_path()
	logbook._log = null
	var file := FileAccess.open(path,FileAccess.READ)
	_check(file.get_csv_line() == PackedStringArray(["elapsed_seconds","event","stop_type"]), "CSV header")
	var elapsed := 0.0
	for entry: String in expected:
		var row := file.get_csv_line()
		_check(row.size()==3 and row[0].to_float()>=elapsed and row[1]+"/"+row[2]==entry, "Expected "+entry)
		if row.size()==3: elapsed = row[0].to_float()
	_check(file.get_position()==file.get_length(),"Unexpected event")
	file.close()
	DirAccess.remove_absolute(path)

func _test() -> void:
	var game := Game.instantiate()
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
	game.free()
	for suffix in ["",".bak",".tmp",".cfg"]:
		if FileAccess.file_exists(journey.slot+suffix): DirAccess.remove_absolute(journey.slot+suffix)
	await process_frame
	if not failed: print("PASS host resume, separate slot, passenger save guard, playtest CSV")
	quit(1 if failed else 0)
