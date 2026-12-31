extends SceneTree
## Verify the actual imported pivots and materials after editing the local Blender scene.

const Car := preload("res://scripts/vehicle/vehicle.gd")
const Journey := preload("res://scripts/journey/journey.gd")
var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _running_gear(car: Car, frame: Node3D) -> void:
	check(car._wheels.size()==4,"One set of wagon wheels")
	for i in 4:
		var wheel := car._wheels[i]
		var side := -1 if i<2 else 1
		var axle := -1 if i%2==0 else 1
		var at := Vector3(side*car.config.track_m*.5,car.config.wheel_radius,axle*car.config.wheelbase_m*.5-.02)
		check(wheel==frame.get_node("Wheel%d"%i) and wheel.position.is_equal_approx(at),"Hub %d matches suspension"%i)
		var tire: MeshInstance3D = wheel.get_node("TrimWheel%d"%i)
		check(tire.get_aabb().size.y>car.config.wheel_radius*1.95,"Tire radius %d"%i)
	var wheel_art: Node3D = car._steering_wheel.get_node("Steering")
	check(car._steering_wheel.position.is_equal_approx(car.config.steering_wheel),"Steering grip origin")
	check(wheel_art.global_basis.is_equal_approx(car._body.global_basis),"Steering column tilt applied once")
	var old_rim := wheel_art.global_transform
	car.actual_steer_angle = .18
	car._spin = .75
	car._orient_wheels()
	check(wheel_art.global_position.is_equal_approx(old_rim.origin) and not wheel_art.global_basis.is_equal_approx(old_rim.basis),"Rim follows steering without slipping off the column")
	check(not car._wheels[0].basis.is_equal_approx(car._wheels[1].basis) and car._wheels[1].basis.is_equal_approx(Basis(Vector3.RIGHT,.75)),"Front steering and rear spin")
	car.actual_steer_angle = 0
	car._spin = 0
	car._orient_wheels()

func _panels(car: Car, frame: Node3D) -> void:
	var state := car.vehicle_state
	var fittings := car._fittings
	check(car._windows.size()==6,"Four moving panes plus fixed and rear glass")
	var closed := car.hatch.position
	var lift: Node3D = frame.get_node("Tailgate/Lift")
	var handle := lift.position
	for i in 4:
		var hinge: Node3D = frame.get_node("Door%d"%i)
		check(fittings.doors[i]==hinge and fittings.panes[i].get_parent()==hinge,"Door %d hierarchy"%i)
		check(car._vehicle_targets["vehicle/door/%d"%i].get_parent()==hinge.get_node("Handle%d"%i),"Outer handle %d"%i)
		check(car._vehicle_targets["vehicle/window/%d"%i].get_parent()==hinge.get_node("Crank%d"%i),"Inner crank %d"%i)
		state.set_door(i,true)
		state.window_targets[i] = i%2==0
	state.trunk = true
	state.fuel_cap = true
	state.hood = true
	car._sync_payload()
	var opened := car.hatch.position
	check(opened.y>closed.y+.5 and is_zero_approx(fittings._lift),"Cargo actions update before the visible lid finishes moving")
	for step in 15:
		state.advance(.1,true,true)
		fittings.update(car,.1)
	for i in 4:
		var angle := state.OPEN_ANGLE*(-1 if i%2==0 else 1)
		check(is_equal_approx(fittings.doors[i].rotation.y,angle),"Outward door %d"%i)
		var pane := fittings.panes[i]
		var bounds := pane.transform*pane.get_aabb()
		check(is_equal_approx(bounds.position.y,fittings.pane_y[i]),"Fixed window sill %d"%i)
		check(bounds.size.y<.01 if i%2==0 else bounds.size.y>.5,"Independent window %d"%i)
		state.set_door(i,false)
		state.window_targets[i] = false
	check(fittings._cap.rotation.y< -1.2 and car._hood.rotation.x>1 and car._oil_cap==frame.get_node("Oil/TrimOil"),"Fuel and oil access")
	check(lift.position==handle and lift.global_position.y>car._body.global_position.y+1.8,"Tailgate handle travels with lid")
	check(car._vehicle_targets["vehicle/trunk"].global_position.is_equal_approx(lift.global_position),"Moving tailgate target")
	state.trunk = false
	state.fuel_cap = false
	state.hood = false
	car._sync_payload()
	for step in 15:
		state.advance(.1,true,true)
		fittings.update(car,.1)
	check(car.hatch.position.is_equal_approx(closed) and is_zero_approx(fittings._hatch.rotation.x),"Hatch returns exactly to rest")
	check(fittings.panes[0].transform.is_equal_approx(Transform3D.IDENTITY),"Window returns to rest")

