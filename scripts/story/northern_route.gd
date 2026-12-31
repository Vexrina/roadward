extends RefCounted

const Book := preload("res://scripts/story/lantern_book.gd")
const Graph := preload("res://scripts/world/route_graph.gd")
const DECISIONS := ["help","trade","pass"]
const POST_PHASES := ["meet","repair","answer","work","thanks","book"]
const LIT_PHASES := ["answer","work","thanks","book"]
const FINAL_PHASES := ["deliver","sealed","beacon","after"]
const AFTER_SEAL := ["sealed","beacon","after"]
const SIGNAL_SEED_TRIES := 64
const PRIVAL_SEED := 107
const STEPS := {
	"meet":"Заговорить с дежурным у фонаря.",
	"repair":"Починить лампу у основания мачты.",
	"answer":"Вернуться к дежурному после сигнала.",
	"work":"Закончить дело у поста.",
	"thanks":"Заглянуть к дежурному перед отъездом.",
	"book":"Поставить штамп в синей книге путников.",
	"deliver":"Привезти опечатанный ящик к Северному Фонарю и поговорить с Милей.",
	"sealed":"Разомкнуть печать на ящике под навесом.",
	"beacon":"Повернуть рукоять у лестницы. Тебе решать, кому оставить свет."
}

static func _t(key: String) -> String:
	return TranslationServer.translate(key)

static func station(index: int) -> int:
	return Book.POSTS[index] if index<Book.POSTS.size() else Book.BEACON

static func station_id(j, number: int) -> String:
	return "station:%d:%d/%d" % [j.route_seed,j.route,number]

static func region(seed_value: int, number: int) -> String:
	return _t(Graph.Regions.Profiles.NAMES[Graph.station_biome(seed_value,number)])

# Only a new, random convoy can opt in to selecting a varied highway. Never
# rewrite a supplied seed, an existing cooperative save, or the authored town.
static func convoy_seed(start: int) -> int:
	for step in SIGNAL_SEED_TRIES:
		var candidate := 1+posmod(start-1+step*104729,2147483646)
		var visited := {}
		for n in Book.POSTS:
			var biome := Graph.station_biome(candidate,n)
			if visited.has(biome): break
			visited[biome] = true
		if visited.size()==Book.POSTS.size(): return candidate
	return PRIVAL_SEED

static func lit_count(state: Dictionary) -> int:
	if state.is_empty(): return 0
	return state.pages.size() + (1 if state.phase in LIT_PHASES else 0)

static func _new(source: String, phase: String) -> Dictionary:
	return {"source":source,"phase":phase,"pages":[],"spare":false,"answer":"","ending":"","shifts":{},"parcels":{}}

static func manifest(j) -> void:
	j.north = _new("convoy","waybill")
	j.destination = 1
	j.paper_map = true
	j.notebook_location = "pack"
	for edge: String in ["approach","main","trunk/1"]: j.record_explored_edge(edge)

static func begin(j, source: String) -> void:
	j.north = _new(source,"meet")
	j.paper_map = true
	if j.notebook_location=="missing": j.notebook_location = "pack"
	j.destination = -1
	_reveal(j,1,station(0))

static func _reveal(j, here: int, next: int) -> void:
	for section in range(here*2,next*2): j.record_explored_edge("trunk/%d"%section)

static func migrate(j) -> void:
	# Leave old letter deliveries at their exact address. When the contract
	# closes, the clerk issues the new waybill in place of the old finale.
	if j.arrived:
		if j.prival_act.get("cargo",false):
			j.prival_act.cargo = false
			j.prival_act.delivered = true
		return
	if j.endless or j.destination>=0: return
	if j.prival_act.get("cargo",false) and j.chapter>=1: begin(j,"prival")
	elif j.chapter>=j.PEOPLE.size(): begin(j,"letters")

static func _whole(v: Variant, top: int) -> bool:
	return typeof(v) in [TYPE_INT,TYPE_FLOAT] and is_finite(v) and v>=0 and v<=top and floor(v)==v

