extends Control
const Ledger := preload("res://ui/ledger_style.gd")
## 菜谱由菜品和工序表生成。小屏从列表进详情，退出详情保留原行。
signal closed

var _root := preload("res://ui/paper_sheet.gd").new()
var _grid := GridContainer.new()
var _detail: VBoxContainer
var _catalog: ScrollContainer
var _page: ScrollContainer
var _pair: HBoxContainer
var _filters := BoxContainer.new()
var _side := false
var _count: Label
var _back: Button
var _filter := 0
var _selected: ItemDef
var _chips: Array[Button] = []
var _reading := false
var _single := false
var _cards := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.mount(self, Vector2(1160, 842), true)
	var top := _root.row(_root.body)
	Ledger.heading(_root.line(top, "街坊菜谱", 20),Ledger.Art.BOOK)
	_count = _root.line(top, "", 13, UIStyle.DIM, false)
	_back = _root.action(top, "返回", _leave)
	_back.custom_minimum_size.x = 78
	_root.body.add_child(_filters)
	for i in 3:
		var b := _root.action(_filters, ["全部", "已解锁", "待解锁"][i], _on_filter.bind(i))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		_chips.append(b)
	_pair = _root.row(_root.body, 12)
	_pair.size_flags_vertical = SIZE_EXPAND_FILL
	_catalog = _root.scroll(_pair)
	_grid.size_flags_horizontal = SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_catalog.add_child(_grid)
	_page = _root.scroll(_pair)
	_detail = _root.col(_page, 7)
	ScreenFit.changed.connect(_arrange)
	ScreenFit.changed.connect(_fill_detail)
	_refresh()
	_chips[0].grab_focus()


func _arrange() -> void:
	var space := _root.room.x
	_single = space < (615 if Settings.text_step > 0 else 570) or _root.room.y < 480
	if not _single:
		_reading = false
	var multiple := space > (980 if Settings.text_step > 0 else 900)
	_side = space >= 575
	var host: Control = _pair if _side else _root.body
	if _filters.get_parent() != host:
		_filters.reparent(host, false)
		host.move_child(_filters, 0 if _side else 1)
	Ledger.sidebar(_filters, _side, 94 if Settings.text_step == 0 else 105)
	_grid.add_theme_constant_override("h_separation", 7)
	_grid.add_theme_constant_override("v_separation", 7)
	_grid.columns = clampi(floori((space + 10) / (218 + Settings.text_step * 18)), 1, 4) if _single else (2 if multiple else 1)
	if _side and _single:
		_grid.columns = clampi(int((space - 99) / (166 + 20 * Settings.text_step)), 1, 4)
	elif _side and space < 1020:
		_grid.columns = 1
	for card in _cards.values():
		_size_card(card)
	_catalog.size_flags_stretch_ratio = 1.48 if multiple else 0.92
	_catalog.visible = not _single or not _reading
	_page.visible = not _single or _reading
	_filters.visible = _catalog.visible
	_back.text = "回列表" if _single and _reading else "返回"
	_count.visible = space > 327
	if not _catalog.visible and not _back.has_focus():
		_back.grab_focus()


func _on_filter(i: int) -> void:
	_filter = i
	_reading = false
	_ui_sound()
	_catalog.scroll_vertical = 0
	_refresh()


func _dish_ids() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for it in StationLibrary.sellable():
		var open := GameState.is_unlocked(it.id)
		if _filter == 1 and not open:
			continue
		if _filter == 2 and open:
			continue
		out.append(it)
	return out


func _refresh() -> void:
	_root.clear(_grid)
	_cards.clear()
	for i in _chips.size():
		Ledger.tab(_chips[i], i == _filter)
		UIStyle.fit_button(_chips[i], 15)
	var dishes := _dish_ids()
	_count.text = "%d / %d 道菜" % [dishes.size(), StationLibrary.sellable().size()]
	if not dishes.has(_selected):
		_selected = dishes.front() if not dishes.is_empty() else null
	for it in dishes:
		_cards[it.id] = _dish_card(it)
	if dishes.is_empty():
		_root.line(_grid, "这里暂时没有菜。换个筛选看看。", 15, UIStyle.DIM)
	_fill_detail()
	_arrange()


