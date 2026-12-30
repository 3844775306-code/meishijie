extends VBoxContainer
const Ledger := preload("res://ui/ledger_style.gd")
## 打烊准备、街坊日历、复盘使用同一套可滚动行。营业中可以看，计划按开张时锁定。
var shop
var plan = GameState.plan
var life = GameState.life
var live := false


func fill(owner_shop, page: int) -> void:
	shop = owner_shop
	live = shop._live
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 9)
	if live and page in [4, 5]:
		_title("营业中只能查看计划，打烊后可调整")
	match page:
		3: _staff()
		4: _style()
		5: _meals()
		6: _calendar()
		7: _report()
		8: _district()


func _title(text: String) -> void:
	var head := UIStyle.section(text, ScreenFit.font(17))
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.size_flags_horizontal = SIZE_EXPAND_FILL
	Ledger.status(head)
	add_child(head)


func _row(tinted := false, parent: Control = self) -> Container:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Ledger.row_card(tinted,10))
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(panel)
	var h: Container
	if shop.inner_width < 1100 or Settings.text_step > 0:
		h = HFlowContainer.new()
		h.add_theme_constant_override("h_separation", 8)
		h.add_theme_constant_override("v_separation", 8)
	else:
		h = HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
	panel.add_child(h)
	return h


func _word(h: Control, text: String, width := 0, color := UIStyle.INK, size_px := 16) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", ScreenFit.font(size_px))
	label.add_theme_color_override("font_color", UIStyle.INK if Settings.strong_contrast and color == UIStyle.DIM else color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var desired := float(width)
	if h is HFlowContainer:
		desired = minf(shop.inner_width - 26, desired if width else 240.0)
	label.custom_minimum_size = Vector2(desired, 32)
	if width == 0:
		label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.mouse_filter = MOUSE_FILTER_IGNORE
	h.add_child(label)
	return label


func _icon(h: Control, it: ItemDef) -> void:
	var box := TextureRect.new()
	box.texture = it.icon
	box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	box.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.custom_minimum_size = Vector2(42, 42)
	h.add_child(box)


func _button(row: Control, caption: String, action: Callable, on := false, enabled := true, width := 105, during := false, persist := true) -> Button:
	var b := Button.new()
	b.text = caption
	b.focus_mode = FOCUS_ALL
	b.custom_minimum_size = Vector2(width, 44)
	b.disabled = not enabled or (live and not during)
	Ledger.button(b,on)
	b.add_theme_font_size_override("font_size",ScreenFit.font(16))
	if row is HFlowContainer or row is GridContainer:
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size.x = minf(shop.inner_width - 28, maxf(width, b.get_theme_font("font").get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, ScreenFit.font(16)).x + 18))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		if row is GridContainer:
			b.custom_minimum_size.x = 0.0
	b.pressed.connect(func():
		var current_shop = shop
		action.call()
		Sfx.play(&"ui", -16.0)
		if not persist:
			return
		SaveManager.save_game()
		current_shop.call_deferred("_refresh_lists"))
	row.add_child(b)
	return b


