extends Node
## 两个真实进程走本机 ENet。状态驱动，任一端失败、收不到消息或结算不一致都返回非零。
var role := ""
var port := 7788
var main
var sync
var me
var checks := 0
var errors := 0
var last := {}
var ack := 0
var ready_file := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg == "--host":
			role = "host"
		if arg == "--join":
			role = "client"
		if arg.begins_with("--room-id="):
			var id := arg.get_slice("=",1)
			if id.length()==32 and id.is_valid_hex_number(false):
				ready_file = "res://.cache/test_room_"+id
		if arg.begins_with("--port="):
			port = int(arg.get_slice("=", 1))
	if not SaveManager.data_root.begins_with("res://.cache/") or role.is_empty():
		get_tree().quit(2)
		return
	SaveManager.path = SaveManager.data_root + "net_test_save.json"
	RunMode.album.ensure()
	RunMode.album.data.chef = 2 if role == "host" else 5
	_trace("进程就绪")
	Net.peer_joined.connect(func(_id): _trace("对方加入"))
	Net.peer_left.connect(func(_id): _trace("对方退出"))
	Net.room_failed.connect(func(why): _trace(why))
	Net.state_synced.connect(func(): _trace("收到存档"))
	GameState.reset_run()
	GameState.seen_tutorial = true
	await get_tree().process_frame
	_trace("预读厨房资源")
	if not _check(await Net.prepare_kitchen(), "先准备厨房"):
		get_tree().quit(2)
		return
	_trace("预读完成")
	if "--fresh" in OS.get_cmdline_user_args():
		await _fresh_room()
	elif role == "host":
		await _host()
	else:
		await _client()
	get_tree().paused = false
	Net.leave_room()
	Net.kitchen_scene = null
	var active := get_tree().current_scene
	get_tree().current_scene = self
	if active and active != self:
		active.queue_free()
	if is_instance_valid(main) and main != active:
		main.queue_free()
	await get_tree().process_frame
	Sfx.stop_all()
	# 让音频和后台加载的释放回调也有机会跑完。
	await get_tree().create_timer(0.35).timeout
	print("NET %s %s %d checks" % [role, "OK" if errors == 0 else "FAIL", checks])
	get_tree().quit(0 if errors == 0 else 1)


func _trace(label: String) -> void:
	print("[net] ", role, " +", Time.get_ticks_msec(), "ms ", label)


func _check(ok: bool, text: String) -> bool:
	checks += 1
	if not ok:
		errors += 1
		printerr("[FAIL] ", role, " ", text)
	return ok


func _until(condition: Callable, text: String, timeout := 9.0) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start >= timeout * 1000.0:
			return _check(false, text)
		await get_tree().process_frame
	return _check(true, text)


func _boot() -> void:
	_trace("实例化")
	main = Net.kitchen_scene.instantiate()
	get_tree().root.add_child(main)
	_trace("厨房就绪")
	get_tree().current_scene = main
	_link_kitchen()


func _link_kitchen() -> void:
	sync = main.get_node("NetSync")
	me = main.get_node("Player")
	_check(me.get_node("ClayActor").chef_index == (2 if role == "host" else 5), "穿戴保留在本机")
	me.set_physics_process(false)
	main._spawn_cooldown = 1000


func _press(view: Node, text: String) -> bool:
	for b in view.find_children("*", "Button", true, false):
		if (b.text == text or b.accessibility_name == text) and b.is_visible_in_tree() and not b.disabled and not b.is_queued_for_deletion():
			b.pressed.emit()
			return _check(true, text)
	return _check(false, text)


## 两个进程有时相差十几秒才加载完成。仅在双进程自检中先确认客机在等房主、
## 房主已开好房。实际连接仍走菜单和正常的连接时限。
func _signal_ready() -> bool:
	if ready_file.is_empty():
		return true
	var handle := FileAccess.open(ready_file+"_"+role,FileAccess.WRITE)
	if not _check(handle!=null,"测试进程确认就绪"):
		return false
	handle.close()
	_trace("等待另一端" if role=="client" else "新房已开放")
	return true


