extends SceneTree

const Geometry := preload("res://scripts/world/chunk_geometry.gd")
const Junction := preload("res://scripts/world/junction_mesh.gd")
const PIXEL := .47
const SIZE := 74
const OFFSET := Vector2(.412,.593)
var errors := 0
var checked := 0
var pixels := 0

class Synthetic extends Geometry:
	var widths := {}
	func _road_width(id: String) -> float: return widths[id]
	func _terrain_height(_x: float,_z: float) -> float: return -.25
	func _design_height(_p: Vector3) -> float: return 0
	func _road_cover(_xz: Vector2,_edge_id: String,_region: Dictionary) -> Dictionary: return {"asphalt":1.0}

func _init() -> void:
	call_deferred("_test")

func _project(p: Vector3, center: Vector3) -> Vector2:
	return Vector2(p.x-center.x,p.z-center.z)/PIXEL+Vector2.ONE*SIZE*.5-OFFSET

func _raster(tri: Array, center: Vector3, map: PackedInt32Array, height: PackedFloat32Array) -> void:
	var a := _project(tri[0],center)
	var b := _project(tri[1],center)
	var c := _project(tri[2],center)
	var low := a.min(b).min(c).ceil().max(Vector2.ZERO)
	var high := a.max(b).max(c).floor().min(Vector2.ONE*(SIZE-1))
	for y in range(int(low.y),int(high.y)+1):
		for x in range(int(low.x),int(high.x)+1):
			var q := Vector2(x,y)
			if (b-a).cross(q-a)<0 or (c-b).cross(q-b)<0 or (a-c).cross(q-c)<0: continue
			var index := y*SIZE+x
			map[index] += 100 if tri[9] else 1
			var d := (q-a)*PIXEL
			var n: Vector3 = tri[3]
			height[index] = tri[0].y-(d.x*n.x+d.y*n.z)/n.y

func _verify(world: Geometry, node: String, sample: int) -> void:
	var center: Vector3 = world.graph.nodes[node]
	var mesh = Junction.build(world,node)
	var map := PackedInt32Array()
	var height := PackedFloat32Array()
	map.resize(SIZE*SIZE)
	height.resize(SIZE*SIZE)
	for edge: String in mesh.chunk_spans:
		for spans: Dictionary in mesh.chunk_spans[edge].values():
			for triangles: Array in spans.values():
				for triangle: Array in triangles:
					_raster(triangle,center,map,height)
	var arms := []
	for edge: String in world.graph.adjacency[node]:
		arms.append([center.direction_to(world._outward(node,edge,8)),world._road_width(edge)*.5])
	for index in map.size():
		var q := (Vector2(index%SIZE,index/SIZE)+OFFSET-Vector2.ONE*SIZE*.5)*PIXEL
		var point := Vector3(q.x,0,q.y)
		var inside := false
		for arm: Array in arms:
			var along: float = point.dot(arm[0])
			if along<=0 or along>15: continue
			var dist: float = (point-arm[0]*along).length()
			if dist<arm[1]-(.01 if world is Synthetic else .45):
				inside = true
				break
		if not inside: continue
		pixels += 1
		var ground := world._terrain_height(center.x+q.x,center.z+q.y)
		if map[index]!=1 or ground>height[index]+.001:
			if errors<6: push_error("Junction %s case %d at %s: coverage %d height %.4f ground %.4f" % [node,sample,q,map[index],height[index],ground])
			errors += 1
			break
	checked += 1

func _test() -> void:
	var world := Geometry.new()
	for id in ["station","fork","join","main/2","main/4"]:
		_verify(world,id,-1)
	world.free()
	var synth := Synthetic.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 66022
	for test in 500:
		var count := 2+test%4
		var angle := rng.randf_range(-PI,PI)
		var spread := deg_to_rad(rng.randf_range(15.0,180.0))
		if test<2: spread = deg_to_rad(15.0 if test==0 else 180.0)
		var node := "hub"
		synth.graph.adjacency[node] = []
		synth._junction_planes.clear()
		for i in count:
			var id := "arm%d" % i
			var curve := Curve3D.new()
			curve.add_point(Vector3.ZERO)
			curve.add_point(Vector3(sin(angle),0,cos(angle))*300)
			synth.graph._register(id,node,id,curve)
			synth.widths[id] = rng.randf_range(4.5,10.5)
			angle += spread if i==0 else (TAU-spread)/(count-1)
		_verify(synth,node,test)
	synth.free()
	print("Top-down coverage: ",checked," junctions, ",pixels," lane pixels, failures ",errors)
	quit(1 if errors else 0)
