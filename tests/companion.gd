extends SceneTree

const Game := preload("res://scenes/main.tscn")
const Life := preload("res://scripts/world/road_life.gd")
const DT := 1.0/60
class TestTrip extends "res://scripts/journey/journey.gd":
	func save_game(_path := PERSIST_PATH, _background := false) -> bool:
		return true

class CacheMarker extends Node3D:
	func reveal_pet_cache(trip) -> void:
		trip.events_done[get_meta("cache_id")+"/clue"] = true

var game
var car
var pet
var trip
var failures := 0

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _tick(count: int) -> void:
	for index in count:
		car.vehicle_state.advance(DT,true,true)
		pet._physics_process(DT)

func _aim() -> void:
	var center: Vector3 = pet.model.to_global(Vector3(0,.41,-.09))
	var look: Vector3 = car.global_basis.inverse()*(center-game.peer_position(1)-Vector3.UP*1.65).normalized()
	car._look = Vector2(atan2(-look.x,-look.z),asin(look.y))
	car._update_camera(0,false)
	game.refresh()

func _choose(action: String) -> void:
	_aim()
	var context: Dictionary = game.resolve_interaction()
	var id := "trail/pet/"+action
	if not context.get("actions",[]).any(func(a): return a.id == id):
		check(false, "Missing companion action "+action+" at "+str(pet.global_position)+" from "+str(game.peer_position(1)))
		return
	game.execute_interaction(context,id)

func _shot(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	for tick in 3: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png("user://"+label+".png")==OK,"Save "+label)

