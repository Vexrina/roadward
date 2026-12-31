extends SceneTree

const Journey := preload("res://scripts/journey/journey.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const Kitchen := preload("res://scripts/items/kitchen.gd")
const Icons := preload("res://scripts/items/icons.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
var failures := 0
var path := "user://roadward-inventory-%d.json" % OS.get_process_id()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_catalog()
	_kitchen()
	_clothing()
	_backpack_layout()
	_cargo()
	_vehicle_storage()
	_save()
	_passenger_storage()
	_spoilage()
	_thermos()
	_vehicle_tools()
	_siphon()
	_fuel_and_climate()
	_recovery()
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path + suffix): DirAccess.remove_absolute(path + suffix)
	print("Inventory, cargo, recipes, clothing and migration: %d failures" % failures)
	quit(1 if failures else 0)

func _catalog() -> void:
	# ITEMS is only the random loot pool. Include crafted dishes and gear.
	var fallback := preload("res://scripts/station/loot_prop.gd").new()
	fallback.build("__unknown__")
	var packet := _geometry(fallback)
	fallback.free()
	for file in ResourceLoader.list_directory("res://data/items/"):
		if not file.ends_with(".tres"): continue
		var model := Catalog.definition(file.get_basename()).scene.instantiate()
		root.add_child(model)
		var geometry := _geometry(model)
		check(not geometry.is_empty() and geometry!=packet,"Missing item model "+file)
		model.free()
	var silhouettes := {}
	for id in Catalog.ITEMS:
		var def := Catalog.definition(id)
		check(def and def.id == id and def.mass_kg > 0 and def.stack_max > 0 and def.scene != null,id)
		var prop := def.scene.instantiate()
		root.add_child(prop)
		var shapes := []
		for part in prop.get_children(): shapes.append([part.transform,part.mesh.get_class()])
		check(not shapes.is_empty() and not silhouettes.has(str(shapes)), "Unique model "+id)
		silhouettes[str(shapes)] = id
		prop.free()
	for i in Journey.BADGES.size(): check(Icons.badge(i) != null,"Badge image")
	for i in Catalog.RECORDS.size(): check(Icons.record(i) != null,"Cover image")
	var loot := {}
	for i in 200:
		for tag in ["shelf","crate","trunk","bushes","awning","media_rack"]:
			var context := {"inhabited":true,"kind":"Заправка","civilization":0.65,"biome":i%10}
			var pick := Catalog.roll("station:42:0/%d"%i,"tray",tag,context)
			check(pick == Catalog.roll("station:42:0/%d"%i,"tray",tag,context),"Repeatable loot")
			if pick: loot[Catalog.base(pick)] = int(loot.get(Catalog.base(pick),0))+1
	check(loot.size() == Catalog.ITEMS.size(),"Catalog coverage")
	print("Physical loot per stop, 200 stops × 6 slots: ",loot.values().reduce(func(a,b): return a+b,0)/200.0)

func _geometry(model: Node) -> Array:
	var geometry := []
	for part in model.get_children():
		if part is MeshInstance3D:
			var material := part.material_override as StandardMaterial3D
			geometry.append([part.transform,part.mesh.get_class(),material.albedo_color if material else null])
	return geometry

func _kitchen() -> void:
	check(Kitchen.recipes().size() >= 20,"At least twenty recipes")
	for id: String in Kitchen.recipes():
		var trip := Journey.new()
		var recipe: Kitchen.Recipe = Kitchen.recipes()[id]
		for ingredient in recipe.ingredients:
			trip.inventory.set_count(ingredient,recipe.ingredients[ingredient])
		if recipe.has_station_rules():
			var snapshot := trip.inventory.snapshot()
			check(not trip.perform_field_action("craft","kit/start/"+id) and trip.inventory.snapshot()==snapshot,
				"Physical stations required for "+id)
			continue
		check(trip.perform_field_action("craft","kit/start/"+id),"Start "+id)
		check(not trip.perform_field_action("craft","kit/start/"+id),"No duplicate portions")
		if recipe.chop:
			check(not trip.perform_field_action("craft","kit/heat"),"Cut before heating")
			check(trip.perform_field_action("craft","kit/chop"),"Cut "+id)
		if recipe.minutes:
			check(not trip.perform_field_action("craft","kit/heat"),"Place in cookware before heating")
			check(trip.perform_field_action("craft","kit/load"),"Load utensil "+id)
			check(trip.perform_field_action("craft","kit/heat"),"Heat "+id)
			check(not trip.perform_field_action("craft","kit/serve"),"No raw servings")
			check(trip.perform_field_action("craft","kit/stir"),"Stir "+id)
		check(trip.perform_field_action("craft","kit/serve"),"Serve "+id)
		var dish := trip.inventory.first(id)
		check(dish != null and trip.inventory.cooking.is_empty(),"Finished "+id)
		if dish:
			var action := "kit/consume/%d" % dish.uid
			check(trip.perform_field_action("backpack",action),"Consume "+id)
			var gesture := "coffee" if id in ["coffee_cup","milk_coffee"] else "tea" if dish.def.group == "drink" else "eat"
			check(trip.item_animation == gesture,"Utensil for "+id)
			check(not trip.perform_field_action("backpack",action),"Eat once "+id)
			check(trip.inventory.bonus_until > trip.elapsed and trip.inventory.mood > 0,"Bonus "+id)
	var last_use := Journey.new()
	last_use.inventory.add("bread")
	last_use.inventory.first("board").durability = 1
	check(last_use.perform_field_action("craft","kit/start/sandwich") and last_use.inventory.first("board").durability == 0,"Wear board once when it is also the serving utensil")
	var trip := Journey.new()
	trip.perform_field_action("fire","kit/start/meals")
	trip.perform_field_action("fire","kit/chop")
	trip.perform_field_action("fire","kit/load")
	trip.perform_field_action("fire","kit/heat")
	trip._advance_clock(1)
	check(Kitchen.status(trip).contains("подгорело") and not trip.perform_field_action("fire","kit/serve"),"Overcooking")
	check(trip.perform_field_action("fire","kit/clear"),"Clear cookware")
	check(not trip.perform_field_action("stove","kit/start/meals"),"Wagon has no stove")
	trip.vehicle_id = "van"
	check(trip.perform_field_action("stove","kit/start/meals"),"Van stove")

func _clothing() -> void:
	var trip := Journey.new()
	var bag := trip.inventory
	trip.coins = 25
	check(trip.perform_field_action("craft","kit/buy/hikers_pack"),"Buy pack")
	check(trip.perform_field_action("craft","kit/buy/spray"),"Buy dye")
	var pack := bag.first("hikers_pack")
	check(pack != null and trip.perform_field_action("clothing","kit/move/%d/worn"%pack.uid) and bag.pack_size() == 5,"Larger pack")
	Memory.add(trip,"cap")
	check(Memory.use(trip,"cap") != "" and bag.outfit().has("head"),"Equip cap")
	var cap := bag.first("cap")
	var old := cap.color
	check(trip.perform_field_action("clothing","kit/dye/%d"%cap.uid) and old != cap.color,"Dye just the hat")
	old = cap.color
	check(trip.perform_field_action("clothing","kit/trim/%d"%cap.uid) and cap.trim.a > 0 and cap.color == old,"Dye trim independently")
	trip.badges = Journey.BADGES.slice(0,7)
	for i in 7:
		check(trip.perform_field_action("clothing","kit/pin/%d/%d"%[cap.uid,i]) == (i<6),"Six pins")
	check(not trip.perform_field_action("clothing","kit/pin/%d/0"%pack.uid),"Single ownership")
	var restored := Journey.new()
	check(trip.save_game(path) and restored.load_game(path) and restored.inventory.outfit() == bag.outfit(),"Restore outfit")

func _backpack_layout() -> void:
	var trip := Journey.new()
	var bag := trip.inventory
	check(bag.add("egg") and bag.add("potato") and bag.add("wash_bucket",2),"Six single cells and two buckets")
	var original := bag.layout(4)
	var restored := Journey.new()
	check(trip.save_game(path) and restored.load_game(path) and restored.inventory.layout(4) == original,"Keep existing 4×4 layout")
	var egg := bag.first("egg")
	check(trip.perform_field_action("backpack","kit/move/%d/belt"%egg.uid),"Transfer a single cell to the belt")
	var packed := bag.layout(4)
	check(packed.size() == 16 and packed.count(0) == 3 and not packed.has(egg.uid),"Repack around two buckets")
	check(trip.save_game(path) and restored.load_game(path),"Reload after transferring a stack")
	check(restored.inventory.layout(4) == packed and restored.inventory.first("egg").place == "belt","Preserve repacked items")
	for side in [4,5,6]:
		var model: String = ["","hikers_pack","expedition_pack"][side-4]
		var full := Journey.new()
		var pack := full.inventory
		for id in Inventory.STOCK: pack.set_count(id,0)
		if model: check(pack.add(model,1,"worn"),"Equip "+model)
		if side == 5: check(pack.add("egg") and pack.add("potato") and pack.add("bread") and pack.add("milk") and pack.add("food"),"Fill odd row")
		check(pack.add("air_pump",2) and pack.add("wash_bucket", {4:3,5:4,6:8}[side]),"Fit pumps and buckets in size %d"%side)
		var grid := pack.layout(pack.pack_size())
		check(grid.size()==side*side and not grid.has(0) and not pack.add("water"),"Respect grid capacity %d"%side)
		check(full.save_game(path) and restored.load_game(path) and restored.inventory.layout(side) == grid,"Reload full grid %d"%side)

func _cargo() -> void:
	var trip := Journey.new()
	var bag := trip.inventory
	check(trip.perform_field_action("counter","kit/can/can_metal_20"),"Buy metal can")
	var can := bag.can_at("hand")
	if not can: return
	check(not bag.can_run() and bag.free_hand_slots() == 0,"Heavy item takes both hands")
	check(not trip.perform_field_action("fire","kit/start/meals"),"No fuel near fire")
	check(trip.perform_field_action("pump","kit/fill/%d"%can.uid),"Fill at pump")
	check(trip.perform_field_action("cargo_roof","kit/strap/%d/roof"%can.uid),"Fasten cargo")
	check(bag.cargo_mass() > 15 and bag.cargo_center() == trip.vehicle_config.cargo_points.roof,"Mass and cargo center")
	bag.impact(Vector3(29,0,0),1.0)
	check(bag.first(can.id) != null,"Straps retain load")
	check(trip.perform_field_action("cargo_roof","kit/move/%d/hand"%can.uid),"Take down")
	trip.fuel = 75
	check(trip.perform_field_action("board","kit/pour/%d"%can.uid) and trip.fuel == 100 and can.liters == 10,"Pour liters to tank limit")
	check(bag.move(can,"cabin"),"Place unsecured")
	bag.impact(Vector3(15,0,0),0.0)
	check(can.offset != Vector3.ZERO and can.liters < 10 and bag.odor(),"Impact shifts load and spills fuel")
	var restored := Journey.new()
	check(trip.save_game(path) and restored.load_game(path) and restored.inventory.odor(),"Reload unsecured can")

func _vehicle_storage() -> void:
	for vehicle: String in ["wagon","van"]:
		var trip := Journey.new()
		trip.vehicle_id = vehicle
		var bag := trip.inventory
		var old := bag.snapshot(true)
		check(bag.restore(old,true) and bag.bicycle_mounts.size() == 2,"Old inventory needs no new fields")
		var price := Catalog.definition("bicycle").value
		trip.coins = price-1
		check(not trip.perform_field_action("counter","kit/buy/bicycle"),"Bicycle price")
		trip.coins = price
		check(trip.perform_field_action("counter","kit/buy/bicycle") and trip.coins==0,"Buy bicycle")
		var bike := bag.first("bicycle")
		if not bike: return
		check(not bag.can_run() and bag.free_hand_slots()==0,"Two hands to carry bicycle")
		for place in ["pack","belt","trunk","cabin","roof","cabinet","legacy"]:
			check(not bag.move(bike,place),"Reject bicycle in "+place)
		for place: String in ["rear","side"]:
			check(trip.perform_field_action("cargo_"+place,"kit/strap/%d/%s"%[bike.uid,place]),"Bicycle mount "+place)
			check(not bag.add("spare_wheel",1,place),"No shared rack")
			bag.impact(Vector3(15,0,0),1.0)
			check(bike.secured and bike.offset.is_zero_approx() and bag.cargo_center().is_equal_approx(bag.bicycle_mounts[place].origin),"Stable mount centre")
			if place == "rear": check(trip.perform_field_action("cargo_rear","kit/move/%d/hand"%bike.uid),"Take bicycle from rack")
		var water := bag.first("water")
		check(bag.move(water,"hand") and trip.perform_field_action("backpack","kit/move/%d/cabinet"%water.uid),"Stow from seat")
		check(not bag.add("can_plastic_5",1,"cabinet"),"No fuel in the locker")
		check(bag.add("cap",1,"cabinet") and bag.add("egg",1,"cabinet") == (vehicle == "van"),"Per-vehicle locker capacity")
		var restored := Journey.new()
		check(trip.save_game(path) and restored.load_game(path),"Reload mounted bike and locker")
		var loaded := restored.inventory.first("bicycle")
		check(loaded and loaded.place == "side" and loaded.secured and loaded.uid == bike.uid,"Restore bike")
		check(restored.perform_field_action("cargo_cabinet","kit/move/%d/hand"%water.uid),"Open locker from outside")
		var passenger := Journey.new()
		check(passenger.apply_field_snapshot(trip.field_snapshot()) and passenger.inventory.snapshot()==bag.snapshot(),"Replicate mounted cargo")
		var invalid := trip.field_snapshot()
		for stack in invalid.inventory.stacks:
			if stack.id == "bicycle": stack.place = "trunk"
		check(not passenger.apply_field_snapshot(invalid),"Reject invalid bicycle storage")

func _save() -> void:
	var trip := Journey.new()
	check(trip.load_game("res://tests/fixtures/journey_v020.json"),"Read v0.2")
	check(trip.save_version == 4 and trip.inventory.amount("water") == 3 and trip.inventory.can_at("trunk").liters == 10,"Migrate stocks and gas")
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/journey_v020.json"))
	old.save_version = 2
	old.found_items = {"poncho":1,"honey":2}
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(old))
	file.close()
	check(trip.load_game(path) and trip.inventory.amount("honey")==2 and trip.inventory.amount("poncho")==1,"Migrate v2 finds")
	trip.endless = true
	var key := "slot:station:107:0/5:table_tin"
	check(Memory.take(trip,key,"food","","",0) != "","Pick up once")
	check(trip.save_game(path),"Save v3")
	var state: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(state.has("empty_slots") and not state.has("food"),"Packed empty slots, no second inventory")
	var restored := Journey.new()
	check(restored.load_game(path) and Memory.revision(restored,key)==1,"Restore empty slot")
	check(Memory.take(restored,key,"food","","",0) == "","Reject stale revision")
	var invalid := state.duplicate(true)
	invalid.inventory.stacks[0].count = 0
	check(not restored._valid_save(invalid),"Reject invalid stack")
	invalid = state.duplicate(true)
	invalid.inventory.stacks[1].uid = invalid.inventory.stacks[0].uid
	check(not restored._valid_save(invalid),"Reject duplicate stack id")
	invalid = state.duplicate(true)
	invalid.inventory.cooking = {"dish":"unknown"}
	check(not restored._valid_save(invalid),"Reject invalid recipe")
	var passenger := Journey.new()
	check(passenger.apply_field_snapshot(trip.field_snapshot()) and passenger.inventory.snapshot() == trip.inventory.snapshot(),"Replicate stack metadata")

