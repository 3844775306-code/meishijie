extends Control
## 打烊结算：一天营业结束后的第一屏，先把今天这一天的账摆清楚。
## 看完点「进商店」再去买东西——第 25 轮那种"打烊直接跳商店"太快，账都没看清。
## 只读 GameState 与传进来的 stats，买卖全交给 shop.gd。

signal shop_pressed
signal shop_tab_pressed(tab: int)
signal menu_pressed


const Ledger := preload("res://ui/ledger_style.gd")
const Art := preload("res://ui/journey_style.gd")
const D_BAR := Color("f6e9d7")
const D_SOFT := Color("fdf5e8")
const D_EDGE := Color("e3cfb2")
const D_INK := Art.INK
const D_DIM := Color("74614f")
const D_GOLD := Color("934512")
const D_RED := Color("a83b32")
const D_GREEN := Color("276242")

var main: Node = null
var _stats: Dictionary = {}
var _day := 1
var _had_coach := false      # 这一屏已经挂过"打烊第一件事"，明天那块就别再说同一件事

var _body: VBoxContainer = null
var _next: Button = null


var _sheet := PanelContainer.new()
var _scroll := preload("res://ui/paged_scroll.gd").new()
var _stamp := Label.new()
var _title := Label.new()
var _day_line := Label.new()
var _profit := Label.new()
var _cash := Label.new()
var _why := Label.new()
var _columns := BoxContainer.new()
var _content := BoxContainer.new()
var _totals := VBoxContainer.new()
var _summary := GridContainer.new()
var _menu := Button.new()
var _buy := Button.new()
var _actions := HBoxContainer.new()
var _nav := Control.new()
var _details := VBoxContainer.new()
var _branches: VBoxContainer


func _ready() -> void:
	add_to_group(&"focus_scope")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func open(stats: Dictionary) -> void:
	_stats = stats
	_day = maxi(GameState.day_index - 1, 1)
	ScreenFit.release_inputs.emit()
	_build()
	_player_freeze(true)
	ScreenFit.changed.connect(_layout)
	_layout()
	_next.grab_focus()
	if not Settings.low_motion:
		modulate.a = 0.4
		create_tween().tween_property(self, "modulate:a", 1, 0.18)


func stamped() -> void:
	if Settings.low_motion:
		return
	_stamp.pivot_offset = _stamp.size * 0.5
	_stamp.scale = Vector2.ONE * 1.24
	_stamp.modulate.a = 0.5
	var seal := create_tween().set_parallel(true)
	seal.tween_property(_stamp, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	seal.tween_property(_stamp, "modulate:a", 1.0, 0.12)
	Sfx.play(&"bowl", -16, 0.76)


func _player_freeze(off: bool) -> void:
	var p: Node = main.get_node_or_null("Player") if main else null
	if p:
		p.set_physics_process(not off)
		p.set_process(not off)


## 题头那行末尾的口碑：★3.4 加上今天变了多少（没变就不带括号）
func _rating_line() -> String:
	var txt := "口碑 %s" % GameState.rating_text()
	var d := float(_stats.get("rating_delta", 0.0))
	if absf(d) >= 0.005:
		txt += "（%s%.2f）" % ["+" if d > 0 else "", d]
	return txt


# ---------------------------------------------------------------- 搭界面

func _heading(parent: Container, l: Label, text: String, tone: Color, fs: int) -> void:
	l.text = text
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", tone)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(l)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Ledger.DIM
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(dim)
	_sheet.name = "Sheet"
	Ledger.board(_sheet,16)
	add_child(_sheet)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6)
	_sheet.add_child(layout)
	var head := HBoxContainer.new()
	layout.add_child(head)
	_heading(head, _title, "街坊宴 · 老字号纪念" if _stats.has("feast") else "今天的账", D_INK, 23)
	Ledger.heading(_title,Art.BOOK)
	_heading(head, _day_line, "", D_DIM, 15)
	_day_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_day_line.clip_text = true
	_heading(head, _stamp, "已结", Color("9d342f"), 16)
	_stamp.add_theme_stylebox_override("normal",Art.tile(Art.RED))
	_stamp.add_theme_color_override("font_color",Art.CREAM)
	_stamp.size_flags_horizontal = SIZE_SHRINK_END
	_stamp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stamp.custom_minimum_size.x = 52
	_columns.add_theme_constant_override("separation", 8)
	_content.size_flags_vertical = SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 9)
	layout.add_child(_content)
	_content.add_child(_totals)
	_totals.add_child(_columns)
	var net := int(_stats.get("net", int(_stats.get("revenue", 0)) - int(_stats.get("rent", 0)) - int(_stats.get("tax", 0))))
	var book: Dictionary = _stats.get("accounts", {})
	var cash := int(book.get("cash", 0))
	_metric(_profit, "经营利润", net, true)
	_metric(_cash, "钱包变化", cash, book.has("cash"))
	_heading(_totals, _why, explain(net, book), D_INK, ScreenFit.font(15))
	_why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.follow_focus = true
	_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_content.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	_body.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	_fill_body()
	_actions.add_theme_constant_override("separation", 7)
	layout.add_child(_actions)
	_next = Button.new()
	_next.name = "ToShop"
	for b in [_menu, _buy, _next]:
		b.custom_minimum_size.y = 46
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		Ledger.button(b,b==_next)
		b.add_theme_font_size_override("font_size",17 if b==_next else 16)
		if b==_next: _actions.add_child(_nav)
		_actions.add_child(b)
	_menu.text = "主菜单"
	_menu.pressed.connect(func(): menu_pressed.emit())
	_buy.text = "进货"
	_buy.pressed.connect(_jump_tab.bind(2))
	_next.pressed.connect(_go_shop)


