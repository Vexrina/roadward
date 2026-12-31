extends "res://tests/camp_drive.gd"

const OUTPUT := "res://dist/stop-junction/"
const SLOT := OUTPUT + "acceptance-trip.json"

func find_site(short_name: String):
	var id := "lodge:107:"+short_name
	for site in get_nodes_in_group("roadward_stop_sites"):
		if site.site_id == id and not site.get_parent().is_queued_for_deletion(): return site
	return null

func shot(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(OUTPUT+label+".png")==OK,"Save "+label)

# Follow the branch with ordinary steering. Ease out onto the courtyard over
# the final 19 metres. Reversing uses the same wheel tracks back to the fork.
func drive_site(short_name: String, outbound: bool) -> bool:
	var edge := "station/"+short_name
	var road: Curve3D = game.world.graph.curves[edge]
	var site = find_site(short_name)
	if not require(site != null,"Loaded "+short_name): return false
	var parking: Vector3 = site.to_global(site.plan.parking)
	var end := road.get_closest_offset(Vector3(parking.x,0,parking.z))
	var offset := parking-road.sample_baked(end)
	offset.y = 0
	var gear := 1.0 if outbound else -1.0
	for tick in 2400:
		var here := Vector3(car.position.x,0,car.position.z)
		var arc := road.get_closest_offset(here)
		var target_arc := clampf(arc+gear*4.2,0,end)
		var target := road.sample_baked(target_arc)+offset*smoothstep(end-22,end-2,target_arc)
		var finish := road.sample_baked(end)+offset if outbound else road.sample_baked(0)
		var remain := here.distance_to(finish)
		var direction := (target-here)*gear
		var steering := -angle_difference(car.rotation.y,atan2(-direction.x,-direction.z))*gear*3.2
		var stopping := remain < maxf(0.35,car.speed*car.speed/16)
		control("rw_left",-steering)
		control("rw_right",steering)
		control("rw_gas",1 if outbound and not stopping else 0)
		control("rw_brake",1 if not outbound and not stopping else 0)
		brake(stopping or absf(car.speed)>minf(8,remain*0.55+0.6))
		game._physics_process(1.0/24)
		if tick%8==0: await process_frame
		if stopping and absf(car.speed)<0.05: break
	for action in ["rw_left","rw_right","rw_gas","rw_brake"]: control(action,0)
	brake(false)
	print("Drive ",edge," outbound=",outbound," pose=",car.position," goal=",parking," plan=",site.plan.layout,"/",site.plan.building)
	return require(car.position.distance_to(parking if outbound else Vector3.ZERO)<2.0,"Park "+short_name)

func walk_leg(feet: Vector3) -> void:
	var target: Vector3 = car.to_local(feet)
	for tick in 440:
		var offset: Vector3 = target-car._walk_pos
		if Vector2(offset.x,offset.z).length() < 0.13: break
		car._look.x = atan2(-offset.x,-offset.z)
		control("rw_forward",1)
		game._physics_process(1.0/24)
		if tick%10==0: await process_frame
	control("rw_forward",0)
	for tick in 12: game._physics_process(1.0/24)
	var end: Vector3 = car.to_global(car._walk_pos)
	feet.y = game.world.ground_height(feet.x,feet.z)
	require(end.distance_to(feet)<0.36,"Walk actual %s to %s"%[end,feet])

func press_tab() -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode=KEY_TAB
	ev.pressed=true
	game._input(ev)

