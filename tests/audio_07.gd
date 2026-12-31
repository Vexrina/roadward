extends SceneTree

const Game := preload("res://scenes/main.tscn")
const Bank := preload("res://scripts/audio/sound_bank.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Preferences := preload("res://scripts/ui/preferences.gd")
var failures := 0
var path := "user://audio07-%d.cfg"%OS.get_process_id()
class TestTrip extends "res://scripts/journey/journey.gd":
	var slot := "user://audio07-%d.json"%OS.get_process_id()
	func save_game(_path: String = PERSIST_PATH,_async := false) -> bool:
		return super.save_game(slot)
	func load_game(_path: String = PERSIST_PATH) -> bool:
		return super.load_game(slot)

func _init() -> void:
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _tap_stereo(game, action: String) -> void:
	var id := "vehicle/"+action
	var marker: Node3D = game.car._vehicle_targets[id]
	game.car._camera.look_at(marker.global_position)
	var context: Dictionary = game.resolve_interaction()
	check(context.target==game.car and context.actions[0].id==id,"Stereo button before rack "+action)
	if context.actions[0].id!=id: return
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.keycode = KEY_E
	key.pressed = true
	game._input(key)
	key.pressed = false
	game._input(key)
	for i in 5: game.car._update_camera(.1,false)

func _dashboard(game) -> void:
	var car = game.car
	check(car.tune_radio(),"Start local radio")
	_tap_stereo(game,"radio")
	check(not car.vehicle_state.music.playing,"E on power pauses")
	_tap_stereo(game,"radio")
	check(car.vehicle_state.music.playing,"E on power resumes")
	_tap_stereo(game,"next_track")
	check(car._track==1 and game.page=="","E on tuner advances without opening the rack")
	_tap_stereo(game,"prev_track")
	check(car._track==0,"E on previous button goes back")
	_tap_stereo(game,"tray")
	check(car.vehicle_state.tray and not car.vehicle_state.music.playing,"E opens tray and pauses")
	_tap_stereo(game,"tray")
	check(not car.vehicle_state.tray,"E finds tray after extension")

func instance():
	var game := Game.instantiate()
	game.journey = TestTrip.new()
	game.settings_path = path
	root.add_child(game)
	game.set_physics_process(false)
	return game

func _release(game) -> void:
	# A new 3D viewport must finish its first draw before the next scene replaces it.
	if DisplayServer.get_name()!="headless":
		await process_frame
		await RenderingServer.frame_post_draw
	game.free()
	await process_frame

func _inspect(game, page: String) -> void:
	for i in 4: await process_frame
	var screen := root.get_visible_rect()
	check(screen.grow(1).encloses(game.card.get_global_rect()),page+" bounds")
	if DisplayServer.get_name()!="headless" and "--screenshots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/ui07-"+page+".png")

