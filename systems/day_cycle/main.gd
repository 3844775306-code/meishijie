extends Node2D
## 营业日流程：备货 → 开门（倒计时 + 客流爬升）→ 打烊结算。

## 画面高度：15 格 × 64 = 960（第 49 轮又加高两格：顾客站得更低，需求气泡不再顶到右上角的任务卡）
const VIEW_H := 960

@export var day_duration := 120.0
## 客流间隔：开头 x 秒来一个，结尾 y 秒来一个（越接近打烊越忙）
@export var spawn_interval := Vector2(7.0, 4.0)

@onready var orders: Node = $Orders
@onready var hud: CanvasLayer = $HUD
@onready var delivery: Station = $Stations/DeliveryZone
@onready var helper: Node2D = $Helper
@onready var actions: Node = $Actions

const ZONE_NAMES := ["DeliveryZone3", "DeliveryZone", "DeliveryZone2"]

var time_left := 0.0
const LAST_CALL := 20.0
const STOP_ORDERS := 10.0
const GRACE := 20.0
var grace_left := 0.0
var running := false
var voyage
var workers: Array = []
var service_plan
var service_count := 0
var service_quota := 0
var service_alert := -1
var shift_failed := false
var first_missed := ""
var wave_caption := ""
var service_menu := []

var coop := preload("res://systems/net/coop_round.gd").new()
var opened_day := 1
var morning: Dictionary = {}
var _settled := false
var snacks := preload("res://systems/order/snack_line.gd").new()
var snack_panel
var handover: Array[ItemDef] = []
var handover_button: Button
var pause_menu: Control = null
var _shop: Control = null
## 开张前那一屏「今日价目表」（改价用的）
var _pricing: Control = null
var _day_result: Control = null
var _sandbox_topup := 0.0
var _spawn_cooldown := 0.0
## 营业中自动存盘的节拍（秒）
var _auto_save_t := 2.0
var _ambience: AudioStreamPlayer = null
var _ambience_tween: Tween = null

const AMBIENCE_DB := -17.0


func _ready() -> void:
	ScreenFit.mount(self, hud)
	_build_surroundings()
	# 各取餐口收款，是否启用跟派单规则同步。
	for n in ["DeliveryZone", "DeliveryZone2", "DeliveryZone3"]:
		var st := $Stations.get_node(n) as Station
		if st:
			st.delivered.connect(_on_delivered.bind(st))
	_setup_zone_badges()
	$Player.actions = actions
	# 样板间仍支持来回比较。正式关卡只画立体角色，保留原手部节点供投掷定位。
	$Player.body.hide()
	$Player.shadow.hide()
	$Player.hand_sprite.self_modulate.a = 0
	var chef := preload("res://actors/clay_actor.gd").new()
	chef.local = true
	$Player.add_child(chef)
	# 街上的底噪：开张淡入，打烊淡出，中间一直在
	_ambience = Sfx.loop_player(&"ambience", -60.0)
	_ambience.name = "Ambience"
	add_child(_ambience)
	_ambience.playing = true
	_apply_run_mode()
	if Net.is_online() or not RunMode.is_career():
		GameState.preparing = false
	opened_day = GameState.day_index
	_init_staff()
	snack_panel = preload("res://ui/snack_panel.gd").new()
	hud.add_child(snack_panel)
	snack_panel.setup(self)
	_ensure_trays()          # 先补齐 Tray2/Tray3，下面才摆得到它们
	_apply_plan()
	if RunMode.challenge.trip>=0:
		var positions := KitchenPlan.slots(GameState.kitchen_plan)
		if positions.has("Tray2"):
			GameState.tray_count = 2
			for item in ["Tray","Tray2"]:
				GameState.station_cells[item] = positions[item]
		voyage = preload("res://systems/terrain/voyage.gd").new()
		voyage.setup(self,RunMode.challenge.trip)
	_seed_tray()
	# 断点续玩：先把"上次停在哪"记下来——start_day() 会把 stage 翻回 day
	var resume: StringName = GameState.stage
	start_day(resume == &"day")
	if resume == &"day" and RunMode.is_career() and not Net.is_client():
		_remember_opening()
	# 第一次玩不再弹说明页：HUD 会挂出一条新手任务卡，边玩边教
	_setup_net()
	# 章节主题：换个章就换一套街景 / 地板色 / 柜台色（三样都挂在 Theme 上）
	var theme := get_node_or_null("Theme")
	if theme and theme.has_method("refresh"):
		theme.refresh()
	# 联机状态定下来之后再让隔断决定"这一局有没有、门开着还是封板"
	var banner := ""
	if theme and theme.has_method("label"):
		banner = theme.label()
	var split := get_node_or_null("Split")
	if split and split.has_method("refresh_mode"):
		split.refresh_mode()
		if split.is_active():
			if Net.is_host() and RunMode.is_career() and opened_day==1 and not GameState.snap.has("t"):
				coop.lesson = 12.0
			if split.is_sealed():
				banner += " · 双人同时踩圆盘开门，隔墙可投掷"
			else:
				banner += " · 厨房分区，走进中间那格换边"
	if voyage: banner = voyage.spec.title+" · "+voyage.spec.hint
	if banner != "":
		EventBus.toast.emit(banner)
	_build_pause()
	hud.setup_desk(self)
	# 最后一步：按上次的现场摆回来（营业中的快照 / 打烊卡 / 商店 / 价目表）
	_resume_from_stage(resume)
	_rescue_spawns()
	if not Net.is_client():
		if running:
			Sfx.score.service(opened_day, day_duration - time_left)
		else:
			Sfx.score.evening()
	# 存盘时让 SaveManager 回调这里，把现场一起写进档
	SaveManager.snapshot_provider = Callable(self, "_fill_stage")
	if OS.has_feature("web") or (not OS.has_feature("editor") and DisplayServer.get_name() == "headless"):
		print("[boot] kitchen day=%d menu=%d running=%s" % [opened_day, orders.menu.size(), running])


func _exit_tree() -> void:
	ScreenFit.unmount(self)
	if SaveManager.snapshot_provider.get_object() == self:
		SaveManager.snapshot_provider = Callable()


## 关窗口也算"退出"：最后一秒的现场得落盘，不然下次继续营业会退回上一个存档点
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if running and RunMode.is_career() and not Net.is_client():
			SaveManager.save_game()


# ---------------------------------------------------------------- 断点续玩

## 存盘前由 SaveManager 回调：把"现在停在哪个界面 / 现场什么样"写进 GameState
func _fill_stage() -> void:
	if not RunMode.is_career() or Net.is_client():
		return
	if running:
		GameState.stage = &"day"
		GameState.snap = _build_snapshot()
	elif GameState.stage == &"day":
		# 没在营业、也没挂着面板（读档途中等）——不留半截现场
		GameState.snap = {}


## 开门基线与滚动存档分开。旧版中途档没有开店时的库存，只能安全回到第一次读入的时刻。
func _remember_opening() -> void:
	var saved: Dictionary = GameState.snap.get("opening", {})
	if not saved.is_empty() and int(saved.get("day", 0)) == opened_day:
		morning = saved.duplicate(true)
		return
	morning = GameState.to_dict().duplicate(true)
	morning["day_stats"] = {}
	morning.snap.erase("opening")


func restart_shift() -> bool:
	if (not running and not shift_failed) or Net.is_client() or morning.is_empty() or opened_day != GameState.day_index:
		return false
	running = false
	# 禁止离场前的快照回调把刚刚还原的档又写成原现场。
	SaveManager.snapshot_provider = Callable()
	GameState.from_dict(morning.duplicate(true))
	GameState.reset_day()
	GameState.stage = &"day"
	SaveManager.save_game()
	get_tree().paused = false
	_reload_next.call_deferred()
	return true


