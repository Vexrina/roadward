extends RefCounted

const CAT := "Чёрный кот Дымок"
const NORTH := "Из Привала по главной на север. На развилке держаться трассы до стоянки №1, 2,50 км. У дежурного взять отметку на сопроводительном письме Веры."
const LABEL := "Хранителю Северного Фонаря"
const REQUEST := "Довези до первого снега"
const DEADLINE := "После первого снега закроют перевал. Без света маяка последняя почтовая машина не пройдёт."
const HOURS := "05–11 / 11–17 / 17–23 / 23–05"
const Schedule := preload("res://scripts/prival/prival_schedule.gd")
const REGISTER_FROM := 5.0
const REGISTER_UNTIL := 17.0
const SIGN_NOTES := [
	"Найти Макара и расспросить о вывеске.",
	"Подготовить крепление и канистру на верстаке мастерской.",
	"Заправить генератор у АЗС.",
	"Закрепить вывеску на стойке АЗС.",
	"Вывеска снова горит.",
]
const MAIL_NOTES := [
	"Спросить у Веры о последнем рейсе.",
	"Забрать два письма в окошке почты.",
	"Отвезти письмо по фермерской дороге к дому дорожника, 130 м от развилки у АЗС. Оставить у книги путников.",
	"Вернуться в Привал. Передать второе письмо дежурному на станции.",
	"Отнести квитанции Вере на следующий после отправки день, с 05 до 17.",
	"Оба письма доставлены. У Веры есть сопроводительный лист на север.",
]
const NEIGHBOR_NOTES := [
	"Зайти к продавцу в магазин у площади.",
	"Сварить похлёбку из узелка Лиды на плите в доме родственника.",
	"Отнести термос дежурному на станции.",
	"Дежурный отправил к Нине. Она узнает, кто расписался за ящик.",
]

static func _tr(key: String) -> String:
	return TranslationServer.translate(key)

# Opening a saved slot never starts an act.
static func start(j, relay_key := false) -> void:
	if j.endless or not j.prival_act.is_empty(): return
	j.prival_act = {"home":false,"sign":0,"mail":0,"neighbor":0,"register_day":0,"nina":false,"cargo":false}
	if relay_key: j.prival_act.key = true
	j.paper_map = true
	j.notebook_location = "pack"

static func start_convoy(j, choose_region_seed := false) -> void:
	if not j.endless and j.chapter==0 and j.north.is_empty() and j.prival_act.is_empty():
		if choose_region_seed: j.route_seed = j.North.convoy_seed(j.route_seed)
		j.North.manifest(j)

static func valid_state(value: Variant) -> bool:
	if not value is Dictionary: return false
	if value.is_empty(): return true
	for field in ["home","nina","cargo"]:
		if not value.get(field) is bool: return false
	for field in ["sign","mail","neighbor","register_day"]:
		var number = value.get(field)
		if typeof(number) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(number) or number < 0 or number != floor(number):
			return false
	for optional in ["cat_fed","exchange","radio","farewell","bread","key","cache","delivered"]:
		if value.has(optional) and not value[optional] is bool: return false
	if value.get("cache",false) and (not value.home or not value.get("key",false)): return false
	if value.get("delivered",false) and (value.cargo or not value.nina): return false
	if value.get("farewell",false) and not value.cargo and not value.get("delivered",false): return false
	if value.sign >= SIGN_NOTES.size() or value.mail >= MAIL_NOTES.size() or value.neighbor >= NEIGHBOR_NOTES.size():
		return false
	if not value.home and (value.sign != 0 or value.mail != 0 or value.neighbor != 0): return false
	if (value.mail >= 2) != (value.register_day > 0): return false
	if value.nina and not _ready_for_nina(value): return false
	return not value.cargo or value.nina

static func _ready_for_nina(a: Dictionary) -> bool:
	return a.sign == 4 and a.mail == 5 and a.neighbor == 3

