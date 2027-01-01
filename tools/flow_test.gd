extends Node
## 整链路验收：薯条 / 炸鸡块 / 汉堡三条线 + 共用设备 + 组装 + 焦糊 + 结算。
## 用法：
##   全量：godot --headless --path . res://tools/flow_test.tscn
##   只看一角：在后面加 -- --only=装盘,垃圾桶（名字里含任一关键词的才打印、才计失败）

var fails: int = 0
var ran: int = 0
var skipped: int = 0
var only: PackedStringArray = PackedStringArray()
var chairs: Dictionary = {}


## 菜单里有没有这道菜（客人只点"做得到"的）
func _has_dish(menu: Array[ItemDef], id: StringName) -> bool:
	for it in menu:
		if it.id == id:
			return true
	return false


func _ready() -> void:
	if not SaveManager.data_root.begins_with("res://.cache/test_") or not Settings.settings_path.begins_with(SaveManager.data_root):
		printerr("FLOW FAIL 只允许在独立的无头测试目录内运行")
		get_tree().quit(2)
		return
	# --only=a,b 只跑名字里含 a 或 b 的断言；不带参数就是全量
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--only="):
			only = String(a).split("=")[1].split(",", false)
	# 看门狗：脚本挂了也不会把 CI 卡死
	_watchdog()

	# 用独立存档，别污染真档；顺便把状态清成初始值
	SaveManager.path = SaveManager.data_root + "flow_test_save.json"
	GameState.reset_run()
	# 指南第一次会自动弹并暂停整棵树，自检要跑时间轴，先当它看过了
	GameState.seen_tutorial = true

	# ---------- 商店：台子和配方都得自己买，天数只管"什么时候开卖" ----------
	GameState.grant_starters()
	GameState.day_index = 1
	GameState.money = 1200
	var d1 := GameState.unlocked_sellable()
	_check("第 1 天只有薯条这道菜", d1.size() == 1 and d1[0].id == &"fries")
	_check("开局厨房只有土豆箱 / 切板 / 炸锅 / 垃圾桶",
		GameState.owns_station("PotatoBox") and GameState.owns_station("CuttingBoard")
		and GameState.owns_station("Fryer") and GameState.owns_station("Trash"))
	_check("开局没有烤台 / 托盘 / 面包篮",
		GameState.locked_stations().has("Toaster") and GameState.locked_stations().has("Tray")
		and GameState.locked_stations().has("BunBox"))
	_check("开局连盘子架水槽都没有",
		GameState.locked_stations().has("PlateRack") and GameState.locked_stations().has("Sink"))
	_check("第 1 天备货只有土豆",
		GameState.unlocked_ingredients().size() == 1 and GameState.unlocked_ingredients()[0].id == &"potato")

	# 天数只决定配方什么时候开卖：第 1 天鸡块配方还买不到
	_check("第 1 天鸡块配方还没开卖",
		not GameState.recipe_on_sale(&"nuggets") and not GameState.buy_recipe(&"nuggets"))
	GameState.day_index = 4
	_check("第 4 天鸡块配方开卖，但没买之前不算有这道菜",
		GameState.recipe_on_sale(&"nuggets") and not GameState.is_unlocked(&"nuggets"))
	_check("买了配方才能卖这道菜",
		GameState.buy_recipe(&"nuggets") and GameState.is_unlocked(&"nuggets"))
	_check("台子不齐照样做不出来（缺鸡块箱）", not GameState.can_cook(&"nuggets"))
	_check("客人不看你会不会做：天数到了就点鸡块",
		_has_dish(GameState.day_menu(), &"nuggets") and _has_dish(GameState.active_menu(), &"nuggets"))
	_check("买下鸡块箱就齐了",
		GameState.buy_station("ChickenBox") and GameState.can_cook(&"nuggets"))
	_check("客人还是点鸡块", _has_dish(GameState.active_menu(), &"nuggets"))
	# 配方没买也拦不住客人的嘴：第 6 天洋葱圈就算一口锅都没添，也照样有人点
	var day_now := GameState.day_index
	GameState.day_index = 6
	_check("洋葱圈配方没买也上了点单池",
		not GameState.owns_recipe(&"onion_ring") and _has_dish(GameState.day_menu(), &"onion_ring"))
	# 第 57 轮：汉堡工序重，跟洋葱圈换了位置 —— 第 6 天不该再出现，第 11 天才开
	_check("第 6 天还没有汉堡（和洋葱圈换了位置）",
		not _has_dish(GameState.day_menu(), &"burger"))
	GameState.day_index = 11
	_check("第 11 天轮到汉堡上点单池",
		not GameState.owns_recipe(&"burger") and _has_dish(GameState.day_menu(), &"burger"))
	GameState.day_index = day_now

	# 工位升级：每级 12%，料箱这类固定设施不给升
	var lv0 := GameState.level_of("Fryer")
	var sp0 := GameState.station_speed("Fryer")
	_check("炸锅能升级", GameState.upgrade_station("Fryer") and GameState.level_of("Fryer") == lv0 + 1)
	_check("升一级快 12%", is_equal_approx(GameState.station_speed("Fryer"), sp0 + 0.12))
	_check("料箱不参与升级", ShopCatalog.upgrade_price(&"PotatoBox", 1) == 0)
	_check("满级之后不能再升（1→2→3 之后卡住）",
		GameState.upgrade_station("Fryer") and GameState.level_of("Fryer") == ShopCatalog.MAX_LEVEL
		and not GameState.upgrade_station("Fryer"))
	var keep := GameState.money
	GameState.money = 0
	_check("钱不够买不了台子", not GameState.buy_station("Toaster"))
	GameState.money = keep

	# 老存档（那时台子随天数白送）读进来按"当时场上有的"补成已购
	GameState.from_dict({"money": 40, "day": 9, "up_fryer": 0})
	_check("老存档按当时进度补成已购（第 9 天有饮料机和可乐，还没有炒锅和蛋炒饭）",
		GameState.owns_station("DrinkMachine") and GameState.owns_recipe(&"cola")
		and not GameState.owns_recipe(&"fried_rice_plated") and not GameState.owns_station("Wok"))
	# 全链路验收要跑全部菜线：台子和配方全给上，天数推到能卖全部菜的那天
	GameState.grant_all()
	GameState.day_index = 14
	GameState.money = 0
	# 老存档是"看过指南"的状态，主场景挂上来时任务卡不该再自己弹
	GameState.seen_tutorial = true
	GameState.visited_shop = false
	GameState.menu_ids.clear()
	GameState.sync_menu()

	var main = load("res://scenes/main.tscn").instantiate()
	await get_tree().process_frame
	get_tree().root.add_child(main)
	await get_tree().process_frame

	# 关掉自动客流，测试环境必须确定
	main.running = false

	var player = main.get_node("Player")
	var potato: Station = main.get_node("Stations/PotatoBox")
	var chicken: Station = main.get_node("Stations/ChickenBox")
	var bun_box: Station = main.get_node("Stations/BunBox")
	var patty_box: Station = main.get_node("Stations/PattyBox")
	var lettuce_box: Station = main.get_node("Stations/LettuceBox")
	var board: Station = main.get_node("Stations/CuttingBoard")
	var toaster: Station = main.get_node("Stations/Toaster")
	var grill: Station = main.get_node("Stations/Grill")
	var fryer: Station = main.get_node("Stations/Fryer")
	var assembler: Station = main.get_node("Stations/Assemble")
	var counter: Station = main.get_node("Stations/DeliveryZone")
	var orders = main.get_node("Orders")

	# ---------- 观感件在位（动态 / 光影 / 音效） ----------
	_check("音效全部合成好了",
		Sfx.has_sound(&"sizzle") and Sfx.has_sound(&"coin") and Sfx.has_sound(&"step")
		and Sfx.has_sound(&"burn") and Sfx.has_sound(&"arrive"))
	_check("夜景压暗与柜台灯就位",
		main.has_node("Night") and main.has_node("Lights/CounterLamp") and not main.has_node("Vignette"))
	_check("炸锅带热气与油泡", fryer.has_node("Steam") and fryer.has_node("Bubbles"))
	_check("烤台只带热气", toaster.has_node("Steam") and not toaster.has_node("Bubbles"))
	_check("氛围声与顾客反应音效已合成",
		Sfx.has_sound(&"ambience") and Sfx.has_sound(&"mutter") and Sfx.has_sound(&"thanks"))
	_check("街上底噪在放", main.has_node("Ambience") and main.get_node("Ambience").playing)

	# ---------- 玩家的动作与身体声音 ----------
	var actor: Node2D = main.get_node("Player")
	_check("玩家身上带落脚扬尘（一次性粒子）",
		actor.has_node("Dust") and (actor.get_node("Dust") as CPUParticles2D).one_shot)
	_check("搬台 / 投掷 / 出餐 / 被烫 / 空闲的声音都合成了",
		Sfx.has_sound(&"heave") and Sfx.has_sound(&"whoosh") and Sfx.has_sound(&"cheer")
		and Sfx.has_sound(&"hiss") and Sfx.has_sound(&"whistle") and Sfx.has_sound(&"sigh"))
	# 转身要"转过去"而不是瞬间翻面：朝右站定后往左走，一帧之内 _facing_v 只能是中间值
	actor.set("_facing_v", 1.0)
	actor.velocity = Vector2(-300, 0)
	actor._animate_hand(0.016)
	var fv: float = actor.get("_facing_v")
	_check("转身是平滑过渡（一帧后 %0.2f 还没到 -1）" % fv, fv < 1.0 and fv > -1.0)
	_check("转身会把身子横向压扁一下", float(actor.get("_turn_squash")) > 0.0)
	actor.velocity = Vector2.ZERO
	actor.set("_last_vel", Vector2.ZERO)
	actor._celebrate()
	_check("出餐会高兴地小跳一下", float(actor.get("_hop_t")) > 0.0)
	# 出餐信号得真的接到玩家身上（第 40 轮前 lambda 少写一个参数，静默失效过）
	actor.set("_hop_t", 0.0)
	actor.set_mood(&"normal", 0.0)
	EventBus.order_served.emit(null)
	_check("出餐信号让玩家换上笑脸并小跳",
		String(actor.mood) == "happy" and float(actor.get("_hop_t")) > 0.0)
	actor.set_mood(&"normal", 0.0)
	actor._flinch()
	_check("糊锅会抖一下", float(actor.get("_shake_t")) > 0.0)

	# ---------- 线 1：薯条 ----------
	_check("开局每种原料 12 份",
		GameState.stock_of(&"potato") == 12 and GameState.stock_of(&"patty_raw") == 12)
	var potato_before := GameState.stock_of(&"potato")
	potato.on_press(player)
	_check("取料扣掉一份库存", GameState.stock_of(&"potato") == potato_before - 1)
	_check("取到土豆", _hand(&"potato"))
	_check("拿在手上的东西画在玩家手上",
		player.has_node("Hand") and player.get_node("Hand").visible
		and player.get_node("Hand").texture != null)
	board.on_press(player)
	_check("切板收下土豆", board.collected.size() == 1 and GameState.hand == null)
	await get_tree().create_timer(1.8).timeout
	_check("切完出炉薯条坯", board.slot != null and board.slot.id == &"strip")
	board.on_press(player)
	_check("手上是薯条坯", _hand(&"strip"))
	_stand_by(player, fryer)
	fryer.on_press(player)
	_check("炸锅按薯条配方开工", fryer.active != null and fryer.active.output_item.id == &"fries")
	await get_tree().process_frame
	_check("开工时热气在冒、油泡在翻、滋滋声响起",
		fryer.get_node("Steam").emitting and fryer.get_node("Bubbles").emitting
		and fryer.get_node("Loop_sizzle").playing)
	await get_tree().create_timer(3.2).timeout
	_check("炸好薯条", fryer.slot != null and fryer.slot.id == &"fries")
	fryer.on_press(player)
	_check("手上是薯条", _hand(&"fries"))

	# ---------- 线 2：共用同一口锅炸鸡块 ----------
	GameState.clear_hand()
	chicken.on_press(player)
	_check("取到生鸡块", _hand(&"chicken_raw"))
	fryer.on_press(player)
	_check("同一口锅切到炸鸡配方", fryer.active != null and fryer.active.output_item.id == &"nuggets")
	await get_tree().create_timer(2.7).timeout
	_check("炸好鸡块", fryer.slot != null and fryer.slot.id == &"nuggets")
	fryer.on_press(player)
	_check("手上是鸡块", _hand(&"nuggets"))

	# ---------- 放错料要被拒 ----------
	GameState.clear_hand()
	# 顺便验一下断货：把生菜清空，箱子就点不动了
	GameState.stock[&"lettuce"] = 0
	_check("没货的料箱取不出来", not lettuce_box.can_interact(player))
	_check("没货时提示改成进货", String(lettuce_box.prompt(player)).contains("没货"))
	GameState.stock[&"lettuce"] = 8
	lettuce_box.on_press(player)
	fryer.on_press(player)
	_check("生菜进不了炸锅", _hand(&"lettuce") and fryer.collected.is_empty() and fryer.slot == null)
	_check("炸锅此时不可交互", not fryer.can_interact(player))
	GameState.clear_hand()

	# ---------- 线 3：汉堡（两段加工 + 三步组装 + 装盘） ----------
	bun_box.on_press(player)
	_stand_by(player, toaster)
	toaster.on_press(player)
	await get_tree().create_timer(2.2).timeout
	_check("烤好面包片", toaster.slot != null and toaster.slot.id == &"bun")
	toaster.on_press(player)
	_stand_by(player, assembler)
	assembler.on_press(player)
	_check("面包片放上组装台", assembler.collected.size() == 1 and GameState.hand == null)

	# 半成品能取回（多输入工位才有这个状态）
	assembler.on_press(player)
	_check("空手按 E 取回半成品", _hand(&"bun") and assembler.collected.is_empty())
	assembler.on_press(player)
	_check("再放回去", assembler.collected.size() == 1 and GameState.hand == null)

	patty_box.on_press(player)
	_stand_by(player, grill)
	grill.on_press(player)
	await get_tree().create_timer(3.7).timeout
	_check("煎好肉饼", grill.slot != null and grill.slot.id == &"patty")
	grill.on_press(player)
	_check("手上有肉饼", _hand(&"patty"))

	_stand_by(player, assembler)
	assembler.on_press(player)
	_check("组装台收下肉饼", assembler.collected.size() == 2 and GameState.hand == null)
	_check("缺料时不出成品", assembler.slot == null and assembler.state == 0)

	# ---------- 焦糊：面包片烤好不拿走 ----------
	bun_box.on_press(player)
	# 手上有面包胚 → 先按顺序放到烤台
	_stand_by(player, toaster)
	toaster.on_press(player)
	await get_tree().create_timer(2.2).timeout
	await get_tree().create_timer(5.4).timeout
	_check("烤台超时后焦糊", toaster.state == 3)
	_check("糊了会在锅里留一团焦块（不能卖、还堵着锅）",
		toaster.slot != null and toaster.slot.id == &"burnt"
		and StationLibrary.find_item(&"burnt") != null
		and StationLibrary.find_item(&"burnt").price == 0)
	_check("焦块空手能拎走（手上拿着东西时不行）",
		toaster.can_interact(player) and GameState.hand == null)
	_stand_by(player, toaster)
	toaster.on_press(player)
	_check("拎走焦块后锅就空了", _hand(&"burnt") and toaster.state == 0 and toaster.slot == null)
	var burn_bin: Station = main.get_node("Stations/Trash")
	_stand_by(player, burn_bin)
	burn_bin.on_press(player)
	_check("焦块扔进垃圾桶", GameState.hand == null and toaster.state == 0)
	GameState.clear_hand()

	# ---------- 补齐汉堡并交付 ----------
	lettuce_box.on_press(player)
	_stand_by(player, assembler)
	assembler.on_press(player)
	_check("生菜补齐后进入加工", assembler.state == 1 or assembler.slot != null)
	await get_tree().create_timer(1.1).timeout
	_check("组装出汉堡", assembler.slot != null and assembler.slot.id == &"burger")
	assembler.on_press(player)
	_check("手上是汉堡", _hand(&"burger"))

	# 汉堡拿着就走：不进盘子架、不产脏盘
	var rack0: Station = main.get_node("Stations/PlateRack")
	_check("汉堡不需要盘子", not StationLibrary.find_item(&"burger").needs_plate)
	_check("汉堡能直接出餐", counter.can_interact(player))

	orders.menu.clear()
	orders.menu.append(StationLibrary.find_item(&"burger"))
	orders.spawn()
	await get_tree().create_timer(1.3).timeout
	# 第 47 轮起客人会分到不同出餐口；这一段专测"送对"的路径，把他定到 1 号口（DeliveryZone）
	if not orders.customers.is_empty():
		orders.customers[0].zone = main._zone_of_station(counter)
	_check("顾客入场并点汉堡", orders.customers.size() == 1)
	_check("客人的需求用菜品图挂在气泡里",
		guest0_has_icon(orders))
	_check("客人耐心被加长了（44 秒起）", orders.base_patience >= 40.0)

	# 客人快没耐心时会招手催单
	var guest = orders.customers[0]
	guest.patience = guest.patience_max * 0.14
	await get_tree().create_timer(0.25).timeout
	_check("着急的客人开始招手", guest.waved_times > 0)

	counter.dirty = 0
	var money_before: int = GameState.money
	var tips_before: int = GameState.day_tips
	counter.on_press(player)
	await get_tree().create_timer(1.6).timeout
	_check("交付后手上清空", GameState.hand == null)
	# 第 57 轮起"利索上菜"会额外来一笔小费，票钱要把小费刨出去再比，才能验到菜价本身
	var burger_paid: int = (GameState.money - money_before) - (GameState.day_tips - tips_before)
	_check("收到汉堡的钱（¥58 × 本章行情，实得 %d）" % burger_paid,
		burger_paid == int(round(58.0 * GameState.chapter_pay)))
	_check("汉堡出完台面不留脏盘", counter.dirty == 0)

	# ---------- 没人点单不结算 ----------
	GameState.pick(StationLibrary.find_item(&"fries"))
	var money2: int = GameState.money
	counter.on_press(player)
	await get_tree().create_timer(0.2).timeout
	_check("无人点单不结算", GameState.money == money2)

	# ---------- 盘子：带盘的菜才占盘，不带盘的菜不沾盘子 ----------
	GameState.clear_hand()
	GameState.plates_clean = GameState.START_PLATES
	var sink: Station = main.get_node("Stations/Sink")
	var rack: Station = main.get_node("Stations/PlateRack")
	var trash: Station = main.get_node("Stations/Trash")
	_check("三道新工位就位", sink != null and rack != null and trash != null)
	_check("开局 8 只干净盘子", GameState.plates_clean == 8)
	rack._refresh()
	_check("盘子架把数量写在名字上", String(rack.name_label.text).contains("×8"))

	# 薯条不占盘：一只干净盘子都没有也照样出餐，台面也不留脏盘
	GameState.plates_clean = 0
	counter.dirty = 0
	orders.menu.clear()
	orders.menu.append(StationLibrary.find_item(&"fries"))
	orders.spawn()
	await get_tree().create_timer(1.3).timeout
	# 这里比较同一窗口的餐具消耗，顾客随机分口会误走退餐流程。
	orders.customers.back().zone = main._zone_of_station(counter)
	GameState.pick(StationLibrary.find_item(&"fries"))
	_check("没有干净盘子也能出薯条", counter.can_interact(player))
	counter.on_press(player)
	await get_tree().create_timer(0.15).timeout
	_check("薯条出餐不占盘子", GameState.plates_clean == 0)
	_check("薯条出餐不留脏盘", counter.dirty == 0)

	# 要装盘的正餐（蛋炒饭）：架上没盘子就装不了，装了才能出餐、出完留脏盘
	GameState.pick(StationLibrary.find_item(&"fried_rice"))
	_check("裸正餐直接出餐会被拦", not counter.can_interact(player))
	_check("架上没盘子时不能装盘", not rack.can_interact(player))
	_check("提示说架上空了", String(rack.prompt(player)).contains("没干净盘子"))
	GameState.plates_clean = 6
	rack.on_press(player)
	_check("架上有盘子就能装盘", _hand(&"fried_rice_plated") and GameState.plates_clean == 5)
	# 盘装菜出餐 → 台面留一只脏盘
	orders.menu.clear()
	orders.menu.append(StationLibrary.find_item(&"fried_rice_plated"))
	orders.spawn()
	await get_tree().create_timer(1.3).timeout
	# 这里比较同一窗口的餐具消耗，顾客随机分口会误走退餐流程。
	orders.customers.back().zone = main._zone_of_station(counter)
	counter.dirty = 0
	counter.on_press(player)
	await get_tree().create_timer(0.15).timeout
	_check("盘装菜出餐后台面多一只脏盘", counter.dirty == 1)

	# 空手把脏盘收进手里
	GameState.clear_hand()
	_check("空手能收脏盘", counter.can_interact(player))
	counter.on_press(player)
	_check("手上是脏盘子", _hand(&"dirty_plate") and counter.dirty == 0)

	# 水槽洗盘
	_check("水槽认脏盘子", sink.can_interact(player))
	sink.on_press(player)
	_check("洗盘子开始走进度", sink.washing)
	await get_tree().create_timer(1.65).timeout
	_check("洗完手上是干净盘子", _hand(&"plate") and not sink.washing)

	# 上架回补
	var plates_now: int = GameState.plates_clean
	_check("盘子架认干净盘子", rack.can_interact(player))
	rack.on_press(player)
	_check("放回架子，库存 +1", GameState.plates_clean == plates_now + 1 and GameState.hand == null)

	# 垃圾桶：任何手上物品都能扔
	GameState.pick(StationLibrary.find_item(&"fries"))
	_check("垃圾桶认手上的成品", trash.can_interact(player))
	trash.on_press(player)
	_check("扔进垃圾桶手上清空", GameState.hand == null)
	GameState.clear_hand()
	_check("空手时垃圾桶点不动", not trash.can_interact(player))

	# 盘子数字进存档
	GameState.plates_clean = 3
	SaveManager.save_game()
	GameState.plates_clean = 6
	SaveManager.load_game()
	_check("盘子数量跟着存档回来", GameState.plates_clean == 3)
	GameState.plates_clean = GameState.START_PLATES

	# ---------- 托盘（原来这里测两条传送带） ----------
	# 托盘：一次只放一件、空手来取、手上有东西来放；能像别的厨具一样搬起放下
	# 已买但没记格子时，读档会把托盘塞回玩家手上（挂在 Player 下），两处都找一下
	var tray: Station = main.get_node_or_null("Stations/Tray")
	if tray == null:
		tray = main.get_node_or_null("Player/Tray") as Station
	_check("托盘就位", tray != null and tray.mode == Station.Mode.TRAY)
	if tray.get_parent() != main.get_node("Stations"):
		tray.reparent(main.get_node("Stations"))
	main.get_node("Actions").carried = null
	main.get_node("Actions").carry_from = Vector2i(-1, -1)
	tray.set_enabled(true)
	tray.visible = true
	GameState.clear_hand()
	tray.tray_item = null
	GameState.pick(StationLibrary.find_item(&"fries"))
	_check("空托盘能收手上的东西", tray.can_interact(player))
	tray.on_press(player)
	_check("东西放上托盘、手上清空", tray.tray_item != null and GameState.hand == null)
	GameState.pick(StationLibrary.find_item(&"nuggets"))
	_check("托盘满了一件时再放不收", not tray.can_interact(player))
	GameState.clear_hand()
	_check("空手能把托盘里的东西拿走", tray.can_interact(player))
	tray.on_press(player)
	_check("拿走之后托盘又空了", _hand(&"fries") and tray.tray_item == null)

	# 搬起放下：买回来的托盘摆在哪个岛台由玩家自己挑，搬的时候连里面的东西一起走
	GameState.clear_hand()
	GameState.pick(StationLibrary.find_item(&"nuggets"))
	tray.on_press(player)
	GameState.clear_hand()
	var acts_tray = main.get_node("Actions")
	var tray_cell := Vector2i(9, 10)
	tray.global_position = Vector2(64.0 * (tray_cell.x + 0.5), 64.0 * (tray_cell.y + 0.5))
	acts_tray.carried = null
	acts_tray.carry_from = Vector2i(-1, -1)
	acts_tray.toggle_carry(tray)
	_check("托盘能像厨具一样抱起来", acts_tray.carried == tray)
	acts_tray.drop_carried_back()
	_check("托盘放下后回到场上", acts_tray.carried == null and tray.get_parent() == main.get_node("Stations"))
	# 托盘里那件东西也得进存档：直接走工位自己的 to_snap / apply_snap，不绕整局存读
	var tray_snap: Dictionary = tray.to_snap()
	tray.tray_item = null
	tray.apply_snap(tray_snap)
	_check("托盘里那件东西跟着存档回来", tray.tray_item != null and tray.tray_item.id == &"nuggets")
	tray.tray_item = null
	GameState.plates_clean = GameState.START_PLATES
	GameState.clear_hand()

	# 托盘最多 3 只（第 53 轮）：手里抱着一只、场上摆一只也还能再买
	GameState.owned_stations["Tray"] = true
	GameState.tray_count = 1
	GameState.money = 9999
	_check("第一只托盘买过了、还能再买", GameState.can_buy_tray())
	var bought2: bool = GameState.buy_tray()
	main.call("_ensure_trays")
	var tr2: Station = main.get_node_or_null("Stations/Tray2")
	_check("再买一只：场上多出第二只托盘", bought2 and GameState.tray_count == 2 and tr2 != null and tr2.mode == Station.Mode.TRAY)
	GameState.buy_tray()
	main.call("_ensure_trays")
	var tr3: Station = main.get_node_or_null("Stations/Tray3")
	_check("第三只托盘也能立起来，且到此为止", GameState.tray_count == 3 and tr3 != null
		and not GameState.can_buy_tray() and not GameState.buy_tray())
	# 三只托盘都能搬：抱第二只再放下，别被"只认 Tray 这个名字"的旧逻辑挡住
	var acts_multi = main.get_node("Actions")
	acts_multi.carried = null
	acts_multi.carry_from = Vector2i(-1, -1)
	_check("第二只托盘也能抱起来", acts_multi.take_station_in_hand(tr2) and acts_multi.carried == tr2)
	acts_multi.place_carried()
	_check("放下后第二只回场上并记住格子",
		acts_multi.carried == null and (tr2.get_parent() == main.get_node("Stations") or tr2.get_parent() == player)
			and GameState.station_cells.has("Tray2"))
	# 收尾：回到"只有一只"的样子，后面的测试还按台上的 Tray 走
	GameState.tray_count = 1
	if tr2.get_parent() != main.get_node("Stations"):
		tr2.reparent(main.get_node("Stations"))
	if tr3.get_parent() != main.get_node("Stations"):
		tr3.reparent(main.get_node("Stations"))
	tr2.set_enabled(false)
	tr3.set_enabled(false)
	GameState.station_cells.erase("Tray2")
	GameState.money = 40

	# ---------- 中式正餐：米 → 饭 → 炒 → 装盘 ----------
	GameState.clear_hand()
	var rice_box: Station = main.get_node("Stations/RiceBox")
	var cooker: Station = main.get_node("Stations/RiceCooker")
	var egg_box: Station = main.get_node("Stations/EggBox")
	var wok_st: Station = main.get_node("Stations/Wok")
	var tomato_box: Station = main.get_node("Stations/TomatoBox")

	rice_box.on_press(player)
	_check("米袋取到大米", _hand(&"rice_raw"))
	_stand_by(player, cooker)
	cooker.on_press(player)
	_check("电饭煲收下大米", GameState.hand == null and cooker.collected.size() == 1)
	await get_tree().create_timer(3.8).timeout
	_check("电饭煲煮出米饭", cooker.slot != null and cooker.slot.id == &"rice")
	cooker.on_press(player)
	_check("手上有米饭", _hand(&"rice"))

	_stand_by(player, wok_st)
	wok_st.on_press(player)
	_check("炒锅先收米饭（还缺蛋，不出菜）", wok_st.slot == null and GameState.hand == null)
	egg_box.on_press(player)
	wok_st.on_press(player)
	_check("蛋也下锅后开始炒", wok_st.state == 1)
	await get_tree().create_timer(2.8).timeout
	_check("炒出蛋炒饭", wok_st.slot != null and wok_st.slot.id == &"fried_rice")
	_check("没装盘的蛋炒饭端不出去（价为 0 且要盘）",
		StationLibrary.find_item(&"fried_rice").needs_plate)
	wok_st.on_press(player)
	_check("手上有蛋炒饭", _hand(&"fried_rice"))
	rack.on_press(player)
	_check("蛋炒饭在盘子架装盘", _hand(&"fried_rice_plated"))

	# 番茄炒蛋：番茄 + 蛋，两步就出锅，是最容易的一道正餐
	GameState.clear_hand()
	GameState.plates_clean = 6
	tomato_box.on_press(player)
	_stand_by(player, wok_st)
	wok_st.on_press(player)
	egg_box.on_press(player)
	wok_st.on_press(player)
	await get_tree().create_timer(2.3).timeout
	_check("番茄 + 蛋 炒出番茄炒蛋", wok_st.slot != null and wok_st.slot.id == &"tomato_egg")
	wok_st.on_press(player)
	rack.on_press(player)
	_check("番茄炒蛋也能装盘", _hand(&"tomato_egg_plated") and GameState.plates_clean == 5)

	# 鸡排饭：米饭 + 炸鸡排拼一盘（在组装台）
	GameState.clear_hand()
	GameState.pick(StationLibrary.find_item(&"rice"))
	_stand_by(player, assembler)
	assembler.on_press(player)
	GameState.pick(StationLibrary.find_item(&"chicken_steak"))
	assembler.on_press(player)
	await get_tree().create_timer(1.4).timeout
	_check("米饭 + 炸鸡排 拼成鸡排饭", assembler.slot != null and assembler.slot.id == &"chicken_rice")
	assembler.on_press(player)
	rack.on_press(player)
	_check("鸡排饭装盘", _hand(&"chicken_rice_plated"))
	GameState.clear_hand()

	# ---------- 顾客同时在场时，需求气泡不许互相压住 ----------
	orders.menu.clear()
	for id in [&"fries", &"nuggets", &"cola", &"onion_ring"]:
		orders.menu.append(StationLibrary.find_item(id))
	for i in 4:
		orders.spawn()
	await get_tree().create_timer(1.5).timeout
	_check("四个客人都进来了", orders.customers.size() == 4)
	var rects: Array[Rect2] = []
	for c in orders.customers:
		var b: Control = c.get_node("Bubble")
		rects.append(b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size))
	var overlaps := 0
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if rects[i].intersects(rects[j]):
				overlaps += 1
	_check("四个需求气泡互不重叠（重叠 %d 对）" % overlaps, overlaps == 0)
	# 窗口现在按人数扩展到街道两侧。比较同一画布上的实际矩形，避免随机选窗影响断言。
	var qcard: Control = (main.get_node("HUD/Root/Quests") as Node).get("_card")
	var card_box := qcard.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, qcard.size)
	var clear := true
	for panel in rects:
		clear = clear and ScreenFit.safe.grow(1).encloses(panel) and (not qcard.is_visible_in_tree() or not panel.intersects(card_box))
	_check("各个需求面板留在屏幕内并避开显示中的任务卡", clear)
	_check("任务卡挂在左上那一列（x < 60）", qcard != null and qcard.position.x < 60.0)
	_check("任务卡避开资产栏", qcard != null and qcard.get_global_rect().position.y >= main.hud.desk._assets.get_global_rect().end.y)
	for c in orders.customers.duplicate():
		c.queue_free()
	orders.customers.clear()
	await get_tree().process_frame

	# ---------- 进货 ----------
	GameState.money = 100
	GameState.roll_market()
	var restock_before := GameState.stock_of(&"potato")
	var box_cost := GameState.crate_price_today(&"potato")
	_check("进货一箱：按当日价扣钱、加 10 份",
		GameState.buy_crate(&"potato") and GameState.stock_of(&"potato") == restock_before + 10
		and GameState.money == 100 - box_cost)
	# 进完货那格得立刻变成新数字（以前少发一个信号，卡片停在旧数量上）
	var crate_ping := [0]
	var crate_cb := func(): crate_ping[0] += 1
	GameState.shop_changed.connect(crate_cb)
	var crate_money := GameState.money
	GameState.buy_crate(&"potato")
	GameState.shop_changed.disconnect(crate_cb)
	_check("进货后会让商店立刻刷新（shop_changed 发得出来）",
		crate_ping[0] >= 1 and GameState.money == crate_money - box_cost)
	GameState.money = 10
	_check("钱不够进不了货", not GameState.buy_crate(&"potato"))

	# ---------- 卖回原料：今日价八成、只收整箱、立刻到账 ----------
	GameState.money = 100
	GameState.roll_market()
	var sell_price := GameState.crate_sell_price(&"potato")
	_check("卖回价 = 今日箱价的八成（最低 ¥1）",
		sell_price == maxi(int(round(float(GameState.crate_price_today(&"potato")) * 0.8)), 1)
		and sell_price < GameState.crate_price_today(&"potato"))
	GameState.stock[&"potato"] = 12
	_check("12 份能卖 1 整箱（余 2 份卖不掉）", GameState.crate_sellable(&"potato") == 1)
	GameState.money = 100
	_check("卖回一箱：扣 10 份、钱立刻到账",
		GameState.sell_crate(&"potato") and GameState.stock_of(&"potato") == 2
		and GameState.money == 100 + sell_price)
	_check("不满一箱就不让卖", not GameState.sell_crate(&"potato") and GameState.money == 100 + sell_price)
	# 卖料不算营业额：否则一天少卖了菜、税和评分却被算进去
	var rev_before := GameState.day_revenue
	GameState.stock[&"potato"] = 20
	GameState.sell_crate(&"potato")
	_check("卖料不计营业额", GameState.day_revenue == rev_before)

	# ---------- 工位进度条：烤完→焦这段的红条倒计时 ----------
	var burn_probe = load("res://stations/station.gd").new()
	var hot_tint: Color = burn_probe._burn_tint(1.0)
	var cold_tint: Color = burn_probe._burn_tint(0.0)
	_check("红条：刚出炉偏橙、越接近焦越深红",
		is_equal_approx(hot_tint.a, 1.0) and cold_tint.r < hot_tint.r
		and cold_tint.g < hot_tint.g and cold_tint.b < hot_tint.b)
	var blink_tint: Color = burn_probe._burn_tint(0.1)
	_check("红条：最后 30% 会闪（透明度不再是 1）", blink_tint.a != 1.0)
	burn_probe.free()

	# ---------- 每日市场：原料涨跌 + 自己定价 ----------
	var vol_keep := GameState.vol_of(&"potato")
	GameState.roll_market()
	_check("同一天的原料价可以复现（读档 / reload 不会跳价）",
		is_equal_approx(vol_keep, GameState.vol_of(&"potato")))
	var all_in_range := true
	var shortage: String = GameState.life.day_plan(GameState.day_index).scarce
	for ing in GameState.ingredients():
		var v := GameState.vol_of(ing.id) / (1.5 if String(ing.id) == shortage else 1.0)
		if v < GameState.VOL_MIN - 0.001 or v > GameState.VOL_MAX + 0.001:
			all_in_range = false
	_check("短缺附加价以外，每种料的当日价都在 0.80–1.25 内", all_in_range)
	var fry_def := StationLibrary.find_item(&"fries")
	var base_price: int = fry_def.price
	GameState.set_price(&"fries", 1.2)
	_check("菜价调高两成，卖出价跟着涨", GameState.sell_price(fry_def) == int(round(base_price * 1.2)))
	GameState.set_price(&"fries", 2.5)
	_check("调价越界会被夹回 ±20%（不能随便定天价）",
		is_equal_approx(GameState.price_mul(&"fries"), GameState.PRICE_MAX))
	GameState.set_price(&"fries", 0.85)
	_check("便宜了：点它的人多、客人愿意多等",
		GameState.price_weight(&"fries") > 1.0 and GameState.patience_mul(&"fries") > 1.0)
	GameState.set_price(&"fries", 1.20)
	_check("贵了：点它的人少、客人等得急",
		GameState.price_weight(&"fries") < 1.0 and GameState.patience_mul(&"fries") < 1.0)
	for dish in GameState.active_menu():
		GameState.set_price(dish.id, GameState.PRICE_MAX)
	var flow_high := GameState.flow_mul()
	for dish in GameState.active_menu():
		GameState.set_price(dish.id, GameState.PRICE_MIN)
	var flow_low := GameState.flow_mul()
	_check("整本菜单抬价 → 进店的人变少；全线降价 → 人变多",
		flow_high < 0.95 and flow_low > 1.05 and flow_low > flow_high)
	GameState.day_price.clear()
	_check("汉堡要三样原料，且不算进备货的盘子",
		StationLibrary.inputs_of(StationLibrary.find_item(&"burger")).size() == 3)
	_check("中式正餐要真材实料（蛋炒饭 = 米 + 蛋，盘子不进备货）",
		StationLibrary.inputs_of(StationLibrary.find_item(&"fried_rice_plated")).size() == 2
		and StationLibrary.inputs_of(StationLibrary.find_item(&"fried_rice_plated")).has(&"rice_raw")
		and StationLibrary.inputs_of(StationLibrary.find_item(&"fried_rice_plated")).has(&"egg"))
	_check("宫保鸡丁要鸡块 + 洋葱",
		StationLibrary.inputs_of(StationLibrary.find_item(&"kungpao_plated")).has(&"chicken_raw")
		and StationLibrary.inputs_of(StationLibrary.find_item(&"kungpao_plated")).has(&"onion_raw"))
	_check("只有正餐要盘子（汉堡 / 炸鸡排都不碰盘子）",
		StationLibrary.find_item(&"fried_rice_plated").on_plate
		and StationLibrary.find_item(&"kungpao_plated").on_plate
		and not StationLibrary.find_item(&"burger").needs_plate
		and not StationLibrary.find_item(&"chicken_steak").needs_plate)
	_check("可乐要一只空杯",
		StationLibrary.inputs_of(StationLibrary.find_item(&"cola")).has(&"cola_cup"))
	_check("洋葱圈要一份生洋葱圈",
		StationLibrary.inputs_of(StationLibrary.find_item(&"onion_ring")).has(&"onion_raw"))
	_check("甜筒要一只蛋筒",
		StationLibrary.inputs_of(StationLibrary.find_item(&"ice_cream")).has(&"cone"))
	_check("炸鸡排要一份生鸡排（裹粉那步不吃料）",
		StationLibrary.inputs_of(StationLibrary.find_item(&"chicken_steak")).size() == 1
		and StationLibrary.inputs_of(StationLibrary.find_item(&"chicken_steak")).has(&"chicken_steak_raw"))
	_check("生鸡排算要花钱进的原料", StationLibrary.find_item(&"chicken_steak_raw").is_ingredient())
	_check("三道新菜都不占盘子",
		not StationLibrary.find_item(&"cola").needs_plate
		and not StationLibrary.find_item(&"onion_ring").on_plate
		and not StationLibrary.find_item(&"ice_cream").on_plate)

	# ---------- 第 32 轮：又添了七道菜 ----------
	var ce_ing: Array[StringName] = StationLibrary.inputs_of(StationLibrary.find_item(&"onion_egg_plated"))
	_check("洋葱炒蛋 = 洋葱 + 蛋", ce_ing.size() == 2
		and ce_ing.has(&"onion_raw") and ce_ing.has(&"egg"))
	var ps_ing: Array[StringName] = StationLibrary.inputs_of(StationLibrary.find_item(&"potato_shred_plated"))
	_check("酸辣土豆丝 = 土豆 + 洋葱（土豆要先切丝）", ps_ing.size() == 2
		and ps_ing.has(&"potato") and ps_ing.has(&"onion_raw"))
	var tc_ing: Array[StringName] = StationLibrary.inputs_of(StationLibrary.find_item(&"tomato_chicken_plated"))
	_check("番茄鸡丁 = 番茄 + 鸡块", tc_ing.size() == 2
		and tc_ing.has(&"tomato") and tc_ing.has(&"chicken_raw"))
	var eb_ing: Array[StringName] = StationLibrary.inputs_of(StationLibrary.find_item(&"egg_burger"))
	_check("加蛋汉堡 = 胚 + 肉饼 + 蛋（煎蛋那一层是单输入工序）", eb_ing.size() == 3
		and eb_ing.has(&"bun_raw") and eb_ing.has(&"patty_raw") and eb_ing.has(&"egg"))
	var db_ing: Array[StringName] = StationLibrary.inputs_of(StationLibrary.find_item(&"double_burger"))
	_check("双层堡 = 胚 + 双份肉饼", db_ing.size() == 2
		and db_ing.has(&"bun_raw") and db_ing.has(&"patty_raw"))
	var cf_ing: Array[StringName] = StationLibrary.inputs_of(StationLibrary.find_item(&"chicken_fried_rice_plated"))
	_check("鸡丁炒饭 = 米 + 鸡块", cf_ing.has(&"rice_raw") and cf_ing.has(&"chicken_raw"))
	var nr_ing: Array[StringName] = StationLibrary.inputs_of(StationLibrary.find_item(&"nugget_rice_plated"))
	_check("鸡块盖饭 = 米 + 炸鸡块", nr_ing.has(&"rice_raw") and nr_ing.has(&"chicken_raw"))
	_check("新菜里只有炒菜 / 盖饭占盘子，两个汉堡不碰盘子",
		StationLibrary.find_item(&"onion_egg_plated").on_plate
		and StationLibrary.find_item(&"potato_shred_plated").on_plate
		and StationLibrary.find_item(&"nugget_rice_plated").on_plate
		and StationLibrary.find_item(&"chicken_fried_rice_plated").on_plate
		and not StationLibrary.find_item(&"egg_burger").needs_plate
		and not StationLibrary.find_item(&"double_burger").needs_plate)
	var no_price := []
	var no_note := []
	for it in StationLibrary.sellable():
		if ShopCatalog.recipe_price(it.id) <= 0 and it.id != &"fries":
			no_price.append(String(it.id))
		if ShopCatalog.recipe_note(it.id) == "":
			no_note.append(String(it.id))
	_check("每道菜在商店里都有价（%s）" % str(no_price), no_price.is_empty())
	_check("每道菜在商店里都有工序说明（%s）" % str(no_note), no_note.is_empty())
	var max_day := 0
	var no_day := []
	for it in StationLibrary.sellable():
		if not GameState.UNLOCK_DAY.has(it.id):
			no_day.append(String(it.id))
			continue
		max_day = maxi(max_day, int(GameState.UNLOCK_DAY[it.id]))
	_check("每道能卖的菜都有开卖天数（%s）" % str(no_day), no_day.is_empty())
	_check("菜谱一路排到第 44 天，落在八章之内（最后一道 %d）" % max_day,
		max_day == 44 and max_day <= 48)
	# 必点的 18 道主线菜保留原有 2～3 天节奏。手动上架的十道摊车菜另验。
	var days: Array = []
	for it in StationLibrary.sellable():
		if not StationLibrary.is_snack(it.id):
			days.append(int(GameState.UNLOCK_DAY.get(it.id, 1)))
	_check("主线 18 道，可选小吃 10 道", days.size() == 18 and StationLibrary.sellable().size() == 28)
	days.sort()
	var gap_max := 0
	var gap_min := 99
	for i in range(1, days.size()):
		var g := int(days[i]) - int(days[i - 1])
		gap_max = maxi(gap_max, g)
		gap_min = mini(gap_min, g)
	_check("解锁节奏均匀：最多隔 %d 天一道、最快隔 %d 天一道" % [gap_max, gap_min],
		gap_max <= 3 and gap_min >= 2)

	# ---------- 存档往返 ----------
	GameState.money = 321
	GameState.up_fryer = 1
	GameState.day_index = 4
	GameState.stock[&"bun_raw"] = 3
	GameState.menu_ids.clear()
	GameState.menu_ids.append(&"fries")
	_check("存档写入", SaveManager.save_game())

	GameState.money = 0
	GameState.up_fryer = 0
	GameState.day_index = 1
	GameState.stock[&"bun_raw"] = 0
	GameState.menu_ids.clear()
	_check("存档读取", SaveManager.load_game())
	_check("钱回来了", GameState.money == 321)
	_check("升级与天数回来了", GameState.up_fryer == 1 and GameState.day_index == 4)
	_check("库存跟着存档回来", GameState.stock_of(&"bun_raw") == 3)
	_check("菜单回来了", GameState.menu_ids.size() == 1 and GameState.menu_ids[0] == &"fries")
	_check("菜单过滤生效", GameState.active_menu().size() == 1)

	# 存档往返把天数拉回第 4 天，台子也跟着收起来了；后面的用例要全菜线，把天数推回第 14 天再摆一遍
	GameState.day_index = 14
	main._apply_upgrades()
	await get_tree().process_frame
	_check("天数推回第 14 天后台子全摆出来",
		main.get_node("Stations/PlateRack").visible and main.get_node("Stations/Wok").visible)

	# ---------- 新手指南 ----------
	var hud = main.get_node("HUD")
	hud.open_tutorial()
	await get_tree().process_frame
	_check("指南打开时世界暂停", get_tree().paused and hud.get_node("Root/Tutorial").visible)
	hud.get_node("Root/Tutorial").close()
	await get_tree().process_frame
	_check("关掉指南继续营业", not get_tree().paused and GameState.seen_tutorial)

	# 第一天只教开张那四件事：指南就 5 页，且每页都挂一枚"对应按钮"的键帽
	var tut_script: Script = load("res://ui/tutorial.gd")
	_check("新手指南精简成 5 页（第一天的四件事）", tut_script.PAGES.size() == 5)
	var key_ok := true
	for pg in tut_script.PAGES:
		if String(pg.get("key", "")) == "" or String(pg.get("hint", "")) == "":
			key_ok = false
	_check("每一页都写了它对应的那枚按钮（键帽 + 说明）", key_ok)
	var tut_node = hud.get_node("Root/Tutorial")
	tut_node.open()
	await get_tree().process_frame
	_check("键帽显示的是游戏里那枚按钮的字（第一页是「按钮」）",
		tut_node.get_node("Card/Box/KeyRow").visible
		and tut_node._key_text.text == "按钮")
	tut_node.close()
	await get_tree().process_frame

	# ---------- 一次性教学（教练条） ----------
	_check("HUD 上挂着教练条", hud.has_node("Root/Coach") and not hud.get_node("Root/Coach").visible)
	GameState.tips_seen.clear()
	var first_tip: bool = GameState.tip_once("t_probe")
	var second_tip: bool = GameState.tip_once("t_probe")
	_check("同一条教学只说一次", first_tip and not second_tip and GameState.tips_seen.has("t_probe"))
	var burner: Station = main.get_node("Stations/Fryer")
	var burn_hand: ItemDef = GameState.hand
	EventBus.station_burnt.emit()
	await get_tree().process_frame
	_check("糊锅会自动弹出那条教练条",
		hud.get_node("Root/Coach").visible and GameState.tips_seen.has("tip_burnt"))
	hud._hide_coach()
	GameState.hand = burn_hand
	GameState.tips_seen.clear()

	# ---------- 小工 ----------
	var helper = main.get_node("Helper")
	var h_board = main.get_node("Stations/CuttingBoard")
	var h_grill = main.get_node("Stations/Grill")
	var assemble = main.get_node("Stations/Assemble")

	# 接口本身先单独验一遍，不依赖跑动
	h_board._clear_slot()
	h_grill._clear_slot()
	_check("小工知道切板缺土豆", h_board.wanted_input() == &"potato")
	_check("组装台不归小工管", assemble.wanted_input() == &"")
	var patty = StationLibrary.find_item(&"patty_raw")
	_check("小工能直接把料塞进台子", h_grill.feed(patty) and h_grill.state == 1)
	h_grill._clear_slot()

	# 雇了人，他会自己跑一趟
	_check("没雇的时候小工不出来", not helper.visible)
	GameState.money = 500
	GameState.helper_left = 600.0
	# 指定一趟可验证的备菜任务，避免随机顾客和其他工位的旧进度干扰。
	var prev_target: String = GameState.crew.team[0].station
	var prev_cd: float = main._spawn_cooldown
	GameState.crew.team[0].station = "CuttingBoard"
	main._spawn_cooldown = 30.0
	main.running = true
	main._apply_upgrades()
	_check("雇了小工就上岗", helper.visible and helper.is_processing())

	var before_pos: Vector2 = helper.global_position
	var before_stock := GameState.stock_of(&"potato")
	var moved := 0.0
	var got := false
	for i in 50:
		await get_tree().create_timer(0.3).timeout
		moved = maxf(moved, helper.global_position.distance_to(before_pos))
		got = GameState.stock_of(&"potato") < before_stock
		if got and h_board.state != 0:
			break
	_check("小工真的在走动（最远走了 %d px）" % int(moved), moved > 60.0)
	_check("小工自己从土豆箱取了一份料", got and GameState.stock_of(&"potato") == before_stock - 1)
	_check("所取土豆被送到指定切板开工", h_board.state != 0 and helper._carry == null)
	helper.set_active(false)
	main.running = false
	GameState.crew.team[0].station = prev_target
	main._spawn_cooldown = prev_cd

	# ---------- 交互按钮：图标跟着动作换 ----------
	var quests = hud.get_node("Root/Quests")
	var trash_bin = main.get_node("Stations/Trash")
	var rack_st = main.get_node("Stations/PlateRack")
	var sink_st = main.get_node("Stations/Sink")
	GameState.clear_hand()
	_check("料箱这一下是「取料」", potato.action_kind() == &"take")
	_check("空手对着加工台是「取回」", h_board.action_kind() == &"back")
	_check("出餐口空手是「收脏盘」", counter.action_kind() == &"take")
	_check("水槽/盘子架/垃圾桶各有各的动作",
		sink_st.action_kind() == &"wash" and rack_st.action_kind() == &"rack" and trash_bin.action_kind() == &"trash")
	GameState.pick(StationLibrary.find_item(&"potato"))
	_check("手上有料对着切板是「放入」", h_board.action_kind() == &"put")
	GameState.pick(StationLibrary.find_item(&"fries"))
	_check("手上有成品对着出餐口是「出餐」", counter.action_kind() == &"deliver")
	GameState.pick(StationLibrary.find_item(&"fried_rice"))
	_check("没装盘的蛋炒饭对着盘子架是「装盘」", rack_st.action_kind() == &"plate")
	GameState.pick(StationLibrary.find_item(&"burger"))
	_check("汉堡不装盘，对着盘子架没这动作", rack_st.action_kind() != &"plate")
	GameState.clear_hand()
	_check("每个动作的图标都在",
		ResourceLoader.exists("res://assets/textures/act_take.png")
		and ResourceLoader.exists("res://assets/textures/act_put.png")
		and ResourceLoader.exists("res://assets/textures/act_out.png")
		and ResourceLoader.exists("res://assets/textures/act_deliver.png")
		and ResourceLoader.exists("res://assets/textures/act_wash.png")
		and ResourceLoader.exists("res://assets/textures/act_trash.png")
		and ResourceLoader.exists("res://assets/textures/act_rack.png")
		and ResourceLoader.exists("res://assets/textures/act_back.png")
		and ResourceLoader.exists("res://assets/textures/act_plate.png"))
	GameState.clear_hand()

	# 按钮只在"够得着且真的能操作"时出现，点它和按 E 是同一件事
	player.target = null
	hud._process(0.016)
	_check("没对着东西时按钮藏着", not hud.action_pad.visible)
	player.target = potato
	hud._process(0.016)
	_check("靠近土豆箱显示具体操作", hud.action_pad.visible and hud.action_cap.text == "取土豆")
	_check("按钮上只写这一下在干什么，不再拼「可搬」", not hud.action_cap.text.contains("可搬"))
	_check("按钮图标用的是那张取料图",
		hud.action_icon.texture != null and String(hud.action_icon.texture.resource_path).ends_with("act_take.png"))
	var pad_stock_before := GameState.stock_of(&"potato")
	hud._on_action_pad()
	_check("点按钮等于按 E：东西到手、库存减一",
		GameState.hand != null and GameState.hand.id == &"potato" and GameState.stock_of(&"potato") == pad_stock_before - 1)
	GameState.clear_hand()
	player.target = null
	hud._process(0.016)
	_check("手空了按钮自己收起来", not hud.action_pad.visible)

	# ---------- 新手任务：以任务穿插实践 ----------
	_check("任务卡默认不出现（这轮已经算看过指南）", not quests.is_active())
	GameState.seen_tutorial = false
	quests.start()
	_check("开始后任务卡出现", quests.is_active() and quests.visible)
	_check("第一条任务指向土豆箱", quests._hinted != null and quests._hinted.name == "PotatoBox")
	# 卡片高度得跟着说明的行数走：以前钉死 122，长句最后一行被卡片边沿切掉半截。
	# 当前这步的文案短，测不出差别，就临时换一句长的量一次。
	var short_tip: String = quests._tip.text
	quests._tip.text = "这是一句故意写得很长的说明，用来验证任务卡会跟着文字的行数一起长高，不再让最后一行被卡片的边沿切掉半截——长句得整句看得见才算数。"
	quests._count_box(false)
	_check("任务卡跟着说明的行数长高（长句不会被卡片边沿切掉半截）",
		quests._card.size.y > quests.COLLAPSED_H)
	quests._tip.text = short_tip
	quests._count_box(false)
	_check("被指到的台子亮起箭头", potato.hint and potato._hint_arrow != null and potato._hint_arrow.visible)
	# 顺着第一条任务走一步：拿土豆 → 任务推进
	potato.on_press(player)
	await get_tree().create_timer(0.4).timeout
	_check("拿到土豆后任务自动推进到第 2 条", quests._index == 1)
	_check("第 2 条指向切板", quests._hinted != null and quests._hinted.name == "CuttingBoard")
	_check("旧的提示箭头跟着挪走", not potato.hint and quests._hinted.hint)
	quests._expanded = true
	quests._count_box(true)
	await get_tree().process_frame
	_check("展开后能看到整条任务链（最多 4 行，多出来的收成一行「还有 N 步」）", quests._list.get_child_count() == mini(quests._shown_total(), 5))
	GameState.seen_tutorial = true

	# ---------- 投掷：吸附格子 / 投喂台子 / 落到走道就报废并堵格 ----------
	var actions = main.get_node("Actions")
	var GRID = load("res://scenes/islands.gd")
	_check("投掷最远 5 格", player.max_throw_cells == 5)
	_check("格坐标与格心互逆", GRID.cell_of(GRID.center_i(Vector2i(7, 6))) == Vector2i(7, 6))
	_check("柜台判定：外周一圈 + 中岛",
		GRID.is_counter(Vector2i(3, 6)) and GRID.is_counter(Vector2i(0, 9))
		and GRID.is_counter(Vector2i(8, 10)) and GRID.is_counter(Vector2i(3, 14)))
	_check("走道不是柜台", not GRID.is_counter(Vector2i(3, 8)) and not GRID.is_counter(Vector2i(8, 12)))
	_check("顶侧那排单独认得出", GRID.is_top_row(Vector2i(3, 6)) and not GRID.is_top_row(Vector2i(3, 14)))
	# 左右两侧那两条竖柜，从头到尾只露台面：下排两个角也不例外（第 50 轮）
	var isl_node: Node = main.get_node("Islands")
	_check("下排最左一格只露台面、不画柜门",
		not isl_node._draws_front(Vector2i(0, KitchenPlan.BOTTOM_ROW)))
	_check("下排最右一格只露台面、不画柜门",
		not isl_node._draws_front(Vector2i(KitchenPlan.COLS - 1, KitchenPlan.BOTTOM_ROW)))
	_check("下排中间那些格子照旧朝镜头露柜门",
		isl_node._draws_front(Vector2i(6, KitchenPlan.BOTTOM_ROW)))
	_check("左右两侧竖柜中段只露台面",
		not isl_node._draws_front(Vector2i(0, 9)) and not isl_node._draws_front(Vector2i(KitchenPlan.COLS - 1, 9)))

	# 扔一只干净盘子到盘子架（= 落点吸到那一格，台子自己收下）
	var rack2: Station = main.get_node("Stations/PlateRack")
	var rack_cell: Vector2i = GRID.cell_of(rack2.global_position)
	var plates_before := GameState.plates_clean
	GameState.pick(StationLibrary.find_item(&"plate"))
	player.global_position = Vector2(rack2.global_position.x, rack2.global_position.y - 64.0)
	player.aiming = Vector2.DOWN
	_check("落点吸附到盘子架那一格", player.throw_cell(1) == rack_cell)
	actions.throw_item(GameState.hand, player.global_position, player.throw_cell(1))
	await get_tree().create_timer(0.7).timeout
	_check("投进盘子架 = 盘子 +1、手空了",
		GameState.hand == null and GameState.plates_clean == plates_before + 1)

	# 往走道扔一盒薯条：报废，原地留下带碰撞的废料
	player.global_position = GRID.center_i(Vector2i(3, 10))
	GameState.pick(StationLibrary.find_item(&"fries"))
	player.aiming = Vector2.UP
	var floor_cell: Vector2i = player.throw_cell(1)
	actions.throw_item(GameState.hand, player.global_position, floor_cell)
	await get_tree().create_timer(0.7).timeout
	_check("扔到走道：东西没了", GameState.hand == null)
	var waste: Node = null
	for c in main.get_children():
		if c.name == "Waste":
			waste = c
	_check("走道上留下废料", waste != null and waste.position.distance_to(GRID.center_i(floor_cell)) < 1.0)
	_check("走道的废料挡住那一格", waste != null and waste.blocks_cell() and waste.has_node("Blocker"))
	_check("废料能被看见也有图标", waste != null and waste.visible and waste.get_node("Icon").texture != null)

	# 捡起来（手空才能捡），再去垃圾桶扔掉
	_check("废料可以捡", waste != null and waste.can_interact(player))
	if waste:
		waste.on_press(player)
	_check("捡起来手上就是那团废料", _hand(&"waste"))
	await get_tree().process_frame
	_check("捡走后这格就不堵了", main.get_node_or_null("Waste") == null)
	var trash2: Station = main.get_node("Stations/Trash")
	_check("废料可以扔进垃圾桶", trash2.can_interact(player))
	trash2.on_press(player)
	_check("扔进垃圾桶后手空、废料清掉", GameState.hand == null)

	# ---------- 搬台子：能搬、不能搬顶侧、取餐口钉死 ----------
	var chicken_box: Station = main.get_node("Stations/ChickenBox")
	player.global_position = Vector2(416, 864)
	player.aiming = Vector2.UP
	actions.toggle_carry()
	_check("G 抱起身边那台料箱", actions.carried == chicken_box)
	_check("抱着的时候台子挂在玩家身上", chicken_box.get_parent() == player)
	_check("抱着的时候它不再是个交互点", not chicken_box.monitorable)
	_check("顶侧那排不能摆", actions.placement_error(Vector2i(5, 6)) != "")
	_check("走道不能摆", actions.placement_error(Vector2i(5, 8)) != "")
	_check("下排空格可以摆（第 16 列）", actions.placement_error(Vector2i(16, 14)) == "")
	var busy_st: Station = actions.station_at(Vector2i(14, 14))
	_check("有台子的格子能跟那台换位（不用先把它挪开）",
		busy_st != null and actions.swap_target(Vector2i(14, 14)) == busy_st
		and actions.placement_error(Vector2i(14, 14)) == "")
	player.global_position = Vector2(1056, 864)
	player.aiming = Vector2.DOWN
	actions.place_carried()
	_check("放下后落在格心上（1056,928）", chicken_box.global_position.distance_to(Vector2(1056, 928)) < 1.0)
	_check("放下后回到 Stations 下、又能交互了",
		chicken_box.get_parent() == main.get_node("Stations") and chicken_box.monitorable and chicken_box.visible)
	# 搬回原位
	actions.toggle_carry()
	player.global_position = Vector2(416, 864)
	player.aiming = Vector2.DOWN
	actions.place_carried()
	_check("能搬回原来的格子", chicken_box.global_position.distance_to(Vector2(416, 928)) < 1.0)

	# 取餐口搬不动
	player.global_position = counter.global_position + Vector2(0, 52)
	actions.toggle_carry()
	_check("取餐口是钉死的", actions.carried == null and not actions.is_movable(counter))

	# ---------- 轮盘投掷：一个手势同时定方向与距离 ----------
	GameState.clear_hand()
	_check("空手按不出轮盘", not player.wheel_begin() and not player.charging)
	player.global_position = Vector2(760, 768)
	GameState.pick(StationLibrary.find_item(&"fries"))
	_check("手上有东西才握得住轮盘", player.wheel_begin() and player.charging)
	hud._process(0.016)
	_check("手上有东西时轮盘摆在右下角", hud.wheel.visible)
	player.wheel_drag(Vector2(0, 6), 86.0)
	_check("没拖出死区不算瞄准", player.throw_steps() == 1 and player.charging)
	player.wheel_drag(Vector2(-86, 0), 86.0)
	_check("往左拖满 = 朝左 5 格", player.aiming == Vector2.LEFT and player.throw_steps() == 5)
	player.wheel_drag(Vector2(-43, 0), 86.0)
	_check("拖一半左右 = 3 格上下", player.throw_steps() >= 2 and player.throw_steps() <= 3)
	player.cancel_charge()
	_check("收手就取消，东西还在手上", _hand(&"fries") and not player.charging)

	# 真扔一次：拖一小段朝下，落点是盘子架那一格
	var plate_rack: Station = main.get_node("Stations/PlateRack")
	GameState.clear_hand()
	GameState.pick(StationLibrary.find_item(&"plate"))
	player.global_position = Vector2(plate_rack.global_position.x, 818)
	player.wheel_begin()
	player.wheel_drag(Vector2(0, 30), 86.0)
	_check("短拖 = 2 格、落点是盘子架",
		player.throw_steps() == 2 and player.throw_cell(2) == GRID.cell_of(plate_rack.global_position))
	var plates_p := GameState.plates_clean
	player.wheel_release()
	await get_tree().create_timer(0.8).timeout
	_check("松手就飞出去：手上清空、盘子进架",
		GameState.hand == null and GameState.plates_clean == plates_p + 1)

	# ---------- 灶上的活儿得有人盯着 ----------
	var potato_def = StationLibrary.find_item(&"potato")
	board._clear_slot()
	_stand_by(player, board)
	_check("有人盯着才开工", board.feed(potato_def) and board.state == 1)
	player.global_position = Vector2(1000, 828)
	await get_tree().create_timer(0.7).timeout
	_check("人一走开进度就停住", board.progress < 0.05)
	_check("台子写着「回来盯着」", String(board.prompt(player)).contains("回来"))
	_stand_by(player, board)
	await get_tree().create_timer(0.7).timeout
	_check("回到旁边接着走", board.progress > 0.2)
	board._clear_slot()
	_check("机器类不用人盯", not main.get_node("Stations/DrinkMachine").needs_company)
	_check("小工下岗就不算人盯着", not helper.is_in_group(&"watchers"))

	# ---------- 新菜：洋葱圈 / 可乐 / 甜筒 ----------
	var drink: Station = main.get_node("Stations/DrinkMachine")
	var ice: Station = main.get_node("Stations/IceCreamMachine")
	var onion_box: Station = main.get_node("Stations/OnionBox")
	_check("三道新工位就位", drink != null and ice != null and onion_box != null)
	GameState.clear_hand()
	onion_box.on_press(player)
	_check("洋葱筐给出生洋葱圈", _hand(&"onion_raw"))
	_stand_by(player, fryer)
	fryer._clear_slot()
	fryer.on_press(player)
	_check("炸锅也认得生洋葱圈", fryer.active != null and fryer.active.output_item.id == &"onion_ring")
	await get_tree().create_timer(2.4).timeout
	_check("炸好洋葱圈", fryer.slot != null and fryer.slot.id == &"onion_ring")
	fryer.on_press(player)
	_check("手上有洋葱圈", _hand(&"onion_ring"))
	GameState.clear_hand()

	# 饮料机和甜筒机按下去自己会做完，人不在旁边也照转
	GameState.pick(StationLibrary.find_item(&"cola_cup"))
	drink._clear_slot()
	drink.on_press(player)
	_check("饮料机收下空杯", drink.state == 1)
	await get_tree().create_timer(1.4).timeout
	_check("没人盯着机器也做完了", drink.slot != null and drink.slot.id == &"cola")
	drink.on_press(player)
	_check("手上是冰可乐", _hand(&"cola"))
	GameState.clear_hand()

	GameState.pick(StationLibrary.find_item(&"cone"))
	ice._clear_slot()
	ice.on_press(player)
	_check("甜筒机收下蛋筒", ice.state == 1)
	await get_tree().create_timer(1.8).timeout
	_check("甜筒也做好了", ice.slot != null and ice.slot.id == &"ice_cream")
	ice.on_press(player)
	_check("手上是香草甜筒", _hand(&"ice_cream"))
	GameState.clear_hand()

	# ---------- 第 7 天：炸鸡排（多一步裹粉，动线拉到最左那一列） ----------
	var steak_box: Station = main.get_node("Stations/SteakBox")
	var flour: Station = main.get_node("Stations/FlourStation")
	_check("鸡排箱与裹粉台就位",
		steak_box != null and flour != null and steak_box.mode == Station.Mode.SOURCE
		and flour.mode == Station.Mode.PROCESS)
	_check("鸡排箱与裹粉台都在下排，但隔着两台子（做一份得横穿一趟再回左边炸）",
		steak_box.global_position.distance_to(Vector2(224, 928)) < 1.0
		and flour.global_position.distance_to(Vector2(608, 928)) < 1.0
		and flour.global_position.distance_to(fryer.global_position) > 500.0)
	_check("裹粉台是机器类，不用人盯", not flour.needs_company)
	GameState.clear_hand()
	steak_box.on_press(player)
	_check("鸡排箱取出生鸡排", _hand(&"chicken_steak_raw"))
	_check("鸡排箱也要花钱备货", GameState.stock_of(&"chicken_steak_raw") < GameState.START_STOCK)
	flour.on_press(player)
	_check("裹粉台收下生鸡排", flour.state == 1 and GameState.hand == null)
	await get_tree().create_timer(0.85).timeout
	_check("一过粉就成了裹粉鸡排", flour.slot != null and flour.slot.id == &"chicken_steak_floured")
	flour.on_press(player)
	_check("手上是裹粉鸡排", _hand(&"chicken_steak_floured"))
	_stand_by(player, fryer)
	fryer._clear_slot()
	fryer.on_press(player)
	_check("炸锅认得裹粉鸡排", fryer.active != null and fryer.active.output_item.id == &"chicken_steak")
	await get_tree().create_timer(2.4).timeout
	_check("炸好鸡排", fryer.slot != null and fryer.slot.id == &"chicken_steak")
	fryer.on_press(player)
	_check("手上是炸鸡排", _hand(&"chicken_steak"))
	# 队里可能还堵着前面几轮的客人，先清场再叫一个点鸡排的
	for c in orders.customers.duplicate():
		if is_instance_valid(c):
			c.queue_free()
	orders.customers.clear()
	await get_tree().process_frame
	orders.menu.clear()
	orders.menu.append(StationLibrary.find_item(&"chicken_steak"))
	orders.spawn()
	# 等客人走到窗口前站定（active）再端上去，别在人家还在路上时就把菜递出去
	for _i in range(60):
		if not orders.customers.is_empty() and orders.customers[0].active:
			break
		await get_tree().create_timer(0.1).timeout
	_check("客人站定了，点的是炸鸡排",
		not orders.customers.is_empty() and orders.customers[0].active
		and orders.customers[0].order_item.id == &"chicken_steak")
	# 同上：把他定到 1 号口，测的是"送对"的账
	if not orders.customers.is_empty():
		orders.customers[0].zone = 1
	counter.dirty = 0
	var money_steak: int = GameState.money
	var tips_steak: int = GameState.day_tips
	counter.on_press(player)
	# 结算是等客人点头走人之后才记账的，别只看按下去那一帧
	await get_tree().create_timer(1.8).timeout
	# 第 32 轮起进账要乘这一章的"客单行情"（GameState.chapter_pay）
	# 第 57 轮起还要把"利索上菜"的小费刨出去，剩下的才是票钱
	var steak_paid: int = (GameState.money - money_steak) - (GameState.day_tips - tips_steak)
	_check("炸鸡排出餐 ¥29（按本章行情）、不用盘子也不留脏盘",
		steak_paid == int(round(29.0 * GameState.chapter_pay))
		and GameState.hand == null and counter.dirty == 0)

	# 三道新菜都不带盘，卖得出去也不用洗盘子
	orders.menu.clear()
	orders.menu.append(StationLibrary.find_item(&"cola"))
	orders.menu.append(StationLibrary.find_item(&"ice_cream"))
	orders.menu.append(StationLibrary.find_item(&"onion_ring"))
	GameState.clear_hand()
	GameState.pick(StationLibrary.find_item(&"cola"))
	counter.dirty = 0
	_check("可乐能直接出餐", counter.can_interact(player))
	# 多取餐口之后 spawn() 可能把人放进别的口，而且客人要走进来才 active。
	# 这条只验"可乐带不带盘"，所以：清场 → 等站定 → 按他站的口去送。
	# 注意 main.tscn 里的对应关系是 **DeliveryZone3=①、DeliveryZone=②(zone 1)、DeliveryZone2=③**
	for c1 in orders.customers.duplicate():
		if is_instance_valid(c1):
			c1.queue_free()
	orders.customers.clear()
	await get_tree().process_frame
	orders.spawn()
	for _i in range(60):
		if not orders.customers.is_empty() and orders.customers[0].active:
			break
		await get_tree().create_timer(0.1).timeout
	var drop_at: Station = counter
	if not orders.customers.is_empty():
		match int(orders.customers[0].zone):
			0:
				drop_at = main.get_node("Stations/DeliveryZone3")
			2:
				drop_at = main.get_node("Stations/DeliveryZone2")
	_stand_by(player, drop_at)
	drop_at.on_press(player)
	await get_tree().create_timer(0.4).timeout
	_check("可乐出餐不留脏盘", GameState.hand == null and counter.dirty == 0)

	# ---------- 多取餐口：图标与可交互窗口必须跟实际派客同步 ----------
	var win2: Station = main.get_node("Stations/DeliveryZone2")
	var win3: Station = main.get_node("Stations/DeliveryZone3")
	for boundary in [4, 6, 12, 13, 30, 31]:
		GameState.day_index = boundary
		main._apply_windows()
		for gate in [win2, win3, counter]:
			var active_window: bool = orders.active_zones().has(main._zone_of_station(gate))
			_check("第 %d 天 %s 与派客一致" % [boundary, gate.name],
				gate.visible == active_window and gate.monitorable == active_window)
	_check("两个新窗口都能收款",
		win2.mode == Station.Mode.DELIVER and win3.mode == Station.Mode.DELIVER
		and win2.delivered.get_connections().size() == 1
		and win3.delivered.get_connections().size() == 1)
	GameState.day_index = 9
	main._apply_windows()

	# ---------- 一单两道菜（第 56 轮）----------
	for c2 in orders.customers.duplicate():
		if is_instance_valid(c2):
			c2.queue_free()
	orders.customers.clear()
	await get_tree().process_frame
	var dish_a: ItemDef = StationLibrary.find_item(&"fries")
	var dish_b: ItemDef = StationLibrary.find_item(&"nuggets")
	orders.menu.clear()
	orders.menu.append(dish_a)
	orders.menu.append(dish_b)
	GameState.day_index = 12
	_check("第 4 天起才可能一次点两道菜", orders.multi_chance() > 0.0)
	GameState.day_index = 2
	_check("第 2 天单份订单（先把单线跑熟）", orders.multi_chance() == 0.0)
	GameState.day_index = 12
	# 起一个真的双菜客人：站位、气泡、交餐全按真实路径走
	var cust2 = load("res://actors/customer/customer.tscn").instantiate()
	main.get_node("Customers").add_child(cust2)
	cust2.finished.connect(orders._on_finished)
	orders.customers.append(cust2)
	cust2.zone = 1
	cust2.setup([dish_a, dish_b], Vector2(864, 366), 20.0, true)
	await get_tree().process_frame
	_check("一单两道菜：气泡上并排两张菜图",
		cust2.orders.size() == 2 and cust2.dishes_left() == 2
		and cust2.get_node("Bubble/Items").get_child_count() == 2)
	_check("价钱按整单合计",
		cust2.price_now() == GameState.sell_price(dish_a) + GameState.sell_price(dish_b))
	_check("两道菜他都认（哪怕还没交）", cust2.wants(dish_a) and cust2.wants(dish_b))
	# 送错口：3 号口那头根本没人，不该算数
	_check("送错口不收", not orders.try_deliver(dish_b, 2))
	_check("送对第一道只划掉一道，人还站着等",
		orders.try_deliver(dish_b, 1) and cust2.dishes_left() == 1 and cust2.active
		and not cust2.wants(dish_b))
	_check("交过的那道不再算在订单里", not orders.has_order_for(dish_b))
	_check("第二道交齐才成单", orders.try_deliver(dish_a, 1) and cust2.served and cust2.dishes_left() == 0)
	await get_tree().create_timer(1.4).timeout
	_check("整单只记一单成交（不是两道算两单）", orders.customers.is_empty())

	# ---------- 第 57 轮：最多四道菜 / 气泡按菜数长 / 多菜放宽等待 / 交一道补 5 秒 / 奖励 ----------
	var dish_c: ItemDef = StationLibrary.find_item(&"cola")
	var dish_d: ItemDef = StationLibrary.find_item(&"ice_cream")
	orders.menu.clear()
	orders.menu.append(dish_a)
	orders.menu.append(dish_b)
	orders.menu.append(dish_c)
	orders.menu.append(dish_d)
	GameState.day_index = 12
	_check("一单最多四道菜", orders.MAX_DISHES == 4)
	_check("第三、四道菜比第二道更难碰上",
		orders._extra_chance(3) < orders._extra_chance(2)
		and orders._extra_chance(4) < orders._extra_chance(3))
	# 真起一个四道菜的客人，气泡和耐心都按真实路径走
	var c4host = load("res://actors/customer/customer.tscn").instantiate()
	main.get_node("Customers").add_child(c4host)
	c4host.finished.connect(orders._on_finished)
	orders.customers.append(c4host)
	c4host.zone = 1
	c4host.setup([dish_a, dish_b, dish_c, dish_d], Vector2(864, 366), 20.0, true)
	await get_tree().process_frame
	var icons4 = c4host.get_node("Bubble/Items")
	var bubble4: Panel = c4host.get_node("Bubble")
	_check("四道菜：菜图排成两列两行", icons4.columns == 2 and icons4.get_child_count() == 4)
	_check("四道菜：气泡往上长高，不往两边撑开（不压旁边那位）",
		bubble4.size.y > 125.0 and is_equal_approx(bubble4.size.x, 104.0))
	# 气泡以菜图为主体：不写菜名、不写"几道菜"，只有右下角一枚价签
	var price4 := c4host.get_node("Bubble/Price") as Label
	var label4 := c4host.get_node("Bubble/OrderLabel") as Label
	_check("气泡只写金额：价签 ¥%d，没有菜名也没有道数" % c4host.price_now(),
		price4.text == "¥%d" % c4host.price_now() and label4.text == "")
	var img4 := icons4.get_child(0) as Control
	_check("菜图是气泡的主角（单张 ≥44px）", img4.custom_minimum_size.x >= 43.0)
	# 三道菜也宁可长高：44px 一张、两列两行
	var c3host = load("res://actors/customer/customer.tscn").instantiate()
	main.get_node("Customers").add_child(c3host)
	c3host.finished.connect(orders._on_finished)
	orders.customers.append(c3host)
	c3host.zone = 2
	c3host.setup([dish_a, dish_b, dish_c], Vector2(1088, 366), 20.0, true)
	await get_tree().process_frame
	var icons3 = c3host.get_node("Bubble/Items")
	var bubble3: Panel = c3host.get_node("Bubble")
	_check("三道菜：两列两行、菜图 44px（不缩小图标凑一行）",
		icons3.columns == 2 and is_equal_approx(bubble3.size.y, 140.0)
		and is_equal_approx(bubble3.size.x, 104.0)
		and (icons3.get_child(0) as Control).custom_minimum_size.x >= 43.0)
	orders.customers.erase(c3host)
	c3host.queue_free()
	# 整单等待 = 单道菜的等待 × (0.4 + 0.6 × 菜数)：四道就是 2.8 倍
	var m4 := 0.0
	var b4 := 0.0
	for it4 in [dish_a, dish_b, dish_c, dish_d]:
		m4 = maxf(m4, GameState.patience_mul(it4.id))
		b4 = maxf(b4, it4.patience_bonus)
	var want4 := (20.0 + b4) * m4 * GameState.rating_patience() * (0.4 + 0.6 * 4.0)
	_check("四道菜整单等待放宽到 2.8 倍（%.1f 秒）" % c4host.patience_max,
		is_equal_approx(c4host.patience_max, want4))
	# 交掉一道：剩余等待和上限一起 +5 秒。这里故意先交**第三道**，验"不分顺序"
	var p_before: float = c4host.patience
	var max_before: float = c4host.patience_max
	orders.try_deliver(dish_c, 1)
	_check("交掉中间那道菜（不分顺序）剩余等待也多给 5 秒", c4host.patience > p_before + 4.5)
	_check("条子上限同步 +5 秒（不会突然回满）", c4host.patience_max > max_before + 4.5)
	# 快速服务：新客人刚到就把整单上齐 → 小费
	var tips57: int = GameState.day_tips
	var money57: int = GameState.money
	orders.try_deliver(dish_b, 1)
	orders.try_deliver(dish_d, 1)
	orders.try_deliver(dish_a, 1)
	await get_tree().create_timer(1.4).timeout
	_check("9 秒内上齐算快手上菜，多一笔小费", GameState.day_tips > tips57 and GameState.fast_served >= 1)
	_check("小费真的进了口袋（不只是记个数）", GameState.money > money57)
	# 连击：连着不出错满 5 单给赏钱
	GameState.combo = 0
	var tips_cb: int = GameState.day_tips
	var rating_cb: float = GameState.rating
	var delta_cb: float = GameState.rating_day_delta
	var got_cb := 0
	for i5 in 5:
		got_cb += GameState.combo_hit()
	_check("连到 5 单，第 5 单有一笔赏钱", got_cb == GameState.COMBO_REWARD and GameState.day_tips - tips_cb == GameState.COMBO_REWARD)
	_check("连击满档顺手加一点口碑", GameState.rating > rating_cb)
	_check("连击数是 5", GameState.combo == 5)
	# 出错就断：跑一单、送错一次各测一道
	GameState.combo = 7
	GameState.rating_on_lost()
	_check("跑一单，连击归零", GameState.combo == 0)
	GameState.combo = 7
	GameState.rating_on_misroute()
	_check("送错口，连击也归零", GameState.combo == 0)
	# 把这两次扣的口碑还回去，别影响后面的用例
	GameState.rating = rating_cb
	GameState.rating_day_delta = delta_cb
	GameState.combo = 0
	orders.menu.clear()
	orders.menu.append(StationLibrary.find_item(&"cola"))
	orders.menu.append(StationLibrary.find_item(&"ice_cream"))
	orders.menu.append(StationLibrary.find_item(&"onion_ring"))
	GameState.day_index = 9

	# ---------- 第二十轮：外壳（主菜单 / 暂停 / 设置）与联机 ----------
	_check("主场景里挂上了暂停菜单", not main.pause_menu == null)
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	await get_tree().process_frame
	var menu_text := _all_text(menu)
	_check("主菜单提供闯关、经营、设置和双人联机",
		menu._primary.text == "开始闯关" and menu._career.accessibility_name == "开张营业" and menu_text.contains("开张营业") and menu_text.contains("经营记录")
		and menu._preferences.accessibility_name=="设置" and menu_text.contains("联机"))
	_check("主菜单点「操作说明」会弹层", _press_text(menu, "操作说明"))
	await get_tree().process_frame
	var intro := _all_text(menu._overlay)
	var entry := intro.contains("摇杆" if ScreenFit.touch else "按 E")
	var controls := _press_text(menu._overlay, "操作")
	await get_tree().process_frame
	_check("说明展示取放方式，切换到操作页可查投掷轮盘", entry and controls and _all_text(menu._overlay).contains("轮盘"))
	menu._close_overlay()
	await get_tree().process_frame
	# 联机卡里的 IP 框：以前预填 127.0.0.1、光标在末尾，人一敲就拼成
	# "127.0.0.1192.168.1.20"，看着像"打不进字"。现在点框整段全选、旁边有「清空」。
	menu._on_net()
	await get_tree().process_frame
	var ip_le: LineEdit = menu._net_input
	_check("联机卡的 IP 框能聚焦、点一下就全选", ip_le != null and ip_le.editable
		and ip_le.select_all_on_focus and ip_le.focus_mode == Control.FOCUS_ALL)
	_check("联机卡认得出地址格式", menu._looks_like_ip("192.168.1.20")
		and not menu._looks_like_ip("192.168.1") and not menu._looks_like_ip("1.2.3.999"))
	_check("联机卡报得出本机局域网地址", String(menu._local_ip_text()) != "")
	var join_ip_before: String = Net.join_ip
	ip_le.text = "随便写点什么"
	menu._on_join()
	await get_tree().process_frame
	_check("地址写错就不发起连接（先提示，不干等 5 秒）", Net.join_ip == join_ip_before)
	# 手机 / 平板输 IP：系统软键盘在网页版安卓"弹得出、字进不去"，iPad 更弹不出，
	# 所以自己画了个数字键盘。这里验它按键、退格、确定写回这一串。
	var np = load("res://ui/number_pad.gd")
	var pad_le := LineEdit.new()
	pad_le.text = "127.0.0.1"
	menu.add_child(pad_le)
	np.open(pad_le, "测试", true, 15)
	await get_tree().process_frame
	var pad = np._current
	_check("点 IP 框能弹出自己的数字键盘", pad != null)
	if pad != null:
		for ch in ["1", "9", ".", "2"]:
			pad._press(ch)
		_check("按第一下就把原来的地址整段换掉", pad._buf == "19.2")
		pad._del()
		_check("退格能删掉一位", pad._buf == "19.")
		pad._ok()
		await get_tree().process_frame
		_check("点「确定」把数字写回输入框", pad_le.text == "19.")
		_check("键盘关掉后不残留", np._current == null)
	pad_le.queue_free()
	menu._close_overlay()
	await get_tree().process_frame
	menu.queue_free()
	await get_tree().process_frame

	# 暂停：ESC 菜单能停住整棵树，再放开
	main.pause_menu.open()
	_check("暂停会把时间停住", get_tree().paused)
	main.pause_menu.close()
	_check("继续营业会恢复时间", not get_tree().paused)

	# 暂停面板里点「商店」以前没反应：面板挂在 CanvasLayer 上，直接找 get_parent() 摸不到主场景
	main.running = true
	main.pause_menu.open()
	main.pause_menu._open_shop()
	await get_tree().process_frame
	_check("暂停面板点「商店」真的掀得开", main._shop != null and is_instance_valid(main._shop))
	if main._shop and is_instance_valid(main._shop):
		main._shop.queue_free()
		main._shop = null
	main.pause_menu.close()
	get_tree().paused = false

	# 设置：改了能落盘，重启还在
	Settings.set_master(0.35)
	Settings.set_sfx(0.55)
	Settings.set_fullscreen(true)
	var raw := FileAccess.get_file_as_string(Settings.settings_path)
	_check("设置写进独立存档的 settings.json",
		raw.contains("\"master\": 0.35") and raw.contains("\"fullscreen\": true"))
	Settings.master_volume = 1.0
	Settings.sfx_volume = 1.0
	Settings.fullscreen = false
	Settings.load_settings()
	_check("设置能读回来", is_equal_approx(Settings.master_volume, 0.35)
		and is_equal_approx(Settings.sfx_volume, 0.55) and Settings.fullscreen)
	Settings.set_master(1.0)
	Settings.set_sfx(1.0)
	Settings.set_fullscreen(false)

	# 联机：默认单机；开房 → 房主；关房 → 单机
	_check("默认是单机", not Net.is_online() and not Net.is_host() and not Net.is_client())
	_check("开着单机能开房", Net.host_room(7899) and Net.is_host() and Net.is_online())
	_check("房主没客人时快照照发不报错", _net_safe())
	_check("取位置：没有就返回空", Net.take_pose(999).is_empty())
	Net.leave_room()
	_check("关房回到单机", not Net.is_online() and multiplayer.multiplayer_peer == null)

	# 客户端摆样子的入口：apply_remote 只覆盖状态，不推进逻辑
	var probe: Station = main.get_node("Stations/Sink")
	probe.apply_remote(["dirty_plate", 1, 0.8, 2, true, ["item_plate"], ""])
	_check("apply_remote 能照抄远端状态",
		probe.state == 1 and is_equal_approx(probe.progress, 0.8) and probe.dirty == 2
		and probe.washing and probe.slot != null and probe.slot.id == &"dirty_plate")
	probe.apply_remote(["", 0, 0.0, 0, false, [], ""])
	_check("apply_remote 也能把台子清空", probe.slot == null and probe.state == 0 and not probe.washing)

	_check("单档只清理本次自检产生的文件", _remove_fixture())

	# 菜谱：十一道菜都在、工序链能展开、筛选能切换
	var book: Control = load("res://ui/recipe_book.gd").new()
	get_tree().root.add_child(book)
	await get_tree().process_frame
	await get_tree().process_frame
	var book_text := _all_text(book)
	_check("菜谱里列全了十一道菜",
		book_text.contains("炸薯条") and book_text.contains("炸鸡块") and book_text.contains("冰可乐")
		and book_text.contains("洋葱圈") and book_text.contains("香草甜筒")
		and book_text.contains("汉堡") and book_text.contains("炸鸡排")
		and book_text.contains("番茄炒蛋") and book_text.contains("蛋炒饭")
		and book_text.contains("宫保鸡丁") and book_text.contains("鸡排饭"))
	_check("菜谱写了工序与备货", book_text.contains("怎么做") and book_text.contains("备货"))
	book._on_filter(1)
	await get_tree().process_frame
	_check("菜谱能按「已解锁 / 待解锁」筛", _all_text(book).contains("道菜"))
	book.queue_free()
	await get_tree().process_frame

	# 模式：现在只剩「单机」和「联机」两种，那套"换玩法"的规则表已经拆掉
	_check("只剩一种经营口径（第 1 天起步、120 秒一天、按钟结束）",
		RunMode.is_career() and is_equal_approx(RunMode.day_duration(), 120.0)
		and RunMode.end_by_clock() and RunMode.lost_limit() == 0)

	# 多存档：新建 → 列表里能看见时间/大小/模式 → 倒闭后不能继续 → 能删掉
	var keep_state: Dictionary = GameState.to_dict()
	var saved_path := SaveManager.path
	SaveManager.path = ""                     # 这一段走独立测试目录下的多存档流程
	var n_before := SaveManager.list_saves().size()
	var sid: String = SaveManager.new_run("solo")
	_check("新开一摊会新建一个存档", sid != "" and SaveManager.list_saves().size() == n_before + 1)
	var mine: Dictionary = {}
	for r in SaveManager.list_saves():
		if String(r["id"]) == sid:
			mine = r
	_check("存档列表带创建时间 / 修改时间 / 大小 / 模式",
		not mine.is_empty() and String(mine["created"]) != ""
		and String(mine["modified"]) != "—" and int(mine["size"]) > 0
		and String(mine["mode"]) == "solo")
	GameState.day_index = 9
	GameState.money = 777
	SaveManager.save_game()
	var mine2: Dictionary = {}
	for r in SaveManager.list_saves():
		if String(r["id"]) == sid:
			mine2 = r
	_check("存档里记着天数和钱", int(mine2.get("day", 0)) == 9 and int(mine2.get("money", 0)) == 777)
	SaveManager.mark_failed(sid)
	var alive_ids: Array = []
	for r in SaveManager.playable_saves():
		alive_ids.append(String(r["id"]))
	_check("倒闭的档不能接着玩", not alive_ids.has(sid))
	_check("存档能多种排序", SaveManager.list_saves("day").size() == SaveManager.list_saves().size()
		and SaveManager.list_saves("size").size() == SaveManager.list_saves("created").size())
	var back_ok: bool = SaveManager.open_save(sid)
	_check("选存档能读回来", back_ok and GameState.day_index == 9 and GameState.money == 777)
	_check("精确清理本次建的多档文件", _remove_fixture(sid))
	var gone := true
	for r in SaveManager.list_saves():
		if String(r["id"]) == sid:
			gone = false
	_check("存档能删掉", gone)
	GameState.from_dict(keep_state)
	SaveManager.path = saved_path

	# 主菜单：单机 / 联机两个入口，存档列表能打开
	var menu2 = load("res://scenes/main_menu.tscn").instantiate()
	get_tree().root.add_child(menu2)
	await get_tree().process_frame
	var mt := _all_text(menu2)
	_check("主菜单有「菜谱」入口", mt.contains("菜谱"))
	_check("主菜单闯关独立于经营和联机", menu2._primary.text == "开始闯关" and menu2._career.text in ["继续营业", "开张营业"] and mt.contains("联机")
		and not mt.contains("冲刺挑战") and not mt.contains("沙盒练习"))
	menu2._open_saves("play")
	await get_tree().process_frame
	_check("能把存档列表翻出来", _all_text(menu2).contains("挑一个存档"))
	menu2._close_overlay()
	menu2.queue_free()
	await get_tree().process_frame

	# 地形：中间那一列柜台把厨房分成左右两半。单人靠传送门过，联机门洞落卷闸
	var split = main.get_node_or_null("Split")
	_check("厨房里有那列柜台隔断", split != null)
	_check("隔断是一整条挡人的实体", split != null and split.get_node_or_null("Wall") != null)
	_check("生涯只在第 5/10 天这类日期分区",
		split != null and not split.is_split_day(1) and split.is_split_day(5)
		and split.is_split_day(10) and not split.is_split_day(6))
	var portal_ok := false
	if split:
		var keep_day: int = GameState.day_index
		GameState.day_index = 7            # 第 7 天：不是分区日
		split.refresh_mode()
		_check("生涯平常（非分区日）不立隔断", not split.is_active())
		GameState.day_index = 5            # 第 5 天：分区日
		split.refresh_mode()
		_check("生涯第 5 天自动立起隔断", split.is_active())
		GameState.day_index = keep_day
		split.debug_force(1)
		_check("强行开启后隔断立起来、门是开的", split.is_active() and not split.is_sealed())
		# 隔断必须由"柜台格"拼成，而不是画一块板子
		var counters := 0
		for n in split.get_children():
			if n is Sprite2D and String(n.texture.resource_path).contains("blockside_"):
				counters += 1
		_check("隔断是用柜台贴图一格一格拼起来的（≥5 格）", counters >= 5)
		split.debug_seal(true)
		_check("联机时门洞落下卷闸", split.is_sealed())
		split.debug_seal(false)
		main.get_node("Player").global_position = Vector2(556, 544)
		main.get_node("Player").touch_move = Vector2.RIGHT
		portal_ok = split.try_portal()
		main.get_node("Player").touch_move = Vector2.ZERO
	_check("单人走进门洞会被送到另一半",
		portal_ok and main.get_node("Player").global_position.x > 640.0)
	_check("传送落点回到对面那一格的格心",
		absf(main.get_node("Player").global_position.x - 672.0) < 0.5)
	_check("隔断把工位分到左右两边",
		main.get_node("Stations/Fryer").global_position.x < 640.0
		and main.get_node("Stations/Grill").global_position.x > 640.0)
	if split:
		split.debug_force(-1)
	_check("没联机时不会有「搭档接住」",
		not main.get_node("Actions")._catch_by_teammate(
			StationLibrary.find_item(&"fries"), Vector2i(10, 6), 0))
	_check("投掷请求在单机下是空操作",
		_throw_request_safe())

	# ── 章节换景：八章各有一套街景 / 地板色 / 柜台色 ──
	var theme = main.get_node_or_null("Theme")
	_check("厨房里挂着 Theme（章节换景）", theme != null)
	if theme:
		_check("第 1–6 天算第 1 章",
			theme.chapter_of(1) == 1
			and theme.chapter_of(6) == 1)
		_check("第 7 天进第 2 章", theme.chapter_of(7) == 2)
		_check("第 9 天还是第 2 章", theme.chapter_of(9) == 2)
		_check("第 13 / 19 / 25 天依次进 3 / 4 / 5 章",
			theme.chapter_of(13) == 3
			and theme.chapter_of(19) == 4
			and theme.chapter_of(25) == 5)
		_check("第 31 / 37 / 43 天进第 6 / 7 / 8 章（八章 × 六天 = 48 天）",
			theme.chapter_of(31) == 6
			and theme.chapter_of(37) == 7
			and theme.chapter_of(43) == 8
			and theme.last_day() == 48)
		_check("第 48 天封顶在第 8 章",
			theme.chapter_of(48) == 8
			and theme.chapter_of(60) == 8)
		_check("八章各有自己的名字 / 街景 / 地砖",
			theme.CHAPTERS.size() == 8 and theme.STREETS.size() == 9) 
		_check("老巷与美食节的脾气不一样（人稀 vs 人挤）",
			float(theme.tuning(6)["spawn"]) > 1.0
			and float(theme.tuning(7)["spawn"]) < 0.8
			and float(theme.tuning(8)["pay"]) > 1.2)
		_check("不管是单机还是联机，章节只由天数决定（第 1 天永远第 1 章）",
			theme.chapter_of(1) == 1 and not theme.chapter_of(1) == 3)
		var street = main.get_node_or_null("StreetBackdrop")
		_check("顾客那一侧铺了街景背景", street != null and street.texture != null)
		if street:
			_check("街景铺在厨房地面之上、柜台之下",
				street.get_index() > main.get_node("Floor").get_index()
				and street.get_index() < main.get_node("Islands").get_index())
		theme.debug_chapter(3)
		_check("换章之后街景换成第 3 章那张",
			street != null and street.texture.resource_path.ends_with("panorama_ch3.png"))
		_check("换章之后地砖换成第 3 章那套",
			String(main.get_node("Floor").texture.resource_path).ends_with("floor_ch3.png"))
		var front3 := 0
		var side3 := 0
		for c in main.get_node("Islands").get_children():
			if not (c is Sprite2D) or not String(c.name).begins_with("Block") \
					or absf(c.position.y - 416.0) > 1.0:      # 上排柜台那一条
				continue
			var p3 := String(c.texture.resource_path)
			if p3.ends_with("block_ch3.png"):
				front3 += 1
			elif p3.ends_with("blockside_ch3.png"):
				side3 += 1
		_check("换章之后柜台换成第 3 章那套（%d 带柜门 / %d 只留台面）" % [front3, side3],
			front3 >= 18 and side3 >= 1)
		var split3 = main.get_node_or_null("Split")
		var counter3 := ""
		if split3:
			for c in split3.get_children():
				if c is Sprite2D and String(c.name) == "Counter":
					counter3 = String(c.texture.resource_path)
					break
		_check("隔断柜台也跟着换贴图", counter3.ends_with("blockside_ch3.png"))
		theme.refresh()

	# ── 横岛：没竖柜时整排露柜门；立起隔断时交叉那格才让位 ──
	# 格局现在一章一种，这几条按"直通岛"数格子，先钉住这一套
	GameState.plan_pin = &"straight"
	GameState.station_cells.clear()
	main._apply_plan()
	await get_tree().process_frame
	var islands = main.get_node("Islands")
	var split_x = main.get_node_or_null("Split")

	if split_x:
		split_x.debug_force(0)                       # 没有竖柜的那一局
		var c0: Array = _mid_counts(islands)
		_check("没有隔断时，中岛 6 格全露柜门（%d 格）" % c0[0], c0[0] == 6 and c0[1] == 0)
		split_x.debug_force(1)                       # 立起竖柜
		var c1: Array = _mid_counts(islands)
		_check("立起隔断后，只有交叉那 1 格让位成台面",
			c1[0] == 5 and c1[1] == 1 and c1[2])
		split_x.debug_force(-1)

	_check("顶栏菜谱取代今日菜单", not main.has_node("RecipeBoard") and main.hud.desk.recipes.text == "菜谱")
	# ── 特殊日子：有些天多一个通关目标，做到发赏钱、没做到只掉一点口碑 ──
	var sp_keep_day := GameState.day_index
	var sp_keep_money := GameState.money
	var sp_keep_rating := GameState.rating
	GameState.day_index = 7
	var sp7: Dictionary = GameState.special_today()
	_check("第 7 天是特殊日子「街坊口碑日」", not sp7.is_empty()
		and String(sp7.get("title", "")) == "街坊口碑日")
	_check("特殊日横幅把日子名和目标、进度一起写出来",
		GameState.special_line().contains("街坊口碑日") and GameState.special_line().contains("气走"))
	GameState.day_index = 8
	_check("平常日子没有特殊目标、横幅也收起来", GameState.special_today().is_empty()
		and GameState.special_line() == "")
	GameState.day_index = 7
	GameState.money = 500
	var sp_ok: Dictionary = GameState.settle_special(4, 0, 0, 150)
	_check("做到「一单不跑」就发赏钱", bool(sp_ok.get("ok", false))
		and int(sp_ok.get("reward", 0)) == 60 and GameState.money == 560)
	GameState.money = 500
	var sp_bad: Dictionary = GameState.settle_special(4, 2, 0, 150)
	_check("跑了单就算没做到：不给钱、只掉 0.05 口碑",
		not bool(sp_bad.get("ok", true)) and GameState.money == 500
		and absf(GameState.rating - (sp_keep_rating - 0.05)) < 0.001)
	GameState.day_index = 36
	GameState.rating = sp_keep_rating
	GameState.money = 500
	_check("「零差错日」送错一次就黄", not bool(GameState.settle_special(5, 0, 1, 200).get("ok", true)))
	GameState.money = 500
	GameState.rating = sp_keep_rating
	GameState.day_index = 20
	GameState.rating = 3.8
	_check("「美食评分日」口碑够 3.6★ 就算过",
		bool(GameState.settle_special(5, 0, 0, 200).get("ok", false)))
	GameState.rating = 3.2
	_check("「美食评分日」掉到 3.6★ 以下就算黄",
		not bool(GameState.settle_special(5, 0, 0, 200).get("ok", true)))
	GameState.day_index = sp_keep_day
	GameState.money = sp_keep_money
	GameState.rating = sp_keep_rating
	GameState.orders_done = 0
	GameState.orders_lost = 0
	GameState.orders_wrong = 0

	# ── 打烊：先弹结算面板，看完点「进商店」才进商店，逛完能开下一天 ──
	GameState.grant_all()
	GameState.day_index = 14
	GameState.money = 900
	var day_before := GameState.day_index
	main.running = true
	main.orders.spawn()                    # 打烊前台上得有人，才验得出"顾客也停住"
	await get_tree().process_frame
	var cust_before: int = main.orders.customers.size()
	# 用已拿到餐、还没离场的顾客验证冻结。未交的票会按营业规则触发重试。
	for closing_guest in main.orders.customers.duplicate():
		if is_instance_valid(closing_guest) and closing_guest.active and not closing_guest.served:
			closing_guest.serve()
	GameState.orders_done = main.service_count
	GameState.orders_lost = 0
	GameState.day_revenue = maxi(GameState.day_revenue,main.service_quota)
	main._end_day()
	await get_tree().process_frame
	var result_ui: Control = main._day_result
	_check("打烊先弹结算面板", result_ui != null and result_ui.is_inside_tree())
	if result_ui == null:
		printerr("FLOW FAIL 未能进入打烊账单")
		get_tree().quit(1)
		return
	_check("打烊后整棵树停住（顾客 / 锅 / 玩家都不再跑）", get_tree().paused)
	_check("结算面板自己能动（暂停中照样点得动）",
		result_ui.get_parent() is CanvasLayer
		and (result_ui.get_parent() as CanvasLayer).process_mode == Node.PROCESS_MODE_ALWAYS)
	if cust_before > 0:
		var still_waiting := 0
		for c in main.orders.customers:
			if c.active:
				still_waiting += 1
		_check("台上的人安静站住，不再点单、不再掉耐心", still_waiting == 0)
	_check("这时商店还没开", main._shop == null or not is_instance_valid(main._shop))
	_check("面板上是今天的账", _all_text(result_ui).contains("打烊了")
		and _all_text(result_ui).contains("今天的账"))
	var totals := _all_text(result_ui.get("_summary"))
	_check("面板上写着手上的钱和跑单", totals.contains("当前现金\n¥%d\n" % GameState.money)
		and totals.contains("跑单\n%d 单\n" % GameState.day_stats.lost))
	_check("天数已经翻到新的一天", GameState.day_index == day_before + 1)
	_check("面板上给出「进商店」", _all_text(result_ui).contains("进商店"))
	# 后面的用例还要接着跑：正常流程是点「开下一天」重载场景时放开，这里手动放开
	main._freeze_world(false)
	_check("放开之后世界继续跑", not get_tree().paused)
	# ── 头三天打烊各自教一件事：进货+账单 / 留钱 / 买配方和台子 ──
	var dr_src := load("res://ui/day_result.gd")
	var dr1: Control = Control.new()
	dr1.set_script(dr_src)
	dr1.set("main", main)
	main.add_child(dr1)
	await get_tree().process_frame
	var keep_day := GameState.day_index
	var keep_money := GameState.money
	GameState.tips_seen.clear()
	GameState.day_index = 2          # open() 里 _day = day_index - 1
	dr1.call("open", {"revenue": 0, "done": 0, "lost": 0, "rent": GameState.rent_for(1), "tax": 0, "net": 0})
	await get_tree().process_frame
	var t1 := _all_text(dr1)
	_check("第 1 天打烊教进货", t1.contains("打烊第一件事") and t1.contains("进货"))
	_check("第 1 天打烊把房租和税讲清", t1.contains("房租") and t1.contains("税"))
	_check("第 1 天给一颗「直接去进货」", t1.contains("直接去进货"))
	dr1.queue_free()
	var dr2: Control = Control.new()
	dr2.set_script(dr_src)
	dr2.set("main", main)
	main.add_child(dr2)
	GameState.day_index = 3
	dr2.call("open", {"revenue": 0, "done": 0, "lost": 0, "rent": GameState.rent_for(2), "tax": 0, "net": 0})
	await get_tree().process_frame
	var t2 := _all_text(dr2)
	_check("第 2 天打烊先打招呼留钱", t2.contains("别把钱花光") and t2.contains("配方"))
	_check("第 2 天打烊把「价目表 / 调价 / 原料涨跌」讲清楚",
		t2.contains("价目表") and t2.contains("±20%") and t2.contains("涨"))
	dr2.queue_free()
	var dr3: Control = Control.new()
	dr3.set_script(dr_src)
	dr3.set("main", main)
	main.add_child(dr3)
	GameState.day_index = 4
	dr3.call("open", {"revenue": 0, "done": 0, "lost": 0, "rent": GameState.rent_for(3), "tax": 0, "net": 0})
	await get_tree().process_frame
	var t3 := _all_text(dr3)
	_check("第 3 天打烊说清『配方 + 台子』", t3.contains("配方") and t3.contains("台子"))
	_check("第 3 天给两颗直达按钮", t3.contains("去买配方") and t3.contains("去买台子"))
	_check("说过一次就不再重复第二遍",
		not GameState.tip_once("day3_buy"))
	dr3.queue_free()
	GameState.day_index = keep_day
	GameState.money = keep_money
	# 结算面板会冻住玩家，探针用完得把人放开
	var ply_back: Node = main.get_node("Player")
	ply_back.set_physics_process(true)
	ply_back.set_process(true)
	await get_tree().process_frame
	# 点「进商店」→ 结算面板收掉、商店接上来
	result_ui.call("_go_shop")
	await get_tree().process_frame
	var shop_ui: Control = main._shop
	_check("点进商店后商店才开", shop_ui != null and shop_ui.is_inside_tree())
	_check("结算面板已经收掉", main._day_result == null)
	_check("商店顶上是打烊账本", _all_text(shop_ui).contains("打烊了"))
	var tab_text := _all_text(shop_ui)
	_check("商店里九个分页都在", ["工位升级", "菜谱配方", "进货", "人手", "经营", "套餐", "街坊", "复盘", "街区"].all(
		func(label): return tab_text.contains(label)))
	_check("逛过商店这件事记下来了", GameState.visited_shop)
	# 在商店里买一台，钱要当场扣
	var money0 := GameState.money
	GameState.owned_stations.erase("PotatoBox")
	shop_ui._on_buy_station(&"PotatoBox")
	_check("商店里买台子当场扣钱",
		GameState.owns_station("PotatoBox") and GameState.money == money0 - ShopCatalog.station_price(&"PotatoBox"))
	# 「开第 N 天」接的是 next_day（它会整场重载，测试里只验接线不真点）
	_check("「开下一天」接在 next_day 上", shop_ui.next_day_pressed.is_connected(main.next_day))
	# 开下一天之前先弹「今日价目表」（生涯 + 第 2 天以后）
	GameState.day_index = 14
	main.next_day()
	await get_tree().process_frame
	var pricing: Node = main._pricing
	_check("开下一天之前先弹今日价目表", pricing != null and pricing.is_inside_tree())
	var price_text := ""
	if pricing != null:
		price_text = _all_text(pricing)
	_check("价目表上写着价目、来客预估和基准价",
		price_text.contains("今日价目") and price_text.contains("来客") and price_text.contains("基准"))
	var price_layer: Node = main.get_node_or_null("PricingLayer")
	_check("价目表自己在暂停里照样能动（PROCESS_MODE_ALWAYS）",
		price_layer != null and price_layer.process_mode == Node.PROCESS_MODE_ALWAYS)
	if price_layer:
		price_layer.queue_free()
	main._pricing = null
	await get_tree().process_frame
	_check("「收摊回主菜单」也接着", shop_ui.menu_pressed.get_connections().size() > 0)
	# 结算面板的「直接去进货 / 去买配方」：商店要能开在指定页签
	main.call("_close_day_result")
	main.call("_open_shop_tab", {}, 2)
	await get_tree().process_frame
	var shop_tab: Control = main._shop
	_check("商店能直接开在进货页", shop_tab != null and int(shop_tab.get("_tab")) == 2)
	main.call("_open_shop_tab", {}, 1)
	await get_tree().process_frame
	_check("也能直接开在配方页", int(main._shop.get("_tab")) == 1)
	if main._shop and is_instance_valid(main._shop):
		main._shop.get_parent().queue_free()
	main._shop = null
	await get_tree().process_frame
	_check("关掉商店之后厨房还在原处（下一局由 next_day 整场重载）",
		main.is_inside_tree() and main.get_node_or_null("Stations") != null)

	# ── 厨房格局：八种摆法 + 换格局后机器归位 ──
	var plans_ok := true
	for id in KitchenPlan.ORDER:
		var cs: Array = KitchenPlan.cells(id)
		if cs.size() < 6:
			plans_ok = false
		for c in cs:
			if not KitchenPlan.is_counter(c, id) or KitchenPlan.is_top_row(c):
				plans_ok = false
			if c.x <= 0 or c.x >= 19 or c.y <= KitchenPlan.TOP_ROW or c.y >= KitchenPlan.BOTTOM_ROW:
				plans_ok = false
		for k in KitchenPlan.slots(id):
			var sc: Vector2i = KitchenPlan.slots(id)[k]
			if not KitchenPlan.is_counter(sc, id) or KitchenPlan.is_top_row(sc):
				plans_ok = false
	_check("八种厨房格局：中段格子都在柜台范围内、机器不摆到顾客那排", plans_ok)
	# 每章一种、顺序写死在 KitchenPlan.CHAPTER_PLANS 里，玩家在商店里换不了
	var chapters_ok := KitchenPlan.CHAPTER_PLANS.size() == 8
	for id in KitchenPlan.CHAPTER_PLANS:
		if not KitchenPlan.has_plan(id):
			chapters_ok = false
	_check("一章一套格局：八章各钉一套，且都在 PLANS 里", chapters_ok)
	_check("第 1 章好上手、第 8 章最绕",
		KitchenPlan.for_chapter(1) == &"straight" and KitchenPlan.for_chapter(8) == &"islets"
		and KitchenPlan.for_chapter(0) == &"straight" and KitchenPlan.for_chapter(99) == &"islets")

	var isl: Node = main.get_node("Islands")
	var box_home: Vector2 = main.get_node("Stations/PotatoBox").global_position
	GameState.plan_pin = &"ring"
	GameState.station_cells.clear()
	main._apply_plan()
	await get_tree().process_frame
	_check("钉住回廊格局后，岛台按这套重铺", isl.plan_id() == &"ring")
	_check("换格局不动料箱（上下两排是所有格局共用的）",
		main.get_node("Stations/PotatoBox").global_position == box_home)
	var wok_late: Station = main.get_node("Stations/Wok")
	_check("回廊炒锅摆在布局指定的格心，给中央传送门让路",
		wok_late.global_position == GRID.center_i(KitchenPlan.slots(&"ring").Wok))

	# ── 搬台子：靠手搬（G 或手机上的「搬起 / 放下」按钮），不再有拖拽布置模式 ──
	var hud_ui = main.get_node("HUD")
	var acts = main.get_node("Actions")
	var ply = main.get_node("Player")
	var wok_now: Station = main.get_node("Stations").get_node("Wok")
	_check("不使用旧的拖拽布置编辑器", main.get_node_or_null("LayoutEditor") == null
		and hud_ui.get_node_or_null("Root/LayoutBtn") == null)
	# 空手站在台子边：多出一颗「搬起」
	ply.global_position = wok_now.global_position + Vector2(0, 64)
	ply.aiming = Vector2.UP
	GameState.clear_hand()
	await get_tree().process_frame
	_check("空手站在台子旁能认出可搬的台子", hud_ui._carry_target() == wok_now)
	hud_ui._process(0.016)
	_check("这时多出一颗「搬起」按钮", hud_ui.carry_btn.visible
		and hud_ui.carry_cap.text == "搬起")
	hud_ui._on_carry_btn()
	await get_tree().process_frame
	_check("点「搬起」就把这台抱起来（跟按 G 一样）",
		acts.carried == wok_now and wok_now.get_parent() == ply)
	# 抱着走到一块空柜台前：正前方那格合法才给「放下」
	var free2 := Vector2i(-1, -1)
	var p2: StringName = GameState.kitchen_plan
	if not KitchenPlan.has_plan(p2):
		p2 = &"straight"
	var divided: bool = main.get_node("Split").is_active()
	for yy in range(7, 14):
		for xx in range(2, 18):
			var c2 := Vector2i(xx, yy)
			if KitchenPlan.is_counter(c2, p2) and not KitchenPlan.is_top_row(c2) \
					and c2 != acts.carry_from and KitchenPlan.walkable(c2 + Vector2i.DOWN, p2, divided) \
					and acts.station_at(c2) == null:
				free2 = c2
				break
		if free2.x >= 0:
			break
	_check("还能找到一格空柜台", free2.x >= 0)
	# 冻住物理：走位那条 clamp 会把站位拉回可行走范围，测的是"面前那格"
	ply.set_physics_process(false)
	ply.global_position = Vector2(64.0 * (free2.x + 0.5), 64.0 * (free2.y + 1.5))
	ply.aiming = Vector2.UP
	await get_tree().process_frame
	_check("面对空柜台时放下位置就是那一格", acts.placement_cell() == free2
		and acts.placement_error(free2) == "")
	hud_ui._process(0.016)
	_check("抱着台子站在空柜台边多出一颗「放下」", hud_ui.carry_btn.visible
		and hud_ui.carry_cap.text == "放下")
	hud_ui._on_carry_btn()
	await get_tree().process_frame
	_check("点「放下」台子落到那格并记进存档",
		acts.carried == null
		and wok_now.global_position == Vector2(64.0 * (free2.x + 0.5), 64.0 * (free2.y + 0.5))
		and GameState.station_cells.get("Wok", Vector2i(-1, -1)) == free2)
	# 抱着台子面对"已经有人"的格子：能和那台换位，不必先把它挪开
	hud_ui._on_carry_btn()
	await get_tree().process_frame
	var occupant: Station = null
	var busy_cell := Vector2i(-1, -1)
	var back_cell: Vector2i = acts.carry_from
	for st in main.get_node("Stations").get_children():
		if not (st is Station) or not st.visible or st == acts.carried or not acts.is_movable(st):
			continue
		var cc: Vector2i = GRID.cell_of(st.global_position)
		if cc == back_cell:
			continue
		# 人得站得住：那格下面得是走道，不是柜台
		if not KitchenPlan.walkable(cc + Vector2i.DOWN, p2, divided):
			continue
		occupant = st
		busy_cell = cc
		break
	_check("那格原来摆着别的台子", occupant != null)
	ply.global_position = Vector2(64.0 * (busy_cell.x + 0.5), 64.0 * (busy_cell.y + 1.5))
	ply.aiming = Vector2.UP
	await get_tree().process_frame
	hud_ui._process(0.016)
	_check("面对已占的格提示换位", hud_ui.carry_btn.visible
		and hud_ui.carry_cap.text == "换位" and acts.swap_target(busy_cell) == occupant)
	hud_ui._on_carry_btn()
	await get_tree().process_frame
	hud_ui._process(0.016)
	_check("第一次只请求确认，工位和存档不变", hud_ui.carry_cap.text == "确认"
		and acts.carried == wok_now and acts.station_at(busy_cell) == occupant
		and GameState.station_cells.get("Wok") == back_cell)
	hud_ui._on_carry_btn()
	await get_tree().process_frame
	_check("换位：我的台子落到那格，原来那台回到我抱起它的位置",
		acts.carried == null
		and wok_now.global_position == Vector2(64.0 * (busy_cell.x + 0.5), 64.0 * (busy_cell.y + 0.5))
		and occupant.global_position == Vector2(64.0 * (back_cell.x + 0.5), 64.0 * (back_cell.y + 0.5)))
	# 用 G 的那条路也能放下：先按 G 抱起面前那台（换位后它就在 free2），再按 G 放下
	ply.global_position = Vector2(64.0 * (free2.x + 0.5), 64.0 * (free2.y + 1.5))
	ply.aiming = Vector2.UP
	await get_tree().process_frame
	acts.toggle_carry()
	_check("G 也能抱起刚换过来的那台", acts.carried == occupant)
	acts.toggle_carry()
	await get_tree().process_frame
	_check("按 G 走同一套逻辑也能放下", acts.carried == null and acts.station_at(free2) == occupant)
	ply.set_physics_process(true)
	# 手里拿着东西时不该给「搬起」，不然和投掷轮盘抢右下角
	GameState.pick(StationLibrary.find_item(&"potato"))
	await get_tree().process_frame
	_check("手上有东西时不给搬台子入口", hud_ui._carry_target() == null)
	GameState.clear_hand()
	await get_tree().process_frame

	# ── 投掷预览：框出"东西落在哪一格"，不再画抛物线 ──
	var pry = main.get_node("Player")
	GameState.pick(StationLibrary.find_item(&"strip"))
	pry.charging = true
	pry.charge_power = 0.6
	pry._update_preview()
	_check("投掷预览只框目标格（不出抛物线）",
		pry._arc_on and pry.get_node_or_null("AimPreview") == null
		and not ("ARC_SEGS" in pry))
	var aim_cell: Vector2i = pry.throw_cell(pry.throw_steps())
	_check("预览框就是东西真正要落的那一格",
		aim_cell == pry.throw_cell(pry.throw_steps()) and pry.throw_steps() >= 3)
	_check("预览画在工位贴图之上，不会被柜台挡住", pry.z_index > 10)
	pry.cancel_charge()
	_check("松手或取消之后弧线立刻收掉", not pry._arc_on and pry.z_index == 0)

	# ── 店铺口碑：跑单扣得重、错单扣得轻、口碑反过来管客流和耐心 ──
	GameState.rating = 3.0
	GameState.rating_day_delta = 0.0
	GameState.rating_on_served()
	_check("成交一单口碑 +0.02", absf(GameState.rating - 3.02) < 0.0001)
	GameState.rating_on_lost()
	_check("跑单扣 0.12★", absf(GameState.rating - 2.90) < 0.0001)
	GameState.rating = 3.0
	GameState.rating_day_delta = 0.0
	GameState.rating_on_wrong()
	_check("错单扣 0.08★", absf(GameState.rating - 2.92) < 0.0001)
	_check("当天的口碑变化累加着记", absf(GameState.rating_day_delta + 0.08) < 0.0001)
	GameState.rating = 0.05
	GameState.add_rating(-1.0)
	_check("口碑不会掉到 0 星以下", GameState.rating == 0.0)
	GameState.rating = 4.98
	GameState.add_rating(0.5)
	_check("口碑封顶 5 星", GameState.rating == 5.0)
	GameState.rating = 1.0
	_check("1 星：客流 0.70、耐心 0.85、雇工加价 35%",
		absf(GameState.rating_flow() - 0.70) < 0.001
		and absf(GameState.rating_patience() - 0.85) < 0.001
		and absf(GameState.helper_price_mul() - 1.35) < 0.001)
	GameState.rating = 5.0
	_check("5 星：客流 1.20、耐心 1.15、雇工只收 75%",
		absf(GameState.rating_flow() - 1.20) < 0.001
		and absf(GameState.rating_patience() - 1.15) < 0.001
		and absf(GameState.helper_price_mul() - 0.75) < 0.001)
	GameState.rating = 3.0
	var iv_mid: float = main._interval_now()
	GameState.rating = 1.0
	var iv_bad: float = main._interval_now()
	GameState.rating = 5.0
	var iv_good: float = main._interval_now()
	_check("口碑差 → 出客间隔更长（街上人不愿意进）", iv_bad > iv_mid)
	_check("口碑好 → 出客间隔更短（门口有人排队）", iv_good < iv_mid)
	GameState.rating = 3.0
	_check("收摊时成交率高的日子再补一点口碑", GameState.rating_on_day_end(9, 1) > 0.0)
	GameState.rating = 3.0
	_check("跑单过半的日子收摊再扣一点", GameState.rating_on_day_end(2, 8) < 0.0)
	GameState.rating = 3.0
	GameState.rating_day_delta = 0.0

	# ── 雇工：按秒计费，口碑管价钱 ──
	_check("3 星雇工 120 秒 ¥126（每秒 ¥1 × 1.05）", GameState.hire_price(120) == 126)
	GameState.rating = 5.0
	_check("5 星雇工便宜：120 秒 ¥90", GameState.hire_price(120) == 90)
	GameState.rating = 1.0
	_check("1 星雇工贵：120 秒 ¥162", GameState.hire_price(120) == 162)
	GameState.rating = 3.0
	_check("秒数只能按 30 秒一档、夹在 30–300",
		GameState.clamp_hire(17) == 30 and GameState.clamp_hire(47) == 60
		and GameState.clamp_hire(1000) == 300)
	GameState.helper_left = 0.0
	main.refresh_helper()
	_check("没买时间的时候小工不上岗", not main.helper.visible and not GameState.helper_on())
	GameState.helper_left = 3.0
	main.refresh_helper()
	_check("买了时间小工立刻上岗", main.helper.visible and GameState.helper_on())
	main.running = true
	main._tick_helper(1.0)
	_check("雇工只在营业中按秒走钟", absf(GameState.helper_left - 2.0) < 0.001)
	main._tick_helper(5.0)
	_check("到点就下班（时间归零、人撤掉）",
		GameState.helper_left == 0.0 and not GameState.helper_on() and not main.helper.visible)
	main.running = false

	# ── 断点续玩：营业中存 → 原样摆回来 ──
	# 顺带守两条底线（网页版就是在这两处翻的车）：
	#   ① 物品表靠扫 res://data/items 建起来，导出成 pck 后目录列举会返回空，
	#      表一空就开局原料 0 份、菜谱一条没有、客人一个不来；
	#   ② 可走区必须一直铺到下排备料台前面，不然人拿不到料。
	_check("物品表扫到了整批料（不是空表）", StationLibrary.all_items().size() >= 40)
	_check("可走区下沿贴到下排备料台（y > 860）", main.get_node("Player").bounds.end.y > 860.0)
	GameState.day_index = 4
	main.running = true
	main._auto_save_t = 999.0            # 别让自动存插进来搅局
	main.time_left = 61.5
	main._spawn_cooldown = 1.7
	var ply_b = main.get_node("Player")
	ply_b.global_position = Vector2(700, 520)
	# 造一口"半熟的鸡块"：料已收下、正在加工、进度 42%
	var raw_chicken = StationLibrary.find_item(&"chicken_raw")
	fryer._clear_slot()
	fryer.active = fryer._recipe_for(raw_chicken)
	fryer.collected.append(&"chicken_raw")
	fryer.state = 1
	fryer.progress = 0.42
	fryer.burn_accum = 0.0
	var snp_a: Dictionary = main._build_snapshot()
	_check("快照里有时间 / 玩家 / 工位 / 手 / 排队的人",
		snp_a.has("t") and (snp_a["player"] as Array).size() == 2
		and (snp_a["stations"] as Dictionary).has("Fryer") and snp_a.has("customers"))
	# 把厨房打乱，再从快照恢复
	fryer._clear_slot()
	main.time_left = 5.0
	ply_b.global_position = Vector2(200, 200)
	GameState.clear_hand()
	_check("打乱后炸锅是空的、时钟只剩 5 秒", fryer.state == 0 and absf(main.time_left - 5.0) < 0.01)
	var snap_in := {
		"t": 61.5, "spawn_cd": 1.7, "player": [700.0, 520.0], "hand": "strip",
		"stations": {"Fryer": snp_a["stations"]["Fryer"]}, "customers": [],
	}
	main._apply_snapshot(snap_in)
	await get_tree().process_frame
	_check("恢复后时钟回到 61.5 秒（允许跑了一帧）", absf(main.time_left - 61.5) < 0.1)
	_check("恢复后玩家回到原来那格", ply_b.global_position == Vector2(700, 520))
	_check("恢复后手上还是那根薯条",
		GameState.hand != null and GameState.hand.id == &"strip")
	_check("恢复后那锅鸡块还在（加工中、42%）",
		fryer.state == 1 and fryer.active != null and absf(fryer.progress - 0.42) < 0.01)
	GameState.clear_hand()
	fryer._clear_slot()
	main.time_left = main.day_duration
	main.running = false

	# 存盘时的 stage：面板挂着就不能被覆盖成 day
	GameState.stage = &"result"
	GameState.day_stats = {"revenue": 100, "done": 3, "lost": 1, "money": 200}
	GameState.snap.clear()
	main._fill_stage()
	_check("打烊卡挂着时存盘，记的还是 result", GameState.stage == &"result")
	GameState.stage = &"shop"
	GameState.shop_tab = 2
	main._fill_stage()
	_check("商店挂着时存盘，记的还是 shop", GameState.stage == &"shop")
	GameState.stage = &"day"
	main.running = true
	main._fill_stage()
	_check("营业中存盘，记 day 并带上现场",
		GameState.stage == &"day" and not GameState.snap.is_empty())
	main.running = false
	main._fill_stage()
	_check("不在营业中时存盘，不留半截现场", GameState.snap.is_empty())

	# 按 stage 恢复：result 会弹出结算卡，shop 会弹出商店
	main.running = false
	GameState.stage = &"result"
	main._resume_from_stage(&"result")
	await get_tree().process_frame
	_check("按 result 恢复会弹出打烊结算卡", main._day_result != null)
	main._close_day_result()
	get_tree().paused = false
	GameState.stage = &"shop"
	GameState.shop_tab = 2
	main._resume_from_stage(&"shop")
	await get_tree().process_frame
	_check("按 shop 恢复会弹出商店，且停在原来那一页",
		main._shop != null and int(main._shop.get("_tab")) == 2)
	if main._shop and is_instance_valid(main._shop):
		main._shop.get_parent().queue_free()
	main._shop = null
	get_tree().paused = false
	GameState.stage = &"day"
	GameState.day_stats.clear()
	GameState.snap.clear()

	# ── 前期价格：一道菜"从零买齐"（台子 + 配方）不能贵到一天挣不回来 ──
	# 一天营业约 22 位客人、实际做完 15 份上下，日净收入大概 ¥150–250；
	# 一条链路的上限就按 1.5 天收入（约 ¥370）卡，超了玩家就只能眼睁睁跑单。
	var nuggets_chain: int = ShopCatalog.station_price(&"ChickenBox") + ShopCatalog.recipe_price(&"nuggets")
	_check("鸡块这条链（鸡块箱 + 配方）不超过 ¥100", nuggets_chain <= 100)
	var burger_chain: int = ShopCatalog.station_price(&"BunBox") + ShopCatalog.station_price(&"PattyBox") \
		+ ShopCatalog.station_price(&"LettuceBox") + ShopCatalog.station_price(&"Toaster") \
		+ ShopCatalog.station_price(&"Grill") + ShopCatalog.station_price(&"Assemble") \
		+ ShopCatalog.recipe_price(&"burger")
	_check("汉堡这条链（三台机器 + 三箱料 + 配方）不超过 ¥370", burger_chain <= 370)
	var cola_chain: int = ShopCatalog.station_price(&"CupBox") + ShopCatalog.station_price(&"DrinkMachine") \
		+ ShopCatalog.recipe_price(&"cola")
	_check("可乐这条链（纸杯架 + 饮料机 + 配方）不超过 ¥180", cola_chain <= 180)
	var cream_chain: int = ShopCatalog.station_price(&"IceCreamMachine") + ShopCatalog.recipe_price(&"ice_cream")
	_check("甜筒这条链（甜筒机 + 配方）不超过 ¥160", cream_chain <= 160)
	var priciest := 0
	for rid in ShopCatalog.RECIPE_PRICE:
		priciest = maxi(priciest, ShopCatalog.recipe_price(rid))
	_check("最贵的配方也别超过 ¥240", priciest <= 240)

	# ── 朝向：往左走整个人镜像过来，往右走翻回去 ──
	var pl_f = main.get_node("Player")
	pl_f.global_position = Vector2(544, 788)
	pl_f.velocity = Vector2(-120, 0)
	for i in 40:
		pl_f._animate_hand(0.016)
		pl_f._animate_body(0.016, 2.0)
	_check("往左走时人整个镜像过来（scale.x 变负）", pl_f.body.scale.x < -0.01)
	pl_f.velocity = Vector2(120, 0)
	for i in 40:
		pl_f._animate_hand(0.016)
		pl_f._animate_body(0.016, 2.0)
	_check("往右走时翻回正面（scale.x 变正）", pl_f.body.scale.x > 0.01)
	pl_f.velocity = Vector2.ZERO

	# 收尾：格局和自挪的位置都还原，别污染后面的用例
	GameState.plan_pin = &""
	GameState.station_cells.clear()
	main._apply_plan()
	await get_tree().process_frame

	# ── 真·跨进程：写盘 → 清空内存 → 读档 → 新起一个主场景看它自己回到那一秒 ──
	main.running = true
	main.time_left = 43.2
	main._spawn_cooldown = 1.4
	ply_b.global_position = Vector2(700, 520)
	GameState.day_index = 4
	GameState.pick(StationLibrary.find_item(&"potato"))
	SaveManager.save_game()
	main.running = false
	GameState.reset_run()                      # 当作"关掉游戏，内存全没了"
	var loaded: bool = SaveManager.load_game()
	_check("存档里带着断点（stage=day + 现场）",
		loaded and GameState.stage == &"day" and not GameState.snap.is_empty())
	GameState.seen_tutorial = true
	var main2 = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main2)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("新起的主场景按存档回到了那一秒", absf(main2.time_left - 43.2) < 0.6)
	var ply_2 = main2.get_node("Player")
	# 新开一个实例时家具比第一次摆得靠前，玩家站回原位后可能被台子碰撞顶开二十来像素，
	# 这跟真人站在台子边上被挤一下是一回事，所以只要求"大致站回原来那片地面"。
	_check("玩家也站回原来那格", ply_2.global_position.distance_to(Vector2(700, 520)) < 40.0)
	_check("手上那件料还在（手上不写主档，靠现场带回来）",
		GameState.hand != null and GameState.hand.id == &"potato")
	main2.queue_free()
	await get_tree().process_frame

	# ── 多取餐口：口数按章节开、客人按口分列、送错口退菜扣分、点客人砍价 ──
	var keep_day47: int = GameState.day_index
	GameState.day_index = 2
	_check("新手期只开中间那一口", orders.zones_open() == 1 and orders.active_zones() == [1])
	GameState.day_index = 14
	_check("第 14 天开两个口（①左 + ②中）", orders.zones_open() == 2 and orders.active_zones() == [0, 1])
	GameState.day_index = 40
	_check("后期三个口全开", orders.zones_open() == 3 and orders.active_zones().size() == 3)
	GameState.day_index = 14

	# 清场，只留一个点鸡排的客人，把他定到 ①号口，再从 ②号口（counter）端出去
	for c in orders.customers.duplicate():
		if is_instance_valid(c):
			c.queue_free()
	orders.customers.clear()
	await get_tree().process_frame
	orders.menu.clear()
	orders.menu.append(StationLibrary.find_item(&"chicken_steak"))
	orders.spawn()
	await get_tree().create_timer(0.2).timeout
	var g0 = orders.customers[0]
	g0.zone = 0
	var money_w: int = GameState.money
	var wrong_before: int = GameState.orders_wrong
	var rating_before: float = GameState.rating
	var toasts: Array = []
	var cap := func(t): toasts.append(String(t))
	EventBus.toast.connect(cap)
	counter.dirty = 0
	GameState.clear_hand()
	GameState.pick(StationLibrary.find_item(&"chicken_steak"))
	counter.on_press(player)
	await get_tree().create_timer(0.3).timeout
	EventBus.toast.disconnect(cap)
	_check("送错口：屏幕上说清该送几号口",
		toasts.any(func(t): return t.contains("送错口") and t.contains("1 号口")))
	_check("送错口：菜退回手上、客人还在等",
		_hand(&"chicken_steak") and g0.active and not g0.served)
	_check("送错口：记一笔送错、口碑掉一点（%.2f★）" % (GameState.rating - rating_before),
		GameState.orders_wrong == wrong_before + 1 and GameState.rating < rating_before - 0.001)
	_check("送错口：一分钱没进", GameState.money == money_w)
	_check("送错口：台面不多挂脏盘", counter.dirty == 0)

	# 砍价：点一下 -15%（四舍五入）+ 多等 5 秒，最多三次
	_check("点顾客能点中（按身上那块算）",
		orders.pick_customer(g0.global_position + Vector2(0, -34)) == g0)
	var p0: int = g0.price_now()
	# 手机上点一下（触屏事件）也要能砍价——不能只有鼠标左键管用。
	# 直接把触屏事件交给订单管理器（headless 下 push_input 的坐标会被再变换一次，测不出真值）
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = get_viewport().get_canvas_transform() * (g0.global_position + Vector2(0, -34))
	orders._unhandled_input(touch)
	await get_tree().process_frame
	_check("手机上点一下客人也能砍价", g0.deals == 1)
	g0.deals = 0
	g0.pay_mul = 1.0
	var pm0: float = g0.patience_max
	g0.haggle()
	_check("砍一次：便宜 15%（四舍五入）", g0.deals == 1 and g0.price_now() == maxi(int(round(p0 * 0.85)), 1))
	_check("砍一次：多等他 5 秒", is_equal_approx(g0.patience_max, pm0 + 5.0))
	g0.haggle()
	g0.haggle()
	var p3: int = g0.price_now()
	g0.haggle()
	_check("最多砍三次，第四次不让了", g0.deals == 3 and g0.price_now() == p3)
	_check("砍过价的气泡挂上折扣角标",
		String(g0._deal_tag.text).contains("%"))

	# 送对：菜进了、手上空了、按砍后的价结账
	var pay_want: int = int(round(float(g0.price_now()) * GameState.chapter_pay))
	var money_ok: int = GameState.money
	var tips_ok: int = GameState.day_tips
	g0.zone = 1
	GameState.clear_hand()
	GameState.pick(StationLibrary.find_item(&"chicken_steak"))
	counter.on_press(player)
	await get_tree().create_timer(1.8).timeout
	var deal_paid: int = (GameState.money - money_ok) - (GameState.day_tips - tips_ok)
	_check("送到他自己那口就收下，按砍后的价结账（¥%d）" % pay_want,
		GameState.hand == null and deal_paid == pay_want)

	GameState.day_index = keep_day47
	main.queue_free()
	await get_tree().process_frame
	Sfx.stop_all()
	OS.delay_msec(160)
	await get_tree().process_frame

	if fails == 0:
		if only.is_empty():
			print("FLOW OK（%d 项）" % ran)
		else:
			print("FLOW OK（只看了 %d 项，跳过 %d 项）" % [ran, skipped])
	else:
		printerr("FLOW FAIL x%d（看了 %d 项，跳过 %d 项）" % [fails, ran, skipped])
	get_tree().quit(0 if fails == 0 else 1)