func _dish_card(it: ItemDef) -> Button:
	var open := GameState.is_unlocked(it.id)
	var day := int(GameState.UNLOCK_DAY.get(it.id, 1))
	var hint := "已解锁" if open else "第 %d 天" % day
	var card := Ledger.catalog_item(it.display_name,hint,"¥%d" % GameState.sell_price(it),it.icon)
	card.name = String(it.id)
	card.pressed.connect(_choose.bind(it))
	_grid.add_child(card)
	_paint_card(card, it == _selected)
	return card


func _paint_card(card: Button, picked: bool) -> void:
	Ledger.button(card, picked, Ledger.Kind.DISH)
	_size_card(card)


func _size_card(card: Button) -> void:
	var compact := _single and _side
	var height := clampf(floorf((_root.room.y - 124) / 3.0), 68, 83) if compact else 84.0
	UIStyle.fit_button(card, 13 if compact else 15, height, 5 if compact else 9)


func _choose(it: ItemDef) -> void:
	if _selected and _cards.has(_selected.id):
		_paint_card(_cards[_selected.id], false)
	_selected = it
	_paint_card(_cards[it.id], true)
	_reading = _single
	_ui_sound()
	_arrange()
	_fill_detail()


func _fill_detail() -> void:
	_detail.get_parent().scroll_vertical = 0
	for c in _detail.get_children():
		_detail.remove_child(c)
		c.queue_free()
	if _selected == null:
		_add_line("这个筛选下没有菜", 15, UIStyle.DIM)
		return

	var it := _selected
	var split := _single and _root.room.x > 575 and _root.room.y < 480
	var first := _root.row(_detail, 18) if split else null
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	if split:
		head.custom_minimum_size.x = 272
		head.size_flags_vertical = SIZE_SHRINK_BEGIN
		first.add_child(head)
	else:
		_detail.add_child(head)

	var plate := PanelContainer.new()
	plate.size_flags_vertical = SIZE_SHRINK_CENTER
	plate.add_theme_stylebox_override("panel",Ledger.Art.tile(Ledger.Art.HONEY))
	head.add_child(plate)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(89,89)
	icon.size_flags_vertical = SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = it.icon
	plate.add_child(icon)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(col)
	_add_line_to(col, it.display_name, 22, Ledger.Art.TEAL)
	_add_line_to(col, "现价 ¥%d · 基准 ¥%d" % [GameState.sell_price(it), it.price], 16, UIStyle.PRICE)
	var day: int = int(GameState.UNLOCK_DAY.get(it.id, 1))
	if GameState.is_unlocked(it.id):
		_add_line_to(col, "已解锁 · 第 %d 天起" % day, 13, UIStyle.DIM)
	else:
		_add_line_to(col, "第 %d 天解锁，现在还做不到" % day, 13, UIStyle.DIM)

	if not split:
		_add_sep()
	var method := _root.col(first, 4) if split else _detail
	Ledger.status(_add_line_to(method, "怎么做", 17, UIStyle.INK))
	var steps := StationLibrary.SNACKS.instructions(it.id) if StationLibrary.is_snack(it.id) else _steps(it)
	if steps.is_empty():
		_add_line_to(method, "%s 直接从台面上出" % it.display_name, 15, UIStyle.INK)
	else:
		for i in steps.size():
			_add_line_to(method, "%d. %s" % [i + 1, steps[i]], 14, UIStyle.INK)

	_add_sep()

	# 备货
	var estimate := GameState.plan.estimate(it)
	var ings := StationLibrary.counts_of(it)
	if ings.is_empty():
		_add_line("备货：不用料（机器直接出）", 14, UIStyle.INK)
	else:
		var total := 0.0
		var parts: Array[String] = []
		for id in ings:
			var ing := StationLibrary.find_item(id)
			if ing == null:
				continue
			var amount := int(ings[id])
			var cost := GameState.ledger.unit(id) * amount
			total += cost
			parts.append("%s ×%d ¥%.1f" % [ing.display_name, amount, cost])
		_add_line("备货：%s" % " + ".join(parts), 14, UIStyle.INK)
		_add_line("单份原料 ¥%.1f · 毛利 ¥%.1f" % [total, estimate.margin], 14, UIStyle.READY)
	_add_line("顾客耐心：%s" % ("+%d 秒" % roundi(it.patience_bonus) if it.patience_bonus > 0.0 else "标准"), 14, UIStyle.INK)
	_add_line(_plate_text(it), 14, UIStyle.INK)

	_add_line("加工 %.1f 秒 · 单人含取送约 %.1f 秒" % [estimate.processing, estimate.time], 14, UIStyle.DIM)
	if estimate.risk:
		_add_line("需要看火 %d 次，记得及时起锅" % estimate.risk, 14, UIStyle.DANGER)
	_add_sep()
	var sizes := _root.row(_detail,16)
	_root.line(sizes,"认菜 · "+it.display_name,14,UIStyle.DIM)
	for side in [20,28,44]:
		_root.icon(sizes,it.icon,float(side))


