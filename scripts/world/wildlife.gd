extends Node3D

const Regions := preload("res://scripts/world/region_data.gd")
const SPECIES := {
	"hare":preload("res://data/fauna/hare.tres"),
	"fox":preload("res://data/fauna/fox.tres"),
	"deer":preload("res://data/fauna/deer.tres"),
	"heron":preload("res://data/fauna/heron.tres"),
	"wolf":preload("res://data/fauna/wolf.tres"),
	"bear":preload("res://data/fauna/bear.tres"),
	"owl":preload("res://data/fauna/owl.tres"),
	"sheep":preload("res://data/fauna/sheep.tres"),
	"dog":preload("res://data/fauna/dog.tres"),
}

class CompanionTarget extends "res://scripts/station/interaction_target.gd":
	func interaction_title(_ctx: Dictionary) -> String:
		return tr("Белая лайка")
	func interaction_prompt(ctx: Dictionary = {}) -> String:
		return tr("Белая лайка · Угостить") if ctx.journey.food>0 else tr("Белая лайка · Нужна еда")
	func get_actions(ctx: Dictionary = {}) -> Array:
		if not ctx.journey.actions().has("adopt"): return []
		return [{"id":"adopt","label":tr("Взять лайку"),"icon":"◇"}]
	func interact(ctx: Dictionary, action_id: String) -> String:
		if action_id!="adopt" or get_actions(ctx).is_empty(): return ""
		return ctx.journey.act("adopt")

var companion: StaticBody3D
var species: String
var world
var origin: Vector3
var phase: float
var retreat := 0.0
var escape := Vector3.ZERO
var reaction := "idle"
var ground_sample := Vector2.INF
var ground_y := 0.0

static func choose(biome: int, seed_value: int, hour: float, day: int) -> String:
	var weights: Dictionary = Regions.profile(biome).fauna_weights.duplicate()
	for kind: String in weights:
		var profile = SPECIES[kind]
		weights[kind] *= profile.night_weight if hour<6 or hour>19 else profile.day_weight
		weights[kind] *= profile.season_weights[floori(posmod(day,48)/12.0)]
	return Regions.choose(weights,seed_value)

static func spawn(generator, parent: Node3D, at: Vector3, biome: int, seed_value: int, fixed := "") -> void:
	var kind := fixed
	if kind.is_empty():
		var hour: float = generator.trip.hour if generator.trip else 9.0
		kind = choose(biome,seed_value,hour,generator.last_game_day)
	for i in SPECIES[kind].group_size:
		var animal = new()
		animal.world = generator
		animal.species = kind
		animal.phase = posmod(seed_value+i,600)*0.01
		animal.origin = at+Vector3(i*1.35,0,(i%2)*1.8)
		animal.position = animal.origin
		animal.rotation.y = animal.phase
		animal.add_to_group("roadward_wildlife")
		parent.add_child(animal)
		animal._visual()

static func waiting_dog(generator, parent: Node3D, at: Vector3) -> void:
	var animal = new()
	animal.world = generator
	animal.species = "dog"
	animal.position = at
	animal.rotation.y = -PI/2
	parent.add_child(animal)
	animal._visual()
	animal.companion = generator._block(animal,Vector3(0,0.6,0),Vector3(0.9,1.3,1.9))
	var target := CompanionTarget.new()
	target.name = "InteractionTarget"
	target.kind = "pet"
	animal.companion.add_child(target)

func _visual() -> void:
	var b := [[],[],[]]
	var coat: Color = SPECIES[species].fur
	var size: float = SPECIES[species].scale_factor
	var dark := Color("#393637")
	var bulk := 1.42 if species in ["sheep","bear"] else 1.0
	scale = Vector3.ONE*size
	if species=="heron":
		world._put(b,2,Vector3(0,0.75,0),Vector3(0.33,0.41,0.73),coat)
		world._put(b,0,Vector3(0,1.10,0.22),Vector3(0.10,0.57,0.13),coat)
		world._put(b,2,Vector3(0,1.43,0.26),Vector3(0.20,0.19,0.23),coat)
		world._put(b,0,Vector3(0,1.41,0.42),Vector3(0.09,0.07,0.25),Color("#a58b5e"))
		for s in [-1,1]:
			world._put(b,0,Vector3(s*0.08,0.36,0),Vector3(0.035,0.72,0.035),dark)
	elif species=="owl":
		world._put(b,2,Vector3(0,0.5,0),Vector3(0.64,1,0.64),coat)
		world._put(b,2,Vector3(0,0.95,0),Vector3(0.78,0.65,0.66),coat)
		for s in [-1,1]:
			world._put(b,2,Vector3(s*0.17,0.99,0.27),Vector3(0.25,0.25,0.1),Color("#efbd62"))
			world._put(b,2,Vector3(s*0.17,0.99,0.31),Vector3(0.13,0.13,0.09),dark)
			world._put(b,2,Vector3(s*0.30,0.46,0),Vector3(0.15,0.69,0.46),coat.darkened(0.3))
	else:
		var high := 0.78 if species=="deer" else 0.61
		for x in [-0.16,0.16]:
			for z in [-0.41,0.40]:
				world._put(b,0,Vector3(x*bulk,high*0.4,z),Vector3(0.12*bulk,high*0.8,0.14*bulk),coat.darkened(0.2))
		world._put(b,2,Vector3(0,high,0),Vector3(0.56*bulk,0.64*bulk,1.31),coat)
		var neck := 0.56 if species=="deer" else 0.22
		world._put(b,2,Vector3(0,high+neck*0.5,0.51),Vector3(0.4,neck+0.22,0.39),coat)
		var face := Vector3(0,high+neck,0.73)
		world._put(b,2,face,Vector3(0.4*bulk,0.44*bulk,0.56),coat if species!="sheep" else dark)
		world._put(b,2,face+Vector3(0,-0.05,0.26),Vector3(0.16,0.12,0.14),dark)
		for s in [-1,1]:
			var ear := 0.62 if species=="hare" else 0.22
			world._put(b,1,face+Vector3(s*0.12,0.17+ear*0.4,0),Vector3(0.16,ear,0.19),coat.darkened(0.19),0,-s*0.31)
			world._put(b,2,face+Vector3(s*0.125,0.045,0.21),Vector3.ONE*0.062,dark)
			if species=="deer":
				world._put(b,0,face+Vector3(s*0.25,0.39,0),Vector3(0.064,0.63,0.07),dark,0,-s*0.38)
				world._put(b,0,face+Vector3(s*0.12,0.52,0),Vector3(0.06,0.42,0.07),dark,0,s*0.51)
		if species in ["fox","wolf","dog"]:
			world._put(b,2,Vector3(0,0.57,-0.85),Vector3(0.28,0.32,0.82),coat.lightened(0.17))
	world._display(self,b)

