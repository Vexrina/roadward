extends Control

const PAPER := Color("#e8e4ce")
const ASPHALT := Color("#d3c7ac")
const DIRT := Color("#9e967b")
const HOME := Color("#89cbbc")
const CAR := Color("#ffca78")
const INK := Color("#263a36")

var graph: RefCounted
var prival := false
var _waybill := false
const POST_ROUTE := ["approach","main","trunk/1"]
var branch := 0
var destination := -1
var _car := Vector3.ZERO
var _heading := 0.0
var _edge := ""
var _visits := {}
var _camp_known := false
var _pan := Vector2.ZERO
var _scale := 0.045
var _route_home := {}
# Expand from both ends of the camp road only as far as the driver has travelled.
var _frontier: Array[String] = []
var _toward_camp := {}
var _cost := {}
var _settled := {}
var _graph_size := 0
var _paper := false
var _explored := {}
var _navigation := ""
var _junction_at := Vector3.INF
var _junction_distance := INF
var _road_paths := {}
var _path_scale := 0.0
var _coverage := Rect2()
var _pending_districts: Array[int] = []
var _pending_tiles: Array[Vector2i] = []
var _last_explored := -1
var _last_visits := -1
var _drawing_paths := false
var square_position := Vector3.INF


func set_waybill(active: bool) -> void:
	if _waybill==active: return
	_waybill = active
	queue_redraw()

func set_paper(explored_edges: Dictionary) -> void:
	if not _paper:
		_coverage = Rect2()
		_pending_districts.clear()
		_pending_tiles.clear()
		queue_redraw()
	_paper = true
	_explored = explored_edges
	_navigation = ""
	var explored_hash := explored_edges.hash()
	if _last_explored!=explored_hash:
		_last_explored = explored_hash
		queue_redraw()

func set_navigation(mode: String) -> void:
	if not _paper and mode==_navigation: return
	_paper = false
	_navigation = mode
	queue_redraw()

func shows_road(id: String) -> bool:
	return not _paper or id == _edge or _explored.has(id)

func _navigation_caption() -> String:
	match _navigation:
		"course":
			var bearing := posmod(roundi(rad_to_deg(-_heading)), 360)
			return tr("Курс %03d°") % bearing
		"junctions":
			if _junction_at.distance_squared_to(_car)>=25:
				_junction_distance = INF
				_junction_at = _car
				for road: String in graph.local_edges(_car,5000.0,false):
					for id: String in graph.endpoints[road]:
						if graph.adjacency[id].size()<3: continue
						var distance := _car.distance_to(graph.nodes[id])
						if distance<=5000.0: _junction_distance = minf(_junction_distance,distance)
			var nearest := _junction_distance
			if is_inf(nearest): return tr("Перекрёстки поблизости не найдены")
			return tr("Ближайший перекрёсток · %d м") % roundi(nearest)
		"marks":
			return tr("Отметки остановок · %d") % _visits.size()
	return ""

func _ready() -> void:
	clip_contents = true

func set_route(roads: RefCounted, car: Vector3, heading: float, edge_id: String, visits: Dictionary, camp_known: bool) -> void:
	var expanding := not _pending_tiles.is_empty() or not _pending_districts.is_empty()
	var rebuild: bool = graph != roads or (_graph_size != roads.curves.size() and not expanding)
	var visits_hash := visits.hash()
	var route_changed := rebuild or _camp_known != camp_known or _edge != edge_id
	var redraw := route_changed or _last_visits!=visits_hash or _car.distance_squared_to(car)*_scale*_scale>=.25 or absf(angle_difference(heading,_heading))>.005
	if graph != roads:
		_coverage = Rect2()
		_pending_districts.clear()
		_pending_tiles.clear()
		_road_paths.clear()
		_pan = Vector2(0,-650) if absf(car.z)<2500 else Vector2.ZERO
	if rebuild:
		_junction_at = Vector3.INF
		_graph_size = roads.curves.size()
		_frontier.clear()
		_toward_camp.clear()
		_cost.clear()
		_settled.clear()
	graph = roads
	if redraw:
		_car = car
		_heading = heading
		_last_visits = visits_hash
		queue_redraw()
	_edge = edge_id
	_visits = visits
	_camp_known = camp_known
	if route_changed:
		_trace_route_home()
		if camp_known and edge_id!="camp" and _route_home.is_empty():
			graph.connect_to_camp(car)
			if _graph_size!=graph.curves.size():
				_graph_size = graph.curves.size()
				_frontier.clear()
				_toward_camp.clear()
				_cost.clear()
				_settled.clear()
				_trace_route_home()

