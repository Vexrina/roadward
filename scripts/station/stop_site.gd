extends Node3D

const Resident := preload("res://scripts/station/resident.gd")
const Pickup := preload("res://scripts/station/pickup.gd")
const Target := preload("res://scripts/station/interaction_target.gd")
const WOOD := Color("#916b4a")
const CREAM := Color("#e6d5aa")
const METAL := Color("#4b6564")
const ROOF := Color("#ac5846")
var world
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

func landmark(kind: String, route: int, number: int) -> void:
	var center := Vector3(16,0,0)
	box(Vector3(13,-0.032,0),Vector3(17,0.08,21),Color("#b8a185"))
	signboard(Vector3(8,0,6.8),kind+"\nДорожная почта","noticeboard")
	var house := kind not in ["Смотровая","Лагерь"]
	if house:
		room(center,kind)
	else:
		# An open-sided pavilion with a shared table beside the tents or lookout.
		box(center + Vector3.UP*2.83,Vector3(6.7,0.21,6.25),ROOF)
		for x in [-2.95,2.95]:
			for z in [-2.8,2.8]: box(center+Vector3(x,1.35,z),Vector3(0.18,2.7,0.18),WOOD,true)
		box(center+Vector3(0,0.83,0.6),Vector3(2.6,0.16,0.94),WOOD,true,"supplies")
		for x in [-1.0,1.0]: box(center+Vector3(x,0.4,0.6),Vector3(0.21,0.8,0.66),METAL)
		for z in [-0.38,1.62]:
			box(center+Vector3(0,0.46,z),Vector3(2.7,0.16,0.45),WOOD,true)
			for x in [-1.0,1.0]: box(center+Vector3(x,0.2,z),Vector3(0.18,0.4,0.3),METAL)
	if kind == "Заправка":
		box(Vector3(12.37,1.06,1.7),Vector3(0.62,0.16,1.95),CREAM,true,"counter")
		box(Vector3(12.37,1.38,1.7),Vector3(0.48,0.52,0.68),METAL,true,"counter")
		for row in 2:
			for key in 4:
				box(Vector3(12.116,1.32+row*0.07,1.54+key*0.08),Vector3(0.034,0.047,0.05),CREAM)
		box(Vector3(9,3.36,0),Vector3(4.5,0.4,7),ROOF)
		for z in [-2.2,2.2]:
			box(Vector3(9,1.58,z),Vector3(0.17,3.16,0.17),CREAM)
			box(Vector3(9,0.82,z),Vector3(1,1.6,0.8),ROOF,true,"pump")
			box(Vector3(8.48,1.18,z),Vector3(0.07,0.52,0.68),CREAM)
			box(Vector3(8.432,1.24,z),Vector3(0.025,0.21,0.48),METAL)
			wall_label(Vector3(8.413,1.24,z),-PI/2,"АИ-92",0.0026)
			for offset in [-0.19,0.17]:
				box(Vector3(9+offset,0.78,z-0.44),Vector3(0.055,0.79,0.066),METAL.darkened(0.6))
			box(Vector3(9,0.39,z-0.44),Vector3(0.4,0.068,0.068),METAL.darkened(0.6))
			world._put(batches,0,Vector3(9.14,1.21,z-0.44),Vector3(0.09,0.24,0.09),METAL,0,-0.26)
	elif kind == "Лагерь":
		world._put(batches,1,center+Vector3(1,1.27,-5.7),Vector3(3.9,2.54,3.9),Color("#bc855c"))
		var hearth := Vector3(10,0.48,1.1)
		world._put(batches,1,hearth,Vector3(0.76,1.0,0.77),Color("#ffac58"))
		world._block(self,hearth,Vector3(0.85,0.94,0.85),"fire")
		for i in 8:
			world._put(batches,2,Vector3(10+cos(i*TAU/8)*0.58,0.15,1.1+sin(i*TAU/8)*0.58),Vector3(0.35,0.29,0.32),METAL)
	elif kind == "Рыбацкий домик":
		box(Vector3(11.2,0.7,-3.3),Vector3(1.7,1.4,0.36),WOOD,true,"fishing")
		for i in 3:
			world._put(batches,0,Vector3(10.73+i*0.42,1.04,-3.1),Vector3(0.045,2.05,0.045),CREAM,0,0.1)
	if world.biome_id(-get_parent().position.z,route) in [1,2,4] and kind != "Рыбацкий домик":
		var bush := Vector3(11.1,0.44,6.7)
		world._put(batches,2,bush,Vector3(1.4,0.9,1.2),Color("#5a8250"))
		for i in 9:
			world._put(batches,2,bush+Vector3(sin(i)*0.51,0.18,cos(i)*0.44),Vector3.ONE*0.14,ROOF)
		world._block(self,bush,Vector3(1.4,0.9,1.2),"forage")
	resident(Vector3(8.7,0,3.8),"traveler",PackedVector3Array([Vector3(2.6,0,0.8),Vector3(2.1,0,2.55),Vector3(-0.15,0,1.9)]),METAL)
	var legacy := "%d/%d" % [route,number]
	var id := "station:%d:%s" % [world.world_seed,legacy]
	pickup(center+Vector3(0.4,0.72,3.08) if house else center+Vector3(0.4,1.1,0.6),"water",id,0,legacy)
	pickup(center+Vector3(1.42,1.125,1.52) if house else center+Vector3(-0.9,1.04,0.6),"food",id,0,legacy)
	pickup(center+Vector3(-2.2,0.12,4.2),"scrap",id,0,legacy)
	pickup(center+Vector3(-0.2,0.59,3.08) if house else center+Vector3(-0.4,0.57,-0.38),"disc",id,number+route*3,legacy)

