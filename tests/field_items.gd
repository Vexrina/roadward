extends SceneTree

const Journey := preload("res://scripts/journey/journey.gd")
const CabinItems := preload("res://scripts/journey/cabin_items.gd")

class Car extends Node3D:
	var on_foot := false
	var cockpit := true

var failed := false

func check(condition: bool, label: String) -> void:
	if not condition:
		push_error(label)
		failed = true

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var journey := Journey.new()
	journey.new_game(false)
	check(not journey.field_access("map") and not journey.field_access("journal"),"New trip starts without field equipment")
	check(not journey.perform_field_action("dashboard","take_paper_map"),"Wrong acquisition context rejected")
	check(journey.perform_field_action("noticeboard","take_paper_map") and journey.field_access("map"),"Paper map acquired")
	check(journey.perform_field_action("noticeboard","take_notebook") and journey.field_access("journal"),"Notebook acquired")
	check(not journey.perform_field_action("noticeboard","take_notebook"),"Repeated pickup rejected")
	journey.coins = 5
	check(not journey.perform_field_action("counter","buy_navigator"),"Insufficient funds rejected")
	journey.coins = 6
	check(journey.perform_field_action("counter","buy_navigator") and journey.coins == 0,"Navigator purchased")
	check(journey.field_pack_slots() == 3 and not journey.field_actions("navigator").has("nav_course"),"Unmounted navigator occupies a slot")
	journey.record_explored_edge("approach")
	journey.record_explored_edge("camp")
	journey.camp_stories["camp:107:0"] = 1
	journey.chapter = 1
	journey.record_stop_visit("lookout:107:8")
	var entry := journey.journal_text()
	check(entry.contains(journey.MEMORIES[0]) and entry.contains("Метеопост · визитов: 1"),"Diary includes travel memories and signed stops")
	check(journey.perform_field_action("dashboard","mount_navigator"),"Mounted navigator")
	check(journey.perform_field_action("dashboard","shelve_notebook") and not journey.field_access("journal"),"Shelved notebook closes TAB journal")
	check(journey.field_pack_slots() == 1 and not journey.field_pack_text().contains("блокнот"),"Mount and shelf release slots")
	for id in ["nav_junctions","nav_course","nav_marks"]:
		check(journey.perform_field_action("navigator",id) and journey.navigator_mode == id.trim_prefix("nav_"),"Navigator mode " + id)
	var slot := "user://roadward_field_items_%d.json" % OS.get_process_id()
	if not journey.save_game(slot):
		push_error("Cannot write test slot")
		quit(1)
		return
	var loaded := Journey.new()
	check(loaded.load_game(slot) and loaded.field_snapshot() == journey.field_snapshot(),"Item locations, mode and explored roads survive reload")
	check(loaded.perform_field_action("dashboard","open_notebook") and loaded.journal_text() == entry and int(loaded.camp_stories.get("camp:107:0",-1)) == 1,"Read trip entries on shelf after reload")
	check(loaded.perform_field_action("dashboard","open_navigator"),"Use mounted navigator after reload")
	var passenger := Journey.new()
	check(passenger.apply_field_snapshot(loaded.field_snapshot()) and passenger.field_actions("dashboard") == loaded.field_actions("dashboard"),"Passenger snapshot includes usable equipment")
	var bad := passenger.field_snapshot()
	bad.notebook_location = "shelf2"
	check(not passenger.apply_field_snapshot(bad) and passenger.notebook_location == "shelf","Malformed snapshot cannot partially mutate state")
	var car := Car.new()
	root.add_child(car)
	var visuals := CabinItems.new()
	car.add_child(visuals)
	visuals.sync(car, loaded)
	var camera := Camera3D.new()
	car.add_child(camera)
	camera.position = Vector3(-0.43,1.53,0.12)
	camera.look_at(visuals.notebook.global_position)
	check(visuals.aimed_action(camera) == "open_notebook","Look at notebook on shelf")
	camera.look_at(visuals.navigator.global_position)
	check(visuals.aimed_action(camera) == "open_navigator","Look at mounted navigator")
	check(loaded.perform_field_action("dashboard","pack_notebook") and loaded.field_access("journal") and loaded.journal_text() == entry,"Return same entries to backpack")
	visuals.sync(car, loaded)
	camera.look_at(visuals.notebook.global_position)
	check(visuals.aimed_action(camera).is_empty(),"No invisible target after packing notebook")
	var legacy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(slot))
	legacy.erase("field_kit")
	legacy.stop_visits = {"lookout:107:8":1}
	var file := FileAccess.open(slot,FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	check(loaded.load_game(slot) and loaded.field_access("map") and loaded.field_access("journal") and loaded.explored_edges.has("shelter/8") and loaded.journal_text() == entry,"Legacy trip preserves access and visited roads")
	car.free()
	DirAccess.remove_absolute(slot)
	print("Field items: ", "FAILED" if failed else "PASS")
	quit(1 if failed else 0)
