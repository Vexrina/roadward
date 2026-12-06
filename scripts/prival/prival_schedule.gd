extends RefCounted

const NAMES := {"vera":"Вера","makar":"Макар","nina":"Нина"}
const PLACES := {
	"post":"на почте", "station":"у станции", "square":"на площади", "vera_home":"у дома Веры",
	"workshop":"в мастерской", "gas":"у АЗС", "shop":"у магазина", "makar_home":"у дома Макара",
	"nina_home":"у дома Нины",
}
const SHIFTS := {
	"vera":["post","station","square","vera_home"],
	"makar":["workshop","gas","shop","makar_home"],
	"nina":["station","post","gas","nina_home"],
}

static func period(hour: float) -> int:
	return floori(fposmod(hour - 5.0,24.0)/6.0)

static func current_text(hour: float) -> String:
	var i := period(hour)
	var places := PackedStringArray()
	for id in SHIFTS:
		places.append("%s %s" % [NAMES[id],PLACES[SHIFTS[id][i]]])
	return ". ".join(places) + "."
