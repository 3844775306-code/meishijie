extends Control
const Art := preload("res://ui/journey_style.gd")
## 与厨房分开的纸票和营业台。所有坐标以可见像素或更大的桌面设计单位表示。
const TicketView := preload("res://ui/ticket_view.gd")
const Target := preload("res://ui/hud_target.gd")
var main
var hud
var receipt := preload("res://ui/receipt.gd").new()
var book: Control
var recipes := Target.new()
var step := Target.new()
var updates := Label.new()
var alerts := Label.new()
var _frame := Control.new()
var _actions := HBoxContainer.new()
var _assets: Panel
var _clock: Panel
var _top: TextureRect
var _helper: Button
var _refresh_in := 0.0


func setup(game) -> void:
	name = "ServiceDesk"
	main = game
	hud = main.hud
	mouse_filter = MOUSE_FILTER_IGNORE
	_btn(recipes, "Recipes")
	Art.skin(recipes,Art.HONEY)
	recipes.icon = Art.mark(Art.BOOK)
	recipes.expand_icon = true
	recipes.add_theme_constant_override("icon_max_width",30)
	recipes.text = "菜谱"
	recipes.pressed.connect(_open_book)
	_btn(step, "Lesson")
	step.pressed.connect(func(): hud.quests.toggle_steps())
	step.hide()
	for pair in [[updates, "Event"], [alerts, "Hot"]]:
		var l: Label = pair[0]
		l.name = pair[1]
		l.mouse_filter = MOUSE_FILTER_IGNORE
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.clip_text = true
		add_child(l)
	_mount_bar()
	for obsolete in [hud.prompt_box, hud.forecast, hud.toast_label]:
		obsolete.hide()
	add_child(receipt)
	receipt.setup(game)
	ScreenFit.changed.connect(layout)
	ScreenFit.input_changed.connect(_captions)
	layout()
	refresh()


func _btn(b: Button, node_name: String) -> void:
	b.name = node_name
	b.clip_text = true
	b.focus_mode = FOCUS_ALL
	b.mouse_filter = MOUSE_FILTER_STOP
	Art.skin(b,Art.HONEY)
	for state in ["normal", "pressed", "hover", "disabled"]:
		var style := b.get_theme_stylebox(state)
		style.content_margin_top = 0
		style.content_margin_bottom = 0
		style.content_margin_left = 2
		style.content_margin_right = 2
	b.add_theme_constant_override("line_spacing", -3)
	b.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	add_child(b)


func _pill_tone(l: Label) -> void:
	var sb := Art.tile(Art.PAPER)
	sb.set_content_margin_all(0)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	l.add_theme_stylebox_override("normal", sb)


# 同一个安全区内，资产靠左、时间居中、操作靠右。尺寸用营业界面的逻辑单位。
func _mount_bar() -> void:
	_frame.name = "ServiceArea"
	_frame.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_frame)
	_top = hud.get_node("Root/TopBar")
	_top.texture = null
	_assets = _top.get_node("PillLeft")
	_clock = _top.get_node("PillMid")
	for node in [_top, hud.hand_card, hud.special_panel, updates, alerts, step]:
		node.reparent(_frame, false)
	for node in [hud.money_label, recipes, hud.rating_label]:
		node.reparent(_assets, false)
	for node in [hud.time_bar, hud.time_label, hud.bill_label]:
		node.reparent(_clock, false)
	_actions.mouse_filter = MOUSE_FILTER_IGNORE
	_frame.add_child(_actions)
	_actions.add_theme_constant_override("separation", 6)
	_prepare_action(main.snack_panel.launcher)
	for b in [hud.guide_btn, hud.btn_shop, hud.btn_close]:
		_add_action(b)
	for label in [hud.money_label, hud.rating_label, hud.time_label, hud.bill_label, hud.special_label]:
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill_tone(updates)
	updates.add_theme_color_override("font_color", UIStyle.INK)
	_pill_tone(alerts)
	alerts.add_theme_stylebox_override("normal",Art.tile(Art.JADE))
	alerts.add_theme_color_override("font_color",Art.CREAM)


func _add_action(b: Button) -> void:
	# 小吃和商店会按经营状态显隐，保留槽位，避免暂停按钮跟着跳。
	var slot := Control.new()
	slot.mouse_filter = MOUSE_FILTER_IGNORE
	_actions.add_child(slot)
	_prepare_action(b)
	b.reparent(slot, false)
	b.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _prepare_action(b: Button) -> void:
	b.reparent(_frame, false)
	b.set_script(Target)
	Art.skin(b,Art.RED if b==hud.btn_shop else Art.HONEY)
	b.clip_text = true
	b.focus_mode = FOCUS_ALL
	b.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	# 九宫格圆角默认也会算进内边距，大号字时会把按钮撑出槽位。
	for state in ["normal", "hover", "pressed", "disabled"]:
		b.get_theme_stylebox(state).set_content_margin_all(4)
	b.custom_minimum_size = Vector2.ZERO


