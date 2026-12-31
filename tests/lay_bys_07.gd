extends SceneTree
## -- --capture writes a view of each small stop and the first junction.
const World := preload("res://scripts/world/world.gd")
const Trip := preload("res://scripts/journey/journey.gd")
const Site := preload("res://scripts/world/rest_site.gd")
const Events := preload("res://scripts/world/rest_stops.gd")
const Hand := preload("res://scripts/items/hand_action.gd")
const Care := preload("res://scripts/items/vehicle_service.gd")
const Tasks := preload("res://scripts/world/road_tasks.gd")
const OUTPUT := "res://dist/rests/"
var failed := false
var world: World
var camera: Camera3D
var capture := false

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)

func _shot(id: String) -> void:
	camera.reset_physics_interpolation()
	for i in 5: await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(OUTPUT+id+".png")==OK,"Save "+id)

func _run() -> void:
	world = World.new()
	world.world_seed = 107
	var trip := Trip.new()
	trip.new_game(false)
	trip.route_seed = 107
	trip.hour = 12.0
	trip.coins = 20
	world.trip = trip
	root.add_child(world)
	capture = "--capture" in OS.get_cmdline_user_args()
	if capture:
		if DisplayServer.get_name()=="headless":
			push_error("A renderer is required for --capture")
			quit(1)
			return
		camera = Camera3D.new()
		root.add_child(camera)
		camera.make_current()
		camera.far = 600.0
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
		for meters: float in [-8.,10.,408.]:
			world.update_world(meters,0,9.,0.)
			camera.position = Vector3(0,world.ground_height(0,-meters)+3.5,-meters)
			camera.look_at(camera.position+Vector3(0,-.17,-1))
			await _shot("station_%d"%roundi(meters))
	var graph = world.graph
	graph.local_edges(Vector3.ZERO,44000)
	var chosen := {}
	for id: String in graph.stops:
		if not id.begins_with("rest:"): continue
		var point: Vector3 = graph.stops[id]
		var key := id.get_slice(":",1)
		var curve: Curve3D = graph.curves[graph.stop_edge(id)]
		var gap := point.distance_to(curve.get_closest_point(point))
		check(gap>=20 and gap<=60,"Pull-off distance "+id)
		if not chosen.has(key) or graph.stops[chosen[key]].length()>point.length(): chosen[key] = id
	check(chosen.size()>=8 and chosen.size()==Events.Definitions.size(),"Every roadside event spawns")
	for key: String in chosen:
		await _exercise(trip,key,chosen[key])
	await _event_van(trip)
	var save := "user://roadward-lay-bys-%d.json" % OS.get_process_id()
	trip.route_pose.clear()
	check(trip.save_game(save),"Save lay-bys")
	var loaded := Trip.new()
	check(loaded.load_game(save),"Restore lay-bys")
	check(loaded.events_done==trip.events_done,"Persist individual rewards")
	check(Hand.Siphon.remaining(loaded,chosen.van)==3.5,"Remaining fuel persists independently of the relay")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(save+suffix): DirAccess.remove_absolute(ProjectSettings.globalize_path(save+suffix))
	if capture:
		world.ambience.sync(world.environment_sample,0.0,false)
		await create_timer(.2).timeout
		camera.free()
	world.free()
	await process_frame
	print("Lay-bys ",chosen.size()," types, ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)

func _event_van(trip) -> void:
	# The second type of van is furnished by RoadLife on a passing encounter.
	var id := "event:breakdown:107:upland/2/1/out"
	var point: Vector3 = world.graph.stops[id]
	trip.current_stop_id = id
	trip.hour = 12.0
	trip.observer_xz = Vector2(point.x,point.z)
	world.update_world(-point.z,0,trip.hour,point.x)
	await process_frame
	await physics_frame
	var source: StaticBody3D
	for anchor in get_nodes_in_group("roadward_interactable"):
		if anchor.stop_id==id and anchor.get_parent().has_meta("fuel_port"): source=anchor.get_parent()
	check(source!=null and trip.RoadLife.abandoned_van(trip),"Stream the real abandoned van event")
	if not source: return
	var port := source.to_global(source.get_meta("fuel_port"))
	var origin := port+Vector3(-1.6,-.87,0)
	var aim := (origin+Vector3.UP*1.5).direction_to(port)
	var mock := {"journey":trip,"car":world}
	var bag = trip.inventory
	check(bag.add("can_metal_10",1,"hand") and bag.add("hose",1,"belt"),"Can plus belt hose")
	var can = bag.can_at("hand")
	check(Hand.plan(mock,can,origin,-aim,true).get("verb","")=="","Looking away prevents siphoning")
	check(Hand.plan(mock,can,origin+Vector3.LEFT*5,aim,true).get("verb","")=="","Distant van cannot be drained")
	var offer := Hand.plan(mock,can,origin,aim,true)
	check(offer.get("site")==id and offer.get("amount")==5.0,"The event is a separate reservoir")
	check(not Hand.apply(mock,can,"siphon",origin,offer).is_empty() and can.liters==5,"Transfer event petrol to the can")
	check(not trip.events_done.has(id) and trip.actions().has("life_help"),"The dispatcher can still be called")
	check(Hand.plan(mock,can,origin,aim,true).get("verb","")=="","No repeat siphon")
	var fuel: float = trip.fuel
	check(trip.pour_fuel(1.0,can.uid)==1.0 and can.liters==4 and trip.fuel>fuel,"One second pours a litre from the salvaged supply")

func _exercise(trip, key: String, id: String) -> void:
	var graph = world.graph
	var point: Vector3 = graph.stops[id]
	var edge: String = graph.stop_edge(id)
	var definition = Events.event(id)
	trip.observer_xz = Vector2(point.x,point.z)
	trip.current_stop_id = id
	trip.route_task = {}
	trip.hour = 0
	if definition.opens>0: check(not definition.available(trip),"Closed at night "+key)
	for tick in range(24,92):
		trip.hour = tick*.25
		if definition.available(trip): break
	check(definition.available(trip),"A usable shift for "+key)
	world.update_world(-point.z,0,trip.hour,point.x)
	await process_frame
	await physics_frame
	var site: Site
	for chunk in world.chunks.values():
		for item in chunk.get_children():
			if item is Site and item.site_id == id: site = item
	check(is_instance_valid(site),"Loaded "+id)
	if not site: return
	var parking := site.to_global(site.plan.parking)
	trip.route_pose = {"x":parking.x,"z":parking.z}
	check(world.stop_at(parking,edge)==id,"Map address at bay "+id)
	check(site.get_children().any(func(node): return node.get_meta("stop_id","")==id),"Interaction available "+id)
	if capture:
		camera.position = site.to_global(Vector3(-7.4,3.8,5.1))
		camera.look_at(site.to_global(Vector3(1,1.05,0)))
		await _shot(key)
		if key=="busker":
			camera.position = site._prop.to_global(Vector3(.5,1.52,2.1))
			camera.look_at(site._prop.to_global(Vector3(0,1.05,0)))
			site._sync()
			await _shot("busker_close")
	var action := "road/rest"
	match key:
		"cache":
			check(site.is_in_group("roadward_pet_caches"),"Cache available to pet")
			check(Tasks.actions(trip,graph,"encounter").has("road/info"),"Require a clue")
			site.reveal_pet_cache(trip)
			check(not site.is_in_group("roadward_pet_caches") and site._prop.visible,"Reveal cache on command")
		"tree":
			check(Tasks.actions(trip,graph,"encounter").has("road/info"),"Obstacle requires a tool")
			check(trip.inventory.add("pliers"),"Carry pliers")
			var pliers = trip.inventory.first("pliers")
			check(Events.clear_tree(trip,id,pliers).is_empty() and not trip.events_done.has(id),"No use from the backpack")
			check(trip.inventory.move(pliers,"hand"),"Pick up the pliers")
			check(Tasks.perform(trip,graph,"encounter","road/rest").is_empty(),"No instant tool use with E")
			var origin := site._prop_body.global_position+site.global_basis.x*1.6-Vector3.UP*.34
			var aim := (origin+Vector3.UP*1.5).direction_to(site._prop_body.global_position)
			var mock := {"journey":trip,"car":world}
			var plan := Hand.plan(mock,pliers,origin,aim,true)
			check(plan.get("verb","")=="clear_tree" and plan.get("seconds",0)>1 and plan.get("site","")==id,"Aim at the actual log")
			check(Hand.plan(mock,pliers,origin,-aim,true).get("verb","")!="clear_tree","Looking away prevents clearing")
			var durability: int = pliers.durability
			check(not Hand.apply(mock,pliers,"clear_tree",origin,plan).is_empty() and pliers.durability==durability-1 and trip.events_done.has(id),"Use the held tool once")
			check(Events.clear_tree(trip,id,pliers).is_empty() and pliers.durability==durability-1,"Duplicate tree claim")
			trip.inventory.move(pliers,"pack")
			site._sync()
			check(not site._prop.visible and site._prop_body.collision_layer==0,"Clear without re-stream "+key)
			return
		"angler":
			check(world.can_fish(site.global_position,site.global_basis.x),"Cast into the pool")
		"van":
			trip.fuel = 60.0
			check(Tasks.perform(trip,graph,"encounter","road/drain").is_empty() and trip.fuel==60,"No free fuel at a lay-by")
			var source: StaticBody3D
			for child in site.get_children():
				if child.has_meta("fuel_port"): source = child
			check(source!=null,"Fuel port belongs to the generated van")
			if not source: return
			var port := source.to_global(source.get_meta("fuel_port"))
			var origin := port-site.global_basis.x*1.6-Vector3.UP*.91
			var aim := (origin+Vector3.UP*1.5).direction_to(port)
			var mock := {"journey":trip,"car":world}
			check(trip.inventory.add("hose",1,"hand"),"Hold a hose")
			var hose = trip.inventory.first("hose")
			check(Hand.plan(mock,hose,origin,aim,true).get("verb","")=="","A can is required")
			check(trip.inventory.add("can_plastic_5",1,"hand"),"Hold a can")
			var can = trip.inventory.can_at("hand")
			can.liters = 3.5
			var offer := Hand.plan(mock,hose,origin,aim,true)
			check(offer.get("site","")==id and offer.get("amount",0)==1.5,"Only the free space in the can")
			check(not Hand.apply(mock,hose,"siphon",origin,offer).is_empty() and can.liters==5,"Collect from the actual van")
			check(Hand.Siphon.remaining(trip,id)==3.5 and not trip.events_done.has(id),"Save the excess for later, leave relay available")
			trip.inventory.consume(hose)
			trip.inventory.consume(can)
		"spring":
			trip.dirt = 40.0
			trip.mud = 27.0
			check(Tasks.perform(trip,graph,"encounter","road/wash").is_empty() and trip.dirt==40 and trip.mud==27,"No instant wash at the spring")
			var water: int = trip.water
			check(trip.inventory.add("sponge",1,"hand"),"Hold a sponge near the spring")
			var sponge = trip.inventory.first("sponge")
			var wash := Care.wash_offer(trip,sponge,id)
			check(wash.get("seconds",0)>1 and not Care.complete(trip,sponge,wash).is_empty(),"Drawing from the spring needs no bucket")
			check(trip.water==water and trip.dirt==0 and trip.mud==0 and trip.events_done.has(id+"/wash"),"Spend no stored water")
			check(not trip.events_done.has(id),"Bottling the water still available after washing")
			trip.inventory.move(sponge,"pack")
		"rider": action = "road/take"
	var offered := Tasks.actions(trip,graph,"encounter")
	check(offered.has(action),"Offer "+action+" at "+id+" · "+str(offered))
	var music: String = trip.music
	var disc := "disc@%d"%posmod(Events.Stable.of(id),Events.Memory.Catalog.RECORDS.size())
	var copies: int = trip.inventory.amount(disc)
	var message := Tasks.perform(trip,graph,"encounter",action)
	check(not message.is_empty() and trip.events_done.has(id),"Claim "+id+" · "+message)
	site._sync()
	if key=="rider":
		check(not site._prop.visible and site._prop_body.collision_layer==0,"Clear without re-stream "+key)
	if key=="rider": check(trip.route_task.get("kind")=="ride","Passenger has a destination")
	if key=="spring": check(is_zero_approx(trip.dirt),"Wash at the spring")
	if key=="van": check(trip.fuel==60 and Hand.Siphon.remaining(trip,id)==3.5,"Taking the relay leaves both tanks unchanged")
	if key=="busker":
		check(trip.music==music and trip.inventory.amount(disc)==copies+1,"Receive disc without changing the car stereo")
		var listener := camera if camera else Camera3D.new()
		if not camera: root.add_child(listener)
		listener.global_position = site.to_global(Vector3(-2,1.6,0))
		site._sync()
		await physics_frame
		check(site._guitar.playing and site._guitar.bus==&"Music","Positional performance at the lay-by")
		listener.position += Vector3.RIGHT*40
		site._sync()
		check(not site._guitar.playing,"Stop out of earshot")
		listener.position -= Vector3.RIGHT*40
		var hour: float = trip.hour
		trip.hour = 0
		site._sync()
		check(not site._prop.visible and not site._guitar.playing,"Quiet after closing")
		trip.hour = hour
		if not camera: listener.free()
	check(Tasks.perform(trip,graph,"encounter",action).is_empty(),"Reject duplicate claim "+id)
