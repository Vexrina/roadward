extends RefCounted

## Timeline in host seconds. A small playout delay leaves room for a dropped packet.
const DELAY := .10
const RESYNC_DISTANCE := 25.0
const LIMIT := 14
const FIELDS := ["x","z","chassis_y","pitch","roll","steer_angle","road_distance","engine_load"]
var samples: Array[Dictionary] = []
var cursor := 0.0
var last_sequence := -1
var resyncs := 0
var _margin := 0.0

func clear() -> void:
	samples.clear()
	last_sequence = -1
	resyncs = 0
	_margin = 0.0

func push(packet: Dictionary, current: Vector3) -> bool:
	if packet.sequence <= last_sequence: return false
	var stamp: float = packet.stamp
	if samples and stamp <= samples.back().stamp: return false
	var point := Vector3(packet.pose.x,packet.pose.chassis_y,packet.pose.z)
	var reset := samples.is_empty() or point.distance_squared_to(current) > RESYNC_DISTANCE*RESYNC_DISTANCE
	if reset:
		if not samples.is_empty(): resyncs += 1
		samples.clear()
		_margin = 0.0
		cursor = stamp-DELAY
	elif packet.sequence>last_sequence+1 and stamp-samples.back().stamp>.05:
		# On a lossy link give a subsequent burst room for one more frame.
		# Return to 100 ms gradually once packets are arriving normally.
		_margin = .02
	last_sequence = packet.sequence
	samples.append(packet)
	if samples.size()>LIMIT: samples.pop_front()
	return reset

func sample(delta: float) -> Dictionary:
	if samples.is_empty(): return {}
	var latest: float = samples.back().stamp
	# Correct drift gently. Never predict a turn the host hasn't taken.
	_margin = move_toward(_margin,0.0,.003*delta)
	var scale := clampf(1.0+(latest-cursor-DELAY-_margin)*.7,.93,1.08)
	cursor = minf(latest,cursor+delta*scale)
	while samples.size()>1 and samples[1].stamp<=cursor: samples.pop_front()
	var a := samples[0]
	if samples.size()==1 or cursor <= a.stamp: return a
	var b := samples[1]
	var t := clampf((cursor-a.stamp)/(b.stamp-a.stamp),0,1)
	var result := a.duplicate()
	var pose: Dictionary = a.pose.duplicate()
	var other: Dictionary = b.pose
	for key: String in FIELDS:
		if pose.has(key) and other.has(key): pose[key] = lerpf(pose[key],other[key],t)
	for angle in ["heading","wheel_spin"]:
		if pose.has(angle) and other.has(angle): pose[angle] = lerp_angle(pose[angle],other[angle],t)
	if pose.edge_id == other.edge_id:
		pose.arc_m = lerpf(pose.arc_m,other.arc_m,t)
		pose.lateral_m = lerpf(pose.lateral_m,other.lateral_m,t)
	result.pose = pose
	result.speed = lerpf(a.speed,b.speed,t)
	if a.has("driver") and b.has("driver"):
		result.driver = _actor(a.driver,b.driver,t)
	var walkers := {}
	for peer in a.get("riders",{}):
		var rider: Dictionary = a.riders[peer]
		var next: Dictionary = b.riders.get(peer,{})
		walkers[peer] = _actor(rider,next,t) if rider.transition == next.get("transition") else rider
	result.riders = walkers
	return result

static func _actor(a: Dictionary,b: Dictionary,t: float) -> Dictionary:
	if a.get("walking",true)!=b.get("walking",true) or not a.has("position") or not b.has("position"): return a
	var actor := a.duplicate()
	actor.position = a.position.lerp(b.position,t)
	actor.yaw = lerp_angle(a.yaw,b.yaw,t)
	if a.has("pet_pose") and b.has("pet_pose"): actor.pet_pose = a.pet_pose.interpolate_with(b.pet_pose,t)
	return actor
