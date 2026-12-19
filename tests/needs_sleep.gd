extends SceneTree

const Journey = preload("res://scripts/journey/journey.gd")
const Profiles = preload("res://scripts/journey/sleep_profiles.gd")
var failed := false
var slot := "user://roadward_sleep_%d.json" % OS.get_process_id()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true

func fixture():
	var trip = Journey.new()
	trip.route_seed = 107
	trip.hour = 22.0
	trip.observer_xz = Vector2(15,16)
	trip.restedness = 20
	trip.energy = 20
	trip.satiety = 80
	trip.hydration = 80
	return trip

func _cabin_comfort() -> void:
	for vehicle in ["wagon","van"]:
		var trip = fixture()
		trip.vehicle_id = vehicle
		var bag = trip.inventory
		var place := "car" if vehicle=="wagon" else "van"
		var empty: Dictionary = trip.sleep_preview(place)
		var outside: Dictionary = trip.sleep_preview("tent")
		check(bag.add("can_metal_20",1,"cabin"),"Load empty can")
		var can = bag.can_at("cabin")
		var loaded: Dictionary = trip.sleep_preview(place)
		var expected := 1.0/3 if vehicle=="wagon" else 1.0/9
		check(is_equal_approx(bag.cabin_fill(),expected),"Capacity from "+vehicle)
		check(is_equal_approx(empty.quality-loaded.quality,.15*expected),"Space affects quality "+vehicle)
		check("мешает спать" in loaded.summary and not "бензином" in loaded.summary,"Explain occupied space")
		check(trip.sleep_preview("tent").quality==outside.quality,"Cabin cargo does not affect a tent")
		can.liters = 4
		var fumes: Dictionary = trip.sleep_preview(place)
		check(fumes.quality<loaded.quality and "бензином" in fumes.summary,"Fuel smell adds discomfort")
		check(bag.move(can,"cabin",true) and not trip.sleep_commit(fumes.id),"Changed load invalidates preview")
		check(trip.sleep_preview(place).quality==loaded.quality,"Strapping prevents smell without freeing space")
		check(bag.move(can,"trunk") and bag.add("food",3,"cabinet"),"Stow cargo")
		check(trip.sleep_preview(place).quality==empty.quality,"Stored cargo frees the cabin")
	var trip = fixture()
	var before: Dictionary = trip.sleep_preview("car",true)
	check(trip.inventory.add("can_metal_20",3,"cabin"),"Fill all cabin cells")
	var full: Dictionary = trip.sleep_preview("car",true)
	check(is_equal_approx(before.quality-full.quality,.15) and "100%" in full.summary,"Full cabin penalty")
	check(trip.sleep_commit(full.id) and trip.restedness==full.after,"Rest until refreshed uses the preview")

