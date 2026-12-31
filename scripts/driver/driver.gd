extends Node3D
## Presentation of the authoritative driver. Coordinates passed to sync_pose are world-space.

const GESTURE := preload("res://scenes/driver/gesture.tres")
const BOARD_SECONDS := 0.6
const ACTIONS := {
	"eat":1.65,"drink":1.65,"tea":1.85,"coffee":1.85,"rest":2.8,"sleep":2.8,
	"sleep_ground":2.8,"sleep_van":2.8,"sleep_bed":2.8,"sleep_tent":2.8,
	"read":2.25,"chop":1.65,"cut":1.65,"cook":1.8,"stir":1.8,"pour":1.65,
	"refuel":1.65,"siphon":5.8,"wash":1.95,"repair":1.95,"service":2.8,"wheel":2.1,"oil":2.2,"hood":1.65,
	"wave":1.5,"point":1.4,"greet":1.15,"pet":1.9,"feed":1.85,"call":1.45,
	"shift":.52,"belt":1.65,"collect":1.1,"carry":1.25
}
const ACTION_ALIASES := {
	"life_pat":"pet","life_water":"feed","life_call":"call","life_fetch":"point",
	"life_search":"point","life_stay":"wave","life_help":"service","adopt":"pet",
	"help_driver":"repair","open_notebook":"read","open_navigator":"point",
	"local_story":"read","visit_stop":"read","pump":"refuel","npc":"greet","traveler":"greet",
	"take":"collect","store":"collect","leave":"collect","open":"collect","close":"collect",
	"letter":"read","register":"read","be_friend":"pet","feed_cat":"feed","farewell":"wave",
	"prepare":"repair","fuel_generator":"pour","supper":"eat","serve":"pour","heat":"cook",
	"load":"collect","fill":"refuel"
}
const LIMBS := [
	[&"Thigh_L",&"Shin_L",&"Foot_L",&"UpperArm_L",&"Forearm_L",&"Hand_L"],
	[&"Thigh_R",&"Shin_R",&"Foot_R",&"UpperArm_R",&"Forearm_R",&"Hand_R"]]
var config: Resource = preload("res://scripts/vehicle/wagon.tres")
var wardrobe := preload("res://scripts/driver/wardrobe.gd").new()
var look := Vector2.ZERO
var carrying := false
var held_item := ""
var can_side := 0
var hand_centers := PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var pouring := false
var action_serial := 0
var _remote_serial := -1
var _crouch := 0.0
var _stride := 0.0
var _stride_axis := Vector3.FORWARD
var posture_drop := 0.0
var belt := MeshInstance3D.new()
var _previous_look := Vector2.ZERO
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
var passenger_seat := -1
var doorway := Vector3.INF
var door_delay := 0.0
var simple_hands := false
var _body_meshes: Array[MeshInstance3D] = []
var _hand_fade := 0.0
var _sleeves := []
var seated_cached := false
# A fireside seat is independent of car boarding and sleep. Keep the standing
# controller on the accessible side of the bench while the body sits down.
var fireside := {}
var _seat_pose := Transform3D.IDENTITY
var _sit_phase := 0.0
var sit_weight := 0.0
var last_wheel := Transform3D.IDENTITY
var bottle := Node3D.new()
var bowl := Node3D.new()
var spoon := Node3D.new()
var tools := {}
var running := false
var prone_blend := 0.0
var sleep_blend := 0.0
var sleep_surface := Transform3D.IDENTITY
var has_sleep_surface := false
var service_wheel := -1
var service_targets := PackedVector3Array([Vector3.INF,Vector3.INF])
var wheel_tool := preload("res://scripts/driver/wheel_tool.gd").new()
var _tool_serial := -1
var _tool_verb := ""
var _foot_basis := Basis.IDENTITY

