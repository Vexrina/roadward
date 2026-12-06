extends Node3D
## Presentation of the authoritative driver. Coordinates passed to sync_pose are world-space.

const GESTURE := preload("res://scenes/driver/gesture.tres")
const SEAT_ORIGIN := Vector3(-0.44, 0.14, 0.047)
const BOARD_SECONDS := 0.56
const GRIP_X := 0.152
const GRIP_Y := 0.065

var skeleton: Skeleton3D
var bones := {}
var rest_world := {}
var heads: Array[MeshInstance3D] = []
var grip_targets: Array[Marker3D] = []
var grip_error := Vector2.ZERO
var active_action := ""
var action_time := 0.0
var action_duration := 1.65
var walk_phase := 0.0
var last_feet := Vector3.ZERO
var was_walking := false
var initialized := false
var board_time := BOARD_SECONDS
var board_from := Transform3D.IDENTITY
var seated_cached := false
var last_wheel := Transform3D.IDENTITY
var bottle := Node3D.new()
var bowl := Node3D.new()
var spoon := Node3D.new()

func _ready() -> void:
	top_level = true
	var mannequin := $Mannequin
	skeleton = mannequin.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D
	for mesh in mannequin.find_children("*", "MeshInstance3D", true, false):
		if mesh.name.begins_with("DriverHead"): heads.append(mesh)
	for i in skeleton.get_bone_count():
		var bone_name := String(skeleton.get_bone_name(i))
		bones[bone_name] = i
		rest_world[bone_name] = global_transform.affine_inverse() * skeleton.global_transform * skeleton.get_bone_global_rest(i)
	_build_props()

func _prop_part(parent: Node3D, at: Vector3, size: Vector3, color: Color, sphere := false) -> void:
	var mesh := MeshInstance3D.new()
	if sphere:
		var ellipse := SphereMesh.new()
		ellipse.radial_segments = 10
		ellipse.rings = 4
		mesh.mesh = ellipse
	else:
		var cylinder := CylinderMesh.new()
		cylinder.radial_segments = 12
		cylinder.top_radius = 0.5
		cylinder.bottom_radius = 0.46
		cylinder.height = 1.0
		mesh.mesh = cylinder
	mesh.scale = size
	mesh.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material_override = material
	parent.add_child(mesh)

func _build_props() -> void:
	for prop in [bottle, bowl, spoon]:
		add_child(prop)
		prop.hide()
	_prop_part(bottle, Vector3.ZERO, Vector3(.075,.145,.065), Color("#50776e"))
	_prop_part(bottle, Vector3(0,.085,0), Vector3(.038,.027,.038), Color("#b4b1a1"))
	_prop_part(bowl, Vector3.ZERO, Vector3(.14,.07,.14), Color("#8d543c"))
	_prop_part(bowl, Vector3(0,.035,0), Vector3(.128,.005,.128), Color("#b5884f"))
	_prop_part(spoon, Vector3.ZERO, Vector3(.012,.13,.012), Color("#bcbaa7"))
	_prop_part(spoon, Vector3(0,.074,0), Vector3(.038,.042,.013), Color("#bcbaa7"), true)

func play_action(id: String) -> void:
	if id not in ["eat", "drink", "tea", "rest", "sleep"]: return
	active_action = id
	action_time = 0.0
	action_duration = 2.8 if id in ["rest", "sleep"] else 1.65

func _attach_grips(wheel: Node3D) -> void:
	for side: int in [-1, 1]:
		var grip := Marker3D.new()
		grip.name = "DriverGripLeft" if side < 0 else "DriverGripRight"
		wheel.add_child(grip)
		grip.position = Vector3(side * GRIP_X, GRIP_Y, .015)
		grip_targets.append(grip)

