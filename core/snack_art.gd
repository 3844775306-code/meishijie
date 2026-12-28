extends RefCounted
## 128 格的原创矢量小图。加载时栅格化一次，订单、手持、图鉴共用。
const BOWL := '<path fill="#d34e36" d="M12 61 Q14 104 48 108 L50 114 H78 L80 108 Q114 104 116 61Z"/><path fill="#fff1cd" d="M16 76 Q64 104 112 76 L108 84 Q64 110 20 84Z"/><ellipse cx="64" cy="60" rx="52" ry="25" fill="#fff1cd"/>'
const CIRCLE := '<ellipse cx="64" cy="66" rx="53" ry="46" fill="#fff6de"/><ellipse cx="64" cy="66" rx="45" ry="38" fill="#f4a235"/>'
const EGG := '<path d="M34 45Q35 28 53 30Q71 20 81 34Q104 41 94 61Q88 83 59 75Q29 78 34 45" fill="#fffbda"/><circle cx="62" cy="50" r="15" fill="#ffac1d"/><path d="M56 46Q60 40 65 42" stroke="#fffaae" fill="none"/>'


static var _icons := {}


## 十道小吃改成和主菜同规格的手绘图（256²、透明底、同一光向），
## 这里先找图，找不到（原料这类没有手绘图的）才退回下面的矢量画法。
## 四台小吃车沿用旧 id（GriddleCart 这类），文件名统一收成小写。
const ART_ALIAS := {
	"GriddleCart": "item_cart_griddle",
	"PotCart": "item_cart_pot",
	"CoalCart": "item_cart_coal",
	"SweetCart": "item_cart_sweet",
}


static func icon(id: String) -> Texture2D:
	if _icons.has(id):
		return _icons[id]
	var base := String(ART_ALIAS.get(id, "item_" + id))
	var png := "res://assets/textures/%s.png" % base
	if ResourceLoader.exists(png):
		var art := load(png) as Texture2D
		if art:
			# 台面对齐要用"可见底边"，按不透明包围盒记一次
			if not art.has_meta(&"art_bottom"):
				var pic := art.get_image()
				if pic:
					art.set_meta(&"art_bottom", pic.get_used_rect().end.y - pic.get_height() * 0.5)
			_icons[id] = art
			return art
	var body := _body(id)
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="384" height="384" viewBox="0 0 128 128"><ellipse cx="65" cy="110" rx="46" ry="8" fill="#4e2317" opacity=".25"/><g stroke="#733921" stroke-linecap="round" stroke-linejoin="round" stroke-width="3.5">' + body + '</g></svg>'
	var img := Image.new()
	var err := img.load_svg_from_string(svg)
	assert(err == OK)
	img.generate_mipmaps()
	var texture := ImageTexture.create_from_image(img)
	if id == "onion_box":
		texture.set_meta(&"art_bottom", img.get_used_rect().end.y - img.get_height() * 0.5)
	_icons[id] = texture
	return texture


