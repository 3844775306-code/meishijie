extends Control
## 可点击的临街门面。先读招牌和经营状态，库存数字放在选中店的调度区。
signal selected(index: int)
const COLORS := ["ad4a32", "315e80", "b45129", "845539", "24695b", "913950"]
const INK := Color("523324")
const FLOUR := Color("fff1cc")
const GOLD := Color("ffbf46")
var current := 0
var district := GameState.district
var _stores: Array[Button] = []
var _roof := 47.0
var _row := 126.0
var _cap := 1


func build(index: int) -> void:
	current = index
	size_flags_horizontal = SIZE_EXPAND_FILL
	for i in district.SITES.size():
		var b := Button.new()
		b.name = "Location%d" % i
		b.focus_mode = FOCUS_ALL
		b.pressed.connect(func(): selected.emit(i))
		b.add_theme_stylebox_override("focus", UIStyle.focus_ring())
		add_child(b)
		_stores.append(b)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	if not _stores or size.x < 1:
		return
	_cap = 3 if size.x >= 678 else (2 if size.x >= 327 else 1)
	_row = 130.0 + 5 * Settings.text_step
	var rows := ceili(6.0 / _cap)
	custom_minimum_size = Vector2(0, rows * _row + 39)
	for i in _stores.size():
		var b := _stores[i]
		var site: Dictionary = district.sites[i]
		var info: Dictionary = district.SITES[i]
		var status := "第 %d 天可租" % info.at if GameState.day_index < int(info.at) else "待租售"
		if site.owned:
			status = "我在这" if district.active == i else ("缺货" if district.portions(i) <= 0 else ("代班 %d 人" % site.crew if site.crew else "等待排班"))
		var slot := _slot(i)
		var label: String = info.name + (" · " + info.tag if slot.size.x >= 264 else "")
		b.text = label + "\n" + status
		b.tooltip_text = "%s · %s" % [info.name, info.tag]
		var active := i == current
		UIStyle.paint_button(b, GOLD if active else (UIStyle.CARD if site.owned else Color("eee2c9")), UIStyle.INK, ScreenFit.font(15), 9)
		b.position = slot.position + Vector2(0, _roof)
		b.size = Vector2(slot.size.x, _row - _roof - 11)
	queue_redraw()


func _slot(i: int) -> Rect2:
	return Rect2(10 + (size.x - 10) / _cap * (i % _cap), 35 + (i / _cap) * _row, (size.x - 10) / _cap - 10, _row)


func _draw() -> void:
	if size.x < 1:
		return
	draw_style_box(UIStyle.card(Color("e7cc9e"), 15), Rect2(Vector2.ZERO, size))
	draw_style_box(UIStyle.card(INK, 12), Rect2(3, 3, size.x - 6, 30))
	draw_string(ThemeDB.fallback_font, Vector2(4, 24), "美食街 · 座位 %d 级 · %d 家营业" % [district.seats, district.count()], HORIZONTAL_ALIGNMENT_CENTER, size.x - 8, 15, FLOUR)
	for n in _stores.size():
		var slot := _slot(n)
		var col := Color(COLORS[n])
		var center := slot.position + Vector2(slot.size.x * 0.5, 25)
		var left := slot.position.x
		var right := slot.end.x
		var y := center.y + 3
		draw_style_box(UIStyle.card(INK, 9), Rect2(left, y - 10, slot.size.x, 25))
		draw_style_box(UIStyle.card(col, 8), Rect2(left + 1, y - 10, slot.size.x - 2, 22))
		var count := 10 if n in [0, 4] else 16
		var width := (slot.size.x - 4) / count
		for j in count:
			var x := left + 2 + j * width
			var c := FLOUR if (j + n) % 2 == 0 else col.lightened(0.14)
			if n in [1, 2, 5]:
				draw_rect(Rect2(x, y + 1, width, 13), c)
				draw_line(Vector2(x, y + 1), Vector2(x + width, y + 1), INK, 2)
			else:
				draw_rect(Rect2(x, y - 3, width, 13), c)
				draw_arc(Vector2(x + width * 0.5, y + 8), width * 0.25, 0, PI, 16, c, width * 0.5)
		if n in [1, 3, 5]:
			for x in [left + 13, right - 13]:
				draw_line(Vector2(x, y - 17), Vector2(x, y + 10), INK, 2)
				draw_circle(Vector2(x, y - 5), 8, Color("d84f2f"))
				draw_line(Vector2(x, y - 11), Vector2(x, y + 1), GOLD, 3)
		_emblem(n, center - Vector2(0, 3))
		for i in clampi(int(district.sites[n].sign), 0, 3):
			draw_circle(Vector2(left + 9 + i * 10, y + 15), 4, GOLD)


func _emblem(n: int, p: Vector2) -> void:
	draw_circle(p + Vector2(0, 2), 20, INK)
	draw_circle(p, 18.5, FLOUR)
	match n:
		0:
			for j in 4:
				var x := -8 + j * 5
				draw_line(p + Vector2(x, -9 - j % 2 * 4), p + Vector2(x * 0.7, 4), GOLD, 4)
			draw_colored_polygon(PackedVector2Array([p + Vector2(-11, -2), p + Vector2(11, -2), p + Vector2(7, 12), p + Vector2(-7, 12)]), Color("c24d35"))
		1:
			for a in [Vector2(-5, -3), Vector2(5, -3), Vector2(0, 5)]:
				draw_circle(p + a, 6.5, INK)
				draw_circle(p + a, 5.3, GOLD)
				draw_circle(p + a - Vector2(1, 1), 1.6, FLOUR)
		2:
			draw_arc(p + Vector2(0, -3), 6, PI, TAU, 12, Color("d5832f"), 10)
			for j in 3:
				draw_line(p + Vector2(-11, j * 4), p + Vector2(11, j * 4), [Color("65994c"), INK, GOLD][j], 4)
		3:
			draw_arc(p, 9, 0.0, PI, 14, INK, 6)
			draw_line(p + Vector2(9, 0), p + Vector2(15, -6), INK, 4)
			for i in 3:
				draw_line(p + Vector2(i * 5 - 6, -3), p + Vector2(i * 5 - 4, -11), Color("c7732b"), 2)
		4:
			draw_rect(Rect2(p - Vector2(8, 6), Vector2(16, 17)), Color("317765"))
			draw_line(p + Vector2(-10, -6), p + Vector2(10, -6), INK, 3)
			draw_line(p + Vector2(2, -6), p + Vector2(6, -14), INK, 3)
			for i in 3:
				draw_circle(p + Vector2(i * 5 - 5, 8), 2, FLOUR)
		5:
			draw_circle(p, 11, Color("c54e36"))
			draw_line(p + Vector2(0, -13), p + Vector2(0, 13), GOLD, 4)
			for y in [-10, 10]:
				draw_line(p + Vector2(-6, y), p + Vector2(6, y), INK, 3)
