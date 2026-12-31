extends Node3D
## The town frame shares the old filling station's surveyed road frontage.
const Site := preload("res://scripts/station/stop_site.gd")
const CREAM := Site.CREAM
const WOOD := Site.WOOD
const METAL := Site.METAL
const RED := Site.ROOF
const BLUE := Color("#506e7e")
const GREEN := Color("#73836a")
const PALE := Color("#d1b582")
const BUILDINGS := {
	"home":["Дом родственника", Vector2(43,16), 0.0, 0],
	"post":["Почта", Vector2(23,24), -90.0, 2],
	"shop":["Магазин", Vector2(42,2), 0.0, 1],
	"workshop":["Мастерская", Vector2(28,-1), 90.0, 1],
	"station":["Станция", Vector2(53,-6), 90.0, 2],
	"vera_home":["Дом Веры", Vector2(34,30), -90.0, 0],
	"makar_home":["Дом Макара", Vector2(27,-14), 90.0, 0],
	"nina_home":["Дом Нины", Vector2(54,16), 0.0, 0],
	"bakery":["Пекарня", Vector2(40,-13), 90.0, 1],
	"depot":["Пакгауз", Vector2(54,-17), 90.0, 2],
	"bath":["Баня", Vector2(54,30), -90.0, 0],
	"laundry":["Прачечная", Vector2(19,35), -90.0, 1],
}
const Schedule := preload("res://scripts/prival/prival_schedule.gd")
const PLACES := Schedule.PLACES
const SHIFTS := Schedule.SHIFTS
const POSTS := {
	"post":Vector2(24,18.3), "station":Vector2(51,-0.5), "square":Vector2(32,13),
	"vera_home":Vector2(34,24.5), "workshop":Vector2(26.5,4.2),
	"gas":Vector2(17,7.4), "shop":Vector2(36.8,2), "makar_home":Vector2(27,-8.6),
	"nina_home":Vector2(49,16),
	"counter":Vector2(37.6,4.6), "platform":Vector2(54.6,-1.2), "bench":Vector2(57,0),
	"bakery":Vector2(39,-7.7), "bakery_door":Vector2(42,-7.5), "depot":Vector2(48.5,-16),
	"bath":Vector2(54,24.5), "laundry":Vector2(19,29.3), "garden":Vector2(38,22),
	"yard":Vector2(28,14), "bell":Vector2(34,12), "stall":Vector2(34,9),
	"delivery":Vector2(22,17.5), "track":Vector2(46,-8.5), "lamp":Vector2(22,7),
}
const NAMES := Schedule.NAMES
const PARKING := Vector2(15,16)
const SQUARE := Vector2(31,13)
const ENTRY := Vector2(7,26)

class TownTarget extends "res://scripts/station/interaction_target.gd":
	var town_id := ""
	var title := ""
	var verb := "Осмотреть"
	func interaction_title(_ctx: Dictionary) -> String:
		return tr(title)
	func interaction_prompt(_ctx: Dictionary = {}) -> String:
		return tr(title) + " · " + tr(verb)
	func get_actions(_ctx: Dictionary = {}) -> Array:
		var prefix := "sleep/" if town_id in ["tent","bed"] else "prival/"
		return [{"id":prefix+town_id,"label":tr(verb),"icon":"◇"}]

var world
var journey
var actors := {}
var targets := {}
var landmarks := {}
var buildings := {}
var current_period := -1
var current_day := -1
var moving := false
var background: Array[Node3D] = []
var sign_panel: StaticBody3D
var sign_lamps: MeshInstance3D
var sign_light: OmniLight3D
var _drawer: Node3D
var _pass_labels: Array[Label3D] = []
var _last_report := -1
var builder
var footpaths := preload("res://scripts/prival/footpaths.gd").new()
var post_heights := {}
var path_heights := {}

