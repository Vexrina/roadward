extends "res://tests/network.gd"
## No microphone. An injected mono sweep travels over a real local ENet link.

const Codec := preload("res://scripts/audio/voice_codec.gd")
const Player := preload("res://scripts/audio/voice_playout.gd")
const Chat := preload("res://scripts/network/voice_chat.gd")
const Bindings := preload("res://scripts/ui/bindings.gd")
var failures := 0
var files: Array[String] = []

class FakeDevice:
	var enabled := false
	var available := true
	var rate := 44100
	var queue := PackedVector2Array()

	func set_input_device_active(v: bool) -> Error:
		if not available: return ERR_UNAVAILABLE
		enabled = v
		return OK

	func get_input_mix_rate() -> float:
		return rate

	func get_input_frames_available() -> int:
		return queue.size()

	func get_input_frames(count: int) -> PackedVector2Array:
		var result := queue.slice(0,count)
		queue = queue.slice(count)
		return result

class FakeInput:
	var opened := 0
	var closed := 0
	var active := false
	var available := true
	var frames := 0
	var ticks := 0
	var next_at := 0
	var first_at := 0

	func start() -> bool:
		if not available: return false
		opened += 1
		active = true
		return true

	func stop() -> void:
		closed += 1
		active = false
		frames = 0

	static func sweep(rate: int, n: int) -> PackedVector2Array:
		var data := PackedVector2Array()
		data.resize(roundi(rate*.02))
		for i in data.size():
			var t := n*.02+i/float(rate)
			var value := .4*sin(TAU*(211.0*t+1350.0*t*t))+.14*cos(TAU*955.0*t)
			data[i] = Vector2(value,value)
		return data

	func pull() -> PackedVector2Array:
		if not active or frames<=0 or Time.get_ticks_msec()<next_at: return PackedVector2Array()
		if not first_at: first_at = Time.get_ticks_msec()
		next_at += Codec.MILLIS
		frames -= 1
		ticks += 1
		return sweep(48000,ticks%40)

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _device() -> void:
	var fake := FakeDevice.new()
	var mic := Chat.Microphone.new(fake)
	fake.available = false
	check(not mic.start() and not fake.enabled,"Device error leaves input closed")
	fake.available = true
	fake.rate = 0
	check(not mic.start() and not fake.enabled,"Reject unavailable sampling rate")
	fake.rate = 44100
	var samples := FakeInput.sweep(fake.rate,3)
	fake.queue = FakeInput.sweep(fake.rate,2)
	check(mic.start() and fake.enabled and mic.pull().is_empty(),"Flush stale input when PTT starts")
	fake.queue = samples.slice(0,200)
	check(mic.pull().is_empty(),"Wait for a complete input block")
	fake.queue = samples.slice(200)
	check(mic.pull()==samples,"Reassemble variable driver blocks exactly")
	for i in 5: fake.queue.append_array(FakeInput.sweep(fake.rate,i))
	check(mic.pull()==FakeInput.sweep(fake.rate,2),"Bound the backlog after a stall")
	fake.queue = samples.slice(0,123)
	mic.pull()
	mic.stop()
	check(not fake.enabled and mic._partial.is_empty(),"Closing input discards residual data")
	var migrated := ConfigFile.new()
	migrated.set_value("keys","rw_use",KEY_T)
	migrated.set_value("keys","rw_jump",KEY_B)
	migrated.set_value("keys","rw_switch_camera",KEY_M)
	Bindings.setup(migrated)
	check(migrated.get_value("keys","rw_use")==KEY_T and migrated.get_value("keys","rw_jump")==KEY_B and
		migrated.get_value("keys","rw_switch_camera")==KEY_M,"Keep older custom shortcuts")
	for key in ["rw_voice","rw_walkie","rw_voice_mute"]:
		check(migrated.get_value("keys",key) not in [KEY_T,KEY_B,KEY_M],"Resolve a voice binding conflict")

