extends "res://tests/network.gd"
## Check delivery and changes of crew first, then run an actual moving contact.

const Wildlife := preload("res://scripts/world/wildlife.gd")
const SPAWN := Vector3(3.5,0,-4.75)
const NEIGHBOR := Vector3(-3.5,0,-4.75)
const CONTACT := Vector3(.35,0,-2.25)
const BOUNCE := Vector3(3.0,2.4,-5.0)

class SpeedProbe extends Node:
	var car
	var speed := 0.0
	func _physics_process(_delta: float) -> void:
		speed = car.speed

func _fox(game, spawn: Vector3):
	# All viewports share a SceneTree group. Only the addressed world and
	# global spawn match, even though the fox has already moved locally.
	var parent := Node3D.new()
	parent.position = Vector3(12,0,-16)
	game.world.add_child(parent)
	Wildlife.spawn(game.world,parent,parent.to_local(spawn),0,107,"fox")
	var animal = parent.get_child(0)
	animal.set_physics_process(false)
	animal.position += Vector3(.6,0,-.8)
	return animal

func _join(label: String, port: int):
	var game := _game(label)
	var client := ENetMultiplayerPeer.new()
	var connected := client.create_client("127.0.0.1",port)
	game.multiplayer.multiplayer_peer = client
	if not await _expect(func(): return connected==OK and game.car.local_seat>0 and not game.awaiting_snapshot,"Join "+label,12000): return null
	return game

func _sounds(game) -> Array:
	var heard := []
	game.world.wildlife_sound.connect(func(point,strength): heard.append([point,strength]))
	return heard

func _moving_contact(host, left, right) -> bool:
	var start: Vector3 = host.car.global_position
	var spawn: Vector3 = host.car.to_global(Vector3(0,0,-6))
	var heard := [_sounds(host),_sounds(left),_sounds(right)]
	# In tree order, sample after driving but immediately before the fox's
	# own physics step. Only the initial coasting speed is a fixture.
	var probe := SpeedProbe.new()
	probe.car = host.car
	host.world.add_child(probe)
	var animal = _fox(host,spawn)
	animal.global_position = spawn
	var a = _fox(left,spawn)
	var b = _fox(right,spawn)
	var reports := []
	host.world.wildlife_hit.connect(func(origin,point,velocity,strength):
		reports.append({"spawn":origin,"point":point,"velocity":velocity,"strength":strength,
			"before":probe.speed,"after":host.car.speed,"distance":host.car.global_position.distance_to(start)})
	)
	host.car.vehicle_state.handbrake = false
	host.car.speed = 20.0
	animal.set_physics_process(true)
	if not await _expect(func(): return reports.size()==1 and a.reaction=="impact" and b.reaction=="impact","Moving car hits fox on host and both passengers replay"): return false
	var contact: Dictionary = reports[0]
	print("Moving contact · ",contact.distance," m · ",contact.before," -> ",contact.after," m/s · impulse ",contact.velocity)
	if not await _expect(func(): return contact.spawn.is_equal_approx(spawn) and contact.distance>2 and contact.before>contact.after,"Host collision slows the moving car",0): return false
	for copy in [a,b]:
		if not await _expect(func(): return copy.global_position.is_equal_approx(contact.point) and copy._impact_velocity.is_equal_approx(contact.velocity),"Passenger uses the authoritative point and velocity",0): return false
	if not await _expect(func(): return left.car.speed>1,"Client receives the moving pose"): return false
	var local = _fox(left,spawn+Vector3.RIGHT*3)
	local.global_position = left.car.to_global(Vector3(0,0,-1))
	local._physics_process(.02)
	if not await _expect(func(): return local.reaction!="impact","No local collision from the interpolated passenger car",0): return false
	await create_timer(.30).timeout
	for sounds in heard:
		if not await _expect(func(): return sounds.size()==1 and sounds[0][0].is_equal_approx(contact.point) and is_equal_approx(sounds[0][1],contact.strength),"One spatial cue per world at the same strength",0): return false
	return await _expect(func(): return reports.size()==1,"Repeated movement snapshots do not repeat contact",0)

func _test() -> void:
	var host := _game("Driver")
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var started := server.create_server(0,3)
	if not await _expect(func(): return started==OK,"Start loopback host",0): return
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	host.journey.route_seed = 107
	host.begin()
	host.riders.setup(host)
	var links: Array = host.world.wildlife_hit.get_connections().filter(func(link): return link.callable.get_object()==host.riders)
	if not await _expect(func(): return links.size()==1,"Repeated setup keeps one host signal connection",0): return
	var port := server.host.get_local_port()
	var first = await _join("Front",port)
	if not first: return
	var second = await _join("Rear",port)
	if not second: return
	var original = _fox(host,SPAWN)
	var a = _fox(first,SPAWN)
	var b = _fox(second,SPAWN)
	var nearby = _fox(second,NEIGHBOR)
	var rear_sounds := _sounds(second)
	var revision: int = host.journey.inventory.revision
	first.world.wildlife_hit.emit(SPAWN,CONTACT,BOUNCE,.7)
	await create_timer(.15).timeout
	if not await _expect(func(): return original.reaction!="impact" and b.reaction!="impact","Passenger cannot originate a shared contact",0): return
	host.world.wildlife_hit.emit(SPAWN,CONTACT,BOUNCE,.7)
	if not await _expect(func(): return a.reaction=="impact" and b.reaction=="impact","Both passenger worlds receive the event"): return
	if not await _expect(func(): return first.car._wildlife_kick>0 and second.car._wildlife_kick>0,"Passenger views receive the kick",0): return
	if not await _expect(func(): return original.reaction!="impact" and nearby.reaction!="impact","No host echo or neighboring animal hit",0): return
	for animal in [a,b]:
		if not await _expect(func(): return animal.global_position.distance_to(CONTACT)<.08,"Use the host contact point",0): return
		animal._physics_process(.03)
		var step: Vector3 = animal.global_position-CONTACT
		if not await _expect(func(): return step.dot(BOUNCE)>.25 and step.y>0,"Rebound follows the reported impulse",0): return
	first.disconnect_game("")
	if not await _expect(func(): return host.last_payload.size()==1,"Departed rider removed from recipients"): return
	var late = await _join("Late",port)
	if not late: return
	var late_sounds := _sounds(late)
	var old = _fox(late,SPAWN)
	var next = _fox(late,NEIGHBOR)
	host.world.wildlife_hit.emit(NEIGHBOR,CONTACT,-Vector3.RIGHT*3+Vector3.UP*2,.4)
	if not await _expect(func(): return next.reaction=="impact" and nearby.reaction=="impact","Next hit reaches the current crew"): return
	if not await _expect(func(): return old.reaction!="impact" and host.journey.inventory.revision==revision,"No history replay or inventory mutation",0): return
	if not await _expect(func(): return rear_sounds.size()==2 and late_sounds.size()==1,"Only current riders hear each contact once",0): return
	if not await _moving_contact(host,second,late): return
	for game in [second,late]: game.disconnect_game("")
	if not await _expect(func(): return host.last_payload.is_empty(),"No recipients left"): return
	host.world.wildlife_hit.emit(SPAWN,CONTACT,BOUNCE,.7)
	host.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	await create_timer(.3).timeout
	print("Wildlife ENet PASS · passenger rebound, no echo, new crew")
	quit()
