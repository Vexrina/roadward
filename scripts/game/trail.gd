extends Node3D
## Local presentation and host-authoritative actions for personal equipment.

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Stack := preload("res://scripts/items/item_stack.gd")
const Hand := preload("res://scripts/items/hand_action.gd")
const Service := preload("res://scripts/items/vehicle_service.gd")
const SiphonView := preload("res://scripts/driver/siphon_view.gd")
const Bindings := preload("res://scripts/ui/bindings.gd")
const Belt := preload("res://scripts/ui/quick_belt.gd")
var game
var belt := Belt.new()
var kitchen := preload("res://scripts/game/cooking_session.gd").new()
var companion := preload("res://scripts/game/companion.gd").new()
var _pending := {}
var _serial := 0
var _received := {}
var _trigger := false
var _show_for := 0.0
var _prompt := ""
var _refresh_in := 0.0
var _using := {}
var _model: Node3D
var _model_pose := Transform3D.IDENTITY
var _liquid: MeshInstance3D
var _bottle: MeshInstance3D
var _cap: MeshInstance3D
var _neck: MeshInstance3D
var _glass_original: Material
var _serving: MeshInstance3D
var _toppings: Array[Node3D] = []
var _portion_size := Vector3.ONE
var _grip: Node3D
var _hidden_props: Array[Node3D] = []

func setup(owner_game: Node) -> void:
	game = owner_game
	name = "Trail"
	kitchen.name = "Cooking"
	add_child(kitchen)
	kitchen.setup(game)
	companion.name = "Companion"
	add_child(companion)
	companion.setup(game)
	game.hud.add_child(belt)

func _local() -> int:
	return multiplayer.get_unique_id() if game.passenger else 1

func held(peer: int) -> String:
	if peer != _local() and (game.passenger or not game.peer_keys.has(peer)): return ""
	var key: String = "" if peer == _local() else game.peer_keys[peer]
	var item: Stack = game.journey.inventory.in_hand(key)
	return item.id if item else ""

func transfer(from_peer: int, to_peer: int) -> String:
	if game.passenger or from_peer == to_peer or _pending.has(from_peer): return ""
	for peer in [from_peer,to_peer]:
		if peer != 1 and not game.peer_keys.has(peer): return ""
		if not game.peer_position(peer).is_finite(): return ""
	if game.peer_position(from_peer).distance_to(game.peer_position(to_peer)) > 3.5: return ""
	if held(from_peer).is_empty(): return tr("Сначала возьмите предмет в руки.")
	var moved: Stack = game.journey.inventory.transfer_hand(game.peer_keys.get(from_peer,""), game.peer_keys.get(to_peer,""))
	if not moved: return tr("У спутника заняты руки.")
	_note(to_peer, tr("Получено · ") + Catalog.label(moved.id))
	return tr("Передано · ") + Catalog.label(moved.id)

func reset() -> void:
	kitchen.reset()
	companion.reset()
	for actor in [game.car.driver]+game.car.passengers.riders.values():
		if actor and actor.has_node("SiphonView"): actor.get_node("SiphonView").free()
	_pending.clear()
	_received.clear()
	_serial = 0
	_trigger = false
	_show_for = 2.8
	_refresh_in = 0.0
	_end_gesture()

func extend_actions(kind: String, actions: Array) -> void:
	kitchen.extend_actions(kind,actions)
	companion.extend_actions(kind,actions)
	if kind in ["board","workbench","cargo_toolbox","dashboard","fishing"]:
		for i in range(actions.size()-1,-1,-1):
			if actions[i].id in ["kit/wash","service","cast_fishing","feed"]: actions.remove_at(i)

func release(peer: int) -> void:
	kitchen.release(peer)
	companion.release(peer)
	_pending.erase(peer)
	_received.erase(peer)

func _note(peer: int, note: String) -> void:
	if note.is_empty(): return
	if peer == 1: game.message(note)
	else: game.action_feedback.rpc_id(peer,note)

