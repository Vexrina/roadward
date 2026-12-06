extends SceneTree

const World := preload("res://scripts/world/world.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var w := World.new()
	root.add_child(w)
	var g = w.graph
	var p: Vector3 = g.nodes["main/4"]
	var axis: Vector3 = (p-g.nodes["main/3"]).normalized()
	var right := axis.cross(Vector3.UP)
	print("junction=",p," edges=",g.adjacency["main/4"])
	w.update_world(-p.z,0,12,p.x)
	var folder := "res://dist/junction"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var label := "before" if "--before" in OS.get_cmdline_user_args() else "after" if "--after" in OS.get_cmdline_user_args() else "current"
	var original := []
	var maximum := -INF
	var minimum := INF
	var csv := FileAccess.open(folder+"/"+label+".csv",FileAccess.WRITE)
	csv.store_line("site,along_m,across_m,x_m,z_m,terrain_m,mesh_top_m,contact_m,ray_m,edge")
	await physics_frame
	await physics_frame
	for along: float in [-8,-4,0,4,8]:
		for i in range(-24,25):
			var q := p+axis*along+right*i*0.5
			record(w,csv,"main/4",q,along,i*0.5)
			if along==0:
				var height := w.ground_height(q.x,q.z)
				original.append(height)
				maximum = maxf(maximum,height)
				minimum = minf(minimum,height)
	if DisplayServer.get_name()!="headless":
		var cam := Camera3D.new()
		root.add_child(cam)
		cam.position = p+Vector3(14,w._design_height(p)+8,13)
		cam.look_at(p+Vector3.UP*w._design_height(p))
		cam.current = true
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(folder+"/"+label+".png")
	w.update_world(0,0,12,0)
	await physics_frame
	await physics_frame
	for along in range(0,61,2):
		for across in range(-5,6):
			record(w,csv,"station",Vector3(across,0,-along),along,across)
	csv.close()
	w.update_world(-p.z,0,12,p.x)
	var error := 0.0
	for i in range(-24,25):
		var q := p+right*i*0.5
		error = maxf(error,absf(w.ground_height(q.x,q.z)-original[i+24]))
	print("restream delta m=",error," transverse range m=",maximum-minimum)
	quit(1 if error>0.001 or (label!="before" and maximum-minimum>0.08) else 0)

func record(w, csv: FileAccess, site:String, q:Vector3, along:float, across:float) -> void:
	var probe := {"height":-INF}
	var key := Vector2i(floori(q.x/w.PATCH_CELL),floori(q.z/w.PATCH_CELL))
	for tri: Array in w._patches.get(key,[]): w._sample_face(probe,Vector2(q.x,q.z),tri)
	var query := PhysicsRayQueryParameters3D.create(q+Vector3.UP*600,q-Vector3.UP*50,w.CONTACT_LAYER)
	var hit: Dictionary = w.get_world_3d().direct_space_state.intersect_ray(query)
	csv.store_csv_line(PackedStringArray([site,str(along),str(across),str(q.x),str(q.z),str(w._terrain_height(q.x,q.z)),str(probe.height),str(w.ground_height(q.x,q.z)),str(hit.position.y if not hit.is_empty() else NAN),str(probe.get("edge_id",""))]))
