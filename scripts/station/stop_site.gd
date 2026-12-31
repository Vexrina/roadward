extends Node3D

const Plan := preload("res://scripts/station/stop_plan.gd")
const Resident := preload("res://scripts/station/resident.gd")
const Pickup := preload("res://scripts/station/pickup.gd")
const Target := preload("res://scripts/station/interaction_target.gd")
const WOOD := Color("#916b4a")
const CREAM := Color("#e6d5aa")
const METAL := Color("#4b6564")
const ROOF := Color("#ac5846")
var world
var site_id := ""
var plan := {}
var batches := [[], [], []]

static func create(generator, parent: Node3D, anchor: Vector3):
	var site = new()
	site.world = generator
	site.position = anchor
	parent.add_child(site)
	return site

func finish() -> void:
	world._display(self, batches)
	batches.clear()

func queue_landmark(steps: Array[Callable], kind: String, route: int, number: int) -> void:
	var legacy := "%d/%d" % [route,number]
	_queue_build(steps,"station:%d:%s" % [world.world_seed,legacy],kind,"highway",legacy,number == 0 and route == 0)
	if number == 1: steps.append(_waiting_dog)
	steps.append(finish)

func _waiting_dog() -> void:
	if world.trip and world.trip.pet.is_empty():
		var at: Vector3 = plan.center+Vector3(-3.9,0,3.8)
		at.y = _height(at)
		preload("res://scripts/world/wildlife.gd").waiting_dog(world,self,at)

func queue_shelter(steps: Array[Callable], id: String) -> void:
	_queue_build(steps,id,world.graph.stop_name(id),"local","",false)
	steps.append(finish)

func _queue_build(steps: Array[Callable], id: String, kind: String, road_class: String, legacy: String, start: bool) -> void:
	steps.append(_foundation.bind(id,kind,road_class,start))
	steps.append(_build_yard)
	steps.append(_building.bind(start))
	steps.append(_staff.bind(start))
	steps.append(_stock.bind(legacy,start))

func _map_point(at: Vector3) -> Vector3:
	# Chunks are assembled before they enter the scene tree.
	return get_parent().position + transform * at

func _height(at: Vector3) -> float:
	var p := _map_point(Vector3(at.x,0,at.z))
	return world.ground_height(p.x,p.z) - p.y

func _foundation(id: String, kind: String, road_class: String, start: bool) -> void:
	site_id = id
	add_to_group("roadward_stop_sites")
	# The yard may shift up to 35 m for clearance across a biome boundary.
	var anchor: Vector3 = world.graph.station_position(id) if road_class=="highway" else _map_point(Vector3.ZERO)
	var region = world.region_at(Vector2(anchor.x,anchor.z))
	plan = Plan.generate(id,kind,road_class,region.id,region.civilization,start)
	var center: Vector3 = plan.center
	var floor_low := INF
	var floor_high := -INF
	for x in [-3.35,0,3.35]:
		for z in [-3.85,0,3.85]:
			var height := _height(center+Vector3(x,0,z))
			floor_low = minf(floor_low,height)
			floor_high = maxf(floor_high,height)
	center.y = floor_high
	var base_depth := maxf(0.06,floor_high-floor_low+0.07)
	box(center-Vector3.UP*(base_depth*0.5),Vector3(6.6,base_depth,7.6),Color("#8c8370"))
	plan.center = center
	plan.door.y = center.y+0.04
	plan.story_point.y += center.y
	_floor_surface(center)

