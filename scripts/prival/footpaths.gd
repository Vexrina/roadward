extends NavigationRegion3D

var grid := AStarGrid2D.new()
var routes := {}
const BOUNDS := Rect2i(12,-21,48,61)

func build(houses: Dictionary) -> void:
	grid.region = BOUNDS
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for id in houses:
		var at := Vector2i(houses[id][1])
		var half := Vector2i(4,4)
		grid.fill_solid_region(Rect2i(at-half,half*2+Vector2i.ONE))
	grid.fill_solid_region(Rect2i(12,-4,9,9))
	grid.fill_solid_region(Rect2i(44,25,4,4))
	grid.fill_solid_region(Rect2i(30,4,3,2))
	grid.fill_solid_region(Rect2i(19,5,2,2))
	var mesh := NavigationMesh.new()
	var vertices := PackedVector3Array()
	var stride := BOUNDS.size.x+1
	for z in range(BOUNDS.position.y,BOUNDS.end.y+1):
		for x in range(BOUNDS.position.x,BOUNDS.end.x+1):
			vertices.append(Vector3(x-0.5,0,z-0.5))
	mesh.vertices = vertices
	for z in BOUNDS.size.y:
		for x in BOUNDS.size.x:
			if grid.is_point_solid(BOUNDS.position+Vector2i(x,z)): continue
			var index := z*stride+x
			mesh.add_polygon(PackedInt32Array([index,index+1,index+stride+1,index+stride]))
	navigation_mesh = mesh

func _open(point: Vector2) -> Vector2i:
	var cell := Vector2i(point.round())
	if not grid.is_point_solid(cell): return cell
	for offset in [Vector2i.UP,Vector2i.DOWN,Vector2i.LEFT,Vector2i.RIGHT]:
		if not grid.is_point_solid(cell+offset): return cell+offset
	return cell

func between(start: Vector2, finish: Vector2, t: float) -> Vector2:
	if t<=0 or start==finish: return start
	if t>=1: return finish
	var key := Vector4(start.x,start.y,finish.x,finish.y)
	if not routes.has(key):
		var path := grid.get_point_path(_open(start),_open(finish))
		path.insert(0,start)
		path.append(finish)
		routes[key] = path
	var path: PackedVector2Array = routes[key]
	var fraction := t*(path.size()-1)
	var i := mini(floori(fraction),path.size()-2)
	return path[i].lerp(path[i+1],fraction-i)
