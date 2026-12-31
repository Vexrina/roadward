extends "res://tests/camp_drive.gd"
## --capture saves three views in user://wildlife-impact-07/. Use --cockpit
## for the driver. For a sequence add --motion and run with --fixed-fps 60.
## Run --sample-sfx without --fixed-fps to verify real-time audio samples.
const Wildlife := preload("res://scripts/world/wildlife.gd")
const OUTPUT := "user://wildlife-impact-07/"

var _patch := Node3D.new()
var _animal: Wildlife
var _spawn := Vector3.ZERO
var _hits: Array[Dictionary] = []
var _sounds := 0
var _tap: AudioEffectCapture
var _source_found := false
var _camera: Camera3D
var _inside := false
var _folder := OUTPUT
var _motion := false
var _shots := {}
var _frame := 0
var _born := 0
var _recovered := -1

func _hit(spawn: Vector3, point: Vector3, velocity: Vector3, strength: float) -> void:
	if not is_instance_valid(_animal): return
	require(spawn.distance_to(_spawn)<.01,"Identify animal by world spawn, including parent offset")
	require(point.is_finite() and point.distance_to(car.global_position)<4.0,"Contact point near the moving car")
	require(velocity.is_finite() and velocity.y>0.0 and is_finite(strength) and strength>0,"Finite upward impulse")
	require(car.wheel_contacts>0 and car._wildlife_kick>0,"Impulse reached the chassis on the road")
	_hits.append({"frame":Engine.get_physics_frames(),"velocity":velocity,"strength":strength,
		"speed":car.speed,"position":car.global_position})

func _thump(point: Vector3, strength: float) -> void:
	if not is_instance_valid(_animal): return
	_sounds += 1
	require(point.is_finite() and point.distance_to(car.global_position)<4.0 and strength>0,"Sound at the contact")
	if _animal.species=="deer":
		if _motion: print("Impact frame ",_frame)
		if _tap: _tap.clear_buffer()
		for voice: AudioStreamPlayer3D in game.audio._voices:
			if voice.playing and voice.stream==game.audio.Bank.sounds.body_thump and voice.bus==&"SFX" and voice.global_position.distance_to(point)<.01:
				_source_found = true

func _check_audio(bus: int, slot: int) -> void:
	var samples := _tap.get_buffer(_tap.get_frames_available())
	AudioServer.remove_bus_effect(bus,slot)
	_tap = null
	var peak := 0.0
	for frame: Vector2 in samples: peak = maxf(peak,maxf(absf(frame.x),absf(frame.y)))
	require(peak>.0001,"Spatial body thump reached the SFX mix")
	print("SFX frames ",samples.size(),", peak ",peak,", body thump emitter ",_source_found)
	if _motion and not samples.is_empty():
		var clip := AudioStreamWAV.new()
		clip.format = AudioStreamWAV.FORMAT_16_BITS
		clip.mix_rate = roundi(AudioServer.get_mix_rate())
		clip.stereo = true
		var pcm := PackedByteArray()
		pcm.resize(samples.size()*4)
		for i in samples.size():
			pcm.encode_s16(i*4,roundi(clampf(samples[i].x,-1,1)*32767))
			pcm.encode_s16(i*4+2,roundi(clampf(samples[i].y,-1,1)*32767))
		clip.data = pcm
		require(clip.save_to_wav(_folder+"impact.wav")==OK,"Save the SFX mix")

func _place(kind: String, offset: Vector3) -> void:
	_hits.clear()
	_sounds = 0
	_spawn = car.to_global(offset)
	_spawn.y = game.world.ground_height(_spawn.x,_spawn.z)
	Wildlife.spawn(game.world,_patch,_patch.to_local(_spawn),0,157,kind)
	_animal = _patch.get_child(-1) as Wildlife
	_animal.reset_physics_interpolation()
	_born = Engine.get_physics_frames()
	_recovered = -1

func _hoof_clearance() -> float:
	# Test all three segments of each leg against the sloping road.
	# The animal's origin alone misses a foot disappearing during a roll.
	var legs := _animal.get_child(0) as MultiMeshInstance3D
	var box := legs.multimesh.mesh.get_aabb()
	var minimum := INF
	for index in 12:
		var pose := legs.global_transform*legs.multimesh.get_instance_transform(index)
		for corner in 8:
			var vertex := pose*box.get_endpoint(corner)
			minimum = minf(minimum,vertex.y-game.world.ground_height(vertex.x,vertex.z))
	return minimum

