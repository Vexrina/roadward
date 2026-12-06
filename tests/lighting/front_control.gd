extends Node3D
## Open this scene to compare the same 08:15 sky with a clear, west or east front.
const Cycle = preload("res://scripts/world/lighting/day_cycle.gd")
var cycle := Cycle.new()
var preset := 0

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	add_child(env)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	add_child(cycle)
	cycle.setup(env.environment, sun)
	cycle.set_quality(1)
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(0, 1.65, 8)
	camera.rotation.x = deg_to_rad(13.0)
	camera.fov = 77.0
	var ground := BoxMesh.new()
	ground.size = Vector3(500, 0.1, 500)
	add_mesh(ground, Vector3.ZERO, Color("#8c8464"))
	for i in 4:
		var post := BoxMesh.new()
		post.size = Vector3(0.35, 2.4, 0.35)
		add_mesh(post, Vector3(i*2-3, 1.25, -i*8), Color("#e3c9a8"))
	set_preset(0)
	if "--verify-sky" in OS.get_cmdline_user_args(): verify.call_deferred()

func add_mesh(mesh: Mesh, point: Vector3, color: Color) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = point
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	instance.material_override = material
	add_child(instance)

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and not event.is_echo() and event.keycode in [KEY_1,KEY_2,KEY_3]:
		set_preset(event.keycode - KEY_1)

func set_preset(index: int) -> void:
	preset = index
	cycle.sync(8.25, 4, "Ясно")
	cycle.set_front(Vector2(-0.88 if preset == 1 else 0.88, -0.5), 0.0 if preset == 0 else 1.0)

func verify() -> void:
	var direction: Vector3 = cycle.material.get_shader_parameter("solar_direction")
	var aligned := direction.dot(cycle.sun.global_basis.z.normalized()) > 0.99999
	cycle.sync(23.999, 4, "Ясно")
	var before := cycle.sun.basis.z
	var phase: Vector2 = cycle.material.get_shader_parameter("phase_light")
	var fog := cycle.environment.fog_light_color
	cycle.sync(0.001, 5, "Ясно")
	var next_phase: Vector2 = cycle.material.get_shader_parameter("phase_light")
	var after := cycle.environment.fog_light_color
	var continuous := before.distance_to(cycle.sun.basis.z) < 0.001 and phase.distance_to(next_phase) < 0.001 and Vector3(fog.r, fog.g, fog.b).distance_to(Vector3(after.r, after.g, after.b)) < 0.001
	if not aligned or not continuous:
		push_error("Sky alignment=%s midnight direction delta=%s phase delta=%s fog before=%s after=%s" % [aligned, before.distance_to(cycle.sun.basis.z), phase.distance_to(next_phase), fog, after])
		get_tree().quit(1)
		return
	if DisplayServer.get_name() != "headless":
		var folder := ProjectSettings.globalize_path("res://dist/lighting")
		DirAccess.make_dir_recursive_absolute(folder)
		for i in 3:
			set_preset(i)
			if not await capture(folder.path_join("front_%d_0815_medium.png" % i)):
				get_tree().quit(1)
				return
		var camera := get_viewport().get_camera_3d()
		for day: int in [-1, 0, 7]:
			var sunrise := day < 0
			cycle.sync(7.0 if sunrise else 22.5, maxi(day, 0), "Ясно")
			var light := cycle.sun if sunrise else cycle.moon
			camera.look_at(camera.position + light.basis.z)
			camera.fov = 52.0
			var label := "sun_0700_medium" if sunrise else "moon_2230_day_%d_medium" % day
			if not await capture(folder.path_join(label + ".png")):
				get_tree().quit(1)
				return
	print("Sky cycle verified: matching light and disc direction, continuous midnight and lunar phase.")
	get_tree().quit()

func capture(path: String) -> bool:
	for frame in 20: await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image().save_png(path) == OK