func _style() -> void:
	_title("店铺风格  ·  下个营业日生效，随时可以再换")
	var routes := _row()
	for i in plan.ROUTES.size():
		_button(routes, plan.ROUTES[i], func(): plan.route = i, plan.route == i, true, 200)
	_word(_row(true), plan.EFFECTS[plan.route])
	var service := _row()
	for i in plan.SERVICE.size():
		_button(service, plan.SERVICE[i], func(): plan.service = i; plan.last_choice = GameState.day_index,
			plan.service == i, true, 135)
	_word(service, ["每章可调整接待方式，下一章恢复照常接待。", "普通客换成快单，客流增加 22%，14 秒内送达有小费，暂停套餐。",
		"普通客改为多人单，客流减少 20%，更常点套餐。"][plan.service])
	_title("今日招牌点单权重 ×2.5  ·  最多停售两道  ·  次日恢复")
	_word(_row(), "制作 20 份提速 12%，50 份可改良（售价 +15%，工时 +10%），100 份成为老招牌，点单权重永久 ×1.4。")
	for it in GameState.day_menu():
		var starred: bool = plan.signature == String(it.id)
		var stopped: bool = plan.paused.has(String(it.id))
		var h := _row(starred)
		_icon(h, it)
		_word(h, it.display_name + ("  ·  老招牌" if plan.skill(it.id) >= 100 else ""), 180)
		_word(h, "已做 %d 份\n¥%d / 份  ·  毛利 ¥%.1f" % [plan.skill(it.id), GameState.sell_price(it), GameState.sell_price(it) - GameState.ledger.dish_cost(it)])
		if GameState.can_cook(it.id):
			_button(h, "改良版" if plan.improved(it.id) else "开启改良", func(): plan.refined[String(it.id)] = not plan.improved(it.id),
				plan.improved(it.id), plan.skill(it.id) >= 50)
			_button(h, "★ 招牌" if starred else "设招牌", func(): plan.toggle_star(it.id), starred, not stopped)
		else:
			_buy(h, it)
		_button(h, "恢复上架" if stopped else "停售", func(): plan.flip_pause(it.id), stopped,
			stopped or (plan.paused.size() < 2 and GameState.active_menu().size() > 1))


func _buy(h: Control, it: ItemDef) -> void:
	var cost := GameState.missing_cost(it.id)
	_button(h, "补齐台和配方 ¥%d" % cost, func(): GameState.prepare_dish(it.id), true, GameState.money >= cost, 206, true)


func _meals() -> void:
	_title("组合套餐  ·  任选 2～4 份，允许重复  ·  菜没学会、停售或接写字楼快单时暂停供应")
	var selections := _row()
	for i in plan.MEALS.size():
		var name_tag: String = plan.MEALS[i] + ("  ✓" if plan.sets[i].on else "")
		_button(selections, name_tag, func(): shop.meal_page = i, shop.meal_page == i, true, 200, true)
	var index: int = shop.meal_page
	var current: Dictionary = plan.sets[index]
	var ready: bool = plan.available(index)
	var preview := _row(true)
	var names: Array[String] = []
	var cost := 0.0
	for item in plan.dishes(index):
		_icon(preview, item)
		names.append(item.display_name)
		cost += GameState.ledger.dish_cost(item)
	_word(preview, " ＋ ".join(names) if names else "从下方选菜", 0, UIStyle.INK, 18)
	_button(preview, "撤回一份", func(): current.ids.pop_back(), false, not current.ids.is_empty())
	_button(preview, "清空", func(): current.ids.clear(), false, not current.ids.is_empty())
	_button(preview, "推荐搭配", func(): current.ids = plan.SAMPLES[index].duplicate())
	var price := _row()
	var total: int = plan.bundle_price(index)
	_word(price, "定价 %d%%  ·  售 ¥%d  ·  毛利 ¥%.1f%s" % [current.mult, total, total - cost, "（含套餐加价 5%）" if plan.route == 0 else ""])
	_button(price, "－5%", func(): current.mult -= 5, false, current.mult > 80, 85)
	_button(price, "＋5%", func(): current.mult += 5, false, current.mult < 120, 85)
	_button(price, ("下架" if ready and plan.service != 1 else "暂停中 · 下架") if current.on else "上架这套",
		func(): current.on = not current.on, current.on, current.on or ready, 160)
	_title("点菜添加  ·  学生最多付 ¥45，家庭优先选至少 3 份的套餐")
	var grid := GridContainer.new()
	grid.columns = clampi(floori((shop.inner_width + 10) / (220 + Settings.text_step * 15)), 1, 5)
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	add_child(grid)
	for it in GameState.day_menu():
		var usable: bool = GameState.can_cook(it.id) and not plan.paused.has(String(it.id))
		var caption := "%s  ¥%d" % [it.display_name, GameState.sell_price(it)] if usable else it.display_name + " · 未上架"
		_button(grid, caption, func(): current.ids.append(String(it.id)), current.ids.has(String(it.id)), usable and current.ids.size() < 4, 210)


