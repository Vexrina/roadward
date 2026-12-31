extends SceneTree

const Journey := preload("res://scripts/journey/journey.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _test_trip(car: Vehicle, trip: Journey) -> void:
	trip.dirt = 0.0
	car.set_environment_sample({"wetness":0.0})
	car.contact_grip(0)
	trip.travel(1000)
	var paved := trip.dirt
	car.contact_grip(1)
	trip.travel(1000)
	check(trip.dirt>2*paved and trip.mud==0,"Dry unpaved road raises more dust")
	var dust := trip.dirt
	car.set_environment_sample({"wetness":1.0})
	car.contact_grip(1)
	trip.travel(1000)
	check(is_equal_approx(trip.dirt-dust,trip.mud) and trip.mud>0,"Wet unpaved road adds mud")
	trip.dirt *= .5
	check(is_equal_approx(trip.dirt-trip.mud,dust*.5),"Partial cleaning preserves the mix")
	var path := "user://road_wear_%s.json" % OS.get_process_id()
	var loaded := Journey.new()
	check(trip.save_game(path) and loaded.load_game(path) and is_equal_approx(loaded.mud,trip.mud),"Mud round trip")
	var state: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	state.mud = state.dirt+1
	check(not loaded._valid_save(state),"Reject mud above total dirt")
	state.erase("mud")
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(state))
	file.close()
	check(loaded.load_game(path) and loaded.mud==0 and is_equal_approx(loaded.dirt,trip.dirt),"Old saves retain dust")
	DirAccess.remove_absolute(path)
	trip.dirt = 99
	trip.mud = 20
	trip.travel(1000)
	var saturated := trip.mud
	trip.dirt = 99
	trip.mud = 20
	for step in 10: trip.travel(100)
	check(trip.dirt==100 and saturated>20 and is_equal_approx(trip.mud,saturated),"Saturated layer mixes consistently across time steps")
	car.set_environment_sample({"wetness":0.0})
	car.contact_grip(0)
	trip.travel(1000)
	check(trip.dirt==100 and trip.mud<saturated,"Fresh dust covers mud")
	for id in ["sponge","wash_bucket"]: trip.inventory.add(id)
	var sponge := trip.inventory.first("sponge")
	var care := preload("res://scripts/items/vehicle_service.gd")
	check(not trip.perform_field_action("board","kit/wash") and trip.dirt==100,"No instant wash from the vehicle panel")
	check(trip.inventory.move(sponge,"hand"),"Hold sponge for washing")
	check(not care.complete(trip,sponge,care.wash_offer(trip,sponge,"")).is_empty() and trip.mud==0 and trip.dirt==0,"Wash removes dust and mud")

func _view() -> Image:
	for frame in 3: await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _render(car: Vehicle, trip: Journey, decals: Array) -> void:
	var camera := Camera3D.new()
	camera.fov = 34.0
	root.add_child(camera)
	camera.position = Vector3(5.8,1.8,1.4)
	camera.look_at(Vector3(0,1.17,0))
	camera.make_current()
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation = Vector3(-.72,1.32,0)
	var folder := "res://dist/light-06/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for wet in [false,true]:
		trip.mud = 80.0 if wet else 0.0
		car.sync_appearance(1,80.0,"","",12)
		var view := await _view()
		var name := trip.vehicle_id+("_mud" if wet else "_dust")
		check(view.save_png(folder+name+".png")==OK,"Save "+name)
		for decal in decals: decal.hide()
		var base := await _view()
		var changed := 0
		for x in range(0,view.get_width(),2):
			for y in range(0,view.get_height(),2):
				if view.get_pixel(x,y)!=base.get_pixel(x,y): changed += 1
		print(name," changed samples ",changed)
		check(changed>40,"Visible decal coverage "+name)
		for decal in decals: decal.show()
	camera.free()
	sun.free()

func _run() -> void:
	var trip := Journey.new()
	trip.new_game(true)
	var car := Vehicle.new()
	root.add_child(car)
	car.configure_trip(trip)
	_test_trip(car,trip)
	for id in ["wagon","van"]:
		trip.vehicle_id = id
		car.configure_trip(trip)
		var decals := car._shell.find_children("RoadSplashes","MeshInstance3D",true,false)
		check(decals.size()==2,"Two mud panels "+id)
		for decal in decals:
			check(decal.mesh.get_surface_count()==1 and decal.mesh.get_faces().size()>600,"Splash geometry")
		trip.dirt = 80
		if DisplayServer.get_name()!="headless": await _render(car,trip,decals)
		trip.dirt = 0
		car.sync_appearance(1,trip.dirt,"","",12)
		check(car._splashes.get_shader_parameter("buildup")==0 and car._splashes.get_shader_parameter("mud")==0,"Clean panels")
	car.free()
	print("Road wear failures ",failures)
	quit(1 if failures else 0)