func setup(generator, trip, _car) -> void:
	world = generator
	journey = trip
	transform = world.station_transform(0)
	builder = Site.create(world,self,Vector3.ZERO)
	_paving()
	for id in BUILDINGS:
		_build_house(id)
	landmarks["gas"] = point(Vector2(16,0))
	landmarks["square"] = point(SQUARE)
	landmarks["parking"] = point(PARKING)
	landmarks["entry"] = point(ENTRY)
	_fixtures()
	_people()
	builder.finish()
	update_hour(journey.hour)

func local_ground(xz: Vector2) -> Vector3:
	var p := global_transform*Vector3(xz.x,0,xz.y)
	return Vector3(xz.x,world.ground_height(p.x,p.z)-global_position.y,xz.y)

func point(xz: Vector2) -> Vector3:
	return to_global(local_ground(xz))

func _build_house(id: String) -> void:
	var data: Array = BUILDINGS[id]
	var at := local_ground(data[1])
	var site = Site.create(world,self,at)
	site.name = id
	site.rotation.y = deg_to_rad(data[2])
	buildings[id] = site
	landmarks[id] = to_global(at)
	var style: int = data[3]
	var roof: Color = [RED, GREEN, BLUE][style]
	site.plan = {"building":style,"roof":roof}
	if id == "home":
		site.room(Vector3.ZERO,"Дом семьи")
		# Use the built bunk and stove. Extend their clickable face a centimetre
		# past the existing solid faces so one direct ray selects either object.
		_object(site,Vector3(-0.15,0.64,-2.83),Vector3(1.09,0.2,1.98),"bed","Кровать в доме","Оценить место для сна")
		_object(site,Vector3(1.7,0.54,-2.63),Vector3(0.82,0.96,0.13),"stove","Домашняя печь","Осмотреть печь")
	else:
		_shell(site,id,data[0],style,roof)
	site.finish()

func _fitted_floor(site: Node3D) -> void:
	# The outer homes lie on the hillside. Follow the actual walk surface at
	# their thresholds so boots never disappear through a level visual slab.
	var surf := SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	surf.set_material(world.shapes[0].material)
	var points := PackedVector3Array()
	for x in 5:
		for z in 5:
			var p := Vector3(x*1.6-3.2,0,z*1.8-3.6)
			var absolute := site.to_global(p)
			p.y = world.ground_height(absolute.x,absolute.z) - site.global_position.y + 0.016
			points.append(p)
	for x in 4:
		for z in 4:
			for corner in [0,5,6,0,6,1]:
				surf.set_color(WOOD)
				surf.add_vertex(points[x*5+z+corner])
	surf.generate_normals()
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = surf.commit()
	site.add_child(floor_mesh)

