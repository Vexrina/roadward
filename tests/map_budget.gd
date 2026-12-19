extends SceneTree

const Graph := preload("res://scripts/world/route_graph.gd")
const Map := preload("res://scripts/ui/route_map.gd")
var failures := 0

func _init() -> void:
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _test() -> void:
	var graph := Graph.new(107)
	var view := Map.new()
	root.add_child(view)
	view.size = Vector2(1920,1080)
	view._scale = .008
	var initial := graph.curves.size()
	view.set_route(graph,Vector3.ZERO,0,"approach",{},false)
	view.set_paper({"approach":true})
	for i in 3: await process_frame
	check(initial==graph.curves.size() and view._road_paths.keys()==["approach"],"Paper map discovers no new roads")
	view.set_waybill(true)
	await process_frame
	check(view._road_paths.has("trunk/1") and view._road_paths.has("main") and not view.shows_road("trunk/1"),"Waybill overlays the route without discovering stops")
	view.set_waybill(false)
	view.set_navigation("course")
	var frames := 0
	var peak := 0
	while frames<300:
		var start := Time.get_ticks_usec()
		await process_frame
		peak = maxi(peak,Time.get_ticks_usec()-start)
		frames += 1
		if frames>2 and not view.is_processing() and not view._drawing_paths: break
	check(frames>3 and frames<300,"Zoomed map fills over multiple frames and finishes")
	var paths := view._road_paths.size()
	check(paths>initial,"Road cache expanded")
	view.set_route(graph,Vector3.ZERO,0,"approach",{"station:0":1},false)
	await process_frame
	check(view._road_paths.size()==paths and not view.is_processing(),"Visits reuse road cache")
	view.set_paper({"main":true})
	view.set_route(Graph.new(63),Vector3.ZERO,0,"main",{},false)
	await process_frame
	check(view._road_paths.keys()==["main"],"World change clears the cache")
	print("Map frames=",frames," paths=",paths," max frame ms=",peak*.001," failures=",failures)
	view.free()
	quit(1 if failures else 0)
