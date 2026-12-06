extends "res://tests/camp_drive.gd"

func scenario() -> void:
	var start := Time.get_ticks_usec()
	game.start_trip(false)
	game.set_quality(1,false)
	print("new game including world reset and town, ms=", (Time.get_ticks_usec()-start)*.001)
	game.hud.hide()
	for visit in 2:
		# Approach on the same road, crossing the 330 m load radius without a chunk shift.
		for arc: float in [435,335,325,55]:
			car.apply_route_pose({"edge_id":"approach","arc_m":arc,"heading":PI,"direction":-1,"lateral_m":0.0})
			var was_present := is_instance_valid(game.town)
			start = Time.get_ticks_usec()
			game.update_environment(0,8.5,0)
			var cost := (Time.get_ticks_usec()-start)*.001
			car._update_camera(1,false)
			await RenderingServer.frame_post_draw
			print("entry=",visit," arc=",arc," had_town=",was_present," now=",is_instance_valid(game.town),
				" update_ms=",cost," presented_ms=",(Time.get_ticks_usec()-start)*.001)
			require(is_instance_valid(game.town)==(arc<330),"Town radius")
