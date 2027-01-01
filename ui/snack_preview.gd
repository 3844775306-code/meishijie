extends Control
## 当前工序直接决定食材状态，切换菜品和断点续玩都能立即重建。
const BROWN := Color("673b26")
const Tea := preload("res://ui/tea_model.gd")
var tea: Tea
const IVORY := Color("fff1cb")
const PEACH := Color("ffb641")
const RED := Color("cb4f32")
var line
var id := ""
var _wait := 0.0
var _phase := 0.0


func setup(model, food: String) -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	line = model
	id = food
	if tea:
		tea.queue_free()
		tea = null
	if id=="milk_tea":
		tea = Tea.new()
		add_child(tea)
		tea.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		_sync_tea()
	_phase = 0
	queue_redraw()


func _sync_tea() -> void:
	var job: Dictionary = line.for_dish(id)
	var order: Dictionary = job.get("order",{})
	if job.is_empty() and line.amount(id):
		var portions: Array = line.parcels.get(id,[])
		if portions: order = portions.front().get("order",{})
	tea.sync(order,prepared_steps(),job.get("cooking",false),_phase)


func prepared_steps() -> int:
	if line.amount(id):
		return line.FOOD[id].steps.size()
	return int(line.for_dish(id).get("step", 0))


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not line:
		return
	_wait -= delta
	if _wait <= 0:
		_wait = 1.0 / 24.0 if not Settings.low_motion else 0.20
		_phase = _phase + _wait if not Settings.low_motion else 0.0
		if tea: _sync_tea()
		if not line.for_dish(id).is_empty():
			queue_redraw()


func _draw() -> void:
	if id.is_empty() or not line:
		return
	draw_style_box(UIStyle.card(Color("f5dfba"), 18, Color("e5c298"), 1), Rect2(Vector2.ZERO, size))
	var factor := minf(size.x, size.y) / 172.0
	draw_set_transform(size * 0.5, 0, Vector2.ONE * factor)
	_ellipse(Vector2(2, 54), Vector2(58, 11), Color("72452732"))
	var job: Dictionary = line.for_dish(id)
	if job.is_empty() and tea: return
	if job.is_empty():
		var item := StationLibrary.find_item(StringName(id))
		draw_texture_rect(item.icon, Rect2(-73, -73, 146, 146), false)
		if line.amount(id):
			draw_circle(Vector2(55, 51), 15, UIStyle.READY)
			draw_polyline(PackedVector2Array([Vector2(47, 51), Vector2(53, 57), Vector2(63, 45)]), Color.WHITE, 4)
		return
	var done := prepared_steps()
	var p := 0.0
	if job.cooking:
		p = clampf(float(job.t) / maxf(0.01, float(line.step(job)[1])), 0, 1)
	match id:
		"milk_tea": pass
		"jianbing": _pancake(job, done, p)
		_:
			var cart := preload("res://core/snack_art.gd").icon(line.FOOD[id].cart)
			draw_texture_rect(cart, Rect2(-70, -70, 140, 140), false)
			var total: int = line.FOOD[id].steps.size()
			for i in total:
				draw_circle(Vector2((i - (total - 1) * 0.5) * 15, 67), 5, UIStyle.READY if i < done else IVORY)
	# 翻面、裹糖等窗口即使在低动态模式也给出静态记号。
	if line.window(job):
		draw_circle(Vector2(55, -53), 15, UIStyle.DANGER)
		draw_string(ThemeDB.fallback_font, Vector2(45, -46), "!", HORIZONTAL_ALIGNMENT_CENTER, 20, 21, Color.WHITE)


func _ellipse(c: Vector2, radii: Vector2, color: Color) -> void:
	var poly := PackedVector2Array()
	for i in 40:
		poly.append(c + Vector2.from_angle(TAU * i / 40.0) * radii)
	draw_colored_polygon(poly, color)


func _pancake(job: Dictionary, step: int, p: float) -> void:
	_ellipse(Vector2(0, 9), Vector2(76, 56), BROWN)
	_ellipse(Vector2.ZERO, Vector2(76, 55), Color("544d43"))
	_ellipse(Vector2.ZERO, Vector2(72, 51), Color("312e2a"))
	var k := lerpf(0.20, 1.0, sqrt(p)) if step == 0 else 1.0
	if Settings.low_motion:
		k = 1.0
	_ellipse(Vector2.ZERO, Vector2(66, 48) * k, Color("e48e36"))
	_ellipse(Vector2(-1, -2), Vector2(63, 45) * k, Color("ffce72"))
	for i in 18:
		draw_circle(Vector2.from_angle(2.4 * i) * Vector2(55, 40) * k * sqrt(i / 18.0), 1.6, Color("c87930"))
	if step >= 1:
		var spread := minf(1, 0.45 + p) if step == 1 else 1.0
		_ellipse(Vector2(-5, -6), Vector2(37, 27) * spread, Color("fffbdc"))
		_ellipse(Vector2(-10, -8), Vector2(24, 17) * spread, Color("ffac19"))
		draw_circle(Vector2(-14, -13), 3, Color("fff0b0"))
	if step >= 3:
		var spicy: bool = job.order.get("刷酱", []).has("香辣酱")
		for i in 4:
			var y := -15 + 9 * i
			draw_line(Vector2(-48 + i * 3, y), Vector2(39 - i * 2, y - 10), RED if spicy else Color("874020"), 4.0)
			draw_circle(Vector2(-13 + i * 11, y - 4), 3.6, Color("709937"))
		if p > 0:
			for side in [-1, 1]:
				var flap := PackedVector2Array([Vector2(side * 54, -22), Vector2(side * 16, 42), Vector2(side * (58 - 45 * p), 12)])
				draw_colored_polygon(flap, Color("ef9c42"))
			if p > 0.45:
				var shift := 64.0 - (p - 0.45) * 96
				draw_colored_polygon(PackedVector2Array([Vector2(-42, shift), Vector2(42, shift), Vector2(25, 66), Vector2(-25, 66)]), Color("fff1cb"))
				draw_line(Vector2(-32, shift + 7), Vector2(32, shift + 7), RED, 3)
