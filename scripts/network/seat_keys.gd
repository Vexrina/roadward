extends RefCounted

var path := "user://roadward_seats.cfg"
var _settings := ConfigFile.new()

static func issue() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func valid(value: Variant) -> bool:
	return value is String and value.length() == 32 and value.is_valid_hex_number(false) and value == value.to_lower()

func read(trip_id: String) -> String:
	if not valid(trip_id) or _settings.load(path) != OK: return ""
	var saved = _settings.get_value("rides",trip_id,"")
	return saved if valid(saved) else ""

func remember(trip_id: String, key: String) -> bool:
	if not valid(trip_id) or not valid(key): return false
	_settings.load(path)
	_settings.set_value("rides",trip_id,key)
	return _settings.save(path) == OK
