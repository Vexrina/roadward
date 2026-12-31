extends Control
## Backpack shortcuts live over the road, clear of the world interaction hint.

const Stack := preload("res://scripts/items/item_stack.gd")
const Icons := preload("res://scripts/items/icons.gd")
const PAPER := Color("#fff1d2")
const AMBER := Color("#f0bd73")
const INK := Color("#1b302dea")
const CELL := Vector2(59,50)
const GAP := 5.0
var _slots := PackedInt32Array()
var _content: Array = []
var _active := -1
var _label := ""
var _progress := -1.0
var _revision := -1
var _inventory
var _normal := StyleBoxFlat.new()
var _selected := StyleBoxFlat.new()
var _empty := StyleBoxFlat.new()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for style in [_normal,_selected,_empty]:
		style.set_corner_radius_all(7)
		style.set_border_width_all(1)
		style.border_color = Color("#d6c6a06b")
		style.bg_color = INK
	_empty.bg_color = Color("#152220ba")
	_selected.bg_color = Color("#72402ade")
	_selected.border_color = AMBER
	_selected.set_border_width_all(2)
	hide()

func update_belt(bag, label: String, progress: float) -> void:
	var changed: bool = _inventory != bag or _revision != bag.revision
	if changed:
		_inventory = bag
		_revision = bag.revision
		_slots = bag.belt_slots()
		_content.clear()
		_active = -1
		for i in _slots.size():
			var stack: Stack = bag.find(_slots[i]) if _slots[i] else null
			if not stack:
				_content.append({})
				continue
			if stack.place == "hand": _active = i
			var texture := Icons.for_stack(stack)
			_content.append({"icon":texture,"count":stack.count,"expired":stack.freshness <= 0.0})
	if changed or _label != label or not is_equal_approx(_progress,progress):
		_label = label
		_progress = progress
		queue_redraw()

func _draw() -> void:
	var font := get_theme_default_font()
	var width := _slots.size() * (CELL.x + GAP) - GAP
	var top := Vector2(roundf((size.x - width) * 0.5),size.y-CELL.y-12)
	if _label:
		var line := font.get_string_size(_label, HORIZONTAL_ALIGNMENT_CENTER, -1, 16)
		var pad := Vector2(12,5)
		var center := Vector2(roundf((size.x - line.x)*0.5),top.y-32)
		draw_style_box(_normal, Rect2(center-pad,line+pad*2))
		draw_string(font,center+Vector2(0,16),_label,HORIZONTAL_ALIGNMENT_LEFT,-1,16,PAPER)
	for i in _slots.size():
		var at := top + Vector2((CELL.x + GAP) * i,0)
		var cell: Dictionary = _content[i]
		var style := _empty if cell.is_empty() else (_selected if i == _active else _normal)
		draw_style_box(style, Rect2(at,CELL))
		draw_string(font,at+Vector2(6,15),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,13,AMBER if i == _active else PAPER)
		if cell.is_empty(): continue
		var tint := Color("#e68767") if cell.expired else Color.WHITE
		draw_texture_rect(cell.icon, Rect2(at+Vector2(14,7),Vector2(32,32)),false,tint)
		if cell.count > 1:
			draw_string(font, at+Vector2(0,45),str(cell.count),HORIZONTAL_ALIGNMENT_RIGHT,CELL.x-6,13,PAPER)
	if _progress >= 0.0:
		draw_rect(Rect2(top+Vector2(0,CELL.y+3),Vector2(width,3)),INK)
		draw_rect(Rect2(top+Vector2(0,CELL.y+3),Vector2(width*_progress,3)),AMBER)