func _calendar() -> void:
	_word(_row(true), GameState.journey.progress_text(clampi((GameState.day_index - 1) / 6, 0, 7)))
	var journey := GameState.journey
	if journey.feast(GameState.day_index):
		_word(_row(true), "街坊宴 · " + journey.preview())
	if GameState.day_index >= 16:
		_title("长线投入  ·  建成后永久生效，花费计入设备投入")
		for id in journey.INVESTMENTS:
			var info: Array = journey.INVESTMENTS[id]
			var owned := journey.projects.has(id)
			var open := GameState.day_index >= int(info[0])
			var row := _row(owned)
			_word(row, "第 %d 天 · %s" % [info[0], info[2]], 210)
			_word(row, info[3])
			_button(row, "已建成" if owned else "投资 ¥%d" % info[1], func(): journey.invest(id), owned,
				not owned and open and GameState.money >= info[1], 148)
	_title("三天预报  ·  热门菜散点权重 ×1.6，天气和招牌加成可叠加")
	for day in range(GameState.day_index, GameState.day_index + 3):
		var row := _row(day == GameState.day_index)
		_word(row, "第 %d 天" % day, 120, UIStyle.ON_GOLD, 18)
		var forecast: Dictionary = life.day_plan(day)
		_word(row, forecast.note)
		var hot := StationLibrary.find_item(StringName(forecast.hot))
		if day >= 4 and hot:
			var needed := StationLibrary.counts_of(hot)
			var units := 9999
			for raw in needed:
				units = mini(units, GameState.stock_of(raw) / int(needed[raw]))
			_word(row, "现有原料够 %d 份" % units if units < 9999 else "暂无原料", 165, UIStyle.DIM)
	_title("备货提醒  ·  含前置配方和缺少的工位，原料另买")
	var count := 0
	for it in StationLibrary.sellable():
		var day := int(GameState.UNLOCK_DAY.get(it.id, 1))
		if day > GameState.day_index + 3 or GameState.can_cook(it.id):
			continue
		count += 1
		var row := _row(day <= GameState.day_index)
		_icon(row, it)
		_word(row, "第 %d 天%s  ·  %s" % [day, "可选" if StationLibrary.is_snack(it.id) else "", it.display_name], 220)
		var need: Array[String] = []
		for st in GameState.STATIONS_OF.get(it.id, []):
			if not GameState.owns_station(st):
				need.append(ShopCatalog.station_label(StringName(st)))
		_word(row, "、".join(need) if not need.is_empty() else "缺少配方")
		if day <= GameState.day_index:
			_buy(row, it)
		else:
			_word(row, "预留 ¥%d" % GameState.missing_cost(it.id), 160, UIStyle.ON_GOLD)
	if count == 0:
		_word(_row(), "近期会点的菜都能做，记得到进货页补原料。")
	_title("街坊手记  ·  满意回访带来次日预约")
	for i in life.PEOPLE.size():
		var guest: Dictionary = life.PEOPLE[i]
		var seen := int(life.visits.get(str(i), 0))
		var h := _row(seen > 1)
		preload("res://actors/outfit.gd").portrait(h, i)
		_word(h, "%s  ·  偏爱%s" % [guest.name, guest.tag], 200)
		_word(h, "第 %d、%d 天来访  ·  已招待 %d 次\n%s" % [guest.first, guest.again, seen, guest.back if seen > 1 else guest.hi])
		_word(h, guest.gift if seen > 1 else "回访奖励待解锁", 170, UIStyle.DIM)
	_title("街坊纪念册  ·  每章六天，可在后续章节补齐")
	for i in GameState.journey.GOALS.size():
		_word(_row(GameState.journey.awarded.has(str(i))), GameState.journey.progress_text(i))
	if not GameState.journey.final_card.is_empty():
		_word(_row(true), GameState.journey.card_text(GameState.journey.final_card))
	_title("顾客习惯")
	var notes := ["快单，要得急，14 秒内送达有小费", "预算有限，喜欢便宜单品和实惠套餐", "偏爱家常菜，有耐心",
		"服务成功，次日客流增加 25%", "提前预告要点的菜，20 秒内送达多收 ¥6", "常点三四份，适合推套餐",
		"18 秒内无差错多收 ¥10 并加口碑，跑单会额外掉口碑", "记得他们爱吃什么，回头客越多，小费越多"]
	for i in notes.size():
		_word(_row(), "%s  ·  %s" % [life.NAMES[i + 1], notes[i]])


