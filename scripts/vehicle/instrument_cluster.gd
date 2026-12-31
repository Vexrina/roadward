extends Node3D
## The wagon brings its own scales and pointer pivots from Blender.
## Both dashboards share the same live readouts, warning lights and calibration.
const PAPER := Color("#ffeac0")
const AMBER := Color("#ffb056")
const FACE := Color("#172728")
const RED := Color("#ff6950")
const GREEN := Color("#8ee9aa")
const FADED := Color("#58605c")
const LARGE_ARC := 2.18
const SMALL_ARC := 1.68
const CAPTIONS := {"speed":"км/ч","rpm":"об/мин","fuel":"БАК","oil":"МАСЛО","temperature":"МОТОР","pressure":"гПа"}
const SCALES := {"speed":["0","30","60","90","120"],"rpm":["0","1,5","3","4,5","6"]}
var needles := {}
var readouts := {}
var lamps := {}
var _gear: Label3D
var _cylinder := CylinderMesh.new()
var _tick := BoxMesh.new()
var _palette := {}

func _ink(color: Color) -> StandardMaterial3D:
	if not _palette.has(color):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		_palette[color] = material
	return _palette[color]

func _label(parent: Node3D, at: Vector3, value: String, height: float, color := PAPER) -> Label3D:
	var label := Label3D.new()
	label.text = value
	label.pixel_size = height / 40.0
	label.font_size = 40
	label.outline_size = 4
	label.outline_modulate = FACE
	label.modulate = color
	label.position = at
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(label)
	return label

func _disc(car, parent: Node3D, radius: float, z: float, color: Color) -> void:
	var dial: MeshInstance3D = car._part(parent, Vector3(0,0,z), Vector3(radius,.005,radius), _ink(color), _cylinder)
	dial.rotation.x = PI * .5
	dial.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _ticks(parent: Node3D, radius: float, count: int, arc: float) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = _tick
	batch.instance_count = count
	for i in count:
		var angle := lerpf(arc,-arc,float(i)/(count-1))
		var bold := i%3 == 0
		var basis := Basis(Vector3.BACK, angle)
		var size := Vector3(.045,.15,.02) if bold else Vector3(.027,.088,.02)
		var offset := basis.y*radius*(.79 if bold else .82)+Vector3.BACK*.015
		batch.set_instance_transform(i, Transform3D(basis.scaled_local(size*radius), offset))
		batch.set_instance_color(i,RED if i>=count-2 else (PAPER if bold else Color("#a5c1b2")))
	var marks := MultiMeshInstance3D.new()
	marks.multimesh = batch
	marks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(marks)

func _dial(car, id: String, x: float, radius: float) -> void:
	var dial := Node3D.new()
	dial.name = id.capitalize()
	dial.position.x = x
	add_child(dial)
	_disc(car,dial,radius,.003,Color("#a69d82"))
	_disc(car,dial,radius*.965,.007,Color("#0d191b"))
	_disc(car,dial,radius*.90,.011,FACE)
	var scale_marks: Array = SCALES.get(id,[])
	var major := not scale_marks.is_empty()
	_ticks(dial,radius,13 if major else 7,LARGE_ARC if major else SMALL_ARC)
	for i in scale_marks.size():
		var angle := lerpf(LARGE_ARC,-LARGE_ARC,i/4.0)
		var at := Vector3(-sin(angle)*radius*.53,cos(angle)*radius*.53,.025)
		_label(dial,at,scale_marks[i],.015)
	var needle := Node3D.new()
	needle.name = "Pointer"
	dial.add_child(needle)
	var shaft: MeshInstance3D = car._part(needle,Vector3(0,radius*.35,.021),Vector3(.005,radius*.76,.003),_ink(AMBER))
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc(car,dial,.007,.024,Color("#cba779"))
	needles[id] = needle
	_legend(dial,id,radius,false)

func _legend(dial: Node3D, id: String, radius: float, compact: bool) -> void:
	var major := SCALES.has(id)
	var z := .017 if compact else .026
	var size := .87 if compact else 1.0
	_label(dial,Vector3(0,-radius*.68,z),CAPTIONS[id],(.016 if major else .015)*size,Color("#b7d1c5"))
	var height := (.027 if major else .021)*size
	if compact and id=="rpm": height = .0215
	readouts[id] = _label(dial,Vector3(0,-radius*(.38 if major else .32),z),"",height)

