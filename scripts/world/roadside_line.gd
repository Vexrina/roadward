extends RefCounted
## Pure geometry used by the chunk worker. Every edge has its own metre grid.
## The strip containing a pole also owns the two outgoing spans, even if
## their endpoints lie in the following strip.
const STEP := 45.0
const START := 35.0
const MARGIN := 7.45
const SAG := .85

var pins := PackedVector3Array()
var poles := []
var wires := []

func _site(world, edge: String, lane: Curve3D, arc: float, point: Vector3) -> Transform3D:
	var forward := lane.sample_baked(arc-1).direction_to(lane.sample_baked(arc+1))
	var axis := Basis.looking_at(forward)
	var foot: Vector3 = point+axis.x*(world._road_width(edge)*.5+MARGIN)
	if absf(foot.x-world.stream_x)>625 or world._in_prival(foot.x,foot.z): return Transform3D.IDENTITY
	var graph = world.graph
	var town: Vector3 = graph.highway_node(roundi(-foot.z/2500.0)*2)
	if foot.distance_squared_to(town)<70*70: return Transform3D.IDENTITY
	for other: String in graph.local_edges(foot,85,false):
		if other!=edge:
			var curve: Curve3D = graph.curves[other]
			if foot.distance_squared_to(curve.get_closest_point(foot))<16*16: return Transform3D.IDENTITY
		for stop: String in graph.edge_stops.get(other,[]):
			var radius := 72.0 if graph.turnouts.has(stop) else 32.0
			if foot.distance_squared_to(graph.stops[stop])<radius*radius: return Transform3D.IDENTITY
	# Leave mountain galleries and the steep outside of a cut unobstructed.
	foot.y = world._terrain_height(foot.x,foot.z)
	if foot.y<world.LAKE_LEVEL+.12 or absf(foot.y-world._design_height(point))>3.5: return Transform3D.IDENTITY
	return Transform3D(axis,foot)

func build(world, edges: Array, origin: Vector3, index: int) -> void:
	poles = []
	wires = []
	var lower: float = index*world.CHUNK
	var upper: float = lower+world.CHUNK
	for edge: String in edges:
		if world.graph.road_class(edge) not in ["highway","country"]: continue
		if edge.ends_with("/bridge") or edge.ends_with("/river"): continue
		var lane: Curve3D = world.graph.curves[edge]
		var length := lane.get_baked_length()
		var previous := Transform3D.IDENTITY
		var owned := false
		for n in maxi(0,1+floori((length-2*START)/STEP)):
			var arc := START+n*STEP
			var point := lane.sample_baked(arc)
			if not owned and (-point.z<lower-13 or -point.z>upper+13 or absf(point.x-world.stream_x)>640):
				continue
			var current := _site(world,edge,lane,arc,point)
			var valid := current!=Transform3D.IDENTITY
			if owned and valid and current.basis.z.dot(previous.basis.z)>.89:
				var mid := previous.origin.lerp(current.origin,.5)
				var clearance: float = mid.y+5.0-world._terrain_height(mid.x,mid.z)
				mid.y = 0
				if clearance>2 and mid.distance_squared_to(lane.get_closest_point(mid))>8*8:
					for pin in pins:
						var a := previous*pin
						var b := current*pin
						var across := (b-a).cross(Vector3.UP).normalized()
						# One curved ribbon for an entire span. Scale and shear its
						# Z axis so both end vertices meet the actual insulators.
						var span := Basis(across,Vector3.UP,a-b)
						wires.append([Transform3D(span,a-origin),Color.WHITE])
			owned = valid and floori(-current.origin.z/world.CHUNK)==index
			if owned:
				poles.append([Transform3D(current.basis,current.origin-origin),Color.WHITE])
			previous = current
