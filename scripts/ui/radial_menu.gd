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
var held := 0.0
var _sound := AudioStreamPlayer.new()
var _appearance: Tween

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sound.bus = "SFX"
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
	title = tr(label)
	actions = offered.duplicate(true)
	for action: Dictionary in actions: action.label = tr(action.label)
	held = 0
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

const ICONS := {
	"bag":preload("res://assets/actions/bag.svg"),
	"take":preload("res://assets/actions/take.svg"),
	"talk":preload("res://assets/actions/talk.svg"),
	"fire":preload("res://assets/actions/fire.svg"),
	"can":preload("res://assets/actions/can.svg"),
	"door":preload("res://assets/actions/door.svg"),
	"book":preload("res://assets/actions/book.svg"),
	"music":preload("res://assets/actions/music.svg"),
	"moon":preload("res://assets/actions/moon.svg"),
	"compass":preload("res://assets/actions/compass.svg"),
	"cook":preload("res://assets/actions/cook.svg"),
}
const Symbols := preload("res://scripts/items/icons.gd")

func _icon(id: String) -> Texture2D:
	if id.begins_with("vehicle/") or id.begins_with("trail/pet/"):
		var key := id.get_slice("/",1 if id.begins_with("vehicle/") else 2)
		if Symbols.ACTIONS.has(key): return Symbols.action(key)
	if id == "trail/cook": return ICONS.cook
	if id == "stereo": return Symbols.action("stereo")
	if id.begins_with("transfer/"): return ICONS.take
	if id.begins_with("kit/"): id = id.get_slice("/",1)
	match id.get_slice("/",0):
		"sleep","rest": return ICONS.moon
		"npc","traveler","encounter","prival": return ICONS.talk
		"exit","board","open","close": return ICONS.door
		"pour","pump","fill","siphon","buy": return ICONS.can
		"visit_stop","local_story","open_notebook","take_notebook": return ICONS.book
		"collect","take","move","leave","store": return ICONS.take
		"radio","music": return ICONS.music
		"cook","chop","stir","tea","eat","consume": return ICONS.cook
		"fire","camp": return ICONS.fire
		"panel","forecast","open_navigator": return ICONS.compass
	return ICONS.bag

func select_sector(index: int) -> void:
	if index>=0 and index<count() and progress<0:
		aim(Vector2.from_angle((index+.5)*TAU/count()-PI/2)*120)

const SHORT := {
	"exit":"Выйти","board":"Сесть","panel":"Панель","sleep":"Отдохнуть","forecast":"Прогноз",
	"open_notebook":"Дневник","shelve_notebook":"На полку","pack_notebook":"В рюкзак",
	"take_notebook":"Блокнот","open_navigator":"Навигатор","mount_navigator":"Закрепить",
	"take_paper_map":"Карта","local_story":"Прочесть","visit_stop":"Записаться",
	"collect":"Подобрать","npc":"Поговорить","traveler":"Поговорить","encounter":"Осмотреть",
	"open":"Открыть","close":"Закрыть","pour":"Долить","store":"Положить","take":"Забрать"
}

func _short(item: Dictionary) -> String:
	var id := str(item.id).get_slice("/",0)
	var label := str(item.label).get_slice(" · ",0)
	if id == "vehicle":
		var part := str(item.id).get_slice("/",1)
		if part == "keep_open": return tr("Не закрывать")
		if part == "door":
			return tr(["Водитель","Спереди","Сзади слева","Сзади справа"][clampi(str(item.id).get_slice("/",2).to_int(),0,3)])
		if Symbols.ACTIONS.has(part): return tr(Symbols.ACTIONS[part][0])
	if id == "stereo": return tr("Записи")
	if id == "trail":
		if item.id=="trail/cook": return tr("Готовить")
		var verb := str(item.id).get_slice("/",2)
		if Symbols.ACTIONS.has(verb): return tr(Symbols.ACTIONS[verb][0])
	if SHORT.has(id): label = tr(SHORT[id])
	elif id=="radio": label = label.get_slice(" ",0)
	elif label.length()>12 and label.contains(" "):
		var first := label.get_slice(" ",0)
		if first.length()>=5: label = first
	return label.left(11)+"…" if label.length()>12 else label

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
		draw_texture_rect(_icon(item.id),Rect2(at-Vector2(12,26),Vector2(24,24)),false,INK if active else HONEY)
		var short := _short(item)
		var font_size := 13 if short.length()>9 else 14
		_caption(at + Vector2(0,14),102,short,font_size,INK if active else PAPER)
	draw_circle(center,60,PAPER)
	var caption := str(actions[page_start(page)+selected].label) if selected>=0 else title
	_caption(center-Vector2(0,10),105,caption,14,INK)
	if held>0: draw_arc(center,57,-PI/2,held*TAU-PI/2,42,HONEY,4,true)
	if paginated():
		_caption(center+Vector2(0,OUTER+25),350,tr("Колесо / LB · RB    %d / %d") % [page+1,pages()],16,PAPER)
	if pointer.length() >= DEAD_ZONE:
		draw_circle(center+pointer,3,Color.WHITE)