func _ready() -> void:
	var mannequin := $Mannequin
	skeleton = mannequin.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D
	for mesh in mannequin.find_children("*", "MeshInstance3D", true, false):
		if mesh.name.begins_with("DriverHead"): heads.append(mesh)
		elif mesh.name.begins_with("DriverBody"): _body_meshes.append(mesh)
	for i in skeleton.get_bone_count():
		var bone_name := skeleton.get_bone_name(i)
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
	var strap := BoxMesh.new()
	strap.size = Vector3.ONE
	var webbing := StandardMaterial3D.new()
	webbing.albedo_color = Color("#353d3c")
	strap.material = webbing
	belt.mesh = strap
	belt.hide()
	add_child(belt)
	for prop in [bottle, bowl, spoon]:
		add_child(prop)
		prop.hide()
	_prop_part(bottle, Vector3.ZERO, Vector3(.075,.145,.065), Color("#50776e"))
	_prop_part(bottle, Vector3(0,.085,0), Vector3(.038,.027,.038), Color("#b4b1a1"))
	_prop_part(bowl, Vector3.ZERO, Vector3(.14,.07,.14), Color("#8d543c"))
	_prop_part(bowl, Vector3(0,.035,0), Vector3(.128,.005,.128), Color("#b5884f"))
	_prop_part(spoon, Vector3.ZERO, Vector3(.012,.13,.012), Color("#bcbaa7"))
	_prop_part(spoon, Vector3(0,.074,0), Vector3(.038,.042,.013), Color("#bcbaa7"), true)
	for id in ["knife","wrench","sponge","notebook","mug"]:
		var prop := Node3D.new()
		prop.hide()
		add_child(prop)
		tools[id] = prop
	_prop_part(tools.knife,Vector3.ZERO,Vector3(.028,.12,.028),Color("#8e5039"))
	_prop_part(tools.knife,Vector3(0,-.015,-.09),Vector3(.017,.048,.18),Color("#bfc4bc"))
	_prop_part(tools.wrench,Vector3.ZERO,Vector3(.022,.23,.022),Color("#7e909d"))
	_prop_part(tools.wrench,Vector3(0,.13,0),Vector3(.055,.058,.015),Color("#bfc4bc"))
	_prop_part(tools.sponge,Vector3.ZERO,Vector3(.12,.068,.084),Color("#e7bd60"))
	_prop_part(tools.notebook,Vector3.ZERO,Vector3(.28,.023,.20),Color("#94513d"))
	_prop_part(tools.notebook,Vector3(0,.014,0),Vector3(.27,.012,.19),Color("#efe5c5"))
	_prop_part(tools.mug,Vector3.ZERO,Vector3(.09,.09,.09),Color("#6b9989"))
	_prop_part(tools.mug,Vector3(0,.046,0),Vector3(.077,.006,.077),Color("#754026"))
	_prop_part(tools.mug,Vector3(.052,.0,0),Vector3(.026,.05,.024),Color("#6b9989"))

func configure(next: Resource) -> void:
	config = next
	for target in grip_targets:
		if is_instance_valid(target): target.free()
	grip_targets.clear()
	seated_cached = false

func dress(appearance: Dictionary, outfit: Dictionary) -> void:
	wardrobe.update(self,appearance,outfit)

func _fade_hands(fade: float) -> void:
	# GeometryInstance3D.transparency has no effect in GL Compatibility.
	# Clone only this actor's sleeves and palms. Other riders share the mesh.
	if fade > 0.0 and _sleeves.is_empty():
		for mesh in _body_meshes:
			for i in mesh.mesh.get_surface_count():
				var base := mesh.mesh.surface_get_material(i) as StandardMaterial3D
				if not base or base.resource_name.get_slice(".",0) not in ["Canvas","Yoke","Skin"]: continue
				var original := mesh.get_surface_override_material(i)
				var material := mesh.get_active_material(i).duplicate() as StandardMaterial3D
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mesh.set_surface_override_material(i,material)
				_sleeves.append([mesh,i,original,material])
	for layer in _sleeves:
		if fade == 0.0:
			layer[0].set_surface_override_material(layer[1],layer[2])
		else:
			layer[3].albedo_color.a = 1.0-fade
	if fade == 0.0: _sleeves.clear()
	wardrobe.fade_gloves(fade)
	_hand_fade = fade

func _reveal() -> void:
	if not $Mannequin.visible:
		reset_physics_interpolation()
		$Mannequin.show()

func stand_for_preview() -> void:
	skeleton.reset_bone_poses()
	wardrobe.apply(self)
	_pose_body(0.0,0.0)
	_pose_arms(0.0,self,0.0)
	_reveal()

func preview_idle(seconds: float) -> void:
	# Small absolute offsets from rest, never accumulated on top of a
	# previous pose. Only the editor calls this on its own isolated actor.
	var chest: int = bones[&"Chest"]
	var head: int = bones[&"Head"]
	var chest_rest := skeleton.get_bone_rest(chest).origin
	var head_rest := skeleton.get_bone_rest(head).basis.get_rotation_quaternion()
	var inhale := sin(seconds*1.65)
	skeleton.set_bone_pose_position(chest,chest_rest+Vector3.UP*inhale*.0035)
	var nod := Quaternion(Vector3.RIGHT,inhale*.011)
	var glance := Quaternion(Vector3.UP,sin(seconds*.77)*.043)
	skeleton.set_bone_pose_rotation(head,head_rest*glance*nod)