func sync_pose(dt: float, body: Node3D, wheel: Node3D, walking: bool, feet: Vector3, yaw: float, crouched: bool, own_eyes: bool) -> void:
	if not skeleton: return
	if grip_targets.is_empty(): _attach_grips(wheel)
	var changed := initialized and was_walking != walking
	if changed:
		board_time = 0.0
		board_from = global_transform
	var foot_basis := Basis(Vector3.UP, yaw)
	var target := Transform3D(foot_basis, feet + foot_basis.z * .13)
	if not walking:
		target = body.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * .91), SEAT_ORIGIN)
	elif crouched:
		target.origin.y -= .47
	if initialized and walking and not changed:
		var step := Vector2(feet.x - last_feet.x, feet.z - last_feet.z).length()
		if step < 1.0: walk_phase = fmod(walk_phase + step * 5.4, TAU)
	var moving := walking and not changed and initialized and feet.distance_squared_to(last_feet) > .000001
	last_feet = feet
	was_walking = walking
	initialized = true
	# Camera mode switches can pass a sentinel 1s delta. Advance the physical
	# transition only on subsequent simulation ticks.
	if not changed: board_time = minf(BOARD_SECONDS, board_time + dt)
	var board := smoothstep(0.0, BOARD_SECONDS, board_time)
	global_transform = board_from.interpolate_with(target, board) if board < 1.0 else target
	if board < 1.0:
		global_position.y -= sin(board * PI) * .10
	for head in heads:
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if own_eyes else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if not active_action.is_empty():
		action_time += minf(dt, .1)
		if action_time >= action_duration: active_action = ""
	var eyelids: ColorRect = $RestView/Eyelids
	eyelids.visible = own_eyes and active_action in ["rest", "sleep"]
	if eyelids.visible:
		var progress := action_time / action_duration
		var closed := smoothstep(.18,.50,progress) * (1.0 - smoothstep(.64,.94,progress))
		(eyelids.material as ShaderMaterial).set_shader_parameter("closed",closed)
	var stable := not walking and board_time >= BOARD_SECONDS and active_action.is_empty()
	if stable and seated_cached and wheel.transform.is_equal_approx(last_wheel):
		return
	seated_cached = stable
	last_wheel = wheel.transform
	var gesture: float = GESTURE.sample_baked(action_time / action_duration) if not active_action.is_empty() else 0.0
	skeleton.reset_bone_poses()
	var seated := (1.0 - board if walking else board) if board < 1.0 else float(not walking)
	_pose_body(seated, moving, crouched, gesture)
	_pose_arms(seated, body, gesture, moving)

func _joint(bone: String) -> Vector3:
	return skeleton.to_global(skeleton.get_bone_global_pose(bones[bone]).origin)

func _world_rotate(bone: String, delta: Quaternion) -> void:
	var i: int = bones[bone]
	var parent_index := skeleton.get_bone_parent(i)
	var parent_basis := skeleton.global_basis.orthonormalized()
	if parent_index >= 0:
		parent_basis *= skeleton.get_bone_global_pose(parent_index).basis.orthonormalized()
	var parent_rotation := parent_basis.get_rotation_quaternion()
	var rotation := parent_rotation.inverse() * delta * parent_rotation * skeleton.get_bone_pose_rotation(i)
	skeleton.set_bone_pose_rotation(i, rotation.normalized())

func _aim(bone: String, child: String, goal: Vector3) -> void:
	var origin := _joint(bone)
	var before := (_joint(child) - origin).normalized()
	var after := (goal - origin).normalized()
	_world_rotate(bone, Quaternion(before, after))

## Analytical two-link solve. The pole is a direction in actor space.
func _solve(a: String, b: String, c: String, end_point: Vector3, pole: Vector3) -> void:
	var start := _joint(a)
	var l1 := start.distance_to(_joint(b))
	var l2 := _joint(b).distance_to(_joint(c))
	var axis := start.direction_to(end_point)
	var d := clampf(start.distance_to(end_point), absf(l1-l2) + .0001, l1+l2-.0001)
	var along := (d*d + l1*l1 - l2*l2) / (2*d)
	var height := sqrt(maxf(0.0, l1*l1-along*along))
	var bend := (global_basis * pole).slide(axis).normalized()
	_aim(a, b, start + along*axis + bend*height)
	_aim(b, c, end_point)

