extends CanvasLayer

const Wheel := preload("res://scripts/ui/radial_menu.gd")
const HOLD_THRESHOLD := 0.32

var menu := Wheel.new()
var _resolve: Callable
var _execute: Callable
var _source := ""
var _device := -1
var _target_id := 0
var _kind := ""
var _offered: Array = []
var _elapsed := 0.0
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
	_target_id = 0
	_stick = Vector2.ZERO
	_offered = []
	menu.hide()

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

func _process(delta: float) -> void:
	if not is_holding(): return
	var ctx := _context()
	if ctx.is_empty():
		cancel()
		return
	_elapsed += delta
	if _elapsed < HOLD_THRESHOLD: return
	var timed := _offered.size() == 1 and float(_offered[0].get("hold_time",0)) > 0
	if not menu.visible and (_offered.size() > 1 or timed):
		menu.open(ctx.get("label",""),_offered,timed)
		if not timed: menu.aim(_stick * menu.OUTER)
	if timed:
		var duration := maxf(HOLD_THRESHOLD,float(_offered[0].hold_time))
		menu.progress = clampf(_elapsed / duration,0,1)
		menu.queue_redraw()
		if _elapsed >= duration: _commit(_offered[0].id)

func handle(event: InputEvent) -> bool:
	var source := ""
	if event is InputEventKey and (event.physical_keycode == KEY_E or event.keycode == KEY_E):
		source = "keyboard"
	elif event is InputEventJoypadButton and event.button_index == JOY_BUTTON_Y:
		source = "joypad"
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
			if not id.is_empty():
				_commit(id)
			else: cancel()
		return true
	if not is_holding(): return false
	if event.is_pressed() and (event.is_action("ui_cancel") or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT)):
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
		if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			menu.turn_page(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			return true
		if event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			menu.turn_page(1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1)
			return true
	return false