func _shell(site, id: String, title: String, style: int, roof: Color) -> void:
	var siding: Color = PALE if style == 0 else (GREEN.lightened(0.19) if style==1 else BLUE.lightened(0.25))
	# Walls are separate solids. The full-height doorway faces the square.
	for z in [-3.6,3.6]:
		site.box(Vector3(0,0.9,z),Vector3(6.6,3.8,0.2),siding,true)
	site.box(Vector3(3.2,0.9,0),Vector3(0.2,3.8,7.2),siding,true)
	site.box(Vector3(-3.2,0.9,-3.0),Vector3(0.2,3.8,1.2),siding,true)
	site.box(Vector3(-3.2,0.9,1.4),Vector3(0.2,3.8,4.4),siding,true)
	site.box(Vector3(-3.2,2.64,-1.62),Vector3(0.2,0.32,1.6),WOOD,true)
	_fitted_floor(site)
	for z in [0.2,2.6]:
		site.box(Vector3(-3.314,1.56,z),Vector3(0.07,1.22,1.56),CREAM)
		site.box(Vector3(-3.36,1.55,z),Vector3(0.05,1.03,1.32),BLUE.darkened(0.3))
		site.box(Vector3(-3.397,1.55,z),Vector3(0.035,1.03,0.055),CREAM)
	if style == 0:
		for side in [-1,1]:
			world._put(site.batches,0,Vector3(side*1.72,3.26,0),Vector3(3.66,0.24,7.9),roof,0,-0.22*side)
		site.box(Vector3(1.55,3.6,1.9),Vector3(0.5,1.35,0.53),RED.darkened(0.17))
	elif style == 1:
		world._put(site.batches,0,Vector3(0,3.08,0),Vector3(7.5,0.26,7.9),roof,0,0.08)
		site.box(Vector3(-3.9,2.69,0),Vector3(1.65,0.16,7.7),roof)
	else:
		site.box(Vector3(0,2.95,0),Vector3(7.8,0.35,8.0),roof)
		site.box(Vector3(0.65,3.39,0),Vector3(2.5,0.65,4.1),CREAM)
		site.box(Vector3(0.65,3.78,0),Vector3(2.85,0.17,4.45),roof)
	site.box(Vector3(-3.35,2.53,1.35),Vector3(0.13,0.45,3.85),METAL.darkened(0.3))
	site.wall_label(Vector3(-3.422,2.54,1.35),-PI/2,tr(title).to_upper(),0.0058)
	if id == "workshop":
		site.box(Vector3(-2,0.87,1.5),Vector3(1.8,0.17,1.2),WOOD,true)
		site.pickup(Vector3(-2,1.12,1.5),"scrap","prival:workshop")
	if id == "post":
		for row in 2:
			for col in 4:
				site.box(Vector3(2.9,1.1+row*0.52,-2.0+col*1.02),Vector3(0.46,0.46,0.94),WOOD,true)
	if id == "station":
		for z in [-2.4,1.5]:
			site.box(Vector3(-3.95,0.44,z),Vector3(0.6,0.24,1.35),WOOD,true)

func _object(parent: Node3D, at: Vector3, size: Vector3, id: String, title: String, verb: String):
	var body: StaticBody3D = world._block(parent,at,size)
	return _bind(body,id,title,verb)

func _bind(body: StaticBody3D, id: String, title: String, verb: String):
	var old := body.get_node_or_null("InteractionTarget")
	if old: old.free()
	var component := TownTarget.new()
	component.name = "InteractionTarget"
	component.kind = "stove" if id == "stove" else "prival"
	component.town_id = id
	component.title = title
	component.verb = verb
	body.add_child(component)
	targets[id] = component
	return component

func _board(id: String, title: String, verb: String, xz: Vector2, width := 1.4):
	var p := local_ground(xz)
	builder.box(p+Vector3.UP*0.7,Vector3(0.14,1.4,0.14),WOOD,true)
	builder.box(p+Vector3.UP*1.55,Vector3(width,0.72,0.18),METAL)
	for side in [-1,1]:
		builder.wall_label(p+Vector3(0,1.55,side*0.098),0. if side==1 else PI,title,0.0038)
	return _object(builder,p+Vector3.UP*1.55,Vector3(width,0.72,0.2),id,title,verb)

