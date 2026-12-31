extends Resource

@export var ingredients: Dictionary
@export_enum("pan", "pot", "mug", "board") var utensil := "pot"
@export var chop := false
@export_range(0, 60) var minutes := 10
@export var serve_in_thermos := false
# Per-dish order comes from the resource. Variations can override the title,
# station, tool, input, duration or animation of an individual step.
@export var steps := PackedStringArray()
@export var step_data: Dictionary = {}

const STAGES := {
	"place":{"label":"Поставить посуду","tool":"utensil","input":"tap","seconds":0.85,"gesture":"collect"},
	"pour":{"label":"Налить жидкость","tool":"utensil","input":"hold","seconds":1.4,"gesture":"pour"},
	"chop":{"label":"Нарезать","tool":"knife","input":"rhythm","seconds":3.0,"gesture":"chop"},
	"load":{"label":"Добавить продукты","tool":"utensil","input":"tap","seconds":0.9,"gesture":"collect"},
	"heat":{"label":"Следить за огнём","tool":"utensil","input":"fire","seconds":3.5,"gesture":"cook"},
	"stir":{"label":"Помешивать","tool":"utensil","input":"stir","seconds":3.5,"gesture":"stir"},
	"wait":{"label":"Довести до готовности","tool":"utensil","input":"hold","seconds":2.0,"gesture":"cook"},
	"serve":{"label":"Подать","tool":"utensil","input":"tap","seconds":1.1,"gesture":"pour"}
}

func sequence(station: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for action in steps:
		if not STAGES.has(action): return []
		var data: Dictionary = STAGES[action].duplicate()
		data.merge(step_data.get(action,{}),true)
		if data.tool == "utensil": data.tool = utensil
		data.action = action
		if not data.has("station"): data.station = station
		result.append(data)
	return result

func has_station_rules() -> bool:
	for action in steps:
		if step_data.get(action,{}).has("station"): return true
	return false

func stations(origin: String) -> PackedStringArray:
	var order := PackedStringArray()
	for step in sequence(origin):
		if order.is_empty() or order[-1]!=step.station: order.append(step.station)
	return order