func _metric(amount: Label, caption: String, value: int, known: bool) -> void:
	var paper := PanelContainer.new()
	paper.size_flags_horizontal = SIZE_EXPAND_FILL
	var tile := Art.tile(Art.JADE if amount==_profit else Art.PAPER)
	tile.set_content_margin_all(7)
	paper.add_theme_stylebox_override("panel",tile)
	_columns.add_child(paper)
	var col := BoxContainer.new()
	col.vertical = true
	col.add_theme_constant_override("separation", 0)
	paper.add_child(col)
	_heading(col, Label.new(), caption, Art.CREAM if amount==_profit else D_DIM, ScreenFit.font(15))
	_heading(col, amount, "%s¥%d" % ["−" if value < 0 else ("+" if value > 0 else ""), absi(value)] if known else "—", D_RED if value < 0 else D_GOLD, 24)
	if amount==_profit:
		amount.add_theme_color_override("font_color",Color("ffb6a3") if value<0 else Art.GOLD)


## 利润看当天耗料与工时，现金看实际进货、投资与发薪。只解释与差额同向的最大项。
static func explain(net: int, book: Dictionary) -> String:
	if not book.has("cash"):
		return "这份旧账没有记录开店时的余额。"
	var gap := int(book.cash) - net
	if gap == 0:
		return "今天钱包的变化和经营利润一致。"
	var invest := -int(book.get("capital", 0))
	var ingredients := int(book.get("food", 0)) - int(book.get("stock", 0))
	var wages := int(book.get("wages", 0)) - int(book.get("payroll", 0))
	var other := gap - invest - ingredients - wages
	var causes := [
		[invest, "添置设备或购入资产" if invest < 0 else "收回投资"],
		[ingredients, "进货多于今日耗料" if ingredients < 0 else "使用了先前的库存"],
		[wages, "预付了后续工钱" if wages < 0 else "工钱已提前付过"],
		[other, "其他现金支出" if other < 0 else "其他现金收入"]]
	var amount := 0
	var reason := ""
	for entry in causes:
		if signi(int(entry[0])) == signi(gap) and absi(int(entry[0])) > amount:
			reason = entry[1]
			amount = absi(int(entry[0]))
	return "钱包比利润%s ¥%d，主要因为%s。" % ["少" if gap < 0 else "多", absi(gap), reason]


