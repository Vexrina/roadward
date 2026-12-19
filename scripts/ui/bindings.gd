extends RefCounted

const DEFAULTS := {"rw_use":KEY_E,"rw_switch_camera":KEY_V,"rw_run":KEY_SHIFT,"rw_crouch":KEY_CTRL,"rw_jump":KEY_SPACE,"rw_field":KEY_TAB,"rw_menu":KEY_ESCAPE}
const LABELS := ["Действие","Камера","Бег","Присесть","Прыжок","Полевое меню","Меню"]

static func setup(settings: ConfigFile) -> void:
	for action: String in DEFAULTS:
		if not InputMap.has_action(action): InputMap.add_action(action)
		assign(action,settings.get_value("keys",action,DEFAULTS[action]))
		if action in ["rw_use","rw_field","rw_menu"]:
			var pad := InputEventJoypadButton.new()
			pad.button_index = {"rw_use":JOY_BUTTON_Y,"rw_field":JOY_BUTTON_X,"rw_menu":JOY_BUTTON_START}[action]
			if not InputMap.action_has_event(action,pad): InputMap.action_add_event(action,pad)

static func assign(action: String, key: Key) -> void:
	for previous in InputMap.action_get_events(action):
		if previous is InputEventKey: InputMap.action_erase_event(action,previous)
	var event := InputEventKey.new()
	event.physical_keycode = key
	InputMap.action_add_event(action,event)

static func matches(event: InputEvent, action: String) -> bool:
	if InputMap.has_action(action):
		if event.is_action(action): return true
		if event is InputEventKey and not event.physical_keycode:
			for binding in InputMap.action_get_events(action):
				if binding is InputEventKey and binding.physical_keycode==event.keycode: return true
		return false
	if event is InputEventKey: return event.physical_keycode==DEFAULTS[action] or event.keycode==DEFAULTS[action]
	return event is InputEventJoypadButton and action=="rw_use" and event.button_index==JOY_BUTTON_Y