func _family_box() -> void:
	var base := local_ground(Vector2(38.1,13))
	builder.box(base+Vector3.UP*.73,Vector3(.158,1.46,.158),WOOD,true)
	var unit = Site.create(world,builder,base+Vector3.UP*1.55)
	# Face the path from the square. The drawer, lettering and collider
	# share one transform, including on the approach from the family door.
	unit.rotation.y = -PI/2
	_object(unit,Vector3.ZERO,Vector3(1.16,.727,.393),"home","Дом семьи","Прочитать письмо")
	unit.box(Vector3.ZERO,Vector3(1.15,.72,.39),BLUE)
	unit.box(Vector3.UP*.39,Vector3(1.27,.087,.52),METAL.darkened(.44))
	for side in [-1,1]:
		unit.box(Vector3(0,.204,.2*side),Vector3(.83,.045,.02),METAL.darkened(.62))
		unit.wall_label(Vector3(0,.044,.206*side),0. if side==1 else PI,"Дом семьи",.0036)
		unit.box(Vector3(.422,-.031,.204*side),Vector3(.082,.097,.022),PALE)
		unit.box(Vector3(.422,-.039,.219*side),Vector3(.022,.048,.014),METAL.darkened(.68))
	unit.finish()
	_drawer = Node3D.new()
	_drawer.name = "KeyDrawer"
	_drawer.position = Vector3(0,-.213,0)
	unit.add_child(_drawer)
	var tray := [[],[],[]]
	world._put(tray,0,Vector3.DOWN*.056,Vector3(.97,.035,.418),WOOD)
	for side in [-1,1]:
		world._put(tray,0,Vector3(0,0,.191*side),Vector3(.97,.147,.036),WOOD)
		world._put(tray,0,Vector3(.468*side,0,0),Vector3(.034,.147,.361),WOOD)
		world._put(tray,0,Vector3(0,0,.219*side),Vector3(.258,.055,.039),PALE)
	world._put(tray,0,Vector3(-.097,-.022,.028),Vector3(.461,.036,.218),CREAM,.08)
	world._put(tray,2,Vector3(-.112,.005,.075),Vector3(.092,.036,.084),RED)
	world._display(_drawer,tray)
	# Dried leaves blown against the base of the letter box.
	for i in 16:
		var offset := Vector2.from_angle(i*2.39)*(.41+.074*(i%7))
		var leaf := local_ground(Vector2(38.1,13)+offset)
		world._put(builder.batches,2,leaf+Vector3.UP*.014,Vector3(.079,.014,.139),[PALE,RED,WOOD][i%3],i*.8)

func _pass_board() -> void:
	var top := local_ground(Vector2(30,18))+Vector3.UP*2.121
	builder.box(top,Vector3(2.31,.418,.191),METAL.darkened(.42))
	for side in [-1,1]:
		var label := Label3D.new()
		label.position = top+Vector3(0,0,.102*side)
		label.rotation.y = 0. if side==1 else PI
		label.font_size = 34
		label.pixel_size = .00495
		label.outline_size = 0
		builder.add_child(label)
		_pass_labels.append(label)

func _refresh_board(day: int,hour: float) -> void:
	var minute := day*1440.+hour*60.
	var quarter := floori(minute/15.)
	if quarter==_last_report: return
	_last_report = quarter
	var sample: Dictionary = journey.PrivalAct.pass_weather_at(journey,minute)
	var snow: bool = sample.snowfall>0 or sample.forecast_weather in ["Снег","Метель"]
	for label in _pass_labels:
		label.text = tr("ПЕРЕВАЛ  %+.0f °C")%sample.temperature_c + (tr("   СНЕГ") if snow else "")
		label.modulate = Color("#ffc985") if sample.temperature_c<2. or snow else CREAM

func _station_track() -> void:
	# A short freight siding links the platform to the goods shed to the east.
	for x in range(47,77):
		var tie := local_ground(Vector2(x,-11.2))
		builder.box(tie+Vector3.UP*0.075,Vector3(0.19,0.14,2.1),WOOD.darkened(0.23))
		for z in [-0.67,0.67]:
			builder.box(tie+Vector3(0,0.19,z),Vector3(1.02,0.12,0.08),METAL)
	var buffer := local_ground(Vector2(46.4,-11.2))
	builder.box(buffer+Vector3.UP*0.58,Vector3(0.21,0.3,1.87),RED,true)

