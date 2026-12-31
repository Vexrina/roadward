extends RefCounted
## One cosmetic tool per active wheel gesture. This does not own an inventory
## slot. The authoritative operation chooses the scene, never a remote path.
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Service := preload("res://scripts/items/vehicle_service.gd")
var item := ""
var model: Node3D
var _pump_handle: Node3D
var _piston: MeshInstance3D
var _hose: Array[Node3D] = []
var _valve := Vector3.INF

func clear() -> void:
	item = ""
	_pump_handle = null
	_piston = null
	_hose.clear()
	_valve = Vector3.INF
	if is_instance_valid(model): model.free()
	model = null

func equip(actor: Node3D, verb: String) -> void:
	var kind: Variant = Service.WHEEL_TOOLS.find_key(verb)
	if not kind or item == kind: return
	clear()
	var definition := Catalog.definition(kind)
	if not definition or not definition.scene: return
	item = kind
	model = definition.scene.instantiate()
	model.hide()
	actor.add_child(model)
	if item=="air_pump":
		# The inventory pump's T-bar sits just above the barrel. Extend the
		# metal rod on the upstroke, leaving the foot of the pump stationary.
		_pump_handle = model.get_child(2)
		# Unroll the same ten links which form the hose in the stored model.
		for i in range(3,model.get_child_count()): _hose.append(model.get_child(i))
		_piston = model.round_part(Vector3.UP*.29,Vector3(.022,.02,.022),model.STEEL)

func _stroke(t: float) -> float:
	return .072*(1.0-cos(t*TAU*1.65))

func target(actor, hub: Vector3, normal: Vector3, time: float, radius: float) -> bool:
	if item.is_empty(): return false
	var side: Vector3 = actor.global_basis.orthonormalized().x
	var up := Vector3.UP
	var brace := hub - side*(radius*.47) + up*(radius*.71)
	actor.service_targets[0] = brace
	match item:
		"tire_patch":
			# Press around the edge of the puncture on the sidewall.
			var pad := side*(.15+.018*sin(time*12))+up*(radius*.58+.022*cos(time*12))
			actor.service_targets[1] = hub+normal*.072+pad
		"air_pump":
			_valve = hub+normal*.014+side*.125+up*.046
			actor.service_targets[1] = hub+normal*.17+side*.365+up*(.343-radius+_stroke(time))
		"spare_wheel":
			var approach := smoothstep(.16,.68,time/actor.action_duration)
			var center := hub+normal*lerpf(.214,.119,approach)+up*.032
			actor.service_targets[0] = center-side*.34
			actor.service_targets[1] = center+side*.34
	return true

func fallback(side: int, t: float) -> Vector3:
	# IK falls back to the same grip in body space for short arms or when
	# walking away. Do not let a distant wheel drag a hand from its socket.
	match item:
		"spare_wheel": return Vector3(side*.34,1.005,-.445)
		"air_pump": return Vector3(-.16,1.16,-.44) if side<0 else Vector3(.365,.97+_stroke(t),-.42)
		"tire_patch": return Vector3(-.165,1.17,-.43) if side<0 else Vector3(.15+.018*sin(t*12),1.1+.022*cos(t*12),-.44)
	return Vector3.INF

func _route_hose() -> void:
	if not _valve.is_finite(): return
	var tip := model.to_local(_valve)
	var base := Vector3(.012,.046,.032)
	var before := base
	for i in _hose.size():
		var point := base.bezier_interpolate(Vector3(-.18,.06,.12),tip+Vector3(0,-.045,.16),tip,float(i+1)/_hose.size())
		var link := _hose[i]
		link.position = before.lerp(point,.5)
		link.quaternion = Quaternion(Vector3.RIGHT,before.direction_to(point))
		link.scale = Vector3(before.distance_to(point)+.003,.015,.015)
		before = point

func align(actor) -> void:
	if not is_instance_valid(model): return
	if not actor.was_walking:
		model.hide()
		return
	var pose: Basis = actor.global_basis.orthonormalized()
	var right: Vector3 = actor.hand_centers[1]
	var at := right
	match item:
		"tire_patch":
			at += pose*Vector3(-.058,.026,-.036)
			pose *= Basis(Vector3.RIGHT,PI*.5)
		"air_pump":
			var lift := _stroke(actor.action_time)
			_pump_handle.position.y = .294+lift
			_piston.position.y = .285+lift*.5
			_piston.scale.y = .018+lift
			at -= pose.y*_pump_handle.position.y
		"spare_wheel":
			var left: Vector3 = actor.hand_centers[0]
			at = left.lerp(right,.5)
			# Turn the flat inventory wheel onto its tread, with the rim
			# between the hands even on a cambered road.
			var along := left.direction_to(right)
			if not along.is_zero_approx(): pose = Basis(Quaternion(pose.x,along))*pose
			pose *= Basis(Vector3.RIGHT,PI*.5)
	model.global_transform = Transform3D(pose,at)
	if item=="air_pump": _route_hose()
	if not model.visible:
		model.show()
		model.reset_physics_interpolation()