static func restore(state: Dictionary) -> Dictionary:
	if state.is_empty(): return {}
	for page in state.pages: page.day = int(page.day)
	for key in state.shifts: state.shifts[key] = int(state.shifts[key])
	return state

static func valid(state: Variant, save: Dictionary, letters: int) -> bool:
	if not state is Dictionary: return false
	if state.is_empty():
		if save.get("prival_act",{}).get("delivered",false): return save.arrived and save.endless
		return save.endless or (not save.arrived and save.chapter<letters)
	if state.size()!=8 or not state.has_all(["source","phase","pages","spare","answer","ending","shifts","parcels"]): return false
	if not state.source in ["prival","convoy","letters"] or not state.spare is bool: return false
	if not state.phase in POST_PHASES+FINAL_PHASES+["waybill"]: return false
	if not state.pages is Array or state.pages.size()>Book.POSTS.size(): return false
	# A departure just before midnight can add one day to elapsed hours.
	var max_day := floori(save.elapsed/24.)+1
	var day := -1
	for page in state.pages:
		if not page is Dictionary or page.size()!=3: return false
		if not page.get("choice") in DECISIONS or not page.get("spare") is bool or not _whole(page.get("day"),max_day): return false
		if page.day<day: return false
		day = int(page.day)
	if (state.pages.size()==Book.POSTS.size())!=(state.phase in FINAL_PHASES): return false
	if state.phase=="waybill":
		if state.source!="convoy" or save.chapter!=0 or save.destination!=1 or not state.pages.is_empty(): return false
	elif save.destination!=-1 or save.chapter<1: return false
	elif state.source=="convoy" and save.chapter!=1: return false
	elif state.source=="letters" and save.chapter!=letters: return false
	if state.spare and not state.phase in ["repair","answer","work","thanks","book"]: return false
	if state.phase=="book":
		if not state.answer in DECISIONS: return false
	elif state.answer!="": return false
	if (state.phase=="after")!=save.arrived or save.endless!=save.arrived: return false
	if state.phase=="after":
		if not Book.ENDINGS.has(state.ending): return false
	elif state.ending!="": return false
	var act: Dictionary = save.get("prival_act",{})
	if state.source=="prival":
		if act.is_empty() or not act.nina or act.cargo==(state.phase in AFTER_SEAL): return false
		if act.get("delivered",false)!=(state.phase in AFTER_SEAL): return false
	elif not act.is_empty(): return false
	if not state.shifts is Dictionary or state.shifts.size()>7: return false
	for key in state.shifts:
		if not key is String or not _whole(state.shifts[key],max_day): return false
		if key=="watch":
			if state.ending!="keeper" or state.shifts[key]<day: return false
		elif not key.is_valid_int() or str(key.to_int())!=key or key.to_int()<0 or key.to_int()>=state.pages.size() or state.pages[key.to_int()].choice=="pass":
			return false
		elif state.shifts[key]<state.pages[key.to_int()].day: return false
	if not state.parcels is Dictionary or (not state.parcels.is_empty() and state.phase!="after"): return false
	for key in state.parcels:
		if not key is String or not key.is_valid_int() or str(key.to_int())!=key or not is_depot(key.to_int()) or not is_same(state.parcels[key],true): return false
	return true

static func has_cargo(state: Dictionary) -> bool:
	return not state.is_empty() and not state.phase in AFTER_SEAL

static func is_depot(number: int) -> bool:
	# Surviving mail drops become rarer to the north. Do not remove any
	# service station or relocate a contract, including in an old save.
	return number>Book.BEACON and number%(5 if number<60 else (10 if number<120 else 20))==0

static func _reward(number: int) -> int:
	return 5+mini(30,number/10)

static func _parcel(number: int) -> String:
	return "wire" if number<60 else "parts"

static func _next_depot(j) -> int:
	var n := maxi(Book.BEACON+1,ceili((j.distance-j.NEAR)/j.STOP))
	while not is_depot(n) or j.north.parcels.has(str(n)): n+=1
	return n