func _passenger_storage() -> void:
	var trip := Journey.new()
	var bag := trip.inventory
	var old := bag.snapshot(true)
	bag.enable_coop(false)
	check(bag.snapshot(true).stacks == old.stacks,"Keep legacy supplies where the driver left them")
	var rider := Inventory.SeatKeys.issue()
	var other := Inventory.SeatKeys.issue()
	check(bag.register_passenger(rider) and bag.register_passenger(other),"Register two passengers")
	bag.with_passenger(rider,bag.snapshot)
	check(bag.snapshot(true).stacks == old.stacks,"Reading a passenger snapshot preserves driver item order")
	trip.badges = [Journey.BADGES[0]]
	bag.add("cap")
	trip.perform_field_action("clothing","kit/move/%d/worn"%bag.first("cap").uid)
	var equip := func():
		check(trip.water == 0,"No duplicated supplies from pre-coop save")
		bag.add("jacket",1,"worn")
		bag.add("milk")
		bag.add("water",1,"belt")
		bag.add("can_metal_20",1,"hand")
		bag.can_at("hand").liters = 12.5
		check(trip.perform_field_action("clothing","kit/pin/%d/0"%bag.first("jacket").uid),"Pin to passenger jacket")
	bag.with_passenger(rider,equip)
	check(not trip.perform_field_action("clothing","kit/pin/%d/0"%bag.first("cap").uid),"Driver cannot reuse passenger pin")
	check(bag.with_passenger(other,bag.reserved_pins) == [0],"Other passenger sees pin reservation")
	check(not bag.first("milk") and not bag.can_at("hand") and bag.outfit().has("head"),"Return to the driver's pack")
	bag.advance(24,20.0)
	check(trip.save_game(path),"Save passenger inventory")
	var restored := Journey.new()
	check(restored.load_game(path),"Reload passenger inventory")
	var loaded := restored.inventory
	check(loaded.trip_id == bag.trip_id and loaded.has_passenger(other),"Preserve empty passenger profile and journey ID")
	var inspect := func():
		check(loaded.outfit().torso.badges == [0] and loaded.first("water").place == "belt","Recover passenger clothes and belt")
		check(loaded.can_at("hand").liters == 12.5 and loaded.free_hand_slots() == 0,"Recover two-handed canister")
		check(loaded.first("milk",false).freshness == 0,"Disconnected passenger food spoils")
		var packet := loaded.snapshot()
		check(not packet.has("trip_id") and not packet.has("passengers"),"No private keys in rider snapshot")
	loaded.with_passenger(rider,inspect)
	var state := loaded.snapshot(true)
	state.passengers[other] = state.passengers[rider].duplicate(true)
	check(not bag.restore(state,true,[0]),"Reject duplicate ownership")
	state = loaded.snapshot(true)
	state.passengers[rider][0].place = "trunk"
	check(not bag.restore(state,true,[0]),"Reject private cargo")
	check(not bag.restore(loaded.snapshot(true)),"Reject private save as network packet")