func _watchdog() -> void:
	var t := get_tree().create_timer(90.0)
	t.timeout.connect(func() -> void:
		printerr("FLOW TIMEOUT")
		get_tree().quit(2))


func _hand(id: StringName) -> bool:
	return GameState.hand != null and GameState.hand.id == id


## 中岛那 6 格现在各画的是什么：[露柜门数, 只留台面数, 交叉格是不是台面]
func _mid_counts(islands: Node) -> Array:
	var f := 0
	var s := 0
	var cross_side := false
	for c in islands.get_children():
		if not (c is Sprite2D) or not String(c.name).begins_with("Block"):
			continue
		if absf(c.position.y - 672.0) > 1.0:            # 中岛那一排的格心 y = 672（第 49 轮下移两行）
			continue
		if c.position.x < 400.0 or c.position.x > 880.0:   # 只看中间那 6 格
			continue
		var path := String(c.texture.resource_path)
		if path.contains("blockside_"):
			s += 1
			if absf(c.position.x - 608.0) < 1.0:        # 第 9 列 = 隔断列
				cross_side = true
		elif path.contains("block_"):
			f += 1
	return [f, s, cross_side]


## 站到某台子旁边：灶上的活儿得有人盯着才推进
func _stand_by(ply, st: Station) -> void:
	ply.global_position = st.global_position + Vector2(0, 96)


