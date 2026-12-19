extends SceneTree

const Regions := preload("res://scripts/world/region_sampler.gd")
const Graph := preload("res://scripts/world/route_graph.gd")
const Stable := preload("res://scripts/world/stable_hash.gd")
const Life := preload("res://scripts/world/road_life.gd")
const Wildlife := preload("res://scripts/world/wildlife.gd")
const Plan := preload("res://scripts/station/stop_plan.gd")
const Paths := preload("res://scripts/prival/footpaths.gd")
const Town := preload("res://scripts/prival/prival_town.gd")
const Journey := preload("res://scripts/journey/journey.gd")
const Act := preload("res://scripts/prival/prival_act.gd")
var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _init() -> void:
	call_deferred("_test")

func _hashes() -> void:
	var golden := FileAccess.get_file_as_string("res://tests/fixtures/stable_hash_06.txt").strip_edges().split("\n")
	var data := ["","a","foobar","Дальняя дорога"]
	for i in 48: data.append("станция:%d/стоянка:%d" % [floori(i/12.0),i])
	for i in 48: data.append(Vector3i(-i,i*31-11,107))
	check(golden.size()==100,"Golden set size")
	for i in data.size(): check(Stable.of(data[i])==golden[i].to_int(),"FNV-1a case %d" % i)

func _regions() -> void:
	var events := {}
	var animals := {}
	for i in 10:
		var profile = Regions.Profiles.profile(i)
		check(profile.id==i and profile.biome==Regions.Profiles.NAMES[i],"Region ID")
		check(profile.resident_roles.size()>=2 and not profile.resident_shifts.is_empty(),"Local residents")
		for shift in profile.resident_shifts: check(shift>=0 and shift<4,"Regional shift")
		check(profile.poi_pool.size()>=5 and profile.event_pool.size()>=8,"Regional pools")
		var pool = profile.story_pool
		check(pool.hooks.size()>=12 and pool.details.size()>=12 and pool.voices.size()>=6 and pool.endings.size()>=8,"Story pool size")
		for kind in profile.poi_pool:
			check(Plan.RESIDENTS.has(kind) and pool.anchors.has(kind) and pool.thematic.has(kind),"Unknown stop "+kind)
			check(profile.poi_pool[kind] is int and profile.poi_pool[kind]>0,"Invalid stop weight "+kind)
		var counts := {}
		var total := 0
		for weight: int in profile.poi_pool.values(): total += weight
		for roll in total:
			var kind := Regions.Profiles.choose(profile.poi_pool,roll)
			counts[kind] = counts.get(kind,0)+1
		check(counts==profile.poi_pool,"Exact stop weights "+profile.biome)
		for key in profile.event_pool:
			var event := Life.definition(key)
			check(event.id==key and i in event.regions and event.once,"Event "+key)
			check(event.cost.is_empty() or event.cost in Life.COSTS,"Unknown cost")
			events[key] = true
		for species in profile.fauna_weights:
			check(species in Wildlife.SPECIES,"Unknown animal")
			animals[species] = true
	check(events.size()>=40 and animals.size()>=8,"Event and wildlife count")
	var actual := {}
	for i in 5000:
		var kind: String = ["barter","breakdown","crossing"][i%3]
		var event := Life.choose("event:%s:107:tile/%d/0/east" % [kind,i],i%10,fposmod(i*1.7,24),["Ясно","Дождь"][floori(i/10.0)%2])
		if event: actual[event.id] = true
	check(actual.size()==events.size(),"Every event reachable: "+str(actual.size()))
	print("Events ",actual.size(),", animal species ",animals.size())
	for i in 2100:
		Regions.terrain_sample(Vector2(250*i,0),123)
		Regions.terrain_sample(Vector2.ZERO,123)
	check(Regions._uniform_tiles.has(Vector3i(0,0,123)) and not Regions._uniform_tiles.has(Vector3i(1,0,123)),"LRU retains frequently used tile")
	for seed_value in range(107,117):
		var known := {}
		for x in range(-9,10):
			for y in range(-9,10):
				var cell := Vector2i(x,y)
				var first := Regions._biome(cell,seed_value,known)
				for delta in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE,Vector2i(1,-1)]:
					if cell==Vector2i.UP and delta==Vector2i.DOWN: continue
					var adjacent := Regions._biome(cell+delta,seed_value,known)
					check(Regions.Profiles.neighbors(first,adjacent),"Geographic adjacency")
	var mixed := false
	for m in range(4000,10000,100):
		if Regions.sample(Vector2(0,-m),107).id==2: mixed = true
	check(mixed,"Mixed forest between the steppe and taiga")
	check(Regions._uniform_tiles.size()<=2048 and Regions._cells.size()<=256,"Bounded cache")

