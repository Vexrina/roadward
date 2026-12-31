extends SceneTree

const World := preload("res://scripts/world/world.gd")
const Regions := preload("res://scripts/world/region_data.gd")
const Audio := preload("res://scripts/audio/road_audio.gd")
const Ambience := preload("res://scripts/world/region_ambience.gd")
var failures := 0

func _init() -> void:
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _test() -> void:
	Audio.Bank.prepare()
	_data()
	var world := World.new()
	root.add_child(world)
	world.ambience.setup()
	_audio(world.ambience)
	_plants(world)
	await create_timer(.15).timeout
	world.ambience.sync(world.environment_sample,0,false)
	await create_timer(.15).timeout
	print("Seasonal region failures ",failures)
	world.free()
	await create_timer(.2).timeout
	quit(1 if failures else 0)

func _data() -> void:
	for i in Regions.NAMES.size():
		var profile = Regions.profile(i)
		for species: String in profile.flora_weights:
			var curve: Vector4 = profile.flora_seasons[species]
			var night: float = profile.flora_night[species]
			check(curve.min_axis_index()!=curve.max_axis_index(),"Seasonal variation "+species)
			for value in [curve.x,curve.y,curve.z,curve.w,night]:
				check(value>=0 and value<=1,"Weight range "+species)
		for cue: String in profile.ambience:
			check(cue in Ambience.LOOPS or cue in ["birds","crickets","owl","dog","insects","shutters"],"Unrouted layer "+cue)
			check(Audio.Bank.sounds.get(cue) is AudioStreamOggVorbis,"Missing layer "+cue)
	check(Regions.seasons(0)==Vector4(1,0,0,0) and Regions.seasons(24)==Vector4(0,0,1,0),"Summer and winter solstices")
	check(Regions.seasons(48)==Regions.seasons(0) and Regions.seasons(6)==Vector4(.5,.5,0,0),"Season interpolation")
	check(Regions.seasons(47.999).distance_to(Regions.seasons(0))<.001,"Year boundary")

func _audio(mixer) -> void:
	var state := {"ambience":Regions.ambient_layers({"Степь":.25,"Хвойный лес":.75}),"wind":.65,"temperature_c":20}
	check(state.ambience.wind==1 and state.ambience.grass==.25 and state.ambience.pines==.75,"Ecotone weights")
	mixer.sync(state,1,true)
	check(mixer.layers.pines.playing and mixer.layers.grass.playing and not mixer.layers.surf.playing,"Ecotone loops")
	var ratio := db_to_linear(mixer.layers.pines.volume_db-mixer.layers.grass.volume_db)
	check(is_equal_approx(ratio,sqrt(3.0)),"Equal-power transition")
	state.ambience = Regions.ambient_layers({"Побережье":1.0})
	mixer.sync(state,1,true)
	check(mixer.layers.surf.playing and not mixer.layers.pines.playing,"Coastal loop replaces forest")
	check(Audio.animal_call(state,1,.1)=="birds" and Audio.animal_call(state,0,.1)=="crickets","Day and night calls")
	state.ambience = Regions.ambient_layers({"Болото":1.0})
	mixer.sync(state,0,true)
	check(mixer.layers.frogs.playing and not mixer.layers.surf.playing,"Warm marsh at night")
	state.temperature_c = -2
	mixer.sync(state,0,true)
	check(not mixer.layers.frogs.playing and Audio.animal_call(state,0,.1).is_empty(),"No winter frogs or crickets")
	state.ambience = Regions.ambient_layers({"Хвойный лес":1.0})
	check(Audio.animal_call(state,0,.1)=="owl","Forest owl")
	mixer.sync(state,0,false)
	for player: AudioStreamPlayer in mixer.layers.values():
		check(not player.playing,"Mute hidden world")

func _plants(world) -> void:
	world.update_world(0,0,12,0,0)
	var chunk: Node3D = world.chunks[0]
	var key := Vector2i.ZERO
	var strip: Dictionary = world._builder._strips[key]
	var plants: Array = strip.plants
	var trunks: PackedVector3Array = strip.trunks.duplicate()
	var count := 0
	for part in chunk.get_children():
		if not part is MultiMeshInstance3D: continue
		var vegetation: bool = part.material_override in [world.plant_material,world.rooted_material]
		check(part.multimesh.use_custom_data==vegetation,"Pool preserves only plant data")
		if vegetation: count += part.multimesh.instance_count
	var total := 0
	for group: Array in plants: total += group.size()
	check(count>0 and count==total,"Seasonal MultiMesh instances")
	check(world.plant_material.get_shader_parameter("daylight")>.9,"Summer daylight")
	var previous: Vector4 = world.plant_material.get_shader_parameter("seasons")
	world.update_world(0,0,0,0,24)
	check(world.last_game_day==24 and world.plant_material.get_shader_parameter("daylight")<.01,"Winter midnight")
	check(world.plant_material.get_shader_parameter("seasons")!=previous,"Updated material after sleep")
	check(world.chunks[0]==chunk and is_same(plants,world._builder._strips[key].plants),"Time change reuses geometry")
	var hits: int = world._builder.strip_hits
	world.update_world(375,0,12,0,24)
	check(not world.chunks.has(0),"Unloaded initial strip")
	world.update_world(0,0,12,0,24)
	check(world._builder.strip_hits>hits and is_same(plants,world._builder._strips[key].plants),"Cached plants reused")
	check(world._builder._strips[key].trunks==trunks,"Stable tree contacts")
	check(world.environment_sample.ambience==Regions.ambient_layers(world.environment_sample.weights),"Weather and sound use same region sample")