## 记下这一帧的厨房：时钟、玩家、手、每台机器、排队的人
func _build_snapshot() -> Dictionary:
	var sts := {}
	var staff := []
	for member in workers:
		staff.append(member.pack())
	for st in $Stations.get_children():
		if st is Station and st.has_method("to_snap"):
			sts[String(st.name)] = st.to_snap()
	var carry := {}
	if actions.carried:
		var held: Station = actions.carried
		carry = {"name": String(held.name), "from": [actions.carry_from.x, actions.carry_from.y]}
		sts[String(held.name)] = held.to_snap()
	var cs: Array = []
	for i in orders.customers.size():
		var c = orders.customers[i]
		if not is_instance_valid(c) or not c.active or c.orders.is_empty():
			continue
		var ids: Array = []
		for it in c.orders:
			ids.append(String(it.id))
		cs.append({
			"slot": i,
			"zone": int(c.zone),
			"deals": int(c.deals),
			"ticket": c.ticket.duplicate(true),
			"pay_mul": float(c.pay_mul),
			"item": String(c.orders[0].id),
			"items": ids,
			"done": c.done.duplicate(),
			"patience": c.patience,
			"patience_max": c.patience_max,
			"waited": c.waited,
		})
	var pos: Array = []
	var pl := get_node_or_null("Player")
	if pl:
		pos = [pl.global_position.x, pl.global_position.y]
	return {
		"t": time_left, "service_menu":service_menu, "service_quota":service_quota, "duration":day_duration,
		"opening": morning,
		"spawn_cd": _spawn_cooldown, "grace": grace_left, "service": orders.pack_service(),
		"counters": GameState.day_counters(),
		"plated": GameState.hand_dirty_marked,
		"player": pos,
		"hand": String(GameState.hand.id) if GameState.hand else "",
		"serving": GameState.hand.serving if GameState.hand else {},
		"stations": sts,
		"carry": carry,
		"staff": staff,
		"snacks": snacks.pack(),
		"handover": _pack_handover($NetSync.remotes if has_node("NetSync") else {}),
		"coop": coop.pack() if Net.is_host() else {},
		"customers": cs,
	}


## 把快照摆回去。start_day() 已经把这间厨房铺好了，这里只覆写"会变的那部分"
func _apply_snapshot(s: Dictionary) -> void:
	if s.is_empty():
		return
	GameState.restore_counters(s.get("counters", {}))
	snacks.restore(s.get("snacks", {}))
	if not Net.is_client():
		for entry in s.get("handover", []):
			recover_partner_item(StationLibrary.portion(StringName(entry.id), entry.get("serving", {})))
	if Net.is_host() and not s.get("coop", {}).is_empty():
		coop.restore(s.coop)
		for peer in Net.peer_ids():
			coop.register(peer)
	time_left = clampf(float(s.get("t", time_left)), 0.0, day_duration)
	_spawn_cooldown = float(s.get("spawn_cd", 1.2))
	grace_left = clampf(float(s.get("grace", 0)), 0, GRACE)
	orders.restore_service(s.get("service", {}))
	var pl := get_node_or_null("Player")
	var pp = s.get("player", [])
	if pl and typeof(pp) == TYPE_ARRAY and (pp as Array).size() == 2:
		pl.global_position = Vector2(float(pp[0]), float(pp[1]))
	var hid := StringName(String(s.get("hand", "")))
	var hand: ItemDef = StationLibrary.portion(hid, s.get("serving", {}))
	if hand:
		GameState.pick(hand)
		GameState.hand_dirty_marked = bool(s.get("plated", false))
	else:
		GameState.clear_hand()
	# 搬起后的节点在玩家身上，不在 Stations 下。先恢复父节点和换位格，再还原内容。
	if s.has("carry"):
		var carry: Dictionary = s.carry
		var target := String(carry.get("name", ""))
		if actions.carried and String(actions.carried.name) != target:
			actions.drop_carried_back()
		if not actions.carried and target.is_valid_identifier():
			var held := $Stations.get_node_or_null(target) as Station
			if held and held.visible and actions.is_movable(held):
				actions.take_station_in_hand(held, false)
		if actions.carried:
			var cell: Array = carry.get("from", [-1, -1])
			if cell.size() == 2:
				actions.carry_from = Vector2i(int(cell[0]), int(cell[1]))
	var sts = s.get("stations", {})
	if typeof(sts) == TYPE_DICTIONARY:
		for key in sts:
			var st := $Stations.get_node_or_null(String(key)) as Station
			if actions.carried and String(actions.carried.name) == String(key):
				st = actions.carried
			if st and typeof(sts[key]) == TYPE_DICTIONARY:
				st.apply_snap(sts[key])
	var team: Array = s.get("staff", [])
	for index in mini(team.size(), workers.size()):
		workers[index].restore(team[index])
	var cs = s.get("customers", [])
	if typeof(cs) == TYPE_ARRAY:
		for rec in cs:
			if typeof(rec) != TYPE_DICTIONARY:
				continue
			var it := StationLibrary.find_item(StringName(String(rec.get("item", ""))))
			# 新档带 items（一单可能两道菜）；旧档只有 item，就按单菜还原
			var want: Variant = it
			var ids = rec.get("items", null)
			if typeof(ids) == TYPE_ARRAY and (ids as Array).size() > 0:
				var lst: Array[ItemDef] = []
				for one in ids:
					var f := StationLibrary.find_item(StringName(String(one)))
					if f != null:
						lst.append(f)
				if not lst.is_empty():
					want = lst
			orders.restore_customer(want, int(rec.get("slot", 0)),
				float(rec.get("patience", 20.0)), float(rec.get("waited", 0.0)),
				int(rec.get("zone", -1)), float(rec.get("pay_mul", 1.0)), int(rec.get("deals", 0)))
			# 已经交掉的那几道摆回去，不然读档后人又"重新点一遍"
			var last = orders.customers[orders.customers.size() - 1] if orders.customers.size() > 0 else null
			var dn = rec.get("done", null)
			if last != null and typeof(dn) == TYPE_ARRAY and last.has_method("restore_done"):
				last.call("restore_done", dn)
				var restored: Dictionary = rec.get("ticket", {})
				restored.claim = 0
				restored.erase("parts")
				if not restored.has("id"):
					restored.id = GameState.day_index * 1000 + 500 + orders.customers.size()
				last.set_ticket(restored)
				if rec.has("patience_max"):
					last.patience_max = maxf(float(rec.patience_max), 0.1)
					last.patience = clampf(float(rec.patience), 0.1, last.patience_max)
					last.bar.max_value = last.patience_max
					last.sync_patience_bar()
	refresh_clock()
	if GameState.preparing:
		EventBus.toast.emit("继续布置，点开张后开始计时")
	elif grace_left > 0:
		EventBus.toast.emit("继续最后出餐，还剩 %d 秒" % ceili(grace_left))
	else:
		EventBus.toast.emit("接着上次那一秒继续（还剩 %d 秒）" % ceili(time_left))


## 按 stage 恢复：day = 接着营业，其余三种 = 把打烊后的面板弹回来
func _resume_from_stage(resume: StringName) -> void:
	if not RunMode.is_career() or Net.is_client():
		return
	match String(resume):
		"day":
			if not GameState.snap.is_empty():
				_apply_snapshot(GameState.snap)
		"result":
			_hold_world_for_panels()
			_show_day_result(GameState.day_stats)
		"shop":
			_hold_world_for_panels()
			_open_shop(GameState.day_stats, GameState.shop_tab)
		"pricing":
			_hold_world_for_panels()
			_open_pricing()


