extends RefCounted

const NORTH := "Из Привала по главной на север. На развилке держаться трассы до стоянки №1, 2,50 км. У дежурного взять отметку на сопроводительном письме Веры."
const LABEL := "Хранителю Северного Фонаря"
const REQUEST := "Довези до первого снега"
const DEADLINE := "После первого снега закроют перевал. Без света маяка последняя почтовая машина не пройдёт."
const HOURS := "05–11 / 11–17 / 17–23 / 23–05"
const Schedule := preload("res://scripts/prival/prival_schedule.gd")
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

# Called by the solo new-game button only. Opening a slot never starts an act.
static func start(j) -> void:
	if j.endless or not j.prival_act.is_empty(): return
	j.prival_act = {"home":false,"sign":0,"mail":0,"neighbor":0,"register_day":0,"nina":false,"cargo":false}
	j.paper_map = true
	j.notebook_location = "pack"

static func valid_state(value: Variant) -> bool:
	if not value is Dictionary: return false
	if value.is_empty(): return true
	for field in ["home","nina","cargo"]:
		if not value.get(field) is bool: return false
	for field in ["sign","mail","neighbor","register_day"]:
		var number = value.get(field)
		if typeof(number) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(number) or number < 0 or number != floor(number):
			return false
	if value.sign >= SIGN_NOTES.size() or value.mail >= MAIL_NOTES.size() or value.neighbor >= NEIGHBOR_NOTES.size():
		return false
	if not value.home and (value.sign != 0 or value.mail != 0 or value.neighbor != 0): return false
	if (value.mail >= 2) != (value.register_day > 0): return false
	if value.nina and not _ready_for_nina(value): return false
	return not value.cargo or value.nina

static func _ready_for_nina(a: Dictionary) -> bool:
	return a.sign == 4 and a.mail == 5 and a.neighbor == 3

static func waybill_pending(j) -> bool:
	return j.prival_act.get("cargo",false) and j.chapter == 0 and j.destination == 1

static func waybill_greeting(j) -> String:
	if j.at_stop() and j.stop_number() == 1:
		return "«Сопроводительный лист Веры? Пломба на месте. Дай лист, я поставлю первую отметку. Сам ящик отдашь лично Хранителю»."
	return "«Дежурный северной почты принимает на первой стоянке, два с половиной километра по главной от Привала»."

static func cargo_text(j) -> String:
	var a: Dictionary = j.prival_act
	if a.is_empty(): return ""
	var items := PackedStringArray()
	if a.sign in [2,3]: items.append("Кронштейн вывески")
	match int(a.mail):
		2: items.append("Письма Веры ×2")
		3: items.append("Письмо дежурному и квитанция дорожника")
		4: items.append("Почтовые квитанции ×2")
		5: items.append("Сопроводительный лист Веры")
	if a.neighbor == 1: items.append("Узелок Лиды для дежурного")
	if a.neighbor == 2: items.append("Термос с похлёбкой для дежурного")
	if a.cargo: items.append("Запечатанный ящик · «%s»" % LABEL)
	return "\n".join(items)

static func greeting(j, target_id: String) -> String:
	var a: Dictionary = j.prival_act
	if a.is_empty(): return ""
	match target_id:
		"home":
			return "Фамильный почтовый ящик. Под крышкой лежит письмо с твоим именем." if not a.home else "В сенях висят куртка дяди и ключи от его АЗС. Плита и кровать внутри."
		"square":
			return "%s\nСмены %s. Вера обходит почту, станцию, площадь и свой дом. Макар — мастерскую, АЗС, магазин и свой дом. Нина — станцию, почту, АЗС и свой дом." % [Schedule.current_text(j.hour),HOURS]
		"crate":
			if a.nina: return "Пломба цела. На крышке «%s». Под бечёвкой записка «%s»." % [LABEL,REQUEST]
			return "Деревянный ящик опечатан сургучом. В журнале выдачи последняя подпись — Нина."
		"pet": return "У двери свернулся дядин пёс Дымок. Услышав знакомые шаги, он положил морду на лапы."
		"stove": return "На чугунной плите ещё стоит большая дядина кастрюля. В печурке сухие дрова."
		"farm_mail": return "Дом дорожника. Под навесом у книги путников висит почтовый карман."
		"post": return "Под стеклом маршрутная ведомость. Квитанции вчерашнего рейса сводят с 05 до 17. " + Schedule.current_text(j.hour)
		"station":
			if a.neighbor == 3: return "Дежурный бережно убирает термос. «Нину спроси. Они с твоим дядей держали связь через перевал». " + Schedule.current_text(j.hour)
			return "В окошке дежурного горит лампа. На подоконнике лежат расписание и штемпель."
		"gas": return "Дядина АЗС закрыта после похорон. У колонки переносной генератор для проверки ламп."
		"workshop": return "На верстаке лежат крепёж, ключ и опечатанная резервная канистра для бригады."
		"sign": return "Над въездом старая эмалевая вывеска. Нижний край болтается на проводе." if a.sign < 4 else "За стёклами вывески горят лампы. Въезд снова виден с дороги."
		"shop": return "Лида опёрлась о прилавок. «Дежурный с ночи на станции. Только бы горячего ему передать, а мне лавку не оставить»."
	if Schedule.SHIFTS.has(target_id) and Schedule.period(j.hour) == 3: return "В окнах темно. На двери мелом выведено «С пяти утра». " + Schedule.current_text(j.hour)
	match target_id:
		"makar": return "«Дядя всякий вечер зажигал вывеску. С дороги видел, как он ждёт последнюю почтовую. Поможешь её поднять?»" if a.sign == 0 else SIGN_NOTES[int(a.sign)]
		"vera": return "«Последний раз письма через перевал вёз твой дядя. Я и тебе написала. Поможешь с рейсом, пока машина в ремонте?»" if a.mail == 0 else MAIL_NOTES[int(a.mail)]
		"nina":
			if a.nina: return "«Ящик на АЗС. Нашу просьбу я положила под бечёвку». " + DEADLINE
			if a.neighbor == 3: return "«От дежурного? Спасибо. По ведомости и квитанциям Веры сверим адрес последней отправки»."
			return "«Северный Фонарь четвёртый вечер молчит. Мы с твоим дядей всегда слышали его с этой станции»."
	return ""

