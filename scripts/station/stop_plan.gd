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
const TRIMS := ["#e6c590","#a9d2c3","#d98a58","#92aec0","#c1c886","#e7dfa9"]
const INTERIORS := [
	# Work surface, bench, record rack and exchange tray in metres from the room centre.
	[Vector3(1.82,.91,1.48),Vector3(.45,.48,3.08),Vector3(-.82,1.30,3.37),Vector3(-1.38,.83,1.9)],
	[Vector3(.40,.91,1.30),Vector3(1.58,.48,3.08),Vector3(-1.65,1.30,3.37),Vector3(-1.77,.83,.68)],
	[Vector3(-1.52,.91,1.12),Vector3(-.85,.48,3.08),Vector3(1.58,1.30,3.37),Vector3(1.68,.83,1.89)],
	[Vector3(1.27,.91,-.04),Vector3(.75,.48,3.08),Vector3(-1.53,1.30,3.37),Vector3(-1.93,.83,1.65)]
]

static func _furniture(layout: int, house: bool, familiar: bool) -> Dictionary:
	var room: Array = INTERIORS[layout]
	if house:
		if familiar:
			# Keep the arrival lodges' record shelf and exchange tray in their
			# familiar positions. Their work tables face the inner wall.
			var table: Vector3 = [room[0],Vector3(1.71,.91,.98),Vector3(1.36,.91,.49),Vector3(1.43,.91,1.88)][layout]
			return {"table":table,"bench":Vector3(.45,.48,3.08),"rack":INTERIORS[0][2],"tray":INTERIORS[0][3]}
		return {"table":room[0],"bench":room[1],"rack":room[2],"tray":room[3]}
	var at: Vector3 = [Vector3(0,.83,.6),Vector3(.62,.83,-.32),Vector3(-.3,.83,.02),Vector3(.46,.83,.91)][layout]
	return {"table":at,"bench":at+Vector3(0,-.37,1.02),"rack":Vector3(-.92,1.3,-1.7) if familiar else Vector3(1.55,1.3,-2.61),
		"tray":Vector3(-1.38,.83,1.9) if familiar else Vector3(-2.28,.83,1.79)}

# Coordinates are relative to the finished floor. The stop builder snaps
# the exterior supports to the terrain; an unclaimed slot can remain empty.
static func _sockets(id: String, fixtures: Dictionary, house: bool, familiar: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(["sockets",id])
	var shelf: Vector3 = fixtures.rack
	var table: Vector3 = fixtures.table
	var seat: Vector3 = fixtures.bench
	var tray: Vector3 = fixtures.tray
	var bin_x := rng.randf_range(-.29,.29)
	var porch_x := rng.randf_range(-.36,.36)
	var bush_x := rng.randf_range(3.21,4.52)
	var bush_z := rng.randf_range(4.5,6.12)
	var stock := {
		"rack_music":["media_rack",shelf+Vector3.RIGHT*(0.0 if familiar else rng.randf_range(-.41,.41))],
		"table_tin":["shelf",table+Vector3(-.4 if house else -.9,.215,.04 if familiar else rng.randf_range(-.27,.27))],
		"bench_flask":["shelf",seat+Vector3(-.05 if familiar else rng.randf_range(-.88,.88),.24,0) if house else table+Vector3(.4,.27,0)],
		"tool_box":["crate",Vector3(1.85+bin_x,.64,4.35)],
		"visitor_boot":["trunk",Vector3(.15+rng.randf_range(-.33,.33),.61,4.5)],
		"porch_bin":["awning",Vector3(-1.78+porch_x,.92,4.48)],
		"hedge_cache":["bushes",Vector3(bush_x,.34,bush_z+.59)],
		"exchange_tray":["exchange",tray+Vector3.UP*.08],
		"counter_left":["counter",Vector3(-2.93,1.305,rng.randf_range(.66,1.39))],
		"counter_right":["counter",Vector3(-2.93,1.305,rng.randf_range(2.42,3.21))],
		"window_pot":["window",Vector3(rng.randf_range(.58,1.03),1.535,-3.39)],
		"floor_bag":["floor",Vector3(rng.randf_range(1.12,2.1),.177,-1.92)],
		"lower_stack":["shelf",Vector3(2.78,.728,-.41)],
		"side_basket":["bushes",Vector3(bush_x+.38,.34,bush_z-.52)]}
	if not house:
		stock.window_pot[1] = Vector3(rng.randf_range(-1.15,-.37),1.535,-2.65)
		stock.lower_stack[1] = Vector3(2.67,.728,.15)
	return stock

static func generate(id: String, kind: String, road_class: String, biome: int, settlement: float, start: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of([id,kind,road_class,biome])
	var layout := rng.randi_range(0,3)
	var building := rng.randi_range(0,3)
	var local_lodge := id.get_slice(":",0)=="lodge" and id.get_slice(":",2) in ["farm","valley"]
	if local_lodge:
		# The two road crews sharing the station approach build opposite yards.
		var twin := 1 if id.ends_with(":valley") else 0
		var seed_value := id.get_slice(":",1).to_int()
		layout = posmod(seed_value+twin,3)
		building = posmod(Stable.of(["house",seed_value])+twin,4)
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
	var house := kind not in ["Смотровая","Лагерь"]
	var familiar := start or local_lodge
	var interior := 0 if start else posmod(Stable.of(["interior",id]),4)
	var furniture := _furniture(interior,house,familiar)
	# Interior and finish share the same address. Avoid selecting both from
	# correlated low bits, without advancing the layout or loot generators.
	var finish_seed := Stable.of(["finish",id,role,biome])
	var decoration := posmod(finish_seed if familiar else finish_seed >> 32,4*TRIMS.size())
	var trim := Color(TRIMS[decoration%TRIMS.size()]).lerp(profile.foliage,.17)
	return {"type":kind,"name":nameplate,"road_class":road_class,"biome":biome,
		"civilization":settlement,"inhabited":inhabited,"layout":layout,"building":building,
		"interior":interior,"decor":decoration,"trim":trim,"furniture":furniture,"sockets":_sockets(id,furniture,house,familiar),
		"center":center,"door":door,"parking":parking,"driveway":driveway,
		"story_point":center+Vector3(-3.38,1.58,-3.04),
		"role":role,"second_role":visitor,"story":story,"shift":shift,"second_shift":second_shift,
		"residents":[names[first],names[(first+1)%names.size()]] if inhabited and not start and rng.randf()<0.45 else [names[first]],
		"roof":Color(ROOFS[rng.randi_range(0,5)]) if not start else Color("#ac5846")}

