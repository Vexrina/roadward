extends SceneTree
## Headless controls, power, passenger, transfer and measured handling regressions.

const Car := preload("res://scripts/vehicle/vehicle.gd")
const State := preload("res://scripts/vehicle/vehicle_state.gd")
const DT := 1.0/60
var failures := 0
var wear := 0.0
var warnings := 0

class Incline extends Node3D:
	func water_depth(_x: float, _z: float) -> float: return 0.0
	func ground_height(_x: float, z: float) -> float: return z*.08

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func action(car: Car, name: String, seat := 0) -> bool:
	return car.perform_vehicle_action("vehicle/"+name,seat,false,Vector3.ZERO)

func _controls(car: Car) -> void:
	car.invert_y_car = true
	car.invert_x = true
	car._rotate_view(Vector2(.2,.3))
	check(car._look.is_equal_approx(Vector2(.2,.3)),"Inverted cabin axes")
	car._rotate_view(Vector2(.1,.2),true)
	check(car._look.is_equal_approx(Vector2(.3,.1)),"Independent stick Y")
	car.invert_stick_y = true
	car._rotate_view(Vector2(.1,.2),true)
	check(car._look.is_equal_approx(Vector2(.4,.3)),"Inverted stick Y")
	car.on_foot = true
	car._rotate_view(Vector2(0,.1))
	check(is_equal_approx(car._look.y,.2),"Independent foot Y")
	car.invert_y_foot = true
	car._rotate_view(Vector2(0,.1))
	check(is_equal_approx(car._look.y,.3),"Inverted foot Y")
	car.reset_pose(0)
	car.vehicle_notice.connect(func(_text): warnings += 1)
	car.handbrake_wear.connect(func(amount): wear += amount)
	car.drive(DT,true)
	var event := InputEventAction.new()
	event.action = "handbrake_toggle"
	event.pressed = true
	car._unhandled_input(event)
	event.pressed = false
	car._unhandled_input(event)
	car.drive(DT,true)
	check(car.vehicle_state.handbrake,"Short tap latches lever between physics ticks")
	var restored := State.new()
	check(restored.apply(JSON.parse_string(JSON.stringify(car.vehicle_snapshot()))) and restored.handbrake,"Restore latched brake from saved state")
	var road := Incline.new()
	car.road_world = road
	car._edge_id = "slope"
	for i in 60: car._advance(DT,1,0,0)
	check(is_zero_approx(car.speed) and is_zero_approx(car.position.z),"Brake holds on a slope")
	check(warnings == 1 and wear > .11,"Held throttle warns once and wears tyres")
	car.road_world = null
	road.free()
	car._handbrake_input(true,true)
	car._handbrake_input(true,true)
	car._handbrake_input(false,true)
	check(not car.vehicle_state.handbrake,"One toggle per press")
	car.handbrake_hold = true
	car._handbrake_input(true,true)
	check(car.vehicle_state.handbrake,"Hold brake while pressed")
	car._handbrake_input(false,false)
	check(not car.vehicle_state.handbrake,"Release still works after leaving driving mode")
	car.handbrake_hold = false

