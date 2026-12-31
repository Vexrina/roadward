extends RefCounted
## Godot 4.7's direct microphone API never routes the input to the speakers.
## This is the only object that opens the OS device. Tests supply a fake source.

var active := false
var frame_size := 0
var _partial := PackedVector2Array()
var _device

func _init(device = AudioServer) -> void:
	_device = device

func start() -> bool:
	if active: return true
	if not ProjectSettings.get_setting("audio/driver/enable_input",false): return false
	if _device == AudioServer and (DisplayServer.get_name()=="headless" or AudioServer.get_driver_name()=="Dummy"): return false
	if _device.set_input_device_active(true) != OK: return false
	active = true
	var rate: float = _device.get_input_mix_rate()
	if not is_finite(rate) or rate<8000 or rate>192000:
		stop()
		return false
	frame_size = roundi(rate / 50.0)
	# Never transmit samples left from a previous key press.
	var stale: int = _device.get_input_frames_available()
	if stale > 0: _device.get_input_frames(stale)
	return true

func pull() -> PackedVector2Array:
	if active:
		var count: int = _device.get_input_frames_available()
		if count > frame_size * 3:
			# Recover from a slow frame without replaying an old conversation.
			_device.get_input_frames(count - frame_size * 3)
			_partial.clear()
		if count > 0:
			_partial.append_array(_device.get_input_frames(mini(count,frame_size-_partial.size())))
			if _partial.size()==frame_size:
				var full := _partial
				_partial = PackedVector2Array()
				return full
	return PackedVector2Array()

func stop() -> void:
	if active: _device.set_input_device_active(false)
	active = false
	frame_size = 0
	_partial.clear()
