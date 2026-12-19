extends Resource

@export var id: StringName
@export var title: String
@export_enum("none","camera","bench","antenna","cans","fence","flag","prints","sprouts","net","guitar","basket","toolbox") var prop := "none"
@export_enum("breakdown", "barter", "crossing") var scene_kind: String
@export var regions: PackedInt32Array
@export var hours := Vector2(0, 24)
@export var weather: PackedStringArray
@export var setup: String
@export var action: String
@export var cost: String
@export var reward: String
@export var outcome: String
@export var minutes := 10
@export var once := true

func matches(region: int, hour: float, sky: String) -> bool:
	if not region in regions or (not weather.is_empty() and not sky in weather):
		return false
	if hours.x < hours.y:
		return hour >= hours.x and hour < hours.y
	return hour >= hours.x or hour < hours.y

func furnish(site) -> void:
	var base := Vector3(-1.7,0,-0.6)
	var red := Color("#b04739")
	match prop:
		"camera":
			for i in 3:
				var yaw := TAU*i/3
				site.world._put(site.batches,0,base+Vector3(-0.2,0.64,0).rotated(Vector3.UP,yaw),Vector3(0.06,1.34,0.06),site.METAL,yaw,-0.3)
			site.box(base+Vector3.UP*1.35,Vector3(0.42,0.25,0.26),site.METAL)
			site.box(base+Vector3(0,1.35,0.2),Vector3(0.15,0.15,0.14),site.CREAM)
		"bench","fence":
			var height := 0.45 if prop=="bench" else 1.05
			for i in [-1,1]:
				site.box(base+Vector3(0,height*0.5,i*0.84),Vector3(0.14,height,0.14),site.WOOD)
			site.box(base+Vector3.UP*height,Vector3(0.61 if prop=="bench" else 0.1,0.13,2.1),site.WOOD)
		"antenna":
			site.box(base+Vector3.UP*1.7,Vector3(0.07,3.4,0.07),site.METAL)
			for i in 3:
				site.box(base+Vector3(0,2.5+i*0.4,0),Vector3(1.7-i*0.32,0.05,0.05),site.CREAM)
		"cans":
			for i in 3:
				var foot := base+Vector3(0,0,i*0.45)
				site.box(foot+Vector3.UP*0.3,Vector3(0.26,0.6,0.36),site.METAL)
				site.box(foot+Vector3.UP*0.64,Vector3(0.08,0.08,0.2),site.CREAM)
		"flag":
			for i in 3:
				var foot := base-Vector3(0,0,i*1.7)
				site.box(foot+Vector3.UP*0.46,Vector3(0.05,0.92,0.05),site.WOOD)
				site.box(foot+Vector3(0.15,0.8,0),Vector3(0.32,0.24,0.02),red)
		"prints":
			for i in 7:
				site.box(base+Vector3(0.2*(i%2),0.025,i*0.28),Vector3(0.13,0.03,0.16),site.WOOD.darkened(0.45))
		"sprouts":
			for i in 3:
				site.world._put(site.batches,1,base+Vector3(0,0.52,i*0.6),Vector3(0.5,1.04,0.5),Color("#557553"))
		"net":
			for i in 7:
				site.box(base+Vector3(0,0.2*i,0),Vector3(0.025,0.025,1.3),site.CREAM)
				site.box(base+Vector3(0,0.6,0.2*i-0.6),Vector3(0.025,1.2,0.025),site.CREAM)
		"guitar":
			for i in 2:
				site.world._put(site.batches,2,base+Vector3.UP*(0.26+0.32*i),Vector3(0.53-0.08*i,0.5,0.19),site.WOOD)
			site.box(base+Vector3.UP*0.98,Vector3(0.11,0.82,0.08),site.METAL)
			site.box(base+Vector3(0,0.48,0.1),Vector3(0.14,0.14,0.03),site.METAL)
		"basket","toolbox":
			site.box(base+Vector3.UP*0.21,Vector3(0.52,0.42,0.75),red if prop=="toolbox" else site.WOOD)
			site.box(base+Vector3.UP*0.46,Vector3(0.08,0.08,0.29),site.METAL)
