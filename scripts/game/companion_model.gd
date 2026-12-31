extends Node3D
## Feet are the origin. Poses change the joints only, so a client can animate
## between network samples without disturbing the authoritative root transform.

var _body := Node3D.new()
var _head := Node3D.new()
var _tail := Node3D.new()
var _legs: Array[Node3D] = []
var _ears: Array[Node3D] = []
var _eyes: Array[Node3D] = []
var _materials := {}
var _round := SphereMesh.new()
var _ear := CylinderMesh.new()
var _time := 0.0
var _stride := 0.0
var _sit := 0.0
var _lie := 0.0
var _lower := 0.0
var _pace := 0.0
var _look_up := 0.0
var _storm := 0.0
var _music := 0.0

func _piece(parent: Node3D, at: Vector3, size: Vector3, color: String, mesh: Mesh = _round) -> MeshInstance3D:
	if not _materials.has(color):
		var surface := StandardMaterial3D.new()
		surface.albedo_color = Color(color)
		surface.roughness = 0.94
		_materials[color] = surface
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = _materials[color]
	piece.position = at
	piece.scale = size
	if size.length_squared() < .05: piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(piece)
	return piece

func build(cat: bool) -> void:
	_round.radial_segments = 10
	_round.rings = 5
	_ear.radial_segments = 5
	_ear.top_radius = .025
	_ear.bottom_radius = .5
	_ear.height = 1.0
	var fur := "34313e" if cat else "ece3cf"
	var coat := "423e4b" if cat else "b6a895"
	var soft := "605866" if cat else "fff5e3"
	var ink := "15141e"
	var eye_color := "f3c557" if cat else "6296a6"
	add_child(_body)
	add_child(_head)
	add_child(_tail)
	_piece(_body,Vector3.ZERO,Vector3(.34,.36,.83),fur)
	_piece(_body,Vector3(0,.085,.025),Vector3(.32,.23,.69),coat)
	_piece(_body,Vector3(0,.035,-.235),Vector3(.36,.44,.32),fur)
	_piece(_body,Vector3(0,.012,-.30),Vector3(.25,.36,.25),soft)
	_piece(_head,Vector3(0,.055,-.025),Vector3(.34,.094,.32),"a4392e")
	_piece(_head,Vector3(0,-.013,-.19),Vector3(.065,.085,.03),"f0bb58")
	_piece(_head,Vector3(0,.19,-.065),Vector3(.405,.345,.33),fur)
	_piece(_head,Vector3(0,.24,-.092),Vector3(.38,.275,.31),coat)
	_piece(_head,Vector3(0,.155,-.145),Vector3(.37,.26,.23),fur)
	var nose := -.285 if cat else -.385
	for side: int in [-1,1]:
		var ear := _piece(_head,Vector3(side*.134,.38,-.048),Vector3(.187,.211,.14),fur,_ear)
		ear.rotation.z = -side*.27
		_piece(ear,Vector3(0,-.04,-.23),Vector3(.67,.67,.67),"cc8678",_ear)
		_ears.append(ear)
		var eye := _piece(_head,Vector3(side*.094,.198,-.242),Vector3(.065,.077,.034),eye_color)
		eye.rotation.y = -side*.42
		_piece(eye,Vector3(0,0,-.32),Vector3(.39 if cat else .67,.82,1),ink)
		_piece(eye,Vector3(-.12,.166,-.78),Vector3(.22,.2,.3),"fffbee")
		_eyes.append(eye)
		_piece(_head,Vector3(side*.049,.125,(nose-.167)*.5),Vector3(.126,.101,.132 if cat else .226),soft)
		for back: int in [0,1]:
			var leg := Node3D.new()
			add_child(leg)
			_legs.append(leg)
			_piece(leg,Vector3(0,-.056,0),Vector3(.159,.245,.21 if back else .152),fur)
			_piece(leg,Vector3(0,-.23,.019),Vector3(.099,.245,.10),fur)
			_piece(leg,Vector3(0,-.323,-.017),Vector3(.117,.103,.155),soft)
	_piece(_head,Vector3(0,.144,nose),Vector3(.08,.053,.054),ink)
	var length := .084 if cat else .063
	for index in 6:
		var angle := index*.19 if cat else index*.51
		var width := .071 if cat else .146-index*.008
		var point := Vector3.ZERO
		for j in index: point += Vector3(0,sin(j*.19 if cat else j*.51),cos(j*.19 if cat else j*.51))*length
		var tuft := _piece(_tail,point,Vector3(width,width,.162),soft if index>3 else coat)
		tuft.rotation.x = -angle
	pose("sit",0.0,1.0)

