extends Node
## A shared pot at an actual station. Stage timers and scores run on the host.
## A passenger sends button transitions, never a duration or a score.

const Kitchen := preload("res://scripts/items/kitchen.gd")
const Motion := preload("res://scripts/items/cooking_motion.gd")
const CookingPanel := preload("res://scripts/ui/cooking_panel.gd")
const Bindings := preload("res://scripts/ui/bindings.gd")
const KINDS := ["fire","stove","supplies","workbench"]
const OLD_STEPS := ["start","chop","load","heat","stir","serve","insulate"]
const PAGE := "trail_kitchen"

var game
var station := ""
var target: Node3D
var panel: CookingPanel
var _serial := 0
var _received := {}
var _job := {}
var _revision := -1

func setup(owner_game: Node) -> void:
	game = owner_game

func reset() -> void:
	_serial = 0
	_received.clear()
	_job.clear()
	target = null
	panel = null

func release(peer: int) -> void:
	_received.erase(peer)
	if _job.get("peer",0) == peer: _job.clear()

func extend_actions(kind: String, actions: Array) -> void:
	if kind not in KINDS: return
	var bag = game.journey.inventory
	for i in range(actions.size()-1,-1,-1):
		var id: String = actions[i].id
		if id=="tea" or (id.begins_with("kit/") and id.get_slice("/",1) in OLD_STEPS):
			actions.remove_at(i)
	if bag.carrying_fuel(): return
	var entry: Dictionary = game.descriptor("trail/cook","Готовить" if bag.cooking.is_empty() else "Продолжить готовку","♨")
	if kind in ["fire","stove"]: actions.append(entry)
	else: actions.insert(mini(actions.size(),1),entry)

func _station_for(node: Node3D) -> String:
	var kind: String = node.kind
	if kind == "stove": return "stove" if game.car.is_ancestor_of(node) else "oven"
	return "table" if kind in ["supplies","workbench"] else kind

# A station is an InteractionTarget on a solid body in the campsite. The
# host resolves other bodies itself, never from a passenger's coordinates.
func nearby(node: Node3D) -> Dictionary:
	var found := {}
	if not is_instance_valid(node) or not node.is_inside_tree(): return found
	var site := node.get_parent().get_parent()
	if not site or (site!=game.world.camp and not site.is_in_group("roadward_stop_sites")): return found
	for body in site.get_children():
		var other = body.get_node_or_null("InteractionTarget")
		if not other or other==node or other.kind not in KINDS: continue
		if body.is_queued_for_deletion() or not other.is_visible_in_tree(): continue
		var point: Vector3 = other.global_position
		var distance := point.distance_to(node.global_position)
		if distance>Kitchen.MAX_TRANSFER: continue
		var place := _station_for(other)
		if not found.has(place) or distance<node.global_position.distance_to(found[place]):
			found[place] = point
	return found

func _hand_off(peer: int) -> String:
	return Kitchen.guidance(game.journey,game.peer_position(peer))

func open(node: Node3D) -> void:
	if not is_instance_valid(node) or node.kind not in KINDS: return
	var bag = game.journey.inventory
	station = _station_for(node)
	var legacy := Kitchen.legacy_station(game.journey,station)
	if not legacy and not bag.cooking.is_empty() and not Kitchen.at_station(bag.cooking,station,node.global_position):
		if bag.cooking.has("places"):
			game.message(_hand_off(multiplayer.get_unique_id() if game.passenger else 1))
		else: game.message("Блюдо осталось в другом месте. Вернитесь к нему или освободите посуду в «Крафте».")
		return
	target = node
	_revision = bag.revision
	game.message("")
	game.show_page(PAGE)
	panel = CookingPanel.new()
	game.body.add_child(panel)
	game.body.move_child(panel,0)
	panel.setup(self)
	game.refresh()
	if legacy: _send("resume")

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		if is_instance_valid(panel) and panel.motion:
			_send("cancel")
			panel.motion = null
			panel.notice = tr("Этап прерван. Можно повторить.")
			panel.queue_redraw()

