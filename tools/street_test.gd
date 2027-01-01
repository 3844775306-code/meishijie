extends Node
## 可独立跑的场景用例。参数 -- <用例名> 只执行指定的用例。

var errors := 0
var checks := 0
var main
var player
var orders


func _ready() -> void:
	await get_tree().process_frame
	if not SaveManager.data_root.begins_with("res://.cache/"):
		printerr("仅限编辑器无头自检")
		get_tree().quit(2)
		return
	var cases := OS.get_cmdline_user_args()
	if cases.is_empty():
		get_tree().quit(2)
		return
	SaveManager.path = SaveManager.data_root + "test.json"
	for key in cases:
		var method := "_case_" + key
		if not has_method(method):
			_expect(false, "没有用例 " + key)
			continue
		print("[case] ", key)
		var count_before := checks
		await call(method)
		if count_before == checks:
			_expect(false, "用例没有执行 " + key)
		if main != null:
			get_tree().paused = false
			main.queue_free()
			await get_tree().process_frame
			main = null
	Sfx.stop_all()
	if "records" in cases:
		# 真实时钟下，让预读和音频的释放回调都能在主线程执行。
		await get_tree().create_timer(0.35).timeout
	else:
		# 其余离线用例按固定帧加速，只在最后一次停音时等待音频线程。
		OS.delay_msec(120)
		await get_tree().process_frame
	print("STREET %s  %d checks, %d failed" % ["OK" if errors == 0 else "FAIL", checks, errors])
	get_tree().quit(0 if errors == 0 else 1)


