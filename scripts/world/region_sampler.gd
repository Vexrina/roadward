extends RefCounted

const Profiles := preload("res://scripts/world/region_data.gd")
const Stable := preload("res://scripts/world/stable_hash.gd")
const SPACING := 14000.0
const ECOTONE_HALF := 1250.0
const PAVEMENT_HALF := 30.0
static var _lock := Mutex.new()
static var _cells := {}
static var _interiors := {}
static var _uniform_tiles := {}
const TILE := 250.0

static func _cached(cache: Dictionary, key: Vector3i):
	_lock.lock()
	var value = cache.get(key)
	if value != null:
		cache.erase(key)
		cache[key] = value
	_lock.unlock()
	return value

static func _remember(cache: Dictionary, key: Vector3i, value: Variant, limit: int) -> void:
	_lock.lock()
	if cache.size() >= limit and not cache.has(key):
		for oldest in cache:
			cache.erase(oldest)
			break
	cache[key] = value
	_lock.unlock()

static func _layer(cell: Vector2i) -> int:
	if cell == Vector2i.UP: return 0
	return (cell.x & 1) + 2 * (cell.y & 1)

static func _biome(cell: Vector2i, seed_value: int, known: Dictionary) -> int:
	if cell == Vector2i.ZERO: return 0
	if cell == Vector2i.UP: return 1
	if known.has(cell): return known[cell]
	var district := Vector2i(posmod(cell.x, 8), posmod(cell.y, 8))
	if district == Vector2i(0, 6): return 5
	if district == Vector2i(3, 3): return 7
	if district.x in [2,3,4] and district.y in [2,3,4]: return 6
	var layer := _layer(cell)
	var bits := Stable.of(Vector3i(cell.x, cell.y, seed_value))
	var nearby := {}
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var other := cell + Vector2i(dx, dy)
			if _layer(other) < layer:
				nearby[_biome(other, seed_value, known)] = true
	var candidates := []
	for id in Profiles.NAMES.size():
		if id == 8 or (id == 7 and layer != 3): continue
		var compatible := true
		for other: int in nearby:
			if not Profiles.neighbors(id, other):
				compatible = false
				break
		if compatible: candidates.append(id)
	var selected := 8 if candidates.is_empty() else int(candidates[posmod(bits >> 20, candidates.size())])
	if 7 in candidates: selected = 7
	known[cell] = selected
	return selected

static func _sites(center: Vector2i, seed_value: int) -> Array:
	var key := Vector3i(center.x,center.y,seed_value)
	var cached = _cached(_cells, key)
	if cached != null: return cached
	var sites := []
	var known := {}
	for dx in range(-1,2):
		for dz in range(-1,2):
			var cell := center+Vector2i(dx,dz)
			var bits := Stable.of(Vector3i(cell.x,cell.y,seed_value))
			var origin := Vector2(cell)*SPACING
			if cell != Vector2i.ZERO:
				origin += Vector2((bits&1023)/1023.0-0.5,((bits>>10)&1023)/1023.0-0.5)*SPACING*0.32
			sites.append([origin,_biome(cell, seed_value, known)])
	_remember(_cells, key, sites, 256)
	return sites

# A signed distance to a Voronoi bisector changes at most one metre per
# metre travelled. Certify the whole tile at its centre before sharing data.
static func _uniform_region(center: Vector2, seed_value: int) -> int:
	var sites := _sites(Vector2i((center/SPACING).round()),seed_value)
	var nearest: Array = sites[0]
	var best := center.distance_squared_to(nearest[0])
	for site: Array in sites:
		var distance := center.distance_squared_to(site[0])
		if distance<best:
			best = distance
			nearest = site
	for site: Array in sites:
		if site[0]==nearest[0]: continue
		var distance: float = (center.distance_squared_to(site[0])-best)/(2.0*nearest[0].distance_to(site[0]))
		if distance<ECOTONE_HALF+TILE*0.708: return -1
	return nearest[1]

static func terrain_sample(xz: Vector2, seed_value: int, landscape_only := false) -> Dictionary:
	var tile := Vector2i((xz/TILE).floor())
	var key := Vector3i(tile.x,tile.y,seed_value)
	var cached = _cached(_uniform_tiles, key)
	var id: int
	if cached == null:
		id = _uniform_region((Vector2(tile)+Vector2(0.5,0.5))*TILE,seed_value)
		_remember(_uniform_tiles, key, id, 2048)
	else:
		id = cached
	if id<0: return _sample_exact(xz,seed_value,Vector2.ZERO,landscape_only)
	_lock.lock()
	var interior = _interiors.get(id)
	_lock.unlock()
	if interior == null:
		interior = _sample_exact(xz,seed_value)
		_lock.lock()
		_interiors[id] = interior
		_lock.unlock()
	return interior

