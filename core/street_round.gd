extends RefCounted

var trip := -1
var paced_shift := false
var forecast := ""
var mode := ""
var ticket := ""
var rotation := 0
var elapsed := 0.0
const DAILY := [2,4,6,9,12,14,18,21,24,27,30,33]
const THEMES := [
	["飞奔早市","移速 +45 · 挑战半数快单",{"walk":45}],
	["匠心慢跑","移速 −25、加工快 20% · 挑战 8 连",{"walk":-25,"all":1.2}],
	["旺火厨房","加工快 25%、烧焦加快 · 挑战零烧焦",{"all":1.25,"burn":1.4}],
	["错峰用电","32–47 秒加工减半 · 挑战零错单",{"outage":true}],
	["冲刺晚市","末 4 桌加工翻倍 · 挑战送达九成",{"late":true}]
]

static func today() -> int:
	return floori((Time.get_unix_time_from_system()+28800)/86400.0)


static func daily_difficulty(day: int) -> String:
	var level: int = DAILY[day%DAILY.size()]
	return "入门" if level<9 else "进阶" if level<21 else "高手"


static func daily_best(day: int) -> int:
	var path := SaveManager.data_root+"daily_best.json"
	if not FileAccess.file_exists(path): return 0
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary and data.get("day")==day: return int(data.get("amount",0))
	return 0


func daily_perks() -> Dictionary:
	var perks := {"all":1.0,"extend":0.0,"patience":0.0,"late":false,"outage":false}
	perks.merge(THEMES[rotation%THEMES.size()][2],true)
	return perks


func daily_result(o) -> String:
	var targets := [o.fast*2>=o.total,o.best_streak>=8,o.burned==0,o.errors==0,o.served*10>=o.total*9]
	var best := daily_best(rotation)
	var now: int = o.earned()
	if now>best and not SaveManager._write_file(SaveManager.data_root+"daily_best.json",{"day":rotation,"amount":now}):
		return "本机纪录保存失败"
	return "%s · %s · 本机最佳 ¥%d"%[THEMES[rotation%THEMES.size()][0],"挑战达成" if targets[rotation%THEMES.size()] else "挑战未达成",maxi(best,now)]

# 一轮四个饭点。高峰内来客密集，波间可以回盘、备下一锅。
const TIMES := [1.2,7.0,13.0,19.0,30.0,34.0,38.0,42.0,46.0,50.0,62.0,69.0,76.0,87.0,90.0,93.0,96.0,99.0,102.0,105.0]
const START := [0,4,10,13,20]
const MEALS := ["早市","午市","午后","晚市"]
const PAIRS := [6,9,14,16,18,20]
# 每轮先加一份拼单，等玩家适应双菜后再加三菜。与 street.js 的 v10 核账同步。
const EXTRA_PAIRS := [8,12,3,15]
var drill := -1
var joint := 0
var relay_passes := 0
var double_windows := 0
var prior_window := -1
var prior_time := -100.0
var prior_actor := 0
var contributions := ""
var fast := 0
var warned := -1
var reason := ""
var last_missed := -1
var co_op := false
var deadline := 120.0
var arena_version := 8
var arena_serial := 0
var serial := 0
var events := []
var wave := 0
var ended := false
var cycle := 0
var cycle_start := 0.0
var revenue := 0
var goal := 0
var banked := 0
var combo := 0
var mistakes := 0
var spawned := {}


func dishes_for(n: int) -> Array[ItemDef]:
	var fries := (n*37+rotation*17+n*n*3)%11<6
	var slot := (n-1)%20+1
	var dishes: Array[ItemDef] = [StationLibrary.find_item(&"fries" if fries else &"nuggets")]
	if is_pair(n):
		dishes.append(StationLibrary.find_item(&"nuggets" if fries else &"fries"))
	if (mode!="arena" or arena_version>=8) and slot in [7,11,15,19]:
		dishes[0] = StationLibrary.find_item(&"cola" if slot==11 else &"tomato_egg_plated")
	if mode=="rush" and n>80 and slot==20:
		dishes.append(StationLibrary.find_item(&"cola"))
	return dishes