func _wait_for_peer(other: String) -> bool:
	if ready_file.is_empty():
		return true
	return await _until(func(): return FileAccess.file_exists(ready_file+"_"+other),other+" 完成准备",55)


## 两个无经营档的玩家通过第六关后，走主菜单按钮、建房和场景切换。
func _fresh_room() -> void:
	SaveManager.path = ""
	Net.port = port
	RunMode.campaign.load_progress()
	_check(not RunMode.campaign.has_mode(6),"新档尚未开放双人模式")
	for n in 6:
		RunMode.campaign.finish(n,1,120.0)
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	_check(SaveManager.list_saves().is_empty(), "本地无档")
	if not _press(menu,"更多玩法") or not _press(menu,"双人联机"):
		return
	await get_tree().process_frame
	if role == "host":
		if not _press(menu._overlay, "当房主 · 新开或继续"):
			return
		if not await _wait_for_peer("client"):
			return
		if not _press(menu._overlay, "新开一摊并开房"):
			return
	else:
		if not _press(menu._overlay, "加入房间"):
			return
		menu._net_input.text = "127.0.0.1"
		if not _signal_ready() or not await _wait_for_peer("host"):
			return
		_trace("点击加入")
		if not _press(menu._overlay, "加入这场厨房"):
			return
	if not await _until(func(): return is_instance_valid(Net.kitchen) and get_tree().current_scene == Net.kitchen, "从菜单进入联机厨房", 18):
		return
	main = Net.kitchen
	_check(main.opened_day == 1 and GameState.day_index == 1, "第一天")
	if role == "host":
		var saves := SaveManager.list_saves()
		_check(Net.is_host() and saves.size() == 1 and saves[0].mode == "net" and saves[0].id == SaveManager.current_id, "只建了一份联机存档")
		Net.command_requested.connect(func(_peer, op, data):
			if op == "case_done":
				ack = int(data[0]))
		if not _signal_ready():
			return
		await _until(func(): return ack == 1 and Net.peer_ids().size() == 1, "搭档从菜单加入了新档", 24)
	else:
		_check(Net.is_client() and Net.got_state and SaveManager.list_saves().is_empty(), "客机使用房主进度")
		await _until(func(): return main.coop.remote_running, "客机收到营业中的厨房")
		Net.request_command("case_done", [1])
		await _until(func(): return not Net.is_online() and get_tree().current_scene and get_tree().current_scene.scene_file_path == "res://scenes/main_menu.tscn", "房主退出后回主菜单")


