extends "res://tests/camp_drive.gd"

func scenario() -> void:
	game.journey.route_seed = 107
	game.journey.hour = 8.5
	game.begin()
	game.hud.hide()
	var road: Curve3D = game.world.graph.curves["station/farm"]
	for tick in 340:
		var arc := road.get_closest_offset(Vector3(car.position.x,0,car.position.z))
		var goal := road.sample_baked(arc+6) if arc>22 else Vector3(0,0,-arc-6)
		var heading: Vector3 = car.position.direction_to(goal)
		var steering := -angle_difference(car.rotation.y,atan2(-heading.x,-heading.z))*2.5
		control("rw_left",-steering)
		control("rw_right",steering)
		control("rw_gas",1.0 if car.speed < 12 else 0.1)
		game._physics_process(1.0/30)
		await process_frame
	for action in ["rw_left","rw_right","rw_gas"]: control(action,0)
	print("junction film exit ",car.route_pose())
	require(game.journey.segment_id=="station/farm" and car.wheel_contacts==4,"Film follows farm exit")
