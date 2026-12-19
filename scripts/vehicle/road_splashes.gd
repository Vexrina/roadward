extends RefCounted

# Compatibility has no projected Decal. Each mud panel carries one batch of flat splashes.
static func attach(shell: Node3D, panel: MeshInstance3D, wheelbase: float, material: ShaderMaterial) -> void:
	var local := shell.global_transform.affine_inverse() * panel.global_transform
	var side := signf(local.origin.x)
	if side == 0.0 or not panel.mesh: return
	var bounds := panel.get_aabb()
	var face := bounds.end.x if side>0 else bounds.position.x
	var x_scale := local.basis.x.length()
	var z_scale := local.basis.z.length()
	var y_scale := local.basis.y.length()
	if minf(x_scale,minf(y_scale,z_scale))<.0001: return
	var splash := SurfaceTool.new()
	splash.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1907 if side>0 else 1893
	for axle in [-1,1]:
		var wheel := float(axle)*wheelbase*.5
		for i in 115:
			var height := pow(rng.randf(),1.7)
			var trail := rng.randf_range(-.24,.84)+height*.36
			var z := (wheel+trail-local.origin.z)/z_scale
			var y := bounds.position.y + (.08+.85*height)*bounds.size.y
			var radius := rng.randf_range(.006,.034)*(1.2-.65*height)
			var width := radius*rng.randf_range(1.0,2.7)
			if z-width/z_scale<bounds.position.z or z+width/z_scale>bounds.end.z: continue
			var at := Vector3(face+side*.0025/x_scale,y,z)
			var uv := Vector2(.025+height*.48+rng.randf()*.46,rng.randf())
			var corners := PackedVector3Array()
			for k in 6:
				var angle := k*TAU/6.0
				var offset := Vector2(cos(angle)*width,sin(angle)*radius).rotated(.36)
				corners.append(at+Vector3(0,offset.y/y_scale,offset.x/z_scale))
			if side < 0: corners.reverse()
			splash.set_normal(Vector3.RIGHT*side)
			splash.set_uv(uv)
			for k in range(1,5):
				splash.add_vertex(corners[0])
				splash.add_vertex(corners[k])
				splash.add_vertex(corners[k+1])
	var decals := MeshInstance3D.new()
	decals.name = "RoadSplashes"
	decals.mesh = splash.commit()
	decals.material_override = material
	decals.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panel.add_child(decals)
