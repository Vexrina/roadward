extends Node3D

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const CREAM := Color("#ede3c4")
const STEEL := Color("#647575")
const RED := Color("#b04e38")
const INK := Color("#2f3937")
@export var model_id := ""

func _ready() -> void:
	if model_id and not get_child_count(): build(model_id)

static var meshes := {}
static var materials := {}

func box(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	return _part("box", at, size, color)

func round_part(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	return _part("round", at, size, color)

func _part(shape: String, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	if not meshes.has(shape):
		if shape == "round":
			var cylinder := CylinderMesh.new()
			cylinder.radial_segments = 20
			cylinder.rings = 0
			cylinder.height = 1.0
			meshes[shape] = cylinder
		else: meshes[shape] = BoxMesh.new()
	if not materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		materials[color] = material
	var piece := MeshInstance3D.new()
	piece.mesh = meshes[shape]
	piece.material_override = materials[color]
	piece.position = at
	piece.scale = size
	add_child(piece)
	return piece

func build(id: String) -> void:
	if id.is_empty(): return
	var group: String = Catalog.ITEMS.get(Catalog.base(id), ["", "tool"])[1]
	var ink := Color.from_hsv(posmod(id.get_slice("@",1).to_int()*137,360)/360.0,0.54,0.83)
	match group:
		"music":
			if Catalog.base(id) == "disc":
				box(Vector3.ZERO, Vector3(0.31,0.026,0.29), INK)
				round_part(Vector3.UP*0.017, Vector3(0.24,0.009,0.24), Color("#b1c9c4"))
				round_part(Vector3.UP*0.023, Vector3(0.065,0.005,0.065), ink)
				box(Vector3(-0.141,0.017,0), Vector3(0.015,0.008,0.28), ink)
			else:
				box(Vector3.ZERO, Vector3(0.25,0.035,0.156), INK)
				box(Vector3.UP*0.021, Vector3(0.208,0.011,0.1), CREAM)
				for side in [-1,1]:
					round_part(Vector3(side*0.054,0.03,0), Vector3(0.043,0.01,0.043), STEEL)
					round_part(Vector3(side*0.054,0.037,0), Vector3(0.018,0.007,0.018), INK)
				box(Vector3(0,0.03,-0.038), Vector3(0.196,0.008,0.014), ink)
		_: _variant(Catalog.base(id))

func _handle(length: float, color: Color) -> void:
	box(Vector3(0,0,length*.24),Vector3(.048,.038,length*.5),color)
	box(Vector3(0,0,-length*.2),Vector3(.024,.022,length*.58),STEEL)

func _jar(width: float, height: float, tint: Color, lid: Color) -> void:
	round_part(Vector3.ZERO,Vector3(width,height,width),tint)
	round_part(Vector3.UP*height*.51,Vector3(width*1.04,.02,width*1.04),lid)
	box(Vector3(0,0,width*.49),Vector3(width*.54,height*.35,.011),CREAM)

func _packet(width: float, height: float, tint: Color) -> void:
	box(Vector3.ZERO,Vector3(width,height,.106),tint)
	for side in [-1,1]:
		box(Vector3(0,side*height*.5,0),Vector3(width*1.1,.022,.064),tint.darkened(.2))
	box(Vector3(0,0,.056),Vector3(width*.73,height*.42,.01),CREAM)

func _ring(radius: float, y: float, color: Color, center := Vector3.ZERO) -> void:
	for i in 10:
		var angle := i*TAU/10
		var point := center+Vector3(sin(angle)*radius,y,cos(angle)*radius)
		box(point,Vector3(radius*.69,.019,.016),color).rotation.y = angle

func _bottle(height: float, width: float, tint: Color, cap: Color) -> void:
	round_part(Vector3.ZERO,Vector3(width,height,width),tint)
	round_part(Vector3.UP*(height*.5+.025),Vector3(width*.58,.06,width*.58),cap)
	round_part(Vector3.ZERO,Vector3(width+.003,height*.34,width+.003),CREAM)

func _tube(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var tube := round_part((a+b)*.5,Vector3(width,a.distance_to(b),width),color)
	tube.quaternion = Quaternion(Vector3.UP,a.direction_to(b))

func _bicycle() -> void:
	if not meshes.has("tyre"):
		var tyre := TorusMesh.new()
		tyre.inner_radius = .281
		tyre.outer_radius = .334
		tyre.rings = 32
		tyre.ring_segments = 8
		meshes.tyre = tyre
	var frame := Color("#de803a")
	var back := Vector3(-.5,-.17,0)
	var front := Vector3(.5,-.17,0)
	var crank := Vector3(-.076,-.21,0)
	var saddle := Vector3(-.19,.26,0)
	var fork := Vector3(.36,.29,0)
	for axle: Vector3 in [back,front]:
		_part("tyre",axle,Vector3.ONE,INK).rotation.x = PI*.5
		for i in 6:
			var spoke := Vector3.RIGHT.rotated(Vector3.BACK,i*PI/6)*.294
			_tube(axle-spoke,axle+spoke,.009,STEEL)
		_tube(axle+Vector3.FORWARD*.05,axle+Vector3.BACK*.05,.058,CREAM)
	_tube(back,crank,.031,frame)
	_tube(back,saddle,.025,frame)
	_tube(crank,saddle,.038,frame)
	_tube(saddle,fork,.034,frame)
	_tube(crank,fork,.044,frame)
	_tube(front,fork,.036,STEEL)
	_tube(saddle,Vector3(-.22,.39,0),.027,STEEL)
	box(Vector3(-.22,.39,0),Vector3(.24,.055,.135),INK)
	var bar := Vector3(.34,.43,0)
	_tube(fork,bar,.032,STEEL)
	_tube(bar+Vector3.FORWARD*.26,bar+Vector3.BACK*.26,.03,STEEL)
	_tube(crank+Vector3.FORWARD*.055,crank+Vector3.BACK*.055,.154,STEEL)
	for sign_x in [-1,1]:
		var pedal := crank+Vector3(.13*sign_x,.053*sign_x,.1*sign_x)
		_tube(crank,pedal,.022,INK)
		box(pedal,Vector3(.066,.029,.103),CREAM)
		box(bar+Vector3(0,0,.219*sign_x),Vector3(.052,.052,.11),INK)
	box(Vector3(-.48,.203,0),Vector3(.365,.022,.14),STEEL)
	box(Vector3(-.67,.208,0),Vector3(.023,.055,.078),RED)
	_tube(back,Vector3(-.6,.203,0),.016,STEEL)
	_tube(Vector3(-.3,.203,0),saddle,.016,STEEL)

func _variant(id: String) -> void:
	match id:
		"bicycle": _bicycle()
		"food": _jar(.19,.16,Color("#995647"),STEEL)
		"rusks": _packet(.18,.21,Color("#b5783c"))
		"honey": _jar(.165,.19,Color("#e79a30"),Color("#7f4529"))
		"oats": _packet(.155,.26,Color("#9d864e"))
		"berries","nuts","pears":
			var tint: Color = {"berries":Color("#444675"),"nuts":Color("#a96840"),"pears":Color("#aab756")}[id]
			var count: int = {"berries":8,"nuts":6,"pears":3}[id]
			round_part(Vector3.DOWN*.04,Vector3(.235,.094,.235),tint.darkened(.25))
			for i in count:
				var scale_f := .22/sqrt(count)
				round_part(Vector3(.073*cos(TAU*i/count),.02,.073*sin(TAU*i/count)),Vector3(scale_f,.08,scale_f),tint.lightened(i*.04))
		"fish":
			round_part(Vector3.ZERO,Vector3(.3,.058,.116),Color("#8b9b8e"))
			box(Vector3(-.14,0,0),Vector3(.077,.044,.077),Color("#445758")).rotation.y = PI*.25
			round_part(Vector3(.09,.03,0),Vector3(.018,.012,.018),INK)
		"water": _bottle(.227,.114,Color("#5a96b2"),Color("#254978"))
		"thermos":
			_bottle(.263,.16,Color("#496649"),STEEL)
			box(Vector3(.1,0,0),Vector3(.047,.14,.075),INK)
		"juice","milk":
			box(Vector3.ZERO,Vector3(.13,.21,.115),Color("#b6553b") if id=="juice" else CREAM)
			for side in [-1,1]:
				box(Vector3(.031*side,.128,0),Vector3(.085,.012,.115),CREAM).rotation.z = -side*.67
			box(Vector3(0,.154,0),Vector3(.015,.03,.115),STEEL)
		"mineral":
			_bottle(.19,.128,Color("#72a78d"),Color("#d4c589"))
			round_part(Vector3.UP*.135,Vector3(.054,.051,.054),STEEL)
		"scrap":
			for i in 3:
				box(Vector3(i*.034,i*.035,0),Vector3(.095,.038,.259),Color("#795344").lightened(i*.1)).rotation.y = i*.77
		"wire":
			for i in 4: _ring(.101,i*.018,Color("#bb6939"))
			box(Vector3(.122,0,.02),Vector3(.116,.016,.016),Color("#d97b48")).rotation.y = -.95
		"tin":
			for i in 5: box(Vector3((i-2)*.049,0,0),Vector3(.059,.01,.217),Color("#a5abaa")).rotation.z = -.47 if i%2 else .47
		"brackets":
			for i in [-1,1]:
				box(Vector3(i*.062,0,0),Vector3(.083,.02,.172),STEEL)
				box(Vector3(i*.062,.049,-.075),Vector3(.083,.115,.02),Color("#59616e"))
		"chain":
			for i in 4: _ring(.041,(i%2)*.019,Color("#4f5655"),Vector3((i-1.5)*.064,0,0))
		"hinges":
			for side in [-1,1]:
				box(Vector3(side*.059,0,0),Vector3(.116,.018,.133),Color("#ac925b"))
				for z in [-.038,.038]: round_part(Vector3(side*.083,.01,z),Vector3(.019,.006,.019),INK)
			round_part(Vector3.ZERO,Vector3(.036,.16,.036),Color("#b7955a")).rotation.x = PI*.5
		"parts":
			box(Vector3.ZERO,Vector3(.2,.104,.136),Color("#466363"))
			for dx in [-.062,0,.062]: round_part(Vector3(dx,.055,0),Vector3(.047,.056,.047),STEEL)
		"fan_belt":
			for i in 2: _ring(.123,i*.019,INK)
			box(Vector3(0,.016,.117),Vector3(.079,.056,.039),Color("#d29841"))
		"spark_plug":
			round_part(Vector3.ZERO,Vector3(.056,.23,.056),CREAM)
			for i in 4: round_part(Vector3.UP*(.023*i),Vector3(.077,.015,.077),STEEL)
			box(Vector3.DOWN*.071,Vector3(.097,.046,.097),Color("#63534c"))
		"bulb":
			round_part(Vector3.DOWN*.045,Vector3(.092,.091,.092),STEEL)
			round_part(Vector3.UP*.053,Vector3(.149,.135,.149),Color("#eecea1"))
		"relay":
			box(Vector3.ZERO,Vector3(.12,.123,.119),Color("#324456"))
			for x in [-.032,.032]: box(Vector3(x,.083,0),Vector3(.018,.065,.037),Color("#bc9a75"))
		"fuses":
			box(Vector3.ZERO,Vector3(.23,.044,.162),INK)
			for i in 5: box(Vector3((i-2)*.041,.034,0),Vector3(.029,.053,.134),[RED,CREAM,STEEL][i%3])
		"wrench":
			_handle(.255,Color("#7e9290"))
			_ring(.051,0,STEEL,Vector3(0,0,-.116))
		"ratchet":
			_handle(.263,Color("#596b86"))
			round_part(Vector3(0,0,-.118),Vector3(.086,.045,.086),STEEL)
			box(Vector3(0,.039,-.118),Vector3.ONE*.04,INK)
		"pliers":
			for side in [-1,1]:
				box(Vector3(side*.038,0,.057),Vector3(.042,.036,.159),RED).rotation.y = side*.34
				box(Vector3(-side*.022,0,-.051),Vector3(.022,.023,.094),STEEL).rotation.y = side*.24
			round_part(Vector3.ZERO,Vector3(.076,.049,.076),STEEL)
		"file","knife":
			_handle(.27,Color("#9e612f"))
			box(Vector3(.024,0,-.056),Vector3(.065,.022,.146),STEEL)
			if id == "file":
				for i in 6: box(Vector3(.024,.011,-.025*i),Vector3(.07,.006,.006),INK).rotation.y = .3
		"awl":
			_handle(.225,Color("#99502c"))
			round_part(Vector3(0,0,.067),Vector3(.077,.128,.077),Color("#703d28")).rotation.x = PI*.5
		"drivers":
			for i in 3:
				box(Vector3((i-1)*.067,0,.052),Vector3(.047,.055,.12),[RED,STEEL,Color("#c4a036")][i])
				box(Vector3((i-1)*.067,0,-.062),Vector3(.015,.017,.127),STEEL)
		"postcard":
			box(Vector3.ZERO,Vector3(.224,.018,.153),CREAM)
			box(Vector3(-.048,.013,0),Vector3(.107,.008,.127),Color("#448571"))
			box(Vector3(.075,.013,-.047),Vector3(.042,.009,.038),RED)
		"compass","watch":
			round_part(Vector3.ZERO,Vector3(.157,.053,.157),Color("#ac8953"))
			round_part(Vector3.UP*.029,Vector3(.134,.012,.134),CREAM)
			box(Vector3.UP*.038,Vector3(.016,.01,.113),RED if id=="compass" else INK).rotation.y = -.64
			if id == "watch":
				_ring(.026,0,Color("#bd9656"),Vector3(0,0,-.094))
				box(Vector3(.021,.044,0),Vector3(.057,.009,.01),INK)
		"brooch":
			round_part(Vector3.ZERO,Vector3(.17,.032,.117),Color("#754321"))
			box(Vector3.UP*.029,Vector3(.077,.058,.077),Color("#e08829")).rotation.y = PI*.25
		"scarf":
			for i in 5: box(Vector3(0,0,(i-2)*.061),Vector3(.146,.051,.063),RED if i%2 else Color("#7d3642"))
		"gloves","mittens":
			var tint := Color("#987650") if id=="gloves" else Color("#ae5359")
			for side in [-1,1]:
				box(Vector3(side*.078,0,0),Vector3(.107,.055,.148),tint)
				box(Vector3(side*.024,0,-.015),Vector3(.041,.045,.064),tint).rotation.y = side*.63
				if id == "gloves":
					for i in 4: box(Vector3(side*.078+(i-1.5)*.026,0,-.099),Vector3(.021,.036,.073),tint)
				else: round_part(Vector3(side*.078,0,-.076),Vector3(.107,.055,.1),tint)
		"cap":
			round_part(Vector3.ZERO,Vector3(.227,.111,.223),Color("#4d5774"))
			round_part(Vector3(0,-.05,.092),Vector3(.19,.02,.159),INK)
		"patch":
			box(Vector3.ZERO,Vector3(.172,.027,.161),Color("#466888"))
			for side in [-1,1]:
				for i in 5: box(Vector3(.068*side,.014,(i-2)*.027),Vector3(.005,.007,.015),CREAM)
		"poncho","jacket":
			for side in [-1,1]:
				box(Vector3(side*.054,0,0),Vector3(.12,.064,.209),Color("#d99539") if id=="poncho" else STEEL).rotation.y = -.31*side
			round_part(Vector3(0,.027,-.085),Vector3(.114,.077,.155),Color("#a6752f"))
		"can_plastic","can_metal":
			var tint := RED if id=="can_plastic" else Color("#586845")
			box(Vector3.ZERO,Vector3(.283,.291,.154),tint)
			box(Vector3(-.04,.176,0),Vector3(.156,.063,.072),tint.darkened(.13))
			round_part(Vector3(.088,.171,0),Vector3(.066,.06,.066),INK)
			for side in [-1,1]: box(Vector3(0,0,.08),Vector3(.021,.265,.012),tint.lightened(.18)).rotation.z = side*.8
		"mug","pot","pan","dish_pot","dish_pan","hot_drink":
			var width := .16 if id in ["mug","hot_drink"] else .24
			var height := .069 if id.ends_with("pan") else .153
			round_part(Vector3.ZERO,Vector3(width,height,width),STEEL)
			round_part(Vector3.UP*(height*.5),Vector3(width-.018,.008,width-.018),Color("#a96636") if id.contains("_") else INK)
			box(Vector3(width*.6,0,0),Vector3(.112,.044,.049),INK)
		"hose": _ring(.145,0,Color("#344944"))
		"wash_bucket":
			round_part(Vector3.ZERO,Vector3(.28,.225,.28),Color("#557b88"))
			round_part(Vector3.UP*.113,Vector3(.25,.008,.25),INK)
			_ring(.14,.11,STEEL)
			for side in [-1,1]:
				box(Vector3(.137*side,.143,0),Vector3(.012,.139,.016),STEEL)
			box(Vector3.UP*.218,Vector3(.285,.02,.02),STEEL)
		"sponge":
			box(Vector3.ZERO,Vector3(.144,.079,.102),Color("#dabc53"))
			box(Vector3.UP*.038,Vector3(.144,.017,.102),Color("#315743"))
		"spare_wheel":
			round_part(Vector3.ZERO,Vector3(.661,.22,.661),INK)
			round_part(Vector3.ZERO,Vector3(.415,.226,.415),STEEL)
			for i in 12:
				var point := Vector3(sin(i*TAU/12),0,cos(i*TAU/12))
				box(point*.327,Vector3(.111,.224,.022),Color("#212829")).rotation.y = i*TAU/12
				if i%2 == 0: round_part(point*.112,Vector3(.057,.234,.057),INK)
		"tire_patch":
			box(Vector3.ZERO,Vector3(.164,.019,.118),RED)
			round_part(Vector3.UP*.011,Vector3(.1,.011,.1),INK)
		"air_pump":
			box(Vector3.ZERO,Vector3(.183,.022,.09),INK)
			round_part(Vector3.UP*.146,Vector3(.056,.274,.056),Color("#b14336"))
			box(Vector3.UP*.294,Vector3(.164,.024,.041),INK)
			_ring(.08,0,INK,Vector3(.096,0,.043))
		"spray": _bottle(.205,.092,RED,CREAM)
		"hikers_pack","expedition_pack","coolbag":
			box(Vector3.ZERO,Vector3(.21,.265,.13),STEEL)
			box(Vector3(0,.045,.07),Vector3(.171,.087,.07),Color("#b98b51"))
		"egg","potato","carrot","bread":
			round_part(Vector3.ZERO,Vector3(.19,.103,.119),CREAM if id=="egg" else Color("#ad763b"))
		_: _packet(.174,.167,Color("#618773"))
