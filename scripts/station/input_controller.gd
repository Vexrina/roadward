extends CanvasLayer

signal pour_finished

const Bindings := preload("res://scripts/ui/bindings.gd")
const Wheel := preload("res://scripts/ui/radial_menu.gd")
const HOLD_THRESHOLD := 0.32

var menu := Wheel.new()
var _resolve: Callable
var _execute: Callable
var _pouring := false
var _source := ""
var _device := -1
var _target_id := 0
var _kind := ""
var _offered: Array = []
var _elapsed := 0.0
var _timed_id := ""
var _timed_elapsed := 0.0
var _check_in := 0.0
var _context_cache := {}
var _stick := Vector2.ZERO

func _ready() -> void:
	layer = 12
	add_child(menu)

func setup(resolve: Callable, execute: Callable) -> void:
	_resolve = resolve
	_execute = execute

func is_holding() -> bool:
	return _source != ""

func is_menu_open() -> bool:
	return menu.visible and is_holding()

func cancel() -> void:
	_source = ""
	_timed_id = ""
	_timed_elapsed = 0
	_check_in = 0
	_target_id = 0
	_stick = Vector2.ZERO
	_offered = []
	menu.hide()
	if _pouring:
		_pouring = false
		pour_finished.emit()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		cancel()

func _context() -> Dictionary:
	if not is_instance_id_valid(_target_id): return {}
	var ctx: Dictionary = _resolve.call()
	var target = ctx.get("target")
	if not is_instance_valid(target) or target.is_queued_for_deletion(): return {}
	if target.get_instance_id() != _target_id or ctx.get("kind","") != _kind: return {}
	return ctx

func _commit(id: String) -> void:
	var ctx := _context()
	cancel()
	for item: Dictionary in ctx.get("actions",[]):
		if item.id == id:
			_execute.call(ctx,id)
			return

func _transfer(ctx: Dictionary, offered: Dictionary, seconds: float, finished: bool) -> void:
	for action: Dictionary in ctx.actions:
		if action.id != offered.id or not action.has("transfer"): continue
		var amount: float = action.transfer.call(seconds)
		if amount > 0: _pouring = true
		# Network confirmation can lag the local progress arc by a few ticks.
		if (finished and not action.get("wait_for_host",false)) or amount < seconds: cancel()
		return
	cancel()

func _process(delta: float) -> void:
	if not is_holding(): return
	_check_in -= delta
	if _check_in<=0:
		_context_cache = _context()
		_check_in = 1.0/20.0
	var ctx := _context_cache
	if ctx.is_empty():
		cancel()
		return
	_elapsed += delta
	if _elapsed < HOLD_THRESHOLD: return
	var timed := _offered.size() == 1 and float(_offered[0].get("hold_time",0)) > 0
	var opening := not menu.visible
	if opening and (_offered.size() > 1 or timed):
		menu.open(ctx.get("label",""),_offered,timed)
		if not timed: menu.aim(_stick * menu.OUTER)
	if timed:
		var duration := maxf(HOLD_THRESHOLD,float(_offered[0].hold_time))
		menu.progress = clampf(_elapsed / duration,0,1)
		menu.queue_redraw()
		if _offered[0].has("transfer"):
			_transfer(ctx,_offered[0],_elapsed if opening else delta,_elapsed >= duration)
		elif _elapsed >= duration: _commit(_offered[0].id)
	elif menu.visible:
		var id := menu.chosen_id()
		if _timed_id!=id:
			if _pouring:
				cancel()
				return
			_timed_id = id
			_timed_elapsed = 0
			menu.held = 0
		if menu.selected<0: return
		var option: Dictionary = _offered[menu.page_start(menu.page)+menu.selected]
		var required := float(option.get("hold_time",0))
		if required>0:
			_timed_elapsed += delta
			menu.held = clampf(_timed_elapsed/required,0,1)
			menu.queue_redraw()
			if option.has("transfer"): _transfer(ctx,option,delta,menu.held>=1)
			elif menu.held>=1: _commit(id)

func handle(event: InputEvent) -> bool:
	var source := ""
	if Bindings.matches(event,"rw_use"):
		source = "keyboard" if event is InputEventKey else "joypad"
	if source != "":
		if event.is_pressed():
			if event.is_echo() or is_holding(): return true
			var ctx: Dictionary = _resolve.call()
			var target = ctx.get("target")
			if not is_instance_valid(target) or ctx.get("actions",[]).is_empty(): return false
			_target_id = target.get_instance_id()
			_kind = ctx.kind
			_offered = ctx.actions.duplicate(true)
			_source = source
			_device = event.device
			_elapsed = 0
		elif _source == source and _device == event.device:
			var id := menu.chosen_id() if menu.visible else str(_offered[0].id)
			var offered: Dictionary = _offered[menu.page_start(menu.page)+menu.selected] if menu.visible and menu.selected>=0 else _offered[0]
			if _pouring or float(offered.get("hold_time",0))>0 and (menu.visible or id.begins_with("kit/") or id=="pour"):
				cancel()
			elif not id.is_empty():
				_commit(id)
			else: cancel()
		return true
	if not is_holding(): return false
	if event.is_pressed() and (Bindings.matches(event,"rw_menu") or event.is_action("ui_cancel") or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT)):
		cancel()
		return true
	if event is InputEventJoypadMotion and event.axis in [JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y]:
		if event.axis == JOY_AXIS_RIGHT_X: _stick.x = event.axis_value
		else: _stick.y = event.axis_value
		if menu.visible: menu.aim(_stick * menu.OUTER)
		return true
	if event is InputEventMouseMotion and menu.visible:
		menu.aim(menu.pointer + event.relative if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else event.position-menu.size/2)
		return true
	if menu.visible and event.is_pressed():
		if event is InputEventKey:
			var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
			if code>=KEY_1 and code<=KEY_8:
				menu.select_sector(code-KEY_1)
				return true
			if code in [KEY_LEFT,KEY_UP,KEY_RIGHT,KEY_DOWN]:
				var direction := -1 if code in [KEY_LEFT,KEY_UP] else 1
				menu.select_sector(0 if menu.selected<0 else posmod(menu.selected+direction,menu.count()))
				return true
		if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			menu.turn_page(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			return true
		if event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			menu.turn_page(1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1)
			return true
	return false
