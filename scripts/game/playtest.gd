extends RefCounted
## Opt-in, local observations for the external playtest. Identifiers, routes,
## positions and free-form text never leave memory. No timer uses game time.

const HEADER := ["elapsed_seconds","event","stop_type","detail","task_no","distance_m","duration_seconds"]
const SITES := ["station","camp","rest","lookout","lodge","event"]
const TASKS := ["parcel","ride","find","parts","photo","tow"]
const TOWN_RADIUS := 80.0
const DWELL_MS := 3000
const NEXT_STOP_M := 30.0

class Session:
	var role := ""
	var first := true
	var from_town := false
	var departed := false
	var walking := false
	var exit_at := -1
	var braking := false
	var stopped_at := -1
	var last_stop := Vector2.INF
	var view_site := ""
	var task_target := ""
	var task_at := -1
	var task_no := 0
	var task_kind := ""
	var photo_leg := false
	var distance := 0

var _log: FileAccess
var _start := 0
var _run: Session

func _ticks() -> int:
	return Time.get_ticks_msec()

func begin(role := "solo") -> void:
	finish()
	if "--playtest" not in OS.get_cmdline_user_args(): return
	_start = _ticks()
	var path := "user://playtest-%d-%d.csv" % [Time.get_unix_time_from_system(),RandomNumberGenerator.new().randi()]
	_log = FileAccess.open(path,FileAccess.WRITE)
	if not _log:
		push_warning("Playtest log unavailable")
		return
	_run = Session.new()
	_run.role = role if role in ["host","client"] else "solo"
	_log.store_csv_line(HEADER)
	_write("start","",_run.role)

func finish() -> void:
	if not _log: return
	if _run.task_no: _task_event("task_open","")
	_write("finish")
	_log.close()
	_log = null
	_run = null

func _write(event: String, stop_id := "", detail := "", duration_ms := -1, task := false) -> void:
	var site := stop_id.get_slice(":",0)
	if site not in SITES: site = ""
	_log.store_csv_line(["%.2f"%((_ticks()-_start)*.001),event,site,detail,
		str(_run.task_no) if task else "",str(_run.distance) if task else "",
		"%.2f"%(duration_ms*.001) if duration_ms>=0 else ""])
	_log.flush()

func record(event: String, stop_id := "") -> void:
	if not _log: return
	if event in ["use","field","cook","craft","wash","wash_try","photo","sit","talk"]:
		_write(event,stop_id)

func action(id: String, stop_id: String) -> void:
	if not _log: return
	if id in ["cook","tea"] or id.begins_with("kit/start/"): record("cook",stop_id)
	elif id in ["craft","workshop","garden","life_feeder","trail/pet/feeder","trail/make_part","trail/salvage"] or id.begins_with("kit/repair/"): record("craft",stop_id)
	elif id in ["wash","kit/wash","trail/wash"]: record("wash",stop_id)
	elif id=="photo": record("photo",stop_id)
	elif id=="fireside/sit": record("sit",stop_id)
	elif id=="road/talk": record("talk",stop_id)

func request_exit(stop_id: String, speed: float) -> void:
	if not _log: return
	_run.exit_at = _ticks()
	_run.braking = absf(speed)>.05
	_write("exit_request",stop_id,"brake" if _run.braking else "parked")

func exited(stop_id: String) -> void:
	if not _log or _run.walking: return
	_run.walking = true
	var waited := _ticks()-_run.exit_at if _run.exit_at>=0 else -1
	_write("exit",stop_id,"brake" if _run.braking else "parked",waited)
	_run.exit_at = -1
	_run.braking = false

func _task_event(event: String, stop_id: String) -> void:
	var duration := _ticks()-_run.task_at if _run.task_at>=0 else -1
	_write(event,stop_id,_run.task_kind,duration,true)

