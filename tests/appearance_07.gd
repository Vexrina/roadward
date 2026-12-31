extends SceneTree
## Run headless, or pass -- --screenshots for a visual record in user://appearance-07.
const Game := preload("res://scenes/main.tscn")
const Appearance := preload("res://scripts/driver/appearance.gd")
const Journey := preload("res://scripts/journey/journey.gd")
const Car := preload("res://scripts/vehicle/vehicle.gd")
const FOLDER := "user://appearance-07"
var settings_path := "user://driver-settings-%d.cfg"%OS.get_process_id()
var failures := 0
var screenshots := 0
var captured := false

class TestJourney extends "res://scripts/journey/journey.gd":
	var slot := "user://driver-trip-%d.json"%OS.get_process_id()
	func save_game(_path: String = PERSIST_PATH, _async := false) -> bool:
		return super.save_game(slot)
	func load_game(_path: String = PERSIST_PATH) -> bool:
		return super.load_game(slot)

func _init() -> void:
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _capture(label: String) -> void:
	if not captured: return
	for i in 4: await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	check(frame.save_png(FOLDER.path_join(label+".png"))==OK,"Save "+label)
	screenshots += 1

func _schema() -> void:
	var profile := Appearance.defaults()
	check(Appearance.valid(profile),"Default profile")
	var previous := {"body":3,"face":7,"hair":2,"skin":5}
	var json = JSON.parse_string(JSON.stringify(previous))
	check(Appearance.valid(json) and Appearance.normalize(json).height==183.0,"Legacy numeric presets keep height")
	for invalid in [null,1,[profile],{},{"body":5,"face":2,"skin":3,"hair":8}]:
		check(not Appearance.valid(invalid),"Reject malformed avatar")
	for key in profile:
		var subset := profile.duplicate()
		subset.erase(key)
		check(not Appearance.valid(subset),"Incomplete "+key)
		var values := [NAN,INF,-INF,true,"2",[],{},null]
		if key == "height": values.append_array([154.99,196.01])
		elif key in Appearance.FEATURES: values.append_array([-1.01,1.01])
		else: values.append_array([.5,-1,8])
		for invalid in values:
			var candidate := profile.duplicate()
			candidate[key] = invalid
			check(not Appearance.valid(candidate),"Reject invalid "+key)
			check(Appearance.valid(Appearance.normalize(candidate)),"Repair local setting "+key)
	profile.extra = "unknown"
	check(not Appearance.valid(profile),"Reject unrecognised keys")
	var trip := Journey.new()
	var old := trip.field_snapshot()
	old.appearance = previous
	check(trip.apply_field_snapshot(old) and trip.appearance==Appearance.normalize(previous),"Legacy field snapshot")
	var original := trip.appearance.duplicate()
	var inventory = trip.inventory
	var bad := trip.field_snapshot()
	bad.appearance.build = INF
	check(not trip.apply_field_snapshot(bad) and trip.appearance==original and trip.inventory==inventory,"Reject invalid outfit atomically")

func _key(code: Key, unicode: int) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.unicode = unicode
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func _geometry(editor) -> void:
	for i in 3: await process_frame
	var bounds := root.get_visible_rect().grow(1)
	for button in editor._main.find_children("*","BaseButton",true,false):
		if not button.is_visible_in_tree(): continue
		check(bounds.encloses(button.get_global_rect()),"Button inside viewport "+button.name)
	check(editor._scroll.size.y+1>=editor._pages.size.y,"Controls fit without clipping")
	check(editor.preview.size.x>320 and editor.preview.size.y>350,"Portrait retains usable size")
	check(editor.preview.actor.get_world_3d()!=editor.game.car.get_world_3d(),"Independent preview World3D")