func _highway_stations() -> void:
	var trip := Journey.new()
	var types := {}
	var biomes := {}
	for seed_value in range(107,117):
		var graph := Graph.new(seed_value)
		trip.route_seed = seed_value
		check(graph.station_name(0,0)=="Заправка","Departure pump stays fixed")
		for number in range(1,385):
			var point := graph.highway_node(number*2)
			var region := Regions.sample(Vector2(point.x,point.z),seed_value)
			var pool: Dictionary = Regions.Profiles.profile(region.id).poi_pool
			biomes[region.id] = true
			trip.distance = number*Journey.STOP
			for route in 2:
				trip.route = route
				var id := "station:%d:%d/%d" % [seed_value,route,number]
				var kind := graph.stop_name(id)
				check(kind in pool and kind==trip.station_kind(),"Station map and journey "+id)
				types[kind] = true
	check(types.size()==Plan.RESIDENTS.size(),"Every stop type reachable on the highway")
	var steppe = Regions.Profiles.profile(0)
	var original: Dictionary = steppe.poi_pool
	var graph := Graph.new(107)
	trip.route_seed = 107
	trip.route = 0
	trip.distance = Journey.STOP
	for kind: String in original:
		steppe.poi_pool = {kind:1}
		check(graph.stop_name("station:107:0/1")==kind and trip.station_kind()==kind,"Respect single eligible stop "+kind)
	steppe.poi_pool = {"Ферма":3,"Кафе":7}
	check(graph.station_name(0,1)=="Кафе","Fourth ticket belongs to cafe")
	steppe.poi_pool = {"Ферма":4,"Кафе":6}
	check(graph.station_name(0,1)=="Ферма","Weight change moves the same ticket to farm")
	steppe.poi_pool = original
	check(graph.station_name(0,1)=="Лагерь" and trip.event_kind()=="barter","Camp offers a trade")
	trip.distance = 3*Journey.STOP
	check(trip.station_kind()=="Рыбацкий домик" and trip.actions().has("cast_fishing"),"Fishing at a regional hut")
	print("Highway station types ",types.size(),", biomes ",biomes.size()," across 7680 addresses")

func _story_sets() -> void:
	var pool = Regions.Profiles.profile(0).story_pool
	var catalogue := TranslationServer.get_translation_object("ru")
	var seen := {}
	var sizes := {"hooks":12,"details":12,"voices":6,"endings":8}
	var rng := RandomNumberGenerator.new()
	var original := TranslationServer.get_locale()
	var markers := Translation.new()
	markers.locale = "fr"
	for kind: String in Plan.RESIDENTS:
		var source = pool.thematic.get(kind)
		check(source!=null,"Missing thematic story "+kind)
		if not source: continue
		for intro: String in pool.anchors[kind]: markers.add_message(intro,"[0]")
		for field: String in sizes:
			var values: PackedStringArray = source.get(field)
			check(values.size()>=sizes[field],"Short story pool "+kind+" "+field)
			for phrase: String in values:
				check(not phrase.strip_edges().is_empty() and not seen.has(phrase),"Duplicate fragment "+phrase)
				check(catalogue!=null and not catalogue.get_message(phrase).is_empty(),"Missing translation key "+phrase)
				seen[phrase] = true
				markers.add_message(phrase,"["+kind+"/"+field+"]")
		rng.seed = 107
		var story: String = pool.compose(rng,kind)
		var state := rng.state
		rng.seed = 107
		check(pool.compose(rng,kind)==story,"Stable story "+kind)
		rng.seed = 107
		rng.randi_range(0,pool.anchors[kind].size()-1)
		for size: int in sizes.values(): rng.randi_range(0,size-1)
		check(rng.state==state,"Story keeps subsequent resident choices stable "+kind)
	TranslationServer.add_translation(markers)
	TranslationServer.set_locale(markers.locale)
	for kind: String in Plan.RESIDENTS:
		var expected := "[0]"
		for field: String in sizes: expected += " ["+kind+"/"+field+"]"
		check(pool.compose(rng,kind)==expected,"Thematic order and translation "+kind)
	TranslationServer.set_locale(original)
	TranslationServer.remove_translation(markers)
	print("Thematic story fragments ",seen.size())