func _expect(ok: bool, info: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("[FAIL] ", info)


func _boot(day: int, all_open := true, legacy := false) -> void:
	GameState.reset_run()
	GameState.day_index = day
	GameState.seen_tutorial = true
	if all_open:
		GameState.grant_all()
	GameState.money = 10000
	if legacy: GameState.snap = {"t":120.0}
	_enter()


func _enter() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	main.running = false
	player = main.get_node("Player")
	orders = main.get_node("Orders")


func _item(id: StringName) -> ItemDef:
	return StationLibrary.find_item(id)


func _station(n: String) -> Station:
	var fixed = main.get_node_or_null("Stations/" + n)
	return fixed if fixed else main.get_node("Player/" + n)


func _permutations(items: Array) -> Array:
	if items.is_empty():
		return [[]]
	var out := []
	var seen := {}
	for i in items.size():
		var id = items[i]
		if seen.has(id):
			continue
		seen[id] = true
		var rest := items.duplicate()
		rest.remove_at(i)
		for tail in _permutations(rest):
			out.append([id] + tail)
	return out


func _case_cook() -> void:
	_boot(48)
	for node in main.get_node("Stations").get_children():
		if not node is Station or node.mode != Station.Mode.PROCESS:
			continue
		var st: Station = node
		for r in st._pool():
			for seq in _permutations(r.inputs):
				st._clear_slot()
				for id in seq:
					GameState.pick(_item(id))
					if not st.can_interact(player):
						break
					st.on_press(player)
				_expect(st.state == 1 and st.active == r and GameState.hand == null,
					r.output_item.display_name + " " + str(seq))
				if st.name == &"CuttingBoard" and r.inputs.has(&"potato"):
					_expect(not st.visual.visible and st.cook_visual.replaces_icon(), "切条时只显示一把刀")
		st._clear_slot()
		if st.name == &"CuttingBoard":
			st._refresh()
			_expect(st.visual.visible, "切完后恢复切板")
	GameState.clear_hand()
	GameState.day_index = 4
	GameState.grant_starters()
	GameState.buy_station("ChickenBox")
	GameState.pick(_item(&"chicken_raw"))
	_expect(not _station("Fryer").can_interact(player), "只买鸡块箱不应提前解锁配方")
	GameState.buy_recipe(&"nuggets")
	_expect(_station("Fryer").can_interact(player), "买配方后允许投入鸡块")


func _case_basics() -> void:
	# 退房后引擎没有多人连接，单机点单和图标更新仍应正常。
	Net.leave_room()
	_boot(1, false)
	var q = load("res://ui/quests.gd").new()
	main.get_node("HUD").add_child(q)
	GameState.seen_tutorial = false
	q.start()
	orders.spawn()
	_expect(q.is_active() and orders.customers.size() == 1, "首单引导")
	var guest = orders.customers[0]
	guest.set_ticket({"id": 101, "claim": 2, "parts": {"0": 2}, "kind": 0})
	_expect(not guest._icons.get_child(0).get_node("Tick").visible and not guest.tag_line.visible, "退房回到单机不显示旧认领")
	guest.set_ticket({})
	var board := _station("CuttingBoard")
	var fryer := _station("Fryer")
	_expect(board.feed(_item(&"potato")), "已有员工在切土豆")
	_station("PotatoBox").on_press(player)
	q._process(0.2)
	q._process(0.2)
	_expect(q._index == 1 and q._hinted == board and GameState.hand.id == &"potato", "拿着土豆不被旧进度跳过")
	board._clear_slot()
	board.on_press(player)
	q._process(0.2)
	_expect(q._index == 2 and GameState.hand == null, "本人放下土豆后推进")
	GameState.pick(_item(&"strip"))
	_expect(fryer.feed(_item(&"strip")), "已有员工在炸薯条")
	q._process(0.2)
	q._process(0.2)
	_expect(q._index == 3 and q._hinted == fryer, "拿着薯条坯不被旧进度跳过")
	fryer._clear_slot()
	fryer.on_press(player)
	q._process(0.2)
	_expect(q._index == 4 and GameState.hand == null, "本人放下薯条坯后推进")
	GameState.pick(_item(&"fries"))
	_station("DeliveryZone").on_press(player)
	q._process(0.2)
	_expect(GameState.seen_tutorial and not q.is_active() and GameState.deals_total == 0, "原价成交即毕业")
	_expect(GameState.orders_done == 1 and GameState.best_dish()[1] == 1, "交付瞬间记账及销量")
	for n in [1, 6, 12, 13, 30, 31, 48]:
		GameState.day_index = n
		main._apply_windows()
		var opened := 0
		for i in 3:
			var gate := _station(main.ZONE_NAMES[i])
			_expect(gate.monitorable == orders.active_zones().has(i), "窗口与派客 " + str(n))
			opened += int(gate.visible)
		_expect(opened == (1 if n < 13 else (2 if n < 31 else 3)), "窗口数 " + str(n))
	_expect(StationLibrary.base_cost(_item(&"double_burger")) == 10, "双层堡算两份肉")
	GameState.stock[&"patty_raw"] = 1
	_expect(not GameState.can_make(_item(&"double_burger")), "最后一份肉做不了双层堡")


func _case_accounts() -> void:
	_boot(13,true,true)  # 旧档中已有一次跑单
	GameState.ledger.next_day(GameState.money)
	var before := GameState.money
	var crate := GameState.crate_price_today(&"potato")
	GameState.buy_crate(&"potato")
	var cost := (12.0 * 2 + crate) / 22.0
	_expect(is_equal_approx(GameState.ledger.unit(&"potato"), cost), "按进价和存货算平均单价")
	GameState.take_stock(&"potato")
	_expect(is_equal_approx(float(GameState.ledger.today.food), cost), "取一份计成本")
	GameState.add_stock(&"potato")
	_expect(is_zero_approx(float(GameState.ledger.today.food)), "退料冲销")
	var pay := GameState.hire_price(120)
	_expect(GameState.hire(120) and not GameState.hire(210), "超时拒绝且不扣钱")
	main._tick_helper(30.0)
	_expect(is_equal_approx(GameState.ledger.today.wages, pay * 0.25), "预付工资只按工时入成本")
	orders.restore_customer([_item(&"fries"), _item(&"nuggets")], 0, 40, 12, 1)
	orders.try_deliver(_item(&"nuggets"), 1)
	orders.customers[0].haggle()
	var max_p: float = orders.customers[0].patience_max
	var price: int = orders.customers[0].price_now()
	GameState.orders_done = 5
	GameState.orders_lost = 1
	GameState.orders_wrong = 2
	GameState.day_sold = {"炸薯条": 5}
	GameState.add_money(80)
	GameState.day_tips = 10
	GameState.wait_total = 35
	GameState.add_rating(0.35)
	main.running = true
	main.time_left = 55.0
	_expect(SaveManager.save_game(), "写入独立测试档")
	main.queue_free()
	await get_tree().process_frame
	GameState.reset_run()
	_expect(SaveManager.load_game(), "读回独立测试档")
	_enter()
	_expect(main.time_left == 55.0 and GameState.orders_done == 5 and GameState.orders_lost == 1
		and GameState.orders_wrong == 2 and GameState.wait_total == 35, "读回成交与等待")
	_expect(GameState.day_revenue == 80 and GameState.day_tips == 10 and GameState.day_sold["炸薯条"] == 5
		and is_equal_approx(GameState.rating_day_delta, 0.35), "读回收入、销量和评分")
	_expect(orders.customers.size() == 1 and orders.customers[0].price_now() == price
		and orders.customers[0].dishes_left() == 1 and is_equal_approx(orders.customers[0].patience_max, max_p),
		"多菜让价后读档，已交进度和耐心上限不丢")
	orders.try_deliver(_item(&"fries"), 1)
	_expect(GameState.orders_done == 6 and GameState.day_sold["炸薯条"] == 6 and GameState.day_sold["炸鸡块"] == 1, "一张票成交两份分别统计")
	GameState.spend(60)
	GameState.take_stock(&"potato")
	main._end_day()
	var a: Dictionary = GameState.day_stats.accounts
	_expect(a.profit == GameState.day_stats.revenue - GameState.rent_for(13) - roundi(cost) - roundi(pay * 0.25), "利润不重复扣进货与投资")
	_expect(a.cash == GameState.money - before and a.cash == GameState.day_stats.revenue - GameState.rent_for(13) - 60 - crate - pay, "计入全部采购、工资和投资")
	_expect(GameState.ledger.balance == GameState.money and GameState.ledger.today.capital == 0, "正确进入新账期")


func _case_windows() -> void:
	_boot(1)
	main.set_process(false)
	for day in [1, 13, 31]:
		GameState.day_index = day
		main._apply_windows()
		for c in orders.customers:
			c.queue_free()
		orders.customers.clear()
		for i in 11:
			orders.admit()
		var expected := 10
		_expect(orders.customers.size() == expected and not orders.can_spawn(), "满员直接离开 %d" % day)
		for z in orders.active_zones():
			_expect(absi(orders._count_in(z) * orders.zones_open() - expected) < orders.zones_open(), "均分到最空的窗口")
			_expect(_station(main.ZONE_NAMES[z]).global_position.x == orders.ZONE_X[z], "客人对准窗口")
		for a in orders.customers:
			for b in orders.customers:
				if a != b:
					_expect(absf(a.position.x - b.position.x) >= 128 and a.position.x >= 64 and a.position.x <= 1216, "含缩放的需求面板不重叠")
	orders.closed_zone = 0
	orders.customers.pop_back().queue_free()
	orders.admit()
	_expect(orders.customers.back().zone != 0, "检修窗口停止接客")


func _case_closing() -> void:
	_boot(11,true,true)  # 旧档断点保留婉拒和旧结账规则
	main.set_process(false)
	main.running = true
	main.actions.drop_carried_back()
	var burger := _item(&"burger")
	var fries := _item(&"fries")
	var list: Array[ItemDef] = [burger, fries]
	orders.set_menu(list)
	GameState.add_stock(&"potato", 3)
	orders.restore_customer(burger, 0, 40, 3, 1)
	var first = orders.customers.front()
	first.set_ticket({"id": 201, "kind": 0})
	for i in 12:
		_expect(orders._pick_order_list({"kind": 1})[0] == fries, "不让两张汉堡占满窗口")
	orders.restore_customer(fries, 1, 40, 9, 1)
	orders.customers.back().set_ticket({"id": 202, "kind": 1})
	orders.admit()
	var third = orders.customers.back()
	third._process(0.1)
	_expect(orders.customers.size() == 3 and third.zone == 1 and third.patience < third.patience_max, "选窗后立刻倒计时")
	var receipt = main.hud.desk.receipt
	receipt.open(201)
	_expect(receipt._recommend.visible, "无套餐和预订时可推荐现有原料能做的菜")
	receipt._offer_change()
	_expect(first.orders[0] == fries and is_equal_approx(first.pay_mul, 0.9) and not receipt._recommend.visible, "一次换菜、九折、不可重复")
	var old: float = first.patience
	GameState.pick(_item(&"cola"))
	receipt._offer_cola()
	_expect(first.patience == old + 10 and not GameState.hand and not orders.offer_drink(first), "赠饮实际消耗手持物")
	receipt._turn_away()
	receipt.choose(202)
	receipt._turn_away()
	_expect(orders.customers.size() == 3, "确认只对当前票生效")
	receipt._turn_away()
	_expect(orders.declined == 1 and GameState.orders_lost == 1 and not orders.decline(null), "婉拒只扣一次")
	orders.restore_service(orders.pack_service().merged({"line": [10, 12]}))
	_expect(orders.customers.size() == 2 and not orders.pack_service().has("line"), "旧档忽略候位，无人补入")
	main.time_left = 10.1
	main._spawn_cooldown = 0
	main._process(0.2)
	_expect(orders.customers.size() == 2, "停单后不再生成客人")
	main._advance_clock(11.9)
	_expect(main.running and is_equal_approx(main.grace_left, 18), "打烊有二十秒补餐")
	var snap: Dictionary = JSON.parse_string(JSON.stringify(main._build_snapshot()))
	for c in orders.customers:
		c.queue_free()
	orders.customers.clear()
	main.grace_left = 0
	main._apply_snapshot(snap)
	_expect(is_equal_approx(main.grace_left, 18) and orders.declined == 1 and orders.customers.front().ticket.drink, "接档保留剩余时间、改票与婉拒记录")
	orders.try_deliver(fries, 1)
	_expect(GameState.orders_done == 1, "最后出餐可收钱")
	main._advance_clock(18.2)
	var result := GameState.day_stats
	_expect(not main.running and result.done == 1 and result.lost == 2 and result.service.unfinished == 1 and result.service.declined == 1, "仅一张未交，另有一张婉拒")
	_expect(result.rating_delta < 0 and result.service.quality < 60, "1 单成交、2 单流失不能获得好评")
	get_tree().paused = false


func _case_guests() -> void:
	_boot(6)
	var life = GameState.life
	main.running = true
	orders.spawn()
	var first = orders.customers[0]
	_expect(first.ticket.person == 0 and first.order_item.id == &"fries", "放学第一位熟客")
	orders.try_deliver(first.order_item, first.zone)
	_expect(life.visits.get("0") == 1 and GameState.money > 10000, "熟客回馈")
	GameState.day_index = 13
	main.start_day()
	orders.spawn()
	first = orders.customers[0]
	_expect(first.ticket.person == 0 and first.ticket.paid > 1, "熟客记得上次")
	orders.try_deliver(first.order_item, first.zone)
	_expect(life.day_plan(14).note.contains("学生团购"), "明日团购预约")
	GameState.day_index = 14
	main.start_day()
	orders.spawn()
	_expect(orders.customers[0].ticket.party == 0, "团购当天生效")
	var reserved := String(life.reservation)
	_expect(life.headline(78).contains("13 秒后取"), "预约提前播报")
	var actual: Dictionary = life.profile(63)
	_expect(actual.kind == 5 and actual.reserved == reserved and life.rider_sent, "骑手取约定的菜")
	for k in range(1, 8):
		var dishes: Array = orders._pick_order_list({"kind": k})
		_expect(not dishes.is_empty() and (k != 6 or dishes.size() >= 3), "客群点餐 " + str(k))
	life.reward({"kind": 4}, true, 10, 20)
	_expect(life.day_plan(15).note.contains("探店推荐"), "博主引流")
	var state := GameState.to_dict()
	var forecast: String = life.day_plan(23).note
	GameState.reset_run()
	GameState.from_dict(JSON.parse_string(JSON.stringify(state)))
	_expect(life.day_plan(23).note == forecast and int(life.visits["0"]) == 2 and life.rider_sent, "读档保留日历和回头客")
	life.active_plan.event = 5
	life.tick(main, 70.0, 1.0)
	_expect(life.outage_left > 0 and _station(life.breakdown).offline(), "检修停机")
	var cash := GameState.money
	_station(life.breakdown).on_press(player)
	_expect(life.outage_left == 0 and GameState.money == cash - 12, "维修付款")
	life.active_plan.sky = 3
	_expect(life.demand(_item(&"cola")) > life.demand(_item(&"fries")), "天气影响点单")
	life.active_plan.event = 2
	_expect(life.flow(30.0) > life.flow(60.0), "散场高峰提升客流")
	main.running = false


func _case_menu() -> void:
	_boot(11, false)
	_expect(GameState.missing_cost(&"burger") == 348, "汉堡从零开始预算")
	_expect(GameState.missing_cost(&"tomato_egg_plated") == 373, "首道装盘菜预算含水槽")
	GameState.money = 347
	_expect(not GameState.prepare_dish(&"burger") and not GameState.owns_station("BunBox"), "余额不足不买半套")
	GameState.money = 10000
	_expect(GameState.prepare_dish(&"burger") and GameState.money == 9652, "买齐汉堡")
	GameState.day_index = 45
	var total := GameState.missing_cost(&"chicken_rice_plated")
	_expect(GameState.prepare_dish(&"chicken_rice_plated") and GameState.money == 9652 - total, "盖饭含前置配方")
	GameState.grant_all()
	GameState.sync_menu()
	var plan := GameState.plan
	var fries := _item(&"fries")
	var work_ok := true
	for it in StationLibrary.sellable():
		var work := plan.estimate(it)
		work_ok = work_ok and work.rate > 0 and work.time > work.processing and is_equal_approx(work.processing, StationLibrary.seconds_of(it))
	_expect(work_ok, "28 道菜工时展开含重复用料和转台")
	var burger := plan.estimate(_item(&"burger"))
	var double := plan.estimate(_item(&"double_burger"))
	_expect(double.risk == 3 and double.time > burger.time and double.margin > burger.margin, "双层煎两块肉，工时与单份回报同步")
	plan.route = 2
	_expect(plan.estimate(_item(&"burger")).time < burger.time, "汉堡路线整条生产线加速")
	plan.route = 3
	_expect(GameState.sell_price(_item(&"fried_rice_plated")) > _item(&"fried_rice_plated").price, "中餐装盘溢价")
	plan.route = 4
	_expect(plan.flow() > 1.0, "甜点薄利多销")
	plan.toggle_star(&"fries")
	plan.route = 1
	_expect(plan.interest(fries) == 5.0 and plan.speed("Fryer", fries) > 1.1, "招牌叠加风格")
	plan.flip_pause(&"fries")
	plan.flip_pause(&"nuggets")
	_expect(not plan.flip_pause(&"burger") and plan.signature == "" and not GameState.active_menu().has(fries), "停售两道，撤招牌")
	plan.sets[1].on = true
	var ticket := {"kind": 6, "paid": 1.0}
	var dishes := plan.choose_meal(ticket, GameState.active_menu(), true)
	_expect(dishes.size() == 4 and dishes[0] == dishes[1], "双人套餐含两份汉堡")
	orders.spawn()
	var guest = orders.customers[0]
	guest.setup(dishes, guest.position, 28, true)
	guest.set_ticket(ticket)
	_expect(guest.price_now() == plan.bundle_price(1), "套餐价与实际一致")
	guest.serve_dish(dishes[0])
	_expect(guest.wants(dishes[0]), "第一份交付后还差另一份")
	guest.serve_dish(dishes[1])
	_expect(not guest.wants(dishes[1]) and guest.active, "划去两份相同菜")
	for i in 100:
		plan.completed(fries)
		if i == 19:
			_expect(plan.speed("Fryer", fries) > 1.25, "熟练 20 制作加速")
		if i == 49:
			plan.refined.fries = true
			_expect(GameState.sell_price(fries) > fries.price, "改良加价")
	_expect(plan.interest(fries) > 2.6, "百份常驻招牌")
	GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
	_expect(plan.skill(&"fries") == 100 and plan.paused.size() == 2 and plan.sets[1].on, "菜谱和计划存档")
	plan.turnover(46)
	_expect(plan.paused.is_empty() and plan.available(1), "次日恢复")
	main._build_shop({"accounts": GameState.ledger.today}, false, 4)
	var shop = main._shop
	for tab in range(4, 8):
		shop._show_tab(tab)
		await get_tree().process_frame
		await get_tree().process_frame
		var board: Control = shop._list.get_child(0)
		_expect(board.get_child_count() >= 4 and board.get_combined_minimum_size().x <= shop._scroll.size.x, "经营页 %d 有效宽度 %s" % [tab, board.get_combined_minimum_size()])


func _case_gear() -> void:
	_boot(44)
	var offsets := []
	for file in Station.ART_BOTTOM:
		var image: Image = load("res://assets/textures/" + String(file)).get_image()
		var bottom := image.get_used_rect().end.y - image.get_height() * 0.5
		if not is_equal_approx(bottom, float(Station.ART_BOTTOM[file])):
			offsets.append([file, bottom])
	_expect(offsets.is_empty(), "工位底边与导入贴图一致 " + str(offsets))
	var fryer := _station("Fryer")
	var bowl := _station("RiceCooker")
	var sink := _station("Sink")
	var tray := _station("Tray")
	var window := _station("DeliveryZone")
	for st in [fryer, bowl, sink, tray, _station("CuttingBoard"), _station("DrinkMachine")]:
		_expect(GameState.upgrade_station(st.name), "允许二级 " + String(st.name))
	player.global_position = fryer.global_position
	fryer.feed(_item(&"strip"))
	GameState.pick(_item(&"chicken_raw"))
	_expect(fryer.can_interact(player), "第二个炸篮接受鸡块")
	fryer.on_press(player)
	_expect(not GameState.hand and fryer.extra.lane and not fryer.feed(_item(&"strip")), "第三份堵住")
	fryer._process(0.4)
	var snap: Dictionary = JSON.parse_string(JSON.stringify(fryer.to_snap()))
	fryer.apply_snap(snap)
	_expect(fryer.extra.progress > 0 and fryer.progress > 0, "两篮各自存档")
	var fx = fryer.cook_visual
	_expect(fx.MOTION.get_size() == Vector2(fx.FRAMES, fx.Pose.size()) * fx.CELL, "厨具帧表完整")
	var quiet := Settings.low_motion
	Settings.preference(&"low_motion", true)
	_expect(fx.frame_at(0) == fx.frame_at(1), "低动态使用静态厨具")
	Settings.preference(&"low_motion", false)
	_expect(fx.frame_at(0) == 0 and fx.frame_at(1) == fx.FRAMES - 1, "厨具动作匹配工序首尾")
	Settings.preference(&"low_motion", quiet)
	fryer._process(6)
	_expect(fryer.cook_visual.replaces_icon() and fryer.extra.done and not fryer._sizzle.playing, "双篮出锅并停止油声")
	var left_burn: float = fryer.active.burn_time
	var right_burn: float = fryer.extra.lane.burn_time
	fryer.burn_accum = left_burn * 0.2
	fryer.extra.burn = right_burn * 0.78
	_expect(fryer.cook_visual.warning().contains("右篮") and fryer.cook_visual.danger(0) < 0, "右篮独立倒计时")
	fryer.burn_accum = left_burn * 0.95
	_expect(fryer.cook_visual.warning().contains("左篮"), "先提示更急的左篮")
	fryer.on_press(player)
	_expect(GameState.hand == _item(&"fries") and fryer.slot == _item(&"nuggets"), "两道都已做好")
	GameState.clear_hand()
	GameState.upgrade_station("Fryer")
	fryer._process(60)
	_expect(fryer.state == 2 and fryer.cook_visual.warning().is_empty(), "三级防焦不误报")
	fryer.on_press(player)
	GameState.stock[&"rice_raw"] = 2
	bowl.feed(_item(&"rice_raw"))
	bowl._process(5)
	_expect(GameState.stock_of(&"rice_raw") == 0 and bowl.extra.servings == 3, "多扣两份生米")
	for n in 3:
		GameState.clear_hand()
		bowl.on_press(player)
		_expect(GameState.hand == _item(&"rice"), "分装第 %d 碗" % n)
	_expect(bowl.state == 0, "三份后锅空了")
	window.dirty = 4
	GameState.pick(_item(&"dirty_plate"))
	sink.on_press(player)
	sink._wash_tick(3)
	_expect(window.dirty == 2 and GameState.ledger.today.plates == 3 and not GameState.hand, "三只一洗")
	GameState.upgrade_station("Sink")
	sink._wash_tick(3)
	_expect(window.dirty == 0 and GameState.ledger.today.plates == 5, "自动洗余下两只")
	Settings.preference(&"low_motion", false)
	GameState.upgrade_station("Tray")
	tray.receive_item(_item(&"nuggets"))
	tray.receive_item(_item(&"cola"))
	tray.cook_visual._process(0.05)
	_expect(tray.cook_visual._lid_left > 0.0, "保温托盘放入时落盖")
	tray.apply_snap(JSON.parse_string(JSON.stringify(tray.to_snap())))
	tray.cook_visual._process(0.05)
	_expect(tray.cook_visual._covered and tray.cook_visual._lid_left == 0.0, "读档不重放落盖动作")
	Settings.preference(&"low_motion", quiet)
	orders.spawn()
	var guest = orders.customers.front()
	guest.setup(_item(&"cola"), guest.position, 44, true)
	_expect(tray.keeps_warm(guest) and not tray.tray_has_room(), "双份保温并存档")
	_expect(tray.take_tray() == _item(&"nuggets") and tray.take_tray() == _item(&"cola"), "按放入顺序取")
	GameState.upgrade_station("DrinkMachine")
	var drink := _station("DrinkMachine")
	GameState.stock[&"cola_cup"] = 2
	main.running = true
	drink._process(0.5)
	_expect(drink.state == 1 and GameState.stock_of(&"cola_cup") == 1, "自动按单取杯扣库存")
	var board := _station("CuttingBoard")
	board.feed(_item(&"potato"))
	board.feed(_item(&"potato"))
	player.global_position = board.global_position
	board._process(3)
	_expect(board.state == 2 and not board.extra.done, "切板按顺序连切")
	board._process(3)
	_expect(board.extra.done, "第二份连切结束")


func _case_rescue() -> void:
	_boot(48)
	main.set_process(false)
	main.running = true
	main.actions.drop_carried_back()
	var wok := _station("Wok")
	player.position = wok.position + Vector2(0, -64)
	_expect(wok.feed(_item(&"tomato")) and wok.feed(_item(&"egg")), "炒锅开火")
	wok._process(2.1)
	wok._process(5.1)
	_expect(wok.state == 3 and wok.slot.id == &"burnt", "复现街坊宴的焦锅")
	for role in [2, 3, 4]:
		GameState.crew.hire(role, 120)
	main.refresh_helper()
	var chef = main.workers[2]
	var waiter = main.workers[3]
	chef._plan()
	_expect(chef.task.get("action") == "dispose" and waiter.jobs.choose(waiter).is_empty(), "只派一人清焦，其他人不重复抢锅")
	for i in 280:
		chef._process(0.05)
		if chef._carry:
			chef.restore(JSON.parse_string(JSON.stringify(chef.pack())))
		if chef.state == 0 and wok.state == 0:
			break
	_expect(not chef._carry and not wok.slot and wok.state == 0 and GameState.ledger.today.jobs.get("厨师") == 1, "走到锅边再丢弃，途中读档也能恢复")
	_expect(GameState.ledger.today.discarded.size() == 1, "清焦不重复记损耗")
	orders.restore_customer(_item(&"tomato_egg_plated"), 0, 60, 1, 1)
	wok.feed(_item(&"tomato"))
	wok.feed(_item(&"egg"))
	wok._process(wok.active.process_time/wok._speed()-0.3)  # 距实际出锅还差 0.3 秒
	waiter.position = wok.position + Vector2(0, -64)
	waiter._plan()
	_expect(waiter.task.get("priority", false) and waiter.task.get("action") == "serve", "服务员提前守锅")
	waiter._process(0.05)
	_expect(not waiter._carry and wok.state == 1, "没有提前拿走未熟菜")
	for i in 260:
		wok._process(0.05)
		waiter._process(0.05)
		if GameState.orders_done:
			break
	_expect(GameState.orders_done == 1 and GameState.plates_clean == GameState.START_PLATES - 1 and wok.state == 0, "装盘交付且只扣一只盘子")
	_expect(orders.personal == 0, "员工交单不冒充玩家")
	wok.feed(_item(&"tomato"))
	wok.feed(_item(&"egg"))
	wok._process(2.1)
	wok._process(5.1)
	chef._plan()
	wok.extra.take(wok)
	wok.feed(_item(&"tomato"))
	wok.feed(_item(&"egg"))
	wok._process(2.1)
	chef._take()
	_expect(not chef._carry and wok.slot == _item(&"tomato_egg"), "玩家先清了焦，员工不丢掉下一锅")
	_expect(GameState.upgrade_station("Wok") and GameState.upgrade_station("Wok"), "炒锅独立升级")
	wok._process(6.0)
	_expect(wok.state == 2 and GameState.burn_window(wok.name, wok.active) == 9, "三级炒锅多留四秒")
	wok._process(3.01)
	_expect(wok.state == 3, "保温仍有糊锅风险")


func _case_staff() -> void:
	_boot(44)
	var crew := GameState.crew
	var ice := _station("IceCreamMachine")
	GameState.stock[&"cone"] = 2
	_expect(ice.can_interact(player), "甜筒不用调试塞蛋筒")
	ice.on_press(player)
	_expect(ice.state == 1 and GameState.stock_of(&"cone") == 1, "从库存装筒开机")
	ice._clear_slot()
	for role in 5:
		_expect(crew.hire(role, 120), "招入 " + crew.NAMES[role])
	main.refresh_helper()
	var cost: int = GameState.ledger.today.payroll
	_expect(not crew.hire(4, 210), "同岗不超过五分钟")
	crew.team[0].rule = 1
	crew.team[0].station = "CuttingBoard"
	_station("DeliveryZone").dirty = 2
	GameState.stock[&"potato"] = 0
	orders.spawn()
	var guest = orders.customers[0]
	guest.setup(_item(&"fries"), guest.position, 100, true)
	guest.active = true
	main.running = true
	var captured := false
	for n in 1000:
		for member in main.workers:
			member._process(0.05)
			if not captured and member._carry:
				var mid: Dictionary = JSON.parse_string(JSON.stringify(member.pack()))
				var expected = member._carry
				member._hold(null)
				member.restore(mid)
				_expect(member._carry == expected and member.state == 2, "员工途中恢复")
				captured = true
		for st in main.get_node("Stations").get_children():
			if st is Station and st.visible:
				st._process(0.05)
		main._tick_helper(0.05)
		if GameState.orders_done > 0:
			break
	var log: Dictionary = GameState.ledger.today
	_expect(log.jobs.has("洗碗工") and log.plates >= 1, "洗碗工处理脏盘")
	_expect(log.jobs.has("店长") and log.stock > 0, "店长自动补土豆")
	_expect(GameState.orders_done == 1 and log.jobs.has("服务员") and log.jobs.has("厨师"), "员工接力完成薯条 " + str(log.jobs))
	_expect(log.wages > 0 and log.wages < cost and captured, "按上岗秒数记工资")
	main._tick_helper(121)
	_expect(is_equal_approx(float(log.wages), float(cost)), "工资摊完和预付相等")
	_expect(main.workers.all(func(w): return not w.visible), "工时结束回家")
	main._build_shop({"accounts": log}, false, 3)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(main._shop._list.get_child(-1).get_combined_minimum_size().x < 1140, "排班宽度")


func _case_snacks() -> void:
	_boot(44, false)
	_expect(not GameState.active_menu().has(_item(&"jianbing")) and GameState.day_menu().size() == 18, "未买摊车配方不影响老菜单")
	GameState.grant_all()
	main._apply_upgrades()
	var line = main.snacks
	var panel = main.snack_panel
	GameState.stock[&"fixings"] = 1
	var before := GameState.stock_of(&"soup")
	_expect(not line.start(main, "malatang") and GameState.stock_of(&"soup") == before, "麻辣烫缺两份配菜不扣汤")
	for raw in GameState.ingredients():
		GameState.stock[raw.id] = 35
	main.running = true
	panel._process(1.0)
	_expect(StationLibrary.sellable().size() == 28 and panel.choices.size() == 10, "共 28 菜，10 道小吃")
	main.running = false
	for id in line.FOOD:
		var it := _item(StringName(id))
		# 小吃换成和主菜同规格的手绘图（256²），这里只认"有图且够大"，不再锁死旧矢量尺寸
		_expect(it.icon != null and it.icon.get_width() >= 128 and ShopCatalog.recipe_price(it.id) > 0, "图鉴与购买 " + id)
		orders.spawn()
		var guest = orders.customers.back()
		guest.setup(it, guest.position, 100, true)
		var ticket := {}
		line.assign(guest, ticket)
		guest.set_ticket(ticket)
		var raw: Dictionary = StationLibrary.counts_of(it)
		var used: Dictionary = GameState.stock.duplicate()
		var count := 3 if id == "bao" else 1
		panel.show()
		panel._select(id)
		panel.batch = count
		panel._send("start", 0)
		_expect(not line.for_dish(id).is_empty(), id + " 取料")
		if id == "jianbing":
			_expect(not line.start(main, "wrap"), "铁板不可同时开两份")
		for key in raw:
			_expect(int(used[key]) - GameState.stock_of(key) == int(raw[key]) * count, id + "用料 " + String(key))
		var tried := false
		for n in 20:
			var job: Dictionary = line.for_dish(id)
			if job.is_empty():
				break
			var part: Array = line.step(job)
			panel._build()
			if part[1] is Array:
				if not tried and id == "milk_tea":
					var wrong: int = (part[1].find(job.order[part[0]][0]) + 1) % part[1].size()
					_expect(not line.act(id, wrong) and job.miss == 1 and job.selected.is_empty(), "错糖度不能通过")
					line.tick(main, 1)
					panel._build()
					tried = true
				var idx: int = part[1].find(job.order[part[0]][job.selected.size()])
				panel.action_buttons[idx].pressed.emit()
			elif not job.cooking:
				panel.action_buttons[0].pressed.emit()
				line.tick(main, float(part[1]) + 0.1)
				if id == "skewers" and job.step == 1:
					line.restore(JSON.parse_string(JSON.stringify(line.pack())))
			else:
				panel.action_buttons[job.selected.size()].pressed.emit()
		_expect(line.amount(id) == count and GameState.plan.skill(it.id) == count, "小吃完工 " + id)
		panel._send("collect", 0)
		_expect(GameState.hand and GameState.hand.id == it.id and line.amount(id) == count - 1, "小吃出餐 " + id)
		_station(main.ZONE_NAMES[guest.zone]).on_press(player)
		_expect(not guest.active and GameState.hand == null, "窗口收到 " + id)
	_expect(GameState.orders_done == 10, "十道实收")
	line.start(main, "skewers")
	line.act("skewers")
	line.tick(main, 1)
	for i in 2:
		line.act("skewers")
		line.tick(main, 5)
	_expect(line.jobs.is_empty() and line.amount("skewers") == 0, "两次错过翻面会糊")


func _case_district() -> void:
	_boot(20)
	var street := GameState.district
	GameState.stage = &"shop"
	_expect(not street.open(4, true), "地点按章开放")
	_expect(street.open(1, true) and street.open(2, false), "租和买")
	_expect(not street.open(2, true) and street.count() == 3, "同一店址不能重复开业")
	_expect(street.awareness(1) < 0.7, "新店需要积累回头客")
	GameState.day_index += 6
	_expect(is_equal_approx(street.awareness(1), 1.0), "满一章后知名度封顶")
	var before := GameState.stock_of(&"chicken_raw")
	GameState.ledger.average["chicken_raw"] = 4.5
	_expect(street.transfer(0, 1, &"chicken_raw", 3) and street.portions(1) == 3, "调去三份")
	_expect(street._unit(1, &"chicken_raw") == 4.5 and GameState.stock_of(&"chicken_raw") == before - 3, "调拨成本保持")
	_expect(not street.transfer(1, 0, &"chicken_raw", 4), "拒绝透支")
	_expect(street.attend(1) and GameState.stock_of(&"chicken_raw") == 3 and GameState.plan.route == 1, "切换现场库存和风格")
	_expect(street.attend(0) and GameState.stock_of(&"chicken_raw") == before - 3, "原店库存还在")
	_expect(street.supply(2, 6) and street.portions(2) == 6, "一键配齐原料")
	_expect(street.predict(1).tip == "尚未排班", "分店缺人提示")
	street.sites[1].crew = 1
	street.sites[2].crew = 1
	var capacity: int = street.predict(1).capacity
	var other: int = street.predict(2).capacity
	_expect(GameState.upgrade_station("Fryer") and GameState.upgrade_station("Fryer"), "升级现场炸锅")
	_expect(street.predict(1).capacity == capacity, "移动厨房升级不会让全街免费增产")
	_expect(street.upgrade_gear(1) and street.predict(1).capacity > capacity and street.predict(2).capacity == other, "分店独立增产")
	var rate: float = street.production_speed(1)
	street.sites[1].wear = 64
	_expect(street.production_speed(1) < rate and street.maintain(1) and street.production_speed(1) == rate and not street.maintain(1), "保养恢复产能且不重复收费")
	street.sites[1].practice = 19
	var same := street.predict(2)
	street.sites[2].dish = "nuggets"
	_expect(street.rivals(2) == 1 and street.predict(2).demand < same.demand and street.predict(2).fit == 0, "异地照抄菜单分流且不合口味")
	street.sites[2].dish = "burger"
	street.sites[1].crew = 3
	_expect("缺料" in street.predict(1).tip, "分店缺料提示")
	_expect(street.add_seats() and street.upgrade_sign(1), "街区设施")
	GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
	_expect(street.count() == 3 and street.portions(2) == 6 and street.portions(1) == 3, "分店跨存档")
	var wallet := GameState.money
	GameState.orders_done = 10
	_expect(is_equal_approx(street.customer_support(10, 90, 0), street.customer_support(10, 90, 4) * 0.55), "全托管保留部分带客效果")
	var report := street.settle(1.0, 90)
	_expect(report.size() == 2 and report[0].sold == 3 and report[0].lost > 0 and report[1].sold == other, "受库存和人手限制")
	_expect(street.portions(1) == 0 and street.portions(2) == 6 - other, "分店营业扣料")
	_expect(street.crew_level(1) == 2 and street.sites[1].wear == 4 and street.sites[1].gear == 2, "升级和磨损可存档，代班按实际销量升级")
	_expect(report[1].cash == report[1].gross - report[1].wage - report[1].utilities and report[1].net == report[1].cash - report[1].food, "水电计一次，食材不重复扣现金")
	_expect(GameState.money == wallet + report[0].cash + report[1].cash and GameState.ledger.today.branches == report[0].net + report[1].net, "进账与利润分开")
	wallet = GameState.money
	street.settle(1.0)
	_expect(GameState.money == wallet and street.portions(2) == 6 - other and street.sites[1].wear == 4, "幂等结算")
	_expect(street.buy_out(1) and street.rental(1) == 0, "买断免租")
	GameState.day_index += 1
	GameState.orders_done = 0
	var idle := street.settle(1.0)
	_expect(idle[1].net < 0 and idle[1].sold == 0, "亲营零单不再靠挂机领取代班高额利润")
	GameState.day_index = 34
	for day in range(34, 80):
		if GameState.life.day_plan(day).event == 0:
			GameState.day_index = day
			break
	_expect(street.host_festival() and GameState.life.day_plan(GameState.day_index).event == 6 and not street.host_festival(), "平常日办节")
	main._build_shop({}, false, 8)
	var shop = main._shop
	for slot in [0, 1, 3]:
		shop.map_slot = slot
		shop._refresh_lists()
		await get_tree().process_frame
		await get_tree().process_frame
		var board: Control = shop._list.get_child(0)
		_expect(board.get_child_count() >= 6 and board.get_combined_minimum_size().x < 1140, "地图宽度 %d" % slot)


func _case_feast() -> void:
	_boot(48)
	main.service_count = 6  # 聚焦三位街坊、两桌预约和同口散单
	main.running = true
	_expect(GameState.journey.feast(48) and GameState.life.day_plan(48).note.contains("街坊宴"), "终章预告")
	for i in 3:
		orders.spawn()
		var guest = orders.customers.front()
		_expect(guest.ticket.kind == 8 and guest.ticket.person == i, "街坊按约来访")
		orders.try_deliver(guest.orders[0], guest.zone)
	_expect(GameState.journey.banquet.size() == 3, "三位老朋友入席")
	var journey := GameState.journey
	_expect(journey._card(48, 3, 100).name == "老友团聚" and not journey.awarded.has("7"), "三位熟客仅能团聚")
	_expect(journey.next_course(48, 90) < 0 and journey.next_course(48, 86, 8) == 0, "为拼桌提前预留位置")
	GameState.plan.toggle_star(&"fries")
	_expect("炸薯条" in journey.preview() and journey.eligible(journey.feast_menu()), "宴前可查菜，压轴带上招牌")
	for i in 2:
		main.time_left = journey.AT[i] + 0.1
		main._spawn_cooldown = 6.0
		main._process(0.2)
		var guest = orders.customers.front()
		_expect(guest.ticket.get("course") == i and guest.orders.size() == 3 - i and orders.suggest(guest).is_empty(), "按时入场且不能改菜 %d" % i)
		_expect(guest.tag_line.visible and String(journey.DINNER[i]) in guest.tag_line.text, "宴单只标拼桌和压轴")
		if i == 1:
			orders.restore_customer(guest.orders[0], 1, 35, 1, guest.zone)
			orders.customers.reverse()
		journey.restore(JSON.parse_string(JSON.stringify(journey.pack())))
		_expect(journey.next_course(48, main.time_left) == -1 and journey.courses[str(i)] == "waiting", "读档不重复预约")
		for it in guest.orders.duplicate():
			_expect(orders.try_deliver(it, guest.zone), "交付街坊宴 " + it.display_name)
		_expect(journey.courses[str(i)] == "done", "整桌上齐")
		if i == 1:
			_expect(orders.customers.size() == 1 and not orders.customers.front().ticket.has("course"), "同口同菜优先交给压轴桌")
			orders.try_deliver(_item(&"fries"), guest.zone)
	_expect(journey._card(48, 5, 69).name == "满堂彩" and journey._card(48, 5, 70).name == "老字号授匾", "70 分授匾边界")
	main._end_day()
	var stats := GameState.day_stats
	_expect(stats.service.personal == 6 and stats.feast.personal == 6, "一桌送多道菜只算一单，终章纪念卡共用计数")
	_expect(stats.has("feast") and stats.feast.friends == 3 and stats.feast.orders == 6 and stats.feast.group and stats.feast.finale, "纪念卡和生涯数值")
	_expect(GameState.journey.awarded.has("7") and GameState.day_index == 49 and GameState.stage == &"result", "授匾后仍可继续")
	_expect(stats.accounts.bonus >= 300 and stats.feast.favorite != "尚未出餐", "授匾奖金计入利润")
	var money := GameState.money
	GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
	_expect(GameState.journey.card_text(GameState.journey.final_card).contains("老字号授匾"), "荣誉存档")
	_expect(not GameState.journey.feast(49) and GameState.journey.feast(54), "每六天可补宴")
	GameState.day_index = 48
	GameState.journey.close(stats)
	_expect(GameState.money == money, "不重复发奖金")
	for i in 8:
		journey.awarded[str(i)] = 48
	_expect(journey._card(48, 5, 100, 0).name == "老字号授匾" and journey._card(48, 5, 90, 3).name == "老字号授匾", "全自动仍能授匾，参与不满四桌不给金匾")
	_expect(journey._card(48, 5, 90, 4).name == "全街金匾" and journey._card(48, 5, 89, 5).name != "全街金匾", "八章、四桌、九十分金匾边界")
	GameState.orders_wrong = 1
	_expect(journey._card(48, 5, 100, 5).name != "全街金匾", "有错送不给金匾")
	GameState.orders_wrong = 0
	journey.served(0, 54)
	_expect(journey.banquet.size() == 1 and journey.courses.is_empty(), "补宴不沿用上次进度")
	journey.restore({"awarded":{"7":48}, "final":{"name":"老字号授匾"}})
	_expect(journey.awarded.has("7") and journey.high[7] == 6, "旧档已获荣誉有效")
	GameState.stage = &"shop"
	GameState.day_index = 18
	_expect(not journey.invest("prep"), "不能提前投资")
	GameState.day_index = 39
	var price := GameState.crate_price_today(&"tomato")
	var speed := GameState.crew.speed(2)
	var machine := GameState.station_speed("Fryer")
	var funds := GameState.money
	for id in journey.INVESTMENTS:
		_expect(journey.invest(id) and not journey.invest(id), "投资只扣一次 " + id)
		funds -= journey.INVESTMENTS[id][1]
	journey.restore(JSON.parse_string(JSON.stringify(journey.pack())))
	_expect(GameState.money == funds and GameState.crate_price_today(&"tomato") < price and GameState.crew.speed(2) > speed and GameState.station_speed("Fryer") > machine, "长期投入与效果读档")
	var street := GameState.district
	_expect(street.open(1, false) and street.supply(1, 6), "为维修队备货")
	street.sites[1].crew = 2
	GameState.orders_done = 10
	var report := street.settle(1.0, 90)
	_expect(street.sites[1].wear == ceili((report[0].sold + 1) * 0.5), "维修队减慢分店磨损")


func _case_carry() -> void:
	_boot(44)
	var act = main.actions
	var tray := _station("Tray")
	GameState.upgrade_station("Tray")
	tray.receive_item(_item(&"fries"))
	tray.receive_item(_item(&"cola"))
	_expect(act.carried == tray, "买下未摆放的托盘随身带着")
	main.hud._show_carry(&"carry", "搬起")
	var up: Texture2D = main.hud.carry_icon.texture
	main.hud._show_carry(&"putdown", "放下")
	var down: Texture2D = main.hud.carry_icon.texture
	_expect(up and down and up != down and down.get_size() == up.get_size(), "搬起与放下有独立等尺寸图标")
	main.hud._hide_carry()
	var shop = preload("res://ui/shop.gd").new()
	shop.main = main
	main.add_child(shop)
	shop._on_buy_station(&"Tray")
	shop._on_buy_station(&"Tray")
	shop.free()
	var second := _station("Tray2")
	var third := _station("Tray3")
	_expect(not second.tray_item and not third.tray_item and not second.extra.second, "新托盘不能复制第一只的食物")
	_expect(second.global_position != third.global_position and GameState.station_cells.has("Tray3"), "同时购入两只托盘各有空位")
	act.drop_carried_back()
	var original := tray.global_position
	act.toggle_carry(tray)
	main.running = true
	_expect(SaveManager.save_game(), "端起双份托盘时存盘")
	main.queue_free()
	await get_tree().process_frame
	GameState.reset_run()
	_expect(SaveManager.load_game(), "真实文件读回")
	_enter()
	act = main.actions
	tray = _station("Tray")
	_expect(act.carried == tray and tray.get_parent() == player and not tray.monitorable, "恢复端盘姿势")
	_expect(tray.take_tray() == _item(&"fries") and tray.take_tray() == _item(&"cola"), "盘里两份物品仍在")
	act.drop_carried_back()
	_expect(tray.global_position == original and tray.monitorable, "取消搬运回原位")
	var fryer := _station("Fryer")
	fryer.feed(_item(&"strip"))
	player.position = fryer.position
	fryer._process(0.35)
	var elapsed := fryer.progress
	act.toggle_carry(fryer)
	_expect(fryer._sizzle.playing, "移动中的炸锅重新接上油声")
	var snap: Dictionary = JSON.parse_string(JSON.stringify(main._build_snapshot()))
	act.drop_carried_back()
	fryer.progress = 0.0
	main._apply_snapshot(snap)
	_expect(act.carried == fryer and is_equal_approx(fryer.progress, elapsed) and elapsed > 0, "抱着的炸锅还能接着炸")
	act.drop_carried_back()
	_expect(fryer._sizzle.playing, "恢复后重新放下的炸锅仍在响")
	for plan in KitchenPlan.ORDER:
		GameState.station_cells.clear()
		GameState.plan_pin = plan
		main._apply_plan()
		main._seed_tray()
		act.drop_carried_back()
		main._apply_unlocks()
		var seen := {}
		var ok := true
		for st in main.get_node("Stations").get_children():
			if st is Station and st.visible and st.mode != Station.Mode.DELIVER:
				var cell: Vector2i = act.GRID.cell_of(st.global_position)
				if st.z_index != act.GRID.depth(cell.y) + 1 or seen.has(cell) or not KitchenPlan.is_counter(cell, plan) or KitchenPlan.is_top_row(cell):
					print("重叠或悬空 ", plan, " ", st.name, " ", cell, " ", seen.get(cell))
					ok = false
				seen[cell] = st.name
		_expect(ok, String(plan) + " 全设备三托盘无重叠且都在柜台上")
	GameState.plan_pin = &""


## 直接查询物理空间，防止格子表正确但旧碰撞体仍在。
func _case_paths() -> void:
	_boot(8)
	main.set_process(false)
	var act = main.actions
	act.drop_carried_back()
	var split = main.get_node("Split")
	var probe := PhysicsPointQueryParameters2D.new()
	probe.exclude = [player.get_rid()]
	probe.collision_mask = 1
	for id in KitchenPlan.ORDER:
		GameState.plan_pin = id
		for divided in [false, true]:
			split.debug_force(1 if divided else 0)
			main._apply_plan()
			main._apply_unlocks()
			main._rescue_spawns()
			await get_tree().physics_frame
			await get_tree().physics_frame
			var space: PhysicsDirectSpaceState2D = player.get_world_2d().direct_space_state
			var floor_cells := {}
			var mismatch := []
			for y in range(7, 14):
				for x in range(1, 19):
					var c := Vector2i(x, y)
					probe.position = act.GRID.center_i(c)
					var empty := space.intersect_point(probe).is_empty()
					if empty != KitchenPlan.walkable(c, id, divided):
						mismatch.append(c)
					if empty:
						floor_cells[c] = true
			var tag := "%s 分区%s " % [id, divided]
			_expect(mismatch.is_empty(), tag + "实际碰撞与格局一致 " + str(mismatch))
			var reached := {}
			var todo := [Vector2i(1, 7)]
			while todo:
				var current: Vector2i = todo.pop_back()
				if not floor_cells.has(current) or reached.has(current):
					continue
				reached[current] = true
				for step in KitchenPlan.STEPS:
					todo.append(current + step)
				if divided and current.y == 8 and current.x in [8, 10]:
					todo.append(Vector2i(18 - current.x, 8))
			var blocked := []
			for st in main.get_node("Stations").get_children():
				if st is Station and st.visible:
					var cell: Vector2i = act.GRID.cell_of(st.global_position)
					if not KitchenPlan.STEPS.any(func(v): return reached.has(cell + v)):
						blocked.append(st.name)
			_expect(floor_cells.size() == reached.size() and blocked.is_empty(), tag + "全场可走、工位可靠近 " + str(blocked))
			_expect(reached.has(act.GRID.cell_of(player.global_position)) and reached.has(Vector2i(7, 8)) and reached.has(Vector2i(11, 8)), tag + "玩家与开门踏板")
			if id == &"ring" and not divided:
				var wok := _station("Wok")
				var rice := _station("RiceCooker")
				player.position = (wok.position + rice.position) / 2 + Vector2(0, 64)
				await get_tree().physics_frame
				await get_tree().physics_frame
				for st in [wok, rice]:
					player.aiming = player.position.direction_to(st.position)
					player._update_focus()
					_expect(player.target == st and act.nearest_station() == st and main.hud._carry_target() == st,
						"等距按朝向选择，E、G 和触屏一致 " + String(st.name))
			if id == &"lane" and divided:
				player.position = Vector2(555, 544)
				player.touch_move = Vector2(0.15, 0.95)
				_expect(not split.try_portal() and player.position.x < 576, "第 25 天贴墙向下取洋葱不会误穿门")
				player.touch_move = Vector2.RIGHT
				_expect(split.try_portal() and player.position == Vector2(672, 544), "明确朝向门洞才传送")
				player.touch_move = Vector2.ZERO
			if id == &"twin" and not divided:
				player.position = Vector2(673, 715)
				_expect(not player.test_move(player.global_transform, Vector2(0, -118)), "第八天可以穿过旧岛位置")
				player.position = Vector2(108, 595)
				player._update_focus()
				_expect(act.nearest_station() == _station("Fryer") and main.hud._carry_target() == act.nearest_station(), "第七天搬运距离一致")
				player.position = Vector2(544, 788)
	GameState.plan_pin = &""
	_expect(player._snap_dir(Vector2(0.01, -1)) == Vector2.UP and player._snap_dir(Vector2(1, -1)).x > 0.65, "方向容错且保留斜向")
	split.debug_force(0)
	GameState.plan_pin = &"straight"
	GameState.station_cells.clear()
	main._apply_plan()
	main._apply_unlocks()
	player.position = Vector2(288, 865)
	act.toggle_carry()
	player.position = Vector2(544, 736)
	player.aiming = Vector2.UP
	_expect(not act.place_carried() and act.carried == _station("PotatoBox"), "第一次只预告换位")
	_expect(act.place_carried() and _station("CuttingBoard").position == Vector2(288, 928), "确认落点再交换")
	GameState.plan_pin = &""
	GameState.preparing = true
	main.running = true
	var start: float = main.time_left
	main._process(8)
	_expect(main.time_left == start and orders.customers.is_empty() and not _station("PotatoBox").can_interact(player), "布置期间不接单、不加工、不计时")
	main.begin_business()
	main._process(0.1)
	_expect(main.time_left < start and not GameState.preparing and not main.morning.preparing, "开张后起点包含新布局")


func _case_waste() -> void:
	_boot(44)
	var center := _station("DeliveryZone")
	var left := _station("DeliveryZone3")
	var plated := _item(&"tomato_egg_plated")
	orders.restore_customer([plated], 0, 40, 0, 0)
	GameState.take_plate()
	GameState.pick(plated)
	var remaining := GameState.plates_clean
	center.on_press(player)
	_expect(center.dirty == 0 and GameState.hand == plated and not GameState.hand_dirty_marked, "错口不重复计脏盘")
	left.on_press(player)
	_expect(left.dirty == 1 and not GameState.hand and GameState.plates_clean == remaining, "正确窗口交付一只盘子")
	left.dirty = left.DIRTY_MAX
	GameState.pick(plated)
	_expect(not left.can_interact(player) and not left.receive_item(plated), "窗口满盘要先洗")
	GameState.clear_hand()
	var book := GameState.ledger
	book.next_day(GameState.money)
	for i in 5:
		GameState.take_stock(&"potato")
	book.sale([_item(&"fries"), _item(&"fries"), _item(&"fries")], 36)
	var raw: Dictionary = book.unsold_raw()
	_expect(raw.size() == 1 and raw.potato == 2, "两份未售土豆，只算一次")
	var big := _item(&"double_burger")
	var counts := StationLibrary.counts_of(big)
	for raw_id in counts:
		for n in int(counts[raw_id]):
			GameState.take_stock(raw_id)
	book.sale([big], 64)
	_expect(book.unsold_raw() == raw, "双层堡扣足两块肉饼")
	_expect(book.summary(100, 10, 5, GameState.money).profit == 85 - roundi(book.today.food), "损耗已在原料成本中，利润不再扣第二遍")
	var fee := GameState.crew.cost(2, 30)
	GameState.crew.hire(2, 30)
	_expect(GameState.crew.work(2, 29.999999) and is_zero_approx(GameState.crew.left(2)), "消去浮点尾差按时下班")
	_expect(is_equal_approx(float(book.today.staff_cost["厨师"]), float(fee)), "最后一帧结清工钱")


func _case_plan_ahead() -> void:
	_boot(28)
	var life := GameState.life
	var crew := GameState.crew
	var hot := ""
	var forecasts := true
	var shortage := false
	var stable := true
	for day in range(4, 61):
		var cal: Dictionary = life.day_plan(day)
		hot = String(cal.hot)
		var dish := _item(StringName(hot))
		if not dish or int(GameState.UNLOCK_DAY[dish.id]) > day or not cal.note.contains(dish.display_name):
			forecasts = false
		if not String(cal.scarce).is_empty():
			shortage = true
			GameState.day_index = day
			GameState.roll_market()
			var raw := StringName(cal.scarce)
			var ordinary := lerpf(GameState.VOL_MIN, GameState.VOL_MAX, GameState._day_hash(day, raw))
			stable = stable and is_equal_approx(GameState.vol_of(raw), ordinary * 1.5)
	_expect(forecasts, "每天的热门菜都已到开放日")
	_expect(shortage and stable, "短缺只让指定原料再贵 50%")
	GameState.day_index = 28
	GameState.roll_market()
	life.active_plan = life.day_plan(28)
	hot = String(life.active_plan.hot)
	var ratio := life.demand(_item(StringName(hot)))
	life.active_plan.hot = ""
	_expect(is_equal_approx(ratio, life.demand(_item(StringName(hot))) * 1.6), "散点使用预报说的 1.6 倍权重")
	_expect(life.scheduled(30) == 0, "小满在第三十天回来")
	GameState.plan.xp["fries"] = 100
	GameState.plan.service = 2
	var fan := false
	for n in 35:
		var ticket := life.profile(100)
		if ticket.label == "慕名客":
			var dishes: Array = orders._pick_order_list(ticket)
			fan = dishes.size() == 1 and dishes[0].id == &"fries"
			break
	_expect(fan, "老招牌吸引慕名客，接待方式不抢走点名菜")
	_expect(crew.hire(4, 30) and crew.directing(), "店长接管忙时调度")
	GameState.week_revenue = 1000
	GameState.day_revenue = 200
	var reserve := GameState.rent_for() + ceili(1200 * GameState.TAX_RATE)
	_expect(crew.reserve_cash() == reserve, "采购前也要为当日收入留税")
	orders.restore_customer([_item(&"fries")], 0, 2, 40, 1)
	_expect(crew.under_pressure(orders.customers), "低耐心触发调度")
	crew.team[4].dispatch = false
	_expect(not crew.under_pressure(orders.customers), "保留手动排班")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(GameState.to_dict()))
	GameState.reset_run()
	GameState.from_dict(saved)
	_expect(not crew.directing() and crew.left(4) == 30, "调度开关随档走")
	var card := GameState.journey._card(48, 1, 80)
	_expect(card.staff.contains("店长") and GameState.journey.card_text(card).contains("同行伙伴"), "纪念卡记录团队")
	life.outage_left = 6
	life.breakdown = "Fryer"
	life.reservation = "fries"
	GameState.reset_run()
	_expect(life.breakdown.is_empty() and life.reservation.is_empty() and life.outage_left == 0, "新一局没有旧档的故障和取餐预约")


