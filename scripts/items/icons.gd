extends RefCounted

const COLORS := ["#286665","#bf6746","#385876","#896044","#765382","#287671"]
const PINS := [
	"M10,38 L34,9 Q38,7 36,13 L15,42 Z M8,32 L21,43 M14,38 L9,43",
	"M10,15 L11,8 L19,15 Q24,13 29,15 L37,8 L38,28 Q24,45 10,28 Z M16,22 L20,24 M28,24 L32,22 M22,29 L26,29",
	"M15,7 Q48,24 15,41 L15,7 M8,24 H40 M35,19 L40,24 L35,29",
	"M10,28 Q15,10 29,16 Q35,7 37,17 Q36,22 41,29 L29,33 Q20,38 10,28 M10,28 Q3,25 9,18 M30,24 L31,24",
	"M17,19 L10,9 M31,19 L38,9 M17,23 L8,21 M31,23 L40,21 M17,29 L9,34 M31,29 L39,34 M24,13 C10,13 12,39 24,39 C36,39 38,13 24,13 M24,20 V39",
	"M7,11 Q18,8 24,15 Q30,8 41,11 L41,35 Q30,31 24,39 Q18,31 7,35 Z M24,15 V39 M11,17 L19,19 M29,19 L37,17",
	"M5,30 L13,33 L21,23 L28,25 L31,16 L42,17 L40,24 L33,23 L29,33 L18,35 Z M20,34 L16,40 M29,33 L32,40 M13,11 H29 M16,11 L19,6 H24 L26,11 M19,23 L20,14 L26,17 L34,7",
	"M24,8 C5,8 2,35 22,40 C44,44 48,10 24,8 M16,18 L18,17 M30,16 L32,18 M27,31 L29,29 M16,29 L19,32",
	"M13,9 L24,19 L34,9 L32,22 L41,29 L36,37 L18,37 L11,31 L7,20 L16,22 Z M23,24 L26,25 M31,32 H34",
	"M23,6 C25,18 6,22 13,34 Q24,46 35,34 Q43,25 32,14 L30,23 Q30,13 23,6 M24,25 Q13,34 24,39 Q34,36 24,25",
	"M7,9 L19,16 H29 L41,9 L36,27 L24,40 L12,27 Z M12,23 Q21,24 24,36 Q27,24 36,23 M21,34 L27,34",
	"M24,5 L41,16 V33 L24,43 L7,33 V16 Z M24,5 V14 L7,33 L41,33 L24,14 L7,16 M24,14 L41,16 M24,43 V33",
	"M11,25 C2,1 46,1 37,25 L32,30 V37 H16 V30 Z M15,20 L20,22 M28,22 L33,20 M21,33 V38 M27,33 V38",
	"M24,15 C4,3 3,41 24,39 C45,41 44,3 24,15 M24,17 L24,7 M24,17 L16,11 M24,17 L32,11 M14,24 L13,27",
	"M11,10 H37 L41,35 H27 L24,28 L21,35 H7 Z M10,15 H38 M14,22 Q16,19 18,22 Q23,19 21,23 L18,27 Z M28,27 L31,24 L34,27 L31,30 Z",
	"M9,8 L22,16 H26 L39,8 L37,29 L28,38 H20 L11,29 Z M13,22 L19,25 M35,22 L29,25 M20,31 H28",
	"M14,20 L11,13 L7,12 M11,13 L10,6 M34,20 L37,13 L41,12 M37,13 L38,6 M15,23 Q5,13 7,22 Q10,27 15,23 L19,36 Q24,41 29,36 L33,23 Q43,13 41,22 Q38,27 33,23 Z M18,26 L19,26 M29,26 L30,26 M22,34 H26",
	"M11,25 C3,0 45,0 37,25 Q45,35 37,37 Q32,37 31,28 Q34,44 27,39 L24,28 Q23,44 17,39 L17,28 Q12,42 7,34 L11,25 M14,19 L20,21 M28,21 L34,19",
	"M14,8 H34 L36,18 Q36,28 24,28 Q12,28 12,18 Z M13,17 H35 M24,28 V39 M15,39 H33",
	"M11,18 Q6,15 11,7 Q11,14 19,13 H29 Q37,14 37,7 Q42,15 37,18 L35,30 Q24,42 13,30 Z M16,21 L19,22 M29,22 L32,21 M18,27 H30 L28,31 L26,27 M22,27 L20,31 L18,27",
	"M14,39 L9,21 Q10,18 14,21 L17,26 L15,9 Q18,5 20,9 L22,21 Q24,16 27,21 Q30,16 32,22 L35,11 Q39,8 39,14 L36,33 L30,39 Z M22,21 L23,27 L31,27"
]
static var _cache := {}

