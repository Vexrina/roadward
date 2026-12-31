extends RefCounted
## Keep the leg joints in the animal's existing box batch. No extra physics
## bodies, skeletons or draw calls for the roadside population.

var mesh: MultiMesh
var hip_y: float
var width: float
var stride := 0.0
var pace := 0.0
var _up: Vector3
var _bottom: float

func build(world, batches: Array, high: float, bulk: float, coat: Color) -> void:
	hip_y = high*.97
	width = bulk
	for leg in 4:
		for shade in [.12,.24,.53]:
			world._put(batches,0,Vector3.ZERO,Vector3.ONE,coat.darkened(shade))

func _part(index: int, from: Vector3, to: Vector3, size: float, depth: float) -> void:
	var axis := from-to
	var frame := Basis(Vector3.RIGHT,atan2(axis.z,axis.y))
	frame = frame.scaled_local(Vector3(size,axis.length()+.018,depth))
	var center := (from+to)*.5
	mesh.set_instance_transform(index,Transform3D(frame,center))
	if _up!=Vector3.ZERO:
		# Support point of this box along the normal of the road, in metres.
		var half := (frame.transposed()*_up).abs().dot(Vector3.ONE)*.5
		_bottom = minf(_bottom,center.dot(_up)-half)

func advance(dt: float, speed: float) -> void:
	var goal := smoothstep(0,4,speed)
	if speed>0: goal = maxf(goal,.25)
	if pace==0 and goal==0: return
	pace = move_toward(pace,goal,dt*6.0)
	stride = fposmod(stride+dt*lerpf(6,19,pace),TAU)
	pose()

func pose(fold := 0.0, up := Vector3.ZERO) -> float:
	_up = up
	_bottom = 0.0
	for leg in 4:
		var side := -1.0 if leg<2 else 1.0
		var fore := 1.0 if leg%2 else -1.0
		var hip := Vector3(side*.15*width,hip_y,fore*.35)
		var angle := stride+(PI if side*fore<0 else 0.0)
		var reach := sin(angle)*pace*(1.0-fold)
		var lift := maxf(0,cos(angle))*pace*(1.0-fold)
		var hoof := Vector3(hip.x,.056,fore*.405)
		hoof.z += hip_y*(reach*.53-fore*fold*.37)
		hoof.y += hip_y*(.27*lift+.16*reach*reach+fold*(.4+side*.06))
		# Two equal links keep the front knees and rear hocks on opposite
		# sides of the hip–hoof line, even with feet folded under the chest.
		var axis := hip-hoof
		var bend := Vector3(0,-axis.z,axis.y).normalized()*fore
		var knee := (hip+hoof)*.5+bend*sqrt(maxf(0,hip_y*hip_y*.237-axis.length_squared()*.25))
		_part(leg*3,hip,knee,.14*width,.16*width)
		_part(leg*3+1,knee,hoof,.083*width,.09*width)
		_part(leg*3+2,hoof+Vector3.UP*.04,hoof+Vector3.DOWN*.045,.107*width,.155*width)
	return _bottom