func _layout() -> void:
	var extent := (ScreenFit.safe.size / ScreenFit.unit - Vector2.ONE * 16).min(Vector2(865, 815)).max(Vector2(298, 290))
	var short := extent.y < 485
	var narrow := extent.x < 495
	var side := extent.x >= 624 and extent.y >= 330
	_content.vertical = not side
	_totals.custom_minimum_size.x = (195 + 19 * Settings.text_step) if side else 0
	var note_host := _body if side and (extent.y < 360 or Settings.text_step > 0) else _totals
	if _why.get_parent() != note_host:
		_why.reparent(note_host,false)
		if note_host==_body:
			_body.move_child(_why,1)
	_columns.vertical = side
	_summary.columns = 2 if extent.x >= 554 else 1
	for b in [_menu,_buy,_next]:
		b.add_theme_font_size_override("font_size", 14 if short else 16)
	_title.add_theme_font_size_override("font_size", 16 if narrow else (20 if short else 24))
	_day_line.text = "第%d天 · 打烊了" % _day if narrow else "第 %d 天 · 打烊了    %s" % [_day, _rating_line()]
	_day_line.add_theme_font_size_override("font_size", 14 if narrow else 16)
	_next.text = "进商店" if ScreenFit.touch or narrow else "进商店   R"
	var nav_w := minf(298.0,extent.x-344.0)
	_nav.visible = nav_w>=178
	_nav.custom_minimum_size = Vector2(maxf(0,nav_w),48)
	_scroll.dock_at(_nav,Rect2(0,0,nav_w,48) if _nav.visible else Rect2())
	for l in [_profit, _cash]:
		var horizontal := not side and short and extent.x>=560
		l.get_parent().vertical = not horizontal
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if horizontal else HORIZONTAL_ALIGNMENT_CENTER
		l.get_parent().get_child(0).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if horizontal else HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", ScreenFit.font(19 if narrow or short else 28))
	_why.add_theme_font_size_override("font_size", ScreenFit.font(13 if short else 15))
	ScreenFit.center(_sheet, extent, ScreenFit.unit)


func _fold(caption: String, content: VBoxContainer) -> void:
	var b := Button.new()
	b.text = caption + "   ＋"
	b.custom_minimum_size.y = 44
	b.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	Ledger.button(b)
	b.add_theme_font_size_override("font_size",ScreenFit.font(16))
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(b)
	_body.add_child(content)
	content.hide()
	b.pressed.connect(func():
		content.visible = not content.visible
		Ledger.tab(b,content.visible)
		b.text = caption + ("   －" if content.visible else "   ＋")
		await get_tree().process_frame
		if b.is_inside_tree():
			_scroll.scroll_vertical = roundi(b.position.y))


func _entry(caption: String, value: String) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel",Ledger.row_card(false,7))
	_summary.add_child(panel)
	var row := HBoxContainer.new()
	panel.add_child(row)
	_heading(row, Label.new(),caption,Art.INK,ScreenFit.font(14))
	var amount := Label.new()
	_heading(row,amount,value,Art.TEAL,ScreenFit.font(14))
	amount.size_flags_horizontal = SIZE_SHRINK_END


