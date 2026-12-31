extends "res://tests/camp_drive.gd"

func _approach(at: Vector3, point: Vector3) -> void:
	car._walk_pos = at
	for i in 9: car._update_camera(.1,false)
	aim(point)

func scenario() -> void:
	var trip = game.journey
	trip.new_game(true)
	trip.route_seed = 107
	trip.vehicle_id = "van"
	trip.oil = 40
	trip.parts = 1
	trip.wheel_condition[2] = 45
	if not require(trip.inventory.add("tire_patch"),"Prepare tire patch"): return
	game.begin()
	car.on_foot = true
	car._sync_payload()
	await physics_frame
	var hood: Vector3 = car._hood.to_global(car._hood_edge)
	_approach(Vector3(0,0,-2.46),hood)
	var barrier := StaticBody3D.new()
	barrier.collision_layer = 2
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(.65,.55,.06)
	shape.shape = box
	barrier.add_child(shape)
	root.add_child(barrier)
	barrier.global_position = car._camera.global_position.lerp(hood,.5)
	await physics_frame
	require(not car.aimed_service_part(),"No service through a wall")
	barrier.free()
	await physics_frame
	if not require(game.resolve_interaction().get("target")==car._oil_cap,"Aim at hood"): return
	press_e()
	if not require(car.vehicle_state.hood and trip.oil==40 and trip.parts==1,"E opens the hood without repairing"): return
	if not require(trip.inventory.add("wrench"),"Prepare wrench"): return
	var key = trip.inventory.first("wrench")
	trip.inventory.assign_slot(key,2)
	trip.inventory.select_slot(2)
	var use := InputEventMouseButton.new()
	use.button_index = MOUSE_BUTTON_LEFT
	use.pressed = true
	game._input(use)
	if not require(car.driver.active_action=="service" and trip.oil==40,"Begin repair with the held tool"): return
	game.trail._physics_process(3.0)
	require(trip.oil==100 and trip.parts==0,"Complete repair and spend one part")
	trip.wheel_condition[2] = 45
	var wheel: Node3D = car._wheels[2]
	_approach(Vector3(1.48,0,wheel.position.z),wheel.to_global(Vector3.RIGHT*.14))
	if not require(game.resolve_interaction().get("target")==wheel,"Aim at right front wheel"): return
	press_e()
	require(trip.wheel_condition[2]==45 and trip.inventory.first("tire_patch").place=="pack","E can only inspect a wheel")
	var patch = trip.inventory.first("tire_patch")
	if not require(trip.inventory.assign_slot(patch,3) and trip.inventory.select_slot(3),"Hold the patch"): return
	press_e()
	require(trip.wheel_condition[2]==45,"E never spends the held patch")
	game._input(use)
	require(trip.wheel_condition[2]==45 and car.driver.active_action=="wheel" and car.driver.service_wheel==2,"Begin a physical patch on the indicated wheel")
	game.trail._physics_process(1.0)
	require(trip.wheel_condition[2]==45 and patch.count==1,"Patch only after gesture")
	car._walk_pos.z = car._wheels[3].position.z
	game.trail._physics_process(1.5)
	require(trip.wheel_condition[2]==45 and patch.count==1,"Do not redirect the patch while working")
	_approach(Vector3(1.48,0,wheel.position.z),wheel.to_global(Vector3.RIGHT*.14))
	game._input(use)
	game.trail._physics_process(2.5)
	require(trip.wheel_condition[2]==70 and not trip.inventory.first("tire_patch"),"Patch exactly the right front wheel and spend one patch")
	var bed := car._cargo.get_node("van/InteractionTarget") as Node3D
	_approach(Vector3(-1.8,0,car.config.bed.z),bed.global_position)
	press_e()
	if not require(game.page=="sleep","Preview available berth"): return
	var before: float = trip.elapsed
	car.passengers.sync(car,{3:{"seat":1,"title":"Гость","look":{}}},1)
	game.confirm_sleep()
	require(trip.elapsed==before and car.driver.active_action!="sleep_van","Recheck folded berth before sleeping")
	car.passengers.sync(car,{},1)
	car._update_camera(.1,false)
	aim(bed.global_position)
	press_e()
	game.confirm_sleep()
	require(trip.elapsed>before and car.driver.active_action=="sleep_van","Confirm available berth")