func _button(root: Node, caption: String) -> Button:
	for n in root.find_children("*", "Button", true, false):
		if n.text.begins_with(caption):
			return n
	return null


func _choose(root: Node, caption: String) -> void:
	var b := _button(root, caption)
	var usable := b != null and b.is_visible_in_tree() and not b.disabled
	_expect(usable, "能点选 " + caption)
	if usable:
		b.pressed.emit()
	await _settle()


func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _fits(scroll: ScrollContainer, label: String) -> void:
	var box: Control = scroll.get_child(0)
	_expect(not scroll.get_v_scroll_bar().visible, "不显示系统滚动条 " + label)
	if scroll.has_method("turn") and scroll.rail.visible:
		var last: int = scroll.stops.back()
		_expect(absi(last - roundi(scroll.get_v_scroll_bar().max_value - scroll.get_v_scroll_bar().page)) < 2, "末页可达 " + label)
		_expect(ScreenFit.safe.grow(1).encloses(_box(scroll.rail)), "翻页条在安全区 " + label)
		if not scroll.dock.has_area():
			_expect(_box(scroll).grow(1).encloses(_box(scroll.rail)), "翻页条在面板内 " + label)
		_expect(scroll.rail.size.x <= scroll.size.x + 1 and scroll.previous.size.y >= 43 and scroll.following.size.y >= 43, "翻页热区 " + label)
	var limit := scroll.size.x
	if scroll.get_v_scroll_bar().visible:
		limit -= scroll.get_v_scroll_bar().size.x
	var required := box.get_combined_minimum_size().x
	_expect(required <= limit + 1.0, "%s 宽度 %.0f，可用 %.0f" % [label, required, limit])