func _fill_body() -> void:
	var done := int(_stats.get("done", 0))
	var lost := int(_stats.get("lost", 0))
	var rent := int(_stats.get("rent", 0))
	var tax := int(_stats.get("tax", 0))
	_summary.add_theme_constant_override("v_separation",5)
	_summary.add_theme_constant_override("h_separation",7)
	_body.add_child(_summary)
	var accounts: Dictionary = _stats.get("accounts",{})
	_entry("营业额","¥%d" % _stats.get("revenue",0))
	_entry("成交","%d 单" % done)
	_entry("消耗原料","¥%d" % accounts.food if accounts.has("food") else "—")
	_entry("房租","¥%d" % rent)
	_entry("进货净支出","¥%d" % accounts.stock if accounts.has("stock") else "—")
	_entry("当前现金","¥%d" % GameState.money)
	_entry("跑单","%d 单" % lost)
	_entry("快手上菜","%d 单" % int(_stats.get("fast",0)))
	_entry("平均等待","%.1f 秒" % float(_stats.get("avg_wait",0)))
	_entry("上日利润","¥%d" % _stats.get("prev_net",0) if _stats.get("has_prev",false) else "—")
	if _stats.has("service"):
		var summary: Dictionary = _stats.service
		_paragraph("服务 %d 分　·　等不及 %d　婉拒 %d　未交 %d" % [
			summary.quality, maxi(0, lost - int(summary.declined) - int(summary.unfinished)),
			summary.declined, summary.unfinished], D_INK)
	_story()
	var front := _body
	if not _stats.get("branches", []).is_empty():
		_branches = VBoxContainer.new()
		_fold("分店明细 · 各店收支与缺货", _branches)
		_body = _branches
		var service: Dictionary = _stats.get("service", {})
		if service.has("support"):
			_paragraph("亲自参与 %d 单 · 带来 %d%% 的分店客流。参与送餐满 4 单可获得全部带客效果。" % [
				service.get("personal", 0), roundi(service.support * 100)], D_INK)
		for row in _stats.get("branches", []):
			_paragraph("%s · %s ×%d　实收 ¥%d　耗料 ¥%d　工资 ¥%d　租 ¥%d　水电 ¥%d　净利 ¥%d%s" % [row.name, row.dish, row.sold, row.gross, row.food, row.wage, row.rent, row.get("utilities", 0), row.net, "　缺货 %d 份" % row.lost if row.lost else ""], D_INK)
		_body = front
	if _stats.has("feast"):
		_paragraph(GameState.journey.card_text(_stats.feast), D_GOLD)
	if _stats.has("coop"):
		_paragraph(_stats.coop, D_GOLD)
	if _stats.has("chapter"):
		_paragraph(String(_stats.chapter), D_GOLD)
	_fold("逐项收支 · 等待与消耗", _details)
	_body = _details
	# 送错出餐口：菜退回来了、客人还在等，不算丢单但掉了口碑，单独列一行让玩家知道"错在哪"
	var wrong: int = int(_stats.get("wrong", 0))
	if wrong > 0:
		_row("送错口", "%d 次" % wrong, UIStyle.RED)
	_row("平均等待", "%.1f 秒" % float(_stats.get("avg_wait", 0.0)), UIStyle.DIM)
	# 小费（第 57 轮）：快手上菜与连击的赏钱，已经算进上面那个成交额里，只是单独报一笔
	var tips: int = int(_stats.get("tips", 0))
	if tips > 0:
		var fast: int = int(_stats.get("fast", 0))
		var tail := "　快手上菜 %d 单" % fast if fast > 0 else ""
		if int(_stats.get("combo", 0)) >= GameState.COMBO_STEP:
			tail += "　连到 ×%d" % int(_stats.get("combo", 0))
		_row("其中小费", "+¥%d%s" % [tips, tail], UIStyle.GOLD)
	var book: Dictionary = _stats.get("accounts", {})
	if not book.is_empty():
		_row("消耗原料（含损耗）", "-¥%d" % int(book.food), UIStyle.RED)
		if book.bonus:
			_row("额外奖金合计（含特殊日）", "+¥%d" % int(book.bonus), UIStyle.GREEN)
		if book.wages > 0:
			_row("本日工时成本", "-¥%d" % int(book.wages), UIStyle.RED)
		if book.repair > 0:
			_row("维修", "-¥%d" % int(book.repair), UIStyle.RED)
		if book.get("promotion", 0) > 0:
			_row("举办美食节", "-¥%d" % int(book.promotion), UIStyle.RED)
		if book.branches != 0:
			_row("其他分店合计", "%+d 元" % int(book.branches), UIStyle.GOLD)
	_row("房租", "-¥%d" % rent, UIStyle.RED)
	if tax > 0 or GameState.week_day() == 1:
		_row("本周税（%d%%）" % int(GameState.TAX_RATE * 100), "-¥%d" % tax, UIStyle.RED)
	# 特殊日子：今天那个目标算没算数，一句话说清（奖金单列并计入利润）
	var sp: Dictionary = _stats.get("special", {})
	if not sp.is_empty():
		if bool(sp.get("ok", false)):
			_row("特殊日「%s」" % String(sp.get("title", "")),
				"达成　赏钱 +¥%d" % int(sp.get("reward", 0)), UIStyle.GOLD)
		else:
			_row("特殊日「%s」" % String(sp.get("title", "")), "没达成　口碑 -0.05★", UIStyle.RED)
	if not book.is_empty():
		_row("钱包变化（含采购投资）", "%+d 元" % int(book.cash), UIStyle.GOLD)
		_row("进货净支出 / 投资 / 预付工资", "¥%d / ¥%d / ¥%d" % [
			int(book.stock), int(book.capital), int(book.payroll)], UIStyle.DIM)
		_insights(book)
	_row("历史最高", "¥%d" % GameState.best_revenue, UIStyle.DIM)
	_body = front

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	_body.add_child(gap)

	for text in _stats.get("news", []):
		_paragraph(String(text), D_GOLD)
	# 开张头三天的"打烊第一件事"：进货 / 留钱 / 买配方和台子
	_coach_block()

	# 明天那一格单独成块：这是"看完账，知道明天该干什么"的落点
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", Ledger.row_card(false, 12))
	_body.add_child(box)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	box.add_child(inner)
	var head := UIStyle.section("明天", 14)
	head.add_theme_color_override("font_color", D_GOLD)
	inner.add_child(head)
	var tip := Label.new()
	tip.add_theme_font_size_override("font_size", ScreenFit.font(15))
	tip.add_theme_color_override("font_color", D_INK)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(0, 0)
	tip.text = String(GameState.life.day_plan(GameState.day_index).note) + "\n" + _tomorrow_note()
	inner.add_child(tip)


