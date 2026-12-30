extends Node
## 独立无头试玩。控制游戏的虚拟摇杆与交互按钮，按原商店价付费。
## 每天由游戏自己走时和结算，不直接生成顾客、不改物品或玩家坐标。
const POLICIES := ["solo", "fried", "cold", "crew", "expand", "idle", "copy", "premium", "mixed", "wok", "burger"]
var policy := "expand"
var last := 48
var run_seed := 8043
var service := 1
var reserve_feast := false
var markup := 1.1
var output := ""
var trace: FileAccess
var pilot
var m
var day := 0
var phase := 0
var stalled := 0
var entered := false
var history := []
var started := 0
var finished := false


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = 100
	_boot.call_deferred()


func _boot() -> void:
	var args := OS.get_cmdline_user_args()
	if not SaveManager.data_root.begins_with("res://.cache/") or args.size() < 3 or not args[0] in POLICIES:
		_fail("仅限无头试玩。参数：策略 天数 随机种子")
		return
	policy = args[0]
	last = clampi(int(args[1]), 1, 120)
	run_seed = int(args[2])
	reserve_feast = args.size() > 4 and args[4] == "3"
	service = clampi(int(args[4]), 0, 2) if args.size() > 4 and not reserve_feast else 1
	if reserve_feast and policy == "mixed":
		service = 0  # 快单会暂停套餐，综合餐厅走常规接待。
	markup = clampf(float(args[5]), 0.8, 1.2) if args.size() > 5 else (1.2 if policy == "copy" else 1.1)
	output = "res://.cache/rebalance/%s_%d_%d_%d/" % [policy, run_seed, OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	SaveManager.saves_dir = output + "saves"
	trace = FileAccess.open(output + "actions.csv", FileAccess.WRITE)
	if not trace:
		_fail("无法创建操作记录")
		return
	trace.store_csv_line(["day", "second", "action", "station", "hand_from", "hand_to", "x", "y"])
	started = Time.get_ticks_msec()
	seed(run_seed)
	if args.size() > 3 and args[3] != "new":
		var resume := args[3]
		if not resume.begins_with("res://.cache/") or ".." in resume or not FileAccess.file_exists(resume):
			_fail("断点必须来自仓库内隔离目录")
			return
		var saved = JSON.parse_string(FileAccess.get_file_as_string(resume))
		if not saved is Dictionary or saved.get("stage") != "result" or saved.get("failed", false):
			_fail("只接续已完成的未失败结算档")
			return
		if int(saved.get("day", 0)) > last:
			_fail("断点已经超过目标营业日")
			return
		GameState.from_dict(saved)
		SaveManager.current_id = "running"
	else:
		SaveManager.new_run()
	var meta := FileAccess.open(output + "run.json", FileAccess.WRITE)
	if not meta:
		_fail("无法创建试玩参数记录")
		return
	meta.store_string(JSON.stringify({"policy": policy, "last": last, "seed": run_seed, "service": service,
		"markup": markup, "reserve_feast": reserve_feast, "resume": args[3] if args.size() > 3 else "new", "version": Engine.get_version_info().string}))
	meta.close()
	print("[play] ", policy, " ", run_seed, " ", output)
	# 保持测试节点独立，正常切换每日厨房场景，不用注册 Autoload。
	get_tree().current_scene = null
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _fail(message: String) -> void:
	finished = true
	printerr("[play-error] ", message)
	get_tree().quit(2)


func _process(delta: float) -> void:
	if finished or output.is_empty():
		return
	m = get_tree().current_scene
	if not m or not m.has_node("Player"):
		return
	if m.running and not get_tree().paused:
		if not entered:
			day = GameState.day_index
			entered = true
			phase = 0
			stalled = 0
			pilot = preload("res://tools/career_pilot.gd").new()
			pilot.begin(m, trace)
			print("[start] D", day, " ", GameState.kitchen_plan, " ¥", GameState.money)
		pilot.advance(delta, policy != "idle" or day < 31)
		return
	if entered and (GameState.stage == &"result" or GameState.failed):
		_finish_day()
		return
	if m.shift_failed:
		_fail("营业未过关 %s · 已送 %d 单"%[m.first_missed,GameState.orders_done])
		return
	stalled += 1
	if stalled > 350:
		_fail("流程停住 " + String(GameState.stage))
		return
	phase += 1
	if phase == 5 and m._day_result:
		m._day_result.shop_pressed.emit()
	if phase == 11 and m._shop:
		_shop()
		m._shop._on_next()
	if phase == 17 and m._pricing:
		_pricing()
		m._pricing._go()


func _finish_day() -> void:
	entered = false
	var stats: Dictionary = GameState.day_stats
	var report := {"day": day, "wallet": GameState.money, "failed": GameState.failed, "reason": GameState.fail_reason,
		"done": GameState.orders_done, "lost": GameState.orders_lost, "wrong": GameState.orders_wrong,
		"revenue": GameState.day_revenue, "stars": GameState.rating, "medals": GameState.journey.awarded.size(),
		"shops": GameState.district.count(), "route": GameState.plan.route, "actions": pilot.actions,
		"stuck": pilot.stuck, "longest": pilot.longest, "burnt": pilot.burnt, "clog": pilot.clog,
		"duration": pilot.elapsed, "layout": String(GameState.kitchen_plan), "split": pilot.split,
		"stats": stats.duplicate(true) if not GameState.failed else {}}
	history.append(report)
	var log := FileAccess.open(output + "days.json", FileAccess.WRITE)
	if not log:
		_fail("无法写入营业小结")
		return
	log.store_string(JSON.stringify(history))
	log.close()
	trace.flush()
	if not GameState.failed:
		if not SaveManager.save_game():
			_fail("无法保存第 %d 天结算档" % day)
			return
		var file := FileAccess.open(output + "day%02d.json" % day, FileAccess.WRITE)
		if not file:
			_fail("无法备份第 %d 天结算档" % day)
			return
		file.store_string(FileAccess.get_file_as_string(SaveManager.current_path()))
		file.close()
	print("[end] D%d orders=%d lost=%d wrong=%d cash=%d actions=%d stuck=%d blocked=%.1f burn=%d quality=%d" % [
		day, report.done, report.lost, report.wrong, report.wallet, report.actions, report.stuck, report.longest,
		report.burnt, report.stats.get("service", {}).get("quality", 0)])
	if GameState.failed or day >= last:
		finished = true
		trace.close()
		print("[finished] ", policy, " ", day, " ", GameState.fail_reason, " ", (Time.get_ticks_msec() - started)/1000.0, "s")
		_shutdown.call_deferred()


func _shutdown() -> void:
	get_tree().paused = false
	pilot = null
	m.queue_free()
	await get_tree().process_frame
	Sfx.stop_all()
	OS.delay_msec(150)
	await get_tree().process_frame
	get_tree().quit()


func _shop() -> void:
	var day_no := GameState.day_index
	var gs := GameState
	var route := int({"mixed":0, "fried":1, "burger":2, "wok":3, "premium":3, "cold":4}.get(policy, 1 if day_no < 14 else 4))
	gs.plan.route = route
	gs.plan.service = service
	gs.plan.last_choice = day_no
	var reserve := maxi(50, gs.crew.reserve_cash() + 20)
	for it in gs.unlocked_ingredients():
		if gs.stock_of(it.id) < (11 if it.id in [&"potato", &"cone", &"cola_cup"] else 4) and gs.money > reserve:
			gs.buy_crate(it.id)
	if gs.up_speed < 2 and gs.money >= reserve + 100:
		m._shop._on_buy_staff("练手速", m._shop._p(100))
	if gs.up_patience < 2 and gs.money >= reserve + 125:
		m._shop._on_buy_staff("招呼客人", m._shop._p(80))
	for food in gs.day_menu():
		if gs.plan.skill(food.id) >= 50:
			gs.plan.refined[String(food.id)] = true
		if not gs.can_cook(food.id) and gs.money >= reserve + gs.missing_cost(food.id):
			gs.prepare_dish(food.id)
	if policy != "solo":
		var gear := ["Fryer", "CuttingBoard", "DrinkMachine", "IceCreamMachine", "Sink", "Wok", "RiceCooker", "Toaster", "Grill", "Assemble"]
		for machine in gear:
			if gs.money >= reserve + 95 + ShopCatalog.upgrade_price(machine, gs.level_of(machine)):
				gs.upgrade_station(machine)
	if policy in ["expand", "crew", "idle", "copy"] and day_no >= 9:
		for job in [2, 3, 1, 4]:
			if job == 1 and not gs.owns_station("Sink"):
				continue
			if gs.money >= reserve + gs.crew.cost(job, 120) and gs.crew.left(job) < 12:
				gs.crew.hire(job, 120)
	if policy in ["expand", "copy", "idle"]:
		_branches(reserve)
	if gs.money > reserve + 520:
		gs.district.add_seats()
	if policy in ["expand", "crew", "idle", "copy", "premium"]:
		for id in gs.journey.INVESTMENTS:
			if gs.money >= reserve + 700 + int(gs.journey.INVESTMENTS[id][1]):
				gs.journey.invest(id)


func _branches(reserve: int) -> void:
	var street := GameState.district
	for i in range(1, street.sites.size()):
		var site: Dictionary = street.sites[i]
		if not site.owned and GameState.money > reserve + 100 + street.price(i, false):
			street.open(i, false)
		if not site.owned:
			continue
		var fav := StringName(street.SITES[i].fav)
		if policy == "copy":
			var high := -INF
			for it in GameState.day_menu():
				var margin := it.price * 0.84 - GameState.ledger.dish_cost(it)
				if margin > high and GameState.can_cook(it.id):
					high = margin
					fav = it.id
		if GameState.can_cook(fav):
			for n in GameState.day_menu().size():
				if street.dish(i).id == fav:
					break
				street.switch_dish(i)
		if site.wear >= 60 and GameState.money > reserve + 45:
			street.maintain(i)
		if site.gear < 3 and GameState.money > reserve + 420 + street.gear_cost(i):
			street.upgrade_gear(i)
		if site.sign < 3 and GameState.money > reserve + 660:
			street.upgrade_sign(i)
		site.crew = 1
		while site.crew < 3 and street.predict(i).capacity < street.predict(i).demand:
			site.crew += 1
		var expected := street.predict(i)
		var need := mini(expected.capacity, expected.demand)
		while street.portions(i) < need and GameState.money >= reserve + street.kit_cost(i, 6):
			if not street.supply(i, 6):
				break


func _pricing() -> void:
	var gs := GameState
	if reserve_feast and gs.journey.feast(gs.day_index):
		gs.plan.reserve_feast = true
	var priority := ["fries", "nuggets", "onion_ring", "chicken_steak"]
	if gs.plan.route == 2:
		priority.append("burger")
	elif gs.plan.route == 4:
		priority += ["cola", "ice_cream"]
	elif gs.plan.route == 3:
		priority += ["tomato_egg_plated", "fried_rice_plated", "kungpao_plated"]
	for id in priority:
		if gs.day_open(id) and gs.can_cook(id) and gs.plan.signature != id:
			gs.plan.toggle_star(id)
	for dish in gs.day_menu():
		gs.set_price(dish.id, markup)
		if not gs.can_cook(dish.id):
			gs.plan.flip_pause(dish.id)
	for id in ["double_burger", "egg_burger", "chicken_rice_plated", "burger"]:
		if id == "burger" and policy == "burger":
			continue
		if gs.day_open(id) and gs.can_cook(id) and gs.plan.paused.size() < 2 and not gs.journey.feast(gs.day_index):
			gs.plan.flip_pause(id)
	if policy == "mixed":
		for i in gs.plan.sets.size():
			gs.plan.sets[i].on = gs.plan.available(i)
