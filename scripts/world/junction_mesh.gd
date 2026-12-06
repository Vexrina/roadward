extends RefCounted

# A node owns its approaches out to the first cross sections with disjoint
# shoulders. This matters at the station, where three splines initially share
# a tangent. All polygon operations use node-local plan coordinates.
var spans := {}
var chunk_spans := {}
var _masks := []
var _center: Vector3
var _axis: Vector3
var _plane: Vector3
var _reach := 0.0
var _sections := {}

static func build(world, junction: String):
	var patch = new()
	patch._build(world,junction)
	return patch

func _build(world, junction: String) -> void:
	_center = world.graph.nodes[junction]
	_axis = world._junction_axis(junction)
	_plane = world._junction_plane(junction)
	var edges: Array = world.graph.adjacency[junction].duplicate()
	edges.sort()
	edges.sort_custom(func(a,b): return world._road_width(a)>world._road_width(b))
	_reach = 20.0
	# Stop extending once all outward arms have independent shoulders.
	while _reach < 320.0:
		var close := false
		for i in edges.size():
			var p: Vector3 = world._outward(junction,edges[i],_reach)
			for j in i:
				var q: Vector3 = world._outward(junction,edges[j],_reach)
				if p.distance_squared_to(q)<24.0*24.0: close = true
		if not close: break
		_reach += 8.0
	# Draw the widest carriageway first. Shoulders have lower priority than
	# every carriageway, even where an acute branch runs beside the trunk.
	for id: String in edges:
		var points: PackedVector3Array = world.graph.curves[id].get_baked_points()
		var forward: bool = world.graph.endpoints[id][0]==junction
		var sections := []
		var span_ids := []
		for step in points.size():
			var i := step if forward else points.size()-1-step
			var distance := points[i].distance_to(_center)
			var last := distance>=_reach+18 or step==points.size()/2
			var section: Array = world._cross_section(points,i,world._road_width(id)*0.5,id)
			sections.append(_section(world,id,points[i],section[0],distance,last))
			if step>0: span_ids.append(i-1 if forward else i)
			if last: break
		_sections[id] = [sections,span_ids]
		spans[id] = {}
		for span: int in span_ids: spans[id][span] = []
	for shoulder in [false,true]:
		for id: String in edges:
			var sections: Array = _sections[id][0]
			var span_ids: Array = _sections[id][1]
			var strips := [[0,1],[1,2],[5,6],[6,7]] if shoulder else [[2,5]]
			for i in span_ids.size():
				var a: Array = sections[i]
				var b: Array = sections[i+1]
				for strip: Array in strips:
					var l: int = strip[0]
					var r: int = strip[1]
					_add_strip(world,id,span_ids[i],a,b,l,r,shoulder)
		_round_corners(world,junction,edges,shoulder)
	_masks.clear()
	_sections.clear()
	_assign_chunks(world.CHUNK)

# A flank can cross the stream boundary even when its centreline belongs
# to the neighbouring chunk. Clip the actual footprint once, at build time.
func _assign_chunks(chunk_size: float) -> void:
	for id: String in spans:
		chunk_spans[id] = {}
		for span: int in spans[id]:
			var chunks := {}
			for face: Array in spans[id][span]:
				var lo := floori(-maxf(face[0].z,maxf(face[1].z,face[2].z))/chunk_size)
				var hi := floori(-minf(face[0].z,minf(face[1].z,face[2].z))/chunk_size)
				for index in range(lo,hi+1):
					if not chunks.has(index): chunks[index] = []
					if lo==hi: chunks[index].append(face)
					else: chunks[index].append_array(clip_to_chunk(face,index,chunk_size))
			chunk_spans[id][span] = chunks

static func clip_to_chunk(face: Array,index: int,size: float) -> Array:
	var uv: Array = face[10] if face.size()>10 else [Vector2.ZERO,Vector2.ZERO,Vector2.ZERO]
	var poly := [[face[0],face[6],uv[0]],[face[1],face[7],uv[1]],[face[2],face[8],uv[2]]]
	for side in [-1,1]:
		var limit := -(index+1)*size if side<0 else -index*size
		var clipped := []
		var prev: Array = poly[-1]
		var d: float = (prev[0].z-limit)*side
		for next: Array in poly:
			var e: float = (next[0].z-limit)*side
			if (e>0)!=(d>0):
				var t := d/(d-e)
				var meet: Vector3 = prev[0].lerp(next[0],t)
				meet.z = limit
				clipped.append([meet,prev[1].lerp(next[1],t),prev[2].lerp(next[2],t)])
			if e<=0: clipped.append(next)
			prev = next
			d = e
		if clipped.size()<3: return []
		poly = clipped
	var result := []
	for i in range(1,poly.size()-1):
		var a: Vector3 = poly[0][0]
		var b: Vector3 = poly[i][0]
		var c: Vector3 = poly[i+1][0]
		if (c-a).cross(b-a).length_squared()>0.0000000001:
			result.append([a,b,c,face[3],face[4],face[5],poly[0][1],poly[i][1],poly[i+1][1],face[9],[poly[0][2],poly[i][2],poly[i+1][2]]])
	return result

