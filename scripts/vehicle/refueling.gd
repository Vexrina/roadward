extends RefCounted
## The pump and the car are separate scene objects. Resolve the matching
## pump once for each refuelling gesture and draw the hose in vehicle space.
const FILLER := Vector3(-1.005,.962,1.835)
const COUPLING := Vector3(-.25,-.145,0)
var nozzle: Node3D
var _hose: MultiMeshInstance3D
var _pump: Node3D
var _serial := -1

func _build(car) -> void:
	nozzle = Node3D.new()
	nozzle.name = "FuelNozzle"
	car._body.add_child(nozzle)
	var metal: Material = car._material("#b1b8ab")
	var rubber: Material = car._material("#232d2a")
	var enamel: Material = car._material("#308366")
	var pipe: MeshInstance3D = car._part(nozzle,Vector3(-.086,.018,0),Vector3(.016,.197,.016),metal,car._wheel_mesh)
	pipe.rotation.z = 1.36
	car._part(nozzle,Vector3(-.208,.037,0),Vector3(.133,.077,.074),enamel)
	car._part(nozzle,Vector3(-.248,-.046,0),Vector3(.048,.15,.058),rubber).rotation.z = -.23
	car._part(nozzle,Vector3(-.158,-.047,0),Vector3(.014,.104,.04),enamel).rotation.z = -.10
	car._part(nozzle,Vector3(-.201,-.1,0),Vector3(.092,.014,.04),enamel)
	car._part(nozzle,Vector3(-.206,-.039,0),Vector3(.018,.073,.02),metal).rotation.z = -.32
	car._part(nozzle,COUPLING+Vector3.UP*.021,Vector3(.024,.046,.024),metal,car._wheel_mesh)
	_hose = MultiMeshInstance3D.new()
	_hose.name = "PumpHose"
	_hose.material_override = rubber
	_hose.multimesh = MultiMesh.new()
	_hose.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_hose.multimesh.mesh = car._wheel_mesh
	_hose.multimesh.instance_count = 24
	car._body.add_child(_hose)

func _nearest(car, feet: Vector3) -> Node3D:
	var nearest: Node3D
	var distance := 3.6
	var eye: Vector3 = car.to_global(feet) + Vector3.UP*1.35
	for anchor in car.get_tree().get_nodes_in_group("roadward_interactable"):
		if anchor.get("kind") != "pump" or not anchor.is_visible_in_tree(): continue
		if anchor.global_position.distance_to(car.global_position) > anchor.HOSE_LENGTH: continue
		var gap := eye.distance_to(anchor.global_position)
		if gap < distance:
			nearest = anchor
			distance = gap
	return nearest

func _line(start: Vector3, end: Vector3, rear: float) -> void:
	# Run the line around the bumper when the pump is on the other side.
	var path := PackedVector3Array([start])
	if end.x > -1.12:
		path.append(Vector3(-1.42,.09,rear+.38))
		if end.z < rear: path.append(Vector3(maxf(1.42,end.x*.42),.07,rear+.38))
	path.append(end)
	var index := 0
	for i in path.size()-1:
		var previous := path[i]
		for j in range(1,9):
			var t := j/8.0
			var point := path[i].lerp(path[i+1],t)
			point.y = maxf(.031,point.y - sin(t*PI)*.74)
			var delta := point - previous
			if delta.length_squared() < .000001: continue
			var axis := Basis(Quaternion(Vector3.UP,delta.normalized()))
			var size := Vector3(.018,delta.length()+.008,.018)
			_hose.multimesh.set_instance_transform(index,Transform3D(axis.scaled_local(size),previous.lerp(point,.5)))
			previous = point
			index += 1
	_hose.multimesh.visible_instance_count = index

func update(car) -> bool:
	var actor = car.driver
	if actor.active_action != "refuel" or actor.can_side != 0:
		if nozzle:
			nozzle.hide()
			_hose.hide()
		return actor.active_action == "pour" and actor.can_side != 0
	if _serial != actor.action_serial:
		_serial = actor.action_serial
		var feet: Vector3 = car.remote_driver.get("position",Vector3.ZERO) if car.passenger_view else car._walk_pos
		_pump = _nearest(car,feet)
	var phase: float = actor.action_time/actor.action_duration
	if not is_instance_valid(_pump) or phase < .13 or phase > .86:
		if nozzle:
			nozzle.hide()
			_hose.hide()
		return is_instance_valid(_pump) and phase <= .86
	if not nozzle: _build(car)
	nozzle.show()
	_hose.show()
	var insertion := smoothstep(.13,.3,phase) * (1.0-smoothstep(.72,.86,phase))
	nozzle.position = FILLER + Vector3(-.28,-.07,0)*(1.0-insertion)
	nozzle.rotation.z = (1.0-insertion)*.24
	_line(nozzle.transform*COUPLING,car._body.to_local(_pump.global_position),car.config.hull_size.z*.5)
	return true
