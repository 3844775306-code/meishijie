extends Control
const Ledger := preload("res://ui/ledger_style.gd")
const Art := preload("res://ui/journey_style.gd")
## 采购、菜单、店务、账本共用滚动区与订单数据。窄屏先选分组，九个页面仍用原有存档序号。
signal next_day_pressed
signal menu_pressed
signal resume_pressed

const TABS := ["工位升级", "菜谱配方", "进货", "人手", "经营", "套餐", "街坊", "复盘", "街区"]
const GROUPS := ["备货", "菜单", "店务", "账本"]
const PAGES := [[2, 0, 1], [4, 5], [3, 6, 8], [7]]
const COLS := 4
var main: Node
var _tab := 0
var _day := 1
var _stats: Dictionary
var _live := false
var _player: Node
var meal_page := 0
var staff_detail := -1
var map_slot := 0
var cargo := 0
var _money := Label.new()
var _crest := TextureRect.new()
var _title := Label.new()
var _sum := Label.new()
var _list := VBoxContainer.new()
var _scroll := preload("res://ui/paged_scroll.gd").new()
var _budget := Label.new()
var _foot_hint := Label.new()
var _tabs: Array[Button] = []
var _groups: Array[Button] = []
var _next := Button.new()
var _menu := Button.new()
var _sheet := Panel.new()
var _band := Panel.new()
var _group := 0
var _offsets := {}
var _restore_scroll := -1
var _shown := false
var _focus_key := ""
var _selling := &""
var _generation := 0
var _marker := -1
var grouped := false
var _wide := false
var _categories := BoxContainer.new()
var _category := 0
var _purchase := Button.new()
var _description := Label.new()
var _selected: Button
var _order := Callable()
var _catalog_grid: GridContainer
var inner_width := 1100.0


func _ready() -> void:
	add_to_group(&"focus_scope")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	GameState.shop_changed.connect(_refresh_lists)
	ScreenFit.changed.connect(_layout)
	ScreenFit.input_changed.connect(_refresh_header)


func open(stats: Dictionary, live := false, tab := -1) -> void:
	_stats = stats
	map_slot = GameState.district.active
	_day = GameState.day_index
	_live = live
	GameState.price_markup = GameState.PRICE_LIVE if live else 1.0
	GameState.visited_shop = true
	_shown = true
	show()
	ScreenFit.release_inputs.emit()
	_player = main.get_node_or_null("Player") if main else null
	if _player:
		_player.set_physics_process(false)
		_player.set_process(false)
	_tab = clampi(tab, 0, _tabs.size() - 1) if tab >= 0 else (2 if live else 0)
	_layout()
	_tabs[_tab].grab_focus()
	if not Settings.low_motion:
		modulate.a = 0.55
		create_tween().tween_property(self, "modulate:a", 1, 0.14)


func _p(base: int) -> int:
	return GameState.shop_price(base)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Ledger.DIM
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(dim)
	_sheet.name = "Sheet"
	_sheet.add_theme_stylebox_override("panel", Ledger.sheet(15))
	add_child(_sheet)
	_band.add_theme_stylebox_override("panel",Art.tile(Art.JADE))
	_sheet.add_child(_band)
	_crest.texture = Art.mark(Art.COMPASS)
	_crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_crest.mouse_filter = MOUSE_FILTER_IGNORE
	_sheet.add_child(_crest)
	for l in [_title, _sum, _money, _budget, _foot_hint]:
		l.clip_text = true
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.mouse_filter = MOUSE_FILTER_IGNORE
		l.add_theme_color_override("font_color", Color("fff6e5"))
		_sheet.add_child(l)
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money.add_theme_color_override("font_color", Color("ffcf73"))
	_budget.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_foot_hint.add_theme_color_override("font_color", UIStyle.DIM)
	_foot_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for i in GROUPS.size():
		var b := Button.new()
		b.text = GROUPS[i]
		b.name = "Group%d" % i
		b.pressed.connect(func(): _show_tab(PAGES[i][0]))
		_sheet.add_child(b)
		_groups.append(b)
	for i in TABS.size():
		var b := Button.new()
		b.name = "Tab%d" % i
		b.text = TABS[i]
		b.pressed.connect(_show_tab.bind(i))
		_sheet.add_child(b)
		_tabs.append(b)
	_categories.vertical = true
	_sheet.add_child(_categories)
	for caption in ["全部", "料箱", "机器", "小吃摊", "设施"]:
		var key := _categories.get_child_count()
		var filter := Button.new()
		filter.text = caption
		filter.pressed.connect(_filter_station.bind(key))
		_categories.add_child(filter)
	Ledger.sidebar(_categories,true)
	_categories.add_theme_constant_override("separation",4)
	for filter in _categories.get_children():
		filter.custom_minimum_size.y = 44
	_scroll.get_v_scroll_bar().value_changed.connect(func(_y):
		if _categories.visible and is_instance_valid(_selected):
			var view := _scroll.get_global_rect()
			if not view.intersects(_selected.get_global_rect()):
				_style_offer(_selected,false)
				_clear_offer())
	_description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description.add_theme_color_override("font_color",Art.INK)
	_description.add_theme_constant_override("line_spacing",0)
	_sheet.add_child(_description)
	_sheet.add_child(_purchase)
	_purchase.pressed.connect(_buy_selected)
	_scroll.name = "Catalog"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_sheet.add_child(_scroll)
	_list.add_theme_constant_override("separation", 10)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_scroll.rail.visibility_changed.connect(func():
		_foot_hint.visible = not _categories.visible and _sheet.size.x > 625 and not _scroll.rail.visible)
	_menu.text = "主菜单"
	_menu.pressed.connect(func(): menu_pressed.emit())
	_next.pressed.connect(_on_next)
	_sheet.add_child(_menu)
	_sheet.add_child(_next)


