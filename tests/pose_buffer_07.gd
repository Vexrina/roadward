extends SceneTree

const Timeline := preload("res://scripts/network/pose_buffer.gd")
const SPEED := 25.0
const STEP := 1.0/60.0
var failed := false

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		push_error(label)

func packet(sequence: int, frequency := 20.0) -> Dictionary:
	var stamp := sequence/frequency
	var yaw := wrapf(PI-.05+stamp*2,-PI,PI)
	var actor := {"position":Vector3(stamp,0,0),"yaw":yaw,"transition":0,"walking":true}
	return {"stamp":stamp,"sequence":sequence,"speed":SPEED,
		"pose":{"x":stamp*SPEED,"z":0.0,"chassis_y":2.0,"heading":yaw,
			"edge_id":"road","arc_m":stamp*SPEED,"lateral_m":0.0},
		"driver":actor,"riders":{7:actor}}

func _init() -> void:
	var timeline := Timeline.new()
	var position := Vector3(0,2,0)
	check(timeline.push(packet(0),position),"Initial placement")
	timeline.push(packet(1),position)
	timeline.cursor = .025
	var mid: Dictionary = timeline.sample(0.0)
	check(is_equal_approx(mid.pose.x,.625) and is_equal_approx(mid.pose.arc_m,.625),"Half-way along road")
	check(is_equal_approx(absf(mid.pose.heading),PI) and is_equal_approx(absf(mid.driver.yaw),PI),"Shortest arc through 180 degrees")
	check(is_equal_approx(mid.riders[7].position.x,.025),"Actor interpolation")
	check(not timeline.push(packet(0),position) and timeline.last_sequence==1,"Reject stale sample")
	var duplicate := packet(2)
	duplicate.stamp = .05
	timeline.push(duplicate,position)
	check(timeline.last_sequence==1,"Reject repeated timestamp")
	check(timeline.push(packet(40),position) and timeline.resyncs==1 and timeline.samples.size()==1,"Hard correction clears history")
	timeline.clear()
	check(timeline.sample(.05).is_empty() and timeline.resyncs==0 and timeline.last_sequence == -1,"Clean reconnection")

	# 60 seconds, 20 Hz. A 50 ms one-way link with +/- 8 ms arrival jitter
	# drops every twentieth packet. Samples are rendered at an independent 60 Hz.
	var rng := RandomNumberGenerator.new()
	rng.seed = 107
	var received := 0
	var send := 0
	var delivery := .05
	var worst := 0.0
	var stalled := 0
	for frame in 3600:
		var now := frame*STEP
		if now>=delivery:
			if send%20 != 12:
				timeline.push(packet(send),position)
				received += 1
			send += 1
			delivery = send*.05+.05+rng.randf_range(-.008,.008)
		var sample := timeline.sample(STEP)
		if sample.is_empty(): continue
		var distance: float = sample.pose.x-position.x
		if frame>30:
			if is_zero_approx(distance): stalled += 1
			if distance < -.0001: check(false,"Backwards jump at frame "+str(frame))
			worst = maxf(worst,distance)
		position.x = sample.pose.x
	check(received==1139 and timeline.resyncs==0,"5% loss without hard corrections")
	check(worst<=1.081*SPEED*STEP,"No catch-up jumps")
	check(stalled==0,"No frozen frames on isolated losses")
	check(absf(position.x-60*SPEED) < .20*SPEED,"Limited playout delay")
	print("Timeline 20 Hz, 100 ms RTT, 5% loss, received=",received," max_step_m=",worst," stalls=",stalled," resets=",timeline.resyncs)
	# A second run reproduces clustered losses on the live 30 Hz channel.
	timeline.clear()
	send = 0
	received = 0
	position.x = 0.0
	stalled = 0
	worst = 0.0
	delivery = .05
	rng.seed = 711
	for frame in 3600:
		var now := frame*STEP
		if now>=delivery:
			# One single and one double gap per 60 packets.
			if send%60 not in [14,45,46]:
				timeline.push(packet(send,30.0),position)
				received += 1
			send += 1
			delivery = send/30.0+.05+rng.randf_range(-.008,.008)
		var sample := timeline.sample(STEP)
		if sample.is_empty(): continue
		var distance: float = sample.pose.x-position.x
		if frame>30:
			if is_zero_approx(distance): stalled += 1
			if distance < -.0001: check(false,"Backwards jump after a burst")
			worst = maxf(worst,distance)
		position.x = sample.pose.x
	check(received in [1708,1709] and timeline.resyncs==0 and stalled==0,"30 Hz clustered losses")
	check(worst<=1.081*SPEED*STEP and absf(position.x-60*SPEED)<.20*SPEED,"Smooth motion with a bounded delay")
	print("Timeline 30 Hz, 100 ms RTT, 5% burst loss, received=",received," max_step_m=",worst," stalls=",stalled," resets=",timeline.resyncs)
	quit(1 if failed else 0)
