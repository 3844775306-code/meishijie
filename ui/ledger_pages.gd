extends PanelContainer
## 主菜单的只读账本和图解手册。页签、返回键固定，纸页内容独立滚动。
const Ledger := preload("res://ui/ledger_style.gd")
const RUST := Color("9f361b")
const TEA := Color("316547")
const DIM := Color("78553b")
const SORTS := ["modified", "day", "created", "size"]
var _scroll := preload("res://ui/paged_scroll.gd").new()
var _paper := VBoxContainer.new()
var _rail: BoxContainer
var _content := BoxContainer.new()
var _buttons: Array[Button] = []
var is_detail := false
var _grids: Array[GridContainer] = []
var _menu
var _report := false
var _selected := 0


func _start(menu, heading: String, back: Callable, tabs: Array) -> void:
	_menu = menu
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var top := _row(body)
	Ledger.heading(_label(top, heading, 21),Ledger.Art.BOOK)
	var close := _button(top, "返回", back)
	close.size_flags_horizontal = SIZE_SHRINK_END
	close.custom_minimum_size.x = 78
	_content.size_flags_vertical = SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 9)
	body.add_child(_content)
	if not tabs.is_empty():
		_rail = BoxContainer.new()
		_content.add_child(_rail)
		for i in tabs.size():
			_buttons.append(_button(_rail, tabs[i], _select.bind(i)))
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_content.add_child(_scroll)
	_paper.size_flags_horizontal = SIZE_EXPAND_FILL
	_paper.add_theme_constant_override("separation", 9)
	_scroll.add_child(_paper)
	_scroll.swipe.connect(func(direction: int):
		if not _buttons.is_empty():
			_select(clampi(_selected + direction, 0, _buttons.size() - 1)))
	resized.connect(_columns)


func _columns() -> void:
	var side := not _buttons.is_empty() and size.x >= 600 and size.y >= 319
	_content.vertical = not side
	if not _buttons.is_empty():
		Ledger.sidebar(_rail,side,92)
	var narrow := size.x - (101 if side else 0) < (570 if Settings.text_step > 0 else 484)
	for grid in _grids:
		grid.columns = 1 if narrow else 2


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	return row


func _label(parent: Control, text: String, fs: int, color := Ledger.INK) -> Label:
	var l := Label.new()
	l.text = text
	l.size.x = 280
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", ScreenFit.font(fs))
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("line_spacing", 1)
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	Ledger.button(b)
	UIStyle.fit_button(b, 15, 44, 4)
	b.pressed.connect(func():
		Sfx.play(&"ui", -9)
		callback.call())
	parent.add_child(b)
	return b


func _icon(parent: Control, art: String, side: int) -> void:
	var pic := TextureRect.new()
	pic.texture = load("res://assets/textures/%s.png" % art)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.custom_minimum_size = Vector2.ONE * side
	pic.size_flags_vertical = SIZE_SHRINK_CENTER
	pic.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(pic)


func _card(parent: Control, warm := false) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", Ledger.row_card(warm, 10))
	parent.add_child(card)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 5)
	card.add_child(body)
	return body


func _grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.add_theme_constant_override("h_separation", 9)
	grid.add_theme_constant_override("v_separation", 9)
	_paper.add_child(grid)
	_grids.append(grid)
	_columns()
	return grid


func _select(i: int) -> void:
	_selected = i
	_scroll.scroll_vertical = 0
	_grids.clear()
	for node in _paper.get_children():
		_paper.remove_child(node)
		node.queue_free()
	for j in _buttons.size():
		Ledger.tab(_buttons[j], j == i)
		UIStyle.fit_button(_buttons[j], 14, 44, 2)
	if _report:
		_menu.record_order = i
		_records(SORTS[i])
	else:
		_help(i)


func records(menu) -> void:
	_report = true
	_start(menu, "经营记录", menu._close_overlay, ["最近", "天数", "开店日", "大小"])
	_select(menu.record_order)


func _records(order: String) -> void:
	var rows := SaveManager.list_saves(order)
	if rows.is_empty():
		_note(_paper, "ch_chef_happy", "第一本账还没开", "在主菜单点「开张营业」，这里就会记下你的小店。")
		return
	_label(_paper, "共 %d 份账本    ·    查看记录不会切换存档" % rows.size(), 13, DIM)
	for r in rows:
		var card := _card(_paper)
		var head := _row(card)
		_icon(head, "ch_helper" if r.mode == "net" else "ch_chef_happy", 52)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = SIZE_EXPAND_FILL
		head.add_child(words)
		_label(words, "%s   ·   第 %d 天" % [r.store, r.day], 18)
		var state := "已收摊" if r.failed else String(_menu.STAGES.get(r.stage, "营业中"))
		_label(words, "%s   %s   ·   %s" % ["双人" if r.mode == "net" else "单人", state, r.modified], 13, DIM)
		var open := _button(head, "看账本", _menu._pick_save.bind(r))
		open.size_flags_horizontal = SIZE_SHRINK_END
		open.size_flags_vertical = SIZE_SHRINK_CENTER
		open.custom_minimum_size.x = 84
		var stats := _row(card)
		_label(stats, "现金   ¥%d" % r.money, 16, TEA)
		_label(stats, "口碑   ★ %.1f" % r.rating, 16, RUST).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if order == "created" or order == "size":
			_label(card, "开店 %s    ·    %.1f KB" % [String(r.created).left(10), float(r.size) / 1024.0], 13, DIM)


