extends StaticBody3D

const LABEL := {"water":"Бутылка воды", "food":"Банка консервов", "scrap":"Металлический лом", "disc":"Музыкальный диск"}
var key: String
var item: String
var record_index: int
var legacy_key: String

func sync(trip) -> void:
	visible = trip == null or (not trip.gathered.has(key) and not trip.discoveries.has(legacy_key))
	collision_layer = 2 if visible else 0

func label(trip) -> String:
	if item == "disc":
		return "CD «%s»" % trip.RECORDS[posmod(record_index, trip.RECORDS.size())]
	return LABEL[item]

func collect(trip) -> String:
	sync(trip)
	if not visible: return ""
	if item == "disc":
		var title: String = trip.RECORDS[posmod(record_index, trip.RECORDS.size())]
		if not trip.records.has(title): trip.records.append(title)
	else:
		trip.set(item, int(trip.get(item)) + (2 if item == "scrap" else 1))
	trip.gathered[key] = true
	sync(trip)
	return "В рюкзаке · " + label(trip)
