extends SceneTree

const World := preload("res://scripts/world/world.gd")
var errors := 0

func _init() -> void:
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		errors += 1

func _test() -> void:
	var builder := preload("res://scripts/world/chunk_geometry.gd").new()
	var band := Vector2i(0,8)
	builder.prepare(band,107,false,false,true)
	builder.prepare(band,107,false,false,false)
	check(builder.strip_hits==1 and not builder.prepared.land_faces.is_empty(),"Reused road gains near collisions")
	builder.prepare(band,108,false,false,false)
	builder.prepare(band,108,true,false,false)
	builder.prepare(band,108,true,true,false)
	check(builder.strip_hits==1,"Seed, boundary and town changes invalidate strips")
	builder.free()
	var world := World.new()
	root.add_child(world)
	world.max_chunks_per_frame = 1
	for step in 12:
		world.configure(107+step,step%2==0)
		var heading := Vector2.UP if step%2==0 else Vector2.DOWN
		world.stream_world(step*125,0,9,step*250,0,heading)
		await process_frame
	world.configure(107,false)
	world.stream_budget_usec = 1
	world.stream_world(2250,0,9)
	var partial_site := false
	for frame in 300:
		await process_frame
		if not world._assembling: continue
		for child in world._assembling.get_children():
			if child is World.StopSite and not child.plan.is_empty() and not child.batches.is_empty():
				partial_site = true
				break
		if partial_site: break
	check(partial_site,"Station assembly yields between foundation and furnishings")
	world.stream_budget_usec = 4000
	world.stream_world(4000,0,9,1250,0,Vector2.DOWN)
	for frame in 300:
		await process_frame
		check(world._added<=1,"Per-frame limit")
		if not world.streaming(): break
	check(not world.streaming() and world.chunks.size()==7,"Newest window completed")
	check(not world.chunks.has(20),"Discard partially built station after changing direction")
	for key: Vector2i in world._requested:
		check(key.x==5 and key.y>=28 and key.y<=34,"Requested lateral band and heading")
		check(world._active.get(key)==world._requested[key],"Stale worker output discarded")
		var chunk: Node3D = world.chunks[key.y]
		check(chunk.is_inside_tree(),"Completed chunk mounted")
		if key.y<30: check(chunk.find_children("*","CollisionShape3D",true,false).is_empty(),"No distant collisions")
	world.stream_world(2250,0,9)
	world.update_world(0,0,9)
	check(not world.streaming() and world.chunks.has(0),"Explicit loading supersedes worker")
	world.stream_world(5000,0,9)
	world.free()
	print("Stream queue failures: ",errors)
	quit(1 if errors else 0)