func _building(start: bool) -> void:
	var center: Vector3 = plan.center
	var kind: String = plan.type
	var board := Vector3(8,0,6.8) if start else center+Vector3(-3.9,0,5.0)
	board.y = _height(board)
	if plan.road_class == "highway": signboard(board,tr(kind)+"\n"+tr("Дорожная почта"),"noticeboard")
	var house := kind not in ["Смотровая","Лагерь"]
	if house:
		room(center,kind)
	else:
		# An open-sided pavilion with a shared table beside the tents or lookout.
		_pavilion_roof(center)
		for x in [-2.95,2.95]:
			for z in [-2.8,2.8]: box(center+Vector3(x,1.35,z),Vector3(0.18,2.7,0.18),WOOD,true)
		var table: Vector3 = center+plan.furniture.table
		box(table,Vector3(2.6,0.16,0.94),WOOD,true,"supplies")
		for x in [-1.0,1.0]: box(table+Vector3(x,-.43,0),Vector3(0.21,0.8,0.66),METAL)
		for z in [-.98,1.02]:
			box(table+Vector3(0,-.37,z),Vector3(2.7,0.16,0.45),plan.trim,true,"chair")
			for x in [-1.0,1.0]: box(table+Vector3(x,-.63,z),Vector3(0.18,0.4,0.3),METAL)
	if kind == "Заправка":
		var kiosks := center - Vector3(16,0,0)
		box(kiosks+Vector3(12.37,1.06,1.7),Vector3(0.62,0.16,1.95),CREAM,true,"counter")
		box(kiosks+Vector3(12.37,1.38,1.7),Vector3(0.48,0.52,0.68),METAL,true,"counter")
		for row in 2:
			for key in 4:
				box(kiosks+Vector3(12.116,1.32+row*0.07,1.54+key*0.08),Vector3(0.034,0.047,0.05),CREAM)
		box(kiosks+Vector3(9,3.36,0),Vector3(4.5,0.4,7),ROOF)
		for z in [-2.2,2.2]:
			box(kiosks+Vector3(9,1.58,z),Vector3(0.17,3.16,0.17),CREAM)
			box(kiosks+Vector3(9,0.82,z),Vector3(1,1.6,0.8),ROOF,true,"pump")
			box(kiosks+Vector3(8.48,1.18,z),Vector3(0.07,0.52,0.68),CREAM)
			box(kiosks+Vector3(8.432,1.24,z),Vector3(0.025,0.21,0.48),METAL)
			wall_label(kiosks+Vector3(8.413,1.24,z),-PI/2,"АИ-92",0.0026)
			for offset in [-0.19,0.17]:
				box(kiosks+Vector3(9+offset,0.78,z-0.44),Vector3(0.055,0.79,0.066),METAL.darkened(0.6))
			box(kiosks+Vector3(9,0.39,z-0.44),Vector3(0.4,0.068,0.068),METAL.darkened(0.6))
			world._put(batches,0,kiosks+Vector3(9.14,1.21,z-0.44),Vector3(0.09,0.24,0.09),METAL,0,-0.26)
	elif kind == "Кафе":
		var terrace := center+Vector3(-1.6,0,-5.4)
		terrace.y = _height(terrace)
		box(terrace+Vector3.UP*0.76,Vector3(1.7,0.12,1),CREAM,true,"supplies")
		box(terrace+Vector3.UP*0.37,Vector3(0.19,0.74,0.19),METAL,true)
		for side in [-1,1]:
			box(terrace+Vector3(0,0.48,side*0.94),Vector3(1.65,0.14,0.51),WOOD,true,"chair")
			for x in [-0.6,0.6]:
				box(terrace+Vector3(x,0.22,side*0.94),Vector3(0.14,0.45,0.42),WOOD)
		for i in 7:
			box(terrace+Vector3((i-3)*0.46,2.52,0),Vector3(0.46,0.13,3.2),ROOF if i%2 else CREAM)
		box(terrace+Vector3(1.48,1.25,0),Vector3(0.11,2.5,0.11),METAL)
	elif kind == "Ферма":
		for i in 5:
			var fence := center+Vector3(4.5,0,-4+i*1.65)
			fence.y = _height(fence)
			box(fence+Vector3.UP*0.62,Vector3(0.16,1.24,0.16),WOOD,true)
			if i<4:
				for y in [0.39,0.91]: box(fence+Vector3(0,y,0.825),Vector3(0.09,0.14,1.65),CREAM)
		for i in 3:
			var bale := center+Vector3(i*1.4,0,-5.2)
			bale.y = _height(bale)
			world._put(batches,2,bale+Vector3.UP*0.65,Vector3(1.45,1.3,1.45),Color("#c8a05b"))
	elif kind == "Лагерь":
		world._put(batches,1,center+Vector3(1,1.27,-5.7),Vector3(3.9,2.54,3.9),Color("#bc855c"))
		box(center+Vector3(1,0.12,-4.25),Vector3(0.82,0.23,1.5),Color("#558081"),true,"tent")
		var hearth := center+Vector3(-4.4,0.48,2.7)
		world._put(batches,1,hearth,Vector3(0.76,1.0,0.77),Color("#ffac58"))
		world._block(self,hearth,Vector3(0.85,0.94,0.85),"fire")
		for i in 8:
			world._put(batches,2,hearth+Vector3(cos(i*TAU/8)*0.58,-0.33,sin(i*TAU/8)*0.58),Vector3(0.35,0.29,0.32),METAL)
	elif kind == "Рыбацкий домик":
		box(center+Vector3(-4.8,0.7,-3.3),Vector3(1.7,1.4,0.36),WOOD,true,"fishing")
		for i in 3:
			world._put(batches,0,center+Vector3(-5.27+i*0.42,1.04,-3.1),Vector3(0.045,2.05,0.045),CREAM,0,0.1)
	_frontage(center,house)
	_story_sign()

func _build_yard() -> void:
	var p: Vector3 = plan.parking
	var d: Vector3 = plan.driveway
	var door: Vector3 = plan.door
	var heading := -signf(p.z)
	var inland: float = [0.0,0.27,0.47,0.12][plan.layout]
	var forward := Vector3(inland,0,heading).normalized()
	var lateral := Vector3(absf(forward.z),0,-signf(forward.z)*forward.x)
	var entry := Vector3(d.x,0,d.z)
	var bay_end := p+forward*2.7
	var path_start := p+Vector3(1.65,0,0)
	var path_corner := Vector3(door.x-0.8,0,p.z)
	var walk: Array[Vector3] = [path_start,path_corner,Vector3(door.x-0.8,0,door.z),door]
	plan.parking = Vector3(p.x,_height(p),p.z)
	plan.driveway = Vector3(d.x,_height(d),d.z)
	plan.parking_forward = forward
	plan.walk = walk
	var mat: Material = world.shapes[0].material
	var surf := SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	surf.set_material(mat)
	var gravel := Color("#b39e80") if plan.road_class == "highway" else Color("#a49374")
	# Entrances run diagonally off the shoulder, then open into a car-length bay.
	if plan.road_class == "local":
		_approach_from_road(surf,p,gravel)
	_strip(surf,entry,p-forward*2.7,2.3,gravel,0.038)
	_strip(surf,p-forward*3,bay_end,2.4,gravel,0.039)
	# The walkway gently rises from the bay to the level sill. Keep its
	# analytical contact and physics mesh on the same triangles as the deck.
	var boardwalk := SurfaceTool.new()
	boardwalk.begin(Mesh.PRIMITIVE_TRIANGLES)
	boardwalk.set_material(mat)
	_walkway(boardwalk,walk,door.y)
	_contact_mesh(boardwalk)
	for x in [-1.57,1.57]:
		_strip(surf,p+lateral*x-forward*2.5,p+lateral*x+forward*2.5,0.065,CREAM,0.067)
	var paving := MeshInstance3D.new()
	surf.generate_normals()
	paving.mesh = surf.commit()
	add_child(paving)
	var post := p+lateral*2.4+forward*2.85
	post.y = _height(post)
	box(post+Vector3.UP*0.75,Vector3(0.1,1.5,0.1),METAL)
	box(post+Vector3.UP*1.52,Vector3(0.58,0.56,0.06),Color("#3b6471"))
	wall_label(post+Vector3(0,1.52,0.034),0,"P",0.009)
	wall_label(post+Vector3(0,1.52,-0.034),PI,"P",0.009)

