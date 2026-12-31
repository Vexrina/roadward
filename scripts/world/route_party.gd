extends RefCounted
## Render a task's passengers and tow from the same authoritative task record
## on host and client. Never claim a seat used by a network player.

const Person := preload("res://scenes/driver/driver.tscn")
const DRAWBAR := 3.92
const AXLE := 1.12
var passenger: Node3D
var wreck: Node3D
var hitch: Node3D
var _attached := false
var _last_pin := Vector3.INF

func clear() -> void:
	if is_instance_valid(passenger): passenger.queue_free()
	if is_instance_valid(wreck): wreck.queue_free()
	passenger = null
	wreck = null
	hitch = null
	_attached = false

func sync(world, car) -> void:
	var task: Dictionary = world.trip.route_task
	var kind: String = task.get("kind","")
	if kind=="ride":
		_ride(car)
	elif is_instance_valid(passenger):
		passenger.queue_free()
		passenger = null
	if kind=="tow":
		if task.get("towing",false):
			_follow(world,car)
		else:
			_parked(world,car,task.target)
	elif is_instance_valid(wreck):
		wreck.queue_free()
		wreck = null
		hitch = null
		_attached = false

func _ride(car) -> void:
	var seat := -1
	for index in car.config.passenger_seats.size():
		if index>0 and car.bed_available(): continue
		if car.passengers.riders.has(index): continue
		seat = index
		break
	if seat<0:
		if is_instance_valid(passenger): passenger.hide()
		return
	if is_instance_valid(passenger) and passenger.visible and passenger.passenger_seat==seat and passenger.config==car.config: return
	if not is_instance_valid(passenger):
		passenger = Person.instantiate()
		car.passengers.add_child(passenger)
		passenger.scale = Vector3.ONE*.91
	passenger.passenger_seat = seat
	passenger.position = car.config.passenger_seats[seat]
	passenger.configure(car.config)
	passenger.sit_passenger()
	passenger.reset_physics_interpolation()
	passenger.show()

func _parked(world, car, target: String) -> void:
	var graph = world.graph
	var point: Vector3 = graph.stops.get(target,graph.station_position(target))
	if not point.is_finite() or Vector2(point.x-car.global_position.x,point.z-car.global_position.z).length_squared()>160*160:
		if is_instance_valid(wreck): wreck.hide()
		return
	var back := Vector3.BACK
	if target.begins_with("station:"):
		var yard: Transform3D = world.station_transform(target.get_slice("/",1).to_int())
		point = yard*Vector3(10,0,-10.35)
		back = yard.basis.z
	else:
		var edge: Curve3D = graph.curves[graph.stop_edge(target)]
		var out := edge.get_closest_point(point).direction_to(point)
		back = out.cross(Vector3.UP)
		if target.begins_with("rest:"):
			point += -out*6.5 + back*2.7
			back = -out
		else: point += back*9
	if not is_instance_valid(wreck): _build(world)
	_attached = false
	hitch.hide()
	wreck.show()
	_align(world,point,back)

func _follow(world, car) -> void:
	if not is_instance_valid(wreck): _build(world)
	var pin: Vector3 = car.to_global(Vector3(0,.47,car.config.hull_size.z*.5+.06))
	if _attached and pin.distance_squared_to(_last_pin)<.000001: return
	# A rigid triangular drawbar rotates around the tow pin. Preserve the rear
	# axle's previous bearing on bends. Snap on teleports and limit jackknifing.
	var rear := Vector3(car.global_basis.z.x,0,car.global_basis.z.z).normalized()
	var direction := rear
	if _attached and pin.distance_squared_to(_last_pin)<100:
		var offset := wreck.global_position+wreck.global_basis.z*AXLE-pin
		offset.y = 0
		if offset.length_squared()>.01:
			direction = rear.rotated(Vector3.UP,clampf(rear.signed_angle_to(offset,Vector3.UP),-1.08,1.08))
	_align(world,pin+direction*DRAWBAR,direction)
	hitch.show()
	wreck.show()
	hitch.look_at(pin,Vector3.UP,true)
	hitch.scale.z = hitch.global_position.distance_to(pin)/(DRAWBAR-1.77)
	if not _attached: wreck.reset_physics_interpolation()
	_attached = true
	_last_pin = pin

func _align(world, point: Vector3, back: Vector3) -> void:
	var front := point-back*AXLE
	back *= AXLE
	var tail := point+back
	front.y = world.ground_height(front.x,front.z)
	tail.y = world.ground_height(tail.x,tail.z)
	wreck.global_transform = Transform3D(Basis.looking_at(tail.direction_to(front),Vector3.UP),front.lerp(tail,.5))

func _build(world) -> void:
	wreck = Node3D.new()
	wreck.name = "TowCar"
	world.add_child(wreck)
	var body := [[],[],[]]
	var paint := Color("bd724e")
	var dark := Color("333a39")
	var glass := Color("526565")
	var trim := Color("dbc797")
	world._put(body,0,Vector3(0,.66,0),Vector3(1.63,.69,3.54),paint)
	world._put(body,0,Vector3(0,1.23,.33),Vector3(1.54,.56,2.14),glass)
	world._put(body,0,Vector3(0,1.57,.33),Vector3(1.61,.14,2.27),paint)
	world._put(body,0,Vector3(0,.68,1.79),Vector3(.51,.17,.04),trim)
	for side: int in [-1,1]:
		world._put(body,0,Vector3(0,.46,side*1.79),Vector3(1.68,.17,.12),dark)
		world._put(body,0,Vector3(side*.61,.79,-1.78),Vector3(.31,.22,.07),trim)
		world._put(body,0,Vector3(side*.61,.79,1.78),Vector3(.31,.22,.07),Color("ab3429"))
		for z in [-.71,.31,1.38]:
			world._put(body,0,Vector3(side*.765,1.26,z),Vector3(.07,.53,.095),paint)
		for z in [-AXLE,AXLE]:
			world._put(body,2,Vector3(side*.81,.32,z),Vector3(.36,.67,.67),dark)
			world._put(body,2,Vector3(side*.91,.32,z),Vector3(.19,.36,.36),trim)
	world._display(wreck,body)
	hitch = Node3D.new()
	wreck.add_child(hitch)
	hitch.position = Vector3(0,.47,-1.77)
	var bars := [[],[],[]]
	for side: int in [-1,1]:
		world._put(bars,0,Vector3(.27*side,0,1.075),Vector3(.084,.083,2.22),trim,-side*.246)
	world._display(hitch,bars)
