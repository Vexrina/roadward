extends "res://tests/camp_drive.gd"

const Town := preload("res://scripts/prival/prival_town.gd")
const Paths := preload("res://tests/prival_paths.gd")
const Station := preload("res://scripts/station/interaction.gd")

func scenario() -> void:
	game.start_trip(false)
	var town = game.town
	if not require(is_instance_valid(town),"Town loaded through campaign entry"):return
	require(not town.sign_lamps.visible and absf(town.sign_panel.rotation.z)>0.1,"Loose unlit sign")
	# Park in the marked bay and exit through the real door.
	car.position = town.landmarks.parking
	car.rotation = Vector3.ZERO
	car._rest_suspension()
	car._update_camera(1,false)
	await physics_frame
	await physics_frame
	require(car.toggle_foot(),"Parking leaves the driver's door clear")
	var start: Vector3 = car.to_global(car._walk_pos)
	var paths := Paths.new(game.world,car)
	var count := 0
	for hour: float in [8.5,13,19,1]:
		town.update_hour(hour)
		await physics_frame
		await physics_frame
		for id: String in town.targets:
			if hour!=8.5 and id not in Town.SHIFTS: continue
			var target: Node3D = town.targets[id]
			var route := paths.path_to(start,target)
			require(not route.is_empty(),"Walkable approach to "+id+" at "+str(hour))
			if route.is_empty(): continue
			# Verify the actual E selector with a standing eye at the end of the path.
			car._camera.global_position = route[-1]+Vector3.UP*1.65
			car._camera.look_at(target.global_position)
			var selected = Station.select(car,game.journey)
			require(selected == target,"E ray to "+id+" at "+str(hour))
			if id in Town.SHIFTS:
				var place: String = Town.SHIFTS[id][town.current_period]
				var post: Vector3 = town.point(Town.POSTS[place])
				require(post.distance_to(town.actors[id].global_position)<0.02,"Shift restored "+id)
			count += 1
			print("hour=",hour," id=",id," xyz=",target.global_position," walk_end=",route[-1]," corners=",route.size())
	# The starter station is the thirteenth structure on the authored plan.
	require(town.buildings.size()+1==13,"13 town buildings")
	for id: String in town.buildings:
		var house: Node3D = town.buildings[id]
		var space := house.get_world_3d().direct_space_state
		var start_door := house.to_global(Vector3(-4.2,0,-1.62))
		var end_door := house.to_global(Vector3(-2.2,0,-1.62))
		start_door.y = game.world.ground_height(start_door.x,start_door.z)
		end_door.y = game.world.ground_height(end_door.x,end_door.z)
		for height in [0.6,1.65]:
			for offset in [-0.22,0.22]:
				var shoulder: Vector3 = house.global_basis.z * offset + Vector3.UP*height
				var query := PhysicsRayQueryParameters3D.create(start_door+shoulder,end_door+shoulder,2)
				require(space.intersect_ray(query).is_empty(),"Passage through doorway "+id)
		require(absf(start_door.y-end_door.y)<0.42,"Entrance grade "+id)
		print("door=",id," porch_y=",start_door.y," floor_y=",house.global_position.y," inside_y=",end_door.y)
		for dx: float in [-3.5,3.5]:
			for dz: float in [-4,4]:
				var p := house.to_global(Vector3(dx,0,dz))
				p.y = 0
				for edge: String in game.world.graph.local_edges(p,13,false):
					var curve: Curve3D = game.world.graph.curves[edge]
					require(p.distance_to(curve.get_closest_point(p))>game.world._road_width(edge)*0.5+2,"Road clearance at "+id)
		game.journey.prival_act.sign=4
	town.update_hour(game.journey.hour)
	require(town.sign_lamps.visible and town.sign_light.visible and is_zero_approx(town.sign_panel.rotation.z),"Repaired sign level and lit")
	print("town: logical targets plus schedule relocations=",count," checked from parking=",start)