static func _register_tomorrow(j) -> bool:
	# Mail collected after midnight still belongs to that day's run.
	return j.game_day() < j.prival_act.register_day or j.hour >= REGISTER_UNTIL

static func waybill_pending(j) -> bool:
	return (j.prival_act.get("cargo",false) or j.north.get("phase")=="waybill") and j.chapter==0 and j.destination==1

static func waybill_greeting(j) -> String:
	if j.at_stop() and j.stop_number() == 1:
		return _tr("«Сопроводительный лист Веры? Пломба на месте. Дай лист, я поставлю первую отметку. Сам ящик отдашь лично Хранителю».")
	return _tr("«Дежурный северной почты принимает на первой стоянке, два с половиной километра по главной от Привала».")

static func pass_weather_at(j, minute: float) -> Dictionary:
	var pass_point: Vector3 = j.North.Graph._highway_node(j.North.Book.POSTS[3]*2,j.route_seed)
	return j.Climate.sample(Vector2(pass_point.x,pass_point.z),j.route_seed,minute)

static func pass_report(j) -> String:
	var pass_weather := pass_weather_at(j,j.absolute_minutes())
	var warning := _tr("До первого снега почта ещё ходит.")
	if pass_weather.snowfall>0:
		warning = _tr("На перевале идёт снег. Ждём сводку от дорожной службы.")
	elif pass_weather.forecast_weather in ["Снег","Метель"] or pass_weather.temperature_c<2:
		warning = _tr("Дорожники предупреждают о заморозках. С почтой лучше поторопиться.")
	return _tr("Северная волна · перевал, %d °C, %s. %s") % [roundi(pass_weather.temperature_c),_tr(pass_weather.weather).to_lower(),warning]

static func cargo_text(j) -> String:
	var a: Dictionary = j.prival_act
	if a.is_empty():
		return _tr("Запечатанный ящик · «%s»") % _tr(LABEL) if j.North.has_cargo(j.north) else ""
	var items := PackedStringArray()
	if a.get("key",false) and not a.get("cache",false): items.append(_tr("Ключ Хранителя · тайник у дома дяди"))
	if a.sign in [2,3]: items.append(_tr("Кронштейн вывески"))
	match int(a.mail):
		2: items.append(_tr("Письма Веры ×2"))
		3: items.append(_tr("Письмо дежурному и квитанция дорожника"))
		4: items.append(_tr("Почтовые квитанции ×2"))
		5:
			if j.chapter==0: items.append(_tr("Сопроводительный лист Веры"))
	if a.neighbor == 1: items.append(_tr("Узелок Лиды для дежурного"))
	if a.neighbor == 2: items.append(_tr("Термос с похлёбкой для дежурного"))
	if a.cargo: items.append(_tr("Запечатанный ящик · «%s»") % _tr(LABEL))
	return "\n".join(items)

