extends "res://scripts/station/stop_site.gd"
## A second, independent yard alongside a permanent station. Its workbench,
## lamp and logbook don't displace a service, locker or letter recipient.
const North := preload("res://scripts/story/northern_route.gd")
const StoryTarget := preload("res://scripts/story/north_target.gd")
const Works := preload("res://scripts/story/signal_works.gd")
const Tower := preload("res://scripts/story/beacon.gd")
const BRASS := Color("#d89d4c")
const DARK := Color("#283f40")
const PAPER := Color("#f7eccd")
const BOOK := Color("#3d6697")

var number := 0
var index := -1
var tint := ROOF
var lens: MeshInstance3D
var lit := Node3D.new()
var change := Node3D.new()
var pending := Node3D.new()
var _changes := [[],[],[]]
var _pending := [[],[],[]]
var _objects := {}
var _pin := MeshInstance3D.new()
var _last_phase := ""
var _last_ending := ""
var _last_pages := -1
var _last_bags := -1
var _resident: Node3D
var _sign: Label3D
var _detail: Node3D
var _case_box: Node3D
var _elapsed := 0.

func _ready() -> void:
	if is_instance_valid(lens):
		world._signals.pin(world.world_seed,number,lens.global_position)

static func belongs(address: int, state: Dictionary) -> bool:
	return address in North.Book.POSTS or address==North.Book.BEACON or (state.get("phase")=="after" and North.is_depot(address))

# At crossing roads use whichever end of the forecourt has room. Sample the
# yard corners and midpoints in highway coordinates before rotating the porch.
func _yard() -> Vector3:
	var best := Vector3.ZERO
	var score := -INF
	var roads: Array = world.graph.local_edges(_map_point(Vector3.ZERO),86,false)
	for side in [-1,1]:
		var place := Vector3(16,0,18*side)
		var room := INF
		for x in [-5.,0.,6.]:
			for z in [-4.6,0.,4.6]:
				var p := _map_point(place+Vector3(x,0,z))
				p.y = 0
				for road in roads:
					var curve: Curve3D = world.graph.curves[road]
					room = minf(room,p.distance_squared_to(curve.get_closest_point(p)))
		if room>score:
			score = room
			best = place
	best.y = _height(best)
	return best

func queue_signal(steps: Array[Callable], address: int) -> void:
	number = address
	index = North.Book.POSTS.find(number)
	if index>=0: tint = Color(North.Book.SIGNALS[index].color)
	# The streamer may retire a chunk between any two construction steps.
	for part in [lit,change,pending,_pin]: add_child(part)
	transform = transform*Transform3D(Basis(Vector3.UP,-PI/2),_yard())
	steps.append(_porch)
	if index>=0:
		steps.append(_mast)
		steps.append(Works.build.bind(self))
	elif number==North.Book.BEACON:
		steps.append(Tower.build.bind(self))
	steps.append(_furnish)

func ground(x: float,z: float) -> Vector3:
	var p := Vector3(x,0,z)
	p.y = _height(p)
	return p

func mark(role: String, body: StaticBody3D) -> void:
	body.set_meta("interaction","north")
	var target := StoryTarget.new()
	target.setup(number,role)
	body.add_child(target)
	_objects[role] = target

func object(role: String, at: Vector3, size: Vector3) -> void:
	mark(role,world._block(self,at,size))

func piece(shape: int, at: Vector3, size: Vector3, color: Color, yaw := 0., roll := 0.) -> void:
	world._put(batches,shape,at,size,color,yaw,roll)

func altered(done: bool, shape: int, at: Vector3, size: Vector3, color: Color, roll := 0.) -> void:
	world._put(_changes if done else _pending,shape,at,size,color,0.,roll)

func drum(at: Vector3, low: float, high: float, height: float, color: Color, sides := 12, holder: Node3D = self) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = high
	mesh.bottom_radius = low
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = .78
	mesh.material = mat
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	holder.add_child(node)
	return node