## 恢复"打烊后面板"时：世界先停住（时钟不跑、客人不动），跟当时一模一样
func _hold_world_for_panels() -> void:
	_settled = true
	running = false
	orders.freeze_all()
	_freeze_world(true)
	_fade_ambience(-60.0, 0.4)


## 厨房格局：**一章一种**，按今天的章号取（`KitchenPlan.for_chapter`），玩家不自己换。
## 中段柜台按这套格局重铺，那几台"跟着格局走"的机器摆到各自的格心。
## 上下两排（顾客侧 / 备料）和左右竖柜所有格局共用，所以料箱和出餐口不会动。
func _apply_plan() -> void:
	var plan: StringName = GameState.plan_pin
	if RunMode.challenge.trip>=0: plan = KitchenPlan.voyage(RunMode.challenge.trip)
	if plan == &"" or not KitchenPlan.has_plan(plan):
		# 章节由 Theme 节点按天数算，这里只负责取格局
		var chapter := 1
		var theme := get_node_or_null("Theme")
		if theme and "chapter" in theme:
			chapter = int(theme.chapter)
		plan = KitchenPlan.for_chapter(chapter)
	if not KitchenPlan.has_plan(plan):
		plan = &"straight"
	GameState.kitchen_plan = plan
	# 换章就换了一套格局：上一套下玩家自己摆的位置全部作废（一章一套新厨房）
	if GameState.cells_plan != plan:
		GameState.station_cells.clear()
		GameState.cells_plan = plan
	var islands := get_node_or_null("Islands")
	if islands and islands.has_method("set_plan"):
		islands.set_plan(plan)
	var slots: Dictionary = KitchenPlan.slots(plan)
	for key in slots:
		var st := $Stations.get_node_or_null(String(key)) as Station
		if st == null:
			continue
		var cell: Vector2i = slots[key]
		st.global_position = Vector2(64.0 * (float(cell.x) + 0.5), 64.0 * (float(cell.y) + 0.5))
	# 玩家自己在「布置」里挪过的台子压过格局默认位（跟存档走，跨天不还原）；
	# 换过格局之后原来那格可能已经不是柜台了，那就仍按格局给的位摆
	for key in GameState.station_cells:
		var st := $Stations.get_node_or_null(String(key)) as Station
		if st == null:
			continue
		var cell: Vector2i = GameState.station_cells[key]
		if not KitchenPlan.is_counter(cell, plan) or KitchenPlan.is_top_row(cell):
			continue
		st.global_position = Vector2(64.0 * (float(cell.x) + 0.5), 64.0 * (float(cell.y) + 0.5))


func _rescue_spawns() -> void:
	var divided: bool = $Split.is_active()
	$Player.position = KitchenPlan.safe_position($Player.position, GameState.kitchen_plan, divided)
	for member in workers:
		member.position = KitchenPlan.safe_position(member.position, GameState.kitchen_plan, divided)


## 托盘：买回来是"在玩家手上"的一件东西，摆哪儿由玩家自己挑。
## 读档进来时如果存档里没记它的位置（买完还没放下就退了），就重新塞回手上——
## 不然那 55 块就变成场上一个谁也找不到的台子。
##
## 第 53 轮起托盘能买 3 只，但 main.tscn 里只摆了一台：第二、第三只在真要的时候现复制，
## 名字排成 Tray / Tray2 / Tray3——存档里的位置也按这个名字记。
func _ensure_trays() -> void:
	var base := $Stations.get_node_or_null("Tray") as Station
	if not base:
		base = $Player.get_node_or_null("Tray") as Station
	if not base:
		return
	for i in range(1, GameState.tray_count):
		var nm := "Tray%d" % (i + 1)
		if $Stations.has_node(nm) or $Player.has_node(nm):
			continue
		# 第一只可能已经装了菜或正在搬，直接创建空台，避免复制动态状态和特效。
		var st: Station = preload("res://stations/station.tscn").instantiate()
		st.name = nm
		st.mode = Station.Mode.TRAY
		st.art = base.art
		st.label_text = base.label_text
		st.position = Vector2(672, 672)
		$Stations.add_child(st)


func _seed_tray() -> void:
	_ensure_trays()
	var owned := GameState.owns_station("Tray")
	var loose: Array[Station] = []
	for i in GameState.tray_count:
		var nm := "Tray" if i == 0 else "Tray%d" % (i + 1)
		var st := $Stations.get_node_or_null(nm) as Station
		if st == null:
			continue
		st.set_enabled(owned)
		if not owned:
			continue
		var cell = GameState.station_cells.get(nm, null)
		if not (cell is Vector2i and KitchenPlan.is_counter(cell, GameState.kitchen_plan) and not KitchenPlan.is_top_row(cell)):
			loose.append(st)
	# 新买的由玩家挑位置。一次买多只，或进入练习模式，余下的摆到真实的空台面。
	for k in loose.size():
		if k == loose.size() - 1 and RunMode.is_career() and not Net.is_client() and not actions.carried:
			actions.take_station_in_hand(loose[k])
		else:
			actions.park_station(loose[k])


## 选的是什么模式，就按什么规则铺这间厨房（生涯以外的模式不碰存档）
func _apply_run_mode() -> void:
	if RunMode.is_career():
		return
	GameState.day_index = RunMode.unlock_day()   # 模式里菜全开
	GameState.grant_all()                       # 生涯以外的模式不玩购买：台子和配方全给
	GameState.reset_day()
	GameState.seen_tutorial = true
	if RunMode.challenge.mode != "flavor":
		GameState.helper_left = 0.0
	GameState.money = RunMode.start_money()
	GameState.menu_ids.clear()
	GameState.sync_menu()
	GameState.clear_hand()
	var stock_n := 99 if RunMode.infinite() else 8
	for it in GameState.ingredients():
		GameState.stock[it.id] = stock_n
	GameState.plates_clean = 99 if RunMode.infinite() else 8
	day_duration = RunMode.day_duration()
	spawn_interval = RunMode.spawn_interval()


## 联机：房主权威（它在跑整套玩法），客户端只跑自己这个玩家，状态靠快照摆回来
func send_snack(op: String, id: String, index: int, count: int) -> void:
	Net.request_command("snack", [op, id, index, count])


## 快照只复制，不提前扣掉搭档手上的东西。回到存档后原来的连接已失效。
func _pack_handover(remotes: Dictionary = {}) -> Array:
	var bag := handover.duplicate()
	if not Net.is_client():
		for peer in remotes.values():
			if peer.hand:
				bag.append(peer.hand)
	return bag.map(func(item): return {"id": String(item.id), "serving": item.serving.duplicate(true)})


func recover_partner_item(item: ItemDef) -> void:
	if not item or _settled or Net.is_client():
		return
	if item.is_ingredient():
		GameState.add_stock(item.id)
	elif StationLibrary.is_snack(item.id):
		snacks.put_back(item)
	else:
		# 脏盘仍然要洗，带盘的菜也保留原样。无需占用本来就紧张的厨房格子。
		handover.append(item)
		if not handover_button:
			handover_button = hud._top_button("Handover", "", Vector2(24, 108), Vector2(232, 36), take_handover)
		_update_handover()
		if hud.desk:
			hud.desk.layout()


func _update_handover() -> void:
	handover_button.visible = not handover.is_empty()
	if handover:
		handover_button.text = "接手 %s　H（%d）" % [handover[0].display_name, handover.size()]


func take_handover() -> void:
	if handover.is_empty() or not running or _settled or Net.is_client() or get_tree().paused:
		return
	if GameState.hand or actions.carried:
		EventBus.toast.emit("先腾出手，再接搭档留下的东西")
		return
	GameState.pick(handover.pop_front())
	_update_handover()


