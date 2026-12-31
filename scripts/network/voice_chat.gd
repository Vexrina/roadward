extends Node3D
## Push-to-talk. Nothing opens the microphone at startup or on a remote request.

const Bindings := preload("res://scripts/ui/bindings.gd")
const Microphone := preload("res://scripts/audio/voice_input.gd")
const Codec := preload("res://scripts/audio/voice_codec.gd")
const Player := preload("res://scripts/audio/voice_playout.gd")
const Status := preload("res://scripts/ui/voice_status.gd")
const LOCAL := 0
const CHANNELS := 8
const TALK_RANGE := 24.0
const RADIO_RANGE := 1200.0
const DEFAULTS := {"microphone":false, "listen":true, "channel":1, "volume":85, "gain":1.0}

var game
var options := DEFAULTS.duplicate()
var source = Microphone.new()
var _key := ""
var _speakers := {}
var _stations := {}
var _serial := 0
var _published := false
var _focused := true
var _overlay := false
var _physical := false
var _codec: Codec
var _signal_at := 0
var _warning := ""
var _meter := 0.0
var _hud := Status.new()
var _next_status := 0
var transmitted := 0
var accepted := 0

func setup(owner_game) -> void:
	name = "VoiceChat"
	game = owner_game
	game.hud.add_child(_hud)
	game.interaction.menu.visibility_changed.connect(_check_menu)
	if Engine.has_singleton("Steam"):
		var steam := Engine.get_singleton("Steam")
		if steam.has_signal("overlay_toggled"): steam.connect("overlay_toggled",_overlay_toggled)

func _overlay_toggled(active: bool, _by_user := false, _app_id := 0) -> void:
	_overlay = active
	if active: stop_talking()

func _check_menu() -> void:
	if game.interaction.is_menu_open(): stop_talking()

static func frequency(channel: int) -> String:
	return "27,%02d МГц" % channel if channel > 0 else "Рация выключена"

func load_preferences(settings: ConfigFile) -> void:
	var before := [options.microphone,options.listen,options.channel,options.volume>0]
	for key: String in DEFAULTS:
		var value = settings.get_value("voice",key,DEFAULTS[key])
		if typeof(value) != typeof(DEFAULTS[key]): value = DEFAULTS[key]
		match key:
			"volume": value = clampi(value,0,100)
			"channel": value = clampi(value,0,CHANNELS)
			"gain": value = clampf(value,.5,2.0) if is_finite(value) else 1.0
		options[key] = value
	if before != [options.microphone,options.listen,options.channel,options.volume>0]:
		_published = false
	_next_status = 0

func change(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key): return
	game.preference("voice",key,value)
	load_preferences(game.settings)
	if key in ["microphone","channel"]: stop_talking()
	if key in ["channel","listen"] or options.volume == 0:
		for peer: int in _speakers.keys(): _stop_player(peer)

func release(peer: int) -> void:
	_stations.erase(peer)
	_stop_player(peer)

func _stop_player(peer: int) -> void:
	if _speakers.has(peer):
		_speakers[peer].stop()
		_speakers.erase(peer)

func reset() -> void:
	stop_talking()
	_warning = ""
	for peer: int in _speakers.keys(): release(peer)
	_stations.clear()
	_published = false
	_serial = 0
	transmitted = 0
	accepted = 0
	if is_instance_valid(_hud): _hud.hide()

func _exit_tree() -> void:
	reset()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT,NOTIFICATION_WM_CLOSE_REQUEST:
			_focused = false
			stop_talking()
		NOTIFICATION_APPLICATION_FOCUS_IN,NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_focused = true

func _connected() -> bool:
	if not game or not game.playing or game.awaiting_snapshot: return false
	if not game.host_active and not game.passenger: return false
	if not multiplayer.has_multiplayer_peer(): return false
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return false
	return game.crew.has(multiplayer.get_unique_id())

func _can_talk() -> bool:
	return _focused and not _overlay and _connected() and game.crew.size()>1 and game.page == "" and not game.interaction.is_menu_open()

func stop_talking() -> void:
	if _key: source.stop()
	_key = ""
	_physical = false
	_codec = null
	_meter = 0.0
	_next_status = 0

func _warn(text: String) -> void:
	game.message(text)
	_warning = game.feedback

