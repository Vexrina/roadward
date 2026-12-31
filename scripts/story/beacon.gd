extends RefCounted

const North := preload("res://scripts/story/northern_route.gd")
const Shaft := preload("res://scripts/story/lens_beam.gdshader")

static func build(site) -> void:
	var p: Vector3 = site.ground(0,-5.22)
	site.world._block(site,p+Vector3.UP*2.52,Vector3(4.5,5.7,4.5))
	var coral := Color("#af4434")
	site.drum(p+Vector3.UP*.15,2.96,2.83,1.66,site.DARK)
	# Tapered bands share their exact seam radii.
	var radii := [2.78,2.53,2.31,2.04,1.84,1.65]
	for i in 5:
		site.drum(p+Vector3.UP*(2.5+i*3.1),radii[i],radii[i+1],3.1,site.CREAM if i%2==0 else coral)
		var radius: float = (radii[i]+radii[i+1])*.5
		for j in 4:
			var angle := PI*.5*j+.22
			var window := p+Vector3(sin(angle)*radius,2.54+i*3.1,cos(angle)*radius)
			site.piece(0,window,Vector3(.58,.972,.326),site.DARK,angle)
			site.piece(0,window+Vector3(sin(angle)*.185,0,cos(angle)*.185),Vector3(.38,.724,.045),site.METAL,angle)
			if i in [1,3]:
				var light := site.drum(window+Vector3(sin(angle)*.21,0,cos(angle)*.21),.08,.08,.56,site.BRASS,6,site.lit) as MeshInstance3D
				light.scale.x = 1.9
				light.rotation.y = angle
			site.piece(0,window+Vector3(0,-.52,0),Vector3(.682,.095,.43),site.METAL,angle)
	site.drum(p+Vector3.UP*16.59,1.64,2.42,.51,site.DARK)
	site.drum(p+Vector3.UP*16.89,2.52,2.52,.184,site.METAL)
	site.drum(p+Vector3.UP*17.27,1.51,1.43,.694,coral)
	for i in 16:
		var theta := TAU*i/16
		var place := p+Vector3(2.33*sin(theta),17.44,2.33*cos(theta))
		site.piece(0,place,Vector3(.072,1.04,.073),site.DARK,theta)
		for y in [.017,.499]: site.piece(0,place+Vector3(0,y,0),Vector3(.967,.083,.073),site.DARK,theta)
	for i in 8:
		var theta := TAU*i/8
		site.piece(0,p+Vector3(1.39*sin(theta),18.74,1.39*cos(theta)),Vector3(.121,2.5,.12),site.DARK,theta)
	site.glow(p+Vector3.UP*18.78,.78,2.26,Color("#ffe09a"))
	site.drum(p+Vector3.UP*20.,1.62,1.66,.25,site.DARK)
	site.drum(p+Vector3.UP*20.78,1.99,.209,1.51,coral)
	site.drum(p+Vector3.UP*22.05,.074,.047,1.22,site.DARK,8)
	site.piece(2,p+Vector3.UP*22.75,Vector3.ONE*.38,site.BRASS)
	var pivot := Node3D.new()
	pivot.position = p+Vector3.UP*18.78
	site.lit.add_child(pivot)
	site._detail = pivot
	var shaft := CylinderMesh.new()
	shaft.top_radius = .61
	shaft.bottom_radius = 10.1
	shaft.cap_top = false
	shaft.cap_bottom = false
	shaft.height = 72.
	shaft.radial_segments = 24
	shaft.rings = 0
	var mist := ShaderMaterial.new()
	mist.shader = Shaft
	shaft.material = mist
	# A rotating reflector and its actual pool of light move together.
	for side in [-1,1]:
		var beam := SpotLight3D.new()
		beam.light_color = Color("#ffe4aa")
		beam.spot_range = 108.
		beam.spot_angle = 10.5
		beam.spot_attenuation = .39
		beam.light_energy = 7.
		beam.rotation = Vector3(-.25,PI if side>0 else 0.,0.)
		beam.position = Vector3(0,0,1.2*side)
		pivot.add_child(beam)
		var ray := MeshInstance3D.new()
		ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ray.mesh = shaft
		ray.rotation.x = PI/2
		ray.position.z = -36.3
		beam.add_child(ray)
		var hood := site.drum(beam.position,.49,.79,.53,site.BRASS,12,pivot) as MeshInstance3D
		hood.rotation.x = PI/2*side
		var glass := site.drum(beam.position+Vector3(0,0,.29*side),.72,.72,.071,site.PAPER,12,pivot) as MeshInstance3D
		glass.rotation.x = PI/2
		glass.material_override = site.lens.mesh.material
	_stairs(site,p)
	_landing(site)
	_console(site)
	_case(site)

