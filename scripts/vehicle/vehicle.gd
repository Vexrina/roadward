extends Node3D
## The chassis moves in world space. Its route address is an oriented edge,
## baked arc length and signed shoulder offset. Highway mileage is derived from Z.

const MAX_SPEED := 32.0
const REVERSE_SPEED := 5.0
const TOWED_MASS_KG := 850.0
const HITCH_LOAD_KG := 65.0
const PAINT_COLORS := [Color("#bb934e"), Color("#628f84"), Color("#bc7054"), Color("#846678")]
const Stable := preload("res://scripts/world/stable_hash.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const VehicleState := preload("res://scripts/vehicle/vehicle_state.gd")
const VehicleActions := preload("res://scripts/vehicle/vehicle_actions.gd")
const InstrumentCluster := preload("res://scripts/vehicle/instrument_cluster.gd")
signal vehicle_notice(text: String)
signal handbrake_wear(amount: float)
var vehicle_state := VehicleState.new()
var handbrake_hold := false
var _brake_pressed := false
var _brake_held := false
var _warning_seconds := 0.0
var passenger_brake := false
var local_seat := 0
var external_pet := false
var _night := false
var _vehicle_targets := {}
var _fittings := preload("res://scripts/vehicle/vehicle_fittings.gd").new()
var road_world: Node3D
var _trip
var loaded_mass := 1350.0
var loaded_center := Vector3.ZERO
var _towing := false
# The hitch supports only part of the unpowered vehicle. Its full mass
# contributes to acceleration and braking, without double-counting the hitch.
var moving_mass: float:
	get: return loaded_mass + (TOWED_MASS_KG - HITCH_LOAD_KG if _towing else 0.0)
var _cargo := preload("res://scripts/vehicle/cargo_view.gd").new()
var _load_revision := -1
var _last_inventory
var _impact_cooldown := 0.0
var _wildlife_kick := 0.0
var _kick_age := 0.0
var _shell := Node3D.new()
var _yaw_rate := 0.0
const RoadSplashes := preload("res://scripts/vehicle/road_splashes.gd")
var _dirt := ShaderMaterial.new()
var _splashes := ShaderMaterial.new()
var _custom_panels := {}
var _album: Resource
var _track: int:
	get: return vehicle_state.music.track
	set(value): vehicle_state.music.track = value
var _station := -1
var _music: AudioStreamPlayer
var music_preview := false
var speed_limit_factor := 1.0
var mouse_sensitivity := 1.0
var stick_sensitivity := 1.0
var invert_y_foot := false
var invert_y_car := false
var invert_x := false
var invert_stick_y := false
var simple_hands := false
var camera_shake_enabled := false
var _rig := preload("res://scripts/vehicle/camera_rig.gd").new()
var _crouching := false
var _still_seconds := 0.0
var _prone_progress := 0.0
var _upgrades: Array[Node3D] = []
var _pet_model := Node3D.new()
var _pet_fur := StandardMaterial3D.new()
var _pet_kind := ""
var _rain_player: AudioStreamPlayer
var environment_sample := {}
var tire_condition := 100.0
var tire_type := "summer"
var _pressure_needle: Node3D
var _player: Node3D
var _pressure_label: Label3D
var _instruments: InstrumentCluster
var _disc: String:
	get: return vehicle_state.music.media_id
	set(value): vehicle_state.music.media_id = value
var _radio_beat := 0
var _beat_elapsed := 0.0
var _bass: AudioStreamPlayer
var _collision_query := PhysicsRayQueryParameters3D.new()
var _chassis_query := PhysicsShapeQueryParameters3D.new()
var driver = preload("res://scenes/driver/driver.tscn").instantiate()
var passenger_view := false
var passengers := preload("res://scripts/vehicle/passengers.gd").new()
var return_to_exterior := false
var doorway_elapsed := 1.0
var doorway_from := Transform3D.IDENTITY
var _transfer_landing := Vector3.ZERO
const DOORWAY_SECONDS := VehicleState.ENTRY_TIME + VehicleState.DOOR_TIME
var remote_driver: Dictionary = {}
var _steering_wheel: Node3D
var _gear_lever := Node3D.new()
var tank_percent := 78.0
const Config = preload("res://scripts/vehicle/vehicle_config.gd")
@export var config: Config = preload("res://scripts/vehicle/wagon.tres")
const DRIVER_EYE := Vector3(-0.44, 1.63, -0.04)
var _wheel_ray := PhysicsRayQueryParameters3D.new()
var _heights := PackedFloat32Array([0, 0, 0, 0])
var _loads := PackedFloat32Array([0, 0, 0, 0])
var _wheel_grip := PackedFloat32Array([1, 1, 1, 1])
var _vertical_speed := 0.0
var _pitch_rate := 0.0
var _roll_rate := 0.0
var _spin := 0.0
var _head_y := 1.49
var actual_steer_angle := 0.0
var wheel_contacts := 0
const WHEELBASE := 2.7

var distance := 0.0:
	get:
		return maxf(0.0, -position.z)
	set(value):
		position.z = -maxf(0.0, value)
		_edge_id = ""
var _edge_id := ""
var _arc_m := 0.0
var _lateral_m := 0.0
var _direction := 1
var travel_budget := INF
var _road_distance := 0.0
var speed := 0.0
var on_foot := false
var exit_pending := false
var cockpit := false
var _active := false
var _steer := 0.0
var traveled_length := 0.0
var _look := Vector2.ZERO
var _walk_pos := Vector3.ZERO
var _jump_speed := 0.0
var _jump_held := false
var _body := Node3D.new()
var _rear_bench: Node3D
var _bed: Node3D
var _hood: Node3D
var _hood_angle := 0.0
var _hood_edge := Vector3.ZERO
var _oil_cap: MeshInstance3D
var _hatch_angle := 0.0
var _hatch_height := 0.0
var _dirt_level := 0.0
var _glass_inside := false
var trunk_open: bool:
	get: return vehicle_state.trunk
	set(value): vehicle_state.trunk = value
var cargo_tray: MeshInstance3D
var hatch: MeshInstance3D
var carried_can: Node3D:
	get: return _cargo.carried_can if _cargo.carried_can else carried_can
var cargo_can: Node3D:
	get: return _cargo.cargo_can if _cargo.cargo_can else cargo_can
var _camera := Camera3D.new()
var _paint := StandardMaterial3D.new()
var _materials := {}
var _box_mesh := BoxMesh.new()
var _wheel_mesh := CylinderMesh.new()
var _wheels: Array[Node3D] = []
var _windows: Array[MeshInstance3D] = []
var _lights: Array[SpotLight3D] = []
var _headlights_ready := false
const Bank := preload("res://scripts/audio/sound_bank.gd")
var shelter := 0.0
var _load_sound: AudioStreamPlayer
var _engine_load := 0.0
var _engine: AudioStreamPlayer
var _radio: AudioStreamPlayer
var _radio_on: bool:
	get: return vehicle_state.music.playing
	set(value): vehicle_state.music.playing = value

func _ready() -> void:
	_bind_gamepad()
	_box_mesh.size = Vector3.ONE
	_wheel_mesh.top_radius = 1.0
	_wheel_mesh.bottom_radius = 1.0
	_wheel_mesh.height = 1.0
	_wheel_mesh.radial_segments = 12
	_wheel_mesh.rings = 0
	_paint.albedo_color = Color("#628f84")
	_paint.roughness = 0.72
	var lens := _material("#ffe9a8")
	lens.emission_enabled = true
	lens.emission = Color("#ffe4ac")
	add_child(_body)
	_body.add_child(_shell)
	_body.add_child(_cargo)
	_body.add_child(passengers)
	_build_car()
	_build_cabin()
	_wheel_ray.collision_mask = 4
	_collision_query.collision_mask = 2
	var hull := BoxShape3D.new()
	hull.size = config.hull_size
	_chassis_query.shape = hull
	_chassis_query.collision_mask = 2
	_chassis_query.margin = 0.025
	add_child(_camera)
	add_child(_rig)
	_rig.attach(_camera, self)
	_body.add_child(driver)
	_apply_config()
	carried_can = _can(_camera, Vector3(0.39,-0.28,-0.72))
	cargo_can = _can(_body, Vector3(0,1.36,1.89))
	_camera.fov = 64.0
	_camera.far = 600.0
	_camera.near = 0.07
	_camera.make_current()
	_update_camera(1.0, false)
	if DisplayServer.get_name() != "headless":
		_setup_audio()

func configure_trip(trip) -> void:
	_trip = trip
	_load_revision = -1
	if config != trip.vehicle_config:
		config = trip.vehicle_config
		_wheels.clear()
		_windows.clear()
		_lights.clear()
		_headlights_ready = false
		_custom_panels.clear()
		_shell.free()
		_shell = Node3D.new()
		_body.add_child(_shell)
		_build_car()
		_apply_config()
	_sync_payload()

func _apply_config() -> void:
	_sync_lights()
	_towing = false
	loaded_mass = config.mass_kg
	loaded_center = Vector3.UP*config.center_of_mass_height
	_rig.chase_offset = config.chase_offset
	_rig.pivot = config.chase_pivot
	_gear_lever.position = config.gear_lever
	driver.configure(config)
	_chassis_query.shape.size = config.hull_size
	_cargo.configure(config,_camera)
	var ignored: Array[RID] = []
	for marker in _cargo.markers: ignored.append(marker.get_rid())
	_chassis_query.exclude = ignored
	_collision_query.exclude = ignored
	_rig.ignore_markers(ignored)

func _sync_payload() -> void:
	if not _trip: return
	var inventory = _trip.inventory
	var towing: bool = _trip.route_task.get("towing",false)
	if _last_inventory != inventory or _load_revision != inventory.revision or _towing != towing:
		_towing = towing
		_last_inventory = inventory
		_load_revision = inventory.revision
		var mass: float = inventory.cargo_mass()
		var hitch := HITCH_LOAD_KG if towing else 0.0
		var drawbar := Vector3(0,.45,config.hull_size.z*.5+.15)
		loaded_mass = config.mass_kg + mass + hitch
		loaded_center = (Vector3.UP*config.center_of_mass_height*config.mass_kg + inventory.cargo_center()*mass + drawbar*hitch)/loaded_mass
		loaded_center.x = clampf(loaded_center.x,-.14,.14)
		if not passenger_view:
			driver.dress(_trip.appearance,inventory.outfit())
	_fittings.sync_hatch_target(self)
	_cargo.display(inventory,on_foot,_camera,trunk_open,_fittings._lift>=.999)
	if not passenger_view:
		driver.carrying = _cargo._hand != null and _cargo._hand.heavy()
		driver.held_item = _cargo._hand.id if driver.carrying else ""
		driver.can_side = int(signf(_cargo.can_rest.origin.x)) if on_foot and _cargo.carried_can else 0

func _align_load(actor) -> void:
	var tipping: bool = actor.can_side!=0 and actor.active_action in ["pour","refuel"]
	if not on_foot or not actor.carrying:
		if _cargo.held.transform != Transform3D.IDENTITY: _cargo.held.transform = Transform3D.IDENTITY
		if not on_foot or not tipping:
			if _cargo.carried_can and _cargo.carried_can.transform!=_cargo.can_rest:
				_cargo.carried_can.transform = _cargo.can_rest
			return
	var model: Node3D = _cargo.carried_can if tipping else _cargo._models.get(_cargo._hand)
	if not model: return
	var target: Transform3D = actor.load_pose(actor.can_side,tipping)
	if not actor.carrying:
		var tilt: float = actor.GESTURE.sample_baked(actor.action_time/actor.action_duration)
		model.transform = _cargo.can_rest.interpolate_with(_cargo.held.global_transform.affine_inverse()*target,tilt)
		return
	_cargo.held.global_transform = target.translated_local(-model.position)

func _setup_audio() -> void:
	Bank.prepare()
	_load_sound = AudioStreamPlayer.new()
	_load_sound.bus = "Ambience"
	_load_sound.stream = Bank.loop("engine_load")
	add_child(_load_sound)
	_engine = AudioStreamPlayer.new()
	add_child(_engine)
	_engine.bus = "Ambience"
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	_music.finished.connect(_next_track)
	add_child(_music)
	_engine.stream = Bank.loop("engine_out")
	_engine.volume_db = -36.0
	_radio = AudioStreamPlayer.new()
	add_child(_radio)
	_radio.bus = "Music"
	_radio.stream = preload("res://assets/sounds/dial.ogg")
	_radio.volume_db = -24.0
	_bass = AudioStreamPlayer.new()
	_bass.stream = _radio.stream
	add_child(_bass)
	_bass.bus = "Music"
	_rain_player = AudioStreamPlayer.new()
	add_child(_rain_player)
	_rain_player.bus = "Ambience"
	_rain_player.stream = Bank.loop("rain")
	_rain_player.volume_db = -36.0

func _material(hex: String) -> StandardMaterial3D:
	if not _materials.has(hex):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(hex)
		mat.roughness = 0.76
		_materials[hex] = mat
	return _materials[hex]

func _part(parent: Node3D, at: Vector3, size: Vector3, mat: Material, mesh: Mesh = null) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh if mesh else _box_mesh
	part.material_override = mat
	part.position = at
	part.scale = size
	parent.add_child(part)
	return part

func _can(parent: Node3D, at: Vector3) -> Node3D:
	var can := Node3D.new()
	parent.add_child(can)
	can.position = at
	var enamel := _material("#a84830")
	_part(can,Vector3.ZERO,Vector3(0.29,0.34,0.17),enamel)
	for x in [-0.08,0.08]:
		_part(can,Vector3(x,0.19,0),Vector3(0.03,0.07,0.06),enamel)
	_part(can,Vector3(0,0.23,0),Vector3(0.19,0.035,0.06),enamel)
	can.hide()
	return can

func show_cargo(held: bool, stored: bool) -> void:
	_sync_payload()
	carried_can.visible = on_foot and (held or _cargo.carried_can != null)
	cargo_can.visible = trunk_open and (stored or _cargo.cargo_can != null)

func _build_car() -> void:
	_dirt.shader = preload("res://scripts/vehicle/dirt.gdshader")
	_splashes.shader = preload("res://scripts/vehicle/road_splashes.gdshader")
	_material("#49605e").transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var frame: Node3D
	if config.body_model:
		frame = _load_body()
	else:
		_build_wagon()
	_hood_angle = _hood.rotation.x
	_paint.roughness = .4 if frame else .72
	_paint.metallic = .09 if frame else 0.0
	if frame:
		_hood_edge = _hood.get_node("Latch").position
		_oil_cap = frame.get_node("Oil/TrimOil")
		for i in 4: _wheels.append(frame.get_node("Wheel%d" % i))
	else:
		_hood_edge = Vector3(0,0,-config.hull_size.z*.5-_hood.position.z)
		for panel in _hood.get_children():
			if panel is MeshInstance3D:
				_hood_edge = panel.transform*Vector3(0,0,panel.get_aabb().position.z)
				break
		var edge := _shell.to_local(_hood.to_global(_hood_edge))
		_part(_shell,edge+Vector3(0,.01,.35),Vector3(1.34,.026,.64),_material("#384246"))
		_oil_cap = _part(_shell,edge+Vector3(-.14,.033,.095),Vector3(.048,.027,.048),_material("#e3b454"),_wheel_mesh)
	_hatch_angle = hatch.rotation.x
	_hatch_height = hatch.position.y
	_build_steering_wheel(frame)
	_build_instruments(frame)
	_fittings.build_shell(self,frame)
	_sync_glass(not on_foot and cockpit)
	var cream := _material("#e3d8b8")
	var metal := _material("#879387")
	var rubber := _material("#303a39")
	var leather := _material("#9b6546")
	for side in [-1,1]:
		var x := float(side)
		if not frame:
			_build_axles(x,metal,rubber)
		var beam := SpotLight3D.new()
		beam.position = config.left_headlamp * Vector3(-x,1,1)
		beam.rotation.x = -0.07
		beam.light_color = Color("#ffe4ac")
		beam.spot_range = 30.0
		beam.spot_angle = 33.0
		beam.light_energy = 1.35
		beam.visible = false
		_shell.add_child(beam)
		_lights.append(beam)
	_bed = null
	_rear_bench = null
	if frame: return
	_build_seat(config.driver_seat)
	if not config.passenger_seats.is_empty(): _build_seat(config.passenger_seats[0])
	if config.has_bed:
		_bed = Node3D.new()
		_shell.add_child(_bed)
		_bed.position = config.bed
		_part(_bed,Vector3.ZERO,Vector3(.72,.18,1.62),_material("#7d907d"))
		_part(_bed,Vector3(0,.15,.565),Vector3(.58,.13,.35),cream)
		_part(_bed,Vector3(0,.12,-.36),Vector3(.72,.08,.82),leather)
	if config.passenger_seats.size() > 1:
		var fabric := _material("#937653")
		_rear_bench = Node3D.new()
		_shell.add_child(_rear_bench)
		_rear_bench.position = (config.passenger_seats[1]+config.passenger_seats[-1])*.5
		_part(_rear_bench,Vector3(0,.74,0),Vector3(1.55,.22,.56),fabric)
		_part(_rear_bench,Vector3(0,.99,.31),Vector3(1.55,.48,.15),fabric)
		_sync_rear_seats()
	if config.has_stove:
		_part(_shell,config.stove-Vector3.UP*.27,Vector3(.52,.56,.58),cream)
		_part(_shell,config.stove,Vector3(.56,.07,.61),metal)
		for z in [-.15,.15]:
			_part(_shell,config.stove+Vector3(0,.041,z),Vector3(.12,.02,.12),rubber,_wheel_mesh)

func _build_axles(x: float, metal: Material, rubber: Material) -> void:
	for axle in [-config.wheelbase_m*.5-.02, config.wheelbase_m*.5-.02]:
		var wheel := Node3D.new()
		_shell.add_child(wheel)
		wheel.position = Vector3(x*config.track_m*.5,config.wheel_radius,axle)
		_wheels.append(wheel)
		var tire := _part(wheel, Vector3.ZERO, Vector3(config.wheel_radius,config.tire_width,config.wheel_radius), rubber, _wheel_mesh)
		tire.rotation.z = PI/2.0
		var hub := _part(wheel, Vector3(x*0.12,0,0),Vector3(0.22,0.035,0.22), metal,_wheel_mesh)
		hub.rotation.z = PI/2.0

func bed_available() -> bool:
	return _bed != null and vehicle_state.seat_occupants[2] == 0 and vehicle_state.seat_occupants[3] == 0

func _sync_rear_seats() -> void:
	if not _bed or not _rear_bench: return
	var occupied := not bed_available()
	if occupied == _rear_bench.visible and occupied != _bed.visible: return
	_bed.visible = not occupied
	_rear_bench.visible = occupied

func _build_seat(at: Vector3) -> void:
	var fabric := _material("#937653")
	_part(_shell,at+Vector3(0,.72,.073),Vector3(.66,.22,.62),fabric)
	_part(_shell,at+Vector3(0,.98,.353),Vector3(.65,.53,.13),fabric).rotation.x = .10
	_part(_shell,at+Vector3(0,1.34,.393),Vector3(.34,.19,.14),fabric)
	for pleat in range(-2,3):
		_part(_shell,at+Vector3(pleat*.10,.99,.278),Vector3(.012,.43,.009),_material("#865539")).rotation.x = .10

func _anchor(model: Node, path: NodePath, at: Vector3) -> void:
	if path.is_empty(): return
	var target := model.get_node_or_null(path) as Node3D
	if target: target.global_position = _shell.to_global(at)

func _load_body() -> Node3D:
	var model := config.body_model.instantiate()
	_shell.add_child(model)
	var frame := model.get_node(config.frame_path) as Node3D if not config.frame_path.is_empty() else null
	_anchor(model,config.left_mirror_path,config.left_mirror)
	_anchor(model,config.right_mirror_path,config.left_mirror*Vector3(-1,1,1))
	_anchor(model,config.rear_window_path,config.rear_window)
	_hood = model.get_node_or_null(config.hood_path) as Node3D
	hatch = model.get_node_or_null(config.hatch_path) as MeshInstance3D
	cargo_tray = model.get_node_or_null(config.tray_path) as MeshInstance3D
	if not _hood:
		_hood = Node3D.new()
		_shell.add_child(_hood)
	var trunk: Vector3 = config.cargo_points.get("trunk", Vector3(0,1,config.hull_size.z*.45))
	if frame:
		# Invisible interaction volumes are independent of the animated rear glass.
		hatch = _part(frame,frame.get_node("HatchTarget").position,Vector3(1.37,.19,.14),_paint)
		hatch.hide()
		cargo_tray = _part(frame,frame.get_node("CentreTray").position,Vector3(1.37,.06,.47),_paint)
		cargo_tray.hide()
	elif not hatch:
		hatch = _part(_shell,trunk,Vector3(1.63,.09,.55),_paint)
		hatch.hide()
	if not cargo_tray:
		cargo_tray = _part(_shell,trunk-Vector3.UP*.07,Vector3(1.47,.06,.46),_paint)
		cargo_tray.hide()
	var panels := model.find_children("*","MeshInstance3D",true,false)
	if model is MeshInstance3D: panels.append(model)
	for panel: MeshInstance3D in panels:
		var label := String(panel.name)
		if _matches_zone(label,config.window_zones):
			panel.material_override = _material("#49605e")
			_windows.append(panel)
		elif _matches_zone(label,config.mud_zones):
			panel.material_override = _dirt
			if model.name != "Camper": RoadSplashes.attach(_shell,panel,config.wheelbase_m,_splashes)
		elif label.begins_with("Lamp"):
			panel.material_override = _material("#ffe9a8")
		elif label.begins_with("RearLens"):
			panel.material_override = _material("#c42c23")
		elif frame and label.begins_with("Dial"):
			panel.material_override = _fittings.finish("Dial")
			panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif frame and (label.begins_with("Trim") or label.begins_with("Metal")):
			panel.material_override = _fittings.finish("Metal" if label.begins_with("Metal") else "Trim")
		elif panel == hatch or _matches_zone(label,config.paint_zones):
			panel.material_override = _paint
		elif _matches_zone(label,config.dirt_zones) and panel.mesh and panel.mesh.get_surface_count():
			var base := panel.get_active_material(0) as StandardMaterial3D
			if base:
				panel.material_override = base.duplicate()
				_custom_panels[panel] = base.albedo_color
	return frame

static func _matches_zone(label: String, prefixes: PackedStringArray) -> bool:
	for prefix in prefixes:
		if label.begins_with(prefix): return true
	return false

func _sync_glass(inside: bool) -> void:
	_glass_inside = inside
	var tint := Color("#49605e").lerp(Color("#776d57"),_dirt_level*.38)
	tint.a = .06*_dirt_level if inside else .26 + .07*_dirt_level
	_material("#49605e").albedo_color = tint
	for panel in _windows: panel.visible = not inside or _dirt_level > 0

func _build_wagon() -> void:
	var cream := _material("#e3d8b8")
	var metal := _material("#879387")
	var rubber := _material("#303a39")
	var glass := _material("#49605e")
	var lamp := _material("#ffe9a8")
	var tail := _material("#ae4439")
	var leather := _material("#9b6546")
	_part(_shell, Vector3(0,0.55,0), Vector3(1.84,0.33,3.98), rubber)
	_part(_shell, Vector3(0,0.83,-1.55), Vector3(1.81,0.51,1.04), _paint)
	_part(_shell, Vector3(0,0.83,1.8), Vector3(1.81,0.51,0.54), _paint)
	_hood = Node3D.new()
	_shell.add_child(_hood)
	_hood.position = Vector3(0,1.08,-.91)
	_part(_hood, Vector3(0,0,-.56), Vector3(1.86,.12,1.12), _paint)
	_part(_shell, Vector3(0,config.roof_height,0.36), Vector3(1.78,0.15,2.7), cream)
	cargo_tray = _part(_shell, Vector3(0,1.16,1.89), Vector3(1.47,0.06,0.46), rubber)
	hatch = _part(_shell, Vector3(0,1.22,1.90), Vector3(1.63,0.09,0.55), _paint)
	_part(_shell, Vector3(0,1.09,2.0), Vector3(1.92,0.14,0.14), _paint)
	_windows.append(_part(_shell, config.rear_window, Vector3(1.67,0.62,0.07), glass))
	var front := _part(_shell, Vector3(0,1.44,-1.02), Vector3(1.68,0.66,0.06), glass)
	front.rotation.x = 0.29
	_windows.append(front)
	for side in [-1,1]:
		var x := float(side)
		for pillar in [-1.02,0.24,1.62]:
			var post := _part(_shell, Vector3(x*0.86,1.43,pillar), Vector3(0.09,0.75,0.12), cream)
			if pillar < 0:
				post.rotation.x = 0.29
		_part(_shell, Vector3(x*0.66,0.88,2.08), Vector3(0.35,0.18,0.06), tail)
		_part(_shell, Vector3(x*0.68,0.89,-2.085), Vector3(0.4,0.19,0.05), lamp)
	for end in [-2.12,2.12]:
		_part(_shell, Vector3(0,0.58,end), Vector3(1.98,0.14,0.13), metal)
	_part(_shell, Vector3(0,0.85,2.09), Vector3(0.53,0.17,0.04), cream)
	_part(_shell, Vector3(0,1.08,-0.87), Vector3(1.74,0.16,0.3), rubber)
	var rack := Node3D.new()
	_shell.add_child(rack)
	rack.position.y = config.roof_height - 1.82
	for rail in [-0.70,0.70]:
		_part(rack, Vector3(rail,1.96,0.44), Vector3(0.055,0.12,1.55), metal)
	for crossbar in [-0.26,1.13]:
		_part(rack, Vector3(0,1.97,crossbar), Vector3(1.52,0.06,0.07), metal)
	_part(rack, Vector3(-0.2,2.13,0.65), Vector3(0.93,0.26,0.66), leather)
	for strap in [-0.49,0.10]:
		_part(rack, Vector3(strap,2.14,0.65),Vector3(0.045,0.27,0.68),rubber)
	var roll := _part(rack,Vector3(0.18,2.09,-0.11),Vector3(0.17,0.88,0.17),_material("#92875d"),_wheel_mesh)
	roll.rotation.z = PI/2.0

func set_paint(color: Color) -> void:
	_paint.albedo_color = color

func warm_headlights() -> void:
	if _headlights_ready or DisplayServer.get_name()=="headless" or _lights.is_empty(): return
	_headlights_ready = true
	if _lights[0].visible: return
	# Compile spotlight variants against the actual road and vehicle materials at load time.
	var previews: Array[SpotLight3D] = []
	for beam in _lights:
		var preview := beam.duplicate() as SpotLight3D
		preview.light_energy = .0001
		preview.show()
		_shell.add_child(preview)
		previews.append(preview)
	for i in 20: await RenderingServer.frame_post_draw
	for preview in previews:
		if is_instance_valid(preview): preview.queue_free()

func night_lights(enabled: bool) -> void:
	_night = enabled
	if not vehicle_state.automatic_lights: return
	var target := "low" if enabled else "off"
	if target == vehicle_state.lights: return
	vehicle_state.lights = target
	_sync_lights()

func _sync_lights() -> void:
	var high := vehicle_state.lights == "high"
	var lens := _material("#ffe9a8")
	lens.emission_energy_multiplier = (1.55 if high else .8) if vehicle_state.lights != "off" else 0.0
	for beam in _lights:
		beam.visible = vehicle_state.lights != "off"
		beam.spot_range = 56.0 if high else 30.0
		beam.spot_angle = 24.0 if high else 33.0
		beam.rotation.x = -.025 if high else -.07
		beam.light_energy = lerpf(1.35,1.12,_dirt_level) * (1.55 if high else 1.0)

func set_radio(enabled: bool) -> void:
	_radio_on = enabled and vehicle_state.ignition != "off"
	if _music: _music.stream_paused = not _radio_on

func _album_id() -> int:
	if not _disc.is_empty(): return Catalog.RECORDS.find(_disc)
	var region = preload("res://scripts/world/region_data.gd").profile(int(environment_sample.get("id",0)))
	return region.albums[posmod(int(environment_sample.get("front_id",0)),region.albums.size())]

func _select_track(index: int, seconds := 0.0) -> bool:
	Bank.prepare()
	var album_id := _album_id()
	if album_id < 0 or album_id >= Bank.albums.size(): return false
	var album: Resource = Bank.albums[album_id]
	if not album or index < 0 or index >= album.tracks.size() or not album.tracks[index]: return false
	_album = album
	_station = album_id
	_track = index
	if _music:
		_radio.stop()
		_bass.stop()
		_music.stream = _album.tracks[_track]
		_music.volume_db = -13.0
		_music.play(clampf(seconds, 0.0, maxf(0.0, _music.stream.get_length() - .02)))
		_music.stream_paused = not _radio_on
	return true

func play_record(title: String, index: int, format := "disc") -> bool:
	if title not in Catalog.RECORDS or format not in ["disc","cassette"]: return false
	return _select_source(title,index,format)

func tune_radio() -> bool:
	# Empty media_id follows the current region rather than pinning an album.
	return _select_source("",0,"disc")

func _select_source(title: String, index: int, format: String) -> bool:
	if vehicle_state.ignition == "off": return false
	var old_title := _disc
	_disc = title
	if not _select_track(index):
		_disc = old_title
		return false
	vehicle_state.music.format = format
	vehicle_state.music.serial += 1
	vehicle_state.tray = false
	set_radio(true)
	return true

func seek_record(seconds: int) -> bool:
	if _disc.is_empty() or not _album or vehicle_state.ignition == "off": return false
	var duration: float = _album.tracks[_track].get_length()
	if seconds < 0 or seconds > ceili(duration): return false
	if not _select_track(_track,seconds): return false
	vehicle_state.music.serial += 1
	return true

func playback_state() -> Dictionary:
	# Godot reports playing=false for a paused voice, but retains its cursor.
	return {"title":_disc, "index":_track, "playing":_radio_on,
		"seconds":_music.get_playback_position() if _music and _album and _music.stream else 0.0}

func apply_playback_state(data: Dictionary) -> void:
	if not data.get("title") is String or not data.get("playing") is bool: return
	if not VehicleState._integer_in_range(data.get("index"),0,65535): return
	if typeof(data.get("seconds")) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(data.seconds): return
	if data.playing and vehicle_state.ignition == "off": return
	var previous := _disc
	_disc = data.title
	var index := int(data.index)
	var changed := previous != _disc or index != _track or _station != _album_id()
	if changed or (_music and data.playing and not _music.playing):
		if not _select_track(index, data.seconds):
			_disc = previous
			return
	elif _music and _music.stream and absf(_music.get_playback_position() - data.seconds) > .65:
		var offset := clampf(data.seconds, 0.0, maxf(0.0, _music.stream.get_length() - .02))
		# seek() does not move a paused player. Start at the saved cursor and
		# immediately restore the paused state below, before the next audio tick.
		if _music.stream_paused: _music.play(offset)
		else: _music.seek(offset)
	set_radio(data.playing)

func _skip_track(direction: int) -> bool:
	if vehicle_state.ignition == "off": return false
	Bank.prepare()
	var album_id := _album_id()
	if album_id < 0 or album_id >= Bank.albums.size(): return false
	var album: Resource = Bank.albums[album_id]
	if not album or album.tracks.is_empty(): return false
	if not _select_track(posmod(_track + direction, album.tracks.size())): return false
	vehicle_state.music.serial += 1
	_fittings.press_track(direction)
	set_radio(true)
	return true

func vehicle_snapshot() -> Dictionary:
	return vehicle_state.snapshot()

func apply_vehicle_snapshot(data: Dictionary) -> bool:
	var incoming = data.get("music")
	if incoming is Dictionary and incoming.get("media_id") is String and not incoming.media_id.is_empty():
		var index := Catalog.RECORDS.find(incoming.media_id)
		if index < 0: return false
		Bank.prepare()
		if not Bank.albums[index] or not VehicleState._integer_in_range(incoming.get("track"),0,Bank.albums[index].tracks.size()-1):
			return false
	var previous := vehicle_state.music
	if not vehicle_state.apply(data): return false
	var media := vehicle_state.music
	if media.media_id != previous.media_id or media.track != previous.track or media.serial != previous.serial:
		if not _select_track(media.track):
			# A regional station may have fewer tracks than the previous one.
			_stop_media()
			_track = 0
		elif media.media_id == previous.media_id and media.serial != previous.serial and media.track != previous.track:
			# Passengers receive the new index, including wraps at either end.
			_fittings.press_track(-1 if media.track==posmod(previous.track-1,_album.tracks.size()) else 1)
	set_radio(_radio_on)
	_sync_lights()
	return true

func _stop_media() -> void:
	if _music:
		_music.stream_paused = false
		_music.stop()
	_album = null
	_station = -1

func _sync_media(music: String) -> void:
	if _disc != music:
		_stop_media()
		_disc = music
		_track = 0
		vehicle_state.music.format = "disc"
		vehicle_state.music.serial += 1
		set_radio(not music.is_empty())
		_radio_beat = 0
		_beat_elapsed = 0.0

func reset_pose(saved_distance: float) -> void:
	_wildlife_kick = 0.0
	_stop_media()
	vehicle_state = VehicleState.new()
	_sync_lights()
	_brake_pressed = false
	_brake_held = false
	_warning_seconds = 0.0
	passenger_brake = false
	_yaw_rate = 0.0
	doorway_elapsed = DOORWAY_SECONDS
	return_to_exterior = false
	exit_pending = false
	trunk_open = false
	rotation.y = 0.0
	distance = saved_distance
	position.x = 0.0
	position.y = 0.0
	actual_steer_angle = 0.0
	_spin = 0.0
	_orient_wheels()
	driver.reset_remote_gesture()
	driver.initialized = false
	driver.seated_cached = false
	driver.board_time = driver.BOARD_SECONDS
	_rest_suspension()
	speed = 0.0
	traveled_length = 0.0
	_steer = 0.0
	_body.rotation = Vector3.ZERO
	on_foot = false
	_reset_prone()
	_look = Vector2.ZERO
	_walk_pos = Vector3.ZERO
	_jump_speed = 0.0
	_jump_held = false
	if road_world:
		restore_legacy_route("main")
	_update_camera(1.0, false)

func route_pose() -> Dictionary:
	return {"chassis_y": position.y, "pitch": _body.rotation.x, "roll": _body.rotation.z,
		"gear":vehicle_state.gear, "engine_load":_engine_load, "coolant_c":vehicle_state.coolant_c,
		"steer_angle": actual_steer_angle, "wheel_spin": _spin, "edge_id": _edge_id, "arc_m": _arc_m, "direction": _direction,
		"lateral_m": _lateral_m, "heading": rotation.y, "road_distance":_road_distance, "x":position.x, "z":position.z}

func _tangent(curve: Curve3D, arc: float) -> Vector3:
	return curve.sample_baked(maxf(0, arc - 0.25)).direction_to(
		curve.sample_baked(minf(curve.get_baked_length(), arc + 0.25)))

func apply_route_pose(pose: Dictionary, teleport := true) -> void:
	if not road_world or not road_world.graph.ensure_edge(pose.get("edge_id", "")):
		return
	_edge_id = pose.edge_id
	var curve: Curve3D = road_world.graph.curves[_edge_id]
	_arc_m = clampf(pose.arc_m, 0, curve.get_baked_length())
	_lateral_m = pose.lateral_m
	rotation.y = pose.heading
	_direction = pose.direction
	if pose.has("x") and pose.has("z"):
		position = Vector3(pose.x,0,pose.z)
	else:
		position = curve.sample_baked(_arc_m) + _tangent(curve, _arc_m).cross(Vector3.UP) * _lateral_m
	_road_distance = pose.get("road_distance",absf(_lateral_m))
	position.y = pose.chassis_y if pose.has("chassis_y") else _floor_height(position)
	_body.rotation = Vector3(pose.get("pitch", 0.0), 0.0, pose.get("roll", 0.0))
	actual_steer_angle = pose.get("steer_angle", 0.0)
	_spin = pose.get("wheel_spin", 0.0)
	vehicle_state.gear = clampi(int(pose.get("gear", 0)), -1, config.gear_ratios.size())
	_engine_load = clampf(pose.get("engine_load", 0.0), 0.0, 1.0)
	vehicle_state.coolant_c = clampf(pose.get("coolant_c",24.0),-60.0,150.0)
	if teleport:
		_rest_suspension()
		reset_physics_interpolation()
	else:
		_head_y = (physical_pose() * config.driver_eye).y

func restore_legacy_route(previous: String) -> void:
	var graph = road_world.graph
	_edge_id = graph.legacy_edge(position, previous)

	# Old saves and rescue store highway mileage. Sample the road at that mileage.
	if previous == "main":
		position.x = graph.center_x(-position.z,_edge_id)
	_track_road(position)
	position.y = _floor_height(position)
	_rest_suspension()

func _track_road(point: Vector3) -> void:
	point.y = 0.0
	_edge_id = road_world.graph.nearest(point,_edge_id)
	var curve: Curve3D = road_world.graph.curves[_edge_id]
	_arc_m = curve.get_closest_offset(point)
	var center := curve.sample_baked(_arc_m)
	var tangent := _tangent(curve, _arc_m)
	_lateral_m = (point-center).dot(tangent.cross(Vector3.UP))
	_road_distance = point.distance_to(center)
	_direction = 1 if (-basis.z).dot(tangent) >= 0 else -1

func seat_position(seat: int) -> Vector3:
	if seat == 0: return config.driver_seat
	if seat < 1 or seat > config.passenger_seats.size(): return Vector3.INF
	return config.passenger_seats[seat - 1]

func vehicle_actions(seat: int, walking: bool, feet: Vector3) -> Dictionary:
	return VehicleActions.available(self,seat,walking,feet)

func perform_vehicle_action(id: String, seat: int, walking: bool, feet: Vector3) -> bool:
	return VehicleActions.perform(self,id,seat,walking,feet)

func aimed_vehicle_action(options: Variant = null) -> String:
	if not cockpit and not on_foot: return ""
	if options == null: options = vehicle_actions(local_seat,on_foot,_walk_pos)
	var eye := _camera.global_position
	var ray := -_camera.global_basis.z
	var best := ""
	var score := 1.0
	for id: String in options:
		var marker := _vehicle_targets.get(id) as Node3D
		if not is_instance_valid(marker): continue
		var point := marker.global_position
		var delta := point - eye
		var depth := ray.dot(delta)
		if depth < .01 or depth > 3.2: continue
		var radius := float(marker.get_meta("aim_radius",.055))
		var error := (delta - ray * depth).length() / radius
		if error >= score: continue
		if on_foot:
			var query := PhysicsRayQueryParameters3D.create(eye,point,6)
			query.exclude = _collision_query.exclude
			if not get_world_3d().direct_space_state.intersect_ray(query).is_empty(): continue
		best = id
		score = error
	return best

func seat_entry(seat: int) -> Vector3:
	var anchor := seat_position(seat)
	return Vector3(signf(anchor.x) * .99, -.08, anchor.z - (.24 if seat < 2 else .12))

func seat_landing(seat: int) -> Vector3:
	var anchor := seat_position(seat)
	if not anchor.is_finite(): return Vector3.INF
	var feet := Vector3(signf(anchor.x)*1.65,0,anchor.z-(.407 if seat < 2 else .12))
	feet.y = _floor_height(to_global(feet)) - global_position.y
	return feet

func can_use_door(seat: int, feet: Vector3) -> bool:
	var landing := seat_landing(seat)
	if not landing.is_finite() or not feet.is_finite(): return false
	if feet.x * signf(landing.x) < 1.1 or feet.distance_to(landing) > 1.8: return false
	var start := to_global(seat_entry(seat))
	start.y = _floor_height(start)
	var end := to_global(feet)
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.29
	capsule.height = 1.65
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 2
	query.exclude = _collision_query.exclude
	query.shape = capsule
	query.transform.origin = start + Vector3.UP * .88
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(query,1).is_empty():
		return false
	query.motion = end - start
	return space.cast_motion(query)[0] >= 1.0

func animate_door(seat: int) -> void:
	if seat < 0 or seat >= 4: return
	vehicle_state.set_door(seat,true,true)

func transfer_delay(seat: int) -> float:
	var door := vehicle_state.doors[seat]
	return VehicleState.DOOR_TIME * (1.0-door.angle/VehicleState.OPEN_ANGLE) if door.open else 0.0

func door_progress(seat: int) -> float:
	if seat < 0 or seat >= 4: return 1.0
	return 1.0 - clampf(vehicle_state.doors[seat].transfer / DOORWAY_SECONDS, 0.0, 1.0)

func pet_door() -> Dictionary:
	var rear := seat_landing(3)
	var bench := Vector3(0,.98,config.passenger_seats[-1].z)
	for seat in [3,2,1,0]:
		if vehicle_state.doors[seat].state == "open":
			return {"entry":to_global(seat_landing(seat)), "seat":_body.to_global(bench), "open":true}
	if trunk_open: rear = Vector3(0,0,config.hull_size.z*.5+.65)
	rear.y = _floor_height(to_global(rear)) - global_position.y
	return {"entry":to_global(rear), "seat":_body.to_global(bench), "open":trunk_open}

func set_passenger_foot(walking: bool, feet := Vector3.INF) -> void:
	if not passenger_view or on_foot == walking: return
	var seat := maxi(local_seat,1)
	animate_door(seat)
	_transfer(walking,seat,feet if feet.is_finite() else seat_landing(seat))

func _transfer(walking: bool, seat: int, landing: Vector3) -> void:
	doorway_from = _camera.global_transform
	_transfer_landing = landing
	doorway_elapsed = VehicleState.DOOR_TIME - transfer_delay(seat)
	on_foot = walking
	_reset_prone()
	if on_foot: _walk_pos = landing
	_jump_speed = 0.0
	_crouching = false
	_look = Vector2(atan2(landing.x,landing.z),-.22) if walking and passenger_view else Vector2.ZERO
	_update_camera(0,false)

func toggle_foot() -> bool:
	if passenger_view:
		return false
	if not on_foot and absf(speed) > .05:
		exit_pending = true
		return true
	exit_pending = false
	var landing := seat_landing(0)
	if not can_use_door(0,_walk_pos if on_foot else landing): return false
	animate_door(0)
	if on_foot: driver.play_action("belt")
	speed = 0.0
	traveled_length = 0.0
	_steer = 0.0
	trunk_open = false
	_transfer(not on_foot,0,landing)
	return true

func _unhandled_input(event: InputEvent) -> void:
	# Flush releases before an immediate save/exit on the same frame.
	if _brake_pressed and event.is_action_released("handbrake_toggle"):
		_handbrake_input(false,false)
	if not _active:
		return
	if event.is_action_pressed("handbrake_toggle") and not on_foot and not passenger_view:
		_handbrake_input(true,true)
	elif event.is_action_pressed("rw_switch_camera") and not on_foot:
		return_to_exterior = false
		cockpit = not cockpit
		_look = Vector2.ZERO
		_update_camera(1.0, false)
	elif event is InputEventMouseMotion:
		_rotate_view(event.relative * Vector2(0.005,0.004) * clampf(mouse_sensitivity,0.1,3.0))

func _bind_gamepad() -> void:
	_bind_axis("rw_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_axis("rw_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_axis("rw_forward", JOY_AXIS_LEFT_Y, -1.0)
	_bind_axis("rw_back", JOY_AXIS_LEFT_Y, 1.0)
	_bind_axis("rw_look_left", JOY_AXIS_RIGHT_X, -1.0)
	_bind_axis("rw_look_right", JOY_AXIS_RIGHT_X, 1.0)
	_bind_axis("rw_look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_bind_axis("rw_look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_bind_axis("rw_gas", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_bind_axis("rw_brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_bind_button("rw_run", JOY_BUTTON_LEFT_STICK)
	_bind_button("rw_crouch", JOY_BUTTON_B)
	_bind_button("rw_jump", JOY_BUTTON_A)
	_bind_button("handbrake_toggle", JOY_BUTTON_A)
	_bind_button("rw_switch_camera", JOY_BUTTON_RIGHT_STICK)
	var bindings := preload("res://scripts/ui/bindings.gd")
	if not InputMap.action_get_events("handbrake_toggle").any(func(event): return event is InputEventKey):
		bindings.assign("handbrake_toggle", KEY_SPACE)
	for action in ["rw_run","rw_crouch","rw_jump","rw_switch_camera"]:
		if not InputMap.action_get_events(action).any(func(event): return event is InputEventKey):
			bindings.assign(action,bindings.DEFAULTS[action])

func _bind_axis(action: StringName, axis: JoyAxis, direction: float) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.15)
	var event := InputEventJoypadMotion.new()
	event.device = -1
	event.axis = axis
	event.axis_value = direction
	InputMap.action_add_event(action,event)

func _bind_button(action: StringName, button: JoyButton) -> void:
	if not InputMap.has_action(action): InputMap.add_action(action)
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	if not InputMap.action_has_event(action,event): InputMap.action_add_event(action,event)

func _rotate_view(amount: Vector2, stick := false) -> void:
	_rig.note_look_input()
	if invert_x: amount.x = -amount.x
	var invert_y := invert_stick_y if stick else (invert_y_foot if on_foot else invert_y_car)
	if invert_y: amount.y = -amount.y
	_look.x = wrapf(_look.x - amount.x, -PI, PI)
	var limit := deg_to_rad(89.0) if on_foot else 0.8
	_look.y = clampf(_look.y - amount.y, -limit, limit)

func _pad_look(dt: float) -> void:
	var stick := Input.get_vector("rw_look_left","rw_look_right","rw_look_up","rw_look_down",0.15)
	if not stick.is_zero_approx():
		_rotate_view(stick * Vector2(2.7,1.9) * dt * clampf(stick_sensitivity,.1,3.0), true)

func _key(key: Key) -> bool:
	return Input.is_physical_key_pressed(key)

func _handbrake_input(pressed: bool, enabled: bool) -> void:
	# Release a held lever even if a menu opened, or the driver got out,
	# between the key press and key release. A latched lever stays latched.
	if _brake_held and (not pressed or not handbrake_hold):
		vehicle_state.handbrake = false
		_brake_held = false
	if pressed and not _brake_pressed and enabled:
		if handbrake_hold:
			_brake_held = true
			vehicle_state.handbrake = true
		else:
			vehicle_state.handbrake = not vehicle_state.handbrake
	_brake_pressed = pressed

func local_actor():
	return passengers.riders.get(local_seat-1) if passenger_view else driver

func by_fire() -> bool:
	if not on_foot: return false
	var actor = local_actor()
	return actor != null and not actor.fireside.is_empty()

func _walk_input(dt: float) -> void:
	if by_fire():
		_crouching = false
		_update_prone(dt,false)
		return
	var step := Vector2(float(_key(KEY_D))-float(_key(KEY_A)), float(_key(KEY_S))-float(_key(KEY_W)))
	step += Input.get_vector("rw_left","rw_right","rw_forward","rw_back",0.15)
	_crouching = Input.is_action_pressed("rw_crouch")
	_walk(dt, step, Input.is_action_pressed("rw_run"), _crouching, Input.is_action_pressed("rw_jump"))

func drive(delta: float, enabled: bool, look_enabled := true) -> float:
	_active = enabled
	_sync_payload()
	traveled_length = 0.0
	var dt := clampf(delta, 0.0, 0.1)
	var moved := 0.0
	_handbrake_input(Input.is_action_pressed("handbrake_toggle"), enabled and not on_foot and look_enabled)
	if enabled and look_enabled:
		_pad_look(dt)
	if not enabled:
		speed = 0.0
		traveled_length = 0.0
	elif exit_pending or (passenger_brake and not on_foot):
		moved = _advance(dt, 0.0, 1.0, 0.0)
		if exit_pending and is_zero_approx(speed):
			toggle_foot()
	elif on_foot and not driver.active_action.begins_with("sleep_"):
		_walk_input(dt)
	elif not on_foot:
		var turn := float(_key(KEY_D) or _key(KEY_RIGHT))-float(_key(KEY_A) or _key(KEY_LEFT))
		turn = clampf(turn + Input.get_axis("rw_left","rw_right"),-1.0,1.0)
		var gas := maxf(float(_key(KEY_W) or _key(KEY_UP)), Input.get_action_strength("rw_gas"))
		var reverse := maxf(float(_key(KEY_S) or _key(KEY_DOWN)), Input.get_action_strength("rw_brake"))
		moved = _advance(dt, gas, 0.0, turn, reverse)
	_update_camera(dt, enabled and look_enabled)
	_update_sound(enabled, dt)
	return moved

func physical_pose() -> Transform3D:
	return _body.global_transform

func smoothed_head() -> Vector3:
	var head := physical_pose() * config.driver_eye
	# Filter wheel vibration while keeping the eye inside the seat's head clearance on grades.
	head.y += .021*tanh((_head_y-head.y)/.021)
	return head

func wildlife_impact(strength: float, side: float, speed_loss: float) -> void:
	_wildlife_kick = maxf(strength,_wildlife_kick*exp(-_kick_age*10.0))
	_kick_age = 0.0
	# Passengers receive chassis pitch, roll and velocity in motion snapshots.
	if passenger_view: return
	_pitch_rate -= signf(speed)*strength*.74
	_roll_rate -= clampf(side,-1,1)*strength*.59
	speed = move_toward(speed,0.0,speed_loss)
	if _trip: _trip.drive_speed = speed

func _rest_suspension() -> void:
	_vertical_speed = 0.0
	_pitch_rate = 0.0
	_roll_rate = 0.0
	_head_y = (physical_pose() * config.driver_eye).y

func _floor_height(point: Vector3) -> float:
	if road_world and road_world.has_method("surface_at"):
		return road_world.surface_at(point.x, point.z, _edge_id).height
	return road_world.ground_height(point.x, point.z) if road_world else 0.0

func _wheel_contact_height(point: Vector3) -> float:
	_wheel_ray.from = point + Vector3.UP
	_wheel_ray.to = point - Vector3.UP * config.suspension_travel
	var hit := get_world_3d().direct_space_state.intersect_ray(_wheel_ray)
	if not hit.is_empty():
		return hit.position.y
	# Chunks can be pending during restore. Query the same world surface so
	# crossing into a pending chunk cannot drop a wheel through the floor.
	return _floor_height(point)

func _sample_wheels() -> void:
	wheel_contacts = 0
	var droop := config.suspension_travel * 0.5 * sqrt(loaded_mass / config.mass_kg)
	var deflections := PackedFloat32Array()
	for i in 4:
		var wheel := _wheels[i]
		var point := _body.to_global(Vector3(wheel.position.x, 0.0, wheel.position.z))
		_heights[i] = _wheel_contact_height(point)
		if _heights[i] < point.y - droop:
			# The tyre can bridge a narrow gap even if its centre ray misses the seam.
			var across := _body.global_basis.x * (config.tire_width*.4)
			var along := _body.global_basis.z * (config.wheel_radius*.2)
			for offset: Vector3 in [across,-across,along,-along]:
				var support := _wheel_contact_height(point+offset)
				if support > _heights[i]: _heights[i] = support
		deflections.append(_heights[i] - point.y)
	# Damp suspension travel relative to the moving contact patch.
	var grade := ((_heights[0]+_heights[2])-(_heights[1]+_heights[3])) / (2.0*config.wheelbase_m)
	for i in 4:
		var wheel := _wheels[i]
		var deflection := deflections[i]
		wheel.position.y = config.wheel_radius + clampf(deflection, -droop, droop)
		if deflection < -droop:
			_loads[i] = 0.0
			continue
		wheel_contacts += 1
		var point_speed := _vertical_speed - grade * speed - wheel.position.z * _pitch_rate + wheel.position.x * _roll_rate
		_loads[i] = maxf(0.0, config.mass_kg * 9.81 / 4.0
			+ deflection * config.spring_n_per_m - config.damping_ns_per_m * point_speed)
	if _trip:
		var total := _loads[0]+_loads[1]+_loads[2]+_loads[3]
		for i in 4: _trip.wheel_load[i] = 4.0*_loads[i]/total if total>0 else 0.0

func _integrate_springs(dt: float, acceleration: float, lateral_accel: float) -> void:
	var lift := 0.0
	var pitch_moment := 0.0
	var roll_moment := 0.0
	for i in 4:
		lift += _loads[i]
		pitch_moment -= (_wheels[i].position.z + 0.02 - loaded_center.z) * _loads[i]
		roll_moment += (_wheels[i].position.x - loaded_center.x) * _loads[i]
	for i in 2:
		if _loads[i] > 0 and _loads[i+2] > 0:
			roll_moment += config.anti_roll_n_per_m * (_wheels[i+2].position.y - _wheels[i].position.y) * config.track_m
	var lever := loaded_mass * loaded_center.y
	_vertical_speed += (lift / loaded_mass - 9.81) * dt
	position.y += _vertical_speed * dt
	_pitch_rate += (pitch_moment + acceleration * lever) / (loaded_mass * 1.45) * dt
	if is_zero_approx(config.track_m):
		# A single-track vehicle banks into the turn instead of loading an outer wheel.
		var lean := -clampf(atan2(lateral_accel,9.81),-.65,.65)
		_roll_rate += (100.0*(lean - _body.rotation.z) - 16.0*_roll_rate) * dt
	else:
		_roll_rate += (roll_moment + lateral_accel * lever) / (loaded_mass * 0.72) * dt
	_body.rotation.x = clampf(_body.rotation.x + _pitch_rate * dt, -0.75, 0.75)
	_body.rotation.z = clampf(_body.rotation.z + _roll_rate * dt, -0.65, 0.65)
	_head_y = lerpf(_head_y, (physical_pose() * config.driver_eye).y, 1.0 - exp(-dt * 14.0))

func _orient_wheels() -> void:
	for wheel in _wheels:
		var angle := -actual_steer_angle if wheel.position.z < 0.0 else 0.0
		wheel.basis = Basis(Vector3.UP, angle) * Basis(Vector3.RIGHT, _spin)
	_steering_wheel.rotation.z = -actual_steer_angle * 4.2

func set_environment_sample(state: Dictionary, tires := 100.0, installed_tires := "summer") -> void:
	environment_sample = state
	tire_condition = clampf(tires,0,100)
	tire_type = installed_tires
	var pressure: float = state.get("pressure_hpa",1018.0)
	var trend: float = state.get("pressure_trend",0.0)
	if _pressure_needle:
		_pressure_needle.rotation.z = lerpf(_instruments.SMALL_ARC,-_instruments.SMALL_ARC,clampf((pressure-995.0)/40.0,0,1))
		_pressure_label.text = "%d %s" % [roundi(pressure), "↓" if trend < -.15 else ("↑" if trend > .15 else "→")]

func forecast_text() -> String:
	if not environment_sample.has("front_direction"): return tr("Ожидаем сводку.")
	var state := environment_sample
	var motion: Vector2 = state.front_direction
	var compass := ["С","СВ","В","ЮВ","Ю","ЮЗ","З","СЗ"]
	var bearing: String = compass[posmod(roundi(atan2(motion.x,-motion.y)/(PI/4)),8)]
	var trend := "падает" if state.pressure_trend < -.15 else ("растёт" if state.pressure_trend > .15 else "стабильно")
	return tr("Давление %d гПа, %s. Фронт идёт на %s. Здесь %s, прогноз — %s. В километре по курсу %s, прогноз — %s.") % [
		roundi(state.pressure_hpa),tr(trend),tr(bearing),_arrival_text(state.front_eta_minutes),tr(state.forecast_weather),
		_arrival_text(state.ahead_eta_minutes),tr(state.ahead_weather)]

func _arrival_text(minutes: float) -> String:
	return tr("кромка прошла") if minutes <= 0 else tr("передний край через %d мин") % ceili(minutes)

func contact_grip(offroad: float) -> float:
	var cover_grip := config.dry_grip
	var loose := offroad
	if road_world and road_world.has_method("road_cover_at"):
		var covers: Dictionary = road_world.road_cover_at(Vector2(position.x,position.z),_edge_id)
		loose = lerpf(1.0-float(covers.get("asphalt",0.0)),1.0,offroad)
		cover_grip = (config.dry_grip * float(covers.get("asphalt",0.0)) + .80 * float(covers.get("gravel",0.0))
			+ config.dirt_grip * float(covers.get("dirt",0.0)) + .48 * float(covers.get("sand",0.0)))
	var wet: float = environment_sample.get("wetness",0.0)
	var snow: float = environment_sample.get("snow",0.0)
	var ice: float = environment_sample.get("ice",0.0)
	var film := minf(1.0-.45*wet,minf(1.0-.50*snow,1.0-.70*ice))
	var rubber := 1.0
	if tire_type == "studded":
		rubber *= lerpf(.92,1.75,maxf(ice,snow))
	elif tire_type == "allseason":
		rubber *= lerpf(.99,1.18,maxf(ice,snow))
	elif tire_type == "winter":
		rubber *= lerpf(.96,1.35,maxf(snow,ice))
	elif tire_type == "offroad":
		rubber *= lerpf(.94,1.22,loose)
	var base := lerpf(cover_grip,config.dirt_grip,offroad)*film*rubber
	if not _trip:
		var grip := base*lerpf(.70,1.0,clampf(tire_condition/75.0,0,1))
		_wheel_grip.fill(grip)
		return grip
	_trip.loose_surface = loose
	_trip.surface_wetness = clampf(wet,0,1)
	var total := 0.0
	for i in 4:
		var tread := lerpf(.70,1.0,clampf(_trip.wheel_condition[i]/75.0,0,1))
		var pressure := clampf(1.0-absf(_trip.wheel_pressure[i]-config.tire_pressure_bar)*.12,.64,1.0)
		_wheel_grip[i] = base*tread*pressure
		total += _wheel_grip[i]
	return total*.25

func _axle_grip(index: int) -> float:
	var left := _wheel_grip[index] if _loads[index]>0 else 0.0
	var right := _wheel_grip[index+2] if _loads[index+2]>0 else 0.0
	return (left+right)*.5

func _advance(dt: float, throttle: float, brake: float, steer: float, reverse: float = 0.0) -> float:
	var remaining := dt
	var changing_direction := speed*(throttle-reverse) < 0
	var before := distance
	var distance_rolled := 0.0
	var budget := travel_budget
	while remaining > 0.000001:
		var step := minf(remaining, 1.0 / 60.0)
		travel_budget = maxf(0.0, budget - distance_rolled)
		if changing_direction and is_zero_approx(speed):
			throttle = 0.0
			reverse = 0.0
			brake = 1.0
		_drive_step(step, throttle, brake, steer, reverse)
		distance_rolled += traveled_length
		remaining -= step
	travel_budget = budget
	traveled_length = distance_rolled
	return distance - before

func _drive_step(dt: float, throttle: float, brake: float, steer: float, reverse: float) -> void:
	var limit := clampf(speed_limit_factor, 0.0, 1.0)
	var offroad := smoothstep(3.6, 6.0, _road_distance) if road_world else 0.0
	contact_grip(offroad)
	_sample_wheels()
	var front := _axle_grip(0)
	var rear := _axle_grip(1)
	var grade := ((_heights[0] + _heights[2]) - (_heights[1] + _heights[3])) / (2.0 * config.wheelbase_m)
	var old_speed := speed
	var pedal := throttle - reverse
	var mass := moving_mass
	var load_factor := maxf(1.0, mass / config.mass_kg)
	var load_root := sqrt(load_factor)
	_warning_seconds = maxf(0.0, _warning_seconds - dt)
	if vehicle_state.handbrake:
		brake = 1.0
		if pedal != 0.0 and vehicle_state.engine in ["idle", "running"]:
			if _warning_seconds == 0.0:
				vehicle_notice.emit(tr("Снимите машину с ручника, чтобы тронуться."))
				_warning_seconds = 3.0
			handbrake_wear.emit(absf(pedal) * dt * .12 * load_factor)
	_engine_load = move_toward(_engine_load,0.0 if brake>0 else absf(pedal),dt*6.0)
	var depth: float = road_world.water_depth(position.x,position.z) if road_world else 0.0
	if (depth > .9 or tank_percent <= 0) and vehicle_state.engine in ["idle", "running"]:
		vehicle_state.engine = "stalled"
	if vehicle_state.shift(dt, speed, pedal if brake == 0.0 else 0.0, config):
		if config.transmission_type == "manual" and driver.active_action.is_empty() and not exit_pending:
			driver.play_action("shift")
	if vehicle_state.engine not in ["idle", "running"] and pedal != 0.0:
		if _warning_seconds == 0.0:
			vehicle_notice.emit(tr("Заведите двигатель ключом зажигания."))
			_warning_seconds = 3.0
		if speed * pedal < 0: brake = maxf(brake, absf(pedal))
		pedal = 0.0
	var braking := brake > 0.0 or (throttle > 0.0 and reverse > 0.0) or speed * pedal < 0.0
	var resistance := lerpf(config.rolling_resistance, 1.8, offroad) + config.air_resistance * speed * speed + depth*3.0
	if wheel_contacts == 0:
		pass # Free flight preserves horizontal momentum.
	elif depth > 0.9:
		# Water stalls the engine. Momentum carries the chassis down the bed.
		speed = move_toward(speed,0.0,dt*(1.9+absf(speed)*0.48)*minf(depth,2.4))
	elif braking:
		var braking_force := config.front_brake_n * front + config.rear_brake_n * rear
		var deceleration := braking_force / mass * maxf(brake,maxf(throttle,reverse))
		speed = move_toward(speed, 0.0, minf(9.0,deceleration + resistance) * dt)
	else:
		var torque := config.torque_curve.sample_baked(_engine_revs() / config.redline_rpm) if config.torque_curve else 1.0
		if vehicle_state.shift_left > 0.0: torque *= 1.0 - config.torque_cut_during_shift
		var drive_force := config.engine_force_n * torque / mass if pedal >= 0.0 else 4.0 / load_factor
		var traction := front if config.drive == "front" else rear if config.drive == "rear" else (rear+front)*.5
		# In low gear the tyre grip limits wheel force on climbs.
		var climb := smoothstep(.08,.18,grade*signf(pedal))*(1.0-smoothstep(3,7,absf(speed)))
		var available := lerpf(drive_force*traction,minf(drive_force,9.81*traction),climb)
		speed += (available * pedal - 9.81 * sin(atan(grade))) * dt
		speed = move_toward(speed, 0.0, resistance * dt)
		var top_speed := config.top_speed_mps * limit * lerpf(1.0, 0.68, offroad)
		if speed > top_speed:
			speed = maxf(top_speed, minf(speed, old_speed - 2.6 * dt))
		speed = maxf(speed, -REVERSE_SPEED * limit)
	var response := lerpf(1.2, .70, smoothstep(3, 32, absf(speed))) / load_root
	if _yaw_rate * steer * signf(speed) > 0.0:
		response *= 1.0 + .18 * smoothstep(.3, .9, absf(_yaw_rate))
	_steer = move_toward(_steer, steer, dt * config.steer_rate * response)
	var roll := signf(speed) * minf(absf(speed) * dt, travel_budget)
	# Bicycle kinematics with a tyre-friction limit on cornering acceleration.
	var max_curve := 9.81 * config.cornering_g * minf(front,(front+rear)*.5) / (maxf(1.0, speed * speed) * load_root)
	var front_contacts := (float(_loads[0] > 0) + float(_loads[2] > 0)) * 0.5
	var curvature := front_contacts * tan(_steer * config.steering_limit(speed)) / config.wheelbase_m
	# Blend into the grip limit, retaining a direct low-speed steering response.
	if absf(curvature) > max_curve*.8:
		var excess := (absf(curvature) - max_curve*.8) / maxf(.00001, max_curve*.2)
		curvature = signf(curvature) * max_curve * (.8 + .2*tanh(excess))
	actual_steer_angle = atan(curvature * config.wheelbase_m)
	var yaw_step := -roll * curvature
	_yaw_rate = yaw_step / dt
	var mid_heading := rotation.y + yaw_step * 0.5
	rotation.y = wrapf(rotation.y + yaw_step, -PI, PI)
	var before := position
	var motion := Vector3.FORWARD.rotated(Vector3.UP, mid_heading)
	var point := before + motion * roll
	if is_inside_tree() and not is_zero_approx(roll):
		_chassis_query.transform = Transform3D(Basis(Vector3.UP, mid_heading), before + Vector3.UP)
		# Jolt tolerates shallow overlap. Probe ahead even when just starting
		# from rest so successive centimetre steps cannot creep through a wall.
		var clearance := 0.1
		var probe_length := absf(roll) + clearance
		_chassis_query.motion = motion * signf(roll) * probe_length
		var fractions := get_world_3d().direct_space_state.cast_motion(_chassis_query)
		if not fractions.is_empty() and fractions[0] < 1.0:
			var allowed := clampf((fractions[0] * probe_length - clearance) / absf(roll), 0.0, 1.0)
			point = before.lerp(point, allowed)
			rotation.y = mid_heading - yaw_step * 0.5 + yaw_step * allowed
			speed = 0.0
	if road_world:
		if _edge_id.is_empty() or point != before:
			_track_road(point)
	position = point
	traveled_length = before.distance_to(position)
	if travel_budget < INF and traveled_length >= travel_budget:
		speed = 0.0
	var acceleration := (speed - old_speed) / maxf(dt, 0.001)
	var vertical := _vertical_speed
	_integrate_springs(dt, clampf(acceleration, -12, 8), curvature * speed * speed)
	if _trip:
		_trip.drive_speed = speed
		_impact_cooldown -= dt
		var impact := Vector3(curvature*speed*speed,(_vertical_speed-vertical)/maxf(dt,.001),-acceleration)
		if _impact_cooldown <= 0 and (absf(impact.y) > 12 or Vector2(impact.x,impact.z).length() > 6):
			_trip.inventory.impact(impact,environment_sample.get("wetness",0))
			_impact_cooldown = .45
	_spin = fposmod(_spin - signf(roll) * traveled_length / config.wheel_radius, TAU)
	_orient_wheels()

func _walk(dt: float, input_axis: Vector2, run: bool, crouch: bool, jump: bool) -> void:
	var direction := Vector3(input_axis.x,0,input_axis.y).limit_length(1.0).rotated(Vector3.UP,_look.x)
	if _trip and not _trip.inventory.can_run(): run = false
	var stride := 2.8
	if crouch:
		stride = 1.45
	elif run:
		stride = 5.3
	var trip = road_world.trip if road_world and "trip" in road_world else null
	if trip:
		stride *= trip.walk_factor()
		if run: stride *= trip.stamina_factor()
	var previous := _walk_pos
	var step := direction * stride * dt
	if not step.is_zero_approx():
		# Slide against a cabin wall even when approaching its corner diagonally.
		var horizontal_step := Vector3(step.x, 0, 0)
		if _can_step(horizontal_step):
			_walk_pos += horizontal_step
		var forward_step := Vector3(0, 0, step.z)
		if _can_step(forward_step):
			_walk_pos += forward_step
	if absf(_walk_pos.x)<1.17 and absf(_walk_pos.z)<config.hull_size.z*.5+.28:
		if absf(previous.x)>=1.17:
			_walk_pos.x = previous.x
		else:
			_walk_pos.z = previous.z
	if trip and not passenger_view: trip.walked(Vector2(_walk_pos.x-previous.x,_walk_pos.z-previous.z).length(),run)
	var floor_y := 0.0
	if road_world:
		var feet := to_global(_walk_pos)
		floor_y = road_world.ground_height(feet.x,feet.z)-position.y
	if jump and not _jump_held and _walk_pos.y <= floor_y+0.001 and not crouch:
		_jump_speed = 4.4
	_jump_held = jump
	_jump_speed -= 13.0*dt
	_walk_pos.y = maxf(floor_y,_walk_pos.y+_jump_speed*dt)
	if _walk_pos.y <= floor_y+0.001:
		_jump_speed = 0.0
	_update_prone(dt,crouch and direction.is_zero_approx() and is_zero_approx(_jump_speed))

func _reset_prone() -> void:
	_still_seconds = 0.0
	_prone_progress = 0.0
	if _trip: _trip.remove_meta("driver_prone")

func _update_prone(dt: float, still: bool) -> void:
	if not _trip or not on_foot: return
	if not still and _still_seconds==0 and _prone_progress==0: return
	# Wildlife can tick before or after the driver in the same physics frame.
	var warning: int = _trip.get_meta("bear_warning_frame",-2)
	var hold := still and warning>=Engine.get_physics_frames()-1
	_still_seconds = _still_seconds+dt if hold else 0.0
	if _still_seconds>=0.5:
		_prone_progress = move_toward(_prone_progress,1.0,dt/0.75)
	elif _prone_progress>0:
		_prone_progress = move_toward(_prone_progress,0.0,dt/0.45)
	var frozen := hold and _prone_progress>=0.9
	if frozen!=_trip.get_meta("driver_prone",false): _trip.set_meta("driver_prone",frozen)

func _update_camera(dt: float, enabled: bool) -> void:
	if not _camera.is_inside_tree():
		return
	if return_to_exterior and (on_foot or driver.active_action.is_empty()):
		cockpit = false
		return_to_exterior = false
	var can_start := tank_percent > 0.0
	if road_world and vehicle_state.ignition == "starting":
		can_start = can_start and road_world.water_depth(position.x,position.z) <= .9
	vehicle_state.advance(minf(dt,.1),not passenger_view,can_start)
	_fittings.update(self,minf(dt,.1))
	vehicle_state.seat_occupants[0] = 0 if (remote_driver.get("walking",false) if passenger_view else on_foot) else 1
	var pet_aboard: bool = _pet_model.visible and (_trip.roadside_state.get("pet_aboard",not on_foot) if _trip else not on_foot)
	vehicle_state.seat_occupants[VehicleState.PET_BENCH] = "pet" if pet_aboard else 0
	passengers.update_poses(self,dt)
	driver.simple_hands = simple_hands
	driver.doorway = seat_entry(0)
	driver.door_delay = transfer_delay(0)
	var seated_inside := not on_foot and cockpit
	if not passenger_view:
		var ambient: float = environment_sample.get("temperature_c", 15.0)
		var operating := vehicle_state.engine in ["running","idle"]
		var goal := 85.0 + _engine_load*10.0 - absf(speed)*.13 if operating else ambient
		vehicle_state.coolant_c = lerpf(vehicle_state.coolant_c,goal,1.0-exp(-minf(dt,.1)/48.0))
	_instruments.update(self)
	_position_pet()
	_sync_rear_seats()
	if seated_inside != _glass_inside: _sync_glass(seated_inside)
	var eye_height := passengers.walk_eye_height(self,_crouching)
	var kick := 0.0
	if _wildlife_kick>0:
		_kick_age += dt
		if _kick_age>=.42: _wildlife_kick = 0.0
		elif camera_shake_enabled and not on_foot:
			kick = _wildlife_kick*exp(-_kick_age*10.0)*sin(_kick_age*48.0)
	_look = _rig.update_view(dt, enabled, on_foot, cockpit, _look, speed,
		physical_pose(), smoothed_head() + physical_pose().basis * passengers.eye_offset(self), to_global(_walk_pos + Vector3.UP * eye_height),
		road_world, camera_shake_enabled, distance, kick)
	if doorway_elapsed < DOORWAY_SECONDS:
		# Give control back promptly when the player starts walking or ducking.
		var leaving := on_foot and (_crouching or absf(_jump_speed) > .05)
		doorway_elapsed = minf(doorway_elapsed + dt * (8.0 if leaving else 1.0), DOORWAY_SECONDS)
		if on_foot: doorway_elapsed = maxf(doorway_elapsed,minf(DOORWAY_SECONDS, _walk_pos.distance_to(_transfer_landing)*1.3))
		var weight := smoothstep(VehicleState.DOOR_TIME if cockpit else 0.0, DOORWAY_SECONDS, doorway_elapsed)
		_camera.global_transform = doorway_from.interpolate_with(_camera.global_transform,weight)
		if cockpit: _camera.global_position.y -= sin(weight * PI) * .145
	var prone := smoothstep(0,1,_prone_progress)
	if passenger_view:
		prone = move_toward(driver.prone_blend,remote_driver.get("prone",0.0),2.7*dt)
		driver.look = remote_driver.get("look",Vector2.ZERO)
		driver.sync_remote_action(remote_driver,passengers.can_side,passengers.driver_wheel_verb)
		_prepare_gesture(dt,remote_driver.get("position",Vector3.ZERO))
		driver.sync_pose(dt,_body,_steering_wheel,remote_driver.get("walking",false),
			to_global(remote_driver.get("position",Vector3.ZERO)),remote_driver.get("yaw",rotation.y),
			remote_driver.get("crouch",false),false,prone)
		passengers.align_hands(driver)
		var rider = local_actor()
		if rider: _align_load(rider)
	else:
		driver.look = _look
		_prepare_gesture(dt,_walk_pos)
		driver.sync_pose(dt,_body,_steering_wheel,on_foot,to_global(_walk_pos),rotation.y+_look.x,
			_crouching,on_foot or cockpit,prone)
		if on_foot and not _crouching and driver.active_action in ["rest","sleep"]:
			_camera.global_position.y -= driver.posture_drop
		elif driver.sleep_blend>0:
			var view := Transform3D(driver.global_basis.orthonormalized(),driver.eye_position())
			_camera.global_transform = _camera.global_transform.interpolate_with(view,driver.sleep_blend)
		_align_load(driver)
	if on_foot:
		var actor = local_actor()
		if actor and actor.sit_weight>0:
			_camera.global_position = _camera.global_position.lerp(actor.eye_position(),actor.sit_weight)
		elif actor and actor.active_action=="siphon":
			# Follow the bend towards the can without changing the player's aim.
			if not _crouching: _camera.global_position.y -= actor.posture_drop
			var weight: float = actor.GESTURE.sample_baked(actor.action_time/actor.action_duration)
			_camera.rotate_object_local(Vector3.RIGHT,-weight*clampf(_look.y+.8,0,.24))
		elif actor and not _crouching and actor.active_action=="wheel":
			_camera.global_position.y -= actor.posture_drop*.72
			# Follow the mechanic's lean so sleeves do not cover the tool.
			_camera.global_position -= actor.global_basis.z*(actor.posture_drop*.23)
	if _gear_lever.position != config.gear_lever or driver.active_action=="shift":
		_gear_lever.position = driver.lever_position()
	if on_foot and not passenger_view and prone>0:
		_camera.global_position = _camera.global_position.lerp(driver.eye_position(),smoothstep(0,0.25,prone))

func aimed_service_part() -> Node3D:
	if not on_foot: return null
	var eye := _camera.global_position
	var ray := -_camera.global_basis.z
	var local := _body.to_local(eye)
	var part: Node3D
	var point: Vector3
	if absf(local.x)<.48 and local.z < -config.hull_size.z*.5:
		point = _hood.to_global(_hood_edge)
		if Vector2(eye.x-point.x,eye.z-point.z).length()>.72: return null
		part = _oil_cap
	elif absf(local.x)>config.track_m*.5+.14 and absf(local.x)<config.track_m*.5+.81:
		var wheel := _wheels[(2 if local.x>0 else 0)+(1 if local.z>0 else 0)]
		point = wheel.to_global(Vector3(signf(local.x)*.14,0,0))
		if absf(local.z-wheel.position.z)>.4: return null
		part = wheel
	else: return null
	var offset := point-eye
	var depth := offset.dot(ray)
	if depth<=0 or depth>1.75 or (offset-ray*depth).length()>.22: return null
	var space := get_world_3d().direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye,point,6)).is_empty(): return null
	return part

func _prepare_gesture(dt: float, feet: Vector3) -> void:
	if driver.active_action=="sleep_van":
		if not bed_available():
			driver.active_action = ""
		else:
			driver.sleep_surface = _bed.global_transform.translated_local(Vector3.UP*.09)
			driver.has_sleep_surface = true
	_prepare_service(driver,dt,feet)

func _prepare_service(actor, dt: float, feet: Vector3) -> void:
	var servicing: bool = actor.active_action in ["oil","hood","service"]
	if not servicing and actor.active_action!="wheel": return
	var time: float = minf(actor.action_duration,actor.action_time+minf(dt,.1))
	if servicing:
		var phase: float = time/actor.action_duration
		var opening := smoothstep(.22,.46,phase)*(1.0-smoothstep(.62,.86,phase))
		_hood.rotation.x = maxf(_hood.rotation.x, _hood_angle+1.1*opening)
		var lip := _hood.to_global(_hood_edge+Vector3.RIGHT*.17)
		var panel := _oil_cap.global_position+_shell.global_basis*Vector3(.34,.015,-.10)
		actor.service_targets[0] = lip.lerp(panel,smoothstep(.32,.68,opening))
		actor.service_targets[1] = _hood.to_global(_hood_edge+Vector3.LEFT*.17) if actor.active_action=="hood" else _oil_cap.global_position+_shell.global_basis*Vector3(0,.06,-.08)
		return
	if actor.service_wheel<0:
		var nearest := INF
		for i in _wheels.size():
			var separation := _wheels[i].global_position.distance_squared_to(to_global(feet))
			if separation<nearest:
				nearest = separation
				actor.service_wheel = i
	var wheel := _wheels[actor.service_wheel]
	var normal := wheel.global_basis.x*signf(wheel.position.x)
	var hub := wheel.global_position+normal*.14
	if actor.wheel_tool.target(actor,hub,normal,time,config.wheel_radius): return
	var turn := .65*sin(8*time)
	actor.service_targets[0] = hub+_body.global_basis.y*config.wheel_radius*.84
	actor.service_targets[1] = hub+normal*.035+actor.global_basis.orthonormalized()*Vector3(-sin(turn),cos(turn),0)*.13

func show_sleep(place: String, target: Node3D) -> void:
	if not on_foot or place=="chair":
		show_driver_action("rest" if place=="chair" else "sleep")
		return
	if place=="van" and not bed_available(): return
	_reset_prone()
	driver.play_action("sleep_"+place)
	if place in ["bed","tent"] and is_instance_valid(target):
		var support := target.global_transform.orthonormalized()
		if place=="bed": support.basis *= Basis(Vector3.UP,PI)
		driver.sleep_surface = support.translated_local(Vector3.UP*(.07 if place=="bed" else .115))
		driver.has_sleep_surface = true
	_update_camera(0,false)

func show_driver_action(id: String, source := "") -> void:
	driver.play_action(id)
	if id=="wheel" and source.get_slice("/",1) in ["spare","inflate","patch"]:
		var wheel := source.get_slice("/",2).to_int()
		driver.wheel_tool.equip(driver,source.get_slice("/",1))
		if wheel>=0 and wheel<_wheels.size(): driver.service_wheel = wheel
	if not on_foot and not cockpit:
		return_to_exterior = true
		cockpit = true
		_look = Vector2.ZERO
	_update_camera(0,false)

func walking_save() -> Dictionary:
	return {"foot_x":_walk_pos.x,"foot_y":_walk_pos.y,"foot_z":_walk_pos.z,
		"look_yaw":_look.x,"look_pitch":_look.y,"crouched":_crouching}

func restore_driver(pose: Dictionary) -> void:
	_reset_prone()
	if not pose.has("foot_x"): return
	on_foot = true
	_walk_pos = Vector3(pose.foot_x,pose.foot_y,pose.foot_z)
	_look = Vector2(pose.look_yaw,pose.look_pitch)
	_crouching = pose.get("crouched",false)
	driver.initialized = false

func driver_state() -> Dictionary:
	var state := {"walking":on_foot,"position":_walk_pos,"yaw":rotation.y + _look.x,"crouch":_crouching,
		"visibility":_trip.inventory.protection("visibility") if on_foot and _trip else 0.0,
		"gesture":driver.active_action,"gesture_time":driver.action_time,"gesture_serial":driver.action_serial,
		"look":_look,"pouring":driver.pouring,"held_item":driver.held_item,
		"frozen":on_foot and _trip and _trip.get_meta("driver_prone",false),
		"prone":smoothstep(0,1,_prone_progress)}
	if _pet_model.visible: state.pet_pose = _pet_model.transform
	if not driver.active_action.is_empty(): state.gesture_duration = driver.action_duration
	if driver.active_action=="wheel": state.service_wheel = driver.service_wheel
	if driver.active_action in ["sleep_bed","sleep_tent"] and driver.has_sleep_surface:
		state.sleep_surface = driver.sleep_surface
	return state

func _make_sound(music: bool) -> AudioStreamWAV:
	var sample_rate := 16000
	var seconds := 1
	var pcm := PackedByteArray()
	pcm.resize(seconds*sample_rate*2)
	for i in range(sample_rate*seconds):
		var t := float(i)/sample_rate
		var value: float
		if music:
			var envelope := minf(t * 85.0, 1.0) * exp(-t * 5.2)
			var phase := TAU * 220.0 * t
			value = (sin(phase) + 0.33*sin(phase*2.0) + 0.12*sin(phase*3.0))*envelope*0.32
		else:
			value = sin(TAU*48.0*t+0.57*sin(TAU*24.0*t))*0.46 + sin(TAU*96.0*t)*0.14
		pcm.encode_s16(i*2, int(value*30000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = sample_rate
	sound.data = pcm
	sound.loop_mode = AudioStreamWAV.LOOP_DISABLED if music else AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = sample_rate*seconds
	return sound

func _update_sound(enabled: bool, dt: float) -> void:
	if _engine == null:
		return
	var strength: float = environment_sample.get("sound", 0.0)
	var precipitation: float = environment_sample.get("precipitation",0.0)
	if precipitation > 0.0:
		strength *= clampf(1.0-environment_sample.get("snowfall",0.0)/precipitation,0,1)
	elif environment_sample.get("forecast_weather",environment_sample.get("weather","")) in ["Снег","Метель"]:
		strength = 0.0
	var rain := "drizzle" if strength < .4 else "rain" if strength < .81 else "downpour"
	var raining := enabled and strength > 0.001 and shelter < .99
	if raining and _rain_player.stream != Bank.sounds[rain]: _rain_player.stream = Bank.loop(rain)
	if raining != _rain_player.playing:
		if raining: _rain_player.play()
		else: _rain_player.stop()
	_rain_player.volume_db = (-18.0 if on_foot else -26.0) + linear_to_db(maxf(strength*(1.0-shelter),0.001))
	var engine_on: bool = enabled and not on_foot and vehicle_state.engine in ["idle", "running"] and tank_percent>0 and (not road_world or road_world.water_depth(position.x,position.z)<.9)
	var cue := "engine_in" if cockpit or passenger_view else "engine_out"
	if engine_on and _engine.stream != Bank.sounds[cue]: _engine.stream = Bank.loop(cue)
	if engine_on != _engine.playing:
		if engine_on: _engine.play()
		else: _engine.stop()
	_engine.pitch_scale = 0.65 + _engine_revs() / 3500.0
	_engine.volume_db = (-34.0 if cockpit else -30.0) + absf(speed)*.22 + 4.0*_engine_load + 3.0*shelter
	var loaded := engine_on and _engine_load>.015
	if loaded != _load_sound.playing:
		if loaded: _load_sound.play()
		else: _load_sound.stop()
	_load_sound.pitch_scale = _engine.pitch_scale
	_load_sound.volume_db = _engine.volume_db + linear_to_db(maxf(.001,_engine_load))
	if (enabled or music_preview) and _radio_on and vehicle_state.ignition != "off":
		var album_id := _album_id()
		if _station != album_id:
			if not _select_track(0):
				_stop_media()
				_station = album_id
		if _album:
			_music.stream_paused = false
			_music.volume_db = -13.0 if not on_foot else -21.0 - minf(_walk_pos.length(),20.0)
		else:
			_beat_elapsed -= dt
			if _beat_elapsed <= 0.0: _play_radio_beat()
	else:
		_music.stream_paused = true
		_radio.stop()
		_bass.stop()
	_radio.volume_db = -23.0 if not on_foot else -31.0 - minf(_walk_pos.length(),20.0)
	_bass.volume_db = _radio.volume_db - 5.0

func _next_track() -> void:
	if _album and _radio_on: _select_track((_track + 1) % _album.tracks.size())

func _play_radio_beat() -> void:
	# Two sample voices cover all discs. Each disc has a fixed key, tempo and picking pattern.
	const CHORD_ROOTS := [0, 5, 9, 7]
	const PICK := [0, 7, 12, 4, 7, 12, 16, 7]
	var seed_value := posmod(Stable.of(_disc),4096)
	var chord: int = CHORD_ROOTS[posmod(floori(_radio_beat / 8.0) + seed_value % 4, 4)]
	var key_offset := seed_value % 7 - 3
	var pick: int = PICK[posmod(_radio_beat * (1 if seed_value % 2 == 0 else 3) + seed_value % 8, 8)]
	if chord == 9 and pick in [4,16]:
		pick -= 1
	_radio.pitch_scale = pow(2.0, (key_offset + chord + pick) / 12.0)
	_radio.play()
	if _radio_beat % 4 == 0:
		_bass.pitch_scale = pow(2.0, (key_offset + chord - 12) / 12.0)
		_bass.play()
	_radio_beat = (_radio_beat + 1) % 32
	_beat_elapsed += 0.28 + (seed_value % 10)*0.023

func sync_passenger(meters: float, mps: float, lateral: float, look_enabled := true, heading := 0.0) -> void:
	var dt := clampf(get_process_delta_time(), 0.0, 0.1)
	var smoothing := 1.0 - exp(-dt * 15.0)
	if absf(distance - meters) > 15.0:
		distance = meters
		position.x = lateral
	else:
		distance = lerpf(distance, meters, smoothing)
		position.x = lerpf(position.x, lateral, smoothing)
	rotation.y = lerp_angle(rotation.y,heading,smoothing)
	sync_passenger_pose(mps, look_enabled)

func sync_passenger_pose(mps: float, look_enabled := true, delta := -1.0) -> void:
	var dt := clampf(get_process_delta_time() if delta < 0.0 else delta, 0.0, 0.1)
	_sync_payload()
	speed = clampf(mps, -REVERSE_SPEED, config.top_speed_mps)
	_active = look_enabled
	if look_enabled: _pad_look(dt)
	if on_foot and look_enabled: _walk_input(dt)
	_orient_wheels()
	_update_camera(dt, look_enabled)
	_update_sound(true, dt)

func _can_step(step: Vector3) -> bool:
	if step.is_zero_approx() or not is_inside_tree():
		return true
	var origin := to_global(_walk_pos + Vector3.UP * 0.88)
	_collision_query.from = origin
	_collision_query.to = origin + global_basis * (step + step.normalized() * 0.25)
	return get_world_3d().direct_space_state.intersect_ray(_collision_query).is_empty()

func _engine_revs() -> float:
	return vehicle_state.revs(speed, config)

func _build_steering_wheel(frame: Node3D) -> void:
	# The driver and the rim share a tilted axis. The authored rim already
	# includes the tilt in its vertices, so undo it beneath the moving pivot.
	_steering_wheel = Node3D.new()
	_shell.add_child(_steering_wheel)
	_steering_wheel.rotation.x = -.31
	if frame:
		var wheel: Node3D = frame.get_node("Steering")
		_steering_wheel.position = wheel.position
		wheel.reparent(_steering_wheel,false)
		wheel.transform = Transform3D(_steering_wheel.basis.inverse(),Vector3.ZERO)
		return
	_steering_wheel.position = config.steering_wheel
	var vinyl := _material("#3a4039")
	var trim := _material("#c9c4a8")
	var wood := _material("#865539")
	var rim := TorusMesh.new()
	rim.inner_radius = 0.144
	rim.outer_radius = 0.16
	rim.rings = 32
	rim.ring_segments = 8
	_part(_steering_wheel,Vector3.ZERO,Vector3.ONE,vinyl,rim).rotation.x = PI/2
	for angle in [-1.76,1.76]:
		var spoke := _part(_steering_wheel,Vector3(-sin(angle)*0.078,cos(angle)*0.078,0),Vector3(0.018,0.15,0.017),trim)
		spoke.rotation.z = angle
	_part(_steering_wheel,Vector3.ZERO,Vector3(0.095,0.052,0.04),wood)

func _build_instruments(frame: Node3D) -> void:
	# Rebuild with the shell so the camper and wagon never share old pivots.
	if not frame:
		_part(_shell,Vector3(0,1.09,-0.83),Vector3(1.72,0.245,0.39),_material("#3a4039"))
		_part(_shell,Vector3(0,1.14,-0.625),Vector3(1.67,0.15,0.021),_material("#865539"))
	_instruments = InstrumentCluster.new()
	_shell.add_child(_instruments)
	_instruments.build(self,frame.get_node("Cluster") if frame else null)
	_pressure_needle = _instruments.needles.pressure
	_pressure_label = _instruments.readouts.pressure
	set_environment_sample(environment_sample,tire_condition,tire_type)
	_instruments.update(self)

func _build_driving_controls() -> void:
	var vinyl := _material("#3a4039")
	var wood := _material("#865539")
	var trim := _material("#c9c4a8")
	_part(_body,Vector3(-0.44,1.12,-0.54),Vector3(0.066,0.075,0.17),vinyl)
	_fittings.build_controls(self)
	for x in [0.29,0.65]:
		for i in 4:
			_part(_body,Vector3(x,1.18 + i*0.012,-0.607),Vector3(0.2,0.006,0.014),vinyl)
	_part(_body,Vector3(0.46,1.035,-0.619),Vector3(0.51,0.1,0.019),wood)
	_part(_body,Vector3(0.46,1.056,-0.602),Vector3(0.079,0.014,0.018),trim)
	_part(_body,Vector3(0,0.805,-0.12),Vector3(0.23,0.2,0.78),vinyl)
	_body.add_child(_gear_lever)
	_part(_gear_lever,Vector3(0,-.11,.02),Vector3(0.022,0.21,0.022),trim).rotation.x = -0.18
	_part(_gear_lever,Vector3.ZERO,Vector3(0.067,0.06,0.065),wood)
	for x in [-0.43,-0.31]:
		_part(_body,Vector3(x,0.78,-0.78),Vector3(0.068,0.1,0.027),vinyl).rotation.x = -0.39
	_part(_body,Vector3(0,1.71,-0.79),Vector3(0.035,0.11,0.034),vinyl)
	_part(_body,Vector3(0,1.66,-0.78),Vector3(0.28,0.085,0.036),vinyl)
	_part(_body,Vector3(0,1.66,-0.757),Vector3(0.25,0.065,0.012),_material("#8eaaa8"))

func _build_cabin() -> void:
	_build_driving_controls()
	for i in 3:
		var upgrade := Node3D.new()
		_body.add_child(upgrade)
		upgrade.visible = false
		_upgrades.append(upgrade)
	var steel := _material("#b1b8ae")
	var bottle := _material("#a6593c")
	_part(_upgrades[0], Vector3(-0.02,1.27,-0.87),Vector3(0.07,0.22,0.07),bottle,_wheel_mesh)
	_part(_upgrades[0], Vector3(-0.02,1.41,-0.87),Vector3(0.067,0.06,0.067),steel,_wheel_mesh)
	_part(_upgrades[1], Vector3(0.35,1.21,-0.92),Vector3(0.09,0.12,0.09),bottle,_wheel_mesh)
	for side in [-1,0,1]:
		var leaf := _part(_upgrades[1],Vector3(0.35+0.035*side,1.33,-0.92), Vector3(0.056,0.14,0.045),_material("#779663"))
		leaf.rotation.z = -side*0.52
	var amber := _material("#ffc46c")
	amber.emission_enabled = true
	amber.emission = Color("#ffc46c")
	for i in 8:
		var sag := sin(float(i)*PI/7.0)*0.07
		_part(_upgrades[2], Vector3(-0.73+i*0.21,1.72-sag,-0.95),Vector3(0.23,0.012,0.015), _material("#424848"))
		_part(_upgrades[2], Vector3(-0.73+i*0.21,1.69-sag,-0.95),Vector3(0.043,0.052,0.045), amber)
	_body.add_child(_pet_model)
	_pet_model.visible = false
	_pet_fur.roughness = 0.95
	_part(_pet_model, Vector3(0,0.27,0.09), Vector3(0.34,0.48,0.41),_pet_fur)
	_part(_pet_model, Vector3(0,0.59,-0.07), Vector3(0.37,0.31,0.32),_pet_fur)
	_part(_pet_model, Vector3(0,0.53,-0.24), Vector3(0.19,0.12,0.16),_material("#927e69"))
	var dark := _material("#292928")
	_part(_pet_model, Vector3(0,0.56,-0.33), Vector3(0.095,0.06,0.035), dark)
	for side in [-1,1]:
		var ear := _part(_pet_model, Vector3(0.12*side,0.79,-0.03),Vector3(0.12,0.18,0.12),_pet_fur)
		ear.rotation.z = -0.22*side
		_part(_pet_model,Vector3(0.108*side,0.62,-0.235),Vector3(0.046,0.046,0.028),dark)
		_part(_pet_model,Vector3(0.11*side,0.09,-0.12),Vector3(0.10,0.17,0.21),_pet_fur)
	var tail := _part(_pet_model,Vector3(0.16,0.33,0.32),Vector3(0.11,0.34,0.16),_pet_fur)
	tail.rotation.x = 0.52

func _position_pet() -> void:
	if external_pet and not passenger_view: return
	if _pet_model.visible:
		if on_foot:
			_pet_model.position = _walk_pos + Vector3(1.05,0,0.55).rotated(Vector3.UP,_look.x)
			_pet_model.position.y = _walk_pos.y
			_pet_model.rotation.y = _look.x
		else:
			_pet_model.position = Vector3(0,0.96,.93) if passengers.riders.has(0) else Vector3(0.43,0.94,-0.04)
			_pet_model.rotation.y = 0.26
		if _trip and road_world: preload("res://scripts/world/road_life.gd").pose_pet(self,_trip)

func sync_appearance(paint_index: int, dirt: float, pet: String, music: String, hour: float, interior_level: int = 0, weather: String = "Ясно", fuel_percent: float = 78.0) -> void:
	tank_percent = fuel_percent
	var level := clampf(dirt/100.0,0,1)
	var mud := minf(_trip.mud/100.0,level) if _trip else 0.0
	_dirt.set_shader_parameter("buildup",level)
	_dirt.set_shader_parameter("mud",mud)
	_splashes.set_shader_parameter("buildup",level)
	_splashes.set_shader_parameter("mud",mud)
	if _dirt_level != level:
		_dirt_level = level
		_sync_glass(not on_foot and cockpit)
		if vehicle_state.lights != "off": _sync_lights()
	for panel in _custom_panels:
		panel.material_override.albedo_color = _custom_panels[panel].lerp(Color("#897860"), level*.28)
	var paint: Color = PAINT_COLORS[posmod(paint_index, PAINT_COLORS.size())]
	set_paint(paint.lerp(Color("#897860"), clampf(dirt / 100.0,0.0,1.0)*0.77))
	if _pet_kind != pet:
		_pet_kind = pet
		_pet_model.visible = not pet.is_empty()
		var cat := pet.to_lower().contains("кот")
		_pet_fur.albedo_color = Color("#514b4c") if cat else Color("#dcdbcb")
		_pet_model.scale = Vector3.ONE*(0.68 if cat else 0.88)
		_position_pet()
	for i in _upgrades.size():
		_upgrades[i].visible = i < interior_level

	_sync_media(music)
	var day := float(_trip.game_day()) if _trip else 0.0
	var summer := .5+.5*cos(TAU*(day+hour/24.0)/48.0)
	night_lights(hour < lerpf(8.5,4.5,summer) or hour >= lerpf(16.0,21.0,summer) or weather == "Туман")

func _make_rain() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 604
	var pcm := PackedByteArray()
	pcm.resize(32000)
	var low := 0.0
	for i in 16000:
		low = lerpf(low,rng.randf_range(-1,1),0.23)
		var fade := clampf(minf(i,15999-i)/80.0,0.0,1.0)
		pcm.encode_s16(i*2,int(low*fade*27000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = 16000
	sound.data = pcm
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = 16000
	return sound
