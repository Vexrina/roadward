extends "res://tests/camp_drive.gd"
## Render at 24 fps with --write-movie. Each video frame advances one game tick.
var OUTPUT := "user://driver-capture" if "--isolated" in OS.get_cmdline_user_args() else "res://dist/light-driver/after"
const STEP := 1.0 / 24

func frames(count: int) -> void:
	for frame in count:
		game._physics_process(STEP)
		game.trail._physics_process(STEP)
		await process_frame

func shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	require(image.save_png(OUTPUT+"/"+label+".png") == OK, "Save " + label)

func tab() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_TAB
	event.pressed = true
	game._input(event)
	event.pressed = false
	game._input(event)

func use_held(slot: Key) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = slot
	key.pressed = true
	game._input(key)
	await frames(5)
	var use := InputEventMouseButton.new()
	use.button_index = MOUSE_BUTTON_LEFT
	use.pressed = true
	game._input(use)

func walk_segment(destination: Vector3) -> void:
	for frame in 340:
		var delta: Vector3 = car.to_local(destination) - car._walk_pos
		if Vector2(delta.x,delta.z).length() < .18: break
		car._look = Vector2(atan2(-delta.x,-delta.z),-.18)
		control("rw_forward",1)
		await frames(1)
	control("rw_forward",0)

func scenario() -> void:
	if not require(DisplayServer.get_name() != "headless", "Graphical display required"): return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	game.journey.route_seed = 107
	game.journey.meals = 1
	game.journey.hydration = 50
	var bag = game.journey.inventory
	bag.assign_slot(bag.first("water"),0)
	bag.assign_slot(bag.first("meals"),1)
	game.begin()
	game.trail.set_physics_process(false)
	game.set_quality(1,false)
	car.set_process_unhandled_input(false)
	car.cockpit = false
	car._update_camera(1,false)
	# Observing the front glass from the station forecourt.
	car._camera.global_position = car._body.to_global(Vector3(-1.72,1.62,-.80))
	car._camera.look_at(car._body.to_global(Vector3(-.44,1.40,.1)))
	await shot("driver-exterior")
	car.cockpit = true
	car._look = Vector2.ZERO
	car._update_camera(1,false)
	await frames(15)
	await shot("driver-straight")
	control("rw_gas",1)
	await frames(18)
	control("rw_right",.83)
	await frames(9)
	await shot("driver-turn-right")
	control("rw_right",0)
	control("rw_left",.90)
	await frames(19)
	await shot("driver-turn-left")
	control("rw_left",0)
	control("rw_gas",0)
	press_e()
	require(car.exit_pending,"Exit requests braking at speed")
	await frames(54)
	if not require(car.on_foot and absf(car.speed)<.01,"Stopped before exit"): return
	car._look = Vector2(0,-1.34)
	control("rw_forward",1)
	await frames(4)
	await shot("driver-look-down")
	control("rw_forward",0)
	car._look.y = -.36
	await frames(5)
	var water: int = game.journey.water
	tab()
	tab()
	require(game.journey.water == water and car.driver.active_action.is_empty(), "Cancel TAB consumes nothing")
	await use_held(KEY_1)
	if not require(game.page.is_empty() and car.driver.active_action == "drink" and game.journey.water == water,"Begin drinking from belt"): return
	await frames(18)
	require(is_instance_valid(game.trail._liquid) and game.trail._liquid.scale.y<.8 and not game.trail._cap.visible, "Bottle opens and water level drops")
	await shot("driver-drink")
	await frames(23)
	if not require(game.journey.water==water-1,"Finish one drink"): return
	var meals: int = game.journey.meals
	await use_held(KEY_2)
	if not require(game.page.is_empty() and car.driver.active_action == "eat" and game.journey.meals == meals,"Begin eating from belt"): return
	await frames(18)
	require(is_instance_valid(game.trail._serving) and game.trail._serving.scale.x<game.trail._portion_size.x, "Soup diminishes inside unchanged pot")
	await shot("driver-eat")
	await frames(23)
	if not require(game.journey.meals==meals-1,"Finish one meal"): return
	var fire: Vector3 = game.world.camp.global_position + Vector3.UP*.38
	await walk_segment(car.to_global(Vector3(2.2,0,3.2)))
	await walk_segment(car.to_global(Vector3(-2.4,0,3.2)))
	await walk_segment(fire+Vector3.RIGHT*1.65)
	aim(fire)
	var before: float = game.journey.elapsed
	var forecast: Dictionary = game.journey.sleep_preview("ground")
	game.journey.sleep_cancel()
	press_e()
	if not require(game.page == "sleep" and game.journey.elapsed == before,"E opens sleep estimate"): return
	game.body.find_child("ConfirmSleep",true,false).pressed.emit()
	if not require(is_equal_approx(game.journey.elapsed,before+forecast.hours) and car.driver.active_action == "sleep_ground","Confirmed sleep once"): return
	car._look.y = -.30
	await frames(20)
	await shot("driver-rest")
	await frames(51)