func _spoilage() -> void:
	var trip := Journey.new()
	trip.vehicle_id = "van"
	var bag := trip.inventory
	bag.add("milk")
	bag.add("milk",1,"fridge")
	bag.advance(24,20.0)
	check(bag.amount("milk") == 1 and bag.amount("milk",false)==2,"Refrigeration")
	var spoiled := bag.first("milk",false)
	check(not trip.perform_field_action("backpack","kit/consume/%d"%spoiled.uid),"Cannot consume spoiled food")
	check(trip.perform_field_action("backpack","kit/discard/%d"%spoiled.uid),"Discard spoiled food")
	bag.add("coffee_cup")
	bag.add("coffee_cup",1,"belt")
	var cup := bag.first("coffee_cup")
	var insulated: Inventory.Stack = bag.stacks.back()
	insulated.insulated = true
	bag.advance(1,20.0)
	check(insulated.temperature > cup.temperature and insulated.temperature < 85,"Insulation slows cooling")
	bag.add("honey")
	var honey := bag.first("honey")
	bag.advance(3,20)
	var fresh := honey.freshness
	check(Memory.leave(trip,"slot:site:tray","","","",0,"honey") != "","Store food")
	trip._advance_clock(3)
	check(Memory.take(trip,"slot:site:tray","","","",1) != "" and bag.first("honey").freshness < fresh,"Food ages at the stop")