func _case_shop() -> void:
	_boot(48)
	var plan := GameState.plan
	var street := GameState.district
	plan.xp["cola"] = 80
	var sold: Array = StationLibrary.sellable()
	GameState.ledger.sale(sold, 1250)
	main._build_shop({"accounts": GameState.ledger.summary(1250, 150, 44, GameState.money)}, false, 0)
	var shop = main._shop
	await _settle()
	for index in shop._tabs.size():
		shop._tabs[index].pressed.emit()
		await _settle()
		_expect(shop._tab == index and shop._list.get_child_count() > 0, "显示 " + shop.TABS[index])
		_fits(shop._scroll, shop.TABS[index])
		if index == 3:
			var staff: Button = shop._list.find_child("Staff0", true, false)
			staff.pressed.emit()
			await _settle()
			await _choose(shop._list, "下一位")
			_expect(shop.staff_detail == 1, "切换岗位详情")
			await _choose(shop._list, "返回人手")
			await _choose(shop._list, "店长调度")
			_expect(not GameState.crew.team[4].dispatch, "可关店长调度")
		elif index == 4:
			await _choose(shop._list, "饮品甜点")
			await _choose(shop._list, "开启改良")
			_expect(plan.route == 4 and plan.improved(&"cola"), "风格、研发真的改变经营")
		elif index == 5:
			await _choose(shop._list, "双人套餐")
			await _choose(shop._list, "撤回一份")
			await _choose(shop._list, "冰可乐")
			await _choose(shop._list, "＋5%")
			await _choose(shop._list, "上架这套")
			_expect(plan.sets[1].ids.size() == 4 and plan.sets[1].mult == 95 and plan.sets[1].on, "重新组合与定价上架")
	await _choose(shop._list, "放学巷")
	await _choose(shop._list, "租店")
	await _choose(shop._list, "补 6 份")
	await _choose(shop._list, "＋")
	_expect(street.sites[1].lease and street.portions(1) >= 6 and street.sites[1].crew == 1, "地图租店备货和排班")
	await _choose(shop._list, "明天亲自看店")
	_expect(street.active == 1 and plan.route == 1, "切换地点")
	shop._tabs[6].pressed.emit()
	await _settle()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SaveManager.path))
	_expect(data.shop_tab == 6 and data.stage == "shop", "不用再购物也记住商店页")
	main.next_day()
	await _settle()
	var price = main._pricing
	_fits(price._scroller, "售价")
	var first: ItemDef = GameState.day_menu().front()
	var row: Control = price._scroller.find_child("Dish_" + String(first.id), true, false)
	_expect(price._list.get_child(0) is Label and "街坊宴" in price._list.get_child(0).text, "价目表顶端预告街坊宴")
	await _choose(price, "预留宴席")
	_expect(plan.reserve_feast and is_equal_approx(plan.flow(), 0.55), "宴会控流")
	row = price._scroller.find_child("Dish_" + String(first.id), true, false)
	await _choose(row, "＋")
	await _choose(price, "设招牌")
	_expect(is_equal_approx(GameState.price_mul(first.id), 1.05) and plan.signature == String(first.id), "调价和设招牌")
	await _choose(price, "停售")
	data = JSON.parse_string(FileAccess.get_file_as_string(SaveManager.path))
	_expect(data.stage == "pricing" and data.menu_plan.paused.has(String(first.id)) and data.menu_plan.signature == "", "临时停售与定价即时存盘")
	main.queue_free()
	await get_tree().process_frame
	GameState.reset_run()
	_expect(SaveManager.load_game(), "读取价目表档")
	_enter()
	await _settle()
	_expect(main._pricing and street.active == 1 and plan.reserve_feast and plan.sets[1].on and plan.paused.has(String(first.id)), "价目表保留宴席安排、新店和双人套餐")
	plan.turnover(49)
	_expect(not plan.reserve_feast, "宴席次日恢复常规接待")
	var book = preload("res://ui/recipe_book.gd").new()
	main.add_child(book)
	await _settle()
	_expect(book._grid.get_child_count() == sold.size() and book._root.size.x <= 1280 and book._root.size.y <= 960, "图鉴完整且容器在视区 " + str(book._root.size))
	for id in [&"grilled_noodles", &"double_burger", &"milk_tea", &"chicken_fried_rice_plated"]:
		book._selected = _item(id)
		book._fill_detail()
		await _settle()
		_fits(book._detail.get_parent(), "图鉴 " + String(id))


func _case_flavors() -> void:
	_boot(44)
	var act = main.actions
	act.drop_carried_back()
	var tray := _station("Tray")
	GameState.upgrade_station("Tray")
	var milk := _item(&"milk_tea")
	var line = main.snacks
	var requests := [
		{"糖度": ["半糖"], "冰量": ["少冰"], "加料": ["珍珠"]},
		{"糖度": ["全糖"], "冰量": ["去冰"], "加料": ["红豆"]}]
	for i in 2:
		orders.restore_customer([milk], i, 60, 0, i)
		orders.customers[i].set_ticket({"flavors": {"milk_tea": requests[i]}, "kind": 0, "id": 4401 + i})
	for i in 2:
		_expect(line.start(main, "milk_tea"), "开始奶茶 %d" % i)
		var job: Dictionary = line.for_dish("milk_tea")
		_expect(job.order == requests[i] and job.zone == i, "下一位口味和窗口匹配")
		for j in 3:
			var part: Array = line.step(job)
			line.act("milk_tea", part[1].find(job.order[part[0]][0]))
		line.act("milk_tea")
		line.tick(main, 1.0)
		line.restore(JSON.parse_string(JSON.stringify(line.pack())))
		line.collect("milk_tea")
		_expect(GameState.hand.matches_order(requests[i]) and not GameState.hand.matches_order(requests[1-i]), "各杯分别封签")
		if i == 0:
			tray.on_press(player)
	_expect(milk.serving.is_empty() and line.unprepared(main, "milk_tea").is_empty(), "没有沾到公共模板或重复制作")
	main.running = true
	_expect(SaveManager.save_game(), "定制菜中途存档")
	main.queue_free()
	await get_tree().process_frame
	GameState.reset_run()
	_expect(SaveManager.load_game(), "读定制小票档")
	_enter()
	tray = _station("Tray")
	_expect(tray.tray_item.serving.order == requests[0] and GameState.hand.serving.order == requests[1], "托盘和手上各自恢复糖冰加料")
	_station("DeliveryZone3").on_press(player)
	_expect(GameState.hand and GameState.hand.serving.zone == 1 and GameState.orders_done == 0, "全糖奶茶送给半糖客人会退回")
	_station("DeliveryZone").on_press(player)
	_expect(not GameState.hand and GameState.orders_done == 1 and orders.customers.front().zone == 0, "收到全糖后仍有半糖客人")
	var server = main.workers[3]
	server.set_active(true)
	_expect(server._plan() and String(server.task.source) == "Tray", "服务员找到托盘上的半糖奶茶")
	server._take()
	_expect(server._carry and server._carry.serving.order == requests[0], "服务员取走的也是那杯")
	server._deliver()
	_expect(GameState.orders_done == 2 and GameState.ledger.today.sold.milk_tea.units == 2, "两杯各记一次，分别交到正确窗口")


## 只评估开店资金。真实开张、点单、耐心、进货、计价和交租。用串行基础加工时间
## 加固定取送时间代替真人走位；不尝试模拟玩家按键、手速或学习过程。
func _case_economy() -> void:
	await _model_career(3.5, true)
	_expect(GameState.rent_for(48) == 391 and GameState.rent_for(600) == 391, "街坊宴后保留长租")
	GameState.combo = 499
	_expect(GameState.combo_hit() == GameState.COMBO_CAP and GameState.combo == 500, "保留连击，赏钱封顶")


func _case_relaxed() -> void:
	await _model_career(7.0, false)