func _stops() -> void:
	var labels := {}
	var stories := {}
	var kinds := {}
	for i in 512:
		var site := Plan.generate("station:107:0/%d"%i,"Лагерь","highway",i%10,0.3,false)
		var profile = Regions.Profiles.profile(i%10)
		check(site.shift in profile.resident_shifts,"Generated shift uses regional profile")
		check(site.role in profile.resident_roles or site.second_role in profile.resident_roles,"Regional occupation")
		labels[site.name] = true
		stories[site.story] = true
		kinds[Plan.PlaceNames.local_kind("lodge:107:%d"%(11+i*12))] = true
		check(site.residents.size() in [1,2],"Stop staff")
	check(labels.size()==512 and stories.size()>450,"Unique place names and stories")
	check(kinds.has("Кафе") and kinds.has("Ферма"),"Extra local stops")
	check(Plan.PlaceNames.generate("lodge:107:farm",0)=="Старая Переправа","Authored lodge")
	check(Plan.PlaceNames.generate("lodge:107:valley",0)=="Рябиновка","Authored lodge")
	print("Names ",labels.size(),", stories ",stories.size(),", yards ",kinds.keys())

func _shifts() -> void:
	var grid := Paths.new()
	grid.build(Town.BUILDINGS)
	var max_step := 0.0
	for day in 7:
		check(Town.Schedule.place("baker",1,day)==("stall" if day in [2,5] else "counter"),"Market days")
		check(Town.Schedule.place("watch",1,day)==("bell" if day==6 else "yard"),"Sunday bell")
		check(Town.Schedule.place("porter",1,day)==("delivery" if day in [0,3] else "track"),"Postal days")
		for shift in 4:
			var occupied := {}
			for id in Town.SHIFTS:
				var post := Town.Schedule.place(id,shift,day)
				check(not occupied.has(post),"Two residents at "+post)
				occupied[post] = true
		for id in Town.SHIFTS:
			for change in [5,11,17,23]:
				var previous := Vector2.INF
				for tick in 121:
					var hour: float = change-0.5+tick/240.0
					var itinerary := Town.Schedule.itinerary(id,hour,day)
					var position := grid.between(Town.POSTS[itinerary[0]],Town.POSTS[itinerary[1]],itinerary[2])
					if previous.is_finite(): max_step = maxf(max_step,previous.distance_to(position))
					previous = position
	for path in grid.routes.values(): check(path.size()>2,"Navigation path missing")
	grid.free()
	check(Town.SHIFTS.size()>=8 and max_step<0.85,"Shift continuity, max %.3f m per 15 game seconds"%max_step)
	print("Residents ",Town.SHIFTS.size(),", weekly shift transitions ",Town.SHIFTS.size()*28,", maximum 15-second step ",max_step)