func _at(c: Control, x: float, y: float, w: float, h: float, fs := 16) -> void:
	c.position = Vector2(x, y)
	c.add_theme_font_size_override("font_size", fs)
	c.size = Vector2(w, h)


func _layout() -> void:
	if not _shown:
		return
	var available := ScreenFit.safe.size / ScreenFit.unit
	var border := 6.0 if ScreenFit.compact else 16.0
	var extent := (available - Vector2.ONE * 2 * border).min(Vector2(1210, 902)).max(Vector2(286, 270))
	ScreenFit.center(_sheet, extent, ScreenFit.unit, border)
	_wide = extent.x >= 705 and extent.y >= 354
	grouped = extent.x < 608 or (Settings.text_step > 0 and extent.x < 645)
	var w := extent.x
	var h := extent.y
	var short := h < 520
	var pad := 13.0 if grouped or w < 940 else 22.0
	var head := (52.0 if short else 84.0) if _wide else (41.0 if short else 74.0)
	_band.size = Vector2(w, head)
	var first := 10.0 if short else 16.0
	_crest.visible = w>=580
	_at(_crest,first,3,32,32)
	var start := first+(37 if _crest.visible else 0)
	_at(_title, start, 2, w * 0.63 - start, 36, mini(ScreenFit.font(20), 16 if w < 530 else 23))
	_at(_money, w * 0.63, 1, w * 0.37 - first, 38, 20 if w < 520 else 24)
	_sum.visible = not short and w >= 595
	_budget.visible = not short
	_at(_sum, first, 48 if _wide else 37, w - 300, 30, 14)
	_at(_budget, maxf(0, w - 285), 48 if _wide else 37, minf(w, 285) - first, 30, 14)
	_at(_menu, pad, h - 54, 112 if w >= 470 else 90, 46, 16)
	var next_width := minf(236 if w>=650 else 140, w - 2 * pad - (128 if w >= 470 else 100))
	_at(_next, w - pad - next_width, h - 54, next_width, 46, 17)
	_foot_hint.visible = w > 625 and not _scroll.rail.visible
	_at(_foot_hint, pad + 127, h - 57, maxf(0, w - 2 * pad - 143 - next_width), 51, 14)
	var top := head + 5
	var groups_w := (w - 2 * pad - 15) / 4.0
	for i in _groups.size():
		_groups[i].visible = grouped
		_at(_groups[i], pad + (groups_w + 5) * i, top, groups_w, 44, 16)
	if grouped:
		top += 48
	if not _wide:
		top += 50
	_at(_scroll, pad, top, w - pad * 2, maxf(48, h - top - 59))
	var nav_width := minf(360, _next.position.x - _menu.get_rect().end.x - 16)
	var dock := Rect2(_menu.get_rect().end.x + 8 + maxf(0, (_next.position.x - _menu.get_rect().end.x - 16 - nav_width) / 2), h - 55, nav_width, 48)
	_scroll.dock_at(_sheet, dock if nav_width >= 178 else Rect2())
	inner_width = _scroll.size.x - 6.0
	_refresh_header()
	_style_button(_menu, false, 16)
	_style_button(_next, true, 17)
	_show_tab(_tab)


# 横屏保留全部商店入口，工位分类和翻页不挤占商品行。
func _wide_layout(w: float, h: float, pad: float) -> void:
	var catalog := _categories.visible
	_crest.visible = w >= 940
	var x := 48 if _crest.visible else 10
	_at(_title,x,4,165-x,44,14)
	_at(_money,w-92,4,82,44,18)
	var gap := 4
	var span := floorf((w-260-gap*8)/9.0)
	var left := 164.0
	for i in [0,1,2,4,5,3,6,8,7]:
		_tabs[i].show()
		_tabs[i].text = ["工位","配方"][i] if i<2 and span<85 else TABS[i]
		_at(_tabs[i],left,4,span,44,14)
		left += span+gap
	var top := _band.size.y + 6
	_categories.position = Vector2(pad,top)
	_categories.size = Vector2(100,h-top-60)
	var start := pad + (109 if catalog else 0)
	_scroll.position = Vector2(start,top)
	_scroll.size = Vector2(w-pad-start,h-top-60)
	_list.add_theme_constant_override("separation",7)
	inner_width = _scroll.size.x-4
	_at(_menu,pad,h-53,78,44,14)
	_at(_next,w-pad-120,h-53,120,44,14)
	_at(_purchase,_next.position.x-111,h-53,104,44,14)
	var end := _purchase.position.x if catalog else _next.position.x
	var nav := (208.0 if w<860 else 266.0) if catalog else 320.0
	_scroll.dock_at(_sheet,Rect2(end-nav-7,h-55,nav,48))
	_at(_description,pad+86,h-59,end-nav-pad-101,56,13 if w>=792 else 12)
	_foot_hint.visible = not catalog and not _scroll.rail.visible