func box(at: Vector3, size: Vector3, color: Color, solid := false, action := "") -> void:
	world._put(batches, 0, at, size, color)
	if solid: world._block(self, at, size, action)

func signboard(at: Vector3, title: String, action := "") -> void:
	box(at + Vector3.UP*0.95, Vector3(0.13,1.9,0.15), WOOD, true)
	box(at + Vector3.UP*1.65, Vector3(1.7,0.65,0.16), METAL, true, action)
	var label := Label3D.new()
	label.text = title
	label.position = at + Vector3(0,1.65,0.09)
	label.font_size = 30
	label.pixel_size = 0.0038
	label.outline_size = 0
	add_child(label)

func wall_label(at: Vector3, yaw: float, title: String, pixels: float) -> void:
	var label := Label3D.new()
	label.text = title
	label.position = at
	label.rotation.y = yaw
	label.font_size = 32
	label.pixel_size = pixels
	label.outline_size = 0
	label.modulate = CREAM
	add_child(label)

func room(center: Vector3, kind: String) -> void:
	var siding := Color("#839999") if kind in ["Гараж","Заправка"] else WOOD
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
			var peak := 3.99 - absf(x)*0.266
			box(center+Vector3(x,(peak+3.0)*0.5,side*3.76),Vector3(0.332,peak-3.0,0.16),siding)
		box(center + Vector3(0,2.95,side*3.65), Vector3(6.6,0.16,0.2), CREAM)
		world._put(batches,0,center + Vector3(side*1.74,3.58,0), Vector3(3.9,0.22,8.05), ROOF,0,-side*0.26)
	box(center + Vector3(3.22,1.52,0), Vector3(0.16,3.04,7.6),siding,true)
	box(center + Vector3(-3.22,1.52,-3.15), Vector3(0.16,3.04,1.28),siding,true)
	box(center + Vector3(-3.22,2.78,-1.62), Vector3(0.18,0.52,1.8),CREAM,true)
	box(center + Vector3(-3.34,2.79,-1.62),Vector3(0.08,0.36,1.69),METAL)
	wall_label(center+Vector3(-3.389,2.79,-1.62),-PI/2,"КАССА" if kind=="Заправка" else kind.to_upper(),0.0039)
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
	box(center+Vector3(0.45,0.48,3.08),Vector3(2.3,0.14,0.54),WOOD,true)
	box(center+Vector3(0.45,0.88,3.35),Vector3(2.3,0.49,0.12),METAL,true)
	for x in [-0.46,1.36]: box(center+Vector3(x,0.22,3.08),Vector3(0.16,0.44,0.44),WOOD)
	var table := center+Vector3(1.82,0.91,1.48)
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
			box(center+Vector3(-0.15,0.63,-2.83),Vector3(1.05,0.14,1.94),CREAM,true)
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
	lamp.distance_fade_begin = 28
	lamp.distance_fade_length = 8
	add_child(lamp)

func resident(at: Vector3, kind: String, points: PackedVector3Array, coat: Color) -> StaticBody3D:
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
			if arm and side == 1:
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
