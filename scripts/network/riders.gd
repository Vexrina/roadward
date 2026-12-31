extends Node

# Reliable commands are ordered independently of the lossy movement channel.
# The sender comes from the connection, never from a client-supplied player ID.
const Station := preload("res://scripts/station/interaction.gd")
const Rack := preload("res://scripts/station/media_rack.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const POUR_INTERVAL := .08
const POUR_TIMEOUT := .5
var game
var car
var walkers := {}
var replies := {}
var conversations := {}
var last_command := {}
var waiting := {}
var command_id := 0
var walk_tick := 0.0
var _pour := {} # Host, one filler shared by all players.
var _hold_id := 0 # Client, number of the reliable start command.
var _pulse_in := 0.0
var _hit_world: Node

func setup(owner_game) -> void:
	name = "Riders"
	game = owner_game
	car = game.car
	if is_instance_valid(_hit_world) and _hit_world.is_connected("wildlife_hit",_send_wildlife_hit):
		_hit_world.disconnect("wildlife_hit",_send_wildlife_hit)
	_hit_world = game.world
	if is_instance_valid(_hit_world) and _hit_world.has_signal("wildlife_hit"):
		_hit_world.connect("wildlife_hit",_send_wildlife_hit)

# Only send to peers with an initial world snapshot. Use its ordered channel,
# never the motion buffer, so resampling a pose cannot repeat an impact.
func _send_wildlife_hit(spawn: Vector3, point: Vector3, velocity: Vector3, strength: float) -> void:
	if not game.host_active or not game.playing or game.last_payload.is_empty(): return
	var connected := multiplayer.get_peers()
	for peer: int in game.last_payload:
		if peer in connected:
			wildlife_hit.rpc_id(peer,spawn,point,velocity,strength)

@rpc("authority","call_remote","reliable",1)
func wildlife_hit(spawn: Vector3, point: Vector3, velocity: Vector3, strength: float) -> void:
	if not game.passenger or not game.playing or game.awaiting_snapshot: return
	if not is_instance_valid(_hit_world) or _hit_world.is_queued_for_deletion(): return
	if not spawn.is_finite() or not point.is_finite() or not velocity.is_finite(): return
	if not is_finite(strength) or strength < 0.0 or strength > 1.0: return
	game.world.replay_wildlife_hit(spawn,point,velocity,strength)

func reset() -> void:
	car.driver.fireside = {}
	command_id = 0
	walk_tick = 0.0
	_pour.clear()
	_hold_id = 0
	last_command.clear()
	replies.clear()
	conversations.clear()
	walkers.clear()
	waiting.clear()
	car.passenger_brake = false

func release(peer: int) -> void:
	if _pour.get("peer") == peer: _finish_pour(true)
	last_command.erase(peer)
	conversations.erase(peer)
	walkers.erase(peer)
	waiting.erase(peer)
	car.passenger_brake = not waiting.is_empty()

func send(id: String, target := "car", point := Vector3.ZERO) -> void:
	if game.passenger:
		command_id += 1
		request.rpc_id(1,target,id,command_id,game.journey.inventory.revision,point)
	else:
		_apply(1,id)

@rpc("any_peer","call_remote","reliable",1)
func request(target: String, id: String, revision: int, inventory_revision: int, point: Vector3) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not game.host_active or not game.playing or not game.peer_keys.has(peer): return
	if revision <= int(last_command.get(peer,0)) or inventory_revision < 0: return
	if id.length() > 256 or target.length() > 256 or not point.is_finite(): return
	last_command[peer] = revision
	if target == "pour":
		if not id.begins_with("hold/kit/pour/"): return
		if inventory_revision != game.journey.inventory.revision:
			_note(peer,tr("Содержимое рюкзака изменилось. Повторите действие."))
			end_hold.rpc_id(peer,revision)
		elif not _begin_pour(peer,revision,id.trim_prefix("hold/"),point):
			end_hold.rpc_id(peer,revision)
		return
	if game.crew[peer].has("fireside") and id!="fireside/stand": return
	if target != "car":
		if walkers.has(peer) and inventory_revision == game.journey.inventory.revision:
			_world_request(peer,target,id,point)
		return
	if id.begins_with("transfer/") and inventory_revision != game.journey.inventory.revision: return
	_apply(peer,id)

func _note(peer: int, label: String) -> void:
	if peer == 1: game.message(label)
	else: game.action_feedback.rpc_id(peer,label)

# The radial menu reports the gesture, never litres or a client clock.
# The client keeps its local inventory read-only until the host sends a patch.
func transfer_fuel(seconds: float, action: String) -> float:
	if not game.passenger:
		if not _pour.is_empty():
			game.message(tr("У лючка уже работает спутник."))
			return 0.0
		return game.journey.pour_fuel(seconds,action.get_slice("/",2).to_int())
	if not _hold_id:
		_hold_id = command_id+1
		_pulse_in = POUR_INTERVAL
		send("hold/"+action,"pour",car.global_position)
	else:
		_pulse_in -= seconds
		if _pulse_in <= 0.0:
			_pulse_in = POUR_INTERVAL
			command_id += 1
			confirm_hold.rpc_id(1,_hold_id,command_id,false)
	return seconds

func release_hold() -> void:
	if not _hold_id: return
	command_id += 1
	confirm_hold.rpc_id(1,_hold_id,command_id,true)
	_hold_id = 0

@rpc("authority","call_remote","reliable",1)
func end_hold(serial: int) -> void:
	if game.passenger and serial == _hold_id:
		_hold_id = 0
		game.interaction.cancel()

func _pour_offer(action: String) -> Dictionary:
	# Rebuild the offer against the passenger's actual held can and fuel type.
	if not game.journey.field_actions("pour").has(action): return {}
	var bag = game.journey.inventory
	var can = bag.can_at("hand")
	# CargoView assigns the first visible hand to the right, even when a
	# belt tool in the other hand has priority for the primary-use button.
	for stack in bag.stacks:
		if stack.place=="hand": return {"can":can,"side":1 if stack==can else -1}
	return {}

func _begin_pour(peer: int, serial: int, action: String, point: Vector3) -> bool:
	if not walkers.has(peer) or game.crew[peer].has("fireside"): return false
	if not _pour.is_empty() or game.interaction._pouring:
		_note(peer,tr("У лючка уже работает спутник."))
		return false
	if not _find_target("pour",point,walkers[peer].point): return false
	var bag = game.journey.inventory
	var offer: Dictionary = bag.with_passenger(game.peer_keys[peer],_pour_offer.bind(action))
	if offer.is_empty(): return false
	_pour = {"peer":peer,"serial":serial,"point":point,"can":offer.can,"revision":bag.revision,
		"tick":Engine.get_physics_frames(),"litres":0.0}
	game.crew[peer].pour = {"id":offer.can.id,"side":offer.side}
	game.send_details()
	return true

func _pour_seconds() -> float:
	return float(Engine.get_physics_frames()-_pour.tick)/Engine.physics_ticks_per_second

func _pour_valid() -> bool:
	var peer: int = _pour.peer
	return (walkers.has(peer) and not game.crew[peer].has("fireside")
		and _pour.revision == game.journey.inventory.revision and _pour_seconds() <= POUR_TIMEOUT
		and game.journey.fuel < 100 and _find_target("pour",_pour.point,walkers[peer].point) != null)

# Only a fresh pulse for this player's current hold commits elapsed host
# ticks. A start followed by silence or a disconnect consumes nothing.
@rpc("any_peer","call_remote","reliable",1)
func confirm_hold(serial: int, sequence: int, released: bool) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not game.host_active or not game.playing or not game.peer_keys.has(peer): return
	if _pour.get("peer") != peer or _pour.serial != serial or sequence <= last_command[peer]: return
	last_command[peer] = sequence
	if not _pour_valid():
		_finish_pour()
		return
	var seconds := _pour_seconds()
	if seconds > 0:
		var bag = game.journey.inventory
		var amount: float = bag.with_passenger(game.peer_keys[peer],game.journey.pour_fuel.bind(seconds,_pour.can.uid))
		_pour.tick = Engine.get_physics_frames()
		_pour.litres += amount
		# Only our own transfer may advance the accepted revision.
		_pour.revision = bag.revision
		if amount < seconds or _pour.can.liters <= 0 or game.journey.fuel >= 100: released = true
	if released: _finish_pour()

func _finish_pour(disconnected := false) -> void:
	var peer: int = _pour.peer
	var changed: bool = _pour.litres > 0
	game.crew[peer].erase("pour")
	if not disconnected: end_hold.rpc_id(peer,_pour.serial)
	_pour.clear()
	if disconnected:
		# The peer is still in last_payload during release. Save without RPC.
		if changed and not game._save(true): game.message(tr("Не удалось сохранить поездку."))
	elif changed:
		game.audio.action("pour",car.global_position)
		cue.rpc_id(peer,"pour")
		game.publish_state()
	else:
		game.send_details()

# A seat is chosen by looking at a real bench. Only the host derives its pose,
# and the reliable roster carries it once, never with every movement packet.
func sit(peer: int, target) -> String:
	if not game.peer_walking(peer) or target.kind!="chair" or not target.get_parent().get_meta("fireside",false): return ""
	if target.stop_id!=game.journey.current_stop_id or target.global_position.distance_to(game.peer_position(peer))>2.65: return ""
	if game.journey.inventory.carrying_fuel(): return tr("Уберите канистру подальше от костра")
	var point: Vector3 = target.global_position+Vector3.UP*.26
	for member: Dictionary in game.crew.values():
		if member.has("fireside") and member.fireside.point.distance_to(point)<.6: return tr("Здесь уже сидят.")
	var pose := {"point":point,"yaw":target.global_rotation.y}
	if game.crew.has(peer): game.crew[peer].fireside = pose
	if peer==1:
		car.driver.fireside = pose
		_face_fire(pose)
	return tr("У костра тепло. Можно немного посидеть.")

func _face_fire(pose: Dictionary) -> void:
	car._look = Vector2(wrapf(pose.yaw-car.rotation.y,-PI,PI),-.39)

func _apply(peer: int, id: String) -> void:
	if id=="fireside/stand":
		if peer==1: car.driver.fireside = {}
		if game.crew.has(peer): game.crew[peer].erase("fireside")
		game.send_details()
		return
	var seat: int = game.peer_seat(peer)
	if seat < 0: return
	var walking: bool = game.peer_walking(peer)
	if id in ["exit","board"]:
		if peer == 1 or walking != (id == "board"): return
		if absf(car.speed) > .05:
			if walking:
				_note(peer,"Дождитесь остановки машины.")
			else:
				waiting[peer] = true
				car.passenger_brake = true
				_note(peer,"Тормозим для выхода…")
			return
		var feet: Vector3 = car.to_local(walkers[peer].point) if walking else car.seat_landing(seat)
		if not car.can_use_door(seat,feet):
			_note(peer,"Дверь заблокирована. Нужен свободный проход.")
			return
		car.animate_door(seat)
		var entry: Dictionary = game.crew[peer]
		entry.walking = not walking
		entry.transition = int(entry.get("transition",0))+1
		entry.landing = feet
		if walking:
			conversations.erase(peer)
			walkers.erase(peer)
		else:
			walkers[peer] = {"point":car.to_global(feet),"yaw":car.rotation.y+atan2(feet.x,feet.z),
				"crouch":false,"time":Time.get_ticks_msec(),"budget":.35}
		_note(peer,"")
	elif id.begins_with("seek/"):
		if walking or id.get_slice_count("/") != 5: return
		var state: Dictionary = car.vehicle_state.music
		var expected := "seek/%d/%d/%d/"%[Catalog.RECORDS.find(state.media_id),state.track,state.serial]
		if not id.begins_with(expected): return
		var offset := id.get_slice("/",4)
		if not offset.is_valid_int() or not car.seek_record(offset.to_int()): return
	elif id == "record/radio":
		if walking or not car.tune_radio(): return
		game.journey.music = ""
	elif id.begins_with("record/"):
		var media := id.get_slice("/",1)
		var song := id.get_slice("/",2)
		if walking or not Catalog.is_media(media) or not Catalog.valid_item(media) or not song.is_valid_int(): return
		var available: bool
		if peer == 1:
			available = Rack.collection(game.journey).has(media)
		else:
			available = game.journey.inventory.with_passenger(game.peer_keys[peer],func():
				return Rack.collection(game.journey).has(media))
		if not available: return
		var title: String = Catalog.RECORDS[media.get_slice("@",1).to_int()]
		if not car.play_record(title,song.to_int(),Catalog.base(media)): return
		game.journey.music = title
	elif id.begins_with("transfer/"):
		var recipient := id.get_slice("/",1).to_int()
		if game.peer_seat(recipient)<0 or recipient==peer: return
		if game.peer_position(peer).distance_to(game.peer_position(recipient))>3.5: return
		var result: String = game.trail.transfer(peer,recipient)
		if result.is_empty(): return
		_note(peer,result)
	elif id.begins_with("vehicle/"):
		var feet: Vector3 = car.to_local(game.peer_position(peer))
		if not car.perform_vehicle_action(id,seat,walking,feet): return
		game.journey.music = car.playback_state().title
	else: return
	if game.host_active:
		for recipient: int in game.peer_keys:
			if recipient != peer: cue.rpc_id(recipient,id)
	if peer != 1: game.audio.action(id,car.global_position)
	game.publish_state()

@rpc("authority","call_remote","reliable",1)
func cue(id: String) -> void:
	if game.passenger: game.audio.action(id,car.global_position)

func host_tick() -> void:
	if not _pour.is_empty() and not _pour_valid(): _finish_pour()
	if waiting.is_empty() or absf(car.speed) > .05: return
	var pending := waiting.keys()
	waiting.clear()
	car.passenger_brake = false
	for peer: int in pending: _apply(peer,"exit")

func local_tick(delta: float) -> void:
	if not car.on_foot: return
	walk_tick += delta
	if walk_tick < .05: return
	walk_tick = fmod(walk_tick,.05)
	var state: Dictionary = car.driver_state()
	var local := multiplayer.get_unique_id()
	if game.crew.has(local):
		walk.rpc_id(1,game.crew[local].get("transition",0),car.to_global(state.position),state.yaw,state.crouch)

@rpc("any_peer","call_remote","unreliable_ordered",2)
func walk(transition: int, point: Vector3, yaw: float, crouch: bool) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not game.host_active or not walkers.has(peer) or game.crew[peer].transition != transition: return
	if not point.is_finite() or not is_finite(yaw): return
	var state: Dictionary = walkers[peer]
	if game.crew[peer].has("fireside"): return
	var now := Time.get_ticks_msec()
	var step: Vector3 = point-state.point
	# Allow a small burst after lost updates, without accumulating a full sprint while idle.
	state.budget = minf(6.0,state.budget+(now-state.time)*.006)
	state.time = now
	var meters := Vector2(step.x,step.z).length()
	if meters > state.budget or absf(step.y)>2.0:
		correct.rpc_id(peer,transition,state.point)
		return
	var floor_y: float = game.world.ground_height(point.x,point.z)
	if absf(point.y-floor_y) > 1.25:
		correct.rpc_id(peer,transition,state.point)
		return
	if meters > .01:
		var ray := PhysicsRayQueryParameters3D.create(state.point+Vector3.UP*.88,point+Vector3.UP*.88,6)
		if not car.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			correct.rpc_id(peer,transition,state.point)
			return
	state.budget -= meters
	state.point = point
	state.yaw = wrapf(yaw,-PI,PI)
	state.crouch = crouch

@rpc("authority","call_remote","reliable",1)
func correct(transition: int, point: Vector3) -> void:
	if not game.passenger or not car.on_foot: return
	if game.crew.get(multiplayer.get_unique_id(),{}).get("transition") == transition:
		car._walk_pos = car.to_local(point)

func poses() -> Dictionary:
	var result := {}
	for peer: int in walkers:
		var state: Dictionary = walkers[peer]
		result[peer] = {"position":car.to_local(state.point),"yaw":state.yaw,"crouch":state.crouch,
			"transition":game.crew[peer].transition}
	return result

func sync(motion: Dictionary) -> void:
	var local := multiplayer.get_unique_id()
	for peer: int in game.crew:
		var entry: Dictionary = game.crew[peer]
		if not entry.get("walking",false): continue
		var state: Dictionary = motion.get(peer,{})
		if state.get("transition") == entry.get("transition"):
			entry.merge(state,true)
		elif not entry.has("position"): entry.position = entry.landing
	var already_sitting: bool = car.by_fire()
	car.passengers.sync(car,game.crew,local)
	if game.passenger and game.crew.has(local):
		var rider: Dictionary = game.crew[local]
		if rider.has("fireside") and not already_sitting: _face_fire(rider.fireside)
		if car.on_foot != rider.get("walking",false):
			car.set_passenger_foot(rider.walking,rider.landing)
			game.interaction.cancel()
			if game.page != "": game.show_page("")

func roster() -> Dictionary:
	# Dynamic poses are in the small unreliable packet, never resend outfits with each step.
	var copy: Dictionary = game.crew.duplicate(true)
	for entry: Dictionary in copy.values():
		for key in ["position","yaw","crouch"]: entry.erase(key)
	return copy

func _find_target(kind: String, point: Vector3, feet: Vector3):
	var eye := feet + Vector3.UP*1.55
	if kind != "pour" and point.distance_to(eye)>Station.REACH+.65: return null
	# These markers are created lazily by the local camera. The driver need not
	# have aimed at the same hatch or can for a passenger to interact with it.
	var child
	match kind:
		"open","close":
			if car.trunk_open != (kind == "close"): return null
			child = car.hatch
		"take": child = car.cargo_can
		"store": child = car.cargo_tray
		"pour": child = car
	if child:
		if absf(car.speed)>.05 or child.global_position.distance_to(point)>.4: return null
		if kind != "pour" and car.to_local(feet).z < 1.8: return null
		if kind in ["take","store"] and not car.trunk_open: return null
		var aim: Vector3 = child.global_position
		if kind == "pour":
			# The marker identifies the vehicle. Raycast to its near body panel,
			# since the suspension can put the chassis origin under the road.
			var panel: Vector3 = car.to_local(eye).clamp(Station.CAR_BOUNDS.position,Station.CAR_BOUNDS.end)
			panel.y = Station.CAR_BOUNDS.get_center().y
			aim = car.to_global(panel)
			if eye.distance_to(aim) > Station.REACH+.35: return null
		var hit := _obstacle(eye,aim)
		if hit and not car.is_ancestor_of(hit.collider): return null
		return Station.bind_target(child,kind,car,game.journey)
	for candidate in car.get_tree().get_nodes_in_group("roadward_interactable"):
		if not candidate is Station.Target or candidate.kind != kind or not candidate.is_visible_in_tree(): continue
		var radius := .55 if kind in ["npc","traveler"] else .2
		if candidate.get_world_3d() != car.get_world_3d() or candidate.global_position.distance_to(point)>radius: continue
		if eye.distance_to(candidate.global_position)>Station.REACH+.35: continue
		var hit := _obstacle(eye,candidate.global_position)
		if hit and hit.collider != candidate.get_parent(): continue
		return candidate
	return null

func _obstacle(eye: Vector3, point: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(eye,point,6)
	return car.get_world_3d().direct_space_state.intersect_ray(ray)

func _world_request(peer: int, kind: String, id: String, point: Vector3) -> void:
	# Legacy one-shot actions must never bypass the metered transfer.
	if kind=="pour" or id=="pour" or id.begins_with("kit/pour/"): return
	var feet: Vector3 = walkers[peer].point
	var target = _find_target(kind,point,feet)
	if not target: return
	var trip = game.journey
	var previous: String = trip.current_stop_id
	var station: int = trip.walking_station
	trip.current_stop_id = game.world.stop_at(feet,trip.segment_id)
	trip.walking_station = game.walking_station_at(feet)
	var result: Dictionary = trip.inventory.with_passenger(game.peer_keys[peer],_interact.bind(peer,target,id))
	trip.current_stop_id = previous
	trip.walking_station = station
	if result.is_empty(): return
	if result.has("photo"): take_photo.rpc_id(peer,result.photo)
	if result.has("replies"): conversation.rpc_id(peer,kind,result.chapter,result.text,result.replies)
	game.world.refresh_pickups()
	game._finish_rider_action(peer,result.note)
	game.send_details()

func _talk(peer: int, target, ctx: Dictionary, id: String) -> Dictionary:
	var trip = game.journey
	var note := ""
	if id == target.kind:
		if not target.get_actions(ctx).any(func(a): return a.id == id): return {}
		target.interact(ctx,id)
		conversations[peer] = {"target":target.get_instance_id(),"chapter":trip.chapter}
		if id == "npc": note = trip.camp_dialogue()
	else:
		var session: Dictionary = conversations.get(peer,{})
		if session.get("target") != target.get_instance_id(): return {}
		var answer := id.trim_prefix("reply/")
		if answer in ["leave","road_story"] or not game.available_replies(target.kind,session.chapter).has(answer): return {}
		note = trip.camp_reply(answer) if target.kind=="npc" else trip.act(answer)
	return {"note":"","replies":game.available_replies(target.kind,conversations[peer].chapter),
		"text":note,"chapter":conversations[peer].chapter}

func _interact(peer: int, target, id: String) -> Dictionary:
	var trip = game.journey
	var ctx := Station.context(car,trip,peer,game.peer_position(peer),game.trail.held(peer))
	if target.kind=="north": return target.request(ctx,id)
	if id=="fireside/sit":
		var reply := sit(peer,target)
		return {"note":reply} if not reply.is_empty() else {}
	if target.kind in ["board","van"] or id.begins_with("sleep/") or id.begins_with("prival/"): return {}
	if id in ["npc","traveler"] or id.begins_with("reply/"):
		if target.kind not in ["npc","traveler"]: return {}
		return _talk(peer,target,ctx,id)
	if id.begins_with("road/"):
		var photo: String = trip.route_task.get("target","") if id=="road/finish" and trip.route_task.get("kind")=="photo" else ""
		var reply: String = game.World.RoadTasks.perform(trip,game.world.graph,target.kind,id)
		if reply.is_empty(): return {}
		return {"note":reply,"photo":photo} if not photo.is_empty() else {"note":reply}
	if target.kind=="take" and (trip.held_fuel>0 or trip.trunk_fuel<=0): return {}
	if target.kind=="store" and (trip.held_fuel<=0 or trip.trunk_fuel>0): return {}
	if target.get_actions(ctx).any(func(a): return a.id == id):
		if id == "inspect": return {"note":target.interaction_prompt(ctx)}
		return {"note":target.interact(ctx,id)}
	if id in ["service","feed","cast_fishing","kit/wash","rescue"]: return {}
	if not game.object_actions(target.kind).has(id): return {}
	if trip.field_actions(target.kind).has(id):
		if not trip.perform_field_action(target.kind,id): return {}
		return {"note":trip.item_feedback}
	return {"note":trip.act(id)}

@rpc("authority","call_remote","reliable",1)
func conversation(kind: String, chapter: int, text: String, options: Dictionary) -> void:
	if not game.passenger or not car.on_foot or not is_instance_valid(game.speaker): return
	if game.speaker.kind != kind or car._camera.global_position.distance_to(game.speaker.global_position)>3.8: return
	replies = options
	game.speaker_chapter = chapter
	game.dialogue_answer = text
	game.show_page("dialogue")

@rpc("authority","call_remote","reliable",1)
func take_photo(key: String) -> void:
	if game.passenger: game.Album.capture(game.get_viewport(),game.hud,key)