func _thermos() -> void:
	var trip := Journey.new()
	var bag := trip.inventory
	Memory.add(trip,"thermos")
	var uid := bag.first("thermos").uid
	check(trip.perform_field_action("backpack","kit/consume/%d"%uid),"Finish tea")
	check(trip.item_animation == "tea","Drink tea from a cup")
	check(bag.empty_thermos() and bag.empty_thermos().uid == uid,"Keep the vessel")
	bag.add("coffee")
	for step in ["start/coffee_cup","load","heat","stir","insulate"]:
		check(trip.perform_field_action("craft","kit/"+step),"Prepare coffee "+step)
	var cup := bag.first("coffee_cup")
	check(cup and cup.uid == uid and cup.insulated and not bag.empty_thermos(),"Thermos contains one drink")
	check(is_equal_approx(cup.mass(),0.8),"Include container mass")
	check(trip.save_game(path) and trip.load_game(path),"Load hot coffee")
	check(trip.perform_field_action("backpack","kit/consume/%d"%uid) and trip.inventory.empty_thermos().uid == uid,"Reuse thermos after loading")
	trip.inventory.add("berries")
	trip.inventory.add("honey")
	for step in ["start/berry_drink","load","heat","stir","insulate"]:
		check(trip.perform_field_action("craft","kit/"+step),"Prepare berry drink "+step)
	check(trip.save_game(path) and trip.load_game(path) and trip.inventory.first("berry_drink") != null,"Reload insulated drinks from pot")