func _frame_view() -> void:
	# Follow the contact from the front quarter, then stay with the animal.
	var subject := _animal.global_position+Vector3.UP*.83
	var body: Vector3 = car.global_position+Vector3.UP
	var gap := body.distance_to(subject)
	var age := 0.0 if _hits.is_empty() else float(Engine.get_physics_frames()-_hits[0].frame)/Engine.physics_ticks_per_second
	var recover := smoothstep(.08,.75,age)
	var extra := clampf((gap-3)*.65,0,4.0) if _hits.is_empty() else 0.0
	var center := subject.lerp(body,(.46-extra*.018)*(1.0-recover))
	# Stay on the near side of the lamp posts for the whole approach.
	_camera.fov = 43+extra*7.5
	_camera.global_position = center+Vector3(5.5-extra*.14-recover*.9,1.45+extra*.25,-2.3+extra*.26)
	_camera.look_at(center)

func _capture_frame() -> void:
	var now := Engine.get_physics_frames()
	var rate := Engine.physics_ticks_per_second
	var name := ""
	if _hits.is_empty() and now-_born>=rate*.35:
		name = "01-before"
	elif _animal.reaction=="impact" and not _hits.is_empty() and now-_hits[0].frame>=rate*(.03 if _inside else .22):
		name = "02-impact"
	elif _recovered>=0 and now-_recovered>=rate*.15:
		name = "03-after"
	var still := not name.is_empty() and not _shots.has(name)
	if not still and not _motion: return
	var image := root.get_texture().get_image()
	if still:
		require(image.save_png(_folder+name+".png")==OK,"Save "+name)
		_shots[name] = true
	if _motion:
		require(image.save_png(_folder+"motion-%03d.png"%_frame)==OK,"Save motion frame")
		_frame += 1