func _setup_net() -> void:
	if not Net.is_online():
		return
	var sync := preload("res://systems/net/net_sync.gd").new()
	sync.name = "NetSync"
	add_child(sync)
	if Net.is_client():
		running = false
		orders.set_process(false)
		helper.set_active(false)
		EventBus.toast.emit("已进房：客人、钱和菜都算在房主那边，你只管动手")


## ESC 暂停：联机时不暂停整棵树（会把同步一起停掉）
func _build_pause() -> void:
	# 单独一层盖在 HUD 之上，不然暂停卡片会被金币条、交互轮盘压穿
	var layer := CanvasLayer.new()
	layer.name = "PauseLayer"
	layer.layer = 120
	add_child(layer)
	pause_menu = Control.new()
	pause_menu.name = "Pause"
	pause_menu.set_script(preload("res://ui/pause_menu.gd"))
	layer.add_child(pause_menu)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().has_group(&"kitchen_book"):
		return
	if event.is_action_pressed("pause"):
		if pause_menu:
			pause_menu.toggle()
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		# B：营业中掀商店（贵两成）；T：提前打烊
		if GameState.preparing and event.keycode == KEY_R:
			begin_business()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_B:
			open_shop_live()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_H and handover:
			take_handover()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_T and pause_menu and RunMode.is_career():
			pause_menu.confirm_close()
			get_viewport().set_input_as_handled()


## 街道和地板一起随世界缩放，HUD 只负责界面。
func _build_surroundings() -> void:
	var wings := preload("res://systems/theme/street_wings.gd").new()
	wings.name = "StreetWings"
	add_child(wings)
	move_child(wings, 1)


func start_day(begin_shift := true) -> void:
	# 上一轮打烊时树是停的，开张第一件事就是放开（重载场景不一定重置这个开关）
	get_tree().paused = false
	GameState.reset_day()
	_settled = false
	# 原料价按"第几天"重算一遍（确定性）：读档进来、换场景进来都和打烊时看到的一致
	GameState.roll_market()
	if RunMode.is_career() and begin_shift:
		_plan_shift()
		RunMode.challenge.paced_shift = service_plan!=null
	if RunMode.is_career() and GameState.journey.projects.has("lounge"):
		orders.base_patience += 5.0
	time_left = day_duration
	grace_left = 0.0
	orders.restore_service({})
	running = true
	_spawn_cooldown = 1.2
	_apply_upgrades()
	if begin_shift:
		GameState.life.begin(GameState.day_index)
	hud.hide_result()
	hud.refresh_upgrades()
	_fade_ambience(AMBIENCE_DB, 2.0)
	EventBus.day_started.emit()
	# 今天新开卖的配方，开门就说一声（买不买在打烊后的商店里决定）
	for it in GameState.fresh_unlocks():
		EventBus.toast.emit("「%s」的配方今天开卖了（打烊后去商店）" % it.display_name)
	if GameState.day_index == 1:
		EventBus.toast.emit("靠近工位点操作键，拿着食物拖轮盘投掷" if ScreenFit.touch else "E 取放 · F 投掷 · G 搬台子")
	if RunMode.is_career():
		# 账单先说清楚：租金天天有，税每 7 天一次。付不出就是关门大吉
		var bill := "今天房租 ¥%d" % GameState.rent_for()
		var tax := GameState.tax_today()
		if tax > 0:
			bill += " + 本周税 ¥%d（今天结）" % tax
		else:
			bill += " · %d 天后结税" % GameState.days_to_tax()
		EventBus.toast.emit(bill if ScreenFit.touch else bill + "　（B 商店 · 营业额达标收摊）")
	# 特殊日子：今天多一个通关目标，开张先说一声（横幅会一直挂着进度）
	var sp_today := GameState.special_today()
	if not sp_today.is_empty():
		EventBus.toast.emit("今天特殊日子「%s」——%s（做到有赏 ¥%d）" % [
			String(sp_today["title"]), String(sp_today["hint"]), int(sp_today["reward"])])
	# 换章那天说清这一章的规矩（第 7/13/… 天开新章）
	var th := get_node_or_null("Theme")
	if RunMode.is_career() and th and th.has_method("chapter_name") and GameState.day_index > 1 \
			and (GameState.day_index - 1) % int(th.DAYS_PER_CHAPTER) == 0:
		var ch: int = th.chapter
		var plan_name := KitchenPlan.plan_name(KitchenPlan.for_chapter(ch))
		EventBus.toast.emit("第 %d 章「%s」——%s（厨房换了摆法：%s）" % [
			ch, th.CHAPTERS[ch - 1]["name"], th.flavor(ch), plan_name])
	for z in orders.active_zones():
		if GameState.day_index > 1 and GameState.day_index == orders.ZONE_START[z]:
			EventBus.toast.emit("%d 号口开张，按客人头顶的号码送餐" % (z + 1))
	if begin_shift and $Split.is_active() and not Net.is_client():
		hud.coach_tip("split", "隔着柜台也能配合", "按住投掷轮盘，对准空手搭档或能收料的台子再松手。投空会摔坏。")
	# 一开张就算"停在营业中"；快照本身等下一轮存盘时再写（_fill_stage）
	GameState.stage = &"day"


## 底噪只做淡入淡出，不直接切，切会听见"断"
func _fade_ambience(to_db: float, seconds: float) -> void:
	if _ambience == null:
		return
	if _ambience_tween and _ambience_tween.is_valid():
		_ambience_tween.kill()
	_ambience_tween = create_tween()
	_ambience_tween.tween_property(_ambience, "volume_db", to_db, seconds)


## 把 GameState 里买过的升级和今天的菜单落到这一天的场景上
func _apply_upgrades() -> void:
	$Stations/Fryer2.set_enabled(GameState.up_fryer >= 1)
	$Player.speed = 330.0 + 40.0 * GameState.up_speed
	# 章节也掺一脚：老巷的客人愿意多等，美食节的人急着走
	var th := get_node_or_null("Theme")
	var pace := 1.0
	var pay := 1.0
	if RunMode.is_career() and th and th.has_method("chapter_name"):
		var tu: Dictionary = th.tuning(th.chapter)
		pace = float(tu.get("patience", 1.0))
		pay = float(tu.get("pay", 1.0))
	GameState.chapter_pay = pay
	$Orders.base_patience = (44.0 + 4.0 * GameState.up_patience + 2.0 * GameState.district.seats) * RunMode.patience_scale() * pace
	_apply_unlocks()
	GameState.sync_menu()
	if service_plan:
		var available: Array[ItemDef] = []
		for id in service_menu: available.append(StationLibrary.find_item(id))
		$Orders.set_menu(available)
	else:
		$Orders.set_menu(GameState.active_menu())
	refresh_helper()


func _init_staff() -> void:
	workers = [helper]
	for i in range(1, GameState.crew.NAMES.size()):
		var member = preload("res://actors/helper/helper.tscn").instantiate()
		member.role = i
		member.name = "Staff%d" % i
		member.position = Vector2(224 + i * 128, 800)
		add_child(member)
		workers.append(member)


func refresh_helper() -> void:
	for member in workers:
		if RunMode.flavor.playing and RunMode.flavor.has(17):
			member.speed = 350
		member.set_active(not GameState.preparing and GameState.crew.left(member.role) > 0 and not Net.is_client())


