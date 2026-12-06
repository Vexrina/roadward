extends "res://tests/camp_drive.gd"

const Paths := preload("res://tests/prival_paths.gd")

# Resume an isolated post-departure fixture at the first northern station.
# The postal clerk, interaction ray and reply panel come from the main scene.
func scenario() -> void:
	var j = game.journey
	j.route_seed = 107
	game.Act.start(j)
	j.prival_act.merge({"home":true,"sign":4,"mail":5,"neighbor":3,"register_day":1,"nina":true},true)
	game.Act.perform(j,"crate","take_crate")
	if not require(game.Act.waybill_pending(j),"Accepted crate and manifest"): return
	game.world.configure(107,false)
	var road: Curve3D = game.world.graph.curves["trunk/1"]
	j.route_pose = {"edge_id":"trunk/1","arc_m":road.get_baked_length()-6,"lateral_m":0.0,"direction":1,"heading":0.0}
	j.distance = 2494.0
	game.begin()
	for i in 4: await physics_frame
	press_e()
	if not require(car.on_foot,"Exit at marker 2.50 km"): return
	var desk: Node3D
	for t in get_nodes_in_group("roadward_interactable"):
		if t.kind=="traveler" and t.global_position.distance_to(car.global_position)<55:
			desk=t
			break
	if not require(is_instance_valid(desk),"Clerk present at station 1"): return
	var paths = Paths.new(game.world,car)
	var start: Vector3 = car.to_global(car._walk_pos)
	paths.bounds = Rect2(start.x-65,start.z-65,130,130)
	var route: PackedVector3Array = paths.path_to(start,desk)
	if not require(not route.is_empty(),"Walkable clerk approach"): return
	for p in route: await walk_leg(p)
	aim(desk.global_position)
	press_e()
	var labels := PackedStringArray()
	for child in game.body.get_children():
		if child is Label: labels.append(child.text)
	if not require(game.page=="dialogue" and game.dialogue_choices().has("deliver"),"Postmarked manifest in dialogue"): return
	if not require(" ".join(labels).contains("Дежурный") and " ".join(labels).contains("Сопроводительный лист"),"Named clerk recognises the waybill"): return
	var coins: int = j.coins
	game.choose_reply("leave")
	if not require(game.page=="" and j.coins==coins and game.Act.waybill_pending(j),"Leave without a signature"): return
	aim(desk.global_position)
	press_e()
	if not require(game.dialogue_choices().has("deliver"),"Clerk still accepts a second visit"): return
	game.choose_reply("deliver")
	if not require(j.prival_act.cargo and j.chapter==1 and j.destination==-1,"Legacy route may continue with the crate aboard"): return
	game.choose_reply("deliver")
	if not require(j.coins==coins+6 and j.journal_text().contains("первая отметка"),"Stamp recorded once"): return
	print("Station 1: ",desk.global_position," chapter=",j.chapter," cargo=",j.prival_act.cargo," ",game.dialogue_answer)