func _pose_body(seated: float, moving: bool, crouched: bool, gesture: float) -> void:
	var resting := active_action in ["rest", "sleep"]
	var bow := seated * .43 + (.28 if crouched else 0.0) + (gesture * .32 if resting else 0.0)
	_world_rotate("Spine", Quaternion(global_basis.x.normalized(), -bow))
	_world_rotate("Head", Quaternion(global_basis.x.normalized(), -gesture*.46 if resting else .08*seated))
	if resting:
		_world_rotate("Head", Quaternion(global_basis.z.normalized(), -gesture*.32))
	for side: int in [-1, 1]:
		var suffix := "_L" if side < 0 else "_R"
		var swing := sin(walk_phase) * side if moving else 0.0
		var ankle := Vector3(side*.135, .105 + maxf(swing,0)*.10 + (.47 if crouched else 0.0), -.02 - side*.060 + swing*.27)
		var seat_ankle := Vector3(side*.17, .57, -.52)
		var foot := to_global(ankle.lerp(seat_ankle, seated))
		_solve("Thigh"+suffix, "Shin"+suffix, "Foot"+suffix, foot, Vector3(side*.06,0,-1))
		var bone: String = "Foot"+suffix
		var current := (skeleton.global_basis * skeleton.get_bone_global_pose(bones[bone]).basis).orthonormalized()
		var desired := global_basis.orthonormalized() * (rest_world[bone] as Transform3D).basis.orthonormalized()
		_world_rotate(bone, (desired * current.inverse()).get_rotation_quaternion())

func _pose_arms(seated: float, body: Node3D, gesture: float, moving: bool) -> void:
	bottle.visible = active_action in ["drink","tea"]
	bowl.visible = active_action == "eat"
	spoon.visible = bowl.visible
	for index in 2:
		var side := -1 if index == 0 else 1
		var suffix := "_L" if side < 0 else "_R"
		var hand := "Hand"+suffix
		var forearm := "Forearm"+suffix
		var swing := sin(walk_phase)*side*.16 if moving else 0.0
		var palm := to_global(Vector3(side*.24,.86,-.10-swing))
		var grip := grip_targets[index].global_position
		palm = palm.lerp(grip,seated)
		var fingers := (global_basis * Vector3(0,-1,-.16)).normalized()
		fingers = fingers.lerp((body.global_basis * Vector3(0,.22,-1)).normalized(), seated).normalized()
		var participation := gesture
		var gesture_position := Vector3(side*.19,1.44,-.37)
		if active_action in ["rest","sleep"]:
			gesture_position = Vector3(.080 + side*.044,1.49 - side*.027,-.43 + side*.025)
		elif active_action == "eat" and side < 0:
			gesture_position = Vector3(-.12,1.27,-.32)
		elif side < 0:
			participation = 0.0
		palm = palm.lerp(to_global(gesture_position), participation)
		fingers = fingers.lerp((global_basis * Vector3(0,.6,-.65)).normalized(), participation).normalized()
		# The palm centre sits forward of the rig's wrist pivot.
		var wrist := palm - fingers * .049 * global_basis.get_scale().y
		_solve("UpperArm"+suffix, forearm, hand, wrist, Vector3(side*.68,-1,.3))
		var current := (skeleton.global_basis * skeleton.get_bone_global_pose(bones[hand]).basis).orthonormalized()
		var neutral: Transform3D = rest_world[hand]
		var base_direction := ((rest_world[hand] as Transform3D).origin - (rest_world[forearm] as Transform3D).origin).normalized()
		var actor_basis := global_basis.orthonormalized()
		var local_fingers := actor_basis.inverse() * fingers
		var desired := actor_basis * Basis(Quaternion(base_direction,local_fingers)) * neutral.basis.orthonormalized()
		_world_rotate(hand, (desired * current.inverse()).get_rotation_quaternion())
		var actual := _joint(hand) + fingers * .049 * global_basis.get_scale().y
		grip_error[index] = actual.distance_to(grip)
		var prop_basis := global_basis.orthonormalized()
		if side > 0 and bottle.visible:
			bottle.global_transform = Transform3D(prop_basis.rotated(prop_basis.x, gesture*.80), actual)
		if side < 0 and bowl.visible:
			bowl.global_transform = Transform3D(prop_basis,actual + prop_basis.y*.03)
		if side > 0 and spoon.visible:
			spoon.global_transform = Transform3D(prop_basis.rotated(prop_basis.x,-gesture*.60),actual)