func _send(command: String, value: int) -> void:
	_serial += 1
	var revision: int = game.journey.inventory.revision
	var aim: Vector3 = -game.car._camera.global_basis.z.normalized()
	if game.passenger:
		request.rpc_id(1,command,value,revision,_serial,aim)
	else:
		_receive(1,command,value,aim)

@rpc("any_peer","call_remote","reliable",1)
func request(command: String, value: int, revision: int, serial: int, direction: Vector3) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not game.host_active or not game.playing or not game.peer_keys.has(peer): return
	if command.length() > 24 or (command not in ["slot","use","salvage"] and not command.begins_with("pet/")): return
	if serial <= _received.get(peer,0) or revision < 0: return
	if not direction.is_finite() or not direction.is_normalized(): return
	_received[peer] = serial
	if revision != game.journey.inventory.revision:
		_note(peer,tr("Содержимое рюкзака изменилось. Повторите действие."))
		return
	_receive(peer,command,value,direction)

func _receive(peer: int, command: String, value: int, direction: Vector3) -> void:
	if _pending.has(peer) or not game.peer_position(peer).is_finite(): return
	if game.crew.get(peer,{}).has("fireside") or (peer==1 and game.car.by_fire()): return
	var operation := _personal.bind(peer,command,value,direction)
	var result: Dictionary
	if peer == 1: result = operation.call()
	else: result = game.journey.inventory.with_passenger(game.peer_keys[peer],operation)
	if result.has("note"): _note(peer,result.note)
	if result.get("changed",false):
		if command.begins_with("pet/"):
			game.publish_state()
			return
		game.refresh()
		if game.host_active: game.send_details()
		if peer == 1: game.audio.action("trail/item",game.car._camera.global_position)
		return
	if not result.has("seconds"): return
	result.direction = direction
	result.remaining = result.seconds
	result.revision = game.journey.inventory.revision
	_pending[peer] = result
	var tool: String = result.verb if result.gesture=="wheel" else ""
	if peer == 1:
		game.car.show_driver_action(result.gesture,"kit/%s/%d" % [result.verb,result.get("wheel",-1)])
		if not game.car.driver.active_action.is_empty(): game.car.driver.action_duration = result.seconds
		if game.host_active and not tool.is_empty():
			result.driver_serial = game.car.driver.action_serial
			_driver_tool.rpc(result.driver_serial,tool)
		_gesture(value,result.verb,result.seconds)
	else:
		_rider_gesture.rpc(peer,result.gesture,result.get("wheel",-1),result.seconds,tool)
		_gesture.rpc_id(peer,value,result.verb,result.seconds)
		game.audio.action("trail/"+result.verb,game.peer_position(peer))
	if result.verb=="siphon":
		if game.host_active: _siphon_view.rpc(peer,result.tap,result.can_id,result.seconds)
		else: _siphon_view(peer,result.tap,result.can_id,result.seconds)

func _personal(peer: int, command: String, value: int, direction: Vector3) -> Dictionary:
	var bag = game.journey.inventory
	if command.begins_with("pet/"): return companion.perform(peer,command.trim_prefix("pet/"),direction)
	match command:
		"slot":
			if value < 0 or value >= Stack.BELT_SIZE: return {}
			if not bag.belt_slots()[value]: return {"note":tr("Свободный слот. Перетащите вещь на пояс в рюкзаке.")}
			if not bag.select_slot(value): return {"note":tr("Сначала освободите руку.")}
			return {"changed":true}
		"use","salvage":
			var item: Stack = bag.in_hand()
			if not item or item.uid != value: return {}
			var offer := Hand.dismantle(game.journey,item) if command=="salvage" else Hand.plan(game,item,game.peer_position(peer),direction,game.peer_walking(peer))
			if offer.is_empty(): return {}
			if offer.verb.is_empty(): return {"note":offer.label}
			if offer.verb=="siphon":
				for other: Dictionary in _pending.values():
					if other.get("site","")==offer.site:
						return {"note":tr("У лючка уже работает спутник.")}
			offer.uid = value
			return offer
	return {}

