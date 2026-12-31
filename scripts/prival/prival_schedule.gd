extends RefCounted

const NAMES := {
	"vera":"Вера", "makar":"Макар", "nina":"Нина", "shop":"Лида",
	"station":"Дежурный", "baker":"Пекарь", "porter":"Грузчик",
	"washer":"Хозяйка прачечной", "watch":"Смотритель",
}
const PLACES := {
	"post":"на почте", "station":"у станции", "square":"на площади", "vera_home":"у дома Веры",
	"workshop":"в мастерской", "gas":"у АЗС", "shop":"у магазина", "makar_home":"у дома Макара",
	"nina_home":"у дома Нины", "bakery":"у пекарни", "bakery_door":"у печи", "depot":"у пакгауза",
	"bath":"у бани", "laundry":"у прачечной", "counter":"у прилавка", "garden":"в саду",
	"platform":"на перроне", "bench":"у скамьи", "yard":"на дворе", "bell":"у колокола",
	"stall":"у лотка", "delivery":"у почтового ящика", "track":"у путей", "lamp":"у фонаря",
}
const SHIFTS := {
	"vera":["post","station","square","vera_home"],
	"makar":["workshop","gas","shop","makar_home"],
	"nina":["station","post","gas","nina_home"],
	"shop":["counter","shop","counter","garden"],
	"station":["platform","bench","platform","platform"],
	"baker":["bakery","counter","bakery_door","bakery"],
	"porter":["depot","delivery","depot","bench"],
	"washer":["laundry","bath","laundry","bath"],
	"watch":["track","yard","lamp","depot"],
}
const DAYS := ["Понедельник · почтовый день","Вторник","Среда · рынок","Четверг · почтовый день","Пятница","Суббота · рынок","Воскресенье · праздник"]
const WALK_HOURS := 0.5

static func _tr(key: String) -> String:
	return TranslationServer.translate(key)

static func period(hour: float) -> int:
	# Wrapping the hour first can round a tiny negative offset up to 24.
	return posmod(floori((hour - 5.0)/6.0),4)

static func place(id: String, shift: int, day: int) -> String:
	var weekday := posmod(day,7)
	if shift == 1:
		if weekday not in [0,3] and id=="porter": return "track"
		if weekday in [2,5] and id=="baker": return "stall"
		if weekday==6 and id=="watch": return "bell"
	return SHIFTS[id][shift]

static func itinerary(id: String, hour: float, day: int) -> Array:
	var shift := period(hour)
	var source_day := day-1 if hour<5 else day
	var fraction := clampf((fposmod(hour-5,6)-6+WALK_HOURS)/WALK_HOURS,0,1)
	return [place(id,shift,source_day),place(id,(shift+1)%4,source_day+int(shift==3)),fraction]

static func current_text(hour: float, day := 0) -> String:
	var places := PackedStringArray([_tr(DAYS[posmod(day,7)])])
	for id: String in SHIFTS:
		var itinerary_now := itinerary(id,hour,day)
		var message: String = _tr(PLACES[itinerary_now[0]])
		if itinerary_now[2]>0: message = _tr("в пути, скоро будет %s") % _tr(PLACES[itinerary_now[1]])
		places.append("%s %s" % [_tr(NAMES[id]),message])
	return ". ".join(places) + "."
