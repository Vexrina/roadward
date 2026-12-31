extends HBoxContainer
## A bound spread. Preserve paragraph boundaries so the journal is readable
## with a screen reader and does not have to rebuild on a network refresh.

const HAND := preload("res://scripts/ui/journal_font.tres")
const INK := Color("#3d4639")
const PAPER := Color("#faf0d8")
const LINE := Color("#7d9d922e")
const MARGIN := Color("#b6625459")
const PAGE_COLOR := Color("#866e52")
const SIZE := 21
const SPACING := 4
const Seals := preload("res://scripts/story/memento_seals.gd")
var _pages: Array[Label] = []
var _text := ""
var _north := {}

func _init() -> void:
	custom_minimum_size.y = 431
	add_theme_constant_override("separation",10)
	for i in 2:
		var padding := MarginContainer.new()
		padding.size_flags_horizontal = SIZE_EXPAND_FILL
		padding.add_theme_constant_override("margin_top",20)
		padding.add_theme_constant_override("margin_bottom",33)
		padding.add_theme_constant_override("margin_left",30)
		padding.add_theme_constant_override("margin_right",16)
		add_child(padding)
		var sheet := Label.new()
		sheet.size_flags_vertical = SIZE_SHRINK_BEGIN
		sheet.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sheet.add_theme_font_override("font",HAND)
		sheet.add_theme_font_size_override("font_size",SIZE)
		sheet.add_theme_constant_override("line_spacing",SPACING)
		sheet.add_theme_color_override("font_color",INK)
		padding.add_child(sheet)
		_pages.append(sheet)

func show_notes(value: String, north := {}) -> void:
	if value == _text and _north==north: return
	_text = value
	_north = north.duplicate(true)
	for page in _pages:
		page.get_parent().add_theme_constant_override("margin_top",20 if _north.is_empty() else 92)
	var lines := value.split("\n")
	var width := maxf(214.0, size.x*.5-51.0) if size.x else 339.0
	var sizes := PackedInt32Array()
	var total := 0
	for line in lines:
		var count := maxi(1,ceili(HAND.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,SIZE).x / width))
		sizes.append(count)
		total += count
	var cut := 0
	var used := 0
	var best := INF
	# Prefer a page break between whole memories. Splitting just before
	# the memento would make it look like it belongs to the next keeper.
	for i in lines.size()-1:
		used += sizes[i]
		var penalty := 0. if lines[i].is_empty() else (7. if not _north.is_empty() else 0.)
		var score := absf(used-total*.5)+penalty
		if score<best:
			best = score
			cut = i+1
	if lines.size() == 1: cut = 1
	_pages[0].text = "\n".join(lines.slice(0,cut))
	_pages[1].text = "\n".join(lines.slice(cut))
	queue_redraw()

func _seal_center(n: int) -> Vector2:
	var half := size.x*.5
	var left := 0. if n<3 else half+5.
	return Vector2(left+24.+(half-36.)*(.5+n%3)/3.,35.)

func _get_tooltip(at: Vector2) -> String:
	for n in _north.get("pages",[]).size():
		if _seal_center(n).distance_to(at)<29.: return Seals.North.memory(_north,n)
	return ""

func _draw() -> void:
	var half := size.x*.5
	var spacing := HAND.get_height(SIZE)+SPACING
	for i in 2:
		var x := 0.0 if i==0 else half+5
		var end := x+half-5
		draw_rect(Rect2(x+2,3,half-5,size.y-3),Color("#c5ae89"))
		draw_rect(Rect2(x,0,half-5,size.y-4),PAPER)
		draw_line(Vector2(x+22,10),Vector2(x+22,size.y-19),MARGIN,1)
		var y := (21 if _north.is_empty() else 93)+HAND.get_ascent(SIZE)
		while y<size.y-27:
			draw_line(Vector2(x+8,y),Vector2(end-8,y),LINE,1)
			y += spacing
		draw_string(HAND,Vector2(end-34,size.y-15),str(i+1),HORIZONTAL_ALIGNMENT_CENTER,24,16,PAGE_COLOR)
	if not _north.is_empty():
		for n in 6:
			var center := _seal_center(n)
			Seals.stamp(self,center,n,_north)
			var label := tr(Seals.North.Book.SIGNALS[n].person) if n<_north.pages.size() else ""
			draw_string(HAND,center+Vector2(-38,42),label,HORIZONTAL_ALIGNMENT_CENTER,76,17,PAGE_COLOR)
	for i in 12:
		var y := lerpf(28.0,size.y-34,i/11.0)
		for x in [half-10,half+10]: draw_circle(Vector2(x,y),2.6,PAGE_COLOR)
		draw_line(Vector2(half-11,y),Vector2(half+11,y),Color("#5b574c"),2)