func _approach(capture: bool) -> void:
	# Drive from rest with the normal accelerator. Main, suspension and AI run
	# on their regular physics callbacks. No manual motion or reaction calls.
	var start: Vector3 = car.global_position
	control("rw_gas",1)
	for tick in Engine.physics_ticks_per_second*12:
		await physics_frame
		if car.speed>=18: break
	control("rw_gas",0)
	if not require(car.speed>=18 and car.global_position.distance_to(start)>25,"Reach the encounter under engine power"): return
	# Record only in-game effects from the synthetic drive. No input device.
	var bus := AudioServer.get_bus_index(&"SFX")
	var slot := AudioServer.get_bus_effect_count(bus)
	# The audio thread uses wall time, so a headless fixed-FPS run can
	# complete the entire reaction between two mix callbacks.
	if _motion or "--sample-sfx" in OS.get_cmdline_user_args():
		_tap = AudioEffectCapture.new()
		_tap.buffer_length = .5
		AudioServer.add_bus_effect(bus,_tap)
	_place("deer",Vector3(.1,0,-9))
	if capture and not _inside:
		_camera = Camera3D.new()
		root.add_child(_camera)
		_frame_view()
		_camera.reset_physics_interpolation()
		_camera.make_current()
	if capture: RenderingServer.frame_post_draw.connect(_capture_frame)
	var peak := 0.0
	var saw_flee := false
	var saw_impact := false
	var prior_speed: float = car.speed
	var contacts := 4
	var clearance := INF
	var lean := 0.0
	var rate := Engine.physics_ticks_per_second
	for tick in rate*4:
		await physics_frame
		if not require(is_instance_valid(_animal) and _animal.is_visible_in_tree(),"Animal remains in the world"): break
		var point := _animal.global_position
		var lift: float = point.y-game.world.ground_height(point.x,point.z)
		if _hits.is_empty():
			prior_speed = car.speed
			if _animal.reaction=="flee": saw_flee = true
		else:
			contacts = mini(contacts,car.wheel_contacts)
		if _animal.reaction=="impact":
			saw_impact = true
			# Dummy returns identity for every MultiMesh transform.
			if DisplayServer.get_name()!="headless":
				clearance = minf(clearance,_hoof_clearance())
			peak = maxf(peak,lift)
			lean = maxf(lean,absf(_animal.rotation.z))
		elif saw_impact and _animal.reaction=="flee" and _recovered<0:
			_recovered = Engine.get_physics_frames()
			require(absf(lift)<.25 and absf(_animal.rotation.z)<.05,"Deer upright on the local ground")
		if is_instance_valid(_camera): _frame_view()
		if _recovered>=0 and Engine.get_physics_frames()-_recovered>=rate*.7: break
	if capture:
		RenderingServer.frame_post_draw.disconnect(_capture_frame)
		if is_instance_valid(_camera):
			_camera.free()
			car._camera.make_current()
		require(_shots.size()==3,"Capture approach, airborne reaction and recovery")
		print("Wildlife captures ",ProjectSettings.globalize_path(_folder)," motion frames ",_frame)
	require(_source_found,"Play body thump on a spatial SFX emitter at the contact")
	if _tap: _check_audio(bus,slot)
	require(saw_flee and saw_impact and peak>.12 and lean>.35,"Deer flees, lifts and rolls during impact")
	if DisplayServer.get_name()!="headless":
		print("Minimum hoof clearance during impact ",clearance," m")
		require(is_finite(clearance) and clearance>-.015,"Deer legs stay above the road during impact")
	require(_recovered>=0 and _hits.size()==1 and _sounds==1,"One collision and sound, then recovery")
	if _hits.size()==1:
		var event: Dictionary = _hits[0]
		var onward: float = (car.global_position-event.position).dot(-car.global_basis.z)
		require(event.velocity.dot(-car.global_basis.z)>0,"Forward impact sends the deer forward")
		require(event.speed<prior_speed-.2 and event.speed>0 and onward>5 and car.speed>0,"Impact slows the wagon without stopping travel")
		require(contacts>0 and car.wheel_contacts==4 and is_zero_approx(car._wildlife_kick),"Tyre contact through the jolt, then chassis settles")
		print("Deer from rest, peak ",peak," m, impact ",float(_recovered-event.frame)/rate," s, strength ",event.strength,
			", speed ",prior_speed," to ",event.speed," m/s, continued ",onward," m, wheel contacts min ",contacts," final ",car.wheel_contacts)
	if is_instance_valid(_animal): _animal.free()

func _probe(kind: String, speed: float, offset: Vector3, contact: bool, linger := false) -> Dictionary:
	# Only the initial speed and spawn are fixtures. The game still resolves
	# contact every tick, including the rear of the car and an airborne bird.
	car.speed = speed
	car.vehicle_state.handbrake = is_zero_approx(speed)
	_place(kind,offset)
	var overhead := false
	var struck := false
	var passed := false
	var close_pass := false
	var recovered_nearby := false
	var base_pitch: float = car._camera.global_rotation.x
	var base_roll: float = car._body.rotation.z
	var shake := 0.0
	var roll := 0.0
	for tick in Engine.physics_ticks_per_second:
		await physics_frame
		if not require(is_instance_valid(_animal),"Preserve "+kind): break
		var local: Vector3 = car.to_local(_animal.global_position)
		if absf(local.z)<car.config.hull_size.z*.5 and local.y>car.config.roof_height: overhead = true
		if local.z>car.config.hull_size.z*.5: passed = true
		if _animal.reaction=="impact": struck = true
		if absf(local.z)<car.config.hull_size.z*.5+.2 and absf(local.x)<car.config.hull_size.x*.5+1.0: close_pass = true
		if struck and _animal.reaction=="flee" and absf(local.z)<car.config.hull_size.z*.5+1 and absf(local.x)<car.config.hull_size.x*.5+1 and absf(car.speed)>1:
			recovered_nearby = true
		shake = maxf(shake,absf(car._camera.global_rotation.x-base_pitch))
		roll = maxf(roll,absf(car._body.rotation.z-base_roll))
	if kind=="owl": require(overhead,"Owl actually crosses above the roof")
	if not contact and speed>0: require(passed and close_pass,"Car made a close pass by "+kind)
	if linger: require(recovered_nearby,"Recovered within a metre of the moving vehicle")
	if is_zero_approx(speed): require(is_zero_approx(car.speed),"Parked vehicle stays still")
	if is_instance_valid(_animal): _animal.free()
	var residual: float = absf(car._body.rotation.z-base_roll)
	print("Wildlife ",kind," initial speed ",speed," m/s, hits ",_hits,", camera ",shake,", roll ",roll," residual ",residual)
	if not require(_hits.size()==int(contact) and _sounds==int(contact) and struck==contact,"Expected contact for %s at %.1f m/s"%[kind,speed]): return {}
	require(absf(car._camera.global_rotation.x-base_pitch)<.0001 and absf(car._camera.global_rotation.z)<.0001,"No residual camera shake or roll")
	if not contact: return {}
	var event: Dictionary = _hits[0]
	require(event.velocity.dot(-car.global_basis.z)*speed>0,"Impulse follows gear direction")
	if absf(offset.x)>.5:
		require(roll>.002 and residual<.005,"Suspension rolls and settles after a glancing blow")
		require(shake>.003 if car.camera_shake_enabled else shake<.0001,"Cabin shake obeys the preference independently from suspension")
	return event