func _trace_route_home() -> void:
	_route_home.clear()
	if not _camp_known or not graph.endpoints.has("camp") or not graph.endpoints.has(_edge):
		return
	if _edge == "camp":
		return
	if _cost.is_empty():
		var camp: Curve3D = graph.curves.camp
		var stop_arc := camp.get_closest_offset(graph.stops[graph.edge_stops.camp[0]])
		for end in 2:
			var id: String = graph.endpoints.camp[end]
			_frontier.append(id)
			_toward_camp[id] = ""
			_cost[id] = stop_arc if end==0 else camp.get_baked_length()-stop_arc
	var ends: Array = graph.endpoints[_edge]
	while not _frontier.is_empty() and not (_settled.has(ends[0]) and _settled.has(ends[1])):
		var best := 0
		for i in range(1,_frontier.size()):
			if _cost[_frontier[i]]<_cost[_frontier[best]]: best = i
		var prev: String = _frontier.pop_at(best)
		_settled[prev] = true
		for road: String in graph.adjacency[prev]:
			var pair: Array = graph.endpoints[road]
			var other: String = pair[1] if pair[0]==prev else pair[0]
			var meters: float = _cost[prev]+graph.curves[road].get_baked_length()
			if meters < _cost.get(other,INF):
				if not _cost.has(other): _frontier.append(other)
				_cost[other] = meters
				_toward_camp[other] = road
	var curve: Curve3D = graph.curves[_edge]
	var arc := curve.get_closest_offset(_car)
	var node_id := ""
	var shortest := INF
	for end in 2:
		var id: String = ends[end]
		if not _settled.has(id) or _toward_camp[id]==_edge: continue
		var total: float = _cost[id]+(arc if end==0 else curve.get_baked_length()-arc)
		if total<shortest:
			shortest = total
			node_id = id
	if node_id == "":
		return
	_route_home[_edge] = node_id
	while _toward_camp[node_id] != "":
		var road: String = _toward_camp[node_id]
		var pair: Array = graph.endpoints[road]
		node_id = pair[1] if pair[0] == node_id else pair[0]
		_route_home[road] = node_id

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_pan -= event.relative / _scale
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scale = minf(1.6, _scale * 1.3)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scale = maxf(0.008, _scale / 1.3)
		elif event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
			_pan = Vector2.ZERO
		else:
			return
	else:
		return
	accept_event()
	queue_redraw()

func _screen(point: Vector3, area: Rect2) -> Vector2:
	return area.get_center() + (Vector2(point.x - _car.x, point.z - _car.z) - _pan) * _scale

func _arrow(point: Vector2, forward: Vector2, length: float, color: Color) -> void:
	var side := forward.orthogonal() * length * 0.57
	draw_colored_polygon(PackedVector2Array([point + forward * length, point - forward * length * 0.65 + side, point - forward * length * 0.65 - side]), color)

func _request_tiles(bounds: Rect2) -> void:
	if _paper or _coverage.encloses(bounds): return
	_coverage = bounds.grow(graph.DISTRICT*.25)
	_pending_districts.clear()
	_pending_tiles.clear()
	var grid: float = graph.DISTRICT
	var lo := Vector2i((_coverage.position/grid).floor())-Vector2i.ONE
	var hi := Vector2i((_coverage.end/grid).ceil())+Vector2i.ONE
	for y in range(lo.y,hi.y+1):
		if y<=0 and lo.x<=4 and hi.x>=-4:
			var district := 2-y*12
			if not graph._districts.has(district): _pending_districts.append(district)
		var offset := roundi(graph.highway_node(-y*12).x/grid) if y<0 else 0
		for x in range(lo.x-offset,hi.x-offset+1):
			var cell := Vector2i(x,y)
			if not graph._tiles.has(cell) and graph._valid_tile(cell): _pending_tiles.append(cell)
	set_process(true)

