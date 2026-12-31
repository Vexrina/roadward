extends SceneTree
## Deterministic story and migration invariants. Integration through real game
## controls, including the driver's waybill, lives in north_trip_07.gd.
## Pass -- --matrix to replay all combinations at the six posts and the beacon.
const Journey := preload("res://scripts/journey/journey.gd")
const RouteMap := preload("res://scripts/ui/route_map.gd")
const North := Journey.North
const Act := Journey.PrivalAct
const FIXTURE := "res://tests/fixtures/prival_v060_stamped.json"
var slot := "user://north-model-%d.json"%OS.get_process_id()
var failures := 0
var checks := 0
var keeps := {}
var letters := {}

func _check(ok: bool, note: String) -> bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(note)
	return ok

func _write(data: Dictionary) -> void:
	var file := FileAccess.open(slot,FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()

func _at(j,number: int) -> void:
	var p := North.Graph._highway_node(number*2,j.route_seed)
	j.car_x = p.x
	j.distance = -p.z
	j.observer_xz = Vector2(p.x,p.z)

func _take(j,number: int,role: String,id: String) -> bool:
	var before: Dictionary = j.north.duplicate(true)
	var note := North.perform(j,number,role,id)
	return _check(not note.is_empty() and before!=j.north,"Action %s/%s at %d, phase %s"%[role,id,number,before.phase])

func _roundtrip(j,label: String) -> bool:
	var copy := Journey.new()
	return _check(j.save_game(slot) and copy.load_game(slot) and copy.save_version==4 and copy.north==j.north and copy.journal_text().contains("Северная почта"),"Persist "+label)

func _old_saves() -> void:
	var j := Journey.new()
	_check(j.load_game("res://tests/fixtures/journey_v020.json") and j.save_version==4 and j.north.is_empty(),"Prototype remains a pre-letter trip")
	_check(j.load_game("res://tests/fixtures/prival_legacy_branch.json") and j.chapter==2 and j.destination==6 and j.north.is_empty(),"Legacy assignment and address survive")
	# Fixture written by the released v0.6.0 (4a66820), after Act.take_crate,
	# first highway leg and deliver. Its original appearance has four fields.
	_check(j.load_game(FIXTURE) and j.north.get("phase")=="meet" and j.coins==18 and j.prival_act.cargo and not j.compact_posts,"Migrate an authentic stamped v3 journey")
	_check(not j.actions().has("talk") and not j.actions().has("arrive") and j.explored_edges.has("trunk/3"),"No duplicate letter chain")
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	old.destination = 2
	_write(old)
	_check(j.load_game(slot) and j.destination==2 and j.chapter==1 and j.north.is_empty(),"Keep a pending mechanical job")
	_at(j,2)
	j.act("deliver")
	_check(j.north.get("phase")=="meet" and j.chapter==2 and j.parts==0,"After closing the old job, collect the crate immediately")
	old.chapter = 5
	old.destination = -1
	_write(old)
	_check(j.load_game(slot) and j.north.get("phase")=="meet","All old letters ready to travel")
	_at(j,0)
	j.act("arrive")
	_check(not j.arrived and not j.endless and j.prival_act.cargo,"No ending at station zero")
	old.arrived = true
	old.endless = true
	_write(old)
	_check(j.load_game(slot) and j.arrived and j.endless and not j.prival_act.cargo and j.prival_act.delivered and j.north.is_empty(),"An old completed journey remains free")
	var copy := Journey.new()
	_check(j.save_game(slot) and copy.load_game(slot) and copy.prival_act.delivered,"Old epilogue is resavable")
	old.arrived = false
	old.endless = false
	old.prival_act = {}
	_write(old)
	_check(j.load_game(slot) and j.north.get("source")=="letters" and Act.cargo_text(j).contains("ящик"),"Letter-only save gets a sealed case")
	for n in [2,3]:
		_at(j,n)
		_check(not j.actions().has("arrive") and not j.actions().has("deliver"),"Paperwork closed before the first signal")

func _convoy() -> void:
	var j := Journey.new()
	j.new_game(false)
	j.route_seed = 107
	j.inventory.enable_coop(true)
	Act.start_convoy(j)
	_check(Act.waybill_pending(j) and j.paper_map and j.field_access("journal"),"A shared trip has the paper route")
	_roundtrip(j,"convoy before the stamp")
	_at(j,2)
	_check(not j.actions().has("deliver"),"No stamp after missing the clerk")
	_at(j,1)
	j.act("deliver")
	_check(j.north.phase=="meet" and j.north.source=="convoy" and not Act.waybill_pending(j),"Convoy stamp once")
	_at(j,2)
	_take(j,2,"person","listen")
	const USER := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	_check(j.inventory.register_passenger(USER),"Known passenger")
	_check(j.inventory.add("wire",1,"hand"),"Driver's wire")
	j.inventory.with_passenger(USER,func():
		_check(not North.options(j,2,"lamp").has("light"),"No borrowing from the driver's hand")
		_check(j.inventory.add("wire",1,"hand"),"Passenger carries the repair part")
		_take(j,2,"lamp","light")
		_check(j.inventory.amount("wire")==0,"Use only the passenger's part"))
	_check(j.inventory.amount("wire")==1 and j.north.phase=="answer","Passenger advanced the shared signal")
	_roundtrip(j,"convoy after the first lamp")

func _regions() -> void:
	var chosen := {}
	var fallback := 0
	for i in 128:
		var seed_value := 1+posmod(i*8692507,2147483646)
		var id := North.convoy_seed(seed_value)
		chosen[id] = true
		if id==North.PRIVAL_SEED: fallback+=1
		var biomes := {}
		for n in North.Book.POSTS: biomes[North.Graph.station_biome(id,n)] = true
		_check(biomes.size()==6 and id>0 and id<2147483647,"Six regions for start %d"%i)
	_check(chosen.size()>100 and North.convoy_seed(2147483646)>0,"Seed search is varied, including near integer bounds")
	var j := Journey.new()
	j.new_game(false)
	j.route_seed = 1
	Act.start_convoy(j)
	_check(j.route_seed==1,"Explicit seeds are preserved")
	Act.start_convoy(j,true)
	_check(j.route_seed==1,"No reseeding in progress")
	j.new_game(false)
	j.route_seed = 1
	Act.start_convoy(j,true)
	_check(j.route_seed==North.convoy_seed(1),"New random crew can request six different regions")
	print("Signal regions start seeds=128 selected=",chosen.size()," fallback=",fallback)

func _supply(j,i:int) -> void:
	var p: Dictionary = North.Book.SIGNALS[i]
	var bag = j.inventory
	var n := North.station(i)
	var amount: int = bag.amount(p.item) if p.item!="fuel" else 0
	_check(not North.options(j,n,"lamp").has("light"),"An item in a backpack cannot repair "+p.name)
	if p.item=="fuel":
		bag.set_fuel_percent("hand",1.)
		_check(not North.options(j,n,"lamp").has("light"),"A litre is required")
		bag.set_fuel_percent("hand",5.)
		var can = bag.can_at("hand")
		var before: float = can.liters
		can.fuel_type = "diesel"
		_check(not North.options(j,n,"lamp").has("light"),"Wrong fuel cannot feed the generator")
		can.fuel_type = bag.fuel_type
		_take(j,n,"lamp","light")
		_check(is_equal_approx(before-can.liters,1.),"Consumption is in litres")
		bag.move(can,"trunk")
	else:
		_check(bag.add(p.item,1,"hand"),"Carry "+p.item)
		_take(j,n,"lamp","light")
		_check(bag.amount(p.item)==amount,"Only one part used")

func _route(choice: String,ending: String) -> void:
	var j := Journey.new()
	if not _check(j.load_game(FIXTURE),"Start "+ending): return
	var sheet := RouteMap.new()
	var biomes := {}
	for i in North.Book.POSTS.size():
		var n := North.station(i)
		biomes[North.region(j.route_seed,n)] = true
		_at(j,n)
		sheet.set_north(j)
		var next := "trunk/%d"%(North.station(i+1)*2-1)
		_check(not sheet._north_route(next) and not j.explored_edges.has(next),"Unrepaired lamp conceals "+next)
		_check(North.options(j,North.station(i+1),"person").is_empty(),"No skipping sections")
		_check(not North.options(j,n,"book").has("sign"),"No early stamp")
		if not _take(j,n,"person","listen"): break
		_check(not North.options(j,n,"person").has("listen"),"No repeated opening")
		if choice=="help":
			_supply(j,i)
		else:
			var start: float = j.elapsed
			_take(j,n,"supply","prepare")
			_check(not North.options(j,n,"supply").has("prepare") and j.elapsed>=start+.5,"Emergency substitute takes time and cannot be farmed")
			_take(j,n,"lamp","light")
		sheet.set_north(j)
		_check(sheet._north_route(next) and j.explored_edges.has(next) and North.lit_count(j.north)==i+1,"Light actually reveals the following journey")
		_check(North.perform(j,n,"lamp","light").is_empty(),"A lamp cannot take a second payment")
		var before: int = j.coins
		if choice=="trade":
			j.coins = 0
			_check(North.perform(j,n,"person","trade").is_empty(),"No unaffordable purchase")
			j.coins = before
		_take(j,n,"person",choice)
		if choice=="help":
			_check(North.perform(j,n,"book","sign").is_empty(),"Finish the local task first")
			_take(j,n,"work","work")
			_take(j,n,"person","thank")
		if not _take(j,n,"book","sign"): break
		_check(j.coins==before-(2 if choice=="trade" else 0) and North.perform(j,n,"book","sign").is_empty(),"Correct payment and one page per post")
		var item := North.artifact(j.north,i)
		keeps[item] = true
		_check(j.journal_text().to_lower().contains(item.to_lower()),"Journal holds "+item)
		if i==0:
			match choice:
				"help":
					j.hydration = 35
					_take(j,n,"person","visit")
					_check(j.hydration>35 and North.perform(j,n,"person","visit").is_empty(),"Help makes the host offer tea once a day")
				"trade":
					var metal: int = j.scrap
					_take(j,n,"person","sell")
					_check(j.scrap==metal-1 and j.coins==before+1 and North.options(j,n,"person").is_empty(),"Daily scrap trade")
				_: _check(North.options(j,n,"person").is_empty(),"Passed by, no favour")
		_roundtrip(j,North.Book.SIGNALS[i].person)
	sheet.free()
	if not _check(j.north.pages.size()==6 and biomes.size()==6,"Six physical regions"): return
	_check(North.perform(j,28,"person","deliver").is_empty(),"Cannot deliver from the previous station")
	_at(j,28)
	_check(North.options(j,28,"wheel").is_empty(),"Must hand over the box before choosing")
	_take(j,28,"person","deliver")
	_check(not j.prival_act.cargo and j.prival_act.delivered and not Act.options(j,"crate").has("take_crate"),"No duplicate crate")
	_roundtrip(j,"sealed")
	_take(j,28,"case","open")
	letters[North.contents(j.north)] = true
	for i in North.Book.POSTS.size():
		_check(North.contents(j.north).contains(North.Book.SIGNALS[i].letter)==(choice=="help"),"Letter from helper %d"%i)
		_check(North.contents(j.north).contains(North.Book.RECEIPTS[i])==(choice=="trade"),"Receipt from trader %d"%i)
	_roundtrip(j,"open")
	_check(North.options(j,28,"wheel").size()==3,"Three distinct commitments")
	_at(j,0)
	_check(North.perform(j,28,"wheel",ending).is_empty() and not j.arrived,"Location enforced even for final choice")
	_at(j,28)
	_take(j,28,"wheel",ending)
	_check(j.arrived and j.endless and not North.options(j,28,"wheel").has("road"),"Ending is persistent and exclusive")
	if ending=="keeper":
		_check(j.camp_distance==28*j.STOP,"Keeper lives at beacon")
		j.fuel = 30
		_take(j,28,"wheel","watch")
		_check(j.fuel==55 and North.options(j,28,"wheel").is_empty(),"One watch per day")
	else: _check(j.camp_distance==0 and North.options(j,28,"wheel").is_empty(),"Keeper's watch is exclusive")
	_at(j,30)
	var wire := j.inventory.amount("wire")
	var initial: int = j.coins
	_take(j,30,"depot","parcel")
	_check(j.inventory.amount("wire")==wire+1 and j.coins==initial+North._reward(30),"Tangible postal bonus")
	_check(North.options(j,30,"depot").is_empty() and North.is_depot(35) and not North.is_depot(65) and not North.is_depot(130) and North.is_depot(140),"Distant post bags get rarer")
	_check(j.journal_text().contains("№35") and North._reward(30)<North._reward(60) and North._reward(60)<North._reward(140),"Journal points to untouched premium and amounts increase")
	_at(j,140)
	var parts: int = j.parts
	_take(j,140,"depot","parcel")
	_check(j.parts==parts+1 and j.journal_text().contains("№160"),"Distant finds can repair the vehicle")
	_roundtrip(j,"epilogue")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(slot))
	for field in ["ending","pages","phase","shifts","parcels","spare","answer"]:
		var corrupt := data.duplicate(true)
		corrupt.north[field] = null
		_check(not j._valid_save(corrupt),"Reject invalid "+field)
	var future := data.duplicate(true)
	future.north.pages.back().day += 1000
	_check(not j._valid_save(future),"No postmark from the future")
	var duplicate := data.duplicate(true)
	duplicate.north.parcels["030"] = true
	_check(not j._valid_save(duplicate),"One canonical identity per parcel")
	data.north.pages[0].choice = "invented"
	_check(not j._valid_save(data),"Reject invented choices")
	j.new_game(true)
	_check(j.north.is_empty() and j.prival_act.is_empty() and not j.arrived,"Independent endless drive")

