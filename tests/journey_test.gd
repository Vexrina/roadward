extends SceneTree

const Journey := preload("res://scripts/journey/journey.gd")
var save_path := "user://roadward_journey_test_%d.json" % OS.get_process_id()
var failures: Array[String] = []

func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		push_error(label)

func _initialize() -> void:
	var j := Journey.new()
	j.new_game(false)
	check(j.at_stop() and j.travel(-40.0) == 0.0, "Start and reverse bounds")
	check(j.travel(INF) == 0.0, "Reject infinite motion")
	j.act("explore")
	check(j.records.size() == 1 and not j.actions().has("explore"), "Persistent discovery")
	j.act("music")
	check(j.music == j.records[0], "Disc selection")
	j.act("music")
	check(j.music.is_empty(), "Disc player off")
	j.act("workshop")
	var before := j.scrap
	j.act("craft")
	check(j.parts == 2 and j.scrap == before - 1, "Workbench recipe")
	j.act("garden")
	j.act("rest")
	check(not j.actions().has("harvest"), "Crop maturity")
	j.act("rest")
	j.act("harvest")
	check(j.garden and not j.actions().has("harvest"), "Harvest cooldown")
	j.act("talk")
	for i in range(5):
		check(j.destination == i + 1, "Quest destination %d" % i)
		j.travel(j.STOP)
		j.act("explore")
		if i == 0:
			j.act("adopt")
			check(not j.pet.is_empty(), "Pet adoption")
			j.act("camp")
		if i == 2:
			j.act("deliver")
			check(j.chapter == i, "Photo requirement")
		j.act("photo")
		j.act("cook")
		j.act("deliver")
		check(j.chapter == i + 1, "Story delivery %d" % i)
		if i < 4:
			j.act("talk")
	j.act("arrive")
	check(j.endless and j.arrived and not j.actions().has("arrive"), "Continue after finale")
	j.act("badge")
	check(j.tokens == 4 and j.collection_text("badges").contains("Световой меч"), "Token exchange and display")
	check(j.collection_text("memories").contains("Позывной") and j.collection_text("records").contains("Степь"), "Memory and CD lists")
	j.act("take_parcel")
	j.travel(2 * j.STOP)
	j.act("drop_parcel")
	check(j.parcel_destination == -1 and j.tokens == 5 and not j.actions().has("take_parcel"), "Endless mail delivery")
	j.act("branch")
	check(j.route == 1 and not j.actions().has("branch"), "Fork selection")
	j.act("wash")
	j.act("paint")
	j.act("service")
	check(j.dirt == 0.0 and j.paint_index == 1 and j.oil == 100.0 and j.tires == 100.0, "Vehicle upkeep")
	var before_drive := j.distance
	var used := j.travel(j.remaining_range() + 100.0)
	check(j.fuel < 0.01 and is_equal_approx(j.distance, before_drive + used), "Distance limited by fuel")
	check(is_zero_approx(j.travel(4.0)), "Stalled car")
	j.act("rescue")
	check(j.distance == j.camp_distance and j.fuel >= 50.0 and j.chapter == 5, "Safe return")
	check(j.save_game(save_path), "First save")
	j.travel(20)
	check(j.save_game(save_path), "Second save")
	j.travel(20)
	check(j.save_game(save_path), "Third save")
	var restored := Journey.new()
	check(restored.load_game(save_path), "Load current save")
	check(restored.distance == j.distance and restored.records == j.records and restored.chapter == j.chapter, "Progress round trip")
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	check(f != null, "Writable user save directory")
	if f != null:
		f.store_string("{}")
		f.close()
		check(restored.load_game(save_path) and restored.distance == j.distance - 20, "Load previous good save")
		var legacy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(save_path + ".bak"))
		for key in Journey.NEW_FIELDS + Journey.ACTIVITY_FIELDS:
			legacy.erase(key)
		for key in Journey.CARGO_FIELDS + Journey.ROUTE_FIELDS:
			legacy.erase(key)
		f = FileAccess.open(save_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(legacy))
		f.close()
		restored.interior_level = 3
		check(restored.load_game(save_path) and restored.interior_level == 0, "Early prototype save migration")
		check(restored.route_seed == 107 and restored.segment_id == "main" and restored.car_x == 0 and restored.camp_stories.is_empty(), "Pre-graph save resumes on the original road")
	remove_test_save()
	j.new_game(true)
	check(j.endless and j.chapter == 0 and j.records.is_empty() and not j.actions().has("talk"), "Independent new journey")
	check(j.collection_pages("photos") == 1 and j.collection_text("photos") == "Пока нет записей.", "Empty collection")
	j.act("buy_part")
	check(j.coins == 7 and j.parts == 2, "Garage trade")
	j.coins = 20
	j.scrap = 8
	for _level in range(3):
		j.act("interior")
	check(j.interior_level == 3 and j.coins == 8 and j.scrap == 2 and not j.actions().has("interior"), "Three interior installations")
	j.act("tea")
	check(j.energy == 100.0 and j.water == 2, "Mint tea from dashboard plant")
	for i in range(8):
		j.act("photo")
		j.travel(j.STOP)
	check(j.collection_pages("photos") == 2 and j.collection_text("photos", 1).split("\n").size() == 2 and j.collection_text("photos", 99).contains("№7"), "Bounded photo album pages")
	test_roadside()
	var serviced := Journey.new()
	serviced.parts = 1
	serviced.act("tires_winter")
	check(serviced.parts==0 and serviced.tire_type=="winter","Fit winter tires")
	check(serviced.save_game(save_path),"Save installed tires")
	var loaded := Journey.new()
	check(loaded.load_game(save_path) and loaded.tire_type=="winter","Restore installed tires")
	remove_test_save()
	j.distance = j.STOP
	j.camp_distance = j.STOP
	for edge: String in ["camp", "road/2", "shelter/8"]:
		j.route_pose = {"edge_id": edge}
		check(not j.at_stop() and not j._at_camp() and not j.actions().has("explore"),
			"Side road at same Z cannot access highway stop or player camp")
	j.route_pose = {"edge_id": "trunk/2"}
	check(j.at_stop() and j._at_camp(), "Highway stop economy remains accessible")
	print("Journey checks: ", failures.size(), " failed")
	quit(0 if failures.is_empty() else 1)

