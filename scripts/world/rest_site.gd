extends "res://scripts/station/stop_site.gd"
## Lightweight lay-bys have a drivable spur and a persistent address marker.
## Only the occupant, obstacle or cache changes when an event is resolved.

const Events := preload("res://scripts/world/rest_stops.gd")
const Models := preload("res://scripts/world/roadside_models.gd")
const SLATE := Color("555f59")
const CANVAS := Color("c48e54")
const WATER := Color("4a918f")
const FLAG := Color("d66742")
const TIRE := Color("313532")
var key: String
var _prop: Node3D
var _prop_body: StaticBody3D
var _marker: Label3D
var _next_check := 0.0
var _guitar: AudioStreamPlayer3D

func build(generator, parent: Node3D, id: String, anchor: Vector3) -> void:
	world = generator
	site_id = id
	key = id.get_slice(":",1)
	position = anchor
	parent.add_child(self)
	var center: Vector3 = world.graph.stops[id]
	var road: Curve3D = world.graph.curves[world.graph.stop_edge(id)]
	var out := center-road.get_closest_point(center)
	rotation.y = atan2(-out.z,out.x)
	_parking(out.length())
	_post()
	_fringes()
	match key:
		"tent": _tent()
		"picnic": _picnic()
		"memorial": _memorial()
		"spring": _spring()
		"van": _van()
		"angler": _angler()
		"busker": _busker()
		"tree": _tree()
		"rider": _rider()
		"cache": _cache()
	finish()
	_sync()

func _at(x: float,z: float) -> Vector3:
	var p := Vector3(x,0,z)
	p.y = _height(p)
	return p