func _filter_station(index: int) -> void:
	_category = index
	_restore_scroll = 0
	_refresh_lists()


func _offer(title: String, desc: String, price: String, action: String, enabled: bool,
		badge: String, note: String, tex: Texture2D, buy: Callable) -> PanelContainer:
	var holder := PanelContainer.new()
	holder.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	holder.size_flags_horizontal = SIZE_EXPAND_FILL
	var item := Ledger.catalog_item(title, badge if badge!="" else desc, price, tex)
	holder.add_child(item)
	item.custom_minimum_size.y = clampf(floorf((_scroll.size.y-16)/3),70,106)
	var info := title+" · "+desc
	if badge!="": info += "  "+badge
	if note!="": info += "\n"+note.replace("要用它的","").replace("配方还没买","配方未购")
	item.accessibility_description = info
	var choose := _select_offer.bind(item, info, action, price, enabled, buy)
	item.pressed.connect(choose)
	_style_offer(item,false)
	return holder


func _style_offer(item: Button, active: bool) -> void:
	Ledger.button(item,active,Ledger.Kind.DISH)
	UIStyle.fit_button(item,14,item.custom_minimum_size.y,7)


func _clear_offer() -> void:
	_purchase.hide()
	_description.hide()
	_selected = null
	_order = Callable()


func _select_offer(item: Button, info: String, action: String, price: String, enabled: bool, buy: Callable) -> void:
	if is_instance_valid(_selected):
		_style_offer(_selected,false)
	_selected = item
	_style_offer(item,true)
	_description.text = info
	_description.show()
	_order = buy if enabled else Callable()
	_purchase.text = action+" "+price if enabled else (price if action.is_empty() else "余额不足")
	_purchase.disabled = not enabled
	_style_button(_purchase,enabled,14)
	_purchase.show()


func _buy_selected() -> void:
	if _order.is_valid() and is_instance_valid(_selected) and _selected.is_visible_in_tree():
		_order.call()


func _tabs_geometry(y: float, pad: float, w: float) -> void:
	for group in PAGES.size():
		if _tab in PAGES[group]:
			_group = group
	var visible_tabs: Array = PAGES[_group] if grouped else [0, 1, 2, 4, 5, 3, 6, 8, 7]
	for i in _tabs.size():
		_tabs[i].visible = visible_tabs.has(i)
		_tabs[i].text = ["工位", "配方"][i] if i < 2 and not grouped and w < 940 else TABS[i]
	var gap := 5.0
	var span := (w - pad * 2 - (visible_tabs.size() - 1) * gap - (0 if grouped else 21)) / visible_tabs.size()
	var x := pad
	for i in visible_tabs:
		if not grouped and i in [4, 3, 7]:
			x += 7
		_at(_tabs[i], x, y, span, 44, 16)
		x += span + gap


func _style_button(b: Button, on: bool, fs: int) -> void:
	b.clip_text = true
	if _tabs.has(b) or _groups.has(b):
		Ledger.tab(b,on)
	else:
		Ledger.button(b,on)
	b.add_theme_font_size_override("font_size",fs)
	for key in ["normal", "pressed", "hover", "disabled"]:
		b.get_theme_stylebox(key).set_content_margin_all(4)


func _on_next() -> void:
	if _live:
		Sfx.play(&"ui", -8.0)
		resume_pressed.emit()
		return
	next_day_pressed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.is_action_pressed("ui_cancel") and _selling != &"":
		_selling = &""
		_refresh_lists()
	elif _live and (event.keycode == KEY_B or event.is_action_pressed("ui_cancel")):
		_on_next()
	else:
		return
	get_viewport().set_input_as_handled()


func _refresh_header() -> void:
	if not _shown:
		return
	var rev := int(_stats.get("revenue", 0))
	var done := int(_stats.get("done", 0))
	var lost := int(_stats.get("lost", 0))
	_money.text = "¥%d" % GameState.money
	_sum.text = "营业额 ¥%d  ·  成交 %d 单  ·  跑单 %d 单  ·  租金 ¥%d" % [rev, done, lost, GameState.rent_for()]
	if _live:
		_title.text = "营业中 · 加价 20%" if grouped else "第 %d 天 · 营业中加价 20%%" % _day
		_next.text = "继续营业" if ScreenFit.touch else "继续营业  B"
		_foot_hint.text = "进货按当前价结算，记得留足房租和工钱。"
	else:
		_title.text = "第 %d 天 · 打烊了" % maxi(_day - 1, 1)
		_next.text = "开第 %d 天" % _day + ("" if ScreenFit.touch else "  R")


