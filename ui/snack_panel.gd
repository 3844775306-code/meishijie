extends Panel
## 客人和时钟始终可见。方向键换菜，数字键选料，空格推进工序。
var main
var line
var launcher: Button
var selected := ""
var seen := -1
var choices: Array = []
var measure: ProgressBar
var timer: Label
var action_buttons: Array[Button] = []
var last_counts := ""
var refresh := 0.0
var batch := 1


const TicketView := preload("res://ui/ticket_view.gd")
const ART := preload("res://core/snack_art.gd")
var filter := 0
var _list: Array[String] = []
var _filters: Array[Button] = []
var _preview
const SnackPages := preload("res://ui/paged_scroll.gd")
var _strip: SnackPages
var _scroll := 0
var _urgent := ""
var _close: Button
var _narrow := false
var _short := false
var _action_y := 0.0
var _info := Rect2()
var _tip: Label
var _first := true
var _focus_before: Control


func setup(owner_main) -> void:
	add_to_group(&"focus_scope")
	main = owner_main
	line = main.snacks
	name = "SnackPanel"
	mouse_filter = MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel",preload("res://ui/ledger_style.gd").sheet(12))
	launcher = main.hud._top_button("SnackButton", "小吃 K", Vector2(196, 66), Vector2(160, 44), toggle)
	launcher.hide()
	hide()
	ScreenFit.changed.connect(_layout)
	ScreenFit.input_changed.connect(_input_mode)
	_layout()


func _layout() -> void:
	var area := ScreenFit.local_safe()
	var room := area.size
	_narrow = room.x < 565
	_short = room.y < 535
	var w := minf(1024, room.x - 14)
	var h := minf(734 if _narrow else 548, room.y - (18 if room.y < 358 else 60))
	size = Vector2(maxf(296, w), maxf(278, h))
	position = area.position + Vector2((room.x - size.x) * 0.5, room.y - size.y - 7)
	if visible:
		_build()


func _input_mode() -> void:
	refresh = 0
	if visible:
		_build()


func _process(delta: float) -> void:
	if not main:
		return
	refresh -= delta
	if refresh <= 0 or seen != line.change:
		refresh = 0.22
		var counts := ""
		var waiting := 0
		var done := 0
		choices.clear()
		_urgent = ""
		for id in line.FOOD:
			if not GameState.day_open(StringName(id)):
				continue
			choices.append(id)
			var n: int = line.requests(main, id).size()
			var work: Dictionary = line.for_dish(id)
			if work and line.window(work) and not work.auto and _urgent.is_empty():
				_urgent = id
			waiting += n
			done += line.amount(id)
			counts += str(n) + str(GameState.can_cook(StringName(id)))
		launcher.visible = not GameState.preparing and not choices.is_empty() and (main.running or Net.is_client()) and not Net.inputs_locked()
		var help := "" if ScreenFit.touch or ScreenFit.compact else " K"
		if not _urgent.is_empty():
			var step: String = line.step(line.for_dish(_urgent))[0]
			launcher.text = ("翻面!" if step == "翻面" else "快点按!") + help
			launcher.add_theme_color_override("font_color", UIStyle.DANGER)
		else:
			launcher.text = ("取餐%d" % done if done > 0 else ("小吃%d" % waiting if waiting else "小吃")) + help
			launcher.add_theme_color_override("font_color", UIStyle.INK)
		if not launcher.visible:
			hide()
		if visible and (counts != last_counts or seen != line.change):
			_build()
		last_counts = counts
		seen = line.change
	_update_timer()


func _update_timer() -> void:
	if not visible or not is_instance_valid(measure) or not measure.is_inside_tree():
		return
	var job: Dictionary = line.for_dish(selected)
	if job and job.cooking:
		var total: float = line.duration(job)
		measure.value = job.t / total * 100
		timer.text = "现在点按！" if line.window(job) else "%.1f s" % maxf(0, float(line.step(job)[1]) - job.t)