func visit(short_name: String, returning: bool) -> bool:
	var site = find_site(short_name)
	var c: Vector3 = site.plan.center
	var door: Vector3 = site.plan.door
	var note: Vector3 = site.plan.story_point
	press_e()
	if not require(car.on_foot,"Exit left"): return false
	await walk_to(site.to_global(Vector3(door.x-2,0,door.z)))
	aim(site.to_global(note))
	print("At story ",game.resolve_interaction().get("kind","")," current=",game.journey.current_stop_id)
	press_e()
	if not require(game.page=="local_story" and not game.story_text.is_empty(),"Read story at "+short_name): return false
	await shot(short_name+"-story")
	game.show_page("")
	await walk_to(site.to_global(door))
	await walk_to(site.to_global(Vector3(c.x-1.6,0,door.z)))
	await walk_to(site.to_global(c+Vector3(-0.4,0,0.65)))
	var music
	var tray
	for slot in site.get_children():
		if not slot.is_in_group("roadward_pickups"): continue
		if slot.tag=="media_rack": music=slot
		if slot.tag=="exchange": tray=slot
	if not require(is_instance_valid(music) and is_instance_valid(tray),"Named shelf and tray"): return false
	if returning:
		if not require(music.item=="" and tray.item=="water" and game.journey.stop_visits.get(site.site_id,0)>=2,"Restore shelf, bottle and visit"): return false
	else:
		var track: String = music.item
		await walk_to(site.to_global(c+Vector3(-0.4,0,1.65)))
		aim(music.global_position)
		await shot(short_name+"-shelf")
		press_e()
		if not require(music.item=="" and game.journey.found_items.has(track),"Pick up "+track): return false
		aim(tray.global_position)
		var context: Dictionary = game.resolve_interaction()
		var before: int = game.journey.water
		var action := "leave/%d/water"%tray.revision(game.journey)
		if not require(context.get("actions",[]).any(func(a): return a.id==action),"Offer bottle"): return false
		# Hold E, select the labelled inventory row, release E.
		var ev := InputEventKey.new()
		ev.physical_keycode=KEY_E
		ev.pressed=true
		game._input(ev)
		game.interaction._process(0.45)
		var ids: Array = context.actions.map(func(a): return a.id)
		var index := ids.find(action)
		game.interaction.menu.aim(Vector2.UP.rotated((index+0.5)*TAU/ids.size())*100)
		ev.pressed=false
		game._input(ev)
		if not require(tray.item=="water" and game.journey.water==before-1,"Leave bottle via E"): return false
		press_tab()
		var cells: Array = game.field_menu._controls.pack_panel.grid.get_children()
		if not require(game.page=="field" and cells.any(func(cell): return cell.tooltip_text.contains(game.Catalog.label(track))),"TAB shows recording"): return false
		await shot(short_name+"-backpack")
		press_tab()
	await walk_to(site.to_global(c+Vector3(-0.4,0,0)))
	await walk_to(site.to_global(Vector3(c.x-1.6,0,door.z)))
	await walk_to(site.to_global(door))
	for i in range(site.plan.walk.size()-2,-1,-1): await walk_to(site.to_global(site.plan.walk[i]))
	await board()
	if short_name=="valley" and DisplayServer.get_name()!="headless":
		car.cockpit=true
		car._update_camera(1,false)
		car._camera.look_at(game.cabin_items.rack.global_position)
		await shot("cabin-recordings")
		car.cockpit=false
		car._update_camera(1,false)
	return not failed

func approach_photo(short_name: String) -> void:
	if DisplayServer.get_name()=="headless": return
	var site = find_site(short_name)
	var camera:=Camera3D.new()
	root.add_child(camera)
	var driveway: Vector3=site.plan.driveway
	camera.position=site.to_global(driveway+Vector3(-8,2.4,signf(driveway.z)*4))
	camera.look_at(site.to_global(site.plan.center+Vector3.UP))
	camera.make_current()
	await shot(short_name+"-approach")
	camera.free()
	car._camera.make_current()

func scenario() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	game.journey.route_seed=107
	game.journey.hour=8.5
	game.begin()
	if "--resume" in OS.get_cmdline_user_args():
		if not require(game.journey.load_game(SLOT),"Restore previous process save"): return
		game.begin()
		if not require(find_site("farm")==null,"Farm starts unloaded in new process"): return
		if not await follow(["main","approach"],300,0,true,true): return
		if not await drive_site("farm",true): return
		if not await visit("farm",true): return
		var site = find_site("farm")
		game.field_tab="map"
		game.show_page("field")
		game.update_map()
		if not require(is_instance_valid(game.route_map) and game.route_map._visits.get(site.site_id)==2,"Map remembers return"): return
		await shot("return-map")
		return
	game.journey.perform_field_action("noticeboard","take_paper_map")
	if not await follow(["approach"],0,20): return
	for place: String in ["farm","valley"]:
		if not await drive_site(place,true): return
		await approach_photo(place)
		if not await visit(place,false): return
		if not await drive_site(place,false): return
	if not await follow(["approach","main"],0,300): return
	await process_frame
	if not require(find_site("farm")==null and find_site("valley")==null,"Both stops unload before saving"): return
	game.update_location()
	require(game.journey.save_game(SLOT),"Save between processes")