func _show_tab(i: int) -> void:
	if _tab != i:
		_offsets[_tab] = _scroll.scroll_vertical
		_restore_scroll = int(_offsets.get(i, 0))
		_selling = &""
		_focus_key = ""
		_marker = -1
	_tab = clampi(i, 0, _tabs.size() - 1)
	if not _live and GameState.shop_tab != _tab:
		GameState.shop_tab = _tab
		SaveManager.save_game()
	var w := _sheet.size.x
	var pad := 13.0 if grouped or w < 940 else 22.0
	_categories.visible = _wide and _tab == 0
	_clear_offer()
	if _wide:
		_wide_layout(w,_sheet.size.y,pad)
	else:
		_tabs_geometry(_scroll.position.y - 50, pad, w)
	for j in _groups.size():
		_style_button(_groups[j], j == _group, ScreenFit.font(15))
	for k in _tabs.size():
		_style_button(_tabs[k], k == _tab, mini(18, ScreenFit.font(14 if _wide else (15 if grouped else 16))))
	_refresh_lists()


func _remember_focus() -> void:
	var c := get_viewport().gui_get_focus_owner()
	if c and _list.is_ancestor_of(c):
		_marker = _list.find_children("*", "Button", true, false).find(c)
	else:
		_marker = -1


func _restore_position(seq: int, y: int, key: String, index: int) -> void:
	await get_tree().process_frame
	if seq != _generation or not is_inside_tree():
		return
	_scroll.scroll_vertical = y
	var buttons := _list.find_children("*", "Button", true, false)
	var target: Button
	if key != "":
		var row := _list.find_child(key, true, false)
		if row:
			target = row.find_child("More" if _selling != &"" else "Buy", true, false)
			if not target or target.disabled:
				target = row.find_child("More", true, false)
	elif index >= 0 and index < buttons.size():
		target = buttons[index]
	if is_instance_valid(target) and not target.disabled and target.is_visible_in_tree():
		target.grab_focus()
		_scroll.ensure_control_visible(target)


func _refresh_lists() -> void:
	if not _shown:
		return
	_money.text = "¥%d" % GameState.money
	var hold := GameState.crew.reserve_cash()
	var free := GameState.money - hold
	_budget.text = "预留 ¥%d　%s ¥%d" % [hold, "尚缺" if free < 0 else "可用", absi(free)]
	_budget.add_theme_color_override("font_color", Color("ffaaa2") if free < 0 else Color("ffeab7"))
	if not _live:
		_foot_hint.text = "%s · %s" % [GameState.district.SITES[GameState.district.active].name, GameState.life.day_plan(_day).note]
	if _restore_scroll < 0:
		_remember_focus()
	if _categories.visible:
		_clear_offer()
	var offset := _scroll.scroll_vertical if _restore_scroll < 0 else _restore_scroll
	_restore_scroll = -1
	_generation += 1
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	match _tab:
		0: _fill_stations()
		1: _fill_recipes()
		2: _fill_stock()
		3: _fill_staff()
		_:
			var planner := preload("res://ui/shop_planner.gd").new()
			_list.add_child(planner)
			planner.fill(self, _tab)
	_restore_position(_generation, offset, _focus_key, _marker)
	_focus_key = ""


func _fill_stations() -> void:
	if _categories.visible:
		_catalog_grid = _new_grid(4,7)
		_catalog_grid.columns = clampi(int((inner_width + 7) / (204 + Settings.text_step * 16)),2,4)
		_catalog_grid.add_theme_constant_override("v_separation", 7)
		_list.add_child(_catalog_grid)
		for i in _categories.get_child_count():
			_style_button(_categories.get_child(i),i==_category,ScreenFit.font(14))
	for i in ShopCatalog.STATION_GROUPS.size():
		if _categories.visible and _category != 0 and _category != i+1:
			continue
		var group: Array = ShopCatalog.STATION_GROUPS[i]
		var row := _catalog_grid if _categories.visible else _new_grid()
		if not _categories.visible:
			_list.add_child(_group_head(String(group[0]), (group[1] as Array).size()))
			_list.add_child(row)
		for raw in group[1]:
			row.add_child(_station_card(StringName(String(raw))))
			if raw == "Tray" and GameState.can_buy_tray():
				var price := _p(ShopCatalog.station_price(&"Tray"))
				if _categories.visible:
					row.add_child(_offer("增购托盘","放在另一处，共用升级","¥%d" % price,"再买一只",
						GameState.money>=price,"已有 %d/%d 只" % [GameState.tray_count,GameState.TRAY_MAX],"",
						preload("res://assets/textures/st_tray.png"),_on_buy_station.bind(&"Tray")))
					continue
				var extra := _card("增购托盘", "放在另一处，共用升级", "¥%d" % price, "再买一只",
					GameState.money >= price, "已有 %d/%d 只" % [GameState.tray_count, GameState.TRAY_MAX], "")
				extra.find_child("Buy", true, false).pressed.connect(_on_buy_station.bind(&"Tray"))
				row.add_child(extra)


