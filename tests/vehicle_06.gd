extends SceneTree

const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
const Journey := preload("res://scripts/journey/journey.gd")
const Rack := preload("res://scripts/station/media_rack.gd")
const Station := preload("res://scripts/station/interaction.gd")
var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _photograph(car: Vehicle) -> void:
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 43.0
	root.add_child(camera)
	camera.make_current()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://dist/light-06"))
	for side in [-1,1]:
		sun.rotation = Vector3(-.84,.6 if side>0 else .6-PI,0)
		camera.global_position = car.to_global(Vector3(3.9*side,2.95,4.1*side))
		camera.look_at(car.to_global(Vector3(0,1.25,0)))
		for frame in 3: await RenderingServer.frame_post_draw
		var view := "front" if side<0 else "back"
		var image := root.get_texture().get_image()
		var center := image.get_size()/2
		check(image.get_pixelv(center)!=image.get_pixel(0,0),"Van in frame "+view)
		image.save_png("res://dist/light-06/van_"+view+".png")
	car._camera.make_current()
	camera.free()
	sun.free()

func _wheel_saves() -> void:
	var trip := Journey.new()
	trip.new_game(true)
	trip.wheel_condition = [70.0,45.0,60.0,85.0]
	trip.wheel_pressure = [2.0,1.5,2.25,2.1]
	var path := "user://roadward_wheels_%d.json" % OS.get_process_id()
	var restored := Journey.new()
	check(trip.save_game(path) and restored.load_game(path),"Save individual wheels")
	check(restored.wheel_condition==trip.wheel_condition and restored.wheel_pressure==trip.wheel_pressure,"Round trip wheel data")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	data.wheel_pressure[1] = -1
	check(not restored._valid_save(data),"Reject impossible pressure")
	data.wheel_pressure[1] = 1.5
	data.wheel_condition.pop_back()
	check(not restored._valid_save(data),"Reject missing wheel")
	data.erase("wheel_condition")
	check(not restored._valid_save(data),"Reject partial wheel record")
	data.erase("wheel_pressure")
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	check(restored.load_game(path) and restored.wheel_condition.count(45.0)==4 and restored.wheel_pressure.count(1.5)==4,"Expand legacy tyre values")
	DirAccess.remove_absolute(path)
	restored.new_game(true)
	check(restored.wheel_condition.count(90.0)==4 and restored.wheel_pressure.count(2.2)==4,"Fresh tyres on new trip")
	restored.wheel_load = [0.0,1.0,1.0,2.0]
	restored.wheel_pressure[2] = 1.0
	restored.travel(1000)
	check(restored.wheel_condition[0]==90 and restored.wheel_condition[1]>restored.wheel_condition[2] and restored.wheel_condition[2]>restored.wheel_condition[3],"Wheel load and pressure determine wear")

func _trunk_visibility(car: Vehicle, trip: Journey) -> void:
	var stock := Journey.new()
	stock.new_game(false)
	stock.vehicle_id = trip.vehicle_id
	stock.inventory.enable_coop(true)
	car.configure_trip(stock)
	var view := car._cargo
	var water := stock.inventory.first("water")
	check(water and water.place=="trunk","Shared starting stock")
	var revision := stock.inventory.revision
	for passenger in [false,true]:
		car.passenger_view = passenger
		for opened in [false,true,false]:
			car.trunk_open = opened
			car._sync_payload()
			check(not view._models[water].is_visible_in_tree(),"No luggage through a closed or moving lid")
			for i in 5: car._update_camera(.1,false)
			car._sync_payload()
			check(view._models[water].is_visible_in_tree()==opened,"Luggage follows the lid in both views")
			if passenger and "--screenshots" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
				var lens := Camera3D.new()
				var sun := DirectionalLight3D.new()
				root.add_child(lens)
				root.add_child(sun)
				sun.rotation = Vector3(-.72,.38,0)
				lens.fov = 34.0
				lens.global_position = car.to_global(Vector3(.56,2.12,4.19))
				lens.look_at(car.to_global(Vector3(0,1.3,1.86)))
				lens.make_current()
				for f in 2: await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("user://trunk-%s-%s.png"%[trip.vehicle_id,"open" if opened else "closed"])
				car._camera.make_current()
				lens.free()
				sun.free()
	check(stock.inventory.revision==revision and water.place=="trunk","Visibility never edits the cargo")
	car.passenger_view = false
	car.configure_trip(trip)

