extends Resource

@export_enum("shy","careful","peaceful","danger") var behavior: String
@export var scale_factor: float
@export_range(0.1,1000,0.1,"suffix:kg") var mass_kg := 1.0
@export var fur: Color
@export var speed_mps: float
@export var notice_m: float
@export var day_weight := 3
@export var night_weight := 1
@export var season_weights := PackedInt32Array([1,1,1,1])
@export var group_size := 1