static func _item_in_hand(j, index: int) -> bool:
	var item: String = Book.SIGNALS[index].item
	if item=="fuel":
		var can = j.inventory.can_at("hand")
		return can != null and can.liters>=1.0 and can.fuel_type==j.inventory.fuel_type
	var held = j.inventory.in_hand()
	return held != null and held.id==item and held.count>0

static func _use_supply(j, index: int) -> bool:
	if j.north.spare: return true
	if not _item_in_hand(j,index): return false
	if Book.SIGNALS[index].item!="fuel": return j.inventory.consume(j.inventory.in_hand())
	var can = j.inventory.can_at("hand")
	can.liters -= 1.0
	j.inventory.revision += 1
	return true

static func _benefit(state: Dictionary, index: int) -> String:
	return state.pages[index].choice if index<state.get("pages",[]).size() else ""

static func options(j, number: int, place: String) -> Dictionary:
	var s: Dictionary = j.north
	if s.is_empty() or s.phase=="waybill": return {}
	if number>Book.BEACON:
		if s.phase=="after" and is_depot(number) and place=="depot" and not s.parcels.has(str(number)):
			return {"parcel":_t("Принять почту · %d монет и жетон")%_reward(number)}
		return {}
	var index := Book.POSTS.find(number)
	if index<0: return _beacon_options(j,place) if number==Book.BEACON else {}
	var profile: Dictionary = Book.SIGNALS[index]
	if index<s.pages.size():
		if place!="person" or int(s.shifts.get(str(index),-1))==j.game_day(): return {}
		match _benefit(s,index):
			"help": return {"visit":_t("Остаться на чай · восстановить силы")}
			"trade":
				if j.scrap>=1: return {"sell":_t("Обменять лом на 3 монеты")}
		return {}
	if index!=s.pages.size(): return {}
	match s.phase:
		"meet":
			if place=="person": return {"listen":_t("Я везу ящик на север. Чем помочь?")}
		"repair":
			if place=="supply" and not s.spare:
				return {"prepare":_t("%s · %d мин")%[_t(profile.spare),profile.minutes]}
			if place=="lamp" and (s.spare or _item_in_hand(j,index)):
				return {"light":_t(profile.fix)}
		"answer":
			if place=="person":
				var choices := {"help":_t(profile.help)}
				if j.coins>=2: choices.trade = _t("%s · 2 монеты")%_t(profile.trade)
				choices.pass = _t("Мне пора. Поеду дальше")
				return choices
		"work":
			if place=="work": return {"work":_t("%s · 30 мин")%_t(profile.work)}
		"thanks":
			if place=="person": return {"thank":_t("Всё готово. Пора мне на север")}
		"book":
			if place=="book": return {"sign":_t("Поставить штамп и забрать памятную вещь")}
	return {}

static func _beacon_options(j, place: String) -> Dictionary:
	var s: Dictionary = j.north
	if place=="person" and s.phase=="deliver": return {"deliver":_t("Передать Миле запечатанный ящик")}
	if place=="case" and s.phase=="sealed": return {"open":_t("Сломать сургучную печать")}
	if place!="wheel": return {}
	if s.phase=="beacon":
		var endings := {}
		for key: String in Book.ENDINGS: endings[key] = _t(Book.ENDINGS[key][0])
		return endings
	if s.ending=="keeper" and int(s.shifts.get("watch",-1))!=j.game_day():
		return {"watch":_t("Принять вахту · 1 час, топливо для машины")}
	return {}

static func helped(state: Dictionary) -> int:
	var count := 0
	for entry in state.pages:
		if entry.choice=="help": count+=1
	return count

static func successor(state: Dictionary) -> String:
	for i in range(state.pages.size()-1,-1,-1):
		if state.pages[i].choice=="help": return _t(Book.SIGNALS[i].person)
	return _t("Миля")

