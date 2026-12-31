extends RefCounted

const North := preload("res://scripts/story/northern_route.gd")
const Target := preload("res://scripts/story/north_target.gd")
const Seals := preload("res://scripts/story/memento_seals.gd")
const WAITING := "@north/pending"
const RETRY := "@north/retry"

# A teammate can finish the same job, or a stack revision can change
# before the request reaches the host. A rejected action has no reply.
# Re-read the shared page once, never auto-commit or resend a decision.
static func _release_stale(game_ref: WeakRef,target_ref: WeakRef,command: int) -> void:
	var game = game_ref.get_ref()
	var target = target_ref.get_ref()
	if not is_instance_valid(game) or game.page!="north" or game.place_reply!=WAITING: return
	if not is_instance_valid(target) or target!=game.place_target or game.riders.command_id!=command: return
	game.place_reply = RETRY
	game.show_page("north")

static func receive(game, note: String) -> bool:
	if not game.place_reply in [WAITING,RETRY] or not is_instance_valid(game.place_target): return false
	game.place_reply = note
	game.show_page("north")
	return true

static func render(game) -> void:
	var target = game.place_target
	var trip = game.journey
	var s: Dictionary = trip.north
	if not is_instance_valid(target) or not target is Target or s.is_empty():
		game.show_page("")
		return
	var index := North.Book.POSTS.find(target.number)
	var heading := TranslationServer.translate("Северный Фонарь") if target.number==North.Book.BEACON else TranslationServer.translate("Дальняя почта")
	if index>=0: heading = TranslationServer.translate(North.Book.SIGNALS[index].name)
	game.line(TranslationServer.translate("№%d    /    %s    ·    огней %d из 6")%[target.number,heading,North.lit_count(s)],14,game.AMBER)
	var ctx: Dictionary = game.Station.context(game.car,trip)
	var title: String = target.interaction_title(ctx)
	if target.place=="person" and index>=0: title += " · "+TranslationServer.translate(North.Book.SIGNALS[index].role)
	game.line(title,24)
	var actions := North.options(trip,target.number,target.place)
	var answer: String = game.place_reply
	if answer==WAITING:
		game.line("Ждём ответ дежурного…",17)
	elif answer.begins_with("confirm/") and actions.has(answer.get_slice("/",1)):
		var key := answer.get_slice("/",1)
		var words: Array = North.Book.ENDINGS[key]
		game.line(TranslationServer.translate(words[3]),18)
		game.line("Эта запись останется в книге. Передумать можно сейчас.",15,game.AMBER)
		game.button(words[1],choose.bind(game,target,key)).name = "Confirm_"+key
		game.button("Посмотреть другие варианты",choose.bind(game,target,"back"))
	else:
		if answer==RETRY:
			answer = TranslationServer.translate("Дежурный пока не подтвердил действие. Сверь запись с экипажем. Можно повторить запрос.")
		if answer.is_empty() or answer.begins_with("confirm/"): answer = North.note(trip,target.number,target.place)
		game.line(answer,17)
		if target.place=="book" and index>=0 and index<s.pages.size():
			var seals := Seals.new()
			game.body.add_child(seals)
			seals.setup(s,index)
		for id: String in actions:
			var option: Button = game.button(actions[id],choose.bind(game,target,id))
			option.name = "North_"+id
		if s.ending=="relay" and target.place=="wheel" and not game.settings.get_value("story","relay_key",false):
			game.button("Взять ключ для следующей поездки",choose.bind(game,target,"key")).name = "North_key"
	game.button("Закрыть",game.show_page.bind("")).name = "North_close"

static func choose(game, target, key: String) -> void:
	if game.page!="north": return
	var trip = game.journey
	if not is_instance_valid(target) or target!=game.place_target or not game.car.on_foot or game.Station.select(game.car,trip)!=target:
		game.show_page("")
		return
	if key=="back":
		game.place_reply = ""
		game.show_page("north")
		return
	if key=="key" and trip.north.get("ending")=="relay" and target.place=="wheel":
		game.preference("story","relay_key",true)
		game.place_reply = TranslationServer.translate("В следующей поездке у тебя будет ключ от второго дна дядиного почтового ящика.")
		game.show_page("north")
		return
	if not North.options(trip,target.number,target.place).has(key):
		game.place_reply = ""
		game.show_page("north")
		return
	if North.Book.ENDINGS.has(key) and game.place_reply!="confirm/"+key:
		game.place_reply = "confirm/"+key
		game.show_page("north")
		return
	if game.passenger:
		game.riders.send("north/"+key,"north",target.global_position)
		game.place_reply = WAITING
		game.show_page("north")
		game.get_tree().create_timer(3.5).timeout.connect(_release_stale.bind(weakref(game),weakref(target),game.riders.command_id))
		return
	var result: Dictionary = target.request(game.Station.context(game.car,trip),"north/"+key)
	if result.is_empty():
		game.show_page("")
		return
	if key=="relay": game.preference("story","relay_key",true)
	game.place_reply = result.note
	game.car.driver.play_action("greet" if target.place=="person" else "inspect")
	game.update_location()
	game.update_environment(trip.route,trip.hour,trip.game_day())
	if not game._save(): game.message("Не удалось сохранить поездку.")
	if game.host_active: game.send_details()
	game.show_page("north")
	game.refresh()