func _finish(peer: int, task: Dictionary) -> String:
	var bag = game.journey.inventory
	var item: Stack = bag.in_hand()
	if not item or item.uid != task.uid: return ""
	var origin: Vector3 = game.peer_position(peer)
	var offer := Hand.dismantle(game.journey,item) if task.verb=="salvage" else Hand.plan(game,item,origin,task.direction,game.peer_walking(peer))
	if offer.get("verb","") != task.verb: return ""
	if offer.get("wheel",-1) != task.get("wheel",-1) or offer.get("site","") != task.get("site",""): return ""
	if task.verb=="siphon":
		for field in ["can","hose","amount"]:
			if offer[field]!=task[field]: return ""
	return Hand.apply(game,item,task.verb,origin,offer)

func _physics_process(dt: float) -> void:
	if not game or not game.playing or game.passenger: return
	for peer: int in _pending.keys():
		var task: Dictionary = _pending[peer]
		task.remaining -= dt
		var interrupted := false
		if task.verb=="siphon" and task.remaining>0:
			interrupted = not game.peer_walking(peer) or task.revision!=game.journey.inventory.revision
			if not interrupted:
				var feet: Vector3 = game.peer_position(peer)
				var van := Hand.Siphon.target(game.car,feet,task.direction)
				interrupted = not van or van.get_meta("stop_id","")!=task.site or task.tap.distance_to(feet+Vector3.UP)>Hand.Siphon.REACH
		if task.gesture=="wheel" and task.remaining>0:
			# Put the tool away as soon as the player boards, drops the item,
			# or walks out of reach, without waiting for the end of the clip.
			interrupted = not game.peer_walking(peer) or task.revision!=game.journey.inventory.revision
			if not interrupted:
				var eye: Vector3 = game.peer_position(peer)+Vector3.UP*1.5
				interrupted = not eye.is_finite() or Service._wheel(game.car,eye,task.direction)!=task.wheel
		if task.remaining > 0.0 and not interrupted: continue
		_pending.erase(peer)
		if task.verb=="siphon":
			if game.host_active: _siphon_view.rpc(peer,Vector3.ZERO,"",0.0)
			else: _siphon_view(peer,Vector3.ZERO,"",0.0)
		if task.gesture=="wheel":
			if game.host_active: _stop_wheel.rpc(peer,task.get("driver_serial",-1))
			else: _stop_wheel(peer,-1)
		if peer != 1 and not game.peer_keys.has(peer): continue
		var note := ""
		if not interrupted and task.revision == game.journey.inventory.revision:
			if peer == 1: note = _finish(peer,task)
			else: note = game.journey.inventory.with_passenger(game.peer_keys[peer],_finish.bind(peer,task))
		if note.is_empty():
			_note(peer,tr("Действие прервано. Проверьте предмет и расстояние."))
			continue
		_note(peer,note)
		if peer==1 and task.verb=="wash": game.playtest.record("wash",game.journey.current_stop_id)
		game.publish_state()

@rpc("authority","call_local","reliable",1)
func _siphon_view(peer: int, tap: Vector3, can_id: String, seconds: float) -> void:
	var actor = game.car.driver if peer==1 else game.car.passengers.riders.get(game.crew.get(peer,{}).get("seat",-1))
	if not actor: return
	if actor.has_node("SiphonView"): actor.get_node("SiphonView").free()
	if seconds<=0:
		if actor.active_action=="siphon": actor.active_action = ""
		if peer==_local() and _using.get("verb","")=="siphon": _end_gesture()
		return
	var def := Catalog.definition(can_id)
	if not game.playing or not def or "can" not in def.tags or not tap.is_finite(): return
	SiphonView.new().setup(actor,tap,can_id,seconds)
	if peer==_local(): _hide_siphon_copies()
	elif game.passenger: game.audio.action("trail/siphon",tap)

func _hide_siphon_copies() -> void:
	for stack: Stack in game.journey.inventory.stacks:
		if stack.place!="hand" or (stack.id!="hose" and not stack.canister()): continue
		var model: Node3D = game.car._cargo._models.get(stack)
		if model and model.visible:
			model.hide()
			_hidden_props.append(model)

