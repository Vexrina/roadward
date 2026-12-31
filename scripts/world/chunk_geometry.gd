extends Node3D

const North := preload("res://scripts/story/northern_route.gd")

const Stable := preload("res://scripts/world/stable_hash.gd")
const Gallery := preload("res://scripts/world/road_gallery.gd")
const Models := preload("res://scripts/world/roadside_models.gd")
const JunctionMesh := preload("res://scripts/world/junction_mesh.gd")
const RouteGraph := preload("res://scripts/world/route_graph.gd")
const RegionSampler := preload("res://scripts/world/region_sampler.gd")
const CHUNK := 125
const BEHIND := 2
const AHEAD := 4
const BIOMES := RegionSampler.Profiles.NAMES

var prival_enabled := false
var last_route := -2147483648
var last_index := -2147483648
var graph := RouteGraph.new(107)
var endless := false
var stream_x := 0.0
func configure(seed_value: int, unbounded: bool, legacy_stations := {}) -> void:
	if endless!=unbounded and world_seed==seed_value:
		graph = RouteGraph.new(seed_value,1,unbounded)
		_junction_meshes.clear()
		_reaches.clear()
		last_route = -2147483648
	endless = unbounded
	world_seed = seed_value
	if graph.legacy_stations != legacy_stations:
		graph.legacy_stations = legacy_stations
		last_route = -2147483648

var world_seed := 107:
	set(value):
		if value == world_seed:
			return
		world_seed = value
		graph = RouteGraph.new(value,1,endless)
		_heights.clear()
		_terrain_regions.clear()
		_stop_pads.clear()
		_lakes.clear()
		_stations.clear()
		_junction_planes.clear()
		_junction_meshes.clear()
		_reaches.clear()
		last_route = -2147483648
func _in_prival(x: float,z: float) -> bool:
	return prival_enabled and x >= 9 and x <= 65 and z >= -22 and z <= 40

func region_at(xz: Vector2) -> Dictionary:
	return RegionSampler.sample(xz,world_seed)

func road_cover_at(xz: Vector2, edge_id: String) -> Dictionary:
	return _road_cover(xz,edge_id,RegionSampler.terrain_sample(xz,world_seed))

func _road_cover(xz: Vector2, edge_id: String, region: Dictionary) -> Dictionary:
	var cover: Dictionary = region.surfaces
	if graph.edge_name(edge_id)=="Трасса": return cover
	if edge_id in ["south/station","station/farm","station/valley"]:
		var blend := smoothstep(14,48,xz.length())
		if blend<1.0: return {"asphalt":1.0-blend,"gravel":blend}
	cover = cover.duplicate()
	cover["gravel"] = cover.get("gravel",0.0)+cover.get("asphalt",0.0)
	cover.erase("asphalt")
	var profile = RegionSampler.Profiles.profile(region.id)
	var mix_amount := smoothstep(48,120,xz.length())*float(profile.wear)
	for surface: String in profile.secondary_surfaces:
		var share: float = profile.secondary_surfaces[surface]*mix_amount*cover.gravel
		cover.gravel -= share
		cover[surface] = cover.get(surface,0.0)+share
	# Forest shortcuts retain an earth track even in predominantly paved
	# districts. Their wetter surface affects the actual tyre contact model.
	if graph.road_class(edge_id)=="forest":
		var track: float = cover.gravel*.48
		cover.gravel -= track
		cover["dirt"] = cover.get("dirt",0.0)+track
	return cover

func route_at(point: Vector3, previous := "") -> String:
	return graph.nearest(point,previous)

func camp_id() -> String:
	return "camp:%s:0" % world_seed

func camp_road_x(meters: float) -> float:
	return graph.center_x(meters,"camp")

func camp_position() -> Vector3:
	var point: Vector3 = graph.stops[camp_id()]
	point.y = ground_height(point.x,point.z)
	return point

func stop_at(point: Vector3, edge_id: String) -> String:
	# A visitor can reach the same clearing from either road or on foot.
	var candidates: Array = graph.local_edges(point,72,false)
	if not candidates.has(edge_id): candidates.append(edge_id)
	for edge: String in candidates:
		for id: String in graph.edge_stops.get(edge,[]):
			var radius := 22.0 if id == camp_id() else (12.0 if id.begins_with("event:") else 17.0)
			var anchor: Vector3 = graph.stops[id]
			if Vector2(point.x-anchor.x,point.z-anchor.z).length() <= radius:
				return id
	var number := roundi(-point.z/2500.0)
	if number>=0:
		var road_anchor := graph.highway_node(number*2)
		if Vector2(road_anchor.x-point.x,road_anchor.z-point.z).length()<80:
			var yard := station_transform(number).affine_inverse()*point
			if yard.x>=4 and yard.x<=26 and absf(yard.z)<=13:
				return "station:%d:%d/%d" % [world_seed,last_route,number]
	return ""

const GRID := 12.5
const LAKE_LEVEL := -2.0
const LAKE_CELL := 2400.0
var _heights := {}
var _terrain_regions := {}
var _terrain_cache_origin := Vector2.INF
var _stop_pads := {}
var _lakes := {}

func _lake_for(cell: Vector2i) -> Vector2:
	if _lakes.has(cell): return _lakes[cell]
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(Vector3i(cell.x,world_seed,cell.y))
	var center := Vector2(cell)*LAKE_CELL + Vector2(rng.randf_range(-430,430),rng.randf_range(-430,430))
	if cell == Vector2i.ZERO: center = Vector2(-325,-230)
	for attempt in 8:
		var point := Vector3(center.x,0,center.y)
		var clear := true
		for edge: String in graph.local_edges(point,200):
			var curve: Curve3D = graph.curves[edge]
			if point.distance_to(curve.get_closest_point(point)) < 185:
				clear = false
				break
		if clear: break
		center = Vector2(cell)*LAKE_CELL + Vector2(rng.randf_range(-500,500),rng.randf_range(-500,500))
		if attempt == 7: center = Vector2.INF
	_lakes[cell] = center
	return center

func _trim_grid() -> void:
	if _heights.size() > 20000:
		var expired: Array[Vector2i] = []
		for key: Vector2i in _heights:
			expired.append(key)
			if expired.size()==1200: break
		for key in expired:
			_heights.erase(key)
			_terrain_regions.erase(Vector2(key)*GRID)
	if _stop_pads.size()>600: _stop_pads.clear()
	if _lakes.size()>64: _lakes.clear()
	if _stations.size()>64: _stations.clear()
	if _junction_planes.size()>128: _junction_planes.clear()

func _grid_region(x: float,z: float) -> Dictionary:
	var key := Vector2(x,z)
	if not _terrain_regions.has(key):
		var start := Time.get_ticks_usec()
		_terrain_regions[key] = RegionSampler.terrain_sample(key,world_seed,true)
		_timings.regions = _timings.get("regions",0)+Time.get_ticks_usec()-start
	return _terrain_regions[key]

