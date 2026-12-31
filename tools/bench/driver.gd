extends Node
## The editor's standalone SceneTree drivers share the running tree in an
## exported game. They only need the root window, frame signals and timers.
var root: Window:
	get: return get_tree().root
var process_frame: Signal:
	get: return get_tree().process_frame
var physics_frame: Signal:
	get: return get_tree().physics_frame

func create_timer(seconds: float) -> SceneTreeTimer:
	return get_tree().create_timer(seconds)

func quit(code := 0) -> void:
	get_tree().quit(code)