func _vehicle_tools() -> void:
	var trip := Journey.new()
	var bag := trip.inventory
	for id in ["air_pump","wash_bucket","sponge"]: bag.add(id)
	var pump := bag.first("air_pump")
	pump.durability = 1
	trip.tire_pressure = 1.0
	var care := preload("res://scripts/items/vehicle_service.gd")
	check(not trip.perform_field_action("board","kit/inflate/0") and care.wheel_offer(trip,pump,0).is_empty(),"No pump from a backpack")
	check(bag.move(pump,"hand"),"Pick up pump")
	check(not care.complete(trip,pump,care.wheel_offer(trip,pump,0)).is_empty() and pump.durability == 0,"Wear pump")
	trip.tire_pressure = 1.0
	check(care.wheel_offer(trip,pump,0).get("verb","").is_empty(),"Broken pump cannot inflate")
	check(trip.perform_field_action("workbench","kit/repair/%d"%pump.uid) and pump.durability == pump.def.durability,"Repair pump")
	check(trip.item_animation == "repair","Repair gesture without servicing car")
	var sponge := bag.first("sponge")
	check(bag.move(pump,"pack") and bag.move(sponge,"hand"),"Put down the pump and take a sponge")
	check(not care.complete(trip,sponge,care.wash_offer(trip,sponge,"")).is_empty(),"Wash car")
	for id in ["sponge","wash_bucket"]:
		var tool := bag.first(id)
		check(tool.durability == tool.def.durability-1,"Wear "+id)
	var old := bag.snapshot()
	for record in old.stacks:
		if record.id == "air_pump": record.erase("durability")
	check(bag.restore(old) and bag.first("air_pump").durability == pump.def.durability,"Load service tools before wear")
	check(trip.perform_field_action("backpack","kit/consume/%d"%bag.first("water").uid) and trip.item_animation=="drink","Water still uses bottle")

