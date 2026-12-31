extends RefCounted
## Only the main thread touches imported scenes. Each source produces one
## shared mesh and the pole's two attachment points in Godot coordinates.
const Line := preload("res://scripts/world/roadside_line.gd")
const MODELS := [
	preload("res://assets/roadside/pine.glb"),
	preload("res://assets/roadside/bush.glb"),
	preload("res://assets/roadside/scrub.glb"),
	preload("res://assets/roadside/pole.glb"),
]
# The first three slots are the existing box, cone and stone.
enum { PINE = 3, BUSH, SCRUB, POLE, WIRE }

static func append(shapes: Array[Mesh], line: Line) -> void:
	for source: PackedScene in MODELS:
		var root: Node3D = source.instantiate()
		var model: MeshInstance3D = root.get_node("Model")
		if shapes.size()==POLE:
			for id in ["Wire_L","Wire_R"]:
				line.pins.append(root.get_node(id).position)
		shapes.append(model.mesh)
		root.free()
	shapes.append(_wire())

static func _wire() -> ArrayMesh:
	const SEGMENTS := 16
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SEGMENTS+1:
		var t := float(i)/SEGMENTS
		for side in 2:
			strip.set_uv(Vector2(side,t))
			strip.set_normal(Vector3(0,-4*Line.SAG*(1-2*t),-1).normalized())
			strip.add_vertex(Vector3(0,-4*Line.SAG*t*(1-t),-t))
		if i>0:
			for j in [-2,-1,0,0,-1,1]: strip.add_index(i*2+j)
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/world/line_wire.gdshader")
	strip.set_material(material)
	return strip.commit()