func _box(node: Control, rect: Rect2, anchor := PRESET_TOP_LEFT, fs := 0) -> void:
	node.set_anchors_preset(anchor, true)
	if fs > 0:
		node.add_theme_font_size_override("font_size", fs)
	node.size = rect.size
	node.position = rect.position


func _target(b: Button, tap: float, top := 0.0) -> void:
	b.hit_height = tap
	b.hit_top = top


func layout() -> void:
	size = ScreenFit.local_safe().size
	var zoom := ScreenFit.hud_zoom()
	_frame.scale = Vector2.ONE * zoom
	_frame.size = size / zoom
	var w := _frame.size.x
	var wrap := w < 900
	var margin := 6.0 if wrap else 22.0
	var tap := ceilf(44 / zoom)
	var helper := hud.get_node_or_null("Root/Together") as Button
	if helper:
		_helper = helper
		_prepare_action(helper)
	var mid := w * 0.49 if wrap else minf(356, w * 0.30)
	var mid_x := w - mid - margin if wrap else (w - mid) * 0.5
	var left := minf(412, mid_x - margin - 6)
	var small_font := clampi(ceili(10 / zoom), 14, 31)
	var body_font := maxi(small_font, ScreenFit.font(15))
	var assets_h := 52.0
	_top.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_top.offset_bottom = 120
	_box(_assets, Rect2(margin, 8, left, assets_h))
	var fs := mini(body_font, clampi(int(left / 15), 12, 26))
	var money_w := left * 0.32
	var recipe_w := maxf(tap, left * 0.33)
	var inset := minf(18, left * 0.045)
	_box(hud.money_label, Rect2(inset, 0, money_w - inset, assets_h), PRESET_TOP_LEFT, clampi(int(left / 14), 14, 28))
	recipes.icon = Art.mark(Art.BOOK) if recipe_w>=fs*2+52 else null
	_box(recipes, Rect2(money_w, 4, recipe_w, assets_h-8), PRESET_TOP_LEFT, fs)
	_target(recipes, tap, 12 if tap > assets_h-8 else 0)
	_box(hud.rating_label, Rect2(money_w + recipe_w + 4, 0, left - money_w - recipe_w - 8, assets_h), PRESET_TOP_LEFT, fs)
	_box(_clock, Rect2(mid_x, 6, mid, 78), PRESET_CENTER_TOP)
	_box(hud.time_bar, Rect2(16, 12, mid - 32, 10))
	_box(hud.time_label, Rect2(5, 22, mid - 10, 28), PRESET_CENTER_TOP, mini(body_font, 21))
	_box(hud.bill_label, Rect2(5, 49, mid - 10, 24), PRESET_CENTER_TOP, clampi(small_font - 1, 13, 18))

	# 手持物品与三个主按钮一行。小吃、联机分工单独放在下一行。
	var right := w - margin
	var room := w - 2 * margin if wrap else right - mid_x - mid - 8
	var bw := maxf(tap, minf(84, floorf((room - 128) / 3)))
	var bar_w := bw * 3 + 12
	var row_y := 90.0 if wrap else 8.0
	var button_h := maxf(44, body_font + 13)
	for slot in _actions.get_children():
		slot.custom_minimum_size = Vector2(bw, button_h)
		var b: Button = slot.get_child(0)
		b.add_theme_font_size_override("font_size", mini(body_font, int(bw / 3)))
		_target(b, tap, row_y if not wrap and tap > button_h else 0)
	_box(_actions, Rect2(right - bar_w, row_y, bar_w, button_h), PRESET_TOP_RIGHT)
	var hand_w := minf(176, room - bar_w - 6)
	_box(hud.hand_card, Rect2(right - bar_w - hand_w - 6, row_y + 4, hand_w, 36), PRESET_TOP_RIGHT)
	hud.hand_label.size.x = hand_w - 40
	hud.hand_label.add_theme_font_size_override("font_size", mini(small_font, int((hand_w - 40) / 4)))
	var start := maxf(68, tap + 6) if not wrap else row_y + maxf(tap, button_h) + 6
	var side_w := maxf(tap, minf(150, 6 * body_font + 14))
	var side_x := right - side_w
	var snack: Button = main.snack_panel.launcher
	var side_y := start
	_box(snack, Rect2(side_x, side_y, side_w, button_h), PRESET_TOP_RIGHT, body_font)
	_target(snack, tap)
	if _helper:
		_box(_helper, Rect2(side_x - side_w - 6, side_y, side_w, button_h), PRESET_TOP_RIGHT, body_font)
		_target(_helper, tap)
	var notes_y := side_y + maxf(tap, button_h) + 6
	_box(alerts, Rect2(right - 220, notes_y, 220, 36), PRESET_TOP_RIGHT, mini(body_font, 21))
	if main.handover_button:
		var take: Button = main.handover_button
		if take.get_parent() != _frame:
			_prepare_action(take)
		var take_y := notes_y + 42 if not wrap else notes_y + 44 + 36 + maxf(tap, 44) + 6
		_box(take, Rect2(right - 186, take_y, 186, button_h), PRESET_TOP_RIGHT, mini(body_font, 18))
		_target(take, tap)

	# 只给当天事件、临时反馈和任务提示留位。
	var msg_w := minf(500, w - 2 * (margin + left + 8))
	var msg_y := 92.0
	if wrap:
		msg_y = notes_y + 44
		msg_w = w - 12
	var msg_x := (w - msg_w) / 2
	var msg_fs := mini(body_font, 20)
	_box(hud.special_panel, Rect2(msg_x, msg_y, msg_w, 32), PRESET_CENTER_TOP)
	_box(hud.special_label, Rect2(6, 0, msg_w - 12, 32), PRESET_CENTER_TOP, msg_fs)
	_box(updates, Rect2(msg_x, msg_y, msg_w, 32), PRESET_CENTER_TOP, msg_fs)
	_box(step, Rect2(msg_x, msg_y, msg_w, 44), PRESET_CENTER_TOP, msg_fs)
	_target(step, tap)
	hud.fit_readings()
	receipt.layout()
	_captions()
	_refresh_in = 0