func _model_career(handling: float, expand: bool) -> void:
	seed(8043)
	GameState.reset_run()
	GameState.life.calendar_seed = 93
	GameState.seen_tutorial = true
	var street := GameState.district
	var cash_ok := true
	var sales_ok := true
	var spent := 0
	var total_tax := 0
	var total_rent := 0
	var branch_gain := 0
	var low := 999999
	var purchases := 0
	var missed := 0
	var deliveries := 0
	var lost := 0
	var peak_bonus := 0
	for day in range(1, 49):
		var initial := GameState.money
		GameState.stage = &"shop"
		GameState.roll_market()
		var reserve := GameState.rent_for() + GameState.tax_today() + 40
		for id in GameState.UNLOCK_DAY:
			if not expand and StationLibrary.is_snack(id):
				continue
			if GameState.day_open(id) and not GameState.can_cook(id) and GameState.money >= reserve + GameState.missing_cost(id):
				if GameState.prepare_dish(id):
					purchases += 1
		for i in range(1, street.sites.size() if expand else 1):
			if not street.sites[i].owned and day >= street.SITES[i].at and GameState.money >= reserve + 130 + street.price(i, false):
				street.open(i, false)
				street.sites[i].crew = 2
			if street.sites[i].owned and street.portions(i) < 7 and GameState.money >= reserve + street.kit_cost(i, 6):
				street.supply(i, 6)
		for raw in GameState.unlocked_ingredients():
			if GameState.stock_of(raw.id) <= 3 and GameState.money >= reserve + GameState.crate_price_today(raw.id):
				GameState.buy_crate(raw.id)
		# 单店不买分店、不加新摊，满一周后提价，限制低价菜，按毛利挑招牌。
		if not expand and day >= 7:
			var menu := GameState.day_menu()
			menu.sort_custom(func(a, b): return a.price < b.price)
			var best_rate := 0.0
			if menu.size() >= 5:
				GameState.plan.flip_pause(menu[0].id)
				GameState.plan.flip_pause(menu[1].id)
			if day >= 19:
				GameState.plan.route = 3
			for it in menu:
				GameState.set_price(it.id, 1.15)
				var rate := (GameState.sell_price(it) - GameState.ledger.dish_cost(it)) / (StationLibrary.seconds_of(it) + handling)
				if GameState.can_cook(it.id) and not GameState.plan.paused.has(String(it.id)) and rate > best_rate:
					best_rate = rate
					GameState.plan.toggle_star(it.id)
		GameState.stage = &"day"
		GameState.snap.clear()
		_enter()
		main.running = true
		main._auto_save_t = 500
		GameState.price_markup = GameState.PRICE_LIVE
		var cooldown := 0.0
		var dish: ItemDef
		var zone := -1
		var base := 0
		for second in 140:
			main._process(1.0)
			if not main.running:
				break
			for c in orders.customers.duplicate():
				c._process(1.0)
			if dish:
				cooldown -= 1
				if cooldown <= 0:
					var tips := GameState.day_tips
					GameState.plan.completed(dish)
					if orders.try_deliver(dish, zone):
						deliveries += 1
					else:
						missed += 1
					peak_bonus = maxi(peak_bonus, GameState.day_tips - tips)
					dish = null
			if dish:
				continue
			for c in orders.customers:
				var it: ItemDef = c.pending_items().front()
				if not GameState.can_cook(it.id):
					continue
				var raw := StationLibrary.counts_of(it)
				for id in raw:
					if GameState.stock_of(id) < int(raw[id]):
						GameState.buy_crate(id)
				if not GameState.can_make(it):
					continue
				for id in raw:
					for n in int(raw[id]):
						GameState.take_stock(id)
				dish = it
				zone = int(c.zone)
				cooldown = StationLibrary.seconds_of(dish) + handling + (1.5 if dish.on_plate else 0.0)
				base += 1
				break
		_expect(not main.running, "第 %d 天在补餐时限内完成打烊" % day)
		if GameState.failed:
			_expect(false, "营业第 %d 天未能交租，%s" % [day, GameState.fail_reason])
			return
		GameState.price_markup = 1.0
		var stat: Dictionary = GameState.day_stats
		var rows: Dictionary = stat.accounts
		var cash := int(stat.revenue) - int(stat.rent) - int(stat.tax) - int(rows.stock) - int(rows.capital) \
			- int(rows.payroll) - int(rows.repair) - int(rows.promotion) + int(rows.bonus)
		for branch in stat.branches:
			cash += int(branch.cash)
		cash_ok = cash_ok and cash == int(rows.cash) and cash == GameState.money - initial
		var tracked := int(stat.tips)
		for line in rows.sold.values():
			tracked += int(line.price)
		sales_ok = sales_ok and tracked == int(stat.revenue) and base > 0
		spent += int(rows.stock) + int(rows.capital)
		total_tax += int(stat.tax)
		total_rent += int(stat.rent)
		branch_gain += int(rows.branches)
		low = mini(low, GameState.money)
		lost += int(stat.lost)
		if day in [1, 7, 11, 19, 25, 31, 42, 48]:
			print("[balance] D%d cash=%d revenue=%d orders=%d tips=%d profit=%d shops=%d recipes=%d" % [
				day, GameState.money, stat.revenue, stat.done, stat.tips, stat.net, street.count(), purchases + 1])
		get_tree().paused = false
		main.queue_free()
		await get_tree().process_frame
		main = null
		if day % 6 == 0:
			var save: Dictionary = JSON.parse_string(JSON.stringify(GameState.to_dict()))
			GameState.reset_run()
			GameState.from_dict(save)
	print("[balance] 48 days low=%d done=%d delivered=%d missed=%d lost=%d tax=%d rent=%d buy=%d branch_net=%d peak_tip=%d" % [
		low, GameState.orders_total, deliveries, missed, lost, total_tax, total_rent, spent, branch_gain, peak_bonus])
	_expect(cash_ok and sales_ok, "48 天逐日核对现金、奖金、菜款和小费")
	_expect(GameState.days_played == 48 and GameState.day_index == 49 and not GameState.failed, "从启动资金到第 49 天")
	_expect(total_rent == 9744 and total_tax > 0, "房租和周税累计")
	if expand:
		_expect(street.count() == 6 and branch_gain > 0 and purchases == 27, "资金可用于买齐五家分店和其他 27 道菜")
	else:
		_expect(street.count() == 1 and purchases == 17, "仅靠自营买齐常规菜")
	_expect(GameState.journey.final_card.get("day", 0) == 48, "街坊宴纪念卡可读档")


func _case_restart() -> void:
	GameState.reset_run()
	GameState.day_index = 14
	GameState.week_revenue = 380
	GameState.seen_tutorial = true
	GameState.money = 1200
	GameState.crew.hire(3, 120)
	GameState.set_price(&"fries", 1.10)
	var initial := GameState.money
	_enter()
	main.running = true
	main.time_left = 56.0
	GameState.take_stock(&"potato")
	GameState.add_money(210)
	GameState.buy_crate(&"potato")
	GameState.plan.completed(_item(&"fries"))
	main._tick_helper(23.0)
	orders.spawn()
	_expect(GameState.pending_tax() == ceili(590 * GameState.TAX_RATE), "税额估算包含今天收入")
	_expect(SaveManager.save_game(), "中途断点")
	var size := FileAccess.get_file_as_bytes(SaveManager.path).size()
	main.queue_free()
	await get_tree().process_frame
	GameState.reset_run()
	_expect(SaveManager.load_game(), "读回 56 秒处")
	_enter()
	main.running = true
	_expect(main.time_left == 56 and GameState.crew.left(3) == 97 and GameState.day_revenue == 210, "平常读档保留当前进度")
	SaveManager.save_game()
	var new_size := FileAccess.get_file_as_bytes(SaveManager.path).size()
	_expect(new_size < size * 1.2 and main.morning.snap.is_empty(), "反复存不会套娃")
	get_tree().current_scene = main
	main.pause_menu.open()
	main.pause_menu._restart_day()
	await get_tree().scene_changed
	main = get_tree().current_scene
	get_tree().current_scene = self
	_expect(main.running and main.time_left > 119 and GameState.money == initial and GameState.day_index == 14, "重开恢复开门当刻")
	_expect(GameState.day_revenue == 0 and GameState.stock_of(&"potato") == GameState.START_STOCK and main.orders.customers.is_empty(), "库存、队列和营业额一起归位")
	_expect(GameState.crew.left(3) > 119 and GameState.plan.skill(&"fries") == 0 and is_equal_approx(GameState.price_mul(&"fries"), 1.1), "保留开门前定价，恢复工时与熟练度")
	GameState.add_money(main.service_quota)
	GameState.orders_done = main.service_count-1
	GameState.orders_lost = 1
	main._end_day()
	var after := GameState.money
	main._end_day()
	_expect(GameState.money == after and GameState.day_index == 15 and GameState.pending_tax() == 0, "不重复打烊扣款且本周税清零")


func _case_handover() -> void:
	_boot(44)
	main.actions.drop_carried_back()
	main.running = true
	var stock := GameState.stock_of(&"potato")
	GameState.take_stock(&"potato")
	main.recover_partner_item(_item(&"potato"))
	_expect(GameState.stock_of(&"potato") == stock and main.handover.is_empty(), "断线生料退库")
	var req := {"糖度": ["半糖"], "冰量": ["少冰"], "加料": ["珍珠"]}
	var milk := StationLibrary.portion(&"milk_tea", req)
	main.recover_partner_item(milk)
	_expect(main.snacks.peek("milk_tea").serving == req and main.handover.is_empty(), "搭档的奶茶原口味退台")
	var clean := GameState.plates_clean
	main.recover_partner_item(_item(&"dirty_plate"))
	GameState.pick(_item(&"fries"))
	main.take_handover()
	_expect(GameState.hand.id == &"fries" and main.handover.size() == 1, "交接不挤掉房主手中物品")
	# 带一份已经寄存的脏盘和一份仍在搭档手上的成品存档。
	var remote := preload("res://actors/player/remote_player.gd").new()
	remote.hand = _item(&"tomato_egg_plated")
	var snapshot: Dictionary = main._build_snapshot()
	snapshot.handover = main._pack_handover({2: remote})
	GameState.snap = snapshot
	var dict := GameState.to_dict().duplicate(true)
	_expect(remote.hand.id == &"tomato_egg_plated" and main.handover.size() == 1, "存档不拿走搭档的菜")
	remote.free()
	main.free()
	GameState.from_dict(JSON.parse_string(JSON.stringify(dict)))
	_enter()
	main.running = true
	_expect(main.handover.size() == 2 and main.handover_button.visible and main.snacks.amount("milk_tea") == 1, "重进恢复交接和小吃")
	GameState.clear_hand()
	main.handover_button.pressed.emit()
	_expect(GameState.hand.id == &"dirty_plate" and GameState.plates_clean == clean, "脏盘不会免费洗净")
	GameState.clear_hand()
	main.take_handover()
	_expect(GameState.hand.on_plate and not main.handover_button.visible and main._pack_handover().is_empty(), "带盘的菜只领一次")


func _case_records() -> void:
	var path := SaveManager.path
	SaveManager.path = ""
	var id := SaveManager.new_run()
	GameState.day_index = 32
	GameState.total_revenue = 678
	GameState.orders_total = 16
	GameState.district.street_sales = 123
	GameState.district.street_orders = 9
	GameState.district.sites[1].owned = true
	GameState.crew.team[3].left = 69.0
	GameState.helper_left = 60.0
	GameState.journey.awarded["0"] = true
	_expect(SaveManager.save_game(), "经营记录测试存档")
	var other := SaveManager.new_run()
	var info := SaveManager.record(id)
	_expect(info.sales == 801 and info.served == 25 and info.stores == 2 and info.medals == 1, "全街账合计")
	_expect(info.jobs == ["备菜员", "服务员"], "岗位和旧版雇工工时")
	main = load("res://scenes/main_menu.tscn").instantiate()
	get_tree().root.add_child(main)
	await _settle()
	await _choose(main, "经营记录")
	_expect(_button(main._overlay, "删") == null and _button(main._overlay, "新开一摊") == null, "只读记录页")
	var row: Dictionary = SaveManager.list_saves("day")[0]
	_expect(row.id == id and other != id, "多档选择")
	await _choose(main._overlay, "天数")
	await _choose(main._overlay, "看账本")
	var labels: Array = main._overlay.find_children("*", "Label", true, false)
	_expect(labels.any(func(n): return n.is_visible_in_tree() and n.text == "累计营业额")
		and labels.any(func(n): return n.is_visible_in_tree() and n.text == "¥801")
		and labels.any(func(n): return n.is_visible_in_tree() and n.text == "25 单")
		and labels.any(func(n): return n.is_visible_in_tree() and "尚有工时" in n.text and "服务员" in n.text),
		"选档查看显示全街数据")
	_expect(SaveManager.current_id == other and GameState.day_index == 1, "查看记录不切档")
	await _choose(main._overlay, "返回")
	_expect(main.record_order == 1 and _button(main._overlay, "看账本") != null, "账本返回保留排序")
	await _choose(main._overlay, "返回")
	await _choose(main, "操作说明")
	var card: Control = main._overlay.get_child(1)
	_expect(card.size.y < 960 and card.size.x < 1280 and card.position.y >= 0, "操作说明可完整放下")
	# 取消慢加载期间的开房请求，不应在后台切档或建立房间。
	main._close_overlay()
	main._on_host("missing-test-slot")
	var loading := main._overlay.find_child("Loading", true, false) as ProgressBar
	_expect(loading != null, "候场显示真实进度")
	for i in 3:
		await get_tree().process_frame
	_expect(is_instance_valid(loading) and loading.value > 0, "分批加载更新进度")
	main._close_overlay()
	if Net.preparing_kitchen():
		var n := SaveManager.list_saves().size()
		main._on_new_game()
		_expect(is_instance_valid(main._overlay), "转单机时共享读取并允许返回")
		main._close_overlay()
		_expect(SaveManager.list_saves().size() == n, "加载期间返回不创建多余存档")
	_expect(await Net.prepare_kitchen(), "取消后仍能复用预读资源")
	await _settle()
	_expect(not Net.is_online() and not is_instance_valid(main._overlay) and SaveManager.current_id == other, "取消开房不改变当前档")
	await main._on_host("missing-test-slot")
	var prompts: Array = main._overlay.find_children("*", "Label", true, false)
	_expect(not Net.is_online() and prompts.any(func(n): return "无法读档" in n.text), "缓存命中也检查开房存档")
	main._close_overlay()
	Net.kitchen_scene = null
	SaveManager.path = path


func _case_sound() -> void:
	for id in [&"ambience", &"sizzle"]:
		var stream: AudioStreamWAV = Sfx._streams[id]
		var pcm := stream.data
		var end := stream.loop_end * 2
		_expect(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and end + 2 == pcm.size()
			and pcm.decode_s16(end) == pcm.decode_s16(0), "循环末端可读并衔接首帧 " + str(id))
	for voice in Sfx._pool:
		_expect(voice.bus == &"SFX", "短音效接入音效通道")
	for id in Sfx.FOLEY:
		_expect(Sfx.has_sound(StringName(id)) and Sfx._streams[StringName(id)].get_length() > 0.08, "拟音 " + id)
	for id in Sfx.ALTERNATES:
		var variant := StringName(String(id) + "_alt")
		_expect(Sfx.has_sound(variant) and Sfx._streams[variant].get_length() > 0.08, "第二种拟音 " + String(id))
	var start := Sfx._next
	Sfx.play(&"scrape")
	var next := Sfx._next
	Sfx.play(&"scrape")
	_expect(Sfx._pool[start].stream != Sfx._pool[next].stream, "连续刮铲换一次声音")
	var music = Sfx.score
	music.home()
	_expect(music.player.bus == &"Music" and absf(music.player.stream.get_length() - 40.0) < 0.1, "菜单曲")
	_boot(1, false)
	_expect(main._ambience.bus == &"Street" and _station("Fryer")._sizzle.bus == &"SFX", "街声与锅声独立")
	_expect(music.track == music.DAY and absf(music.player.stream.get_length() - 120.0) < 0.1, "两分钟营业曲")
	music.service(44, 35.0)
	_expect(music.offset == 35.0 and music.section == &"live", "断点续播")
	get_tree().paused = true
	music._process(0.1)
	_expect(music.player.stream_paused, "暂停保留乐段")
	get_tree().paused = false
	music._process(0.1)
	_expect(not music.player.stream_paused, "恢复继续")
	music.service(19, 2)
	_expect(music.track == music.NIGHT, "夜市变奏")
	for channel in Settings.CHANNELS:
		var bus := AudioServer.get_bus_index(Settings.CHANNELS[channel])
		var old_value: float = Settings.get(String(channel) + "_volume")
		Settings.set_level(channel, 0)
		_expect(AudioServer.is_bus_mute(bus), "零音量静音 " + String(channel))
		Settings.set_level(channel, old_value)
		_expect(not AudioServer.is_bus_mute(bus), "恢复 " + String(channel))
	var saved := Settings.master_volume
	Settings._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	Settings.apply()
	_expect(AudioServer.is_bus_mute(0) and Settings.master_volume == saved, "切后台只静音，不动设置")
	Settings._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	_expect(not AudioServer.is_bus_mute(0), "回前台恢复")
	Settings.set_level(&"master", 0)
	Settings._notification(NOTIFICATION_APPLICATION_PAUSED)
	Settings._notification(NOTIFICATION_APPLICATION_RESUMED)
	_expect(AudioServer.is_bus_mute(0), "玩家本来静音，恢复时保持")
	Settings.set_level(&"master", saved)
	Settings.set_level(&"music", 0.35)
	Settings.music_volume = 0.7
	Settings.load_settings()
	_expect(is_equal_approx(Settings.music_volume, 0.35), "保存音乐音量")
	Sfx.play(&"alarm")
	music._process(0.1)
	_expect(music._damp > 0.5, "警报压低音乐")
	music._process(1.0)
	_expect(music._damp == 0, "警报结束回到原音量")
	var message: Dictionary = main.coop.pack()
	message.ping = "小方　帮忙出餐"
	message.left = 2.8
	Sfx._last_ms.erase(&"ping")
	main.coop.restore(message)
	main.coop.restore(message, true)
	_expect(not Sfx._last_ms.has(&"ping"), "首包和相同快照不响")
	message.ping = "小方　缺原料"
	main.coop.restore(message, true)
	_expect(Sfx._last_ms.has(&"ping") and music._duck > 0, "收到新呼叫短暂降低配乐")
	for i in 12:
		Sfx.play(&"put")
		Sfx.play(&"seal")
	_expect(Sfx._pool[-1].stream == Sfx._streams[&"alarm"] and Sfx._pool[-2].stream == Sfx._streams[&"ping"], "脚步与封杯挤不掉警报和搭档呼叫")
	music.player.stop()