static func greeting(j, target_id: String) -> String:
	var a: Dictionary = j.prival_act
	if a.is_empty(): return ""
	if target_id!="station" and Schedule.SHIFTS.has(target_id) and Schedule.period(j.hour)==3:
		return _tr("Смена кончилась. Приходи после пяти утра. ") + Schedule.current_text(j.hour,j.game_day())
	match target_id:
		"home":
			if a.get("cache",false): return _tr("Тайник открыт. Рядом с медной скважиной выцарапаны две буквы. Дядины инициалы.")
			if a.home and a.get("key",false): return _tr("Под конвертом Веры видна узкая щель. Маленький ключ с маяка точно входит в скважину.")
			return _tr("Фамильный почтовый ящик. Под крышкой лежит письмо с твоим именем.") if not a.home else _tr("В сенях висят куртка дяди и ключи от его АЗС. Плита и кровать внутри.")
		"square": return _tr("Смены %s. ") % HOURS + Schedule.current_text(j.hour,j.game_day())
		"baker": return _tr("«Несу хлеб на станцию. Если у тебя есть фляга воды, могу отдать буханку на дорогу».")
		"porter": return _tr("«Смена у путей нашла рассыпанный крепёж. Собери два обрезка лома, я выменяю их у механика на ремень».")
		"washer":
			if a.get("cat_fed",false): return _tr("«Спасибо за Дымка. Сытый кот всю дорогу спит, проверено».")
			if j.pet==CAT: return _tr("«Дымок уже с тобой? Налью воды, а ты поделись с ним едой».")
			if not j.pet.is_empty(): return _tr("«Дымок у меня останется. А ты береги своего спутника».")
			return _tr("«Чёрный кот у калитки с ночи не ел. Угости его перед дорогой, он не любит прощаться голодным».")
		"watch": return _tr("«Слышно по рации, что первые холода уже у перевала. А у нас уличный приёмник молчит. Посмотришь антенну?»") if not a.get("radio",false) else pass_report(j)
		"crate":
			if a.nina: return _tr("Пломба цела. На крышке «%s». Под бечёвкой записка «%s».") % [_tr(LABEL),_tr(REQUEST)]
			return _tr("Деревянный ящик опечатан сургучом. В журнале выдачи последняя подпись — Нина.")
		"pet": return _tr("У калитки сидит дядин чёрный кот Дымок. Он потянулся к знакомой ладони.")
		"stove":
			if j.inventory.carrying_fuel(): return _tr("Убери канистру в машину, прежде чем разжигать печь.")
			if not j.inventory.cooking.is_empty(): return _tr("Сначала закончи начатое блюдо.")
			return _tr("На чугунной плите ещё стоит большая дядина кастрюля. В печурке сухие дрова.")
		"farm_mail": return _tr("Дом дорожника. Под навесом у книги путников висит почтовый карман.")
		"post": return _tr("Под стеклом маршрутная ведомость. Квитанции вчерашнего рейса сводят с 05 до 17. ") + Schedule.current_text(j.hour,j.game_day())
		"station":
			if a.neighbor == 3: return _tr("Дежурный бережно убирает термос. «Нину спроси. Они с твоим дядей держали связь через перевал». ") + Schedule.current_text(j.hour,j.game_day())
			return _tr("В окошке дежурного горит лампа. На подоконнике лежат расписание и штемпель.")
		"gas": return _tr("Дядина АЗС закрыта после похорон. У колонки переносной генератор для проверки ламп.")
		"workshop": return _tr("На верстаке лежат крепёж, ключ и опечатанная резервная канистра для бригады.")
		"sign": return _tr("Над въездом старая эмалевая вывеска. Нижний край болтается на проводе.") if a.sign < 4 else _tr("За стёклами вывески горят лампы. Въезд снова виден с дороги.")
		"shop": return _tr("Лида опёрлась о прилавок. «Дежурный с ночи на станции. Только бы горячего ему передать, а мне лавку не оставить».")
	match target_id:
		"makar": return _tr("«Дядя всякий вечер зажигал вывеску. С дороги видел, как он ждёт последнюю почтовую. Поможешь её поднять?»") if a.sign == 0 else _tr(SIGN_NOTES[int(a.sign)])
		"vera": return _tr("«Последний раз письма через перевал вёз твой дядя. Я и тебе написала. Поможешь с рейсом, пока машина в ремонте?»") if a.mail == 0 else _tr(MAIL_NOTES[int(a.mail)])
		"nina":
			if a.get("delivered",false): return _tr("«Голос Мили сквозь помехи узнала сразу. Ящик принят. Я сама записала в журнал».")
			if a.cargo: return _tr("«Пломбу береги. Шесть раз по дороге мы услышим, как ты зажигаешь свет».")
			if a.nina: return _tr("«Ящик на АЗС. Нашу просьбу я положила под бечёвку». ") + _tr(DEADLINE)
			if a.neighbor == 3: return _tr("«От дежурного? Спасибо. По ведомости и квитанциям Веры сверим адрес последней отправки».")
			return _tr("«Северный Фонарь четвёртый вечер молчит. Мы с твоим дядей всегда слышали его с этой станции».")
	return ""