func toggle() -> void:
	if visible:
		_dismiss()
		return
	if not launcher.visible:
		return
	_focus_before = get_viewport().gui_get_focus_owner()
	ScreenFit.release_inputs.emit()
	if main.hud.has_node("CoopPanel"):
		main.hud.get_node("CoopPanel").pop.hide()
	if main.hud.desk:
		main.hud.desk.receipt.close()
	filter = 0
	show()
	if not _urgent.is_empty():
		selected = _urgent
	elif not selected in choices or not line.amount(selected) and line.for_dish(selected).is_empty():
		for id in choices:
			if line.amount(id) or not line.for_dish(id).is_empty():
				selected = id
				break
			if not line.requests(main, id).is_empty():
				selected = id
				break
	_build()
	if visible and not ScreenFit.touch:
		_close.grab_focus()


func _dismiss() -> void:
	hide()
	if is_instance_valid(_focus_before) and _focus_before.is_visible_in_tree():
		_focus_before.grab_focus()
	elif launcher.is_visible_in_tree():
		launcher.grab_focus()


func _text(text: String, x: float, y: float, w: float, h: float, px := 16, color := UIStyle.INK) -> Label:
	var t := Label.new()
	t.text = text
	t.position = Vector2(x, y)
	t.size = Vector2(maxf(1, w), maxf(1, h))
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", color)
	t.add_theme_font_size_override("font_size", px)
	t.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(t)
	return t


func _button(label: String, x: float, y: float, w: float, h: float, action: Callable, on := false, disabled := false) -> Button:
	var b := Button.new()
	b.text = label
	b.set_meta("choice", "slot%d" % get_child_count())
	b.disabled = disabled
	b.clip_text = true
	b.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	preload("res://ui/ledger_style.gd").button(b,on)
	b.add_theme_font_size_override("font_size", ScreenFit.font(15))
	for state in ["normal", "pressed", "hover", "disabled"]:
		b.get_theme_stylebox(state).set_content_margin_all(2)
	b.position = Vector2(x, y)
	b.size = Vector2(w, h)
	b.pressed.connect(action)
	add_child(b)
	return b


func _filter(f: int) -> void:
	filter = f
	_scroll = 0
	_build(true)


func _select(id: String) -> void:
	selected = id
	batch = 1
	if not _list.has(id):
		filter = 0
	_build(true)


func _order_text(order: Dictionary) -> String:
	var tags: Array[String] = []
	for k in order:
		tags.append("、".join(order[k]))
	return " · ".join(tags)


