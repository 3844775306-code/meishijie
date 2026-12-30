extends Control
## 每道菜一行，窄屏把调价和营业状态放到下一行。价格仍由 GameState 计算。
signal closed
var main: Node
var _sheet := preload("res://ui/paper_sheet.gd").new()
var _scroller: ScrollContainer
var _list: VBoxContainer
var _top: HBoxContainer
var _market: Label
var _intro: Label
var _flow: Label
var _go_button: Button
var _info_button: Button
var _notes := ""
var _expanded := false
var _compact := false
var _version := 0


func open() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ScreenFit.release_inputs.emit()
	_sheet.mount(self, Vector2(1092, clampf(GameState.day_menu().size() * 96 + 242, 422, 824)))
	_top = _sheet.row(_sheet.body, 6)
	preload("res://ui/ledger_style.gd").heading(_sheet.line(_top, "今日价目", 19, UIStyle.INK, false))
	_flow = _sheet.line(_top, "", 14, UIStyle.DIM)
	_flow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_market = _sheet.line(_sheet.body, "", 14, UIStyle.DIM)
	_market.size.x = 880
	_scroller = _sheet.scroll(_sheet.body)
	_list = _sheet.col(_scroller, 7)
	var foot := _sheet.row(_sheet.body)
	_intro = _sheet.line(foot, "涨价时来客减少，客人也会更急。招牌菜更受欢迎。", 14, UIStyle.DIM)
	_info_button = _sheet.action(foot, "行情说明", _toggle)
	if not Net.is_online():
		var prepare := _sheet.action(foot, "先布置", _prepare)
		prepare.tooltip_text = "先走动和搬台，开张才计时"
	_go_button = _sheet.action(foot, "", _go, true, 17)
	_go_button.name = "Go"
	_go_button.custom_minimum_size = Vector2(148, 50)
	_notes = "来客预估包含调价和接待方式。涨过一成，客流和耐心降得更快。\n今天最多停售两道，明天恢复。套餐随单品价调整，停售其中一道，整套也会暂停。"
	ScreenFit.changed.connect(_build)
	ScreenFit.input_changed.connect(_caption)
	_build()
	_go_button.grab_focus()
	if not Settings.low_motion:
		modulate.a = 0.3
		create_tween().tween_property(self, "modulate:a", 1.0, 0.18)


func _caption() -> void:
	_go_button.text = "就这么开张" if ScreenFit.touch else "就这么开张  R"


func _toggle() -> void:
	_expanded = not _expanded
	_build()
	if _expanded:
		var ticket := _version
		await get_tree().process_frame
		await get_tree().process_frame
		if ticket == _version:
			_scroller.scroll_vertical = 0


func _build() -> void:
	var offset := _scroller.scroll_vertical
	var focus := get_viewport().gui_get_focus_owner()
	var mark := ""
	if is_instance_valid(focus) and _list.is_ancestor_of(focus):
		mark = String(focus.name)
	_sheet.clear(_list)
	_compact = _sheet.room.x < 900 or _sheet.room.y < 440
	_intro.visible = not _compact
	_info_button.text = "收起说明" if _expanded else "行情说明"
	_go_button.size_flags_horizontal = SIZE_EXPAND_FILL if _compact else SIZE_FILL
	_market.visible = not _compact
	_market.text = "第 %d 天   %s" % [GameState.day_index, _market_line()]
	var flow := GameState.flow_mul() * GameState.plan.flow()
	_flow.text = _flow_text(flow)
	_flow.add_theme_color_override("font_color", UIStyle.READY if flow > 1.001 else (UIStyle.DANGER if flow < 0.999 else UIStyle.DIM))
	_caption()
	if GameState.journey.feast(GameState.day_index):
		_sheet.line(_list, "街坊宴 · " + GameState.journey.preview(), 15, UIStyle.INK)
		var hold := GameState.plan.reserve_feast
		var option := _sheet.action(_list, "已预留宴席 · 恢复接散客" if hold else "预留宴席 · 限制散客", func():
			GameState.plan.reserve_feast = not hold
			_accept_change(), hold, 15)
		option.name = "ReserveFeast"
		_sheet.line(_list, "预留后，普通时段客流按常规的 55%，普通来客最多同时两桌。宴席按时到，明天恢复。", 14, UIStyle.DIM)
	var dishes := GameState.day_menu()
	if dishes.is_empty():
		_sheet.line(_list, "还没有上架的菜。先在今日菜单里选一道。", 15, UIStyle.DIM)
	if _expanded:
		_sheet.line(_list, _market.text + "\n" + _notes, 15, UIStyle.INK)
	for it in dishes:
		_dish_row(it)
	_version += 1
	_restore.call_deferred(_version, offset, mark)