static func _body(id: String) -> String:
	match id:
		"takeaway_bag":
			return '<path d="M40 39C37 -2 91 -2 88 39" stroke-width="8" fill="none"/><path d="M21 31H102L113 110L17 113Z" fill="#d68a42"/><path d="M21 31H91L88 111H17Z" fill="#f7c67b"/><path d="M26 39L84 39" stroke="#a74b29"/><circle cx="55" cy="73" r="25" fill="#ffedbd"/><path d="M36 70H74Q66 99 45 88Z" fill="#bf422d"/><path d="M47 63L45 55M59 63L57 53" fill="none" stroke-width="5" stroke="#bf422d"/>'
		"street_seal":
			return '<path d="M20 60Q26 103 51 104V110H78V104Q103 100 108 60Z" fill="#ffefc6"/><path d="M19 58H109" stroke="#2d827f" stroke-width="10"/><path d="M27 76Q65 85 101 76" fill="none" stroke="#c94532" stroke-width="5"/><path d="M46 43C56 28 34 30 48 15M65 45C76 28 52 27 70 9M84 43C94 28 73 30 87 16" fill="none" stroke="#b8452c" stroke-width="7"/>'
		"jianbing":
			return CIRCLE + EGG + '<path d="M22 37 L39 97 L92 108 L108 39 L64 75Z" fill="#f5a135"/><path d="M39 97L108 39L56 102Z" fill="#ffcb63"/><path d="M45 59L20 40M79 83L90 73" stroke="#e4592e" stroke-width="6"/>' + _dots(57, 83)
		"wrap":
			return '<g transform="rotate(26 64 64)"><path d="M36 49L32 26Q14 12 48 18L67 12L91 20L88 49Z" fill="#70b848"/><rect x="59" y="13" width="23" height="66" rx="11" fill="#f6755f"/><path d="M26 35Q58 53 100 35L85 108Q62 119 43 108Z" fill="#ffcc6c"/><path d="M26 35L85 108L43 108Z" fill="#e4923c"/><path d="M36 43Q58 70 90 51" fill="none" stroke="#fff4bb" stroke-width="6"/></g>'
		"skewers", "haw":
			return _sticks(id == "haw")
		"bao", "dough":
			var buns := '<ellipse cx="64" cy="81" rx="56" ry="30" fill="#ad6129"/><rect x="9" y="49" width="110" height="46" rx="20" fill="#ebb051"/><ellipse cx="64" cy="55" rx="55" ry="32" fill="#ae6329"/>'
			for p in [Vector2i(62, 37), Vector2i(38, 63), Vector2i(87, 62)]:
				buns += '<g transform="translate(%d,%d)"><path d="M-21 6 Q-25 -6 0 -20 Q22 -8 22 6 Q18 20 0 19 Q-20 19 -21 6Z" fill="#fff3ce"/><path d="M0 -17Q-9 -8 -9 -4 M0 -17L2 -5 M3 -16 L10 -6" fill="none" stroke="#d79756"/></g>' % [p.x, p.y]
			return buns if id == "bao" else CIRCLE + '<ellipse cx="64" cy="57" rx="40" ry="32" fill="#fff0c9"/><path d="M40 49L52 37M58 50L70 36" stroke="#d6984a" stroke-width="5"/>'
		"tea":
			# 开口量杯、玻璃手柄和刻度，与封杯的红盖和吸管分开。
			return '<path d="M90 33 Q124 23 118 57 Q114 84 87 86 L86 70 Q108 66 105 47 L91 48Z" fill="#b2d8cd"/><path d="M10 22 L96 22 L94 98 Q91 112 60 112 L44 112 Q23 109 21 95 L20 40Z" fill="#c6e5de"/><path d="M25 48 Q62 57 91 48 L88 97 Q79 110 38 104 Q25 101 25 93Z" fill="#b8672c"/><ellipse cx="58" cy="49" rx="33" ry="8" fill="#eeb565"/><path d="M31 34 L35 86" stroke="#fffce4" stroke-width="6"/><path d="M66 39H90M75 57H90M66 72H89M75 87H89" stroke="#573024" stroke-width="4"/>'
		"onion_box":
			return _onions()
		"GriddleCart", "PotCart", "CoalCart", "SweetCart":
			return _cart(id)
		"milk_tea":
			var cup := '<path d="M66 54 L76 9 H88 L78 57Z" fill="#74c6bd"/><path d="M27 34H101L92 106Q63 122 36 106Z" fill="#fff2bb"/><path d="M30 53Q54 68 98 53L92 106Q63 122 36 106Z" fill="#df8e43"/><rect x="21" y="29" width="86" height="14" rx="7" fill="#ef664b"/><path d="M41 52L44 79" stroke="#fffbd6" stroke-width="6"/>'
			for j in 5:
				cup += _dot(43 + 10 * j, 96 + (j % 2) * 6, 6, "552f2c")
			return cup
		"grilled_noodles":
			return CIRCLE + '<g transform="rotate(-20 64 64)" fill="#c56123"><rect x="27" y="30" width="25" height="69" rx="10"/><rect x="53" y="26" width="25" height="71" rx="10"/><rect x="79" y="31" width="23" height="65" rx="10"/><path d="M28 50L84 40L36 67L96 55L40 84L92 76" stroke="#ffdd78" stroke-width="7" fill="none"/></g>' + _dots(55, 56)
		"fruit":
			return _fruit()
		"batter", "sugar", "soup", "wok_rice", "fixings", "noodles", "malatang":
			return _bowl(id)
	return CIRCLE