func _cargo_targets(car: Vehicle, trip: Journey) -> void:
	check(car.toggle_foot(),"Exit to reach luggage")
	car._update_camera(.1,false)
	var view := car._cargo
	var camera := car._camera
	var bag := trip.inventory
	check(view.has_node("cargo_cabinet/Cabinet/Handle"),"Visible locker")
	check(bag.add("bicycle",1,"hand"),"Carry bicycle")
	var bike := bag.first("bicycle")
	if not bike: return
	for place: String in ["rear","side","cabinet"]:
		var marker := view.get_node("cargo_"+place) as StaticBody3D
		var offset: Vector3 = {"rear":Vector3.BACK,"side":Vector3.LEFT,"cabinet":Vector3.RIGHT}[place]
		camera.global_position = marker.global_position + offset + Vector3.UP*.25
		camera.look_at(marker.global_position)
		view.display(bag,true,camera,false)
		await physics_frame
		var ctx := Station.context(car,trip)
		var target = Station.select(car,trip)
		check(target == marker.get_node("InteractionTarget"),"Ray hits "+place)
		if not target: break
		check(target.interaction_title(ctx) == bag.PLACES[place],"Label for "+place)
		if place == "cabinet":
			var cap := bag.first("cap")
			target.interact(ctx,"kit/move/%d/cabinet"%cap.uid)
			check(cap.place=="cabinet","Deposit via locker handle")
			bag.consume(cap)
			break
		check(view.ghost and view.ghost.visible and view.ghost.transform.is_equal_approx(car.config.bicycle_mounts[place]),"Bicycle preview "+place)
		target.interact(ctx,"kit/strap/%d/%s"%[bike.uid,place])
		view.display(bag,true,camera,false)
		var model: Node3D = view._models[bike]
		check(model.get_parent()==view.cargo and model.transform.is_equal_approx(car.config.bicycle_mounts[place]),"Placed as previewed")
		check(model.has_node("CargoBelt") and view._racks[place].visible,"Strap and rack")
		check(model.get_children().filter(func(n): return n is MeshInstance3D and n.mesh is TorusMesh).size()==2,"Two bicycle tyres")
		target.interact(ctx,"kit/move/%d/hand"%bike.uid)
		check(bike.place=="hand","Retrieve bicycle")
		if place=="side":
			bag.consume(bike)
			check(bag.add("cap",1,"hand"),"Carry item to locker")
	check(car.toggle_foot(),"Board after checking luggage")
	for step in 40:
		car._update_camera(.1,false)
		if car.driver.active_action.is_empty() and car.driver.board_time>=car.driver.BOARD_SECONDS: break
	car._sync_payload()

