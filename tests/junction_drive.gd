extends "res://tests/camp_drive.gd"

var trace: FileAccess
var maneuver := ""

func control(action: String, strength: float) -> void:
	super.control(action,strength)
	if action!="rw_left" or not trace: return
	for i in 4:
		var wheel: Node3D = car._wheels[i]
		var point: Vector3 = car._body.to_global(Vector3(wheel.position.x,0,wheel.position.z))
		var analytic: float = game.world.ground_height(point.x,point.z)
		trace.store_csv_line(PackedStringArray([maneuver,str(i),str(point.x),str(point.z),str(car._wheel_contact_height(point)),str(analytic),str(car._heights[i]),str(car._loads[i])]))

func scenario() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://dist/junction"))
	trace = FileAccess.open("res://dist/junction/wheels.csv",FileAccess.WRITE)
	trace.store_line("maneuver,wheel,x_m,z_m,wheel_ray_m,mesh_top_m,last_physics_height_m,load_n")
	game.journey.route_seed = 107
	game.begin()
	for route: Array in [["trunk/3","trunk/4",false],["trunk/4","trunk/3",true],["market_road/2","trunk/4",false],["market_road/3","trunk/3",true]]:
		maneuver = str(route[0])+" to "+str(route[1])
		var backwards := bool(route[2])
		var first: Curve3D = game.world.graph.curves[route[0]]
		var last: Curve3D = game.world.graph.curves[route[1]]
		var arc := 24.0 if backwards else first.get_baked_length()-24.0
		var point := first.sample_baked(arc)
		var heading := point.direction_to(first.sample_baked(arc+(-1 if backwards else 1)))
		game.world.update_world(-point.z,0,12,point.x)
		car.reset_pose(-point.z)
		car.apply_route_pose({"edge_id":route[0],"arc_m":arc,"heading":atan2(-heading.x,-heading.z),"lateral_m":0.0,"direction":-1 if backwards else 1,"x":point.x,"z":point.z})
		await follow([route[0],route[1]],arc,last.get_baked_length()-24 if backwards else 24,backwards)
		require(car.wheel_contacts==4,"Four contacts at exit")
	trace.close()