# The driver's pose already travels in motion snapshots. Announce only the
# chosen tool once per repair. A held stack UID goes to its owner only.
@rpc("authority","call_remote","reliable",1)
func _driver_tool(serial: int, verb: String) -> void:
	if game.playing and game.passenger and Service.WHEEL_TOOLS.find_key(verb):
		game.car.driver.remote_wheel_tool(serial,verb)

@rpc("authority","call_local","reliable",1)
func _stop_wheel(peer: int, serial: int) -> void:
	var actor = game.car.driver if peer==1 else game.car.passengers.riders.get(game.crew.get(peer,{}).get("seat",-1))
	if actor: actor.stop_wheel(serial if game.passenger and peer==1 else -1)
	if peer==_local() and Service.WHEEL_TOOLS.find_key(_using.get("verb","")):
		_end_gesture()

@rpc("authority","call_local","reliable",1)
func _rider_gesture(peer: int, gesture: String, wheel: int, duration: float, tool: String) -> void:
	if not game.playing or not game.crew.has(peer): return
	var actor = game.car.passengers.riders.get(game.crew[peer].seat)
	if not actor or not actor.ACTIONS.has(gesture): return
	actor.play_action(gesture)
	actor.action_duration = duration
	if gesture=="wheel" and wheel in range(4):
		actor.service_wheel = wheel
		actor.wheel_tool.equip(actor,tool)

@rpc("authority","call_remote","reliable",1)
func _gesture(uid: int, verb: String, duration: float) -> void:
	if verb=="wash": game.playtest.record("wash_try",game.journey.current_stop_id)
	elif verb in ["make_part","salvage"]: game.playtest.record("craft",game.journey.current_stop_id)
	_end_gesture()
	_using = {"verb":verb,"elapsed":0.0,"duration":duration,"uid":uid}
	if verb=="siphon" and game.feedback==tr("Действие прервано. Проверьте предмет и расстояние."):
		game.feedback = ""
	_show_for = duration + 1.0
	game.audio.action("trail/"+verb,game.car._camera.global_position)
	var stack: Stack = game.journey.inventory.find(uid)
	if not stack: return
	_model = game.car._cargo._models.get(stack)
	if not is_instance_valid(_model): return
	_model_pose = _model.transform
	if verb == "drink" and stack.id == "water": _show_water()
	if stack.id in ["muesli","trail_mix"]:
		_serving = _model.get_child(2) as MeshInstance3D
		for piece in _model.get_children().slice(3):
			if piece is MeshInstance3D and piece.visible: _toppings.append(piece)
	elif "dish" in stack.def.tags and "board" not in stack.def.tags and _model.get_child_count() >= 2:
		_serving = _model.get_child(1) as MeshInstance3D
	if _serving: _portion_size = _serving.scale
	# Replace the generic prop only on the avatar whose hands we control.
	var driver = game.car.local_actor()
	if driver and game.car.on_foot:
		match verb:
			"drink": _grip = driver.tools.mug if driver.active_action in ["tea","coffee"] else driver.bottle
			"eat": _grip = driver.bowl
			"wash": _grip = driver.tools.sponge
			"service": _grip = driver.bottle
			"salvage","make_part","clear_tree": _grip = driver.tools.wrench
			"inflate","patch","spare":
				# Use the same physical grip as the other players see, instead
				# of displaying a second copy attached to the local camera.
				_hide_wheel_copy()
		if _grip:
			for child: Node3D in _grip.get_children():
				if not child.visible: continue
				_hidden_props.append(child)
				child.hide()

func _hide_wheel_copy() -> void:
	# A fresh inventory snapshot can replace the original stack and mesh.
	var item: Stack = game.journey.inventory.in_hand()
	if not item or item.uid!=_using.uid: return
	var current: Node3D = game.car._cargo._models.get(item)
	if current and current.visible:
		_hidden_props.append(current)
		current.hide()