func _approach_from_road(surf: SurfaceTool, parking: Vector3, gravel: Color) -> void:
	var edge: String = world.graph.stop_edge(site_id)
	var curve: Curve3D = world.graph.curves[edge]
	var destination := _map_point(parking)
	destination.y = 0
	var end := curve.get_closest_offset(destination)
	var offset := destination-curve.sample_baked(end)
	var lateral := offset.normalized()
	var carriageway: float = world._road_width(edge)*0.5
	var into_yard := transform.affine_inverse()
	var previous := PackedVector3Array()
	var have_entry := false
	for i in 22:
		var arc := maxf(0,end-22+i)
		var center := curve.sample_baked(arc)
		var toward := offset.length()*smoothstep(end-22,end-2,arc)
		var row := PackedVector3Array()
		for delta in [-2.15,0.0,2.15]:
			# Clip the inner edge along the carriageway, so turns from the
			# station open on the shoulder and never paint across the lane.
			var p := center+lateral*maxf(carriageway+0.12,toward+float(delta))
			var at: Vector3 = into_yard*(p-get_parent().position)
			at.y = _height(at)+0.048
			row.append(at)
		if not have_entry and toward >= carriageway:
			have_entry = true
			plan.exit_driveway = plan.driveway
			plan.driveway = row[1]
		if not previous.is_empty():
			for j in 2:
				for tri: Array in [[previous[j],row[j+1],previous[j+1]],[previous[j],row[j],row[j+1]]]:
					if (tri[2]-tri[0]).cross(tri[1]-tri[0]).y < 0: tri.reverse()
					for v: Vector3 in tri:
						surf.set_color(gravel)
						surf.add_vertex(v)
		previous = row


# Use the actual driving surface to drape the gravel. Short longitudinal and
# transverse samples keep the thin mesh on the ground through shoulder slopes.
func _strip(surf: SurfaceTool, start: Vector3, end: Vector3, width: float, color: Color, lift: float) -> void:
	var offset := end-start
	offset.y = 0
	var right := offset.normalized().cross(Vector3.UP)*width
	var rows := maxi(1,ceili(offset.length()/1.1))
	var columns := maxi(1,ceili(width*2/1.1))
	var prev := PackedVector3Array()
	for i in rows+1:
		var row := PackedVector3Array()
		for j in columns+1:
			var at := start+offset*float(i)/rows+right*(2.0*j/columns-1.0)
			if plan.road_class == "highway": at.x = maxf(4.5,at.x)
			at.y = _height(at)+lift
			row.append(at)
		if i > 0:
			for j in columns:
				for v in [prev[j],row[j+1],prev[j+1],prev[j],row[j],row[j+1]]:
					surf.set_color(color)
					surf.add_vertex(v)
		prev = row

func _floor_surface(center: Vector3) -> void:
	var deck := SurfaceTool.new()
	deck.begin(Mesh.PRIMITIVE_TRIANGLES)
	deck.set_material(world.shapes[0].material)
	var a := center+Vector3(-3.3,0.041,-3.8)
	var b := center+Vector3(3.3,0.041,-3.8)
	var c := center+Vector3(3.3,0.041,3.8)
	var d := center+Vector3(-3.3,0.041,3.8)
	_contact_triangle(deck,a,b,c,Color("#bca88c"))
	_contact_triangle(deck,a,c,d,Color("#bca88c"))
	_contact_mesh(deck)

func _walkway(surf: SurfaceTool, path: Array[Vector3], sill: float) -> void:
	var distances := PackedFloat32Array([0])
	var normals: Array[Vector3] = []
	for i in range(path.size()-1):
		var leg := path[i+1]-path[i]
		leg.y = 0
		distances.append(distances[-1]+leg.length())
		normals.append(leg.normalized().cross(Vector3.UP))
	var edges: Array[Vector3] = [normals[0]*0.64]
	for i in range(1,path.size()-1):
		var bisector := (normals[i-1]+normals[i]).normalized()
		edges.append(bisector*0.64/maxf(0.5,bisector.dot(normals[i])))
	edges.append(normals[-1]*0.64)
	var previous_left := Vector3.ZERO
	var previous_right := Vector3.ZERO
	for i in range(path.size()-1):
		var steps := maxi(1,ceili((distances[i+1]-distances[i])/1.15))
		for j in range(0 if i == 0 else 1,steps+1):
			var t := float(j)/steps
			var mid := path[i].lerp(path[i+1],t)
			var width := edges[i].lerp(edges[i+1],t)
			var left := mid-width
			var right := mid+width
			var progress := lerpf(distances[i],distances[i+1],t)/distances[-1]
			var left_ground := _height(left)+0.04
			var right_ground := _height(right)+0.04
			left.y = maxf(left_ground,lerpf(left_ground,sill,progress))
			right.y = maxf(right_ground,lerpf(right_ground,sill,progress))
			if i > 0 or j > 0:
				var tint := Color("#baaa88") if j%2 else Color("#bcac8a")
				_contact_triangle(surf,previous_left,left,right,tint)
				_contact_triangle(surf,previous_left,right,previous_right,tint)
			previous_left = left
			previous_right = right

func _contact_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	if (c-a).cross(b-a).y < 0:
		var swap := b
		b = c
		c = swap
	for v in [a,b,c]:
		surface.set_color(tint)
		surface.add_vertex(v)
	var ma := _map_point(a)
	var mb := _map_point(b)
	var mc := _map_point(c)
	var normal := (mc-ma).cross(mb-ma).normalized()
	if normal.y < 0.001: return
	var index := roundi(-get_parent().position.z/world.CHUNK)
	world._index_face([ma,mb,mc,normal,"",0.0,index],index)

func _contact_mesh(surface: SurfaceTool) -> void:
	surface.generate_normals()
	var arrays := surface.commit_to_arrays()
	var visual: MeshInstance3D = world._mesh(self,arrays,world.shapes[0].material)
	world._add_contact(visual,world._faces(arrays))