func _report() -> void:
	var book: Dictionary = GameState.ledger.today if live else shop._stats.get("accounts", {})
	_title("本次营业记录" if live else "上次营业记录")
	var holding := GameState.crew.reserve_cash()
	var safety := GameState.money - holding
	var tax_text := "今天结税" if GameState.is_tax_day() else "%d 天后结税" % GameState.days_to_tax()
	_word(_row(true), "本周已产生约 ¥%d 税款，%s。预留今日房租、到期周税、分店租金及代班工钱 ¥%d，余额 ¥%d。\n%s" % [
		GameState.pending_tax(), tax_text, holding, safety,
		"建议先补热卖菜，减少空班，等交完租再投资。" if safety < 40 else "如果总是忙不过来，可尝试小幅提价，停售两道低毛利菜，把每分钟毛利高的菜设成招牌。"])
	if book.is_empty():
		_word(_row(), "结过一天账后，这里会列出卖掉的每道菜。")
	else:
		_word(_row(true), "耗料 ¥%.1f　工钱 ¥%.1f　修理 ¥%d　奖金 ¥%d　分店净收入 ¥%d\n进货支出 ¥%d　设备与配方等投入 ¥%d　预付工资 ¥%d" % [
			book.food, book.wages, book.repair, book.bonus, book.branches, book.stock, book.capital, book.payroll])
		for k in ["busy", "jobs", "discarded", "unsold_raw", "late"]:
			var parts: Array[String] = []
			var values: Dictionary = book.get(k, {})
			var labels := {"busy": "设备占用", "jobs": "员工完成", "discarded": "丢弃与焦糊", "unsold_raw": "未售耗料（含未完成订单）", "late": "跑单想吃"}
			var keys := values.keys()
			keys.sort_custom(func(a, b): return values[a] > values[b])
			for key in keys:
				var it := StationLibrary.find_item(StringName(key))
				var title := it.display_name if it else String(key)
				if k == "busy" and ShopCatalog.STATION_NAME.has(StringName(key)):
					title = ShopCatalog.station_label(StringName(key))
				parts.append("%s %.1f秒" % [title, values[key]] if k == "busy" else "%s ×%d" % [title, values[key]])
			if parts:
				_word(_row(), "%s　%s" % [labels[k], "　".join(parts)])
		for role in book.get("staff_cost", {}):
			var fee := float(book.staff_cost[role])
			var n := int(book.jobs.get(role, 0))
			_word(_row(), "%s　工钱 ¥%.1f　%d 次交接　%s" % [role, fee, n, ("每次 ¥%.1f" % (fee / n)) if n else "没有完成交接，可缩短排班"])
		_title("售出明细  ·  套餐、让价按单品比例分摊")
		for id in book.sold:
			var it := StationLibrary.find_item(StringName(id))
			if not it:
				continue
			var h := _row()
			var line: Dictionary = book.sold[id]
			_icon(h, it)
			_word(h, "%s ×%d" % [it.display_name, line.units], 230)
			_word(h, "实收 ¥%d　耗料 ¥%.1f　毛利 ¥%.1f" % [line.price, line.cost, line.price - line.cost])
	_title("下次选菜参考  ·  单人逐份做，含估算跑动、装盘和洗盘，按当前设备与定价计算。未计并行、客流、小费与工钱。")
	var choices := GameState.day_menu()
	var rows := {}
	for it in choices:
		rows[it.id] = GameState.plan.estimate(it)
	choices.sort_custom(func(a, b): return rows[a.id].rate > rows[b.id].rate)
	for it in choices:
		var h := _row()
		_icon(h, it)
		var row: Dictionary = rows[it.id]
		_word(h, it.display_name, 175)
		_word(h, "毛利 ¥%.1f　约 ¥%.0f/分　每份 %.1f 秒\n加工 %.1f 秒　取送 %.1f 秒　需看火 %d 次" % [
			row.margin, row.rate, row.time, row.processing, row.handling, row.risk])