## 由易到难：第 1 天只有薯条，汉堡那一整套台子连传送带都没摆出来。
## 必须走 set_enabled()：只把 visible 关掉，碰撞体还在，玩家照样能选中它。
func _apply_unlocks() -> void:
	var locked := GameState.locked_stations()
	for st in $Stations.get_children():
		if st is Station and String(st.name) != "Fryer2" \
				and not String(st.name).begins_with("DeliveryZone"):
			st.set_enabled(not locked.has(String(st.name)))
	# 旧档里可能把已购台子放到尚未购买的机器预留位。新机器出现时给它找空格。
	var used := {}
	for fixed in [true, false]:
		for st in $Stations.get_children():
			if not st is Station or not st.visible or st.mode == Station.Mode.DELIVER:
				continue
			if GameState.station_cells.has(String(st.name)) != fixed:
				continue
			var cell: Vector2i = actions.GRID.cell_of(st.global_position)
			if used.has(cell) or not KitchenPlan.usable(cell, GameState.kitchen_plan, $Split.is_active()):
				actions.park_station(st)
				cell = actions.GRID.cell_of(st.global_position)
			used[cell] = true
	# 取餐口随天数多开，和菜谱解锁是两回事
	_apply_windows()


func _apply_windows() -> void:
	var open: Array = orders.active_zones()
	for z in ZONE_NAMES.size():
		var st := $Stations.get_node_or_null(ZONE_NAMES[z]) as Station
		if st:
			st.set_enabled(open.has(z))
	_refresh_zone_badges()


## HUD 的"开下一天"按钮和 R 键走同一套
## 生涯模式从第 2 天起：开张前先看一眼「今日价目表」（改不改随你，默认沿用昨天的价）
func next_day() -> void:
	if RunMode.is_career() and GameState.day_index >= 2 and _pricing == null:
		_open_pricing()
		return
	get_tree().paused = false
	get_tree().reload_current_scene()


## 开张前那一屏：今天的原料价 + 每道菜的价都能在 ±20% 里拨
func _open_pricing() -> void:
	# 停点：下次「继续营业」直接回到这张价目表
	GameState.stage = &"pricing"
	GameState.snap.clear()
	SaveManager.save_game()
	# 底下那层商店先藏起来，别让两张面板叠在一起
	if _shop and is_instance_valid(_shop):
		_shop.visible = false
	var layer := CanvasLayer.new()
	layer.name = "PricingLayer"
	layer.layer = 130
	# 打烊后整棵树是停的，这一屏必须自己动
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var p: Control = Control.new()
	p.name = "Pricing"
	p.set_script(preload("res://ui/pricing.gd"))
	p.set("main", self)
	layer.add_child(p)
	_pricing = p
	p.connect("closed", _on_pricing_closed)
	p.call("open")


func _on_pricing_closed() -> void:
	if _pricing and is_instance_valid(_pricing):
		_pricing.get_parent().queue_free()
	_pricing = null
	# 价目表关掉就回"营业中"（reload 后从新的一天开头开张）
	GameState.stage = &"day"
	GameState.snap.clear()
	SaveManager.save_game()
	get_tree().paused = false
	# 在信号回调里直接 reload 会把当前节点树撕掉，下一帧再动
	_reload_next.call_deferred()


func _reload_next() -> void:
	get_tree().reload_current_scene()


## 打烊后把世界停住：整棵树暂停（顾客 / 锅 / 玩家全停），
## 结算、商店、失败卡那几层自己是 PROCESS_MODE_ALWAYS，照样能点。
## 联机时不暂停整棵树——会把网络轮询一起停掉，只停玩家和顾客。
func _freeze_world(on: bool) -> void:
	if not Net.is_online():
		get_tree().paused = on
	var p := get_node_or_null("Player")
	if p:
		p.set_physics_process(not on)
		p.set_process(not on)


## 顶上那行计时条的字：生涯写"第 N 天 · 第 C 章 名字 · S 秒"，其它模式写"模式名 · 章 · S 秒"
func _time_text(secs: int) -> String:
	var tail := ""
	var theme := get_node_or_null("Theme")
	if theme and theme.has_method("chapter_name"):
		tail = " · 第 %d 章 %s" % [theme.chapter, theme.chapter_name()]
	if RunMode.is_career():
		return "第 %d 天%s · %d 秒" % [GameState.day_index, tail, secs]
	return "%s%s · %d 秒" % [RunMode.title(), tail, secs]


func refresh_clock() -> void:
	if service_plan:
		hud.set_time(clampf(float(GameState.day_revenue)/maxi(1,service_quota),0,1),"营业额 ¥%d / %d"%[GameState.day_revenue,service_quota])
		return
	if RunMode.is_career() and time_left <= STOP_ORDERS:
		if grace_left > 0:
			hud.set_time(grace_left / GRACE, "最后出餐 · %d 秒" % ceili(grace_left))
		else:
			hud.set_time(time_left / STOP_ORDERS, "停止接单 · %d 秒" % ceili(time_left))
	elif RunMode.is_career() and time_left <= LAST_CALL:
		hud.set_time(time_left / day_duration, "还有 %d 秒停单" % ceili(time_left - STOP_ORDERS))
	else:
		hud.set_time(time_left / maxf(day_duration, 0.01), _time_text(ceili(time_left)))


func _advance_clock(delta: float) -> void:
	var before := time_left
	time_left = maxf(time_left - delta, 0.0)
	if service_plan:
		refresh_clock()
		return
	if RunMode.is_career():
		if before > LAST_CALL and time_left <= LAST_CALL:
			EventBus.toast.emit("即将停止接单，打烊后还可补送 20 秒")
		if time_left <= 0 and orders.customers:
			if before > 0:
				grace_left = GRACE
			grace_left = maxf(0, grace_left - maxf(delta - before, 0.0))
	refresh_clock()
	if time_left <= 0 and (grace_left <= 0 or orders.customers.is_empty()):
		_end_day()


func begin_business() -> void:
	if not GameState.preparing or not running or get_tree().paused:
		return
	if actions.carried:
		EventBus.toast.emit("放好手里的工位，再开张")
		return
	GameState.preparing = false
	refresh_helper()
	hud.desk._captions()
	# 重新开张保留刚摆好的工位，不回到布置前。
	GameState.snap = _build_snapshot()
	GameState.snap.erase("opening")
	_remember_opening()
	SaveManager.save_game()


func _process(delta: float) -> void:
	if running and coop.lesson>0:
		if Net.is_host():
			coop.lesson = 0.0 if coop.openings and coop.passes else maxf(0,coop.lesson-delta)
		hud.set_time(coop.lesson/12.0,"双人热身 · %d 秒后开张"%ceili(coop.lesson))
		return
	if GameState.preparing and running:
		hud.set_time(1, "布置中 · 搬好后点开张")
		return
	# 客户端：时间和顾客都由房主算，自己这边只负责"我在哪、我按了什么"
	if Net.is_client():
		return
	if not RunMode.is_career():
		if running:
			RunMode.challenge.tick(self,delta)
		return
	if shift_failed: return
	if not running:
		if Input.is_action_just_pressed("restart"):
			next_day()
		return

	_advance_clock(delta)
	if not running: return
	GameState.life.tick(self, time_left, delta)
	snacks.tick(self, delta)
	if service_plan:
		_tick_service()
		if not running: return
	else:
		# 旧版营业中的断点沿用开局时的规则，当晚结账后再切换。
		_spawn_cooldown -= delta
		if time_left>STOP_ORDERS:
			if _feast_due() and orders.can_spawn():
				orders.spawn()
				_spawn_cooldown = _interval_now()
			elif _spawn_cooldown<=0:
				orders.admit(_feast_due(8))
				_spawn_cooldown = _interval_now()
		hud.set_forecast(GameState.life.headline(time_left))
	_tick_helper(delta)
	hud.set_special(GameState.special_line())
	_auto_save_t -= delta
	if _auto_save_t <= 0.0:
		_auto_save_t = 2.0
		SaveManager.save_game()