func sit_passenger() -> void:
	skeleton.reset_bone_poses()
	wardrobe.apply(self,1.0)
	_pose_body(1.0,0.0)
	for index in 2:
		var side := -1 if index==0 else 1
		var limb: Array = LIMBS[index]
		_solve(limb[3],limb[4],limb[5],to_global(wardrobe.local_point(Vector3(side*.16,1.05,-.27),1.0)),Vector3(side*.6,-1,.3))
	_pose_belt(1.0)
	_reveal()

func play_action(id: String) -> void:
	id = id.get_slice("/",1 if id.begins_with("kit/") else 0)
	if id.begins_with("tires_"): id = "wheel"
	if id.begins_with("pet_"): id = "pet"
	id = ACTION_ALIASES.get(id,id)
	if not ACTIONS.has(id): return
	wheel_tool.clear()
	action_serial += 1
	has_sleep_surface = false
	service_wheel = -1
	active_action = id
	action_time = 0.0
	action_duration = ACTIONS[id]

func stop_wheel(serial := -1) -> void:
	if serial>=0:
		# A quick cancellation may overtake the buffered motion packet.
		# Keep the completed serial so that packet cannot restart the repair.
		if serial<_remote_serial: return
		_remote_serial = serial
	if active_action=="wheel":
		active_action = ""
		tools.wrench.hide()
	wheel_tool.clear()
	service_wheel = -1
	_tool_serial = -1
	_tool_verb = ""

func reset_remote_gesture() -> void:
	_remote_serial = -1
	active_action = ""
	stop_wheel()

# The reliable tool notice and the driver's motion use separate channels.
# Either may arrive first. Never apply the tool to a different gesture.
func remote_wheel_tool(serial: int, verb: String) -> void:
	if serial < _remote_serial: return
	_tool_serial = serial
	_tool_verb = verb
	if serial==_remote_serial and active_action=="wheel":
		wheel_tool.equip(self,verb)

func sync_remote_action(state: Dictionary, remote_can_side := 0, hand_verb := "") -> void:
	var serial: int = state.get("gesture_serial",-1)
	if serial>=0 and serial<_remote_serial: return
	pouring = state.get("pouring",false)
	can_side = remote_can_side
	held_item = state.get("held_item","")
	carrying = not held_item.is_empty()
	if serial == _remote_serial:
		if active_action=="wheel" and wheel_tool.item.is_empty() and not hand_verb.is_empty():
			wheel_tool.equip(self,hand_verb)
		return
	_remote_serial = serial
	var id: String = state.get("gesture","")
	if id not in ACTIONS:
		active_action = ""
		wheel_tool.clear()
		return
	play_action(id)
	action_duration = clampf(state.get("gesture_duration",action_duration),.1,30.0)
	if id=="wheel":
		var index: int = state.get("service_wheel",-1)
		service_wheel = index if index in range(4) else -1
		wheel_tool.equip(self,_tool_verb if _tool_serial==serial else hand_verb)
	if id in ["sleep_bed","sleep_tent"] and state.get("sleep_surface") is Transform3D:
		sleep_surface = state.sleep_surface
		has_sleep_surface = true
	action_time = clampf(state.get("gesture_time",0.0),0,action_duration)

func load_pose(side: int, can: bool) -> Transform3D:
	var axis := global_basis.orthonormalized()
	if can and active_action in ["pour","refuel"]:
		axis = axis.rotated(axis.x,-1.7*GESTURE.sample_baked(action_time/action_duration))
	var center := hand_centers[0].lerp(hand_centers[1],.5) if carrying else hand_centers[0 if side<0 else 1]
	if held_item=="bicycle": center -= axis*Vector3(.085,.275,0)
	if can and not carrying: center -= axis*Vector3(-.04,.176,0)
	return Transform3D(axis,center)

func hold_pour(active: bool) -> void:
	if active and not pouring: play_action("pour")
	pouring = active

func lever_position() -> Vector3:
	var point: Vector3 = config.gear_lever
	if active_action=="shift":
		point.z += .05*sin(TAU*action_time/action_duration)
	return point

func _belt_tip() -> Vector3:
	var pull := smoothstep(.18,.67,action_time/action_duration) if active_action=="belt" else 1.0
	return wardrobe.local_point(Vector3(-.2,1.43,-.29).lerp(Vector3(.21,.97,-.21),pull),1.0)

func _pose_belt(seated: float) -> void:
	var start := wardrobe.local_point(Vector3(-.24,1.47,-.31),1.0)
	var end := _belt_tip()
	var axis := end-start
	belt.visible = seated>.97 and axis.length()>.075
	if not belt.visible: return
	belt.position = (start+end)*.5
	belt.basis = Basis(Quaternion(Vector3.UP,axis.normalized()))*Basis.from_scale(Vector3(.044,axis.length(),.012))