func _siphon() -> void:
	const Siphon := preload("res://scripts/items/siphon.gd")
	var trip := Journey.new()
	var address := "event:breakdown:107:tile/1/1/south"
	trip.current_stop_id = address
	trip.set_meta("roadside_events",{address:trip.RoadLife.definition("abandoned_van")})
	check(trip.perform_field_action("counter","kit/can/can_metal_10"),"Purchase spare can")
	var can := trip.inventory.can_at("hand")
	if not can: return
	var action := "kit/siphon/%d"%can.uid
	check(not trip.perform_field_action("encounter",action),"Siphoning requires a hose")
	check(trip.inventory.add("hose"),"Get hose")
	var hose := trip.inventory.first("hose")
	var uses := hose.durability
	check(not trip.perform_field_action("encounter",action) and not trip.field_actions("encounter").has(action),"No instant siphon via an encounter menu")
	check(Siphon._offer(trip,can,address).get("verb","")=="","Cannot reach a packed hose")
	check(trip.inventory.move(hose,"hand"),"Hold the hose in the other hand")
	trip.set_meta("roadside_events",{address:trip.RoadLife.definition("diesel")})
	check(Siphon.remaining(trip,address)==0,"No fuel in an empty vehicle")
	trip.set_meta("roadside_events",{address:trip.RoadLife.definition("abandoned_van")})
	can.fuel_type = "diesel"
	check(Siphon._offer(trip,can,address).get("verb","")=="","Never mix diesel with petrol")
	can.fuel_type = "petrol"
	hose.durability = 0
	check(Siphon._offer(trip,can,address).get("verb","")=="","A worn hose cannot siphon")
	hose.durability = uses
	var offer := Siphon._offer(trip,can,address)
	check(offer.get("seconds",0)>5 and not Siphon.complete(trip,can,offer).is_empty() and can.liters==5 and hose.durability==uses-1,"Salvage five litres from van")
	check(Siphon.complete(trip,can,offer).is_empty() and can.liters==5,"Finite van supply")
	check(Siphon.remaining(trip,address)==0 and trip.gathered["hose:"+address]==true,"Previously claimed events remain empty")
	var old := "rest:van:107:old:0"
	trip.events_done[old] = "road/drain"
	check(Siphon.remaining(trip,old)==0,"Do not recharge a legacy direct drain")

