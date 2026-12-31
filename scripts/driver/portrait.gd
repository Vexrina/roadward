extends RefCounted
## Low-poly head built on the existing Head bone. Measurements below are mm
## relative to the neck pivot. Project the eyes, brow and lips onto the same
## cross sections as the skin to keep the details attached during morphing.
const Appearance := preload("res://scripts/driver/appearance.gd")
const SEGMENTS := 20
const FRONT := Vector3.FORWARD
# jaw, temple width, eye spacing, nose length, brow tilt, mouth width
const SHAPES := [
	[0,0,0,0,0,0], [5,1,1,-2,1,2], [-3,-1,-1,4,0,-1], [11,3,2,2,-2,3],
	[-5,0,0,-4,2,1], [0,-1,-2,3,-2,-2], [6,4,2,0,1,4], [-8,3,0,1,2,1]]
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _rows: Array[Vector4] = []
var _skin: Color
var _hair: Color
var _iris: Color
var _cloth: Color
var _look: Dictionary
var _shape: Array
var _spacing: float

func build(look: Dictionary, hat: Color, visor: Color) -> ArrayMesh:
	_look = look
	_shape = SHAPES[look.face]
	_skin = Appearance.color(look,"skin")
	_hair = Appearance.color(look,"hair")
	_iris = Appearance.color(look,"iris")
	_cloth = Appearance.color(look,"jacket")
	_spacing = 35.0 + _shape[2] + look.eyes*7.0
	_skull()
	for side in [-1,1]:
		_ear(side)
		_eye(side)
	_nose()
	_lips()
	_cut()
	if hat.a > 0.0: _cap(hat,visor)
	var array := []
	array.resize(Mesh.ARRAY_MAX)
	array[Mesh.ARRAY_VERTEX] = _vertices
	array[Mesh.ARRAY_NORMAL] = _normals
	array[Mesh.ARRAY_COLOR] = _colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,array)
	var pigment := StandardMaterial3D.new()
	pigment.vertex_color_use_as_albedo = true
	pigment.vertex_color_is_srgb = true
	pigment.roughness = .92
	pigment.resource_name = "Portrait"
	mesh.surface_set_material(0,pigment)
	return mesh

func _tri(a: Vector3,b: Vector3,c: Vector3,tint: Color,out: Vector3) -> void:
	var normal := (c-a).cross(b-a)
	if normal.length_squared()<.0001: return
	if normal.dot(out)<0:
		normal = -normal
		var tmp := b
		b = c
		c = tmp
	normal = normal.normalized()
	_vertices.append(a*.001)
	_vertices.append(b*.001)
	_vertices.append(c*.001)
	for i in 3:
		_colors.append(tint)
		_normals.append(normal)

func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,tint: Color,out: Vector3) -> void:
	_tri(a,b,c,tint,out)
	_tri(a,c,d,tint,out)

func _ring(y: float, rx: float, rz: float, z: float, x := 0.0, count := SEGMENTS) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for i in count:
		var theta := TAU*i/count
		ring.append(Vector3(x+rx*sin(theta),y,z-rz*cos(theta)))
	return ring

func _join(bottom: PackedVector3Array, top: PackedVector3Array, tint: Color, x := 0.0, z := 0.0) -> void:
	for i in bottom.size():
		var j := (i+1)%bottom.size()
		var outward := (bottom[i]+bottom[j]+top[i]+top[j])*.25
		outward.x -= x
		outward.z -= z
		outward.y = 0.0
		_quad(bottom[i],bottom[j],top[j],top[i],tint,outward)

func _disc(ring: PackedVector3Array, center: Vector3, normal: Vector3, tint: Color) -> void:
	for i in ring.size(): _tri(center,ring[i],ring[(i+1)%ring.size()],tint,normal)