## 这台子现在买了有没有用：只要有一道"已经买了配方"的菜要用到它，就算有用。
## 用不上就别装哑巴——卡片上直接说差哪道配方（用户提的：别让人白花钱买台子/箱子）。
func _station_note(name: StringName) -> String:
	var first := ""
	for p in StationLibrary.sellable():
		var uses: Array = GameState.STATIONS_OF.get(p.id, [])
		if not uses.has(String(name)):
			continue
		if GameState.owns_recipe(p.id):
			return ""
		if first == "":
			first = p.display_name
	if first == "":
		return ""
	return "要用它的「%s」配方还没买" % first


## 一行卡片用的小网格（每行最多 cols 张）。人手页只有四张卡，摆成两列大卡才不空
func _new_grid(cols := COLS, sep := 10) -> GridContainer:
	var g := GridContainer.new()
	var target := 242 + Settings.text_step * 23
	g.columns = clampi(floori((inner_width + sep) / float(target + sep)), 1, cols)
	g.add_theme_constant_override("h_separation", sep)
	g.add_theme_constant_override("v_separation", 12)
	return g


## 分节标题（第 50 轮改）：左边一根金色短竖条 + 深可可粗字 + 这一组有几件，
## 右边拉一条淡线到卡片边缘。上一版是一颗金点配疏字，字号小、颜色浅，
## 一屏四个段落标题看着像卡片的注释；现在改成"章节"的份量。
func _group_head(text: String, count := -1) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 32)
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tick := Panel.new()
	tick.custom_minimum_size = Vector2(4, 17)
	tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tick.add_theme_stylebox_override("panel", UIStyle.card(UIStyle.GOLD, 2, Color(0, 0, 0, 0), 0, 0))
	row.add_child(tick)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", ScreenFit.font(16))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.add_theme_color_override("font_color", Art.TEAL)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	if count >= 0:
		var c := Label.new()
		c.text = "%d 件" % count
		c.add_theme_font_size_override("font_size", 12)
		c.add_theme_color_override("font_color", UIStyle.DIM)
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(c)
	var line := UIStyle.hairline(0.0, 0.38)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	return row


func _station_card(name: StringName) -> PanelContainer:
	var owned := GameState.owns_station(String(name))
	var lv := GameState.level_of(String(name))
	var price := _p(ShopCatalog.station_price(name))
	var up := _p(ShopCatalog.upgrade_price(name, lv))
	var desc := ShopCatalog.station_desc(name)
	var title := ShopCatalog.station_label(name)
	var right := ""
	var action := ""
	var enabled := false
	if not owned:
		right = "¥%d" % price
		action = "买下"
		enabled = GameState.money >= price
	elif ShopCatalog.upgradable(name) and lv < ShopCatalog.MAX_LEVEL:
		right = "¥%d" % up
		action = "升级"
		enabled = GameState.money >= up
	else:
		right = "已满级" if ShopCatalog.upgradable(name) else "已装好"
		action = ""
	var badge := ""
	if owned and String(name) == "Tray":
		badge = "已有 %d/%d 只，能搬" % [GameState.tray_count, GameState.TRAY_MAX]
	if owned and ShopCatalog.upgradable(name):
		badge = "Lv%d %s" % [lv, "★".repeat(lv - 1)]
	if owned and ShopCatalog.PERKS.has(String(name)):
		desc = ("下级 · " if lv < 3 else "") + String(ShopCatalog.PERKS[String(name)][mini(lv - 1, 1)])
		if name == &"Tray":
			badge = "Lv%d · %d/%d 只" % [lv, GameState.tray_count, GameState.TRAY_MAX]
	# 已装好的料箱补一行"库里还剩几个"：卡片下半截不然是空的，而且这是玩家最关心的数
	var box_name := ShopCatalog.box_tex_name(name)
	if owned and badge == "" and box_name != "":
		badge = "库里 ×%d" % GameState.stock_of(StringName(box_name))
	var note := "" if owned or action == "" else _station_note(name)
	# 每台工位都配自己的图（第 51 轮）：以前只有料箱有图，切板 / 烤台 / 炒锅全是白底三行字，
	# 十几张卡摆在一起只能一行一行读字；现在一只箱子/一台机器长什么样，扫一眼就分得出来
	var tex_name := ShopCatalog.station_tex_name(String(name))
	var tex: Texture2D = null
	var tint := Color(1, 1, 1)
	if tex_name != "":
		tex = load("res://assets/textures/%s.png" % tex_name) as Texture2D
	if String(name).ends_with("Cart"):
		tex = preload("res://core/snack_art.gd").icon(String(name))
	if name == &"OnionBox":
		tex = _crate_tex(&"onion_raw")
	if _categories.visible:
		var buy := _on_upgrade.bind(name) if owned else _on_buy_station.bind(name)
		return _offer(title,desc,right,action,enabled,badge,note,tex,buy)
	var card := _card(title, desc, right, action, enabled, badge, note,
		"owned" if owned else "", tex, tint)
	if action != "":
		var btn: Button = card.find_child("Buy", true, false)
		if owned:
			btn.pressed.connect(func(): _on_upgrade(name))
		else:
			btn.pressed.connect(func(): _on_buy_station(name))
	elif desc == "":
		pass
	return card


