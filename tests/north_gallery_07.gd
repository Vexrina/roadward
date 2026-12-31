extends SceneTree
## Inspect the real streamed sites and verify far bearings, sunrise, return
## visits, state-driven geometry and the keeper's rotating beams. Add
## -- --capture with a renderer to save frames in dist/story/<width>.
const World := preload("res://scripts/world/world.gd")
const Journey := preload("res://scripts/journey/journey.gd")
const North := Journey.North
var scene := World.new()
var trip := Journey.new()
var eye := Camera3D.new()
var failed := false
var capture := "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless"

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> bool:
	if not ok:
		failed = true
		push_error(label)
	return ok

func _shot(title: String) -> void:
	if not capture: return
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	var dir := "res://dist/story/%d/"%root.size.x
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	_check(root.get_texture().get_image().save_png(dir+title+".png")==OK,"Save "+title)

func _view(site, from: Vector3, to: Vector3) -> void:
	eye.position = site.to_global(from)
	eye.look_at(site.to_global(to))

func _take(site, place: String, id: String) -> bool:
	var walker: Vector3 = site._objects[place].global_position
	var reply := North.perform(trip,site.number,place,id,walker)
	return _check(not reply.is_empty(),"%d · %s · %s"%[site.number,id,trip.north.phase])

func _stop(n: int, hour: float):
	var point: Vector3 = scene.graph.highway_node(n*2)
	scene.update_world(-point.z,0,hour,point.x,1)
	await process_frame
	return scene.chunks[n*20].get_node_or_null("SignalSite")

func _night(n: int, site) -> bool:
	var point: Vector3 = scene.graph.highway_node(n*2)
	var lamp: Vector3 = site.lens.global_position
	var beacon := n==North.Book.BEACON
	_view(site,Vector3(6,4.1,18 if beacon else 13),Vector3(0,8.1 if beacon else 4.35,-4))
	await _shot("whole%d"%n)
	scene.update_world(-point.z,0,23.,point.x,1)
	for i in 4: await process_frame
	if beacon:
		if not _check(site._detail.is_visible_in_tree() and site._detail.find_children("*","SpotLight3D",true,false).size()==2,"Two beams after dark"): return false
		if capture: site._elapsed = 3.04
	await _shot("night%d"%n)
	_view(site,Vector3(-235,17.1,275),Vector3(0,8,0))
	await _shot("far%d"%n)
	# Move the streamed patch over a kilometre south. The seven lenses
	# remain bearings without keeping any of the station's meshes alive.
	var far := scene.graph.highway_node(n*2-1)
	scene.update_world(-far.z,0,23.,far.x,1)
	eye.position = far+Vector3.UP*(scene._design_height(far)+22.)
	eye.look_at(lamp)
	for i in 4: await process_frame
	if not _check(not scene.chunks.has(n*20) and not is_instance_valid(site),"Unloaded post "+str(n)): return false
	var lights = scene._signals
	var index := North.Book.POSTS.size() if beacon else North.Book.POSTS.find(n)
	if not _check(lights._halos.size()>index and lights._halos[index].is_visible_in_tree(),"Halo beyond terrain "+str(n)): return false
	var halo: Vector3 = lights._halos[index].global_position
	if not _check(eye.position.distance_to(halo)<eye.far and eye.position.direction_to(halo).dot(eye.position.direction_to(lamp))>.99999,"Preserve real bearing "+str(n)): return false
	await _shot("horizon%d"%n)
	eye.rotation.y += PI
	for i in 2: await process_frame
	if not _check(not lights._halos[index].is_visible_in_tree(),"Turn away from the signal"): return false
	var back = await _stop(n,15.)
	for i in 2: await process_frame
	return _check(back!=null and back.lit.visible and back.change.visible and not lights.visible,"Relit on return, no daytime halos")

func _run() -> void:
	trip.new_game(false)
	trip.route_seed = North.PRIVAL_SEED
	trip.chapter = 1
	North.begin(trip,"convoy")
	scene.trip = trip
	scene.configure(trip.route_seed,false)
	root.add_child(scene)
	root.add_child(eye)
	eye.current = true
	eye.far = 600.
	eye.fov = 65.
	for n: int in North.Book.POSTS+[North.Book.BEACON]:
		var site = await _stop(n,15.)
		if not _check(site!=null and not site.lit.visible,"Unlit physical signal at "+str(n)): break
		_view(site,Vector3(0,2.1,8.2),Vector3(0,1.66,0))
		await _shot("signal%d"%n)
		if n==North.Book.BEACON:
			if not _check(not site._case_box.visible and not site.pending.visible and not site._objects.case.is_in_group("roadward_interactable"),"Empty table before handover"): break
			if not _take(site,"person","deliver"): break
			for i in 2: await process_frame
			if not _check(site._case_box.visible and site.pending.visible and not site.change.visible and site._objects.case.is_in_group("roadward_interactable"),"The box is sealed"): break
			await _shot("sealed")
			if not _take(site,"case","open"): break
			_view(site,Vector3(-.2,2.12,1.24),Vector3(-.31,1.302,-.6))
			await _shot("box")
			if not _take(site,"wheel","relay"): break
			_view(site,Vector3(0,2.1,8.2),Vector3(0,1.66,0))
		else:
			for step in [["person","listen"],["supply","prepare"],["lamp","light"],["person","help"],["work","work"],["person","thank"],["book","sign"]]:
				if not _take(site,step[0],step[1]): break
		for i in 2: await process_frame
		if not _check(site.lit.visible and site.change.visible and not site.pending.visible,"Finished post "+str(n)): break
		await _shot("after%d"%n)
		if n in [2,28] and not await _night(n,site): break
	if not failed:
		_check(scene._signals._bearings.size()==7,"Seven lenses only")
	# The final streamed site still has a wind loop playing. The mixer can
	# outlive the scene and a single frame, especially in a fast capture.
	var playback := preload("res://tests/audio_release.gd").new(scene)
	scene.free()
	eye.free()
	_check(await playback.released(self),"Mixer released the signal sites' ambience")
	print("NORTH GALLERY 07 ","FAILED" if failed else "PASS"," display=",DisplayServer.get_name())
	quit(1 if failed else 0)