func _raw_height(x: float,z: float) -> float:
	var radial := Vector2(x,z).length()
	var phase := float(world_seed%739)*0.013
	var waves := 0.5 + 0.25*sin(x/217+phase) + 0.25*cos(z/167+x/503)
	var hills := 8.0+38.0*waves*waves+4.0*sin(x/67+phase)*cos(z/89)
	var regional := _grid_region(x,z)
	var ridge := pow(1.0-absf(sin(x/415.0+0.6*cos(z/570.0)+phase)),2.0)
	hills *= float(regional.amplitude)
	hills += float(regional.mountains)*(70.0+190.0*ridge)
	hills += (float(regional.amplitude)-1.0)*4.0*sin((x+z)*float(regional.frequency))
	var lake := _lake_for(Vector2i(roundi(x/LAKE_CELL),roundi(z/LAKE_CELL)))
	if lake.is_finite():
		var shore := (Vector2(x,z)-lake)/Vector2(152,101)
		var r := shore.length()+0.065*sin(shore.y*3.1)
		var basin := lerpf(-9.0,3.0,smoothstep(0.28,1.3,r))
		hills = lerpf(basin,hills,smoothstep(1.15,4.0,r))
	return hills*smoothstep(45,180,radial)

var _stations := {}
var _junction_planes := {}
var _junction_meshes := {}
var _reaches := {}

# Plan-view arc metres remain stable for existing saves. Evaluate elevation
# along the spline independently of both the terrain grid and streaming order.
func _design_height(p: Vector3) -> float:
	var radius := Vector2(p.x,p.z).length()
	var phase := float(world_seed%739)*0.013
	var waves := 0.5+0.25*sin(p.x/217+phase)+0.25*cos(p.z/167+p.x/503)
	var band := fposmod(radius/7500.0,10.0)
	var alpine := smoothstep(4.65,5.15,band)*(1.0-smoothstep(5.85,6.35,band))
	return (8+38*waves*waves+alpine*78)*smoothstep(45,340,radius)

func station_transform(number: int) -> Transform3D:
	# The authored forecourt shares fixed coordinates with Prival's streets.
	if number==0: return Transform3D.IDENTITY
	if _stations.has(number): return _stations[number]
	var center := graph.highway_node(number*2)
	var edge := graph.legacy_edge(center,"main")
	var curve: Curve3D = graph.curves[edge]
	var arc := curve.get_closest_offset(center)
	var forward := curve.sample_baked(maxf(0,arc-3)).direction_to(curve.sample_baked(minf(curve.get_baked_length(),arc+3)))
	var yaw := atan2(-forward.x,-forward.z)
	var roads: Array = graph.local_edges(center,70,false)
	var best := Transform3D(Basis(Vector3.UP,yaw),center)
	var clearance := -INF
	# Keep the entire station yard clear of intersecting side roads.
	for shift: float in [0,22,-22,35,-35]:
		for turn: float in [0,PI]:
			var candidate := Transform3D(Basis(Vector3.UP,yaw+turn),center+forward*shift)
			var score := INF
			for dx: float in [8,14,20]:
				for dz: float in [-6,0,6]:
					var anchor := candidate*Vector3(dx,0,dz)
					for road: String in roads:
						var lane: Curve3D = graph.curves[road]
						score = minf(score,anchor.distance_to(lane.get_closest_point(anchor))-_road_width(road)*0.5)
			if score > clearance:
				best = candidate
				clearance = score
			if score>=2.0:
				_stations[number] = best
				return best
	_stations[number] = best
	return best

func _grid_height(ix: int,iz: int) -> float:
	var key := Vector2i(ix,iz)
	if _heights.has(key): return _heights[key]
	var x := ix*GRID
	var z := iz*GRID
	var h := _raw_height(x,z)
	var number := roundi(-z/2500.0)
	var station := graph.highway_node(number*2)
	var d := Vector2(station.x-x,station.z-z).length()
	if d < 145 and number>=0:
		station = station_transform(number)*Vector3(10,0,0)
		d = Vector2(station.x-x,station.z-z).length()
		h = lerpf(_design_height(station),h,smoothstep(35,82,d))
	var sector := Vector2i(floori(x/125),floori(z/125))
	if not _stop_pads.has(sector):
		var pads: Array[Vector3] = []
		var lay_bys: Array[Vector3] = []
		var center := Vector3(sector.x*125+62.5,0,sector.y*125+62.5)
		for edge: String in graph.local_edges(center,165,false):
			for id: String in graph.edge_stops.get(edge,[]):
				var place: Vector3 = graph.stops[id]
				if center.distance_squared_to(place)>=165*165: continue
				if id.begins_with("rest:"):
					place.y = _design_height(graph.curves[edge].get_closest_point(place))-.45
					lay_bys.append(place)
				else: pads.append(place)
		_stop_pads[sector] = [pads,lay_bys]
	for pad: Vector3 in _stop_pads[sector][0]:
		d = Vector2(pad.x-x,pad.z-z).length()
		if d < 67:
			h = lerpf(_design_height(pad),h,smoothstep(29,67,d))
	# Cut the four corners of any coarse terrain cell crossed by a lane.
	var point := Vector3(x,0,z)
	var region := _grid_region(x,z)
	var falloff: float = region.formation_falloff_m*(1.0+region.mountains*.55)
	# The wider departure fork opens a triangular meadow between its lanes.
	# Feather the hillside there so the former lane cut isn't a sharp step.
	var radius_from_town := Vector2(x,z).length()
	if radius_from_town<350:
		falloff = maxf(falloff,lerpf(85.0,42.0,smoothstep(220,350,radius_from_town)))
	var nearest := falloff
	var near_edge := ""
	var formation := h
	for edge: String in graph.local_edges(point,falloff,false):
		var curve: Curve3D = graph.curves[edge]
		var center := curve.get_closest_point(point)
		var separation := point.distance_to(center)
		if separation < nearest:
			nearest = separation
			near_edge = edge
			formation = _design_height(center)
			if edge.ends_with("/bridge"):
				formation = minf(h,formation)
	# Keep the departure forecourt level with its pump and doorway.
	var cut_depth := lerpf(0.06,1.10,smoothstep(28,66,radius_from_town))
	if region.mountains>0 and nearest<falloff:
		var rise := maxf(0,nearest-15)*.85
		h = lerpf(h,clampf(h,formation-rise,formation+rise),region.mountains*(1-smoothstep(15,falloff,nearest)))
	h = lerpf(formation-cut_depth,h,smoothstep(15,falloff,nearest))
	# A pull-off shares its grade with the adjacent road. Keep its camp
	# level and feather the driveway into the shoulder outside the lane.
	for bay: Vector3 in _stop_pads[sector][1]:
		d = Vector2(bay.x-x,bay.z-z).length()
		if d<62: h = lerpf(h,bay.y,smoothstep(10,21,nearest)*(1-smoothstep(24,62,d)))
	# A junction has a common road formation beneath its exterior shoulders.
	# Bring the terrain grid up to this grade through the turning area, then
	# feather it back to the usual deeper lane cut on the far approaches.
	if not near_edge.is_empty():
		for node: String in graph.endpoints[near_edge]:
			if graph.adjacency[node].size()<3: continue
			var offset: Vector3 = point-graph.nodes[node]
			var radius := offset.length()
			if radius>=40: continue
			var plane := _junction_plane(node)
			var grade := plane.y+offset.x*plane.x+offset.z*plane.z
			var cut := grade-0.09 if node!="station" else minf(h,grade-0.06)
			h = lerpf(cut,h,smoothstep(24,40,radius))
	_heights[key] = h
	return h