func _add_line(text: String, size: int, color: Color) -> Label:
	return _add_line_to(_detail, text, size, color)


func _add_line_to(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", ScreenFit.font(size))
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size.x = 260
	parent.add_child(l)
	return l


func _add_sep() -> void:
	var s := ColorRect.new()
	s.color = UIStyle.CARD_EDGE
	s.custom_minimum_size = Vector2(0, 1)
	_detail.add_child(s)


func _plate_text(it: ItemDef) -> String:
	if it.on_plate:
		return "盘子：端出去带一只盘，吃完留脏盘要去水槽洗"
	if it.needs_plate:
		return "盘子：端出去之前得先去盘子架装盘"
	return "盘子：不用盘，吃完也不产脏盘"


# ---------------------------------------------------------------- 数据反查

func _recipe_of(item: ItemDef) -> Recipe:
	for r in StationLibrary.recipes:
		if r.output_item == item:
			return r
	return null


## 顺着配方往上游追，拼出人话版的工序链
func _steps(item: ItemDef, depth := 0) -> Array[String]:
	var out: Array[String] = []
	if item == null or depth > 3:
		return out
	var r := _recipe_of(item)
	if r == null:
		return out
	for id in r.inputs:
		for line in _steps(StationLibrary.find_item(id), depth + 1):
			if not out.has(line):
				out.append(line)
	var names: Array[String] = []
	for id in r.inputs:
		var ing := StationLibrary.find_item(id)
		names.append(ing.display_name if ing else String(id))
	var how := ""
	if r.process_time <= 0.01:
		how = "马上"
	else:
		var machine := StationLibrary.machine_for(item)
		var seconds := r.process_time / (GameState.station_speed(machine) * GameState.plan.speed(machine, item))
		how = "%s %.1f 秒" % [ShopCatalog.station_label(machine), seconds]
		if r.burn_time > 0.0:
			if machine == "Fryer" and GameState.level_of(machine) == 3:
				how += " · 防焦"
			else:
				how += " · %.1f 秒内取走" % GameState.burn_window(machine, r)
	out.append("%s（%s）→ %s" % [" + ".join(names), how, item.display_name])
	return out


func _ui_sound() -> void:
	if Sfx.has_sound(&"ui"):
		Sfx.play(&"ui", -12.0, 1.05)


func _leave() -> void:
	if _single and _reading:
		_reading = false
		_arrange()
		if _selected and _cards.has(_selected.id):
			_cards[_selected.id].grab_focus()
		return
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_leave()
