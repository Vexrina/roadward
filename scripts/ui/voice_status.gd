extends PanelContainer
## Compact, non-interactive PTT and receiver indicator below the driving HUD.

var label := Label.new()
var meter := ProgressBar.new()

func _ready() -> void:
	name = "VoiceStatus"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_top = 48
	offset_right = -12
	offset_left = -12
	resized.connect(_pin_right)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("#192d2bed")
	frame.set_corner_radius_all(7)
	frame.set_content_margin_all(9)
	add_theme_stylebox_override("panel",frame)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stack)
	label.add_theme_font_size_override("font_size",14)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stack.add_child(label)
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.custom_minimum_size = Vector2(158,4)
	meter.show_percentage = false
	for part in ["background","fill"]:
		var bar := StyleBoxFlat.new()
		bar.bg_color = Color("#405e56") if part=="background" else Color("#ffc879")
		bar.set_corner_radius_all(2)
		meter.add_theme_stylebox_override(part,bar)
	stack.add_child(meter)
	hide()

func _pin_right() -> void:
	# A wider call sign can arrive after layout has already sized the panel.
	position.x = get_viewport_rect().size.x-size.x-12

func update_status(line: String, transmitting: bool, receiving: bool, level: float) -> void:
	if not visible: show()
	var tint := Color("#ffc879") if transmitting else (Color("#b9f1d0") if receiving else Color("#e8e4d6"))
	if label.text != line or meter.visible!=transmitting:
		label.text = line
		label.add_theme_color_override("font_color",tint)
		meter.visible = transmitting
		size = Vector2.ZERO
	if transmitting: meter.value = clampf(sqrt(level)*120.0,0,100)