func _events() -> void:
	var trip := Journey.new()
	trip.new_game(false)
	Act.start(trip)
	var original := TranslationServer.get_locale()
	var translation := Translation.new()
	translation.locale = "fr"
	translation.add_message(Act.options(trip,"home").letter,"[T0]")
	translation.add_message(Act.greeting(trip,"home"),"[T1]")
	translation.add_message(Town.Schedule.NAMES.vera,"[T2]")
	translation.add_message(Life.definition("sheep").title,"[T3]")
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale("fr")
	check(Act.options(trip,"home").letter=="[T0]" and Act.greeting(trip,"home")=="[T1]","Translation in dialogue")
	check(Town.Schedule.current_text(10).contains("[T2]"),"Translation on board")
	trip.current_stop_id = "event:crossing:107:tile/1/1/south"
	trip.set_meta("roadside_events",{trip.current_stop_id:Life.definition("sheep")})
	check(Life.event_hint(trip).contains("[T3]"),"Translated event")
	trip.remove_meta("roadside_events")
	trip.current_stop_id = ""
	TranslationServer.set_locale(original)
	TranslationServer.remove_translation(translation)
	Act.perform(trip,"home","letter")
	trip.pet = "Белая лайка"
	check(not Act.options(trip,"washer").has("feed_cat"),"Cannot feed another pet as the cat")
	trip.pet = ""
	check(Act.perform(trip,"pet","feed_cat")!="","Feed Prival cat")
	Act.perform(trip,"pet","be_friend")
	check(trip.pet.contains("кот"),"Black cat in Prival")
	trip._advance_clock(2)
	check(trip.roadside_state.water<100,"Thirst")
	check(not trip.act("life_pat").is_empty() and trip.roadside_state.attention==100,"Pet attention")
	trip.scrap = 2
	trip.water = 2
	trip.act("life_feeder")
	check(trip.roadside_state.get("feeder",false) and trip.scrap==0,"Build automatic bowl")
	trip.roadside_state.water = 58.0
	Life.advance(trip,0.5)
	check(trip.water==1 and trip.roadside_state.water==100 and trip.roadside_state.bowl==56,"Automatic bowl uses one flask")
	var old := "event:barter:107:upland/2/1/county3"
	var current := "event:crossing:107:upland/2/1/county2"
	trip.events_done[old] = "barter"
	trip.roadside_state[old] = "roadside_swap:barter"
	trip.roadside_state.journal = [old]
	trip.stop_visits[old] = 2
	trip.signed_stop_id = old
	Life.restore_event(trip,current)
	check(trip.events_done.has(current) and trip.stop_visits[current]==2 and trip.signed_stop_id==current,"Old encounter ID migration")
	check(trip.roadside_state.journal==[current] and not trip.roadside_state.has(old),"Journal moves with event")
	trip.current_stop_id = "event:crossing:107:tile/1/1/south"
	trip.set_meta("roadside_events",{trip.current_stop_id:Life.definition("sheep")})
	trip.act("yield_herd")
	check(Life.notes(trip).contains(Life.ALTERNATIVES.yield_herd),"Generic roadside decision in journal")
	trip.remove_meta("roadside_events")
	trip.current_stop_id = "event:crossing:107:tile/0/0/south"
	check(trip.actions().has("life_observe") and not trip.event_hint().is_empty(),"Road event offered")
	check(trip.act("life_observe").contains("Дневник"),"Event outcome")
	check(not trip.actions().has("life_help") and not Life.notes(trip).is_empty(),"Event completed exactly once")
	trip.current_stop_id = "event:breakdown:107:tile/1/1/south"
	trip.parts = 2
	trip.water = 2
	trip.scrap = 2
	check(trip.actions().has("life_help"),"Alternative roadside action")
	check(not trip.act("life_help").is_empty() and trip.events_done.has(trip.current_stop_id),"Help records consequence")
	check(not Life.valid_state({"event:bad":"missing:help"}),"Reject unknown event")
	var path := "user://roadlife_%d.sav" % OS.get_process_id()
	check(trip.save_game(path),"Roadside save")
	var restored := Journey.new()
	check(restored.load_game(path) and restored.events_done==trip.events_done and Life.notes(restored)==Life.notes(trip),"Roadside restore")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(Act.perform(trip,"watch","radio").contains("°C"),"Radio reports temperature at mountain pass")
	check(Wildlife.response("bear",5,0,false,false,false,true)=="idle","Freeze around bear")
	check(Wildlife.response("wolf",5,0,true,false,false,false)=="flee","Light scares wolf")
	check(Wildlife.response("deer",15,0,false,false,true,false)=="flee","Pet scares deer")

func _test() -> void:
	_hashes()
	_regions()
	_highway_stations()
	_story_sets()
	_stops()
	_shifts()
	_events()
	print("Regions and people failures=",failures)
	quit(1 if failures>0 else 0)
