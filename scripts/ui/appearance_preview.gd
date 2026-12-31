extends Control
## The portrait has its own World3D. Neither its camera nor its directional
## lights can become active in the travel scene.
const Driver := preload("res://scenes/driver/driver.tscn")
const HANDWRITING := preload("res://assets/fonts/Caveat.ttf")
const INK := Color("#234039")
const PAPER := Color("#f1e6cb")
var actor
var camera := Camera3D.new()
var stage := SubViewport.new()
var zoom := 0.0
var yaw := -.22
var _target_zoom := 0.0
var _turning := false
var _height := 1.75
var _elapsed := 0.0
var _portrait := false
var _signature := ""

func setup() -> void:
	name = "Portrait"
	clip_contents = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mouse_default_cursor_shape = CURSOR_DRAG
	mouse_exited.connect(func():
		_turning = false
		mouse_default_cursor_shape = CURSOR_DRAG)
	focus_mode = FOCUS_ALL
	tooltip_text = tr("Потяните для поворота. Колесо меняет масштаб.")
	var frame := SubViewportContainer.new()
	frame.stretch = true
	frame.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(frame)
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	stage.own_world_3d = true
	stage.transparent_bg = true
	stage.msaa_3d = Viewport.MSAA_4X
	stage.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	frame.add_child(stage)
	var lighting := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#dce7f2")
	environment.ambient_light_energy = .66
	lighting.environment = environment
	stage.add_child(lighting)
	_light(Vector3(-32,147,0),Color("#ffe6c3"),1.07)
	_light(Vector3(-9,-115,0),Color("#cee2eb"),.44)
	_light(Vector3(-36,54,0),Color("#ffe8bc"),1.3)
	actor = Driver.instantiate()
	stage.add_child(actor)
	camera.fov = 29
	camera.near = .04
	camera.far = 10.0
	stage.add_child(camera)
	camera.make_current()
	resized.connect(_frame)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

func _light(degrees: Vector3, tint: Color, energy: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = degrees
	light.light_color = tint
	light.light_energy = energy
	stage.add_child(light)

func dress(look: Dictionary) -> void:
	_height = float(look.height) * .01
	actor.dress(look,{})
	actor.stand_for_preview()
	_frame()

func signature(value: String) -> void:
	_signature = value
	queue_redraw()

func close_up(face: bool) -> void:
	_target_zoom = 1.0 if face else 0.0
	if face and absf(wrapf(yaw,-PI,PI)) > 1.34: yaw = -.22
	_frame()

func closer(amount: float) -> void:
	_target_zoom = clampf(_target_zoom + amount,0,1.22)

func turn(amount: float) -> void:
	yaw = wrapf(yaw + amount,-PI,PI)
	_frame()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_turning = event.pressed
			if _turning: grab_focus()
			mouse_default_cursor_shape = CURSOR_MOVE if _turning else CURSOR_DRAG
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP: closer(.12)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN: closer(-.12)
		else: return
	elif event is InputEventMouseMotion and _turning:
		turn(event.relative.x * .012)
	elif event is InputEventScreenDrag:
		turn(event.relative.x * .012)
	elif event is InputEventMagnifyGesture:
		closer(event.factor-1.0)
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT: turn(-.17)
			KEY_RIGHT: turn(.17)
			KEY_UP: closer(.1)
			KEY_DOWN: closer(-.1)
			_: return
	else: return
	accept_event()

func _process(dt: float) -> void:
	if not actor or not is_visible_in_tree(): return
	_elapsed += dt
	actor.preview_idle(_elapsed)
	if not is_equal_approx(zoom,_target_zoom):
		zoom = move_toward(zoom,_target_zoom,dt*4.8)
		_frame()

func _frame() -> void:
	if not actor or size.x < 1 or size.y < 1: return
	var t := minf(1,zoom)
	var span := 2.27 * pow(.51/2.27, zoom)
	var width := lerpf(1.02,.37,t) * pow(.6,maxf(0,zoom-1.0))
	span = maxf(span,width*size.y/size.x)
	# Keep the feet on the same baseline as height changes. Move the optical
	# centre towards the eyes as the lens closes in on the face.
	var center := maxf(span*.427,_height+.065-span*.46)
	center = lerpf(center,_height*.907,smoothstep(.72,1.0,t))
	var distance := span*.5 / tan(deg_to_rad(camera.fov*.5))
	camera.position = Vector3(0,center + distance*lerpf(.055,.014,t),-distance)
	camera.look_at(Vector3(0,center,0))
	actor.rotation.y = yaw
	var portrait := zoom > .025
	if portrait != _portrait:
		_portrait = portrait
		queue_redraw()

func _ridge(level: float, phase: float, pigment: Color) -> void:
	var path := PackedVector2Array([Vector2(0,size.y)])
	for i in 43:
		var x := i / 42.0
		var h := .045*sin(x*8.0+phase)+.013*sin(x*25.0+phase)+.009*cos(x*57.0)
		path.append(Vector2(size.x*x,size.y*(level+h)))
	path.append(size)
	draw_colored_polygon(path,pigment)

func _draw() -> void:
	if size.x < 1 or size.y < 1: return
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO,size),PAPER)
	draw_circle(Vector2(.70*w,.27*h),minf(w,h)*.198,Color("#e9bd7a"),true,-1,true)
	_ridge(.53,.8,Color("#dcd8bc"))
	_ridge(.58,2.1,Color("#c1cbb0"))
	_ridge(.67,.3,Color("#a1b59d"))
	_ridge(.75,2.2,Color("#8da891"))
	for side in [0,1]:
		for i in 17:
			var x := i*w*.022
			if side: x = w-x
			var base := h*(.75+.035*sin(i*.36))
			var peak := base-h*(.07+.15*absf(sin(i*22.2+side))*pow(1.0-i/17.0,1.5))
			var spread := .19*(base-peak)
			for row in 3:
				var p := peak+(base-peak)*.22*row
				var breadth := spread*(.63+.18*row)
				var y := p+(base-peak)*.56
				draw_colored_polygon(PackedVector2Array([Vector2(x,p),Vector2(x+breadth,y),Vector2(x-breadth,y)]),Color("#789580"))
	_ridge(.77,3.8,Color("#aec0a6"))
	_ridge(.84,1.8,Color("#ced0ad"))
	if not _portrait:
		for i in 5:
			draw_set_transform(Vector2(w*.5,h*.94),0,Vector2(1,.125))
			draw_circle(Vector2.ZERO,w*(.29-i*.033),Color("#34504516"),true,-1,true)
		draw_set_transform(Vector2.ZERO)
		var base := h*.94
		var unit := h/227.0
		for cm in range(0,201,10):
			var y := base-cm*unit
			var bold := cm%50 == 0
			draw_line(Vector2(15,y),Vector2(30 if bold else 22,y),Color("#425c5180"),1.0,true)
			if bold and cm>0: draw_string(get_theme_default_font(),Vector2(35,y+4),str(cm),HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color("#456357"))
		if not _signature.is_empty():
			draw_string(HANDWRITING,Vector2(16,h-18),_signature,HORIZONTAL_ALIGNMENT_RIGHT,w-34,28,INK)
	draw_rect(Rect2(Vector2(6,6),size-Vector2(12,12)),Color("#38564a4b"),false,1.0)
	if has_focus(): draw_rect(Rect2(Vector2.ONE,size-Vector2(2,2)),Color("#f5bc65"),false,3.0)