func _signals(parent: Node3D, gear_at: Vector3, first: Vector3, step: float, size: float) -> void:
	_gear = _label(parent,gear_at,"N",.044*size,AMBER)
	for i in 3:
		var id: String = ["handbrake","ignition","lights"][i]
		lamps[id] = _label(parent,first+Vector3.DOWN*i*step,["( P )","ПУСК","ФАРЫ"][i],.022*size)

func _bind_cluster(cluster: Node3D) -> void:
	for id: String in CAPTIONS:
		var suffix := id.capitalize()
		var dial: Node3D = cluster.get_node("Gauge"+suffix)
		needles[id] = dial.get_node("Needle"+suffix)
		var face: MeshInstance3D = dial.get_node("DialGauge"+suffix)
		_legend(dial,id,face.get_aabb().size.x*.5,true)
	_signals(cluster.get_node("Signals"),Vector3(0,.057,.011),Vector3(0,.029,.011),.020,.87)

func build(car, cluster: Node3D) -> void:
	name = "Instruments"
	if cluster:
		_bind_cluster(cluster)
		return
	position = Vector3(0,1.306,-.709)
	rotation.x = -.514
	_cylinder.top_radius = 1.0
	_cylinder.bottom_radius = 1.0
	_cylinder.height = 1.0
	_cylinder.radial_segments = 40
	_cylinder.rings = 0
	_tick.size = Vector3.ONE
	var marks := _ink(Color.WHITE)
	marks.vertex_color_use_as_albedo = true
	_tick.material = marks
	var base: Material = car._material("#303a39")
	car._part(self,Vector3(-.311,0,-.041),Vector3(1.079,.226,.083),base)
	car._part(self,Vector3(-.311,.116,-.021),Vector3(1.104,.017,.106),base)
	car._part(self,Vector3(-.311,-.111,.004),Vector3(1.077,.006,.007),car._material("#b79762"))
	_dial(car,"speed",-.61,.1)
	_dial(car,"rpm",-.27,.1)
	_dial(car,"fuel",-.777,.063)
	_dial(car,"oil",-.103,.061)
	_dial(car,"temperature",.025,.061)
	_dial(car,"pressure",.153,.063)
	_signals(self,Vector3(-.44,.076,.01),Vector3(-.44,.034,.012),.028,1.0)

func _reading(id: String, amount: float, value: String, warning := false) -> void:
	var pointer: Node3D = needles[id]
	var arc := LARGE_ARC if id in ["speed","rpm"] else SMALL_ARC
	pointer.rotation.z = lerpf(arc,-arc,clampf(amount,0,1))
	var label: Label3D = readouts[id]
	if label.text != value: label.text = value
	label.modulate = RED if warning else PAPER

func update(car) -> void:
	var state = car.vehicle_state
	var kph := absf(car.speed)*3.6
	var rpm: float = car._engine_revs()
	var oil: float = car._trip.oil if car._trip else 100.0
	_reading("speed",kph/120.0,str(roundi(kph)))
	_reading("rpm",rpm/car.config.redline_rpm,str(roundi(rpm/50)*50),rpm>car.config.redline_rpm*.92)
	_reading("oil",oil*.01,"%d%%"%roundi(oil),oil<=20)
	_reading("fuel",car.tank_percent*.01,"%d%%"%roundi(car.tank_percent),car.tank_percent<=15)
	_reading("temperature",(state.coolant_c-30.0)/90.0,"%d°"%roundi(state.coolant_c),state.coolant_c>104)
	var gear: String = "R" if state.gear == -1 else ("N" if state.gear == 0 else str(state.gear))
	if _gear.text != gear: _gear.text = gear
	lamps.handbrake.modulate = RED if state.handbrake else FADED
	lamps.ignition.modulate = GREEN if state.engine in ["running","idle"] else (FADED if state.ignition=="off" else AMBER)
	lamps.lights.modulate = Color("#84ccff") if state.lights == "high" else (GREEN if state.lights=="low" else FADED)