static func contents(state: Dictionary) -> String:
	var keeps := PackedStringArray()
	for i in state.pages.size():
		match state.pages[i].choice:
			"help": keeps.append(_t(Book.SIGNALS[i].letter))
			"trade": keeps.append(_t(Book.RECEIPTS[i]))
	if keeps.is_empty():
		return _t("Внутри лежат складная линза и чистая тетрадь. В прорези обложки один листок. «Здесь ещё есть место. Вернись к кому-нибудь, когда сможешь».")
	var message := _t("«Шестеро берегли мой рейс. Теперь ты знаешь каждого по имени».") if helped(state)==6 else _t("«Я не знал, с кем ты подружишься. Поэтому сделал отдельное гнездо для каждой вещи».")
	return _t("Под складной линзой — %s. На дне записка. %s")%[", ".join(keeps),message]

static func artifact(state: Dictionary, index: int) -> String:
	var choice: String = state.pages[index].choice
	return _t(Book.SIGNALS[index].keepsakes[DECISIONS.find(choice)])

static func memory(state: Dictionary, index: int) -> String:
	var item: Dictionary = Book.SIGNALS[index]
	var entry: Dictionary = state.pages[index]
	return _t("День %d · %s · %s\n%s\nВ кармашке — %s") % [entry.day+1,_t(item.name),_t(item.person),_t(item.entries[DECISIONS.find(entry.choice)]),artifact(state,index).to_lower()]

static func note(j, number: int, place: String) -> String:
	var s: Dictionary = j.north
	if s.is_empty(): return ""
	if number>Book.BEACON:
		if s.parcels.has(str(number)): return _t("Здесь уже разобрали почту. На дне только песок.")
		var gift := _t("моток провода") if _parcel(number)=="wire" else _t("запасная деталь")
		return _t("Сургуч на сумке ещё мягкий. В боковом кармашке вместе с премией лежит %s. Если в рюкзаке тесно, за неё дадут монеты.")%gift
	if number==Book.BEACON: return _beacon_note(s,place)
	var index := Book.POSTS.find(number)
	if index<0: return ""
	var p: Dictionary = Book.SIGNALS[index]
	if index<s.pages.size():
		if place=="book": return memory(s,index)
		if place=="lamp": return _t("Стекло тёплое. Этот огонь виден издалека, даже когда здесь все спят.")
		match s.pages[index].choice:
			"help": return _t(p.returning)
			"trade": return _t("«Твою вещь сберегли. Теперь возим запчасти на север. Лом купим по хорошей цене».")
		return _t("Здесь помнят, как ты вернул свет. Остальную работу дежурный доделывает в одиночку.")
	if index!=s.pages.size() or s.phase=="waybill": return _t("На обороте сводки карандашом отмечен предыдущий пост. Укажи в книге все огни по порядку.")
	if place=="person":
		match s.phase:
			"meet": return _t(p.hello)
			"repair": return _t(p.ask)
			"answer": return _t(p.return)
			"work": return _t("«Покажу, где начать. Встретимся здесь, когда справишься».")+"\n"+_t(p.work_at)
			"thanks": return _t(p.thanks)
			"book": return _t("«Теперь поставь штамп в книге. Там кое-что для тебя на память».")
	if place=="lamp":
		if s.phase in LIT_PHASES: return _t(p.lit)
		if s.phase=="repair":
			if s.spare: return _t("Деталь из кладовой уже на месте. Осталось замкнуть контакт.")
			return _t("Понадобится %s. Возьми в руки через рюкзак или подготовь замену в ящике под навесом.")%_t(p.need)
	if place=="supply" and s.phase=="repair":
		return _t("Резерв уже у лампы.") if s.spare else _t("Свой запас можно сберечь. За верстаком найдётся чем заменить расходник. Придётся потратить время.")
	if place=="work" and s.phase=="work": return _t(p.return)
	if place=="book" and s.phase=="book":
		return _t("На странице рядом с сегодняшней датой — %s.")%_t(p.keepsakes[DECISIONS.find(s.answer)]).to_lower()
	return instruction(s)