static func _landing(site) -> void:
	# Two coils of thick rope, a red and ivory life ring, the last sacks of
	# mail and two striped bollards mark the keeper's landing.
	var p: Vector3 = site.ground(-3.87,-1.23)
	site.world._block(site,p+Vector3.UP*.43,Vector3(1.37,.93,1.15))
	site.box(p+Vector3.UP*.3,Vector3(1.31,.75,.937),site.WOOD)
	for side in [-.47,.47]:
		site.box(p+Vector3(side,.298,0),Vector3(.104,.768,.967),site.DARK)
	for i in 2:
		var sack := p+Vector3(-.338+.665*i,.861,-.056)
		site.piece(2,sack,Vector3(.764,.544,.836),site.CREAM)
		site.piece(1,sack+Vector3(0,.288,0),Vector3(.283,.224,.258),site.PAPER)
		site.piece(2,sack+Vector3(0,.218,0),Vector3(.237,.093,.239),site.BRASS)
	for i in 16:
		var theta := TAU*i/16
		site.piece(0,p+Vector3(.423*cos(theta),.525+.423*sin(theta),.55),Vector3(.177,.196,.146),site.PAPER if i%4==0 else site.ROOF,0.,theta)
	for side in [-1,1]:
		var bollard: Vector3 = site.ground(4.05*side,2.1)
		site.drum(bollard+Vector3.UP*.328,.198,.162,.93,site.DARK)
		site.drum(bollard+Vector3.UP*.829,.235,.223,.126,site.CREAM)
		site.world._block(site,bollard+Vector3.UP*.387,Vector3(.4,.96,.4))
		for i in 4:
			site.drum(bollard+Vector3.UP*(.121+i*.078),.298-i*.019,.292-i*.019,.067,site.BRASS)

static func _stairs(site,p: Vector3) -> void:
	# The maintenance stair curves behind the wheel, clear of the bench.
	for i in 11:
		site.box(p+Vector3(2.84,.2+i*.18,2.33-i*.32),Vector3(.82,.16,.33),site.WOOD)
	site.box(p+Vector3(2.84,.86,.682),Vector3(.74,1.73,3.54),site.DARK,true)
	for i in 4:
		site.box(p+Vector3(3.21,.648+i*.54,2.33-i*.965),Vector3(.074,1.07,.079),site.METAL)
	site.box(p+Vector3(2.57,3.28,-.85),Vector3(.26,2.28,1.37),site.DARK)
	site.box(p+Vector3(2.74,3.22,-.85),Vector3(.146,2.2,1.158),site.WOOD)

static func _console(site) -> void:
	var desk: Vector3 = site.ground(1.79,-.528)
	site.object("wheel",desk+Vector3.UP*.96,Vector3(1.47,1.91,.854))
	site.box(desk+Vector3.UP*.549,Vector3(1.28,1.05,.835),site.DARK)
	site.box(desk+Vector3.UP*1.168,Vector3(1.393,1.104,.598),site.METAL)
	site.box(desk+Vector3(0,.52,.436),Vector3(1.181,.311,.05),site.WOOD)
	site.wall_label(desk+Vector3(0,.529,.48),0,TranslationServer.translate("ВАХТА"),.0051)
	var center := desk+Vector3(0,1.24,.438)
	for i in 12:
		var theta := TAU*i/12
		site.piece(0,center+Vector3(sin(theta)*.443,cos(theta)*.443,0),Vector3(.264,.082,.08),site.BRASS,0.,-theta)
		if i%2==0: site.piece(0,center+Vector3(sin(theta)*.238,cos(theta)*.238,0),Vector3(.052,.674,.06),site.WOOD,0.,-theta)
	site.piece(2,center,Vector3(.285,.285,.23),site.BRASS)
	var sign := Label3D.new()
	sign.position = desk+Vector3(0,2.033,.042)
	sign.font_size = 32
	sign.pixel_size = .0045
	sign.modulate = site.CREAM
	site._sign = sign
	site.add_child(sign)

