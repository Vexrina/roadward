extends SceneTree

const World := preload("res://scripts/world/world.gd")
var failed := false

func _init() -> void:
	call_deferred("_benchmark" if "--benchmark" in OS.get_cmdline_user_args() else "_test")

# Run with a real renderer, --resolution 1280x720 --disable-vsync -- --benchmark.
func _benchmark() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The rendering benchmark requires a display")
		quit(1)
		return
	var world := World.new()
	root.add_child(world)
	var camera := Camera3D.new()
	camera.far = 600
	root.add_child(camera)
	camera.make_current()
	var frame_ms: Array[float] = []
	var max_calls := 0
	var max_video := 0.0
	var max_ram := 0.0
	var previous := Time.get_ticks_usec()
	for i in 420:
		var distance := floori(maxi(0, i-60)/36.0)*750.0 + fposmod(i,36)*0.45
		world.update_world(distance,0,9.0)
		camera.position = Vector3(2.2,3.8,8-distance)
		camera.look_at(Vector3(0,0.95,-12-distance))
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i >= 60:
			frame_ms.append((now-previous)/1000.0)
			max_calls = maxi(max_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			max_video = maxf(max_video, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
			max_ram = maxf(max_ram, Performance.get_monitor(Performance.MEMORY_STATIC))
		previous = now
	frame_ms.sort()
	print("GPU: ", RenderingServer.get_video_adapter_name(), " | ", root.size, " | ", RenderingServer.get_current_rendering_method())
	print("360 road frames: median %.2f ms; p95 %.2f ms; maximum %.2f ms; maximum draw calls %d; highest reported GPU %.1f MiB, static engine allocator %.1f MiB" % [frame_ms[180],frame_ms[341],frame_ms.back(),max_calls,max_video/1048576.0,max_ram/1048576.0])
	camera.free()
	world.free()
	quit()

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true

func _test() -> void:
	var world := World.new()
	root.add_child(world)
	var expected := world.AHEAD + world.BEHIND + 1
	var camp_point := world.camp_position()
	var stop_id := world.camp_id()
	var branch := Vector3(world.camp_road_x(115),0,-115)
	check(world.route_at(branch,"main") == "camp","Side road projection at camp")
	check(world.route_at(Vector3(0,0,-115),"camp") == "main","Trunk road projection")
	check(world.route_at(Vector3(0,0,-45.1),"main") == "main","Junction continuity")
	check(is_zero_approx(world.camp_road_x(45)) and is_zero_approx(world.camp_road_x(185)),"Continuous junctions")
	world.world_seed += 1
	check(world.camp_id() != stop_id and world.camp_position() != camp_point,"Seed changes branch layout and identity")
	world.world_seed -= 1
	world.update_world(0,0,9)
	var initial: MultiMesh = world.chunks[0].find_children("*","MultiMeshInstance3D",false,false)[0].multimesh
	var first := initial.get_instance_transform(initial.instance_count - 1)
	var initial_count := initial.instance_count
	initial = null
	var peak_usec := 0
	var start := Time.get_ticks_usec()
	for i in 200:
		var before := Time.get_ticks_usec()
		world.update_world(i * world.CHUNK, 0, fposmod(i * 0.83,24))
		peak_usec = maxi(peak_usec, Time.get_ticks_usec() - before)
		check(world.chunks.size() == expected, "Unbounded chunk count")
		check(world.get_child_count() == expected + 4, "Orphan chunk retained")
	check(not world.chunks.has(0), "Old chunk retained")
	world.update_world(0,0,9)
	check(world.camp_position() == camp_point and world.camp_id() == stop_id,"Camp persisted across streaming")
	var regenerated: MultiMesh = world.chunks[0].find_children("*","MultiMeshInstance3D",false,false)[0].multimesh
	check(regenerated.instance_count == initial_count, "Regenerated prop count changed")
	check(regenerated.get_instance_transform(initial_count-1).is_equal_approx(first), "Regenerated transform changed")
	var seen := {}
	for i in 10:
		seen[world.biome_name(i*750,0)] = true
	check(seen.size() == 10, "Missing biome")
	world.update_world(500,0,12)
	check(world.rain.visible, "Rain did not activate")
	var energy := world.sun.light_energy
	world.update_world(500,0,0)
	check(world.sun.light_energy < energy, "Night light failed")
	world.update_world(500,1,12)
	check(not world.rain.visible, "Route did not update weather")
	world.set_camp(500,1,true,true)
	check(world.camp != null and world.camp.get_child_count() == 4, "Camp furniture missing")
	var saved_id := world.camp.get_instance_id()
	world.set_camp(500,1,true,true)
	check(world.camp.get_instance_id() == saved_id, "Unchanged camp was rebuilt")
	world.update_world(7000,1,12)
	check(world.camp == null, "Distant camp not unloaded")
	world.update_world(500,1,12)
	check(world.camp != null, "Camp not restored")
	await physics_frame
	await physics_frame
	var ray := PhysicsRayQueryParameters3D.create(Vector3(7,1,-496.2),Vector3(10,1,-496.2),2)
	check(not world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"Traveler body missing")
	print("World streaming: 200 chunks, ", expected, " active; elapsed ", (Time.get_ticks_usec()-start)/1000, " ms; peak chunk step ",peak_usec," us")
	world.free()
	quit(1 if failed else 0)