func _section(world, id: String, p: Vector3, original: Array, distance: float, last: bool) -> Array:
	var weight := 0.0 if last else 1.0-smoothstep(_reach,_reach+18,distance)
	var right: Vector3 = original[5]-original[2]
	right.y = 0
	right = right.normalized()
	var half: float = world._road_width(id)*0.5
	var shoulder := lerpf(world.SHOULDER,2.4 if _reach>44 else 4.2,weight)
	var offsets := [-half-shoulder,-half-shoulder*0.5,-half,-0.07,0.07,half,half+shoulder*.5,half+shoulder]
	var cross_section := []
	for i in 8:
		var v: Vector3 = p + right*offsets[i]
		var local := v-_center
		var grade := _grade(world,local)
		if i in [0,7]:
			grade = world._terrain_height(v.x,v.z)+0.055
		elif i in [1,6]:
			grade = maxf(grade-0.035,world._terrain_height(v.x,v.z)+0.055)
		v.y = lerpf(original[i].y,grade,weight)
		cross_section.append(v-_center)
	return [cross_section,world._cover_color(world.road_cover_at(Vector2(p.x,p.z),id)),weight]

func _grade(world, local: Vector3) -> float:
	# Continue the main road's longitudinal hill through the co-tangent fork.
	# Short junctions need only the tangent plane.
	if _reach>44:
		var projection := _axis*local.dot(_axis)
		var side := (local-projection).length()
		return lerpf(world._design_height(_center+projection),world._design_height(_center+local),smoothstep(7,22,side))
	return _plane.y+local.x*_plane.x+local.z*_plane.z

func _add_strip(world, id: String, span: int, a: Array, b: Array, l: int, r: int, shoulder: bool) -> void:
	var vertices := PackedVector3Array([a[0][l],a[0][r],b[0][r],b[0][l]])
	var start: Vector3 = (a[0][l]+a[0][r])*0.5
	var finish: Vector3 = (b[0][l]+b[0][r])*0.5
	_append_polygon(world,id,id,span,vertices,a,b,shoulder,start,finish)

func _append_polygon(world,id: String,owner: String,span: int,vertices: PackedVector3Array,a: Array,b: Array,shoulder: bool,start: Vector3,finish: Vector3) -> void:
	var polygon := PackedVector2Array()
	for v in vertices: polygon.append(Vector2(v.x,v.z))
	if Geometry2D.is_polygon_clockwise(polygon):
		polygon.reverse()
		vertices.reverse()
	var bounds := Rect2(polygon[0],Vector2.ZERO)
	for v in polygon: bounds = bounds.expand(v)
	var pieces := [polygon]
	for mask: Array in _masks:
		if mask[0]==owner or not bounds.intersects(mask[1]): continue
		var remaining := []
		for piece: PackedVector2Array in pieces:
			remaining.append_array(_subtract(piece,mask[2]))
		pieces = remaining
		if pieces.is_empty(): break
	_masks.append([owner,bounds,polygon])
	var span_vector := Vector2(finish.x-start.x,finish.z-start.z)
	for piece: PackedVector2Array in pieces:
		# Subtracting convex masks leaves convex fragments, so a fan suffices.
		var xyz := PackedVector3Array()
		var colors := PackedColorArray()
		for q in piece:
			var t := clampf((q-Vector2(start.x,start.z)).dot(span_vector)/maxf(0.001,span_vector.length_squared()),0,1)
			var h := _height(vertices,polygon,q)
			# At shared cuts even a shoulder vertex belongs on the road grade.
			if shoulder and _beside_lane(q,id):
				h = lerpf(h,_grade(world,Vector3(q.x,0,q.y)),lerpf(a[2],b[2],t))
			xyz.append(_center+Vector3(q.x,h,q.y))
			colors.append(Color("ad9f83") if shoulder else (a[1] as Color).lerp(b[1],t))
		for k in range(1,xyz.size()-1):
			var cross := (xyz[k+1]-xyz[0]).cross(xyz[k]-xyz[0])
			# Coincident clip intersections can produce a zero-width sliver.
			if cross.y<0.00002: continue
			var n := cross.normalized()
			if n.y<0.001: continue
			spans[id][span].append([xyz[0],xyz[k],xyz[k+1],n,id,0.0,colors[0],colors[k],colors[k+1],shoulder])

