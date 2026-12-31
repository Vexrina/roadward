extends RefCounted
## Station footpaths supply long routes. Outside the baked paths, or where a
## parked vehicle blocks one, lazily sample a small grid in the collision world.
const STEP := .48
const RADIUS := 19
var car
var agent := NavigationAgent3D.new()
var _grid := AStarGrid2D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _goal := Vector3.INF
var _waypoints := PackedVector3Array()
var _update_in := 0.0
var _bounds := AABB()

func setup(companion: Node3D, vehicle: Node3D) -> void:
	car = vehicle
	agent.radius = .21
	agent.path_desired_distance = .42
	agent.target_desired_distance = .24
	agent.max_speed = 5.2
	companion.add_child(agent)
	_grid.region = Rect2i(-RADIUS,-RADIUS,2*RADIUS+1,2*RADIUS+1)
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_grid.update()
	var shape := SphereShape3D.new()
	shape.radius = agent.radius
	_query.shape = shape
	_query.collision_mask = 2

func reset() -> void:
	_goal = Vector3.INF
	_waypoints.clear()
	_update_in = 0.0
	var size: Vector3 = car.config.hull_size
	_bounds = AABB(Vector3(-size.x*.5,-1,-size.z*.5), Vector3(size.x,4,size.z)).grow(.20)

func _footpath(at: Vector3, destination: Vector3) -> Vector3:
	var map := agent.get_navigation_map()
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0: return destination
	if NavigationServer3D.map_get_closest_point(map,at).distance_squared_to(at) > 1.6: return destination
	if NavigationServer3D.map_get_closest_point(map,destination).distance_squared_to(destination) > 1.6: return destination
	if agent.target_position.distance_squared_to(destination) > .35: agent.target_position = destination
	var via := agent.get_next_path_position()
	if agent.is_navigation_finished() or not agent.is_target_reachable(): return destination
	return via

func _blocked(at: Vector3, origin: Vector3, fire: Vector3) -> bool:
	if _bounds.has_point(car.to_local(at)): return true
	if fire.distance_squared_to(at)<2 and fire.distance_squared_to(at)<fire.distance_squared_to(origin): return true
	if absf(at.y-origin.y) > STEP*1.25: return true
	_query.transform.origin = at+Vector3.UP*.31
	_query.motion = Vector3.ZERO
	return not car.get_world_3d().direct_space_state.intersect_shape(_query,1).is_empty()

func _clear(at: Vector3, target: Vector3, fire: Vector3) -> bool:
	if _bounds.intersects_segment(car.to_local(at),car.to_local(target)) != null: return false
	if fire.is_finite() and Geometry3D.get_closest_point_to_segment(fire,at,target).distance_squared_to(fire) < 2: return false
	_query.transform.origin = at+Vector3.UP*.31
	_query.motion = target-at
	return car.get_world_3d().direct_space_state.cast_motion(_query)[0] >= 1.0

func _detour(at: Vector3, target: Vector3, fire: Vector3) -> void:
	_grid.fill_solid_region(_grid.region,false)
	var delta := Vector2(target.x-at.x,target.z-at.z).limit_length(STEP*(RADIUS-4))
	var end := Vector2i((delta/STEP).round())
	var checked := {Vector2i.ZERO:at}
	# Only test the cells that a candidate route would actually use. A long
	# impassable wall must never force a whole-map scan in one physics tick.
	for attempt in 18:
		var cells := _grid.get_id_path(Vector2i.ZERO,end,true)
		_waypoints.clear()
		var retry := false
		var previous := at
		for cell: Vector2i in cells:
			if cell == Vector2i.ZERO: continue
			if not checked.has(cell):
				var point := at+Vector3(cell.x,0,cell.y)*STEP
				point.y = car.road_world.ground_height(point.x,point.z)
				checked[cell] = point
			var current: Vector3 = checked[cell]
			if _blocked(current,previous,fire) or not _clear(previous,current,Vector3.INF):
				_grid.set_point_solid(cell)
				retry = true
			elif not retry: _waypoints.append(current)
			previous = current
		if not retry: return

func next(at: Vector3, destination: Vector3, fire: Vector3, dt: float) -> Vector3:
	_update_in -= dt
	if _update_in <= 0.0 or _goal.distance_squared_to(destination)>1.44:
		_update_in = .48
		_goal = destination
		_waypoints.clear()
		var target := _footpath(at,destination) if at.distance_squared_to(destination) > 1.0 else destination
		if _clear(at,target,fire): _waypoints.append(target)
		else: _detour(at,target,fire)
	while _waypoints.size() > 1 and _waypoints[0].distance_squared_to(at)<.0225: _waypoints.remove_at(0)
	if _waypoints.is_empty(): return at
	if _waypoints.size() == 1 and _waypoints[0].distance_squared_to(at)<.012: _update_in = 0.0
	return _waypoints[0]