static func _case(site) -> void:
	var p: Vector3 = site.ground(-.31,-.524)
	site.object("case",p+Vector3.UP*.58,Vector3(1.48,1.22,.903))
	for x in [-.58,.58]:
		for z in [-.34,.34]: site.box(p+Vector3(x,.41,z),Vector3(.112,.91,.097),site.DARK)
	site.box(p+Vector3.UP*.85,Vector3(1.524,.13,.913),site.WOOD)
	var box := Node3D.new()
	box.name = "SealedBox"
	site.add_child(box)
	site._case_box = box
	var parts := [[],[],[]]
	site.world._put(parts,0,p+Vector3.UP*.91,Vector3(1.227,.079,.709),site.CREAM)
	for side in [-1,1]:
		site.world._put(parts,0,p+Vector3(0,1.053,.328*side),Vector3(1.238,.289,.071),site.WOOD)
		site.world._put(parts,0,p+Vector3(.592*side,1.053,0),Vector3(.062,.289,.621),site.WOOD)
		site.world._put(parts,0,p+Vector3(.424*side,1.058,.371),Vector3(.096,.28,.044),site.BRASS)
		for y in [1.,1.129]:
			site.world._put(parts,2,p+Vector3(.424*side,y,.399),Vector3(.032,.032,.022),site.DARK)
	site.world._display(box,parts)
	site.altered(false,0,p+Vector3.UP*1.25,Vector3(1.25,.126,.754),site.WOOD)
	site.altered(false,0,p+Vector3(0,1.32,0),Vector3(.63,.024,.401),site.PAPER)
	site.altered(false,2,p+Vector3(0,1.196,.407),Vector3(.162,.181,.071),site.ROOF)
	site.altered(true,0,p+Vector3(0,1.564,-.336),Vector3(1.25,.756,.116),site.WOOD)
	site.altered(true,0,p+Vector3(0,1.568,-.271),Vector3(.571,.483,.03),site.PAPER)
	for i in 12:
		var theta := TAU*i/12
		site.altered(true,0,p+Vector3(.142*cos(theta),1.565+.142*sin(theta),-.227),Vector3(.044,.094,.069),site.BRASS,theta)
	site.altered(true,2,p+Vector3(0,1.565,-.23),Vector3(.252,.252,.078),Color("#77afaa"))
	site.altered(true,2,p+Vector3(-.048,1.621,-.186),Vector3(.052,.031,.023),site.PAPER)
	# What lies in each of the six slots is tied to that person's page.
	var pages: Array = site.world.trip.north.pages
	for i in pages.size():
		var choice: String = pages[i].choice
		if choice=="pass": continue
		var item := p+Vector3(-.362+.354*(i%3),1.212,-.121+.235*floorf(i/3.))
		site.altered(true,0,item,Vector3(.239,.184,.068),site.PAPER if choice=="help" else site.BRASS)
		if choice=="help": site.altered(true,2,item+Vector3(0,.032,.044),Vector3.ONE*.082,Color(North.Book.SIGNALS[i].color))
		else:
			for line in 2: site.altered(true,0,item+Vector3(0,.023+line*.028,.037),Vector3(.178,.012,.008),site.WOOD)

static func sync(site, state: Dictionary) -> void:
	if not is_instance_valid(site._sign): return
	site._case_box.visible = state.phase in North.AFTER_SEAL
	site._objects.case.set_available(site._case_box.visible)
	match state.ending:
		"keeper": site._sign.text = TranslationServer.translate("ТВОЯ ВАХТА")
		"road": site._sign.text = TranslationServer.translate("ОГОНЬ В ПУТИ")
		"relay":
			site._sign.text = North.successor(state).to_upper()
			var recipient := -1
			for i in state.pages.size():
				if state.pages[i].choice=="help": recipient = i
			if recipient<0 or site._resident.has_meta("relief"): return
			var uniform := [[],[],[]]
			var color := Color(North.Book.SIGNALS[recipient].color)
			site.world._put(uniform,0,Vector3(0,1.081,0),Vector3(.481,.594,.353),color)
			site.world._put(uniform,0,Vector3(0,1.846,.03),Vector3(.448,.13,.471),color)
			site.world._display(site._resident,uniform)
			site._resident.set_meta("relief",true)
		_: site._sign.text = TranslationServer.translate("СЕВЕР")