func _on_buy_station(name: StringName) -> void:
	Sfx.play(&"ui", -12.0)
	var tray := String(name) == "Tray"
	var ok := false
	if tray and GameState.owns_station("Tray"):
		ok = GameState.buy_tray()          # 第二、第三只托盘
	else:
		ok = GameState.buy_station(String(name))
	if ok:
		Sfx.play(&"coin", -10.0, 0.94)
		# 托盘跟别的台子不一样：买完直接进手，摆哪一格由玩家自己挑
		if tray and main != null:
			var acts := main.get_node_or_null("Actions")
			if main.has_method("_ensure_trays"):
				main.call("_ensure_trays")   # 第二、三只是现造的节点
			var nm := "Tray" if GameState.tray_count <= 1 else "Tray%d" % GameState.tray_count
			var node := main.get_node_or_null("Stations/" + nm)
			if acts and node:
				if not acts.call("take_station_in_hand", node):
					acts.park_station(node)
		SaveManager.save_game()


func _on_upgrade(name: StringName) -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.upgrade_station(String(name)):
		Sfx.play(&"coin", -9.0, 1.14)
		SaveManager.save_game()


# ---------------------------------------------------------------- 菜谱分页

func _fill_recipes() -> void:
	var dishes: Array[ItemDef] = []
	for it in StationLibrary.sellable():
		dishes.append(it)
	dishes.sort_custom(func(a: ItemDef, b: ItemDef) -> bool:
		var da := int(GameState.UNLOCK_DAY.get(a.id, 1))
		var db := int(GameState.UNLOCK_DAY.get(b.id, 1))
		if da == db:
			return a.price < b.price
		return da < db)
	var row := _new_grid()
	_list.add_child(row)
	for it in dishes:
		row.add_child(_recipe_card(it))


func _recipe_card(it: ItemDef) -> PanelContainer:
	var id: StringName = it.id
	var owned := GameState.owns_recipe(id)
	var day := int(GameState.UNLOCK_DAY.get(id, 1))
	var price := _p(ShopCatalog.recipe_price(id))
	var desc := ShopCatalog.recipe_note(id)
	var margin := GameState.sell_price(it) - GameState.ledger.dish_cost(it)
	var right := ""
	var action := ""
	var enabled := false
	var badge := ""
	if owned:
		badge = ("已停售" if GameState.plan.paused.has(String(id)) else "已上架") + " · 每份毛利 ¥%.1f" % margin
		# 买是买了，台子不齐照样做不出来 —— 卡片上直接写差什么
		var missing: Array[String] = []
		for n in GameState.STATIONS_OF.get(id, []):
			if not GameState.owns_station(String(n)):
				missing.append(ShopCatalog.station_label(StringName(String(n))))
		if missing.is_empty():
			right = "能做"
		else:
			right = "差：" + "、".join(missing.slice(0, 2))
			if missing.size() > 2:
				right += " 等 %d 台" % missing.size()
	elif _day < day:
		right = "第 %d 天开卖" % day
		badge = "每份毛利 ¥%.1f" % margin
	else:
		right = "¥%d" % price
		badge = "每份毛利 ¥%.1f" % margin
		action = "买配方"
		enabled = GameState.money >= price
	var card := _card("%s  ¥%d" % [it.display_name, GameState.sell_price(it)], desc, right, action, enabled, badge, "", "owned" if owned else "",
		it.icon)
	if action != "":
		var btn: Button = card.find_child("Buy", true, false)
		btn.pressed.connect(func(): _on_buy_recipe(id))
	return card


func _on_buy_recipe(id: StringName) -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.buy_recipe(id):
		Sfx.play(&"coin", -9.0, 1.0)
		SaveManager.save_game()


# ---------------------------------------------------------------- 进货分页

func _fill_stock() -> void:
	var items := GameState.unlocked_ingredients()
	if items.is_empty():
		_list.add_child(_group_head("先把配方买下来，这里才会列出它要的原料"))
		return
	var row := _new_grid()
	_list.add_child(row)
	for it in items:
		row.add_child(_stock_card(it))


func _stock_card(it: ItemDef) -> PanelContainer:
	return _crate_card(it)


