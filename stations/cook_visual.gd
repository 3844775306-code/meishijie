extends Node2D
## 只读厨房现场。进度和火候以工位为准，恢复现场时不重放入锅、出锅动画。
# tools/bake_cook.cjs 将同一机位下的模型烘成帧图。顺序对应 poses，每格 112px。
const MOTION := preload("res://assets/textures/cook_motion.png")
const CELL := 112
const FRAMES := 12
enum Pose { CUT, BASKET, COVER, TOSS, GRILL, EGG, TOAST, RICE, SODA, CREAM, FLOUR, BUN, RINSE }
const DANGER := Color("9d342f")
const GREEN := Color("276242")
var st
var _oil := false
var _board := false
var _tray := false
var _covered := false
var _lid_left := 0.0
const LID_DURATION := 0.28
var _lift := [0.0, 0.0]
var _last := [-1, -1]
var _draw_in := 0.0
var _frame := -1
var _idle := false


func setup(station) -> void:
	st = station
	name = "CookVisual"
	z_index = 3
	_oil = st.name in [&"Fryer", &"Fryer2"]
	_board = st.name == &"CuttingBoard"
	_tray = st.name in [&"Tray", &"Tray2", &"Tray3", &"RiceCooker"]
	Settings.changed.connect(reset)
	reset()


func _warm() -> bool:
	return _tray and GameState.level_of(st.name) >= 3 and (st.tray_item != null or st.state == 2)


func reset() -> void:
	_covered = _warm()
	_lid_left = 0.0
	_lift = [0.0, 0.0]
	_last = [int(st.state), _right_state()]
	_frame = -1
	_idle = false
	_draw_in = 0
	queue_redraw()


func _right_state() -> int:
	if not st.extra.lane:
		return 0
	return (3 if st.extra.burnt else 2) if st.extra.done else 1


func danger(index: int) -> float:
	if st.extra.protected(st) or st.offline():
		return -1.0
	var recipe: Recipe = st.active if index == 0 else st.extra.lane
	var limit := GameState.burn_window(st.name, recipe)
	if limit <= 0:
		return -1.0
	if (index == 0 and st.state != 2) or (index == 1 and _right_state() != 2):
		return -1.0
	var burn: float = st.burn_accum if index == 0 else st.extra.burn
	return maxf(0, limit - burn) if burn >= limit * 0.7 else -1.0


func warning() -> String:
	var first := danger(0)
	var second := danger(1)
	if first < 0 and second < 0:
		return ""
	var right := first < 0 or (second >= 0 and second < first)
	var title := String(st.label_text)
	if _oil and GameState.level_of(st.name) >= 2:
		title = "右篮" if right else "左篮"
	var recipe: Recipe = st.extra.lane if right else st.active
	return "▲ %s%s %ds" % [title, recipe.output_item.display_name, ceili(second if right else first)]


func replaces_icon() -> bool:
	return (_oil and st.state > 0) or (_board and st.state == 1 and st.active and st.active.inputs.has(&"potato"))


## 与原图共用台面坐标。切板自带静止刀具，加工时整块换成带活动刀刃的模型。
func sync() -> void:
	if _board:
		st.visual.visible = not replaces_icon() or st.offline()
	_idle = false
	_draw_in = 0.0
	queue_redraw()


func frame_at(phase: float) -> int:
	if Settings.low_motion:
		return 1
	return roundi(clampf(phase, 0, 1) * (FRAMES - 1))


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if st.state == 0 and not st.washing and not _tray and _idle:
		return
	_draw_in -= delta
	if _draw_in > 0:
		return
	_draw_in = 0.10 if Settings.low_motion else 1.0 / 30.0
	var states := [st.state, _right_state()]
	var lifting := false
	if _tray:
		var warm := _warm()
		if warm and not _covered and not Settings.low_motion:
			_lid_left = LID_DURATION
		_covered = warm
		if _lid_left > 0.0:
			_lid_left = maxf(0, _lid_left - _draw_in) if warm else 0.0
			lifting = true
	for lane in 2:
		if states[lane] == 2 and _last[lane] == 1 and not Settings.low_motion:
			_lift[lane] = 0.24
		elif states[lane] != 2:
			_lift[lane] = 0.0
		if _lift[lane] > 0:
			_lift[lane] = maxf(0, float(_lift[lane]) - _draw_in)
			lifting = true
	_last = states
	_idle = st.state == 0 and not st.washing
	var key := hash([states, ceili(danger(0)), ceili(danger(1)), int(st.progress * 120),
		int(st.extra.progress * 120), int(st._wash_t * 30), GameState.level_of(st.name), st.tray_item, st.offline()])
	if lifting or key != _frame:
		if _board:
			st.visual.visible = not replaces_icon() or st.offline()
		_frame = key
		queue_redraw()