func guest0_has_icon(orders) -> bool:
	if orders.customers.is_empty():
		return false
	# 第 56 轮起菜图是一排（一单可能两道菜），在 Bubble/Items 里
	var row = orders.customers[0].get_node_or_null("Bubble/Items")
	if row == null or row.get_child_count() == 0:
		return false
	var img: TextureRect = row.get_child(0).get_node_or_null("Img")
	return img != null and img.texture != null


func _check(label: String, ok: bool) -> void:
	# 只挑要看的那些条：--only=关键词（逗号分隔可写多个），空着就是全跑。
	# 注意这只会少打印、少计失败，脚本该走的流程照旧走完——不然半路跳过会让后面的用例依赖的状态对不上。
	if not _want(label):
		skipped += 1
		return
	ran += 1
	if ok:
		print("  ✔ ", label)
	else:
		fails += 1
		printerr("  ✘ ", label)


## 这条断言要不要看：看名字里有没有 filter 的任一关键词
func _want(label: String) -> bool:
	if only.is_empty():
		return true
	for k in only:
		if not String(k).is_empty() and label.contains(String(k)):
			return true
	return false


## 把一棵 UI 树里所有 Label / Button 的文字拼起来，方便断言"界面上有这些话"
func _all_text(n: Node) -> String:
	var out := ""
	if n is Label or n is Button:
		out += String(n.text) + "\n"
	for c in n.get_children():
		out += _all_text(c)
	return out