static func _sticks(sweet: bool) -> String:
	var art := ""
	for n in (1 if sweet else 3):
		art += '<g transform="translate(%d,0) rotate(%d 64 64)"><path d="M64 15V118" stroke-width="7"/><path d="M64 15V118" stroke="#ffc569" stroke-width="3"/>' % [
			0 if sweet else (n * 29 - 29), 27 if sweet else (12 + n * 3)]
		for i in 3:
			var y := 26 + i * 26
			if sweet:
				art += _dot(64, y, 18, "e73423")
				art += '<path d="M51 %d q1 -11 11 -11" stroke="#ffefbc" fill="none" stroke-width="5"/><circle cx="68" cy="%d" r="2.7" stroke="none" fill="white"/>' % [y, y - 11]
			else:
				art += '<rect x="50" y="%d" width="28" height="24" rx="7" fill="#%s"/><path d="M56 %d L64 %d" stroke="#ffca71"/>' % [
					y - 6, "92b942" if i == 1 else "cb5727", y + 5, y + 1]
		art += '</g>'
	return art


static func _dot(x: int, y: int, r: int, paint: String) -> String:
	return '<circle cx="%d" cy="%d" r="%d" stroke="none" fill="#%s"/>' % [x, y, r, paint]


static func _dots(x: int, y: int) -> String:
	var art := ""
	for i in 12:
		art += _dot(x + (i * 17) % 53 - 18, y + (i * 7) % 23 - 9, 3, ["fff0a8", "629532", "dd3f1b"][i % 3])
	return art


static func _bowl(id: String) -> String:
	var paint: String = {"soup": "da7327", "batter": "ffce6a", "malatang": "d33326", "sugar": "ceebef"}.get(id, "f9a632")
	var art := BOWL + '<ellipse cx="64" cy="60" rx="45" ry="19" stroke="none" fill="#%s"/>' % paint
	if id == "noodles":
		art += '<path d="M26 34L102 12M40 38L111 21" stroke-width="6"/><path d="M35 62Q57 72 53 29L66 26Q74 65 56 61M74 26Q72 70 86 56" fill="none" stroke="#fce093" stroke-width="7"/>'
	elif id == "wok_rice":
		art += '<path d="M22 58Q37 2 86 27Q101 32 106 58Q67 86 22 58Z" stroke="none" fill="#ffca50"/>' + _dots(53, 34)
	elif id in ["fixings", "malatang", "sugar"]:
		for i in 4:
			art += _dot(34 + i * 19, 47 + 10 * (i % 2), 13, "fffef4" if id == "sugar" else ["ffdb82", "75b24c", "ffeecc", "ef7250"][i])
	if id not in ["batter", "sugar"]:
		art += _dots(53, 57)
	else:
		art += '<path d="M43 55Q49 48 73 54" stroke="white" fill="none" stroke-width="5"/>'
	return art