func _staff() -> void:
	var crew := GameState.crew
	var selected: int = shop.staff_detail
	if selected >= 0:
		var nav := _row()
		_button(nav, "返回人手", shop.select_staff.bind(-1), false, true, 110, true, false)
		_button(nav, "上一位", shop.select_staff.bind(posmod(selected - 1, crew.NAMES.size())), false, true, 96, true, false)
		_button(nav, "下一位", shop.select_staff.bind((selected + 1) % crew.NAMES.size()), false, true, 96, true, false)
	else:
		_title("员工排班  ·  点击岗位查看职责、换工位或加时")
	var cards: GridContainer
	if selected < 0:
		cards = shop._new_grid(3)
		add_child(cards)
	for i in crew.NAMES.size():
		var seat: Dictionary = crew.team[i]
		if selected < 0:
			var pick := Button.new()
			pick.name = "Staff%d" % i
			pick.text = "%s  Lv%d   ›\n剩 %d 秒 · 完成 %d 次" % [crew.NAMES[i], crew.level(i), ceili(crew.left(i)), seat.xp]
			Ledger.button(pick, crew.left(i) > 0, Ledger.Kind.DISH)
			pick.add_theme_font_size_override("font_size", ScreenFit.font(15))
			pick.custom_minimum_size.y = 78
			pick.size_flags_horizontal = SIZE_EXPAND_FILL
			pick.pressed.connect(shop.select_staff.bind(i))
			cards.add_child(pick)
			continue
		if i != selected:
			continue
		var h := _row(crew.left(i) > 0)
		_word(h, "%s　Lv%d\n剩 %d 秒 · %d 次" % [crew.NAMES[i], crew.level(i), ceili(crew.left(i)), seat.xp], 156)
		_word(h, crew.NOTES[i])
		h = _row()
		_button(h, crew.RULES[i][int(seat.rule)], func(): seat.rule = (int(seat.rule) + 1) % crew.RULES[i].size(), false, true, 112, true)
		if crew.labels(i).size() > 1:
			_button(h, crew.target_name(i), func(): crew.rotate(i), seat.station != "", true, 116, true)
		for seconds in [30, 120]:
			var cost := crew.cost(i, seconds)
			var allow: bool = GameState.money >= cost and crew.left(i) + seconds <= GameState.HELPER_MAX
			_button(h, "+%d 秒 ¥%d" % [seconds, cost], func():
				if crew.hire(i, seconds):
					shop.main.refresh_helper(), false, allow, 143, true)
	if selected >= 0:
		_word(_row(), "多名员工可同时在岗，按营业秒数扣费，剩余工时顺延。每完成十次任务提速 10%，最高 5 级。")
		return
	var dispatch := _row()
	var manager: Dictionary = crew.team[4]
	_button(dispatch, "店长调度" if manager.dispatch else "各自排班", func(): manager.dispatch = not manager.dispatch, manager.dispatch, true, 124, true)
	_word(dispatch, "店长在岗时，待做达到 3 单或有人耐心低于 35%，团队优先赶急单，暂停多备料。只剩两只净盘时立即洗。")
	_word(_row(), "点岗位旁的按钮切换做事方式或指定工位。店长按市价自动买整箱，预留租税和代班工钱，选「只修不买」可停止自动采购。")