func _codec() -> PackedByteArray:
	var worst := INF
	var packet := PackedByteArray()
	var start := Time.get_ticks_usec()
	for rate in [8000,16000,22050,44100,48000,96000]:
		var codec := Codec.new()
		for n in 10:
			var raw := FakeInput.sweep(rate,n)
			var pcm := codec.mono(raw,1.0)
			packet = Codec.encode(pcm)
			check(Codec.valid(packet) and packet.size()==164,"Independent 20 ms block")
			var decoded := Codec.decode(packet)
			var energy := 0.0
			var error := 0.0
			for i in Codec.SAMPLES:
				energy += pcm[i]*pcm[i]
				error += pow(pcm[i]-decoded[i],2)
			check(energy>1.0 and error>0.0,"Nonempty decoded signal")
			worst = minf(worst,linear_to_db(sqrt(energy/maxf(error,.000001))))
	check(worst>18,"Codec SNR on held-out sweep")
	print("60 blocks at six rates, worst SNR %.1f dB, %.1f ms incl. synthesis and analysis" % [worst,(Time.get_ticks_usec()-start)*.001])
	var invalid := packet.duplicate()
	invalid[2] = 89
	check(Codec.decode(invalid).is_empty() and Codec.decode(packet.slice(0,163)).is_empty(),"Reject bad index and length")
	var stream := Player.new()
	for serial in [2,1,4,5]: check(stream.enqueue(serial,packet,1000),"Accept out-of-order packets")
	check(not stream.enqueue(2,packet,1000),"Reject a duplicate")
	check(stream.next_samples(1059).is_empty(),"The jitter window holds 60 ms")
	for i in 5: check(stream.next_samples(1060+20*i).size()==320,"One timed output per frame")
	check(stream.concealed==1 and stream.played==4 and not stream.enqueue(3,packet,1200),"Only one loss, no late replay")
	for serial in range(7,50): stream.enqueue(serial,packet,1200)
	check(stream._frames.size()<=Player.WINDOW,"Bound jitter memory during stalls")
	var listening := Codec.decode(packet)
	stream.channel = 1
	stream.interference = .9
	var radio := stream.stereo(listening)
	check(radio[25].x!=listening[25] and radio[25].x==radio[25].y,"Band-limited radio output")
	check(Chat.local_gain(1,0,0)>Chat.local_gain(8,0,0) and Chat.local_gain(Chat.TALK_RANGE,0,0)==0,"Distance roll-off")
	check(Chat.local_gain(1,1,0)<Chat.local_gain(1,0,0) and Chat.local_gain(1,0,1)<Chat.local_gain(1,0,0),"Engine and wind attenuation")
	check(Chat.radio_noise(900,.8,false)>Chat.radio_noise(10,.1,false) and Chat.radio_noise(10,.1,true)>Chat.radio_noise(10,.1,false),"Range, weather and channel interference")
	var station := {"at":0,"tokens":6.0,"seen":0,"high":0}
	for serial in 6: check(Chat._admit(station,serial+1,0),"Accept a bounded burst")
	check(not Chat._admit(station,7,0) and Chat._admit(station,7,20),"Enforce per-peer rate limit")
	return packet

func _client(label: String) -> Node:
	var game := _game(label)
	game.get_viewport().size = Vector2i(1280,720)
	game.get_viewport().audio_listener_enable_3d = true
	game.get_viewport().audio_listener_enable_2d = true
	# Install the fake before any input. The test never opens an OS device.
	game.set_process_input(false)
	game.voice.source = FakeInput.new()
	game.voice._focused = true
	game.settings_path = "user://voice-%d-%s.cfg" % [OS.get_process_id(),label]
	files.append(game.settings_path)
	game.settings = ConfigFile.new()
	Bindings.setup(game.settings)
	game.voice.load_preferences(game.settings)
	return game