func _attach_grips(wheel: Node3D) -> void:
	for side: int in [-1, 1]:
		var grip := Marker3D.new()
		grip.name = "DriverGripLeft" if side < 0 else "DriverGripRight"
		wheel.add_child(grip)
		grip.position = config.steering_grip * Vector3(side,1,1)
		grip_targets.append(grip)

func _steering_grip(index: int, side: int) -> Vector3:
	# Follow the spokes on ordinary turns. Near full lock let the rim slide
	# through the lower hand while the upper hand continues to push. Both
	# markers stay exactly on the rim, without crossing or stretching arms.
	var marker := grip_targets[index]
	var angle: float = marker.get_parent().rotation.z
	var turn := absf(angle)
	var arc := 1.74 if side*angle > 0 else 1.04
	var follow := minf(turn,.63)+(arc-.63)*tanh(maxf(0.0,turn-.63)/(arc-.63))
	var point: Vector3 = config.steering_grip * Vector3(side,1,1)
	marker.position = point.rotated(Vector3.BACK,signf(angle)*follow-angle)
	return marker.global_position

func _lie_down(standing: Transform3D, feet: Vector3) -> Transform3D:
	var support := sleep_surface if has_sleep_surface else Transform3D(_foot_basis*Basis(Vector3.UP,PI*.5),feet)
	var hips: Vector3 = (rest_world[&"Hips"] as Transform3D).origin*wardrobe._body
	var pivot := (standing*hips).lerp(support*Vector3(0,.15,-.03),sleep_blend)
	var pose := standing.basis.slerp(support.basis,sleep_blend)*Basis(Vector3.RIGHT,PI*.5*sleep_blend)
	return Transform3D(pose,pivot-pose*hips)

func sync_pose(dt: float, body: Node3D, wheel: Node3D, walking: bool, feet: Vector3, yaw: float, crouched: bool, own_eyes: bool, prone := 0.0) -> void:
	if not skeleton: return
	if not grip_targets.is_empty() and (not is_instance_valid(grip_targets[0]) or grip_targets[0].get_parent() != wheel):
		configure(config)
	if passenger_seat < 0 and grip_targets.is_empty(): _attach_grips(wheel)
	var changed := initialized and was_walking != walking
	if changed and walking and not fireside.is_empty():
		# A late observer first saw the default car pose, but this traveller
		# was already sitting at the camp; there was no door transition.
		board_time = BOARD_SECONDS
		_sit_phase = 1.0
	elif changed:
		board_time = -door_delay
		board_from = global_transform
	if not active_action.is_empty():
		action_time += minf(dt,.1)
		if pouring and active_action=="pour": action_time = minf(action_time,.55*action_duration)
		if action_time >= action_duration: active_action = ""
	if active_action!="wheel" and not wheel_tool.item.is_empty(): wheel_tool.clear()
	var gesture: float = GESTURE.sample_baked(action_time / action_duration) if not active_action.is_empty() else 0.0
	prone_blend = clampf(prone,0,1) if walking else 0.0
	sleep_blend = gesture if walking and active_action.begins_with("sleep_") else 0.0
	_foot_basis = Basis(Vector3.UP,yaw)
	_crouch = move_toward(_crouch,float(walking and crouched),dt*5.0)
	posture_drop = .47*smoothstep(0,1,_crouch)*wardrobe._body.y if walking else 0.0
	if walking:
		match active_action:
			"rest","sleep": posture_drop = maxf(posture_drop,.73*gesture)
			"wheel": posture_drop = maxf(posture_drop,.60*gesture)
			"siphon": posture_drop = maxf(posture_drop,.35*gesture)
			"feed","pet": posture_drop = maxf(posture_drop,.46*gesture)
			"collect": posture_drop = maxf(posture_drop,.23*gesture)
	var target := Transform3D(_foot_basis,feet+_foot_basis.z*.13)
	if not walking:
		var anchor: Vector3 = config.driver_seat if passenger_seat < 0 else config.passenger_seats[passenger_seat]
		target = body.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * .91), anchor)
	else:
		target.origin.y -= posture_drop
	var sitting := walking and not fireside.is_empty()
	if sitting:
		_seat_pose = Transform3D(Basis(Vector3.UP,fireside.yaw),fireside.point)
	_sit_phase = move_toward(_sit_phase,float(sitting),minf(dt,.1)*2.1) if walking else 0.0
	sit_weight = smoothstep(0,1,_sit_phase)
	if sit_weight>0:
		var hips: Vector3 = (rest_world[&"Hips"] as Transform3D).origin*wardrobe._body
		var goal := _seat_pose.translated_local(Vector3(0,.11,0)-hips)
		target = target.interpolate_with(goal,sit_weight)
	elif sleep_blend>0:
		target = _lie_down(target,feet)
	elif prone_blend>0:
		var hip: Vector3 = (rest_world[&"Hips"] as Transform3D).origin*wardrobe._body
		var lowered := feet+_foot_basis.z*.74+Vector3.UP*.205
		var pivot := (target*hip).lerp(lowered,prone_blend)
		target.basis = _foot_basis*Basis(Vector3.RIGHT,-PI*.5*prone_blend)
		target.origin = pivot-target.basis*hip
	var delta := Vector3(feet.x-last_feet.x,0,feet.z-last_feet.z)
	var step := delta.length()
	var moving := walking and not changed and initialized and step>.001 and step<1.0
	if moving:
		running = dt>0 and step>dt*3.8 and not carrying
		_stride_axis = _foot_basis.inverse()*(delta/step)
		walk_phase = fmod(walk_phase + step * (4.4 if running else 5.4), TAU)
	_stride = move_toward(_stride,float(moving),dt*8.0) if walking and not changed else 0.0
	if _stride==0: running = false
	last_feet = feet
	was_walking = walking
	initialized = true
	# Camera mode switches can pass a sentinel 1s delta. Advance the physical
	# transition only on subsequent simulation ticks.
	if not changed: board_time = minf(BOARD_SECONDS, board_time + dt)
	var board := smoothstep(0.0, BOARD_SECONDS, board_time)
	global_transform = board_from.interpolate_with(target, board) if board < 1.0 else target
	if board < 1.0:
		if doorway.is_finite():
			# The sill is a waypoint on the path through the open door.
			var middle := body.to_global(doorway)
			var half := board_from.origin.lerp(target.origin, .5)
			global_position += (middle - half) * (4.0 * board * (1.0 - board))
		else:
			global_position.y -= sin(board * PI) * .10
	if simple_hands or _hand_fade > 0.0:
		var fade := .74*smoothstep(.03,.31,-look.y) if own_eyes and not walking and simple_hands else 0.0
		if not is_equal_approx(fade,_hand_fade):
			_fade_hands(fade)
	wardrobe.visible_to_owner(own_eyes,not walking)
	for head in heads:
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if own_eyes else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var eyelids: ColorRect = $RestView/Eyelids
	eyelids.visible = own_eyes and (active_action in ["rest", "sleep"] or sleep_blend>0)
	if eyelids.visible:
		var progress := action_time / action_duration
		var closed := smoothstep(.18,.50,progress) * (1.0 - smoothstep(.64,.94,progress))
		(eyelids.material as ShaderMaterial).set_shader_parameter("closed",closed)
	var stable := not walking and board_time >= BOARD_SECONDS and active_action.is_empty()
	if stable and seated_cached and look == _previous_look and (passenger_seat >= 0 or wheel.transform.is_equal_approx(last_wheel)):
		return
	seated_cached = stable
	_previous_look = look
	last_wheel = wheel.transform
	skeleton.reset_bone_poses()
	var seated := (1.0 - board if walking else board) if board < 1.0 else float(not walking)
	wardrobe.apply(self,seated)
	_pose_body(seated,gesture)
	_pose_belt(seated)
	_pose_arms(seated,body,gesture)
	if not wheel_tool.item.is_empty(): wheel_tool.align(self)
	_reveal()