## 进货和卖回分两步。价格、退款都取自 GameState，这里只展示交易后的余额。
func _crate_card(it: ItemDef) -> PanelContainer:
	var today := GameState.crate_price_today(it.id)
	var price := _p(today)
	var have := GameState.stock_of(it.id)
	var back := GameState.crate_sell_price(it.id)
	var boxes := GameState.crate_sellable(it.id)
	var able := GameState.money >= price
	var card := _paper(have > 0)
	card.name = "Crate_%s" % it.id
	var box := _box(card)
	var top := _line(box)
	_image(top, _crate_tex(it.id), 48)
	var desc := _box(top)
	_text(desc, "%s · 存 %d" % [it.display_name, have], UIStyle.INK, 17)
	_text(desc, "%d 份/箱%s" % [it.crate_size, _vol_tag(it.crate_price(), today)], UIStyle.DIM, 13)
	var more := _action(top, "More", "收起" if _selling == it.id else "更多", false)
	more.custom_minimum_size = Vector2(52, 44)
	more.pressed.connect(func():
		_selling = &"" if _selling == it.id else it.id
		_focus_key = card.name
		_refresh_lists())
	var bottom := _line(box)
	var text := "箱价 ¥%d  ·  余 ¥%d" % [price, GameState.money - price] if able else "箱价 ¥%d  ·  差 ¥%d" % [price, price - GameState.money]
	_text(bottom, text, UIStyle.PRICE if able else UIStyle.DANGER, 14)
	var buy := _action(bottom, "Buy", "进一箱", true)
	buy.disabled = not able
	buy.pressed.connect(func():
		_focus_key = card.name
		_on_buy_crate(it.id))
	if _selling == it.id:
		var rule := _crate_note(it.id)
		if not rule.is_empty():
			_text(box, rule, UIStyle.PRICE, 14)
		var sell_line := _line(box)
		_text(sell_line, "可退 %d 箱 · 每箱 ¥%d" % [boxes, back] if boxes else "还差 %d 份凑整箱" % (it.crate_size - have), UIStyle.DIM, 14)
		var sell := _action(sell_line, "Sell", "卖回一箱", false)
		sell.disabled = boxes < 1
		sell.pressed.connect(func():
			_focus_key = card.name
			_selling = &""
			_on_sell_crate(it.id))
	return card


func _paper(owned: bool) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", Ledger.row_card(owned, 8))
	return card