static func _fruit() -> String:
	var basket := '<ellipse cx="64" cy="61" rx="54" ry="24" fill="#b96a31"/>'
	for row in [[39, 43, "de3843"], [75, 37, "e78126"], [94, 57, "b52443"], [55, 59, "ea4634"], [28, 61, "d55c37"]]:
		basket += _dot(row[0], row[1], 18, row[2])
		basket += '<path d="M%d %d q-16 -19 -25 -6 q15 12 25 6" fill="#7d9e40"/>' % [row[0], row[1] - 15]
		basket += '<circle cx="%d" cy="%d" r="4" stroke="none" fill="#ffdaa4"/>' % [row[0] - 6, row[1] - 6]
	return basket + '<path d="M11 63 Q66 84 117 63 L100 98 Q66 118 28 98Z" fill="#e9a248"/><path d="M16 75 Q66 97 112 75 M22 88 Q66 108 107 88 M35 72 L42 102 M60 75 L61 106 M83 74 L80 105 M102 70 L94 98" fill="none" stroke="#995129"/><path d="M11 61 Q66 81 117 61" stroke="#ffda75" stroke-width="7" fill="none"/>'


static func _onions() -> String:
	var crate := '<path d="M11 47L31 26H93L117 47V99L94 112H35L11 99Z" fill="#a85c34"/>'
	for p in [Vector2i(42, 38), Vector2i(80, 37), Vector2i(30, 63), Vector2i(60, 64)]:
		crate += '<g transform="translate(%d %d)"><path d="M-19 3 Q-18 -9 -3 -16 L0 -26 L7 -16 Q20 -11 20 4 Q19 21 0 20 Q-20 21 -19 3Z" fill="#ad508e"/><path d="M-2 -14 Q-17 -1 -6 10" stroke="#f0b4d4" fill="none" stroke-width="5"/></g>' % [p.x, p.y]
	crate += '<circle cx="91" cy="61" r="25" fill="#fbe4ed"/>'
	for r in [7, 14, 20]:
		crate += '<circle cx="91" cy="61" r="%d" fill="none" stroke="#a45496" stroke-width="3"/>' % r
	return crate + '<path d="M11 65Q63 82 117 65L109 104 Q65 119 19 104Z" fill="#efac53"/><path d="M15 84 Q63 101 113 84 M29 73 L34 106 M99 73 L94 106" fill="none"/><rect x="48" y="81" width="32" height="18" rx="5" fill="#fff3ca"/>'


static func _cart(id: String) -> String:
	var tint: String = {"GriddleCart": "d95932", "PotCart": "45937e", "CoalCart": "8c4930", "SweetCart": "be5065"}[id]
	var base := '<path d="M12 66L115 66L111 103H16Z" fill="#%s"/><rect x="9" y="60" width="110" height="14" rx="5" fill="#ffdf8c"/><rect x="27" y="81" width="73" height="13" rx="6" fill="#ffeec3"/>' % tint
	for x in [25, 103]:
		base += _dot(x, 104, 9, "614031")
	match id:
		"GriddleCart":
			base += '<ellipse cx="62" cy="55" rx="50" ry="15" fill="#45423c"/><ellipse cx="57" cy="54" rx="34" ry="10" fill="#efa54b"/><path d="M51 53 L69 35 L82 39 L73 53Z" fill="#e0e3d6"/><path d="M75 37 L101 13" stroke-width="9"/>'
		"PotCart":
			base += '<rect x="19" y="35" width="90" height="30" rx="13" fill="#91b9b9"/><path d="M21 52H108 M10 44H28 M100 44H118" fill="none"/><path d="M21 37Q64 -2 107 37Q60 49 21 37Z" fill="#daede0"/><circle cx="64" cy="17" r="7" fill="#9b4b28"/>'
		"CoalCart":
			base += '<path d="M16 58L32 37H98L112 58Z" fill="#473830"/>'
			for x in [32, 60, 88]:
				base += '<g transform="translate(%d 42) rotate(22)"><path d="M0 -27V18" stroke-width="6"/><rect x="-10" y="-17" width="20" height="29" rx="6" fill="#dd7037"/><path d="M-8 -2H8 M-9 5H8"/></g>' % x
		"SweetCart":
			base += '<path d="M25 30H64L58 61H30Z" fill="#f2b46b"/><path d="M21 30H67M47 25L55 9" stroke-width="6"/><rect x="75" y="26" width="27" height="35" rx="8" fill="#86c6b9"/><path d="M74 22H102" stroke-width="8"/>'
	return base