func _pavilion_roof(center: Vector3) -> void:
	var color: Color = plan.roof
	match plan.building:
		0: box(center+Vector3.UP*2.83,Vector3(6.7,0.21,6.25),color)
		1:
			for side in [-1,1]:
				world._put(batches,0,center+Vector3(side*1.72,3.21,0),Vector3(3.64,0.19,6.5),color,0,-side*0.30)
			for z in [-2.8,2.8]: box(center+Vector3(0,2.83,z),Vector3(6.6,0.2,0.16),CREAM)
		2:
			world._put(batches,0,center+Vector3(0,3.16,0),Vector3(7.5,0.18,7.2),color,0,-0.13)
			for z in [-2.8,2.8]: box(center+Vector3(-2.95,3.08,z),Vector3(0.18,0.8,0.18),WOOD)
			for i in 6:
				box(center+Vector3(2.95,0.45+i*0.33,0),Vector3(0.11,0.16,5.6),WOOD)

		3:
			box(center+Vector3.UP*2.85,Vector3(7.5,0.19,7.2),color)
			for i in 4:
				box(center+Vector3(0,3.02+i*0.15,0),Vector3(6.7-i*1.25,0.15,6.4-i*1.15),color.lightened(i*0.04))

func _frontage(center: Vector3, house: bool) -> void:
	var fascia := center+Vector3(-3.43,2.77 if house else 2.45,1.56)
	box(fascia,Vector3(0.13,0.46,3.35),plan.roof.darkened(0.35))
	for y in [-0.217,0.217]:
		box(fascia+Vector3(-0.006,y,0),Vector3(0.15,0.029,3.37),plan.trim)
	wall_label(fascia+Vector3.LEFT*0.072,-PI/2,plan.name.to_upper(),0.006)
	_dress_front(center,house)
	# Different yards leave different traces of work beside the building.
	var store := center+Vector3(1.7,0,-4.45)
	store.y = _height(store)
	match plan.layout:
		0:
			for z in [-0.24,0.24]:
				for i in 5:
					var height := 0.21 if i%2 else 0.5
					box(store+Vector3((i-2)*0.3,height,z),Vector3(0.29,0.28,0.46),WOOD.darkened(0.06*i))
		1:
			for x in [-0.6,0.25]:
				box(store+Vector3(x,0.48,0),Vector3(0.68,0.96,0.66),METAL)
				for y in [0.18,0.78]:
					box(store+Vector3(x,y,0),Vector3(0.70,0.05,0.68),CREAM)
		2:
			for x in [-0.85,0.85]:
				box(store+Vector3(x,0.77,0),Vector3(0.12,1.54,0.12),WOOD)
			box(store+Vector3.UP*1.48,Vector3(1.88,0.11,0.12),WOOD)
			for i in 4:
				box(store+Vector3(-0.62+i*0.39,1.06,0.08),Vector3(0.31,0.79,0.05),CREAM.lerp(plan.roof,i*0.18))

		3:
			for i in 3:
				box(store+Vector3(i*0.65-0.65,0.42,0),Vector3(0.56,0.84,0.56),CREAM)
				box(store+Vector3(i*0.65-0.65,0.88,0),Vector3(0.6,0.09,0.6),plan.roof)
	var profile = Plan.Regions.profile(plan.biome)
	var day: int = world.trip.game_day() if world.trip else 0
	var autumn := smoothstep(5,15,posmod(day,48))*(1.0-smoothstep(22,31,posmod(day,48)))
	var roll := Plan.Stable.of(site_id)
	for i in 4:
		var flora := Plan.Regions.choose(profile.flora_weights,roll+i*5)
		var tint: Color = profile.foliage
		if flora!="conifer": tint = tint.lerp(Color("#ca8336"),autumn)
		var bush := center+Vector3(3.75,0,-2.7+i*1.5)
		bush.y = _height(bush)
		if i==plan.layout:
			var hiding_place := bush+Vector3.RIGHT*0.68
			set_meta("pet_cache",hiding_place)
			box(hiding_place+Vector3.UP*0.045,Vector3(0.43,0.07,0.18),WOOD.darkened(0.3))
		if flora=="conifer":
			world._put(batches,1,bush+Vector3.UP*0.8,Vector3(0.94,1.65,0.94),tint)
		elif flora=="reeds":
			for j in 3: box(bush+Vector3(j*0.08,0.48,0),Vector3(0.039,1.01,0.049),tint)
		else:
			world._put(batches,2,bush+Vector3.UP*0.33,Vector3(0.73,0.67,0.92),tint.lightened(i*0.04))

func _story_sign() -> void:
	var at: Vector3 = plan.story_point
	# A framed letter at eye height, clear of the doorway and its lintel.
	if plan.type in ["Смотровая","Лагерь"]:
		box(at-Vector3.UP*0.78,Vector3(0.12,1.58,0.14),WOOD,true)
	box(at,Vector3(0.085,0.87,1.08),WOOD)
	box(at+Vector3.LEFT*0.054,Vector3(0.03,0.74,0.96),CREAM)
	var panel: StaticBody3D = world._block(self,at+Vector3.LEFT*0.09,Vector3(0.06,0.87,1.08),"local_story")
	panel.set_meta("stop_id",site_id)
	panel.set_meta("story",plan.story)
	panel.set_meta("title",tr("Письмо из урочища «%s»") % plan.name)
	wall_label(at+Vector3(-0.078,0.17,0),-PI/2,plan.name.to_upper(),0.0026)
	for i in 4:
		box(at+Vector3(-0.081,0.02-i*0.085,0.06 if i == 3 else 0.0),Vector3(0.007,0.015,0.35 if i == 3 else 0.64),METAL)

