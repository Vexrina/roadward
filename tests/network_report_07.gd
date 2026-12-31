extends "res://tests/network.gd"
## Verify the optional local CSVs and a monotonic round trip over real ENet.
const Report := preload("res://scripts/network/frame_report.gd")

func _rows(path: String) -> Array:
	var f := FileAccess.open(path,FileAccess.READ)
	var result := []
	if not f: return result
	var header := f.get_csv_line()
	if header.size()!=Report.COLUMNS.size(): return result
	while f.get_position()<f.get_length():
		var cells := f.get_csv_line()
		if cells.size()!=header.size(): return []
		var row := {}
		for i in header.size(): row[header[i]]=cells[i]
		result.append(row)
	f.close()
	DirAccess.remove_absolute(path)
	return result

func _test() -> void:
	var report := Report.new()
	report.begin("solo","offline")
	if "--network-report" not in OS.get_cmdline_user_args():
		if not await _expect(func(): return report.path.is_empty(),"No data without opt-in",0): return
		print("PASS no unsolicited frame reports")
		quit()
		return
	# Uneven frame counts should not weight the short window and the long
	# window equally. Use deterministic samples to check the overall p95.
	report._times = PackedFloat64Array([93.0,94.0])
	report._cruise = report._times.duplicate()
	report._write_window()
	report._times.resize(98)
	report._times.fill(16.0)
	report._start_us = 1000000
	report._last_us = report._start_us + 1199999999
	report._cruise = report._times.duplicate()
	report._write_window()
	report.finish()
	var groups := _rows(report.path)
	if not await _expect(func(): return groups.size()==3 and groups.back().elapsed_s=="1199.999999","Never round a short run up to 20 minutes",0): return
	if not await _expect(func(): return groups.size()==3 and groups[0].scope=="window" and groups[2].scope=="total" and groups[2].cruise_p95_ms.to_float()==16 and groups[2].cruise_frames=="100" and groups[2].rtt_p50_ms.is_empty(),"Aggregate actual frames only",0): return
	var host := _game("Driver")
	var server := ENetMultiplayerPeer.new()
	server.set_bind_ip("127.0.0.1")
	var listening := server.create_server(0,1)
	if not await _expect(func(): return listening==OK,"Start local test",0): return
	host.multiplayer.multiplayer_peer = server
	host._begin_host()
	var guest := _game("Passenger")
	var client := ENetMultiplayerPeer.new()
	guest.frames.join_started()
	var connected := client.create_client("127.0.0.1",server.host.get_local_port())
	if not await _expect(func(): return connected == OK,"Attach local client",0): return
	guest.multiplayer.multiplayer_peer = client
	if not await _expect(func(): return guest.car.local_seat==1 and not guest.awaiting_snapshot,"Seated",14000): return
	if not await _expect(func(): return guest.frames._rtt.size()+guest.frames._all_rtt.size()>=2 and guest.frames._packets>12,"Measure RTT over ENet",15000): return
	var replies: int = guest.frames._rtt.size()+guest.frames._all_rtt.size()
	guest.frames.pong(-1)
	guest.frames.pong(0)
	var a: String = host.frames.path
	var b: String = guest.frames.path
	guest.disconnect_game("")
	host.disconnect_game("")
	var driver := _rows(a)
	var rider := _rows(b)
	if not await _expect(func(): return not driver.is_empty() and not rider.is_empty(),"Final rows flushed",0): return
	var h: Dictionary = driver.back()
	var g: Dictionary = rider.back()
	if not await _expect(func(): return h.role=="host" and h.transport=="enet" and h.join_ms.is_empty() and h.rtt_p50_ms.is_empty(),"Host does not claim a client RTT",0): return
	if not await _expect(func(): return g.scope=="total" and g.role=="client" and g.transport=="enet" and g.join_ms.to_float()>0 and g.rtt_samples.to_int()==replies and g.rtt_p50_ms.to_float()>0 and g.snapshots.to_int()>10 and g.resyncs=="0","Real packet and join diagnostics",0): return
	if not await _expect(func(): return g.cruise_frames=="0" and g.cruise_p95_ms.is_empty(),"Parked frames are not cruising",0): return
	print("ENet join ms=",g.join_ms," RTT median ms=",g.rtt_p50_ms," snapshots=",g.snapshots)
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	await process_frame
	print("PASS opt-in frame diagnostics")
	quit()
