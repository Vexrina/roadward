extends RefCounted
## Each favour has a physical before/after state in the yard. Keep the hit
## shape stable during work and when the driver revisits the site days later.
static func build(site) -> void:
	var p: Vector3 = site.ground(3.43,2.1)
	site.object("work",p+Vector3.UP*.87,Vector3(1.43,1.73,.79))
	match site.index:
		0: _clock(site,p)
		1: _bell(site,p)
		2: _nursery(site,p)
		3: _snow_poles(site,p)
		4: _bench(site,p)
		5: _timecards(site,p)

static func _clock(site,p: Vector3) -> void:
	site.box(p+Vector3(0,.96,-.12),Vector3(.32,1.98,.31),site.WOOD)
	var center := p+Vector3.UP*2.
	for part in [[.72,.23,site.DARK],[.66,.25,site.BRASS],[.6,.27,site.PAPER]]:
		var disk = site.drum(center,part[0],part[0],part[1],part[2],24)
		disk.rotation.x = PI/2
	for i in 12:
		var theta := TAU*i/12
		site.piece(0,center+Vector3(sin(theta)*.514,cos(theta)*.514,.148),Vector3(.034,.1,.018),site.DARK,0.,-theta)
	site.piece(0,center+Vector3(.128,.065,.167),Vector3(.355,.068,.025),site.DARK,0.,.4)
	site.altered(false,0,center+Vector3(.116,.18,.182),Vector3(.044,.445,.024),site.ROOF,-PI/6)
	site.altered(true,0,center+Vector3(0,.224,.182),Vector3(.044,.45,.024),site.ROOF)
	site.piece(2,center+Vector3(0,0,.2),Vector3.ONE*.117,site.BRASS)
	for x in [-.27,.27]: site.box(p+Vector3(x,.725,.25),Vector3(.045,1.42,.045),site.METAL)
	for i in 5: site.box(p+Vector3(0,.176+i*.27,.25),Vector3(.51,.037,.036),site.METAL)

static func _bell(site,p: Vector3) -> void:
	for x in [-.66,.66]: site.box(p+Vector3(x,1.17,0),Vector3(.13,2.36,.18),site.WOOD)
	site.box(p+Vector3.UP*2.35,Vector3(1.75,.15,.23),site.WOOD)
	site.drum(p+Vector3.UP*1.95,.32,.159,.64,site.BRASS,9)
	site.drum(p+Vector3.UP*1.64,.356,.356,.082,site.BRASS.darkened(.19),9)
	site.altered(true,2,p+Vector3.UP*1.537,Vector3.ONE*.23,site.DARK)
	site.altered(true,0,p+Vector3.UP*1.201,Vector3(.036,.58,.036),site.PAPER)
	site.box(p+Vector3.UP*.68,Vector3(1.37,.018,.02),site.DARK)
	for i in 6:
		site.piece(0,p+Vector3(-.51+.2*i,.56,.032),Vector3(.146,.21,.023),site.PAPER if i%2 else site.CREAM,0.,.121*(i%3-1))
		site.altered(true,0,p+Vector3(.395+.078*i,1.31,0),Vector3(.064,.35,.035),[site.ROOF,site.CREAM,site.BOOK][i%3],.22)

static func _nursery(site,p: Vector3) -> void:
	for x in [-.51,.51]: site.box(p+Vector3(x,.45,0),Vector3(.16,.88,.18),site.WOOD)
	site.box(p+Vector3.UP*.92,Vector3(1.45,.42,.69),site.WOOD)
	site.box(p+Vector3.UP*1.14,Vector3(1.29,.026,.55),Color("#453825"))
	for i in 4:
		var stem := p+Vector3(-.48+.31*i,1.14,.085 if i%2 else -.067)
		site.altered(true,0,stem+Vector3.UP*.25,Vector3(.034,.54,.035),site.WOOD)
		for j in 3:
			site.altered(true,1,stem+Vector3.UP*(.22+.13*j+.044*i),Vector3(.27-.04*j,.35,.27-.04*j),Color("#487341").lightened(.1*j))
	site.altered(true,0,p+Vector3(.56,1.45,.27),Vector3(.036,.7,.04),site.WOOD)
	site.altered(true,0,p+Vector3(.56,1.7,.3),Vector3(.36,.16,.026),site.PAPER)
	site.wall_label(p+Vector3(0,.93,.36),0,TranslationServer.translate("КЕДР"),.005)

static func _snow_poles(site,p: Vector3) -> void:
	site.drum(p+Vector3.UP*.46,.4,.4,.94,site.METAL,9)
	for y in [.11,.72,.92]: site.drum(p+Vector3.UP*y,.417,.417,.046,site.DARK,9)
	for i in 3:
		site.altered(false,0,p+Vector3(-.13+.14*i,1.22,0),Vector3(.068,1.61,.066),site.PAPER,.16*(i-1))
		site.altered(false,0,p+Vector3(-.21+.215*i,1.87,.03),Vector3(.084,.28,.084),site.ROOF,.16*(i-1))
		var marker: Vector3 = site.ground(3.44,4.4+i*1.76)
		site.altered(true,0,marker+Vector3.UP*.92,Vector3(.073,1.87,.073),site.PAPER)
		site.altered(true,0,marker+Vector3(.276,1.69,0),Vector3(.59,.133,.036),site.ROOF,-.18)
		site.altered(true,0,marker+Vector3(0,1.09,0),Vector3(.091,.22,.091),site.ROOF)

static func _bench(site,p: Vector3) -> void:
	for x in [-.69,.69]:
		site.box(p+Vector3(x,1.17,-.286),Vector3(.094,2.39,.093),site.METAL)
		site.box(p+Vector3(x,.3,.06),Vector3(.084,.59,.63),site.METAL)
	site.box(p+Vector3.UP*2.38,Vector3(2.212,.1,1.45),site.tint)
	for i in 3:
		site.altered(true,0,p+Vector3(0,.631,-.124+i*.216),Vector3(1.982,.088,.192),site.WOOD)
		site.altered(true,0,p+Vector3(0,.827+i*.191,-.209),Vector3(1.986,.156,.087),site.WOOD)
		site.altered(false,0,p+Vector3(.078*i,.951,.022),Vector3(.168,1.451,.071),site.WOOD,.31+i*.124)
	for x in [-.58,.58]: site.altered(true,0,p+Vector3(x,.72,.18),Vector3(.47,.1,.49),site.ROOF if x<0 else site.CREAM)

static func _timecards(site,p: Vector3) -> void:
	for x in [-.54,.54]: site.box(p+Vector3(x,.58,0),Vector3(.114,1.18,.13),site.WOOD)
	site.box(p+Vector3.UP*1.44,Vector3(1.46,1.05,.17),site.DARK)
	site.box(p+Vector3(0,1.432,.091),Vector3(.035,.941,.033),site.CREAM)
	for i in 6:
		var x := -.39 if i<3 else .374
		var point := p+Vector3(x,1.507-(i%3)*.153,.108)
		site.box(point,Vector3(.546,.104,.028),site.WOOD)
		for k in 4: site.altered(i>2,0,point+Vector3(-.191+k*.122,.01,.054),Vector3(.074,.106,.045),site.BRASS)
	site.wall_label(p+Vector3(-.35,1.74,.117),0,TranslationServer.translate("В СМЕНЕ"),.0031)
	site.wall_label(p+Vector3(.35,1.74,.117),0,TranslationServer.translate("ДОМА"),.0033)