func _dress_front(center: Vector3, house: bool) -> void:
	var accent: Color = plan.trim
	var frame: Color = plan.roof.darkened(.28)
	var strip := center+Vector3(-3.42,2.38 if house else 2.08,1.64)
	if not house:
		for side in [-1,1]:
			box(center+Vector3(-3.42,1.31,side*2.83),Vector3(.14,2.62,.14),frame,true)
		box(center+Vector3(-3.42,2.26,0),Vector3(.15,.16,5.78),frame)
	match floori(float(plan.decor)/Plan.TRIMS.size()):
		0: # A pair of painted shutters.
			for side in [-1,1]:
				for i in 4:
					box(strip+Vector3(0,-.91+i*.24,1.58*side+.24),Vector3(.09,.21,.23),accent)
		1: # Striped canvas above the service hatch.
			for i in 8:
				world._put(batches,0,strip+Vector3(-.25,0,-1.47+.42*i),Vector3(.9,.08,.42),accent if i%2 else frame,0,.19)
		2: # Timber brackets and a string of small pennants.
			for i in 8:
				world._put(batches,1,strip+Vector3(-.12,-.06,-1.37+.39*i),Vector3(.33,.31,.05),accent if i%2 else CREAM,0,PI)
		3: # Hanging lamps on the ends of the lintel.
			for side in [-1,1]:
				box(strip+Vector3(-.12,.08,side*1.35),Vector3(.49,.08,.09),WOOD)
				box(strip+Vector3(-.31,-.1,side*1.35),Vector3(.18,.31,.18),accent)
				box(strip+Vector3(-.31,-.29,side*1.35),Vector3(.22,.06,.22),frame)
	var nameplate := center+Vector3(-3.39 if house else -3.49,1.67,-3.15 if house else -2.83)
	box(nameplate,Vector3(.12,.43,1.11),frame)
	wall_label(nameplate+Vector3.LEFT*.07,-PI/2,tr(plan.role),.0032)
	if not house: return
	if plan.type in ["Рыбацкий домик","Ферма","Кафе"]:
		for i in 3:
			world._put(batches,2,center+Vector3(1.95+i*.43,1.69,3.51),Vector3(.22,.39,.2),accent.lerp(ROOF,.21*i))
	else:
		for i in 3:
			box(center+Vector3(1.98+i*.36,1.94,3.5),Vector3(.28,.42,.08),accent if i%2 else frame)

func _staff(start: bool) -> void:
	if start and world.prival_enabled: return
	var center: Vector3 = plan.center
	var post := Vector3(8.7,0,3.8) if start else center+Vector3(-5.0,0,2.1)
	post.y = _height(post)
	var route := PackedVector3Array([Vector3(2.6,0,0.8),Vector3(2.1,0,2.55),Vector3(-0.15,0,1.9)] if start else [Vector3(0,0,1.65),Vector3(0,0,2.6),Vector3(1.9,0,2.6)])
	for i in plan.residents.size():
		var at := post
		if i==1:
			at = center+Vector3(1.0,0,-6.5)
			route = PackedVector3Array([Vector3(0,0,-1.7),Vector3(1.2,0,-1.7),Vector3(1.2,0,-2.5)])
		var body := resident(at,"traveler",route,plan.roof if i==0 else METAL)
		var role := tr(plan.role if i==0 else plan.second_role)
		var display_name := tr(plan.residents[i])
		body.set_meta("resident_role",role)
		body.set_meta("resident_name","%s · %s" % [display_name,role])
		body.set_meta("resident_story","%s, %s. %s" % [display_name,role,plan.story])
		var actor = body.get_parent()
		actor.shift_offset = plan.shift if i==0 else plan.second_shift
		actor.site_world = world
		for j in actor.stations.size():
			var station: Vector3 = actor.stations[j]
			station.y = _height(station)
			actor.stations[j] = station
		actor.patrol_navigation()

func _stock(legacy: String, start: bool) -> void:
	var center: Vector3 = plan.center
	var house: bool = plan.type not in ["Смотровая","Лагерь"]
	var context := {"kind":plan.type,"biome":plan.biome,"civilization":plan.civilization,"inhabited":plan.inhabited}
	var shelf: Vector3 = center+plan.furniture.rack
	box(shelf-Vector3.UP*0.09,Vector3(1.3,0.095,0.56),METAL,true)
	for x in [-0.48,0.48]: box(shelf+Vector3(x,-0.25,0.14),Vector3(0.06,0.35,0.07),METAL)
	if not house:
		for x in [-.5,.5]: box(shelf+Vector3(x,-.65,0),Vector3(.09,1.24,.09),WOOD)
		box(center+Vector3(-2.95,1.11,1.87),Vector3(.64,.12,3.4),WOOD,true,"supplies")
		for z in [.45,2.68]: box(center+Vector3(-2.95,.55,z),Vector3(.17,1.1,.42),METAL)
		box(center+Vector3(-.68,1.35,-2.65),Vector3(1.65,.12,.58),plan.trim,true)
		for x in [-1.36,-.18]: box(center+Vector3(x,.66,-2.65),Vector3(.12,1.32,.42),WOOD)
		box(center+Vector3(2.67,.31,.15),Vector3(.72,.58,.72),WOOD,true)
	else:
		box(center+Vector3(.74,1.35,-3.46),Vector3(.95,.12,.52),plan.trim)
		box(center+Vector3(-3.03,1.11,1.97),Vector3(.61,.12,3.4),plan.trim)
	var crate := center+Vector3(1.85,0,4.35)
	crate.y = _height(crate)
	box(crate+Vector3.UP*0.26,Vector3(0.95,0.52,0.74),WOOD,true)
	for x in [-0.34,0.34]: box(crate+Vector3(x,0.27,0.01),Vector3(0.08,0.56,0.77),METAL)
	# A salvaged luggage trunk with metal bands and two latches.
	var chest := center+Vector3(0.15,0,4.5)
	chest.y = _height(chest)
	box(chest+Vector3.UP*0.25,Vector3(1.36,0.50,0.67),METAL,true)
	for x in [-0.42,0.42]:
		box(chest+Vector3(x,0.26,0),Vector3(0.075,0.52,0.69),CREAM)
		box(chest+Vector3(x,0.38,0.36),Vector3(0.11,0.13,0.025),WOOD)
	var porch := center+Vector3(-1.78,0,4.48)
	porch.y = _height(porch)
	box(porch+Vector3.UP*0.70,Vector3(1.4,0.16,0.82),WOOD,true)
	for x in [-0.62,0.62]: box(porch+Vector3(x,1.07,-0.32),Vector3(0.12,2.14,0.13),WOOD,true)
	box(porch+Vector3.UP*2.18,Vector3(1.75,0.13,1.38),plan.roof)
	var bush: Vector3 = center+plan.sockets.hedge_cache[1]-Vector3(0,.34,.59)
	bush.y = _height(bush)
	world._put(batches,2,bush+Vector3.UP*0.39,Vector3(1.32,0.83,1.1),Color("#687e56"))
	if plan.biome in [1,2,4] and plan.type != "Рыбацкий домик":
		for i in 7: world._put(batches,2,bush+Vector3(sin(i)*0.46,0.53,cos(i)*0.36),Vector3.ONE*0.12,ROOF)
		world._block(self,bush+Vector3.UP*0.38,Vector3(1.1,0.76,0.73),"forage")
	var tray: Vector3 = center+plan.furniture.tray
	box(tray-Vector3.UP*0.12,Vector3(0.75,0.16,0.71),METAL,true)
	box(tray-Vector3.UP*0.47,Vector3(0.18,0.69,0.19),WOOD,true)
	var legacy_items := {"rack_music":"disc","table_tin":"food","bench_flask":"water","tool_box":"scrap"}
	var exterior := {"tool_box":crate.y,"visitor_boot":chest.y,"porch_bin":porch.y,"hedge_cache":bush.y,"side_basket":bush.y}
	for id: String in plan.sockets:
		var spot: Array = plan.sockets[id]
		var at: Vector3 = center+spot[1]
		if exterior.has(id): at.y = exterior[id]+spot[1].y
		var fixed := "food" if start and id=="table_tin" else ""
		_slot(at,id,spot[0],context,legacy_items.get(id,""),legacy,fixed)