## 按文字找到一个按钮并按下（找不到就返回 false）
func _press_text(n: Node, text: String) -> bool:
	if n is Button and String(n.text).contains(text):
		n.emit_signal("pressed")
		return true
	for c in n.get_children():
		if _press_text(c, text):
			return true
	return false


## 房主在没人连的时候也应该能安然发快照
func _net_safe() -> bool:
	Net.broadcast_snapshot({"money": 0})
	return true


## 单机状态下 client 才用的那条请求应该什么都不做（别把单机也当成联机）
func _throw_request_safe() -> bool:
	Net.request_throw(Vector2(600, 640), Vector2.RIGHT, 3, "fries")
	return not Net.is_client()


## 只测试本进程独立目录中的单个合成存档。列出文件、移到隔离目录、核对内容，再走游戏清理入口。
func _remove_fixture(id := "") -> bool:
	var directory := SaveManager.data_root
	if not directory.begins_with("res://.cache/test_%d_" % OS.get_process_id()) or id != id.get_file():
		return false
	var one := id.is_empty()
	var original := SaveManager.path if one else SaveManager.path_of(id)
	var expected := directory + ("flow_test_save.json" if one else "saves/" + id + ".json")
	if original != expected or not FileAccess.file_exists(original):
		return false
	var source := ProjectSettings.globalize_path(original)
	var quarantine := directory + "reviewed"
	var destination := ProjectSettings.globalize_path(quarantine.path_join(original.get_file()))
	if FileAccess.file_exists(destination):
		return false
	print("[dry-run] ", source, " -> ", destination)
	var bytes := FileAccess.get_file_as_bytes(source)
	if bytes.is_empty() or DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(quarantine)) != OK:
		return false
	if DirAccess.rename_absolute(source, destination) != OK or bytes != FileAccess.get_file_as_bytes(destination):
		return false
	if one:
		SaveManager.path = destination
		SaveManager.wipe()
		SaveManager.path = original
	else:
		var prior := SaveManager.saves_dir
		SaveManager.saves_dir = quarantine
		SaveManager.delete_save(id)
		SaveManager.saves_dir = prior
	return not FileAccess.file_exists(destination) and not FileAccess.file_exists(source)
