extends RefCounted
## Acceptance helper. Find a pedestrian path in the live collision space, then
## let the caller walk it with game controls. All coordinates are world X/Z.
const STEP := 0.55
var bounds := Rect2(-8,-27,80,74)
const WALLS := 2
const VISIBILITY := 2 | 4
var world
var car
var space: PhysicsDirectSpaceState3D
var ray := PhysicsRayQueryParameters3D.new()
var elevation := {}
var blocked := {}
var stand := PhysicsShapeQueryParameters3D.new()

func _init(generator, vehicle) -> void:
	world = generator
	car = vehicle
	space = car.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.19
	capsule.height = 1.52
	stand.shape = capsule
	stand.collision_mask = WALLS

func _feet(cell: Vector2i) -> Vector3:
	if not elevation.has(cell):
		var xz := Vector2(cell)*STEP
		elevation[cell] = Vector3(xz.x,world.ground_height(xz.x,xz.y),xz.y)
	return elevation[cell]

func can_stand(cell: Vector2i) -> bool:
	if not blocked.has(cell):
		var feet := _feet(cell)
		var cabin: Vector3 = car.to_local(feet)
		stand.transform.origin = feet+Vector3.UP*0.79
		blocked[cell] = (absf(cabin.x)<1.22 and absf(cabin.z)<2.36) or not space.intersect_shape(stand,1).is_empty()
	return not blocked[cell]

func _sees(start: Vector3, target: Node3D) -> bool:
	if target==car:
		var feet: Vector3 = car.to_local(start)
		return feet.x < -1.5 and feet.x > -2.35 and absf(feet.z+0.22)<0.6
	var eye := start+Vector3.UP*1.65
	if eye.distance_to(target.global_position)>2.18: return false
	ray.from = eye
	ray.to = target.global_position
	ray.collision_mask = VISIBILITY
	var hit := space.intersect_ray(ray)
	if hit.get("collider") != target.get_parent():return false
	for offset in [Vector3(0.15,0,0),Vector3(-0.15,0,0),Vector3(0,0,0.15),Vector3(0,0,-0.15)]:
		ray.from = eye+offset
		if space.intersect_ray(ray).get("collider") != target.get_parent():return false
	return true

func path_to(start: Vector3, target: Node3D) -> PackedVector3Array:
	blocked.clear()
	var origin := Vector2i((Vector2(start.x,start.z)/STEP).round())
	var queue: Array[Vector2i] = [origin]
	var parents := {origin:origin}
	var index := 0
	while index<queue.size():
		var here := queue[index]
		index += 1
		var feet := _feet(here)
		if _sees(feet,target) and can_stand(here):
			var route := PackedVector3Array([feet])
			var step := Vector2i.ZERO
			while here != origin:
				var previous: Vector2i = parents[here]
				var direction := here-previous
				if direction != step and step != Vector2i.ZERO: route.append(_feet(here))
				here = previous
				step = direction
			route.reverse()
			return route
		for delta: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var next := here+delta
			if parents.has(next) or not bounds.has_point(Vector2(next)*STEP) or not can_stand(next): continue
			ray.from = feet+Vector3.UP*0.87
			ray.to = _feet(next)+Vector3.UP*0.87
			ray.collision_mask = WALLS
			if not space.intersect_ray(ray).is_empty(): continue
			parents[next] = here
			queue.append(next)
	return PackedVector3Array()


