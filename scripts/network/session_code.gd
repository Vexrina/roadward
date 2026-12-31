extends Node

const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const PORT := 27845
const PROTOCOL := "roadward-trip-v7"
const QUERY := PROTOCOL+"?"
const REPLY := PROTOCOL+"!"
signal found(address: String)
signal expired
var code := ""
var _socket := PacketPeerUDP.new()
var _hosting := false
var _remaining := 0.0
var _retry := 0.0

static func generate() -> String:
	var result := ""
	for byte in Crypto.new().generate_random_bytes(6): result += LETTERS[byte%LETTERS.length()]
	return result

static func valid(value: String) -> bool:
	if value.length()!=6: return false
	for c in value:
		if c not in LETTERS: return false
	return true

func close() -> void:
	_socket.close()
	code = ""
	set_process(false)

func host() -> bool:
	close()
	if _socket.bind(PORT,"0.0.0.0")!=OK: return false
	_hosting = true
	code = generate()
	set_process(true)
	return true

func search(value: String) -> bool:
	close()
	if not valid(value) or _socket.bind(0,"0.0.0.0")!=OK: return false
	_hosting = false
	code = value
	_socket.set_broadcast_enabled(true)
	_remaining = 5
	_retry = 0
	set_process(true)
	return true

func _process(delta: float) -> void:
	if code.is_empty(): return
	if not _hosting:
		_remaining -= delta
		_retry -= delta
		if _remaining<=0:
			close()
			expired.emit()
			return
		if _retry<=0:
			_retry = 0.75
			for address in ["127.0.0.1","255.255.255.255"]:
				_socket.set_dest_address(address,PORT)
				_socket.put_packet((QUERY+code).to_utf8_buffer())
	for i in mini(_socket.get_available_packet_count(),16):
		var raw := _socket.get_packet()
		if raw.size()!=QUERY.length()+6: continue
		var text := raw.get_string_from_ascii()
		var address := _socket.get_packet_ip()
		if _hosting and text==QUERY+code:
			_socket.set_dest_address(address,_socket.get_packet_port())
			_socket.put_packet((REPLY+code).to_utf8_buffer())
		elif not _hosting and text==REPLY+code:
			close()
			found.emit(address)
			return

func _exit_tree() -> void:
	close()
