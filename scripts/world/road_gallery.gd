extends RefCounted

const HALF_SPANS := 7
const HEIGHT := 6.4
const Regions := preload("res://scripts/world/region_sampler.gd")

static func eligible(world, id: String, points: PackedVector3Array) -> bool:
	if points.size() < 80: return false
	var center := points[points.size() >> 1]
	if Regions.terrain_sample(Vector2(center.x,center.z),world.world_seed).id != 5: return false
	for stop in world.graph.edge_stops.get(id,[]):
		if center.distance_squared_to(world.graph.stops[stop]) < 88*88: return false
	for other: String in world.graph.local_edges(center,74,false):
		if other == id: continue
		var curve: Curve3D = world.graph.curves[other]
		if center.distance_squared_to(curve.get_closest_point(center)) < 74*74: return false
	return true

static func append_span(world, batches: Array, origin: Vector3, id: String, points: PackedVector3Array,
		i: int, half: float, a: Array, b: Array, _region: int) -> bool:
	var relative := i - (points.size() >> 1)
	if relative < -HALF_SPANS or relative >= HALF_SPANS or not id.begins_with("trunk/"): return false
	if not eligible(world,id,points): return false
	var start: Vector3 = (a[2]+a[5])*.5-origin
	var end: Vector3 = (b[2]+b[5])*.5-origin
	var axis := Basis.looking_at(end-start)
	var center := (start+end)*.5
	var length := start.distance_to(end)
	var wall := half+1.15
	var beam := Color("797c73")
	var roof := axis.scaled_local(Vector3(2*wall+1.8,.46,length+.24))
	batches[0].append([Transform3D(roof,center+Vector3.UP*HEIGHT),beam])
	var rail := axis.scaled_local(Vector3(.56,HEIGHT+2.6,length+.22))
	var wall_pose := Transform3D(rail,center-axis.x*wall+Vector3.UP*(HEIGHT-2.6)*.5)
	batches[0].append([wall_pose,Color("655f57")])
	var post := axis.scaled_local(Vector3(.61,HEIGHT+2.6,.65))
	var post_pose := Transform3D(post,start+axis.x*wall+Vector3.UP*(HEIGHT-2.6)*.5)
	batches[0].append([post_pose,beam])
	# Store collision poses once per batch so ordinary chunks need no per-object scan.
	var first: Array = batches[0][0]
	if first.size()==2: first.append([])
	first[2].append(wall_pose)
	first[2].append(post_pose)
	var arch := axis.scaled_local(Vector3(2*wall+.6,.42,.68))
	batches[0].append([Transform3D(arch,start+Vector3.UP*(HEIGHT-.39)),Color("484b4a")])
	for side in [-1,1]:
		var insert := axis.scaled_local(Vector3(.19,.62,.75))
		var at: Vector3 = start+axis.x*(wall-.32)*side+Vector3.UP*1.04
		batches[0].append([Transform3D(insert,at),Color("f7c470")])
	return true

static func add_collision(parent: Node3D, entries: Array) -> void:
	if entries.is_empty() or entries[0].size()<3: return
	var body := StaticBody3D.new()
	body.name = "Gallery"
	body.collision_layer = 2
	body.collision_mask = 0
	for pose: Transform3D in entries[0][2]:
		var shape := BoxShape3D.new()
		shape.size = pose.basis.get_scale()
		var index := body.create_shape_owner(body)
		body.shape_owner_add_shape(index,shape)
		body.shape_owner_set_transform(index,pose.orthonormalized())
	parent.add_child(body)

static func enclosure(world, id: String, arc: float, lateral: float) -> float:
	if lateral>6.0 or not id.begins_with("trunk/") or not world.graph.curves.has(id): return 0.0
	var curve: Curve3D = world.graph.curves[id]
	var points := curve.get_baked_points()
	var middle := points.size() >> 1
	if points.size()<80 or absf(arc-curve.get_closest_offset(points[middle]))>64: return 0.0
	if not eligible(world,id,points): return 0.0
	var start := curve.get_closest_offset(points[middle-HALF_SPANS])
	var end := curve.get_closest_offset(points[middle+HALF_SPANS])
	return smoothstep(-3,6,minf(arc-start,end-arc))