func _initialize() -> void:
	_cabin_comfort()
	var previous := 0.0
	print("seed=107 at x=15 z=16, 22:00, satiety=80 hydration=80 restedness=20 energy=20, no pet or music")
	print("place,hours,temperature_c,before,after,stamina_after,satiety_after,hydration_after,wake_hour")
	for place in ["ground","chair","car","tent","van","camper","bed"]:
		var trip = fixture()
		var climate: Dictionary = trip.local_conditions()
		var offer: Dictionary = trip.sleep_preview(place)
		var day: int = trip.game_day()
		var clock: float = trip.absolute_minutes()
		check(trip.elapsed == 0 and trip.restedness == 20, "Preview leaves trip unchanged")
		check(trip.sleep_commit(offer.id) and not trip.sleep_commit(offer.id), "Commit once")
		check(trip.restedness == offer.after and trip.restedness >= previous, "Ordered recovery " + place)
		check(trip.game_day() == day + 1 and is_equal_approx(trip.absolute_minutes(), clock + offer.hours * 60), "Shared clock crosses midnight")
		check(trip.local_conditions().front_position != climate.front_position, "Weather advances")
		check(trip.satiety < 80 and trip.hydration < 80 and trip.food == 3 and trip.water == 3, "Sleeping does not consume packed supplies")
		if place == "van": check(trip.good_sleep_until > trip.elapsed, "Van mood bonus")
		previous = trip.restedness
		print("%s,%.2f,%.2f,20,%.2f,%.2f,%.2f,%.2f,%.2f" % [place,offer.hours,
			climate.temperature_c,trip.restedness,trip.energy,trip.satiety,trip.hydration,trip.hour])
	var trip = fixture()
	var baseline: Dictionary = trip.sleep_preview("car")
	trip.pet = "Рыжик"
	var company: Dictionary = trip.sleep_preview("car")
	check(company.gain > baseline.gain and not trip.sleep_commit(baseline.id), "Pet and superseded offer")
	trip.satiety = 0
	check(not trip.sleep_commit(company.id) and trip.elapsed == 0.0, "Invalidate stale meal estimate")
	trip.music = "радио"
	check(trip.sleep_preview("car").gain < company.gain, "Hunger and noise")
	var quiet := {"temperature_c":19.0,"wind":0.0,"precipitation":0.0}
	var mild := Profiles.estimate("ground",quiet,22,80,20,false,false)
	check(Profiles.estimate("ground",quiet,12,80,20,false,false).gain < mild.gain, "Bright daylight")
	quiet.temperature_c = -14
	check(Profiles.estimate("ground",quiet,22,80,20,false,false).gain < mild.gain, "Cold ground")
	var cancelled: Dictionary = trip.sleep_preview("bed")
	trip.sleep_cancel()
	check(not trip.sleep_commit(cancelled.id) and trip.elapsed == 0.0, "Cancelled sleep")
	var restored = Journey.new()
	trip.music = ""
	var unslept: Dictionary = trip.sleep_preview("tent")
	check(trip.save_game(slot) and restored.load_game(slot), "Save during preview")
	check(not restored.sleep_commit(unslept.id) and restored.elapsed == 0.0, "Loading cancels preview")
	var offer: Dictionary = restored.sleep_preview("tent")
	check(restored.sleep_commit(offer.id) and restored.save_game(slot), "Confirmed sleep saved")
	check(trip.load_game(slot) and trip.elapsed == offer.hours and is_equal_approx(trip.restedness, offer.after)
		and not trip.sleep_commit(unslept.id), "No replay after reload")
	check(trip.load_game("res://tests/fixtures/journey_v020.json"), "Load legacy energy")
	check(trip.restedness == trip.energy and trip.satiety == 80 and trip.prival_act.is_empty()
		and trip.hydration == 95.975 and trip.segment_id == "camp", "Migrate old needs without changing trip")
	trip.new_game(true)
	check(trip.restedness == 85 and trip.energy == 85 and trip.prival_act.is_empty(), "Fresh endless trip")
	var before: Dictionary = trip.needs_snapshot()
	trip.walked(250,true)
	check(trip.satiety < before.satiety and trip.hydration < before.hydration and trip.food == 3, "Walking cost")
	trip.travel(1000)
	check(trip.restedness < before.restedness and trip.water == 3, "Driving cost")
	var cap := 1.0
	for value in [32,24,16,8,0]:
		trip.satiety = value
		check(trip.walk_factor() < cap and trip.accuracy_factor() > 0.65 and trip.stamina_factor() >= 0.5,
			"Continuous reductions without lockout")
		cap = trip.walk_factor()
	var fatigue: float = trip.restedness
	trip.meals = 1
	trip.act("eat")
	check(trip.satiety == 45 and trip.meals == 0 and trip.restedness == fatigue, "Food restores satiety independently of sleep")
	trip.hydration = 10
	trip.act("drink")
	check(trip.hydration == 60 and trip.water == 2, "Drink restores hydration")
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(slot + suffix): DirAccess.remove_absolute(slot + suffix)
	print("Needs and sleep ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