func _slot(at: Vector3, id: String, tag: String, context: Dictionary, old_item := "", legacy := "", fixed_item := "") -> void:
	var object = Pickup.make_slot(site_id,id,tag,context,old_item,legacy,fixed_item)
	object.position = at
	add_child(object)
	object.sync(world.trip)

func box(at: Vector3, size: Vector3, color: Color, solid := false, action := "") -> void:
	world._put(batches, 0, at, size, color)
	if solid: world._block(self, at, size, action)

func signboard(at: Vector3, title: String, action := "") -> void:
	box(at + Vector3.UP*0.95, Vector3(0.13,1.9,0.15), WOOD, true)
	box(at + Vector3.UP*1.65, Vector3(1.7,0.65,0.16), METAL, true, action)
	var label := Label3D.new()
	label.text = tr(title)
	label.position = at + Vector3(0,1.65,0.09)
	label.font_size = 30
	label.pixel_size = 0.0038
	label.outline_size = 0
	add_child(label)

func wall_label(at: Vector3, yaw: float, title: String, pixels: float) -> void:
	var label := Label3D.new()
	label.text = tr(title)
	label.position = at
	label.rotation.y = yaw
	label.font_size = 32
	label.pixel_size = pixels
	label.outline_size = 0
	label.modulate = CREAM
	add_child(label)

