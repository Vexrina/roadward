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
	require(trip.oil==100 and car.driver.active_action=="service","Service by pressing E")
	trip.wheel_condition[2] = 45
	var wheel: Node3D = car._wheels[2]
	_approach(Vector3(1.48,0,wheel.position.z),wheel.to_global(Vector3.RIGHT*.14))
	if not require(game.resolve_interaction().get("target")==wheel,"Aim at right front wheel"): return
	press_e()
	require(trip.wheel_condition[2]==70 and car.driver.active_action=="wheel" and car.driver.service_wheel==2,"Patch selected wheel by pressing E")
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