func _build(reveal := false) -> void:
	var owner_button := get_viewport().gui_get_focus_owner()
	var held := ""
	if owner_button and is_ancestor_of(owner_button):
		held = String(owner_button.get_meta("choice", owner_button.name))
	if is_instance_valid(_strip) and not reveal:
		_scroll = _strip.scroll_vertical
	for c in get_children():
		remove_child(c)
		c.queue_free()
	measure = null
	action_buttons.clear()
	_filters.clear()
	if choices.is_empty():
		hide()
		return
	var active: Array[String] = []
	var done: Array[String] = []
	for id in choices:
		if line.amount(id) > 0:
			done.append(id)
		if not line.for_dish(id).is_empty():
			active.append(id)
	if filter == 1 and selected in done and active.is_empty():
		filter = 2
	if filter == 1 and not active or filter == 2 and not done:
		filter = 0
	_list.assign([choices, active, done][filter])
	if not _list.has(selected):
		selected = _list[0]
	var info: Dictionary = line.FOOD[selected]
	var dish := StationLibrary.find_item(StringName(selected))
	var job: Dictionary = line.for_dish(selected)
	var pending: Array = line.unprepared(main, selected)
	if line.amount(selected) > 0 and not job:
		var parcel: ItemDef = line.peek(selected)
		if not parcel.serving.is_empty():
			pending = [parcel.serving]
	var first_x := 10.0 if _narrow else minf(size.x - 385, 375)
	if not _narrow:
		var symbol := TextureRect.new()
		symbol.texture = ART.icon(info.cart)
		symbol.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		symbol.position = Vector2(10, 5)
		symbol.size = Vector2(46, 46)
		symbol.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(symbol)
		_text(ShopCatalog.station_label(StringName(info.cart)), 64, 4, first_x - 72, 45, ScreenFit.font(19))
	var button_w := (size.x - 10 - first_x - 15) / 4.0
	for i in 3:
		var tag: String = ["全部", "在做%d" % active.size(), "待取%d" % done.size()][i]
		_filters.append(_button(tag, first_x + (button_w + 5) * i, 6, button_w, 44, _filter.bind(i), i == filter, i == 1 and active.is_empty() or i == 2 and done.is_empty()))
	_close = _button("收起" if ScreenFit.touch or _narrow else "收起 K", first_x + (button_w + 5) * 3, 6, button_w, 44, _dismiss)
	var strip_h := 54.0 if _short else (156.0 if _narrow else 108.0)
	_strip = SnackPages.new()
	_strip.position = Vector2(10, 56)
	_strip.size = Vector2(size.x - 20, strip_h)
	_strip.follow_focus = true
	_strip.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_strip)
	var grid := GridContainer.new()
	var rows := 1 if _short else (2 if not _narrow else 3)
	var cols := clampi(floori((size.x - 30) / 124), 2, 5)
	if _list.size() > rows * cols:
		_strip.side_arrows = true
		_strip.position.x += 48
		_strip.size.x -= 96
		cols = clampi(floori((_strip.size.x - 4) / 114), 1, 5)
		var y := _strip.position.y + (strip_h - 46) / 2
		var left := _button("‹", 10, y, 44, 46, _strip.turn.bind(-1))
		var right := _button("›", size.x - 54, y, 44, 46, _strip.turn.bind(1))
		var bar := _strip.get_v_scroll_bar()
		var sync := func(_v := 0.0):
			left.disabled = bar.value <= 0
			right.disabled = bar.value >= bar.max_value - bar.page
		bar.changed.connect(sync)
		bar.value_changed.connect(sync)
		sync.call()
	grid.columns = cols
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	_strip.add_child(grid)
	var chosen: Button
	for id in _list:
		var label: String = line.FOOD[id].name
		var count: int = line.requests(main, id).size()
		if line.amount(id):
			label += " ✓%d" % line.amount(id)
		elif not line.for_dish(id).is_empty():
			label += " · 做"
		elif count:
			label += " ×%d" % count
		var b := _button(label, 0, 0, 44, 44, _select.bind(id), id == selected)
		b.set_meta("choice", id)
		b.reparent(grid, false)
		b.custom_minimum_size = Vector2(0, 44 if _short else 48)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.icon = StationLibrary.find_item(StringName(id)).icon
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 26)
		b.add_theme_font_size_override("font_size", 14 if _short else ScreenFit.font(14))
		if id == selected:
			chosen = b
	_strip.set_deferred("scroll_vertical", _scroll)
	if chosen and (reveal or _first or _scroll == 0):
		_strip.call_deferred("ensure_control_visible", chosen)
	_first = false
	var top := _strip.position.y + strip_h + 6
	_action_y = size.y - (165.0 if _narrow else 60.0)
	_preview = preload("res://ui/snack_preview.gd").new()
	_preview.name = "Food"
	var side := minf(218, (_action_y - top - 4) * (0.48 if _narrow else 1.0))
	side = maxf(65, side)
	_preview.position = Vector2((size.x - side) * 0.5 if _narrow else 12.0, top)
	_preview.size = Vector2.ONE * side
	add_child(_preview)
	_preview.setup(line, selected)
	var left := 13.0 if _narrow else side + 24
	var first_y := top + (side + 5 if _narrow else 0.0)
	_info = Rect2(left, first_y, size.x - left - 13, _action_y - first_y - 2)
	var order: Dictionary = job.order if job else (pending[0].order if pending else {})
	var zone: int = job.zone if job else (pending[0].zone if pending else -1)
	var ticket: int = job.get("ticket", 0) if job else (pending[0].get("ticket", 0) if pending else 0)
	var route := "%s号 · %s" % [TicketView.number({"id": ticket}), TicketView.port(zone)] if zone >= 0 else "备餐"
	var fs := 15 if _short else ScreenFit.font(16)
	var dy := 25 if _short else 33
	_text("%s   %s" % [info.name, route], left, first_y, _info.size.x, dy, fs + 2, UIStyle.INK)
	var request := _order_text(order)
	if request.is_empty():
		request = " · ".join(PackedStringArray(StationLibrary.SNACKS.instructions(StringName(selected)))) if not _short else "按工序制作"
	_text(request, left, first_y + dy, _info.size.x, dy, fs, UIStyle.PRICE)
	_info.position.y += 2 * dy
	if job:
		_cooking(job)
	else:
		_idle(dish, info)
	var note := String(line.note)
	if note.is_empty():
		note = "收起后仍在加热" if ScreenFit.touch else "← → 换菜   空格操作   数字键选料   收起后仍在加热"
	_tip = _text(note, left, _action_y - 28, _info.size.x, 25, 14, UIStyle.DIM)
	_tip.visible = _action_y - _info.position.y > 79
	seen = line.change
	_update_timer()
	if not held.is_empty() and not ScreenFit.touch:
		for button in find_children("*", "Button", true, false):
			if button.get_meta("choice", "") == held and not button.disabled:
				button.grab_focus()
				return
		_close.grab_focus()