func _show_water() -> void:
	# Loot meshes and materials are shared. Tint only the bottle being held.
	_bottle = _model.get_child(0) as MeshInstance3D
	if not _bottle: return
	_cap = _model.get_child(1) as MeshInstance3D
	if _cap: _cap.hide()
	_glass_original = _bottle.material_override
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(.71,.91,.98,.31)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bottle.material_override = glass
	if _cap:
		_neck = MeshInstance3D.new()
		_neck.mesh = _cap.mesh
		_neck.material_override = glass
		_model.add_child(_neck)
		_neck.transform = _cap.transform
		_neck.scale *= Vector3(.82,1,.82)
	_liquid = MeshInstance3D.new()
	_liquid.mesh = _bottle.mesh
	_liquid.material_override = _glass_original
	_bottle.add_child(_liquid)
	_liquid.scale = Vector3(.94,.94,.94)

func _end_gesture() -> void:
	for part in _hidden_props:
		if is_instance_valid(part): part.show()
	_hidden_props.clear()
	_grip = null
	if is_instance_valid(_serving): _serving.scale = _portion_size
	for piece in _toppings:
		if is_instance_valid(piece): piece.show()
	_toppings.clear()
	_serving = null
	if is_instance_valid(_liquid): _liquid.free()
	if is_instance_valid(_neck): _neck.free()
	_neck = null
	if is_instance_valid(_bottle): _bottle.material_override = _glass_original
	if is_instance_valid(_cap): _cap.show()
	_cap = null
	_bottle = null
	_liquid = null
	_glass_original = null
	if is_instance_valid(_model) and _model.get_parent()==game.car._cargo.held: _model.transform = _model_pose
	_model = null
	_using.clear()

func _animate(dt: float) -> float:
	if _using.is_empty(): return -1.0
	_using.elapsed += dt
	var t := minf(1.0,_using.elapsed / _using.duration)
	if _using.verb=="siphon":
		var actor = game.car.local_actor()
		if actor and actor.has_node("SiphonView"):
			_hide_siphon_copies()
			return t
		_end_gesture()
		return -1.0
	if _using.verb in ["inflate","patch","spare"]:
		var actor = game.car.local_actor()
		if actor and not actor.wheel_tool.item.is_empty():
			_hide_wheel_copy()
			return t
		_end_gesture()
		return -1.0
	if t >= 1.0:
		_end_gesture()
		return -1.0
	if is_instance_valid(_model) and _model.get_parent()==game.car._cargo.held:
		var pose := _model_pose
		var lift := sin(PI*t)
		match _using.verb:
			"eat","drink":
				pose.origin += Vector3(-signf(pose.origin.x)*0.20,0.22,0.13) * lift
				var eat: bool = _using.verb == "eat"
				pose.basis = pose.basis.rotated(Vector3.RIGHT,1.18*lift if not eat else 0.3*lift)
				if is_instance_valid(_serving):
					var portion := 1.0 - .99*smoothstep(.16,.88,t)
					_serving.scale = _portion_size*Vector3(portion,1,portion)
					for piece in _toppings:
						piece.visible = piece.position.length_squared() < .041*.041 + .09*.09*portion*portion
				elif eat:
					var eaten := floorf(t*4.0)*.20
					pose.basis = pose.basis.scaled_local(Vector3(1-eaten,1-eaten*.23,1-eaten*.23))
				elif is_instance_valid(_liquid):
					var level := .94 - .93*smoothstep(.15,.83,t)
					_liquid.scale.y = level
					# The remaining water shifts toward the raised bottle's mouth.
					_liquid.position.y = lerpf(-.47+level*.5,.47-level*.5,smoothstep(.35,.91,lift))
			"wash","service","salvage","make_part","clear_tree":
				pose.origin += Vector3(0.13*sin(t*4*TAU),0.09*cos(t*4*TAU)+0.13,-0.23)*lift
			"fish","cast": pose.basis = pose.basis.rotated(Vector3.RIGHT,1.2*sin(t*TAU)*lift)
			"record","exchange","spares": pose.origin += Vector3(-0.15,0.08,-0.15)*lift
		if is_instance_valid(_grip) and _grip.visible:
			var hand: Transform3D = _model.get_parent().global_transform.affine_inverse() * _grip.global_transform
			# The inventory items are larger than the generic hand props.
			# Keep the bottle neck and the bowl rim clear of the fingers.
			var factor := .81
			if _using.verb=="drink":
				hand.origin += Vector3(-.052,.083,-.068)
				hand.basis = hand.basis.rotated(Vector3.UP,-.48*lift)
			if _using.verb=="eat":
				hand.origin += Vector3(.028,.100,-.058)
				factor = .71
			hand.basis = hand.basis.orthonormalized().scaled_local(pose.basis.get_scale()*factor)
			pose = pose.interpolate_with(hand, smoothstep(.0,.13,t)*(1.0-smoothstep(.82,1.0,t)))
		_model.transform = pose
	return t

