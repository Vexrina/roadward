extends RefCounted

# A stop's address also seeds its architecture. Socket coordinates stay in the
# yard frame (positive X is inland); the road generator owns that frame.
const Stable := preload("res://scripts/world/stable_hash.gd")
const PlaceNames := preload("res://scripts/station/place_names.gd")
const Regions := preload("res://scripts/world/region_data.gd")
const RESIDENTS := {
	"Кафе":["повар","хозяйка кафе"],
	"Ферма":["пастух","сыровар"],
	"Заправка": ["дежурная АЗС","водитель почты"],
	"Гараж": ["автомеханик","сварщик"],
	"Рыбацкий домик": ["лодочник","рыбачка"],
	"Смотровая": ["наблюдатель","фотограф"],
	"Лагерь": ["проводник","почтальон"],
	"Метеопост": ["метеоролог","радист"],
	"Дом дорожника": ["дорожный мастер","обходчица"],
}
const ROOFS := ["#9f4d3a","#456667","#697658","#756878","#9b7952","#5c7896"]

static func generate(id: String, kind: String, road_class: String, biome: int, settlement: float, start: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of([id,kind,road_class,biome])
	var layout := rng.randi_range(0,3)
	var building := rng.randi_range(0,3)
	if id.get_slice(":",0) == "lodge" and id.get_slice(":",2) in ["farm","valley"]:
		# The two road crews sharing the station approach build opposite yards.
		var twin := 1 if id.ends_with(":valley") else 0
		var seed_value := id.get_slice(":",1).to_int()
		layout = posmod(seed_value+twin,3)
		building = posmod(seed_value+1+twin,3)
	if start:
		# The departure station is also the authored first meeting and tutorial.
		layout = 0
		building = 0
	var highway := road_class == "highway"
	var center: Vector3 = ([Vector3(16,0,0),Vector3(17.6,0,-3.3),Vector3(17.5,0,3.8),Vector3(18.5,0,-1.7)] if highway else [Vector3(8.4,0,-1),Vector3(9.8,0,-3.3),Vector3(10,0,3.8),Vector3(9.4,0,-1.7)])[layout]
	var parking: Vector3 = ([Vector3(10,0,-6.1),Vector3(10.7,0,4.6),Vector3(10.6,0,-4.2),Vector3(11.1,0,6.1)] if highway else [Vector3(2.4,0,-6.2),Vector3(3.4,0,4.6),Vector3(3.5,0,-4.2),Vector3(2.6,0,6.1)])[layout]
	var driveway := Vector3(5.0 if highway else -3.2,0,parking.z+signf(parking.z)*6.5)
	var door := center + Vector3(-3.22,0,-1.62)
	var inhabited := start or biome != 8 and rng.randf() < 0.72+settlement*0.25
	var role: String = RESIDENTS[kind][rng.randi_range(0,1)] if inhabited else "путник"
	var nameplate := PlaceNames.generate(id,biome)
	var profile = Regions.profile(biome)
	var names: PackedStringArray = profile.residents
	var first := rng.randi_range(0,names.size()-1)
	var story: String = profile.story_pool.compose(rng,kind)
	var shifts: PackedInt32Array = profile.resident_shifts
	var shift: int = shifts[rng.randi_range(0,shifts.size()-1)] if not shifts.is_empty() else 0
	var second_shift := posmod(shift+2,4)
	if second_shift not in shifts:
		for candidate in shifts:
			if candidate!=shift:
				second_shift = candidate
				break
	var roles: PackedStringArray = profile.resident_roles
	var visitor: String = roles[first%roles.size()] if not roles.is_empty() else "путник"
	if not inhabited: role = visitor
	elif not start and first%2==0:
		var local_role := role
		role = visitor
		visitor = local_role
	return {"type":kind,"name":nameplate,"road_class":road_class,"biome":biome,
		"civilization":settlement,"inhabited":inhabited,"layout":layout,"building":building,
		"center":center,"door":door,"parking":parking,"driveway":driveway,
		"story_point":center+Vector3(-3.38,1.58,-3.04),
		"role":role,"second_role":visitor,"story":story,"shift":shift,"second_shift":second_shift,
		"residents":[names[first],names[(first+1)%names.size()]] if inhabited and not start and rng.randf()<0.45 else [names[first]],
		"roof":Color(ROOFS[rng.randi_range(0,5)]) if not start else Color("#ac5846")}