func _captions() -> void:
	hud.btn_close.text = "菜单" if Net.is_client() else "暂停"
	hud.btn_shop.text = "开张" if GameState.preparing else "商店"
	hud.guide_btn.text = "指南"
	hud.btn_shop.tooltip_text = "开始营业 · R" if GameState.preparing else "营业中进货加价 20% · B"
	recipes.tooltip_text = "查看菜谱与制作步骤"
	hud.btn_close.tooltip_text = "暂停 · Esc" if not Net.is_client() else "菜单"


func _input(event: InputEvent) -> void:
	if is_instance_valid(book) or hud.tutorial.visible or (main.pause_menu and main.pause_menu.visible):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Q and (main.running or Net.is_client()):
		if receipt.visible:
			receipt.close()
		else:
			receipt.open()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_refresh_in -= delta
	if _refresh_in <= 0:
		_refresh_in = 0.12
		refresh()


func refresh() -> void:
	updates.text = "" if hud.special_panel.visible else hud.forecast.text
	if hud.toast_label.modulate.a > 0.1 and not hud.toast_label.text.is_empty():
		updates.text = hud.toast_label.text.replace("\n", " · ")
	updates.tooltip_text = updates.text
	var together = hud.get_node_or_null("CoopPanel")
	if together and not together.notice.is_empty():
		updates.text = together.notice
	updates.visible = not updates.text.is_empty()
	var notices := PackedStringArray()
	var ready := TicketView.ready_lines(main)
	for id in ready:
		var item := StationLibrary.find_item(id)
		if item:
			notices.append(String(ready[id]) + item.display_name + "可取")
	alerts.text = " · ".join(notices.slice(0, 2 if alerts.size.x > 180 else 1))
	alerts.visible = not alerts.text.is_empty()
	step.visible = ScreenFit.compact and hud.quests.is_active() and not hud.tutorial.visible
	if step.visible:
		updates.hide()
		step.text = hud.quests.short_step()
	var y: float = hud.special_panel.position.y + (36 if hud.special_panel.visible else 0)
	updates.position.y = y
	step.position.y = y


func _open_book() -> void:
	if is_instance_valid(book):
		return
	receipt.close()
	ScreenFit.release_inputs.emit()
	var freeze := not Net.is_online() and not get_tree().paused
	if freeze:
		get_tree().paused = true
	var layer := CanvasLayer.new()
	layer.layer = 110
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	book = preload("res://ui/recipe_book.gd").new()
	book.name = "RecipeBook"
	book.add_to_group(&"kitchen_book")
	book.closed.connect(func():
		book.remove_from_group(&"kitchen_book")
		book = null
		layer.queue_free()
		if freeze:
			get_tree().paused = false
		if recipes.is_visible_in_tree():
			recipes.grab_focus()
	)
	layer.add_child(book)