func _power_and_music(car: Car) -> void:
	car.reset_pose(0)
	if not car._music: car._setup_audio()
	check(car._music.bus == &"Music" and car._engine.bus == &"Ambience" and car._rain_player.bus == &"Ambience","Audio routes")
	var disc: String = Car.Catalog.RECORDS[24]
	var tape: String = Car.Catalog.RECORDS[25]
	var state := car.vehicle_state
	check(action(car,"radio"),"Tuner without a disc")
	car._update_sound(true,DT)
	check(car._disc == "" and car._music.playing and car._album != null,"Regional music")
	check(action(car,"stop") and state.ignition == "off" and not state.music.playing,"Key off silences radio")
	check(not action(car,"radio") and not car.play_record(disc,2) and not car.tune_radio(),"No audio without accessory power")
	car._advance(.1,1,0,0)
	check(is_zero_approx(car.speed) and is_zero_approx(car._engine_revs()),"No engine with key removed")
	check(action(car,"accessory") and car.play_record(disc,2),"Accessory circuit powers selected disc track")
	check(car.playback_state().index == 2 and state.music.format == "disc","Selected CD track")
	check(action(car,"next_track",1) and action(car,"prev_track",1) and car._track == 2,"Passenger track controls")
	check(car.play_record(tape,4,"cassette"),"Selected cassette")
	check(action(car,"next_track") and car._track == 0 and action(car,"prev_track") and car._track == 4,"Wrap both ways")
	car.music_preview = true
	car.drive(.1,false)
	check(not car._music.stream_paused and car._fittings._tape.visible and not car._fittings._disc.visible,"Cassette in settings")
	car.music_preview = false
	car.drive(.1,false)
	check(car._music.stream_paused,"Muted outside game")
	car.drive(.1,true)
	var stream := car._music.get_stream_playback()
	state.coolant_c = 83.3
	var saved: Dictionary = JSON.parse_string(JSON.stringify(car.vehicle_snapshot()))
	check(car.apply_vehicle_snapshot(saved) and car._track == 4,"JSON round trip of gear zero and track four")
	check(car.route_pose().coolant_c == 83.3,"Passengers receive coolant temperature in the motion packet")
	check(stream == car._music.get_stream_playback(),"Repeated snapshots do not restart playback")
	var broken := saved.duplicate(true)
	broken.gear = 1.5
	broken.handbrake = true
	check(not car.apply_vehicle_snapshot(broken) and not state.handbrake,"Reject fractional gear atomically")
	broken = saved.duplicate(true)
	broken.music.track = 99
	check(not car.apply_vehicle_snapshot(broken) and car._track == 4,"Reject invalid album index")
	check(action(car,"tray") and state.tray and not state.music.playing,"Opening tray pauses")
	check(car.apply_vehicle_snapshot(saved) and not state.tray and state.music.playing,"Restore playing tape")
	check(action(car,"radio") and not state.music.playing and action(car,"prev_track") and car._track == 3,"Previous track works from pause")
	check(action(car,"tray") and action(car,"next_track") and not state.tray and car._track == 4,"Changing track closes the tray")
	var serial: int = state.music.serial
	check(action(car,"tray") and car.tune_radio(),"Eject tape and switch to local radio")
	check(state.music.media_id.is_empty() and state.music.track == 0 and state.music.playing and not state.tray and state.music.serial == serial+1,"Tuner resets tray and track")
	check(car._station == car._album_id() and car._music.playing and not car._music.stream_paused,"Regional station plays immediately")
	check(action(car,"ignition") and state.engine == "off" and action(car,"start"),"Ignition then starter")
	check(state.ignition == "starting" and car._engine_revs() > 0,"Starter turns crankshaft")
	for i in 7: car.drive(.1,true)
	check(state.ignition == "on" and state.engine == "idle" and car._engine.playing,"Started engine")
	check(action(car,"stop"),"Stop engine")
	car._update_sound(true,DT)
	check(not car._engine.playing and car._music.stream_paused and not state.music.playing,"Engine and music lose power")
	car.tank_percent = 0
	check(action(car,"accessory") and action(car,"ignition") and action(car,"start"),"Try empty tank")
	for i in 7: car.drive(.1,true)
	check(state.engine == "stalled" and not car._engine.playing,"Empty tank cannot start engine")
	car.tank_percent = 78

