extends Control

const Road = preload("res://scripts/world/world.gd")
var meters := 0.0
var branch := 0
var destination := -1

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var start := maxi(0, floori(meters / 250.0) - 1)
	var gold := Color("#ffd086")
	var track := Color("#86afa1")
	var x := 43.0
	var top := 25.0
	var spacing := 44.0
	draw_line(Vector2(x,top), Vector2(x,top+spacing*4),track,3)
	for i in 5:
		var n := start+i
		var point := Vector2(x,top+spacing*i)
		draw_circle(point,5,track)
		var description := "%.2f км   %s" % [n*0.25,Road.poi_kind(n,branch)]
		if n == destination: description += "  •  поручение"
		draw_string(font,point+Vector2(20,5),description,HORIZONTAL_ALIGNMENT_LEFT,-1,16,gold if n==destination else Color.WHITE)
	var marker := Vector2(x,top+(meters/250.0-start)*spacing)
	draw_colored_polygon(PackedVector2Array([marker+Vector2(-1,0),marker+Vector2(-15,-6),marker+Vector2(-15,6)]),gold)
