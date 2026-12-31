extends RefCounted

## Keep the 30 Hz packet in one datagram. Both endpoints already know the field names.
## Only the unreliable motion channel uses these rows. Saves and the initial state
## still use named fields. Change the lobby protocol when the row layout changes.
const JOURNEY := ["sequence","stamp","seed","endless","stop_id","distance","speed","route","hour","day",
	"clock_scale","absolute_minutes","elapsed"]
const POSE := ["chassis_y","pitch","roll","gear","engine_load","coolant_c","steer_angle","wheel_spin",
	"edge_id","arc_m","direction","lateral_m","heading","road_distance","x","z"]
const DRIVER := ["walking","position","yaw","crouch","visibility","gesture","gesture_time","gesture_serial",
	"look","pouring","held_item","frozen","prone","pet_pose","service_wheel","sleep_surface","gesture_duration"]
const WALKER := ["position","yaw","crouch","transition"]

static func _row(fields: Array, source: Dictionary) -> Array:
	var row := []
	row.resize(fields.size())
	for i in fields.size(): row[i] = source.get(fields[i])
	return row

static func _fields(fields: Array, row: Array) -> Dictionary:
	var source := {}
	for i in fields.size():
		if row[i] != null: source[fields[i]] = row[i]
	return source

static func encode(state: Dictionary) -> Array:
	var walkers := {}
	for peer: int in state.riders: walkers[peer] = _row(WALKER,state.riders[peer])
	return [_row(JOURNEY,state),_row(POSE,state.pose),_row(DRIVER,state.driver),walkers]

static func decode(rows: Array) -> Dictionary:
	if rows.size()!=4 or not rows[3] is Dictionary or rows[3].size()>3: return {}
	if not rows[0] is Array or rows[0].size()!=JOURNEY.size(): return {}
	if not rows[1] is Array or rows[1].size()!=POSE.size(): return {}
	if not rows[2] is Array or rows[2].size()!=DRIVER.size(): return {}
	var state := _fields(JOURNEY,rows[0])
	state.pose = _fields(POSE,rows[1])
	state.driver = _fields(DRIVER,rows[2])
	state.riders = {}
	for peer in rows[3]:
		var data = rows[3][peer]
		if not peer is int or not data is Array or data.size()!=WALKER.size(): return {}
		state.riders[peer] = _fields(WALKER,data)
	return state