func _plan_shift() -> void:
	var snap: Dictionary = GameState.snap
	if snap.has("t") and not snap.get("service_menu",[]):
		day_duration = 120.0
		return
	var difficulty := clampi(GameState.day_index-1,0,35)
	service_count = 20+roundi(30.0*difficulty/35.0)
	day_duration = minf(580,service_count*11+32)
	service_menu = snap.get("service_menu",[]).duplicate()
	if not service_menu:
		for it in GameState.active_menu():
			if GameState.can_cook(it.id): service_menu.append(String(it.id))
	if not service_menu: service_menu = ["fries"]
	var spec := {"orders":service_count,"menu":service_menu,"phases":["shop"],"goal":"serve",
		"patience":44,"span":day_duration-30}
	service_plan = preload("res://core/campaign/rush.gd").new()
	service_plan.build(difficulty,spec,GameState.life.calendar_seed+GameState.day_index)
	# 预订和熟客可能改菜。开门时按原菜单折算并固定目标，折扣、经营策略不再改变门槛。
	var base := 0
	for row in service_plan.batches[0].slice(1):
		for id in String(row[1]).split(" "):
			base += StationLibrary.find_item(id).price
	service_quota = int(snap.get("service_quota",maxi(1,roundi(base*lerpf(0.65,0.87,difficulty/35.0)))))


func _feast_due(soon := 0.0) -> bool:
	return GameState.life.serial>=3 and GameState.journey.next_course(GameState.day_index,time_left,soon)>=0


func _tick_service() -> void:
	var n := GameState.life.serial
	var elapsed := day_duration-time_left
	var row: Array = service_plan.batches[0]
	var current: Dictionary = service_plan.meals[row[clampi(n,1,service_count)][3]]
	var caption := "%s · 处理 %d/%d · 跑单 %d"%[current.title,GameState.orders_done+GameState.orders_lost,service_count,GameState.orders_lost]
	for meal in service_plan.meals:
		if meal.first<=n or meal.start+1.2-elapsed>8.0: continue
		caption = "%s将至 · %d 单 · 主菜%s"%[meal.title,meal.size,StationLibrary.find_item(meal.main).display_name]
		if service_alert!=meal.first:
			service_alert = meal.first
			EventBus.toast.emit(caption)
			Sfx.play(&"ping",-10.0)
		break
	wave_caption = caption
	hud.set_forecast(caption)
	# 拼桌和压轴替换下一张普通单，给预约留位，仍受总单数限制。
	if n<service_count and orders.can_spawn():
		if _feast_due():
			orders.spawn()
		elif elapsed>=float(row[n+1][0])+1.2:
			orders.admit(_feast_due(8))
	if GameState.orders_done+GameState.orders_lost>=service_count and orders.customers.is_empty():
		_end_day()


func _retry_home() -> void:
	SaveManager.snapshot_provider = Callable()
	GameState.from_dict(morning.duplicate(true))
	GameState.stage = &"day"
	_back_to_menu()


func _failed_shift() -> void:
	shift_failed = true
	var layer := CanvasLayer.new()
	layer.layer = 151
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var center := CenterContainer.new()
	layer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var style := preload("res://ui/ledger_style.gd")
	style.board(panel,22,true)
	var col := VBoxContainer.new()
	panel.add_child(col)
	var label := Label.new()
	col.add_child(label)
	style.heading(label)
	label.text = "第 %d 天 · 营业额还差 ¥%d"%[opened_day,maxi(0,service_quota-GameState.day_revenue)]
	var detail := Label.new()
	col.add_child(detail)
	detail.add_theme_color_override("font_color",style.INK)
	detail.text = "营业额 ¥%d / %d · 送达 %d · 跑单 %d\n重试恢复开门时的资金、库存和摆位。"%[GameState.day_revenue,service_quota,GameState.orders_done,GameState.orders_lost]
	for option in [["重试今天",restart_shift],["回主菜单",_retry_home]]:
		var b := Button.new()
		col.add_child(b)
		style.button(b)
		b.text = option[0]
		b.pressed.connect(option[1])
	col.get_child(2).grab_focus()


func _tick_helper(delta: float) -> void:
	for member in workers:
		if GameState.crew.work(member.role, delta):
			member.set_active(false)
			EventBus.toast.emit("%s下班了" % GameState.crew.NAMES[member.role])


func _interval_now() -> float:
	var t := 0.0
	if RunMode.end_by_clock():
		t = 1.0 - time_left / maxf(day_duration, 0.01)
	else:
		# 没时钟就按"已经接待了多少人"往前推
		t = clampf(float(GameState.orders_done + GameState.orders_lost) / 14.0, 0.0, 1.0)
	# 定价整体偏高 → 街上愿意进店的人少（间隔拉长）；整体偏低 → 人多（间隔缩短）。
	# 口碑另算一层：评分高的店本来就有人排队，评分差的连路过的都少（GameState.rating_flow）
	# 下限从 1.2 放到 0.9，不然降价日"人多"这个手感会被这条下限吃光。
	return maxf(lerpf(spawn_interval.x, spawn_interval.y, t) * _chapter_spawn()
		/ maxf(GameState.flow_mul() * GameState.life.flow(time_left) * GameState.plan.flow() * GameState.district.flow(), 0.1) / maxf(GameState.rating_flow(), 0.1), 0.9)


## 这一章客人来的快慢（老巷稀、美食节挤）。只在生涯里跟着章节走，其它模式自己定节奏
func _chapter_spawn() -> float:
	if not RunMode.is_career():
		return 1.0
	var th := get_node_or_null("Theme")
	if th and th.has_method("chapter_name"):
		return float(th.tuning(th.chapter).get("spawn", 1.0))
	return 1.0


## 出餐口挂号牌：①②③三个小圆，颜色和客人气泡上的一致——站在哪个口，抬头就能对上人
func _setup_zone_badges() -> void:
	for z in ZONE_NAMES.size():
		var n: String = ZONE_NAMES[z]
		var st := $Stations.get_node_or_null(n)
		if st == null:
			continue
		var plate := Panel.new()
		# 挂在台子的厨房这一侧（朝下），不挂在街景那一侧——客人正好站在口后面，挂上面会被他们挡住
		plate.position = Vector2(-17, 16)
		plate.size = Vector2(34, 34)
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = GameState.zone_color(z)
		sb.border_color = Color(0.99, 0.97, 0.92, 0.95)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(17)
		sb.shadow_color = Color(0.2, 0.12, 0.05, 0.35)
		sb.shadow_size = 3
		plate.add_theme_stylebox_override("panel", sb)
		var lb := Label.new()
		lb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		lb.text = str(z + 1)
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.add_theme_font_size_override("font_size", 18)
		lb.add_theme_color_override("font_color", Color(1, 1, 1, 1))
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_child(lb)
		st.add_child(plate)
		# 这个口今天开不开：关着的口把牌子压暗，玩家一眼知道"这口先别送"
		plate.name = "ZoneBadge"


## 每天开门按章节亮/暗对应的号牌（口数是跟着章节开的）
func _refresh_zone_badges() -> void:
	var open: Array = orders.active_zones()
	for z in ZONE_NAMES.size():
		var n: String = ZONE_NAMES[z]
		var st := $Stations.get_node_or_null(n)
		if st == null:
			continue
		var p := st.get_node_or_null("ZoneBadge") as Control
		if p == null:
			continue
		var on: bool = open.has(z)
		p.visible = true
		p.modulate = Color(1, 1, 1, 1) if on else Color(0.62, 0.58, 0.55, 0.55)


## 这个工位是几号出餐口（①左 ②中 ③右；不是出餐口返回 -1）
func _zone_of_station(st: Station) -> int:
	if st == null:
		return -1
	return ZONE_NAMES.find(String(st.name))


