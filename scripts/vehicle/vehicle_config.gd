class_name VehicleConfig
extends Resource
## SI units. The sprung mass is supported by four independent wheel rays.
@export var mass_kg := 1350.0
@export var center_of_mass_height := 0.48
@export var wheel_radius := 0.39
@export var suspension_travel := 0.30
@export var spring_n_per_m := 31000.0
@export var damping_ns_per_m := 4200.0
@export var anti_roll_n_per_m := 8000.0
@export var dry_grip := 1.0
@export var dirt_grip := 0.57
@export var max_steer_low := 34.0
@export var max_steer_high := 9.0
@export var steer_speed_ref := 28.0
@export var steer_rate := 3.5
@export var front_brake_n := 8500.0
@export var rear_brake_n := 5540.0
@export var engine_force_n := 10200.0
@export var torque_curve: Curve
