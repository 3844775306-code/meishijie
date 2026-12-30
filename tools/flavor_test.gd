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
	print("OPS CHECKS ",checks," ISSUES ",issues)
	get_tree().quit(1 if issues else 0)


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
	check(main.shift_failed and GameState.day_index==1,"跑单不结算")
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
			for i in 5:
				r.tick(main,r.arrival(i)+0.1-r.elapsed)
				main.orders.customers[0]._leave(false)
				r.tick(main,0.01)
				check(r.ended==(i==4),"无尽第五次结束")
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