func _editor(game) -> Dictionary:
	for item in game.body.get_children():
		if item is Button and item.text=="Водитель и машина":
			item.pressed.emit()
			break
	check(game.page=="player" and not game.card.visible,"Open editor from main menu")
	var editor = game.player_editor
	await _geometry(editor)
	check(editor.look.body==4 and editor.look.height==170 and editor.look.hair==3,"Read old player settings")
	editor.sliders.height.value = 196
	# All intermediate wheel positions must retain the crown in frame.
	for i in 12:
		editor.preview.closer(.1)
		editor.preview._process(.1)
		var top: Vector2 = editor.preview.camera.unproject_position(Vector3(0,1.964,0))
		check(top.y>0.0,"Keep a tall traveller's head in frame")
	editor._cancel()
	game.show_page("player")
	editor = game.player_editor
	check(editor.look.height==170,"Cancel restores original draft")
	editor._reset()
	check(editor.look==Appearance.defaults(),"Revert avatar")
	game.Bindings.assign("rw_menu",KEY_Z)
	editor.nickname.grab_focus()
	_key(KEY_Z,1071)
	_key(KEY_ENTER,13)
	check(game.page=="player" and editor.nickname.text=="Я" and not editor.nickname.has_focus(),"Menu shortcuts yield to name input")
	game.Bindings.assign("rw_menu",KEY_ESCAPE)
	editor.nickname.text = "Яна"
	editor.nickname.text_changed.emit("Яна")
	editor.vehicle.select(1)
	editor.vehicle.item_selected.emit(1)
	for i in 6:
		editor._choices.body[i].pressed.emit()
		check(editor.look.body==i and editor.look.height==Appearance.preset_height(i),"Select body preset")
	editor._choices.body[1].pressed.emit()
	editor.sliders.height.value = 162.6
	editor.sliders.build.value = -.37
	check(is_equal_approx(editor.preview.actor.wardrobe.fitted.y,162.6/175.0),"Live height update")
	var yaw: float = editor.preview.yaw
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	editor.preview._gui_input(press)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(106,0)
	editor.preview._gui_input(drag)
	press.pressed = false
	editor.preview._gui_input(press)
	check(absf(yaw-editor.preview.yaw)>1.0,"Rotate preview by dragging")
	editor.preview.turn(yaw-editor.preview.yaw)
	editor.select_tab(1)
	await _geometry(editor)
	var shapes := []
	for i in 8:
		editor._choices.face[i].pressed.emit()
		var mesh: Mesh = editor.preview.actor.wardrobe.portrait.mesh
		var point_hash := hash(mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
		check(point_hash not in shapes,"Unique face preset "+str(i))
		shapes.append(point_hash)
	for field: String in ["eyes","jaw","nose","mouth","brow"]:
		var mesh: Mesh = editor.preview.actor.wardrobe.portrait.mesh
		var before = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		editor.sliders[field].value = -.38 if field in ["jaw","nose"] else .53
		var after = editor.preview.actor.wardrobe.portrait.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		check(before!=after,"Actual geometry changes for "+field)
	var beard: OptionButton = editor._pages.find_child("Beard",true,false)
	beard.select(0)
	beard.item_selected.emit(0)
	editor.preview._process(.5)
	check(editor.preview.zoom==1.0,"Auto portrait")
	editor.select_tab(2)
	for i in 4:
		editor.select_palette(i)
		var key: String = editor.COLORS[i]
		var before := Appearance.color(editor.look,key)
		editor._choices[key][[1,3,1,3][i]].pressed.emit()
		editor.sliders[key+"_light"].value = -.13
		if i<2: editor.sliders[key+"_warmth"].value = .31
		check(before!=Appearance.color(editor.look,key),"Color edits "+key)
		if key=="hair":
			var haircut: OptionButton = editor._pages.find_child("Haircut",true,false)
			haircut.select(1)
			haircut.item_selected.emit(1)
			editor._pages.find_child("Cap",true,false).button_pressed = false
			await _geometry(editor)
			await _capture("01-hair")
	editor.select_tab(1)
	editor.preview._process(.5)
	await _geometry(editor)
	await _capture("02-face")
	editor.select_tab(0)
	editor.preview._process(.5)
	await _geometry(editor)
	await _capture("03-body")
	var chosen: Dictionary = editor.look.duplicate()
	editor.done.pressed.emit()
	await process_frame
	check(game.page=="menu" and not game.player_editor and game.card.visible,"Return to menu")
	var settings := ConfigFile.new()
	check(settings.load(settings_path)==OK,"Save preferences")
	var saved := Appearance.profile(settings)
	check(saved.title=="Яна" and settings.get_value("player","vehicle_id")=="van","Keep name and vehicle")
	for key in chosen: check(is_equal_approx(saved.look[key],chosen[key]),"Stored field "+key)
	return saved.look

func _journey(game, look: Dictionary) -> void:
	game.start_trip(false)
	game._physics_process(.05)
	var current = game.car.driver.wardrobe
	check(game.journey.appearance==look and current._look==look,"New game uses the selected driver")
	game.show_page("inventory")
	game.field_menu.select_tab("clothing")
	await process_frame
	check(game.field_menu._preview.wardrobe._look==look,"Wardrobe mannequin matches the player")
	game.show_page("")
	game.save_trip()
	var tripped := TestJourney.new()
	check(tripped.load_game(),"Load current trip")
	for key in look: check(is_equal_approx(tripped.appearance[key],look[key]),"Round-trip "+key)
	var saved := tripped.appearance.duplicate()
	game.settings.set_value("player","skin",5)
	game.restore_trip()
	check(game.journey.appearance==saved and game.car.driver.wardrobe._look==saved,"Saved appearance wins over new preferences")
	game.journey.appearance = {"body":3,"face":6,"skin":4,"hair":2}
	game.save_trip()
	check(tripped.load_game() and tripped.appearance==Appearance.normalize(game.journey.appearance),"Restore four-field save")
	game.journey.appearance = saved
	for id in ["cap","scarf","jacket","boots","gloves","patch","hikers_pack"]:
		check(game.journey.inventory.add(id,1,"worn"),"Equip "+id)
	game.car._sync_payload()
	var outfit: Dictionary = game.journey.inventory.outfit()
	check(current._clothes==outfit and outfit.size()==7,"Equip every slot")
	var portrait: Mesh = current.portrait.mesh
	game.car.driver.dress(saved,outfit)
	check(current.portrait.mesh==portrait,"A repeated update keeps the existing face")
	var material: StandardMaterial3D = game.car.driver._body_meshes[0].get_surface_override_material(1)
	check(material.albedo_color==outfit.torso.color,"Wear garment fabric instead of the default jacket")
	game.car.cockpit = false
	game.car._update_camera(.1,false)
	check(not current._slots[&"Chest"].get_child(0).visible,"Stow pack when seated")
	game.car.on_foot = true
	game.car._walk_pos = Vector3(-2,0,0)
	for i in 12: game.car._update_camera(.1,false)
	check(current._slots[&"Chest"].get_child(0).visible,"Restore pack when walking")
	for mesh in game.car.driver.heads:
		check(mesh.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,"No face through first-person camera")

func _rig() -> void:
	var trip := Journey.new()
	var car := Car.new()
	root.add_child(car)
	var worst_error := 0.0
	var min_gap := 10.0
	for model: String in ["wagon","van"]:
		trip.vehicle_id = model
		car.configure_trip(trip)
		car.reset_pose(0.0)
		var d = car.driver
		for i in 6:
			for height in [155.0,196.0]:
				var look := Appearance.defaults()
				look.body = i
				look.height = height
				look.face = 5
				look.build = -1.0 if i%2 else 1.0
				d.dress(look,{})
				for turn in range(-5,6):
					var angle := deg_to_rad(car.config.max_steer_low*4.2)*turn/5.0
					car._steering_wheel.rotation.z = angle
					car._update_camera(.016,false)
					worst_error = maxf(worst_error,d.grip_error.length())
					var pair := Geometry3D.get_closest_points_between_segments(d._joint(&"Forearm_L"),d._joint(&"Hand_L"),d._joint(&"Forearm_R"),d._joint(&"Hand_R"))
					check(pair[0].distance_to(pair[1])>.10,"Forearm clearance")
					for marker in d.grip_targets:
						check(is_equal_approx(marker.position.length(),car.config.steering_grip.length()),"Palm on rim")
				var vertices: PackedVector3Array = d.wardrobe.portrait.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				for yaw in [-.84,0,.84]:
					for pitch in [-.35,0,.35]:
						d.look = Vector2(yaw,pitch)
						d.sync_pose(.016,car._body,car._steering_wheel,false,Vector3.ZERO,0,false,false)
						var transform: Transform3D = car._body.global_transform.affine_inverse() * d.skeleton.global_transform * d.skeleton.get_bone_global_pose(d.bones[&"Head"])
						for vertex in vertices:
							min_gap = minf(min_gap,car.config.roof_height-.075-(transform*vertex).y)
				for tick in 12: d.sync_pose(.1,car._body,car._steering_wheel,true,Vector3.ZERO,0,false,false)
				check(absf(d._joint(&"Head").y-height*.01*1.53/1.75)<.005,"Full height outside the car")
				check(absf(car.passengers.walk_eye_height(car,false)-height*.01*1.65/1.75)<.005,"Eye height follows body")
				for side in ["_L","_R"]:
					var bone := "Foot"+str(side)
					var foot: Transform3D = d.skeleton.global_transform*d.skeleton.get_bone_global_pose(d.bones[bone])*d.rest_world[bone].affine_inverse()
					var low := INF
					for p: Vector3 in d._body_meshes[0].mesh.surface_get_arrays(5)[Mesh.ARRAY_VERTEX]:
						if signf(p.x)==(-1 if side=="_L" else 1): low = minf(low,(foot*p).y)
					check(absf(low)<.023,"Soles on ground")
				for tick in 12: d.sync_pose(.1,car._body,car._steering_wheel,false,Vector3.ZERO,0,false,false)
	check(worst_error<.018,"Both hands reach the wheel")
	check(min_gap>.008,"Head and cap clear the roof")
	print("Maximum grip error %.5f m, minimum roof clearance %.4f m" % [worst_error,min_gap])
	car.free()

func _test() -> void:
	captured = DisplayServer.get_name()!="headless" and "--screenshots" in OS.get_cmdline_user_args()
	if captured: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	_schema()
	var settings := ConfigFile.new()
	settings.set_value("player","body",4)
	settings.set_value("player","hair",3)
	settings.save(settings_path)
	var game = Game.instantiate()
	game.journey = TestJourney.new()
	game.settings_path = settings_path
	root.add_child(game)
	game.set_physics_process(false)
	var look := await _editor(game)
	await _journey(game,look)
	var slot: String = game.journey.slot
	game.free()
	await process_frame
	_rig()
	await process_frame
	for file in [slot,slot+".bak",settings_path]:
		if FileAccess.file_exists(file): DirAccess.remove_absolute(file)
	if captured: print("Saved ",screenshots," images in ",ProjectSettings.globalize_path(FOLDER))
	print("Appearance 0.7 failures: ",failures)
	quit(1 if failures else 0)
