extends "res://scripts/station/stop_site.gd"

# A through stop keeps its permanent postal address and local speciality.
# Its only enclosed structure is a booth. Both ends of the bay stay open.
func queue_post(steps: Array[Callable], route: int, number: int) -> void:
	site_id = "station:%d:%d/%d" % [world.world_seed,route,number]
	add_to_group("roadward_stop_sites")
	var anchor: Vector3 = world.graph.station_position(site_id)
	var region = world.region_at(Vector2(anchor.x,anchor.z))
	var kind: String = world.graph.station_name(route,number)
	plan = Plan.generate(site_id,kind,"highway",region.id,region.civilization,false)
	plan.compact = true
	plan.title = world.graph.stop_name(site_id)
	plan.residents.resize(1)
	plan.center = _ground(18,-3.6)
	plan.parking = _ground(9.6,0)
	plan.driveway = _ground(4.65,13.2)
	plan.parking_forward = Vector3.FORWARD
	plan.board = _ground(13,4.2)
	plan.service = _ground(13,-4.2)
	steps.append(_bay)
	steps.append(_kiosk.bind(number))
	steps.append(_service)
	steps.append(_staff.bind(false))
	steps.append(finish)

func _ground(x: float, z: float) -> Vector3:
	var p := Vector3(x,0,z)
	p.y = _height(p)
	return p

func _bay() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(world.shapes[0].material)
	var gravel := Color("#af9c80")
	_strip(surface,Vector3(9.6,0,-4.1),Vector3(9.6,0,4.1),2.3,gravel,.054)
	for side in [-1,1]:
		_strip(surface,Vector3(4.65,0,13.2*side),Vector3(9.6,0,2.45*side),2.3,gravel,.068)
		_strip(surface,Vector3(9.6+side*1.6,0,-2.8),Vector3(9.6+side*1.6,0,2.8),.065,CREAM,.079)
	_strip(surface,Vector3(13.7,0,-5),Vector3(13.7,0,5),1.93,gravel,.053)
	surface.generate_normals()
	var paving := MeshInstance3D.new()
	paving.mesh = surface.commit()
	add_child(paving)

func _kiosk(number: int) -> void:
	var at := _ground(16,0)
	var trim: Color = plan.trim
	var roof: Color = plan.roof
	var width := 3.2 if plan.building%2 else 4.2
	var back := at+Vector3(1.05,1.22,0)
	box(back,Vector3(.15,2.52,width),WOOD,true)
	for side in [-1,1]:
		var z: float = side*(width*.5-.08)
		if plan.building<2:
			box(at+Vector3(.33,1.22,z),Vector3(1.4,2.52,.15),trim,true)
			box(at+Vector3(.34,1.6,z+side*.08),Vector3(.92,.74,.03),METAL)
		else:
			box(at+Vector3(-.57,1.22,z),Vector3(.17,2.52,.17),WOOD,true)
		box(at+Vector3(-.71,.41,z*.67),Vector3(.3,.82,.22),METAL)
		box(at+Vector3(-.25,2.31,z),Vector3(2.4,.15,.15),trim)
	box(at+Vector3(-.71,.88,0),Vector3(.75,.15,width-.24),WOOD,true,"supplies")
	box(at+Vector3(-.34,2.57,0),Vector3(3.43,.21,width+.6),roof)
	box(at+Vector3(-2.01,2.52,0),Vector3(.15,.43,width+.6),METAL)
	wall_label(at+Vector3(-2.1,2.52,0),-PI/2,tr(plan.title).to_upper(),.008)
	for i in 5:
		box(at+Vector3(.86,1.09+i*.18,.52),Vector3(.3,.12,.64),trim if i%2 else CREAM)
	var board: Vector3 = plan.board
	box(board+Vector3.UP*1.75,Vector3(.14,3.5,.14),WOOD,true)
	box(board+Vector3.UP*3.1,Vector3(2.4,.84,.16),METAL,true)
	for side in [-1,1]:
		wall_label(board+Vector3(0,3.1,side*.091),PI if side<0 else 0,"P  •  %d" % number,.017)
	box(board+Vector3(-.12,1.48,0),Vector3(.1,1.05,1.59),roof,true,"noticeboard")
	wall_label(board+Vector3(-.18,1.72,0),-PI/2,tr("Дорожная почта"),.0048)
	for i in 3:
		box(board+Vector3(-.18,1.3,(i-1)*.43),Vector3(.02,.38,.32),CREAM if i%2 else trim)
	var context := {"kind":plan.type,"biome":plan.biome,"civilization":plan.civilization,"inhabited":plan.inhabited}
	plan.sockets = {"table_tin":["shelf",Vector3(-.71,1.11,-.68)],"counter_right":["counter",Vector3(-.71,1.11,.68)]}
	for slot: String in plan.sockets:
		_slot(at+plan.sockets[slot][1],slot,plan.sockets[slot][0],context)