static func _texture(key: String, svg: String) -> Texture2D:
	if not _cache.has(key):
		var image := Image.new()
		if image.load_svg_from_string('<svg width="48" height="48" xmlns="http://www.w3.org/2000/svg">'+svg+'</svg>',2) != OK: return null
		_cache[key] = ImageTexture.create_from_image(image)
	return _cache[key]

const BADGE_DETAILS := {
	0:'<path d="M14 35 L34 11" stroke="#90ffee" stroke-width="3"/>',
	1:'<path d="M11 16 V10 L19 16 Q24 14 29 16 L36 10 L37 27 Q24 43 11 27Z" fill="#17181e"/><circle cx="18" cy="23" r="2" fill="#d2ed67"/><circle cx="30" cy="23" r="2" fill="#d2ed67"/>',
	6:'<path d="M26 17 L35 6" stroke="#a5ffff" stroke-width="2.4"/>',
	12:'<circle cx="18" cy="21" r="3" fill="#85ff62"/><circle cx="30" cy="21" r="3" fill="#85ff62"/>',
	14:'<path d="M12 17 H36 L39 34 H28 L24 26 L20 34 H9Z" fill="#fff"/><path d="M14 22 Q16 18 18 22 Q23 18 21 24 L18 28Z M27 26 Q28 22 31 25 Q36 22 34 27 L31 31Z" fill="#b52434"/>',
	19:'<path d="M11 18 Q6 15 11 7 Q11 14 19 13 M29 13 Q37 14 37 7 Q42 15 37 18 M25 37 Q43 43 41 25 L38 29 M41 25 L44 29" stroke="#ff544c" stroke-width="2.6" fill="none"/>'
}

static func badge(index: int) -> Texture2D:
	var i := posmod(index,PINS.size())
	return _texture("pin%d"%i,'<circle cx="24" cy="24" r="22.5" fill="%s" stroke="#e9bc6c" stroke-width="2"/><path d="%s" fill="none" stroke="#fff1d2" stroke-linejoin="round" stroke-linecap="round" stroke-width="2.1"/>' % [COLORS[i%6],PINS[i]] + BADGE_DETAILS.get(i,""))

static func record(index: int) -> Texture2D:
	var i := maxi(index,0)
	var skyline := ""
	for k in 6:
		skyline += '<rect fill="#182f39" x="%d" y="%d" width="7" height="22"/>' % [k*8,27+posmod(i*7+k*k,13)]
	return _texture("disc%d"%i,'<rect x="1" y="1" width="46" height="46" rx="4" fill="%s"/><circle cx="%d" cy="17" r="11" fill="#edc378"/><path d="M1 38 L%d 12 L34 36 L47 22 V47 H1 Z" fill="#364844"/>' % [COLORS[i%6],13+i%21,8+i%17]+skyline)

const ITEM_SHAPES := {
	"food":"M11,13 Q24,5 37,13 V35 Q24,43 11,35 Z M11,13 Q24,21 37,13 M11,32 Q24,37 37,32 M20,24 H28",
	"ingredient":"M9,36 Q9,12 39,8 Q37,39 9,36 Z M7,42 L31,18 M22,27 L21,19",
	"drink":"M19,6 H29 V15 L34,20 V41 H14 V20 L19,15 Z M19,11 H29 M14,24 H34 M14,34 H34",
	"material":"M6,32 L31,13 L41,16 L16,36 Z M6,32 V38 L16,42 L41,21 V16 M16,36 V42",
	"part":"M24,5 L40,14 V33 L24,42 L8,33 V14 Z M31,24 A7,7 0 1,1 17,24 A7,7 0 1,1 31,24",
	"tool":"M7,11 L14,17 L19,12 L13,5 Q28,4 25,19 L41,35 L35,41 L19,25 Q4,28 7,11 Z",
	"keepsake":"M6,12 H42 V36 H6 Z M6,12 L24,26 L42,12 M6,36 L19,23 M42,36 L29,23",
	"clothes":"M6,16 L17,8 Q24,18 31,8 L42,16 L36,24 L32,20 V40 H16 V20 L12,24 Z",
	"container":"M9,14 H19 V7 H37 V14 H40 V41 H8 V14 Z M16,20 L32,35 M16,35 L32,20",
	"music":"M40,24 A16,16 0 1,1 8,24 A16,16 0 1,1 40,24 M28,24 A4,4 0 1,1 20,24 A4,4 0 1,1 28,24"
}
static func item(group: String) -> Texture2D:
	var path: String = ITEM_SHAPES.get(group,ITEM_SHAPES.keepsake)
	return _texture("item_"+group,'<path d="%s" fill="none" stroke="#f8dfa7" stroke-width="3.1" stroke-linecap="round" stroke-linejoin="round"/>'%path)