static func sample(xz: Vector2, seed_value: int) -> Dictionary:
	var result := terrain_sample(xz,seed_value).duplicate()
	result.civilization *= lerpf(1.0,0.55,smoothstep(0,result.decay_m,xz.length()))
	return result

static func cover_along(xz: Vector2, seed_value: int, road_direction: Vector2) -> Dictionary:
	return _sample_exact(xz,seed_value,road_direction.normalized()).surfaces

static func _sample_exact(xz: Vector2, seed_value: int, road_direction := Vector2.ZERO, landscape_only := false) -> Dictionary:
	var cell := Vector2i((xz/SPACING).round())
	var first: Array = []
	var second: Array = []
	var third: Array = []
	var d0 := INF
	var d1 := INF
	var d2 := INF
	for site: Array in _sites(cell,seed_value):
		var d := xz.distance_squared_to(site[0])
		if d<d0:
			third = second
			d2 = d1
			second = first
			d1 = d0
			first = site
			d0 = d
		elif d<d1:
			third = second
			d2 = d1
			second = site
			d1 = d
		elif d<d2:
			third = site
			d2 = d
	var distances := [0.0,(d1-d0)/(2.0*first[0].distance_to(second[0])),(d2-d0)/(2.0*first[0].distance_to(third[0]))]
	var weights := {}
	var surfaces := {}
	var mass := 0.0
	var surface_mass := 0.0
	var sites := [first,second,third]
	for i in 3:
		if distances[i]>=ECOTONE_HALF: continue
		var share := 1.0-smoothstep(0,ECOTONE_HALF,distances[i])
		var id: int = sites[i][1]
		weights[id] = weights.get(id,0.0)+share
		mass += share
		if landscape_only: continue
		var road_distance: float = distances[i]
		if i>0 and not road_direction.is_zero_approx():
			# Along an oblique road the same normal distance spans more metres.
			var boundary_normal: Vector2 = first[0].direction_to(sites[i][0])
			road_distance /= maxf(0.001,absf(road_direction.dot(boundary_normal)))
		var road_share := 1.0-smoothstep(0,PAVEMENT_HALF,road_distance)
		var kind: String = Profiles.profile(id).surface
		if road_share>0.0: surfaces[kind] = surfaces.get(kind,0.0)+road_share
		surface_mass += road_share
	# The authored steppe and taiga are connected through a mixed-forest belt.
	if weights.has(0) and weights.has(1):
		var overlap := minf(weights[0],weights[1])
		weights[2] = weights.get(2,0.0)+2.0*overlap
		for id in [0,1]:
			weights[id] -= overlap
			if weights[id]<=0: weights.erase(id)
	if landscape_only:
		var land := {"weights":{},"id":first[1],"ground":Color(0,0,0,0),"foliage":Color(0,0,0,0),
			"density":0.0,"amplitude":0.0,"frequency":0.0,"mountains":0.0,"formation_falloff_m":0.0}
		for id: int in weights:
			var w: float = weights[id]/mass
			var data = Profiles.profile(id)
			land.weights[data.biome] = w
			land.ground += data.ground*w
			land.foliage += data.foliage*w
			land.amplitude += data.amplitude*w
			land.frequency += data.frequency*w
			land.density += data.density*w
			land.formation_falloff_m += data.formation_falloff_m*w
			if id==5: land.mountains = w
		return land
	var result := {"weights":{},"id":first[1],"ground":Color(0,0,0,0),"foliage":Color(0,0,0,0),"fog_color":Color(0,0,0,0),"light_tint":Color(0,0,0,0),"shoulder":Color(0,0,0,0),"decay_m":0.0,"density":0.0,"amplitude":0.0,"frequency":0.0,"forest_sound":0.0,"mountains":0.0,"civilization":0.0,"formation_falloff_m":0.0,"surfaces":surfaces}
	var highest := 0.0
	for id: int in weights:
		var w: float = weights[id]/mass
		var profile = Profiles.profile(id)
		result.weights[profile.biome] = w
		for field: String in ["ground","foliage","fog_color","light_tint","shoulder","decay_m","density","amplitude","frequency","forest_sound","civilization","formation_falloff_m"]:
			result[field] += profile[field]*w
		if id==5: result.mountains = w
		if w>highest:
			highest = w
			result.id = id
	for kind: String in surfaces: surfaces[kind] /= surface_mass
	result.biome = Profiles.NAMES[result.id]
	result.surface = Profiles.profile(first[1]).surface
	return result

static func choose_region(state: Dictionary, roll: float) -> int:
	for name: String in state.weights:
		roll -= state.weights[name]
		if roll<=0: return Profiles.NAMES.find(name)
	return state.id
