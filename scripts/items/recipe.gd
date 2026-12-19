extends Resource

@export var ingredients: Dictionary
@export_enum("pan", "pot", "mug", "board") var utensil := "pot"
@export var chop := false
@export_range(0, 60) var minutes := 10
@export var serve_in_thermos := false
