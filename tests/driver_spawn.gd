extends "res://tests/camp_drive.gd"

const OUTPUT := "res://dist/light-06"
var observer: Camera3D
var images := 0

func _capture(label: String) -> void:
	RenderingServer.force_draw()
	var photo := root.get_texture().get_image()
	if require(photo!=null and not photo.is_empty(),"Visible startup image"):
		require(photo.save_png(OUTPUT+"/spawn_"+label+".png")==OK,"Save "+label)
		images += 1

func _single_driver() -> bool:
	var count := 0
	for rig: Skeleton3D in root.find_children("*","Skeleton3D",true,false):
		if rig.get_world_3d()!=car.get_world_3d(): continue
		count += 1
		if not require(rig==car.driver.skeleton,"Unexpected skeleton "+str(rig.get_path())): return false
	var seat: Vector3 = car._body.global_transform*car.config.driver_seat
	var driver = car.driver
	return require(count==1 and driver.get_node("Mannequin").is_visible_in_tree() and driver.get_parent()==car._body and driver.global_position.distance_to(seat)<.02,"Single driver at seat") and require(driver._joint("Hand_L").distance_to(driver._joint("Hand_R"))<.95,"Driver out of bind pose")

func _check_preview(actor) -> bool:
	if not require(is_instance_valid(actor) and actor.get_world_3d()!=car.get_world_3d(),"Preview isolated from road"): return false
	if not require(actor.get_node("Mannequin").visible,"Preview has a pose"): return false
	for limb: Array in actor.LIMBS:
		if not require(actor._joint(limb[5]).y < actor._joint(limb[3]).y-.2,"Preview lowers both arms"): return false
	return true

func scenario() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var unloaded = preload("res://scenes/driver/driver.tscn").instantiate()
	root.add_child(unloaded)
	require(not unloaded.get_node("Mannequin").is_visible_in_tree(),"Hide bind pose before first update")
	unloaded.free()
	observer = Camera3D.new()
	observer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(observer)
	game.set_quality(0,false)
	game.hud.hide()
	for id in ["wagon","van"]:
		game.show_page("player")
		await process_frame
		if not _check_preview(game.body.find_child("Driver",true,false)): return
		game.settings.set_value("player","vehicle_id",id)
		game.start_trip(false)
		if not _single_driver(): return
		await process_frame
		_capture(id+"_campaign")
		game.journey.new_game(true)
		game.journey.vehicle_id = id
		game.journey.route_seed = 107
		game.begin()
		game.show_page("inventory")
		game.field_menu.select_tab("clothing")
		await process_frame
		if not _check_preview(game.field_menu._preview): return
		if not _single_driver(): return
		game.show_page("")
		game.save_trip()
		game.restore_trip()
		var start: Vector3 = car.global_position
		observer.global_position = start+Vector3(3.2,1.8,5.4)
		observer.look_at(start+Vector3.UP)
		observer.make_current()
		game.set_physics_process(true)
		control("rw_gas",1)
		for frame in 175:
			await physics_frame
			if not _single_driver(): return
			if frame in [0,1,15,55,120,174]: _capture("%s_%03d"%[id,frame])
		control("rw_gas",0)
		game.set_physics_process(false)
		if not require(start.distance_to(car.global_position)>10,"Leave spawn"): return
		car._camera.make_current()
		_capture(id+"_chase")
	observer.free()
	print("Driver spawn frames captured ",images)