# A change to the next leg does not restart the stopwatch. A task already
# open at load has no trustworthy start time in this session.
func road_task(task: Dictionary, stop_id: String) -> void:
	if not _log: return
	var target: String = task.get("target","")
	if _run.task_target == target: return
	var done := int(task.get("done",0))
	if _run.task_no:
		var complete := done>=_run.task_no
		var next_leg := not complete and not target.is_empty()
		if _run.photo_leg and (next_leg or complete): _write("photo",stop_id,"task")
		if next_leg:
			_task_event("task_leg",stop_id)
			_run.task_target = target
			_run.photo_leg = task.get("kind")=="photo"
			return
		_task_event("task_done" if complete else "task_cancel",stop_id)
		_run.task_no = 0
		_run.task_target = ""
	if target.is_empty(): return
	_run.task_target = target
	_run.task_at = -1 if _run.first else _ticks()
	_run.task_no = done+1
	_run.task_kind = task.kind if task.get("kind") in TASKS else ""
	_run.photo_leg = _run.task_kind=="photo"
	_run.distance = int(task.get("meters",0))+int(task.get("next",{}).get("meters",0))
	_write("task_resume" if _run.first else "task_start",stop_id,_run.task_kind,-1,true)

func _reason(game, point: Vector2, site: String) -> String:
	var trip = game.journey
	if _run.role=="client": return "rider"
	if trip.fuel<=0 or game.car.vehicle_state.engine=="stalled": return "forced"
	var graph = game.world.graph
	var target: String = trip.route_task.get("target","")
	if not target.is_empty():
		var place: Vector3 = graph.stops.get(target,graph.station_position(target))
		if site==target or point.distance_to(Vector2(place.x,place.z))<60.0: return "task"
	var number: int = trip.destination
	if number<0 and not trip.north.is_empty() and not trip.arrived:
		number = trip.North.station(trip.north.pages.size())
	if number>=0:
		var address: String = trip.North.station_id(trip,number)
		var station: Vector3 = graph.station_position(address)
		if site==address or point.distance_to(Vector2(station.x,station.z))<80.0: return "story"
	# Only an observer can establish intent from the video and questionnaire.
	return "candidate"

func _observe_stop(game, point: Vector2, speed: float, site: String) -> void:
	if not _run.departed:
		if _run.walking or speed<1.0: return
		if _run.from_town and (not game.journey.prival_act.get("cargo",false) or point.length()<TOWN_RADIUS): return
		_run.departed = true
		_write("depart",site,"prival" if _run.from_town else "road")
	if not _run.walking and speed>=1.0:
		_run.stopped_at = -1
		if point.distance_to(_run.last_stop)>=NEXT_STOP_M:
			_run.last_stop = Vector2.INF
			_run.view_site = ""
		return
	if not _run.last_stop.is_finite():
		# Opening a menu can instantly zero the simulation's speed.
		if not _run.walking and (speed>.25 or game.page!=""):
			_run.stopped_at = -1
			return
		if _run.stopped_at<0: _run.stopped_at = _ticks()
		var wait := _ticks()-_run.stopped_at
		if not _run.walking and wait<DWELL_MS: return
		_write("stop",site,_reason(game,point,site),wait)
		_run.last_stop = point
	if site.begins_with("station:") and _run.view_site!=site:
		_run.view_site = site
		var number := site.get_slice("/",1).to_int()
		if game.world.graph.station_name(game.journey.route,number)=="Смотровая":
			_write("view",site)

func observe(game) -> void:
	if not _log: return
	var trip = game.journey
	var site: String = trip.current_stop_id
	var position: Vector3 = game.car.global_position
	var point := Vector2(position.x,position.z)
	if _run.first:
		_run.walking = game.car.on_foot
		_run.from_town = not trip.prival_act.is_empty() and not trip.endless and (
			not trip.prival_act.get("cargo",false) or point.length()<TOWN_RADIUS)
	elif game.car.on_foot and not _run.walking: exited(site)
	elif not game.car.on_foot: _run.walking = false
	road_task(trip.route_task,site)
	_observe_stop(game,point,absf(game.target_speed if game.passenger else game.car.speed),site)
	_run.first = false