func glow(at: Vector3, radius: float, height: float, color: Color) -> void:
	# Two pieces share the same mount but only the inner cylinder emits.
	lens = drum(at,radius,radius,height,color.lerp(PAPER,.47),12,lit)
	var mat: StandardMaterial3D = lens.mesh.material
	mat.emission_enabled = true
	mat.emission = color.lerp(Color("#ffd05f"),.6)
	mat.emission_energy_multiplier = 1.65
	drum(at,radius*.98,radius*.98,height*.99,tint.darkened(.42))
	var light := OmniLight3D.new()
	light.set_meta("managed",true)
	light.position = Vector3(0,2.38,1.3)
	light.light_energy = 2.
	light.light_color = Color("#ffce88")
	light.omni_range = 8.
	lit.add_child(light)

func _porch() -> void:
	if number>North.Book.BEACON:
		_mail_drop()
		return
	var back := ground(0,-1.7)
	var header := tr("СЕВЕРНЫЙ ФОНАРЬ") if index<0 else tr(North.Book.SIGNALS[index].name).to_upper()
	# Planked shed, open to the road. The station ground can slope across
	# the frontage, so each post and cabinet has independent footings.
	for x in [-2.9,2.9]:
		for z in [-1.76,.64]:
			var p := ground(x,z)
			var h := back.y+2.86-p.y
			box(p+Vector3.UP*(h*.5-.08),Vector3(.14,h+.16,.14),WOOD,true)
			box(p+Vector3.UP*(h-.15),Vector3(.22,.23,.22),DARK)
	box(back+Vector3.UP*1.1,Vector3(5.8,3.2,.15),tint.darkened(.42),true)
	for i in 12:
		box(back+Vector3(-2.64+.48*i,1.12,.1),Vector3(.445,3.08,.055),tint.darkened(.18 if i%2 else .26))
	box(back+Vector3(0,2.85,1.15),Vector3(6.48,.19,3.33),DARK)
	for i in 16:
		box(back+Vector3(-3.+.4*i,2.97,1.15),Vector3(.033,.065,3.34),METAL)
	box(back+Vector3(0,2.6,2.72),Vector3(6.36,.5,.18),tint)
	box(back+Vector3(0,2.58,2.825),Vector3(5.98,.39,.04),DARK)
	wall_label(back+Vector3(0,2.59,2.861),0,header,.008)
	for x in [-2.74,2.74]:
		box(back+Vector3(x,2.6,2.866),Vector3(.135,.135,.04),BRASS)
	# Distinctive striped canopy and a glazed back window.
	for x in [-1.9,-1.0]:
		box(back+Vector3(x,1.65,.17),Vector3(.91,.97,.075),CREAM)
		box(back+Vector3(x,1.65,.226),Vector3(.81,.87,.036),METAL.darkened(.27))
		altered(true,0,back+Vector3(x,1.65,.249),Vector3(.81,.87,.012),Color("#f4bc6e"))
		box(back+Vector3(x,1.65,.27),Vector3(.045,.86,.036),WOOD)
		box(back+Vector3(x,1.65,.27),Vector3(.8,.045,.036),WOOD)
	var coat := tint if index>=0 else BOOK
	var body := resident(ground(-1.92,-.06),"",PackedVector3Array(),coat)
	mark("person",body)
	_resident = body.get_parent()
	_resident.name = "Keeper"
	var details := [[],[],[]]
	world._put(details,0,Vector3(0,1.63,.18),Vector3(.18,.034,.04),Color("#815034"))
	for x in [-.069,.069]:
		world._put(details,0,Vector3(x,1.67,.174),Vector3(.032,.038,.045),DARK)
		world._put(details,0,Vector3(x*1.53,1.18,.168),Vector3(.046,.036,.014),BRASS)
	world._put(details,0,Vector3(0,1.81,.116),Vector3(.44,.037,.35),coat.darkened(.3))
	match index:
		0,2,4:
			world._put(details,2,Vector3(0,1.74,-.162),Vector3(.39,.46,.24),coat.darkened(.48))
			world._put(details,0,Vector3(-.14,1.31,.14),Vector3(.13,.41,.13),BRASS)
		1,3,5:
			world._put(details,0,Vector3(0,1.52,.149),Vector3(.236,.137,.086),Color("#704e40"))
			for x in [-.182,.182]:
				world._put(details,2,Vector3(x,1.65,0),Vector3(.12,.22,.21),DARK)
		_:
			world._put(details,0,Vector3(0,1.84,.01),Vector3(.42,.12,.41),CREAM)
	world._display(_resident,details)
	if index>=0: _desks()

