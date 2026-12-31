extends RefCounted
## Mechanical parts follow the state locally. Rebuild only the shell when
## changing vehicles. The key and stalks live in the shared cabin.

const State := preload("res://scripts/vehicle/vehicle_state.gd")
const Splashes := preload("res://scripts/vehicle/road_splashes.gd")
const SIDES := ["Left", "Right"]
var doors: Array[Node3D] = []
var panes: Array[MeshInstance3D] = []
var _mud_panels := [[],[]]
var _door_angles := Vector4.ZERO
var pane_y := PackedFloat32Array()
var blades: Array[Node3D] = []
var _sweep := 0.0
var _pause := 0.0
var _cap: Node3D
var _refueling := preload("res://scripts/vehicle/refueling.gd").new()
var _hatch: Node3D
var _gate_offset := Vector3.ZERO
var _authored := false
var _finishes := {}
var _tail: StandardMaterial3D
var _last_speed := 0.0
var _stopping := 0.0
var _key: Node3D
var _handbrake: Node3D
var _light_stalk: Node3D
var _wiper_stalk: Node3D
var _tray: Node3D
var _disc: Node3D
var _tape: Node3D
var _tuner: Node3D
var _button: Node3D
var _previous: Node3D
var _tray_rest := 0.0
var _power_rest := 0.0
var _previous_rest := 0.0
var _clutch: Node3D
var _track_label: Label3D
var _backwards := false
var _track_pulse := 0.0
var _hood_angle := 0.0
var _lift := 0.0