static func options(j, target_id: String) -> Dictionary:
	var a: Dictionary = j.prival_act
	var result := {}
	if j.endless or a.is_empty(): return result
	var awake := Schedule.period(j.hour) != 3
	if target_id == "home" and not a.home: return {"letter":"Распечатать письмо Веры"}
	if not a.home: return result
	match target_id:
		"pet":
			if j.pet.is_empty(): result.be_friend = "Присесть рядом и позвать Дымка с собой"
		"makar":
			if awake and a.sign == 0: result.accept_sign = "Помочь с вывеской"
		"workshop":
			if a.sign == 1: result.prepare = "Выправить крепление и взять канистру · 3 ч"
		"gas":
			if a.sign == 2: result.fuel_generator = "Заправить и запустить генератор · 45 мин"
		"sign":
			if a.sign == 3: result.repair = "Закрепить кронштейн и подключить лампы · 3 ч"
		"vera":
			if awake and a.mail == 0: result.accept_mail = "Подменить Веру на почтовом рейсе"
			if a.mail == 4 and j.game_day() >= a.register_day and j.hour >= 5 and j.hour < 17:
				result.register = "Сверить две квитанции с ведомостью"
		"post":
			if a.mail == 1: result.collect = "Взять два конверта из окошка"
			if a.mail == 4 and (j.game_day() < a.register_day or j.hour < 5 or j.hour >= 17):
				result.wait_open = "Подождать утреннего разбора почты до 05:00"
		"farm_mail":
			if a.mail == 2: result.deliver_farm = "Оставить письмо и получить первую квитанцию"
		"station":
			if a.mail == 3: result.deliver_station = "Передать второе письмо под расписку"
			if a.neighbor == 2: result.serve = "Отдать дежурному горячий термос"
		"shop":
			if a.neighbor == 0: result.accept_neighbor = "Взять у Лиды продукты для дежурного"
		"stove":
			if a.neighbor == 1: result.cook = "Сварить две порции и наполнить термос · 1 ч 30 мин"
			if j.actions().has("eat"): result.supper = "Съесть свою порцию"
		"nina":
			if awake: result.ask_beacon = "Что случилось с маяком?"
			if awake and _ready_for_nina(a) and not a.nina: result.handover = "Показать ведомость и принять последнюю отправку"
		"crate":
			if a.nina and not a.cargo: result.take_crate = "Взять опечатанный ящик в дорогу"
	return result

