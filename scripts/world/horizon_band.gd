extends MeshInstance3D
## Visual extension of the two ends of the streaming window. The lateral
## edges are always >= 500 m from the car, beyond the full-haze distance.
## Only the outermost strip is continued. Never include these faces in Jolt
## or in the drivable-surface index.

const WIDTH := 101
const DEPTHS := [0.0,45.0,120.0,240.0,400.0,540.0]
var _source := 0

static func remember(chunk: Node3D, land: Array) -> void:
	var rows := []
	for field in [Mesh.ARRAY_VERTEX,Mesh.ARRAY_NORMAL,Mesh.ARRAY_TEX_UV,Mesh.ARRAY_COLOR]:
		var data = land[field]
		rows.append([data.slice(0,WIDTH),data.slice(data.size()-WIDTH)])
	chunk.set_meta(&"end_rows",rows)

func sync(chunk: Node3D, north: bool, seed_value: int) -> void:
	if chunk==null:
		hide()
		return
	show()
	if _source==chunk.get_instance_id(): return
	_source = chunk.get_instance_id()
	position = chunk.position
	var rows: Array = chunk.get_meta(&"end_rows")
	var index := 0 if north else 1
	var vertices: PackedVector3Array = rows[0][index]
	var normals: PackedVector3Array = rows[1][index]
	var uv: PackedVector2Array = rows[2][index]
	var colors: PackedColorArray = rows[3][index]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var phase := float(seed_value%739)*0.013
	for depth: float in DEPTHS:
		var step := -depth if north else depth
		for i in WIDTH:
			var v := vertices[i]
			v.z += step
			var x := v.x+position.x
			var z := v.z+position.z
			var ridge := 12.0*sin(x/97.0+phase)+8.0*cos(z/85.0-x/144.0)
			v.y = maxf(-2.0,v.y+smoothstep(0,215,depth)*ridge)
			surface.set_normal(normals[i].lerp(Vector3.UP,smoothstep(0,120,depth)).normalized())
			surface.set_color(colors[i])
			surface.set_uv(uv[i]+Vector2(0,step*0.46/12.5))
			surface.add_vertex(v)
	for row in DEPTHS.size()-1:
		for col in WIDTH-1:
			var a := row*WIDTH+col
			var b := a+WIDTH
			for i in ([a,b,a+1,b,b+1,a+1] if north else [a,a+1,b,b,a+1,b+1]):
				surface.add_index(i)
	mesh = surface.commit()
	reset_physics_interpolation()
