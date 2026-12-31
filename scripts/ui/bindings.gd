extends RefCounted

const DEFAULTS := {"rw_use":KEY_E,"rw_switch_camera":KEY_V,"rw_run":KEY_SHIFT,"rw_crouch":KEY_CTRL,"rw_jump":KEY_SPACE,
	"handbrake_toggle":KEY_SPACE,"rw_field":KEY_TAB,"rw_menu":KEY_ESCAPE,
	"rw_voice":KEY_B,"rw_walkie":KEY_T,"rw_voice_mute":KEY_M}
const LABELS := ["Действие","Камера","Бег","Присесть","Прыжок","Ручник","Полевое меню","Меню",
	"Голос рядом","Рация","Выключить речь"]

static func reserved(key: Key) -> bool:
	return key in [KEY_W,KEY_A,KEY_S,KEY_D,KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN] or (key>=KEY_1 and key<=KEY_6)

static func setup(settings: ConfigFile) -> void:
	# An older profile may have bound B, T or M to another action. Leave
	# those choices intact and put only the new voice controls on free keys.
	var taken := {}
	for action: String in DEFAULTS:
		if settings.has_section_key("keys",action):
			var previous = settings.get_value("keys",action)
			if previous is int: taken[previous] = true
	for action: String in ["rw_voice","rw_walkie","rw_voice_mute"]:
		if settings.has_section_key("keys",action) or not taken.has(DEFAULTS[action]): continue
		for key in [KEY_G,KEY_H,KEY_N,KEY_F,KEY_J,KEY_K,KEY_P,KEY_Z,KEY_O,KEY_L,KEY_X,KEY_C]:
			if not taken.has(key):
				taken[key] = true
				settings.set_value("keys",action,key)
				break
	# A restored default can also displace another custom binding. Resolve
	# conflicts before touching InputMap so valid key swaps still work.
	for pass_index in DEFAULTS.size():
		var claimed := {}
		var changed := false
		for action: String in DEFAULTS:
			var code = settings.get_value("keys",action,DEFAULTS[action])
			var invalid: bool = not code is int or code<=0 or reserved(code)
			if not invalid and claimed.has(code):
				var other: String = claimed[code]
				if action in ["rw_jump","handbrake_toggle"] and other in ["rw_jump","handbrake_toggle"]: continue
				if DEFAULTS[action]==code:
					settings.set_value("keys",other,DEFAULTS[other])
					changed = true
				else: invalid = true
			if invalid:
				settings.set_value("keys",action,DEFAULTS[action])
				changed = true
			else: claimed[code] = action
		if not changed: break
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