func _terrain_height(x: float,z: float) -> float:
	var ix := floori(x/GRID)
	var iz := floori(z/GRID)
	var fx := x/GRID-ix
	var fz := z/GRID-iz
	var a := _grid_height(ix,iz)
	var b := _grid_height(ix+1,iz+1)
	if fx>fz: return a*(1-fx)+_grid_height(ix+1,iz)*(fx-fz)+b*fz
	return a*(1-fz)+_grid_height(ix,iz+1)*(fz-fx)+b*fx

func water_depth(x: float,z: float) -> float:
	return maxf(0,LAKE_LEVEL-ground_height(x,z))

func can_fish(point: Vector3, direction: Vector3) -> bool:
	var forward := Vector2(direction.x,direction.z).normalized()
	if forward.is_zero_approx(): return false
	for edge: String in graph.local_edges(point,75,false):
		for id: String in graph.edge_stops.get(edge,[]):
			if not id.begins_with("rest:angler:"): continue
			var anchor: Vector3 = graph.stops[id]
			var out: Vector3 = graph.curves[edge].get_closest_point(anchor).direction_to(anchor)
			var offset := Vector2(anchor.x-point.x,anchor.z-point.z)+Vector2(out.x,out.z)*7.0
			if offset.length()<17 and offset.dot(forward)>0 and absf(offset.cross(forward))<3: return true
	for distance in range(2,19,2):
		var target := Vector2(point.x,point.z)+forward*distance
		if water_depth(target.x,target.y) >= 0.45: return true
	return false

func _terrain_mesh(origin: Vector3,index: int, step: int) -> Array:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	const width := 101
	var first_x := roundi(stream_x/GRID)-50
	var wet := false
	for row in range(0,11,step):
		for col in 101:
			var ix := first_x+col
			var iz := -(index+1)*10+row
			var before := Time.get_ticks_usec()
			var h := _grid_height(ix,iz)
			_timings.height += Time.get_ticks_usec()-before
			wet = wet or h<LAKE_LEVEL
			var stone := smoothstep(80,175,h)
			var turf: Color = _grid_region(ix*GRID,iz*GRID).ground
			var color := turf.lerp(Color("93938a"),stone)
			if h < 1 and h != 0: color = color.lerp(Color("b2a380"),0.38)
			surface.set_uv(Vector2(ix,iz)*0.46)
			surface.set_color(color.darkened(0.29))
			surface.add_vertex(Vector3(ix*GRID,h,iz*GRID)-origin)
	for row in range(0,10,step):
		for col in range(width-1):
			var a := (row / step)*width+col
			for i in [a,a+1,a+width+1,a,a+width+1,a+width]: surface.add_index(i)
	surface.generate_normals()
	return [surface.commit_to_arrays(),wet]

func _put(batches: Array, shape: int, p: Vector3, size: Vector3, color: Color, yaw := 0.0, roll := 0.0) -> void:
	var basis := Basis.from_euler(Vector3(0, yaw, roll)).scaled_local(size)
	batches[shape].append([Transform3D(basis, p), color])

func _road_width(id: String) -> float:
	return 8.7 if graph.edge_name(id) == "Трасса" else 6.8

const SHOULDER := 6.0
const CONTACT_LAYER := 4
const PATCH_CELL := 16.0
var _patches := {}
var _chunk_cells := {}

# Persist the rendered faces in a small chunk-local spatial index; physics
# uses the same ArrayMesh. At junctions select the uppermost contact.
func _sample_face(result: Dictionary, point: Vector2, tri: Array) -> void:
	var a: Vector3 = tri[0]
	var b: Vector3 = tri[1]
	var c: Vector3 = tri[2]
	var ab := Vector2(b.x-a.x,b.z-a.z)
	var bc := Vector2(c.x-b.x,c.z-b.z)
	var ca := Vector2(a.x-c.x,a.z-c.z)
	# Include shared edges and endpoints. The built-in strict triangle test
	# rejects some exact vertices, including the departure point.
	if ab.cross(point-Vector2(a.x,a.z)) < -0.0001: return
	if bc.cross(point-Vector2(b.x,b.z)) < -0.0001: return
	if ca.cross(point-Vector2(c.x,c.z)) < -0.0001: return
	var n: Vector3 = tri[3]
	var y := a.y-(n.x*(point.x-a.x)+n.z*(point.y-a.z))/n.y
	if y >= result.height:
		result["height"] = y
		result["normal"] = n
		result["edge_id"] = tri[4]
		result["bank"] = tri[5]

const ROAD_STRIPS := [[0,1],[1,2],[2,5],[5,6],[6,7]]
const QUAD_FACES := [[0,2,1],[0,3,2]]
const QUAD_UV := [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]

# A restored car, book, or tripod can query a destination before the
# corresponding scene exists. Evaluate just the potentially covering spans.
func _unloaded_surface(result: Dictionary, p: Vector2) -> void:
	var center := Vector3(p.x,0,p.y)
	for edge: String in graph.local_edges(center,12,false):
		var curve: Curve3D = graph.curves[edge]
		if center.distance_squared_to(curve.get_closest_point(center)) > 144: continue
		var points := curve.get_baked_points()
		var half := _road_width(edge)*0.5
		for i in points.size()-1:
			var start := points[i]
			var end := points[i+1]
			if p.x<minf(start.x,end.x)-12 or p.x>maxf(start.x,end.x)+12: continue
			if p.y<minf(start.z,end.z)-12 or p.y>maxf(start.z,end.z)+12: continue
			var patch = _junction_span(edge,i,points)
			if patch != null:
				for tri: Array in patch: _sample_face(result,p,tri)
				continue
			var a := _cross_section(points,i,half,edge)
			var b := _cross_section(points,i+1,half,edge)
			var bank: float = (a[1]+b[1])*0.5
			for lane: Array in ROAD_STRIPS:
				var l: int = lane[0]
				var r: int = lane[1]
				var quad := [a[0][l],a[0][r],b[0][r],b[0][l]]
				for face: Array in QUAD_FACES:
					var v0: Vector3 = quad[face[0]]
					var v1: Vector3 = quad[face[1]]
					var v2: Vector3 = quad[face[2]]
					var n := (v2-v0).cross(v1-v0).normalized()
					if n.y>0.001: _sample_face(result,p,[v0,v1,v2,n,edge,bank])

func _surface(x: float,z: float) -> Dictionary:
	var result := {"height":_terrain_height(x,z)}
	var key := Vector2i(floori(x/PATCH_CELL),floori(z/PATCH_CELL))
	var point := Vector2(x,z)
	var index := floori(-z/CHUNK)
	if absf(x-stream_x)>610 or not _chunk_cells.has(index):
		_unloaded_surface(result,point)
	# Courtyards and buildings contribute their contact while their owner is loaded.
	for tri: Array in _patches.get(key,[]): _sample_face(result,point,tri)
	return result