func _service() -> void:
	var p: Vector3 = plan.service
	match plan.type:
		"Заправка":
			box(p+Vector3.UP*.83,Vector3(.72,1.67,.88),ROOF,true,"pump")
			box(p+Vector3(-.38,1.23,0),Vector3(.05,.49,.79),METAL)
			wall_label(p+Vector3(-.41,1.23,0),-PI/2,"АИ-92",.005)
			for z in [-.47,.47]:
				box(p+Vector3(0,.72,z),Vector3(.1,1.04,.08),METAL)
		"Гараж":
			box(p+Vector3.UP*.74,Vector3(.8,1.48,1.63),METAL,true,"workbench")
			for i in 4:
				box(p+Vector3(-.4,.21+i*.33,0),Vector3(.08,.27,1.48),ROOF)
				box(p+Vector3(-.46,.21+i*.33,0),Vector3(.05,.04,.5),CREAM)
		"Лагерь":
			world._put(batches,1,p+Vector3.UP*.46,Vector3(.73,.94,.73),Color("#ffac58"))
			world._block(self,p+Vector3.UP*.46,Vector3(.82,.92,.82),"fire")
			for i in 8:
				world._put(batches,2,p+Vector3(cos(i*TAU/8)*.55,.14,sin(i*TAU/8)*.55),Vector3(.35,.29,.32),METAL)
		"Кафе":
			box(p+Vector3.UP*.56,Vector3(.79,1.12,1.08),METAL,true,"stove")
			box(p+Vector3(-.4,.55,0),Vector3(.035,.48,.68),ROOF)
			box(p+Vector3(.22,1.81,.32),Vector3(.19,1.43,.2),METAL)
			world._put(batches,2,p+Vector3(-.1,1.29,-.13),Vector3(.43,.45,.43),CREAM)
		"Ферма","Рыбацкий домик":
			box(p+Vector3.UP*.48,Vector3(.86,.95,1.36),WOOD,true,"supplies" if plan.type=="Ферма" else "fishing")
			for i in 4:
				if plan.type=="Ферма":
					world._put(batches,2,p+Vector3(0,1.02,i*.32-.48),Vector3(.3,.31,.3),Color("#da884a"))
				else:
					world._put(batches,0,p+Vector3(.28,1.18,i*.33-.48),Vector3(.05,2.36,.05),CREAM,0,(i-1.5)*.11)
		_:
			box(p+Vector3.UP*.48,Vector3(.66,.16,2.35),WOOD,true,"chair")
			for z in [-.85,.85]:
				box(p+Vector3(0,.23,z),Vector3(.39,.46,.17),METAL)
			if plan.type=="Метеопост":
				box(p+Vector3(.66,1.95,0),Vector3(.09,3.96,.09),METAL,true)
				for i in 5:
					box(p+Vector3(.66,3.7-i*.06,i*.25),Vector3(.23,.48-.05*i,.26),ROOF if i%2 else CREAM)