func _case_controls() -> void:
	_boot(1, false)
	main.running = true
	main.pause_menu.confirm_close()
	_expect(RunMode.challenge.paced_shift and not main.pause_menu._verify.visible and main.running, "按波次营业时不能提前打烊")
	main.queue_free()
	await get_tree().process_frame
	# 旧存档仍保留手动打烊确认。
	_boot(1, false, true)
	main.running = true
	var pause = main.pause_menu
	main.hud._refresh_live_ui()
	main.hud.btn_close.pressed.emit()
	_expect(pause.visible and get_tree().paused and main.running, "顶栏只能打开暂停")
	pause.confirm_close()
	_expect(pause._verify.visible and pause._cancel.has_focus() and main.running, "打烊默认选继续营业")
	pause.confirm_close()
	_expect(main.running and pause._verify.visible, "重复按下不当作确认")
	pause._cancel.pressed.emit()
	_expect(main.running and not get_tree().paused, "取消能继续营业")
	pause.open()
	pause._open_settings()
	var prefs = pause._settings
	_expect(prefs._sliders.size() == 4, "设置提供四路音量")
	var tab_ok := true
	for direction in [-1, 1]:
		for i in 15:
			tab_ok = tab_ok and ScreenFit.cycle_focus(direction) and prefs.is_ancestor_of(get_viewport().gui_get_focus_owner())
	_expect(tab_ok, "键盘循环不会选中设置背后的营业按钮")
	for key in prefs._sliders:
		var slider: HSlider = prefs._sliders[key]
		var before := slider.value
		slider.value = 0.0
		_expect(AudioServer.is_bus_mute(AudioServer.get_bus_index(Settings.CHANNELS[key])), "静音滑杆 " + String(key))
		slider.value = before
	for key in [&"low_motion", &"left_handed", &"strong_contrast", &"force_stick"]:
		prefs._checks[key].button_pressed = true
		Settings.set(key, false)
		Settings.load_settings()
		_expect(Settings.get(key), "偏好落盘 " + String(key))
		prefs._checks[key].button_pressed = false
	prefs._scale_btn.pressed.emit()
	_expect(Settings.text_step == 1 and prefs._sample.get_theme_font_size("font_size") > 16, "字号预览")
	Settings.preference(&"text_step", 0)
	prefs.dismiss()
	_expect(pause._setting_button.has_focus() and pause._card.visible, "返回设置来源按钮")
	pause.close()
	pause.confirm_close()
	pause._confirm.pressed.emit()
	_expect(not main.running and main._settled and not pause.visible, "确认后才结账")


const SCREENS := [Vector2(1280, 960), Vector2(1920, 1080), Vector2(1366, 768), Vector2(1024, 768),
	Vector2(844, 390), Vector2(667, 375), Vector2(390, 844), Vector2(844, 390)]


func _simulate_screen(index: int) -> void:
	var view: Vector2 = SCREENS[index]
	var inset := Vector4(42, 0, 24, 18) if index == SCREENS.size() - 1 else Vector4.ZERO
	ScreenFit.canvas = view * maxf(1280.0 / view.x, 960.0 / view.y)
	ScreenFit.measure(view, inset)


func _box(b: Control) -> Rect2:
	return b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)


func _hit_box(b: Control) -> Rect2:
	if b.has_method("hit_rect"):
		return b.get_global_transform_with_canvas() * b.hit_rect()
	return _box(b)


func _targets(controls: Array, caption: String, primary: Control = null) -> void:
	var problems: Array = []
	for i in controls.size():
		var a: Control = controls[i]
		var r := _hit_box(a)
		var side := (64.0 if a == primary else 44.0) * ScreenFit.unit
		if minf(r.size.x, r.size.y) + 0.2 < side or not ScreenFit.safe.grow(0.1).encloses(r):
			problems.append("%s %s" % [a.name, r])
		for j in i:
			if r.intersects(_hit_box(controls[j])):
				problems.append("%s %s 碰 %s %s" % [a.name, r, controls[j].name, _box(controls[j])])
	_expect(problems.is_empty(), "%s %s" % [caption, problems])


func _touch(id: int, at: Vector2, down: bool, cancelled := false) -> InputEventScreenTouch:
	var e := InputEventScreenTouch.new()
	e.index = id
	e.position = at
	e.pressed = down
	e.canceled = cancelled
	return e


func _check_bar(desk, hud, caption: String) -> void:
	var zones := [desk._assets, desk._clock, hud.hand_card, desk.alerts, hud.action_pad, hud.stick, hud.wheel,
		hud.special_panel, hud.btn_shop, hud.btn_close, hud.guide_btn, main.snack_panel.launcher]
	if desk._helper:
		zones.append(desk._helper)
	_expect(_box(desk._assets).grow(0.1).encloses(_box(desk.recipes)), "菜谱嵌入资产栏 " + caption)
	_expect(_box(hud.hand_card).end.x <= _box(hud.guide_btn).position.x and _box(hud.guide_btn).end.x < _box(hud.btn_shop).position.x, "手持、指南、商店顺序 " + caption)
	var issues := []
	for i in zones.size():
		var rect := _box(zones[i])
		if not ScreenFit.safe.grow(0.2).encloses(rect):
			issues.append([zones[i].name, rect])
		for j in i:
			if rect.intersects(_box(zones[j])):
				issues.append([zones[i].name, rect, zones[j].name, _box(zones[j])])
	_expect(issues.is_empty(), "顶栏区域 " + caption + str(issues))
	_expect(desk.recipes.is_visible_in_tree() and hud.time_label.is_visible_in_tree() and hud.money_label.is_visible_in_tree(), "菜谱与读数常驻 " + caption)


func _case_layout() -> void:
	_boot(44)
	main.set_process(false)
	main.running = true
	var hud = main.hud
	var desk = hud.desk
	var receipt = desk.receipt
	Settings.preference(&"force_stick", true)
	for i in 10:
		orders.restore_customer([_item(&"fries"), _item(&"fries"), _item(&"cola"), _item(&"milk_tea")], i, 45, 0, [1, 0, 2][i % 3])
		orders.customers.back().set_ticket({"id": 44006 + i, "parts": {"0": 2, "1": 1}, "label": "小满",
			"flavors": {"milk_tea": {"糖": ["半糖"], "冰": ["少冰"], "配料": ["珍珠"]}}})
	var guest = orders.customers[0]
	guest.restore_done([false, false, true, false])
	await _settle()
	# 已拍板的样式：价签压在最后一张菜的右下角，允许压图，但不许出图区右下
	var tag := _box(guest._price_tag)
	var art := _box(guest._icons)
	_expect(tag.end.x <= art.end.x + 0.5 and tag.end.y <= art.end.y + 0.5 and tag.position.x >= art.position.x, "价签贴菜图右下角不出界")
	for cell in guest._icons.get_children():
		var img := _box(cell.get_node("Img"))
		var tick := _box(cell.get_node("Tick"))
		_expect(tick.end.x <= img.end.x + 0.5 and tick.end.y <= img.end.y + 0.5, "交付状态徽章在图右上角内")
	for i in SCREENS.size():
		Settings.preference(&"text_step", i % 3)
		_simulate_screen(i)
		await _settle()
		desk.refresh()
		var name := "%s / %d" % [SCREENS[i], i]
		_expect(ScreenFit.safe.grow(0.1).encloses(ScreenFit.world * Rect2(Vector2.ZERO, ScreenFit.BASE)), "保留外圈 " + name)
		var taps := [hud.btn_close, hud.btn_shop, hud.guide_btn, main.snack_panel.launcher, desk.recipes, hud.action_pad, hud.stick, hud.wheel, hud.carry_btn]
		_expect(desk.recipes.text == "菜谱" and not main.has_node("RecipeBoard"), "顶栏仅保留菜谱入口 " + name)
		var paused_before := get_tree().paused
		desk.recipes.pressed.emit()
		_expect(desk.book.get_script() == preload("res://ui/recipe_book.gd") and get_tree().paused and Net.inputs_locked(), "单机暂停查菜谱 " + name)
		desk.book._leave()
		await _settle()
		_expect(get_tree().paused == paused_before and not Net.inputs_locked(), "关闭菜谱恢复营业 " + name)
		if not ScreenFit.portrait:
			var h := (ScreenFit.world * Rect2(Vector2.ZERO, ScreenFit.BASE)).size.y
			_expect(is_equal_approx(_box(desk._assets).size.y / h, 52.0 / 960), "横屏资产栏比例 " + name)
		_targets(taps, "营业 " + name, hud.action_pad)
		if ScreenFit.compact and not ScreenFit.portrait:
			var move := _box(hud.stick).get_center()
			var act := _box(hud.action_pad).get_center()
			_expect(absf(move.y - act.y) < 1 and move.x - ScreenFit.safe.position.x >= 78 * ScreenFit.unit
				and act.y > _box(hud.wheel).end.y and act.y > _box(hud.carry_btn).end.y, "主键与移动同高且低于辅助键 " + name)
		_check_bar(desk, hud, name)
		var initial := _box(hud.money_label)
		ScreenFit.touch = not ScreenFit.touch
		ScreenFit.input_changed.emit()
		_expect(initial.is_equal_approx(_box(hud.money_label)) and desk.recipes.visible, "切换输入不改变顶栏 " + name)
		ScreenFit.touch = not ScreenFit.touch
		ScreenFit.input_changed.emit()
		for caption in [hud.action_cap, hud.carry_cap, hud.wheel_tip]:
			var px: float = caption.get_theme_font_size("font_size") * caption.get_global_transform_with_canvas().x.length() / ScreenFit.unit
			_expect(px >= 12.9, "操作说明有效字号 " + name + " %.1f" % px)
		taps.erase(hud.wheel)
		_targets(taps, "搬台 " + name)
		Settings.preference(&"left_handed", true)
		desk.refresh()
		var swapped := [hud.btn_close, hud.btn_shop, hud.guide_btn, main.snack_panel.launcher, desk.recipes, hud.action_pad, hud.stick, hud.wheel, hud.carry_btn]
		_targets(swapped, "左手 " + name, hud.action_pad)
		Settings.preference(&"left_handed", false)
		var keep_deals: int = guest.deals
		var keep_mul: float = guest.pay_mul
		guest.restore_deal(0, 1.0)
		var cost: int = guest.price_now()
		orders._unhandled_input(_touch(3, _box(guest.bubble).get_center(), true))
		await _settle()
		_expect(receipt.visible and receipt.selected == int(guest.ticket.id) and guest.deals == 0, "气泡查单不让价 " + name)
		receipt.choose(44007)
		_expect(receipt.selected == 44007, "票内切换单号 " + name)
		receipt.close()
		orders._unhandled_input(_touch(3, guest.get_global_transform_with_canvas() * Vector2(0, -32), true))
		_expect(guest.deals == 1 and guest.price_now() < cost, "点客人本人让价 " + name)
		receipt.open(44006)
		await _settle()
		guest.restore_deal(keep_deals, keep_mul)
		_targets([receipt._back, receipt._deal, receipt._slots.get_child(0), receipt._slots.get_child(9)], "票面 " + name)
		receipt._slots.get_child(9).pressed.emit()
		_expect(receipt.selected == 44015, "第十张票可选 " + name)
		receipt.choose(44006)
		for a in orders.customers:
			for b in orders.customers:
				if a != b:
					_expect(not _box(a.bubble).intersects(_box(b.bubble)), "多菜气泡不重叠 " + name)
		_expect(ScreenFit.safe.grow(1).encloses(_box(receipt._paper)), "纸票完整 " + name)
		receipt.close()
	for view in [Vector2(568, 320), Vector2(960, 720), Vector2(2560, 1440), Vector2(3440, 1440), Vector2(2400, 1080), Vector2(667, 375), Vector2(390, 844)]:
		ScreenFit.canvas = view * maxf(1280.0 / view.x, 960.0 / view.y)
		ScreenFit.measure(view)
		for index in [0, 1, 2, 3]:
			Settings.preference(&"hud_step", index)
			await _settle()
			desk.refresh()
			await _settle()
			_check_bar(desk, hud, str([view, index]))
			if view.y <= 375:
				Settings.preference(&"left_handed", true)
				desk.refresh()
				await _settle()
				_check_bar(desk, hud, "左手 " + str([view, index]))
				Settings.preference(&"left_handed", false)
			_targets([desk.recipes, hud.btn_shop, hud.btn_close, hud.guide_btn, hud.action_pad, hud.stick, hud.wheel], "缩放 " + str([view, index]), hud.action_pad)
	Settings.preference(&"hud_step", 1)
	_simulate_screen(SCREENS.size() - 1)
	_expect(receipt._rows[0].get_node("Dish/Title").text.ends_with(" A") and receipt._rows[1].get_node("Dish/Title").text.ends_with(" B"), "同菜保留份序")
	_expect(receipt._rows[2].get_node("Status").text.contains("已交") and receipt._rows[3].get_node("Dish/Flavor").text == "半糖 · 少冰 · 珍珠", "完成标记与口味")
	receipt.open(44006)
	var deals_before_btn: int = guest.deals
	receipt._deal.pressed.emit()
	_expect(guest.deals == deals_before_btn + 1, "显式让价只执行一次")
	guest.active = false
	receipt.haggle()
	_expect(orders.customers[1].deals == 0, "离队后不会让错单")
	receipt.close()
	hud._on_stick_input(_touch(5, Vector2(150, 84), true))
	GameState.pick(_item(&"fries"))
	hud._refresh_wheel()
	if main.actions.carried:
		hud._on_wheel_input(_touch(8, Vector2(68, 68), true))
		_expect(not player.charging, "抱着台子不能投掷")
		main.actions.drop_carried_back()
	hud._on_wheel_input(_touch(8, Vector2(68, 68), true))
	hud._on_stick_input(_touch(8, Vector2.ZERO, false))
	_expect(player.touch_move.x > 0.9 and player.charging, "双指互不抢占 %s / %s / %s / %s" % [player.touch_move, player.charging, hud._stick_finger, hud._wheel_finger])
	var drag := InputEventScreenDrag.new()
	drag.index = 8
	drag.position = Vector2(126, 68)
	hud._on_wheel_input(drag)
	_expect("格" in hud.wheel_tip.text and _box(hud.wheel_tip).end.y <= _box(hud.wheel).position.y, "投掷距离写在手指上方")
	hud._on_wheel_input(_touch(8, Vector2(80, 75), false, true))
	_expect(not player.charging and player.touch_move.x > 0.9 and GameState.hand != null, "取消投掷不会停走或误扔")
	GameState.clear_hand()
	var debris := preload("res://actors/waste/waste.gd").new()
	debris.setup(_item(&"fries"), true)
	main.add_child(debris)
	player.target = debris
	hud._process(0.016)
	_expect(hud.action_pad.visible and hud.action_cap.text == "捡起废料", "靠近废料显示拾取提示")
	hud._on_action_pad()
	_expect(GameState.hand and GameState.hand.id == &"waste", "触屏能捡起投掷落空产生的废料")
	GameState.clear_hand()
	var crate = _station("PotatoBox")
	player.target = crate
	hud._process(0.016)
	_expect(hud.action_pad.visible and hud.action_cap.text == "取土豆" and hud.quests._steps[0].tip.contains(hud.action_cap.text), "第一步说明与操作键同名")
	hud._pad_input(hud.action_pad, _touch(8, Vector2(48, 48), true))
	hud._pad_input(hud.action_pad, _touch(8, Vector2(48, 48), false))
	_expect(player.touch_move.x > 0.9 and GameState.hand and GameState.hand.id == &"potato", "移动中另一根手指能取料")
	Settings.preference(&"left_handed", true)
	_expect(player.touch_move.is_zero_approx() and _box(hud.stick).position.x > _box(hud.action_pad).position.x, "换手会松摇杆并镜像")
	hud._on_stick_input(_touch(5, Vector2(150, 84), true))
	main.pause_menu.open()
	_expect(player.touch_move.is_zero_approx(), "打开弹层不会持续走动")
	main.pause_menu.close()
	for key in [&"left_handed", &"force_stick", &"text_step"]:
		Settings.preference(key, 0)
	ScreenFit.refresh()


## 仅投递到当前无头测试里的控件，坐标包含屏幕缩放与安全区。
func _swipe_pages(view, delta: Vector2) -> void:
	var xf: Transform2D = view.get_global_transform_with_canvas()
	var point: Vector2 = view.size * 0.5
	var down := InputEventScreenTouch.new()
	down.position = xf * point
	down.pressed = true
	view._input(down)
	var drag := InputEventScreenDrag.new()
	drag.position = xf * (point + delta)
	view._input(drag)
	var up := InputEventScreenTouch.new()
	up.position = drag.position
	view._input(up)