func new_batch() -> void:
	cycle_start = elapsed
	revenue = 0
	combo = 0
	reason = ""
	var base := 0
	for n in range(cycle*20+1,cycle*20+21):
		for dish in dishes_for(n): base += dish.price
	goal = roundi(base*(90 if co_op else mini(108,70+cycle*3))/100.0)


func progress() -> String:
	return "第 %d 轮 · 营业额 ¥%d / %d"%[cycle+1,revenue,goal]


func begin(kind: String, session: Dictionary) -> void:
	mode = kind
	trip = int(session.get("map",-1))
	if trip<0 or trip>=KitchenPlan.journeys.size(): trip = -1
	if trip>=0: KitchenPlan.voyage(trip)
	ticket = session.get("ticket","")
	rotation = int(session.get("seed",0))
	co_op = mode=="tour" and Net.relay
	drill = int(session.get("drill",-1))
	arena_version = int(session.get("rules",8))
	if mode in ["tour","rush"]: new_batch()
	if co_op: deadline = 210
	elif drill>=0:
		serial = START[drill]
		deadline = 60
	if mode=="flavor" and not ticket: rotation = int(RunMode.flavor.state.key)%1000
	GameState.reset_run()
	SaveManager.current_id = ""
	GameState.day_index = 19 if kind in ["tour","rush"] or (kind=="arena" and arena_version>=8) else 7
	GameState.seen_tutorial = true
	GameState.stage = &"day"
	if kind=="flavor":
		RunMode.flavor.start()

func stage_index() -> int:
	if mode=="flavor": return RunMode.flavor.stage_index(RunMode.flavor.state.risk)
	return DAILY[posmod(rotation,DAILY.size())]


func finish_shift(orders, won: bool) -> String:
	if ended: return ""
	ended = true
	elapsed = orders.now
	GameState.orders_done = orders.served
	GameState.orders_lost = orders.missed
	var result := "练习不计入榜单"
	if mode=="daily" and won: result = daily_result(orders)
	if mode=="flavor":
		RunMode.flavor.finish(orders,won)
		result = "今日收入 ¥%d · 领取天赋"%RunMode.flavor.last.earned if won else "扣 1 心 · 剩 %d 心"%RunMode.flavor.state.life
	elif not won:
		ended = false
		result = "营业额达标即可上榜"
	if won:
		RunMode.album.finished()
		if ticket:
			events = orders.audit.duplicate(true)
			RunMode.cloud.submit_service(mode,ticket,events,elapsed)
			result += " · 成绩同步中" if mode=="flavor" else ""
	return result


static func meal_for(slot: int) -> int:
	for i in 4:
		if slot<START[i+1]: return i
	return 3


func target() -> int:
	return START[drill+1] if drill>=0 else 20


func arrival(n: int) -> float:
	if drill>=0: return TIMES[n]-TIMES[START[drill]]+1.2
	if mode=="tour": return TIMES[n]*(1.65 if co_op else 1.0)
	return cycle_start+TIMES[n%20]*maxf(0.5,1.0-(0.04 if mode=="rush" else 0.1)*cycle)


func preview(game) -> void:
	if drill>=0 or serial>=(cycle+1)*20: return
	var next := arena_serial if mode=="arena" else serial
	while not START.has(next%20): next+=1
	if next>=(cycle+1)*20: return
	var left := arrival(next)-elapsed
	if left<0 or left>8 or warned==next: return
	warned = next
	var m := meal_for(next%20)
	var pairs := 0
	for i in range(START[m],START[m+1]):
		pairs += int(is_pair(next/20*20+i+1))
	forecast = "%s · %d 单，含 %d 拼单"%[MEALS[m],START[m+1]-START[m],pairs]
	game.hud.set_forecast(forecast)
	EventBus.toast.emit("%d 秒后 · %s"%[ceili(left),forecast])
	Sfx.play(&"ping",-10.0)