func _service_contacts(car: Vehicle) -> void:
	car.on_foot = true
	car._walk_pos = Vector3(0,0,-2.46)
	car._look = Vector2(PI,-.85)
	for i in 9: car._update_camera(.1,false)
	var lip := car._hood.to_global(car._hood_edge)
	car._camera.look_at(lip)
	check(car.aimed_service_part()==car._oil_cap,"Aim at closed hood")
	car.show_driver_action("service")
	for i in 14: car._update_camera(.1,false)
	var driver = car.driver
	check(car._hood.to_global(car._hood_edge).y-lip.y>.8 and driver.bottle.visible,"Raised hood exposes oil cap")
	check(driver.hand_centers[0].distance_to(lip+car._body.global_basis*Vector3(.2,.05,0))<.085,"Left hand supported by front panel")
	check(driver.hand_centers[1].distance_to(car._oil_cap.global_position)<.135,"Bottle held over oil cap")
	for i in 16: car._update_camera(.1,false)
	check(car._hood.to_global(car._hood_edge).is_equal_approx(lip) and not driver.bottle.visible,"Hood returns to hinge stop")
	for index in 4:
		var wheel: Node3D = car._wheels[index]
		var side := signf(wheel.position.x)
		car._walk_pos = Vector3(side*1.48,0,wheel.position.z)
		car._look = Vector2(side*PI*.5,-1.21)
		car._update_camera(.1,false)
		var hub := wheel.to_global(Vector3(side*.14,0,0))
		car._camera.look_at(hub)
		check(car.aimed_service_part()==wheel,"Aim at hub %d"%index)
		# The generic mechanic uses a wrench. A hand-held repair item has
		# its own mesh and different contact point on the tyre sidewall.
		car.show_driver_action("wheel")
		for i in 10: car._update_camera(.1,false)
		var socket: Vector3 = driver.tools.wrench.to_global(Vector3.UP*.13)
		check(driver.tools.wrench.visible and driver.service_wheel==index and socket.distance_to(hub)<.085,"Wrench on hub %d"%index)
		car.show_driver_action("wheel","kit/patch/%d"%index)
		for i in 10: car._update_camera(.1,false)
		var patch: Node3D = driver.wheel_tool.model
		check(is_instance_valid(patch) and patch.visible and patch.model_id=="tire_patch" and not driver.tools.wrench.visible,"Show only the patch %d"%index)
		if not is_instance_valid(patch): continue
		var normal := wheel.global_basis.x*side
		var offset := patch.global_position-hub
		var radius := offset.slide(normal).length()
		check(driver.service_wheel==index and offset.dot(normal) >= 0.0 and offset.dot(normal)<.055 and patch.global_basis.y.dot(normal)>.96,"Flat patch against wheel %d"%index)
		check(radius>car.config.wheel_radius*.60 and radius<car.config.wheel_radius*.94,"Patch on tyre outside rim %d"%index)
		check(driver._joint(&"Hand_R").distance_to(patch.global_position)<.13 and driver.hand_centers[1].distance_to(driver.service_targets[1])<.025,"Physical patch grip %d"%index)
	car._walk_pos *= 4
	car._update_camera(.1,false)
	car._camera.look_at(car._wheels[3].global_position)
	check(not car.aimed_service_part() and driver._joint(&"UpperArm_R").distance_to(driver._joint(&"Hand_R"))<.58,"No remote reach or arm stretching")
	car.reset_pose(0)
	check(not is_instance_valid(driver.wheel_tool.model),"No hand prop after resetting the car")