func _fixtures() -> void:
	_station_track()
	# The beacon is deliberately dark. Its aerial and service generator share
	# the yard of the original station, beside the parcel.
	var mast := local_ground(Vector2(19.8,-3.9))
	for side in [-1,1]:
		world._put(builder.batches,0,mast+Vector3(side*0.3,3.8,0),Vector3(0.12,7.6,0.12),METAL,0,side*0.045)
	for j in 7:
		builder.box(mast+Vector3.UP*(0.66+j),Vector3(0.57-j*0.045,0.085,0.095),CREAM)
	builder.box(mast+Vector3.UP*7.68,Vector3(0.39,0.34,0.36),RED.darkened(0.25))
	builder.box(mast+Vector3.UP*7.91,Vector3(3.2,0.07,0.08),METAL)
	for x in [-1,0,1]:
		builder.box(mast+Vector3(x,7.95,0),Vector3(0.052,0.06,1.28+0.12*x),METAL)
	_family_box()
	_board("post","Приём писем","Проверить почту",Vector2(20.3,18.8))
	_board("square","Площадь Привала","Посмотреть расписание",Vector2(30,18))
	_pass_board()
	var footing := local_ground(Vector2(13.5,6.1))
	builder.box(footing+Vector3.UP*0.72,Vector3(0.16,1.44,0.17),WOOD,true)
	sign_panel = _object(builder,footing+Vector3.UP*1.55,Vector3(2.35,0.74,0.19),
		"sign","Вывеска АЗС","Осмотреть вывеску").get_parent()
	var enamel = Site.create(world,sign_panel,Vector3.ZERO)
	enamel.box(Vector3.ZERO,Vector3(2.35,0.74,0.19),METAL)
	for side in [-1,1]:
		enamel.wall_label(Vector3(0,0,side*0.104),0.0 if side==1 else PI,"АЗС · ПРИВАЛ",0.0075)
	enamel.finish()
	sign_lamps = MeshInstance3D.new()
	var strip := BoxMesh.new()
	strip.size = Vector3(2.28,0.07,0.22)
	var lit := StandardMaterial3D.new()
	lit.albedo_color = Color("#ffeeab")
	lit.emission_enabled = true
	lit.emission = Color("#ffcf83")
	lit.emission_energy_multiplier = 1.65
	strip.material = lit
	sign_lamps.mesh = strip
	sign_lamps.position.y = 0.37
	sign_panel.add_child(sign_lamps)
	sign_light = OmniLight3D.new()
	sign_light.position = Vector3(0,0.3,0.5)
	sign_light.light_color = Color("#ffce88")
	sign_light.omni_range = 4
	sign_light.light_energy = 0.8
	sign_panel.add_child(sign_light)
	var gas := local_ground(Vector2(19,5.9))
	builder.box(gas+Vector3.UP*0.46,Vector3(1.12,0.92,0.71),GREEN)
	for x in [-0.39,0.39]:
		builder.box(gas+Vector3(x,0.96,0),Vector3(0.07,0.1,0.72),METAL)
	_object(builder,gas+Vector3.UP*0.47,Vector3(1.12,0.94,0.71),"gas","Бензогенератор АЗС","Проверить генератор")
	var work := local_ground(Vector2(31.3,4.8))
	builder.box(work+Vector3.UP*0.48,Vector3(1.26,0.96,0.64),RED)
	builder.box(work+Vector3.UP*0.99,Vector3(1.28,0.09,0.66),WOOD)
	_object(builder,work+Vector3.UP*0.52,Vector3(1.28,1.04,0.66),"workshop","Шкаф механика","Открыть шкаф")
	var crate_at := local_ground(Vector2(20.15,1.35))
	var crate = _object(builder,crate_at+Vector3.UP*0.44,Vector3(1.14,0.88,0.72),"crate","Запечатанный ящик","Осмотреть ящик").get_parent()
	var parts := [[],[],[]]
	world._put(parts,0,Vector3.ZERO,Vector3(1.14,0.88,0.72),WOOD)
	for x in [-0.38,0.38]:
		world._put(parts,0,Vector3(x,0.005,0),Vector3(0.08,0.89,0.74),METAL)
	world._put(parts,0,Vector3(0,0.03,0.369),Vector3(0.61,0.43,0.022),CREAM)
	world._display(crate,parts)
	var address := Label3D.new()
	address.text = tr("Хранителю\nСеверного Фонаря")
	address.font_size = 24
	address.pixel_size = 0.0025
	address.position = Vector3(0,0.03,0.382)
	address.modulate = METAL.darkened(0.5)
	address.outline_size = 0
	crate.add_child(address)
	var tent := local_ground(Vector2(45.5,26))
	world._put(builder.batches,1,tent+Vector3.UP*1.0,Vector3(3.5,2.0,3.3),RED)
	world._block(builder,tent+Vector3.UP*0.83,Vector3(1.5,1.66,1.45))
	builder.box(tent+Vector3(0,0.12,1.52),Vector3(0.83,0.2,1.3),BLUE)
	_object(builder,tent+Vector3(0,0.15,1.52),Vector3(0.86,0.3,1.36),"tent","Спальник у палатки","Оценить место для сна")
	var pet_at := local_ground(Vector2(40.2,22))
	var cat = _object(builder,pet_at+Vector3.UP*0.29,Vector3(0.54,0.58,0.73),"pet","Кот у калитки","Познакомиться").get_parent()
	var fur := [[],[],[]]
	var black := Color("#34313b")
	world._put(fur,2,Vector3(0,0.02,0),Vector3(0.32,0.36,0.57),black)
	world._put(fur,2,Vector3(0,0.19,0.24),Vector3(0.32,0.29,0.31),black)
	world._put(fur,0,Vector3(0.12,0.2,-0.28),Vector3(0.072,0.5,0.087),black,0,-0.2)
	for side in [-1,1]:
		world._put(fur,1,Vector3(side*0.11,0.33,0.22),Vector3(0.12,0.16,0.13),black)
		world._put(fur,2,Vector3(side*0.07,0.20,0.365),Vector3(0.05,0.055,0.046),Color("#efd473"))
		for z in [-0.18,0.17]:
			world._put(fur,0,Vector3(side*0.1,-0.16,z),Vector3(0.09,0.26,0.09),black)
	world._display(cat,fur)