func _insights(book: Dictionary) -> void:
	var best := ""
	var gain := -INF
	for id in book.sold:
		var line: Dictionary = book.sold[id]
		var profit := float(line.price) - float(line.cost)
		if profit > gain:
			gain = profit
			var dish := StationLibrary.find_item(StringName(id))
			best = dish.display_name if dish else String(id)
	if best != "":
		_row("毛利最高 · " + best, "约 ¥%d" % roundi(gain), UIStyle.GREEN)
	for field in ["busy", "discarded", "unsold_raw", "late", "jobs"]:
		var values: Dictionary = book.get(field, {})
		if values.is_empty():
			continue
		var most: String = values.keys().reduce(func(a, b): return a if values[a] >= values[b] else b)
		var titles := {"busy": "最忙工位", "discarded": "丢弃最多", "unsold_raw": "未售耗料最多", "late": "跑单待做最多", "jobs": "员工做得最多"}
		var unit := StationLibrary.find_item(StringName(most))
		var label := unit.display_name if unit else ShopCatalog.station_label(StringName(most)) if ShopCatalog.STATION_NAME.has(StringName(most)) else String(most)
		var suffix := "秒" if field == "busy" else ("份" if field == "unsold_raw" else "次")
		_row(titles[field] + " · " + label, "%.0f %s" % [values[most], suffix], UIStyle.DIM)