func _line(text: String, offset := 0, tone := UIStyle.INK) -> Label:
	return _text(text, _info.position.x, _info.position.y + offset, _info.size.x, 26, 15 if _short else ScreenFit.font(16), tone)


func _idle(dish: ItemDef, info: Dictionary) -> void:
	var need: Array[String] = []
	var counts := StationLibrary.counts_of(dish)
	for raw in counts:
		need.append("%s %d/%d" % [StationLibrary.find_item(raw).display_name, GameState.stock_of(raw), int(counts[raw]) * batch])
	_line("库存 / 所需   " + "　".join(need))
	if line.amount(selected) > 0:
		_action("取一份  ·  余 %d" % line.amount(selected), "collect", 0, 1)
	elif not GameState.can_cook(dish.id):
		_line("商店补齐配方和设备需 ¥%d" % GameState.missing_cost(dish.id), 26, UIStyle.DANGER)
	elif GameState.plan.paused.has(selected):
		_line("今天已停售，明天恢复", 26)
	elif line.jobs.has(info.cart):
		var other: String = line.jobs[info.cart].id
		_button("查看正在做的" + String(line.FOOD[other].name), 12, _action_y, size.x - 24, 46, _select.bind(other))
	else:
		if selected == "bao":
			var width := (size.x - 40) / (3.0 if _narrow else 5.0)
			for i in 3:
				_button("%d 份" % (i + 1), 12 + (width + 5) * i, _action_y, width, 46, func(): batch = i + 1; _build(), batch == i + 1)
			var x := 12 + (width + 5) * 3 if not _narrow else 12.0
			_button("取料开工", x, _action_y + (54 if _narrow else 0), size.x - 12 - x, 46, _send.bind("start", 0), true)
		else:
			_action("取料开工" if ScreenFit.touch else "取料开工  ·  空格", "start", 0, 1)