func _oval(center: Vector3, extent: Vector3, tint: Color) -> void:
	var bottom := _ring(center.y-extent.y*.59,extent.x*.81,extent.z*.81,center.z,center.x,9)
	var middle := _ring(center.y,extent.x,extent.z,center.z,center.x,9)
	var top := _ring(center.y+extent.y*.61,extent.x*.79,extent.z*.79,center.z,center.x,9)
	_join(bottom,middle,tint,center.x,center.z)
	_join(middle,top,tint,center.x,center.z)
	_disc(bottom,center-Vector3.UP*extent.y,Vector3.DOWN,tint)
	_disc(top,center+Vector3.UP*extent.y,Vector3.UP,tint)

func _skull() -> void:
	var jaw: float = _shape[0]+_look.jaw*13.0
	var temple: float = _shape[1]
	_rows = [Vector4(-5,42+jaw*.64,58,-26), Vector4(10,62+jaw*.94,75,-19),
		Vector4(34,75+jaw,90,-10), Vector4(65,85+jaw*.38,98,-5),
		Vector4(90,91+temple,101,-3), Vector4(115,91+temple,103,-2),
		Vector4(143,89+temple,99,1), Vector4(166,79+temple,85,4),
		Vector4(185,55,64,5), Vector4(195,28,40,6)]
	var previous := PackedVector3Array()
	for i in _rows.size():
		var row := _rows[i]
		var current := _ring(row.x,row.y,row.z,row.w)
		var tint := _skin
		if _look.beard==2 and i<=1: tint = _hair
		elif i==2 and _look.beard==2: tint = _hair.lightened(.03)
		elif i==3: tint = _skin.lerp(Color("#bb6047"),.065)
		if i==0: _disc(current,Vector3(0,-7,-31),Vector3.DOWN,tint)
		else: _join(previous,current,tint)
		previous = current
	_disc(previous,Vector3(0,200,5),Vector3.UP,_skin)

func _z(x: float, y: float) -> float:
	var row := _rows[0]
	for i in range(1,_rows.size()):
		var end := _rows[i]
		if y <= end.x:
			row = row.lerp(end,(y-row.x)/(end.x-row.x))
			break
		row = end
	# Match the polygons of the ring, including their flat facets.
	var step := TAU/SEGMENTS
	var ratio := clampf(absf(x)/row.y,0,.999)
	var sector := floorf(asin(ratio)/step)*step
	var weight := inverse_lerp(sin(sector),sin(sector+step),ratio)
	return row.w-row.z*lerpf(cos(sector),cos(sector+step),weight)

func _project(x: float, y: float, relief: float) -> Vector3:
	return Vector3(x,y,_z(x,y)-relief)

func _ear(side: int) -> void:
	if _look.haircut == 1: return
	var center := Vector3(side*91.0,77.0,0)
	_oval(center,Vector3(13.5,23,14),_skin.lerp(Color("#c4704d"),.18))
	_oval(center+Vector3(side*5.0,1,-8.5),Vector3(6,12,6),_skin.darkened(.19))