func _target(at: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = world._block(self,at,size,"encounter")
	body.set_meta("stop_id",site_id)
	return body

func _fringes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Events.Stable.of(site_id)
	var center: Vector3 = world.graph.stops[site_id]
	var region: Dictionary = world.region_at(Vector2(center.x,center.z))
	var leaf: Color = region.foliage
	var profile = world.RegionSampler.Profiles.profile(region.id)
	var plants := [[],[],[],[],[],[]]
	for side: int in [-1,1]:
		# A broken split-rail fence frames the bay, leaving the spur open.
		for i in 3:
			var base := _at(-2.66+i*2.15,5.34*side)
			box(base+Vector3.UP*.43,Vector3(.15,.87,.15),WOOD)
			box(base+Vector3.UP*.87,Vector3(.19,.07,.19),CREAM)
			if i==2: continue
			for y: float in [.29,.65]:
				box(base+Vector3(1.075,y,0),Vector3(2.15,.095,.105),WOOD.lightened(.13))
		for i in 11:
			var x := rng.randf_range(-2.48,6.6)
			var z := rng.randf_range(5.5,8.35)*side
			var foot := _at(x,z)
			var h := rng.randf_range(.34,1.05)
			var tint := leaf.lerp(SLATE,rng.randf_range(0,.27))
			var shape := Models.SCRUB if region.id==3 or i%3==0 else Models.BUSH
			world._plant(profile,"scrub",shape,foot,Vector3(.88,h,.73),tint.lightened(.61),x,false,plants)
			world._put(batches,2,foot+Vector3(.45,.16,.35),Vector3(.56,.42,.71),SLATE.lightened(.17))
		if region.id not in [0,3,7,8] or key in ["tent","picnic","spring"]:
			var root_pos := _at(rng.randf_range(2.5,5.0),side*7.7)
			var height := rng.randf_range(3.2,5.1)
			if region.id in [1,2,5]:
				world._plant(profile,profile.flora,Models.PINE,root_pos,Vector3.ONE*height*.16,leaf.lightened(.7),height,true,plants)
				world._block(self,root_pos+Vector3.UP*1.1,Vector3(.28,2.2,.28))
				continue
			box(root_pos+Vector3.UP*height*.3,Vector3(.27,height*.67,.27),WOOD,true)
			for tier in 3:
				var crown := Vector3(3.7-tier*.67,height*.52,3.8-tier*.61)
				world._put(batches,2,root_pos+Vector3.UP*height*(.56+.18*tier),crown,leaf.lightened(.04*tier))
	world._display(self,plants,world.plant_material)
	for i in 14:
		var along := rng.randf_range(-3.1,-.4)
		var rock := _at(along,4.61 if i%2 else -4.59)
		world._put(batches,2,rock,Vector3(.38,.19,.22),SLATE.lightened(.16),rng.randf_range(0,PI))

func _resident(at: Vector3, coat: Color) -> void:
	_prop_body = resident(at,"encounter",PackedVector3Array([Vector3(.1,0,1.15)]),coat)
	_prop_body.set_meta("stop_id",site_id)
	_prop = _prop_body.get_parent()

func _parking(distance: float) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(world.shapes[0].material)
	var spur: Dictionary = world.graph.turnouts[site_id]
	plan = {"road_class":"local","parking":_at(-6.4,0)}
	_gravel_loop(surface,spur.path)
	for x in [-8.0,-4.8]:
		_strip(surface,Vector3(x,0,-2.5),Vector3(x,0,2.5),.065,CREAM,.075)
	_strip(surface,Vector3(-4.3,0,0),Vector3(-1.2,0,0),.96,Color("ab956d"),.051)
	surface.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	add_child(mesh)
	var title: String = tr(Events.Definitions[key].title)
	for face: int in [-1,1]:
		var sign_at := _at(-distance+9,face*(.5*(spur.exit-spur.entry)+10))
		box(sign_at+Vector3.UP*.96,Vector3(.12,1.92,.14),WOOD)
		box(sign_at+Vector3.UP*1.77,Vector3(3.2,.92,.11),Color("2e625e"))
		var label := Label3D.new()
		label.position = sign_at+Vector3(0,1.77,.066*face)
		label.rotation.y = PI if face<0 else 0
		label.text = title+"\n"+("↰" if face<0 else "↱")+"  P  ·  "+tr("%d м") % roundi(spur.inbound)
		label.double_sided = false
		label.font_size = 42
		label.pixel_size = .006
		label.outline_size = 0
		add_child(label)

func _gravel_loop(surface: SurfaceTool, path: PackedVector3Array) -> void:
	var edge: String = world.graph.stop_edge(site_id)
	var road: Curve3D = world.graph.curves[edge]
	var lane: float = world._road_width(edge)*.5+.14
	var inverse := transform.affine_inverse()
	var previous := PackedVector3Array()
	var previous_dir := Vector3.ZERO
	for i in range(1,path.size()):
		var start := path[i-1]
		var finish := path[i]
		var along := start.direction_to(finish)
		var steps := maxi(1,ceili(start.distance_to(finish)))
		for step in range(steps):
			var mix := float(step)/steps
			var middle := start.lerp(finish,mix)
			var heading := along if previous_dir.is_zero_approx() else previous_dir.lerp(along,.5+.5*mix).normalized()
			var right := heading.cross(Vector3.UP)
			var row := PackedVector3Array()
			for j in 6:
				var pos := middle+right*((j-2.5)*.95)
				if i<5 or i>path.size()-5:
					var nearest := road.get_closest_point(pos)
					if (pos-nearest).dot(basis.x)<lane: pos = nearest+basis.x*lane
				var local: Vector3 = inverse*(pos-get_parent().position)
				local.y = _height(local)+.047
				row.append(local)
			if not previous.is_empty():
				for j in 5:
					var gravel := Color("af9876") if j in [1,3] else Color("a38b66")
					for vertex in [previous[j],row[j+1],previous[j+1],previous[j],row[j],row[j+1]]:
						surface.set_color(gravel)
						surface.add_vertex(vertex)
			previous = row
		previous_dir = along
	plan.driveway = inverse*(path[2]-get_parent().position)
	plan.exit_driveway = inverse*(path[-3]-get_parent().position)
	plan.driveway.y = _height(plan.driveway)
	plan.exit_driveway.y = _height(plan.exit_driveway)

func _post() -> void:
	var at := _at(-1.9,-3.45)
	box(at+Vector3.UP*.73,Vector3(.12,1.46,.12),WOOD)
	box(at+Vector3.UP*1.22,Vector3(.14,.72,1.55),METAL)
	box(at+Vector3.UP*1.61,Vector3(.32,.08,1.75),CANVAS)
	_target(at+Vector3.UP*1.1,Vector3(.25,1.18,1.55))
	_marker = Label3D.new()
	_marker.position = at+Vector3(-.085,1.21,0)
	_marker.rotation.y = -PI*.5
	_marker.font_size = 34
	_marker.pixel_size = .0037
	_marker.outline_size = 0
	add_child(_marker)

func _tent() -> void:
	var at := _at(2.4,-1.6)
	for s in [-1,1]:
		world._put(batches,0,at+Vector3(s*.7,.83,0),Vector3(.095,2.23,2.8),CANVAS if s>0 else Color("67816b"),0,s*.7)
	box(at+Vector3.UP*.07,Vector3(2.52,.14,2.55),METAL,true,"tent")
	box(at+Vector3(0,.15,.3),Vector3(.93,.16,1.81),CREAM)
	box(at+Vector3(0,1.69,0),Vector3(.09,.1,3.04),WOOD)
	var fire := _at(.2,1.1)
	for i in 8:
		var offset := Vector3(.42,.09,0).rotated(Vector3.UP,i*TAU/8)
		world._put(batches,2,fire+offset,Vector3(.28,.22,.28),SLATE)
	world._put(batches,1,fire+Vector3.UP*.34,Vector3(.62,.69,.66),Color("e88045"))
	world._block(self,fire+Vector3.UP*.3,Vector3(.83,.62,.86),"fire")
	# Two separately aimable places on the same board. Forward is local -Z.
	for x in [-.36,.76]:
		var place := _at(x,2.88)
		box(place+Vector3.UP*.43,Vector3(1.11,.12,.43),WOOD)
		box(place+Vector3.UP*.19,Vector3(.34,.38,.35),Color("604538"))
		box(place+Vector3(0,.499,.04),Vector3(.73,.022,.28),Color("996347") if x<0 else Color("476965"))
		var seat: StaticBody3D = world._block(self,place+Vector3.UP*.25,Vector3(1.11,.5,.43),"chair")
		seat.set_meta("stop_id",site_id)
		seat.set_meta("fireside",true)
	_resident(_at(1.6,1.6),Color("a55943"))

func _picnic() -> void:
	var at := _at(.7,0)
	box(at+Vector3.UP*.8,Vector3(1.02,.12,2.06),WOOD)
	_target(at+Vector3.UP*.48,Vector3(1.02,.86,2.06))
	for s in [-1,1]:
		box(at+Vector3(0,.38,s*.78),Vector3(.84,.76,.14),WOOD)
		box(at+Vector3(s*.91,.42,0),Vector3(.36,.14,2.1),CANVAS,true,"chair")
		box(at+Vector3(0,.33,s*.63),Vector3(2.04,.16,.12),WOOD)
	world._put(batches,0,at+Vector3(.1,.87,.42),Vector3(.31,.016,.42),CREAM,.21)
	box(at+Vector3(-.17,.95,-.29),Vector3(.46,.19,.3),Color("b17a50"))
	box(at+Vector3(-.17,1.05,-.29),Vector3(.1,.017,.32),CREAM)

func _memorial() -> void:
	var at := _at(.72,0)
	for i in 3:
		box(at+Vector3.UP*(.11+i*.22),Vector3(2.1-i*.4,.22,2.1-i*.4),SLATE.lightened(.11*i))
	box(at+Vector3.UP*1.42,Vector3(.82,1.63,.93),Color("938d79"))
	world._put(batches,1,at+Vector3.UP*2.52,Vector3(1.28,.64,1.28),METAL)
	box(at+Vector3(-.45,1.52,0),Vector3(.09,.63,.79),METAL)
	wall_label(at+Vector3(-.503,1.52,0),-PI*.5,tr("Переправа\n1948"),.0038)
	_target(at+Vector3.UP*1.15,Vector3(1.2,2.34,1.29))
	box(at+Vector3(-.82,.35,0),Vector3(.31,.055,.48),CREAM)

func _spring() -> void:
	var at := _at(.73,0)
	for i in 10:
		var delta := Vector3(.86,.21,0).rotated(Vector3.UP,i*TAU/10)
		world._put(batches,2,at+delta,Vector3(.71,.55,.68),SLATE.lightened(.07*(i%3)))
	world._put(batches,2,at+Vector3.UP*.24,Vector3(1.66,.08,1.74),WATER)
	box(at+Vector3(.83,.72,0),Vector3(.27,1.44,.27),WOOD)
	box(at+Vector3(.5,1.2,0),Vector3(.68,.13,.14),METAL)
	box(at+Vector3(.19,.7,0),Vector3(.045,.92,.045),Color("89cbc7"))
	_target(at+Vector3.UP*.41,Vector3(1.92,.84,1.92))

func _van() -> void:
	var at := _at(1.3,0)
	box(at+Vector3.UP*.73,Vector3(1.8,.78,3.97),Color("99543f"))
	box(at+Vector3(0,1.4,.4),Vector3(1.77,1.09,3.05),Color("d4bd90"))
	box(at+Vector3(0,1.58,-.59),Vector3(1.79,.58,.97),METAL)
	box(at+Vector3(0,1.6,-1.13),Vector3(1.64,.53,.06),SLATE)
	for s in [-1,1]:
		box(at+Vector3(s*.63,.81,-1.99),Vector3(.33,.19,.1),CREAM)
		box(at+Vector3(s*.63,.76,1.99),Vector3(.27,.19,.09),FLAG)
		for z in [-1.25,1.23]:
			world._put(batches,2,at+Vector3(.87*s,.34,z),Vector3(.3,.72,.72),TIRE)
			world._put(batches,2,at+Vector3(.96*s,.34,z),Vector3(.19,.38,.38),SLATE.lightened(.2))
	var van := _target(at+Vector3.UP*1.0,Vector3(1.91,1.95,4.0))
	preload("res://scripts/items/siphon.gd").mark(world,batches,van,at+Vector3(-.91,.91,.7))

func _angler() -> void:
	var at := _at(7,0)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(world.shapes[0].material)
	var rim := PackedVector3Array()
	for i in 24:
		var a := i*TAU/24
		rim.append(Vector3(cos(a)*4.67,0,sin(a)*5.23)*(1+.077*sin(3*a)+.054*cos(5*a)))
	for i in rim.size():
		var a := rim[i]
		var b := rim[(i+1)%rim.size()]
		for offset: Vector3 in [Vector3.ZERO,a,b]:
			surface.set_color(WATER.darkened(.4) if offset.is_zero_approx() else WATER)
			surface.add_vertex(at+Vector3.UP*.105+offset)
		for offset: Vector3 in [a,a*1.14,b,b,a*1.14,b*1.14]:
			var beach := offset==a or offset==b
			surface.set_color(Color("918865") if beach else SLATE)
			surface.add_vertex(at+offset+Vector3.UP*(.108 if beach else -.045))
	surface.generate_normals()
	var pool := MeshInstance3D.new()
	pool.mesh = surface.commit()
	add_child(pool)
	for i in 12:
		var offset := Vector3(4.81,.18,0).rotated(Vector3.UP,i*TAU/12)
		offset.z *= 1.12
		if offset.x< -3: continue
		world._put(batches,2,at+offset,Vector3(.88,.52,.76),SLATE)
		for s in [-1,1]:
			world._put(batches,0,at+offset+Vector3(.15*s,.42,.18),Vector3(.055,.83,.08),Color("81884b"),0,.17*s)
	for i in 8:
		box(at+Vector3(-5.3+.36*i,.39,0),Vector3(.34,.14,1.56),WOOD)
	for s in [-1,1]:
		box(at+Vector3(-2.87,.49,s*.75),Vector3(.16,.99,.16),WOOD)
	box(at+Vector3(-5.15,.36,-1),Vector3(.07,.77,.07),WOOD)
	world._put(batches,0,at+Vector3(-3.65,1.32,-1),Vector3(3.41,.054,.06),WOOD,0,.33)
	box(at+Vector3(-2.03,1.00,-1),Vector3(.012,1.78,.012),CREAM)
	world._put(batches,2,at+Vector3(-2.03,.15,-1),Vector3(.11,.18,.11),FLAG)
	_resident(_at(1.02,-1.7),Color("638081"))

func _busker() -> void:
	_prop_body = resident(_at(1.08,-1.32),"encounter",PackedVector3Array(),CANVAS,false)
	_prop_body.set_meta("stop_id",site_id)
	_prop = _prop_body.get_parent()
	_prop.set_physics_process(false)
	_prop.rotation.y = -1.05
	var guitar := Node3D.new()
	_prop.add_child(guitar)
	guitar.position = Vector3(-.14,1.02,.27)
	guitar.rotation.z = .29
	var parts := [[],[],[]]
	world._put(parts,2,Vector3(-.08,0,0),Vector3(.4,.45,.18),WOOD)
	world._put(parts,2,Vector3(.13,0,0),Vector3(.32,.33,.16),WOOD)
	world._put(parts,2,Vector3(.04,0,.082),Vector3(.118,.118,.023),TIRE)
	world._put(parts,0,Vector3(.43,0,.043),Vector3(.54,.075,.064),TIRE)
	world._put(parts,0,Vector3(.73,0,.043),Vector3(.14,.11,.07),WOOD)
	for line in [-1,0,1]:
		world._put(parts,0,Vector3(.3,line*.018,.099),Vector3(.89,.004,.005),CREAM)
	world._display(guitar,parts)
	_guitar = AudioStreamPlayer3D.new()
	_guitar.stream = preload("res://assets/music/camp_guitar.ogg")
	_guitar.bus = &"Music"
	_guitar.unit_size = 3.0
	_guitar.volume_db = -6
	_guitar.max_distance = 24
	guitar.add_child(_guitar)
	var actor := _prop as Resident
	actor.arms[0].rotation = Vector3(-.78,0,.26)
	actor.arms[1].rotation = Vector3(-.96,0,.06)
	var at := _at(.2,.62)
	box(at+Vector3.UP*.09,Vector3(.73,.18,1.48),TIRE)
	box(at+Vector3(.37,.4,0),Vector3(.11,.7,1.46),TIRE)
	box(at+Vector3(.31,.4,0),Vector3(.02,.58,1.33),Color("6d3c3b"))
	for i in 3:
		box(at+Vector3(0,.20+i*.025,.24-i*.26),Vector3(.29,.028,.29),CREAM if i%2 else ROOF)
		world._put(batches,2,at+Vector3(0,.218+i*.025,.24-i*.26),Vector3(.23,.015,.23),METAL)
	_target(at+Vector3.UP*.31,Vector3(.83,.73,1.59))

func _tree() -> void:
	var at := _at(-.5,0)
	_prop = Node3D.new()
	_prop.position = at
	add_child(_prop)
	_prop_body = world._block(_prop,Vector3.UP*.34,Vector3(.67,.68,5.1),"encounter")
	_prop_body.set_meta("stop_id",site_id)
	var trunk := [[],[],[]]
	world._put(trunk,0,Vector3.UP*.34,Vector3(.62,.67,5.17),WOOD)
	for s in [-1,1]:
		world._put(trunk,2,Vector3(0,.34,2.59*s),Vector3(.57,.61,.09),CANVAS)
		world._put(trunk,0,Vector3(.23,.48,1.49*s),Vector3(1.4,.15,.13),WOOD,.9*s,.49)
	for i in 3:
		world._put(trunk,0,Vector3(0,.35,.17*i),Vector3(.64,.69,.067),SLATE)
	world._display(_prop,trunk)

func _rider() -> void:
	_resident(_at(.1,-.38),Color("b2523f"))
	var at := _at(.04,-1.4)
	box(at+Vector3.UP*.34,Vector3(.41,.69,.73),Color("8b553d"))
	for s in [-1,1]: box(at+Vector3(0,.35,s*.2),Vector3(.425,.71,.07),CANVAS)
	box(at+Vector3.UP*.73,Vector3(.09,.084,.32),WOOD)
	_target(at+Vector3.UP*.37,Vector3(.45,.75,.74))

func _cache() -> void:
	set_meta("cache_id",site_id)
	add_to_group("roadward_pet_caches")
	world._put(batches,2,Vector3.UP*.16,Vector3(1.07,.42,.78),SLATE)
	_target(Vector3.UP*.31,Vector3(1.12,.65,.82))
	_prop = Node3D.new()
	add_child(_prop)
	var tin := [[],[],[]]
	world._put(tin,0,Vector3.UP*.46,Vector3(.37,.2,.29),CANVAS)
	world._put(tin,0,Vector3.UP*.57,Vector3(.42,.055,.34),METAL)
	world._display(_prop,tin)

func reveal_pet_cache(trip) -> void:
	if key!="cache" or not trip or trip.events_done.has(site_id): return
	trip.events_done[site_id+"/clue"] = "pet"
	_sync()

func _process(delta: float) -> void:
	if _guitar and _guitar.playing:
		var actor := _prop as Resident
		actor.arms[0].rotation.x = -.78 + .19*sin(_guitar.get_playback_position()*16)
	_next_check -= delta
	if _next_check>0: return
	_next_check = .25
	_sync()

func _sync() -> void:
	var trip = world.trip
	if not trip or not _marker: return
	var complete: bool = trip.events_done.has(site_id)
	var description = Events.Definitions[key]
	var active: bool = description.available(trip)
	var note: String = tr(description.hint)
	if complete: note = tr("Здесь побывали")
	elif not active: note = "%02d–%02d" % [description.opens,description.closes]
	_marker.text = tr(description.title)+"\n"+note
	if not _prop: return
	if key=="cache":
		var revealed: bool = trip.events_done.has(site_id+"/clue")
		if (complete or revealed) and is_in_group("roadward_pet_caches"):
			remove_from_group("roadward_pet_caches")
		_prop.visible = revealed and not complete
		return
	_prop.visible = active and not (complete and key in ["tree","rider"])
	if _guitar and is_inside_tree():
		var listener := get_viewport().get_camera_3d()
		var nearby := listener and listener.global_position.distance_to(_guitar.global_position)<_guitar.max_distance
		if active and nearby:
			if not _guitar.playing: _guitar.play()
		elif _guitar.playing: _guitar.stop()
	if _prop_body: _prop_body.collision_layer = 2 if _prop.visible else 0