func _joint(bone: StringName) -> Vector3:
	return skeleton.to_global(skeleton.get_bone_global_pose(bones[bone]).origin)

func eye_position() -> Vector3:
	return skeleton.to_global(skeleton.get_bone_global_pose(bones[&"Head"])*Vector3(0,.1,-.13))

func _world_rotate(bone: StringName, delta: Quaternion) -> void:
	var i: int = bones[bone]
	var parent_index := skeleton.get_bone_parent(i)
	var parent_basis := skeleton.global_basis.orthonormalized()
	if parent_index >= 0:
		parent_basis *= skeleton.get_bone_global_pose(parent_index).basis.orthonormalized()
	var parent_rotation := parent_basis.get_rotation_quaternion()
	var rotation := parent_rotation.inverse() * delta * parent_rotation * skeleton.get_bone_pose_rotation(i)
	skeleton.set_bone_pose_rotation(i, rotation.normalized())

func _local_joint(bone: StringName) -> Vector3:
	return skeleton.get_bone_global_pose(bones[bone]).origin

func _aim(bone: StringName, child: StringName, goal: Vector3) -> void:
	var origin := _local_joint(bone)
	var before := (_local_joint(child) - origin).normalized()
	var after := (goal - origin).normalized()
	if before.is_zero_approx() or after.is_zero_approx(): return
	var basis := skeleton.global_basis.orthonormalized()
	_world_rotate(bone, Quaternion(basis*before,basis*after))

