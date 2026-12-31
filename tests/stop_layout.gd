extends SceneTree

const World := preload("res://scripts/world/world.gd")
const Plan := preload("res://scripts/station/stop_plan.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Memory := preload("res://scripts/station/stop_memory.gd")
const Trip := preload("res://scripts/journey/journey.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
const Interaction := preload("res://scripts/station/interaction.gd")
const Tasks := preload("res://scripts/world/road_tasks.gd")
var world
var failed := false

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)

func _check_station(number: int, expected: String, interaction: String) -> void:
	var id := "station:%d:0/%d" % [world.world_seed,number]
	var point: Vector3 = world.graph.station_position(id)
	world.update_world(-point.z,0,9.0,point.x)
	var sites := get_nodes_in_group("roadward_stop_sites").filter(func(site): return site.site_id==id)
	check(sites.size()==1,"Loaded highway station "+id)
	if sites.size()!=1: return
	var site = sites[0]
	check(site.plan.type==expected and world.graph.stop_name(id)==expected,"Highway sign matches map "+id)
	check(site.plan.biome==world.region_at(Vector2(point.x,point.z)).id,"Station region "+id)
	check(site.get_children().any(func(node): return node.get_meta("interaction","")==interaction),"Station interaction "+interaction)

func _modes(camera: Camera3D) -> void:
	var trip := Trip.new()
	trip.new_game(false)
	trip.route_seed = 107
	trip.prival_act = {}
	var car := Vehicle.new()
	car.road_world = world
	root.add_child(car)
	car.on_foot = true
	world.trip = trip
	var captured := false
	# Switch the same loaded address in both directions. Finish with the
	# client's asynchronous path and a station protected by an explicit pin.
	for spec in [[6,false],[6,true],[7,true],[8,true],[9,true],[10,true],[11,true],[15,true],[6,true],[6,false],[6,true],[6,true,true]]:
		var number: int = spec[0]
		trip.compact_posts = spec[1]
		var pinned: bool = spec.size()>2
		var small := trip.compact_posts and number%5!=0 and not pinned
		var id := "station:107:0/%d" % number
		world.configure(107,false,{"0/6":true} if pinned else {})
		var graph = world.graph
		var anchor: Vector3 = graph.station_position(id)
		if captured and number==6:
			world.stream_client(-anchor.z,0,9.,anchor.x)
			while world.streaming():
				await process_frame
				world.stream_client(-anchor.z,0,9.,anchor.x)
		else:
			world.update_world(-anchor.z,0,9.,anchor.x)
		await physics_frame
		await physics_frame
		var sites := get_nodes_in_group("roadward_stop_sites").filter(func(site): return site.site_id==id)
		check(sites.size()==1,"Single active address "+id)
		if sites.size()!=1: continue
		var site = sites[0]
		check(site.plan.get("compact",false)==small,"Correct station size "+id)
		check(graph.stop_name(id)==site.plan.get("title",site.plan.type),"Mapped station title "+id)
		if not small: continue
		var edge := "trunk/%d" % (number*2-1)
		var parking: Vector3 = site.to_global(site.plan.parking)
		check(world.stop_at(parking,edge)==id,"Post parking "+id)
		car.global_transform = Transform3D(site.global_basis,parking)
		trip.distance = -parking.z
		trip.car_x = parking.x
		trip.walking_station = number
		trip.destination = number
		trip.current_stop_id = id
		check(trip.actions().has("deliver"),"Postal delivery at "+id)
		for kind in ["traveler","noticeboard"]:
			var contacts := get_nodes_in_group("roadward_interactable").filter(func(target): return site.is_ancestor_of(target) and target.kind==kind)
			check(contacts.size()==1,"Postal contact "+kind+" "+id)
			if contacts.size()!=1: continue
			var target: Node3D = contacts[0]
			car._camera.global_position = target.global_position-site.global_basis.x*1.52
			car._camera.global_position.y = parking.y+1.6
			car._camera.look_at(target.global_position)
			check(Interaction.select(car,trip)==target,"Reach "+kind+" "+id)
			check(world.stop_at(car._camera.global_position,edge)==id,"Address near "+kind+" "+id)
			check(Tasks.actions(trip,graph,kind).has("road/take"),"Side route from "+kind+" "+id)
		if camera and not captured:
			camera.make_current()
			camera.position = site.to_global(Vector3(1,3.8,11))
			camera.look_at(site.to_global(Vector3(12,1.3,0)))
			camera.reset_physics_interpolation()
			for frame in 5: await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png("res://dist/stops/compact.png")==OK,"Compact post capture")
		captured = true
	car.free()