static func _beacon_note(s: Dictionary, place: String) -> String:
	if s.phase=="after":
		if place=="case": return contents(s)
		return ending(s)
	if s.phase=="deliver" and place=="person":
		return _t("«Зовут Миля. Я всё глядела в окно. Брат ведёт последнюю почту. Увидела шесть огней и поняла, что доедет. Твой дядя просил открыть ящик вдвоём».")
	if s.phase=="sealed" and place=="case":
		return _t("Под крышкой что-то перекатывается. На печати отпечаток медной пуговицы с дядиного пальто. Миля протягивает нож.")
	if s.phase=="beacon":
		if place=="wheel":
			return _t("«Здесь одной линзы хватит на дом или на машину. Если решишь передать вахту, её примет %s. Слышишь, уже едет почта?»")%successor(s)
		return contents(s)
	return instruction(s)

static func ending(state: Dictionary) -> String:
	if not Book.ENDINGS.has(state.get("ending")): return ""
	var words: Array = Book.ENDINGS[state.ending]
	var who := _t("Вахту принимает %s. ")%successor(state) if state.ending=="relay" else ""
	return who+_t(words[2])+"\n\n"+_t(words[3])

static func instruction(s: Dictionary) -> String:
	if s.phase=="waybill": return _t("Взять первый штамп у дежурного на стоянке №1. Ящик везём вместе.")
	if s.phase=="after": return _t(Book.ENDINGS[s.ending][3])
	if s.phase=="work": return _t(Book.SIGNALS[s.pages.size()].work_at)+" · "+_t(Book.SIGNALS[s.pages.size()].work)
	if s.phase=="repair": return _t(STEPS.repair)+" "+(_t("Резерв уже подготовлен.") if s.spare else _t(Book.SIGNALS[s.pages.size()].ask))
	return _t(STEPS[s.phase])

static func journal(j) -> String:
	var s: Dictionary = j.north
	if s.is_empty(): return ""
	if s.phase=="waybill": return _t("Северная почта · вахта экипажа\n")+instruction(s)
	var index: int = s.pages.size()
	var number := station(index)
	var title: String = _t(Book.SIGNALS[index].name) if index<Book.POSTS.size() else _t("Северный Фонарь")
	var lines := PackedStringArray()
	lines.append(_t("Северная почта · %d из 6 огней")%lit_count(s))
	if s.source!="letters" and index==0: lines.append(_t("На стоянке №1 поставлена первая отметка. Ящик всё ещё опечатан."))
	if j.prival_act.get("cache",false): lines.append(_t("Из тайника в Привале · обратный билет дяди"))
	if j.prival_act.get("radio",false) and not s.phase in FINAL_PHASES: lines.append(j.PrivalAct.pass_report(j))
	if s.phase=="after":
		lines.append(_t(Book.ENDINGS[s.ending][0]))
		lines.append(ending(s))
		var depot := _next_depot(j)
		lines.append(_t("Дальняя почта · следующая сумка на стоянке №%d, %.1f км. Чем дальше от дома, тем реже встречаются сумки и щедрее премия.")%[depot,depot*2.5])
	else:
		lines.append(_t("%s · %s · стоянка №%d, %.1f км")%[title,region(j.route_seed,number),number,number*2.5])
		if index<Book.POSTS.size():
			var p: Dictionary = Book.SIGNALS[index]
			var next := _t("У сигнальной мачты ждёт %s. Начать с разговора.")%_t(p.person) if s.phase=="meet" else _t("%s · %s")%[_t(p.person),instruction(s)]
			lines.append(next)
		else: lines.append(instruction(s))
	if s.phase in ["beacon","after"]: lines.append(contents(s))
	for i in range(index-1,-1,-1):
		lines.append(memory(s,i))
	return "\n\n".join(lines)