func ground_height(x: float,z: float) -> float:
	return _surface(x,z).height

func surface_at(x: float,z: float,edge_hint := "") -> Dictionary:
	var result := _surface(x,z)
	var point := Vector3(x,0,z)
	var edge: String = result.get("edge_id","")
	result["on_road"] = not edge.is_empty()
	if edge.is_empty():
		edge = graph.nearest(point,edge_hint)
		var ix := floori(x/GRID)
		var iz := floori(z/GRID)
		var a := _grid_height(ix,iz)
		var b := _grid_height(ix+1,iz+1)
		var hx := _grid_height(ix+1,iz)
		var hz := _grid_height(ix,iz+1)
		if x/GRID-ix > z/GRID-iz:
			result["normal"] = Vector3(a-hx,GRID,hx-b).normalized()
		else:
			result["normal"] = Vector3(hz-b,GRID,a-hz).normalized()
		result["bank"] = 0.0
	result["edge_id"] = edge
	result["arc_m"] = graph.curves[edge].get_closest_offset(point)
	return result

func _quad(mesh: SurfaceTool, origin: Vector3, verts: Array, color: Color, index: int, id := "", bank := 0.0, end_color := Color.TRANSPARENT, clip := false, tint: Array = []) -> bool:
	var drawn := false
	if clip:
		var north := -(index+1)*CHUNK
		var south := -index*CHUNK
		var lo := minf(minf(verts[0].z,verts[1].z),minf(verts[2].z,verts[3].z))
		var hi := maxf(maxf(verts[0].z,verts[1].z),maxf(verts[2].z,verts[3].z))
		if hi<north or lo>south: return false
		clip = lo<north or hi>south
	var last := end_color if end_color.a>0 else color
	var colors := [color,color,last,last] if tint.is_empty() else tint
	for indices: Array in QUAD_FACES:
		var a: Vector3 = verts[indices[0]]
		var b: Vector3 = verts[indices[1]]
		var c: Vector3 = verts[indices[2]]
		var normal := (c-a).cross(b-a).normalized()
		if id.is_empty(): mesh.set_normal(normal)
		if not clip:
			for corner: int in indices:
				mesh.set_uv(QUAD_UV[corner])
				mesh.set_color(colors[corner])
				mesh.add_vertex(verts[corner]-origin)
			if not id.is_empty() and normal.y>0.001:
				_index_face([a,b,c,normal,id,bank,index],index)
			drawn = true
			continue
		var uv := [QUAD_UV[indices[0]],QUAD_UV[indices[1]],QUAD_UV[indices[2]]]
		var face := [a,b,c,normal,id,bank,colors[indices[0]],colors[indices[1]],colors[indices[2]],false,uv]
		for part: Array in JunctionMesh.clip_to_chunk(face,index,CHUNK):
			for j in 3:
				mesh.set_uv(part[10][j])
				mesh.set_color(part[6+j])
				mesh.add_vertex(part[j]-origin)
			drawn = true
			if not id.is_empty() and normal.y>0.001:
				_index_face([part[0],part[1],part[2],normal,id,bank,index],index)
	return drawn

func _index_face(tri: Array, index: int) -> void:
	var a: Vector3 = tri[0]
	var b: Vector3 = tri[1]
	var c: Vector3 = tri[2]
	var low := a.min(b).min(c)/PATCH_CELL
	var high := a.max(b).max(c)/PATCH_CELL
	for cx in range(floori(low.x),floori(high.x)+1):
		for cz in range(floori(low.z),floori(high.z)+1):
			var cell := Vector2i(cx,cz)
			if not _patches.has(cell): _patches[cell] = []
			_patches[cell].append(tri)
			_chunk_cells[index][cell] = true

func _junction_reach(node: String) -> float:
	var count: int = graph.adjacency[node].size()
	var entry: Vector2i = _reaches.get(node,Vector2i.ZERO)
	if entry.x==count: return entry.y
	if _reaches.size()>=96: _reaches.erase(_reaches.keys()[0])
	var reach := JunctionMesh.reach(self,node)
	_reaches[node] = Vector2i(count,int(reach))
	return reach

func _junction(node: String):
	if not _junction_meshes.has(node) or _junction_meshes[node].spans.size()!=graph.adjacency[node].size():
		var start := Time.get_ticks_usec()
		if _junction_meshes.size()>=48: _junction_meshes.erase(_junction_meshes.keys()[0])
		_junction_meshes[node] = JunctionMesh.build(self,node)
		_timings.junction = maxi(_timings.get("junction",0),Time.get_ticks_usec()-start)
	return _junction_meshes[node]

func _junction_span(id: String, span: int, points: PackedVector3Array, chunk := -2147483648):
	for end in 2:
		var center := points[0 if end==0 else -1]
		if points[span].distance_squared_to(center)>350*350: continue
		var node: String = graph.endpoints[id][end]
		var count: int = graph.adjacency[node].size()
		if count<3: continue
		if not _junction_meshes.has(node):
			var limit := _junction_reach(node)+18
			var inner := span if end==0 else span+1
			if points[inner].distance_to(center)>=limit: continue
		var patch = _junction(node)
		if patch.spans[id].has(span):
			if chunk==-2147483648: return patch.spans[id][span]
			return patch.chunk_spans[id][span].get(chunk,[])
	return null

# Project all joining strips onto the through-road grade near their common node.
# Outside the throat each branch recovers its own crossfall and shoulder.
func _junction_axis(node: String) -> Vector3:
	var center: Vector3 = graph.nodes[node]
	var roads: Array = graph.adjacency[node].duplicate()
	roads.sort()
	var axis := Vector3.ZERO
	for id: String in roads:
		if id.begins_with("trunk/") or id in ["main","approach"]:
			var v := center.direction_to(_outward(node,id,8.0))
			axis += -v if axis.dot(v)<0 else v
	if axis.is_zero_approx(): axis = center.direction_to(_outward(node,roads[0],8.0))
	return axis.normalized()

func _junction_plane(node: String) -> Vector3:
	if _junction_planes.has(node): return _junction_planes[node]
	var center: Vector3 = graph.nodes[node]
	var axis := _junction_axis(node)
	var gradient := (_design_height(center+axis*4)-_design_height(center-axis*4))/8.0
	var plane := Vector3(axis.x*gradient,_design_height(center),axis.z*gradient)
	_junction_planes[node] = plane
	return plane

func _plan_right(points: PackedVector3Array, i: int, id: String) -> Vector3:
	var prev := points[maxi(i-1,0)]
	var next := points[mini(i+1,points.size()-1)]
	var tangent := prev.direction_to(next)
	# Miter the meeting highway ends to a single line, including their outer shoulders.
	if (i==0 or i==points.size()-1) and (id.begins_with("trunk/") or id in ["main","approach"]):
		var junction: String = graph.endpoints[id][0 if i==0 else 1]
		if graph.adjacency[junction].size()>=2:
			var axis := _junction_axis(junction)
			tangent = -axis if axis.dot(tangent)<0 else axis
	return tangent.cross(Vector3.UP).normalized()