func _district() -> void:
	var street := GameState.district
	var i: int = shop.map_slot
	var site: Dictionary = street.sites[i]
	var def: Dictionary = street.SITES[i]
	_title("街区地图  ·  点店面查看经营  ·  " + ("营业中只读" if live else "打烊后调货排班"))
	_word(_row(), "上次亲营表现带来 %d%% 的分店客流。今天按成交、服务分和玩家送餐重算。零成交只剩 12%%。\n参与送餐满 4 单，带客效果全开。全由员工送餐时只有 55%% 效果。同菜会分走客人。" % roundi(street.support * 100))
	var map := preload("res://ui/street_map.gd").new()
	add_child(map)
	map.build(i)
	map.selected.connect(func(index):
		shop.map_slot = index
		shop.cargo = 0
		shop.call_deferred("_refresh_lists"))
	var h := _row(true)
	_word(h, "%s　%s　·　偏爱%s　·　当地最高 ¥%d" % [def.name, "租赁" if site.lease else ("自有" if site.owned else def.tag),
		StationLibrary.find_item(StringName(def.fav)).display_name, street.CEILING[i]])
	if not site.owned:
		var available: bool = GameState.day_index >= int(def.at)
		if not available:
			_word(h, "第 %d 天开放" % def.at, 155, UIStyle.DIM)
		for lease in [true, false]:
			var cost := street.price(i, lease)
			var text := "租店 ¥%d ＋ 每日 ¥%d" % [cost, def.rent] if lease else "买下 ¥%d" % cost
			_button(h, text, func(): street.open(i, lease), lease, available and GameState.money >= cost, 222)
		_word(_row(), "租店可随时补差价买断。店租每天照收，买断后免店租。全街基础房租和周税照付。开店当天知名度 64%，每天增加 6 个百分点。新店没有库存，请安排人手和进货。")
	else:
		if site.lease:
			var cost := street.price(i, false) - street.price(i, true)
			_button(h, "买断 ¥%d" % cost, func(): street.buy_out(i), false, GameState.money >= cost)
		var price := 65 + 65 * int(site.sign)
		_button(h, "招牌已满" if site.sign >= 3 else "招牌 Lv%d ↑ ¥%d" % [site.sign, price],
			func(): street.upgrade_sign(i), false, site.sign < 3 and GameState.money >= price, 164)
		_button(h, "正在看店" if i == street.active else "明天亲自看店", func(): street.attend(i), true, i != street.active, 163)
		_manage_site(i)
	if not street.notice.is_empty():
		_word(_row(), street.notice, 0, UIStyle.ON_GOLD)
	var improve := _row()
	var seat_price := 120 + street.seats * 90
	_word(improve, "每级公共座位让客人多等 2 秒。每级招牌增加 8% 现场客流。\n第 19 天起，平常日可办美食节，所有分店需求提高 50%。")
	_button(improve, "座位已满" if street.seats >= 3 else "加座 ¥%d" % seat_price,
		street.add_seats, false, street.seats < 3 and GameState.money >= seat_price, 133)
	var can: bool = GameState.day_index >= 19 and life.day_plan(GameState.day_index).event == 0
	_button(improve, "办美食节 ¥%d" % street.FEST_COST, street.host_festival, true, can and GameState.money >= street.FEST_COST, 167)
	_title("分店账单  ·  亲自看店时用现场员工，其他分店只卖主打菜")
	for report in street.reports:
		_word(_row(), "%s　%s ×%d　收入 ¥%d　原料 ¥%d　工钱 ¥%d　店租 ¥%d　水电 ¥%d　利润 ¥%d" % [
			report.name, report.dish, report.sold, report.gross, report.food, report.wage, report.rent, report.get("utilities", 0), report.net])