## Analytical two-link solve. The pole is a direction in actor space.
func _solve(a: StringName, b: StringName, c: StringName, end_point: Vector3, pole: Vector3) -> void:
	end_point = skeleton.to_local(end_point)
	var start := _local_joint(a)
	var l1 := start.distance_to(_local_joint(b))
	var l2 := _local_joint(b).distance_to(_local_joint(c))
	var axis := start.direction_to(end_point)
	if axis.is_zero_approx() or minf(l1,l2) <= .0001: return
	var d := clampf(start.distance_to(end_point), absf(l1-l2) + .0001, l1+l2-.0001)
	var along := (d*d + l1*l1 - l2*l2) / (2*d)
	var height := sqrt(maxf(0.0, l1*l1-along*along))
	var bend := (skeleton.global_basis.inverse()*global_basis*pole).slide(axis)
	if bend.length_squared() < .000001:
		bend = axis.cross(Vector3.RIGHT if absf(axis.x) < .8 else Vector3.UP)
	bend = bend.normalized()
	_aim(a, b, start + along*axis + bend*height)
	_aim(b, c, end_point)

func _pose_body(seated: float, gesture: float) -> void:
	var resting := active_action in ["rest", "sleep"]
	var lean := .39 if active_action in ["oil","wheel","service","siphon","repair","pet","feed","collect","chop","cut"] else .0
	var bow := seated * .43 + lean*gesture + .28*_crouch + (gesture * .24 if resting else 0.0)
	bow = lerpf(bow,.16,sit_weight)
	if running: bow += .17*_stride
	if carrying: bow -= .10*(1.0-seated)
	if active_action=="wheel": bow += .24*gesture
	bow = lerpf(bow,.07,sleep_blend)
	bow = lerpf(bow,-.13,prone_blend)
	_world_rotate(&"Spine", Quaternion(global_basis.x.normalized(), -bow))
	if _stride>0:
		_world_rotate(&"Chest",Quaternion(global_basis.y.normalized(),.09*sin(walk_phase)*_stride))
	var neck := lerpf(-gesture*.46 if resting else .08*seated,.69,prone_blend)
	if active_action=="greet": neck -= .23*gesture
	if active_action in ["read","chop","cook","stir","repair","wheel"]: neck -= .30*gesture
	if active_action in ["drink","tea","coffee"]: neck += .16*gesture
	neck -= .15*sleep_blend
	_world_rotate(&"Head", Quaternion(global_basis.x.normalized(),neck))
	if seated > .1:
		_world_rotate(&"Head", Quaternion(global_basis.y.normalized(),clampf(look.x,-.84,.84)*seated))
		_world_rotate(&"Head", Quaternion(global_basis.x.normalized(),clampf(look.y,-.35,.35)*seated))
	if resting:
		_world_rotate(&"Head", Quaternion(global_basis.z.normalized(), -gesture*(.42 if active_action=="sleep" else .19)))
	for side: int in [-1, 1]:
		var limb: Array = LIMBS[0 if side < 0 else 1]
		var swing := sin(walk_phase)*side*_stride
		var lift := maxf(0,cos(walk_phase)*side)*_stride*(.21 if running else .10)
		var ankle := Vector3(side*.135*wardrobe.fitted.x,.105*wardrobe.fitted.y+lift+posture_drop,-.02-side*.060)
		ankle += _stride_axis*swing*(.39 if running else .18 if carrying else .27)
		if resting: ankle += Vector3(.082*side,0,-.56)*gesture
		if sleep_blend>0:
			ankle = ankle.lerp(Vector3(side*.12,.25 if active_action in ["sleep_van","sleep_tent"] else .15,.045),sleep_blend)
		var seat_ankle := Vector3(side*.17*wardrobe.fitted.x, .57, -.52)
		if side < 0 and active_action == "shift" and config.transmission_type == "manual":
			seat_ankle += Vector3(.012, .038, -.13)*gesture
		var foot := to_global(ankle.lerp(seat_ankle, seated))
		if sit_weight>0:
			var seat_foot := _seat_pose*Vector3(side*.18*wardrobe.fitted.x,-.4,-.46*wardrobe.fitted.y)
			foot = foot.lerp(seat_foot,sit_weight)
		var knee := Vector3(side*.06,0,-1)
		if prone_blend>0:
			var start := Vector3(side*.135,.105,.11-side*.06)
			foot = last_feet+_foot_basis*start.lerp(Vector3(side*.2,.12,1.52),prone_blend)
			knee = knee.lerp(Vector3(side,0,0),prone_blend)
		_solve(limb[0],limb[1],limb[2],foot,knee)
		var bone: StringName = limb[2]
		var current := (skeleton.global_basis * skeleton.get_bone_global_pose(bones[bone]).basis).orthonormalized()
		var shoe := global_basis.orthonormalized()
		if prone_blend>0: shoe = _foot_basis*Basis(Vector3.RIGHT,-.24*prone_blend)
		var desired := shoe * (rest_world[bone] as Transform3D).basis.orthonormalized()
		_world_rotate(bone, (desired * current.inverse()).get_rotation_quaternion())

