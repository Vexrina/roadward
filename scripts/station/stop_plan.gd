extends RefCounted

# A stop's address also seeds its architecture. Socket coordinates stay in the
# yard frame (positive X is inland); the road generator owns that frame.
const RESIDENTS := {
	"Заправка": ["дежурная АЗС","водитель почты"],
	"Гараж": ["автомеханик","сварщик"],
	"Рыбацкий домик": ["лодочник","рыбачка"],
	"Смотровая": ["наблюдатель","фотограф"],
	"Лагерь": ["проводник","почтальон"],
	"Метеопост": ["метеоролог","радист"],
	"Дом дорожника": ["дорожный мастер","обходчица"],
}
const STORIES := {
	"Заправка": ["В первую метель колонку откапывали по макушке красного флага.", "Последний рейсовый автобус привёз нам эту вывеску на крыше.", "Сменный журнал начат на обороте старой топливной ведомости."],
	"Гараж": ["На стене остался след от домкрата, которым подняли почтовый фургон.", "Первую печку здесь сложили из дисков старого автобуса.", "Большой ключ висит у верстака с тех пор, как мост открыли после паводка."],
	"Рыбацкий домик": ["Высокая зарубка на дверном косяке отмечает весенний разлив.", "Имена трёх лодок выписаны на обороте выцветшего снимка.", "Каждую осень сюда приносят сухие сети с последней переправы."],
	"Лагерь": ["Вечерний чай заваривают в котелке, который переправили сюда на плоту.", "За столом всё ещё свободно место для проводника зимней колонны.", "У кострища нашли пуговицу с шинели первого почтальона."],
	"Смотровая": ["Ночью отсюда считали огни машин на старом зимнике.", "С крышки перил начинается панорама, снятая за один световой день.", "На краю площадки поставили веху по линии исчезнувшего моста."],
	"Метеопост": ["Последнюю телеграмму о паводке передали с ручного генератора.", "В журнале ветра сохранилась страница с отпечатком мокрого листа.", "На флюгере вырезаны инициалы зимовщика, который провёл здесь три зимы."],
	"Дом дорожника": ["Дорогу сюда промеряли пешком, с бечёвкой и жестяным колышком.", "На этой кухне кормили водителей, пока вода стояла над мостом.", "Дорожный мастер оставил в стенгазете первую фотографию нового грейдера."],
}
const NAMES := ["Ивовый Лог","Белый Ключ","Семь Вёрст","Старая Переправа","Крутой Яр","Тихая Падь","Рябиновка","Малый Бор"]
const ROOFS := ["#9f4d3a","#456667","#697658","#756878"]

static func generate(id: String, kind: String, road_class: String, biome: int, settlement: float, start: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([id,kind,road_class,biome])
	var layout := rng.randi_range(0,2)
	var building := rng.randi_range(0,2)
	if id.get_slice(":",0) == "lodge" and id.get_slice(":",2) in ["farm","valley"]:
		# The two road crews sharing the station approach build opposite yards.
		var twin := 1 if id.ends_with(":valley") else 0
		var seed_value := id.get_slice(":",1).to_int()
		layout = posmod(seed_value+twin,3)
		building = posmod(seed_value+1+twin,3)
	if start:
		# The departure station is also the authored first meeting and tutorial.
		layout = 0
		building = 0
	var highway := road_class == "highway"
	var center: Vector3 = ([Vector3(16,0,0),Vector3(17.6,0,-3.3),Vector3(17.5,0,3.8)] if highway else [Vector3(8.4,0,-1),Vector3(9.8,0,-3.3),Vector3(10,0,3.8)])[layout]
	var parking: Vector3 = ([Vector3(10,0,-6.1),Vector3(10.7,0,4.6),Vector3(10.6,0,-4.2)] if highway else [Vector3(2.4,0,-6.2),Vector3(3.4,0,4.6),Vector3(3.5,0,-4.2)])[layout]
	var driveway := Vector3(5.0 if highway else -3.2,0,parking.z+signf(parking.z)*6.5)
	var door := center + Vector3(-3.22,0,-1.62)
	var inhabited := start or biome != 8 and rng.randf() < 0.72+settlement*0.25
	var role: String = RESIDENTS[kind][rng.randi_range(0,1)] if inhabited else "путник"
	var nameplate: String = NAMES[rng.randi_range(0,NAMES.size()-1)]
	var story: String = STORIES[kind][rng.randi_range(0,2)]
	return {"type":kind,"name":nameplate,"road_class":road_class,"biome":biome,
		"civilization":settlement,"inhabited":inhabited,"layout":layout,"building":building,
		"center":center,"door":door,"parking":parking,"driveway":driveway,
		"story_point":center+Vector3(-3.38,1.58,-3.04),
		"role":role,"story":story,"shift":rng.randi_range(0,2),
		"roof":Color(ROOFS[rng.randi_range(0,3)]) if not start else Color("#ac5846")}