func pose(mode: String, speed: float, dt: float, storm := false, music := false) -> void:
	_time += dt
	_storm = move_toward(_storm,1.0 if mode=="ride" and storm else 0.0,dt*4.0)
	_music = move_toward(_music,1.0 if mode=="ride" and music and not storm else 0.0,dt*3.0)
	_stride += speed * 7.25 * dt
	_pace = move_toward(_pace,clampf(speed*.56,0,1),dt*6.0)
	_sit = move_toward(_sit,1.0 if mode in ["sit","ride","pat"] else 0.0,dt*4.0)
	_lie = move_toward(_lie,1.0 if mode=="sleep" else 0.0,dt*3.0)
	_lower = move_toward(_lower,1.0 if mode in ["eat","drink","search"] else 0.0,dt*5.0)
	_look_up = move_toward(_look_up,.58 if mode in ["wait","sit","pat"] else .0,dt*3.0)
	var leap := mode=="jump"
	var excited := mode in ["warn","pat"]
	var breath := sin(_time*2.7)*.006
	var step := sin(_stride)*_pace
	var height := .416 - _lie*.235 - _sit*.099 + absf(step)*.034 + breath
	_body.position = Vector3(0,height,.046*_sit)
	_body.rotation.x = .55*_sit - _lower*.139 - step*.043
	_head.position = Vector3(0,height+.121+.106*_sit-.175*_lower-.082*_lie,-.28+.119*_sit)
	_head.rotation.x = _look_up -1.08*_lower + sin(_time*12.0)*_lower*.135 + (.17 if mode=="warn" else 0.0) - .29*_lie
	_head.rotation.y = sin(_time*1.6)*.11+.62*_lie
	_head.rotation.z = sin(_time*4.0)*(.23 if excited else .038)
	# Crouch and pin the ears in bad weather. Keep both reactions local
	# to the joints so they never move the passenger's seat anchor.
	_head.position.y -= .064*_storm
	_head.rotation.x += sin(_time*7.0)*.115*_music - .19*_storm
	_head.rotation.y += sin(_time*2.7)*.32*_storm
	for i in _legs.size():
		var back := i%2
		var leg := _legs[i]
		leg.position = Vector3(-.109 if i < 2 else .109,height-.041+(.066*_sit if not back else -.096*_sit),.244 if back else -.216)
		leg.rotation.x = (1.24 if back else .071)*_sit + _lie*1.51
		if leap: leg.rotation.x += -.69 if back else .97
		else: leg.rotation.x += step * (.58 if i in [0,3] else -.58)
		leg.position.y += maxf(0.0,cos(_stride)*(.042 if i in [0,3] else -.042))*_pace
	_tail.position = Vector3(0,height-.13*_sit,.321)
	_tail.rotation.x = -.35 + .35*_lie - .15*step
	_tail.rotation.y = sin(_time*(10.0 if excited else 3.2))*(.77 if excited else .36) + 1.55*_lie
	_tail.rotation.y += sin(_time*7.0)*.34*_music
	for i in 2:
		_ears[i].rotation.x = (.23 if mode=="warn" else -.18) + sin(_time*2+i)*.047 + .98*_storm
		_eyes[i].scale.y = .077*(.12 if _lie>.6 or fmod(_time,4.7)<.094 else 1.0)