func _stat(parent: Control, title: String, value: String, tone: Color) -> void:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(col)
	_label(col, title, 13, DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(col, value, 21, tone).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _note(parent: Control, art: String, title: String, text: String) -> void:
	var card := _card(parent)
	var line := _row(card)
	_icon(line, art, 49)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(words)
	_label(words, title, 16, RUST)
	_label(words, text, 14)


func report(menu, row: Dictionary, data: Dictionary) -> void:
	is_detail = true
	_start(menu, "经营账本", menu._on_record, [])
	_label(_paper, "%s    ·    第 %d 天    ·    %s" % [row.store, row.day, "已收摊" if row.failed else row.modified], 16)
	var hero := _row(_card(_paper, true))
	_stat(hero, "累计营业额", "¥%d" % data.sales, RUST)
	_stat(hero, "累计出餐", "%d 单" % data.served, TEA)
	_stat(hero, "口碑", "★ %.1f" % row.rating, RUST)
	var grid := _grid()
	_note(grid, "st_delivery", "门店经营", "经营 %d 家店  ·  营业 %d 天\n手头现金 ¥%d" % [data.stores, data.days, row.money])
	_note(grid, "item_burger", "营业收入", "亲自看店单日最高 ¥%d\n代班累计 ¥%d" % [data.best, data.branch])
	_note(grid, "ch_helper", "员工排班", "尚有工时\n" + ("、".join(data.jobs) if data.jobs else "暂无"))
	_note(grid, "st_rack", "店铺积累", "纪念章  %d / 8\n干净盘子  %d 只" % [data.medals, data.plates])
	_label(_paper, "营业额和出餐数统计到最近一次打烊。", 13, DIM)


func help_book(menu) -> void:
	var tabs := ["入门", "操作", "经营"]
	if not OS.has_feature("web"):
		tabs.append("双人")
	_start(menu, "操作说明", menu._close_overlay, tabs)
	_select(0)


func _help(i: int) -> void:
	var touch := ScreenFit.touch
	if i == 0:
		var card := _card(_paper, true)
		_label(card, "第一单   ·   炸薯条", 17, RUST)
		var steps := _row(card)
		steps.add_theme_constant_override("separation", 2)
		var names := ["取土豆", "切条", "炸熟", "出餐"]
		var art := ["item_potato", "st_board", "st_fryer", "item_fries"]
		for j in names.size():
			if j:
				var arrow := _label(steps, "›", 21, RUST)
				arrow.autowrap_mode = TextServer.AUTOWRAP_OFF
				arrow.size_flags_horizontal = SIZE_SHRINK_CENTER
			var col := VBoxContainer.new()
			col.size_flags_horizontal = SIZE_EXPAND_FILL
			steps.add_child(col)
			_icon(col, art[j], 48)
			_label(col, names[j], 14).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var grid := _grid()
	match i:
		0:
			_note(grid, "ch_chef", "先取一颗土豆", "点工位自动走近操作，也能拖摇杆移动，点交互键取放。" if touch else "点工位自动走近操作，也能用 WASD 移动，到土豆箱旁按 E。")
			_note(grid, "st_fryer", "看住火候", "薯条坯放进炸锅，绿条亮起就取。首关一锅两份，手拿一份，另一份自动保温。空手点订单送出。")
			_note(grid, "st_delivery", "营业额过关", "不限时。送达、跑单都计入进度，最后一桌离开再结算。快单小费两成，每五连得 ¥10 至 ¥20，跑单或错单断连。")
			_note(grid, "act_carry", "闯关 · 托盘拼餐", "一次手持一件。空台可以暂放，托盘能拼两三份成品，空手端走送齐同一桌。点空托盘可拆餐。")
		1:
			_note(grid, "act_out", "闯关 · 搬动与投掷", "空手走近闲置厨具点搬动，走到空台旁点放下。拖动投掷轮盘瞄准工位，松手投掷。" if touch else "空手靠近闲置厨具按 G 搬起，到空台旁再按 G 放下。F 朝面前的工位投掷。")
			_note(grid, "ch_cust_a", "闯关 · 快单与星章", "每星都要达到对应营业额。二星还要完成指定任务，三星再加 75% 快单。耐心剩一半以上交齐算快单。")
			_note(grid, "act_wash", "装盘与洗盘", "炒菜要装盘，保温餐也要用净盘。闯关时空手点有脏盘的窗口，整摞拿去水槽洗。")
			_note(grid, "item_fries", "经营专用操作", "空手搬起厨具，再到空台放下。营业额不足可重试当天。" if touch else "按 G 搬放厨具，Q 查单。营业额不足可重试当天。")
		2:
			_note(grid, "st_box_potato", "留好租金再进货", "打烊后点「进货」。营业时临时补货会加价。" if touch else "打烊后按 R 进商店，先看天气和流行菜。营业时按 B 临时补货会加价。")
			_note(grid, "item_jianbing", "街口小吃", "第 12 天起可以买小吃车。" + ("点「小吃」选菜，按提示制作。" if touch else "按 K 选菜，按提示制作。"))
			_note(grid, "st_delivery", "分区与窗口", "单人每五天分区，从中间通道换边。第 13 天开左口，第 31 天开右口。全场最多 10 人，顾客选人少的窗口，到窗即计时。")
			_note(grid, "item_double_burger", "街坊宴", "第 48 天先迎三位熟客，余 85 秒拼桌，45 秒压轴。整席上齐且服务 70 分可授匾，每六天可再办。" + GameState.journey.gold_rule() + "。")
		3:
			_note(grid, "ch_helper", "分工合作", "点「分工」认领任务或喊话。" if touch else "按 C 认领任务或喊话。")
			_note(grid, "act_take", "搭档掉线", "搭档掉线后可以取回对方手里的菜。" if touch else "按 H 领取掉线搭档手里的菜。")
			_note(grid, "act_plate", "分区厨房", "两人同时踩住圆盘，打开中间的通道。")
			_note(grid, "ch_chef_happy", "保存进度", "双人进度保存在房主的存档里，下次由房主选择这份存档开房。")