func _process(dt: float) -> void:
	if not game: return
	var progress := _animate(dt)
	_show_for -= dt
	var shown: bool = game.playing and game.page == "" and not game.interaction.is_menu_open() and (game.car.on_foot or _show_for > 0.0)
	if belt.visible != shown:
		belt.visible = shown
		game.hint.offset_top = -184 if shown else -88
		game.hint.offset_bottom = -108 if shown else -12
	if not shown: return
	var bag = game.journey.inventory
	_refresh_in -= dt
	if _refresh_in <= 0.0 or belt._revision != bag.revision:
		_refresh_in = 0.12
		var item: Stack = bag.in_hand()
		_prompt = ""
		if item:
			_prompt = Catalog.label(item.id)
			var offer := Hand.plan(game,item,game.peer_position(_local()),-game.car._camera.global_basis.z.normalized(),game.car.on_foot)
			if not offer.is_empty():
				_prompt += "   ·   " + (tr("ЛКМ / RT  ") if offer.verb else "") + offer.label
	if _using.get("verb","")=="siphon":
		var amount: float = _using.duration-.8
		belt.update_belt(bag,tr("Слив бензина · %.1f из %.1f л") % [clampf(_using.elapsed-.4,0,amount),amount],progress)
	else:
		belt.update_belt(bag,_prompt,progress)

func _cycle(delta: int) -> void:
	var bag = game.journey.inventory
	var slots: PackedInt32Array = bag.belt_slots()
	var current: Stack = bag.in_hand()
	var start := current.belt_slot if current else -1
	if start < 0 and delta < 0: start = 0
	for step in range(1,Stack.BELT_SIZE+1):
		var index := posmod(start+delta*step,Stack.BELT_SIZE)
		if slots[index]:
			if not current or index != current.belt_slot: _send("slot",index)
			return

func handle(event: InputEvent) -> bool:
	if kitchen.handle(event): return true
	if game.page != "" or game.interaction.is_holding() or not game.playing: return false
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		if key < KEY_1 or key >= KEY_1 + Stack.BELT_SIZE: return false
		for action in Bindings.DEFAULTS:
			if Bindings.matches(event,action): return false
		_show_for = 3.0
		_send("slot",key-KEY_1)
		return true
	var use := false
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			_show_for = 3.0
			_cycle(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			return true
		use = event.button_index == MOUSE_BUTTON_LEFT
	if event is InputEventJoypadButton and event.pressed and event.button_index in [JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_RIGHT]:
		_show_for = 3.0
		_cycle(1 if event.button_index == JOY_BUTTON_DPAD_RIGHT else -1)
		return true
	if event is InputEventJoypadMotion and event.axis == JOY_AXIS_TRIGGER_RIGHT:
		if event.axis_value < 0.25: _trigger = false
		if event.axis_value >= 0.6 and not _trigger:
			_trigger = true
			use = game.car.on_foot or game.passenger
	if use:
		var item: Stack = game.journey.inventory.in_hand()
		if not item: return false
		_send("use",item.uid)
		return true
	return false

func pet_context() -> Dictionary:
	return companion.context(_local())

func interact(context: Dictionary, id: String) -> void:
	if id == "trail/cook": kitchen.open(context.target)
	if id.begins_with("trail/pet/"): _send(id.trim_prefix("trail/"),0)