func _on_delivered(item: ItemDef, source: Station = null) -> void:
	var zone := _zone_of_station(source)
	var st: Station = source if source else delivery
	var marked := GameState.hand_dirty_marked and GameState.hand == null
	if orders.try_deliver(item, zone, coop.actor != 0):
		if item.on_plate and not marked:
			st.dirty = mini(st.dirty + 1, st.DIRTY_MAX)
			st._refresh()
		return
	# 有人在等这道菜，只是站错了口：菜退回手上、扣小分，客人继续等
	if orders.has_order_for(item):
		for guest in orders.customers:
			if guest.wants(item):
				guest.ticket.mistake = true
				break
		if GameState.hand == null:
			GameState.pick(item)
			GameState.hand_dirty_marked = marked
		var drop2 := GameState.rating_on_misroute()
		var want: int = orders.zone_for(item)
		EventBus.toast.emit("送错口了，这单该走%s「%s」" % [orders.zone_label(want), item.display_name]
			+ ("　口碑 %.2f★" % drop2 if drop2 < -0.001 else ""))
		Sfx.play(&"lost", -14.0, 1.12)
		return
	if not item.serving.is_empty() and orders.has_order_for(StationLibrary.find_item(item.id)):
		if not GameState.hand:
			GameState.pick(item)
		EventBus.toast.emit("这份" + item.display_name + "口味不符，已退回。请核对小票或重新取料。")
		return
	# 没人点这单：成品退不回来（已经出餐了），但带盘的菜得把盘子还回去
	if item.on_plate and not marked:
		GameState.add_plate()
	GameState.ledger.add_count("discarded", item.display_name)
	# 做错菜也算丢脸：端出去一盘没人要的东西，比跑单轻一点（-0.08★）
	var drop := GameState.rating_on_wrong()
	EventBus.toast.emit("没人点「%s」" % item.display_name
		+ ("　口碑 %.2f★" % drop if drop < -0.001 else ""))


func _end_day() -> void:
	if _settled or Net.is_client():
		return
	_settled = true
	running = false
	if handover_button:
		handover_button.hide()
	# 提前打烊和缓冲超时走同一笔账。先记未交的整单，再冻结动画和统计评分。
	if RunMode.is_career():
		orders.account_unfinished()
	if hud.desk and hud.desk.receipt.visible:
		hud.desk.receipt.close()
	orders.freeze_all()
	_freeze_world(true)
	if not RunMode.is_career():
		RunMode.challenge.settle(self)
		return
	if service_plan and (GameState.day_revenue<service_quota or GameState.orders_done+GameState.orders_lost<service_count):
		_failed_shift()
		return
	var done: int = GameState.orders_done
	var avg_wait := GameState.wait_total / float(done) if done > 0 else 0.0
	# 收摊时按今天的成交率再挪一下口碑（好日子加分、烂日子扣分），然后连"今天一共变了多少"一起报
	var service: Dictionary = orders.pack_service()
	service["quality"] = GameState.service_score(done, GameState.orders_lost, avg_wait)
	GameState.rating_on_day_end(done, GameState.orders_lost, service.quality)
	var stats := {
		"revenue": GameState.day_revenue,
		"done": done, "service": service,
		"lost": GameState.orders_lost,
		"wrong": GameState.orders_wrong,
		"avg_wait": avg_wait,
		"money": GameState.money,
		"rating": GameState.rating,
		"rating_delta": GameState.rating_day_delta,
		# 奖励（第 57 轮）：小费已经算在 revenue 里，这两项只是给结算卡报得出来
		"tips": GameState.day_tips,
		"fast": GameState.fast_served,
		"combo": GameState.combo,
		"news": GameState.life.news.duplicate(),
	}
	if Net.is_host():
		stats["coop"] = coop.summary()
	_fade_ambience(-60.0, 1.6)
	Sfx.play(&"shutter", -10.0)
	Sfx.score.evening()
	EventBus.day_ended.emit(stats)

	# 跟房东结账：租金每天都要交，税每 7 天按这一周的营业额结一次。
	# 先记账再扣钱——交不上就是这一摊的终点，不再进商店。
	stats["branches"] = GameState.district.settle(1.0 - time_left / maxf(day_duration, 1), service.quality, service.personal)
	service["support"] = GameState.district.support
	GameState.week_revenue += GameState.day_revenue
	var rent: int = GameState.rent_for()
	var tax: int = GameState.tax_today()
	stats["rent"] = rent
	stats["tax"] = tax
	if not GameState.pay_bills(rent, tax):
		GameState.failed = true
		GameState.fail_reason = "今天要交租金 ¥%d%s，手上只有 ¥%d" % [
			rent, ("、本周税 ¥%d" % tax) if tax > 0 else "", GameState.money]
		Sfx.play(&"lost", -4.0, 0.86)
		print("[fail] ", GameState.fail_reason)
		_show_game_over(rent, tax)
		return
	# 特殊日：交完租金才算赏钱——这笔钱不能拿来救急交租，否则"故意压着不交"就成了套路
	var sp := GameState.settle_special(done, GameState.orders_lost, GameState.orders_wrong, GameState.day_revenue)
	if not sp.is_empty():
		stats["special"] = sp
		if bool(sp["ok"]):
			Sfx.play(&"coin", -8.0, 0.95)
			EventBus.toast.emit("「%s」达成，赏钱 ¥%d" % [String(sp["title"]), int(sp["reward"])])
		else:
			EventBus.toast.emit("「%s」没达成，口碑掉了一点" % String(sp["title"]))
	GameState.journey.close(stats)
	stats["money"] = GameState.money
	for member in workers:
		member.set_active(false)
	snacks.clear_unsold()
	var accounts := GameState.ledger.summary(GameState.day_revenue, rent, tax, GameState.money)
	stats["accounts"] = accounts
	stats["net"] = int(accounts.profit)
	# 特殊日可能改了口碑（没达成 -0.05★）：结算卡上那两个数要按最终值重取一次
	stats["rating"] = GameState.rating
	stats["rating_delta"] = GameState.rating_day_delta

	# 结算卡上那两句话要的数据：今天卖得最好的一道、比昨天多赚/少赚多少
	stats["best"] = GameState.best_dish()
	stats["prev_net"] = GameState.prev_net
	stats["has_prev"] = GameState.has_prev_net
	GameState.prev_net = int(stats["net"])
	GameState.has_prev_net = true

	if GameState.day_revenue > GameState.best_revenue:
		GameState.best_revenue = GameState.day_revenue
	# 长线账本：主菜单的「经营记录」读的就是这三个
	GameState.total_revenue += GameState.day_revenue
	GameState.orders_total += done
	GameState.days_played += 1
	GameState.day_index += 1
	GameState.ledger.next_day(GameState.money)
	GameState.plan.turnover(GameState.day_index)
	GameState.sync_menu()
	# 打烊后统一回收盘子，免得重载场景丢失窗口里的脏盘。
	GameState.plates_clean = GameState.START_PLATES
	GameState.clear_hand()
	# 打烊商店是"为明天备料"，所以这时候就把明天的原料价摇出来，玩家看到的就是明天的价
	GameState.roll_market()
	# 断点：这一屏挂着的时候退出，下次回来还是它
	GameState.stage = &"result"
	GameState.day_stats = stats.duplicate(true)
	GameState.snap.clear()
	hud.hide_result()
	SaveManager.save_game()
	# 打烊的收尾：天暗下来、灯一盏盏灭（这一层自己动，不受暂停影响）
	var kl := get_node_or_null("KitchenLight")
	if kl and kl.has_method("closing"):
		kl.call_deferred("closing")

	# 两段式：先把今天这一天的账摆出来，玩家看过再点「进商店」
	_show_day_result(stats)
	if kl and kl.has_signal("lights_out") and _day_result:
		kl.connect("lights_out", _day_result.stamped, CONNECT_ONE_SHOT)
	if OS.is_debug_build():
		print("[day] ", stats)