func _finish(car: Car, frame: Node3D) -> void:
	car.sync_appearance(2,0,"","",12)
	for label in ["PaintFrame","Door0/PaintDoor0","Hood/PaintHood","Tailgate/PaintTailgate","FuelCap/PaintFuelCap"]:
		check(frame.get_node(label).material_override==car._paint,"Shared paint on "+label)
	check(car._paint.albedo_color.is_equal_approx(car.PAINT_COLORS[2]),"Selected body colour")
	check(frame.get_node("TrimFrame").material_override!=car._paint,"Roof and luggage keep their colours")
	car.night_lights(true)
	car._fittings.update(car,.1)
	var tail: StandardMaterial3D = frame.get_node("RearLensFrame").material_override
	var running := tail.emission_energy_multiplier
	check(running>0 and car._lights[0].visible and frame.get_node("LampFrame").material_override.emission_energy_multiplier>0,"Night lights")
	car.speed = 8
	car._fittings.update(car,.1)
	car.speed = 6
	car._fittings.update(car,.1)
	check(tail.emission_energy_multiplier>running,"Stop lamps")
	car.speed = 0
	car.night_lights(false)
	for step in 4: car._fittings.update(car,.1)
	check(is_zero_approx(tail.emission_energy_multiplier),"Lights off at rest")

func _gauges(car: Car, frame: Node3D) -> void:
	var cluster: Node3D = frame.get_node("Cluster")
	var housing: MeshInstance3D = cluster.get_node("TrimCluster")
	var panel := car._instruments
	check(is_equal_approx(housing.get_aabb().size.x,.82),"820 mm instrument housing")
	check(cluster.basis.z.y>.4 and cluster.basis.z.z>.8,"Panel faces the driver at its authored angle")
	check(panel.needles.size()==6 and panel.readouts.size()==6,"Six independent instruments")
	check(cluster.is_ancestor_of(panel._gear) and panel.lamps.size()==3,"Indicators live in the exported housing")
	car.speed = 0
	car.vehicle_state.engine = "off"
	car.vehicle_state.coolant_c = 30
	car.tank_percent = 100
	car._trip.oil = 100
	car.set_environment_sample({"pressure_hpa":995.0})
	panel.update(car)
	var initial := {}
	for id: String in ["speed","rpm","fuel","oil","temperature","pressure"]:
		var key := id.capitalize()
		var dial: Node3D = cluster.get_node("Gauge"+key)
		var pivot: Node3D = dial.get_node("Needle"+key)
		check(pivot==panel.needles[id] and panel.readouts[id].get_parent()==dial,"Live GLB instrument "+id)
		check(pivot.has_node("DialNeedle"+key) and dial.has_node("DialGauge"+key),"Modelled face and pointer "+id)
		check(Vector2(pivot.position.x,pivot.position.y).length()<.0001,"Pivot centred on "+id)
		initial[id] = pivot.global_transform
	car.speed = 25.0
	car.vehicle_state.engine = "running"
	car.vehicle_state.gear = 4
	car.vehicle_state.coolant_c = 111
	car.vehicle_state.lights = "high"
	car.tank_percent = 10
	car._trip.oil = 15
	car.set_environment_sample({"pressure_hpa":1025.0,"pressure_trend":.5})
	car._update_camera(.016,false)
	var ratios := {"speed":.75,"rpm":car._engine_revs()/car.config.redline_rpm,"fuel":.1,"oil":.15,"temperature":.9,"pressure":.75}
	for id: String in ratios:
		var pivot: Node3D = panel.needles[id]
		var rest: Transform3D = initial[id]
		var arc := panel.LARGE_ARC if id in ["speed","rpm"] else panel.SMALL_ARC
		check(pivot.global_position.is_equal_approx(rest.origin) and pivot.global_basis.z.is_equal_approx(rest.basis.z),"Fixed centre and axis "+id)
		check(not pivot.global_basis.y.is_equal_approx(rest.basis.y) and absf(pivot.rotation.z-lerpf(arc,-arc,ratios[id]))<.001,"Calibrated motion "+id)
	check(panel.readouts.speed.text=="90" and panel._gear.text=="4","Kilometres per hour and gear")
	check(panel.readouts.pressure.text=="1025 ↑" and panel.lamps.lights.modulate==Color("#84ccff"),"Barometer and high beams")
	for id in ["fuel","oil","temperature"]:
		check(panel.readouts[id].modulate==panel.RED,"Warning "+id)