func _cross_section(points: PackedVector3Array, i: int, half: float, id: String) -> Array:
	var p := points[i]
	var right := _plan_right(points,i,id)
	var angle := 0.0
	if i > 0 and i+1 < points.size():
		var prev := points[i-1]
		var next := points[i+1]
		var curvature := (p.direction_to(next)-prev.direction_to(p)).dot(right)/maxf(0.1,prev.distance_to(next)*0.5)
		var end_fade := smoothstep(8,28,minf(p.distance_to(points[0]),p.distance_to(points[-1])))
		angle = clampf(-curvature*32,-deg_to_rad(5),deg_to_rad(5))*end_fade
	right.y = tan(angle)
	p.y = _design_height(p)
	var node := ""
	var plan := points[i]
	var end := 0 if plan.distance_squared_to(points[0])<plan.distance_squared_to(points[-1]) else 1
	var center: Vector3 = points[0 if end==0 else -1]
	if plan.distance_squared_to(center)<36*36:
		var candidate: String = graph.endpoints[id][end]
		if graph.adjacency[candidate].size()>=3: node = candidate
	var plane := Vector3.ZERO if node.is_empty() else _junction_plane(node)
	var trunk := id.begins_with("trunk/") or id in ["approach","main"]
	var strip := []
	for offset: float in [-half-SHOULDER,-half-SHOULDER*0.5,-half,-0.07,0.07,half,half+SHOULDER*0.5,half+SHOULDER]:
		var v := p+right*offset
		if absf(offset)>half:
			v.y = lerpf(v.y,_terrain_height(v.x,v.z)+0.012,smoothstep(half,half+SHOULDER,absf(offset)))
		if not node.is_empty():
			var dx := v.x-center.x
			var dz := v.z-center.z
			var influence := 1.0-smoothstep(12,26,Vector2(dx,dz).length())
			var layer := (0.0 if trunk else -0.016) - (0.024 if absf(offset)>half else 0.0)
			v.y = lerpf(v.y,plane.y+plane.x*dx+plane.z*dz+layer,influence)
		strip.append(v)
	return [strip,angle]

const COVER_COLORS := {"asphalt":Color("565856"),"gravel":Color("aa967e"),"dirt":Color("927555"),"sand":Color("c0a37c")}
func _cover_color(weights: Dictionary) -> Color:
	var color := Color(0,0,0,0)
	for kind: String in weights: color += COVER_COLORS[kind]*float(weights[kind])
	return color

func _road(mesh: SurfaceTool, trim: SurfaceTool, origin: Vector3, index: int, id: String,batches: Array = []) -> bool:
	var curve: Curve3D = graph.curves[id]
	var points := curve.get_baked_points()
	var half := _road_width(id)*0.5
	var shoulder := Color.TRANSPARENT
	var drawn := false
	var previous := []
	var road_seed := Stable.of(id)
	var last_cover := {}
	var covered_index := -1
	for i in points.size()-1:
		var mid := (points[i]+points[i+1])*0.5
		if -mid.z < index*CHUNK-24 or -mid.z > (index+1)*CHUNK+24 or absf(mid.x-stream_x)>640:
			previous = []
			continue
		var patch = _junction_span(id,i,points,index)
		var min_z := minf(points[i].z,points[i+1].z)-half-SHOULDER
		var max_z := maxf(points[i].z,points[i+1].z)+half+SHOULDER
		if (patch==null and (min_z > -index*CHUNK or max_z < -(index+1)*CHUNK)) or (patch!=null and patch.is_empty()):
			previous = []
			continue
		var clip := min_z < -(index+1)*CHUNK or max_z > -index*CHUNK
		if patch != null:
			drawn = true
			for tri: Array in patch:
				for corner in 3:
					mesh.set_color(tri[6+corner])
					mesh.set_uv(Vector2(0.5,0.5))
					mesh.add_vertex(tri[corner]-origin)
				_index_face([tri[0],tri[1],tri[2],tri[3],id,0.0,index],index)
			previous = []
			if i%3!=1: continue
		var cover_a := last_cover if covered_index==i else road_cover_at(Vector2(points[i].x,points[i].z),id)
		if patch!=null and float(cover_a.get("asphalt",0.0))<=.01: continue
		var surface := _cover_color(cover_a)
		var start := previous if not previous.is_empty() else _cross_section(points,i,half,id)
		previous = _cross_section(points,i+1,half,id)
		var a: Array = start[0]
		var b: Array = previous[0]
		if patch == null:
			covered_index = i+1
			last_cover = road_cover_at(Vector2(points[i+1].x,points[i+1].z),id)
			var surface_end := _cover_color(last_cover)
			var palette := RegionSampler.terrain_sample(Vector2(mid.x,mid.z),world_seed)
			shoulder = palette.shoulder.darkened(.24)
			var bank: float = (start[1]+previous[1])*.5
			if not batches.is_empty() and floori(-mid.z/CHUNK)==index and i>=4 and i+5<points.size():
				if not Gallery.append_span(self,batches,origin,id,points,i,half,a,b,palette.id):
					_roadside(batches,origin,id,i,half,bank,a,b,palette)
					if i%4==0: _verge(origin,id,i,half,mid,points[i].direction_to(points[i+1]),palette)
			for lane: Array in ROAD_STRIPS:
				var l: int = lane[0]
				var r: int = lane[1]
				var colors := []
				if l==0 or r==7:
					var soil: Color = palette.ground.darkened(.29)
					colors = [soil,shoulder,shoulder,soil] if l==0 else [shoulder,soil,soil,shoulder]
				drawn = _quad(mesh,origin,[a[l],a[r],b[r],b[l]],surface if l==2 else shoulder,index,id,bank,surface_end if l==2 else shoulder,clip,colors) or drawn
			for side: int in [0,7]:
				_quad(trim,origin,[a[side],b[side],b[side]-Vector3.UP*0.55,a[side]-Vector3.UP*0.55],shoulder,index,"",0.0,Color.TRANSPARENT,clip)
		if float(cover_a.get("asphalt",0.0))>0.01 and i%3==1:
			var lift := Vector3.UP*0.012
			var marks := [a[3].lerp(b[3],0.25),a[4].lerp(b[4],0.25),a[4].lerp(b[4],0.75),a[3].lerp(b[3],0.75)]
			var complete := true
			var uncut = _junction_span(id,i,points) if patch!=null else null
			for j in 4:
				var v: Vector3 = marks[j]
				if patch != null:
					var contact := {"height":-INF}
					for tri: Array in uncut:
						if not tri[9]: _sample_face(contact,Vector2(v.x,v.z),tri)
					if not is_finite(contact.height):
						complete = false
						break
					v.y = contact.height
				marks[j] = v+lift
			var wear := 0.72 + 0.28 * float(posmod(Stable.of(Vector3i(world_seed,road_seed,floori(i/5.0))),101))/100.0
			var paint := surface.lerp(Color("e5cf93"),float(cover_a.get("asphalt",0.0))*wear)
			if complete:
				_quad(trim,origin,marks,paint,index,"",0.0,Color.TRANSPARENT,clip)
	return drawn

