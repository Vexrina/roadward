extends Resource

@export var style: String
@export var mood: String
@export var region: String
@export var tempo: int
@export var titles: PackedStringArray
@export var tracks: Array[AudioStream] = []

func track_title(index: int) -> String:
	if index >= 0 and index < titles.size(): return titles[index]
	return tr("Дорожка %02d") % (index + 1)