func _eye(side: int) -> void:
	var lash := _hair.darkened(.40)
	var x := _spacing*side
	var y := 94.0
	var upper := PackedVector3Array()
	var lower := PackedVector3Array()
	var curve := [0,5.3,7.2,7.0,5.1,0]
	var arc := [0,-3.3,-4.9,-4.9,-3.2,0]
	for i in 6:
		var u := x+(i*7.4-18.5)*side
		upper.append(_project(u,y+curve[i]+i*.47,2.4))
		lower.append(_project(u,y+arc[i]+i*.47,2.4))
	for i in 5:
		_quad(upper[i],upper[i+1],lower[i+1],lower[i],Color("#f1e7d2"),FRONT)
		_quad(upper[i]+Vector3.UP*2.7,upper[i+1]+Vector3.UP*2.7,upper[i+1],upper[i],lash,FRONT)
	for band in 3:
		var r := [6.8,5.7,2.75][band] as float
		var tint: Color = [_iris.darkened(.42),_iris,Color("#241f1d")][band]
		var path := PackedVector3Array()
		for i in 12:
			var theta := TAU*i/12.0
			path.append(_project(x+cos(theta)*r,y+2.2+sin(theta)*r*.9,3.8+band*.6))
		_disc(path,_project(x,y+2.2,4.0+band*.6),FRONT,tint)
	_oval(_project(x-1.6,y+4.4,5.4),Vector3(1.22,1.22,.84),Color("#fff6e3"))
	var level: float = 112.0+_look.brow*6
	var tilt: float = _shape[4]
	var brow := _hair.darkened(.19)
	var last := Vector3.ZERO
	var last_top := Vector3.ZERO
	for i in 9:
		var t := i/8.0
		var u := side*(_spacing-19.0+t*43.0)
		var v := level+sin(t*PI)*4.0+tilt*(t*2.0-1.0)
		var base := _project(u,v,2.0)
		var top := _project(u,v+6.6-4.9*t*t,2.0)
		if i>0: _quad(last,base,top,last_top,brow,FRONT)
		last = base
		last_top = top

func _nose() -> void:
	var relief: float = 22+_shape[3]+_look.nose*9
	var bridge := _project(0,104,1)
	var tip := _project(0,67,relief)
	var bottom := _project(0,58,relief*.54)
	for side in [-1,1]:
		var inner := _project(side*8,94,.6)
		var corner := _project(side*15,62,1.5)
		var wing := _project(side*10,66,relief*.69)
		var nostril := _project(side*9,59,relief*.38)
		_tri(bridge,inner,tip,_skin,FRONT)
		_tri(inner,wing,tip,_skin.lerp(Color("#ba7755"),.15),FRONT)
		_tri(inner,corner,wing,_skin.darkened(.07),FRONT)
		_tri(wing,corner,nostril,_skin.darkened(.17),FRONT)
		_quad(wing,tip,bottom,nostril,_skin.darkened(.22),FRONT)

func _lips() -> void:
	var lip := _skin.lerp(Color("#923d35"),.61)
	var smile: float = _look.mouth*7.7
	for side in [-1,1]:
		var end: float = side*(26.0 + _shape[5])
		var center := _project(0,36,3.6)
		var mid := _project(end*.48,36+smile*.2,3.0)
		var tip := _project(end,37+smile,2.5)
		_quad(center,mid,mid+Vector3.DOWN*4.4,center+Vector3.DOWN*5.3,lip,FRONT)
		_tri(mid,tip,mid+Vector3.DOWN*4.4,lip,FRONT)
		_quad(center,mid,mid+Vector3.UP*2.5,center+Vector3.UP*2.5,lip.darkened(.40),FRONT)
		_tri(mid,tip,mid+Vector3.UP*2.5,lip.darkened(.40),FRONT)
		if _look.beard>0:
			var last := Vector3.ZERO
			var high := Vector3.ZERO
			for i in 8:
				var t := i/7.0
				var u := end*t*1.24
				var v := 44.0-4.5*t+smile*.47*t
				var low := _project(u,v,4.0)
				var top := _project(u,v+8.7+sin(t*PI)*4.0-t*t*8.4,4.0)
				if i>0: _quad(last,low,top,high,_hair,FRONT)
				last = low
				high = top
		if _look.beard==2:
			var path := PackedVector3Array()
			for i in 21:
				var x: float = side*(i/20.0)*75
				var y := 28.0+42.0*pow(i/20.0,2.8)
				path.append(_project(x,y,3.0))
				if i>0:
					_quad(path[i-1],path[i],_project(x,29,2.9),_project(x-side*3.75,29,2.9),_hair,FRONT)