func _desks() -> void:
	var supply := ground(-.38,-.7)
	object("supply",supply+Vector3.UP*.54,Vector3(1.03,1.08,.85))
	box(supply+Vector3.UP*.5,Vector3(1.03,1.,.85),WOOD)
	box(supply+Vector3.UP*1.05,Vector3(1.09,.11,.91),METAL)
	for x in [-.38,.38]:
		box(supply+Vector3(x,.52,.436),Vector3(.067,1.03,.026),DARK)
	box(supply+Vector3(0,.71,.44),Vector3(.65,.215,.03),DARK)
	wall_label(supply+Vector3(0,.71,.47),0,tr("ЗАПАС"),.004)
	piece(2,supply+Vector3(0,1.15,0),Vector3(.27,.16,.28),BRASS)
	for i in 3: box(supply+Vector3(.29,1.1+i*.047,0),Vector3(.22,.04,.43),METAL.lightened(.09*i))
	var desk := ground(1.54,-.54)
	object("book",desk+Vector3.UP*.54,Vector3(1.6,1.08,.85))
	for x in [-.7,.7]:
		for z in [-.35,.35]: box(desk+Vector3(x,.45,z),Vector3(.09,.98,.09),WOOD)
	box(desk+Vector3.UP*.96,Vector3(1.64,.11,.87),WOOD)
	box(desk+Vector3(0,.82,.39),Vector3(1.4,.225,.082),BOOK)
	wall_label(desk+Vector3(0,.82,.443),0,tr("КНИГА ПУТНИКОВ"),.0038)
	box(desk+Vector3.UP*1.045,Vector3(.73,.057,.52),BOOK)
	for side in [-1,1]:
		box(desk+Vector3(side*.17,1.085,0),Vector3(.31,.038,.46),PAPER)
		for i in 5: box(desk+Vector3(side*.17,1.11,-.14+i*.047),Vector3(.23,.008,.009),METAL)
	drum(desk+Vector3(.56,1.11,.04),.069,.042,.17,ROOF)
	piece(2,desk+Vector3(.56,1.217,.04),Vector3(.125,.11,.125),ROOF)

func _mast() -> void:
	var p := ground(-3.75,2.25)
	object("lamp",p+Vector3.UP*.94,Vector3(.96,1.9,.95))
	drum(p+Vector3.UP*.28,.56,.47,.72,METAL,8)
	drum(p+Vector3.UP*5.22,.21,.115,9.52,DARK,8)
	for y in [2.,4.,6.,8.]:
		drum(p+Vector3.UP*y,.205,.191,.58,tint,8)
	for x in [-.26,.26]:
		box(p+Vector3(x,5.46,0),Vector3(.045,8.48,.05),METAL)
	for i in 22: box(p+Vector3(0,1.76+i*.36,.08),Vector3(.59,.04,.041),METAL)
	box(p+Vector3(0,1.225,.17),Vector3(.86,1.13,.53),tint)
	box(p+Vector3(0,1.232,.451),Vector3(.71,.95,.044),DARK)
	wall_label(p+Vector3(0,1.54,.488),0,tr("РЕЛЕ"),.0055)
	for x in [-.15,.15]: piece(2,p+Vector3(x,1.25,.515),Vector3(.17,.17,.086),BRASS)
	box(p+Vector3(0,.951,.524),Vector3(.46,.104,.115),ROOF)
	box(p+Vector3(0,3.1,.244),Vector3(1.03,.58,.21),DARK)
	wall_label(p+Vector3(0,3.105,.366),0,"0%d"%(index+1),.012)
	drum(p+Vector3.UP*9.73,.26,.7,.62,METAL,8)
	drum(p+Vector3.UP*10.08,.77,.77,.14,DARK,8)
	glow(p+Vector3.UP*10.74,.458,1.2,tint)
	for i in 6:
		var theta := TAU*i/6
		box(p+Vector3(.53*sin(theta),10.75,.53*cos(theta)),Vector3(.052,1.25,.052),DARK)
	drum(p+Vector3.UP*11.54,.82,.05,.52,tint,8)
	piece(2,p+Vector3.UP*11.93,Vector3.ONE*.28,BRASS)
	# White pickets mark the footpath between the shoulder and the rig.
	for i in 3:
		var foot := ground(-3.34,4.35+i*1.67)
		box(foot+Vector3.UP*.4,Vector3(.13,.82,.13),PAPER)
		box(foot+Vector3.UP*.682,Vector3(.14,.125,.14),tint)

