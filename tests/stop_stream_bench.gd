extends "res://tests/camp_drive.gd"

# A fixed sequence of observer poses removes driving and frame-rate feedback
# from the comparison. Measure synchronous generation and the presented frame.
class ProfileWorld extends "res://scripts/world/world.gd":
	var terrain_us := 0
	var roads_us := 0
	var decor_us := 0
	var chunks_built := 0
	func _make_chunk(index: int, route: int) -> Node3D:
		chunks_built += 1
		return super._make_chunk(index,route)
	func _terrain_mesh(node: Node3D,index: int) -> void:
		var start := Time.get_ticks_usec()
		super._terrain_mesh(node,index)
		terrain_us += Time.get_ticks_usec()-start
	func _road(mesh: SurfaceTool,trim: SurfaceTool,origin: Vector3,index: int,id: String,batches: Array = []) -> bool:
		var start := Time.get_ticks_usec()
		var result := super._road(mesh,trim,origin,index,id,batches)
		roads_us += Time.get_ticks_usec()-start
		return result
	func _roadside(batches: Array, origin: Vector3, id: String, span: int, half: float, bank: float, a: Array, b: Array) -> void:
		var start := Time.get_ticks_usec()
		super._roadside(batches,origin,id,span,half,bank,a,b)
		decor_us += Time.get_ticks_usec()-start

func scenario() -> void:
	var profile := "--profile" in OS.get_cmdline_user_args()
	if profile:
		game.world.free()
		game.world = ProfileWorld.new()
		game.world.trip = game.journey
		car.road_world = game.world
		game.add_child(game.world)
	game.journey.route_seed = 107
	game.journey.hour = 8.5
	game.begin()
	game.hud.hide()
	game.set_quality(1,false)
	var elapsed := PackedFloat64Array()
	var frames := PackedFloat64Array()
	var graphics := DisplayServer.get_name()!="headless"
	for visit in 2:
		for i in 49:
			var meters := i * 125.0
			var graph = game.world.graph
			var edge: String = graph.legacy_edge(graph.highway_node(meters/1250.0),"main")
			var curve: Curve3D = graph.curves[edge]
			var point := curve.get_closest_point(Vector3(graph.center_x(meters,edge),0,-meters))
			var arc := curve.get_closest_offset(point)
			var forward := curve.sample_baked(maxf(0,arc-1)).direction_to(curve.sample_baked(minf(curve.get_baked_length(),arc+1)))
			if profile:
				game.world.terrain_us = 0
				game.world.roads_us = 0
				game.world.decor_us = 0
				game.world.chunks_built = 0
			var start := Time.get_ticks_usec()
			game.world.update_world(-point.z,0,8.5,point.x)
			var cost := (Time.get_ticks_usec()-start)*0.001
			car.apply_route_pose({"edge_id":edge,"arc_m":arc,"heading":atan2(-forward.x,-forward.z),"direction":1,"lateral_m":0.0})
			car._update_camera(1,false)
			if graphics: await RenderingServer.frame_post_draw
			else: await process_frame
			if visit==1:
				if profile:
					print("shift_m=",meters," stream_ms=",cost," chunks=",game.world.chunks_built,
						" terrain_ms=",game.world.terrain_us*.001," roads_ms=",game.world.roads_us*.001," including_decor_ms=",game.world.decor_us*.001)
				else: print("shift_m=",meters," stream_ms=",cost)
				elapsed.append(cost)
				frames.append((Time.get_ticks_usec()-start)*0.001)
	elapsed.sort()
	frames.sort()
	print("seed=107 shifts=",elapsed.size()," stream median_ms=",elapsed[24]," p95_ms=",elapsed[46],
		" frame median_ms=",frames[24]," p95_ms=",frames[46]," viewport=",root.size)