func _cut() -> void:
	var line := PackedVector3Array()
	var lining := PackedVector3Array()
	var bob: bool = _look.haircut == 1
	for i in SEGMENTS:
		var theta := TAU*i/SEGMENTS
		var forward := cos(theta)
		var height := lerpf(46,91,smoothstep(-.7,.0,forward))
		height += 54.0*smoothstep(.29,.83,forward)
		if forward>.8: height += 5*sin(theta*4-.65)
		if bob: height = lerpf(-24+7*cos(theta*6),height,smoothstep(.32,.68,forward))
		var radius := 104.0 if bob else 94.0
		line.append(Vector3(radius*sin(theta),height,4.0-108.0*forward))
		lining.append(Vector3(.76*radius*sin(theta),height+4.0,5.0-84*forward))
	var middle := _ring(154,96 if not bob else 103,110,3)
	var top := _ring(187,79,91,5)
	var crest := _ring(201,51,59,3,-4)
	_join(line,middle,_hair)
	# The inside of a chin-length cut is visible between the jaw and the
	# shoulders. Give the locks thickness and a darker inner surface.
	for i in SEGMENTS:
		var j := (i+1)%SEGMENTS
		_quad(line[i],line[j],lining[j],lining[i],_hair.darkened(.21),Vector3.DOWN)
		var inside := -(line[i]+line[j])
		inside.y = 0.0
		_quad(lining[i],lining[j],middle[j]*.93,middle[i]*.93,_hair.darkened(.27),inside)
	_join(middle,top,_hair.lightened(.025))
	_join(top,crest,_hair)
	_disc(crest,Vector3(-6,209,8),Vector3.UP,_hair.lightened(.04))
	if bob:
		for side in [-1,1]:
			var upper := Vector3(side*85.0,128,-52)
			var lower := Vector3(side*78.0,-13,-39)
			var edge := Vector3(side*106.0,-13,-18)
			_quad(upper,lower,edge,Vector3(side*103.0,150,-23),_hair,FRONT)
			_tri(upper,Vector3(side*72.0,48,-53),lower,_hair.lightened(.045),FRONT)
	elif _look.haircut == 0:
		for side in [-1,1]:
			var tuft := Vector3(side*84.0,101,-34)
			_oval(tuft,Vector3(9,24,12),_hair)
	if _look.haircut==2:
		_oval(Vector3(0,116,112),Vector3(33,28,30),_cloth)
		_oval(Vector3(0,57,132),Vector3(34,80,30),_hair)

func _cap(hat: Color, visor: Color) -> void:
	var brim := _ring(133,105,117,1)
	var band := _ring(149,106,118,1)
	var crown := _ring(188,90,100,5)
	var seam := _ring(213,56,70,7)
	_join(brim,band,visor)
	_join(band,crown,hat)
	_join(crown,seam,hat)
	_disc(seam,Vector3(0,219,8),Vector3.UP,hat)
	_oval(Vector3(0,219,8),Vector3(8,4,8),visor)
	# Curved, solid visor with an underside. The low edge clears the brows.
	var last := PackedVector3Array()
	for i in 17:
		var t := (i-8)/8.0
		var edge := Vector3(93*t,132+8*(1-t*t),-164+102*t*t)
		var back := Vector3(93*t,136,-99+55*t*t)
		var row := PackedVector3Array([back,edge,edge+Vector3.DOWN*5.2,back+Vector3.DOWN*5.2])
		if i>0:
			_quad(last[0],last[1],row[1],row[0],visor,Vector3.UP)
			_quad(last[1],last[2],row[2],row[1],hat.lightened(.12),FRONT)
			_quad(last[2],last[3],row[3],row[2],visor.darkened(.16),Vector3.DOWN)
		if i==0 or i==16: _quad(row[0],row[1],row[2],row[3],visor,Vector3.RIGHT*t)
		last = row
	# Small stitched diamond on the front panel.
	var patch := Color("#d3ae71")
	_quad(Vector3(-12,166,-112),Vector3(0,179,-107),Vector3(12,166,-112),Vector3(0,155,-116),patch,FRONT)
	_tri(Vector3(-6,162,-115),Vector3(2,172,-112),Vector3(6,162,-115),visor,FRONT)
