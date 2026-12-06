extends RefCounted

## Parent is the interactive collider, so light and mesh follow chunk lifetime.
static func attach(body: Node3D, action: String) -> void:
	var fire := action == "fire"
	var tint := Color("#ffa955") if fire else Color("#ffdfac")
	var source := MeshInstance3D.new()
	if fire:
		var flame := CylinderMesh.new()
		flame.top_radius = 0.0
		flame.bottom_radius = 0.28
		flame.height = 0.76
		flame.radial_segments = 6
		source.mesh = flame
		source.position = Vector3(0.09,0.12,0.08)
	else:
		var diffuser := BoxMesh.new()
		diffuser.size = Vector3(0.74,0.065,0.27)
		source.mesh = diffuser
		source.position = Vector3(-0.49,2.29,0.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.emission_enabled = true
	material.emission = tint
	material.emission_energy_multiplier = 1.4
	source.material_override = material
	source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(source)
	var light := OmniLight3D.new()
	light.position = source.position + (Vector3.UP * 0.53 if fire else Vector3.DOWN * 0.14)
	light.light_color = tint
	light.light_energy = 1.55 if fire else 1.85
	light.omni_range = 5.2 if fire else 7.4
	light.distance_fade_enabled = true
	light.distance_fade_begin = 38.0
	light.distance_fade_length = 12.0
	body.add_child(light)
