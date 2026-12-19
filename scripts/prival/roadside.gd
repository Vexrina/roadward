extends RefCounted

const Site := preload("res://scripts/station/stop_site.gd")
const GREEN := Color("#315e56")
const METAL := Color("#889599")

static func furnish(town) -> void:
	var site = Site.create(town.world,town,Vector3.ZERO)
	# Faces look towards the driver approaching on the old post road.
	var entry: Vector3 = town.local_ground(Vector2(8.9,36))
	_board(site,entry,"ПРИВАЛ  ↗","площадь · почта",0.0)
	var north: Vector3 = town.local_ground(Vector2(8.7,-10))
	_board(site,north,"↑  СЕВЕР","стоянка №1 · 2,5 км",0.0)
	for foot: Vector3 in [entry+Vector3.RIGHT*2.7,north+Vector3.RIGHT*2.7]:
		site.box(foot+Vector3.UP*2.6,Vector3(.14,5.2,.14),METAL)
		site.box(foot+Vector3(-.5,5.15,0),Vector3(1.12,.18,.38),Site.CREAM)
		var lamp := OmniLight3D.new()
		lamp.position = foot+Vector3(-.54,4.87,0)
		lamp.light_color = Color("#ffdc99")
		lamp.light_energy = 2.4
		lamp.omni_range = 10.0
		lamp.distance_fade_enabled = true
		lamp.set_meta(&"roadside",true)
		lamp.light_cull_mask = preload("res://scripts/world/lighting/practical_lights.gd").SCENERY
		lamp.distance_fade_begin = 18
		lamp.distance_fade_length = 12
		lamp.hide()
		site.add_child(lamp)
	var stop: Vector3 = town.local_ground(Vector2(17.9,23.1))
	site.box(stop+Vector3.UP*.09,Vector3(2.4,.16,3.8),METAL)
	site.box(stop+Vector3(.98,1.3,0),Vector3(.12,2.4,3.65),GREEN,true)
	site.box(stop+Vector3.UP*2.64,Vector3(2.7,.22,4),Site.ROOF)
	site.box(stop+Vector3(.6,.56,0),Vector3(.67,.14,3.1),Site.WOOD,true,"chair")
	for z in [-1.6,1.6]:
		site.box(stop+Vector3(-.94,1.34,z),Vector3(.1,2.6,.1),METAL)
	site.wall_label(stop+Vector3(0,2.25,1.85),0,"ПРИВАЛ · ПОЧТА",.004)
	# Southbound readers see the bakery advert before reaching the station fork.
	var advert: Vector3 = town.local_ground(Vector2(-12,-183))
	for x in [-1.6,1.6]:
		site.box(advert+Vector3(x,1.55,0),Vector3(.17,3.1,.17),Site.WOOD)
	site.box(advert+Vector3.UP*2.9,Vector3(5.2,1.65,.18),Site.ROOF)
	site.wall_label(advert+Vector3(0,3.17,-.105),PI,"ПЕКАРНЯ ПРИВАЛА",.0125)
	site.wall_label(advert+Vector3(0,2.52,-.105),PI,"Горячий хлеб у площади",.007)
	site.finish()

static func _board(site, at: Vector3, top: String, bottom: String, yaw: float) -> void:
	site.box(at+Vector3.UP*.96,Vector3(.18,1.92,.18),METAL)
	site.box(at+Vector3.UP*2.10,Vector3(5.1,1.40,.14),GREEN)
	site.wall_label(at+Vector3(0,2.36,.09),yaw,top,.018)
	site.wall_label(at+Vector3(0,1.79,.09),yaw,bottom,.011)
