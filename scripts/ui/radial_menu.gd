extends Control

const PAPER := Color("#f3ead5")
const INK := Color("#20352f")
const HONEY := Color("#f6c477")
const DEAD_ZONE := 26.0
const OUTER := 176.0

var actions: Array = []
var title := ""
var page := 0
var selected := -1
var pointer := Vector2.ZERO
var progress := -1.0
var _sound := AudioStreamPlayer.new()
var _appearance: Tween

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sound)
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = 16000
	var pcm := PackedByteArray()
	pcm.resize(960)
	for i in 480:
		var t := i / 16000.0
		pcm.encode_s16(i*2, int(3500.0 * sin(TAU*520.0*t) * sin(PI*i/480.0) * exp(-55.0*t)))
	tone.data = pcm
	_sound.stream = tone
	hide()

func open(label: String, offered: Array, duration: bool) -> void:
	title = label
	actions = offered.duplicate(true)
	page = 0
	selected = -1
	pointer = Vector2.ZERO
	progress = 0.0 if duration else -1.0
	show()
	if _appearance: _appearance.kill()
	modulate.a = 0.0
	_appearance = create_tween()
	_appearance.tween_property(self, "modulate:a", 1.0, 0.15)
	queue_redraw()

func paginated() -> bool:
	return actions.size() > 8

func pages() -> int:
	# Spread the actions evenly so every page has at least two sectors.
	return ceili(actions.size() / 8.0)

func page_start(index: int) -> int:
	return floori(float(index * actions.size()) / maxi(1, pages()))

func count() -> int:
	return page_start(page + 1) - page_start(page)

func turn_page(step: int) -> void:
	if not paginated(): return
	page = posmod(page + step, pages())
	aim(Vector2.ZERO)
	queue_redraw()

func aim(offset: Vector2) -> void:
	pointer = offset.limit_length(OUTER)
	var sector := -1
	if progress < 0 and pointer.length() >= DEAD_ZONE and count() > 0:
		sector = floori(fposmod(pointer.angle()+PI/2,TAU) / (TAU/count()))
	if selected != sector:
		selected = sector
		if selected >= 0: _sound.play()
	queue_redraw()

func chosen_id() -> String:
	return str(actions[page_start(page) + selected].id) if selected >= 0 else ""

func _caption(pos: Vector2, width_px: float, words: String, font_size: int, color: Color) -> void:
	draw_multiline_string(ThemeDB.fallback_font, pos - Vector2(width_px/2,0), words, HORIZONTAL_ALIGNMENT_CENTER, width_px, font_size, 3, color)

func _draw() -> void:
	var center := size / 2
	if progress >= 0:
		draw_circle(center, 42, INK)
		draw_arc(center, 36, -PI/2, TAU*progress-PI/2, 48, HONEY, 5, true)
		_caption(center+Vector2(0,6),70,"%d%%" % roundi(progress*100),16,PAPER)
		_caption(center+Vector2(0,66),300,str(actions[0].label),17,PAPER)
		return
	var sectors := count()
	if sectors < 2: return
	var step := TAU/sectors
	for i in sectors:
		var angle := i*step - PI/2
		var points := PackedVector2Array()
		for j in 17:
			points.append(center + Vector2.from_angle(angle+step*j/16.0)*OUTER)
		for j in range(16,-1,-1):
			points.append(center + Vector2.from_angle(angle+step*j/16.0)*61.0)
		var active := selected == i
		draw_colored_polygon(points,HONEY if active else INK)
		draw_line(points[0],points[-1],PAPER,1,true)
		var item: Dictionary = actions[page_start(page)+i]
		var at := center + Vector2.from_angle(angle+step*0.5)*121
		_caption(at - Vector2(0,8),90,str(item.get("icon","◆")),21,INK if active else HONEY)
		_caption(at + Vector2(0,10),94,str(item.label),14,INK if active else PAPER)
	draw_circle(center,60,PAPER)
	_caption(center,114,title,16,INK)
	if paginated():
		_caption(center+Vector2(0,OUTER+25),350,"Колесо / LB · RB    %d / %d" % [page+1,pages()],16,PAPER)
	if pointer.length() >= DEAD_ZONE:
		draw_circle(center+pointer,3,Color.WHITE)