func tick(game, delta: float) -> void:
	if ended: return
	if mode=="arena":
		RunMode.arena.tick(game,self)
		return
	elapsed += delta
	var end := target() if mode=="tour" else (cycle+1)*20
	if serial>=end and game.orders.customers.is_empty():
		if mode=="rush" and revenue>=goal:
			banked += revenue
			cycle += 1
			new_batch()
			end += 20
			EventBus.toast.emit("本轮达标！"+progress())
		else:
			if co_op or mode=="rush":
				reason = "本轮营业额还差 ¥%d"%(goal-revenue) if revenue<goal else ""
			game._end_day()
			return
	if mode=="rush" or co_op:
		game.hud.set_time(minf(1.0,float(revenue)/goal),progress())
	else:
		game.hud.set_time(float(serial)/target(),"练习 · 送达 %d · 跑单 %d"%[GameState.orders_done,GameState.orders_lost])
	preview(game)
	if serial<end and elapsed>=arrival(serial) and game.orders.can_spawn():
		if warned==serial:
			forecast = ""
			game.hud.set_forecast("")
		serial += 1
		wave = (serial-1)/20*4+meal_for((serial-1)%20)
		game.orders.spawn()
		for it in GameState.ingredients(): GameState.stock[it.id] = 99
	var tail := "配合 %d · %d 连"%[joint,combo] if co_op else ("快单 %d"%fast if mode=="tour" else "%d 分"%points())
	game.hud.set_special("第 %d 波 · %s · 送达 %d · %s"%[wave+1,MEALS[wave%4],GameState.orders_done,tail])


func is_pair(n: int) -> bool:
	if mode=="arena" and arena_version<8: return n%3==0
	var slot := (n-1)%20+1
	return PAIRS.has(slot) or (mode=="rush" and EXTRA_PAIRS.has(slot) and EXTRA_PAIRS.find(slot)<(n-1)/20)


func order_for(c) -> void:
	var x := (serial*37+rotation*17+serial*serial*3)%11
	var dishes := dishes_for(serial)
	spawned[serial] = elapsed
	var patience := maxf(21.0,44.0-(1.5 if mode=="rush" else 3.0)*((serial-1)/20))+8*(dishes.size()-1)
	c.setup(dishes,Vector2(736,366),patience)
	if mode in ["arena","rush"]:
		# 冲榜不吃店铺口碑、菜单定价的浮动。拼单每交一份仍由 Customer 加 5 秒。
		var bonus := 0.0
		for dish in dishes: bonus = maxf(bonus,dish.patience_bonus)
		var fixed := 45.0 if mode=="arena" else (patience+bonus)*(1.0+0.6*(dishes.size()-1))
		c.patience_max = fixed
		c.patience = fixed
		c.bar.max_value = fixed
		c.sync_patience_bar()
	c.set_ticket({"id":serial,"kind":0,"person":-1,"skin":x%3,"label":"普通客","scale":1.0,"paid":1.0,"claim":0,"hands":[]},true)


func points() -> int:
	return banked+revenue


func record(c, served: bool) -> void:
	if ended: return
	if mode=="arena":
		RunMode.arena.send("serve",{"id":int(c.ticket.id),"ok":served})
		return
	var quick: bool = served and c.waited<=c.patience_max*0.5
	if quick: fast += 1
	if mistakes!=GameState.orders_wrong:
		combo = 0
		mistakes = GameState.orders_wrong
	if served:
		var bill := 0
		for dish in c.orders: bill += dish.price
		combo += 1
		revenue += bill+GameState.streak_reward(combo)+(GameState.speedy_tip(bill) if quick else 0)
	else:
		combo = 0
	if served and co_op:
		var actor := int(c.ticket.get("server",0))
		var relay: bool = prior_actor>0 and actor>0 and actor!=prior_actor and c.zone!=prior_window and elapsed-prior_time<=8
		if relay: double_windows += 1
		if relay or c.ticket.get("hands",[]).size()>1:
			joint += 1
			revenue += 10
			c.ticket["assisted"] = true
			EventBus.toast.emit("双窗接力 +¥10" if relay else "合力出餐 +¥10")
		prior_actor = actor
		prior_window = c.zone
		prior_time = elapsed
	if not served:
		last_missed = meal_for((int(c.ticket.id)-1)%20)
	var id := int(c.ticket.id)
	events.append([id,snappedf(elapsed,0.001),int(quick),snappedf(spawned.get(id,0),0.001),int(served),mistakes])
	spawned.erase(id)