# Fillets between the inner edges of adjacent arms. Near-parallel forks
# already share a long paved footprint; their tangent intersection is at infinity.
func _round_corners(world,junction: String,edges: Array,shoulder: bool) -> void:
	var arms := []
	for id: String in edges:
		var out: Vector3 = world._outward(junction,id,8)-_center
		var d := Vector2(out.x,out.z).normalized()
		arms.append([d.angle(),d,id,world._road_width(id)*0.5])
	arms.sort_custom(func(a,b): return a[0]<b[0])
	for i in arms.size():
		var a: Array = arms[i]
		var b: Array = arms[(i+1)%arms.size()]
		var sweep := fposmod(b[0]-a[0],TAU)
		if sweep<deg_to_rad(38) or sweep>deg_to_rad(153): continue
		var da: Vector2 = a[1]
		var db: Vector2 = b[1]
		var offset_a := Vector2(-da.y,da.x)*float(a[3])
		var offset_b := Vector2(db.y,-db.x)*float(b[3])
		var corner := offset_a+da*(offset_b-offset_a).cross(db)/da.cross(db)
		var radius := 9.0
		var begin := corner+da*radius
		var end := corner+db*radius
		var id: String = a[2] if a[3]<b[3] else b[2]
		var cover: Color = world._cover_color(world.road_cover_at(Vector2(_center.x,_center.z),id))
		var section := [[],cover,1.0]
		var shoulder_width := 2.4 if _reach>44 else 4.2
		var last := begin
		var outer := begin+Vector2(-da.y,da.x)*shoulder_width
		for k in range(1,9):
			var t := k/8.0
			var p := begin.lerp(corner,t).lerp(corner.lerp(end,t),t)
			var tangent := (corner-begin).lerp(end-corner,t).normalized()
			var lip := p+Vector2(tangent.y,-tangent.x)*shoulder_width
			var xy := [corner,last,p] if not shoulder else [last,p,lip,outer]
			var vertices := PackedVector3Array()
			for j in xy.size():
				var v := Vector3(xy[j].x,0,xy[j].y)
				v.y = _grade(world,v)
				if shoulder and j>=2:
					v.y = world._terrain_height(_center.x+v.x,_center.z+v.z)+0.055
				vertices.append(v)
			var middle := (p+last)*.5
			var span := 0
			var nearest := INF
			var pts: PackedVector3Array = world.graph.curves[id].get_baked_points()
			for s: int in spans[id]:
				var mid := (pts[s]+pts[s+1])*.5-_center
				var distance := middle.distance_squared_to(Vector2(mid.x,mid.z))
				if distance<nearest:
					nearest=distance
					span=s
			_append_polygon(world,id,"corner%d" % i,span,vertices,section,section,shoulder,vertices[0],vertices[1])
			last=p
			outer=lip

func _beside_lane(q: Vector2, id: String) -> bool:
	for edge: String in _sections:
		if edge==id: continue
		for section: Array in _sections[edge][0]:
			var v: Vector3 = (section[0][2]+section[0][5])*0.5
			if q.distance_squared_to(Vector2(v.x,v.z))<40: return true
	return false

func _height(vertices: PackedVector3Array, poly: PackedVector2Array, q: Vector2) -> float:
	for i in range(1,poly.size()-1):
		var a := poly[0]
		var ab := poly[i]-a
		var ac := poly[i+1]-a
		var area := ab.cross(ac)
		if absf(area)<0.00001: continue
		var u := (q-a).cross(ac)/area
		var v := ab.cross(q-a)/area
		if i==2 or u>=-0.0001 and v>=-0.0001 and u+v<=1.0001:
			return vertices[0].y+u*(vertices[i].y-vertices[0].y)+v*(vertices[i+1].y-vertices[0].y)
	return vertices[0].y

# Slice against each side of the convex mask. The outside pieces are disjoint.
# The surviving inside polygon after the fourth cut is the overlap to discard.
func _subtract(poly: PackedVector2Array, mask: PackedVector2Array) -> Array:
	var inside := poly
	var result := []
	for i in mask.size():
		var a := mask[i]
		var edge := mask[(i+1)%mask.size()]-a
		var keep := PackedVector2Array()
		var outside := PackedVector2Array()
		var p := inside[-1]
		var d := edge.cross(p-a)
		for q in inside:
			var e := edge.cross(q-a)
			if (e<0)!=(d<0):
				var meet := p.lerp(q,d/(d-e))
				keep.append(meet)
				outside.append(meet)
			if e>=0: keep.append(q)
			else: outside.append(q)
			p = q
			d = e
		if outside.size()>=3: result.append(outside)
		if keep.size()<3: return [poly]
		inside = keep
	return result