## 生涯模式的打烊第一屏：今天的账。看完了才进商店（后面那屏才是买卖）。
func _show_day_result(stats: Dictionary) -> void:
	# 断点：只要这一屏挂着，"继续营业"就回到这一屏（跨进程都得在）
	GameState.stage = &"result"
	GameState.day_stats = stats.duplicate(true)
	GameState.snap.clear()
	if _day_result and is_instance_valid(_day_result):
		_day_result.get_parent().queue_free()
	if _shop and is_instance_valid(_shop):
		_shop.queue_free()
	var layer := CanvasLayer.new()
	layer.name = "DayResultLayer"
	layer.layer = 124
	# 打烊时整棵树是暂停的，这一层得自己动，不然按钮点不动
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var card := Control.new()
	card.name = "DayResult"
	card.set_script(preload("res://ui/day_result.gd"))
	card.set("main", self)
	layer.add_child(card)
	card.connect("shop_pressed", func(): _close_day_result(); _open_shop(stats))
	card.connect("shop_tab_pressed", func(tab: int): _close_day_result(); _open_shop_tab(stats, tab))
	card.connect("menu_pressed", _back_to_menu)
	_day_result = card
	card.call("open", stats)


func _close_day_result() -> void:
	if _day_result and is_instance_valid(_day_result):
		_day_result.get_parent().queue_free()
	_day_result = null


## 生涯模式的第二屏：商店里既有当日账，也有工位 / 配方 / 进货 / 人手四摊买卖，选完点「开第 N 天」。
func _open_shop(stats: Dictionary, tab := -1) -> void:
	_close_day_result()
	if _shop and is_instance_valid(_shop):
		_shop.queue_free()
	GameState.price_markup = 1.0
	_build_shop(stats, false, tab)


## 结算面板上那几颗「直接去…」：商店开在指定页签（0 工位 / 1 配方 / 2 进货 / 3 人手）
func _open_shop_tab(stats: Dictionary, tab: int) -> void:
	_close_day_result()
	if _shop and is_instance_valid(_shop):
		_shop.queue_free()
	GameState.price_markup = 1.0
	_build_shop(stats, false, tab)


## 商店里「收摊回主菜单」
func _back_to_menu() -> void:
	GameState.price_markup = 1.0
	Net.leave_room()
	SaveManager.save_game()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


## 营业中掀开商店：东西一律贵两成（打车去进货、供货商加班都得算钱），
## 买完点「继续营业」回去干活；这会儿时钟是停的，但账单不会因此少一分。
func open_shop_live() -> void:
	if not RunMode.is_career() or Net.is_client() or not running:
		return
	if _shop and is_instance_valid(_shop):
		return
	if pause_menu and pause_menu.visible:
		pause_menu.close()
	GameState.price_markup = 1.0 if GameState.preparing else GameState.PRICE_LIVE
	var stats := {
		"revenue": GameState.day_revenue,
		"done": GameState.orders_done,
		"lost": GameState.orders_lost,
		"avg_wait": GameState.wait_total / float(maxi(GameState.orders_done, 1)),
		"money": GameState.money,
	}
	_build_shop(stats, true)
	_set_shop_pause(true)


func _build_shop(stats: Dictionary, live: bool, tab := -1) -> void:
	# 打烊后那一屏才算"停点"：营业中掀起来的不记，关掉就回去了
	if not live:
		GameState.stage = &"shop"
		GameState.day_stats = stats.duplicate(true)
		GameState.shop_tab = clampi(tab, 0, 8) if tab >= 0 else GameState.shop_tab
	var layer := CanvasLayer.new()
	layer.name = "ShopLayer"
	layer.layer = 125
	# 营业中掀商店时整棵树是停的；打烊后也是停的——商店永远得自己动
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var shop := Control.new()
	shop.name = "Shop"
	shop.set_script(preload("res://ui/shop.gd"))
	shop.set("main", self)
	layer.add_child(shop)
	shop.next_day_pressed.connect(_close_live_shop if live else next_day)
	shop.menu_pressed.connect(_back_to_menu)
	if live:
		shop.process_mode = Node.PROCESS_MODE_ALWAYS
		shop.resume_pressed.connect(_close_live_shop)
	_shop = shop
	shop.call("open", stats, live, tab)
	if not live:
		SaveManager.save_game()


## 营业中买东西要整棵树停住（时钟、顾客、锅都别动），关掉再放开
func _set_shop_pause(on: bool) -> void:
	if on:
		ScreenFit.release_inputs.emit()
	get_tree().paused = on
	var p := get_node_or_null("Player")
	if p:
		p.set_physics_process(not on)
		p.set_process(not on)


## 雇小工（按时计费）：商店的人手页和营业中的 HUD 按钮都弹这一张。
## 营业中弹出来会把世界停住——挑时长的时候时钟别偷偷跑、雇工也别偷偷扣秒
var _hire: Control = null


func open_hire() -> void:
	if _hire and is_instance_valid(_hire):
		return
	var live := running and not get_tree().paused and not Net.is_client()
	var layer := CanvasLayer.new()
	layer.name = "HireLayer"
	layer.layer = 145
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var h: Control = Control.new()
	h.name = "Hire"
	h.set_script(preload("res://ui/hire.gd"))
	h.set("main", self)
	h.set("live", live)
	layer.add_child(h)
	_hire = h
	h.connect("closed", _on_hire_closed)
	h.call("open")
	if live:
		_set_shop_pause(true)


func _on_hire_closed() -> void:
	var live := false
	if _hire and is_instance_valid(_hire):
		live = bool(_hire.get("live"))
		_hire.get_parent().queue_free()
	_hire = null
	refresh_helper()
	if live:
		_set_shop_pause(false)


## 「继续营业」：收掉面板、恢复原价、放开时间
func _close_live_shop() -> void:
	GameState.price_markup = 1.0
	if _shop and is_instance_valid(_shop):
		_shop.get_parent().queue_free()
	_shop = null
	_apply_upgrades()
	_set_shop_pause(false)


## 提前打烊：少赚点，但账单不等人。走的是和自然打烊完全一样的一套结账流程
func close_early() -> void:
	if service_plan and GameState.orders_done+GameState.orders_lost<service_count:
		EventBus.toast.emit("处理完 %d 单才能收摊，可在暂停页重试今天"%service_count)
		return
	if GameState.preparing or not running or Net.is_client():
		return
	if pause_menu and pause_menu.visible:
		pause_menu.close()
	Sfx.play(&"ui", -8.0, 0.94)
	EventBus.toast.emit("提前打烊，结账")
	_end_day()


## 付不出租金 / 税：这一摊开不下去了。给两条路——重新开一摊，或者回主菜单看看记录
func _show_game_over(rent: int, tax: int) -> void:
	running = false
	hud.hide_result()
	if _day_result and is_instance_valid(_day_result):
		_day_result.get_parent().queue_free()
		_day_result = null
	var layer := CanvasLayer.new()
	layer.name = "FailLayer"
	layer.layer = 135
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var card := Control.new()
	card.name = "GameOver"
	card.set_script(preload("res://ui/game_over.gd"))
	card.set("main", self)
	layer.add_child(card)
	card.connect("retry", _restart_run)
	card.connect("menu", _back_to_menu)
	# 这一摊到此为止：档在列表里标成"已倒闭"，留在那儿当记录，不再给继续
	SaveManager.save_game()
	SaveManager.mark_failed()
	card.call("open", rent, tax)


## 重新开一摊：新建一个档（旧的那个留作"已倒闭"记录），回到第 1 天
func _restart_run() -> void:
	SaveManager.new_run("solo")
	GameState.current_mode = "solo"
	SaveManager.save_game()
	get_tree().paused = false
	get_tree().reload_current_scene()