var _lamps := PackedVector3Array()
var _posters := []
var _plants := [[],[],[],[],[],[]]
var _line := preload("res://scripts/world/roadside_line.gd").new()
var _young_trunks := PackedVector3Array()
const POSTERS := ["Горячий хлеб у площади","Мастерская у переправы","Домашний чай","Северная почта"]

func _plant(profile, species: String, shape: int, p: Vector3, size: Vector3, color: Color, yaw := 0.0, crown := false, groups: Array = _plants) -> void:
	var year: Vector4 = profile.flora_seasons.get(species,Vector4.ONE)
	var night: float = profile.flora_night.get(species,1.0)
	# The opaque shader uses alpha to distinguish tree crowns from low vegetation.
	color.a = .55+.45*night if crown else .45*night
	var basis := Basis(Vector3.UP,yaw).scaled_local(size)
	groups[shape].append([Transform3D(basis,p),color,Color(year.x,year.y,year.z,year.w)])

# Small irregular stands just beyond the shoulder. Use a separate seed so
# road dressing never changes the generated forest, animals or stop rewards.
func _verge(origin: Vector3, id: String, span: int, half: float, mid: Vector3, forward: Vector3, region: Dictionary) -> void:
	if id.ends_with("/bridge") or id.ends_with("/river"): return
	if mid.distance_squared_to(graph.highway_node(roundi(-mid.z/2500.0)*2))<72*72: return
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(["verge",world_seed,id,span])
	var profile = RegionSampler.Profiles.profile(RegionSampler.choose_region(region,rng.randf()))
	var forest: bool = profile.flora in ["mixed","conifer"]
	var dry: bool = profile.flora in ["grass","scrub"]
	var right := forward.cross(Vector3.UP)
	for side: int in [-1,1]:
		if rng.randf()>(.81 if forest else .55): continue
		var center := mid+forward*rng.randf_range(-6,6)+right*side*(half+rng.randf_range(8.7,13.7))
		if _in_prival(center.x,center.z): continue
		var clear := true
		for road: String in graph.local_edges(center,90,false):
			var curve: Curve3D = graph.curves[road]
			if road!=id and center.distance_squared_to(curve.get_closest_point(center))<26*26:
				clear = false
				break
			for stop: String in graph.edge_stops.get(road,[]):
				var limit := 74.0 if graph.turnouts.has(stop) else 32.0
				if center.distance_squared_to(graph.stops[stop])<limit*limit: clear = false
		if not clear: continue
		var count := rng.randi_range(2,5)
		var pines := rng.randi_range(1,4) if forest and rng.randf()<.82 else 0
		for k in count+pines:
			var is_tree := k>=count
			var out := rng.randf_range(4,14) if is_tree else rng.randf_range(-1.6,2.4)
			var point := center+right*side*out+forward*rng.randf_range(-4.7,4.7)
			var road: Curve3D = graph.curves[id]
			if point.distance_to(road.get_closest_point(point))<half+SHOULDER+1: continue
			point.y = _terrain_height(point.x,point.z)
			if point.y<LAKE_LEVEL+.08: continue
			var tint: Color = region.foliage.lightened(rng.randf_range(.43,.91))
			var yaw := rng.randf_range(0,TAU)
			if is_tree:
				var h := rng.randf_range(.43,1.34)
				var width := h*rng.randf_range(.66,1.18)
				_plant(profile,profile.flora,Models.PINE,point-origin,Vector3(width,h,width),tint,yaw,true)
				_young_trunks.append(point-origin+Vector3.UP*1.2)
			else:
				var kind := Models.SCRUB if dry or k%2==0 else Models.BUSH
				var scale := rng.randf_range(.52,1.31)
				_plant(profile,"scrub",kind,point-origin,Vector3(scale,scale*rng.randf_range(.67,1.13),scale),tint,yaw)

const POST_OFFSET := 1.0

# The first shoulder strip follows the road's crossfall before meeting the
# terrain. Interpolate that exact strip, including its height, at the post foot.
static func _post_foot(strip: Array, side: int) -> Vector3:
	var inner: Vector3 = strip[2 if side==1 else 5]
	return inner.lerp(strip[side],POST_OFFSET/(SHOULDER*.5))

func _post(batches: Array, foot: Vector3, highway: bool, rail: bool, lamp: bool, yaw: float) -> void:
	if lamp:
		_put(batches,0,foot+Vector3.UP*2.6,Vector3(.14,5.2,.14),Color("585a54"))
		_put(batches,0,foot+Vector3.UP*5.2,Vector3(.74,.22,.52),Color("ffe2aa"),yaw)
		_lamps.append(foot+Vector3.UP*5)
	else:
		var paint := Color("dedbc9") if highway or rail else Color("8c735a")
		_put(batches,0,foot+Vector3.UP*.48,Vector3(.15,.96,.15),paint)
	_put(batches,0,foot+Vector3.UP*.78,Vector3(.16,.15,.16),Color("ba613e"))