static func options(j, target_id: String) -> Dictionary:
	var a: Dictionary = j.prival_act
	var result := {}
	if j.endless or a.is_empty(): return result
	var awake := Schedule.period(j.hour) != 3
	if target_id == "home" and not a.home: return {"letter":_tr("Распечатать письмо Веры")}
	if not a.home: return result
	if target_id=="home" and a.get("key",false) and not a.get("cache",false):
		result.unlock = _tr("Открыть второе дно ключом Хранителя")
	match target_id:
		"pet":
			if j.pet.is_empty():
				result.be_friend = _tr("Присесть рядом и позвать Дымка с собой")
				if not a.get("cat_fed",false) and j.food>0: result.feed_cat = _tr("Покормить кота · 1 еда")
		"washer":
			if awake and not a.get("cat_fed",false) and j.pet==CAT and j.food>0: result.feed_cat = _tr("Покормить кота · 1 еда")
		"baker":
			if awake and not a.get("bread",false) and j.water>0: result.bread = _tr("Обменять флягу воды на хлеб")
		"porter":
			if awake and not a.get("exchange",false) and j.scrap>=2: result.exchange = _tr("Обменять 2 лома на ремень")
		"watch":
			if awake and not a.get("radio",false): result.radio = _tr("Настроить антенну · 20 минут")
		"square":
			if a.cargo and j.chapter==0 and not a.get("farewell",false): result.farewell = _tr("Попрощаться и поставить штамп в книге")
		"makar":
			if awake and a.sign == 0: result.accept_sign = _tr("Помочь с вывеской")
		"workshop":
			if a.sign == 1: result.prepare = _tr("Выправить крепление и взять канистру · 3 ч")
		"gas":
			if a.sign == 2: result.fuel_generator = _tr("Заправить и запустить генератор · 45 мин")
		"sign":
			if a.sign == 3: result.repair = _tr("Закрепить кронштейн и подключить лампы · 3 ч")
		"vera":
			if awake and a.mail == 0: result.accept_mail = _tr("Подменить Веру на почтовом рейсе")
			if a.mail == 4 and j.hour >= REGISTER_FROM and not _register_tomorrow(j):
				result.register = _tr("Сверить две квитанции с ведомостью")
		"post":
			if a.mail == 1: result.collect = _tr("Взять два конверта из окошка")
			if a.mail == 4:
				if _register_tomorrow(j):
					result.wait_open = _tr("Дождаться разбора почты завтра в 05:00")
				elif j.hour < REGISTER_FROM:
					result.wait_open = _tr("Подождать утреннего разбора почты до 05:00")
		"farm_mail":
			if a.mail == 2: result.deliver_farm = _tr("Оставить письмо и получить первую квитанцию")
		"station":
			if a.mail == 3: result.deliver_station = _tr("Передать второе письмо под расписку")
			if a.neighbor == 2: result.serve = _tr("Отдать дежурному горячий термос")
		"shop":
			if awake and a.neighbor == 0: result.accept_neighbor = _tr("Взять у Лиды продукты для дежурного")
		"stove":
			if a.neighbor == 1 and not j.inventory.carrying_fuel() and j.inventory.cooking.is_empty():
				result.cook = _tr("Сварить две порции и наполнить термос · 1 ч 30 мин")
		"nina":
			if awake: result.ask_beacon = _tr("Что случилось с маяком?")
			if awake and _ready_for_nina(a) and not a.nina: result.handover = _tr("Показать ведомость и принять последнюю отправку")
		"crate":
			if a.nina and not a.cargo and not a.get("delivered",false): result.take_crate = _tr("Взять опечатанный ящик в дорогу")
	return result

