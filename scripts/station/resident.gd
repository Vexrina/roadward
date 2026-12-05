extends Node3D

var stations := PackedVector3Array()
var next := 1
var wait_time := 2.0
var phase := 0.0
var arms: Array[Node3D] = []
var legs: Array[Node3D] = []

func _physics_process(dt: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var nearby := global_position.distance_squared_to(camera.global_position) if camera else 0.0
	if nearby > 120.0 * 120.0: return
	phase += dt
	var speaking := camera != null and nearby <= 3.9 * 3.9
	var walking := wait_time <= 0.0 and not speaking
	if walking:
		var toward := stations[next] - position
		position = position.move_toward(stations[next], dt * 0.92)
		rotation.y = lerp_angle(rotation.y, atan2(toward.x, toward.z), minf(dt * 6.0, 1.0))
		if position.is_equal_approx(stations[next]):
			next = (next + 1) % stations.size()
			wait_time = 3.5 + next
	elif wait_time > 0.0:
		wait_time -= dt
	if speaking:
		var listener: Vector3 = get_parent().to_local(camera.global_position) - position
		rotation.y = lerp_angle(rotation.y, atan2(listener.x, listener.z), minf(dt * 4.0, 1.0))
	for i in 2:
		var stride := sin(phase * 7.0) * (0.46 if i == 0 else -0.46) if walking else 0.0
		legs[i].rotation.x = stride
		var gesture := -1.32 + 0.18 * sin(phase * 2.6) if i == 1 else -0.34
		arms[i].rotation.x = -stride if walking else gesture
