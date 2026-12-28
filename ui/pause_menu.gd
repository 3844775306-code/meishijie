extends Control
## 房主暂停会同步到客机。客机打开本地菜单时，营业照常进行。
const MENU_SCENE := "res://scenes/main_menu.tscn"
const SettingsPanel := preload("res://ui/settings_panel.gd")

var _card := PanelContainer.new()
var _grid := GridContainer.new()
var _in_game_paused := false
var _settings: Control
var _previous: Control
var _resume: Button
var _setting_button: Button
var _verify := PanelContainer.new()
var _cancel: Button
var _confirm: Button
var _message: Label
var _foot: Label
var _tip: Label


func _ready() -> void:
	add_to_group(&"focus_scope")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	var dim := ColorRect.new()
	dim.color = Color(0.09, 0.06, 0.04, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := _panel(_card)
	_caption(box, "歇一会儿" if not Net.is_client() else "我的菜单", 24, UIStyle.INK)
	_tip = _caption(box, "", 15, UIStyle.DIM)
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 9)
	box.add_child(_grid)
	_resume = _button(_grid, "继续营业", close, true)
	_setting_button = _button(_grid, "设置", _open_settings)
	var game = _game()
	if not Net.is_client():
		if RunMode.is_career():
			_button(_grid, "商店" if GameState.preparing else "商店 · 加价 20%", _open_shop).name = "Shop"
		var old_save: bool = game != null and not game.morning.get("snap", {}).is_empty()
		_button(_grid, "回到旧档续玩起点" if old_save else "重开这一天", _restart_day)
		_button(_grid, "提前打烊…", confirm_close).name = "CloseEarly"
	_button(_grid, "离开房间" if Net.is_client() else "收摊回主菜单", _to_menu)
	_foot = _caption(box, "", 14, UIStyle.DIM)
	var check := _panel(_verify)
	_caption(check, "今天就打烊吗？", 24, UIStyle.INK)
	_message = _caption(check, "", 17, UIStyle.INK)
	_cancel = _button(check, "继续营业", close, true)
	_confirm = _button(check, "确认打烊并结账", _close_early)
	_confirm.add_theme_color_override("font_color", UIStyle.DANGER)
	_verify.hide()
	ScreenFit.changed.connect(_layout)
	ScreenFit.input_changed.connect(_set_tip)
	_layout()


func _panel(node: PanelContainer) -> VBoxContainer:
	var paper := UIStyle.card(UIStyle.CARD, 22, UIStyle.CARD_EDGE, 2, 20)
	paper.shadow_size = 20
	paper.shadow_color = UIStyle.SHADOW
	node.add_theme_stylebox_override("panel", paper)
	add_child(node)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	node.add_child(box)
	return box


func _caption(parent: Node, caption: String, size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = caption
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _button(box: Container, caption: String, cb: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if primary:
		UIStyle.paint_button(b, UIStyle.GOLD, UIStyle.ON_GOLD, 18)
	else:
		UIStyle.paint_button_ghost(b, 17)
	b.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	b.pressed.connect(func():
		Sfx.play(&"ui", -10, 1.05)
		cb.call())
	box.add_child(b)
	return b


func _set_tip() -> void:
	_tip.text = "房间仍在营业，时间继续走" if Net.is_client() else ("厨房和搭档都已暂停" if Net.is_host() else "锅里的火候和等待时间已暂停")
	_foot.text = "重开会恢复当天起点的钱和库存" if ScreenFit.touch else "Esc 继续  ·  K 小吃  ·  B 商店"
	if Net.is_client():
		_foot.text = "音量与显示设置只影响本机"


func _layout() -> void:
	_set_tip()
	var area := ScreenFit.safe.size / ScreenFit.unit
	_grid.columns = 2 if area.y < 565 and area.x >= 500 and _grid.get_child_count() > 4 else 1
	var width := minf(area.x - 20, 576 if _grid.columns == 2 else 420)
	for panel in [_card, _verify]:
		panel.reset_size()
		var needed: Vector2 = panel.get_combined_minimum_size()
		ScreenFit.center(panel, Vector2(maxf(width, needed.x), needed.y), ScreenFit.unit)


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if _grid.has_node("Shop"):
		_grid.get_node("Shop").text = "商店" if GameState.preparing else "商店 · 加价 20%"
	if _grid.has_node("CloseEarly"):
		_grid.get_node("CloseEarly").disabled = GameState.preparing
	if visible:
		return
	ScreenFit.release_inputs.emit()
	_previous = get_viewport().gui_get_focus_owner()
	_verify.hide()
	_card.show()
	show()
	_in_game_paused = not Net.is_client() and not get_tree().paused
	if _in_game_paused:
		get_tree().paused = true
	_layout()
	_resume.grab_focus()


func close() -> void:
	hide()
	if _in_game_paused:
		get_tree().paused = false
		_in_game_paused = false
	if is_instance_valid(_settings):
		_settings.queue_free()
	_settings = null
	_verify.hide()
	_card.show()
	if is_instance_valid(_previous) and _previous.is_visible_in_tree():
		_previous.grab_focus()
	_previous = null


func _input(event: InputEvent) -> void:
	if get_tree().has_group(&"kitchen_book"):
		return
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if is_instance_valid(_settings):
			_settings.dismiss()
		else:
			close()
	elif event is InputEventKey and event.keycode in [KEY_T, KEY_B, KEY_C, KEY_K, KEY_H, KEY_E, KEY_F, KEY_G]:
		get_viewport().set_input_as_handled()


func _open_settings() -> void:
	if is_instance_valid(_settings):
		return
	_card.hide()
	_settings = SettingsPanel.new()
	_settings.name = "SettingsPanel"
	add_child(_settings)
	_settings.closed.connect(func():
		_settings = null
		_card.show()
		_layout()
		_setting_button.grab_focus())


func confirm_close() -> void:
	if GameState.preparing:
		return
	var game = _game()
	if Net.is_client() or not game or not game.running or _verify.visible or is_instance_valid(_settings):
		return
	open()
	_card.hide()
	_message.text = "还剩 %d 秒 · %d 位顾客在等餐\n结账后不能回到今天，租金照收。" % [ceili(game.time_left), game.orders.customers.size()]
	_verify.show()
	_layout()
	_cancel.grab_focus()


func _close_early() -> void:
	if not visible or not _verify.visible or Net.is_client():
		return
	close()
	_game().close_early()


func _restart_day() -> void:
	var game = _game()
	if game and game.restart_shift():
		_in_game_paused = false
		hide()


func _open_shop() -> void:
	close()
	var m := _game()
	if m:
		m.open_shop_live()


func _game() -> Node:
	var n: Node = self
	while n != null:
		if n.has_method("open_shop_live"):
			return n
		n = n.get_parent()
	return null


func _to_menu() -> void:
	close()
	if not Net.is_client():
		SaveManager.save_game()
	Net.leave_room()
	get_tree().change_scene_to_file(MENU_SCENE)
