extends "res://tests/two_stops_drive.gd"

const Paths := preload("res://tests/prival_paths.gd")
var OUT := "user://prival/" if "--isolated" in OS.get_cmdline_user_args() else "res://dist/prival/"
var ACT_SLOT := OUT+"act-mid-errand.json"
var paths
var clip_index := 0

func key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode=code
	ev.pressed=true
	game._input(ev)
	ev.pressed=false
	game._input(ev)

func click(button: Button) -> bool:
	if not require(is_instance_valid(button),"Visible action button on "+game.page): return false
	await process_frame
	button.grab_focus()
	var ev := InputEventAction.new()
	ev.action = "ui_accept"
	ev.pressed = true
	root.push_input(ev)
	ev.pressed = false
	root.push_input(ev)
	await process_frame
	return true

func menu_button(title: String) -> Button:
	for child in game.body.get_children():
		if child is Button and child.text == title: return child
	return null

func shot_act(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	require(root.get_texture().get_image().save_png(OUT+label+".png")==OK,"Save "+label)

func stamp(label: String) -> void:
	var j=game.journey
	print("day=",j.game_day()+1," clock=%02d:%02d" % [floori(j.hour),floori(fposmod(j.hour,1.)*60)]," ",label," xyz=",car.to_global(car._walk_pos) if car.on_foot else car.global_position," state=",j.prival_act)

func clip_frames(count: int) -> void:
	if DisplayServer.get_name()=="headless": return
	for frame in count:
		game._physics_process(1./12)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_jpg(OUT+"clip/%03d.jpg"%clip_index,0.82)
		clip_index+=1

# Supply the same relative motion as a captured mouse and let the next normal
# physics step publish the view. Paths describe destinations only.
func mouse_look(yaw: float, pitch: float) -> void:
	var sensitivity: float = clampf(car.mouse_sensitivity,0.2,3.)
	var event := InputEventMouseMotion.new()
	event.relative = Vector2(-angle_difference(car._look.x,yaw)/(0.005*sensitivity),
		(car._look.y-pitch)/(0.004*sensitivity))
	car._unhandled_input(event)

func walk_leg(feet: Vector3) -> void:
	var target: Vector3 = car.to_local(feet)
	for tick in 440:
		var offset: Vector3 = target-car._walk_pos
		if Vector2(offset.x,offset.z).length() < 0.13: break
		mouse_look(atan2(-offset.x,-offset.z),0)
		control("rw_forward",1)
		game._physics_process(1./24)
		if tick%10==0: await process_frame
	control("rw_forward",0)
	for tick in 12: game._physics_process(1./24)
	var end: Vector3 = car.to_global(car._walk_pos)
	feet.y = game.world.ground_height(feet.x,feet.z)
	require(end.distance_to(feet)<0.36,"Walk actual %s to %s"%[end,feet])

func look_at_world(point: Vector3) -> void:
	var direction: Vector3 = car.global_basis.inverse()*(point-car._camera.global_position).normalized()
	mouse_look(atan2(-direction.x,-direction.z),asin(direction.y)+(0.23 if not car.on_foot else 0.0))
	game._physics_process(1./60)
	game.refresh()

func walk_aim(target: Node3D) -> bool:
	var start: Vector3 = car.to_global(car._walk_pos)
	var route: PackedVector3Array = paths.path_to(start,target)
	if not require(not route.is_empty(),"Walkable path from %s to %s"%[start,target.global_position]): return false
	for p in route:
		await walk_leg(p)
		if failed: return false
	if target==car:
		look_at_world(car.to_global(Vector3(0,1.05,0)))
	else: look_at_world(target.global_position)
	var context: Dictionary = game.resolve_interaction()
	if target==car:
		if context.get("actions",[]).any(func(a):return a.id=="pour" or a.id.begins_with("kit/pour/")):
			var fuel: float = game.journey.fuel
			var ev := InputEventKey.new()
			ev.physical_keycode=KEY_E
			ev.pressed=true
			game._input(ev)
			game.interaction._process(0.45)
			game.interaction._process(1.1)
			ev.pressed=false
			game._input(ev)
			if not require(game.journey.fuel > fuel, "Hold E to pour fuel"): return false
			# The new canister persists after pouring, so take it to the boot.
			await walk_leg(car.to_global(Vector3(-1.85,0,3.3)))
			await walk_leg(car.to_global(Vector3(0,0,3.3)))
			look_at_world(car.hatch.global_position)
			press_e()
			if not require(car.trunk_open, "Open boot for canister"): return false
			look_at_world(car.cargo_tray.global_position)
			press_e()
			if not require(game.journey.inventory.can_at("trunk") != null,"Stow canister before lighting stove"):return false
			return await walk_aim(car)
		return require(context.get("actions",[]).any(func(a):return a.id=="board"),"Door in reach: "+str(context.get("actions",[])))
	return require(context.get("target")==target,"Aim at physical target "+str(target.get_parent().name)+" got "+str(context.get("label","—")))

func open_target(id: String) -> bool:
	if not await walk_aim(game.town.targets[id]): return false
	if id=="sign": await shot_act("station-sign-before")
	press_e()
	return require(game.page=="prival" and game.place_id==id,"E opens "+id)

func task(id: String, reply := "") -> bool:
	if not await open_target(id): return false
	if reply!="":
		if not await click(game.body.get_node_or_null("Reply_"+reply)): return false
	stamp(id+"/"+reply)
	key(KEY_ESCAPE)
	if reply=="repair": await shot_act("station-sign-after")
	return true

func enter_car() -> bool:
	if not await walk_aim(car): return false
	press_e()
	for tick in 17: game._physics_process(1./30)
	return require(not car.on_foot,"Enter via driver's door")

func waypoint(xz: Vector2, reverse := false, stop := false) -> bool:
	var gear := -1.0 if reverse else 1.
	for tick in 1200:
		var offset := xz-Vector2(car.position.x,car.position.z)
		var heading := atan2(-offset.x*gear,-offset.y*gear)
		var steer := -angle_difference(car.rotation.y,heading)*gear*3.1
		var remain := offset.length()
		var stopping := stop and remain<maxf(0.45,car.speed*car.speed/15.)
		control("rw_left",-steer)
		control("rw_right",steer)
		control("rw_gas",1 if not reverse and not stopping else 0)
		control("rw_brake",1 if reverse and not stopping else 0)
		brake(stopping or absf(car.speed)>minf(4.5,1.6+remain*0.32))
		game._physics_process(1./24)
		if tick%8==0: await process_frame
		if remain<(0.75 if stop else 1.6) and (not stop or absf(car.speed)<0.05):
			for a in ["rw_left","rw_right","rw_gas","rw_brake"]: control(a,0)
			brake(false)
			return true
	return require(false,"Drive from %s to %s reverse=%s"%[car.position,xz,reverse])

func park() -> bool:
	for p in [Vector2(5,32),Vector2(8,26),Vector2(12.8,21.5),Vector2(15,16)]:
		if not await waypoint(p,false,p==Vector2(15,16)):return false
	await process_frame
	press_e()
	return require(car.on_foot,"Safe left exit at marked bay")

func leave_bay() -> bool:
	for p in [Vector2(12.8,21.5),Vector2(8,26),Vector2(4,32),Vector2(3.2,38)]:
		if not await waypoint(p,true,p==Vector2(3.2,38)):return false
	if not await waypoint(Vector2(1.0,12)):return false
	return await waypoint(Vector2.ZERO,false,true)

func farm_mail() -> bool:
	if not await enter_car(): return false
	if not await leave_bay(): return false
	if not await drive_site("farm",true): return false
	press_e()
	
	var book
	for t in get_nodes_in_group("roadward_interactable"):
		if t.kind=="visit_stop" and t.get_parent().get_meta("stop_id","")=="lodge:107:farm": book=t
	if not require(is_instance_valid(book),"Delivery book at farmhouse"): return false
	paths.bounds=Rect2(book.global_position.x-24,book.global_position.z-30,55,60)
	if not await walk_aim(book): return false
	press_e()
	if not await click(game.body.get_node_or_null("Reply_deliver_farm")):return false
	stamp("farm_mail/deliver_farm")
	key(KEY_ESCAPE)
	if not await enter_car(): return false
	if not await drive_site("farm",false): return false
	for p in [Vector2(1,14),Vector2(3.2,39)]:
		if not await waypoint(p,true,p.y==39): return false
	paths.bounds=Rect2(-8,-27,80,74)
	return await park()

func _run() -> void:
	game = Game.instantiate()
	game.journey = Trip.new()
	game.journey.slot = OUT+"test-%d.json"%OS.get_process_id()
	root.add_child(game)
	await process_frame
	game.set_physics_process(false)
	car=game.car
	car.handbrake_hold = true
	await scenario()
	game.disconnect_game("")
	for suffix in ["",".tmp",".bak"]: DirAccess.remove_absolute(game.journey.slot+suffix)
	game.free()
	print("Prival main-scene route ","FAILED" if failed else "PASS"," display=", DisplayServer.get_name())
	quit(1 if failed else 0)

func scenario() -> void:
	await prival_depart("--resume" in OS.get_cmdline_user_args())

func prival_depart(resume: bool) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT+"clip"))
	if resume:
		if not require(DirAccess.copy_absolute(ProjectSettings.globalize_path(ACT_SLOT),ProjectSettings.globalize_path(game.journey.slot))==OK,"Install saved acceptance slot"):return
		if not await click(menu_button("Продолжить сохранённую поездку")):return
	else:
		if not await click(menu_button("По письму на север")):return
	if not require(game.playing and is_instance_valid(game.town),"Campaign spawns the town"):return
	await physics_frame
	paths=Paths.new(game.world,car)
	game._physics_process(1./60)
	if not resume:
		stamp("arrival")
		if not car.cockpit:
			var view:=InputEventKey.new()
			view.physical_keycode=KEY_V
			view.pressed=true
			car._unhandled_input(view)
		if not await waypoint(Vector2(2.6,47),false,true):return
		look_at_world(game.town.point(Vector2(8.9,36))+Vector3.UP*2.05)
		await shot_act("arrival-driver")
		mouse_look(0,0)
		if not await park():return
		if not await open_target("square"):return
		if not await click(menu_button("Развернуть план Привала")):return
		var plan = game.body.find_children("*","TextureRect",true,false)
		if not require(plan.size()>0 and plan[0].texture!=null,"Printed map at square"):return
		await shot_act("square-map")
		key(KEY_ESCAPE)
		if not await task("home","letter"):return
		if not await task("pet","be_friend"):return
		if not await task("vera","accept_mail"):return
		if not await task("post","collect"):return
		if not await task("makar","accept_sign"):return
		if not await task("workshop","prepare"):return
		key(KEY_TAB)
		if not require(game.page=="field","TAB opens journal bag"):return
		key(KEY_TAB)
		key(KEY_ESCAPE)
		if not await click(menu_button("Сохранить поездку")):return
		if not require(DirAccess.copy_absolute(ProjectSettings.globalize_path(game.journey.slot),ProjectSettings.globalize_path(ACT_SLOT))==OK,"Keep mid-errand slot"):return
		stamp("saved")
		return
	stamp("resumed")
	if not require(game.journey.prival_act.mail==2 and game.journey.prival_act.sign==2 and car.on_foot,"Resume both incomplete tasks on foot"):return
	if not await task("gas","fuel_generator"):return
	if not await task("sign","repair"):return
	if not await farm_mail():return
	if not await task("station","deliver_station"):return
	if not await task("shop","accept_neighbor"):return
	if not await task("stove","cook"):return
	if not require(game.trail.held(1) == "meals","Take the personal serving in hand"):return
	var click_food := InputEventMouseButton.new()
	click_food.button_index = MOUSE_BUTTON_LEFT
	click_food.pressed = true
	game._input(click_food)
	game.trail._physics_process(2.0)
	if not require(game.journey.meals == 0,"Eat the physical serving"):return
	if not await task("station","serve"):return
	if not await task("square"):return
	if not await task("nina","ask_beacon"):return
	if not await walk_aim(game.town.targets.bed):return
	press_e()
	if not require(game.page=="sleep","Bed preview"):return
	await shot_act("bed-preview")
	if not await click(game.body.get_node_or_null("ConfirmSleep")):return
	stamp("wake")
	if game.Act.options(game.journey,"post").has("wait_open"):
		if not await task("post","wait_open"):return
		# physics_frame fires before residents move. Let a full physics step
		# publish the new shift to the collision space before planning the walk.
		await physics_frame
		await physics_frame
		var vera: Vector3 = game.town.actors.vera.position
		if not require(vera.is_equal_approx(game.town.post_heights.post),"Vera at the post office at 05:00, got %s"%vera):return
	if not await task("vera","register"):return
	if not await task("nina","handover"):return
	if not await walk_aim(game.town.targets.crate):return
	await clip_frames(10)
	press_e()
	await clip_frames(20)
	await shot_act("crate-address")
	if not await click(game.body.get_node_or_null("Reply_take_crate")):return
	stamp("crate/take_crate")
	await clip_frames(22)
	key(KEY_ESCAPE)
	if not await enter_car():return
	if not await leave_bay():return
	if not car.cockpit:
		var view:=InputEventKey.new()
		view.physical_keycode=KEY_V
		view.pressed=true
		car._unhandled_input(view)
	look_at_world(game.town.point(Vector2(8.7,-10))+Vector3.UP*2.05)
	await shot_act("departure-driver")
	mouse_look(0,0)
	if not await follow(["approach"],0,115):return
	stamp("north-exit")
	require(game.journey.prival_act.cargo and game.journey.destination==1,"Parcel aboard on northbound road")