func _manage_site(i: int) -> void:
	var street := GameState.district
	var site: Dictionary = street.sites[i]
	var dish := street.dish(i)
	var h := _row()
	_icon(h, dish)
	_word(h, "主打 %s　·　余 %d 份\n累计 %d 单 ¥%d" % [dish.display_name, street.portions(i), site.orders, site.sales])
	_button(h, "上一道", func(): street.switch_dish(i, -1), false, true, 85)
	_button(h, "下一道", func(): street.switch_dish(i), false, true, 85)
	var favorite := String(street.SITES[i].fav)
	if favorite != String(dish.id):
		_button(h, "换本地最爱", func(): site.dish = favorite, false, GameState.can_cook(StringName(favorite)), 124)
	var cost := street.kit_cost(i, 6)
	_button(h, "补 6 份 ¥%d" % cost, func(): street.supply(i, 6), true, GameState.money >= cost, 140)
	var work := _row()
	var predicted := street.predict(i)
	if i == street.active:
		_word(work, "明天在这家做饭，正常菜单照常营业。右边是离店时的代班人数。\n换店会切换库存和经营风格，并清空当天招牌与停售。")
	else:
		_word(work, "%s · 单价 ¥%d · 知名度 %d%% · 同菜分店 %d 家 · %s\n客需 %d 份 · 产能 %d 份 · 预计卖 %d 份，净利 ¥%d" % [
			["口味不合", "当地喜欢", "本地最爱"][predicted.fit], predicted.price, roundi(street.awareness(i) * 100), predicted.copies, predicted.tip,
			predicted.demand, predicted.capacity, predicted.sold, predicted.net])
	_button(work, "－", func(): site.crew -= 1, false, site.crew > 0, 58)
	_word(work, "%d 人代班" % site.crew, 87)
	_button(work, "＋", func(): site.crew += 1, false, site.crew < 3, 58)
	var gear := _row()
	var price := street.gear_cost(i)
	var upkeep := street.service_cost(i)
	_word(gear, "代班 Lv%d · 初始效率 80%%，每 20 份升级，全天工钱 ¥%d · 本店设备 Lv%d，合计效率 %d%%\n磨损 %d%% · 满 60%% 降速 20%%，满 100%% 降速 40%% · 升级附送保养" % [
		street.crew_level(i), street.payroll(i), site.gear, roundi(100 * predicted.speed), site.wear])
	_button(gear, "设备满级" if price <= 0 else "设备 ↑ ¥%d" % price, func(): street.upgrade_gear(i),
		false, price > 0 and GameState.money >= price, 136)
	_button(gear, "保养 ¥%d" % upkeep, func(): street.maintain(i), site.wear >= street.SERVICE_LIMIT,
		site.wear > 0 and GameState.money >= upkeep, 120)
	if i != street.active:
		_cargo(i)


func _cargo(i: int) -> void:
	var street := GameState.district
	var raw := GameState.ingredients()
	var common := StationLibrary.inputs_of(street.dish(i))
	raw.sort_custom(func(a, b): return int(common.has(a.id)) > int(common.has(b.id)))
	var item := raw[shop.cargo % raw.size()]
	var h := _row()
	_icon(h, item)
	_word(h, "%s　亲营店 ×%d　这里 ×%d" % [item.display_name, street.stock(street.active, item.id), street.stock(i, item.id)])
	_button(h, "换原料", func(): shop.cargo += 1, false, true, 97, true)
	_button(h, "运来 3 个", func(): street.transfer(street.active, i, item.id, 3), false, street.stock(street.active, item.id) >= 3, 118)
	_button(h, "运回 3 个", func(): street.transfer(i, street.active, item.id, 3), false, street.stock(i, item.id) >= 3, 118)
