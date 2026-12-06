extends SceneTree

const Rig = preload("res://scripts/vehicle/camera_rig.gd")
const Vehicle = preload("res://scripts/vehicle/vehicle.gd")

class Profile extends Node3D:
	func surface_at(_x: float, z: float, _hint := "") -> Dictionary:
		return {"height": z * 0.25}

var _failures := 0
var _car := Node3D.new()
var _camera := Camera3D.new()
var _rig := Rig.new()
var _profile := Profile.new()
var _pose := Transform3D.IDENTITY
var _head := Vehicle.DRIVER_EYE
var _eye := Vector3(2.2, 1.65, 0.4)

func _initialize() -> void:
	call_deferred("_test")

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		push_error(label)

func _box(parent: Node3D, size: Vector3, at: Vector3, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.collision_layer = layer
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	parent.add_child(body)
	return body

func _view(look: Vector2, cockpit := false, walking := false, speed := 0.0, dt := 0.016) -> Vector2:
	return _rig.update_view(dt, true, walking, cockpit, look, speed, _pose, _head, _eye, _profile, false, 0.0)

func _test() -> void:
	root.add_child(_profile)
	root.add_child(_car)
	_car.add_child(_camera)
	_car.add_child(_rig)
	_box(_car, Vector3(2, 2, 1), Vector3(0, 1.5, 1.4), 2)
	_rig.attach(_camera, _car)
	var left := _box(_profile, Vector3(8, 0.2, 30), Vector3(-4, -0.1, 0), 4)
	var right := _box(_profile, Vector3(8, 0.2, 30), Vector3(4, -0.1, 0), 4)
	left.rotation.x = -atan(0.25)
	right.rotation.x = left.rotation.x
	var wall := _box(_profile, Vector3(8, 8, 0.4), Vector3(0, 3, 4), 2)
	await physics_frame
	await physics_frame
	_view(Vector2.ZERO)
	await physics_frame
	_check(_camera.get_parent() == _rig.arm and _camera.global_position.z < 3.5 and _camera.global_position.z > 2.7,
		"Spring arm clears wall and excludes vehicle collider: %s" % _camera.global_position)
	wall.free()
	for x in [-0.01, 0.01]:
		_pose.origin.x = x
		_view(Vector2(0, -0.8))
		await physics_frame
		var point := _camera.global_position
		_check(point.y - point.z * 0.25 >= 0.495, "Sloped ground clearance at chunk seam: %s" % point)
	_check(_camera.global_position.z > 5.0, "Orbit expands when wall is gone")
	left.free()
	right.free()
	await physics_frame
	_view(Vector2(0, -0.8))
	_check(_camera.global_position.y >= _profile.surface_at(0, _camera.global_position.z).height + 0.5,
		"Terrain profile protects eye while collider streams in")
	_view(Vector2.ZERO, true)
	_check(_camera.global_position.is_equal_approx(_head), "Board into smoothed head anchor")
	_pose.basis = Basis.from_euler(Vector3(0.25, 0, -0.15))
	_view(Vector2.ZERO, true)
	_check(_camera.global_position.is_equal_approx(_head) and absf(_camera.global_rotation.z) < 0.001,
		"Body pitch and roll do not shake head")
	_view(Vector2(0, deg_to_rad(89.0)), false, true)
	_check(_camera.global_position.is_equal_approx(_eye) and -_camera.global_basis.z.y > 0.999,
		"Exit to walking eye and look up")
	_view(Vector2(0, deg_to_rad(-89.0)), false, true)
	_check(-_camera.global_basis.z.y < -0.999, "Look down at feet")
	_pose.basis = Basis.IDENTITY
	_rig.note_look_input()
	var look := _view(Vector2(1, 0), false, false, 20, 2.45)
	_check(is_equal_approx(look.x, 1.0), "Hold orbit for 2.5 seconds")
	var slow := _view(look, false, false, 4, 0.15)
	_rig.note_look_input()
	_view(look, false, false, 30, 2.45)
	var fast := _view(look, false, false, 30, 0.15)
	_check(fast.x < slow.x and slow.x < 1.0, "Faster vehicle recenters more quickly")
	_check(_camera.fov > 71.0, "FOV grows at cruising speed")
	_car.free()
	_profile.free()
	await _cabin_bump()
	print("Camera checks: %d failed" % _failures)
	quit(1 if _failures else 0)

func _cabin_bump() -> void:
	var course := Node3D.new()
	root.add_child(course)
	_box(course, Vector3(20,0.2,80), Vector3(0,-0.1,0), 4)
	_box(course, Vector3(4,0.08,1.8), Vector3(0,0.04,-8), 4)
	var wagon := Vehicle.new()
	course.add_child(wagon)
	await physics_frame
	await physics_frame
	wagon.reset_pose(0)
	wagon.cockpit = true
	wagon.camera_shake_enabled = false
	wagon.speed = 10
	var last_head := wagon.smoothed_head().y
	var last_seat := (wagon.physical_pose() * wagon.DRIVER_EYE).y
	var head_step := 0.0
	var seat_step := 0.0
	for tick in 120:
		wagon.drive(1.0/60, true)
		var head := wagon._camera.global_position.y
		var seat := (wagon.physical_pose() * wagon.DRIVER_EYE).y
		head_step = maxf(head_step, absf(head-last_head))
		seat_step = maxf(seat_step, absf(seat-last_seat))
		last_head = head
		last_seat = seat
	_check(seat_step > 0.002 and head_step < seat_step and wagon.position.z < -12,
		"Cabin eye attenuates suspension motion over an 8 cm bump")
	print("8 cm bump at 10 m/s; peak vertical step at 60 Hz: seat ",seat_step," m, camera ",head_step," m")
	course.free()