static func response(kind: String, distance: float, speed: float, light: bool, noise: bool, pet: bool, frozen: bool, visibility := 0.0) -> String:
	var behavior: String = SPECIES[kind].behavior
	var radius: float = SPECIES[kind].notice_m
	radius *= 1.0 + .5 * clampf(visibility,0,1)
	if pet: radius += 4.0
	if noise or light: radius += 7.0
	radius += minf(absf(speed),25.0)*0.55
	if distance>radius: return "idle"
	if behavior=="danger" and not noise and not light and absf(speed)<1:
		if frozen and kind=="bear": return "idle"
		return "warn"
	return "flee"

static func in_beam(beam: SpotLight3D, point: Vector3) -> bool:
	if not beam.is_visible_in_tree() or beam.light_energy<=0: return false
	var delta := point-beam.global_position
	if delta.length_squared()>beam.spot_range*beam.spot_range: return false
	return -beam.global_basis.z.dot(delta.normalized())>=cos(deg_to_rad(beam.spot_angle))

func _lit() -> bool:
	var camera := get_viewport().get_camera_3d()
	if not camera: return false
	var vehicle := camera.get_parent()
	if vehicle is SpringArm3D: vehicle = vehicle.get_parent().get_parent()
	if not vehicle or not "_lights" in vehicle: return false
	for light: SpotLight3D in vehicle._lights:
		if in_beam(light,global_position+Vector3.UP*0.55): return true
	return false

func _physics_process(dt: float) -> void:
	var trip = world.trip
	if companion:
		if trip and not trip.pet.is_empty():
			companion.collision_layer = 0
			queue_free()
		return
	if not trip or not trip.observer_xz.is_finite(): return
	var xy := Vector2(global_position.x,global_position.z)
	var observer: Vector2 = world.walker_xz if world.walker_xz.is_finite() else trip.observer_xz
	var distance := xy.distance_to(observer)
	if distance>90: return
	var car := Vector2(trip.route_pose.get("x",trip.car_x),trip.route_pose.get("z",-trip.distance))
	var car_near := xy.distance_squared_to(car)<35*35
	var noise: bool = car_near and (not trip.music.is_empty() or absf(trip.drive_speed)>4)
	if species in ["wolf","bear"] and distance<24 and not trip.pet.is_empty():
		trip.set_meta("wildlife_until",Time.get_ticks_msec()+2200)
	var light := car_near and _lit()
	reaction = response(species,distance,trip.drive_speed,light,noise,not trip.pet.is_empty(),false,world.walker_visibility)
	if species=="bear" and reaction=="warn":
		trip.set_meta("bear_warning_frame",Engine.get_physics_frames())
		if trip.get_meta("driver_prone",false): reaction = "idle"
	phase += dt
	if reaction=="flee":
		retreat = 2.8
		var away: Vector2 = observer.direction_to(xy)
		escape = Vector3(away.x,0,away.y)
	if reaction=="warn":
		var toward: Vector2 = xy.direction_to(observer)
		rotation.y = atan2(toward.x,toward.y)
		rotation.x = 0.16*sin(phase*4)
		return
	if retreat<=0 and Vector2(position.x-origin.x,position.z-origin.z).length_squared()<0.05:
		rotation.x = 0.08*sin(phase*1.3)
		position.y = move_toward(position.y,origin.y,dt*1.4)
		return
	retreat = maxf(0,retreat-dt)
	var target := origin+escape*22 if retreat>0 else origin
	target.y = position.y
	var direction := target-position
	rotation.y = lerp_angle(rotation.y,atan2(direction.x,direction.z),minf(1,dt*6))
	rotation.x = 0.08*sin(phase*10)
	position = position.move_toward(target,dt*(float(SPECIES[species].speed_mps) if retreat>0 else 0.7))
	var lift := minf(1,retreat)*2.5 if species in ["heron","owl"] else 0.0
	var current := Vector2(global_position.x,global_position.z)
	if ground_sample.distance_squared_to(current)>0.25*0.25:
		ground_y = world.ground_height(current.x,current.y)
		ground_sample = current
	global_position.y = ground_y+lift+absf(sin(phase*8))*0.09
