extends SceneTree

const World := preload("res://scripts/world/world.gd")

func _init() -> void:
	call_deferred("_test")

func _test() -> void:
	var w := World.new()
	root.add_child(w)
	var failures := 0
	var peak := 0.0
	for boundary in [0,4,10,15,20,30,40,48]:
		var z: float = -boundary*w.CHUNK
		var x := w.graph.highway_node(boundary*w.CHUNK/w.graph.CELL).x
		w.update_world(-z,0,9,x)
		var before := []
		for i in 100: before.append(w.ground_height(x+(i-50)*.25,z))
		w.update_world(-z+1500,0,9,x+1000)
		w.update_world(-z,0,9,x)
		for i in 100:
			peak = maxf(peak,absf(w.ground_height(x+(i-50)*.25,z)-before[i]))
		if boundary!=30: continue
		await physics_frame
		await physics_frame
		for i in range(-40,41):
			for shift in [-.05,-.009,0,.009,.05]:
				var p := Vector3(x+i*.1,0,z+shift)
				var surface := w.surface_at(p.x,p.z)
				var query := PhysicsRayQueryParameters3D.create(p+Vector3.UP*300,p-Vector3.UP*10,4)
				var hit := w.get_world_3d().direct_space_state.intersect_ray(query)
				if not surface.on_road or hit.is_empty() or absf(hit.position.y-surface.height)>.003: failures += 1
	if peak>.001 or failures: push_error("Road seam lost contact or changed height")
	print("Reloaded 8 seams x 100 samples, peak delta ",peak," m, missing wheel contacts ",failures)
	w.free()
	quit(1 if peak>.001 or failures else 0)
