class_name VehicleConfig
extends Resource

@export var id := "wagon"
@export var title := "Старый универсал"
@export var mass_kg := 1350.0
@export var center_of_mass_height := 0.48
@export var hull_size := Vector3(1.86, 1.12, 4.1)
@export var wheel_radius := 0.39
# With a zero track, the left and right suspension probes share each axle.
@export var track_m := 1.88
@export var wheelbase_m := 2.7
@export var suspension_travel := 0.30
@export var spring_n_per_m := 31000.0
@export var damping_ns_per_m := 4200.0
@export var anti_roll_n_per_m := 14500.0
@export var dry_grip := 1.0
@export var dirt_grip := 0.57
@export var steering_curve: Curve = preload("res://scripts/vehicle/steering_curve.tres")
@export var max_steer_low := 36.0
@export var cornering_g := 1.46
@export var steer_rate := 3.5
@export var front_brake_n := 6700.0
@export var rear_brake_n := 4350.0
@export var engine_force_n := 5650.0
@export var torque_curve: Curve
@export_enum("front", "rear", "all") var drive := "rear"
@export_enum("manual", "automatic") var transmission_type := "manual"
@export var gear_ratios := PackedFloat32Array([17.0, 11.0, 8.0, 6.4, 5.4])
@export var reverse_ratio := 16.0
@export var final_drive := 1.0
@export var idle_rpm := 900.0
@export var redline_rpm := 6000.0
@export var upshift_rpm := 4800.0
@export var downshift_rpm := 2000.0
@export var shift_time_s := .3
@export_range(0, 1) var torque_cut_during_shift := .6
@export var top_speed_mps := 32.0
@export var rolling_resistance := .35
@export var air_resistance := .00085
@export var tire_types := PackedStringArray(["summer", "allseason", "winter", "studded", "offroad"])
@export var tire_pressure_bar := 2.2
@export var tire_width := .23
@export var tire_wear_per_m := .00036

@export_group("Fuel")
@export var fuel_type := "petrol"
@export var tank_liters := 40.0
@export var liters_per_100km := 32.0

@export_group("Cabin")
@export var driver_seat := Vector3(-.44, .14, .047)
@export var passenger_seats := PackedVector3Array([Vector3(.44,.14,.047),Vector3(-.43,.14,1.04),Vector3(.43,.14,1.04)])
@export var driver_eye := Vector3(-.44, 1.63, -.04)
@export var steering_wheel := Vector3(-.44,1.15,-.465)
@export var steering_grip := Vector3(.152,0,.012)
@export var gear_lever := Vector3(0,1.09,-.34)
@export var left_mirror := Vector3(-1.03,1.19,-.83)
@export var chase_offset := Vector3(0,2.38,7.45)
@export var chase_pivot := Vector3(0,1.12,0)
@export var notebook := Vector3(.55,1.26,-.79)
@export var navigator := Vector3(.16,1.36,-.8)
@export var media_rack := Vector3(.47,1.035,-.575)
@export var radio := Vector3(.04,1.125,-.607)
@export var has_bed := false
@export var has_stove := false
@export var bed := Vector3(-.55,1.05,1.21)
@export var stove := Vector3(.58,1.27,1.42)

@export_group("Body")
@export var body_model: PackedScene
## An imported frame supplies its own wheels, interior and articulated panels.
@export var frame_path: NodePath
@export var hood_path := NodePath("Hood")
@export var hatch_path := NodePath("Hatch")
@export var tray_path := NodePath("CargoTray")
@export var left_mirror_path: NodePath
@export var right_mirror_path: NodePath
@export var rear_window_path: NodePath
@export var hatch_lift := .62
@export var hatch_angle := -1.25
@export var window_zones := PackedStringArray(["Window"])
@export var mud_zones := PackedStringArray(["Mud"])
@export var left_headlamp := Vector3(-.65,.9,-2.14)
@export var rear_window := Vector3(0,1.43,1.67)
@export var roof_height := 1.82
@export var paint_zones := PackedStringArray(["Paint"])
@export var dirt_zones := PackedStringArray(["Body", "Bumper", "Door"])

@export_group("Storage")
## Raised shelf in body coordinates. Leave at zero for legacy cargo anchors.
@export var trunk_shelf_y := 0.0
@export var cargo_points := {
	"trunk":Vector3(0,1.23,1.89), "cabin":Vector3(.51,1.02,.92), "roof":Vector3(.58,2.03,.7),
	"rear":Vector3(-.64,.92,2.17), "side":Vector3(-1.08,.82,.8),
	"shelf":Vector3(.65,1.26,-.55), "toolbox":Vector3(.7,.82,1.8), "cabinet":Vector3(.79,1.03,1.51)}
@export var cargo_capacity := {
	"trunk":Vector3i(6,3,4), "cabin":Vector3i(3,2,2), "roof":Vector3i(4,2,4),
	"rear":Vector3i(2,3,2), "side":Vector3i(2,3,2),
	"shelf":Vector3i(3,1,1), "toolbox":Vector3i(2,2,2), "cabinet":Vector3i(2,1,1)}
@export var bicycle_mounts := {
	"rear":Transform3D(Basis.IDENTITY,Vector3(0,1.04,2.4)),
	"side":Transform3D(Basis(Vector3.UP,PI*.5),Vector3(-1.25,1.04,.98))}

static var _models := {}

# Only assembled vehicles live here. The other handling profiles in
# handling/ share the physics tests but are not selectable body models.
static func available() -> Dictionary:
	if not _models.is_empty(): return _models
	const DIRECTORY := "res://scripts/vehicle/"
	var files := ResourceLoader.list_directory(DIRECTORY)
	files.sort()
	if files.has("wagon.tres"):
		files.remove_at(files.find("wagon.tres"))
		files.insert(0,"wagon.tres")
	for file in files:
		if not file.ends_with(".tres") or not file.get_basename().is_valid_identifier(): continue
		var model := load(DIRECTORY+file)
		if model is VehicleConfig and model.id == file.get_basename() and model.title:
			_models[model.id] = model.title
	_models.make_read_only()
	return _models

func fuel_rate(speed_mps: float, cargo_kg: float) -> float:
	var aerodynamic := .24*pow(absf(speed_mps)/top_speed_mps,2)
	var load_factor := maxf(0.0,cargo_kg)/mass_kg
	return liters_per_100km / (1000.0*tank_liters) * (1.0 + aerodynamic + load_factor)

func revs_in_gear(speed: float, gear: int) -> float:
	if gear == 0 or gear > gear_ratios.size(): return 0.0
	var ratio := gear_ratios[gear-1] if gear > 0 else reverse_ratio
	return absf(speed)*60.0*ratio*final_drive/(TAU*wheel_radius)

func steering_limit(speed: float) -> float:
	return deg_to_rad(steering_curve.sample_baked(absf(speed))*max_steer_low/36.0)
