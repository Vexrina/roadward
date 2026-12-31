extends SceneTree

class TestJourney extends "res://scripts/journey/journey.gd":
	func save_game(_path: String = PERSIST_PATH, _background := false) -> bool:
		return true

const MINIMUMS := {"items":101,"events":41,"regions":10,"fauna":9,"recipes":25,"stories":10}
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
		_check(Engine.has_singleton("Steam") and ClassDB.class_exists("SteamMultiplayerPeer"),"GodotSteam extension")
		game.show_page("network")
		_check(game.page=="network" and is_instance_valid(game.address),"Steam lobby menu")
		game.show_page("lan")
		_check(game.page=="lan" and is_instance_valid(game.address),"Direct connection menu")
	var models: Dictionary = game.Vehicle.Config.available()
	_check(models.has("wagon") and models.has("van"),"Missing vehicle")
	var wagon = load("res://scripts/vehicle/wagon.tres")
	_check(wagon != null and wagon.body_model is PackedScene,"Packed touring wagon")
	if wagon and wagon.body_model:
		var model = wagon.body_model.instantiate()
		for part in ["PaintFrame","Steering/TrimSteering","Wheel0/TrimWheel0","Hood/Latch","Door3/WindowDoor3","Tailgate/Lift"]:
			_check(model.has_node("Frame/"+part),"Missing wagon part "+part)
		_check(model.has_node("Frame/Cluster/TrimCluster") and model.has_node("Frame/Cluster/Signals"),"Packed instrument housing")
		for gauge in ["Speed","Rpm","Fuel","Oil","Temperature","Pressure"]:
			var dial := "Frame/Cluster/Gauge%s/"%gauge
			_check(model.has_node(dial+"DialGauge"+gauge) and model.has_node(dial+"Needle%s/DialNeedle%s"%[gauge,gauge]),"Packed gauge "+gauge)
		for part in ["TrimStereo","Display/DialDisplay","Power/DialPower","Tuner/DialTuner","Previous/DialPrevious",
				"MediaTray/DialMediaTray","MediaTray/CompactDisc/TrimCompactDisc","MediaTray/Cassette/TrimCassette"]:
			_check(model.has_node("Frame/Stereo/"+part),"Packed stereo part "+part)
		model.free()
	for kind in ["pole","pine","bush","scrub"]:
		var packed = load("res://assets/roadside/"+kind+".glb")
		_check(packed is PackedScene,"Packed roadside model "+kind)
		if packed:
			var asset = packed.instantiate()
			_check(asset.has_node("Model") and asset.get_node("Model").mesh!=null,"Roadside mesh "+kind)
			if kind=="pole": _check(asset.has_node("Wire_L") and asset.has_node("Wire_R"),"Wire anchors")
			asset.free()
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
	var bank = load("res://scripts/audio/sound_bank.gd")
	bank.prepare()
	var impact = bank.sounds.get("body_thump")
	_check(impact is AudioStreamWAV and impact.get_length()>.3,"Wildlife contact sound")
	_check(game.world.has_signal("wildlife_hit") and game.car.has_method("wildlife_impact"),"Wildlife contact")
	var catalog = load("res://scripts/station/loot_catalog.gd")
	for id in ["board","boots","coffee","herbs","stove","fish_toast","honey_toast","muesli","sandwich","trail_mix"]:
		var definition = catalog.definition(id)
		_check(definition and definition.scene,"Packed item "+id)
		if not definition or not definition.scene: continue
		var prop: Node = definition.scene.instantiate()
		root.add_child(prop)
		_check(prop.model_id==id and prop.get_child_count()>4,"Dedicated model "+id)
		prop.free()
	_check(load("res://assets/music/camp_guitar.ogg") is AudioStreamOggVorbis,"Lay-by guitar")
	print("Packed network protocol ",game.Session.PROTOCOL)
	var duration := 0.0
	for i in catalog.RECORDS.size():
		var album = load("res://assets/music/album_%02d.tres"%i)
		_check(album and album.tracks.size()>=3 and album.tracks.size()<=5,"Disc "+str(i))
		if i not in [24,25] or not album: continue
		_check(album.tracks.size()==5 and album.titles.size()==5,"Named tracks on "+str(i))
		for track: AudioStream in album.tracks:
			_check(track and track.get_length()>60,"Playable recording on "+str(i))
			if track: duration += track.get_length()
	_check(duration>2700 and duration<3000,"Ten complete recordings")
	print("Recordings ",duration," seconds")
	game.show_page("audio")
	for channel in ["Master","Music","Ambience","SFX"]:
		_check(game.body.get_node_or_null(channel) is HSlider,"Audio slider "+channel)
	game.show_page("voice")
	_check(game.body.get_node_or_null("VoiceVolume") is HSlider and not game.voice.source.active,"Independent voice controls with inactive capture")
	var codec = load("res://scripts/audio/voice_codec.gd")
	var silence := PackedFloat32Array()
	silence.resize(320)
	var voice_packet: PackedByteArray = codec.encode(silence)
	_check(voice_packet.size()==164 and codec.decode(voice_packet).size()==320,"Voice frame")
	var book = load("res://scripts/story/lantern_book.gd")
	_check(book.SIGNALS.size()==6 and book.ENDINGS.size()==3,"Six northern posts and three endings")
	_check(game.tr("ITEM_CAMP_ROAST")=="Походное жаркое","Two-station recipe")
	game.show_page("player")
	_check(is_instance_valid(game.player_editor) and game.player_editor.visible,"Driver editor")
	game.start_trip(false)
	game.show_page("stereo")
	_check(game.stereo.selector.item_count>=2 and game.stereo.lines.get_child_count()==5,"CD and cassette in campaign")
	game.show_page("inventory")
	game.field_menu.select_tab("clothing")
	await process_frame
	_check(game.page=="field" and game.journey.route_seed==107 and is_instance_valid(game.town),"Campaign and equipment menu")
	game.free()
	await process_frame
	if not failed: print("PASS packed resources and campaign ",ProjectSettings.get_setting("application/config/version"))
	quit(1 if failed else 0)
