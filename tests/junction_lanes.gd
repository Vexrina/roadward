extends SceneTree

const World = preload("res://scripts/world/world.gd")
var failed := false

func _initialize() -> void:
	call_deferred("run")

func verify(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true

func run() -> void:
	var world := World.new()
	root.add_child(world)
	var graph = world.graph
	var folder := "res://dist/junction-step10"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var csv := FileAccess.open(folder+"/lanes.csv",FileAccess.WRITE)
	csv.store_line("junction,edge,arc_from_node,offset_m,x,z,terrain_m,mesh_top_m,ray_m,winner,paved")
	for junction: String in ["station","fork","main/2","main/4"]:
		var center: Vector3 = graph.nodes[junction]
		world.update_world(-center.z,0,12,center.x)
		await physics_frame
		await physics_frame
		var samples := 0
		var uncovered := 0
		var overlap := 0
		var max_delta := 0.0
		var min_clearance := INF
		var heights := {}
		for edge: String in graph.adjacency[junction]:
			var half: float = world._road_width(edge)*0.5
			for d in range(1,111,3):
				var p: Vector3 = world._outward(junction,edge,d)
				var direction := p.direction_to(world._outward(junction,edge,d+1))
				for ratio: float in [-0.95,-0.5,0,0.5,0.95]:
					var q := p+direction.cross(Vector3.UP)*half*ratio
					var surface: Dictionary = world.surface_at(q.x,q.z)
					var terrain: float = world._terrain_height(q.x,q.z)
					var key := Vector2i(floori(q.x/world.PATCH_CELL),floori(q.z/world.PATCH_CELL))
					var distinct := {}
					for tri: Array in world._patches.get(key,[]):
						var probe := {"height":-INF}
						world._sample_face(probe,Vector2(q.x,q.z),tri)
						if probe.height>-INF:
							distinct[tri[4]]=true
					if not surface.on_road: uncovered+=1
					if distinct.size()>1:
						print('shared ',q,' ',distinct)
						overlap+=1
					min_clearance = minf(min_clearance,surface.height-terrain)
					var ray := PhysicsRayQueryParameters3D.create(q+Vector3.UP*600,q-Vector3.UP*30,world.CONTACT_LAYER)
					var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
					var h: float = hit.position.y if not hit.is_empty() else -INF
					max_delta = maxf(max_delta,absf(surface.height-h))
					csv.store_csv_line(PackedStringArray([junction,edge,str(d),str(half*ratio),str(q.x),str(q.z),str(terrain),str(surface.height),str(h),str(surface.edge_id),str(surface.on_road)]))
					heights[Vector2(q.x,q.z)] = surface.height
					samples+=1
					if junction=="station" and edge=="approach":
						verify(surface.on_road and surface.edge_id=="approach","Lost asphalt width at "+str(q))
		print(junction," ",graph.adjacency[junction]," samples=",samples," overlap=",overlap," uncovered=",uncovered," min_clearance=",min_clearance," max_ray_delta=",max_delta)
		verify(uncovered==0 and max_delta<0.003,"Mesh and contact at "+junction)
		verify(overlap==0,"Overlapping approach faces at "+junction)
		if junction=="main/4":
			# Put the node on the very edge of the visible window. Inspect
			# actual rendered triangles, bypassing analytical cold fallback.
			for direction: int in [-1,1]:
				var offset: float = world.BEHIND*world.CHUNK if direction>0 else -(world.AHEAD+1)*world.CHUNK
				world.update_world(-center.z+offset,0,12,center.x)
				var boundary_error := 0.0
				var boundary_samples := 0
				for q: Vector2 in heights:
					var z := (q.y-center.z)*direction
					if z>-.01 or z < -13: continue
					var key := Vector2i(floori(q.x/world.PATCH_CELL),floori(q.y/world.PATCH_CELL))
					var visible := {"height":-INF}
					for tri: Array in world._patches.get(key,[]): world._sample_face(visible,q,tri)
					boundary_error = maxf(boundary_error,absf(visible.height-heights[q]))
					boundary_samples+=1
				print("  one neighbour removed: ",boundary_samples," visible road points, delta=",boundary_error)
				verify(boundary_error<0.0001 and boundary_samples>10,"No cut into loaded strip")
		world.update_world(12000,0,12,0)
		var max_cold := 0.0
		for q: Vector2 in heights:
			max_cold = maxf(max_cold,absf(world.ground_height(q.x,q.y)-heights[q]))
		world.update_world(-center.z,0,12,center.x)
		var max_reload := 0.0
		for q: Vector2 in heights:
			max_reload = maxf(max_reload,absf(world.ground_height(q.x,q.y)-heights[q]))
		print("  absent and restreamed deltas ",max_cold," / ",max_reload)
		verify(max_reload<0.001 and max_cold<0.001,"Deterministic unloaded and loaded contacts at "+junction)
	# The regional asphalt/gravel transition lies on a normal trunk span.
	var transition: Curve3D = graph.curves["trunk/5"]
	var blends := 0
	for d in range(0,int(transition.get_baked_length())-1,2):
		var p := transition.sample_baked(d)
		var right := p.direction_to(transition.sample_baked(d+1)).cross(Vector3.UP)
		var asphalt: float = world.road_cover_at(Vector2(p.x,p.z),"trunk/5").get("asphalt",0.0)
		if asphalt<=.01 or asphalt>=.99: continue
		blends += 1
		world.update_world(-p.z,0,12,p.x)
		for ratio: float in [-0.98,0,0.98]:
			var q: Vector3 = p+right*ratio*world._road_width("trunk/5")*.5
			var contact: Dictionary = world.surface_at(q.x,q.z)
			verify(contact.on_road and contact.edge_id=="trunk/5","Regional cover preserves road width")
	verify(blends>5,"Crossed regional surface blend")
	print("regional cover: ",blends," mixed arc samples")
	# These two roads pass 24.6 m apart without sharing a graph node.
	graph.ensure_edge("road/29")
	var ridge: Curve3D = graph.curves["road/29"]
	var loop: Curve3D = graph.curves["loop/26"]
	var p := ridge.sample_baked(462)
	var q := loop.get_closest_point(p)
	var median := p.lerp(q,.5)
	world.update_world(-median.z,0,12,median.x)
	verify(p.distance_to(q)>24 and p.distance_to(q)<25,"Parallel verge test spacing")
	verify(not world.surface_at(median.x,median.z).on_road,"Separate unrelated road verges")
	print("road/29 at 462m and loop/26: gap between axes ",p.distance_to(q)," m")
	csv.close()
	world.free()
	quit(1 if failed else 0)
