extends RefCounted

const DIR := "res://assets/sounds/"
const Catalog := preload("res://scripts/station/loot_catalog.gd")
static var sounds := {}
static var albums := []

static func prepare() -> void:
	if not sounds.is_empty(): return
	for file in ResourceLoader.list_directory(DIR):
		if file.ends_with(".ogg"): sounds[file.get_basename()] = load(DIR+file)
	for index in Catalog.RECORDS.size():
		var album_path := "res://assets/music/album_%02d.tres" % index
		albums.append(load(album_path) if ResourceLoader.exists(album_path) else null)

static func loop(cue: String) -> AudioStreamOggVorbis:
	var clip: AudioStreamOggVorbis = sounds.get(cue)
	if clip: clip.loop = true
	return clip