func _matrix() -> void:
	var posts := North.Book.POSTS.size()
	var options := North.DECISIONS.size()
	var branches := int(pow(options,posts))
	var successors := {}
	var journals := {}
	var completed := 0
	for code in branches:
		var j := Journey.new()
		if not _check(j.load_game(FIXTURE),"Migrate 0.6 before branch %d"%code): return
		var expected := "Миля"
		var coins := j.coins
		var choices: Array[String] = []
		# Each base-three digit selects a response at one post.
		var remaining := code
		for i in posts:
			var n := North.station(i)
			var choice: String = North.DECISIONS[remaining%options]
			remaining = floori(float(remaining)/options)
			choices.append(choice)
			_at(j,n)
			if not _take(j,n,"person","listen"): return
			if not _take(j,n,"supply","prepare"): return
			if not _take(j,n,"lamp","light"): return
			if not _take(j,n,"person",choice): return
			if choice=="help":
				expected = North.Book.SIGNALS[i].person
				if not _take(j,n,"work","work"): return
				if not _take(j,n,"person","thank"): return
			elif choice=="trade": coins-=2
			if not _take(j,n,"book","sign"): return
			if not _check(j.north.pages.back().choice==choice and j.coins==coins,"Decision and payment %s"%[choices]): return
		_at(j,North.Book.BEACON)
		if not _take(j,North.Book.BEACON,"person","deliver"): return
		if not _take(j,North.Book.BEACON,"case","open"): return
		var contents := North.contents(j.north)
		letters[contents] = true
		journals[North.journal(j)] = true
		for i in posts:
			_check(contents.contains(North.Book.SIGNALS[i].letter)==(choices[i]=="help"),"Letter %d in %s"%[i,choices])
			_check(contents.contains(North.Book.RECEIPTS[i])==(choices[i]=="trade"),"Receipt %d in %s"%[i,choices])
		for ending: String in North.Book.ENDINGS:
			var copy := Journey.new()
			var label := "%s %s"%[choices,ending]
			if not _check(j.save_game(slot) and copy.load_game(slot) and copy.north==j.north,"Restore before "+label): return
			if not _take(copy,North.Book.BEACON,"wheel",ending): return
			if ending=="relay":
				_check(North.successor(copy.north)==expected and North.ending(copy.north).contains(expected),"Last helper "+label)
				successors[expected] = true
			_check(copy.north.ending==ending and copy.arrived and copy.endless
				and copy.prival_act.delivered and not copy.prival_act.cargo,"Delivery and ending "+label)
			if not _roundtrip(copy,label): return
			completed+=1
	_check(letters.size()==branches and journals.size()==branches,"Distinct contents and journal for every route")
	_check(successors.size()==posts+1,"The beacon can pass to any helper or Mila")
	print("NORTH MATRIX 07 branches=",branches," endings=",completed," successors=",successors.size()," journals=",journals.size())

func _initialize() -> void:
	_old_saves()
	_regions()
	_convoy()
	_route("help","keeper")
	_route("trade","relay")
	_route("pass","road")
	_check(keeps.size()==18 and letters.size()==3,"All souvenirs are unique and relationships change the contents")
	if "--matrix" in OS.get_cmdline_user_args() and failures==0: _matrix()
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(slot+suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(slot+suffix))
	print("NORTH 07 checks=",checks," failures=",failures," mementos=",keeps.size()," case_variants=",letters.size())
	quit(1 if failures else 0)
