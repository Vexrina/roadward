extends Node3D
## Cosmetic only. Every observer sees a can hanging from the left hand
## and the hose running from the filler through the right hand to its neck.
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const LINKS := 12
var _can: Node3D
var _line := MultiMesh.new()
var _tap: Vector3
var _duration := 0.0
var _elapsed := 0.0

func setup(actor: Node3D, tap: Vector3, can_id: String, seconds: float) -> void:
	name = "SiphonView"
	_tap = tap
	_duration = seconds
	actor.add_child(self)
	_can = Catalog.definition(can_id).scene.instantiate()
	add_child(_can)
	var cylinder := CylinderMesh.new()
	cylinder.height = 1.0
	cylinder.radial_segments = 7
	cylinder.rings = 0
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color("28463d")
	cylinder.material = rubber
	_line.transform_format = MultiMesh.TRANSFORM_3D
	_line.mesh = cylinder
	_line.instance_count = 2*LINKS
	var hose := MultiMeshInstance3D.new()
	hose.multimesh = _line
	add_child(hose)
	_process(0.0)

func _span(first: int, a: Vector3, control: Vector3, b: Vector3) -> void:
	var previous := a
	for i in LINKS:
		var t := float(i+1)/LINKS
		var point := a.lerp(control,t).lerp(control.lerp(b,t),t)
		var delta := point-previous
		var axis := Basis(Quaternion(Vector3.UP,delta.normalized())) if delta.length_squared()>.0000001 else Basis.IDENTITY
		var size := Vector3(.026,delta.length()+.008,.026)
		_line.set_instance_transform(first+i,Transform3D(axis.scaled_local(size),previous.lerp(point,.5)))
		previous = point

func _process(dt: float) -> void:
	_elapsed += dt
	if _elapsed > _duration+.5:
		queue_free()
		return
	var actor = get_parent()
	var grip := to_local(actor.hand_centers[1])
	var palm := to_local(actor.hand_centers[0])
	_can.position = palm-Vector3(-.04,.176,0)
	var neck := _can.position+Vector3(.088,.20,0)
	var t := _elapsed/_duration
	var reach := smoothstep(.0,.13,t)*(1.0-smoothstep(.90,1.0,t))
	var end := (grip+Vector3.UP*.13).lerp(to_local(_tap),reach)
	_span(0,end,end.lerp(grip,.55)+Vector3.DOWN*.28,grip)
	_span(LINKS,grip,neck+Vector3.UP*.29,neck)