func _cooking(job: Dictionary) -> void:
	var part: Array = line.step(job)
	var stage := "%d/%d   %s" % [int(job.step) + 1, line.FOOD[selected].steps.size(), part[0]]
	if job.auto:
		_line("厨师操作中  ·  " + stage)
	elif part[1] is Array:
		_line("口味不对，请核对小票" if job.wait > 0 else "%s  ·  选 %d 种" % [stage, part[2]], 0, UIStyle.DANGER if job.wait > 0 else UIStyle.INK)
		for i in part[1].size():
			var done: bool = job.selected.has(part[1][i])
			_action(("" if ScreenFit.touch else "%d  " % (i + 1)) + String(part[1][i]) + (" ✓" if done else ""), "act", i, part[1].size(), done or job.wait > 0)
	elif not job.cooking:
		_line(stage)
		_action(("开始加热，绿区点按" if part.size() == 3 else String(part[0])) + ("" if ScreenFit.touch else "  ·  空格"), "act", 0, 1)
	elif part.size() == 3:
		_line(stage + "  ·  到标记处点按", 0, UIStyle.READY)
		for i in int(part[2]):
			var done: bool = job.selected.has(i)
			_action(("%d   " % (i + 1)) + ("完成" if done else String(part[0])), "act", i, part[2], done or not line.window(job))
	else:
		_line(stage)
	if job.cooking:
		measure = ProgressBar.new()
		measure.show_percentage = false
		measure.position = _info.position + Vector2(0, 31)
		measure.size = Vector2(_info.size.x - 106, 14)
		UIStyle.paint_bar(measure, UIStyle.READY if line.window(job) else UIStyle.GOLD)
		add_child(measure)
		if part.size() == 3:
			var mark := ColorRect.new()
			var start: float = measure.size.x * float(part[1]) / line.duration(job)
			mark.position = measure.position + Vector2(start, -2)
			mark.size = Vector2(measure.size.x - start, 19)
			mark.color = Color("42ba6c80")
			mark.mouse_filter = MOUSE_FILTER_IGNORE
			add_child(mark)
			var needle := ColorRect.new()
			needle.position = mark.position - Vector2(1, 2)
			needle.size = Vector2(3, 23)
			needle.color = UIStyle.INK
			needle.mouse_filter = MOUSE_FILTER_IGNORE
			add_child(needle)
		timer = _text("", _info.end.x - 101, _info.position.y + 24, 100, 26, 16, UIStyle.READY)


func _action(label: String, op: String, index: int, count: int, blocked := false) -> void:
	var cols := mini(count, 2 if _narrow else 5)
	var spacing := (size.x - 18) / cols
	var x := 12 + (index % cols) * spacing
	var y := _action_y + (index / cols) * 52
	action_buttons.append(_button(label, x, y, spacing - 6, 46, _send.bind(op, index), not blocked, blocked))


func _send(op: String, index: int) -> void:
	if Net.is_client():
		if main.has_method("send_snack"):
			main.send_snack(op, selected, index, batch)
		return
	match op:
		"start": line.start(main, selected, false, batch)
		"act": line.act(selected, index)
		"collect":
			if line.collect(selected):
				_dismiss()
	Sfx.play(&"ui", -13.0)
	if visible:
		_build()


func _input(event: InputEvent) -> void:
	if get_tree().has_group(&"kitchen_book"):
		return
	if main.hud.tutorial.visible or (main.pause_menu and main.pause_menu.visible) or (main.hud.desk and main.hud.desk.receipt.visible):
		return
	if not is_instance_valid(launcher) or not launcher.visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_K:
		toggle()
	elif not visible:
		return
	elif event.keycode == KEY_ESCAPE:
		_dismiss()
	elif event.keycode in [KEY_LEFT, KEY_RIGHT]:
		var offset := -1 if event.keycode == KEY_LEFT else 1
		if not _list.is_empty():
			_select(_list[posmod(_list.find(selected) + offset, _list.size())])
	elif event.keycode in [KEY_UP, KEY_DOWN] and selected == "bao":
		batch = clampi(batch + (1 if event.keycode == KEY_UP else -1), 1, 3)
		_build()
	elif event.keycode == KEY_ENTER and get_viewport().gui_get_focus_owner() and is_ancestor_of(get_viewport().gui_get_focus_owner()):
		return  # 交给当前选中的筛选、菜品或动作按钮。
	elif event.keycode in [KEY_ENTER, KEY_SPACE] or event.keycode in range(KEY_1, KEY_6):
		var index := 0 if event.keycode in [KEY_ENTER, KEY_SPACE] else int(event.keycode) - KEY_1
		if index < action_buttons.size() and not action_buttons[index].disabled:
			action_buttons[index].pressed.emit()
		elif action_buttons.is_empty() and selected == "bao" and line.for_dish(selected).is_empty():
			_send("start", 0)
	else:
		return
	get_viewport().set_input_as_handled()
