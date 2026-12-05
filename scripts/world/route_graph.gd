extends RefCounted

# Both edges share their endpoints; equally spaced Z handles make longitudinal
# position linear in t, including when driving the edge backwards.
const FORK := 45.0
const CAMP := 115.0
const JOIN := 185.0
const HALF := CAMP - FORK

var camp_offset: float
var main_offset: float
var curves := {}

func _init(world_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	camp_offset = rng.randf_range(24.0, 30.0)
	main_offset = -rng.randf_range(2.0, 3.2)
	for id: String in ["main", "camp"]:
		var curve := Curve3D.new()
		curve.bake_interval = 0.75
		var offset := camp_offset if id == "camp" else main_offset
		var handle := Vector3(0, 0, HALF / 3.0)
		var fork_handle := Vector3(offset * 0.43, 0, -HALF / 3.0)
		curve.add_point(Vector3(0,0,-FORK), Vector3.ZERO, fork_handle)
		curve.add_point(Vector3(offset,0,-CAMP), handle, -handle)
		curve.add_point(Vector3(0,0,-JOIN), Vector3(fork_handle.x,0,handle.z))
		curves[id] = curve

func center_x(meters: float, id: String) -> float:
	if meters <= FORK or meters >= JOIN:
		return 0.0
	var segment := 0 if meters < CAMP else 1
	var t := (meters - FORK - HALF * segment) / HALF
	return (curves[id] as Curve3D).sample(segment,t).x

func nearest(point: Vector3, previous: String) -> String:
	if -point.z <= FORK or -point.z >= JOIN:
		return "main"
	point.y = 0
	var a := point.distance_to((curves.main as Curve3D).get_closest_point(point))
	var b := point.distance_to((curves.camp as Curve3D).get_closest_point(point))
	if absf(a - b) < 0.3 and previous in ["main", "camp"]:
		return previous
	return "camp" if b < a else "main"
