extends SceneTree

class TestJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH, _background := false) -> bool:
		return true

const MINIMUMS := {"items":99,"events":41,"regions":10,"fauna":9,"recipes":24,"stories":10}
var failed := false

func _init() -> void:
	call_deferred("_test")

func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true

func _test() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	game.journey = TestJourney.new()
	root.add_child(game)
	await process_frame
	if "--steam-test" in OS.get_cmdline_user_args():
		_check(OS.has_feature("closed_test"),"Missing Steam test build feature")
		_check(ProjectSettings.get_setting("roadward/steam/app_id")==480,"Steam test AppID")
		game.show_page("network")
		_check(game.page=="network" and is_instance_valid(game.address),"Steam lobby menu")
		game.show_page("lan")
		_check(game.page=="lan" and is_instance_valid(game.address),"Direct connection menu")
	var models: Dictionary = game.Vehicle.Config.available()
	_check(models.has("wagon") and models.has("van"),"Missing vehicle")
	var kitchen = load("res://scripts/items/kitchen.gd")
	_check(kitchen.recipes().size()>=MINIMUMS.recipes, "Recipe registry")
	TranslationServer.set_locale("ru")
	_check(game.tr("ITEM_BICYCLE")=="Дорожный велосипед","Bicycle translation")
	_check(game.tr("ITEM_CAP")=="Кепка машиниста","Russian catalogue")
	for directory: String in MINIMUMS:
		var path := "res://data/"+directory+"/"
		var count := 0
		for filename in ResourceLoader.list_directory(path):
			if filename.ends_with(".tres") and load(path+filename): count+=1
		print(directory," ",count)
		_check(count>=MINIMUMS[directory],"Packed "+directory)
	_check(game.tr("ITEM_EMPTY_THERMOS")=="Пустой термос","Thermos translation")
	var plan = load("res://scripts/station/stop_plan.gd")
	for kind in plan.RESIDENTS:
		var stop: Dictionary = plan.generate("station:107:1/1",kind,"highway",0,.5,false)
		_check(not stop.story.is_empty(),"Packed story for "+kind)
	var effects := 0
	for filename in ResourceLoader.list_directory("res://assets/sounds/"):
		if filename.ends_with(".ogg") and load("res://assets/sounds/"+filename): effects += 1
	_check(effects>=64,"Packed sound effects")
	print("effects ",effects)
	for i in 24:
		var album = load("res://assets/music/album_%02d.tres"%i)
		_check(album and album.tracks.size()>=3 and album.tracks.size()<=5,"Disc "+str(i))
	game.show_page("player")
	game.start_trip(false)
	game.show_page("inventory")
	game.field_menu.select_tab("clothing")
	await process_frame
	_check(game.page=="field" and game.journey.route_seed==107 and is_instance_valid(game.town),"Campaign and equipment menu")
	game.free()
	await process_frame
	if not failed: print("PASS packed resources and campaign ",ProjectSettings.get_setting("application/config/version"))
	quit(1 if failed else 0)
