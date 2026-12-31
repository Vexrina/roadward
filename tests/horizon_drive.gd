extends SceneTree
## Render with --resolution 1280x720 --script res://tests/horizon_drive.gd -- --capture
## Add --motion to save a short real-time lateral pan under dist/horizon/.

const World := preload("res://scripts/world/world.gd")
const OUTPUT := "res://dist/horizon/"
var failed := false

func _init() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)

func _run() -> void:
	var world := World.new()
	root.add_child(world)
	var camera := Camera3D.new()
	camera.far = 600.0
	camera.near = 0.07
	root.add_child(camera)
	camera.make_current()
	var opts := OS.get_cmdline_user_args()
	var render := "--capture" in opts or "--motion" in opts
	if render:
		if DisplayServer.get_name() == "headless":
			push_error("A renderer is required for --capture or --motion")
			quit(1)
			return
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	world.update_world(305,0,9.0)
	await process_frame
	await process_frame
	check(world.atmosphere.fog_depth_end<camera.far,"The terrain edge must vanish before the far plane")
	for band in [world._north_band,world._south_band]:
		check(band.mesh!=null and band.get_child_count()==0,"Two visual-only terrain extensions")
		if band.mesh:
			var bounds: AABB = band.mesh.get_aabb()
			check(bounds.size.z>camera.far-2*world.CHUNK,"Far terrain reaches the clip plane")
	if render:
		var texture: Texture2D = world.day_cycle.material.get_shader_parameter("cloud_noise")
		check(texture.get_image().has_mipmaps(),"Cloud noise requires mipmap reimport")
	camera.position = Vector3(0,world.ground_height(0,-305)+1.55,-305)
	camera.look_at(camera.position+Vector3(.32,.08,-1.0))
	camera.reset_physics_interpolation()
	for hour in [6,12,22]:
		for weather: String in ["Ясно","Дождь","Туман"]:
			world.day_cycle.sync(hour,0,weather)
			var color: Color = world.day_cycle.material.get_shader_parameter("horizon")
			check(color.is_equal_approx(world.atmosphere.fog_light_color),"Sky and fog differ at %s h, %s" % [hour,weather])
			if render:
				for frame in 7: await RenderingServer.frame_post_draw
				var path := OUTPUT + "%02d-%s.png" % [hour,weather]
				check(root.get_texture().get_image().save_png(path)==OK,"Save "+path)
	if "--motion" in opts:
		world.day_cycle.sync(12.0,0,"Ясно")
		for frame in 100:
			var progress := frame/99.0
			camera.position.z = -307.0-progress*32.0
			camera.position.y = world.ground_height(0,camera.position.z)+1.55
			camera.rotation.y = -1.65 + progress*4.85
			camera.reset_physics_interpolation()
			await RenderingServer.frame_post_draw
			var path := OUTPUT+"pan-%03d.png" % frame
			check(root.get_texture().get_image().save_png(path)==OK,"Save "+path)
	print("Sky / haze 3x3 matrix ", "FAIL" if failed else "PASS")
	if render:
		world.ambience.sync(world.environment_sample,0.0,false)
		await create_timer(0.20).timeout
	else: await process_frame
	camera.free()
	world.free()
	await process_frame
	quit(1 if failed else 0)