func _case_buying() -> void:
	_boot(48)
	main._build_shop({}, false, 2)
	var shop = main._shop
	await _settle()
	for index in [0, 3, 4, 5, 6, 7]:
		Settings.preference(&"text_step", 2 if index in [3, 5, 6] else 0)
		_simulate_screen(index)
		await _settle()
		_expect(ScreenFit.safe.grow(1).encloses(_box(shop._sheet)), "商店安全区 %d" % index)
		for tab in ([2] if index in [0, 7] else [0, 1, 3, 4, 5, 6, 7, 8, 2]):
			shop._show_tab(tab)
			await _settle()
			var caption := "%s 商店%s" % [SCREENS[index], shop.TABS[tab]]
			_fits(shop._scroll, caption)
			if index == 4 and tab == 0:
				var cash := GameState.money
				GameState.owned_stations.erase("Grill")
				await _choose(shop._categories, "机器")
				var grid: GridContainer = shop._catalog_grid
				_expect(grid.columns == 3 and _box(shop._scroll).grow(1).encloses(_box(grid.get_child(8))), "横屏首屏完整显示九张工位卡")
				var grill: Button = grid.get_child(2).get_child(0)
				_expect(grill.accessibility_name.begins_with("煎台"), "工位名称可读")
				grill.pressed.emit()
				await _settle()
				_expect(GameState.money == cash and shop._purchase.visible and not shop._purchase.disabled, "选中工位只预览，不扣款")
				_targets([shop._menu,shop._purchase,shop._next,shop._scroll.previous,shop._scroll.following], "工位选购")
				await _choose(shop, "买下")
				_expect(GameState.owns_station("Grill") and GameState.money == cash-ShopCatalog.station_price(&"Grill") and not shop._purchase.visible, "确认购买只扣一次并刷新选择")
			var taps := [shop._menu, shop._next]
			if shop._categories.visible:
				taps.append_array(shop._categories.get_children())
			for b in shop._tabs + shop._groups:
				if b.visible:
					taps.append(b)
			_targets(taps, caption)
			_expect(shop._scroll.size.y >= 96, "能看到一整行 " + caption)
	shop._scroll.scroll_vertical = 0
	var catalog = shop._scroll
	_expect(catalog.stops.size() > 1 and catalog.rail.visible, "小屏商店翻页入口")
	catalog.following.pressed.emit()
	_expect(catalog.scroll_vertical == catalog.stops[1], "点按切下一页")
	catalog.previous.pressed.emit()
	_expect(catalog.scroll_vertical == 0, "点按回第一页")
	var before_cash := GameState.money
	_swipe_pages(catalog, Vector2(-108, 3))
	_expect(catalog.scroll_vertical == catalog.stops[1] and GameState.money == before_cash, "横向滑动翻页不下单")
	_swipe_pages(catalog, Vector2(102, 0))
	_expect(catalog.scroll_vertical == 0, "右划返回")
	_swipe_pages(catalog, Vector2(0, -12))
	_expect(catalog.scroll_vertical == 12 and GameState.money == before_cash, "短拖精确跟手")
	catalog.turn(-1)
	var card = shop._list.find_child("Crate_potato", true, false)
	var buy: Button = card.find_child("Buy", true, false)
	var more: Button = card.find_child("More", true, false)
	shop._scroll.ensure_control_visible(buy)
	_expect(not card.find_child("Sell", true, false) and _box(buy).size.y >= 43.9 * ScreenFit.unit, "进货页默认只露进货")
	var have := GameState.stock_of(&"potato")
	var money := GameState.money
	var price := GameState.crate_price_today(&"potato")
	more.pressed.emit()
	await _settle()
	card = shop._list.find_child("Crate_potato", true, false)
	_expect(GameState.money == money and card.find_child("Sell", true, false), "展开卖回不交易")
	buy = card.find_child("Buy", true, false)
	buy.pressed.emit()
	await _settle()
	_expect(GameState.money == money - price and GameState.stock_of(&"potato") > have, "进一箱只扣一次")
	_expect(shop._tab == 2, "买完保持页面")
	shop._scroll.scroll_vertical = 110
	var saved: int = shop._scroll.scroll_vertical
	shop._show_tab(1)
	await _settle()
	shop._show_tab(2)
	await _settle()
	_expect(saved > 0 and absi(shop._scroll.scroll_vertical - saved) <= 1, "切页回来在原行")
	Settings.preference(&"text_step", 0)
	ScreenFit.refresh()


func _case_checkout() -> void:
	_boot(48)
	var book := GameState.ledger.summary(175, 75, 20, GameState.ledger.balance - 40)
	book.capital = 120
	var stats := {"net": 80, "revenue": 175, "accounts": book, "done": 5, "tax": 20, "rent": 75, "branches": []}
	for i in 6:
		stats.branches.append({"name": GameState.district.SITES[i].name, "dish": "薯条", "sold": i, "gross": i * 15, "food": i * 5, "wage": 9, "rent": 0, "net": i * 10 - 9, "lost": i})
	main._show_day_result(stats)
	var result = main._day_result
	await _settle()
	_expect(result._profit.text == "+¥80" and result._cash.text == "−¥40", "并排显示利润与钱包变化")
	_expect(result._why.text.contains("少 ¥120") and result._why.text.contains("设备"), "解释主要差异")
	_expect(not result._branches.visible and result._branches.get_child_count() == 6, "六店独立明细折叠")
	await _choose(result, "分店明细")
	_expect(result._branches.visible, "单独展开分店")
	await _choose(result, "逐项收支")
	for i in [0, 2, 4, 5, 6, 7]:
		Settings.preference(&"text_step", 2 if i % 2 else 0)
		_simulate_screen(i)
		await _settle()
		_expect(ScreenFit.safe.grow(1).encloses(_box(result._sheet)), "收银安全区 %d %s %s" % [i,_box(result._sheet),ScreenFit.safe])
		_targets([result._menu, result._buy, result._next], "打烊页 %d" % i)
		_fits(result._scroll, "六店明细 %d" % i)
		_expect(result._scroll.size.y > 68, "明细可滚动 %d" % i)
	result._buy.pressed.emit()
	await _settle()
	_expect(main._shop and main._shop._tab == 2, "账单直达进货")
	Settings.preference(&"text_step", 0)
	ScreenFit.refresh()


func _case_carts() -> void:
	_boot(44)
	main.set_process(false)
	main.running = true
	var panel = main.snack_panel
	var art := preload("res://core/snack_art.gd")
	var previews := {}
	for id in ["milk_tea", "tea", "fruit", "haw", "onion_box", "GriddleCart", "CoalCart", "PotCart", "SweetCart"]:
		var image: Image = art.icon(id).get_image()
		var bounds := image.get_used_rect()
		var key := hash(image.get_data())
		_expect(bounds.has_area() and not previews.has(key), "独立图标 " + id)
		previews[key] = true
		if id == "onion_box":
			_expect(art.icon(id).get_meta(&"art_bottom") == bounds.end.y - image.get_height() * 0.5, "洋葱料箱直接记录底边")
	for raw in GameState.ingredients():
		GameState.stock[raw.id] = 10
	panel._process(1.0)
	panel.toggle()
	panel._select("milk_tea")
	panel._send("start", 0)
	panel._filter(1)
	_expect(panel._list == ["milk_tea"] and panel._preview.prepared_steps() == 0, "在做筛选只显示当前单")
	var job: Dictionary = main.snacks.for_dish("milk_tea")
	for i in [1, 3, 4, 5, 6, 7]:
		_simulate_screen(i)
		await _settle()
		var taps: Array = [panel._close]
		taps.append_array(panel._filters)
		taps.append_array(panel.action_buttons)
		_targets(taps, "小吃 %s" % SCREENS[i])
		_expect(ScreenFit.safe.grow(0.1).encloses(_box(panel)), "小吃留在安全区")
	for stage in 3:
		var part: Array = main.snacks.step(job)
		panel._send("act", part[1].find(job.order[part[0]][0]))
		_expect(panel._preview.prepared_steps() == stage + 1, "杯中工序 %s" % stage)
	panel._send("act", 0)
	main.snacks.tick(main, 3.0)
	panel._process(0.5)
	_expect(panel.filter == 2 and main.snacks.amount("milk_tea") == 1, "完工后转入待取")
	panel._send("collect", 0)
	_expect(not panel.visible and GameState.hand and GameState.hand.id == &"milk_tea", "取完收起")
	ScreenFit.refresh()