func close() -> void:
	if game.page != PAGE: return
	if is_instance_valid(panel) and panel.motion: _send("cancel")
	panel = null
	target = null
	game.show_page("")
	game.refresh()

func handle(event: InputEvent) -> bool:
	if game.page != PAGE or not is_instance_valid(panel): return false
	if event.is_pressed() and (Bindings.matches(event,"rw_menu") or Bindings.matches(event,"rw_field") or event.is_action("ui_cancel")):
		close()
		return true
	if Bindings.matches(event,"rw_use"):
		if not event.is_echo(): press(event.is_pressed())
		return true
	if event.is_pressed():
		if event.is_action("ui_up") or event.is_action("ui_left"):
			panel.move_cursor(-1)
			return true
		if event.is_action("ui_down") or event.is_action("ui_right"):
			panel.move_cursor(1)
			return true
	return false

func press(down: bool) -> void:
	if not is_instance_valid(panel): return
	if panel.motion:
		_send("down" if down else "up")
		if game.passenger and panel.motion: panel.motion.edge(down)
		return
	if not down: return
	panel.notice = ""
	if panel.options:
		_send("recipe",panel.options[panel.selected])
	elif not game.journey.inventory.cooking.is_empty():
		var step := Kitchen.current_step(game.journey)
		if step.is_empty(): return
		if game.passenger: panel.motion = Motion.new(step,game.active_cooking)
		_send("step","thermos" if panel.insulated else "")

func _send(command: String, value := "") -> void:
	if not is_instance_valid(target): return
	if command=="recipe": game.playtest.record("cook",game.journey.current_stop_id)
	_serial += 1
	var revision: int = game.journey.inventory.revision
	if game.passenger:
		request.rpc_id(1,command,value,target.global_position,station,game.active_cooking,revision,_serial)
	else:
		_receive(1,command,value,target,game.active_cooking,revision)