func handle(event: InputEvent) -> bool:
	if not event is InputEventKey or event.echo: return false
	if _key and not event.pressed and Bindings.matches(event,_key):
		stop_talking()
		return true
	if not event.pressed or not _can_talk(): return false
	if Bindings.matches(event,"rw_voice_mute"):
		change("listen",not options.listen)
		game.message("Речь игроков включена." if options.listen else "Речь игроков выключена.")
		return true
	var radio := Bindings.matches(event,"rw_walkie")
	if not radio and not Bindings.matches(event,"rw_voice"): return false
	if _key: return true
	if not options.microphone:
		_warn("Микрофон выключен. Включите его в настройках «Голос и рация».")
	elif radio and options.channel == 0:
		_warn("Сначала выберите частоту в настройках «Голос и рация».")
	elif source.start():
		if _warning and game.feedback == _warning: game.message("")
		_warning = ""
		_key = "rw_walkie" if radio else "rw_voice"
		_physical = Input.is_action_pressed(_key)
		_codec = Codec.new()
		_signal_at = Time.get_ticks_msec()
		_next_status = 0
	else:
		_warn("Микрофон недоступен. Проверьте устройство ввода и разрешения.")
	return true

func _listening() -> bool:
	return options.listen and options.volume>0

func _announce() -> void:
	if game.passenger:
		tune.rpc_id(1,options.channel,_listening(),options.microphone)
	else:
		_register(1,options.channel,_listening(),options.microphone)
	_published = true