func _run() -> void:
	for kind: String in Plan.RESIDENTS:
		var buildings := {}
		var layouts := {}
		var interiors := {}
		var combinations := {}
		var arrangements := {}
		for seed_index in 100:
			var id := "station:%d:0/5" % seed_index
			var p := Plan.generate(id,kind,"highway",seed_index%10,0.2,false)
			buildings[p.building] = true
			layouts[p.layout] = true
			interiors[p.furniture] = true
			combinations[[p.building,p.interior,p.decor]] = true
			check(p.sockets.size()>=10 and p.sockets.size()<=20,"Socket budget "+id)
			var context := {"kind":kind,"biome":p.biome,"civilization":p.civilization,"inhabited":p.inhabited}
			var occupied := []
			for key: String in p.sockets:
				check(key in Memory.SLOT_ORDER,"Persisted slot "+key)
				var slot: Array = p.sockets[key]
				var item := Catalog.roll(id,key,slot[0],context)
				if item.is_empty(): continue
				check(slot[0] in Catalog.TAGS[Catalog.ITEMS[Catalog.base(item)][1]],"Placement tag "+item)
				# Compare occupied positions, not item names, using a coarse 20 cm grid.
				occupied.append(slot[1].snapped(Vector3.ONE*.2))
			arrangements[occupied] = true
		check(buildings.size() == 4 and layouts.size() == 4,kind+" variants")
		check(interiors.size()==4 and combinations.size()>=70,kind+" interiors and finishes")
		check(arrangements.size()>=80,kind+" occupied locations")
		print(kind," combinations=",combinations.size(),"/100 loot=",arrangements.size(),"/100")
		for biome in 10:
			var region = Plan.Regions.profile(biome)
			if not region.poi_pool.has(kind): continue
			var regional := {}
			for index in 100:
				var plan := Plan.generate("station:%d:0/5"%index,kind,"highway",biome,region.civilization,false)
				regional[[plan.building,plan.interior,plan.decor]] = true
			check(regional.size()>=70,"%s biome %d combinations: %d"%[kind,biome,regional.size()])
	world = World.new()
	world.world_seed = 107
	root.add_child(world)
	var previous := {}
	var camera: Camera3D
	if "--capture" in OS.get_cmdline_user_args():
		root.size = Vector2i(1056,594)
		camera = Camera3D.new()
		root.add_child(camera)
		camera.make_current()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://dist/stops"))
	for pass_index in 2:
		for id in ["lodge:107:farm","lodge:107:valley"]:
			var anchor: Vector3 = world.graph.stops[id]
			world.update_world(-anchor.z,0,9.0,anchor.x)
			await process_frame
			await physics_frame
			await physics_frame
			var sites := get_nodes_in_group("roadward_stop_sites").filter(func(s): return s.site_id == id and not s.get_parent().is_queued_for_deletion())
			check(sites.size() == 1,"Exactly one loaded "+id)
			if sites.size() != 1: continue
			var site = sites[0]
			var p: Dictionary = site.plan
			if camera and pass_index == 0:
				var entry: Vector3 = site.to_global(p.driveway)
				var curve: Curve3D = world.graph.curves[world.graph.stop_edge(id)]
				var arc := curve.get_closest_offset(Vector3(entry.x,0,entry.z))
				camera.position = curve.sample_baked(maxf(arc-14.0,0.0))
				camera.position.y = world.ground_height(camera.position.x,camera.position.z)+1.55
				camera.look_at(site.to_global(p.center+Vector3.UP*1.65))
				for frame in 4: await RenderingServer.frame_post_draw
				check(root.get_texture().get_image().save_png("res://dist/stops/%s-approach.png" % id.get_slice(":",2)) == OK,"Approach capture")
			print(id," @ ",site.global_position," layout/building ",p.layout,"/",p.building," ",p.name," parking ",site.to_global(p.parking)," door ",site.to_global(p.door))
			check(world.stop_at(site.to_global(p.parking),world.graph.stop_edge(id)) == id,"Map address at bay "+id)
			var space: PhysicsDirectSpaceState3D = site.get_world_3d().direct_space_state
			var walk: Array = p.walk.duplicate()
			walk.append(p.door+Vector3.RIGHT*1.35)
			for i in range(walk.size()-1):
				for shift in [-0.19,0.0,0.19]:
					var a: Vector3 = site.to_global(walk[i])
					var b: Vector3 = site.to_global(walk[i+1])
					var side := (b-a).normalized().cross(Vector3.UP)*float(shift)
					a.y = world.ground_height(a.x,a.z)+0.91
					b.y = world.ground_height(b.x,b.z)+0.91
					var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a+side,b+side,2))
					check(hit.is_empty(),"Walk %d %s %s" % [i,id,hit.get("collider","")])
			for dx in [-2.4,0.0,2.4]:
				for dz in [-2.8,0.0,2.8]:
					var floor_point: Vector3 = site.to_global(p.center+Vector3(dx,0.041,dz))
					check(absf(world.ground_height(floor_point.x,floor_point.z)-floor_point.y) < 0.003,"Contact matches interior floor "+id)
					var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(floor_point+Vector3.UP*0.45,floor_point-Vector3.UP,4))
					check(not floor_hit.is_empty() and absf(floor_hit.position.y-floor_point.y) < 0.003,"Physics floor matches indexed height "+id)
			var tags := {}
			for obj in site.get_children():
				if obj.is_in_group("roadward_pickups"): tags[obj.tag] = true
			check(tags.size()==10 and tags.has_all(["window","counter","floor","shelf","trunk","crate","bushes"]),"All loot locations at "+id)
			var story_target: Node3D
			for obj in site.get_children():
				if obj.get_meta("interaction","") == "local_story": story_target = obj
			check(story_target != null and story_target.has_meta("story"),"Site letter "+id)
			if pass_index == 0: previous[id] = p.duplicate(true)
			else: check(previous[id] == p,"Same stop after streaming "+id)
		world.update_world(10000.0,0,9.0,0.0)
		await process_frame
	if previous.size() == 2:
		var a: Dictionary = previous.values()[0]
		var b: Dictionary = previous.values()[1]
		check(a.type == b.type and a.layout != b.layout,"Two houses with different arrival yards")
	_check_station(3,"Рыбацкий домик","fishing")
	_check_station(5,"Заправка","pump")
	world.configure(108,false)
	_check_station(3,"Гараж","workbench")
	world.configure(108,false,{"0/3":true})
	_check_station(3,"Рыбацкий домик","fishing")
	world.configure(108,false)
	_check_station(3,"Гараж","workbench")
	await _modes(camera)
	if camera:
		world.ambience.sync(world.environment_sample,0.0,false)
		await create_timer(.2).timeout
		camera.free()
	print("Stop builder ", "FAIL" if failed else "PASS")
	world.free()
	quit(1 if failed else 0)