func _pivot(parent: Node3D, label: String, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = label
	node.position = at
	parent.add_child(node)
	return node

func _marker(parent: Node3D, label: String, at: Vector3) -> Marker3D:
	var node := Marker3D.new()
	node.name = label
	node.position = at
	parent.add_child(node)
	return node

func _target(car, parent: Node3D, action: String, at: Vector3, radius := .055) -> Marker3D:
	var marker := _marker(parent,"Aim_"+action.replace("/","_"),at)
	marker.set_meta("aim_radius",radius)
	car._vehicle_targets["vehicle/"+action] = marker
	return marker

func finish(kind: String) -> ShaderMaterial:
	if not _finishes.has(kind):
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/vehicle/wagon_finish.gdshader")
		mat.set_shader_parameter("metal",kind=="Metal")
		mat.set_shader_parameter("backlit",kind=="Dial")
		_finishes[kind] = mat
	return _finishes[kind]

func build_shell(car, imported: Node3D = null) -> void:
	doors.clear()
	panes.clear()
	pane_y.clear()
	blades.clear()
	_mud_panels = [[],[]]
	_lift = 0.0
	_hood_angle = 0.0
	_authored = imported!=null
	_tail = null
	_build_stereo(car,imported.get_node("Stereo") if imported else null)
	if imported:
		_bind_frame(car,imported)
		return
	var camper := car._shell.get_node_or_null("Camper") as Node3D
	var frame: Node3D = camper if camper else car._shell
	for side in 2:
		var sign_x := float(side * 2 - 1)
		var suffix: String = SIDES[side]
		if camper:
			# The source shell has full-length trim, paint and dirt strips.
			# Retain the anchors and divide the skins at the door seams.
			for prefix in ["PaintLower", "Trim", "Mud"]:
				var strip := camper.get_node(prefix+suffix) as MeshInstance3D
				strip.position.z = -1.60
				strip.scale.z = .94
				if prefix == "Mud": _mud_panels[side].append(strip)
			_skin(car,frame,sign_x,1.82,2.07)
			_skin(car,frame,sign_x,.205,.44)
		else:
			_skin(car,frame,sign_x,-2.07,-1.0)
			_skin(car,frame,sign_x,1.58,2.07)
			_skin(car,frame,sign_x,.22,.27)
		car._part(frame,Vector3(sign_x*.922,.62,.08),Vector3(.09,.09,2.9),car._material("#303a39"))
	for i in 4:
		var side := -1 if i%2 == 0 else 1
		var rear := i >= 2
		var start := (.44 if rear else -1.13) if camper else (.27 if rear else -1.0)
		var end := (1.82 if rear else .205) if camper else (1.58 if rear else .22)
		var hinge := _pivot(frame,"Door%d"%i,Vector3(side*.925,0,start))
		var length := end - start
		var half := length * .5
		doors.append(hinge)
		_skin(car,hinge,side,0.008,length-.008,.925)
		var suffix: String = SIDES[i%2]
		var glass: MeshInstance3D
		if camper:
			var moving := ["Door","Stripe"] if rear else ["PaintMirror","MirrorArm"]
			for prefix in moving:
				var part := camper.get_node(prefix+suffix) as MeshInstance3D
				part.reparent(hinge)
				if rear:
					part.position.z = half
					part.scale.z = length-.02
			glass = camper.get_node(("WindowRear" if rear else "Window")+suffix)
			glass.reparent(hinge)
		else:
			glass = car._part(hinge,Vector3(-side*.055,1.43,half),Vector3(.05,.59,length-.05),car._material("#49605e"))
			car._windows.append(glass)
			if not rear:
				var mirror: Vector3 = car.config.left_mirror * Vector3(-side,1,1)
				car._part(hinge,mirror-hinge.position,Vector3(.2,.12,.18),car._paint)
		panes.append(glass)
		pane_y.append(glass.position.y)
		var top := 1.405 if camper and rear else 1.1
		var handle := Vector3(side*.072,.99,length-.18)
		car._part(hinge,handle,Vector3(.042,.04,.155),car._material("#d7cead"))
		car._part(hinge,Vector3(-side*.058,.934,half),Vector3(.065,.345,length-.065),car._material("#865539"))
		car._part(hinge,Vector3(-side*.125,.97,half),Vector3(.10,.065,.40),car._material("#3a4039"))
		car._part(hinge,Vector3(-side*.11,1.072,half-.18),Vector3(.03,.031,.13),car._material("#c9c4a8"))
		car._part(hinge,Vector3(-side*.04,top,half),Vector3(.098,.036,length-.01),car._material("#303a39"))
		car._part(hinge,Vector3(-side*.047,(top+1.79)*.5,length-.027),Vector3(.062,1.79-top,.032),car._material("#303a39"))
		_target(car,hinge,"door/%d"%i,handle,.13)
		_target(car,hinge,"window/%d"%i,Vector3(-side*.12,1.072,half-.18),.082)
		var marker := _marker(frame,"Seat%d"%i,car.seat_position(i))
		_marker(marker,"Entry",car.seat_entry(i)-marker.position)
	for panels in _mud_panels:
		Splashes.attach_side(frame,panels,doors,car.config.wheelbase_m,car._splashes)
	_build_wipers(car,frame,camper != null)
	_cap = _pivot(frame,"FuelCap",Vector3(-.995,.962,1.76))
	car._part(frame,Vector3(-.986,.962,1.835),Vector3(.014,.153,.163),car._material("#303a39"))
	var intake: MeshInstance3D = car._part(frame,Vector3(-.997,.962,1.835),Vector3(.05,.02,.05),car._material("#879387"),car._wheel_mesh)
	intake.rotation.z = PI*.5
	car._part(_cap,Vector3(-.017,0,.075),Vector3(.018,.14,.15),car._paint)
	_target(car,_cap,"fuel_cap",Vector3(-.035,0,.075),.14)
	_target(car,car._hood,"hood",car._hood_edge+Vector3(.39,.075,.14),.265)
	# Cargo targeting uses the logical end position as soon as the action
	# succeeds, so a moving lid never intercepts the following stow command.
	_hatch = car.hatch.duplicate() as MeshInstance3D
	_hatch.name = "MovingHatch"
	car.hatch.get_parent().add_child(_hatch)
	car.hatch.hide()
	_target(car,_hatch,"trunk",Vector3.ZERO,.21)

func _bind_frame(car, frame: Node3D) -> void:
	# All moving parts and handles are relative to their Blender pivots.
	for i in 4:
		var hinge: Node3D = frame.get_node("Door%d"%i)
		doors.append(hinge)
		var pane: MeshInstance3D = hinge.get_node("WindowDoor%d"%i)
		panes.append(pane)
		pane_y.append(pane.get_aabb().position.y)
		_target(car,hinge.get_node("Handle%d"%i),"door/%d"%i,Vector3.ZERO,.13)
		_target(car,hinge.get_node("Crank%d"%i),"window/%d"%i,Vector3.ZERO,.082)
		var seat := _marker(frame,"Seat%d"%i,car.seat_position(i))
		_marker(seat,"Entry",car.seat_entry(i)-seat.position)
		# Dirt only on flat sheet metal. Leave the wheel openings clear.
		var side := -1.0 if i%2==0 else 1.0
		var depth := .59 if i>=2 else 1.066
		var dirt: MeshInstance3D = car._part(hinge,Vector3(side*.0545,.757,depth*.5+.013),Vector3(.002,.36,depth),car._dirt)
		_mud_panels[i%2].append(dirt)
	for i in 2:
		var side := -1.0 if i==0 else 1.0
		for end in [-1,1]:
			var dirt: MeshInstance3D = car._part(frame,Vector3(side*.9795,.712,1.929*end),Vector3(.002,.435,.119),car._dirt)
			_mud_panels[i].append(dirt)
		Splashes.attach_side(frame,_mud_panels[i],doors,car.config.wheelbase_m,car._splashes)
	_build_wipers(car,frame,false)
	_cap = frame.get_node("FuelCap")
	_target(car,_cap,"fuel_cap",Vector3(-.035,0,.075),.14)
	_target(car,car._hood,"hood",car._hood_edge+Vector3(.39,.075,.14),.265)
	_hatch = frame.get_node("Tailgate")
	_gate_offset = car.hatch.position-_hatch.position
	_target(car,_hatch.get_node("Lift"),"trunk",Vector3.ZERO,.21)
	_tail = car._material("#c42c23")
	_tail.emission_enabled = true
	_tail.emission = Color("#ff3020")
	_stopping = 0.0
	_last_speed = 0.0

func sync_hatch_target(car) -> void:
	# The logical lid always snaps to the requested position, including in co-op.
	var angle: float = car.config.hatch_angle if car.trunk_open else 0.0
	car.hatch.rotation.x = car._hatch_angle + angle
	if _authored:
		car.hatch.position = _hatch.position+_gate_offset.rotated(Vector3.RIGHT,angle)
	else:
		car.hatch.position.y = car._hatch_height + (car.config.hatch_lift if car.trunk_open else 0.0)

func _skin(car, parent: Node3D, side: float, start: float, end: float, origin := 0.0) -> void:
	var center := (start+end)*.5
	var length := end-start
	car._part(parent, Vector3(side*(.925-origin),.83,center), Vector3(.09,.51,length), car._paint)
	car._part(parent, Vector3(side*(.98-origin),.905,center), Vector3(.03,.047,length), car._material("#e3d8b8"))
	var panel: MeshInstance3D = car._part(parent,Vector3(side*(.977-origin),.77,center),Vector3(.013,.42,length),car._dirt)
	_mud_panels[0 if side < 0 else 1].append(panel)

func _build_wipers(car, shell: Node3D, camper: bool) -> void:
	var base := _pivot(shell,"Wipers", Vector3(0,1.155,-1.276 if camper else -1.169))
	base.rotation.x = .29
	var rubber: Material = car._material("#293133")
	for i in 2:
		var blade := _pivot(base,"Arm%d"%i,Vector3(-.79+i*.78,0,0))
		blades.append(blade)
		car._part(blade,Vector3(.19,0,0),Vector3(.38,.009,.012),rubber)
		car._part(blade,Vector3(.45,.018,0),Vector3(.47,.018,.014),rubber)

func build_controls(car) -> void:
	var body: Node3D = car._body
	var trim: Material = car._material("#c9c4a8")
	var rubber: Material = car._material("#293133")
	_handbrake = _pivot(body,"Handbrake",Vector3(-.093,.924,.073))
	car._part(_handbrake,Vector3(0,.01,-.081),Vector3(.023,.026,.162),trim)
	car._part(_handbrake,Vector3(0,.01,-.193),Vector3(.04,.044,.116),rubber)
	car._part(_handbrake,Vector3(0,.01,-.257),Vector3(.023,.025,.02),trim)
	_target(car,_handbrake,"handbrake",Vector3(0,.01,-.193),.075)
	_key = _pivot(body,"Ignition",Vector3(-.282,1.093,-.57))
	car._part(_key,Vector3(0,0,.017),Vector3(.017,.014,.078),trim)
	car._part(_key,Vector3(0,0,.065),Vector3(.057,.035,.025),rubber)
	var ignition := _target(car,_key,"accessory",Vector3(0,0,.055),.065)
	for id in ["ignition","start","stop"]: car._vehicle_targets["vehicle/"+id] = ignition
	for side in [-1,1]:
		var stalk := _pivot(body,"LightSwitch" if side < 0 else "WiperSwitch",Vector3(-.44,1.117,-.534))
		if side < 0: _light_stalk = stalk
		else: _wiper_stalk = stalk
		car._part(stalk,Vector3(.105*side,0,0),Vector3(.21,.013,.012),trim)
		car._part(stalk,Vector3(.21*side,0,0),Vector3(.076,.03,.029),rubber)
		_target(car,stalk,"lights" if side < 0 else "wipers",Vector3(.215*side,0,0),.058)
	_clutch = _pivot(body,"Clutch",Vector3(-.59,.78,-.78))
	car._part(_clutch,Vector3.ZERO,Vector3(.068,.1,.027),rubber).rotation.x = -.39

func _camper_stereo(car, player: Node3D) -> void:
	var trim: Material = car._material("#c9c4a8")
	var rubber: Material = car._material("#293133")
	car._part(player,Vector3.ZERO,Vector3(.27,.1,.025),car._material("#3a4039"))
	car._part(player,Vector3(0,.013,.016),Vector3(.16,.026,.008),car._material("#a7af86"))
	_tray = _pivot(player,"MediaTray",Vector3(0,-.026,.018))
	car._part(_tray,Vector3(0,0,-.06),Vector3(.144,.012,.123),rubber)
	car._part(_tray,Vector3.ZERO,Vector3(.145,.013,.01),trim)
	_disc = _pivot(_tray,"CompactDisc",Vector3(0,.007,-.065))
	car._part(_disc,Vector3.ZERO,Vector3(.056,.002,.056),trim,car._wheel_mesh)
	car._part(_disc,Vector3(0,.0015,0),Vector3(.014,.001,.014),rubber,car._wheel_mesh)
	_tape = _pivot(_tray,"Cassette",Vector3(0,.013,-.064))
	car._part(_tape,Vector3.ZERO,Vector3(.1,.011,.063),rubber)
	car._part(_tape,Vector3(0,.006,0),Vector3(.092,.002,.042),trim)
	for side in [-1,1]:
		car._part(_tape,Vector3(side*.021,.008,0),Vector3(.008,.002,.008),rubber,car._wheel_mesh)
	_button = _pivot(player,"Power",Vector3(-.109,0,.027))
	_tuner = _pivot(player,"Tuner",Vector3(.107,0,.027))
	_previous = _pivot(player,"Previous",Vector3(-.056,.014,.027))
	for knob in [_button,_tuner]:
		car._part(knob,Vector3.ZERO,Vector3(.02,.031,.02),trim,car._wheel_mesh).rotation.x = PI/2
		car._part(knob,Vector3(0,.009,.019),Vector3(.003,.01,.004),rubber)
	_pivot(player,"Display",Vector3(0,.013,.022))

func _build_stereo(car, player: Node3D) -> void:
	if player:
		_button = player.get_node("Power")
		_tuner = player.get_node("Tuner")
		_previous = player.get_node("Previous")
		_tray = player.get_node("MediaTray")
		_disc = _tray.get_node("CompactDisc")
		_tape = _tray.get_node("Cassette")
	else:
		player = _pivot(car._shell,"Stereo",car.config.radio)
		_camper_stereo(car,player)
	car._player = player
	# All travel is relative to the authored pivot, including the moving aim target.
	_tray_rest = _tray.position.z
	_power_rest = _button.position.z
	_previous_rest = _previous.position.z
	_target(car,_tray,"tray",Vector3.ZERO,.026)
	_target(car,_button,"radio",Vector3.ZERO,.032)
	_target(car,_tuner,"next_track",Vector3.ZERO,.032)
	_target(car,_previous,"prev_track",Vector3.ZERO,.030)
	_track_label = Label3D.new()
	_track_label.font_size = 48 if _authored else 32
	_track_label.outline_size = 0
	_track_label.pixel_size = .00055
	_track_label.modulate = Color("#ffde97") if _authored else Color("#20342b")
	_track_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.get_node("Display").add_child(_track_label)
	_track_pulse = 0.0
	_update_stereo(car,1.0)

func press_track(direction: int) -> void:
	_backwards = direction<0
	_track_pulse = .2

func update(car, dt: float) -> void:
	var state: State = car.vehicle_state
	var angles := Vector4.ZERO
	for i in 4:
		angles[i] = state.doors[i].angle * (-1 if i%2 == 0 else 1)
		doors[i].rotation.y = angles[i]
		if _authored:
			# Shorten the pane along the sloped frame at its sill. Sliding
			# the entire glass down would poke through the rear wheel arch.
			var dy: float = minf(state.windows[i],.999)
			var shift := Vector3((-.15 if i%2==0 else .15)*dy,-dy,0)
			var basis := Basis(Vector3.RIGHT,Vector3.UP+shift,Vector3.BACK)
			panes[i].transform = Transform3D(basis,-shift*pane_y[i])
		else:
			panes[i].position.y = pane_y[i] - state.windows[i] * panes[i].scale.y
	if angles != _door_angles:
		_door_angles = angles
		car._splashes.set_shader_parameter("door_angles",angles)
	_lift = move_toward(_lift,float(state.trunk),dt/.46)
	if _authored:
		var speed: float = absf(car.speed)
		_stopping = .18 if _last_speed-speed>2.6*dt else maxf(0,_stopping-dt)
		_last_speed = speed
		_tail.emission_energy_multiplier = 1.35 if _stopping>0 else (.39 if state.lights!="off" else 0.0)
	else:
		_hatch.position.y = car._hatch_height + car.config.hatch_lift * smoothstep(0,1,_lift)
	_hatch.rotation.x = car._hatch_angle + car.config.hatch_angle * smoothstep(0,1,_lift)
	_hood_angle = move_toward(_hood_angle,1.1 if state.hood else 0.0,dt*2.35)
	car._hood.rotation.x = car._hood_angle + _hood_angle
	var filling := _refueling.update(car)
	_cap.rotation.y = move_toward(_cap.rotation.y,-1.3 if state.fuel_cap or filling else 0.0,dt*4.4)
	_handbrake.rotation.x = move_toward(_handbrake.rotation.x,.58 if state.handbrake else .08,dt*2.6)
	var angle := float(State.IGNITION.find(state.ignition)) * -.44
	_key.rotation.z = move_toward(_key.rotation.z,angle,dt*5.2)
	_light_stalk.rotation.z = move_toward(_light_stalk.rotation.z,-.12 * State.LIGHTS.find(state.lights),dt*2.8)
	_wiper_stalk.rotation.z = move_toward(_wiper_stalk.rotation.z,.12 * State.WIPERS.find(state.wipers),dt*2.8)
	_clutch.visible = car.config.transmission_type == "manual"
	var pressing: bool = car.driver.active_action == "shift"
	_clutch.position.z = move_toward(_clutch.position.z,-.87 if pressing else -.78,dt*.57)
	_update_stereo(car,dt)
	_update_wipers(dt,state.wipers if state.ignition != "off" else "off")

func _update_stereo(car, dt: float) -> void:
	var state: State = car.vehicle_state
	_tray.position.z = move_toward(_tray.position.z,_tray_rest+(.135 if state.tray else 0.0),dt*.39)
	_disc.visible = not state.music.media_id.is_empty() and state.music.format == "disc"
	_tape.visible = not state.music.media_id.is_empty() and state.music.format == "cassette"
	_button.position.z = move_toward(_button.position.z,_power_rest-(.006 if state.music.playing else 0.0),dt*.09)
	_track_pulse = maxf(0.0,_track_pulse-dt)
	var stroke := sin(_track_pulse*PI/.2)
	_previous.position.z = _previous_rest-(.004*stroke if _backwards else 0.0)
	_tuner.rotation.z = 0.0 if _backwards else -.75*stroke
	var text := ("FM" if state.music.media_id.is_empty() else ("MC" if state.music.format == "cassette" else "CD")) + "  %02d" % (state.music.track+1)
	if not state.music.playing: text = "—" if state.ignition != "off" else ""
	if _track_label.text != text: _track_label.text = text

func _update_wipers(dt: float, mode: String) -> void:
	if mode != "intermittent": _pause = 0.0
	_pause = maxf(0.0,_pause-dt)
	if _pause == 0.0 and (mode != "off" or _sweep > 0.0):
		_sweep += dt / (.73 if mode == "fast" else 1.17)
		if _sweep >= 1.0:
			_sweep = _sweep-1.0 if mode=="fast" else 0.0
			if mode=="intermittent": _pause = 2.4
	for blade in blades: blade.rotation.z = .735 * (1.0-cos(_sweep * TAU))
