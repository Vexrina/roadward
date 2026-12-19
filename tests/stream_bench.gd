extends SceneTree

const World := preload("res://scripts/world/world.gd")
const SEEDS := [107,63,932,17,520,14,10,37,556,88]
var stages := {}
var frames: Array[float] = []
var shifts: Array[float] = []
var last := 0
var changed := false
var failed := false

func _init() -> void:
	call_deferred("_run")

func _record(_key: Vector2i, costs: Dictionary) -> void:
	changed = true
	for stage: String in costs:
		if not stages.has(stage): stages[stage] = []
		stages[stage].append(costs[stage]*0.001)

func _row(label: String, data: Array) -> void:
	if data.is_empty():
		failed = true
		return
	data.sort()
	print("| %s | %d | %.2f | %.2f | %.2f | %.2f |" % [label,data.size(),data[ceili(data.size()*.5)-1],data[ceili(data.size()*.95)-1],data[ceili(data.size()*.99)-1],data[-1]])

func _run() -> void:
	var world := World.new()
	root.add_child(world)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.current = true
	world.day_cycle.set_quality(0)
	var options := OS.get_cmdline_user_args()
	var peak_memory := 0.0
	var render := DisplayServer.get_name()!="headless"
	if render: RenderingServer.render_loop_enabled = false
	var live := "--realtime" in options
	var camp := "--camp" in options
	var hour := 23.0 if "--night" in options else 9.0
	var limit := 2600.0 if camp else 6000.0
	print("renderer=",DisplayServer.get_name()," size=",root.size," realtime=",live)
	for seed_value: int in SEEDS:
		stages.clear()
		shifts.clear()
		frames.clear()
		world.configure(seed_value,false)
		var distance := 2225.0 if camp else 0.0
		var initial_x: float = world.graph.center_x(distance,"trunk/1") if camp else 0.0
		world.update_world(distance,0,hour,initial_x)
		camera.position = Vector3(initial_x,world.ground_height(initial_x,-distance)+2.5,-distance)
		if render:
			for i in 12:
				await process_frame
				RenderingServer.force_draw()
		world.chunk_ready.connect(_record)
		world.stream_peak_usec = 0
		world.stream_over_budget = 0
		var hits := world._builder.strip_hits
		last = Time.get_ticks_usec()
		var deadline := last+350000000
		while distance<=limit or world.streaming():
			var d := minf(limit,distance)
			var graph := world.graph
			var edge := graph.legacy_edge(graph.highway_node(d/graph.CELL),"main")
			var x := graph.center_x(d,edge)
			var busy := world.streaming()
			var cpu_start := Time.get_ticks_usec()
			world.stream_world(d,0,hour,x)
			busy = busy or world.streaming()
			camera.position = Vector3(x,world.ground_height(x,-d)+2.5,-d)
			var simulation := Time.get_ticks_usec()
			if render: RenderingServer.force_draw()
			var drawn := Time.get_ticks_usec()
			await process_frame
			peak_memory = maxf(peak_memory,Performance.get_monitor(Performance.MEMORY_STATIC))
			var now := Time.get_ticks_usec()
			var dt := (now-last)*0.001
			if dt>33:
				print("slow seed=",seed_value," d=",d," total=",dt," simulation=",(simulation-last)*.001,
					" render=",(drawn-simulation)*.001," remaining=",(now-drawn)*.001," streaming=",busy or changed,
					" prepare=",(simulation-cpu_start)*.001," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			frames.append(dt)
			if busy or changed: shifts.append(dt)
			changed = false
			last = now
			if now>deadline:
				push_error("Streaming timeout")
				failed = true
				break
			if live: distance += dt*.025
			elif not world.streaming(): distance += 125
		world.chunk_ready.disconnect(_record)
		for key: Vector2i in world._requested:
			if world._active.get(key)!=world._requested[key]:
				push_error("Stale terrain %s" % key)
				failed = true
		print("Reused strips ",world._builder.strip_hits-hits)
		print("Seed ",seed_value)
		print("Main queue peak_ms=",world.stream_peak_usec*.001," over_budget=",world.stream_over_budget)
		_row("frame",frames)
		_row("stream frame",shifts)
		for stage: String in stages: _row(stage,stages[stage])
		if "--one" in options: break
	print("Peak static allocator MiB ",peak_memory/1048576)
	world.free()
	camera.free()
	await create_timer(.25).timeout
	quit(1 if failed else 0)
