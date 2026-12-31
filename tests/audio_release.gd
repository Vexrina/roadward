extends RefCounted
## A stopped AudioStreamPlayer can be gone before the mixer releases its
## playback. Observe the actual backends, including paused Ogg streams.

var _pending: Array[WeakRef] = []

func _init(root: Node) -> void:
	for kind in ["AudioStreamPlayer","AudioStreamPlayer2D","AudioStreamPlayer3D"]:
		for player in root.find_children("*",kind,true,false):
			if player.has_stream_playback():
				_pending.append(weakref(player.get_stream_playback()))

func released(tree: SceneTree) -> bool:
	var deadline := Time.get_ticks_msec()+2000
	while _pending.any(func(ref: WeakRef): return ref.get_ref()!=null):
		if Time.get_ticks_msec()>=deadline: return false
		await tree.process_frame
	return true
