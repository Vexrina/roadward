extends SceneTree
## Verify the imported assets on the same streaming path as the car.
const World := preload("res://scripts/world/world.gd")
const Models := preload("res://scripts/world/roadside_models.gd")
var failures := 0

func _init() -> void:
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	if ok: return
	push_error(label)
	failures += 1

func _test() -> void:
	var world := World.new()
	root.add_child(world)
	# Consecutive physics ticks can finish this entire test before the first
	# draw. Let the renderer initialise the sky radiance textures first.
	if DisplayServer.get_name()!="headless": await RenderingServer.frame_post_draw
	var pins: PackedVector3Array = world._builder._line.pins
	check(pins.size()==2 and pins[0].x<0 and pins[1].x>0 and pins[0].y>5 and pins[1].y>5,"Two exported wire anchors in metres")
	for index in [Models.PINE,Models.BUSH,Models.SCRUB,Models.POLE]:
		var mesh: Mesh = world.shapes[index]
		check(mesh.get_surface_count()==1 and mesh.get_aabb().size.y>.35,"Batched GLB %d" % index)
		var data := mesh.surface_get_arrays(0)
		var colors: PackedColorArray = data[Mesh.ARRAY_COLOR]
		check(colors.size()==data[Mesh.ARRAY_VERTEX].size() and colors.size()>0,"Preserved Blender paint")
	world.update_world(660,0,9,0)
	await physics_frame
	await physics_frame
	var contacts := PackedVector3Array()
	var wires: Array[Transform3D] = []
	var posts := PackedVector3Array()
	var highest := -INF
	var lowest := INF
	var line_batches := 0
	var edge: Curve3D = world.graph.curves.main
	for index: int in world.chunks:
		var chunk: Node3D = world.chunks[index]
		var strip: Dictionary = world._builder._strips[chunk.get_meta("key")]
		lowest = minf(lowest,index*world.CHUNK)
		highest = maxf(highest,(index+1)*world.CHUNK)
		for batch in chunk.get_children():
			if batch is MultiMeshInstance3D and batch.multimesh.mesh==world.shapes[Models.WIRE]:
				line_batches += 1
				check(batch.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"Cable batch casts no block shadows")
		for entry: Array in strip.line[0]:
			var xf: Transform3D = entry[0].translated(chunk.position)
			var foot := xf.origin
			check(floori(-foot.z/world.CHUNK)==index and not posts.has(foot),"Unique owning strip")
			posts.append(foot)
			check(xf.basis.y.is_equal_approx(Vector3.UP),"Poles stay upright")
			check(absf(foot.y-world.ground_height(foot.x,foot.z))<.08,"Pole meets actual ground")
			for pin in pins: contacts.append(xf*pin)
			var plan := Vector3(foot.x,0,foot.z)
			if plan.distance_to(edge.get_closest_point(plan))<13:
				var margin := plan.distance_to(edge.get_closest_point(plan))-world._road_width("main")*.5
				check(absf(margin-Models.Line.MARGIN)<.15,"Utility line outside the drivable shoulder")
		for entry: Array in strip.line[1]: wires.append(entry[0].translated(chunk.position))
	check(posts.size()>=8 and wires.size()>=10 and line_batches>=3,"Streaming populates poles and spans")
	var crossed := 0
	for span in wires:
		var start := span.origin
		var end := span*Vector3.FORWARD
		if -end.z<lowest or -end.z>=highest or absf(end.x)>620: continue
		var a := false
		var b := false
		for point in contacts:
			if point.distance_to(start)<.01: a = true
			if point.distance_to(end)<.01: b = true
		check(a and b,"Cable actually ends at both Blender insulators")
		if floori(-start.z/world.CHUNK)!=floori(-end.z/world.CHUNK): crossed+=1
		var mid := span*Vector3(0,-Models.Line.SAG,-.5)
		check(absf(start.lerp(end,.5).y-mid.y-Models.Line.SAG)<.005,"Sag is independent of grade")
	check(crossed>=2,"Wire crosses a streaming boundary")
	var ray := PhysicsRayQueryParameters3D.create(posts[0]+Vector3(-.5,1,0),posts[0]+Vector3(.5,1,0),2)
	check(not world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"Physical contact with the pole")
	world.update_world(9300,0,9,688)
	var counts := {}
	var first := {}
	for index: int in world.chunks:
		var seen := {}
		for batch in world.chunks[index].get_children():
			if not batch is MultiMeshInstance3D: continue
			var shape := world.shapes.find(batch.multimesh.mesh)
			if shape not in [Models.PINE,Models.SCRUB,Models.BUSH]: continue
			check(not seen.has(shape),"One draw batch for each plant mesh per strip")
			seen[shape] = true
			check(batch.material_override==world.rooted_material and batch.multimesh.use_custom_data,"Seasonal colour data")
			counts[shape] = counts.get(shape,0)+batch.multimesh.instance_count
		var key: Vector2i = world.chunks[index].get_meta("key")
		first[key] = world._builder._strips[key].plants.hash()
	for shape in [Models.PINE,Models.SCRUB,Models.BUSH]:
		check(counts.get(shape,0)>0,"Forest contains model %d" % shape)
	world.update_world(660,0,9,0)
	world.update_world(9300,0,22,688,24)
	for key: Vector2i in first:
		check(world._builder._strips[key].plants.hash()==first[key],"Repeatable placement after reload")
	var playback := preload("res://tests/audio_release.gd").new(world)
	world.free()
	check(await playback.released(self),"Mixer released the roadside ambience")
	print("Roadside 0.7 · poles ",posts.size()," cables ",wires.size()," across seams ",crossed," plants ",counts," failures ",failures)
	quit(1 if failures else 0)
