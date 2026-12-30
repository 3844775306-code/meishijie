extends ScrollContainer
## 保留原生焦点、滚轮和 ensure_control_visible。根据完整卡片行决定翻页位置。
const Ledger := preload("res://ui/ledger_style.gd")
const FOOT := 48
const DRAG := 6.0
var stops: Array[int] = [0]
var previous := Button.new()
var following := Button.new()
var counter := Label.new()
var rail := PanelContainer.new()
var overlay := Node2D.new()
var thumb := ColorRect.new()
var inset := StyleBoxEmpty.new()
var _dirty := true
var _finger := -1
var _origin := Vector2.ZERO
var _start_y := 0
var _axis := 0
var _speed := 0.0
var _stamp := 0
var _shine := 0.0
var _signature := Vector3.ZERO
var dock := Rect2()
var side_arrows := false
signal swipe(direction: int)


func dock_at(host: Control, rect: Rect2) -> void:
	dock = rect
	var target: Node = host if dock.has_area() else overlay
	if rail.get_parent() != target:
		rail.reparent(target, false)
	_dirty = true


func _ready() -> void:
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	vertical_scroll_mode = SCROLL_MODE_SHOW_NEVER
	scroll_deadzone = 5
	follow_focus = true
	add_theme_stylebox_override("panel", inset)
	# 非布局子节点，导航条不参与正文测量，也不随内容移动。
	overlay.z_index = 2
	add_child(overlay, false, Node.INTERNAL_MODE_BACK)
	overlay.add_child(rail)
	rail.name = "PageNav"
	rail.hide()
	rail.mouse_filter = MOUSE_FILTER_STOP
	var base := Ledger.Art.tile(Ledger.Art.JADE)
	base.set_content_margin_all(1)
	rail.add_theme_stylebox_override("panel",base)
	var row := HBoxContainer.new()
	rail.add_child(row)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	row.add_child(previous)
	row.add_child(counter)
	row.add_child(following)
	counter.custom_minimum_size.x = 64
	counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	counter.add_theme_color_override("font_color", Ledger.Art.GOLD)
	counter.add_theme_font_size_override("font_size", 15)
	for button in [previous, following]:
		Ledger.button(button)
		button.custom_minimum_size = Vector2(80, 44)
		button.add_theme_font_size_override("font_size", 15)
		button.clip_text = true
		button.pressed.connect(turn.bind(-1 if button == previous else 1))
	thumb.color = Color("d79837")
	thumb.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.add_child(thumb)
	thumb.hide()
	get_v_scroll_bar().value_changed.connect(_on_scroll)
	visibility_changed.connect(_cancel)
	sort_children.connect(_invalidate)


func _invalidate() -> void:
	_dirty = true


func _cancel() -> void:
	_finger = -1
	_axis = 0
	_speed = 0
	_dirty = true


func _on_scroll(_value: float) -> void:
	_shine = 0.75
	_sync()


func _sync() -> void:
	if not rail.visible or stops.is_empty():
		return
	var i := 0
	while i + 1 < stops.size() and scroll_vertical >= stops[i + 1] - 1:
		i += 1
	counter.text = "%d / %d" % [i + 1, stops.size()]
	previous.disabled = scroll_vertical <= 0
	following.disabled = scroll_vertical >= stops.back()


func turn(direction: int) -> void:
	_speed = 0
	if swipe.has_connections() and (not rail.visible or stops.size() == 1):
		swipe.emit(direction)
		return
	var at := scroll_vertical
	for k in stops.size():
		var y: int = stops[k if direction > 0 else stops.size() - 1 - k]
		if (y - at) * direction > 0:
			var keep_focus := previous.has_focus() or following.has_focus()
			scroll_vertical = y
			# 切页到边界时，避免当前页的禁用按钮吞掉后续键盘导航。
			if keep_focus and previous.disabled:
				following.grab_focus()
			elif keep_focus and following.disabled:
				previous.grab_focus()
			Sfx.play(&"ui", -15)
			return


func _rows(node: Control, y: int, room: int, rows: Array[int]) -> void:
	if node is VBoxContainer or node is GridContainer:
		for part in node.get_children():
			if part is Control and part.visible:
				var start := y + roundi(part.position.y)
				if rows.is_empty() or rows.back() < start:
					rows.append(start)
				if part.size.y > room:
					_rows(part, start, room, rows)


