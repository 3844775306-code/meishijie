extends Node
const Pilot := preload("res://tools/campaign_pilot.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
const Round := preload("res://core/street_round.gd")
var issues := 0
var checks := 0
var f = RunMode.flavor

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	go.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		issues += 1
		push_error(label)

func go() -> void:
	if not SaveManager.data_root.begins_with("res://.cache/"):
		get_tree().quit(2)
		return
	if "--turnover" in OS.get_cmdline_user_args():
		await cloud_bill(OS.get_cmdline_user_args()[-1])
		get_tree().quit(1 if issues else 0)
		return
	if "--ai" in OS.get_cmdline_user_args():
		balance()
		get_tree().quit(1 if issues else 0)
		return
	var id := SaveManager.new_run()
	var prior := FileAccess.get_file_as_string(SaveManager.path_of(id))
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	menu._flavor()
	var view = menu._popup_card
	view.fresh()
	f.state.key = 457
	f.next_event()
	f.save()
	for size in [Vector2(667,375),Vector2(844,390),Vector2(390,844),Vector2(1280,960)]:
		ScreenFit.canvas = size * maxf(1280.0 / size.x,960.0 / size.y)
		ScreenFit.measure(size,Vector4.ZERO)
		for tab in [-1,0,1,2]:
			if tab<0:
				menu._flavor()
			else:
				menu._flavor(true)
				menu._popup_card.collection(tab)
			menu._layout()
			for frame in 5:
				await get_tree().process_frame
			check(menu._popup_card.size.x<=ScreenFit.safe.size.x/ScreenFit.unit and menu._popup_card.size.y<=ScreenFit.safe.size.y/ScreenFit.unit,"overflow "+str(size)+" "+str(tab))
	menu.queue_free()
	await get_tree().process_frame
	RunMode.album.ensure()
	RunMode.album.data.chef = 3
	var old = RunMode.campaign.records.duplicate(true)
	for kind in ["daily","flavor"]:
		RunMode.challenge = Round.new()
		RunMode.challenge.begin(kind,{"seed":0})
		var level = load("res://scenes/campaign.tscn").instantiate()
		add_child(level)
		check(level.state=="edit" and level.side_mode==kind,"独立布置 "+kind)
		level._launch(false)
		for frame in 4: await get_tree().process_frame
		check(level.deck.walking_sheet == RunMode.album.chef_sheet(3) and level.deck.tray_sheet == RunMode.album.chef_sheet(3,true),"闯关厨房穿戴 "+kind)
		check(level.service.orders.total>=20,"订单量")
		level.service.orders.fail("测试超时")
		level.service.tick(0.02)
		level._end()
		check(level.dialog=="lost","失败提示")
		level._launch(true,0)
		check(level.deck.tray_sheet == RunMode.album.chef_sheet(3,true),"复练保留造型 "+kind)
		check(level.service.practice and level.service.orders.rush.meals.size()==1,"复练一波")
		level.queue_free()
		await get_tree().process_frame
	f.resume()
	check(f.day()==1 and f.state.life==2 and not f.state.offers and not f.state.total,"扣心重试不发奖")
	RunMode.challenge = Round.new()
	RunMode.challenge.begin("flavor",{})
	var pilot := Pilot.new()
	pilot.play(0,Plan.defaults(0),RunMode.challenge.rotation,-1,f.perks())
	check(pilot.game.state=="won","实际出餐")
	RunMode.challenge.finish_shift(pilot.game.orders,true)
	check(f.state.total>0 and f.state.offers and f.state.life==2,"获得天赋")
	f.choose(f.state.offers[0])
	f.resume()
	check(f.day()==2 and f.state.life>=2,"次日存档")
	check(FileAccess.get_file_as_string(SaveManager.path_of(id))==prior and RunMode.campaign.records==old,"主线生涯隔离")
	await shifts()
	mode_checks()
	print("OPS CHECKS ",checks," ISSUES ",issues)
	get_tree().quit(1 if issues else 0)


func mode_checks() -> void:
	var r := Round.new()
	r.mode = "rush"
	for i in 5:
		r.cycle = i
		r.new_batch()
		var pairs := 0
		for n in range(20*i+1,20*i+21): pairs += int(r.is_pair(n))
		check(pairs==6+i and r.dishes_for((i+1)*20).size()==(3 if i==4 else 2),"无尽第%d轮菜量"%(i+1))
	for day in r.THEMES.size():
		r.rotation = day
		var kitchen = preload("res://core/campaign/kitchen.gd").new()
		var stage: int = r.DAILY[day]
		kitchen.start(stage,Plan.defaults(stage),false,0,r.daily_perks())
		check(kitchen.boosts==r.daily_perks(),"每日主题复现")
	r.rotation = 1234
	var o := preload("res://core/campaign/orders.gd").new()
	o.sales = 460
	r.daily_result(o)
	o.sales = 300
	r.daily_result(o)
	check(r.daily_best(1234)==460 and r.daily_best(1235)==0,"当日个人纪录")
	var run := preload("res://core/flavor.gd").new()
	run.state = {"picks":[0,1,14,15,21,26,27,28,34,35],"event":20,"risk":false,"day":4,"key":44}
	var boosts := run.perks()
	check(boosts.walk==85 and boosts.patience==27 and boosts.sink==1.875 and boosts.fryer>1.8 and boosts.all>1.2,"天赋组合与热油夜市")
	run.delivery({"waited":20,"orders":[StationLibrary.find_item(&"fries"),StationLibrary.find_item(&"nuggets")]},[])
	check(run.premium==47,"双拼分红只计算一次")
	run.next_event()
	var ev := run.event()
	run.next_event()
	check(ev==run.event(),"重试不重抽事件")
	r = Round.new()
	r.co_op = true
	var guest := {"ticket":{"id":1,"server":1,"hands":[1]},"waited":30,"patience_max":40,"zone":0,"orders":[StationLibrary.find_item(&"fries")]}
	r.record(guest,true)
	r.elapsed = 7
	guest.zone = 1
	guest.ticket = {"id":2,"server":2,"hands":[1,2]}
	r.record(guest,true)
	check(r.joint==1 and r.revenue==38 and r.double_windows==1,"合做与双窗不重复发奖")
	r.elapsed = 8
	guest.zone = 0
	guest.ticket = {"id":3,"server":2,"hands":[2]}
	r.record(guest,true)
	check(r.joint==1 and r.revenue==52,"独自换窗无奖励")
	GameState.reset_run()
	GameState.stage = &"shop"
	GameState.money = 35000
	GameState.day_index = 21
	var journey = GameState.journey
	check(not journey.invest("lounge"),"早期不扣款")
	GameState.day_index = 38
	for id in ["lounge","express","workshop"]:
		check(journey.invest(id) and not journey.invest(id),"投资一次 "+id)
	check(GameState.money==5000 and GameState.tip_fast(20)==GameState.speedy_tip(20)+6,"后期投入与快单收益")


func shifts() -> void:
	RunMode.challenge = Round.new()
	SaveManager.new_run()
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.set_process(false)
	check(main.service_count==20 and main.day_duration<=600,"营业 20 单")
	main._process(1.3)
	check(main.orders.customers.size()==1,"开张来客")
	check(not main.orders.decline(main.orders.customers[0]),"不能婉拒跳过订单")
	var guest = main.orders.customers[0]
	check(guest.ticket.manual and not main.orders.try_deliver(guest.orders[0],guest.zone,false),"员工不能代送亲送单")
	main.orders.customers[0]._leave(false)
	main._process(0.1)
	check(not main.shift_failed and main.running and GameState.day_index==1,"跑单继续营业")
	for i in 19:
		main._process(50)
		if main.orders.customers: main.orders.customers[0]._leave(false)
	main._process(0.1)
	check(main.shift_failed and GameState.orders_lost==20,"整批收入不足才重试")
	var cash: int = main.morning.money
	GameState.money = 0
	GameState.stock[&"potato"] = 0
	check(main.restart_shift(),"重开当天")
	check(GameState.money==cash and GameState.stock_of(&"potato")==GameState.START_STOCK and not GameState.orders_lost,"恢复开局")
	get_tree().paused = false
	# 阻止测试用厨房刷新测试场景本身。
	main.free()
	await get_tree().process_frame
	for kind in ["rush","tour"]:
		RunMode.challenge = Round.new()
		var r = RunMode.challenge
		r.begin(kind,{"map":2,"drill":3} if kind=="tour" else {})
		main = load("res://scenes/main.tscn").instantiate()
		add_child(main)
		main.set_process(false)
		var chef = main.get_node("Player/ClayActor")
		check(chef.walking_sheet==RunMode.album.chef_sheet(3) and chef.tray_sheet==RunMode.album.chef_sheet(3,true),"独立厨房穿戴 "+kind)
		check(main.get_node("Stations/Wok").visible and main.get_node("Stations/DrinkMachine").visible,"设备可用 "+kind)
		if kind=="tour":
			r.tick(main,1.3)
			check(r.serial==14 and main.orders.customers[0].orders.size()==2,"练习晚市")
		else:
			for i in 20:
				r.tick(main,r.arrival(i)+0.1-r.elapsed)
				main.orders.customers[0]._leave(false)
				r.tick(main,0.01)
				check(r.ended==(i==19),"无尽本轮结束才判定")
		get_tree().paused = false
		main.queue_free()
		await get_tree().process_frame


func balance() -> void:
	var cache := {}
	f.fresh()
	f.state.key = 457
	for mode in ["daily","flavor"]:
		for n in Round.DAILY.size():
			var won := 0
			var level: int = Round.DAILY[n]
			var perks := {}
			if mode=="flavor":
				f.state.day = 1+n*2
				f.next_event()
				perks = f.perks()
				level = f.stage_index(false)
			cache.clear()
			for k in 20:
				var bot := Pilot.new()
				bot.cache = cache
				bot.compressed = true
				if mode=="flavor":
					f.state.key = 457+k
					f.next_event()
					perks = f.perks()
				bot.play(level,Plan.defaults(level),n+12*k if mode=="daily" else 457+k,k+200,perks)
				if mode=="flavor" and k==0: print("REFERENCE ",level+1," ",bot.game.orders.failure," ",bot.game.orders.now," ",bot.game.orders.served)
				check(not bot.error and bot.game.state in ["won","lost"],"路线 "+bot.summary())
				if bot.game.state=="won": won+=1
			print("OPS AI ",mode," ",level+1," ",won,"/20")
	print("OPS AI END ",checks," ",issues)

# 只连接本机。复用实际开单、交付、过期及 HTTP 客户端，等待真实墙钟到达结算时刻。
func cloud_bill(kind: String) -> void:
	var api := RunMode.cloud
	if api.endpoint!=api.DEFAULT_URL or kind not in ["daily","rush","flavor"]:
		check(false,"仅本机")
		return
	var rng := Crypto.new()
	var account := await api.login(rng.generate_random_bytes(12).hex_encode()+"@example.com",rng.generate_random_bytes(16).hex_encode(),true,false)
	if not account.has("uid"):
		check(false,"本机登录失败")
		return
	var session := await api.street_request("start",{"mode":kind,"stage":0})
	if not session.has("ticket"):
		check(false,"开始挑战失败 "+str(session.get("error","")))
		return
	var start := Time.get_ticks_msec()
	var events := []
	var seconds := 0.0
	var amount := 0
	if kind=="rush":
		var r := Round.new()
		RunMode.challenge = r
		r.begin(kind,{"seed":0})
		var main = load("res://scenes/main.tscn").instantiate()
		add_child(main)
		main.set_process(false)
		for i in 40:
			if main.orders.customers.size()>=9:
				var first = main.orders.customers.front()
				r.elapsed = maxf(r.elapsed,r.spawned[first.ticket.id]+first.patience_max)
				first._leave(false)
			r.tick(main,maxf(0.01,r.arrival(i)+0.05-r.elapsed))
			var c = main.orders.customers.back()
			if i<20 or i==21:
				for dish in c.orders: main.orders.try_deliver(dish,c.zone)
			for guest in main.orders.customers.duplicate():
				if r.elapsed-r.spawned[guest.ticket.id]>=guest.patience_max:
					guest._leave(false)
			r.tick(main,0.01)
		r.elapsed += 55
		for guest in main.orders.customers.duplicate(): guest._leave(false)
		r.tick(main,0.01)
		check(r.ended and r.cycle==1 and r.events.size()==40,"无尽第二轮结束")
		events = r.events
		seconds = r.elapsed
		amount = r.points()
		get_tree().paused = false
		main.free()
	else:
		var g := preload("res://core/campaign/kitchen.gd").new()
		var n: int = Round.DAILY[int(session.seed)%12] if kind=="daily" else 0
		g.start(n,Plan.defaults(n),false,(int(session.seed)/12)%2)
		for i in 5000:
			if g.state in ["won","lost"]: break
			g.tick(0.25)
			if g.state!="live": continue
			for t in g.orders.live.duplicate():
				if t.number==1: continue
				if t.number==8 and not g.orders.errors: g.orders.wrong()
				for id in t.need.duplicate(): g.orders.deliver(t.port,id,false,t.number)
		check(g.state=="won" and g.orders.missed==1,"漏单后达标")
		events = g.orders.audit
		amount = g.orders.earned()
		seconds = g.orders.now
	print("BILL ",kind," ",events.size()," ",amount," elapsed ",seconds)
	await get_tree().create_timer(maxf(0.1,seconds-(Time.get_ticks_msec()-start)/1000.0)).timeout
	var answer := await api.street_request("finish",{"mode":kind,"ticket":session.ticket,"elapsed":seconds,"events":events})
	print("SERVER ",kind," ",answer)
	check(answer.get("score")==amount and str(answer.get("board","")).begins_with("v10_"),"服务端复算营业额")