@rpc("any_peer","call_remote","reliable",1)
func request(command: String, value: String, point: Vector3, origin: String, active: bool, revision: int, serial: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not game.host_active or not game.playing or not game.peer_keys.has(peer): return
	if revision < 0 or serial <= _received.get(peer,0) or not point.is_finite(): return
	if command.length() > 10 or value.length() > 64 or origin not in Kitchen.STATIONS: return
	_received[peer] = serial
	if command in ["down","up","cancel"]:
		if _job.get("peer",0) == peer and _job.revision == revision:
			_receive(peer,command,value,_job.target,active,revision)
		return
	if not game.peer_walking(peer) or game.peer_position(peer).distance_to(point)>4.4:
		# The client already drew a predicted gesture. Release it so the
		# player can approach again after a delayed movement snapshot.
		_reply(peer,tr("Подойдите ближе к месту готовки."))
		return
	for node in get_tree().get_nodes_in_group("roadward_interactable"):
		if node.kind not in KINDS or not game.is_ancestor_of(node) or _station_for(node) != origin: continue
		if node.global_position.distance_squared_to(point) > 0.2*0.2: continue
		_receive(peer,command,value,node,active,revision)
		return
	_reply(peer,tr("Станция недоступна."))

func _reachable(peer: int, node: Node3D) -> bool:
	if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_visible_in_tree(): return false
	if not game.peer_walking(peer) or absf(game.car.speed)>0.5: return false
	var eye: Vector3 = game.peer_position(peer) + Vector3.UP*1.52
	if eye.distance_to(node.global_position) > 3.9: return false
	var ray := PhysicsRayQueryParameters3D.create(eye,node.global_position,6)
	var hit := node.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.collider == node.get_parent() or hit.position.distance_to(node.global_position) < 0.65

func _receive(peer: int, command: String, value: String, node: Node3D, active: bool, revision: int) -> void:
	if command in ["up","down","cancel"]:
		if _job.get("peer",0) != peer: return
		if command == "cancel":
			_job.clear()
			return
		_job.motion.edge(command == "down")
		return
	if command not in ["recipe","resume","step"]: return
	if not _job.is_empty():
		_reply(peer,tr("Сейчас готовит спутник."))
		return
	var bag = game.journey.inventory
	if revision != bag.revision or not _reachable(peer,node):
		_reply(peer,tr("Проверьте запасы и расстояние до плиты."))
		return
	var place := _station_for(node)
	if command=="step" and not Kitchen.at_station(bag.cooking,place,node.global_position):
		_reply(peer,_hand_off(peer) if bag.cooking.has("places") else tr("Блюдо осталось в другом месте."))
		return
	var action := _personal.bind(command,value,place,node)
	var accepted: bool = action.call() if peer == 1 else bag.with_passenger(game.peer_keys[peer],action)
	if not accepted:
		_reply(peer,tr("Не хватает продуктов или посуды."))
		return
	if command in ["recipe","resume"]:
		game.publish_state()
		_reply(peer,"")
		return
	var step := Kitchen.current_step(game.journey)
	var timer := Motion.new(step,active)
	_job = {"peer":peer,"motion":timer,"revision":revision,"target":node,"thermos":value=="thermos"}
	if peer == 1:
		panel.motion = timer
		game.car.show_driver_action(step.gesture)
	else:
		_started.rpc_id(peer,step.action)
	game.audio.action("kit/"+str(step.action),node.global_position)

func _personal(command: String, value: String, place: String, node: Node3D) -> bool:
	var bag = game.journey.inventory
	if bag.carrying_fuel(): return false
	if command == "recipe": return Kitchen.begin_stages(game.journey,place,node.global_position,value,nearby(node))
	if command == "resume": return Kitchen.resume_legacy(game.journey,place,node.global_position)
	return command=="step"

@rpc("authority","call_remote","reliable",1)
func _started(action: String) -> void:
	if game.passenger and is_instance_valid(target):
		game.audio.action("kit/"+action,target.global_position)

func _reply(peer: int, text: String, finished := false) -> void:
	if peer == 1: _feedback(text,finished)
	else: _feedback.rpc_id(peer,text,finished)

@rpc("authority","call_remote","reliable",1)
func _feedback(text: String, finished: bool) -> void:
	if game.page == PAGE and is_instance_valid(panel):
		panel.motion = null
		if not finished:
			panel.notice = text
			panel.refresh()
			return
		close()
	if text:
		game.message(text)
		game.refresh()

func _process(dt: float) -> void:
	if not game or game.page != PAGE or not is_instance_valid(panel): return
	if not is_instance_valid(target) or not game.playing:
		close()
		return
	if _revision != game.journey.inventory.revision:
		_revision = game.journey.inventory.revision
		var state: Dictionary = game.journey.inventory.cooking
		if state.has("places") and not Kitchen.at_station(state,station,target.global_position):
			_feedback(_hand_off(multiplayer.get_unique_id() if game.passenger else 1),true)
			return
		panel.refresh()
	if panel.motion:
		if game.passenger: panel.motion.advance(dt)
		panel.queue_redraw()

func _physics_process(dt: float) -> void:
	if _job.is_empty(): return
	if not game.playing or game.passenger:
		_job.clear()
		return
	var peer: int = _job.peer
	var timer: Motion = _job.motion
	timer.advance(dt)
	if not timer.finished(): return
	var job := _job
	_job = {}
	var bag = game.journey.inventory
	if peer != 1 and not game.peer_keys.has(peer): return
	if timer.interrupted or bag.revision != job.revision or not _reachable(peer,job.target):
		_reply(peer,tr("Этап прерван. Можно повторить."))
		return
	var place := _station_for(job.target)
	if not Kitchen.at_station(bag.cooking,place,job.target.global_position):
		_reply(peer,tr("Этап прерван. Можно повторить."))
		return
	var action := Kitchen.finish_stage.bind(game.journey,timer.rating(),job.thermos,place,job.target.global_position)
	var note: String = action.call() if peer == 1 else bag.with_passenger(game.peer_keys[peer],action)
	var finished: bool = bag.cooking.is_empty()
	game.publish_state()
	if not finished and bag.revision != job.revision:
		if Kitchen.current_step(game.journey).station!=place:
			_reply(peer,_hand_off(peer),true)
			return
		note = ""
	_reply(peer,note,finished)