func wait_for_weather(j: Journey, label: String) -> void:
	for i in 14400:
		if j.local_conditions().weather == label: return
		j._advance_clock(5.0 / 60.0)
	check(false, "Fixture never reached " + label)

func test_roadside() -> void:
	var j := Journey.new()
	j.travel(j.STOP)
	check(j.event_kind() == "barter" and not j.actions().has("barter"), "Trader requires a meal")
	j.act("cook")
	var fuel_before := j.fuel
	j.act("barter")
	check(j.fuel == minf(100.0, fuel_before + 25.0) and j.meals == 0 and j.event_hint().is_empty(), "Barter resolved exactly once")
	j.travel(j.STOP)
	var water_before := j.water
	wait_for_weather(j,"Дождь")
	var before := j.elapsed
	check(j.event_kind() == "weather" and j.speed_factor() < 1 and j.journal_text().contains("Дождь"), "Weather slows approach with journal hint")
	j.act("shelter")
	check(j.water == water_before + 1 and j.elapsed == before + 0.5 and j.speed_factor() == 1, "Rain shelter refills water and clears hazard")
	j.travel(j.STOP)
	j.act("cast_fishing")
	check(j.journal_text().contains("круги"), "Fishing depth sign")
	j.act("reel_deep")
	check(j.actions().has("cast_fishing"), "Retry wrong lure depth")
	j.act("cast_fishing")
	check(j.save_game(save_path), "Save during fishing")
	var restored := Journey.new()
	check(restored.load_game(save_path) and restored.actions().has("reel_surface"), "Resume fishing")
	var food_before := restored.food
	restored.act("reel_surface")
	check(restored.food == food_before + 2 and not restored.actions().has("cast_fishing"), "Fish once per spot")
	restored.travel(-restored.STOP)
	check(restored.event_kind().is_empty(), "Resolved weather persisted")
	j.travel(j.STOP)
	wait_for_weather(j,"Ясно")
	check(j.fishing_spot.is_empty() and j.event_kind() == "breakdown", "Leaving fishing and finding driver")
	var coins_before := j.coins
	j.act("help_driver")
	check(j.reputation == 1 and j.parts == 0 and j.coins == coins_before + 6, "Repair stranded driver")
	j.act("forage")
	check(not j.actions().has("forage") and j.gathered.has("0/4"), "One edible plant harvest per location")
	j.travel(j.STOP)
	j.act("call_driver")
	check(j.reputation == 2 and j.parts == 0 and j.event_kind().is_empty(), "Call for help without a part")
	j.travel(2 * j.STOP)
	check(j.event_kind() == "crossing" and j.speed_factor() < 1, "Animal crossing")
	before = j.elapsed
	j.act("yield_herd")
	check(j.speed_factor() == 1 and is_equal_approx(j.elapsed, before + 0.15), "Herd safely clears lane")
	j.hydration = 10
	check(j.speed_factor() < 1 and j.journal_text().contains("фляги"), "Soft dehydration")
	j.act("drink")
	check(j.hydration == 60 and j.speed_factor() == 1, "Recover with drinking water")
	remove_test_save()

func remove_test_save() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(save_path + suffix):
			DirAccess.remove_absolute(save_path + suffix)

