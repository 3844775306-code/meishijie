extends RefCounted

var trip := -1
var paced_shift := false
var forecast := ""
var mode := ""
var ticket := ""
var rotation := 0
var elapsed := 0.0
const DAILY := [2,4,6,9,12,14,18,21,24,27,30,33]
# 一轮四个饭点。高峰内来客密集，波间可以回盘、备下一锅。
const TIMES := [1.2,7.0,13.0,19.0,30.0,34.0,38.0,42.0,46.0,50.0,62.0,69.0,76.0,87.0,90.0,93.0,96.0,99.0,102.0,105.0]
const START := [0,4,10,13,20]
const MEALS := ["早市","午市","午后","晚市"]
const PAIRS := [6,9,14,16,18,20]
var drill := -1
var joint := 0
var relay_passes := 0
var double_windows := 0
var prior_window := -1
var prior_time := -100.0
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
	if co_op: deadline = 210
	elif drill>=0:
		serial = START[drill]
		deadline = 60
	if mode=="flavor": rotation = int(RunMode.flavor.state.key)%1000
	GameState.reset_run()
	SaveManager.current_id = ""
	GameState.day_index = 19 if kind in ["tour","rush"] or (kind=="arena" and arena_version==8) else 7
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
	if mode=="flavor":
		RunMode.flavor.finish(orders,won)
		result = "今日收入 ¥%d · 领取天赋"%RunMode.flavor.last.earned if won else "扣 1 心 · 剩 %d 心"%RunMode.flavor.state.life
	elif not won:
		ended = false
		result = "零跑单并完成目标才能上榜"
	if won:
		RunMode.album.finished()
		if ticket:
			for row in orders.receipts:
				events.append(row.slice(0,4))
			RunMode.cloud.submit_service(mode,ticket,events,elapsed)
			result += " · 成绩同步中" if mode=="flavor" else ""
			if mode=="daily": result = "已交齐 · 正在同步今日成绩"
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
	var cycle := n/20
	var start := 0.0
	for i in mini(cycle,5): start += 120.0-i*12
	start += maxi(cycle-5,0)*60.0
	return start+TIMES[n%20]*maxf(0.5,1.0-0.1*cycle)


func preview(game) -> void:
	if drill>=0 or (mode!="rush" and serial>=20): return
	var next := arena_serial if mode=="arena" else serial
	while not START.has(next%20): next+=1
	if next>=20 and mode!="rush": return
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
	if mode=="tour":
		game.time_left = maxf(0,deadline-elapsed)
		game.refresh_clock()
		if (co_op and GameState.orders_lost>0) or elapsed>=deadline or (serial>=target() and game.orders.customers.is_empty()):
			if co_op and reason.is_empty():
				if GameState.orders_done<20: reason = "尚未交齐全部订单"
				elif joint<2: reason = "还需两人共同交齐至少 2 张拼单"
			game._end_day()
			return
	else:
		if GameState.orders_lost>=5:
			game._end_day()
			return
		game.hud.set_time(1.0-GameState.orders_lost/5.0,"晚高峰 · %d 秒 · 跑单 %d/5"%[elapsed,GameState.orders_lost])
	preview(game)
	if (mode=="rush" or serial<target()) and elapsed>=arrival(serial) and game.orders.can_spawn():
		if warned==serial:
			forecast = ""
			game.hud.set_forecast("")
		serial += 1
		wave = (serial-1)/20*4+meal_for((serial-1)%20)
		game.orders.spawn()
		for it in GameState.ingredients(): GameState.stock[it.id] = 99
	var tail := "合做 %d/2 · 零跑单"%joint if co_op else ("快单 %d"%fast if mode=="tour" else "%d 分"%points())
	game.hud.set_special("第 %d 波 · %s · 送达 %d · %s"%[wave+1,MEALS[wave%4],GameState.orders_done,tail])


func is_pair(n: int) -> bool:
	if mode=="arena" and arena_version!=8: return n%3==0
	var slot := (n-1)%20+1
	return PAIRS.has(slot) or (mode=="rush" and n>20 and slot in [3,8,12,15])


func order_for(c) -> void:
	var x := (serial*37+rotation*17+serial*serial*3)%11
	var fries := x<6
	var slot := (serial-1)%20+1
	var dishes: Array[ItemDef] = [StationLibrary.find_item(&"fries" if fries else &"nuggets")]
	if is_pair(serial):
		dishes.append(StationLibrary.find_item(&"nuggets" if fries else &"fries"))
	if (mode!="arena" or arena_version==8) and slot in [7,11,15,19]:
		dishes[0] = StationLibrary.find_item(&"cola" if slot==11 else &"tomato_egg_plated")
	if mode=="rush" and serial>40 and slot==20:
		dishes.append(StationLibrary.find_item(&"cola"))
	var patience := maxf(21.0,44.0-3*((serial-1)/20))+8*(dishes.size()-1)
	c.setup(dishes,Vector2(736,366),patience)
	if mode=="arena":
		c.patience_max = 45.0
		c.patience = 45.0
		c.bar.max_value = 45.0
		c.sync_patience_bar()
	c.set_ticket({"id":serial,"kind":0,"person":-1,"skin":x%3,"label":"普通客","scale":1.0,"paid":1.0,"claim":0,"hands":[]},true)


func points() -> int:
	return maxi(0,GameState.orders_done*100+fast*20-GameState.orders_lost*30)


func record(c, served: bool) -> void:
	if ended: return
	if mode=="arena":
		RunMode.arena.send("serve",{"id":int(c.ticket.id),"ok":served})
		return
	if mode=="rush" and events.size()>0 and GameState.orders_lost>=5: return
	var quick: bool = served and c.waited<=c.patience_max*0.5
	if quick: fast += 1
	if served and c.ticket.get("hands",[]).size()>1: joint += 1
	if served and co_op:
		if c.zone!=prior_window and elapsed-prior_time<=8:
			double_windows += 1
			EventBus.toast.emit("双窗接力 · 8 秒内两口出餐")
		prior_window = c.zone
		prior_time = elapsed
	if not served and reason.is_empty():
		last_missed = meal_for((int(c.ticket.id)-1)%20)
		reason = "%s · 第 %d 单超时"%[MEALS[meal_for((int(c.ticket.id)-1)%20)],c.ticket.id]
	events.append([int(c.ticket.id),snappedf(elapsed,0.001),int(served),int(quick)])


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
		RunMode.arena.send("relay",{"a":["finish",GameState.orders_done,GameState.orders_lost,elapsed,joint,fast,{"message":reason,"passes":relay_passes,"windows":double_windows}]})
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
	if co_op: detail.text += "\n合做 %d/2 单 · 传递 %d 次 · 双窗接力 %d 次"%[joint,relay_passes,double_windows]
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
