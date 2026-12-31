extends "res://tests/camp_drive.gd"

var route: Array[String] = ["approach","main"]
var leg := 0
var mounted := false
var cpu_peak := 0
var junction_peak := 0
var chunks := 0
var pre_draw := 0
var post_draw := 0
var physics_begin := 0

func _before_draw() -> void:
	pre_draw = Time.get_ticks_usec()

func _after_draw() -> void:
	post_draw = Time.get_ticks_usec()

func _record(key: Vector2i, costs: Dictionary) -> void:
	mounted = true
	chunks += 1
	cpu_peak = maxi(cpu_peak,costs.cpu)
	junction_peak = maxi(junction_peak,costs.junction)
	if costs.cpu>40000 or costs.junction>15000 or costs.scene>16000:
		print("chunk=",key," us=",costs)

func _steer() -> void:
	if not physics_begin: physics_begin = Time.get_ticks_usec()
	var graph = game.world.graph
	var curve: Curve3D = graph.curves[route[leg]]
	var point := Vector3(car.position.x,0,car.position.z)
	var arc := curve.get_closest_offset(point)
	var ahead := clampf(car.speed*.52 + 3,5,16)
	var remaining := curve.get_baked_length()-arc
	var goal := curve.sample_baked(minf(arc+ahead,curve.get_baked_length()))
	if remaining<ahead:
		if leg+1==route.size(): route.append("trunk/%d" % leg)
		if not graph.ensure_edge(route[leg+1]):
			require(false,"Missing road "+route[leg+1])
			return
		var next: Curve3D = graph.curves[route[leg+1]]
		goal = next.sample_baked(ahead-remaining)
		if remaining<.8: leg += 1
	var delta := goal-point
	var steer := -angle_difference(car.rotation.y,atan2(-delta.x,-delta.z))*2.0
	control("rw_left",-steer)
	control("rw_right",steer)
	var cap := 10.0 if remaining<57 or arc<18 else 25.0
	control("rw_gas",float(car.speed<cap))
	control("handbrake_toggle",float(car.speed>cap+1))

func _row(stage: String, data: Array[float]) -> void:
	if not require(not data.is_empty(),stage): return
	data.sort()
	print("| %s | %d | %.2f | %.2f | %.2f | %.2f |" % [stage,data.size(),data[ceili(data.size()*.5)-1],data[ceili(data.size()*.95)-1],data[ceili(data.size()*.99)-1],data[-1]])

func scenario() -> void:
	if not require(DisplayServer.get_name()!="headless","Frame benchmark requires a display"): return
	var seconds := 300
	var laps := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="): seconds = clampi(int(arg.get_slice("=",1)),5,1800)
		elif arg.begins_with("--laps="): laps = clampi(int(arg.get_slice("=",1)),1,6)
	game.set_quality(0,false)
	if "--dusk" in OS.get_cmdline_user_args():
		for i in 45: await RenderingServer.frame_post_draw
	for lap in laps:
		if lap>0:
			game.set_physics_process(false)
			game.journey.new_game(false)
		await _measure(seconds,lap)
		if failed: break

func _start_at_dusk() -> void:
	var graph = game.world.graph
	var edge := "trunk/30"
	if not require(graph.ensure_edge(edge),"Dusk route"): return
	var curve: Curve3D = graph.curves[edge]
	var lo := 0.0
	var hi := curve.get_baked_length()
	for i in 20:
		var middle := (lo+hi)*.5
		if -curve.sample_baked(middle).z<38160: lo = middle
		else: hi = middle
	var p := curve.sample_baked(lo)
	var forward := curve.sample_baked(lo+1)-p
	game.journey.distance = -p.z
	game.journey.car_x = p.x
	game.journey.hour = 20.93
	game.journey.elapsed = game.journey.hour-6.25
	game.journey.route_pose = {"edge_id":edge,"arc_m":lo,"heading":atan2(-forward.x,-forward.z),"lateral_m":0.0,"direction":1}
	route.resize(2)
	for i in range(1,31): route.append("trunk/%d"%i)
	leg = route.size()-1

