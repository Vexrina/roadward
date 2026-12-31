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
## White outlines are tinted by the interaction wheel. Coordinates match
## the 24 x 24 view box of the existing action assets.
const ACTIONS := {
	"door":["Дверь","M3 19V10L9 4H21V19ZM3 11H21M15 14H18M11 4V11"],
	"window":["Стекло","M3 19V9L8 4H21V19ZM3 14L21 8M9 10V4M6 7L9 4L12 7"],
	"hood":["Капот","M2 17V12H15L18 6H22M2 17H5M11 17H22M3 4L15 12M2 14H5 M11 17A3 3 0 1 1 5 17A3 3 0 1 1 11 17"],
	"trunk":["Багажник","M2 8H7L11 12H21V17H19M2 17H12M11 12L19 4H22M18 17A3 3 0 1 1 12 17A3 3 0 1 1 18 17"],
	"fuel_cap":["Лючок бака","M3 21H15M5 21V4H13V21M5 10H13M13 13C20 11 14 19 19 19Q21 19 21 16V9L17 5M21 12L18 10V7"],
	"lights":["Фары","M9 5Q4 4 2 9V15Q4 20 9 19Q13 12 9 5ZM14 8L21 5M14 12L21 9M14 16L21 13M13 20L20 17"],
	"auto_lights":["Автосвет","M9 5Q4 4 2 9V15Q4 20 9 19Q13 12 9 5ZM13 18L17 6L21 18M15 14H20"],
	"wipers":["Дворники","M2 7Q12 1 22 7L18 17Q12 15 6 17ZM12 20L18 11M14 6L16 9M9 7L10 9"],
	"handbrake":["Ручник","M5 4Q-1 12 5 20M19 4Q25 12 19 20M19 12A7 7 0 1 1 5 12A7 7 0 1 1 19 12M10 16V8H13C17 8 17 13 13 13H10"],
	"accessory":["Аксессуары","M3 13V20H21V13M6 10V4H18V10M9 7H15M8 16H8.2M12 16H16"],
	"ignition":["Зажигание","M13 8A5 5 0 1 1 3 8A5 5 0 1 1 13 8M12 12L21 21M15 15L18 12M18 18L21 15"],
	"start":["Завести","M7 4L20 12L7 20Z"],
	"stop":["Заглушить","M12 2V12M6 5C-3 13 7 24 15 21Q26 15 18 5"],
	"radio":["Магнитола","M3 8H21V20H3ZM3 8L18 3M12 14A3 3 0 1 1 6 14A3 3 0 1 1 12 14M15 12H18M15 16H18"],
	"stereo":["Записи","M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12M14 12A2 2 0 1 1 10 12A2 2 0 1 1 14 12M7 12Q7 8 11 7M13 17Q17 16 17 12"],
	"next_track":["Вперёд","M5 5L16 12L5 19ZM19 5V19"],
	"prev_track":["Назад","M19 5L8 12L19 19ZM5 5V19"],
	"tray":["Лоток","M3 17H21V21H3ZM5 13L12 4L19 13Z"],
	"pat":["Погладить","M12 21C-8 9 7 -1 12 7C17 -1 32 9 12 21Z"],
	"feed":["Покормить","M3 12H21L18 19H6ZM6 12Q4 6 9 7Q12 1 16 7Q20 5 19 12"],
	"water":["Напоить","M12 2C10 7 5 10 5 14C5 23 19 23 19 14Q19 10 12 2ZM9 14Q9 17 12 17"],
	"call":["Ко мне","M4 13H12L21 7V18L12 15H4ZM8 15C2 24 -1 13 4 13M8 8L6 4M12 8L13 3"],
	"whistle":["Позвать","M4 13H12L21 7V18L12 15H4ZM8 15C2 24 -1 13 4 13M8 8L6 4M12 8L13 3"],
	"wait":["Ждать","M5 3H19M5 21H19M7 3C7 16 17 8 17 21M17 3C17 16 7 8 7 21"],
	"search":["Искать","M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10M15 15L21 21"],
	"board":["В машину","M3 16V10L6 5H18L21 10V16ZM3 10H21M6 13H8M16 13H18M5 16V19M19 16V19"],
	"sit":["Сидеть","M4 19H20M12 3V15L7 10M12 15L17 10"],
	"fetch":["Апорт","M6 17L4 14Q-1 15 3 10Q6 6 8 10L17 5Q19 0 22 5Q24 10 20 10L11 16Q10 22 6 17Z"],
	"bowl":["В миску","M3 14H21L17 20H7ZM12 3Q6 11 12 11Q18 11 12 3Z"],
	"portion":["Корм","M3 14H21L17 20H7ZM7 9H8M12 5H13M15 10H16"],
	"feeder":["Автопоилка","M3 14H13V20H5ZM12 12L8 7V3H20V7L17 12V20H13M8 7H20"]
}

static func action(key: String) -> Texture2D:
	return _texture("action_"+key,'<path transform="scale(2)" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" d="%s"/>' % ACTIONS[key][1])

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
	"sponge":"M7 16Q4 6 16 9H34Q44 8 41 18L38 25Q44 38 35 39H12Q3 39 9 26ZM15 16H16M28 20H29M17 29H18M32 32H33",
	"rod":"M6 42L30 11Q36 4 41 10V33Q41 40 34 36L35 33M13 30L18 34M21 27A4 4 0 1 1 13 27A4 4 0 1 1 21 27",
	"hose":"M34 28Q33 40 23 39C5 39 5 10 23 9C44 8 43 33 25 33C11 33 15 15 25 16C34 17 30 28 24 26L39 42M36 42L42 36",
	"bread":"M8 32L27 10C36 1 47 14 40 22L20 41Q5 48 8 32ZM15 24L21 30M21 17L27 23M28 11L34 17",
	"thermos":"M14 7H32V41H14ZM14 13H32M14 34H32M33 18H39V30H33",
	"fish":"M7 11L16 20Q30 6 43 24Q30 42 16 28L7 36ZM32 15Q26 23 32 33M36 23H37",
	"egg":"M24 7C15 7 9 25 11 32C15 45 34 45 37 32Q39 10 24 7ZM17 25L19 19",
	"meals":"M6 24H42Q38 41 24 40Q10 41 6 24ZM15 18Q10 14 15 9M24 18Q20 14 24 9M33 18Q28 14 33 9",
	"cassette":"M5 10H43V38H5ZM11 17H37V29H11ZM15 38L17 33H31L33 38M17 22V24M31 22V24",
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
static func for_stack(stack) -> Texture2D:
	var key: String = stack.id.get_slice("@",0)
	if stack.insulated: key = "thermos"
	if key in ITEM_SHAPES: return item(key)
	if "dish" in stack.def.tags: return item("meals")
	if key == "disc": return record(stack.id.get_slice("@",1).to_int())
	return item(stack.def.group)

static func item(group: String) -> Texture2D:
	var path: String = ITEM_SHAPES.get(group,ITEM_SHAPES.keepsake)
	return _texture("item_"+group,'<path d="%s" fill="none" stroke="#f8dfa7" stroke-width="3.1" stroke-linecap="round" stroke-linejoin="round"/>'%path)