func _story() -> void:
	var best: Array = _stats.get("best", [])
	var s := ""
	if best.is_empty():
		s = "今天一单都没成——明天把料备齐，早点开张。"
	else:
		s = "今天卖得最好的是「%s」，一共 %d 份。" % [String(best[0]), int(best[1])]

	var net := int(_stats.get("net", 0))
	var prev := int(_stats.get("prev_net", 0))
	if not bool(_stats.get("has_prev", false)):
		s += " 开张第一天，明天拿今天当尺子。"
	elif net > prev:
		s += " 比昨天多赚 ¥%d。" % (net - prev)
	elif net < prev:
		s += " 比昨天少赚 ¥%d。" % (prev - net)
	else:
		s += " 和昨天一样。"

	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", ScreenFit.font(15))
	l.add_theme_color_override("font_color", D_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(0, 0)
	_body.add_child(l)

	var foot := Control.new()
	foot.custom_minimum_size = Vector2(0, 5)
	_body.add_child(foot)


## 开张头三天的教学块：第 1 天说进货 + 账单、第 2 天打招呼留钱、第 3 天说清要买什么。
## 每块只出现一次（记在 GameState.tips_seen 里，重开这一局才会再说）。
func _coach_block() -> void:
	var pair := _coach_text()
	if pair.is_empty():
		return
	var box := PanelContainer.new()
	var sb := UIStyle.card(Color("fdf3e3"), 14, UIStyle.GOLD, 2, 14)
	box.add_theme_stylebox_override("panel", sb)
	_body.add_child(box)
	_had_coach = true

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 5)
	box.add_child(inner)

	var head := UIStyle.section(String(pair[0]), 14)
	head.add_theme_color_override("font_color", D_GOLD)
	inner.add_child(head)

	var body := Label.new()
	body.add_theme_font_size_override("font_size", ScreenFit.font(15))
	body.add_theme_color_override("font_color", D_INK)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(0, 0)
	body.text = String(pair[1])
	inner.add_child(body)

	# 「直接去那一页」：少一次"进商店再找页签"，第一天的新手不该被页签绊住
	var jumps: Array = pair[2] if pair.size() > 2 else []
	if not jumps.is_empty():
		var foot := HFlowContainer.new()
		foot.add_theme_constant_override("separation", 10)
		inner.add_child(foot)
		for j in jumps:
			var btn := Button.new()
			btn.text = String(j[0])
			btn.focus_mode = Control.FOCUS_ALL
			btn.custom_minimum_size = Vector2(0, 44)
			Ledger.button(btn,true)
			btn.add_theme_font_size_override("font_size",15)
			var tab := int(j[1])
			btn.pressed.connect(func(): _jump_tab(tab))
			foot.add_child(btn)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	_body.add_child(gap)


func _coach_text() -> Array:
	if _day == 1 and GameState.tip_once("day1_shop"):
		SaveManager.save_game()
		var txt: String = "点「进商店」→「进货」页，把明天要用到的料补满（按箱买，一箱 10 份）——箱子空了第二天就开不了工，"
		txt += "客人点单只能看着走。\n"
		txt += "账单也认一下：每天都有一笔房租（明天 ¥%d，第 48 天起固定），每 7 天按这一周营业额的 %d%% 结一次税；"
		txt += "厨房顶栏那行小字一直写着你要交多少。现金付不出来，这一摊就关门了。"
		txt = txt % [GameState.rent_for(), int(GameState.TAX_RATE * 100)]
		return ["打烊第一件事：把料补上", txt, [["直接去进货", 2]]]
	if _day == 2 and GameState.tip_once("day2_save"):
		SaveManager.save_game()
		return ["今晚别把钱花光", "明天还是老样子，但后天起街上就开始点炸鸡块了。\n"
			+ "配方 ¥%d ＋ 一只鸡块箱 ¥%d，加起来不到一百——今晚先把这笔留出来，别一股脑全砸在升级上，"
			% [ShopCatalog.recipe_price(&"nuggets"), ShopCatalog.station_price(&"ChickenBox")]
			+ "到时候买不起配方，客人点了也只能干看着。\n"
			+ "另外记住：每天开张前会先递给你一张「价目表」。原料每天有涨有跌，进货页按当天的价算；"
			+ "每道菜的价能在 ±20% 里调——贵了点的人少、等得也急，便宜了人多可每单薄。"
			+ "整本菜单一起抬价，街上愿意进店的人会更少。"]
	if _day == 3 and GameState.tip_once("day3_buy"):
		SaveManager.save_game()
		return ["明天上新菜：配方 + 台子一起买", "从明天起有人点炸鸡块 ¥19，可你现在还做不出来。\n"
			+ "进商店：「菜谱配方」页买鸡块的配方（¥%d），「工位」页买一只鸡块箱（¥%d）——炸锅还是那一口。"
			% [ShopCatalog.recipe_price(&"nuggets"), ShopCatalog.station_price(&"ChickenBox")]
			+ "两样缺任何一样，那单都只能眼看着走。以后每上一道新菜，都是这副「配方 + 台子」的搭子。",
			[["去买配方", 1], ["去买台子", 0]]]
	return []