func _fuel_and_climate() -> void:
	var trip := Journey.new()
	trip.held_fuel = 25
	var can := trip.inventory.can_at("hand")
	check(trip.inventory.move(can,"pack") and trip.sleep_preview("ground").is_empty(),"Keep packed fuel away from fire")
	check(not trip.perform_field_action("fire","kit/start/meals"),"No cooking with fuel in backpack")
	check(trip.inventory.move(can,"hand") and trip.perform_field_action("store","kit/strap/%d/trunk"%can.uid),"Secure can at hatch")
	check(can.secured and can.place == "trunk" and trip.inventory.cargo_mass() > 8,"Hatch strap and weight")
	trip.hour = 20.0
	trip.inventory.add("milk")
	var sample := Inventory.Stack.new("milk")
	sample.age(0.25,trip.local_conditions().temperature_c,false)
	trip._advance_clock(0.25)
	check(is_equal_approx(trip.inventory.first("milk").freshness,sample.freshness),"Regional ambient temperature")
	trip._advance_clock(10.75)
	var other := Journey.new()
	other.hour = 20.0
	other.inventory.add("milk")
	for i in 11: other._advance_clock(1)
	check(is_equal_approx(trip.inventory.first("milk",false).freshness,other.inventory.first("milk",false).freshness),"Day and night boundaries")
	trip.perform_field_action("fire","kit/start/meals")
	trip.distance += 100
	check(trip.perform_field_action("craft","kit/clear") and trip.inventory.cooking.is_empty(),"Abandon remote campfire")

func _recovery() -> void:
	var trip := Journey.new()
	trip.coins = 44
	check(trip.save_game(path),"Save backup")
	trip.coins = 81
	check(trip.save_game(path),"Rotate backup")
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	check(trip.load_game(path) and trip.coins == 44,"Recover previous file")
	trip.coins = 72
	check(trip.save_game(path),"Save after recovery")
	var backup := Journey.new()
	check(backup.load_game(path+".bak") and backup.coins == 44,"Recovery retains last valid backup")
	var invalid: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	invalid.inventory.cooking = {"dish":"coffee_cup","station":"craft","phase":"cut","distance":0,"started":0,"stop":""}
	check(not trip._valid_save(invalid),"Coffee cannot be chopped")
	invalid.inventory.cooking = {}
	invalid.badges = [trip.BADGES[0],trip.BADGES[0]]
	check(not trip._valid_save(invalid),"Reject duplicate badges")
	check(not Memory.valid_changes({"slot:bad":{"item":"","left":"bad","rev":1}}),"Orphan timestamp")
	var bad := trip.inventory.snapshot()
	bad.stacks[0].liters = 5.0
	check(not trip.inventory.restore(bad),"Reject fuel on a kitchen tool")
	var other := trip.inventory.snapshot()
	other.stacks[1].id = other.stacks[0].id
	other.stacks[1].durability = other.stacks[0].durability
	check(not trip.inventory.restore(other),"Reject duplicate kitchen tools")
	var key := "slot:site:table_tin"
	var original := {key:true,"other":true}
	var compacted := {"stop_changes":{key:{"item":"","rev":1}},"gathered":original}
	Memory.compact(compacted)
	check(not compacted.gathered.has(key) and original.has(key) and compacted.gathered.has("other"),"Remove redundant tombstone without changing live state")