# A second address check protects callers outside the UI. The host supplies
# the actual walker's feet. A passenger may be away from the driver's seat.
static func perform(j, number: int, place: String, id: String, feet := Vector3.INF) -> String:
	var position: Vector2 = Vector2(feet.x,feet.z) if feet.is_finite() else j.observer_xz
	if not position.is_finite(): position = Vector2(j.car_x,-j.distance)
	var center := Graph._highway_node(number*2,j.route_seed)
	if position.distance_to(Vector2(center.x,center.z))>80.: return ""
	if not options(j,number,place).has(id): return ""
	var s: Dictionary = j.north
	if number==Book.BEACON: return _finale(j,id)
	if id=="parcel":
		s.parcels[str(number)] = true
		j.coins += _reward(number)
		j.tokens += 1
		var parcel := _parcel(number)
		if j.inventory.add(parcel):
			return _t("Почта разобрана. К премии добавили моток провода.") if parcel=="wire" else _t("Почта разобрана. К премии добавили запасную деталь.")
		var price := 2 if parcel=="wire" else 4
		j.coins += price
		return _t("В рюкзаке тесно. За содержимое кармашка к премии добавили %d монеты.")%price
	var index := Book.POSTS.find(number)
	var p: Dictionary = Book.SIGNALS[index]
	match id:
		"listen":
			s.phase = "repair"
			return _t(p.ask)
		"prepare":
			j._advance_clock(p.minutes/60.0)
			s.spare = true
			return _t("Запас подготовлен и уложен у самой лампы. Пора подключать.")
		"light":
			if not _use_supply(j,index): return ""
			j._advance_clock(.25)
			s.phase = "answer"
			_reveal(j,number,station(index+1))
			return _t(p.lit)+"\n"+_t("На карте появился следующий перегон. Вернись к дежурному.")
		"help":
			s.phase = "work"
			return instruction(s)
		"work":
			j._advance_clock(.5)
			s.phase = "thanks"
			return _t(p.done)+" "+_t("Зайди к дежурному.")
		"thank","trade","pass":
			if id=="trade": j.coins-=2
			s.answer = "help" if id=="thank" else id
			s.phase = "book"
			var answer: String = _t(p.deal) if id=="trade" else (_t(p.pass) if id=="pass" else _t("«Запиши в книге и своё имя. Буду знать, кого ждать»."))
			return answer+" "+instruction(s)
		"sign":
			j.record_stop_visit(station_id(j,number))
			s.pages.append({"choice":s.answer,"day":j.game_day(),"spare":s.spare})
			if s.answer=="help":
				j.reputation+=2
				j.tokens+=1
			elif s.answer=="trade": j.reputation+=1
			s.answer = ""
			s.spare = false
			s.phase = "meet" if s.pages.size()<Book.POSTS.size() else "deliver"
			return memory(s,index)+"\n\n"+_t("Дальше по главной до стоянки №%d.")%station(index+1)
		"visit":
			j._advance_clock(.25)
			j.restedness = minf(100,j.restedness+22)
			j.hydration = minf(100,j.hydration+25)
			s.shifts[str(index)] = j.game_day()
			return _t("Чай ещё дымится. На дорогу хватит сил.")
		"sell":
			if not j.inventory.remove("scrap"): return ""
			j.coins+=3
			s.shifts[str(index)] = j.game_day()
			return _t("За лом получено 3 монеты. Следующая приёмка завтра.")
	return ""

static func _finale(j, id: String) -> String:
	var s: Dictionary = j.north
	match id:
		"deliver":
			s.phase = "sealed"
			if s.source=="prival":
				j.prival_act.cargo = false
				j.prival_act.delivered = true
			j.record_stop_visit(station_id(j,Book.BEACON))
			return _t("Миля принимает ящик обеими руками и ставит на стол. В углу крышки видна твоя детская подпись.")
		"open":
			s.phase = "beacon"
			return contents(s)+"\n\n"+_t("Рукоять маяка рядом с лестницей.")
		"keeper","relay","road":
			s.phase = "after"
			s.ending = id
			j.arrived = true
			j.endless = true
			if id=="keeper":
				j.camp_distance = Book.BEACON*j.STOP
				j.camp_route = j.route
			return ending(s)
		"watch":
			j._advance_clock(1.)
			s.shifts.watch = j.game_day()
			j.fuel = minf(100,j.fuel+25)
			return _t("Вахта сдана. Последний рейс прошёл, в бак долито до четверти запаса.")
	return ""