func _person(id: String, title: String, place: Vector2, coat: Color) -> Node3D:
	var body: StaticBody3D = builder.resident(local_ground(place),"",PackedVector3Array(),coat)
	var actor := body.get_parent() as Node3D
	actor.name = id
	actor.use_navigation()
	_bind(body,id,title,"Поговорить")
	return actor

func _people() -> void:
	footpaths.build(BUILDINGS)
	add_child(footpaths)
	for post: String in POSTS: post_heights[post] = local_ground(POSTS[post])
	var coats := {"vera":RED,"makar":GREEN,"nina":BLUE,"shop":PALE,"station":BLUE,"baker":CREAM,"porter":WOOD,"washer":RED.lightened(0.2),"watch":METAL}
	for id: String in SHIFTS:
		actors[id] = _person(id,NAMES[id],POSTS[SHIFTS[id][0]],coats[id])
	for route: Array in [[Vector2(23,11),Vector2(28,11),Vector2(28,15),Vector2(23,15)],
			[Vector2(42,8),Vector2(48,8),Vector2(48,6),Vector2(42,6)]]:
		var start := local_ground(route[0])
		var walk := PackedVector3Array()
		for i in range(1,route.size()): walk.append(local_ground(route[i])-start)
		var body: StaticBody3D = builder.resident(start,"",walk,GREEN if background.is_empty() else PALE)
		body.collision_layer = 0
		var actor = body.get_parent()
		actor.site_world = world
		actor.use_navigation()
		background.append(actor)

