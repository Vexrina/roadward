extends SceneTree

const Journey := preload("res://scripts/journey/journey.gd")
const Catalog := preload("res://scripts/station/loot_catalog.gd")
const Names := preload("res://scripts/station/place_names.gd")
const Target := preload("res://scripts/station/interaction_target.gd")
const Vehicle := preload("res://scripts/vehicle/vehicle.gd")
const Town := preload("res://scripts/prival/prival_town.gd")
const Act := preload("res://scripts/prival/prival_act.gd")
const Map := preload("res://scripts/ui/route_map.gd")
const Radial := preload("res://scripts/ui/radial_menu.gd")
const Van := preload("res://scripts/vehicle/van.tres")
const Forecast := "Давление %d гПа, %s. Фронт идёт на %s. Здесь %s, прогноз — %s. В километре по курсу %s, прогноз — %s."
var failures := 0

func _init() -> void:
	call_deferred("_test")

func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)

func _test() -> void:
	var locale := TranslationServer.get_locale()
	var catalogue := TranslationServer.get_translation_object("ru")
	var markers := {
		"ITEM_WATER":"[01]", "Старая Переправа":"[02]", "Курс %03d°":"[03]%03d",
		"Передать почту Веры":"[04]", "Книга путников":"[05] · [06]", "Оставить первую запись":"[07] · [08]",
		"Записаться":"[09]", "Поговорить":"[10]", Forecast:"[11]%d/%s/%s/%s/%s/%s/%s",
		"растёт":"[12]", "С":"[13]", "кромка прошла":"[14]", "передний край через %d мин":"[15]%d",
		"Дождь":"[16]", "Ясно":"[17]", Act.LABEL:"[18]", Act.REQUEST:"[19]", Act.DEADLINE:"[20]",
		Van.title:"[21]", "Почта ":"[22]", Town.Schedule.NAMES.vera:"[23] · [24]",
	}
	var translation := Translation.new()
	translation.locale = "fr"
	for key: String in markers:
		check(catalogue != null and not catalogue.get_message(key).is_empty(),"Missing ru.po entry "+key)
		translation.add_message(key,markers[key])
	TranslationServer.add_translation(translation)
	TranslationServer.set_locale(translation.locale)
	var trip := Journey.new()
	trip.new_game(false)
	check(Catalog.label("water")=="[01]","ItemDef key")
	check(Names.generate("lodge:107:farm",0)=="[02]","Authored place name")
	check(Names.generate("station:107:1/1",0).begins_with("[22]"),"Generated place name")
	check(Van.tr(Van.title)=="[21]","Vehicle resource")
	Act.start(trip)
	trip.prival_act.home = true
	trip.prival_act.nina = true
	var diary := trip.journal_text()
	for marker in ["[18]","[19]","[20]"]:
		check(diary.contains(marker),"Missing journal value "+marker)
	_check_ui(trip)
	_check_forecast()
	TranslationServer.set_locale(locale)
	TranslationServer.remove_translation(translation)
	print("Localization failures ",failures)
	quit(1 if failures else 0)

func _check_ui(trip) -> void:
	var map := Map.new()
	map.set_navigation("course")
	check(map._navigation_caption()=="[03]000","Navigation format")
	map.free()
	var object := Node3D.new()
	root.add_child(object)
	trip.current_stop_id = "lodge:107:farm"
	object.set_meta("stop_id",trip.current_stop_id)
	var book = Target.attach(object,"visit_stop")
	var ctx := {"car":object,"journey":trip}
	var options: Array = book.get_actions(ctx)
	check(book.interaction_title(ctx)=="[05] · [06]","Unsplit target title")
	check(options.size()==1 and options[0].id=="visit_stop" and options[0].label=="[07] · [08]","Independent action and stable ID")
	var radial := Radial.new()
	object.add_child(radial)
	radial.open(book.interaction_title(ctx),options,false)
	check(radial._short(options[0])=="[09]","Radial short label")
	var resident := Town.TownTarget.new()
	object.add_child(resident)
	resident.title = Town.Schedule.NAMES.vera
	resident.verb = "Поговорить"
	check(resident.interaction_title(ctx)=="[23] · [24]" and resident.get_actions(ctx)[0].label=="[10]","Resident and verb")
	object.free()

func _check_forecast() -> void:
	var car := Vehicle.new()
	root.add_child(car)
	car.environment_sample = {
		"front_direction":Vector2.UP, "pressure_hpa":1010, "pressure_trend":1.0,
		"front_eta_minutes":0.0, "ahead_eta_minutes":3.4, "forecast_weather":"Дождь", "ahead_weather":"Ясно"
	}
	check(car.forecast_text()=="[11]1010/[12]/[13]/[14]/[16]/[15]4/[17]","Forecast template and variables")
	check(car.environment_sample.forecast_weather=="Дождь","Display translation must preserve weather state")
	car.free()
