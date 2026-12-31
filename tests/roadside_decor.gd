extends "res://tests/camp_drive.gd"

func scenario() -> void:
	game.journey.route_seed = 107
	game.journey.hour = 9
	game.begin()
	game.hud.hide()
	for edge: String in ["approach","station/farm","mill/river","road/2","trunk/3","trunk/7","tile/0/0/south"]:
		if not require(game.world.graph.ensure_edge(edge),"Road exists "+edge): return
		var curve: Curve3D = game.world.graph.curves[edge]
		var point := curve.sample_baked(curve.get_baked_length()*.5)
		game.world.update_world(-point.z,0,9,point.x)
		await process_frame
		var steel := 0
		var reflectors := 0
		var min_margin := INF
		var patch: Node3D = game.world.chunks[floori(-point.z/game.world.CHUNK)]
		for inst in patch.get_children():
			if not inst is MultiMeshInstance3D or inst.multimesh.mesh!=game.world.shapes[0]: continue
			var batch: MultiMesh = inst.multimesh
			# The dummy rendering server doesn't retain instance transforms.
			var source: Array = []
			if DisplayServer.get_name()=="headless":
				source = game.world._builder._strips[patch.get_meta("key")].batches[0]
			for i in (source.size() if not source.is_empty() else batch.instance_count):
				var xf: Transform3D = source[i][0] if not source.is_empty() else batch.get_instance_transform(i)
				var dims := xf.basis.get_scale()
				var rail := is_equal_approx(dims.x,.14) and is_equal_approx(dims.y,.28)
				var post := dims.is_equal_approx(Vector3(.15,.96,.15))
				var lamp := dims.is_equal_approx(Vector3(.14,5.2,.14))
				if not rail and not post and not lamp: continue
				var p := patch.position+xf.origin
				p.y = 0
				var nearest: String = game.world.graph.nearest(p,"")
				if nearest != edge: continue
				var margin: float = p.distance_to(curve.get_closest_point(p))-game.world._road_width(edge)*.5
				min_margin = minf(min_margin,margin)
				require(absf(margin-1.0)<=.15,"Shoulder offset at "+edge+" = "+str(margin))
				if post or lamp: require(xf.basis.y.normalized().is_equal_approx(Vector3.UP),"Post stays vertical")
				if rail: steel+=1
				else: reflectors+=1
		var cover: Dictionary = game.world.road_cover_at(Vector2(point.x,point.z),edge)
		var region: Dictionary = game.world.region_at(Vector2(point.x,point.z))
		var biome: String = region.biome
		print("edge=",edge," biome=",biome," vegetation=",game.world.RegionSampler.Profiles.profile(region.id).flora," cover=",cover," rail_spans=",steel," posts=",reflectors," min_clear_from_lane_m=",min_margin)
		if steel+reflectors>0: require(min_margin>=.85,"Clear of driven lane")
		if edge=="mill/river": require(steel>0,"Rails on mill river approach")
		if edge=="road/2": require(not cover.has("asphalt"),"Unpaved ridge omits asphalt markings")
	var point := Vector2(0,-95)
	var driest := 1.0
	var wettest := 0.0
	for minute in range(0,1440*8,23):
		var climate: Dictionary = game.world.Weather.sample(point,107,minute,Vector2.UP)
		if climate.wetness>=driest and climate.wetness<=wettest: continue
		game.world.update_world(-point.y,0,(minute%1440)/60.0,point.x,floori(minute/1440.0))
		var shader_wet: float = game.world.road_material.get_shader_parameter("wetness")
		require(is_equal_approx(shader_wet,climate.wetness),"Surface wetness tracks local weather")
		driest=minf(driest,shader_wet)
		wettest=maxf(wettest,shader_wet)
	print("road material wetness min=",driest," max=",wettest)
	require(wettest-driest>.6,"Dry and wet road controls")