func _measure() -> void:
	_dirty = false
	if not get_child_count() or size.x < 1 or size.y < 1:
		return
	var bar := get_v_scroll_bar()
	var external := dock.has_area()
	var need := not side_arrows and bar.max_value > size.y + 1 and (external or (size.y >= 102 and size.x >= 178))
	var margin := FOOT if need and not external else 0
	if need != rail.visible or inset.content_margin_bottom != margin:
		rail.visible = need
		inset.content_margin_bottom = margin
		queue_sort()
	if not need and not side_arrows:
		stops = [0]
		return
	var room := maxi(1, int(size.y) - margin)
	if need:
		var width := dock.size.x if external else size.x
		var wide := width >= 278
		previous.text = "‹ 上一页" if wide else "‹"
		following.text = "下一页 ›" if wide else "›"
		for b in [previous, following]:
			b.custom_minimum_size.x = clampf((width - 84) * 0.5, 44, 130)
		rail.position = dock.position if external else Vector2(0, room)
		rail.size = Vector2(width, FOOT)
		rail.set_deferred("size", Vector2(width, FOOT))
	var rows: Array[int] = []
	_rows(get_child(0), 0, room, rows)
	stops = [0]
	var end := maxi(0, ceili(bar.max_value) - room)
	var cursor := 0
	while stops.back() < end:
		var start: int = stops.back()
		var limit := start + room
		while cursor < rows.size() and rows[cursor] <= limit:
			cursor += 1
		var target := rows[cursor - 1] if cursor > 0 else start
		if cursor < rows.size() and rows[cursor] <= limit + 6 and get_child(0) is GridContainer and get_child(0).get_theme_constant("v_separation") >= 6:
			target = rows[cursor]
		# 超长文字每次保留一行上下文。最后一页对齐底边。
		if limit >= end:
			target = end
		elif target < start + room * 0.32:
			target = limit - mini(18, room / 5)
		stops.append(mini(end, target))
	_sync()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var bar := get_v_scroll_bar()
	var now := Vector3(size.x, size.y, bar.max_value)
	if now != _signature or _dirty:
		_signature = now
		_measure()
	if absf(_speed) > 1 and _finger == -1:
		var offset := roundi(_speed * delta)
		if offset == 0:
			_speed = 0
		else:
			scroll_vertical += offset
			_speed *= exp(-9.5 * delta)
	_shine = maxf(0, _shine - delta)
	thumb.visible = not rail.visible and not side_arrows and _shine > 0 and bar.max_value > bar.page and bar.page > 1
	if thumb.visible:
		var room := size.y - inset.content_margin_bottom
		var length := minf(room, maxf(22, room * bar.page / bar.max_value))
		thumb.size = Vector2(4, length)
		thumb.position = Vector2(size.x - 5, (room - length) * bar.value / (bar.max_value - bar.page))
		thumb.modulate.a = minf(1.0, _shine * 4.0)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		var focus := get_viewport().gui_get_focus_owner()
		if focus and is_ancestor_of(focus):
			turn(1 if event.keycode == KEY_PAGEDOWN else -1)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION and _axis:
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	var local := make_canvas_position_local(event.position)
	var now := Time.get_ticks_msec()
	if event is InputEventScreenTouch and event.pressed:
		if _finger >= 0 or event.canceled or not Rect2(Vector2.ZERO, size).has_point(local):
			return
		if rail.visible and not dock.has_area() and local.y >= rail.position.y:
			return
		if get_v_scroll_bar().max_value <= size.y and not swipe.has_connections():
			return
		var hover := get_viewport().gui_get_hovered_control()
		if hover and Rect2(Vector2.ZERO, hover.size).has_point(hover.make_canvas_position_local(event.position)):
			if hover is Slider or hover is LineEdit or (hover != self and not is_ancestor_of(hover)):
				return
		for control in find_children("*", "Slider", true, false):
			if control.is_visible_in_tree() and Rect2(Vector2.ZERO, control.size).has_point(control.make_canvas_position_local(event.position)):
				return
		_finger = event.index
		_origin = local
		_start_y = scroll_vertical
		_axis = 0
		_speed = 0
		_stamp = now
		return
	if _finger < 0 or event.index != _finger:
		return
	var diff := local - _origin
	if event is InputEventScreenDrag:
		if _axis == 0 and diff.length() >= DRAG:
			_axis = 1 if absf(diff.x) > absf(diff.y) * 1.15 else 2
			propagate_notification(NOTIFICATION_SCROLL_BEGIN)
		if _axis == 2:
			var old := scroll_vertical
			scroll_vertical = roundi(_start_y - diff.y)
			var dt := maxi(8, now - _stamp)
			_speed = lerpf(_speed, clampf((scroll_vertical - old) * 1000.0 / dt, -1800, 1800), 0.55)
			_stamp = now
		if _axis:
			get_viewport().set_input_as_handled()
		return
	_finger = -1
	if now - _stamp > 95 or event.canceled or Settings.low_motion:
		_speed = 0
	if _axis:
		propagate_notification(NOTIFICATION_SCROLL_END)
		if not event.canceled and _axis == 1 and absf(diff.x) >= clampf(size.x * 0.10, 30, 68):
			turn(-1 if diff.x > 0 else 1)
	_axis = 0
