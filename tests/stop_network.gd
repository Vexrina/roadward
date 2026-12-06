extends "res://tests/network.gd"

func _test() -> void:
	var host := _game("Driver")
	host.start_host()
	host.journey.route_seed = 107
	host.begin()
	var guests := [_game("GuestOne"),_game("GuestTwo")]
	for guest in guests:
		guest.show_page("lan")
		guest.address.text = "127.0.0.1"
		guest.join_host()
	for guest in guests:
		if not await _expect(func(): return guest.passenger and not guest.remote_actions.is_empty(),"ENet handshake"): return
	host.set_physics_process(false)
	host.car.toggle_foot()
	var food
	for slot in get_nodes_in_group("roadward_pickups"):
		if host.is_ancestor_of(slot) and slot.item == "food" and slot.legacy_key == "0/0" and slot.is_visible_in_tree():
			food = slot
			break
	if not await _expect(func(): return is_instance_valid(food),"Station food"): return
	host.car._camera.global_position = food.global_position + Vector3(-1.3,0.75,0)
	host.car._camera.look_at(food.global_position)
	var offer: Dictionary = host.shared_find()
	if not await _expect(func(): return offer.get("key") == food.key,"Host aims at shelf"): return
	host.sync_details.rpc(host.trip_details())
	for guest in guests:
		if not await _expect(func(): return guest.remote_find == offer,"Shared find offer"): return
	var original: int = host.journey.food
	for guest in guests:
		var ctx: Dictionary = guest.resolve_interaction()
		guest.execute_interaction(ctx,ctx.actions[0].id)
	if not await _expect(func(): return host.journey.food == original+1,"One authoritative transfer"): return
	guests[0].request_find.rpc_id(1,offer.key,offer.revision)
	await create_timer(0.25).timeout
	host.sync_details.rpc(host.trip_details())
	for guest in guests:
		if not await _expect(func(): return guest.journey.food == original+1 and guest.journey.stop_changes == host.journey.stop_changes and guest.remote_find.is_empty(),"Replicated empty slot"): return
	for guest in guests: guest.disconnect_game("")
	host.disconnect_game("")
	for path in branches:
		set_multiplayer(null,path)
		root.get_node(path).free()
	print("Concurrent ENet shelf requests and stale retry PASS")
	quit()