func scenario() -> void:
	var options := OS.get_cmdline_user_args()
	_motion = "--motion" in options
	_inside = "--cockpit" in options
	if _inside: _folder += "cockpit/"
	var capture := _motion or "--capture" in options
	if capture:
		if not require(DisplayServer.get_name()!="headless","A renderer is required for capture"): return
		if not require(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_folder))==OK,"Create capture directory"): return
	game.journey.route_seed = 107
	game.journey.hour = 9.5
	game.journey.route_pose = {"edge_id":"approach","arc_m":155.0,"heading":0.0,"direction":1,"lateral_m":0.0}
	game.begin()
	game.audio.setup()
	car.cockpit = _inside
	car.camera_shake_enabled = true
	game.hud.hide()
	game.world.add_child(_patch)
	_patch.position = Vector3(12,0,-140)
	game.world.wildlife_hit.connect(_hit)
	game.world.wildlife_sound.connect(_thump)
	game.set_physics_process(true)
	await physics_frame
	require(game.world._car==car and game.journey.observer_xz.is_finite(),"Bound car and active observer")
	await _approach(capture)
	if not failed:
		car.cockpit = true
		await physics_frame
		await physics_frame
		var front := Vector3(0,0,-2.4)
		var slow := await _probe("bear",10,front,true)
		var fast := await _probe("bear",20,front,true)
		var light := await _probe("hare",20,front,true)
		if not slow.is_empty() and not fast.is_empty() and not light.is_empty():
			require(fast.strength>slow.strength and fast.velocity.length()>slow.velocity.length(),"Higher speed increases impact")
			require(fast.velocity.dot(-car.global_basis.z)>fast.speed,"A centred, first-tick hit clears the front bumper")
			require(fast.strength>light.strength and light.velocity.length()>fast.velocity.length(),"Larger animal hits harder and travels slower")
			require(fast.speed<light.speed,"Heavier animal slows the wagon more at equal speed")
		await _probe("bear",-4.9,Vector3(0,0,2.17),true)
		await _probe("bear",2.3,Vector3(0,0,-2.1),true,true)
		await _probe("deer",0,Vector3(0,0,-2.04),false)
		await _probe("deer",18,Vector3(1.64,0,-2.36),false)
		await _probe("owl",18,Vector3(0,0,-8),false)
		var rest: float = car._body.rotation.z
		for enabled in [false,true,true]:
			car.camera_shake_enabled = enabled
			await _probe("bear",18,Vector3(-.84,0,-2.35),true)
		require(absf(car._body.rotation.z-rest)<.005,"Repeated impacts on the same side do not accumulate roll")
	game.set_physics_process(false)
	game.world.wildlife_hit.disconnect(_hit)
	game.world.wildlife_sound.disconnect(_thump)
	_patch.free()
	var playback := preload("res://tests/audio_release.gd").new(game)
	for kind in ["AudioStreamPlayer","AudioStreamPlayer3D"]:
		for player in game.find_children("*",kind,true,false): player.stop()
	require(await playback.released(self),"Mixer released the drive and impact effects")