func _restore(version: int, offset: int, mark: String) -> void:
	await get_tree().process_frame
	if version != _version or not is_inside_tree():
		return
	_scroller.scroll_vertical = offset
	if not mark.is_empty():
		var b := _list.find_child(mark, true, false) as Button
		if b and not b.disabled:
			b.grab_focus()
		elif b:
			for other in b.get_parent().get_children():
				if other is Button and not other.disabled:
					other.grab_focus()
					break


func _dish_row(it: ItemDef) -> void:
	var card := PanelContainer.new()
	card.name = "Dish_" + String(it.id)
	var stopped := GameState.plan.paused.has(String(it.id))
	var star := GameState.plan.signature == String(it.id)
	card.add_theme_stylebox_override("panel", UIStyle.card(UIStyle.BG_SOFT if stopped else Color("fffdf8"), 13,
			UIStyle.PRICE if star else UIStyle.CARD_EDGE, 2 if star else 1, 8))
	_list.add_child(card)
	var v := _sheet.col(card, 6)
	var head := _sheet.row(v, 8)
	_sheet.icon(head, it.icon, 44 if _compact else 54)
	var title := _sheet.col(head, 3)
	var price := GameState.sell_price(it)
	_sheet.line(title, it.display_name + (" · 已停售" if stopped else ""), 16, UIStyle.DIM if stopped else UIStyle.INK)
	var estimate := GameState.plan.estimate(it)
	var rate := "基准 ¥%d   毛利 ¥%.1f" % [it.price, estimate.margin]
	var m := GameState.price_mul(it.id)
	var brief := _compact and not _expanded
	if brief and not is_equal_approx(m, 1.0):
		rate = "客流%+d%%  耐心%+d%%" % [roundi((GameState.price_weight(it.id) - 1) * 100), roundi((GameState.patience_mul(it.id) - 1) * 100)]
	if not brief:
		rate += "\n单人约 ¥%.0f/分" % estimate.rate
	_sheet.line(title, rate, 13, UIStyle.DIM)
	var narrow := _sheet.room.x < 470
	var inline_actions := _compact and _sheet.room.x >= 570
	var controls := _sheet.row(v if _compact and not inline_actions else head, 7)
	var adjust := _sheet.row(controls, 6)
	if _compact and not narrow and not inline_actions:
		adjust.size_flags_horizontal = SIZE_EXPAND_FILL
	var minus := _sheet.action(adjust, "−", _nudge.bind(it.id, -GameState.PRICE_STEP), false, 20)
	minus.name = "Minus_" + String(it.id)
	minus.disabled = m <= GameState.PRICE_MIN + 0.0001
	var ink := UIStyle.PRICE if is_equal_approx(m, 1.0) else (UIStyle.DANGER if m > 1.0 else UIStyle.READY)
	var amount := _sheet.line(adjust, "¥%d" % price, 18, ink, false)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	amount.custom_minimum_size.x = 65
	amount.size_flags_horizontal = SIZE_EXPAND_FILL
	var plus := _sheet.action(adjust, "＋", _nudge.bind(it.id, GameState.PRICE_STEP), false, 19)
	plus.name = "Plus_" + String(it.id)
	plus.disabled = m >= GameState.PRICE_MAX - 0.0001
	var effect := _sheet.line(title if _compact else head, _effect_text(it.id, m), 13, UIStyle.DIM)
	effect.visible = not stopped and not brief
	var picks := _sheet.row(v if narrow else (controls if _compact else head), 9)
	var pick := _sheet.action(picks, "★ 招牌" if star else "设招牌", func():
		GameState.plan.toggle_star(it.id)
		_accept_change(), star)
	pick.name = "Star_" + String(it.id)
	pick.disabled = stopped or not GameState.can_cook(it.id)
	pick.custom_minimum_size.x = 96
	var stop := _sheet.action(picks, "恢复" if stopped else "停售", func():
		GameState.plan.flip_pause(it.id)
		_accept_change())
	stop.name = "Stop_" + String(it.id)
	stop.disabled = not stopped and (GameState.plan.paused.size() >= 2 or GameState.active_menu().size() <= 1)
	stop.custom_minimum_size.x = 80
	if narrow:
		pick.size_flags_horizontal = SIZE_EXPAND_FILL
		stop.size_flags_horizontal = SIZE_EXPAND_FILL
		adjust.size_flags_horizontal = SIZE_EXPAND_FILL