func update_hour(hour: float) -> void:
	var period := Schedule.period(hour)
	var day: int = journey.game_day()
	_refresh_board(day,hour)
	var walking := fposmod(hour-5,6)>6-Schedule.WALK_HOURS
	if moving or walking or period!=current_period or day!=current_day:
		current_period = period
		current_day = day
		moving = walking
		_update_people(hour,day)
	for actor in background:
		var active := period!=3
		if actor.visible==active: continue
		actor.visible = active
		actor.set_physics_process(active)
	var act = journey.prival_act
	if act is Dictionary:
		_drawer.position.z = .29 if act.get("cache",false) else 0.
		targets.home.verb = "Прочитать письмо"
		if act.get("home",false):
			targets.home.verb = "Открыть тайник" if act.get("key",false) and not act.get("cache",false) else "Осмотреть ящик"
		_set_present("crate",not act.get("cargo",false) and not act.get("delivered",false))
		var repaired: bool = act.get("sign",0)==4
		if sign_lamps.visible!=repaired:
			sign_lamps.visible = repaired
			sign_light.visible = repaired
			sign_panel.rotation.z = 0.0 if repaired else deg_to_rad(-11.0)
	_set_present("pet",journey.pet.is_empty())

func _update_people(hour: float,day: int) -> void:
	for id: String in actors:
		var itinerary := Schedule.itinerary(id,hour,day)
		var destination: Vector3 = post_heights[itinerary[0]]
		if itinerary[2]>0:
			var point: Vector2 = footpaths.between(POSTS[itinerary[0]],POSTS[itinerary[1]],itinerary[2])
			var cell := Vector2i((point*4).round())
			if not path_heights.has(cell): path_heights[cell] = local_ground(point).y
			destination = Vector3(point.x,path_heights[cell],point.y)
		var actor = actors[id]
		if not actor.assigned: actor.rotation.y = atan2(SQUARE.x-destination.x,SQUARE.y-destination.z)
		actor.follow_schedule(destination,not is_equal_approx(hour,journey.hour))

func _set_present(id: String, present: bool) -> void:
	var body: StaticBody3D = targets[id].get_parent()
	if body.visible == present: return
	body.visible = present
	body.collision_layer = 2 if present else 0

func schedule_text(hour: float) -> String:
	return Schedule.current_text(hour,journey.game_day())

func _paving() -> void:
	# Drape the forecourt and paths over the same sampled ground used by feet.
	var surf := SurfaceTool.new()
	surf.begin(Mesh.PRIMITIVE_TRIANGLES)
	surf.set_material(world.shapes[0].material)
	var gravel := Color("#aa947a")
	for span: Array in [[ENTRY,PARKING,2.25],[Vector2(15,19),Vector2(15,10.5),2.4],
			[Vector2(16,13),Vector2(38.9,13),1.25],[Vector2(30,4.4),Vector2(30,22),1.6],
			[Vector2(29,12.5),Vector2(34,12.5),4.4],
			[Vector2(19.2,18.8),Vector2(35,21.5),1.0],[Vector2(17,8),Vector2(32,4.7),1.15],
			[Vector2(32,5),Vector2(55,0),0.95],[Vector2(38,13),Vector2(38,5),1.0],
			[Vector2(35,21),Vector2(47,24),1.0]]:
		_strip(surf,span[0],span[1],span[2],gravel)
	for x in [-1.57,1.57]:
		_strip(surf,Vector2(15+x,13.4),Vector2(15+x,18.6),0.065,CREAM,0.066)
	surf.generate_normals()
	var paving := MeshInstance3D.new()
	paving.mesh = surf.commit()
	add_child(paving)

func _strip(surf: SurfaceTool, start: Vector2, end: Vector2, width: float, color: Color, lift := 0.038) -> void:
	var right := (end-start).normalized().orthogonal()*width
	var count := maxi(1,ceili(start.distance_to(end)/1.5))
	for i in count:
		var a := start.lerp(end,float(i)/count)
		var b := start.lerp(end,float(i+1)/count)
		var corners := [local_ground(a-right),local_ground(a+right),local_ground(b+right),local_ground(b-right)]
		for face: Array in [[0,1,2],[0,2,3]]:
			if (corners[face[2]]-corners[face[0]]).cross(corners[face[1]]-corners[face[0]]).y < 0: face.reverse()
			for index: int in face:
				surf.set_color(color)
				surf.add_vertex(corners[index]+Vector3.UP*lift)





