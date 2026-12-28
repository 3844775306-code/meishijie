extends Control
## 现场雇小工和加时共用一页。更改秒数只更新报价，不重建按钮。
signal closed
var main: Node
var live := false
var _secs := GameState.HELPER_DEFAULT
var _sheet := preload("res://ui/paper_sheet.gd").new()
var _minus: Button
var _plus: Button
var _buy: Button
var _back: Button
var _amount: Label
var _total: Label
var _detail: ScrollContainer
var _before: Control


func open() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_before = get_viewport().gui_get_focus_owner()
	ScreenFit.release_inputs.emit()
	_secs = GameState.HELPER_STEP if GameState.helper_on() else GameState.HELPER_DEFAULT
	_sheet.mount(self, Vector2(537, 418))
	var top := _sheet.row(_sheet.body)
	_sheet.line(top, "雇小工", 21, UIStyle.INK, false)
	var price := _sheet.line(top, "口碑 %s · %s" % [GameState.rating_text(), _rate_text()], 14, UIStyle.PRICE)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_detail = _sheet.scroll(_sheet.body)
	var content := _sheet.col(_detail, 9)
	_sheet.line(content, "备菜员帮忙取料、送料，按秒计费。", 16)
	_sheet.line(content, "还剩 %d 秒，续雇的时间会累加。" % ceili(GameState.helper_left) if GameState.helper_on() else "小工还没上岗，雇下就开始工作。", 15, UIStyle.DIM)
	_sheet.line(content, "基础工钱每秒 ¥1，实际报价随口碑变化。最多累计 %d 秒。" % GameState.HELPER_MAX, 14, UIStyle.DIM)
	var row := _sheet.row(_sheet.body)
	_minus = _sheet.action(row, "− %d" % GameState.HELPER_STEP, _nudge.bind(-GameState.HELPER_STEP), false, 17)
	_amount = _sheet.line(row, "", 19)
	_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_plus = _sheet.action(row, "＋ %d" % GameState.HELPER_STEP, _nudge.bind(GameState.HELPER_STEP), false, 17)
	_total = _sheet.line(_sheet.body, "", 15)
	_total.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var foot := _sheet.row(_sheet.body)
	_back = _sheet.action(foot, "返回", _close)
	_back.custom_minimum_size.x = 82
	_buy = _sheet.action(foot, "", _hire, true, 16)
	_buy.size_flags_horizontal = SIZE_EXPAND_FILL
	_build()
	_back.grab_focus()


func _build() -> void:
	var price := GameState.hire_price(_secs)
	var limit := GameState.helper_left + _secs > GameState.HELPER_MAX + 0.001
	_minus.disabled = _secs <= GameState.HELPER_MIN
	_plus.disabled = _secs >= GameState.HELPER_MAX
	_amount.text = "%d 秒" % _secs
	_buy.text = "续雇 ¥%d" % price if GameState.helper_on() else "雇下 ¥%d" % price
	_buy.disabled = GameState.money < price or limit
	_total.add_theme_color_override("font_color", UIStyle.DANGER if _buy.disabled else UIStyle.READY)
	if limit:
		_total.text = "累计不能超过 %d 秒" % GameState.HELPER_MAX
	elif GameState.money < price:
		_total.text = "手上 ¥%d，还差 ¥%d" % [GameState.money, price - GameState.money]
	else:
		_total.text = "雇后余额 ¥%d" % (GameState.money - price)


func _nudge(d: int) -> void:
	Sfx.play(&"ui", -16.0)
	_secs = GameState.clamp_hire(_secs + d)
	_build()


func _hire() -> void:
	if not GameState.hire(_secs):
		Sfx.play(&"lost", -12.0)
		return
	Sfx.play(&"coin", -8.0, 1.05)
	EventBus.toast.emit("小工上岗 %d 秒（还剩 %d 秒）" % [_secs, ceili(GameState.helper_left)])
	if main and main.has_method("refresh_helper"):
		main.call("refresh_helper")
	SaveManager.save_game()
	_close()


func _close() -> void:
	Sfx.play(&"ui", -12.0, 0.96)
	closed.emit()
	if is_instance_valid(_before) and _before.is_visible_in_tree():
		_before.grab_focus()


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_close()


# ---------------------------------------------------------------- 文案

## 口碑对价钱的影响，用人话说（打 8 折 / 加价 20%）
func _rate_text() -> String:
	var m := GameState.helper_price_mul()
	if absf(m - 1.0) < 0.01:
		return "不加价"
	if m < 1.0:
		return "打 %d 折" % int(round(m * 10.0))
	return "加价 %d%%" % int(round((m - 1.0) * 100.0))
