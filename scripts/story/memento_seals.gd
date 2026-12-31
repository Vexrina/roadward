extends Control
## Ink impressions in the traveller's book. An unmarked slot only reveals
## its sequence number. Each decision leaves a different small drawing.
const North := preload("res://scripts/story/northern_route.gd")
const HAND := preload("res://scripts/ui/journal_font.tres")
const PAPER := Color("#f9edd4")
const GRAY := Color("#aa9d82")
var index := -1
var state := {}

func setup(route: Dictionary, page: int) -> void:
	custom_minimum_size.y = 68
	state = route
	index = page
	tooltip_text = North.memory(route,page)
	mouse_filter = Control.MOUSE_FILTER_PASS
	queue_redraw()

func _draw() -> void:
	if index<0: return
	var sheet := Rect2(1,2,size.x-2,63)
	draw_rect(sheet,PAPER)
	draw_dashed_line(Vector2(64,5),Vector2(64,61),GRAY,1.,4.)
	stamp(self,Vector2(32,33),index,state)
	draw_string(HAND,Vector2(80,26),TranslationServer.translate("Из книги путников · №%d")%North.station(index),HORIZONTAL_ALIGNMENT_LEFT,size.x-87,18,Color("#736245"))
	draw_string(HAND,Vector2(80,51),North.artifact(state,index),HORIZONTAL_ALIGNMENT_LEFT,size.x-87,22,Color("#3d4639"))

static func stamp(c: CanvasItem, at: Vector2, n: int, route: Dictionary) -> void:
	var present: bool = n<route.pages.size()
	var ink := Color(North.Book.SIGNALS[n].color).darkened(.25)
	if not present:
		for dot in 16: c.draw_arc(at,21,TAU*dot/16,TAU*(dot+.52)/16,4,GRAY,1.3,true)
		c.draw_string(HAND,at+Vector2(-20,6),str(n+1),HORIZONTAL_ALIGNMENT_CENTER,40,18,GRAY)
		return
	c.draw_circle(at,23,ink,false,2.,true)
	c.draw_circle(at,19.5,ink,false,1.,true)
	for i in 8: c.draw_circle(at+Vector2.from_angle(PI*i*.25)*21.2,1.2,ink,true,-1,true)
	var id: int = n*3+North.DECISIONS.find(route.pages[n].choice)
	var angle: float = [-.15,.22,-.12,.1,-.22,.13][n]
	c.draw_set_transform(at,angle)
	var o := Vector2.ZERO
	match id:
		0:
			c.draw_circle(o,13,ink,false,1.7,true)
			c.draw_polyline(PackedVector2Array([Vector2(0,-10),o,Vector2(8,-4)]),ink,2.4,true)
			c.draw_circle(o,2.,ink)
		1:
			c.draw_circle(Vector2(-6,6),5.5,ink,false,2.4,true)
			_line(c,-2,2,10,-10,ink)
			_line(c,9,-9,12,-6,ink)
			_line(c,5,-5,8,-2,ink)
		2:
			_rect(c,-9,-11,18,23,ink)
			c.draw_circle(Vector2(0,-6),2.,ink)
			_line(c,-5,3,5,3,ink)
			_line(c,-5,7,3,7,ink)
		3:
			c.draw_polyline(PackedVector2Array([Vector2(-12,3),Vector2(-7,9),Vector2(7,9),Vector2(12,3),Vector2(-12,3)]),ink,2.,true)
			_line(c,0,3,0,-12,ink)
			_line(c,0,-11,8,-2,ink)
			_line(c,8,-2,0,-2,ink)
		4,5:
			_rect(c,-13,-7,26,14,ink)
			c.draw_dashed_line(Vector2(6,-6),Vector2(6,7),ink,1.5,2.)
			if id==4:
				_line(c,-10,-3,3,-3,ink)
				_line(c,-10,2,1,2,ink)
		6,8:
			_line(c,0,-13,0,13,ink)
			for i in 3:
				var spread := 5.+i*1.6 if id==6 else 3.
				_line(c,-spread,i*6.-3,0,i*6.-11,ink)
				_line(c,spread,i*6.-3,0,i*6.-11,ink)
		7:
			_rect(c,-12,-8,24,16,ink)
			_line(c,-12,-8,0,1,ink)
			_line(c,12,-8,0,1,ink)
			c.draw_circle(Vector2(0,3),2.,ink)
		9:
			for side in [-1,1]:
				c.draw_circle(Vector2(5*side,-4),5.,ink,false,2.,true)
				_line(c,0,0,7*side,11,ink)
		10:
			_line(c,-8,-13,-8,12,ink)
			c.draw_colored_polygon(PackedVector2Array([Vector2(-8,-11),Vector2(12,-5),Vector2(-8,2)]),ink)
		11:
			_rect(c,-13,-8,26,16,ink)
			c.draw_string(HAND,Vector2(-11,6),"11",HORIZONTAL_ALIGNMENT_CENTER,22,17,ink)
		12:
			c.draw_circle(Vector2(-5,-6),6.,ink,false,2.1,true)
			_line(c,-1,-1,9,10,ink)
		13:
			c.draw_circle(Vector2(0,3),9.,ink,false,2.,true)
			_line(c,-5,-11,5,-11,ink)
			_line(c,-4,-11,4,-5,ink)
			_line(c,4,-11,-4,-5,ink)
		14:
			c.draw_arc(Vector2(4,5),14,PI*.95,PI*1.62,18,ink,2.,true)
			c.draw_arc(Vector2(-5,-4),14,-PI*.05,PI*.62,18,ink,2.,true)
			_line(c,-11,11,6,-6,ink)
		15:
			c.draw_arc(o,11,-PI,0,20,ink,2.,true)
			for side in [-1,1]: c.draw_rect(Rect2(10*side-3,-1,6,11),ink)
		16:
			c.draw_polyline(PackedVector2Array([Vector2(-14,1),Vector2(-8,1),Vector2(-4,-9),Vector2(1,10),Vector2(4,-4),Vector2(8,1),Vector2(13,1)]),ink,2.,true)
		17:
			_rect(c,-8,-11,16,20,ink)
			for i in 3: _line(c,-5,-6+i*5,5,-6+i*5,ink)
			_line(c,-4,12,11,12,ink)
			_line(c,11,12,11,-5,ink)
	c.draw_set_transform(o,0.)

static func _line(c: CanvasItem,x: float,y: float,xx: float,yy: float,color: Color) -> void:
	c.draw_line(Vector2(x,y),Vector2(xx,yy),color,2.,true)

static func _rect(c: CanvasItem,x: float,y: float,w: float,h: float,color: Color) -> void:
	c.draw_rect(Rect2(x,y,w,h),color,false,1.75,true)