func _nudge(id: StringName, delta: float) -> void:
	Sfx.play(&"ui", -16.0)
	GameState.set_price(id, GameState.price_mul(id) + delta)
	_accept_change()


func _accept_change() -> void:
	if GameState.stage == &"pricing":
		SaveManager.save_game()
	_build()


func _effect_text(id: StringName, m: float) -> String:
	if absf(m - 1.0) < 0.0001:
		return "基准价：人数照常"
	var w := GameState.price_weight(id)
	var p := GameState.patience_mul(id)
	var dp := int(round((w - 1.0) * 100.0))
	var dt := int(round((p - 1.0) * 100.0))
	if m < 1.0:
		return "点的人多 %d%%，愿意多等 %d%%" % [absi(dp), absi(dt)]
	return "点的人少 %d%%，也少等 %d%%" % [absi(dp), absi(dt)]


## 只比较定价和接待方式。天气、口碑与活动在当日生效。
func _flow_text(flow: float) -> String:
	var dp := int(round((flow - 1.0) * 100.0))
	if absi(dp) <= 2:
		return "来客：和基准差不多"
	if dp > 0:
		return "来客：比基准多 %d%%" % dp
	return "来客：比基准少 %d%%" % absi(dp)


## 今天哪几样料涨得最凶 / 跌得最狠（只挑动静大的，最多三条；越贵的箱子越靠前）
func _market_line() -> String:
	var moved: Array = []
	for it in GameState.ingredients():
		var v := GameState.vol_of(it.id)
		var d := absf(v - 1.0)
		if d >= 0.08:
			# 排序键把"箱子越贵越该先说"也算进去，别让纸杯这种东西占掉三条位置
			moved.append([d * float(it.crate_price()), it.display_name, v])
	if moved.is_empty():
		return "今天的料基本都在基准价附近，放心进货。"
	moved.sort_custom(func(a, b): return a[0] > b[0])
	var parts: Array[String] = []
	for i in mini(moved.size(), 3):
		var name := String(moved[i][1])
		var v := float(moved[i][2])
		parts.append("%s %s %d%%" % [name, "贵" if v > 1.0 else "便宜",
			int(round(absf(v - 1.0) * 100.0))])
	return "今天的料：" + "、".join(parts) + "（进货页按今天的价算）"


# ---------------------------------------------------------------- 出口

func _prepare() -> void:
	if not Net.is_online():
		GameState.preparing = true
		_go()


func _go() -> void:
	Sfx.play(&"ui", -8.0, 1.02)
	closed.emit()


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_R or e.keycode == KEY_ENTER or e.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_go()