func repeat_drill(game) -> void:
	var session := {"map":trip,"seed":rotation,"drill":drill if drill>=0 else last_missed if last_missed>=0 else wave%4}
	RunMode.challenge = get_script().new()
	RunMode.challenge.begin("tour",session)
	game.get_tree().paused = false
	game.get_tree().reload_current_scene()


func settle(game) -> void:
	ended = true
	if mode=="tour" and Net.relay and Net.is_host():
		relay_passes = game.coop.passes
		for m in game.coop.members.values():
			contributions += "\n%s · 加工 %d · 出餐 %d · 传递 %d · 洗盘 %d"%[m.name,m.made,m.dishes,m.passes,m.wash]
		RunMode.arena.send("relay",{"a":["finish",GameState.orders_done,GameState.orders_lost,elapsed,joint,fast,{"message":reason,"revenue":revenue,"goal":goal,"passes":relay_passes,"windows":double_windows,"roles":contributions}]})
	if mode=="arena":
		RunMode.arena.settle(game)
		return
	if mode!="tour": RunMode.album.finished()
	var layer := CanvasLayer.new()
	layer.layer = 150
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	game.add_child(layer)
	var center := CenterContainer.new()
	layer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var style := preload("res://ui/ledger_style.gd")
	style.board(panel,22,true)
	var col := VBoxContainer.new()
	panel.add_child(col)
	var header := Label.new()
	col.add_child(header)
	header.text = "%s    %d 分" % [RunMode.title(),points()]
	if co_op: header.text = "合作过关" if reason.is_empty() else "合作未通过"
	style.heading(header)
	var detail := Label.new()
	col.add_child(detail)
	detail.add_theme_color_override("font_color",style.INK)
	detail.text = "送达 %d 单   ·   跑单 %d   ·   %d 秒" % [GameState.orders_done,GameState.orders_lost,elapsed]
	if co_op or mode=="rush": detail.text += "\n"+progress()
	if co_op: detail.text += "\n配合 %d 单 +¥%d · 其中双窗接力 %d 次"%[joint,joint*10,double_windows]+contributions
	var status := Label.new()
	col.add_child(status)
	status.add_theme_color_override("font_color",style.INK)
	status.custom_minimum_size.x = 280
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var back := Button.new()
	col.add_child(back)
	style.button(back,true)
	back.text = "回主菜单"
	back.pressed.connect(game._back_to_menu)
	if mode=="tour" and not co_op:
		var retry := Button.new()
		col.add_child(retry)
		style.button(retry)
		retry.text = "重练"+MEALS[last_missed if last_missed>=0 else wave%4]
		retry.pressed.connect(repeat_drill.bind(game))
	back.grab_focus()
	game.get_tree().paused = true
	if ticket.is_empty():
		status.text = reason if reason else ("快单 %d · 合作完成"%fast if co_op else "本局为练习，成绩不上榜")
		return
	back.disabled = true
	status.text = "正在核对成绩…"
	var result := await RunMode.cloud.street_request("finish",{"mode":mode,"ticket":ticket,"events":events,"elapsed":elapsed})
	if not is_instance_valid(status):
		return
	back.disabled = false
	back.grab_focus()
	status.text = result.get("error","已提交 · 榜单保留最高分")
	if result.has("score"):
		var old := int(RunMode.cloud.user.best)
		RunMode.cloud.user.best = maxi(old,GameState.orders_done)
		if old < 15 and GameState.orders_done >= 15:
			status.text += " · 解锁金牌掌勺"
		elif old < 5 and GameState.orders_done >= 5:
			status.text += " · 解锁街坊熟手"