func _roadside(batches: Array, origin: Vector3, id: String, span: int, half: float, bank: float, a: Array, b: Array, region: Dictionary) -> void:
	var highway := half>4
	var side := 1 if bank>.0001 else 6
	var start := _post_foot(a,side)
	var end := _post_foot(b,side)
	var base := (start+end)*.5
	if _in_prival(base.x,base.z): return
	var flat := Vector3(base.x,0,base.z)
	var rules: Dictionary = RegionSampler.Profiles.profile(region.id).roadside
	var verge: Vector3 = (a[0 if side==1 else 7]+b[0 if side==1 else 7])*.5
	var delta := end-start
	var tangent := delta.normalized()
	var radius := delta.length()/maxf(.00001,(a[2].direction_to(a[5]) as Vector3).angle_to(b[2].direction_to(b[5])))
	var cliff := base.y-_terrain_height(verge.x,verge.z)>float(rules.rail_drop_m)
	var rail := radius<float(rules.rail_radius_m) or cliff or id.ends_with("/river") or id.ends_with("/bridge")
	var curve: Curve3D = graph.curves[id]
	var arc := curve.get_closest_offset(flat)
	var marker := highway and absf(arc-snappedf(arc,rules.marker_interval_m))<delta.length()*.5
	if not highway: marker = (absf(bank)>.015 and span%5==0) or arc<42 or curve.get_baked_length()-arc<42
	var town := graph.highway_node(roundi(-flat.z/2500.0)*2)
	var distance := flat.distance_to(town)
	var parking := false
	for stop: String in graph.edge_stops.get(id,[]):
		var away := flat.distance_to(graph.stops[stop])
		if away<24 or (stop.begins_with("rest:") and away<71): return
		if not stop.begins_with("event:"):
			distance = minf(distance,away)
			parking = parking or (away<34 and stop.get_slice(":",0) in ["lookout","camp"])
	var lamp := distance<float(rules.lamp_radius_m) and span%7==0
	var poster := highway and distance<float(rules.poster_radius_m) and span%113==27
	var shelter: bool = highway and ((distance<140 and span%16==3) or (region.id==6 and absf(arc-snappedf(arc,rules.bus_interval_m))<delta.length()*.5))
	var ditch := verge.y<base.y-.15 and absf(bank)>.01
	if not (rail or marker or lamp or poster or parking or shelter or ditch): return
	for other: String in graph.local_edges(flat,15,false):
		if other == id: continue
		var other_curve: Curve3D = graph.curves[other]
		if flat.distance_to(other_curve.get_closest_point(flat))<_road_width(other)*.5+5: return
	var yaw := atan2(-tangent.x,-tangent.z)
	var roll := float(posmod(Stable.of([world_seed,span,id]),1000))/1000.0
	var edge := verge-origin
	if ditch:
		var channel := Basis.looking_at(tangent,Vector3.UP).scaled_local(Vector3(.65,.075,delta.length()+.04))
		batches[0].append([Transform3D(channel,edge),Color("665e4e")])
	if rail:
		var beam := Basis.looking_at(tangent,Vector3.UP).scaled_local(Vector3(.14,.28,delta.length()+.04))
		batches[0].append([Transform3D(beam,base-origin+Vector3.UP*.88),Color("939da0")])
	if marker or rail or lamp:
		_post(batches,base-origin,highway,rail,lamp,yaw)
		if highway and (marker or lamp):
			var other_side := 7-side
			var opposite := (_post_foot(a,other_side)+_post_foot(b,other_side))*.5
			if not _in_prival(opposite.x,opposite.z):
				var plan := Vector3(opposite.x,0,opposite.z)
				var clear := true
				for road: String in graph.local_edges(plan,15,false):
					if road!=id and plan.distance_to(graph.curves[road].get_closest_point(plan))<_road_width(road)*.5+5:
						clear = false
						break
				if clear: _post(batches,opposite-origin,true,false,lamp,yaw)
	if rail: return
	if parking:
		_put(batches,0,(a[side]+b[side])*.5-origin,Vector3(4,.13,delta.length()+.4),region.shoulder,yaw)
	elif shelter:
		_put(batches,0,edge+Vector3.UP*2.4,Vector3(2.2,.16,4.0),Color("458075"),yaw)
		_put(batches,0,edge+Vector3.UP*.51,Vector3(.61,.15,3.2),Color("b88958"),yaw)
		for sign_dir in [-1,1]:
			_put(batches,0,edge+tangent*1.72*sign_dir+Vector3.UP*1.2,Vector3(.14,2.4,.15),Color("636f65"))
	elif poster:
		_put(batches,0,edge+Vector3.UP*1.45,Vector3(.23,2.9,.26),Color("866648"))
		_put(batches,0,edge+Vector3.UP*3,Vector3(4.5,1.35,.2),Color("a34f35"),yaw)
		_posters.append([edge+Vector3.UP*3-tangent*.11,yaw,POSTERS[int(roll*POSTERS.size())]])
	if not marker: return
	var profile = RegionSampler.Profiles.profile(RegionSampler.choose_region(region,roll))
	var flora: String = profile.flora
	var tuft := .65 if flora=="reeds" else (.16 if flora=="scrub" else .28)
	for i in 3:
		var pos := edge+tangent*(i-1)*.43
		if flora in ["grass","deciduous"] and roll>.45:
			_put(batches,1,pos+Vector3.UP*tuft*.5,Vector3(.23,tuft,.19),region.foliage,roll*TAU)
			_plant(profile,"flowers",2,pos+Vector3.UP*tuft,Vector3(.11,.065,.09),Color("edc87e"))
		else:
			_plant(profile,flora,1,pos+Vector3.UP*tuft*.5,Vector3(.23,tuft,.19),region.foliage,roll*TAU)

func _outward(junction: String,id: String,meters: float) -> Vector3:
	var curve: Curve3D = graph.curves[id]
	var arc := meters if graph.endpoints[id][0] == junction else curve.get_baked_length()-meters
	return curve.sample_baked(arc)


var _stage_start := 0
var _timings := {}
var prepared := {}
var _strips := {}
var strip_hits := 0

static func _faces(arrays: Array) -> PackedVector3Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_INDEX] == null: return vertices
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var result := PackedVector3Array()
	result.resize(indices.size())
	for i in indices.size(): result[i] = vertices[indices[i]]
	return result

static func _lane_faces(arrays: Array, index: int, origin_z: float) -> PackedVector3Array:
	if arrays.is_empty(): return PackedVector3Array()
	var faces := _faces(arrays)
	var north := -(index+1)*CHUNK-origin_z
	var south := -index*CHUNK-origin_z
	# Extend only the physics surface along the grade to cover Jolt seam quantization.
	for i in range(0,faces.size(),3):
		var n := (faces[i+1]-faces[i]).cross(faces[i+2]-faces[i])
		if absf(n.y)<.00001: continue
		for j in range(i,i+3):
			var v := faces[j]
			var dz := -.02 if absf(v.z-north)<.0001 else (.02 if absf(v.z-south)<.0001 else 0.0)
			if dz!=0:
				v.y -= dz*n.z/n.y
				v.z += dz
				faces[j] = v
	return faces

func _finalize(strip: Dictionary, land: Array, far: bool, begin: int) -> void:
	prepared = strip.duplicate()
	prepared.land = land
	prepared.far = far
	prepared.batches = [strip.batches[0].duplicate(),strip.batches[1].duplicate(),strip.batches[2].duplicate()]
	if not far:
		prepared.land_faces = _faces(land[0])
		prepared.lane_faces = _lane_faces(strip.road,strip.key.y,strip.origin.z)
	_sample_stage("faces")
	_timings.cpu = Time.get_ticks_usec()-begin
	prepared.timings = _timings

func _sample_stage(stage: String) -> void:
	var now := Time.get_ticks_usec()
	_timings[stage] = now-_stage_start
	_stage_start = now

