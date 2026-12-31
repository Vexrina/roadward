extends SceneTree
## Five minutes at 60 physics ticks/s. Pass -- --capture with --fixed-fps 30
## and --write-movie to record the same run and export the displacement trace.

const World := preload("res://scripts/world/world.gd")
const Resident := preload("res://scripts/station/resident.gd")
const DT := 1.0 / 60.0
const TICKS := 300 * 60
var failures := 0

func _init() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	push_error(message)

func _run() -> void:
	var recording := "--capture" in OS.get_cmdline_user_args()
	var world := World.new()
	# The fixture advances actors by hand, without a real-time audio mixer.
	world.hide()
	root.add_child(world)
	world.show()
	var site := World.StopSite.new()
	site.world = world
	world.add_child(site)
	site.box(Vector3(0,-0.05,0), Vector3(24,0.1,18), Color("#ac9b74"))
	site.box(Vector3(0,1.35,-3), Vector3(10,2.7,0.1), Color("#456759"))
	for i in range(-9,10):
		site.box(Vector3(i * 0.45,1.35,-2.91), Vector3(0.018,2.7,0.1), Color("#39594c"))
	for y in [0.12,2.42]:
		site.box(Vector3(0,y,-2.9), Vector3(10,0.14,0.18), Color("#e4c990"))
	site.finish()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 58
	camera.position = Vector3(0,1.25,2.7)
	camera.make_current()
	var people: Array[Resident] = []
	for i in 3:
		var coat: Color = [Color("#ac5035"),Color("#e9b151"),Color("#446688")][i]
		var at := Vector3((i - 1) * 1.25,0,0)
		var body := site.resident(at,"traveler",PackedVector3Array(),coat)
		var actor: Resident = body.get_parent()
		actor.set_physics_process(false)
		actor.follow_schedule(at)
		actor.use_navigation()
		people.append(actor)
	# Submit the small stage before the synchronous, accelerated test can free it.
	await process_frame
	await process_frame
	var middle := people[1]
	middle._physics_process(DT)
	_check(middle.speaking, "Stop at conversation distance")
	camera.position = Vector3(0,0,3.8)
	for i in 240:
		camera.position.z = 3.9 + 0.1 * sin(i * 0.6)
		middle._physics_process(DT)
	_check(middle.speaking, "Conversation latched across the old 3.9 m boundary")
	camera.position.z = 4.5
	middle.follow_schedule(Vector3(0,0,-1))
	for i in 10: middle._physics_process(DT)
	_check(not middle.speaking and not middle._walking, "Resume after 4.4 m with delayed walk pose")
	for i in 24: middle._physics_process(DT)
	_check(middle._walking and middle._tree.active and absf(middle.legs[0].rotation.x) > 0.01,
		"AnimationTree advances the walk cycle")
	var facing := middle.rotation.y
	middle._face(Vector3(0.05,0.0,0.01), 6.0, 0.1)
	_check(is_equal_approx(facing, middle.rotation.y), "No heading from near-zero offset")
	camera.position = Vector3(0,0,160)
	middle.follow_schedule(Vector3(12,0,1))
	_check(middle.position == Vector3(12,0,1), "Distant schedule applied")
	camera.position = Vector3(0,1.25,2.7)
	middle.follow_schedule(Vector3.ZERO, true)
	var maximum := 0.0
	var idle_max := 0.0
	var paused := [0,0,0]
	var walked := [0,0,0]
	var trace: FileAccess
	var caption := Label.new()
	if recording:
		trace = FileAccess.open("user://resident_motion.csv", FileAccess.WRITE)
		trace.store_line("tick,actor,step_m,conversation")
		root.add_child(caption)
		caption.position = Vector2(16,12)
		caption.add_theme_constant_override("outline_size",5)
		caption.add_theme_font_size_override("font_size",24)
	for tick in TICKS:
		if recording: await physics_frame
		var t := tick * DT
		camera.position.z = 3.95 - cos(t * TAU / 15.0) * 1.25
		camera.look_at(Vector3(0,1,0))
		for i in 3:
			var actor := people[i]
			var before := actor.position
			actor.follow_schedule(Vector3((i - 1) * 1.25 + 0.27 * sin(t*1.2+i),0,0.2 * sin(t*1.4-i)))
			actor._physics_process(DT)
			var step := before.distance_to(actor.position)
			maximum = maxf(step, maximum)
			if actor.speaking:
				paused[i] += 1
				idle_max = maxf(step, idle_max)
			elif step > 0.0:
				walked[i] += 1
			if trace: trace.store_line("%d,%d,%.8f,%d" % [tick,i,step,int(actor.speaking)])
		if recording and tick % 2:
			caption.text = "%02d:%02d   ·   В покое до %.2f см" % [int(t/60.0), int(t)%60, idle_max * 100]
	if trace: trace.close()
	else: caption.free()
	_check(idle_max <= 0.02, "Less than 2 cm per idle frame")
	_check(maximum <= Resident.WALK_SPEED * DT + 0.00001, "Physics-tick walk limit")
	_check(paused.min() > 1000 and walked.min() > 1000, "All three actors pause and walk")
	print("300 s × 3 residents, 60 Hz. In conversation ",paused,", moving ",walked,
		", peak idle step ",idle_max," m, peak moving step ",maximum," m. Failures ",failures)
	world.free()
	camera.free()
	await process_frame
	quit(1 if failures else 0)