func _pose(row: int, phase: float, center: Vector2, side := 64.0) -> void:
	var src := Rect2(frame_at(phase) * CELL, row * CELL, CELL, CELL)
	draw_texture_rect_region(MOTION, Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side), src)


func _draw() -> void:
	if not st or st.offline():
		return
	var level := GameState.level_of(st.name)
	if _oil and st.state > 0:
		_pan(0, -14.0 if level >= 2 else 0.0, st.state, st.progress)
		if level >= 2:
			_pan(1, 14.0, _right_state(), st.extra.progress)
	elif st.washing:
		_pose(Pose.RINSE, fposmod(st._wash_t * 2.0, 1.0), Vector2(-2, -30))
	elif st.state == 1 and st.active:
		_cooking(st.progress)
	elif _warm():
		var remaining := _lid_left / LID_DURATION
		var height := -23.0 if st.state == 2 else -11.0
		_pose(Pose.COVER, 1 - remaining, Vector2(-2, height - 11 * remaining * remaining), 52)
	if not _oil and danger(0) >= 0:
		_badge(0, str(ceili(danger(0))), DANGER)


func _cooking(p: float) -> void:
	# 运动只随工序进度推进，离开需照看的工位就停在原帧。
	match st.name:
		&"CuttingBoard":
			if replaces_icon():
				var phase := p / 0.53 if p < 0.53 else (p - 0.53) / 0.47
				_pose(Pose.CUT, phase, Vector2(0, -14), 68)
		&"Wok":
			_pose(Pose.TOSS, fposmod(p * 3, 1.0), Vector2(-3, -27))
		&"Grill":
			# 肉饼在中段翻面，前后留出两面贴锅煎制的时间。
			if st.active.inputs.has(&"egg"):
				_pose(Pose.EGG, p, Vector2(-3, -31), 56)
			else:
				_pose(Pose.GRILL, (p - 0.33) * 3, Vector2(-3, -31), 56)
		&"Toaster":
			_pose(Pose.TOAST, p, Vector2(0, -29), 60)
		&"RiceCooker":
			_pose(Pose.RICE, fposmod(p * 4, 1.0), Vector2(-4, -25))
		&"DrinkMachine":
			_pose(Pose.SODA, p, Vector2(-7, -7), 70)
		&"IceCreamMachine":
			_pose(Pose.CREAM, p, Vector2(-7, -13), 60)
		&"FlourStation":
			_pose(Pose.FLOUR, fposmod(p * 2, 1.0), Vector2(9, -33), 52)
		&"Assemble":
			if st.active.inputs.has(&"bun"):
				_pose(Pose.BUN, p, Vector2(7, -22), 74)
			else:
				_pose(Pose.RICE, p, Vector2(7, -20), 72)


func _pan(index: int, x: float, state: int, progress: float) -> void:
	if state == 0:
		return
	var raised := 1.0 - float(_lift[index]) / 0.24 if state >= 2 else 0.0
	var center := Vector2(x, -17 - 7 * raised)
	var recipe: Recipe = st.active if index == 0 else st.extra.lane
	if not recipe:
		return
	var food: ItemDef = StationLibrary.find_item(&"burnt") if state == 3 else recipe.output_item
	_pose(Pose.BASKET, raised if state >= 2 else fposmod(progress * 4, 1.0), center, 44 if x != 0 else 56)
	if food and food.icon:
		var side := 20.0 if x != 0 else 24.0
		var tint := Color("ffdb9b") if state == 1 else Color.WHITE
		draw_texture_rect(food.icon, Rect2(center - Vector2(side / 2, side / 2 + 5), Vector2.ONE * side), false, tint)
	if state == 1 and x != 0:
		# 缩小原工位进度条，保留两端圆角。
		draw_set_transform(Vector2(x - 11, -6), 0, Vector2(0.4, 0.4))
		draw_style_box(st.bar.get_theme_stylebox("background"), Rect2(0, 0, 55, 12))
		if progress > 0:
			draw_style_box(st.bar.get_theme_stylebox("fill"), Rect2(0, 0, 55 * progress, 12))
		draw_set_transform(Vector2.ZERO)
	elif state == 2:
		if st.extra.protected(st):
			_pose(Pose.COVER, raised, center + Vector2(0, -5), 39 if x != 0 else 50)
		var amount := danger(index)
		_badge(x, str(ceili(amount)) if amount >= 0 else "✔", DANGER if amount >= 0 else GREEN)


func _badge(x: float, text: String, color: Color) -> void:
	var a := Vector2(x, -35 if color == DANGER else -12)
	draw_style_box(UIStyle.card(color, 8, Color("fff0b7"), 1), Rect2(a - Vector2(8, 8), Vector2(16, 16)))
	draw_string(ThemeDB.fallback_font, a + Vector2(-8, 4), text, HORIZONTAL_ALIGNMENT_CENTER, 16, 11, Color.WHITE)