func _key(game, key: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = down
	game._input(event)

func _send_frames(game, key: Key, count: int) -> void:
	_key(game,key)
	check(game.voice.source.active,"Authorized press opens the fake input")
	game.voice.source.frames = count
	game.voice.source.next_at = Time.get_ticks_msec()
	var deadline := Time.get_ticks_msec()+3000
	while game.voice.source.frames>0 and Time.get_ticks_msec()<deadline:
		await process_frame
	check(game.voice.source.frames==0,"Deliver timed synthetic input")

func _release_key(game, key: Key) -> void:
	_key(game,key,false)
	check(not game.voice.source.active,"Key-up stops capture")

func _talk(game, key: Key) -> void:
	await _send_frames(game,key,4)
	_release_key(game,key)

func _capture(shots: Dictionary) -> void:
	var save := DisplayServer.get_name()!="headless" and "--screenshots" in OS.get_cmdline_user_args()
	for name: String in shots:
		var game = shots[name]
		var view := game.get_viewport() as SubViewport
		if game.voice._hud.visible:
			var bounds: Rect2 = game.voice._hud.get_global_rect()
			check(bounds.end.x<=view.get_visible_rect().end.x-11,"Voice indicator fits with margin "+name)
		if save: view.render_target_update_mode = SubViewport.UPDATE_ONCE
	if not save: return
	await RenderingServer.frame_post_draw
	for name: String in shots:
		var image: Image = shots[name].get_viewport().get_texture().get_image()
		check(image.save_png("user://voice-"+name+".png")==OK,"Save "+name)

func _preferences(game) -> void:
	check(not game.voice.options.microphone,"Disabled by default")
	for page in ["settings","controls","bindings","voice"]:
		game.show_page(page)
		for tick in 3: await process_frame
		check(game.get_viewport().get_visible_rect().grow(1).encloses(game.card.get_global_rect()),"Fit settings page "+page)
		await _capture({page:game})
		if page=="controls":
			var choices: Array = game.body.find_children("*","OptionButton",true,false)
			check(choices.size()==2,"Handbrake and cooking in controls")
			if choices.size()==2:
				choices[1].item_selected.emit(1)
				check(not game.active_cooking and not game.settings.get_value("controls","active_cooking"),"Keep the existing cooking preference")
		if page=="bindings":
			var button = game.body.find_child("rw_voice",true,false)
			if button:
				button.pressed.emit()
				_key(game,KEY_Z)
				check(game._binding("rw_voice")=="Z","Rebind push-to-talk")
				game._select_key("rw_voice")
				_key(game,KEY_B)
			else: check(false,"Voice binding button")
	game.body.get_node("microphone").button_pressed = true
	game.body.get_node("VoiceVolume").value = 78
	game.body.get_node("VoiceGain").value = 1.2
	var prefs := ConfigFile.new()
	check(prefs.load(game.settings_path)==OK and prefs.get_value("voice","microphone") and prefs.get_value("voice","volume")==78 and is_equal_approx(prefs.get_value("voice","gain"),1.2),"Persist explicit consent, gain and volume")
	_key(game,KEY_B)
	check(game.voice.source.opened==0,"Settings cannot start the microphone")
	game.show_page("")
	_key(game,KEY_B)
	check(game.voice.source.opened==0,"No capture in the main menu")
	game.voice.change("microphone",false)

func _attenuation(host, stream: Player, sender: int) -> void:
	var car = host.car
	# Weather snapshots are shared immutable values. Override this world only.
	var original: Dictionary = host.world.environment_sample
	var scene := original.duplicate()
	host.world.environment_sample = scene
	var motor: String = car.vehicle_state.engine
	var load_factor: float = car._engine_load
	var opening: float = car.vehicle_state.windows[0]
	var now := Time.get_ticks_msec()
	var age := now-stream.last_at
	check(host.voice._speakers.get(sender)==stream and age<=Player.EXPIRE_MS,"Measure an active voice")
	car.vehicle_state.engine = "off"
	scene.wind = 0.0
	host.voice._mix(now)
	var quiet: float = stream.player.volume_db
	var mouth: Vector3 = host.peer_position(sender)+Vector3.UP*1.22
	check(stream.player.global_position.distance_to(mouth)<.01,"Spatial source follows the speaker")
	car.vehicle_state.engine = "running"
	car._engine_load = 1.0
	host.voice._mix(now)
	var engine: float = stream.player.volume_db
	car.vehicle_state.windows[0] = 1.0
	scene.wind = 1.0
	host.voice._mix(now)
	var noisy: float = stream.player.volume_db
	print("Voice gain change motor %.1f dB, wind %.1f dB, packet age %d ms" % [engine-quiet,noisy-engine,age])
	check(engine<quiet-4.0 and noisy<engine-3.0,"Actual mixer follows motor and weather")
	car.vehicle_state.engine = motor
	car._engine_load = load_factor
	host.world.environment_sample = original
	car.vehicle_state.windows[0] = opening
	host.voice._mix(now)

func _test() -> void:
	_device()
	var packet := _codec()
	var host := _client("VoiceHost")
	await _preferences(host)
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var err := server.create_server(0,3)
	if not await _expect(func(): return err==OK,"Start local voice ENet",0): return
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	host.voice.change("microphone",true)
	_key(host,KEY_B)
	check(not host.voice.source.active,"Host alone leaves the microphone closed")
	var a := _client("VoiceA")
	var b := _client("VoiceB")
	for guest in [a,b]:
		var peer := ENetMultiplayerPeer.new()
		check(peer.create_client("127.0.0.1",server.host.get_local_port())==OK,"Join loopback")
		guest.multiplayer.multiplayer_peer = peer
	if not await _expect(func(): return host.voice._stations.size()==3 and a.crew.size()==3 and b.crew.size()==3,"Register stations",12000): return
	var sender: int = a.multiplayer.get_unique_id()
	var third: int = b.multiplayer.get_unique_id()
	var routes := [server.get_peer(sender),server.get_peer(third),a.multiplayer.multiplayer_peer.get_peer(1),b.multiplayer.multiplayer_peer.get_peer(1)]
	# Loading three worlds serially in one process distorts ENet's initial
	# RTT estimates. Inject losses by sequence below, not by random throttle.
	for r in routes:
		r.throttle_configure(250,32,0)
		r.ping()
	await create_timer(.48).timeout
	_key(a,KEY_B)
	check(a.voice.source.opened==0 and host.voice.accepted==0,"No automatic voice transmission")
	a.voice.change("microphone",true)
	if not await _expect(func(): return host.voice._stations[sender].microphone,"Sender opt-in"): return
	_key(a,KEY_B)
	a.voice._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not a.voice.source.active,"Focus loss closes microphone")
	a.voice._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_key(a,KEY_B)
	a.show_page("menu")
	check(not a.voice.source.active,"Menu closes microphone")
	a.show_page("")
	_key(a,KEY_B)
	a.voice.change("microphone",false)
	check(not a.voice.source.active,"Revoking consent stops capture immediately")
	a.voice.change("microphone",true)
	_key(a,KEY_T)
	a.voice._overlay_toggled(true)
	check(not a.voice.source.active,"Steam overlay closes microphone")
	a.voice._overlay_toggled(false)
	a.voice.source.available = false
	_key(a,KEY_T)
	check(not a.voice.source.active and a.voice.transmitted==0,"Missing microphone is safe")
	a.voice.source.available = true
	_key(a,KEY_B)
	a.voice._capture(Time.get_ticks_msec()+2000)
	check(not a.voice.source.active and a.voice.transmitted==0,"Empty input times out")
	await _send_frames(a,KEY_B,60)
	check(a.voice._hud.visible and a.voice._hud.meter.visible,"PTT indicator and level meter")
	if not await _expect(func(): return host.voice.accepted==60 and b.voice.accepted==60,"Local voice over ENet 3"): return
	var near: Player = host.voice._speakers[sender]
	if not await _expect(func(): return near.played>=55,"Receive and feed generator"): return
	var listener: Player = b.voice._speakers[sender]
	print("ENet input ",a.voice.transmitted," direct ",host.voice.accepted," relayed ",b.voice.accepted,
		"; first generator write after ",near.first_output_ms-a.voice.source.first_at," ms / ",listener.first_output_ms-a.voice.source.first_at," ms")
	check(near.player is AudioStreamPlayer3D and near.player.bus==&"Voice" and a.voice.accepted==0,"Spatial output without local echo")
	# Both PNG readbacks can outlast the stream's 280 ms idle window.
	# Measure the real, still registered speaker before either screenshot.
	_attenuation(host,near,sender)
	await _capture({"transmit":a,"local":host})
	_release_key(a,KEY_B)
	var received: int = host.voice.accepted
	a.voice.transmit.rpc_id(1,1,0,packet)
	a.voice.transmit.rpc_id(1,70,2,packet)
	a.voice.transmit.rpc_id(1,71,0,packet.slice(0,12))
	a.voice.transmit.rpc_id(1,72,0,packet+packet)
	await create_timer(.15).timeout
	check(host.voice.accepted==received,"Reject duplicates, untuned radio, short and long payloads")
	await create_timer(.24).timeout
	for serial in [80,82,81,84]: a.voice.transmit.rpc_id(1,serial,0,packet)
	a.voice._serial = 84
	if not await _expect(func(): return host.voice.accepted==received+4,"Out of order on channel 3"): return
	var broken: Player = host.voice._speakers[sender]
	if not await _expect(func(): return broken.played==4 and broken.concealed==1,"Mask a missing UDP frame without blocking"): return
	# Freeze car motion while testing exact host-side communication radii.
	for game in [host,a,b]:
		game.set_physics_process(false)
		game.set_process(false)
	host.car.on_foot = true
	host.car._walk_pos = Vector3(80,0,0)
	var was: int = a.voice.accepted
	await _talk(host,KEY_B)
	await create_timer(.1).timeout
	check(a.voice.accepted==was,"Local speech does not leave proximity")
	var heard: int = b.voice.accepted
	await _talk(host,KEY_T)
	if not await _expect(func(): return a.voice.accepted>was and b.voice.accepted>heard,"Every tuned listener can intercept"): return
	var walkie: Player = b.voice._speakers[1]
	check(walkie.player is AudioStreamPlayer and walkie.player.bus==&"Radio","Radio is non-positional")
	if not await _expect(func(): return walkie.played>0,"Generate filtered radio audio"): return
	await _capture({"intercept":b})
	# Two senders use the same frequency. Both streams at the third radio
	# must carry the additional interference while they overlap.
	for game in [host,a]:
		_key(game,KEY_T)
		game.voice.source.frames = 8
		game.voice.source.next_at = Time.get_ticks_msec()
	if not await _expect(func(): return b.voice._speakers.has(sender) and b.voice._speakers[sender].channel==1 and b.voice._speakers[sender].interference>=.46 and walkie.interference>=.46,"Simultaneous radio interference"): return
	for game in [host,a]: _key(game,KEY_T,false)
	b.voice.change("channel",2)
	if not await _expect(func(): return host.voice._stations[third].channel==2,"Retune to channel 2"): return
	was = a.voice.accepted
	heard = b.voice.accepted
	host.car._walk_pos = Vector3(700,0,0)
	await _talk(host,KEY_T)
	if not await _expect(func(): return a.voice.accepted>was,"Long-range radio"): return
	check(b.voice.accepted==heard and not b.voice._speakers.has(1),"Frequency isolation and buffer flush")
	_key(a,KEY_M)
	if not await _expect(func(): return not host.voice._stations[sender].listen,"Mute notified to host"): return
	was = a.voice.accepted
	await _talk(host,KEY_T)
	await create_timer(.1).timeout
	check(a.voice.accepted==was and a.voice._speakers.is_empty(),"Mute discards live streams")
	_key(a,KEY_M)
	if not await _expect(func(): return host.voice._stations[sender].listen,"Unmute"): return
	host.car._walk_pos = Vector3(Chat.RADIO_RANGE+15,0,0)
	await _talk(host,KEY_T)
	await create_timer(.1).timeout
	check(a.voice.accepted==was,"Beyond radio range")
	host.voice.change("channel",0)
	_key(host,KEY_T)
	check(not host.voice.source.active,"Disabled radio cannot transmit")
	var playback := preload("res://tests/audio_release.gd").new(root)
	_key(a,KEY_B)
	a.disconnect_game("")
	check(not a.voice.source.active and a.voice._speakers.is_empty(),"Disconnect stops voice")
	if not await _expect(func(): return not host.voice._stations.has(sender),"Release departed speaker"): return
	for game in [b,host]: game.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	for path in files:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	_finalize()
	check(await playback.released(self),"Mixer released voice and game audio")
	print("Voice 0.7 · synthetic input and three ENet peers, failures ",failures)
	quit(1 if failures else 0)