func _process(_delta: float) -> void:
	var deadline := Time.get_ticks_usec()+1400
	while Time.get_ticks_usec()<deadline:
		if not _pending_districts.is_empty():
			graph._build_district(_pending_districts.pop_back())
		elif not _pending_tiles.is_empty():
			graph._build_tile(_pending_tiles.pop_back())
		else:
			set_process(false)
			queue_redraw()
			return

func _draw() -> void:
	if graph == null or graph.curves.is_empty(): return
	var area := Rect2(0, 0, size.x, size.y - 42)
	draw_rect(area, INK)
	var center := _car + Vector3(_pan.x, 0, _pan.y)
	if not graph.endless and absf(center.length()-graph.RADIUS)*_scale < area.size.length()*0.5:
		draw_arc(_screen(Vector3.ZERO,area),graph.RADIUS*_scale,0,TAU,720,DIRT,2,true)
	var extent := area.size/_scale
	var bounds := Rect2(Vector2(center.x,center.z)-extent*.5,extent).grow(10)
	_request_tiles(bounds)
	if not is_equal_approx(_path_scale,_scale):
		_road_paths.clear()
		_path_scale = _scale
	var junctions := {}
	var places: Array[String] = []
	var path_deadline := Time.get_ticks_usec()+1800
	_drawing_paths = false
	var built := 0
	for road: String in graph._bounds:
		if not bounds.intersects(graph._bounds[road],true): continue
		var postal := _waybill and road in POST_ROUTE
		var route_only := not shows_road(road)
		if route_only and not postal and not _route_home.has(road): continue
		var curve: Curve3D = graph.curves[road]
		if not _road_paths.has(road):
			if built>=12 and Time.get_ticks_usec()>path_deadline and road!=_edge:
				_drawing_paths = true
				continue
			built += 1
			var length := curve.get_baked_length()
			var steps := maxi(2,ceili(length*_scale/6))
			var baked := PackedVector2Array()
			for i in range(steps+1):
				var v := curve.sample_baked(length*i/steps)
				baked.append(Vector2(v.x,v.z)*_scale)
			_road_paths[road] = baked
		var points: PackedVector2Array = Transform2D(0.0,_screen(Vector3.ZERO,area))*_road_paths[road]
		var count := points.size()-1
		if postal:
			draw_polyline(points,CAR,3,true)
		elif route_only:
			for i in range(0,count,2): draw_line(points[i],points[i+1],HOME,2,true)
		else:
			var shade := ASPHALT if road in ["main","approach"] or road.begins_with("trunk/") else DIRT
			draw_polyline(points,HOME if _route_home.has(road) else shade,3 if road==_edge else 2,true)
		if postal or _route_home.has(road):
			var mid := floori(count * 0.5)
			if area.grow(-8).has_point(points[mid]):
				var direction := (points[mid+1] - points[mid]).normalized()
				if not postal and _route_home[road] == graph.endpoints[road][0]: direction = -direction
				_arrow(points[mid], direction, 6, INK if postal else HOME)
		if route_only: continue
		for node_id: String in graph.endpoints[road]:
			if graph.adjacency[node_id].size() >= 3:
				junctions[node_id] = graph.nodes[node_id]
		for id: String in graph.edge_stops.get(road, []):
			if _navigation != "marks" or _visits.has(id): places.append(id)
	if _drawing_paths: set_process(true)
	for point: Vector3 in junctions.values():
		var marker := _screen(point, area)
		if area.grow(-4).has_point(marker):
			draw_circle(marker, 6 if _navigation == "junctions" else 4, CAR if _navigation == "junctions" else PAPER, true, -1, true)
	var labels: Array[Rect2] = []
	if _waybill:
		var desk := _screen(graph.highway_node(2),area)
		if area.grow(-6).has_point(desk):
			draw_circle(desk,6,CAR)
			_place_label(tr("Северная почта · первая отметка"),desk,area,labels)
	if prival and square_position.is_finite():
		var square := _screen(square_position,area)
		if area.grow(-6).has_point(square): _place_label(tr("Привал · площадь"),square,area,labels)
	# Keep the known camp visible at the map margin when it is off the sheet.
	if _camp_known:
		for id: String in graph.edge_stops.get("camp", []):
			if id not in places: places.append(id)
	for id: String in _visits:
		if id.begins_with("station:"): places.append(id)
	for id in places:
		var place: Vector3 = graph.station_position(id) if id.begins_with("station:") else graph.stops[id]
		if not place.is_finite(): continue
		var camp: bool = graph.stop_edge(id) == "camp"
		var point := _screen(place, area)
		if not area.has_point(point) and not (camp and _camp_known): continue
		var visited := int(_visits.get(id, 0))
		var name_text: String = tr(graph.stop_name(id))
		if id.begins_with("lodge:") and id.ends_with(":farm"): name_text += tr(" у фермы")
		if id.begins_with("lodge:") and id.ends_with(":valley"): name_text += tr(" в долине")
		var visible_area := area.grow(-8)
		if not visible_area.has_point(point):
			if not (camp and _camp_known): continue
			var offset := point - area.get_center()
			var half := visible_area.size / 2
			point = area.get_center() + offset / maxf(absf(offset.x) / half.x, absf(offset.y) / half.y)
			_arrow(point, offset.normalized(), 6, HOME)
			name_text += tr(" · %d м") % roundi(_car.distance_to(place))
		else:
			draw_circle(point, 5, HOME if camp else CAR, true, -1, true)
		if visited > 0: name_text += " · ✓" if id.begins_with("event:") else " · ×%d" % visited
		_place_label(name_text, point, area, labels)
	var marker := _screen(_car, area)
	if area.has_point(marker):
		var forward := Vector2(-sin(_heading), -cos(_heading))
		_arrow(marker, forward, 11, INK)
		_arrow(marker, forward, 8, CAR)
	var scale_m := 50 if _scale >= 0.45 else (100 if _scale > 0.1 else 1000)
	var rule := Vector2(9, area.end.y - 7)
	var end := rule + Vector2(scale_m * _scale, 0)
	draw_line(rule, end, PAPER, 1)
	draw_line(rule, rule + Vector2.UP * 4, PAPER, 1)
	draw_line(end, end + Vector2.UP * 4, PAPER, 1)
	draw_string(ThemeDB.fallback_font, rule + Vector2(0,-6), tr("%d м") % scale_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, PAPER)
	draw_rect(Rect2(0, area.end.y, size.x, 42), INK)
	var caption: String = tr(graph.edge_name(_edge)) if graph.curves.has(_edge) else ""
	if not _navigation.is_empty():
		caption = _navigation_caption() + " · " + caption
	if _waybill:
		caption += tr(" · Северная почта, 2,50 км")
	elif destination >= 0:
		caption += tr(" · Поручение: %s, %.2f км") % [tr(graph.station_name(branch,destination)), destination * preload("res://scripts/journey/journey.gd").STOP / 1000.0]
	draw_string(ThemeDB.fallback_font, Vector2(8, area.end.y + 16), caption, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16, 14, PAPER)
	var help := tr("Колесо — масштаб · перетащите карту")
	if _camp_known: help += tr(" · стрелки к лагерю")
	draw_string(ThemeDB.fallback_font, Vector2(8, area.end.y + 35), help, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16, 13, HOME)

func _place_label(label: String, point: Vector2, area: Rect2, occupied: Array[Rect2]) -> void:
	label = tr(label)
	var font := ThemeDB.fallback_font
	var width := minf(area.size.x - 8, font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8)
	var left := clampf(point.x + 7, 3, area.end.x - width - 3)
	for delta in [-21, 5, 23, -39]:
		var box := Rect2(left, clampf(point.y + delta, 3, area.end.y - 20), width, 18)
		var clear := true
		for previous in occupied:
			if box.intersects(previous):
				clear = false
				break
		if clear:
			draw_rect(box, Color("#1c2f2cee"))
			draw_string(font, box.position + Vector2(4,14), label, HORIZONTAL_ALIGNMENT_LEFT, width - 8, 13, PAPER)
			occupied.append(box)
			return