func room(center: Vector3, kind: String) -> void:
	var industrial := kind in ["Гараж","Заправка","Метеопост"]
	var paint := Color("#839999") if industrial else WOOD
	var siding := paint.lerp(plan.get("roof",ROOF),0.22).lerp(plan.get("trim",CREAM),.14)
	if not plan.get("inhabited",true): siding = siding.lerp(Color("#807d73"),0.54)
	var roof: Color = plan.get("roof",ROOF)
	var style: int = plan.get("building",0)
	# Front wall faces the road (-X). Leave a full-height passage near its south jamb.
	box(center + Vector3(0,0.015,0), Vector3(6.6,0.05,7.6), Color("#bca88c"))
	for i in 12:
		box(center + Vector3(i*0.55-3.02,0.046,0), Vector3(0.018,0.01,7.5), WOOD.darkened(0.22))
	for side in [-1,1]:
		if side == 1:
			box(center + Vector3(0,1.52,3.76),Vector3(6.6,3.04,0.16),siding,true)
		else:
			# Window above the stove and bunk, with daylight between its mullions.
			box(center+Vector3(0,0.68,-3.76),Vector3(6.6,1.36,0.16),siding,true)
			box(center+Vector3(0,2.72,-3.76),Vector3(6.6,0.64,0.16),siding,true)
			for x in [-2.27,2.27]:
				box(center+Vector3(x,1.88,-3.76),Vector3(2.06,1.04,0.16),siding,true)
			for x in [-1.25,0,1.25]:
				box(center+Vector3(x,1.88,-3.76),Vector3(0.09,1.14,0.21),CREAM)
			box(center+Vector3(0,1.35,-3.8),Vector3(2.85,0.12,0.3),CREAM)
			box(center+Vector3(0,2.4,-3.76),Vector3(2.65,0.11,0.21),CREAM)
		for i in 20:
			var x := -3.135 + i*0.33
			var peak := 3.99 - absf(x)*0.266 if style == 0 else (3.53 + x*0.14 if style == 1 else 3.12)
			box(center+Vector3(x,(peak+3.0)*0.5,side*3.76),Vector3(0.332,peak-3.0,0.16),siding)
		box(center + Vector3(0,2.95,side*3.65), Vector3(6.6,0.16,0.2), CREAM)
		if style == 0:
			world._put(batches,0,center+Vector3(side*1.74,3.58,0),Vector3(3.9,0.22,8.05),roof,0,-side*0.26)
	if style == 1:
		world._put(batches,0,center+Vector3(0,3.59,0),Vector3(7.5,0.22,8.2),roof,0,0.14)
		box(center+Vector3(3.22,3.48,0),Vector3(0.16,0.96,7.6),siding)
		for z in [-3.6,3.6]:
			box(center+Vector3(-3.48,1.38,z),Vector3(0.13,2.76,0.13),WOOD,true)
		box(center+Vector3(-3.95,2.8,0),Vector3(1.7,0.16,7.8),roof)
	elif style == 2:
		box(center+Vector3(0,3.18,0),Vector3(7.1,0.3,8.1),roof)
		# Raised lantern and deep fascia distinguish the old dispatch offices.
		box(center+Vector3(0.6,3.61,0),Vector3(2.4,0.7,4.2),METAL)
		for z in [-1.4,0,1.4]:
			box(center+Vector3(-0.61,3.64,z),Vector3(0.05,0.43,1.04),CREAM)
		box(center+Vector3(0.6,4.04,0),Vector3(2.75,0.17,4.6),roof)
	elif style == 3:
		box(center+Vector3.UP*3.13,Vector3(8.7,0.22,8.35),roof)
		for i in 4:
			box(center+Vector3(0,3.3+i*0.19,0),Vector3(7.3-i*1.35,0.2,7.8-i*1.32),roof.lightened(i*0.04))
		for z in [-3.6,3.6]:
			box(center+Vector3(-4.15,1.52,z),Vector3(0.17,3.04,0.17),CREAM,true)
	box(center + Vector3(3.22,1.52,0), Vector3(0.16,3.04,7.6),siding,true)
	box(center + Vector3(-3.22,1.52,-3.15), Vector3(0.16,3.04,1.28),siding,true)
	box(center + Vector3(-3.22,2.78,-1.62), Vector3(0.18,0.52,1.8),CREAM,true)
	box(center + Vector3(-3.34,2.79,-1.62),Vector3(0.08,0.36,1.69),METAL)
	wall_label(center+Vector3(-3.389,2.79,-1.62),-PI/2,"КАССА" if kind=="Заправка" else tr(kind).to_upper(),0.0039)
	box(center + Vector3(-3.22,1.52,-0.23), Vector3(0.16,3.04,1.0),siding,true)
	# Glazed service window, projecting sill and open interior door.
	box(center + Vector3(-3.22,0.55,2.0), Vector3(0.18,1.1,3.48),siding,true)
	box(center + Vector3(-3.22,2.68,2.0), Vector3(0.18,0.73,3.48),siding,true)
	for z in [0.36,2.0,3.67]: box(center+Vector3(-3.22,1.69,z),Vector3(0.22,1.26,0.09),CREAM)
	box(center + Vector3(-3.24,1.12,2.0),Vector3(0.45,0.1,3.5),CREAM)
	box(center + Vector3(-2.51,1.21,-2.49), Vector3(1.4,2.42,0.09),METAL,true)
	box(center + Vector3(-1.95,1.12,-2.41), Vector3(0.19,0.05,0.07),CREAM)
	# Interior wall rack with stock, bench seat, ceiling beams and shaded pendant.
	for y in [0.55,1.18,1.83]:
		box(center+Vector3(2.84,y,-1.45),Vector3(0.68,0.09,3.45),WOOD,true)
		for i in 5:
			if i==4 and y==.55 and plan.has("sockets"): continue
			var z: float = -2.75+i*0.58
			box(center+Vector3(2.83,y+0.19,z),Vector3(0.35,0.29,0.37),[CREAM,METAL,ROOF][i%3])
			box(center+Vector3(2.651,y+0.18,z),Vector3(0.018,0.085,0.29),[METAL,CREAM,CREAM][i%3])
			box(center+Vector3(2.651,y+0.25,z-0.09),Vector3(0.019,0.058,0.055),ROOF.darkened(0.32))
		for z in [-2.7,-1.52,-0.36]:
			box(center+Vector3(2.49,y,z),Vector3(0.028,0.065,0.12),CREAM)
	for z in [-3.11,0.21]:
		box(center+Vector3(2.65,1.08,z),Vector3(0.085,2.16,0.09),METAL)
	box(center + Vector3(3.1,2.51,-1.46),Vector3(0.13,0.46,2.05),METAL)
	var heading := "ПРИПАСЫ" if kind != "Гараж" else "ЗАПЧАСТИ"
	wall_label(center+Vector3(3.027,2.51,-1.46),-PI/2, heading,0.0058)
	for z in [-3.1,-0.95,1.15,3.2]:
		box(center+Vector3(0,3.08,z),Vector3(6.6,0.2,0.14),WOOD.darkened(0.25))
	box(center+Vector3(-0.2,2.94,0.12),Vector3(0.05,0.51,0.05),METAL)
	world._put(batches,1,center+Vector3(-0.2,2.6,0.12),Vector3(0.66,0.29,0.66),CREAM)
	var furniture: Dictionary = plan.get("furniture",{})
	var bench: Vector3 = center+furniture.get("bench",Vector3(.45,.48,3.08))
	box(bench,Vector3(2.3,0.14,0.54),WOOD,true,"chair")
	box(bench+Vector3(0,.4,.27),Vector3(2.3,0.49,0.12),plan.get("trim",METAL),true)
	for x in [-.91,.91]: box(bench+Vector3(x,-.26,0),Vector3(0.16,0.44,0.44),WOOD)
	var table: Vector3 = center+furniture.get("table",Vector3(1.82,.91,1.48))
	box(table,Vector3(1.85,0.17,1.08),WOOD,true,"workbench" if kind=="Гараж" else "supplies")
	for x in [-0.75,0.75]:
		for z in [-0.39,0.39]: box(table+Vector3(x,-0.46,z),Vector3(0.14,0.89,0.14),METAL)
	if kind == "Гараж":
		box(table+Vector3(0.35,0.21,0),Vector3(0.41,0.28,0.3),METAL,true,"workbench")
		for i in 4: box(center+Vector3(3.07,1.64,0.62+i*0.35),Vector3(0.12,0.55,0.095),CREAM)
		# Steel drawers and a low rolling jack beneath the work surface.
		for i in 3:
			box(table + Vector3(0.42,-0.23-i*0.21,0.06),Vector3(0.66,0.18,0.85),ROOF)
			box(table + Vector3(0.42,-0.23-i*0.21,0.5),Vector3(0.36,0.044,0.05),CREAM)
		box(center + Vector3(0,0.16,-2.99),Vector3(1.29,0.23,0.44),METAL,true)
		world._put(batches,0,center + Vector3(0.65,0.57,-2.99),Vector3(0.065,0.94,0.065),ROOF,0,-0.23)
	else:
		box(center+Vector3(1.7,0.51,-3.05),Vector3(0.86,1.02,0.78),METAL,true,"stove")
		box(center+Vector3(1.7,1.99,-3.14),Vector3(0.17,1.97,0.19),METAL.darkened(0.2))
		box(center+Vector3(1.7,0.46,-2.65),Vector3(0.49,0.34,0.04),Color("#c87944"))
		if kind != "Заправка":
			box(center+Vector3(-0.15,0.31,-2.83),Vector3(1.08,0.55,1.97),WOOD,true)
			box(center+Vector3(-0.15,0.63,-2.83),Vector3(1.05,0.14,1.94),CREAM,true,"bed" if kind != "Дом семьи" else "")
			box(center+Vector3(-0.15,0.72,-2.5),Vector3(1.08,0.095,1.26),Color("#558081"))
			box(center+Vector3(-0.15,0.76,-3.48),Vector3(0.74,0.17,0.39),CREAM)
		else:
			box(center+Vector3(0.46,1.84,3.62),Vector3(2.1,0.85,0.07),WOOD)
			box(center+Vector3(0.46,1.84,3.576),Vector3(1.97,0.73,0.045),METAL)
			wall_label(center+Vector3(0.46,1.84,3.544),PI,"СЕВЕРНАЯ ПОЧТА\nПриём писем на кассе",0.0039)
	var lamp := OmniLight3D.new()
	lamp.position = center+Vector3(-0.2,2.4,0.12)
	lamp.light_color = Color("#ffcd84")
	lamp.light_energy = 0.75
	lamp.omni_range = 5.3
	lamp.distance_fade_enabled = true
	lamp.set_meta(&"managed",true)
	lamp.light_cull_mask = preload("res://scripts/world/lighting/practical_lights.gd").SCENERY
	lamp.distance_fade_begin = 22
	lamp.distance_fade_length = 8
	add_child(lamp)

