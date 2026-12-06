extends "res://tests/camp_drive.gd"

var csv: FileAccess

func scenario() -> void:
	var folder := "res://dist/junction-step10"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	csv = FileAccess.open(folder+"/maneuvers.csv",FileAccess.WRITE)
	csv.store_line("pass,from,to,tick,x,z,height_m,roll_deg,speed,contacts,left_front_m,left_rear_m,right_front_m,right_rear_m")
	game.journey.route_seed = 107
	game.begin()
	for pass_number in 2:
		if pass_number==1:
			game.world.update_world(0,0,12,0)
			await physics_frame
		for leg in [["trunk/3","trunk/4"],["trunk/4","trunk/3"],["trunk/3","market_road/2"],["trunk/3","market_road/3"],["market_road/2","trunk/4"],["market_road/3","trunk/3"]]:
			await drive(pass_number,leg[0],leg[1])
	csv.close()

func drive(pass_number: int, from: String, to: String) -> void:
	var path := Curve3D.new()
	for i in range(-35,36):
		var id := from if i<0 else to
		path.add_point(game.world._outward("main/4",id,absf(i)))
	var p := path.get_point_position(0)
	var direction := p.direction_to(path.get_point_position(1))
	game.world.update_world(-p.z,0,12,p.x)
	car.reset_pose(-p.z)
	car.apply_route_pose({"edge_id":from,"arc_m":game.world.graph.curves[from].get_closest_offset(p),
		"heading":atan2(-direction.x,-direction.z),"x":p.x,"z":p.z,"direction":1,"lateral_m":0.0})
	await physics_frame
	await physics_frame
	var least := 4
	var max_roll := 0.0
	for tick in 1600:
		var pos := Vector3(car.position.x,0,car.position.z)
		var arc := path.get_closest_offset(pos)
		var left := path.get_baked_length()-arc
		var goal := path.sample_baked(minf(path.get_baked_length(),arc+clampf(3.0+absf(car.speed)*0.45,3,7)))
		var delta := goal-pos
		var steer: float = -angle_difference(car.rotation.y,atan2(-delta.x,-delta.z))*2.0
		var cap := 4.0 if absf(35.0-arc)<14 else 8.0
		var stopping: bool = left<car.speed*car.speed/18+0.35
		control("rw_left",-steer)
		control("rw_right",steer)
		control("rw_gas",1 if car.speed<cap and not stopping else 0)
		brake(car.speed>cap+0.4 or stopping)
		game._physics_process(1.0/24)
		var roll := rad_to_deg(float(car._body.rotation.z))
		least = mini(least,car.wheel_contacts)
		max_roll = maxf(max_roll,absf(roll))
		csv.store_csv_line(PackedStringArray([str(pass_number),from,to,str(tick),str(car.position.x),str(car.position.z),str(car.position.y),str(roll),str(car.speed),str(car.wheel_contacts),str(car._heights[0]),str(car._heights[1]),str(car._heights[2]),str(car._heights[3])]))
		if tick%24==0: await process_frame
		if stopping and absf(car.speed)<0.05: break
	for action in ["rw_left","rw_right","rw_gas"]: control(action,0)
	brake(false)
	var end := path.get_point_position(path.point_count-1)
	var miss := Vector2(car.position.x-end.x,car.position.z-end.z).length()
	print(pass_number," ",from," to ",to," contacts_min=",least," max_roll_deg=",max_roll," endpoint_error_m=",miss)
	require(miss<2.5 and least==4 and car.wheel_contacts==4,"Arrive with wheel contact")