func _host() -> void:
	GameState.day_index = 44
	# 从旧版营业断点恢复，验证单张四拼交接和次日切换。
	GameState.snap = {"t":120.0}
	GameState.grant_all()
	GameState.money = 10000
	GameState.set_price(&"fries", 1.15)
	if not _check(Net.host_room(port), "建房"):
		return
	_boot()
	me.global_position = main.coop.pad_a
	var orders = main.orders
	var dishes := [StationLibrary.find_item(&"fries"), StationLibrary.find_item(&"cola"),
		StationLibrary.find_item(&"fries"), StationLibrary.find_item(&"milk_tea")]
	orders.restore_customer(dishes, 0, 85.0, 1.2, 1)
	var c = orders.customers[0]
	var ticket := {"id": 44001, "kind": 6, "label": "家庭客", "claim": 0, "hands": [], "paid": 0.9, "meal": "家宴"}
	main.snacks.assign(c, ticket)
	c.set_ticket(ticket)
	Net.command_requested.connect(func(_peer, op, data):
		if op == "case_done":
			ack = int(data[0]))
	print("NET HOST READY")
	if not _signal_ready():
		return
	if not await _until(func(): return not sync.remotes.is_empty(), "等队友", 26):
		return
	var peer := int(sync.remotes.keys()[0])
	_check(me.get_node("SeatMark").seat == 1 and sync.remotes[peer].get_node("SeatMark").seat == 2, "房主和搭档脚标")
	Net.peer_left.connect(func(_id):
		if sync.remotes.is_empty() and is_instance_valid(me):
			_check(not me.get_node("SeatMark").visible, "断开撤下脚标"), CONNECT_ONE_SHOT)
	if not await _until(func(): return main.coop.openings == 1 and c.ticket.claim == peer and c.deals == 1, "踩开关、认领和让价"):
		print("status ", c.ticket, " ", c.deals, " ", main.coop.pack(), " ", me.global_position, " ", sync.remotes.get(peer).target_pos if sync.remotes.has(peer) else "gone")
		return
	_check(sync.remotes[peer].visual.walking_sheet == RunMode.album.chef_sheet(5), "房主看到金牌主厨搭档")
	_check(not main.coop.command(orders, 1, "claim", 44001), "队友认领不可覆盖")
	_check(int(c.ticket.get("parts", {}).get("1", 0)) == peer and not main.coop.command(orders, 1, "claim", 44001, 1), "单份认领不可覆盖")
	_check(not c.ticket.get("parts", {}).has("3") and main.coop.command(orders, 1, "claim", 44001, 2), "取消奶茶认领，房主单独接第二份薯条")
	_check(orders.try_deliver(dishes[0], 1), "房主先交薯条")
	_check(c.done == [false, false, true, false] and not main.coop.command(orders, 1, "claim", 44001, 2), "先划掉自己认领的后份，已交不可再认领")
	if not await _until(func(): return c.done[1], "客机打好可乐并交付", 15):
		return
	_check(c.done == [false, true, true, false], "各自认领的两道同步")
	_check(Sfx._last_ms.has(&"ping"), "房主听到搭档呼叫")
	_check(orders.try_deliver(dishes[2], 1), "房主再送一份")
	if not await _until(func(): return GameState.orders_done == 1, "客机完成奶茶", 14):
		return
	_check(main.coop.reward == 6 and main.coop.members[str(peer)].dishes == 2 and main.coop.members["1"].dishes == 2, "合做奖和贡献")
	_check(main.coop.members[str(peer)].made == 2 and GameState.stock_of(&"cola_cup") == GameState.START_STOCK - 2, "两次扣杯、两次开工")
	_check(GameState.hand == null and sync.remotes[peer].hand == null, "操作后双手独立")
	main.time_left = 53
	if not await _until(func(): return ack == 1, "客机确认封窗"):
		return
	main.time_left = 44
	if not await _until(func(): return ack == 2, "客机确认开窗"):
		return
	# 两边用玩家本身的蓄力、落点判定互传同一份土豆。
	me.global_position = main.delivery.global_position + Vector2(-3 * 64, 30)
	var potato := StationLibrary.find_item(&"potato")
	_check(GameState.take_stock(&"potato"), "拿出一份土豆")
	GameState.pick(potato)
	_toss(Vector2.RIGHT)
	if not await _until(func(): return main.coop.passes == 2, "搭档接住并传回"):
		return
	_check(GameState.hand == potato and sync.remotes[peer].hand == null, "传递没有复制或丢失")
	_check(main.coop.members["1"].passes == 1 and main.coop.members[str(peer)].passes == 1, "各传一次")
	GameState.clear_hand()
	GameState.add_stock(&"potato")
	main._end_day()
	if not await _until(func(): return ack == 3, "客机确认打烊"):
		return
	_check(GameState.day_stats.coop.contains("合作奖励 ¥6"), "结算合做奖只发一次")
	if not await _until(func(): return ack == 5, "客机在打烊时再加入", 18):
		return
	_check(Net.peer_ids().size() == 1, "一个搭档")
	_check(sync.remotes.values()[0].visual.chef_index == 5, "打烊重连保留穿戴")
	var balance := GameState.money
	GameState.set_price(&"fries", 0.9)
	main._on_pricing_closed()
	if not await _new_kitchen():
		return
	if not await _until(func(): return ack == 4, "第二天重新同步"):
		return
	_check(main.opened_day == 45 and GameState.money == balance and main.coop.passes == 0, "隔日保留余额并重新统计")