func resident(at: Vector3, kind: String, points: PackedVector3Array, coat: Color, carry_prop := true) -> StaticBody3D:
	var actor := Resident.new()
	actor.position = at
	actor.stations.append(at)
	for offset in points: actor.stations.append(at+offset)
	add_child(actor)
	var body: StaticBody3D = world._block(actor,Vector3.UP*0.92,Vector3(0.68,1.84,0.54),kind)
	var torso := [[],[],[]]
	world._put(torso,0,Vector3(0,1.1,0),Vector3(0.46,0.65,0.32),coat)
	world._put(torso,0,Vector3(0,1.1,-0.23),Vector3(0.36,0.48,0.21),WOOD)
	world._put(torso,2,Vector3(0,1.62,0),Vector3(0.37,0.44,0.37),Color("#cda084"))
	world._put(torso,2,Vector3(0,1.8,0.02),Vector3(0.42,0.21,0.44),coat.darkened(0.35))
	world._put(torso,0,Vector3(0,1.41,0),Vector3(0.36,0.13,0.33),CREAM)
	world._display(actor,torso)
	for side in [-1,1]:
		for arm in [false,true]:
			var limb := Node3D.new()
			limb.position = Vector3(side*(0.31 if arm else 0.13),1.37 if arm else 0.81,0)
			var parts := [[],[],[]]
			world._put(parts,0,Vector3(0,-0.24 if arm else -0.34,0),Vector3(0.16,0.48 if arm else 0.68,0.2), coat if arm else METAL.darkened(0.23))
			world._put(parts,0,Vector3(0,-0.51 if arm else -0.72,0.04),Vector3(0.15,0.16,0.17 if arm else 0.32),Color("#cda084") if arm else WOOD.darkened(0.4))
			if arm and side == 1 and carry_prop:
				if kind == "npc":
					# Nina checks a handheld radio while moving between the fire and transmitter.
					world._put(parts,0,Vector3(0,-0.49,0.14),Vector3(0.13,0.25,0.08),METAL.darkened(0.45))
					world._put(parts,0,Vector3(0.04,-0.3,0.14),Vector3(0.019,0.2,0.019),CREAM)
				elif kind == "traveler":
					world._put(parts,0,Vector3(-0.07,-0.5,0.14),Vector3(0.31,0.024,0.24),CREAM)
					world._put(parts,0,Vector3(-0.07,-0.48,0.14),Vector3(0.16,0.012,0.04),METAL,0.4)
				else:
					world._put(parts,0,Vector3(0,-0.55,0.13),Vector3(0.07,0.08,0.26),METAL)
			world._display(limb,parts)
			actor.add_child(limb)
			if arm: actor.arms.append(limb)
			else: actor.legs.append(limb)
	return body

func pickup(at: Vector3, item: String, site_id: String, record_index := 0, legacy := "") -> void:
	var object := Pickup.new()
	object.position = at
	object.item = item
	object.key = "loot:%s:%s" % [site_id,item]
	object.legacy_key = legacy
	object.record_index = record_index
	var props := [[],[],[]]
	var size := Vector3(0.27,0.36,0.27)
	match item:
		"water":
			world._put(props,2,Vector3.ZERO,Vector3(0.19,0.36,0.19),Color("#81bdc7"))
			world._put(props,0,Vector3.UP*0.19,Vector3(0.09,0.06,0.09),METAL)
			world._put(props,0,Vector3.ZERO,Vector3(0.17,0.1,0.17),CREAM)
		"food":
			world._put(props,0,Vector3.ZERO,Vector3(0.23,0.23,0.23),ROOF)
			world._put(props,0,Vector3.UP*0.13,Vector3(0.25,0.035,0.25),CREAM)
		"scrap":
			size = Vector3(0.58,0.24,0.44)
			for i in 3: world._put(props,0,Vector3(0,i*0.056,0),Vector3(0.13,0.07,0.52),METAL.lightened(i*0.15),i*1.2)
		"disc":
			size = Vector3(0.35,0.16,0.32)
			world._put(props,0,Vector3.ZERO,Vector3(0.31,0.05,0.3),METAL)
			world._put(props,2,Vector3.UP*0.032,Vector3(0.23,0.018,0.23),CREAM)
	world._display(object,props)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	object.add_child(collider)
	object.collision_mask = 0
	Target.attach(object,"pickup")
	object.add_to_group("roadward_pickups")
	object.sync(world.trip)
	add_child(object)
