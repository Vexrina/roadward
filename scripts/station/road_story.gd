extends Resource

@export var anchors: Dictionary
@export var thematic: Dictionary
@export var hooks: PackedStringArray
@export var details: PackedStringArray
@export var voices: PackedStringArray
@export var endings: PackedStringArray

func compose(rng: RandomNumberGenerator, kind: String) -> String:
	var local: Array = anchors.get(kind,[])
	var source = thematic.get(kind,self)
	var parts := PackedStringArray()
	if not local.is_empty(): parts.append(tr(local[rng.randi_range(0,local.size()-1)]))
	for pool: PackedStringArray in [source.hooks,source.details,source.voices,source.endings]:
		parts.append(tr(pool[rng.randi_range(0,pool.size()-1)]))
	return " ".join(parts)
