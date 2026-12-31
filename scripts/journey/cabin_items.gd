extends Node3D

var rack = preload("res://scripts/station/media_rack.gd").new()
var notebook := Node3D.new()
var navigator := Node3D.new()
var vehicle: Node3D

func _ready() -> void:
	notebook.name = "Notebook"
	navigator.name = "Navigator"
	add_child(rack)
	add_child(notebook)
	add_child(navigator)
	notebook.rotation.y = -0.15
	_box(notebook, Vector3.ZERO, Vector3(0.25,0.023,0.18), Color("#e8d7b4"))
	for side in [-1,1]:
		_box(notebook, Vector3.UP*side*0.014, Vector3(0.26,0.005,0.19), Color("#975634"))
	_box(notebook, Vector3(0.075,0.019,0), Vector3(0.014,0.005,0.19), Color("#41392f"))
	_box(navigator, Vector3(0,-0.085,0), Vector3(0.052,0.09,0.045), Color("#484641"))
	_box(navigator, Vector3.ZERO, Vector3(0.22,0.135,0.035), Color("#303735"))
	_box(navigator, Vector3(0,0,0.019), Vector3(0.195,0.105,0.005), Color("#95bb9b"))
	_box(navigator, Vector3(0,0,0.023), Vector3(0.013,0.092,0.003), Color("#f9e2a5")).rotation.z = -0.53
	notebook.hide()
	navigator.hide()

func _box(parent: Node3D, at: Vector3, dimensions: Vector3, color: Color) -> MeshInstance3D:
	var mesh_node := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = dimensions
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	box.material = mat
	mesh_node.mesh = box
	mesh_node.position = at
	parent.add_child(mesh_node)
	return mesh_node

func sync(car, journey) -> void:
	vehicle = car
	notebook.position = journey.vehicle_config.notebook
	navigator.position = journey.vehicle_config.navigator
	rack.position = journey.vehicle_config.media_rack
	rack.sync(journey)
	notebook.visible = journey.notebook_location == "shelf"
	navigator.visible = journey.navigator_location == "dashboard"

func aimed_action(camera: Camera3D, control: Node3D = null) -> String:
	if not is_instance_valid(vehicle) or vehicle.on_foot or not vehicle.cockpit: return ""
	# Don't select the rack through the tuner when looking across the dashboard.
	var reach := 1.8
	if is_instance_valid(control):
		reach = minf(reach,camera.global_position.distance_to(control.global_position))
	var end := camera.global_position - camera.global_basis.z * reach
	for item in [notebook, navigator, rack]:
		if not item.is_visible_in_tree(): continue
		var origin: Vector3 = item.to_local(camera.global_position)
		var endpoint: Vector3 = item.to_local(end)
		var half_size := Vector3(0.14,0.027,0.10) if item == notebook else Vector3(0.12,0.075,0.03)
		if item == rack: half_size = Vector3(.23,.115,.1)
		if AABB(-half_size, 2.0 * half_size).intersects_segment(origin, endpoint) != null:
			if item == rack: return "stereo"
			return "open_notebook" if item == notebook else "open_navigator"
	return ""