func _stereo(car: Car, frame: Node3D) -> void:
	var player: Node3D = frame.get_node("Stereo")
	var fit := car._fittings
	check(car._player==player and player.position.is_equal_approx(car.config.radio),"Authored stereo and mounting point")
	check(fit._track_label.get_parent()==player.get_node("Display"),"Readout attached to glass")
	var buttons := {"radio":"Power","prev_track":"Previous","next_track":"Tuner","tray":"MediaTray"}
	for id: String in buttons:
		var part: Node3D = player.get_node(buttons[id])
		var target: Node3D = car._vehicle_targets["vehicle/"+id]
		check(target.get_parent()==part and part.has_node("Dial"+buttons[id]),"Live model control "+id)
	var closed := fit._tray.position
	var released := fit._button.position.z
	var before := fit._previous.position.z
	check(car.play_record(Car.Catalog.RECORDS[24],0),"Load disc")
	fit.update(car,.1)
	check(fit._track_label.text=="CD  01" and fit._button.position.z<released,"Disc readout and latched power")
	check(car.perform_vehicle_action("vehicle/prev_track",1,false,Vector3.ZERO),"Passenger skips back")
	fit.update(car,.1)
	check(fit._previous.position.z<before and is_zero_approx(fit._tuner.rotation.z) and fit._track_label.text=="CD  05","Previous key presses on wrap")
	check(car.perform_vehicle_action("vehicle/next_track",0,false,Vector3.ZERO),"Driver skips forward")
	fit.update(car,.1)
	check(is_equal_approx(fit._previous.position.z,before) and fit._tuner.rotation.z<-.5 and car._track==0,"Tuner turns on wrap")
	check(car.perform_vehicle_action("vehicle/tray",0,false,Vector3.ZERO),"Extend tray")
	for i in 5: fit.update(car,.1)
	check(fit._tray.position.is_equal_approx(closed+Vector3.BACK*.135),"Tray travels 135 mm along the model")
	check(fit._disc.is_visible_in_tree() and not fit._tape.visible and not car._radio_on,"Ejected disc and paused playback")
	check(car._vehicle_targets["vehicle/tray"].global_position.is_equal_approx(fit._tray.global_position),"Eject target travels with tray")
	check(car.play_record(Car.Catalog.RECORDS[25],1,"cassette"),"Load cassette")
	for i in 5: fit.update(car,.1)
	check(fit._tray.position.is_equal_approx(closed) and fit._track_label.text=="MC  02","Cassette retracts and updates glass")
	check(fit._tape.visible and not fit._disc.visible and fit._tape.get_parent()==fit._tray,"Only the selected medium follows the tray")
	check(car.perform_vehicle_action("vehicle/tray",0,false,Vector3.ZERO),"Eject tape before switching vehicles")

func _cargo(car: Car) -> void:
	var stock := Journey.new()
	stock.new_game(false)
	stock.inventory.enable_coop(true)
	car.configure_trip(stock)
	var water := stock.inventory.first("water")
	var model: Node3D = car._cargo._models[water]
	var bottom := INF
	for part in model.get_children():
		if part is MeshInstance3D and part.name!=&"CargoBelt":
			var bounds: AABB = model.transform*part.transform*part.get_aabb()
			bottom = minf(bottom,bounds.position.y)
	check(is_equal_approx(bottom,car.config.trunk_shelf_y),"Bottle rests on the raised luggage shelf")

func _run() -> void:
	var trip := Journey.new()
	trip.new_game(true)
	var car := Car.new()
	root.add_child(car)
	car.configure_trip(trip)
	var frame := car._shell.find_child("Frame",true,false) as Node3D
	check(frame!=null,"Default car uses the exported wagon")
	if frame:
		_running_gear(car,frame)
		_panels(car,frame)
		_finish(car,frame)
		_cargo(car)
		_gauges(car,frame)
		_stereo(car,frame)
		var old_tray := car._fittings._tray
		var old_speed: Node3D = car._instruments.needles.speed
		trip.vehicle_id = "van"
		car.configure_trip(trip)
		check(not is_instance_valid(frame) and not car._steering_wheel.has_node("Steering"),"Camper has its own controls")
		check(not is_instance_valid(old_speed) and car._instruments.has_node("Speed/Pointer"),"Camper uses its own gauges")
		check(car._pressure_label.text=="1025 ↑","Camper carries over the current weather")
		check(not is_instance_valid(old_tray) and car._player.get_parent()==car._shell and car._fittings._tape.visible,"Camper owns its stereo and loaded cassette")
		check(car._vehicle_targets["vehicle/tray"].get_parent()==car._fittings._tray and car._fittings._tray.position.z>.15,"Camper retargets the extended tray")
		var van_panel := car._instruments
		var van_player := car._player
		trip.vehicle_id = "wagon"
		car.configure_trip(trip)
		check(car._steering_wheel.has_node("Steering") and car._wheels.size()==4 and car._windows.size()==6,"Switching back restores the wagon once")
		check(not is_instance_valid(van_panel) and car._body.find_children("Instruments","Node3D",true,false).size()==1,"No duplicate panel after swapping cars")
		check(car._instruments.needles.speed==car._shell.find_child("NeedleSpeed",true,false) and car._pressure_label.text=="1025 ↑","Restored GLB pointers and pressure")
		check(not is_instance_valid(van_player) and car._body.find_children("Stereo","Node3D",true,false).size()==1,"No duplicate stereo after switching")
		check(car._vehicle_targets["vehicle/radio"].get_parent()==car._player.get_node("Power") and car._fittings._tape.visible,"Restored stereo buttons and cassette")
		if DisplayServer.get_name()!="headless":
			for i in 3: await RenderingServer.frame_post_draw
	var playback := preload("res://tests/audio_release.gd").new(car)
	car.free()
	check(await playback.released(self),"Mixer released the ejected tape")
	print("Wagon assembly failures ",failures)
	quit(1 if failures else 0)