func _action_hand(side: int, body: Node3D) -> Vector3:
	var t := action_time/action_duration
	if sleep_blend>0: return Vector3(side*.085,1.105+side*.04,-.20)
	match active_action:
		"rest": return Vector3(side*.16,1.10,-.39)
		"sleep": return Vector3(.080+side*.044,1.49-side*.027,-.43+side*.025)
		"eat":
			if side<0: return Vector3(-.12,1.27,-.32)
			var bite := smoothstep(.27,.53,t)*(1.0-smoothstep(.64,.83,t))
			return Vector3(-.07,1.34,-.32).lerp(Vector3(.064,1.48,-.205),bite)
		"read": return Vector3(side*.14,1.34,-.38)
		"carry": return Vector3(side*.17,1.13,-.39)
		"repair":
			if side<0: return Vector3(-.06,1.14,-.38)
			return Vector3(.07+.055*sin(action_time*10),1.21,-.38+.03*cos(action_time*10))
		"stir","cook","cut","chop":
			if side<0: return Vector3(-.09,1.19,-.37)
			var phase := action_time*15
			if active_action in ["cut","chop"]: return Vector3(.09,1.19+.075*sin(phase),-.4)
			return Vector3(-.09+.055*cos(phase),1.32,-.37+.055*sin(phase))
		"wheel":
			if not wheel_tool.item.is_empty(): return wheel_tool.fallback(side,action_time)
			if side<0: return Vector3(-.18,.79,-.4)
			return Vector3(.065+.09*cos(action_time*8),.75+.09*sin(action_time*8),-.44)
		"siphon":
			if side<0: return Vector3(-.22,1.01,-.54)
			return Vector3(.16,1.17+.027*sin(action_time*5),-.57)
		"pour","refuel":
			if not carrying and side != (-1 if can_side<0 else 1): return Vector3.INF
			return Vector3(side*.145,1.17+.12*smoothstep(.28,.55,t),-.49)
		"hood","oil","service":
			var lift := smoothstep(.05,.35,t)*(1-smoothstep(.65,.94,t))
			if side<0 or active_action=="hood": return Vector3(side*.22,1.13+.48*lift,-.47)
			return Vector3(.13,1.2+.11*lift,-.49)
	if side<0: return Vector3.INF
	match active_action:
		"tea","coffee","drink": return Vector3(.095,1.48,-.22)
		"pet": return Vector3(.085+.08*sin(9*action_time),.80,-.43+.06*cos(9*action_time))
		"feed": return Vector3(.08,.81,-.49)
		"collect": return Vector3(.14,.72,-.44-.08*sin(10*action_time))
		"call": return Vector3(.10,1.56,-.19)
		"wave": return Vector3(.33+.13*sin(12*action_time),1.81,-.26)
		"greet": return Vector3(.16,1.70,-.16)
		"point": return Vector3(.18,1.40,-.56)
		"wash": return Vector3(.13+.16*sin(9*action_time),1.18+.1*cos(9*action_time),-.49)
		"shift": return to_local(body.to_global(lever_position()))
		"belt": return _belt_tip()
	return Vector3.INF