func _new_kitchen() -> bool:
	var prev: int = main.get_instance_id() if is_instance_valid(main) else 0
	if not await _until(func():
		var current := get_tree().current_scene
		return current and current.get_instance_id() != prev and current.has_node("NetSync"), "自动重载新厨房"):
		return false
	main = get_tree().current_scene
	_link_kitchen()
	return true


func _toss(direction: Vector2) -> void:
	me.charging = true
	me.charge_power = 0.6
	me.aiming = direction
	me.release_throw()


func _touch(name: String) -> void:
	var station = main.get_node("Stations/" + name)
	me.global_position = station.global_position + Vector2(0, 30)
	var seq := int(last.seq)
	await _until(func(): return int(last.seq) >= seq + 2, "同步位置 " + name)
	me.target = station
	main.hud._on_action_pad()


func _client() -> void:
	Net.snapshot.connect(func(data): last = data)
	if not await _wait_for_peer("host"):
		return
	if not _check(Net.join_room("127.0.0.1", port), "加入"):
		return
	if not await _until(func(): return Net.got_state, "首次存档同步", 16):
		return
	_boot()
	me.global_position = main.coop.pad_b
	if not await _until(func(): return main.orders.customers.size() == 1, "四菜整单"):
		return
	var c = main.orders.customers[0]
	_check(sync.remotes[1].visual.tray_sheet == RunMode.album.chef_sheet(2,true), "搭档看到莓果甜心房主的端盘造型")
	_check(me.get_node("SeatMark").seat == 2 and sync.remotes[1].get_node("SeatMark").seat == 1, "搭档看到相同号码")
	_check(c.orders.size() == 4 and c.orders[0] == c.orders[2] and c.ticket.meal == "家宴", "重复菜和套餐")
	_check(c.price_now() == last.cus[0].price and c.zone == 1 and c.patience > 0 and c.ticket.flavors.has("milk_tea"), "价格、口味、窗口")
	sync.panel.toggle()
	sync.panel._process(0.2)
	sync.panel.tickets[0].pressed.emit()
	sync.panel.parts[1].pressed.emit()
	sync.panel.parts[3].pressed.emit()
	sync.panel.parts[3].pressed.emit()
	_trace("发出认领和让价")
	Net.request_command("haggle", [44001])
	if not await _until(func(): return c.done[2] and c.deals == 1, "收到首份和让价"):
		print("client ", c.ticket, " ", c.deals, " ", main.coop.pack(), " ", me.global_position)
		return
	_check(c.price_now() == last.cus[0].price and c.ticket.claim == multiplayer.get_unique_id(), "让价与认领一致")
	_check(int(c.ticket.parts["1"]) == multiplayer.get_unique_id() and int(c.ticket.parts["2"]) == 1 and not c.ticket.parts.has("3"), "两个认领人和取消状态")
	sync.panel.toggle()
	_check(main.coop.gate > 0 and not main.get_node("Split").is_sealed(), "开关同开")
	Net.request_command("ping", [2])
	if not await _until(func(): return main.coop.ping_text.contains("缺原料"), "快捷交流"):
		return
	_check(Sfx._last_ms.has(&"ping"), "收到房主确认后响一次呼叫")
	await _touch("CupBox")
	if not await _until(func(): return GameState.hand and GameState.hand.id == &"cola_cup", "触屏取杯"):
		return
	await _touch("DrinkMachine")
	var machine = main.get_node("Stations/DrinkMachine")
	if not await _until(func(): return machine.state == 2, "饮料机运行"):
		return
	await _touch("DrinkMachine")
	if not await _until(func(): return GameState.hand and GameState.hand.id == &"cola", "取可乐"):
		return
	await _touch("DeliveryZone")
	if not await _until(func(): return c.done[0], "余下薯条划掉"):
		return
	_check(c.done == [true, true, true, false], "多菜进度完整")
	main.send_snack("start", "milk_tea", 0, 1)
	var line = main.snacks
	if not await _until(func(): return not line.for_dish("milk_tea").is_empty(), "摊位接单"):
		return
	for i in 4:
		var job: Dictionary = line.for_dish("milk_tea")
		var part: Array = line.step(job)
		var choice := int(part[1].find(job.order[part[0]][0])) if part[1] is Array else 0
		var prior: int = line.change
		main.send_snack("act", "milk_tea", choice, 1)
		if not await _until(func(): return line.change > prior, "远端配料"):
			return
	if not await _until(func(): return line.amount("milk_tea") == 1, "奶茶完工"):
		return
	main.send_snack("collect", "milk_tea", 0, 1)
	if not await _until(func(): return GameState.hand and GameState.hand.id == &"milk_tea", "取奶茶"):
		return
	_check(GameState.hand.serving.order == c.ticket.flavors.milk_tea and GameState.hand.serving.zone == c.zone, "客机取到正确糖冰与窗口小票")
	await _touch("DeliveryZone")
	if not await _until(func(): return GameState.orders_done == 1 and main.coop.closed == 0, "同步奖励并封窗"):
		return
	_check(main.coop.reward == 6 and GameState.day_revenue > 0 and main.orders.customers.is_empty(), "完成后顾客离场")
	_check(not main.get_node("Stations/DeliveryZone3").visible, "左窗口关闭")
	Net.request_command("case_done", [1])
	if not await _until(func(): return main.coop.closed == -1, "窗口恢复"):
		return
	Net.request_command("case_done", [2])
	if not await _until(func(): return GameState.hand and GameState.hand.id == &"potato", "接到土豆"):
		return
	_toss(Vector2.LEFT)
	if not await _until(func(): return main.coop.paused and not main.coop.remote_running, "客机等待结算"):
		return
	_check(not SaveManager.save_game(), "客机不覆盖本地档")
	_check(main.coop.passes == 2 and not GameState.hand and Net.inputs_locked(), "打烊前两次传递，等待时锁住操作")
	var balance := GameState.money
	Net.request_command("case_done", [3])
	await get_tree().create_timer(0.25).timeout
	get_tree().current_scene = self
	main.queue_free()
	await get_tree().process_frame
	Net.leave_room()
	await get_tree().create_timer(0.25).timeout
	if not _check(Net.join_room("127.0.0.1", port), "结算屏重新加入"):
		return
	if not await _until(func(): return Net.got_state, "重进收到商店存档"):
		return
	_boot()
	if not await _until(func(): return Net.inputs_locked() and main.coop.passes == 2, "重进停在打烊页"):
		return
	_check(GameState.day_index == 45, "商店已预备明天")
	var serial := Net.round_serial
	Net.request_command("case_done", [5])
	if not await _until(func(): return Net.round_serial > serial, "收到下一天存档"):
		return
	if not await _new_kitchen():
		return
	if not await _until(func(): return int(last.round) == Net.round_serial and sync._received >= 1, "同步新一局现场"):
		return
	_check(sync.remotes[1].visual.chef_index == 2, "跨天保留房主造型")
	_check(main.opened_day == 45 and GameState.day_index == 45 and is_equal_approx(GameState.price_mul(&"fries"), 0.9), "第二天和新售价")
	_check(GameState.money == balance and main.coop.passes == 0 and main.coop.remote_running and not Net.inputs_locked(), "钱袋与开门状态")
	Net.request_command("case_done", [4])
	await _until(func():
		var current := get_tree().current_scene
		return not Net.is_online() and current != null and current.scene_file_path == "res://scenes/main_menu.tscn",
		"房主离开，客机正常回主菜单")
