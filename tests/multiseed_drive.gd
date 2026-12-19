extends SceneTree

const World := preload("res://scripts/world/world.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
const SEEDS := [107,63,932,17,520,14,10,37,556,88,209,124,740,42,316,5,14_400,620,74,430]
const ROUTE := ["approach","main","trunk/1","trunk/2","trunk/3","trunk/4","trunk/5"]
const STEP := 1.0/60.0
const LENGTH := 6000.0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var failures := 0
	var seeds := SEEDS.duplicate()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): seeds = [arg.trim_prefix("--seed=").to_int()]
	for value in seeds:
		if not await _drive(value): failures += 1
	quit(1 if failures else 0)

func _drive(value: int) -> bool:
	var world := World.new()
	world.configure(value,false)
	root.add_child(world)
	var car := Vehicle.new()
	car.road_world = world
	root.add_child(car)
	car.reset_pose(0.0)
	var leg := 0
	var min_gap := INF
	var contacts := 4
	var peak_roll := 0.0
	var driven := 0.0
	var error_at := -1.0
	var gap_at := 0.0
	var last := Vector2i.MAX
	for tick in 60*420:
		var cell := Vector2i(roundi(car.position.x/250.0),floori(car.distance/world.CHUNK))
		if cell != last:
			last = cell
			world.update_world(car.distance,0,9.0,car.position.x)
			await physics_frame
			car.set_environment_sample(world.environment_sample)
		var curve: Curve3D = world.graph.curves[ROUTE[leg]]
		var point := Vector3(car.position.x,0,car.position.z)
		var arc := curve.get_closest_offset(point)
		var ahead := clampf(car.speed*.52 + 3,5,16)
		var remaining := curve.get_baked_length()-arc
		var goal := curve.sample_baked(minf(arc+ahead,curve.get_baked_length()))
		if remaining < ahead and leg+1 < ROUTE.size():
			var next: Curve3D = world.graph.curves[ROUTE[leg+1]]
			goal = next.sample_baked(ahead-remaining)
			if remaining < .8: leg += 1
		var delta := goal-point
		var steer := -angle_difference(car.rotation.y,atan2(-delta.x,-delta.z))*2.0
		var cap := 10.0 if remaining < 57 or arc < 18 else 25.0
		car._advance(STEP,float(car.speed<cap),float(car.speed>cap+1),clampf(steer,-1,1))
		car._update_camera(STEP,true)
		var eye := car._camera.global_position
		var gap: float = eye.y - world.surface_at(eye.x,eye.z).height
		if gap < min_gap: gap_at = driven
		min_gap = minf(min_gap,gap)
		contacts = mini(contacts,car.wheel_contacts)
		if absf(car.actual_steer_angle) < deg_to_rad(1):
			peak_roll = maxf(peak_roll,absf(rad_to_deg(car._body.rotation.z)))
		if error_at < 0 and (contacts < 4 or min_gap < .5 or peak_roll > 6): error_at = driven
		driven += car.traveled_length
		if driven >= LENGTH: break
	var ok := driven >= LENGTH and contacts == 4 and min_gap >= .5 and peak_roll <= 6 and leg >= 5
	print("| %d | %.1f | %d | %.3f | %.3f | %s |" % [value,driven,contacts,peak_roll,min_gap,"PASS" if ok else "FAIL"])
	if not ok:
		push_error("seed=%d first failure at %.1f m, minimum clearance at %.1f m, end=%s, leg=%d" % [value,error_at,gap_at,car.position,leg])
	car.free()
	world.free()
	return ok