@rpc("any_peer","call_remote","reliable",1)
func tune(channel: int, listen: bool, microphone: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not game.host_active or not game.playing or not game.peer_keys.has(sender): return
	if channel<0 or channel>CHANNELS: return
	_register(sender,channel,listen,microphone)

func _register(peer: int, channel: int, listen: bool, microphone: bool) -> void:
	# Retuning never replenishes the rate limit or forgets recent sequences.
	if not _stations.has(peer):
		_stations[peer] = {"high":0,"seen":0,"tokens":6.0,"at":Time.get_ticks_msec()}
	var radio: Dictionary = _stations[peer]
	radio.channel = channel
	radio.listen = listen
	radio.microphone = microphone

func _capture(now: int) -> void:
	if not _can_talk() or not options.microphone or (_physical and not Input.is_action_pressed(_key)):
		stop_talking()
		return
	var channel: int = options.channel if _key=="rw_walkie" else LOCAL
	for _packet in 3:
		var raw: PackedVector2Array = source.pull()
		if raw.is_empty(): break
		var mono := _codec.mono(raw,options.gain)
		_meter = maxf(_meter,_codec.peak)
		if _codec.peak>.000001: _signal_at = now
		if _codec.peak<.0005 or mono.is_empty(): continue
		_serial += 1
		transmitted += 1
		var frame := Codec.encode(mono)
		if game.passenger: transmit.rpc_id(1,_serial,channel,frame)
		else: _route(1,_serial,channel,frame,now)
	if now-_signal_at > 1800:
		stop_talking()
		_warn("Нет сигнала с микрофона. Проверьте устройство ввода.")

@rpc("any_peer","call_remote","unreliable",3)
func transmit(serial: int, channel: int, frame: PackedByteArray) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not game.host_active or not game.playing or not game.peer_keys.has(sender): return
	_route(sender,serial,channel,frame,Time.get_ticks_msec())

static func _admit(station: Dictionary, serial: int, now: int) -> bool:
	if serial<=0 or serial>2147483647: return false
	# A short burst allowance covers slow render frames. Sequence history also
	# accepts normal out-of-order datagrams within the receiver's jitter window.
	station.tokens = minf(6.0,station.tokens + maxf(0,now-station.at)*.055)
	station.at = now
	if station.tokens < 1.0: return false
	var shift: int = serial - station.high
	if shift <= -Player.WINDOW: return false
	if shift > 0:
		station.seen = (int(station.seen)<<mini(shift,Player.WINDOW)) & ((1<<Player.WINDOW)-1)
		station.high = serial
	var bit := 1<<maxi(0,-shift)
	if station.seen & bit: return false
	station.seen |= bit
	station.tokens -= 1.0
	return true

func _route(sender: int, serial: int, channel: int, frame: PackedByteArray, now: int) -> void:
	if not Codec.valid(frame) or not _stations.has(sender) or not game.crew.has(sender): return
	var station: Dictionary = _stations[sender]
	if not station.microphone or (channel!=LOCAL and channel!=station.channel): return
	if not _admit(station,serial,now): return
	var point: Vector3 = game.peer_position(sender)
	if not point.is_finite(): return
	var radius := RADIO_RANGE if channel else TALK_RANGE
	for id: int in _stations:
		if id == sender or not game.crew.has(id): continue
		var listener: Dictionary = _stations[id]
		if not listener.listen or (channel and listener.channel!=channel): continue
		var ear: Vector3 = game.peer_position(id)
		if not ear.is_finite() or ear.distance_squared_to(point) >= radius*radius: continue
		if id==1: _receive(sender,serial,channel,frame,now)
		elif game.peer_keys.has(id): relay.rpc_id(id,sender,serial,channel,frame)

@rpc("authority","call_remote","unreliable",3)
func relay(sender: int, serial: int, channel: int, frame: PackedByteArray) -> void:
	if game.passenger and game.playing and multiplayer.get_remote_sender_id()==1:
		_receive(sender,serial,channel,frame,Time.get_ticks_msec())

func _receive(sender: int, serial: int, channel: int, frame: PackedByteArray, now: int) -> void:
	if not _listening() or sender==multiplayer.get_unique_id() or not game.crew.has(sender): return
	if channel != LOCAL and channel != options.channel: return
	if not Codec.valid(frame) or serial<=0 or serial>2147483647: return
	if _speakers.has(sender) and _speakers[sender].channel!=channel:
		if serial<=_speakers[sender]._high: return
		_stop_player(sender)
	if not _speakers.has(sender):
		var player := Player.new()
		player.setup(self,sender,channel)
		_speakers[sender] = player
		_next_status = 0
	if _speakers[sender].enqueue(serial,frame,now): accepted += 1

static func local_gain(distance: float, engine: float, wind: float) -> float:
	var falloff := (1.0-smoothstep(14.0,TALK_RANGE,distance))*minf(1.0,2.4/maxf(distance,2.4))
	return falloff*db_to_linear(-6.0*clampf(engine,0,1)-5.0*clampf(wind,0,1))

static func radio_noise(distance: float, wind: float, overlap: bool) -> float:
	return clampf(smoothstep(300,RADIO_RANGE,distance)*.83+wind*.18+(.46 if overlap else 0.0),0,1)

func _mix(now: int) -> void:
	var local := multiplayer.get_unique_id()
	var ear: Vector3 = game.peer_position(local)
	if not ear.is_finite(): return
	var car = game.car
	var wind: float = game.world.environment_sample.get("wind",0.0)
	var engine := 0.0
	if car.vehicle_state.engine in ["running","idle"]:
		var load_factor := maxf(car._engine_load,clampf(absf(car.speed)/33.0,0,1))
		engine = (1.0-smoothstep(2.0,13.0,ear.distance_to(car.global_position))) * lerpf(.4,1.0,load_factor)
	if not game.peer_walking(local):
		var opening: float = car.vehicle_state.windows.max()
		wind = clampf(wind*(.2+.8*opening)+absf(car.speed)*opening/30.0,0,1)
	var talkers := 1 if _key=="rw_walkie" else 0
	for stream: Player in _speakers.values():
		if stream.channel and now-stream.last_at<100: talkers+=1
	for peer: int in _speakers.keys():
		var speaker: Player = _speakers[peer]
		if not game.crew.has(peer) or now-speaker.last_at>Player.EXPIRE_MS:
			_stop_player(peer)
			continue
		var point: Vector3 = game.peer_position(peer)
		var distance := ear.distance_to(point)
		var radio := speaker.channel>0
		if not point.is_finite() or distance>=(RADIO_RANGE if radio else TALK_RANGE):
			_stop_player(peer)
			continue
		var noise := radio_noise(distance,wind,talkers>1) if radio else 0.0
		var gain := 1.0-.54*noise if radio else local_gain(distance,engine,wind)
		if not radio and game.peer_walking(local)!=game.peer_walking(peer): gain *= .72
		var mouth := point+Vector3.UP*(1.54 if game.peer_walking(peer) else 1.22)
		speaker.pump(now,mouth,gain*options.volume*.01,noise)

func _status(now: int) -> void:
	if game.page != "" or _overlay or game.interaction.is_menu_open():
		if _hud.visible: _hud.hide()
		return
	if _hud.visible and now < _next_status: return
	_next_status = now + (55 if _key else 150)
	var channel := tr(frequency(options.channel))
	var status := PackedStringArray()
	if _key:
		status.append(tr("Передаю") + "  ·  " + (channel if _key=="rw_walkie" else tr("Рядом")))
	elif not options.microphone:
		status.append(tr("Микрофон выкл.") + "  ·  " + channel)
	else:
		status.append("%s  %s  ·  %s  %s" % [game._binding("rw_voice"),tr("Рядом"),game._binding("rw_walkie"),channel])
	if not _listening():
		status.append(tr("Голоса выключены"))
	else:
		for peer: int in _speakers:
			var speaker: Player = _speakers[peer]
			var kind := tr("Рация") if speaker.channel else tr("Рядом")
			status.append(kind+"  ·  "+str(game.crew.get(peer,{}).get("title","")).left(18))
	_hud.update_status("\n".join(status),not _key.is_empty(),not _speakers.is_empty(),_meter)

func _process(dt: float) -> void:
	if not _connected():
		if _published or _key or _speakers or _hud.visible: reset()
		return
	if not _published: _announce()
	var now := Time.get_ticks_msec()
	if _key:
		_meter = maxf(0.0,_meter-dt*1.6)
		_capture(now)
	if not _speakers.is_empty(): _mix(now)
	_status(now)
