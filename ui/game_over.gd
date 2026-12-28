extends Control
signal retry
signal menu
var main: Node
var _sheet := preload("res://ui/paper_sheet.gd").new()
var _detail: ScrollContainer
var _menu: Button
var _again: Button


func open(rent: int, tax: int) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ScreenFit.release_inputs.emit()
	_sheet.mount(self, Vector2(646, 536))
	_sheet.line(_sheet.body, "第 %d 天 · 账没结上" % GameState.day_index, 21, UIStyle.DANGER)
	_sheet.line(_sheet.body, "还差 ¥%d" % maxi(rent + tax - GameState.money, 0), 25, UIStyle.INK)
	_detail = _sheet.scroll(_sheet.body)
	var page := _sheet.col(_detail, 10)
	_sheet.line(page, GameState.fail_reason, 16, UIStyle.DIM)
	_row(page, "今天的租金", "¥%d" % rent)
	_row(page, "这周的税", "¥%d" % tax if tax > 0 else "不用交")
	_row(page, "手上现金", "¥%d" % GameState.money)
	page.add_child(UIStyle.hairline(1))
	_sheet.line(page, "这一摊已收摊。重新开张会从第 1 天开始，原来的账单会保留在主菜单的经营记录里。", 15, UIStyle.DIM)
	var foot := _sheet.row(_sheet.body)
	_menu = _sheet.action(foot, "回主菜单", func(): menu.emit())
	_again = _sheet.action(foot, "重新开一摊", func(): retry.emit(), true)
	_menu.size_flags_horizontal = SIZE_EXPAND_FILL
	_again.size_flags_horizontal = SIZE_EXPAND_FILL
	_menu.grab_focus()
	if not Settings.low_motion:
		modulate.a = 0.15
		create_tween().tween_property(self, "modulate:a", 1.0, 0.22)


func _row(parent: Control, caption: String, value: String) -> void:
	var row := _sheet.row(parent)
	_sheet.line(row, caption, 16)
	_sheet.line(row, value, 17, UIStyle.PRICE, false)
