extends RefCounted

const StopMemory := preload("res://scripts/station/stop_memory.gd")

var path: String
var preserve_backup: bool
var task := -1
var succeeded := false

func _init(destination: String, recovered: bool) -> void:
	path = destination
	preserve_backup = recovered

func submit(state: Dictionary) -> void:
	# The worker owns an immutable snapshot, never the live Journey or its inventory.
	task = WorkerThreadPool.add_task(write.bind(state.duplicate(true)),false,"Roadward autosave")

func write(state: Dictionary) -> void:
	if state.endless: StopMemory.compact(state)
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(state))
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK: succeeded = _replace(temp)
	if not succeeded: DirAccess.remove_absolute(temp)

func _replace(temp: String) -> bool:
	var backup := path + ".bak"
	var rotate := not preserve_backup and FileAccess.file_exists(path)
	if rotate and DirAccess.rename_absolute(path,backup) != OK: return false
	if DirAccess.rename_absolute(temp,path) == OK: return true
	if rotate: DirAccess.rename_absolute(backup,path)
	return false
