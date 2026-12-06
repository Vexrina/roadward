extends SceneTree

const Pickup := preload("res://scripts/station/pickup.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Journey := preload("res://scripts/journey/journey.gd")
const Rack := preload("res://scripts/station/media_rack.gd")
const SITE := "station:107:0/5"
const CONTEXT := {"kind":"Заправка", "biome":2, "civilization":0.4, "inhabited":true}
var failed := false

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var trip := Journey.new()
	trip.new_game(false)
	var box = Pickup.make_slot(SITE, "tool_box", "crate", CONTEXT, "scrap", "0/5", "wrench")
	var initial_count: int = trip.scrap
	check(not box.collect(trip,0).is_empty() and box.item == "", "First take empties the crate")
	check(box.collect(trip,0) == "" and trip.found_items == {"wrench":1}, "Two takes of one version give one item")
	check(not box.leave(trip,"scrap",1).is_empty() and trip.scrap == initial_count-1, "Deposit debits the pack")
	check(box.collect(trip,0) == "" and box.leave(trip,"water",1) == "", "Replays cannot claim the deposited item or overwrite it")
	var shelf = Pickup.make_slot(SITE,"rack_music","media_rack",CONTEXT,"disc","0/5","cassette@2")
	check(not shelf.collect(trip,0).is_empty() and not shelf.visible, "Cassette leaves its physical shelf")
	var empty = Pickup.make_slot(SITE,"swap","exchange",CONTEXT)
	check(empty.visible and empty.item == "", "Empty exchange tray is accessible")
	var empty_crate_site := ""
	for number in 100:
		var candidate := "station:107:0/%d" % number
		if Catalog.roll(candidate,"tool_box","crate",CONTEXT).is_empty():
			empty_crate_site = candidate
			break
	check(not empty_crate_site.is_empty(), "An ordinary tool crate can spawn empty")
	var path := "user://roadward-loot-test-%d.json" % OS.get_process_id()
	check(trip.save_game(path), "Save place changes")
	trip = Journey.new()
	check(trip.load_game(path), "Restore place changes")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	box.free()
	box = Pickup.make_slot(SITE,"tool_box","crate",CONTEXT,"scrap","0/5","wrench")
	for object in [box,shelf,empty]: object.sync(trip)
	var empty_crate = Pickup.make_slot(empty_crate_site,"tool_box","crate",CONTEXT)
	empty_crate.sync(trip)
	check(empty_crate.visible and empty_crate.depositable() and empty_crate.item == "", "Random empty crate stays empty after reconstruction")
	empty_crate.free()
	check(box.item == "scrap" and box.revision(trip) == 2 and empty.item == "" and not shelf.visible, "Save and reconstruction restore all slot states")
	check(box.collect(trip,2) != "" and trip.scrap == initial_count, "Taking back a deposit restores exactly one unit")
	var rack := Rack.new()
	root.add_child(rack)
	rack.sync(trip)
	check(rack._formats.cassette.visible and not rack._formats.disc.visible, "Cabin displays the owned format")
	check(Memory.use(trip,"cassette@2") != "" and trip.music == Catalog.RECORDS[2], "Physical cassette plays its track")
	check(empty.leave(trip,"cassette@2",0) != "" and trip.music == "", "Depositing last copy stops playback")
	rack.sync(trip)
	check(not rack._formats.cassette.visible and not rack._formats.disc.visible, "Cabin reflects leaving the last copy")
	check(empty.collect(trip,1) != "" and trip.records == [Catalog.RECORDS[2]], "Round trip retains recording identity")
	check(Memory.use(trip,"wrench") != "" and trip.parts == 2 and trip.scrap == initial_count-1 and trip.found_items.wrench == 1, "Reusable tool repairs a part with one unit of scrap")
	Memory.add(trip,"thermos")
	var water: int = trip.water
	check(Memory.use(trip,"thermos") != "" and trip.water == water+1 and not trip.found_items.has("thermos"), "Food and drink supplies feed the existing resource economy")
	rack.free()
	shelf.free()
	empty.free()
	var legacy := Journey.new()
	check(legacy.load_game("res://tests/fixtures/journey_v020.json"), "Legacy journey opens with no loot dictionaries")
	legacy.records.append(Catalog.RECORDS[3])
	Memory.add(legacy,"cassette@3")
	check(Memory.available(legacy).get("disc@3") == 1 and Memory.available(legacy).get("cassette@3") == 1, "Legacy collection and new tape retain two distinct physical copies")
	legacy.gathered["loot:%s:scrap" % SITE] = true
	box.sync(legacy)
	check(box.item == "" and box.collect(legacy,0) == "", "Per-item old loot key is a tombstone")
	legacy.gathered.clear()
	legacy.discoveries["0/5"] = true
	box.sync(legacy)
	check(box.item == "" and box.leave(legacy,"food",0) != "" and box.item == "food", "Legacy discovery can receive a new deposit")
	var fresh = Pickup.make_slot(SITE,"awning_new","awning",CONTEXT,"","","thermos")
	fresh.sync(legacy)
	check(fresh.item == "thermos", "Old discovery affects only former slots")
	fresh.free()
	box.free()
	check(not Memory.valid_inventory({"wrench":-2}) and not Memory.valid_inventory({"bogus":1}), "Reject invalid inventory")
	check(not Memory.valid_changes({"slot:bad":{"item":"disc@100","rev":1}}), "Reject invalid recording in save")
	if "--coverage" in OS.get_cmdline_user_args(): await _catalog_on_route()
	print("Stop loot and migration ", "FAILED" if failed else "PASS")
	quit(1 if failed else 0)

func _catalog_on_route() -> void:
	var world := preload("res://scripts/world/world.gd").new()
	world.world_seed = 107
	root.add_child(world)
	var seen := {}
	var visited := {}
	for index in 380:
		var anchor: Vector3 = world.graph.highway_node(index*2)
		world.update_world(-anchor.z,0,9,anchor.x)
		await physics_frame
		await physics_frame
		for slot in get_nodes_in_group("roadward_pickups"):
			if not slot.key.begins_with("slot:") or slot.is_queued_for_deletion(): continue
			var site = slot.get_parent()
			if not site.is_inside_tree() or not world.is_ancestor_of(site) or not slot.visible: continue
			visited[site.site_id] = true
			if slot.item.is_empty(): continue
			var base := Catalog.base(slot.item)
			if not seen.has(base) and _visible_from_walking_height(world,slot):
				seen[base] = [site.site_id, slot.key.rsplit(":",true,1)[1], slot.global_position]
		if seen.size() == Catalog.ITEMS.size(): break
	for id: String in Catalog.ITEMS: check(seen.has(id), "No physical spawn on route for " + id)
	print("Seed 107: ", seen.size(), "/", Catalog.ITEMS.size(), " categories in ", visited.size(), " streamed stops")
	for id: String in seen: print("  ", id, "  ", seen[id])
	world.free()

func _visible_from_walking_height(world, slot) -> bool:
	var space: PhysicsDirectSpaceState3D = slot.get_world_3d().direct_space_state
	var point: Vector3 = slot.global_position
	for step in 8:
		var angle := step*TAU/8
		var eye := point+Vector3(cos(angle),0,sin(angle))*1.35
		eye.y = world.ground_height(eye.x,eye.z) + 1.65
		if eye.distance_to(point) > 3.2: continue
		var ray := PhysicsRayQueryParameters3D.create(eye,point,6)
		if space.intersect_ray(ray).get("collider") == slot: return true
	return false