func _doors(car: Car) -> void:
	car.reset_pose(0)
	var state := car.vehicle_state
	check(not action(car,"handbrake",2) and not action(car,"door/0",3),"Passenger cannot operate driver controls")
	check(action(car,"window/2",2) and action(car,"door/2",2),"Rear door controls")
	for i in 2: car.drive(.1,true)
	check(state.doors[2].state == "opening" and is_equal_approx(state.doors[2].angle,State.OPEN_ANGLE*.5),"Half open after 0.2 s")
	check(car.apply_vehicle_snapshot(car.vehicle_snapshot()),"Apply during animation")
	for i in 2: car.drive(.1,true)
	check(state.doors[2].state == "open" and state.windows[2] > .4 and state.windows[3] == 0,"Door and window animated independently")
	check(action(car,"lights") and action(car,"wipers"),"Light and wiper stalks")
	car.drive(.1,true)
	check(state.lights == "low" and state.wipers == "intermittent" and car._fittings.blades[0].rotation.z > 0,"Working low beams and wiper linkage")
	var lens := car._material("#ffe9a8")
	var low := lens.emission_energy_multiplier
	check(action(car,"lights") and car._lights[0].spot_range > 40 and lens.emission_energy_multiplier > low,"High beams and bright lenses")
	check(action(car,"lights") and not car._lights[0].visible and is_zero_approx(lens.emission_energy_multiplier),"Switch lights off")
	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var blocker := CollisionShape3D.new()
	blocker.shape = BoxShape3D.new()
	blocker.shape.size = Vector3(.35,2,.6)
	wall.add_child(blocker)
	root.add_child(wall)
	wall.global_position = car.to_global(car.seat_landing(0)) + Vector3.UP
	await physics_frame
	check(not car.toggle_foot() and not car.on_foot and not state.doors[0].open,"Blocked landing prevents exit")
	wall.free()
	await physics_frame
	car.speed = 7.0
	check(car.toggle_foot() and car.exit_pending and not car.on_foot,"Request exit while moving")
	for i in 120:
		car.drive(DT,true)
		if car.on_foot: break
	check(car.on_foot and not car.exit_pending and car.speed == 0,"Automatic braking before exit")
	check(state.doors[0].open and car.driver.board_time < 0,"Wait at seat until door opens")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(car.vehicle_snapshot()))
	var restored := State.new()
	check(restored.apply(saved),"Load while driver door is opening")
	restored.advance(.1,true,true)
	var delay: float = restored.doors[0].transfer
	check(restored.apply(saved) and restored.doors[0].transfer == delay,"Resending a snapshot does not restart an automatic door")
	for i in 16: restored.advance(.1,true,true)
	check(restored.doors[0].state == "closed" and restored.doors[2].state == "open","Restore automatic and manual doors separately")
	for i in 7: car.drive(.1,true)
	check(car.driver.global_position.distance_to(car._body.to_global(car.seat_entry(0))) < .16,"Driver crosses doorway marker")
	for i in 9: car.drive(.1,true)
	check(state.doors[0].state == "closed" and car.driver.was_walking,"Close after exit")
	check(car.toggle_foot() and not car.on_foot,"Board again")
	for i in 16: car.drive(.1,true)
	check(state.doors[0].state == "closed" and not car.driver.was_walking,"Close after entry")
	check(car.toggle_foot() and car.on_foot,"Exit before override test")
	for i in 16: car.drive(.1,true)
	check(car.toggle_foot() and not car.on_foot,"Board before override test")
	for i in 3: car.drive(.1,true)
	var before_cancel: float = state.doors[0].transfer
	check(not car.perform_vehicle_action("vehicle/keep_open",1,false,Vector3.ZERO),"Other seats cannot change the driver's door")
	check(car.perform_vehicle_action("vehicle/keep_open",0,false,Vector3.ZERO),"Cancel door auto-close during entry")
	check(not car.perform_vehicle_action("vehicle/door/0",0,false,Vector3.ZERO),"No closing the door on a moving character")
	check(state.doors[0].transfer==before_cancel and not state.doors[0].auto_close,"Keep movement and cancel only automatic closing")
	check(restored.apply(JSON.parse_string(JSON.stringify(car.vehicle_snapshot()))),"Load cancelled auto-close")
	for i in 16:
		car.drive(.1,true)
		restored.advance(.1,true,true)
	check(state.doors[0].state=="open" and restored.doors[0].state=="open","Door stays open on both cars")
	check(not car.perform_vehicle_action("vehicle/keep_open",0,false,Vector3.ZERO),"Late cancellation is a no-op")
	check(car.perform_vehicle_action("vehicle/door/0",0,false,Vector3.ZERO),"Manual closing still works")
	for i in 5: car.drive(.1,true)
	car.speed = .0048
	check(car.toggle_foot() and car.on_foot,"Tolerate tiny slope drift at parking bay")
	check(car.perform_vehicle_action("vehicle/fuel_cap",0,true,Vector3(-1.6,0,1.8)),"Open fuel cap at rear quarter")
	check(not car.perform_vehicle_action("vehicle/hood",0,true,Vector3(-1.6,0,1.8)),"Hood unavailable from rear")
	check(car.perform_vehicle_action("vehicle/hood",0,true,Vector3(0,0,-2.8)),"Open hood from front bumper")
	state.fuel_cap = false
	var pump := preload("res://scripts/station/interaction_target.gd").new()
	pump.kind = "pump"
	root.add_child(pump)
	pump.add_to_group("roadward_interactable")
	pump.global_position = car.to_global(Vector3(4,1.2,-1.5))
	car._walk_pos = Vector3(3.1,0,-1.5)
	car.driver.play_action("pump")
	for i in 8: car._update_camera(.1,false)
	var fuel := car._fittings._refueling
	check(fuel.nozzle and fuel.nozzle.visible and fuel.nozzle.position == fuel.FILLER and fuel._hose.visible and not car.driver.bottle.visible,"Nozzle connected to tank at pump")
	for i in 13: car._update_camera(.1,false)
	check(fuel.nozzle and not fuel.nozzle.visible and is_zero_approx(car._fittings._cap.rotation.y),"Remove hose and close fuel cap")
	pump.free()

