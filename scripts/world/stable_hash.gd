extends RefCounted

const OFFSET := -3750763034362895579
const PRIME := 1099511628211

static func of(value: Variant) -> int:
	if value is String or value is StringName:
		return _bytes(OFFSET, String(value).to_utf8_buffer())
	if value is PackedByteArray:
		return _bytes(OFFSET, value)
	if value is Vector2i:
		return _integer(_integer(OFFSET, value.x), value.y)
	if value is Vector3i:
		return _integer(_integer(_integer(OFFSET, value.x), value.y), value.z)
	if value is Array:
		var result := OFFSET
		for field: Variant in value:
			result = _integer(result, of(field))
		return result
	if value is int:
		return _integer(OFFSET, value)
	return _bytes(OFFSET, str(value).to_utf8_buffer())

static func _integer(result: int, value: int) -> int:
	# Two's complement, eight little-endian bytes on every platform.
	for i in 8:
		result = (result ^ (value & 255)) * PRIME
		value >>= 8
	return result

static func _bytes(result: int, bytes: PackedByteArray) -> int:
	for byte in bytes:
		result = (result ^ byte) * PRIME
	return result