func _case_front() -> void:
	var path := SaveManager.path
	SaveManager.path = ""
	main = load("res://scenes/main_menu.tscn").instantiate()
	get_tree().root.add_child(main)
	await _settle()
	var id := SaveManager.new_run()
	GameState.day_index = 29
	GameState.district.active = 4
	GameState.district.sites[4].owned = true
	GameState.stage = &"pricing"
	SaveManager.save_game()
	main._build_buttons()
	Settings.preference(&"text_step", 2)
	var contrast := Settings.strong_contrast
	var summary: bool = main._extras.find_children("*", "Label", true, false).any(func(l):
		return l.text.contains("树下茶座") and l.text.contains("定价中"))
	_expect(main._career.accessibility_name == "继续营业" and summary, "更多玩法显示街名和经营阶段")
	for i in SCREENS.size():
		Settings.preference(&"strong_contrast", i % 2 == 1)
		_simulate_screen(i)
		await _settle()
		var entries: Array = main._body.find_children("*", "Button", true, false).filter(func(b): return b.is_visible_in_tree())
		_targets(entries, "门头 " + str(i))
		for entry: Button in entries:
			var fs := entry.get_theme_font_size("font_size")
			var label_w := entry.get_theme_font("font").get_string_size(entry.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var pic_w := entry.get_theme_constant("icon_max_width") + entry.get_theme_constant("h_separation") if entry.icon else 0
			var available := entry.size.x - entry.get_theme_stylebox("normal").get_minimum_size().x
			_expect(label_w + pic_w <= available + 1, "门头图文完整 %s %s" % [i, entry.text])
		_expect(ScreenFit.safe.grow(0.5).encloses(_box(main._card)), "主菜单整卡留在安全区 " + str([i, _box(main._card)]))
		main._toggle_more()
		await _settle()
		var actions := main._extras.find_children("*","Button",true,false) as Array
		_expect(actions.size()==7 and main._exit_app.visible and main._career.size.x>main._net.size.x*2,"玩法和工具分层，退出独立")
		_targets(actions+[main._more,main._exit_app,main._version,main._preferences,main._sound],"更多玩法 "+str(i),main._career)
		var metrics := true
		for label: Label in main._extras.find_children("*","Label",true,false):
			var tw := label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x
			if tw>label.size.x+1 or not ScreenFit.safe.grow(1).encloses(_box(label)):
				metrics = false
				print("MORE LABEL ",i," ",label.text," ",tw,"/",label.size.x)
		_expect(metrics,"玩法标签与解锁条件完整 "+str(i))
		main._toggle_more()
		_expect(not main._exit_app.visible and main._primary.has_focus(),"关闭后恢复主线焦点")
		main._primary.grab_focus()
		main._open_saves("play")
		await _settle()
		var list: ScrollContainer = main._save_list_box.get_parent()
		_fits(list, "选档 " + str(i))
		_targets(main._popup_card.find_children("*", "Button", true, false).filter(func(btn): return not list.is_ancestor_of(btn)), "选档操作 " + str(i))
		_expect(list.size.y >= 104, "选档滚动区 " + str(list.size))
		main._close_overlay()
		_expect(main._primary.has_focus() and main._card.visible, "从选档回到单机按钮")
		main._on_record()
		await _settle()
		var frame := preload("res://assets/textures/journey_frame.svg")
		_expect(not main._card.visible and main._popup_card.get_theme_stylebox("panel").texture == frame, "经营记录使用绘卷纸框")
		_fits(main._popup_card._scroll, "账本列表 " + str(i))
		await _choose(main._overlay, "看账本")
		_fits(main._popup_card._scroll, "账本详情 " + str(i))
		_expect(ScreenFit.safe.grow(1).encloses(_box(main._popup_card)), "账本安全区 " + str(i))
		main._close_overlay()
		main._on_settings()
		await _settle()
		var prefs = main.get_node("SettingsPanel")
		_expect(prefs._card.get_theme_stylebox("panel").texture == frame and ScreenFit.safe.grow(1).encloses(_box(prefs._card)), "设置绘卷安全区 " + str(i))
		for section in ([0,2] if prefs._wide else [0,1,2]):
			prefs._tabs[section].pressed.emit()
			await _settle()
			var pair: bool = prefs._wide and section == 0
			_expect(prefs._sections[section].visible and prefs._sections.filter(func(c): return c.visible).size() == (2 if pair else 1)
				and (not pair or prefs._sections[1].visible and prefs._columns.columns == 2), "设置分栏 " + str(section))
			_fits(prefs._scroll, "设置 %d/%d" % [i, section])
		prefs.dismiss()
		await _settle()
		main._on_help()
		await _settle()
		var info: ScrollContainer = main._popup_card.find_children("*", "ScrollContainer", true, false)[0]
		_fits(info, "说明 " + str(i))
		_targets(main._popup_card._buttons + [_button(main._popup_card, "返回")], "图解导航 " + str(i))
		for tab in main._popup_card._buttons.slice(1):
			tab.pressed.emit()
			await _settle()
			_fits(info, tab.text + "说明 " + str(i))
		main._close_overlay()
		main._on_net()
		await _settle()
		var net_info: ScrollContainer = main._popup_card.find_children("*", "ScrollContainer", true, false)[0]
		_fits(net_info, "开房 " + str(i))
		_expect(not main._net_input.get_parent().visible, "房主不用填 IP")
		await _choose(main._popup_card, "加入房间")
		_expect(main._net_input.get_parent().visible, "访客地址输入")
		_fits(net_info, "加入房间 " + str(i))
		_targets([_button(main._popup_card, "返回")], "离开联机 " + str(i))
		main._close_overlay()
	Settings.preference(&"strong_contrast", contrast)
	_expect(SaveManager.current_id == id, "开合菜单不切档")
	Net.kitchen_scene = null
	Settings.preference(&"text_step", 0)
	SaveManager.path = path
	ScreenFit.refresh()




func _case_pages() -> void:
	_boot(48)
	Settings.preference(&"text_step", 2)
	var layer := CanvasLayer.new()
	main.add_child(layer)
	var book := preload("res://ui/recipe_book.gd").new()
	layer.add_child(book)
	var sample := [&"fries", &"nuggets", &"double_burger", &"tomato_egg_plated", &"jianbing", &"milk_tea"]
	for i in SCREENS.size():
		_simulate_screen(i)
		await _settle()
		_targets(book._chips + [book._back], "图鉴筛选 " + str(i))
		var selected := book._chips[0].get_theme_stylebox("normal") as StyleBoxTexture
		var other := book._chips[1].get_theme_stylebox("normal") as StyleBoxTexture
		_expect(selected and other and selected.region_rect.size == other.region_rect.size
			and selected.region_rect != other.region_rect and selected.texture_margin_left >= 10
			and selected.texture_margin_top * 2 < book._chips[0].size.y, "筛选按钮同形，切线避开圆角 " + str(i))
		_fits(book._catalog, "菜谱 " + str(i))
		_expect(book._catalog.size.y >= 116, "图鉴至少能看到一张卡")
		var it: ItemDef = _item(sample[i % sample.size()])
		_expect(it != null and book._cards.has(it.id), "参考菜已收录 " + String(sample[i % sample.size()]))
		var dish: Button = book._cards[it.id]
		dish.grab_focus()
		await _settle()
		var offset := book._catalog.scroll_vertical
		dish.pressed.emit()
		await _settle()
		_expect(book._page.visible and book._selected == it and it.icon != null, "读 " + it.display_name)
		var picked := dish.get_theme_stylebox("normal") as StyleBoxTexture
		var art = preload("res://ui/journey_style.gd")
		_expect(picked and picked.region_rect == art.tile(art.PICKED).region_rect and picked.texture_margin_left >= 10
			and dish.get_theme_color("font_color").get_luminance() < 0.2, "选中菜品使用描边和浅底深字")
		_fits(book._page, "工序 " + str(i))
		var sizes := book._detail.find_children("*", "TextureRect", true, false).map(func(icon): return icon.size.x)
		_expect(sizes == [89.0, 20.0, 28.0, 44.0], "图鉴图标实际尺寸 " + str(sizes))
		if book._single:
			book._leave()
			await _settle()
			_expect(book._catalog.visible and dish.has_focus() and absi(book._catalog.scroll_vertical - offset) < 3, "返回刚刚的菜谱 " + str(i))
	book.queue_free()
	main._open_pricing()
	var p = main._pricing
	for i in SCREENS.size():
		_simulate_screen(i)
		await _settle()
		_fits(p._scroller, "定价 " + str(i))
		_targets([p._go_button, p._info_button], "定价页脚 " + str(i))
		_expect(p._scroller.size.y >= 170 and ScreenFit.safe.grow(1).encloses(_box(p._sheet)), "价目与按钮 " + str([i, _box(p._sheet), p._scroller.size]))
		var dish := p._list.get_child(0) as Control
		_targets(dish.find_children("*", "Button", true, false), "调价 " + str(i))
	var plus: Button = _button(p._list.get_child(-1), "＋")
	var key := plus.name
	plus.grab_focus()
	await _settle()
	var pos: int = p._scroller.scroll_vertical
	plus.pressed.emit()
	await _settle()
	_expect(p._list.find_child(key, true, false).has_focus() and absi(pos - p._scroller.scroll_vertical) <= 2, "调价后保持滚动位置和焦点")
	Settings.preference(&"text_step", 0)
	ScreenFit.refresh()




func _case_dialogs() -> void:
	_boot(36)
	Settings.preference(&"text_step", 2)
	main.open_hire()
	var h = main._hire
	var layer := CanvasLayer.new()
	main.add_child(layer)
	var over := preload("res://ui/game_over.gd").new()
	layer.add_child(over)
	over.open(640, 98)
	var le := LineEdit.new()
	var pad = preload("res://ui/number_pad.gd")
	layer.add_child(le)
	le.text = "192.168.228.149"
	pad.open(le, "房主的局域网 IP", true)
	var keyboard = pad._current
	for i in [0, 4, 5, 6, 7]:
		_simulate_screen(i)
		await _settle()
		_targets([h._minus, h._plus, h._buy, h._back], "雇工 " + str(i))
		_targets([over._menu, over._again], "收摊 " + str(i))
		_targets(keyboard.find_children("*", "Button", true, false), "地址输入 " + str(i))
		_fits(h._detail, "雇工详情")
		_fits(over._detail, "收摊账单")
		_expect(h._detail.size.y > 46 and over._detail.size.y > 55, "能读到说明")
	keyboard._press("5")
	keyboard._cancel()
	_expect(le.text == "192.168.228.149" and pad._current == null, "地址取消不改原值")
	layer.queue_free()
	h._minus.pressed.emit()
	_expect(h._secs == GameState.HELPER_DEFAULT - GameState.HELPER_STEP and not h._buy.disabled, "工时报价随加减更新")
	h._close()
	Settings.preference(&"text_step", 0)
	ScreenFit.refresh()




func _case_guide() -> void:
	_boot(1, false)
	main.set_process(false)
	main.running = true
	var hud = main.hud
	var tut = hud.tutorial
	var desk = hud.desk
	Settings.preference(&"text_step", 2)
	hud.quests.start()
	for i in [0, 2, 3, 4, 5, 6, 7]:
		_simulate_screen(i)
		await _settle()
		desk.refresh()
		if ScreenFit.compact:
			_expect(not hud.quests._card.visible and desk.step.visible and "土豆" in desk.step.text, "任务压成一行 " + str(i))
			_targets([desk.step, desk.recipes, hud.btn_close, hud.btn_shop, main.snack_panel.launcher, hud.guide_btn], "任务避开操作 " + str(i))
			desk.step.pressed.emit()
			_expect(hud.quests._card.visible and ScreenFit.safe.grow(1).encloses(_box(hud.quests._card)), "任务展开")
			hud.quests.toggle_steps()
		hud._coach_title.text = "糊了，先把锅腾出来"
		hud._coach_body.text = "空手拿走焦块，丢到垃圾桶。下一锅留在灶旁，看见可取就起锅。"
		hud._fit_coach()
		_targets([hud._coach_ok, hud.stick, hud.action_pad, hud.wheel, hud.carry_btn], "教练提示 " + str(i))
		_expect(ScreenFit.safe.grow(1).encloses(_box(hud.coach)), "提示卡安全区")
		hud.open_tutorial()
		_expect(get_tree().paused and tut._key_text.text == "按钮", "开指南并暂停")
		for page in tut.PAGES.size():
			await _settle()
			_targets([tut.btn_prev, tut.btn_next, tut.btn_skip], "指南 " + str([i, page]))
			var scroll: ScrollContainer = tut.body_label.get_parent()
			_expect(ScreenFit.safe.grow(1).encloses(_box(tut.card)) and scroll.size.y > 62 and not tut.icon_rect.texture == null, "说明可读 " + str([i, page, scroll.size]))
			tut._next()
		_expect(not get_tree().paused and not tut.visible, "退出指南")
	hud.quests.hide()
	var r = desk.receipt
	r.open()
	r._open_menu.pressed.emit()
	await _settle()
	_expect(r._menu.visible and "薯条" in r._menu.text, "手机查当日菜单")
	r.close()
	Settings.preference(&"text_step", 0)
	ScreenFit.refresh()


func _case_assignment() -> void:
	_boot(44)
	main.set_process(false)
	main.running = true
	var original_mode := Net.mode
	for mode in [Net.Mode.HOST, Net.Mode.CLIENT]:
		Net.mode = mode
		main.hud.desk.recipes.pressed.emit()
		_expect(not get_tree().paused and Net.inputs_locked(), "联机菜谱只锁本地操作")
		main.hud.desk.book._leave()
		Net.mode = original_mode
	var panel := preload("res://ui/coop_panel.gd").new()
	main.hud.add_child(panel)
	panel.setup(main)
	for i in 10:
		orders.restore_customer([_item(&"fries"), _item(&"fries"), _item(&"cola"), _item(&"milk_tea")], i, 45, 0, [1, 0, 2][i % 3])
		orders.customers.back().set_ticket({"id": 44006 + i, "parts": {"0": 2, "1": 1},
			"flavors": {"milk_tea": {"糖": ["半糖"], "冰": ["少冰"], "配料": ["珍珠"]}}})
	Settings.preference(&"text_step", 2)
	var desk = main.hud.desk
	for i in SCREENS.size():
		_simulate_screen(i)
		await _settle()
		desk.refresh()
		_check_bar(desk, main.hud, "联机 " + str(i))
		_targets([main.hud.btn_close, main.hud.btn_shop, main.hud.guide_btn, main.snack_panel.launcher, desk.recipes, panel.launch], "联机 " + str(i))
		panel.toggle()
		await _settle()
		_fits(panel._scroll, "认领 " + str(i))
		_expect(panel.tickets[9].visible and panel.tickets[9].get_meta("ticket") == 44015, "可认领第十单")
		_targets([panel._back], "分工返回")
		_expect(panel.pop.visible and ScreenFit.safe.grow(1).encloses(_box(panel._sheet)), "分工整卡 " + str([i, panel._sheet.size]))
		_expect(" A" in panel.parts[0].text and " B" in panel.parts[1].text and "珍珠" in panel._lines[0].text, "分工小票同名同口味")
		panel.toggle()
	Settings.preference(&"text_step", 0)
	ScreenFit.refresh()




func _case_wardrobe() -> void:
	var album = RunMode.album
	album.ensure()
	var saved: Dictionary = album.data.duplicate(true)
	album.data.stats = {}
	album.data.chef = 0
	main = load("res://scenes/main_menu.tscn").instantiate()
	get_tree().root.add_child(main)
	main._flavor(true)
	await _settle()
	var panel = main._popup_card
	var gallery = panel.gallery
	for i in SCREENS.size():
		_simulate_screen(i)
		await _settle()
		_targets(gallery.cards + [gallery.stage,gallery.left,gallery.right,gallery.act,gallery.zoom,gallery.equip], "主厨陈列 %d" % i)
		_expect(_box(gallery).grow(1).encloses(_box(gallery.equip)), "穿戴键在展台内")
	gallery.cards[5].pressed.emit()
	album.equip("chef",5)
	_expect(gallery.chosen == 5 and gallery.equip.disabled and album.equipped_chef()==0,"未解锁可以试看，不能穿戴")
	for k in 3:
		album.advance_metric(k,99999)
	var paths := {}
	for i in 6:
		gallery.cards[i].pressed.emit()
		gallery.zoom.pressed.emit()
		_expect(gallery.enlarged and not gallery.cards[i].visible,"放大 %d" % i)
		for j in 8:
			gallery.right.pressed.emit()
			_expect(gallery.direction == (j+1)%8,"转身 %d" % i)
		gallery.zoom.pressed.emit()
		for n in 2:
			gallery.act.pressed.emit()
			var sheet: Texture2D = gallery._sheet
			_expect(sheet.get_size()==Vector2(1792,1120),"方向和动作齐全")
			paths[sheet.resource_path] = true
		gallery.act.pressed.emit()
		_expect(gallery._frame==13,"欢呼动作")
		gallery.act.pressed.emit()
		_expect(gallery._sheet==null,"结束试穿动作")
		if i>0:
			_expect(not gallery.equip.disabled,"成就满足后可以换装")
			gallery.equip.pressed.emit()
		_expect(album.equipped_chef()==i and gallery.equip.disabled,"穿戴主厨 %d" % i)
	_expect(paths.size()==12,"六套独立空手与端盘帧图")
	var arena := preload("res://core/arena.gd").new()
	arena.view = Label.new()
	arena.add_child(arena.view)
	for i in 2:
		var marker := TextureRect.new()
		arena.view.add_child(marker)
		arena.markers.append(marker)
	var legacy := [1,0,0,0,0,0,0,0,0]
	arena.receive({"op":"view","names":["甲","乙"],"f":legacy+[2.0,5.0]})
	_expect(arena.markers[0].texture.atlas==album.chef_sheet(2) and arena.markers[1].texture.atlas==album.chef_sheet(5),"观战双方按座次穿戴")
	arena.receive({"op":"replay","names":["甲","乙"],"frames":[legacy]})
	arena._process(0)
	_expect(arena.markers[0].texture.atlas==album.chef_sheet(0) and arena.markers[1].texture.atlas==album.chef_sheet(0),"旧战报不继承上场造型")
	_expect(arena.frame_chef(legacy+[1.5,88],0)==0 and arena.frame_chef(legacy+[null,"3"],1)==0,"异常编号回到原味主厨")
	arena.free()
	for tab in [1,2,0]:
		panel.tabs[tab].pressed.emit()
		await _settle()
		_expect(gallery.visible==(tab==0) and panel.list.get_parent().visible!=(tab==0),"收藏页签 %d" % tab)
	main.queue_free()
	await get_tree().process_frame
	ScreenFit.refresh()
	_boot(1,false)
	var chef = player.get_node("ClayActor")
	_expect(chef.walking_sheet==album.chef_sheet(5) and chef.tray_sheet==album.chef_sheet(5,true) and chef.material==null,"营业使用穿戴造型，不给角色或食物染色")
	var kitchen := preload("res://core/campaign/kitchen.gd").new()
	kitchen.start(0,preload("res://core/campaign/floor_plan.gd").defaults(0))
	var runner := preload("res://core/campaign/runner.gd").new()
	runner.setup(kitchen)
	var view := preload("res://ui/campaign/deck_view.gd").new()
	main.add_child(view)
	view.setup(kitchen.plan,null,runner)
	_expect(view.walking_sheet==chef.walking_sheet and view.tray_sheet==chef.tray_sheet,"闯关与营业共用穿戴造型")
	album.data = saved
	album.save()


func _case_costumes() -> void:
	_boot(44)
	var art := preload("res://actors/outfit.gd")
	var unique := {}
	orders.restore_customer([_item(&"fries")], 0, 45, 0, 1)
	var guest = orders.customers[0]
	for i in 3:
		guest.set_ticket({"person": i, "skin": i, "id": 6001 + i})
		var look: Texture2D = guest.body.texture
		_expect(look == art.PEOPLE[i + 3] and look.get_size() == Vector2(1056, 360), "熟客帧图 " + str(i))
		unique[look] = true
		for mood in [&"upset", &"happy", &"normal"]:
			guest.set_mood(mood)
			_expect(guest.body.texture == look and guest.body.frame == {&"upset": 10, &"happy": 9, &"normal": 6}[mood], "表情切换不丢衣物")
		var holder := HBoxContainer.new()
		main.add_child(holder)
		art.portrait(holder, i)
		_expect(holder.get_child(0).get_child(0).texture.atlas == look, "熟客手记造型一致")
	guest.set_ticket({"skin": 2})
	_expect(guest.body.texture == art.PEOPLE[2], "普通来客没有熟客配件")
	for helper in main.workers:
		var was_visible: bool = helper.visible
		helper.visible = true
		helper.visual._process(0)
		var piece: Texture2D = helper.visual.sheet
		_expect(piece != null and piece.get_size() == Vector2(640, 1600), "岗位的空手和端盘动作齐全")
		unique[piece] = true
		helper.visible = was_visible
	_expect(unique.size() == 8, "八种造型不同")
	GameState.plan_pin = &"straight"
	main._apply_plan()
	var chef = player.get_node("ClayActor")
	var origin: Vector2 = player.position
	GameState.pick(_item(&"fries"))
	player.position = Vector2(544, 614)
	chef._process(0.1)
	_expect(chef.z_index < player.GRID.depth(10) and chef.held == GameState.hand, "端盘连同食物站在岛后")
	player.position = Vector2(544, 736)
	player.set_hand_hidden(true)
	chef._process(0.1)
	_expect(chef.z_index > player.GRID.depth(10) + 4 and not chef.held, "岛前投掷不重复显示手持物")
	player.set_hand_hidden(false)
	player.position = Vector2(544, 860)
	chef._process(0.1)
	_expect(chef.z_index > player.GRID.depth(12) + 4 and chef.z_index < player.GRID.depth(14), "窄过道只被前方柜台遮挡")
	var directions := {}
	for i in 8:
		player.position += Vector2.DOWN.rotated(-i * PI / 4) * 8
		chef._process(0.08)
		directions[chef.angle] = true
	_expect(directions.size() == 8 and chef.sheet == chef.tray_sheet and chef.pose < 10, "八方向端盘行走")
	player.position = origin
	Settings.preference(&"low_motion", true)
	chef._process(0.08)
	_expect(chef.pose == 10, "减少动态保留端盘静止姿态")
	guest.patience = 1
	guest.wave()
	guest._animate_gait(0.17)
	player._animate_body(0.14, 3)
	_expect(is_zero_approx(guest.body.rotation) and is_zero_approx(player.body.rotation) and guest.bubble.scale == Vector2.ONE, "减少动作时客人不摇晃、气泡不放大")
	Settings.preference(&"low_motion", false)




func _case_scenery() -> void:
	_boot(20)
	await _settle()
	var live = main.get_node("StreetLive")
	var theme = main.get_node("Theme")
	var wings = main.get_node("StreetWings")
	_simulate_screen(1)
	await _settle()
	_expect(wings.chapter == 4 and wings.columns > 0 and wings.get_canvas() == main.get_canvas(), "宽屏两侧随章节延伸")
	var sky: int = GameState.life.active_plan.sky
	GameState.life.active_plan.sky = 2
	live._process(0.10)
	_expect(live._chapter == 4 and live._sky == 2, "夜市与暴雨可以叠加")
	var clipped := false
	for at in [0.0, 0.15, 1.0, 70.21]:
		live._t = at
		for i in 107:
			var line: Rect2 = live.rain_line(i)
			if live.ORDER_BAND.intersects(line) or line.end.y > live.STREET_BOTTOM:
				clipped = true
	_expect(not clipped, "雨线在厨房外并避开四菜票")
	live._process(9.0)
	_expect(not live.has_node("Walker"), "街景不再生成剪影路人")
	Settings.preference(&"low_motion", true)
	var t: float = live._t
	live._process(1.0)
	_expect(live._t == t, "低动态冻结窗景")
	theme.debug_chapter(2)
	var islands = main.get_node("Islands")
	var street := main.get_node("StreetBackdrop") as Sprite2D
	for index in range(1, 9):
		theme.debug_chapter(index)
		var path := "panorama_ch%d.png" % index
		_expect(street.visible and street.region_enabled and street.texture.resource_path.ends_with(path), "长街资源 " + path)
		if not street.texture:
			continue
		var region := street.region_rect
		var source := Rect2(Vector2.ZERO, street.texture.get_size())
		_expect(source.encloses(region) and region.size.x == source.size.x and region.size.y == 384 and theme.CURBS[index] - region.position.y == 303, "路沿与柜台对齐 " + path)
		var complete := true
		for screen in SCREENS.size():
			_simulate_screen(screen)
			var world := ScreenFit.world_bounds()
			var left := street.position.x - region.size.x * street.scale.x * 0.5
			var right := street.position.x + region.size.x * street.scale.x * 0.5
			if left > world.position.x + 0.1 or right < world.end.x - 0.1 or street.scale.y != 1.0 or street.region_rect != region:
				complete = false
		_expect(complete, "所有窗口共用水平长街且不露边 " + path)
	_simulate_screen(1)
	theme.debug_chapter(2)
	_expect(wings.get_index() < street.get_index() and street.get_index() < live.get_index(), "两侧街景共享薄雾和天气层")
	var wash := main.get_node("KitchenLight/Wash") as Sprite2D
	_expect(is_equal_approx(wash.scale.x * wash.texture.get_width(), ScreenFit.world_bounds().size.x), "厨房暖光延伸至窗口边界")
	var bounds := ScreenFit.world_bounds()
	var floor_node: TextureRect = main.get_node("Floor")
	_expect(floor_node.get_rect().grow(0.1).encloses(bounds) and fposmod(floor_node.position.x, floor_node.texture.get_width()) == 0, "地板覆盖窗口且木纹对齐")
	_expect(islands.outer_cells().size() == wings.columns * 4 and not KitchenPlan.is_counter(Vector2i(-1, 6)), "柜台视觉延伸不扩大碰撞")
	_simulate_screen(0)
	_expect(islands.outer_cells().is_empty(), "4:3 不额外铺柜台")
	theme.debug_chapter(8)
	_expect(wings.chapter == 8 and street.region_enabled and street.texture.resource_path.ends_with("panorama_ch8.png"), "切换章节恢复对应街景")
	ScreenFit.refresh()
	GameState.life.active_plan.sky = sky
	live._process(0.02)
	_expect(live._chapter == 8 and live._sky == sky, "老字号的环境光随章切换")
	Settings.preference(&"low_motion", false)
	orders.restore_customer([_item(&"fries"), _item(&"cola")], 0, 38, 0, 1)
	var guest = orders.customers.back()
	var count := GameState.orders_done
	guest.patience = guest.patience_max * 0.15
	guest._process(0)
	_expect(not guest.is_urgent() and guest.waved_times == 0 and guest.patience_color() == UIStyle.GOLD, "剩余15%仍未催单")
	guest.patience = guest.patience_max * 0.149
	guest._process(0.001)
	_expect(guest.is_urgent() and guest.waved_times == 1 and guest.patience_color() == UIStyle.RED, "低于15%催单并标红")
	guest.serve_dish(_item(&"fries"))
	_expect(guest.done[0] and not guest.has_node("Takeaway") and GameState.orders_done == count, "单份打勾不发袋")
	guest.serve_dish(_item(&"cola"))
	_expect(guest.has_node("Takeaway") and GameState.orders_done == count + 1 and not orders.customers.has(guest), "立即结算再播接袋动作")
	await _settle()
