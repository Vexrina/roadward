extends Node3D
## Retain only the seven lamp bearings beyond the streamed terrain. Use the
## real lamp while a chunk is present, and project onto a shell just inside
## the camera's far plane otherwise. Never instantiate outlying road chunks.
const North := preload("res://scripts/story/northern_route.gd")
const Halo := preload("res://scripts/story/lantern_glow.gdshader")
const RANGE := 6000.
var _halos: Array[MeshInstance3D] = []
var _mobile: Node3D
var _mobile_lens: StandardMaterial3D
var _seed := -1
var _bearings := {}

func pin(seed_value: int, number: int, point: Vector3) -> void:
	if _seed!=seed_value:
		_bearings.clear()
		_seed = seed_value
	_bearings[number] = point

static func _halo(color: Color) -> MeshInstance3D:
	var glow := MeshInstance3D.new()
	glow.mesh = QuadMesh.new()
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = Halo
	material.set_shader_parameter("tint",color)
	glow.material_override = material
	return glow

func _install_mobile(world,car) -> void:
	_mobile = Node3D.new()
	_mobile.name = "RoadLantern"
	car._body.add_child(_mobile)
	var housing := [[],[],[]]
	world._put(housing,0,Vector3(0,-.045,0),Vector3(.32,.09,.19),Color("#343935"))
	world._put(housing,0,Vector3(0,.13,0),Vector3(.24,.025,.17),Color("#a25730"))
	for side in [-.12,.12]: world._put(housing,0,Vector3(side,.057,0),Vector3(.02,.16,.15),Color("#8e6335"))
	world._display(_mobile,housing)
	var lens := MeshInstance3D.new()
	var glass := BoxMesh.new()
	glass.size = Vector3(.21,.105,.15)
	lens.mesh = glass
	lens.position.y = .056
	_mobile_lens = StandardMaterial3D.new()
	_mobile_lens.albedo_color = Color("#ffc44d")
	_mobile_lens.emission = Color("#ffb236")
	_mobile_lens.emission_enabled = true
	lens.material_override = _mobile_lens
	_mobile.add_child(lens)
	var light := OmniLight3D.new()
	light.set_meta("managed",true)
	light.position.y = .26
	light.light_color = Color("#ffb550")
	light.light_energy = .66
	light.omni_range = 2.
	_mobile.add_child(light)

func _exit_tree() -> void:
	if is_instance_valid(_mobile): _mobile.queue_free()

func sync(world,car) -> void:
	var state: Dictionary = world.trip.north if world.trip else {}
	if state.get("ending")=="road" and is_instance_valid(car) and is_instance_valid(car._body):
		if not is_instance_valid(_mobile): _install_mobile(world,car)
		_mobile.position = Vector3(0,car.config.roof_height+.06,-.55)
		_mobile_lens.emission_energy_multiplier = 3.2 if world.sun.basis.z.y<.1 else .08
	elif is_instance_valid(_mobile):
		_mobile.queue_free()
		_mobile = null
	var count := North.lit_count(state)
	if state.get("ending") in ["keeper","relay"]: count+=1
	var night := 1.-smoothstep(-.05,.08,world.sun.basis.z.y)
	if count==0 or night<=0.:
		if visible: hide()
		return
	var camera := get_viewport().get_camera_3d()
	if camera==null: return
	if _seed!=world.world_seed:
		_bearings.clear()
		_seed = world.world_seed
	if not visible: show()
	for i in maxi(count,_halos.size()):
		if i>=_halos.size():
			var tint := Color(North.Book.SIGNALS[i].color) if i<6 else Color("#ffec94")
			var fresh := _halo(tint.lerp(Color("#ffdf77"),.36))
			_halos.append(fresh)
			add_child(fresh)
		var glow := _halos[i]
		if i>=count:
			glow.hide()
			continue
		var number := North.station(i)
		if not _bearings.has(number):
			var altitude: Vector3 = world.graph.highway_node(number*2)
			altitude.y = world._design_height(altitude)+(19. if i==6 else 11.)
			_bearings[number] = altitude
		var point: Vector3 = _bearings[number]
		if absf(point.z-camera.global_position.z)>RANGE:
			glow.hide()
			continue
		var offset := point-camera.global_position
		var distance := offset.length()
		if distance<24. or distance>RANGE or offset.dot(camera.global_basis.z)>0:
			glow.hide()
			continue
		var shell := minf(camera.far*.8,distance-(2. if i==6 else 1.))
		var radius := maxf(2.5,shell*.024)*(1.55 if i==6 else 1.)
		glow.global_transform = Transform3D(camera.global_basis.scaled_local(Vector3(radius,radius,1)),camera.global_position + offset.normalized()*shell)
		var strength := night*smoothstep(24,92,distance)*(1.-smoothstep(3000,RANGE,distance))
		glow.material_override.set_shader_parameter("gain",strength)
		glow.show()
