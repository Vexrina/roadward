extends Control

const Kitchen := preload("res://scripts/items/kitchen.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Motion := preload("res://scripts/items/cooking_motion.gd")
const INK := Color("#172e2c")
const PAPER := Color("#f0e2c2")
const GOLD := Color("#f2c07d")
const PALE := Color("#c7dbce")
const GREEN := Color("#45675b")
const ROW_HEIGHT := 63
const ROW_TOP := 51
const PAGE := 4
const START := 343
const STEP_TEXT := {
	"tap":"Нажмите, чтобы выполнить этап",
	"hold":"Удерживайте до заполнения кольца",
	"rhythm":"Нажимайте, когда метка в центре",
	"stir":"Нажимайте в темпе, удерживая метку в зелёной зоне",
	"fire":"Зажмите для нагрева, отпустите для охлаждения"
}
var session
var options: Array[String] = []
var selected := 0
var insulated := false
var notice := ""
var motion: Motion
var _pressed := false

func setup(controller: Node) -> void:
	session = controller
	custom_minimum_size.y = 415
	size_flags_horizontal = SIZE_EXPAND_FILL
	refresh()

func refresh() -> void:
	var trip = session.game.journey
	options.clear()
	if trip.inventory.cooking.is_empty():
		var nearby: Dictionary = session.nearby(session.target)
		for id: String in Kitchen.recipes():
			if Kitchen.can_start(trip,session.station,Kitchen.recipes()[id],nearby): options.append(id)
		selected = clampi(selected,0,maxi(0,options.size()-1))
	queue_redraw()

func can_insulate() -> bool:
	var bag = session.game.journey.inventory
	return (not bag.cooking.is_empty() and Kitchen.current_step(session.game.journey).get("action") == "serve"
		and Kitchen.recipes()[bag.cooking.dish].serve_in_thermos and bag.empty_thermos() != null)

func move_cursor(direction: int) -> void:
	if motion: return
	if options:
		selected = posmod(selected+direction,options.size())
	elif can_insulate():
		insulated = not insulated
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton: return
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
		move_cursor(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
		accept_event()
		return
	if event.button_index != MOUSE_BUTTON_LEFT: return
	var y: float = event.position.y
	if not event.pressed:
		if _pressed: session.press(false)
		_pressed = false
	elif y > START+43:
		session.close()
	elif y >= START:
		_pressed = true
		session.press(true)
	elif options and y >= ROW_TOP and y < ROW_TOP+ROW_HEIGHT*PAGE:
		var row := floori(selected/float(PAGE))*PAGE+floori((y-ROW_TOP)/ROW_HEIGHT)
		if row < options.size(): selected = row
	elif can_insulate(): move_cursor(1)
	queue_redraw()
	accept_event()

func _text(content: String, y: float, pixels: int, color: Color, centered := false, x := 10.0) -> void:
	var font := get_theme_default_font()
	var width := size.x-x*2.0
	var caption := content
	var limit := pixels
	while limit > 12 and font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,limit).x > width: limit -= 1
	if font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,limit).x > width:
		while caption.length() > 1 and font.get_string_size(caption+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,limit).x > width:
			caption = caption.left(-1)
		caption += "…"
	draw_string(font, Vector2(x,y), caption, HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT, width, limit, color)

func _draw() -> void:
	if not session: return
	var game = session.game
	var state: Dictionary = game.journey.inventory.cooking
	var binding: String = game._binding("rw_use") + " / Y"
	var mode := tr("Активный") if game.active_cooking else tr("Автоматический")
	_text(tr(Kitchen.STATIONS[session.station]) + "   ·   " + mode, 25, 18, GOLD)
	draw_line(Vector2(8,38),Vector2(size.x-8,38),GREEN,1)
	var label := ""
	if state.is_empty():
		if options.is_empty():
			_text(tr("Нет доступных рецептов"),158,20,PAPER,true)
			_text(tr("Проверьте запасы и состояние посуды."),189,16,PALE,true)
		else:
			var first := floori(selected/float(PAGE))*PAGE
			for i in range(first,mini(first+PAGE,options.size())):
				var id := options[i]
				var recipe: Kitchen.Recipe = Kitchen.recipes()[id]
				var y := ROW_TOP+(i-first)*ROW_HEIGHT
				var active := selected == i
				draw_rect(Rect2(4,y,size.x-8,ROW_HEIGHT-5), PAPER if active else GREEN)
				var path := Kitchen.route_label(recipe)
				_text(Catalog.label(id)+("  ·  "+path if path else ""),y+23,18,INK if active else PAPER,false,15)
				_text(Kitchen.ingredients(recipe),y+45,14,INK if active else PALE,false,15)
			_text(tr("↑ ↓  Выбор блюда    ·    %d / %d") % [selected+1,options.size()],326,15,PALE,true)
			label = tr("Выбрать рецепт")
	elif state.get("phase") == "stages":
		var step := Kitchen.current_step(game.journey)
		var recipe: Kitchen.Recipe = Kitchen.recipes()[state.dish]
		_text(Catalog.label(state.dish),70,24,PAPER,true)
		var stage := int(state.index)+1
		_text(tr("Этап %d из %d   ·   %s") % [stage,recipe.steps.size(),tr(Kitchen.TOOLS[step.tool])],96,15,PALE,true)
		if not notice and stage<recipe.steps.size() and state.has("places"):
			var next: Dictionary = recipe.sequence(state.station)[stage]
			if next.station!=step.station:
				_text(tr("Дальше · %s в этом лагере") % tr(Kitchen.STATIONS[next.station]),326,15,GOLD,true)
		var center := Vector2(size.x*0.5,176)
		draw_arc(center,61,-PI/2,TAU-PI/2,96,GREEN,9,true)
		if motion: draw_arc(center,61,-PI/2,TAU*motion.elapsed/motion.duration-PI/2,96,GOLD,9,true)
		var seconds: float = step.seconds - (motion.elapsed if motion else 0.0)
		_text(tr("%.1f с") % seconds,182,23,PAPER,true)
		var input: String = step.input if game.active_cooking or step.input == "hold" else "tap"
		if input in ["rhythm","stir","fire"]:
			var width := size.x - 56.0
			var low := 0.5-Motion.WINDOW/Motion.BEAT if input=="rhythm" else Motion.LOW
			var high := 1.0-low if input=="rhythm" else Motion.HIGH
			draw_rect(Rect2(28,255,width,12),Color("#8b4e36"))
			draw_rect(Rect2(28+width*low,255,width*(high-low),12),Color("#6aae83"))
			var x := 28 + width * (motion.meter if motion else 0.5)
			draw_line(Vector2(x,249),Vector2(x,273),PAPER,4)
		if can_insulate(): _text(tr("← →   В термос" if insulated else "← →   В чашку"),271,17,GOLD,true)
		_text(tr(STEP_TEXT[input]),301,16,PALE,true)
		label = tr(step.label)
	if notice: _text(notice,326,15,GOLD,true)
	if label:
		draw_rect(Rect2(4,START,size.x-8,40),GOLD)
		_text(binding+"    "+label,START+27,18,INK,true)
	_text(tr("Esc    Вернуться в дорогу"),407,15,PALE,true)
