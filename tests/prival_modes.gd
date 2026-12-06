extends "res://tests/camp_drive.gd"

func scenario() -> void:
	game.start_trip(true)
	require(game.journey.endless and game.journey.prival_act.is_empty() and not is_instance_valid(game.town),"Endless road remains independent")
	var slot: String = game.journey.slot
	require(DirAccess.copy_absolute(ProjectSettings.globalize_path("res://tests/fixtures/prival_legacy_branch.json"),ProjectSettings.globalize_path(slot))==OK,"Install old slot")
	game.restore_trip()
	var j = game.journey
	print("restored seed=",j.route_seed," edge=",car._edge_id," chapter=",j.chapter," restedness=",j.restedness," trunk=",j.trunk_fuel," position=",car.global_position)
	require(car._edge_id=="shelter/8" and j.chapter==2 and j.destination==6 and j.trunk_fuel==18 and j.restedness==47,"Recover old journey with cargo and fatigue")
	require(j.prival_act.is_empty() and not is_instance_valid(game.town) and not game.world.prival_enabled,"No new act in resumed trip")
	press_e()
	require(car.on_foot,"Normal E after restore")
	game.show_page("field")
	require(game.page=="field" and game.field_tab=="backpack","Backpack after restore")