func _pose_arms(seated: float, body: Node3D, gesture: float) -> void:
	bottle.visible = active_action in ["drink","oil","service"] or (active_action=="pour" and can_side==0)
	bowl.visible = active_action in ["eat","stir","cook"]
	spoon.visible = bowl.visible
	var tool := ""
	match active_action:
		"tea","coffee": tool = "mug"
		"read": tool = "notebook"
		"cut","chop": tool = "knife"
		"wheel": tool = "wrench" if wheel_tool.item.is_empty() else ""
		"repair": tool = "wrench"
		"wash": tool = "sponge"
	for key in tools: tools[key].visible = key==tool
	for index in 2:
		var side := -1 if index == 0 else 1
		var limb: Array = LIMBS[index]
		var hand: StringName = limb[5]
		var forearm: StringName = limb[4]
		var swing := sin(walk_phase)*side*_stride*(.29 if running else .16)
		var palm := to_global(Vector3(side*.276,.834,-.101+swing)*wardrobe.fitted)
		if carrying:
			var width := .295 if held_item=="spare_wheel" else .20 if held_item=="bicycle" else .15
			palm = to_global(Vector3(side*width,1.12*wardrobe.fitted.y+.014*cos(2*walk_phase)*_stride,-.40))
		var grip := palm
		if seated > 0:
			grip = _steering_grip(index,side) if passenger_seat < 0 else to_global(wardrobe.local_point(Vector3(side*.16,1.05,-.27),seated))
		palm = palm.lerp(grip,seated)
		if sit_weight>0 and not carrying:
			palm = palm.lerp(_seat_pose*Vector3(side*.18,.23,-.35),sit_weight)
		var fingers := (global_basis * Vector3(0,-1,-.16)).normalized()
		if sit_weight>0: fingers = fingers.lerp(_seat_pose.basis*Vector3(-side*.24,-.14,-.96),sit_weight)
		if carrying: fingers = (global_basis*Vector3(-side*.65,.1,-.78)).normalized()
		fingers = fingers.lerp((body.global_basis * Vector3(0,.22,-1)).normalized(), seated).normalized()
		if gesture>0:
			var hand_target := _action_hand(side,body)
			if hand_target.is_finite():
				if active_action not in ["shift","belt"]:
					hand_target = wardrobe.local_point(hand_target,seated)
				var direction := Vector3(0,.6,-.65)
				match active_action:
					"wave","greet": direction = Vector3(.25*sin(12*action_time),1,0)
					"point","wash","feed","pet","siphon": direction = Vector3.FORWARD
					"wheel","repair","read","pour","refuel": direction = Vector3(-side*.6,0,-.8)
				var goal := to_global(hand_target)
				var contact := service_targets[index]
				if contact.is_finite() and active_action in ["wheel","service","oil","hood"] and to_local(contact).z<-.06:
					var shoulder := _joint(limb[3])
					var joint := _joint(forearm)
					var reach := shoulder.distance_to(joint)+joint.distance_to(_joint(hand))
					var weight := 1.0-smoothstep(reach-.02,reach+.12,shoulder.distance_to(contact))
					goal = goal.lerp(contact,weight)
					direction = Vector3.FORWARD
				palm = palm.lerp(goal,gesture)
				fingers = fingers.lerp((global_basis*direction).normalized(),gesture).normalized()
		var elbow := Vector3(side*lerpf(.26,.68,seated),-1,.38)
		if seated>0 and passenger_seat<0:
			var relative: Vector3 = body.to_local(grip) - config.steering_wheel
			elbow.y += .36*smoothstep(.03,.14,relative.y)
		if prone_blend>0:
			palm = palm.lerp(to_global(Vector3(side*.14,1.52,.12)),prone_blend)
			fingers = fingers.lerp(global_basis*Vector3(-side*.65,.75,0),prone_blend).normalized()
			elbow = elbow.lerp(Vector3(side,-.18,-.21),prone_blend)
		# The palm centre sits forward of the rig's wrist pivot.
		var wrist := palm - fingers * .049 * global_basis.get_scale().y
		_solve(limb[3],forearm,hand,wrist,elbow)
		var current := (skeleton.global_basis * skeleton.get_bone_global_pose(bones[hand]).basis).orthonormalized()
		var neutral: Transform3D = rest_world[hand]
		var base_direction := ((rest_world[hand] as Transform3D).origin - (rest_world[forearm] as Transform3D).origin).normalized()
		var actor_basis := global_basis.orthonormalized()
		var local_fingers := actor_basis.inverse() * fingers
		var desired := actor_basis * Basis(Quaternion(base_direction,local_fingers)) * neutral.basis.orthonormalized()
		_world_rotate(hand, (desired * current.inverse()).get_rotation_quaternion())
		var actual := _joint(hand) + fingers * .049 * global_basis.get_scale().y
		grip_error[index] = actual.distance_to(grip)
		hand_centers[index] = actual
		var prop_basis := global_basis.orthonormalized()
		if side > 0 and tool:
			var at := actual
			var turn := prop_basis
			match tool:
				"notebook":
					at = hand_centers[0].lerp(actual,.5)
					turn = prop_basis.rotated(prop_basis.x,.62)
				"mug": turn = prop_basis.rotated(prop_basis.x,.56*gesture)
				"wrench": turn = prop_basis.rotated(prop_basis.z,(.65*sin(8*action_time)+(PI if active_action=="wheel" else 0.0))*gesture)
				"knife": turn = prop_basis.rotated(prop_basis.x,.19*cos(15*action_time)*gesture)
			tools[tool].global_transform = Transform3D(turn,at)
		if side > 0 and bottle.visible:
			var tilt := .90 if active_action=="drink" else -1.87
			bottle.global_transform = Transform3D(prop_basis.rotated(prop_basis.x, gesture*tilt), actual)
		if side < 0 and bowl.visible:
			bowl.global_transform = Transform3D(prop_basis,actual + prop_basis.y*.03)
		if side > 0 and spoon.visible:
			spoon.global_transform = Transform3D(prop_basis.rotated(prop_basis.x,-gesture*.60),actual)