static func perform(j, target_id: String, id: String) -> String:
	if not options(j,target_id).has(id): return ""
	var a: Dictionary = j.prival_act
	match id:
		"unlock":
			if not j.inventory.add("wire"): return _tr("Провод не помещается. Освободи одно место в рюкзаке и вернись за ним.")
			a.cache = true
			j.record_explored_edge("trunk/1")
			return _tr("Второе дно отщёлкнулось. Под ним медный провод для первой лампы и старый билет с надписью дяди. «Как же я рад, что ты опять за рулём».")
		"letter":
			a.home = true
			return _tr("«После похорон нашла ключ от заправки. Приезжай за вещами дяди. Макар ждёт у вывески, а я на почте. Вера». Ключ в конверте.")
		"be_friend":
			j.pet = CAT
			j.pet_energy = 100.0
			return _tr("Дымок уткнулся лбом в ладонь и пошёл следом. Теперь в дороге у тебя будет спутник.")
		"feed_cat":
			a.cat_fed = true
			j.food -= 1
			j.pet_energy = 100.0
			j.reputation += 1
			return _tr("Кот вылизал миску и мурчит у ног. Из прачечной машут рукой.")
		"bread":
			j.water -= 1
			j.food += 1
			a.bread = true
			return _tr("Буханка ещё тёплая. Пекарь завернул её в чистое полотенце.")
		"exchange":
			j.scrap -= 2
			j.parts += 1
			a.exchange = true
			return _tr("У верстака нашёлся подходящий ремень. Запасная деталь в рюкзаке.")
		"radio":
			a.radio = true
			j._advance_clock(1.0/3.0)
			j.coins += 2
			return _tr("Антенна снова ловит северную волну. Смотритель заплатил две монеты.")+" "+pass_report(j)
		"farewell":
			a.farewell = true
			j.record_stop_visit("station:%d:0/0" % j.route_seed)
			j.record_explored_edge("main")
			return _tr("На странице книги путников остался штамп Привала. У почты машут вслед. ")+_tr(NORTH)
		"accept_sign":
			a.sign = 1
			return _tr("«Выправи крепление на моём верстаке. Бери резервную канистру. Проверим генератор на АЗС, потом займёмся лампами».")
		"prepare":
			a.sign = 2
			j.held_fuel = maxf(j.held_fuel,j.CAN_CAPACITY)
			j._advance_clock(3)
			return _tr("Крепление выправлено, в руках полная канистра. Генератор стоит у дядиной АЗС.")
		"fuel_generator":
			a.sign = 3
			j._advance_clock(0.75)
			if j.held_fuel >= 5:
				j.held_fuel -= 5
				return _tr("Генератор завёлся. «Остаток долей в машину или убери канистру в багажник», — говорит Макар. Теперь можно поднять вывеску.")
			return _tr("Канистра опустела. Макар открыл расходный бачок у колонки. Генератор завёлся, теперь можно ставить вывеску.")
		"repair":
			a.sign = 4
			j.coins += 4
			j.reputation += 1
			j._advance_clock(3)
			return _tr("Эмаль снова светится над въездом. Макар отдал четыре монеты. «Если бы и тот, северный огонь так просто вернуть».")
		"accept_mail":
			a.mail = 1
			return _tr("Вера вручила ключ от почтового окошка. «Один конверт для дома на фермерской дороге, другой для станции. Сбереги обе квитанции».")
		"collect":
			a.mail = 2
			a.register_day = j.game_day()+1
			j._advance_clock(0.5)
			return _tr(MAIL_NOTES[2])
		"deliver_farm":
			a.mail = 3
			j._advance_clock(0.5)
			return _tr("Дорожник расписался в ведомости. «Второе на станцию в Привал. Отметку там ставит дежурный».")
		"deliver_station":
			a.mail = 4
			j._advance_clock(0.5)
			return _tr("Дежурный проштемпелевал вторую квитанцию. Вера сверяет вчерашний рейс с пяти утра до пяти вечера.")
		"wait_open":
			var opening := REGISTER_FROM + (24.0 if _register_tomorrow(j) else 0.0)
			j._advance_clock(opening - j.hour)
			# Quarter-hour simulation can finish a fraction short of the shift.
			j.hour = REGISTER_FROM
			return _tr("Окошко почты открылось вместе с первой сменой. ") + Schedule.current_text(j.hour,j.game_day())
		"register":
			a.mail = 5
			j.coins += 5
			j.reputation += 1
			return _tr("За рейс Вера отсчитала пять монет и отдала сопроводительный лист. «Я помню адрес на ящике. Нина подтвердит».")
		"accept_neighbor":
			a.neighbor = 1
			return _tr("Лида завязала в узелок картофель, крупу и флягу. «Хватит на двоих. Сваришь на дядиной плите? Его термос всё ещё там».")
		"cook":
			# The grocer supplies the ingredients for this one pot. One serving
			# enters the normal meal inventory, the other stays in the quest flask.
			var held: bool = not j.inventory.in_hand() and j.inventory.add("meals",1,"hand")
			if not held and not j.inventory.add("meals"): return _tr("Освободи место для своей порции.")
			j._advance_clock(1.5)
			a.neighbor = 2
			if held: return _tr("Термос для дежурного закрыт. В руках твоя порция. Закрой разговор и нажми ЛКМ или RT, чтобы поесть.")
			return _tr("Термос для дежурного закрыт. Твоя порция в рюкзаке.")
		"serve":
			a.neighbor = 3
			j.reputation += 1
			j._advance_clock(1)
			return _tr("«Термос я узнал. Твой дядя с Ниной зажигал радиомаяк каждую осень. У неё журнал отправок. Найдёшь её по расписанию на площади». ") + Schedule.current_text(j.hour,j.game_day())
		"ask_beacon": return _tr("«Маяк за перевалом погас. По вечерам мы с дядей выводили на его сигнал почтовую машину. Как снег закроет дорогу, туда уже никто не доберётся».")
		"handover":
			a.nina = true
			return _tr("Нина сверяет подпись дяди. «Забери его запечатанный ящик с АЗС. На крышке написано “%s”. %s». %s") % [_tr(LABEL),_tr(REQUEST),_tr(DEADLINE)]
		"take_crate":
			a.cargo = true
			j.record_explored_edge("main")
			j.destination = 1
			return _tr("Ящик в руках. Загляни на площадь за прощальным штампом. На сопроводительном листе Вера обвела первую остановку. ") + _tr(NORTH)
	return ""