func _box(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	parent.add_child(box)
	return box


func _line(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	return row


func _image(parent: Control, tex: Texture2D, side: float, tint := Color.WHITE) -> void:
	if not tex:
		return
	var icon := TextureRect.new()
	icon.texture = tex
	icon.custom_minimum_size = Vector2.ONE * side
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = SIZE_SHRINK_CENTER
	icon.modulate = tint
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(icon)


func _text(parent: Control, text: String, color: Color, fs: int) -> Label:
	var l := Label.new()
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", ScreenFit.font(fs))
	l.add_theme_color_override("font_color", UIStyle.INK if color == UIStyle.DIM and Settings.strong_contrast else color)
	l.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _action(parent: Control, node_name: String, text: String, primary: bool) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = Vector2(maxf(82, text.length() * ScreenFit.font(15) + 15), 44)
	b.size_flags_vertical = SIZE_SHRINK_CENTER
	_style_button(b, primary, ScreenFit.font(15))
	parent.add_child(b)
	return b


func _card(title: String, desc: String, right: String, action: String, enabled: bool,
		badge: String, note := "", look := "", tex: Texture2D = null, tint := Color.WHITE, icon_size := 50.0) -> PanelContainer:
	var owned := look == "owned"
	var card := _paper(owned)
	var box := _box(card)
	var head := _line(box)
	_image(head, tex, icon_size, tint)
	var info := _box(head)
	_text(info, title, UIStyle.INK, 17)
	if not badge.is_empty():
		_text(info, badge, UIStyle.READY if owned else UIStyle.PRICE, 14)
	if not desc.is_empty():
		var note_label := _text(box, desc, UIStyle.DIM, 14)
		note_label.size_flags_vertical = SIZE_EXPAND_FILL
	if not note.is_empty():
		_text(box, note, UIStyle.DANGER, 13)
	var row := _line(box)
	_text(row, right, UIStyle.PRICE if action != "" else (UIStyle.READY if owned else UIStyle.DIM), 16)
	if action != "":
		var b := _action(row, "Buy", action, true)
		b.disabled = not enabled
	return card


func _ui_tex(name: String) -> Texture2D:
	return load("res://assets/textures/%s.png" % name) as Texture2D


## 料箱图：st_box_<id>.png；洋葱没有就借生菜箱（调用处会调紫）
func _crate_tex(id: StringName) -> Texture2D:
	var path := "res://assets/textures/st_box_%s.png" % id
	if id in [&"onion_raw", &"onion"]:
		return preload("res://core/snack_art.gd").icon("onion_box")
	if not ResourceLoader.exists(path):
		path = "res://assets/textures/item_%s_raw.png" % id
	if not ResourceLoader.exists(path):
		var it := StationLibrary.find_item(id)
		return it.icon if it else null
	return load(path)


## 今天这箱比基准贵还是便宜（涨跌看不出方向，玩家就没法挑日子进货）
func _vol_tag(base: int, today: int) -> String:
	if today == base:
		return ""
	var pct := int(round(absf(float(today - base)) / float(maxi(base, 1)) * 100.0))
	if pct <= 0:
		return ""
	return "，今天贵 %d%%" % pct if today > base else "，今天便宜 %d%%" % pct


## 这箱料现在买了有没有用：只要有一道"已经买了配方"的菜要用到它，就算有用。
## 没买配方就先提醒一句——进的料也只能在箱子里躺着（用户提的那条）。
func _crate_note(id: StringName) -> String:
	var earliest := 999
	for p in StationLibrary.sellable():
		if not StationLibrary.inputs_of(p).has(id):
			continue
		if GameState.owns_recipe(p.id):
			return ""
		earliest = mini(earliest, int(GameState.UNLOCK_DAY.get(p.id, 1)))
	if earliest == 999:
		return "眼下没有菜谱用它"
	if earliest > _day:
		return "第 %d 天才有客人点它" % earliest
	return "用到它的配方还没买，进了只能囤着"


func _on_buy_crate(id: StringName) -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.buy_crate(id):
		Sfx.play(&"coin", -9.0, 1.06)
		SaveManager.save_game()


## 卖回一箱：钱立刻到账（走 GameState.sell_crate，别在界面里自己算账）
func _on_sell_crate(id: StringName) -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.sell_crate(id):
		Sfx.play(&"coin", -9.0, 0.94)
		SaveManager.save_game()


# ---------------------------------------------------------------- 人手分页

func select_staff(index: int) -> void:
	if staff_detail < 0:
		_offsets[3] = _scroll.scroll_vertical
	staff_detail = index
	_restore_scroll = 0 if index >= 0 else int(_offsets.get(3, 0))
	_marker = -1
	_refresh_lists()


func _fill_staff() -> void:
	if staff_detail >= 0:
		var detail := preload("res://ui/shop_planner.gd").new()
		_list.add_child(detail)
		detail.fill(self, 3)
		return
	var row := _new_grid(2, 12)
	_list.add_child(row)
	row.add_child(_hire_card())
	row.add_child(_staff_card("练手速", "移速 +40，最多 2 级",
		GameState.up_speed >= 2, 100, "移速 %d/2" % GameState.up_speed, _ui_tex("ui_speed")))
	row.add_child(_staff_card("招呼客人", "全场耐心 +4 秒，最多 2 级",
		GameState.up_patience >= 2, 80, "耐心 %d/2" % GameState.up_patience, _ui_tex("ui_patience")))
	row.add_child(_staff_card("再买一口炸锅", "第二口炸锅，两锅同时开火",
		GameState.up_fryer >= 1, 180, "已买", _ui_tex("st_fryer")))
	var staff := preload("res://ui/shop_planner.gd").new()
	_list.add_child(staff)
	staff.fill(self, 3)


func _hire_card() -> PanelContainer:
	var on := GameState.helper_on()
	var right := ("还剩 %d 秒" % ceili(GameState.helper_left)) if on \
		else ("¥%d 起" % GameState.hire_price(GameState.HELPER_MIN))
	var card := _card("雇小工（按时计费）",
		"只干取料送料，不掌勺。每秒 ¥1；口碑 %s → %s" % [GameState.rating_text(), _hire_rate_text()],
		right, "选时长", true, "", "", "", _ui_tex("ui_helper"),
		Color(1, 1, 1), 60.0)
	var btn: Button = card.find_child("Buy", true, false)
	if btn:
		btn.pressed.connect(_open_hire)
	return card


func _hire_rate_text() -> String:
	var m := GameState.helper_price_mul()
	if absf(m - 1.0) < 0.01:
		return "按原价"
	if m < 1.0:
		return "打 %d 折" % int(round(m * 10.0))
	return "加价 %d%%" % int(round((m - 1.0) * 100.0))


func _open_hire() -> void:
	Sfx.play(&"ui", -12.0)
	if main and main.has_method("open_hire"):
		main.call("open_hire")


func _staff_card(title: String, desc: String, maxed: bool, base_price: int, badge: String,
		tex: Texture2D = null) -> PanelContainer:
	var price := _p(base_price)
	var right := "¥%d" % price if not maxed else badge
	var action := "买" if not maxed else ""
	var card := _card(title, desc, right, action, (not maxed) and GameState.money >= price, badge,
		"", "", tex, Color(1, 1, 1), 60.0)
	if action != "":
		var btn: Button = card.find_child("Buy", true, false)
		btn.pressed.connect(func(): _on_buy_staff(title, price))
	return card


func _on_buy_staff(title: String, price: int) -> void:
	Sfx.play(&"ui", -12.0)
	match title:
		"练手速":
			if GameState.up_speed >= 2:
				return
			if GameState.spend(price):
				GameState.up_speed += 1
		"招呼客人":
			if GameState.up_patience >= 2:
				return
			if GameState.spend(price):
				GameState.up_patience += 1
		"再买一口炸锅":
			if GameState.up_fryer >= 1:
				return
			if GameState.spend(price):
				GameState.up_fryer = 1
				GameState.owned_stations["Fryer2"] = true
				if not GameState.station_levels.has("Fryer2"):
					GameState.station_levels["Fryer2"] = 1
	Sfx.play(&"coin", -9.0, 1.0)
	GameState.shop_changed.emit()
	SaveManager.save_game()