func _aim(car: Car) -> void:
	car.reset_pose(0)
	car.cockpit = true
	car.invert_x = false
	car.invert_y_car = false
	car._update_camera(.1,false)
	car.tune_radio()
	for control in ["door/0","window/0","lights","wipers","stop","handbrake","radio","next_track","prev_track","tray"]:
		var id := "vehicle/"+str(control)
		var marker: Node3D = car._vehicle_targets[id]
		var delta := car._camera.global_position.direction_to(marker.global_position)
		car._look = Vector2.ZERO
		car._rotate_view(-Vector2(atan2(-delta.x,-delta.z),asin(delta.y)+.23))
		car._update_camera(.01,false)
		var found := car.aimed_vehicle_action()
		check(found == id,"Cabin aim %s selected %s"%[id,found])
	car.cockpit = false

func _crew(car: Car) -> void:
	car.reset_pose(0)
	var members := {}
	for i in 3:
		members[20+i] = {"title":"Guest %d"%i,"seat":i,"look":{},"walking":false}
	car.passengers.sync(car,members,1)
	car._update_camera(.1,false)
	var actor: Node3D = car.passengers.riders[1]
	check(car.vehicle_state.seat_occupants == [1,20,21,22,0],"All four seats occupied")
	car._pet_model.visible = true
	car._update_camera(.1,false)
	check(car.vehicle_state.seat_occupants == [1,20,21,22,"pet"],"Pet shares bench without displacing a player")
	car._pet_model.visible = false
	members[21].walking = true
	members[21].position = car.seat_landing(2)
	members[21].yaw = .7
	members[21].crouch = true
	car.animate_door(2)
	for i in 15:
		members[21].position.x -= .02
		car.passengers.sync(car,members,1)
		car._update_camera(.1,false)
	check(car.passengers.riders[1] == actor and car.vehicle_state.seat_occupants[2] == 0,"Moving guest keeps avatar and frees seat")
	check(actor.last_feet.distance_to(car.to_global(members[21].position)) < .05 and actor.posture_drop > .4,"Passenger reached roadside position and crouched")
	var ground: Vector3 = actor.last_feet
	car.position.x += 2.0
	car._update_camera(.1,false)
	check(actor.last_feet.distance_to(ground) < .05,"A departing vehicle never drags a guest along")
	car.passenger_view = true
	car.passengers.sync(car,members,20)
	car._update_camera(.1,false)
	var own = car.passengers.riders[0]
	check(own.visible and own.heads[0].cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"Passenger visible in chase camera")
	car.cockpit = true
	car._update_camera(.1,false)
	check(not own.visible and car.passengers.riders[2].visible,"Only the viewpoint passenger disappears in first person")
	car.passenger_view = false
	car.cockpit = false
	car.passengers.sync(car,{},1)
	check(car.passengers.riders.is_empty(),"Clean up disconnected riders")

func _shift() -> void:
	var cfg := preload("res://scripts/vehicle/wagon.tres")
	var state := State.new()
	state.shift(DT,0,-1,cfg)
	check(state.gear == -1,"Reverse selected from rest")
	state.shift(DT,0,0,cfg)
	check(state.gear == 0,"Neutral at rest")
	state.shift(DT,0,1,cfg)
	for speed: float in [11.53,17.83,24.51,30.64]:
		var before := state.gear
		state.shift(.4,speed-.1,1,cfg)
		check(state.gear == before,"Below upshift speed %s"%speed)
		check(state.shift(DT,speed+.1,1,cfg) and state.gear == before+1 and state.shift_left == cfg.shift_time_s,"Shift at %s"%speed)
		check(not state.shift(.4,speed-.1,0,cfg),"Hysteresis at %s"%speed)
	check(state.shift(.4,10,0,cfg) and state.gear == 4,"Downshift after loss of speed")