## 明天的菜单只看天数，所以这里提醒"多了哪道新菜"和"哪道你还做不出来"
func _tomorrow_note() -> String:
	var fresh: Array[String] = []
	var missing: Array[String] = []
	for it in GameState.day_menu():
		if int(GameState.UNLOCK_DAY.get(it.id, 1)) == GameState.day_index:
			fresh.append(it.display_name)
		if not GameState.can_cook(it.id):
			missing.append(it.display_name)
	var s := ""
	# 明天的账单先报一遍（day_index 已经翻到明天）：前八章租金递增，税每 7 天一次
	s += ("长租已生效，基础房租固定 ¥%d。" if GameState.day_index > GameState.RENT_LAST_RISE else "明天房租 ¥%d。") % GameState.rent_for()
	var pct := int(GameState.TAX_RATE * 100)
	if GameState.is_tax_day():
		s += " 明天要结这一周的税（营业额的 %d%%）。" % pct
	elif GameState.week_day() == 1:
		s += " 这周的税已经结清，新的一周重新攒。"
	else:
		s += " 还有 %d 天结这一周的税（营业额的 %d%%）。" % [GameState.WEEK_DAYS - GameState.week_day(), pct]
	for it in StationLibrary.sellable():
		var day := int(GameState.UNLOCK_DAY.get(it.id, 1))
		if day >= GameState.day_index and day <= GameState.day_index + 2 and GameState.missing_cost(it.id) > 0:
			s += "\n第 %d 天%s %s，设备配方还需 ¥%d，另备原料钱。" % [day, "可选" if StationLibrary.is_snack(it.id) else "上新", it.display_name, GameState.missing_cost(it.id)]
	# 教练块刚刚已经把"明天上新菜 / 你还做不出来"讲透了，这块就不重复
	if _had_coach:
		return s
	if not fresh.is_empty():
		s += "明天客人会点新菜：%s。" % "、".join(fresh)
	if not missing.is_empty():
		s += " 还有「%s」你现在做不出来——去商店补配方和台子。" % "、".join(missing)
	if s.is_empty():
		s = "今天的菜你都做得出来，明天照旧。"
	return s


func _paragraph(text: String, ink: Color) -> void:
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", ink)
	_body.add_child(label)


func _row(key: String, value: String, color: Color) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	_body.add_child(h)

	var k := Label.new()
	k.text = key
	k.add_theme_font_size_override("font_size", ScreenFit.font(16))
	k.add_theme_color_override("font_color", D_DIM)
	k.size_flags_horizontal = SIZE_EXPAND_FILL
	k.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(k)

	var v := Label.new()
	v.text = value
	v.add_theme_font_size_override("font_size", ScreenFit.font(17))
	v.add_theme_color_override("font_color", _dk(color))
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(v)

	var sep := UIStyle.hairline(100, 0.10, D_EDGE)
	sep.custom_minimum_size = Vector2(0, 1)
	_body.add_child(sep)


## 收支明细使用对比更高的文字颜色。
func _dk(c: Color) -> Color:
	if c == UIStyle.INK:
		return D_INK
	if c == UIStyle.DIM:
		return D_DIM
	if c == UIStyle.GOLD:
		return D_GOLD
	if c == UIStyle.RED:
		return D_RED
	if c == UIStyle.GREEN:
		return D_GREEN
	return c


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_R:
		get_viewport().set_input_as_handled()
		_go_shop()


func _go_shop() -> void:
	if _next:
		_next.disabled = true
	Sfx.play(&"ui", -8.0)
	shop_pressed.emit()


## 教练块上的「直接去进货 / 去买配方」：跳过商店首页，直接落到那一页
func _jump_tab(tab: int) -> void:
	Sfx.play(&"ui", -8.0)
	shop_tab_pressed.emit(tab)

