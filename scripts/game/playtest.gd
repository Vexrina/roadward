extends RefCounted

var _log: FileAccess
var _start := 0

func begin() -> void:
	_log = null
	if "--playtest" not in OS.get_cmdline_user_args(): return
	_start = Time.get_ticks_msec()
	var path := "user://playtest-%d-%d.csv" % [Time.get_unix_time_from_system(),_start]
	_log = FileAccess.open(path,FileAccess.WRITE)
	if not _log:
		push_warning("Playtest log unavailable")
		return
	_log.store_csv_line(["elapsed_seconds","event","stop_type"])
	record("start")

func record(event: String, stop_id := "") -> void:
	if not _log: return
	var seconds := float(Time.get_ticks_msec()-_start)*.001
	_log.store_csv_line(["%.2f"%seconds,event,stop_id.get_slice(":",0)])
	_log.flush()

func action(id: String, stop_id: String) -> void:
	if id in ["cook","tea"] or id.begins_with("kit/start/"): record("cook",stop_id)
	elif id in ["craft","workshop","garden","life_feeder"] or id.begins_with("kit/repair/"): record("craft",stop_id)
	elif id in ["wash","kit/wash"]: record("wash",stop_id)