func _radius(car: Car, speed: float) -> float:
	car.reset_pose(0)
	var length := 0.0
	var rotation := 0.0
	for tick in 150:
		var yaw := car.rotation.y
		car.speed = speed
		car._advance(DT,0,0,1)
		if tick >= 90:
			length += car.traveled_length
			rotation += absf(angle_difference(yaw,car.rotation.y))
	return length/maxf(rotation,.0001)

func _handling() -> void:
	for entry: Array in [
		[preload("res://scripts/vehicle/handling/motorcycle.tres"),200,45,18],
		[preload("res://scripts/vehicle/wagon.tres"),1350,36,28],
		[preload("res://scripts/vehicle/handling/pickup.tres"),2000,34,34],
		[preload("res://scripts/vehicle/van.tres"),2600,33,40],
		[preload("res://scripts/vehicle/handling/motorhome.tres"),3500,32,45]]:
		var car := Car.new()
		car.config = entry[0]
		root.add_child(car)
		car.reset_pose(0)
		var cfg := car.config
		var launch := 0.0
		for i in 1500:
			car._advance(DT,1,0,0)
			if car.speed*3.6 >= 100:
				launch = (i+1)*DT
				break
		check(launch > 0 and launch < 25,"100 km/h attainable "+cfg.id)
		check((car.driver.active_action == "shift") == (cfg.transmission_type == "manual"),"Shift animation by transmission "+cfg.id)
		var braking := 0.0
		for i in 540:
			car._advance(DT,0,1,0)
			braking += car.traveled_length
			if car.speed == 0: break
		check(is_zero_approx(car.speed) and braking > 40 and braking < 60,"Braking distance "+cfg.id)
		var radius := _radius(car,20)
		print("%s R20=%.2f m 0-100=%.2f s 100-0=%.2f m"%[cfg.id,radius,launch,braking])
		check(absf(radius-entry[3]) < .6 and cfg.mass_kg == entry[1] and cfg.max_steer_low == entry[2],"Handling profile "+cfg.id)
		if cfg.id == "wagon":
			check(absf(_radius(car,2)-3.72) < .1,"Parking radius")
			for point in [[0,36],[3,36],[10,24],[20,15],[30,11]]:
				check(absf(rad_to_deg(cfg.steering_limit(point[0]))-point[1]) < .08,"Steering curve "+str(point))
			car.loaded_mass *= 1.44
			check(absf(_radius(car,20)-radius*1.2) < .4,"Loaded car corners wider")
			check(car.position.y < -.02,"Suspension settles under cargo")
		car.free()

func _tow_trial(car: Car) -> Vector2:
	car.reset_pose(0)
	for tick in 60: car._advance(DT,1,0,0)
	var launch := car.speed
	car.reset_pose(0)
	car.speed = 20
	var distance := 0.0
	for tick in 420:
		car._advance(DT,0,1,0)
		distance += car.traveled_length
		if car.speed == 0: break
	check(car.speed == 0,"Tow test came to rest")
	return Vector2(launch,distance)

func _tow() -> void:
	var trip := preload("res://scripts/journey/journey.gd").new()
	trip.new_game(true)
	trip.vehicle_id = "van"
	var car := Car.new()
	root.add_child(car)
	car.configure_trip(trip)
	var original_mass := car.loaded_mass
	var original_center := car.loaded_center
	var unladen := _tow_trial(car)
	trip.route_task = {"kind":"tow","towing":true}
	car._sync_payload()
	check(is_equal_approx(car.moving_mass,original_mass+850.0) and is_equal_approx(car.loaded_mass,original_mass+65.0),"Hitch and rolling loads counted once")
	check(car.loaded_center.z > original_center.z,"Hitch moves the centre of mass toward the rear")
	var towing := _tow_trial(car)
	check(towing.x < unladen.x*.85 and towing.y > unladen.y*1.2,"Unpowered car slows launch and increases braking distance")
	print("Tow 20–0 m/s: %.2f m solo, %.2f m towing"%[unladen.y,towing.y])
	trip.route_task = {}
	car._sync_payload()
	check(is_equal_approx(car.moving_mass,original_mass) and car.loaded_center.is_equal_approx(original_center),"Drop tow without touching inventory")
	car.free()

func _run() -> void:
	var car := Car.new()
	root.add_child(car)
	_controls(car)
	_power_and_music(car)
	await _doors(car)
	_aim(car)
	_crew(car)
	car.free()
	_shift()
	_handling()
	_tow()
	print("Vehicle v0.7 checks failed: ",failures)
	quit(1 if failures else 0)
