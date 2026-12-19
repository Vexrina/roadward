extends SceneTree

const Controller := preload("res://scripts/station/input_controller.gd")
const Station := preload("res://scripts/station/interaction.gd")

var input := Controller.new()
var actor := Node.new()
var context: Dictionary
var calls: Array[String] = []
var failures := 0
var completed_pours := 0

func _init() -> void:
	call_deferred("run")

func require(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func resolve() -> Dictionary:
	return context

func execute(_ctx: Dictionary, id: String) -> void:
	calls.append(id)

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	input.handle(event)

func pad(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = down
	input.handle(event)

func run() -> void:
	root.add_child(actor)
	root.add_child(input)
	input.setup(resolve,execute)
	context = {"target":actor,"kind":"panel","label":"Панель","actions":[]}
	for i in 12:
		context.actions.append({"id":str(i),"label":"Действие %d" % i,"icon":"◆"})
	key(KEY_E,true)
	key(KEY_E,true)
	require(calls.is_empty(),"No early action on press")
	key(KEY_E,false)
	key(KEY_E,false)
	require(calls==["0"],"Tap executes primary once")
	key(KEY_E,true)
	input._process(0.35)
	require(input.is_menu_open(),"Hold opens menu")
	key(KEY_E,false)
	require(calls==["0"],"Release in dead zone cancels")
	for i in 12:
		pad(JOY_BUTTON_Y,true)
		input._process(0.35)
		if i >= 6: pad(JOY_BUTTON_RIGHT_SHOULDER,true)
		var direction := Vector2.from_angle((i%6+0.5)*TAU/6-PI/2)
		for axis in [JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y]:
			var stick := InputEventJoypadMotion.new()
			stick.axis = axis
			stick.axis_value = direction.x if axis == JOY_AXIS_RIGHT_X else direction.y
			input.handle(stick)
		pad(JOY_BUTTON_Y,false)
		require(calls.back()==str(i),"All sectors reachable on gamepad: %d" % i)
	key(KEY_E,true)
	input._process(0.35)
	var motion := InputEventMouseMotion.new()
	motion.position = input.menu.size/2+Vector2(45,-85)
	motion.relative = Vector2(45,-85)
	input.handle(motion)
	key(KEY_E,false)
	require(calls.back()=="0","Mouse selects sector")
	var before := calls.size()
	key(KEY_E,true)
	input._process(0.35)
	key(KEY_ESCAPE,true)
	key(KEY_E,false)
	require(calls.size()==before and not input.is_holding(),"Escape cancels")
	key(KEY_E,true)
	input.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	key(KEY_E,false)
	require(calls.size()==before,"Focus loss cancels")
	key(KEY_E,true)
	context.target = input
	input._process(0.1)
	context.target = actor
	key(KEY_E,false)
	require(calls.size()==before,"Target swap cancels")
	key(KEY_E,true)
	context.actions.pop_front()
	key(KEY_E,false)
	require(calls.size()==before,"Vanished action rechecked")
	key(KEY_E,true)
	actor.free()
	key(KEY_E,false)
	require(calls.size()==before,"Freed target cancels")
	context.target = input
	context.actions = [{"id":"long","label":"Держать","icon":"◇","hold_time":0.8}]
	key(KEY_E,true)
	key(KEY_E,false)
	require(calls.size()==before+1 and calls.back()=="long","Tap executes solo primary")
	before = calls.size()
	key(KEY_E,true)
	input._process(0.4)
	require(is_equal_approx(input.menu.progress,0.5),"Solo action progress visible")
	key(KEY_E,false)
	require(calls.size()==before,"Interrupted progress cancels")
	key(KEY_E,true)
	input._process(0.9)
	key(KEY_E,false)
	require(calls.size()==before+1 and calls.back()=="long","Completed duration executes once")
	context.actions = [{"id":"exit","label":"Выйти"},{"id":"kit/pour/2","label":"Перелить в бак","hold_time":1.0}]
	before = calls.size()
	key(KEY_E,true)
	input._process(.35)
	key(KEY_2,true)
	require(input.menu.chosen_id()=="kit/pour/2","Number selects sector")
	key(KEY_LEFT,true)
	require(input.menu.chosen_id()=="exit","Arrow changes sector")
	key(KEY_RIGHT,true)
	input._process(.45)
	key(KEY_E,false)
	require(calls.size()==before,"Interrupted radial pour cancels")
	key(KEY_E,true)
	input._process(.35)
	key(KEY_2,true)
	input._process(1.05)
	key(KEY_E,false)
	require(calls.size()==before+1 and calls.back()=="kit/pour/2","Radial hold commits once")
	pour_check()
	input.free()
	await cone_check()
	# Allow the audio mixer to release queued radial selection sounds before engine shutdown.
	await create_timer(0.25).timeout
	print("Interaction controller and targeting failures: ", failures)
	quit(1 if failures else 0)

func pour_check() -> void:
	var trip := preload("res://scripts/journey/journey.gd").new()
	trip.fuel = 80
	trip.held_fuel = 25
	var can := trip.inventory.can_at("hand")
	input.pour_finished.connect(func(): completed_pours += 1)
	context = {"target":input,"kind":"pour","actions":trip.item_options("pour")}
	key(KEY_E,true)
	input._process(0.1)
	key(KEY_E,false)
	require(completed_pours == 0 and trip.fuel == 80,"Tap transfers nothing")
	key(KEY_E,true)
	input._process(0.4)
	input._process(0.6)
	require(completed_pours == 0 and is_equal_approx(trip.fuel,82.5) and is_equal_approx(can.liters,9.0),"One litre per second, no save mid-stream")
	context.target = root
	input._process(0.1)
	key(KEY_E,false)
	require(completed_pours == 1 and is_equal_approx(can.liters,9.0),"Keep fuel and save once after losing target")
	context.target = input
	context.actions = [{"id":"exit","label":"Exit"},trip.item_options("pour")[0]]
	pad(JOY_BUTTON_Y,true)
	input._process(0.4)
	key(KEY_2,true)
	input._process(0.5)
	pad(JOY_BUTTON_Y,false)
	require(completed_pours == 2 and is_equal_approx(can.liters,8.5),"Pad release keeps partial radial transfer")
	context.actions = trip.item_options("pour")
	key(KEY_E,true)
	input._process(8.0)
	key(KEY_E,false)
	require(completed_pours == 3 and is_equal_approx(can.liters,2.0) and trip.fuel == 100,"Stop at tank capacity")

func block(parent: Node3D, at: Vector3, dimensions: Vector3, kind: String = "") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.collision_layer = 2
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dimensions
	collider.shape = box
	body.add_child(collider)
	if kind != "": Station.Target.attach(body,kind)
	parent.add_child(body)
	return body

func cone_check() -> void:
	var vehicle := preload("res://scripts/vehicle/vehicle.gd").new()
	root.add_child(vehicle)
	var journey := preload("res://scripts/journey/journey.gd").new()
	journey.new_game(false)
	var scene := Node3D.new()
	root.add_child(scene)
	var origin := Vector3(20,2,20)
	var near := block(scene,origin+Vector3(0.4,0,-1.7),Vector3.ONE*0.18,"npc")
	var far := block(scene,origin+Vector3(-0.55,0,-2.5),Vector3.ONE*0.18,"fire")
	await physics_frame
	await physics_frame
	vehicle._camera.global_position = origin
	vehicle._camera.look_at(origin+Vector3.FORWARD)
	require(Station.select(vehicle,journey)==near.get_node("InteractionTarget"),"Fallback chooses nearest in cone")
	vehicle._camera.look_at(far.global_position)
	require(Station.select(vehicle,journey)==far.get_node("InteractionTarget"),"Exact ray beats nearer candidate")
	vehicle._camera.look_at(origin+Vector3.FORWARD)
	block(scene,origin+Vector3(0.2,0,-0.87),Vector3(0.23,1,0.16))
	await physics_frame
	await physics_frame
	vehicle._camera.global_position = origin
	vehicle._camera.look_at(origin+Vector3.FORWARD)
	require(Station.select(vehicle,journey)==far.get_node("InteractionTarget"),"Wall blocks cone candidate")
	scene.free()
	vehicle.free()