static func journal(j) -> String:
	var a: Dictionary = j.prival_act
	if a.is_empty(): return ""
	if a.get("delivered",false): return _tr("Сургучную печать довезли в целости. Миля приняла последний ящик дяди.")
	if a.cargo:
		var direction := ((_tr("В книге стоит штамп Привала. ") if a.get("farewell",false) else _tr("Перед выездом можно попрощаться на площади. "))+_tr(NORTH)) if j.chapter == 0 else _tr("На стоянке №1 поставлена первая отметка. Ящик всё ещё опечатан.")
		if a.get("radio",false): direction += "\n"+pass_report(j)
		return _tr("Везу запечатанный ящик с дядиной АЗС. На крышке «%s». Записка «%s». %s\n%s") % [_tr(LABEL),_tr(REQUEST),_tr(DEADLINE),direction]
	if not a.home: return _tr("Привал. Вера написала после смерти дяди. Его дом за площадью, письмо в фамильном почтовом ящике.")
	if a.nina: return _tr("Нина сверила адрес. Забрать запечатанный ящик на АЗС. «%s». «%s». %s") % [_tr(LABEL),_tr(REQUEST),_tr(DEADLINE)]
	return _tr("Привал · вещи родственника\n%s\n%s\n%s\n%s") % [_tr(SIGN_NOTES[int(a.sign)]),_tr(MAIL_NOTES[int(a.mail)]),_tr(NEIGHBOR_NOTES[int(a.neighbor)]),Schedule.current_text(j.hour,j.game_day())]
