extends Control

const Road = preload("res://scripts/world/world.gd")
const PAPER := Color("#e8e4ce")
const ASPHALT := Color("#d3c7ac")
const DIRT := Color("#9e967b")
const HOME := Color("#89cbbc")
const CAR := Color("#ffca78")
const INK := Color("#263a36")

var graph: RefCounted
var prival := false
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

func set_paper(explored_edges: Dictionary) -> void:
	_paper = true
	_explored = explored_edges
	_navigation = ""
	queue_redraw()

func set_navigation(mode: String) -> void:
	_paper = false
	_navigation = mode
	queue_redraw()

func shows_road(id: String) -> bool:
	return not _paper or id == _edge or _explored.has(id)

func _navigation_caption() -> String:
	match _navigation:
		"course":
			var bearing := posmod(roundi(rad_to_deg(-_heading)), 360)
			return "Курс %03d°" % bearing
		"junctions":
			var nearest := INF
			# Panning the sheet must not change the junction reported to the driver.
			for road: String in graph.local_edges(_car, 5000.0, false):
				for id: String in graph.endpoints[road]:
					if graph.adjacency[id].size() >= 3:
						var distance := _car.distance_to(graph.nodes[id])
						if distance <= 5000.0: nearest = minf(nearest, distance)
			if is_inf(nearest): return "Перекрёстки поблизости не найдены"
			return "Ближайший перекрёсток · %d м" % roundi(nearest)
		"marks":
			return "Отметки остановок · %d" % _visits.size()
	return ""

func _ready() -> void:
	clip_contents = true

func set_route(roads: RefCounted, car: Vector3, heading: float, edge_id: String, visits: Dictionary, camp_known: bool) -> void:
	var rebuild: bool = graph != roads or _graph_size != roads.curves.size()
	var route_changed := rebuild or _camp_known != camp_known or _edge != edge_id
	if graph != roads:
		if absf(car.z)<2500: _pan = Vector2(0,-650)
	if rebuild:
		_graph_size = roads.curves.size()
		_frontier.clear()
		_toward_camp.clear()
		_cost.clear()
		_settled.clear()
	graph = roads
	_car = car
	_heading = heading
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
	queue_redraw()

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

func _draw() -> void:
	if graph == null or graph.curves.is_empty(): return
	var area := Rect2(0, 0, size.x, size.y - 42)
	draw_rect(area, INK)
	var center := _car + Vector3(_pan.x, 0, _pan.y)
	if not graph.endless and absf(center.length()-graph.RADIUS)*_scale < area.size.length()*0.5:
		draw_arc(_screen(Vector3.ZERO,area),graph.RADIUS*_scale,0,TAU,720,DIRT,2,true)
	var nearby: Array = graph.local_edges(center, area.size.length() / (2 * _scale) + 10)
	var junctions := {}
	var places: Array[String] = []
	for road: String in nearby:
		var route_only := not shows_road(road)
		if route_only and not _route_home.has(road): continue
		var curve: Curve3D = graph.curves[road]
		var length := curve.get_baked_length()
		var count := maxi(2, ceili(length * _scale / 6))
		var points := PackedVector2Array()
		for i in range(count + 1):
			points.append(_screen(curve.sample_baked(length * i / count), area))
		for i in count:
			if area.intersects(Rect2(points[i], points[i + 1] - points[i]).abs().grow(3)):
				if not route_only or i % 2 == 0:
					draw_line(points[i], points[i+1], HOME if _route_home.has(road) else (ASPHALT if road == "main" or road == "approach" or road.begins_with("trunk/") else DIRT), 3 if road == _edge else 2, true)
		if _route_home.has(road):
			var mid := floori(count * 0.5)
			if area.grow(-8).has_point(points[mid]):
				var direction := (points[mid+1] - points[mid]).normalized()
				if _route_home[road] == graph.endpoints[road][0]: direction = -direction
				_arrow(points[mid], direction, 5, HOME)
		if route_only: continue
		for node_id: String in graph.endpoints[road]:
			if graph.adjacency[node_id].size() >= 3:
				junctions[node_id] = graph.nodes[node_id]
		for id: String in graph.edge_stops.get(road, []):
			if _navigation != "marks" or _visits.has(id): places.append(id)
	for point: Vector3 in junctions.values():
		var marker := _screen(point, area)
		if area.grow(-4).has_point(marker):
			draw_circle(marker, 6 if _navigation == "junctions" else 4, CAR if _navigation == "junctions" else PAPER, true, -1, true)
	var labels: Array[Rect2] = []
	if prival:
		var square := _screen(Vector3(31,0,13),area)
		if area.grow(-6).has_point(square): _place_label("Привал · площадь",square,area,labels)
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
		var visited := int(_visits.get(id, 0))
		var name_text: String = graph.stop_name(id)
		if id.begins_with("lodge:") and id.ends_with(":farm"): name_text += " у фермы"
		if id.begins_with("lodge:") and id.ends_with(":valley"): name_text += " в долине"
		var visible_area := area.grow(-8)
		if not visible_area.has_point(point):
			if not (camp and _camp_known): continue
			var offset := point - area.get_center()
			var half := visible_area.size / 2
			point = area.get_center() + offset / maxf(absf(offset.x) / half.x, absf(offset.y) / half.y)
			_arrow(point, offset.normalized(), 6, HOME)
			name_text += " · %d м" % roundi(_car.distance_to(place))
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
	draw_string(ThemeDB.fallback_font, rule + Vector2(0,-6), "%d м" % scale_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, PAPER)
	draw_rect(Rect2(0, area.end.y, size.x, 42), INK)
	var caption: String = graph.edge_name(_edge) if graph.curves.has(_edge) else ""
	if not _navigation.is_empty():
		caption = _navigation_caption() + " · " + caption
	if destination >= 0:
		caption += " · Поручение: %s, %.2f км" % [Road.poi_kind(destination, branch), destination * preload("res://scripts/journey/journey.gd").STOP / 1000.0]
	draw_string(ThemeDB.fallback_font, Vector2(8, area.end.y + 16), caption, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16, 14, PAPER)
	var help := "Колесо — масштаб · перетащите карту"
	if _camp_known: help += " · стрелки к лагерю"
	draw_string(ThemeDB.fallback_font, Vector2(8, area.end.y + 35), help, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16, 13, HOME)

func _place_label(label: String, point: Vector2, area: Rect2, occupied: Array[Rect2]) -> void:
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