func _run() -> void:
	game = Game.instantiate()
	game.journey = TestTrip.new()
	root.add_child(game)
	game.start_trip(true)
	game.set_physics_process(false)
	car = game.car
	pet = game.trail.companion
	pet.set_physics_process(false)
	trip = game.journey
	car.on_foot = true
	car._walk_pos = car.seat_landing(0)
	trip.pet = "Белая лайка"
	trip.pet_energy = 80.0
	var state: Dictionary = trip.roadside_state
	state.water = 70.0
	game.refresh()
	await physics_frame
	_tick(30)
	_aim()
	await _shot("laika")
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.pressed = true
	game._input(event)
	event.pressed = false
	game._input(event)
	_tick(1)
	check(pet.mode == "pat" and state.get("attention",0)==100,"Tap E to stroke")
	_aim()
	event.pressed = true
	game._input(event)
	game.interaction._process(.56)
	check(game.interaction.is_menu_open() and game.interaction.menu.title==trip.pet, "Hold E to see pet commands")
	await _shot("pet-wheel")
	game.interaction.cancel()
	var food: int = trip.food
	var water: int = trip.water
	_choose("feed")
	_tick(1)
	check(pet.mode == "eat" and trip.pet_energy==100 and trip.food==food-1,"Eat one portion")
	_choose("water")
	_tick(1)
	check(pet.mode=="drink" and state.water==100 and trip.water==water-1,"Drink once")
	_choose("bowl")
	_choose("portion")
	_choose("feeder")
	check(state.get("feeder",false) and state.get("food_bowl",0)==100 and state.get("bowl",0)==100,"Stock the car tray")
	_choose("sit")
	_tick(130)
	check(pet.mode=="sit" and Life.valid_state(state), "Sit on command")
	var at: Vector3 = pet.global_position
	car._walk_pos.z += 2
	_tick(90)
	check(at.distance_to(pet.global_position)<.02, "Waiting pet is not tethered")
	car._walk_pos.z -= 2
	_choose("call")
	_tick(48)
	trip.set_meta("wildlife_until",Time.get_ticks_msec()+5000)
	_tick(2)
	check(pet.mode=="warn", "Alert to nearby wildlife")
	trip.set_meta("wildlife_until",0)
	var cache := CacheMarker.new()
	game.world.add_child(cache)
	cache.add_to_group("roadward_pet_caches")
	cache.set_meta("cache_id","rest:test:pet")
	cache.global_position = pet.global_position + car.global_basis*Vector3(-3.2,0,0)
	_choose("search")
	check(not trip.events_done.has("rest:test:pet/clue"),"No remote loot on command")
	_tick(212)
	check(trip.events_done.has("rest:test:pet/clue"), "Reveal cache after arrival")
	cache.free()
	_tick(285)
	_choose("board")
	var crossed := false
	for tick in 370:
		_tick(1)
		var local: Vector3 = car.to_local(pet.global_position)
		if absf(local.x)<.95 and absf(local.z)<2.05: crossed = true
	check(not crossed and not state.pet_aboard and pet.mode=="wait" and pet.global_position.distance_to(car.pet_door().entry)<.2,"Navigate around car, wait at closed door")
	car.vehicle_state.set_door(3,true)
	_tick(20)
	check(not state.pet_aboard and pet.mode!="jump", "Do not jump through opening panel")
	_tick(14)
	check(pet.mode=="jump","Jump through an open door")
	car.vehicle_state.set_door(3,false)
	_tick(35)
	check(not state.pet_aboard and pet.mode=="wait", "Reverse an interrupted jump")
	car.vehicle_state.set_door(3,true)
	_tick(44)
	check(pet.mode=="jump" and pet.global_position.y>car.global_position.y+.72,"Arc above straight interpolation")
	_tick(47)
	check(state.pet_aboard and pet.global_position.distance_to(car.pet_door().seat)<.03, "Land on rear seat and remain aboard")
	car.speed = 2.5
	_tick(15)
	check(pet.mode=="ride" and state.pet_aboard,"Stay in moving car")
	var weather: String = game.world.last_weather
	game.world.last_weather = "Ясно"
	car.set_radio(true)
	_tick(30)
	check(pet.rig._music==1 and pet.rig._head.rotation.x!=0,"Nod to stereo playback")
	game.world.last_weather = "Гроза"
	_tick(30)
	check(pet.rig._ears[0].rotation.x>.7 and pet.rig._music==0,"Storm overrides music")
	car.set_radio(false)
	game.world.last_weather = "Ясно"
	_tick(30)
	check(pet.rig._ears[0].rotation.x<0 and pet.rig._music==0 and pet.mode=="ride","Quiet ride resumes")
	game.world.last_weather = weather
	car.vehicle_state.set_door(3,false)
	car.speed = 0
	trip.hour = 22
	_tick(40)
	check(state.pet_aboard and pet.mode=="sleep", "Sleep at night")
	trip.hour = 10
	state.water = 32.0
	trip.pet_energy = 29
	_tick(110)
	check(pet.mode=="drink" and state.water>95 and state.bowl<35, "Walk to water bowl before drinking")
	_tick(132)
	check(pet.mode=="eat" and trip.pet_energy>95 and state.food_bowl<35, "Walk to food bowl")
	_tick(170)
	state.water = 10
	state.bowl = 0
	water = trip.water
	_tick(115)
	check(trip.water==water-1 and state.water>95, "Auto dispenser uses exactly one flask")
	_tick(170)
	car.vehicle_state.set_door(0,true)
	_tick(83)
	check(not state.pet_aboard and pet.global_position.distance_to(car.pet_door().entry)<1.5,"Leave on foot through driver's door")
	car.vehicle_state.set_door(0,false)
	_tick(50)
	trip.act("life_stay")
	_tick(220)
	check(absf(car.to_local(pet.global_position).x-1.6)<.02,"Legacy request waits on passenger side")
	trip.act("life_call")
	_tick(200)
	check(car.to_local(pet.global_position).x<1.0,"Return to driver")
	check(car.toggle_foot(), "Board as driver")
	_tick(235)
	check(state.pet_aboard and not car.vehicle_state.doors[0].open,"Use and release the driver's temporary opening")
	check(Life.valid_state(state),"Validate saved needs and order")
	var bad: Dictionary = state.duplicate()
	bad.pet_mode = "invalid"
	check(not Life.valid_state(bad),"Reject unknown pose in saved data")
	trip.pet = "Чёрный кот"
	car.on_foot = true
	state.pet_aboard = false
	game.refresh()
	_tick(40)
	_aim()
	await _shot("dymok")
	game.disconnect_game("")
	game.free()
	# Allow the audio mixer to release queued playback instances on its own thread.
	if DisplayServer.get_name()!="headless": await create_timer(.25).timeout
	print("Companion movement and care: ",failures," failures")
	quit(1 if failures else 0)