func _mail_drop() -> void:
	var p := ground(0,1.5)
	object("depot",p+Vector3.UP*.92,Vector3(1.04,1.86,.8))
	for x in [-.34,.34]: box(p+Vector3(x,.68,0),Vector3(.12,1.4,.12),WOOD)
	box(p+Vector3.UP*1.44,Vector3(1.02,.85,.77),BOOK)
	box(p+Vector3.UP*1.94,Vector3(1.22,.135,.95),DARK)
	box(p+Vector3(0,1.49,.4),Vector3(.77,.066,.044),DARK)
	wall_label(p+Vector3(0,1.29,.403),0,tr("ПОЧТА"),.005)
	altered(false,0,p+Vector3(0,1.55,.47),Vector3(.53,.19,.055),PAPER)
	altered(false,2,p+Vector3(0,1.55,.504),Vector3(.112,.112,.033),ROOF)

func _furnish() -> void:
	finish()
	world._display(change,_changes)
	world._display(pending,_pending)
	_changes.clear()
	_pending.clear()
	var mesh := PrismMesh.new()
	mesh.size = Vector3(.21,.18,.09)
	_pin.mesh = mesh
	_pin.rotation.z = PI
	var material := StandardMaterial3D.new()
	material.albedo_color = BRASS
	material.emission_enabled = true
	material.emission = Color("#ffb632")
	material.emission_energy_multiplier = 2.
	_pin.material_override = material
	_pin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pin.hide()
	sync_state()

func _active(s: Dictionary) -> String:
	if index>=0:
		if s.pages.size()!=index: return ""
		match s.phase:
			"meet","answer","thanks": return "person"
			"repair": return "lamp"
			"work": return "work"
			"book": return "book"
	elif number==North.Book.BEACON:
		match s.phase:
			"deliver": return "person"
			"sealed": return "case"
			"beacon": return "wheel"
	elif not s.parcels.has(str(number)): return "depot"
	return ""

func sync_state() -> void:
	var state: Dictionary = world.trip.north
	if state.is_empty(): return
	_last_phase = state.phase
	_last_ending = state.ending
	_last_pages = state.pages.size()
	_last_bags = state.parcels.size()
	var role := _active(state)
	var done := false
	if index>=0:
		done = (index<state.pages.size() and state.pages[index].choice=="help") or (index==state.pages.size() and (state.phase=="thanks" or state.answer=="help"))
		lit.visible = index<North.lit_count(state)
	elif number==North.Book.BEACON:
		done = state.phase in ["beacon","after"]
		lit.visible = state.ending in ["keeper","relay"]
		Tower.sync(self,state)
	else: done = state.parcels.has(str(number))
	change.visible = done
	pending.visible = not done and (number!=North.Book.BEACON or state.phase=="sealed")
	_pin.visible = _objects.has(role)
	if _pin.visible:
		var target: Node3D = _objects[role]
		var point := target.position
		var node := target.get_parent()
		while node!=self:
			point = node.transform*point
			node = node.get_parent()
		_pin.position = point+Vector3.UP*(1.18 if role=="person" else .85)

func _process(delta: float) -> void:
	var state: Dictionary = world.trip.north
	if state.is_empty(): return
	if _last_phase!=state.phase or _last_ending!=state.ending or _last_pages!=state.pages.size() or _last_bags!=state.parcels.size():
		sync_state()
	if number==North.Book.BEACON and lit.visible and is_instance_valid(_detail):
		_detail.visible = world.sun.basis.z.y<.10
		_elapsed += delta
		_detail.rotation.y = fmod(_elapsed*.51,TAU)
