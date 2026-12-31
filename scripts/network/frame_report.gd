extends RefCounted

## Optional local diagnostics for comparing the same drive on host, ENet and Steam.
## Measure wall time between rendered frames. Simulation delta can be clamped.
signal measure_rtt(sent_us: int)
const INTERVAL_US := 10_000_000
const PERIOD_US := 1_000_000
const COLUMNS := ["role","transport","elapsed_s","frames","p50_ms","p95_ms","max_ms","peak_mps",
	"last_sequence","resyncs","scope","cruise_frames","cruise_p95_ms","rtt_samples","rtt_p50_ms",
	"rtt_p95_ms","snapshots","sequence_gaps","join_ms"]
var path := ""
var _file: FileAccess
var _role := ""
var _transport := ""
var _last_us := 0
var _start_us := 0
var _window_us := 0
var _times := PackedFloat64Array()
var _max_speed := 0.0
var _resyncs := 0
var _sequence := -1
var _join_start := 0
var _join_ms := -1
var _sent := 0
var _next_ping := 0
var _last_packet := -1
var _packets := 0
var _gaps := 0
var _peak := 0.0
var _cruise := PackedFloat64Array()
var _rtt := PackedFloat64Array()
var _all := PackedFloat64Array()
var _all_cruise := PackedFloat64Array()
var _all_rtt := PackedFloat64Array()

func join_started() -> void:
	_join_start = Time.get_ticks_usec()
	_join_ms = -1

func seated() -> void:
	if _join_start>0: _join_ms = roundi((Time.get_ticks_usec()-_join_start)*.001)
	_join_start = 0

func received(sequence: int) -> void:
	if not _file or sequence<=_last_packet: return
	if _last_packet>=0: _gaps += sequence-_last_packet-1
	_packets += 1
	_last_packet = sequence

func pong(sent_us: int) -> void:
	if not _file or _role!="client" or sent_us<=0 or sent_us!=_sent: return
	var elapsed := Time.get_ticks_usec()-sent_us
	if elapsed>0: _rtt.append(elapsed*.001)
	_sent = 0

func begin(role: String, transport: String) -> void:
	finish()
	if "--network-report" not in OS.get_cmdline_user_args(): return
	_role = role
	_transport = transport
	path = "user://frames-%s-%s-%d-%d-%d.csv" % [role,transport,Time.get_unix_time_from_system(),OS.get_process_id(),Time.get_ticks_msec()]
	_file = FileAccess.open(path,FileAccess.WRITE)
	if not _file:
		push_warning("Unable to create local frame report")
		return
	_file.store_csv_line(COLUMNS)
	if role!="client": _join_ms = -1
	_next_ping = 0
	_sent = 0
	_last_packet = -1
	_packets = 0
	_gaps = 0
	_peak = 0.0
	_all.clear()
	_all_rtt.clear()
	_all_cruise.clear()
	_last_us = 0
	_start_us = 0
	_resyncs = 0
	_sequence = -1
	print("Frame report ",ProjectSettings.globalize_path(path))

func frame(speed: float, sequence: int, resets: int, driving_view := true) -> void:
	if not _file: return
	var now := Time.get_ticks_usec()
	if _role=="client" and now>=_next_ping:
		_next_ping = now+PERIOD_US
		_sent = now
		measure_rtt.emit(now)
	if _last_us > 0:
		var dt := (now-_last_us)*.001
		_times.append(dt)
		if driving_view and absf(absf(speed)-25.0)<=2.0: _cruise.append(dt)
	else:
		_window_us = now
		_start_us = now
	_last_us = now
	_max_speed = maxf(absf(speed),_max_speed)
	_sequence = sequence
	_resyncs = resets
	if now-_window_us >= INTERVAL_US: _write_window()

func elapsed_us() -> int:
	return _last_us-_start_us

static func _percentile(samples: PackedFloat64Array, p: float) -> String:
	return "" if samples.is_empty() else "%.3f"%samples[ceili(p*samples.size())-1]

func _write(scope: String, times: PackedFloat64Array, cruise: PackedFloat64Array, rtt: PackedFloat64Array, peak: float) -> void:
	if times.is_empty(): return
	times.sort()
	cruise.sort()
	rtt.sort()
	_file.store_csv_line([_role,_transport,"%.6f"%(elapsed_us()*.000001),str(times.size()),
		_percentile(times,.5),_percentile(times,.95),"%.3f"%times[-1],"%.2f"%peak,str(_sequence),
		str(_resyncs),scope,str(cruise.size()),_percentile(cruise,.95),str(rtt.size()),_percentile(rtt,.5),
		_percentile(rtt,.95),str(_packets),str(_gaps),str(_join_ms) if _join_ms>=0 else ""])
	_file.flush()

func _write_window() -> void:
	if _times.is_empty(): return
	# Compute the trip percentile over actual frames, never over window p95s.
	_all.append_array(_times)
	_all_cruise.append_array(_cruise)
	_all_rtt.append_array(_rtt)
	_peak = maxf(_peak,_max_speed)
	_write("window",_times,_cruise,_rtt,_max_speed)
	_window_us = _last_us
	_times.clear()
	_cruise.clear()
	_rtt.clear()
	_max_speed = 0.0

func finish() -> void:
	if not _file: return
	_write_window()
	_write("total",_all,_all_cruise,_all_rtt,_peak)
	_all.clear()
	_all_cruise.clear()
	_all_rtt.clear()
	_rtt.clear()
	_file.close()
	_file = null