func _run() -> void:
	_wheel_saves()
	var trip := Journey.new()
	var models := Vehicle.Config.available()
	check(models.keys().front()=="wagon" and models.has("van") and models.is_read_only(),"Vehicle registry")
	trip.new_game(true)
	var car := Vehicle.new()
	root.add_child(car)
	for id: String in ["wagon","van","wagon"]:
		trip.vehicle_id = id
		car.configure_trip(trip)
		car.reset_pose(0.0)
		var camper := id == "van"
		check(car.config.id == id and car.config.has_bed==camper and car.config.has_stove==camper,"Vehicle implementation")
		check(car._cargo.has_node("van")==camper and car._cargo.has_node("stove")==camper,"Sleeping and cooking triggers")
		check(car._cargo.has_node("cargo_fridge")==camper and car._cargo.has_node("cargo_trunk"),"Fittings")
		await _trunk_visibility(car,trip)
		await _cargo_targets(car,trip)
		if camper:
			var model := car._shell.get_node("Camper")
			check(car._windows.size()==6 and car._windows.all(func(n): return model.is_ancestor_of(n)),"Van uses its own body")
			check(car.hatch==model.get_node("Hatch") and car.cargo_tray==model.get_node("CargoTray") and car._hood==model.get_node("Hood"),"Custom body anchors")
			check(model.get_node("MudLeft").material_override==car._dirt and model.get_node("PaintRear").material_override==car._paint,"Van finish")
			if DisplayServer.get_name()!="headless": await _photograph(car)
			car.passengers.sync(car,{3:{"seat":1,"title":"Гость","look":{}}},1)
			car._update_camera(.016,false)
			check(car._rear_bench.visible and not car._bed.visible,"Fold the bed for rear passengers")
			var bed_target = car._cargo.get_node("van/InteractionTarget")
			check(bed_target.get_actions(Station.context(car,trip)).is_empty(),"No sleeping on folded bed")
			car.passengers.sync(car,{},1)
			car._update_camera(.016,false)
			check(not car._rear_bench.visible and car._bed.visible,"Restore the bed")
			check(bed_target.get_actions(Station.context(car,trip)).front().id=="sleep/van","Unfolded bed offers sleep")
		_service_contacts(car)
		car.cockpit = true
		car._update_camera(.016,false)
		car.sync_appearance(1,100,"","",12)
		var glass := car._windows.front() as MeshInstance3D
		check(glass.visible and glass.material_override.albedo_color.a<.1,"Dirty glass seen from inside")
		car.sync_appearance(1,0,"","",12)
		check(not glass.visible,"Clear glass after wash")
		car.cockpit = false
		car._update_camera(.016,false)
		check(glass.visible and glass.material_override.albedo_color.a>.2,"Exterior glass")
		check(car.config.tank_liters==(80.0 if camper else 40.0),"Tank in litres")
		check(car.config.fuel_rate(20,120)>car.config.fuel_rate(20,0) and car.config.fuel_rate(20,0)>car.config.fuel_rate(10,0),"Fuel by load and speed")
		check(car.driver.grip_targets.size()==2 and car.driver.grip_error.length()<.018,"Both palms on wheel after switching")
		var launch := 0.0
		for i in 720:
			car._advance(1/60.0,1.0,0.0,0.0)
			if not launch and car.speed*3.6>=100: launch=(i+1)/60.0
		check(launch>=8.0 and launch<=12.0,"Launch to 100 km/h")
		car.reset_pose(0.0)
		car.speed = 21.0
		var peak := 0.0
		for i in 140:
			car._advance(1/60.0,.2,0.0,1.0 if i<36 else -1.0)
			peak=maxf(peak,absf(rad_to_deg(car._body.rotation.z)))
		check(peak<=6.0,"Roll under steering reversal")
		print(id, " 0–100 km/h ",launch," s, peak roll ",peak," deg")
	car.reset_pose(0)
	check(trip.inventory.add("can_metal_20",1,"roof"),"20 litre can")
	var can = trip.inventory.can_at("roof")
	if can:
		can.liters = 20
		car._sync_payload()
		check(car.loaded_mass>car.config.mass_kg+14 and car.loaded_center.y>car.config.center_of_mass_height,"Roof load raises centre of gravity")
		check(car._cargo.cargo.get_child_count()>0,"Rendered load")
		var model: Node3D = car._cargo._models[can]
		can.offset = Vector3(.02,0,0)
		trip.inventory.revision += 1
		car._sync_payload()
		check(car._cargo._models[can]==model and model.position.is_equal_approx(car.config.cargo_points.roof+can.offset),"Reposition luggage without rebuilding it")
		can.secured = true
		trip.inventory.impact(Vector3(0,30,0),1)
		check(trip.inventory.can_at("roof") == can,"Belt secures cargo")
		can.secured = false
		trip.inventory.impact(Vector3(0,30,0),1)
		check(not trip.inventory.can_at("roof"),"Loose luggage lost under severe vertical impact")
	check(trip.inventory.add("cap",1,"worn"),"Equip cap")
	var cap = trip.inventory.first("cap")
	if cap:
		cap.badges.append(3)
		car._sync_payload()
		check(car.driver.skeleton.find_children("*","Sprite3D",true,false).size()==1,"Visible badge on head attachment")
	for preset in 8:
		car.driver.dress({"body":preset%6,"face":preset,"skin":preset%6,"hair":preset%6},trip.inventory.outfit())
		car._update_camera(.016,true)
		check(car.driver.grip_error.is_finite() and car.driver.grip_error.length()<.018,"Seated body preset %d"%preset)
	for gesture in ["shift","wash","feed","wave","stir","chop","pour","service","belt","read","point"]:
		car.driver.play_action(gesture)
		car._update_camera(.016,true)
		check(car.driver.active_action==gesture and car.driver.grip_error.is_finite(),gesture)
	for id in ["chop","wash","read","wheel","tea","service","repair"]:
		car.driver.play_action(id)
		for i in 15: car._update_camera(.1,true)
		if id=="service": check(car._hood.rotation.x>1 and car.driver.bottle.visible,"Open hood for oil change")
		elif id=="repair": check(car.driver.tools.wrench.visible and not car.driver.bottle.visible and is_zero_approx(car._hood.rotation.x),"Hand repair without opening hood")
		else: check(car.driver.tools.values().filter(func(n): return n.visible).size()==1,"Tool for "+id)
	trip.coins = 30
	for item in ["wash_bucket","sponge","air_pump","spare_wheel","tire_patch"]:
		check(trip.perform_field_action("counter","kit/buy/"+item) and trip.inventory.first(item)!=null,"Purchase "+item)
	check(trip.inventory.move(trip.inventory.first("spare_wheel"),"rear",true),"Secure spare on rear holder")
	trip.tires = 40
	trip.tire_pressure = 1.6
	var water: int = trip.water
	var care := preload("res://scripts/items/vehicle_service.gd")
	var sponge := trip.inventory.first("sponge")
	var patch := trip.inventory.first("tire_patch")
	var pump := trip.inventory.first("air_pump")
	var spare := trip.inventory.first("spare_wheel")
	check(not trip.perform_field_action("board","kit/wash") and trip.inventory.move(sponge,"hand"),"A sponge is used in person")
	check(not care.complete(trip,sponge,care.wash_offer(trip,sponge,"")).is_empty() and trip.dirt==0 and trip.water==water-1,"Wash with sponge")
	check(trip.inventory.move(sponge,"pack") and trip.inventory.move(patch,"hand"),"Take the patch")
	check(care.complete(trip,patch,{"verb":"patch","wheel":4}).is_empty() and trip.inventory.first("tire_patch")!=null,"Invalid wheel consumes nothing")
	check(not care.complete(trip,patch,care.wheel_offer(trip,patch,1)).is_empty() and trip.wheel_condition==[40.0,65.0,40.0,40.0] and not trip.inventory.first("tire_patch"),"Patch left rear only")
	check(trip.inventory.move(pump,"hand"),"Hold the pump")
	check(not care.complete(trip,pump,care.wheel_offer(trip,pump,2)).is_empty() and trip.wheel_pressure==[1.6,1.6,2.2,1.6],"Inflate right front only")
	check(care.complete(trip,pump,{"verb":"inflate","wheel":2}).is_empty(),"Cannot pump twice")
	check(trip.inventory.move(pump,"pack") and trip.inventory.move(spare,"hand"),"Take the spare off its rack")
	check(not care.complete(trip,spare,care.wheel_offer(trip,spare,3)).is_empty() and trip.wheel_condition==[40.0,65.0,40.0,100.0] and trip.wheel_pressure==[1.6,1.6,2.2,2.2] and not trip.inventory.first("spare_wheel"),"Replace right rear only")
	trip.act("service")
	check(trip.tires==100 and trip.tire_pressure==car.config.tire_pressure_bar,"Full workshop service")
	car.reset_pose(0)
	trip.wheel_pressure[0] = 1.0
	car._advance(.1,1,0,0)
	var healthy_drive := car.speed
	check(car._wheel_grip[0]<car._wheel_grip[2] and trip.wheel_load[0]!=trip.wheel_load[1],"Grip and dynamic loads per wheel")
	car.reset_pose(0)
	trip.wheel_pressure[0] = 2.2
	trip.wheel_pressure[1] = 1.0
	car._advance(.1,1,0,0)
	check(car.speed<healthy_drive,"Rear-drive traction follows driven wheels")
	trip.tire_pressure = car.config.tire_pressure_bar
	trip.travel(1000)
	var wear: float = 100.0 - trip.tires
	trip.loose_surface = 1.0
	trip.travel(1000)
	check(100-trip.tires>2.5*wear and trip.dirt>4 and trip.tire_pressure<car.config.tire_pressure_bar,"Wear by road cover")
	var rack := Rack.new()
	root.add_child(rack)
	var styles := {}
	for index in trip.RECORDS.size():
		var album = load("res://assets/music/album_%02d.tres" % index)
		check(album.tracks.size()>=3 and album.tracks.size()<=5,"Tracks per album")
		for clip in album.tracks: check(clip is AudioStreamOggVorbis and clip.get_length()>12,"Playable Vorbis")
		if not styles.has(album.style): styles[album.style] = {}
		styles[album.style][album.mood] = true
		trip.records.append(trip.RECORDS[index])
	rack.sync(trip)
	check(rack._mounted.size()==trip.RECORDS.size() and styles.size()>=7,"One physical case per recording and all styles")
	for style in styles: check(styles[style].size()>=2,"Two moods for "+style)
	rack.free()
	car.free()
	print("Vehicle v0.6 checks failed: ",failures)
	quit(1 if failures else 0)
