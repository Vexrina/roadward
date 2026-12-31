extends Button
## Vector swatches remain sharp at any project scale and keep full-sized
## keyboard focus targets even when a row contains eight presets.
const Appearance := preload("res://scripts/driver/appearance.gd")
const AMBER := Color("#f6c477")
const PAPER := Color("#f4ead4")
var key: String
var index: int
var pigment: Color

func setup(kind: String, id: int, title: String) -> void:
	key = kind
	index = id
	name = kind + str(id)
	tooltip_text = title
	accessibility_name = title
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	flat = true
	toggle_mode = true
	size_flags_horizontal = SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(30,57 if key == "body" else 48)
	if key in Appearance.PALETTES: pigment = Color(Appearance.PALETTES[key][index])
	for state in ["normal","pressed","hover","hover_pressed","focus"]:
		add_theme_stylebox_override(state,StyleBoxEmpty.new())
	for signal_event: Signal in [focus_entered,focus_exited,mouse_entered,mouse_exited]:
		signal_event.connect(queue_redraw)

func _draw() -> void:
	var ink := Color("#1e3832") if button_pressed else PAPER
	var style := StyleBoxFlat.new()
	style.bg_color = AMBER if button_pressed else Color("#405f55") if is_hovered() else Color("#324d45")
	style.set_corner_radius_all(6)
	if has_focus():
		style.set_border_width_all(2)
		style.border_color = PAPER
	draw_style_box(style,Rect2(Vector2.ZERO,size))
	var scale_factor := minf(1.0,size.x/43.0)
	var center := (size*.5).round()
	if key == "body":
		var shape: Vector3 = Appearance.BODY[index]
		draw_set_transform(center,0,Vector2((shape.x-.67)*2.65,(shape.y-.65)*2.6)*scale_factor)
		draw_circle(Vector2(0,-17),4,ink,true,-1,true)
		var shoulders := 7.3
		var waist := 5.2 + (shape.z-1.0)*9.0
		draw_colored_polygon(PackedVector2Array([Vector2(-shoulders,-11),Vector2(shoulders,-11),Vector2(waist,4),Vector2(-waist,4)]),ink)
		for side in [-1,1]:
			draw_line(Vector2(side*6,-10),Vector2(side*10,3),ink,3.8,true)
			draw_line(Vector2(side*3,2),Vector2(side*4,20),ink,4.7,true)
	elif key == "face":
		var face: Vector3 = Appearance.FACE[index]
		draw_set_transform(center,0,Vector2(face.x,face.y)*scale_factor)
		var jaw := 7.8 + (face.x-1)*23
		var contour := PackedVector2Array([Vector2(-11,-9),Vector2(-5,-14),Vector2(5,-14),Vector2(11,-9),Vector2(11,2),Vector2(jaw,10),Vector2(3,14),Vector2(-3,14),Vector2(-jaw,10),Vector2(-11,2),Vector2(-11,-9)])
		draw_polyline(contour,ink,1.9,true)
		for side in [-1,1]:
			draw_circle(Vector2(side*4.9,-1),1.6,ink,true,-1,true)
		draw_line(Vector2(-3,7),Vector2(3,7),ink,1.6,true)
	else:
		draw_circle(center,17*scale_factor,Color("#172925"),true,-1,true)
		draw_circle(center,15.5*scale_factor,pigment,true,-1,true)
		if button_pressed:
			var mark := Color("#132620") if pigment.get_luminance()>.5 else Color.WHITE
			draw_polyline(PackedVector2Array([center+Vector2(-6,0),center+Vector2(-1,5),center+Vector2(7,-5)]),mark,2.4,true)
	draw_set_transform(Vector2.ZERO)