static func perform(j, target_id: String, id: String) -> String:
	if not options(j,target_id).has(id): return ""
	var a: Dictionary = j.prival_act
	match id:
		"letter":
			a.home = true
			return "«После похорон нашла ключ от заправки. Приезжай за вещами дяди. Макар ждёт у вывески, а я на почте. Вера». Ключ в конверте."
		"be_friend":
			j.pet = "Пёс Дымок"
			j.pet_energy = 100.0
			return "Дымок уткнулся лбом в ладонь и пошёл следом. Теперь в дороге у тебя будет спутник."
		"accept_sign":
			a.sign = 1
			return "«Выправи крепление на моём верстаке. Бери резервную канистру. Проверим генератор на АЗС, потом займёмся лампами»."
		"prepare":
			a.sign = 2
			j.held_fuel = maxf(j.held_fuel,j.CAN_CAPACITY)
			j._advance_clock(3)
			return "Крепление выправлено, в руках полная канистра. Генератор стоит у дядиной АЗС."
		"fuel_generator":
			a.sign = 3
			j._advance_clock(0.75)
			if j.held_fuel >= 5:
				j.held_fuel -= 5
				return "Генератор завёлся. «Остаток долей в машину или убери канистру в багажник», — говорит Макар. Теперь можно поднять вывеску."
			return "Канистра опустела. Макар открыл расходный бачок у колонки. Генератор завёлся, теперь можно ставить вывеску."
		"repair":
			a.sign = 4
			j.coins += 4
			j.reputation += 1
			j._advance_clock(3)
			return "Эмаль снова светится над въездом. Макар отдал четыре монеты. «Если бы и тот, северный огонь так просто вернуть»."
		"accept_mail":
			a.mail = 1
			return "Вера вручила ключ от почтового окошка. «Один конверт для дома на фермерской дороге, другой для станции. Сбереги обе квитанции»."
		"collect":
			a.mail = 2
			a.register_day = j.game_day()+1
			j._advance_clock(0.5)
			return MAIL_NOTES[2]
		"deliver_farm":
			a.mail = 3
			j._advance_clock(0.5)
			return "Дорожник расписался в ведомости. «Второе на станцию в Привал. Отметку там ставит дежурный»."
		"deliver_station":
			a.mail = 4
			j._advance_clock(0.5)
			return "Дежурный проштемпелевал вторую квитанцию. Вера сверяет вчерашний рейс с пяти утра до пяти вечера."
		"wait_open":
			var hours: float = fposmod(5.0-j.hour,24.0)
			j._advance_clock(24.0 if hours < 0.00001 else hours)
			return "Окошко почты открылось вместе с первой сменой. " + Schedule.current_text(j.hour)
		"register":
			a.mail = 5
			j.coins += 5
			j.reputation += 1
			return "За рейс Вера отсчитала пять монет и отдала сопроводительный лист. «Я помню адрес на ящике. Нина подтвердит»."
		"accept_neighbor":
			a.neighbor = 1
			return "Лида завязала в узелок картофель, крупу и флягу. «Хватит на двоих. Сваришь на дядиной плите? Его термос всё ещё там»."
		"cook":
			# The grocer supplies the ingredients for this one pot. One serving
			# enters the normal meal inventory, the other stays in the quest flask.
			j.food += 1
			j.water += 1
			j.act("cook")
			j._advance_clock(1.2)
			a.neighbor = 2
			return "Первая порция в дорожной миске, вторая перелита в плотно закрытый термос для дежурного."
		"supper": return j.act("eat")
		"serve":
			a.neighbor = 3
			j.reputation += 1
			j._advance_clock(1)
			return "«Термос я узнал. Твой дядя с Ниной зажигал радиомаяк каждую осень. У неё журнал отправок. Найдёшь её по расписанию на площади». " + Schedule.current_text(j.hour)
		"ask_beacon": return "«Маяк за перевалом погас. По вечерам мы с дядей выводили на его сигнал почтовую машину. Как снег закроет дорогу, туда уже никто не доберётся»."
		"handover":
			a.nina = true
			return "Нина сверяет подпись дяди. «Забери его запечатанный ящик с АЗС. На крышке написано “%s”. %s». %s" % [LABEL,REQUEST,DEADLINE]
		"take_crate":
			a.cargo = true
			j.destination = 1
			return "Ты забираешь запечатанный ящик. На сопроводительном листе Вера обвела первую остановку. " + NORTH
	return ""

static func journal(j) -> String:
	var a: Dictionary = j.prival_act
	if a.is_empty(): return ""
	if a.cargo:
		var direction := NORTH if j.chapter == 0 else "На стоянке №1 поставлена первая отметка. Ящик всё ещё опечатан."
		return "Везу запечатанный ящик с дядиной АЗС. На крышке «%s». Записка «%s». %s\n%s" % [LABEL,REQUEST,DEADLINE,direction]
	if not a.home: return "Привал. Вера написала после смерти дяди. Его дом за площадью, письмо в фамильном почтовом ящике."
	if a.nina: return "Нина сверила адрес. Забрать запечатанный ящик на АЗС. «%s». «%s». %s" % [LABEL,REQUEST,DEADLINE]
	return "Привал · вещи родственника\n%s\n%s\n%s\n%s" % [SIGN_NOTES[int(a.sign)],MAIL_NOTES[int(a.mail)],NEIGHBOR_NOTES[int(a.neighbor)],Schedule.current_text(j.hour)]