func _test() -> void:
	var settings := ConfigFile.new()
	settings.set_value("audio","volume",-12.0)
	settings.set_value("camera","shake",true)
	settings.set_value("keys","rw_use",KEY_W)
	settings.set_value("keys","rw_jump",KEY_E)
	settings.set_value("keys","rw_switch_camera",KEY_2)
	settings.save(path)
	var game = instance()
	check(game.car.camera_shake_enabled and is_equal_approx(AudioServer.get_bus_volume_db(0),-12.0),"Legacy volume and shake")
	check(game._binding("rw_use")=="E" and game._binding("rw_switch_camera")=="V" and game.settings.get_value("keys","rw_jump")==KEY_SPACE,"Migrate movement and belt key collisions")
	game.show_page("bindings")
	game._select_key("rw_use")
	var wrong_key := InputEventKey.new()
	wrong_key.pressed = true
	wrong_key.physical_keycode = KEY_D
	game._input(wrong_key)
	check(game._binding("rw_use")=="E" and game.remap=="rw_use","D stays bound to driving")
	game.show_page("settings")
	check(game.remap.is_empty() and game.feedback.is_empty(),"Cancel incomplete binding on leaving the menu")
	await _inspect(game,"settings")
	game.body.get_node("Controls").pressed.emit()
	game.body.get_node("Mouse").value = .1
	game.body.get_node("Stick").value = 2.4
	game.body.get_node("invert_y_car").button_pressed = true
	await _inspect(game,"controls")
	game.show_page("settings")
	game.body.get_node("Sound").pressed.emit()
	var levels := {"Master":63,"Music":24,"Ambience":75,"SFX":42}
	var current := {}
	for name: String in levels:
		var slider: HSlider = game.body.get_node(name)
		var bus := AudioServer.get_bus_index(name)
		slider.value = 0
		check(AudioServer.is_bus_mute(bus),"Mute "+name)
		slider.value = levels[name]
		current[name] = levels[name] * .01
		for other: String in current:
			var idx := AudioServer.get_bus_index(other)
			check(not AudioServer.is_bus_mute(idx) and is_equal_approx(AudioServer.get_bus_volume_linear(idx),current[other]),"Independent gain "+other)
	await _inspect(game,"audio")
	await _release(game)
	game = instance()
	check(is_equal_approx(game.car.mouse_sensitivity,.1) and is_equal_approx(game.car.stick_sensitivity,2.4) and game.car.invert_y_car and not game.car.invert_y_foot,"Separate camera settings restored")
	for name: String in current:
		check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(name)),current[name]),"Persist "+name)
	if not game.car._engine: game.car._setup_audio()
	game.audio.setup()
	check(game.car._engine.bus=="Ambience" and game.car._load_sound.bus=="Ambience" and game.car._rain_player.bus=="Ambience","Engine and rain routing")
	check(game.car._music.bus=="Music" and game.interaction.menu._sound.bus=="SFX","Stereo and radial menu routing")
	for layer in game.audio._layers.values(): check(layer.bus=="Ambience","Weather and tires")
	for channel in ["Voice","Radio"]: check(AudioServer.get_bus_send(AudioServer.get_bus_index(channel))=="SFX","Spoken radio routing")
	game.start_trip(true)
	check(game.journey.inventory.first("disc@24").place=="shelf" and game.journey.inventory.first("cassette@25").place=="shelf","Two physical formats")
	game.car.cockpit = true
	game.car._update_camera(1,false)
	_dashboard(game)
	game.car._camera.look_at(game.cabin_items.rack.global_position)
	var aimed: Dictionary = game.resolve_interaction()
	check(aimed.target==game.cabin_items.rack and aimed.actions[0].id=="stereo","Aim at rack to open stereo before exit")
	game.execute_interaction(aimed,aimed.actions[0].id)
	var panel = game.stereo
	check(game.page=="stereo" and panel.selector.item_count>=2,"Open via E")
	var lengths := 0.0
	for i in 2:
		panel.selector.select(i)
		panel.selector.item_selected.emit(i)
		var album = Bank.albums[i+24]
		check(panel.lines.get_child_count()==5 and album.titles.size()==5,"5 named tracks")
		for song in 5:
			panel.lines.get_child(song).get_node("Song").pressed.emit()
			var state: Dictionary = game.car.playback_state()
			check(state.playing and state.title==Catalog.RECORDS[24+i] and state.index==song,"Select "+album.titles[song])
			check(game.car._music.stream==album.tracks[song] and game.car._music.playing and not game.car._music.stream_paused,"Playback "+album.titles[song])
			lengths += album.tracks[song].get_length()
		await _inspect(game,"stereo" if i==0 else "cassette")
	check(lengths>2700 and lengths<3000,"Ten complete tracks")
	panel._skip(1)
	check(game.car.playback_state().index==0,"Next wraps")
	panel._skip(-1)
	check(game.car.playback_state().index==4,"Previous wraps")
	panel._toggle()
	check(not game.car.playback_state().playing and game.car._music.stream_paused,"Pause")
	panel._skip(-1)
	check(game.car.playback_state().index==3,"Skip while paused")
	panel._skip(1)
	panel.progress_bar.drag_started.emit()
	panel.progress_bar.value = 42
	panel.progress_bar.drag_ended.emit(true)
	var serial: int = game.car.vehicle_state.music.serial
	game.cabin_command("seek/25/4/%d/3"%(serial-1))
	check(game.car.vehicle_state.music.serial==serial,"Old seek for another playhead ignored")
	await create_timer(.08).timeout
	panel._toggle()
	var paused: float = game.car.playback_state().seconds
	check(paused>42.0 and paused<43.0,"Paused timestamp")
	game.save_trip()
	var slot: String = game.journey.slot
	await _release(game)
	game = instance()
	if not game.car._engine: game.car._setup_audio()
	game.restore_trip()
	var restored: Dictionary = game.car.playback_state()
	check(game.playing and restored.title == Catalog.RECORDS[25] and restored.index==4 and not restored.playing,"Restore album, track and paused state")
	check(game.car.vehicle_state.music.format == "cassette","Restore cassette in tray")
	check(absf(restored.seconds-paused)<.15,"Restore exact paused timestamp")
	game.show_page("stereo")
	game.stereo.progress_bar.value = 61
	game.stereo._seek()
	await create_timer(.06).timeout
	var preview: Dictionary = game.car.playback_state()
	check(not preview.playing and absf(preview.seconds-61)<.2,"Seek while paused without resuming")
	paused = preview.seconds
	game.stereo._toggle()
	await create_timer(.15).timeout
	check(game.car.playback_state().seconds>paused,"Continue from the saved position")
	game.stereo.find_child("Radio",true,false).pressed.emit()
	check(game.car.playback_state().title.is_empty() and game.journey.music.is_empty() and game.car.playback_state().playing,"Eject and resume regional station")
	game.cabin_command("vehicle/stop")
	game.stereo.refresh()
	check(game.stereo.pause.disabled and game.stereo.lines.get_child(0).get_node("Song").disabled,"No silent playback controls with key off")
	game.stereo.radio.pressed.emit()
	game.stereo.refresh()
	check(game.car.vehicle_state.ignition=="accessory" and not game.stereo.pause.disabled,"Accessory mode from stereo")
	game.car.tune_radio()
	game.journey.music = ""
	game.car._skip_track(1)
	game.car._skip_track(1)
	game.car._music.seek(2.4)
	await create_timer(.05).timeout
	game.car.set_radio(false)
	var radio_index: int = game.car._station
	game.save_trip()
	await _release(game)
	game = instance()
	if not game.car._engine: game.car._setup_audio()
	game.restore_trip()
	var broadcast: Dictionary = game.car.playback_state()
	check(not broadcast.playing and broadcast.title.is_empty() and broadcast.index==2 and broadcast.seconds>2.0 and game.car._station==radio_index,"Resume regional station and paused song after loading the map")
	await _release(game)
	for file: String in [path,slot,slot+".bak"]:
		if FileAccess.file_exists(file): DirAccess.remove_absolute(file)
	await create_timer(.25).timeout
	print("Audio 0.7 · 10 tracks / %.1f s, failures: %d" % [lengths,failures])
	quit(1 if failures else 0)