func prepare(key: Vector2i, seed_value: int, infinite: bool, town: bool, far: bool) -> void:
	var begin := Time.get_ticks_usec()
	_stage_start = begin
	_timings = {"junction":0,"regions":0,"height":0}
	if world_seed!=seed_value or endless!=infinite or prival_enabled!=town:
		_strips.clear()
	configure(seed_value,infinite)
	if prival_enabled!=town:
		_heights.clear()
	prival_enabled = town
	stream_x = key.x*250.0
	var index := key.y
	var focus := Vector3(stream_x,0,-(index+0.5)*CHUNK)
	graph.local_edges(focus,1200)
	var origin := graph.highway_node(index * CHUNK / RouteGraph.CELL)
	_trim_grid()
	_lamps = PackedVector3Array()
	_posters = []
	_plants = [[],[],[],[],[],[]]
	_young_trunks = PackedVector3Array()
	_patches = {}
	_chunk_cells = {}
	_sample_stage("graph")
	var rng := RandomNumberGenerator.new()
	rng.seed = Stable.of(Vector3i(index, 71, world_seed))

	var batches := [[], [], []]
	var corridor := 625.0
	var land := _terrain_mesh(origin,index,2 if far else 1)
	_sample_stage("terrain")
	if _strips.has(key):
		var strip: Dictionary = _strips[key]
		_strips.erase(key)
		_strips[key] = strip
		strip_hits += 1
		_timings.road = 0
		_timings.decor = 0
		_finalize(strip,land,far,begin)
		return
	var stops := []
	# Every road crossing this strip lies within the navigable terrain corridor.
	var edges := graph.local_edges(Vector3(stream_x,0,-(index+0.5)*CHUNK),corridor+CHUNK,false)
	if far:
		# The leading strip is 375–625 m ahead. Cache nearby approaches before clipping.
		for edge: String in edges:
			for tip: String in graph.endpoints[edge]:
				if graph.adjacency[tip].size()>=3 and focus.distance_squared_to(graph.nodes[tip])<=350*350:
					_junction(tip)
	var roads := SurfaceTool.new()
	_chunk_cells[index] = {}
	var trim := SurfaceTool.new()
	trim.begin(Mesh.PRIMITIVE_TRIANGLES)
	roads.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_roads := false
	var junctions := {}
	var clearings: Array[Vector3] = []
	for id: String in edges:
		has_roads = _road(roads,trim,origin,index,id,batches) or has_roads
	for id: String in edges:
		for junction: String in graph.endpoints[id]:
			var center: Vector3 = graph.nodes[junction]
			if graph.adjacency[junction].size() >= 3 and floori(-center.z/CHUNK) == index:
				junctions[junction] = true
		for stop: String in graph.edge_stops.get(id,[]):
			var point: Vector3 = graph.stops[stop]
			var at_distance := -point.z
			if graph.turnouts.has(stop) and at_distance>index*CHUNK-85 and at_distance<(index+1)*CHUNK+85:
				var spur: PackedVector3Array = graph.turnouts[stop].path
				for sample in range(3,spur.size(),5): clearings.append(spur[sample])
			if not stop.begins_with("event:") and at_distance>index*CHUNK-20 and at_distance<(index+1)*CHUNK+20:
				clearings.append(point)
			if floori(-point.z/CHUNK) != index or absf(point.x-stream_x)>corridor: continue
			stops.append(stop)
	var paved := []
	var details := []
	if has_roads:
		roads.generate_normals()
		paved = roads.commit_to_arrays()
		details = trim.commit_to_arrays()
	_sample_stage("road")
	_line.build(self,edges,origin,index)
	var trunks := _young_trunks
	const CANDIDATES := 90
	var sector := roundi(stream_x/250.0)
	for i in 5*CANDIDATES:
		var column := sector-2+floori(i/float(CANDIDATES))
		if i%CANDIDATES==0: rng.seed = Stable.of(Vector3i(column,index,world_seed))
		var x := column*250.0+rng.randf_range(-125,125)-origin.x
		var z := -rng.randf_range(0.0,125.0)
		var regional := RegionSampler.terrain_sample(Vector2(origin.x+x,origin.z+z),world_seed,true)
		if rng.randf()*CANDIDATES>=float(regional.density): continue
		var biome := RegionSampler.choose_region(regional,rng.randf())
		var leaves: Color = regional.foliage
		var turf: Color = regional.ground
		if (x > 0 and x < 30 and (z > -18 or z < -107)) or (biome in [4,9] and x < -18):
			continue
		var meters := index * CHUNK - z
		var number := roundi(meters/2500.0)
		var base := graph.highway_node(number*2)
		if number>=0 and absf(meters+base.z)<65 and absf(origin.x+x-base.x)<65:
			var yard := station_transform(number).affine_inverse()*Vector3(origin.x+x,0,-meters)
			if yard.x>3 and yard.x<24 and absf(yard.z)<12: continue
			if (number in North.Book.POSTS or number==North.Book.BEACON or North.is_depot(number)) and yard.x>7 and yard.x<28 and absf(yard.z)<26: continue
		if meters >= RouteGraph.FORK-6 and meters <= RouteGraph.JOIN+6 and x > -10 and x < graph.camp_offset+17:
			continue
		var on_road := false
		var prop := Vector3(origin.x+x,0,-meters)
		if _in_prival(prop.x,prop.z): continue
		var in_yard := false
		for place in clearings:
			if prop.distance_squared_to(place)<19*19:
				in_yard = true
				break
		if in_yard: continue
		for id: String in graph.local_edges(prop,12,false):
			var curve: Curve3D = graph.curves[id]
			if prop.distance_to(curve.get_closest_point(prop)) < 12.0:
				on_road = true
				break
		if on_road: continue
		var y := _terrain_height(prop.x,prop.z)
		if y<LAKE_LEVEL: continue
		var h := rng.randf_range(2.7,9.0)
		var col := leaves.lightened(rng.randf_range(0.0,0.18))
		var profile = RegionSampler.Profiles.profile(biome)
		var flora := RegionSampler.Profiles.choose(profile.flora_weights,i+index*17+column*31+world_seed)
		if flora.is_empty(): flora = profile.flora
		var conifer := flora in ["mixed","conifer"] and i%3!=0
		var broadleaf := flora in ["mixed","deciduous"] or (flora=="grass" and i%5==0)
		var foot := Vector3(x,y,z)
		var near_pole := false
		for pole: Array in _line.poles:
			if (pole[0] as Transform3D).origin.distance_squared_to(foot)<2.6*2.6:
				near_pole = true
				break
		if near_pole: continue
		if conifer or broadleaf:
			trunks.append(Vector3(x,y+1.2,z))
		if conifer:
			var width := h*(.112+.007*(i%6))
			_plant(profile,flora,Models.PINE,foot,Vector3(width,h*.137,width),col.lightened(.61),h*3,true)
		elif broadleaf:
			_put(batches,0,Vector3(x,y+h*0.25,z),Vector3(0.44,h*0.50,0.44),Color("776448"))
			_plant(profile,flora,2,Vector3(x,y+h*0.67,z),Vector3(h*0.71,h*0.72,h*0.71),col,0,true)
		elif flora in ["scrub","grass","conifer"]:
			var shrub := Models.SCRUB if flora=="grass" or biome==3 or i%3==0 else Models.BUSH
			var size := .38+h*.122
			_plant(profile,flora,shrub,foot,Vector3(size,size*(.71+.1*(i%5)),size),col.lightened(.62),h*4)
		else:
			_plant(profile,flora,2,Vector3(x,y+0.24,z),Vector3(h*0.42,h*0.21,h*0.38),col if i%2 else turf.darkened(0.14),h)
	_sample_stage("decor")
	if _strips.size()>=12: _strips.erase(_strips.keys()[0])
	_strips[key] = {"key":key,"origin":origin,"road":paved,"trim":details,
		"line":[_line.poles,_line.wires],
		"lamps":_lamps,"posters":_posters,"batches":batches,"plants":_plants,"trunks":trunks,"junctions":junctions,"stops":stops,
		"patches":_patches,"cells":_chunk_cells[index]}
	_finalize(_strips[key],land,far,begin)