func _measure(seconds: int, lap: int) -> void:
	leg = 0
	chunks = 0
	cpu_peak = 0
	junction_peak = 0
	mounted = false
	physics_begin = 0
	game.journey.route_seed = 107
	game.journey.vehicle_id = "wagon"
	var dusk := "--dusk" in OS.get_cmdline_user_args()
	if dusk: _start_at_dusk()
	game.begin()
	if dusk: car.speed = 25.0
	game.set_physics_process(true)
	RenderingServer.render_loop_enabled = false
	for i in 45:
		RenderingServer.force_draw()
		await process_frame
	print("Drive display=",DisplayServer.get_name()," size=",root.size," start=",car.position," seconds=",seconds)
	print("Window position=",root.position," mode=",root.mode," cap=",Engine.max_fps)
	var focused := 0
	var start_distance: float = car.distance
	var headlights: bool = car._lights[0].visible
	var saw_dusk := false
	var frames: Array[float] = []
	var shifts: Array[float] = []
	var trace := PackedVector3Array()
	var stages := PackedVector3Array()
	var record := "--trace" in OS.get_cmdline_user_args()
	var warm := 0
	var min_contacts := 4
	game.world.stream_peak_usec = 0
	game.world.stream_over_budget = 0
	var last := Time.get_ticks_usec()
	var start := last
	game.world.chunk_ready.connect(_record)
	physics_frame.connect(_steer)
	RenderingServer.frame_pre_draw.connect(_before_draw)
	RenderingServer.frame_post_draw.connect(_after_draw)
	while not failed and last-start<seconds*1000000:
		var busy: bool = game.world.streaming()
		RenderingServer.force_draw()
		var submitted := Time.get_ticks_usec()
		await process_frame
		if pre_draw<last or post_draw<pre_draw:
			require(false,"Missing rendered frame")
			break
		var now := Time.get_ticks_usec()
		var dt := (now-last)*.001
		if headlights != car._lights[0].visible:
			headlights = car._lights[0].visible
			saw_dusk = saw_dusk or headlights
			print("Headlights enabled=",headlights," d=",car.distance," hour=",game.journey.hour," frame_ms=",dt)
		var stream: bool = busy or mounted or game.world.streaming()
		frames.append(dt)
		var active := root.has_focus()
		if active: focused += 1
		if stream: shifts.append(dt)
		if record:
			trace.append(Vector3(car.distance,float(stream),float(active)))
			# CPU wall-clock intervals, not a GPU timer. If no physics tick
			# occurred, the next process frame ends the wait.
			var resumed := physics_begin if physics_begin else now
			stages.append(Vector3(post_draw-pre_draw,resumed-submitted,now-resumed)*.001)
		min_contacts = mini(min_contacts,car.wheel_contacts)
		if dt>33:
			print("slow d=",car.distance," total=",dt," speed=",car.speed," streaming=",stream,
				" draw_ms=",(post_draw-pre_draw)*.001," before_draw_ms=",(pre_draw-last)*.001,
				" submit_ms=",(submitted-post_draw)*.001,
				" wait_ms=",((physics_begin if physics_begin else now)-submitted)*.001,
				" physics_ms=",(now-physics_begin)*.001 if physics_begin else 0,
				" draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		mounted = false
		physics_begin = 0
		last = now
		if now-start>(warm+1)*30000000:
			warm += 1
			print("progress seconds=",warm*30," d=",car.distance," leg=",leg," fuel=",game.journey.fuel,
				" frames=",frames.size()," contacts=",min_contacts," chunks=",chunks," cpu_ms=",cpu_peak*.001,
				" junction_ms=",junction_peak*.001," static_mb=",Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.0)
	RenderingServer.frame_pre_draw.disconnect(_before_draw)
	RenderingServer.frame_post_draw.disconnect(_after_draw)
	RenderingServer.render_loop_enabled = true
	physics_frame.disconnect(_steer)
	game.world.chunk_ready.disconnect(_record)
	for key in ["rw_left","rw_right","rw_gas","handbrake_toggle"]: control(key,0)
	if record:
		var path := "user://frames-%d-%d.csv" % [OS.get_process_id(),lap+1]
		var file := FileAccess.open(path,FileAccess.WRITE)
		if require(file!=null,"Trace CSV"):
			file.store_line("metres,streaming,frame_ms,focused,draw_ms,wait_ms,physics_ms")
			for i in frames.size():
				file.store_line("%.2f,%d,%.3f,%d,%.3f,%.3f,%.3f"%[trace[i].x,int(trace[i].y),frames[i],
					int(trace[i].z),stages[i].x,stages[i].y,stages[i].z])
			file.close()
			print("Trace CSV ",ProjectSettings.globalize_path(path))
	_row("frame",frames)
	print("Focused frames=",focused,"/",frames.size())
	if seconds>=15: _row("stream frame",shifts)
	print("Main queue peak_ms=",game.world.stream_peak_usec*.001," over_budget=",game.world.stream_over_budget)
	print("Drive metres=",car.distance," contacts=",min_contacts," chunks=",chunks," cpu_ms=",cpu_peak*.001," junction_ms=",junction_peak*.001)
	require(min_contacts==4 and car.distance-start_distance>seconds*15-80,"Drive lost road or stopped")
	if dusk and seconds>=12: require(saw_dusk,"Headlights did not switch on at sunset")
