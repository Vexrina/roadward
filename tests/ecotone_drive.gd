extends "res://tests/camp_drive.gd"

const Regions := preload("res://scripts/world/region_sampler.gd")

func scenario() -> void:
	game.journey.route_seed = 107
	game.begin()
	var directory := "res://dist/regions"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	var first := "trunk/5"
	var last := "trunk/7"
	var roads := [first,"trunk/6",last]
	var graph = game.world.graph
	var first_arc := 15.0
	var last_arc := 290.0
	var start: Vector3 = graph.curves[first].sample_baked(first_arc)
	var tip: Vector3 = graph.curves[last].sample_baked(last_arc)
	car.reset_pose(-start.z)
	game.world.update_world(-start.z,0,12,start.x)
	var direction: Vector3 = start.direction_to(graph.curves[first].sample_baked(first_arc+1.0))
	car.apply_route_pose({"edge_id":first,"arc_m":first_arc,"lateral_m":0.0,"direction":1,"heading":atan2(-direction.x,-direction.z),"x":start.x,"z":start.z})
	var csv := FileAccess.open(directory+"/transect.csv",FileAccess.WRITE)
	csv.store_line("edge,arc_m,route_m,x_m,z_m,steppe,forest,asphalt")
	var meters := 0.0
	var boundary := []
	var hardtop := []
	var stages := []
	for edge: String in roads:
		var curve: Curve3D = graph.curves[edge]
		var lo := roundi(first_arc) if edge==first else 0
		var hi := roundi(last_arc) if edge==last else roundi(curve.get_baked_length())
		for arc in range(lo,hi+1,2):
			var p := curve.sample_baked(arc)
			var r := Regions.sample(Vector2(p.x,p.z),107)
			var forest := float(r.weights.get("Хвойный лес",0))
			var asphalt := float(game.world.road_cover_at(Vector2(p.x,p.z),edge).get("asphalt",0))
			if forest>0.0 and forest<1.0: boundary.append(meters+arc-lo)
			if asphalt>0.0 and asphalt<1.0: hardtop.append(meters+arc-lo)
			if (stages.size()==0 and forest<0.001) or (stages.size()==1 and forest>=0.5) or (stages.size()==2 and forest>0.999):
				stages.append([p,curve.sample_baked(minf(arc+10,curve.get_baked_length()))])
			csv.store_csv_line(PackedStringArray([edge,str(arc),str(meters+arc-lo),str(p.x),str(p.z),str(r.weights.get("Степь",0)),str(forest),str(asphalt)]))
		meters += hi-lo
	csv.close()
	print("route ",start," -> ",tip," length ",meters," ecotone ",boundary.front(),"..",boundary.back()," road ",hardtop.front(),"..",hardtop.back())
	require(stages.size()==3,"Drive starts in steppe and ends in forest")
	for repeat in 2:
		if repeat>0:
			game.world.update_world(0,0,12,0)
			game.journey.hour = 6.25
			game.journey.elapsed = 0.0
			game.journey.tires = 90.0
			game.world.update_world(-start.z,0,6.25,start.x)
			car.reset_pose(-start.z)
			car.apply_route_pose({"edge_id":first,"arc_m":first_arc,"lateral_m":0.0,"direction":1,"heading":atan2(-direction.x,-direction.z),"x":start.x,"z":start.z})
		await follow(roads,first_arc,last_arc)
		car.rotation.y += PI
		roads.reverse()
		await follow(roads,last_arc,first_arc,true)
		roads.reverse()
	if DisplayServer.get_name()!="headless":
		car.hide()
		game.hud.hide()
		var cam := Camera3D.new()
		root.add_child(cam)
		cam.current = true
		for i in stages.size():
			var p: Vector3 = stages[i][0]
			game.world.update_world(-p.z,0,12,p.x)
			cam.position = p+Vector3.UP*(game.world.ground_height(p.x,p.z)+1.55)
			var ahead: Vector3 = stages[i][1]
			cam.look_at(ahead+Vector3.UP*(game.world.ground_height(ahead.x,ahead.z)+1.4))
			await RenderingServer.frame_post_draw
			require(root.get_texture().get_image().save_png(directory+"/route-%d.png"%i)==OK,"Save regional view")
		cam.free()
