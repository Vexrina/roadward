extends SceneTree

const Journey := preload("res://scripts/journey/journey.gd")
const Act := preload("res://scripts/prival/prival_act.gd")
const Schedule := preload("res://scripts/prival/prival_schedule.gd")
var trip = Journey.new()
var slot := "user://prival_stage_%d.json" % OS.get_process_id()
var failures := 0
var transitions := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func snapshot() -> Array:
	# Save numbers round-trip as JSON numbers, including counters in the nested dictionary.
	return JSON.parse_string(JSON.stringify([trip.prival_act,trip.coins,trip.reputation,trip.food,trip.water,
		trip.meals,trip.pet,trip.held_fuel,trip.destination,snappedf(trip.hour,0.000001),snappedf(trip.elapsed,0.000001)]))

func step(target: String, action: String) -> void:
	var before := snapshot()
	var greeting := Act.greeting(trip,target)
	var offered := Act.options(trip,target)
	check(not greeting.is_empty(), "Missing greeting "+target)
	check(offered.has(action), "Missing action %s/%s among %s" % [target,action,offered])
	check(snapshot()==before,"Opening or dismissing a conversation changed progress")
	var response := Act.perform(trip,target,action)
	check(not response.is_empty(),"Unacknowledged "+action)
	var expected := snapshot()
	check(Act.valid_state(trip.prival_act),"Inconsistent stage "+action)
	check(trip.save_game(slot),"Save "+action)
	trip = Journey.new()
	check(trip.load_game(slot) and snapshot()==expected,"Restore "+action)
	check(Act.perform(trip,target,action).is_empty() and snapshot()==expected,"Repeated reward "+action)
	transitions += 1
	print("day ",trip.game_day()+1," ", "%02d:%02d" % [int(trip.hour), int(fmod(trip.hour,1)*60)]," ",target,"/",action," -> ",response)

func _init() -> void:
	check(Act.journal(trip).is_empty(),"Old trip must stay independent")
	trip.new_game(true)
	Act.start(trip)
	check(trip.prival_act.is_empty(),"Endless trip starts independently")
	trip.new_game(false)
	trip.route_seed = 107
	Act.start(trip)
	check(trip.field_access("journal") and trip.field_access("map"),"Letter supplies field kit")
	check(Act.options(trip,"makar").is_empty(),"Quest before opening family letter")
	step("home","letter")
	step("pet","be_friend")
	step("makar","accept_sign")
	step("workshop","prepare")
	var before_fuel: float = trip.held_fuel
	step("gas","fuel_generator")
	check(before_fuel-trip.held_fuel==5.0,"Generator uses the can")
	step("sign","repair")
	step("vera","accept_mail")
	step("post","collect")
	step("farm_mail","deliver_farm")
	step("station","deliver_station")
	check(not Act.options(trip,"vera").has("register"),"Same-day postal manifest")
	step("shop","accept_neighbor")
	step("stove","cook")
	check(trip.meals==1,"Personal serving")
	step("station","serve")
	check(not Act.perform(trip,"stove","supper").is_empty() and trip.meals==0,"Eat real food")
	check(Schedule.period(trip.hour)==2 and Act.greeting(trip,"square").contains("Нина у АЗС"),"Evening search")
	check(not Act.perform(trip,"nina","ask_beacon").is_empty(),"Hear Nina in the evening")
	check(Act.options(trip,"crate").is_empty(),"Premature crate release")
	var preview: Dictionary = trip.sleep_preview("bed")
	check(trip.sleep_commit(preview.id),"Sleep in family home")
	if not Act.options(trip,"vera").has("register"): step("post","wait_open")
	check(trip.game_day()==1,"Second game day")
	step("vera","register")
	step("nina","handover")
	step("crate","take_crate")
	var notes := Act.journal(trip)
	for clue: String in ["запечатанный ящик", Act.LABEL, Act.REQUEST, "перевал", "стоянки №1", "2,50 км"]:
		check(notes.contains(clue),"Missing departure clue "+clue)
	check(trip.coins==21 and trip.reputation==3 and trip.destination==1,"One set of rewards and legacy journey handoff")
	trip.walking_station = 2
	check(not trip.actions().has("deliver"),"A later stop cannot stamp the first manifest")
	trip.walking_station = 1
	check(trip.actions().get("deliver")=="Показать сопроводительный лист","Named first station stamp")
	var corrupted: Dictionary = trip.prival_act.duplicate()
	corrupted.mail = 0
	check(not Act.valid_state(corrupted),"Impossible handoff")
	trip.new_game(false)
	check(trip.prival_act.is_empty(),"Journey reset")
	check(trip.load_game("res://tests/fixtures/journey_v020.json"),"Import old branch")
	check(trip.prival_act.is_empty() and trip.segment_id=="camp" and trip.camp_stories.size()==1,"Legacy branch retained")
	check(Act.perform(trip,"crate","take_crate").is_empty(),"No crate for legacy slot")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(slot))
	print("Act I model transitions=",transitions," failures=",failures)
	quit(1 if failures else 0)
