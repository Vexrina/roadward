extends RefCounted

const SCENERY := 1 << 1
static var _sources := {}
static var _spark: BoxMesh

static func warm_up(parent: Node3D) -> void:
	if _spark or DisplayServer.get_name() == "headless": return
	var preview := SubViewport.new()
	preview.size = Vector2i(64,64)
	preview.own_world_3d = true
	preview.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	parent.add_child(preview)
	var camera := Camera3D.new()
	camera.environment = parent.atmosphere
	camera.position = Vector3(0,0.8,3)
	preview.add_child(camera)
	var holder := Node3D.new()
	preview.add_child(holder)
	attach(holder,"fire",false)
	attach(holder,"pump",false)
	var label := Label3D.new()
	label.text = "Дорожная почта · АИ-92"
	label.position.y = 1.15
	holder.add_child(label)
	var sun := DirectionalLight3D.new()
	holder.add_child(sun)
	holder.add_child(DirectionalLight3D.new())
	# Compile the same lit vertex formats used on the road and at stations.
	var start: Node3D = parent.chunks[0]
	for part in start.find_children("*","GeometryInstance3D",true,false):
		var copy
		if part is MeshInstance3D:
			copy = MeshInstance3D.new()
			copy.mesh = part.mesh
		elif part is MultiMeshInstance3D:
			copy = MultiMeshInstance3D.new()
			copy.multimesh = part.multimesh
		else: continue
		copy.layers = part.layers
		copy.material_override = part.material_override
		copy.transform = part.global_transform
		holder.add_child(copy)
	var lamps := holder.find_children("*","OmniLight3D",true,false)
	for frame in 4:
		sun.shadow_enabled = parent.sun.shadow_enabled
		for i in lamps.size(): lamps[i].visible = i<frame
		await RenderingServer.frame_post_draw
		if not is_instance_valid(preview): return
	preview.queue_free()

## Parent is the interactive collider, so light and mesh follow chunk lifetime.
static func attach(body: Node3D, action: String, audible := true) -> void:
	var fire := action == "fire"
	var tint := Color("#ffa955") if fire else Color("#ffdfac")
	var source := MeshInstance3D.new()
	if not _sources.has(fire):
		var mesh: PrimitiveMesh
		if fire:
			var flame := CylinderMesh.new()
			flame.top_radius = 0.0
			flame.bottom_radius = 0.28
			flame.height = 0.76
			flame.radial_segments = 6
			mesh = flame
		else:
			var diffuser := BoxMesh.new()
			diffuser.size = Vector3(0.74,0.065,0.27)
			mesh = diffuser
		var material := StandardMaterial3D.new()
		material.albedo_color = tint
		material.emission_enabled = true
		material.emission = tint
		material.emission_energy_multiplier = 1.4
		mesh.material = material
		_sources[fire] = mesh
	source.mesh = _sources[fire]
	source.position = Vector3(0.09,0.12,0.08) if fire else Vector3(-0.49,2.29,0.0)
	source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(source)
	var light := OmniLight3D.new()
	light.position = source.position + (Vector3.UP * 0.53 if fire else Vector3.DOWN * 0.14)
	light.light_color = tint
	light.light_energy = 1.55 if fire else 1.85
	light.omni_range = 5.2 if fire else 7.4
	light.light_cull_mask = SCENERY
	light.distance_fade_enabled = true
	light.set_meta(&"managed",true)
	light.distance_fade_begin = 18.0
	light.distance_fade_length = 12.0
	body.add_child(light)
	if fire:
		light.set_meta(&"fire", true)
		_embers(body, source.position)
		if audible: body.add_to_group("roadward_camp_sounds")

static func _embers(body: Node3D, at: Vector3) -> void:
	var sparks := CPUParticles3D.new()
	sparks.position = at
	sparks.amount = 15
	sparks.visibility_range_end = 80.0
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.preprocess = .7
	sparks.lifetime = 1.1
	sparks.direction = Vector3.UP
	sparks.spread = 27.0
	sparks.gravity = Vector3(0.16,0.28,0)
	sparks.initial_velocity_min = .7
	sparks.initial_velocity_max = 1.5
	sparks.scale_amount_min = .45
	if not _spark:
		_spark = BoxMesh.new()
		_spark.size = Vector3(.026,.05,.026)
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.albedo_color = Color("#ffb95e")
		_spark.material = glow
	sparks.mesh = _spark
	body.add_child(sparks)
