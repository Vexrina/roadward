extends Node

# Packaged release players start a scene. Only a closed-test build contains
# this selector and the three fixed drivers, with no path supplied by the CLI.
const DRIVERS := {
	"--benchmark=stream":"res://bench/stream_bench.gd",
	"--benchmark=drive":"res://bench/driving_bench.gd",
	"--benchmark=network":"res://bench/network_drive.gd",
}

func _ready() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--benchmark="): continue
		if not OS.has_feature("closed_test") or not DRIVERS.has(argument):
			push_error("Unsupported benchmark")
			get_tree().quit(2)
			return
		var driver: Script = load(DRIVERS[argument])
		if not driver or not driver.can_instantiate():
			push_error("Missing benchmark driver")
			get_tree().quit(1)
			return
		add_child(driver.new())
		return
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")
