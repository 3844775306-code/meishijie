extends Node
const Book := preload("res://core/campaign/chapters.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
const Page := preload("res://ui/campaign/expedition.gd")
const Arrange := preload("res://core/campaign/arrange.gd")
const Passport := preload("res://core/campaign/passport.gd")
const Runner := preload("res://core/campaign/runner.gd")
const Kitchen := preload("res://core/campaign/kitchen.gd")
var errors := 0
var checks := 0


func check(ok: bool, context: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("CAMPAIGN FAIL ",context)


func _ready() -> void:
	if DisplayServer.get_name()!="headless" or not SaveManager.data_root.begins_with("res://.cache/"):
		get_tree().quit(2)
		return
	run.call_deferred()


func survey() -> void:
	for n in Book.STAGES.size():
		var g := Kitchen.new()
		g.start(n,Plan.defaults(n))
		var parts := PackedStringArray()
		for row in g.orders.rush.meals:
			parts.append("%s:%d+%d+%d"%[row.title,row.size,row.pairs,row.triples])
		print("LEVEL ",n+1," ",g.orders.total," bills ",g.orders.rush.items," dishes "," ".join(parts))
		var stage: Dictionary = Book.STAGES[n]
		var preview := []
		for m in g.orders.rush.meals:
			preview.append([m.clock,m.title,roundi(m.start),m.size,m.pairs,m.triples,Book.name_of(m.main),m.cost,m.dishes])
		print("MEALS ",n+1," ",JSON.stringify({"n":n+1,"map":Book.MAPS[stage.map].title,"title":stage.title,
			"goal":stage.task,"orders":stage.orders,"seconds":stage.seconds,"patience":stage.patience,"batch":stage.batch,
			"items":g.orders.rush.items,"pairs":g.orders.rush.pairs,"triples":g.orders.rush.triples,"meals":preview}))
		for bank in [0,1]:
			var value := Plan.defaults(n)
			if bank==1 and Book.STAGES[n].has("alternate"):
				value.gear = Book.STAGES[n].alternate.duplicate()
			for i in Book.STAGES[n].phases.size():
				var board := Plan.new()
				board.setup(n,i,value)
				var hint := board.verify()
				check(not hint and board.slots.size()==value.gear.size(),"第 %d 关 %s %d %s %s"%[n+1,board.kind,bank,hint,str(board.fixed)])
				if hint and bank==0:
					var seen := board.reachable(board.spawn)
					print("PROBE ",board.kind," ",board.floor.keys().filter(func(c):return board.walkable(c) and not seen.has(c)))
	await finish_checks()


func option(name: String, fallback: int) -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"+name+"="):
			return int(arg.get_slice("=",1))
	return fallback


func balance() -> void:
	var trials := option("trials",200)
	var first := option("from",1)
	var last := option("to",Book.STAGES.size())
	var offset := option("offset",0)
	var full := "--frames" in OS.get_cmdline_user_args()
	# 同一序号在每一关采用相同反应参数和菜序种子。命中与落败均由 Kitchen 判定。
	Sfx._pool.clear()
	print("SEEDS ",offset," ",trials," ",first," ",last," frames=",int(full))
	for n in range(first-1,last):
		var cache := {}
		var layout := Plan.defaults(n)
		var win := 0
		var times := []
		var reasons := {}
		var begun := Time.get_ticks_msec()
		for trial in range(offset,offset+trials):
			var pilot := Pilot.new()
			pilot.cache = cache
			pilot.compressed = not full
			pilot.play(n,layout,trial,trial)
			var verdict := pilot.game.state
			var o := pilot.game.orders
			if pilot.error or verdict not in ["lost","won"]:
				check(false,"AI 第 %d 关 seed=%d %s"%[n+1,trial,pilot.summary()])
				break
			if verdict=="won":
				win += 1
			else:
				verdict = "timeout" if o.left()<=0 else "patience" if o.missed else "goal"
			reasons[verdict] = reasons.get(verdict,0)+1
			var patience := 0.0
			for turn in pilot.history:
				patience = maxf(patience,turn[2]-8*(turn[6].size()-1))
			check(o.live.size()<=10 and (verdict!="won" or (o.served==o.total and o.now>=120 and o.now<=600 and o.stars()>0)), "AI 结果 "+str(n+1))
			times.append([snappedf(o.now,0.01),o.served,o.fast,pilot.peak,verdict,roundi(pilot.idle),pilot.steps,roundi(pilot.fastest*100),snappedf(patience,0.01)])
		print("EVALUATE ",n+1," ",win,"/",trials," ",JSON.stringify(reasons)," ",Time.get_ticks_msec()-begun," ms")
		for j in range(0,times.size(),200):
			print("TRIALS ",n+1," ",JSON.stringify(times.slice(j,j+200)))
	await finish_checks()


func run() -> void:
	if "--balance" in OS.get_cmdline_user_args():
		await balance()
		return
	if "--survey" in OS.get_cmdline_user_args():
		await survey()
		return
	var book = RunMode.campaign
	book.load_progress()
	if "--rush" in OS.get_cmdline_user_args():
		for n in Book.STAGES.size():
			book.finish(n,2,200)
		await test_rush()
		await finish_checks()
		return
	if "--rules" in OS.get_cmdline_user_args():
		for n in Book.STAGES.size():
			book.finish(n,2,200)
		test_guests()
		test_failures()
		test_tools()
		await test_expansion()
		await test_ui()
		await finish_checks()
		return
	if "--workshop" in OS.get_cmdline_user_args():
		for n in Book.STAGES.size():
			book.finish(n,2,200)
		await test_workshop()
		await finish_checks()
		return
	if "--expansion" in OS.get_cmdline_user_args():
		for n in Book.STAGES.size():
			book.finish(n,2,200)
		await test_expansion()
		await finish_checks()
		return
	if "--routes" in OS.get_cmdline_user_args():
		if "--deliberate" in OS.get_cmdline_user_args():
			reaction = 0.65
		for n in Book.STAGES.size():
			var layout := Arrange.new()
			layout.load_slot(n,int("--alternate" in OS.get_cmdline_user_args()),book)
			check(not layout.problem,"第 %d 关 %s"%[n+1,layout.problem])
			if not layout.problem:
				play_stage(n,layout.value)
		save_trace()
		await finish_checks()
		return
	check(book.can_open(0) and not book.can_open(1),"新进度")
	await test_profile()
	test_guests()
	for index in Book.STAGES.size():
		var layout := Plan.defaults(index)
		var service := Kitchen.new()
		service.start(index,layout)
		check(service.orders.live.size()>0,"首张票")
		for wave in Book.STAGES[index].phases.size():
			var g := Plan.new()
			g.setup(index,wave,layout)
			var hint := g.verify()
			check(hint.is_empty(),"通路 "+str(index+1)+" "+hint)
			check(layout.gear.size()==g.slots.size(),"台面数量")
	var moved := Plan.defaults(8)
	for slot in [0,2]:
		moved.gear[11+slot] = "wok"
		moved.gear[slot] = ""
		var g := Plan.new()
		g.setup(8,1,moved)
		check(g.verify().is_empty()==(slot==0),"分船必须留一口锅")
	check(book.remember(0,1,Plan.defaults(0)), "保存布局")
	book.finish(0,2,34.2)
	var again := Passport.new()
	again.load_progress()
	check(again.can_open(1) and not again.can_open(2) and again.bank(0)==1 and Plan.valid_load(0,again.read_layout(0,1)), "重载进度")
	var old_cash := GameState.money
	var old_day := GameState.day_index
	var unlocks := []
	for n in Book.STAGES.size():
		var layout := Arrange.new()
		layout.load_slot(n,0,book)
		check(layout.value==Plan.defaults(n),"未修改推荐摆法，不影响第 %d 关"%(n+1))
		check(layout.save(book),"保存第 %d 关布局"%(n+1))
		play_stage(n,layout.value)
		if game.state!="won":
			get_tree().quit(1)
			return
		var first: String = book.finish(n,game.orders.stars(),game.orders.now)
		if first:
			unlocks.append(first)
		var saved := float(book.records[Book.STAGES[n].id].best)
		check(not book.finish(n,1,saved+1.0) and is_equal_approx(book.records[Book.STAGES[n].id].best,saved),"重复通关不降级")
		check(book.has_mode(3)==(n>=2) and book.has_mode(6)==(n>=5) and book.has_mode(9)==(n>=8),"解锁检查 "+str(n+1))
	check(unlocks==["开店经营","双人合作","百味人生"],"首通提示")
	check(old_cash==GameState.money and old_day==GameState.day_index and SaveManager.list_saves().is_empty(),"不写经营档")
	var alternate := Arrange.new()
	alternate.load_slot(8,1,book)
	check(not alternate.problem and alternate.value.gear[10]=="wok","西楼布局")
	play_stage(8,alternate.value)
	save_trace()
	if "--deliberate" in OS.get_cmdline_user_args():
		reaction = 0.65
		print("Deliberate input with 0.65s reaction")
		for n in Book.STAGES.size():
			var layout := Plan.defaults(n)
			if n==3:
				layout.gear = ["board","tray","","fryer","","","drink","",""]
			play_stage(n,layout)
		reaction = 0.25
	test_failures()
	test_tools()
	await test_expansion()
	await test_workshop()
	await test_rush()
	await test_ui()
	await finish_checks()


func finish_checks() -> void:
	Sfx.stop_all()
	OS.delay_msec(120)
	await get_tree().process_frame
	print("CAMPAIGN %s %d checks, %d failed"%["OK" if errors==0 else "FAIL",checks,errors])
	get_tree().quit(0 if errors==0 else 1)


var chef: Runner
var game: Kitchen
var reaction := 0.25
var routes := []
const Pilot := preload("res://tools/campaign_pilot.gd")


func advance(seconds: float) -> void:
	for j in ceili(seconds*30):
		chef.tick(1.0/30.0)
		if not game.active() and game.state!="moving":
			break


func tap(key: String) -> void:
	check(chef.visit(game.plan.cell_of(key)),"交互 "+key)
	while chef.route and game.active():
		advance(1.0/30.0)
	advance(reaction)


func play_stage(n: int, layout: Dictionary) -> void:
	var pilot := Pilot.new()
	pilot.reaction = reaction
	pilot.compressed = "--speed" in OS.get_cmdline_user_args()
	pilot.play(n,layout)
	game = pilot.game
	chef = pilot.chef
	routes.append({"stage":n+1,"taps":pilot.trace,"ticks":pilot.ticks})
	if "--pacing" in OS.get_cmdline_user_args():
		print("LEVEL %d "%(n+1),JSON.stringify(pilot.history))
	print(pilot.summary())
	if reaction==0.25:
		check(game.state=="won" and game.orders.stars()>=1 and not pilot.error,"完整走单 "+str(n+1)+" "+game.note)
	else:
		check(game.state in ["won","lost"] and not pilot.error,"慢速整局得到有效判定 "+str(n+1))


func save_trace() -> void:
	if "--trace" in OS.get_cmdline_user_args() and not errors and reaction==0.25 and routes.size()>=Book.STAGES.size() and routes[0].taps:
		var stream := FileAccess.open("res://.cache/journey_taps.json",FileAccess.WRITE)
		stream.store_string(JSON.stringify(routes.slice(0,Book.STAGES.size())))
		stream.close()


func test_rush() -> void:
	var count := 0
	var previous := 0
	var high_cost := 0.0
	var low_cost := 0.0
	var high_plates := 0
	var low_plates := 0
	for n in Book.STAGES.size():
		var stage: Dictionary = Book.STAGES[n]
		var first_game := Kitchen.new()
		first_game.start(n,Plan.defaults(n))
		var orders := first_game.orders
		var timeline := orders.rush
		count += orders.total
		check(orders.total>=maxi(previous,20) and orders.total<=50 and stage.seconds<=600 and stage.span>=120 and stage.seconds>stage.span,"客流与时长 "+str(n+1))
		previous = orders.total
		var last := -1.0
		var customers := 0
		var offered := {}
		for b in timeline.batches:
			for j in range(1,b.size()):
				var order: Array = b[j]
				check(order[0]>last and order[2]>0,"到客时间 "+str(n+1))
				last = order[0]
				customers += 1
				for dish in order[1].split(" "):
					offered[dish] = true
		check(customers==orders.total and is_equal_approx(last,stage.span) and offered.size()==stage.menu.size(),"全菜单与尾单 "+str(n+1))
		var previous_start := -20.0
		for period in timeline.meals:
			check(period.start-previous_start>timeline.NOTICE,"预警互不重叠")
			previous_start = period.start
		var peak: Dictionary = timeline.meals.back()
		var small: Dictionary = timeline.meals[1 if n>=8 else 2]
		check(peak.size>small.size and float(peak.pairs+peak.triples)/peak.size>=float(small.pairs+small.triples)/small.size,"高峰有更多拼单")
		if n>=2:
			high_cost += peak.cost
			high_plates += peak.dishes
			low_cost += small.cost
			low_plates += small.dishes
		var other := Kitchen.new()
		other.start(n,Plan.defaults(n),true)
		check(timeline.batches==other.orders.rush.batches,"试做和挑战菜序一致")
		check((timeline.triples>0)==(n>=32),"三拼解锁第 33 关")
		var forecast: float = timeline.meals[1].start-timeline.NOTICE
		orders.now = forecast-0.1
		orders.arrivals_due(first_game.plan.ports)
		check(orders.alerted<1,"预警不抢跑")
		orders.now += 0.2
		orders.arrivals_due(first_game.plan.ports)
		check(orders.alerted==1 and orders.meal==0,"提前 8 秒预告")
		test_ticket_layout(n)
	check(count==1254 and previous==50 and high_cost/high_plates>low_cost/low_plates,"全程单量和高峰工序")
	test_warming()
	test_summit()
	test_upgrade()
	test_transitions(27,36)
	await test_screens([27,28,29,30,31,32,33,34,35])


func test_ticket_layout(n: int) -> void:
	var layout := Plan.defaults(n)
	var service := Kitchen.new()
	service.start(n,layout,true)
	var player := Runner.new()
	player.setup(service)
	var view := Page.Deck.new()
	view.game = service
	view.runner = player
	for wave in Book.STAGES[n].phases.size():
		var plan := Plan.new()
		plan.setup(n,wave,layout)
		view.board = plan
		var o := service.orders
		o.live.clear()
		o.arrivals = 0
		o.cursor = 1
		o.wave = wave
		o.next_port = 0
		o.arrival_pause = -1
		var row := [plan.kind]
		for j in 10:
			row.append([0.0,"fries nuggets cola",40,0])
		o.rush.batches[wave] = row
		o.arrivals_due(plan.ports)
		view.layout_tickets()
		var valid := view.ticket_boxes.size()==10
		var used := []
		for seat in view.ticket_boxes:
			var area: Rect2 = seat.box
			valid = valid and view.bounds().encloses(area) and view.ticket_at(area.get_center())==seat.number
			for other in used:
				valid = valid and not area.intersects(other)
			used.append(area)
			for cell in plan.at:
				if view.ticket_at(Plan.point(cell)-Vector2(0,13)):
					valid = false
		check(valid,"十客可点不重叠 "+plan.kind)
		var saved: Rect2 = view.ticket_boxes[1].box
		var same: int = view.ticket_boxes[1].number
		o.live.erase(view.ticket_boxes[0].ticket)
		view.layout_tickets()
		check(view.ticket_at(saved.get_center())==same,"离店不挤位 "+plan.kind)
	view.free()


func test_warming() -> void:
	game = Kitchen.new()
	game.start(0,Plan.defaults(0))
	for key in ["potato","s0","s0","s1","s1"]:
		check(game.use_station(key),"单锅备餐 "+key)
		game.tick(game.stoves[key].time+0.01)
	check(game.reserve.fries==1 and game.hand=="fries","切条不加份，成品入保温格")
	check(game.use_station("s3") and game.use_station("s3") and game.reserve.fries==1,"暂存取回不重复加份")
	check(game.use_station("north") and not game.serve_ticket("north",1) and game.reserve.fries==1,"旧票不能重复交付")
	game.tick(10.0)
	chef = Runner.new()
	chef.setup(game)
	check(chef.visit_ticket(2) and game.reserve.fries==1,"点票后先走到窗口")
	advance(3.0)
	check(game.reserve.fries==0 and game.orders.served==2 and not game.hand,"到窗才消耗保温份数")
	game = Kitchen.new()
	game.start(7,Plan.defaults(7))
	game.reserve.tomato_egg_plated = 2
	var t: Dictionary = game.orders.live[0]
	game.clean = 0
	game.dirty = {"left":2,"right":2}
	check(not game.serve_ticket(t.port,t.number) and game.reserve.tomato_egg_plated==2,"没盘不扣库存")
	check(game.use_station("left") and game.dirty_count()==0 and game.hand_stack==4,"合并脏盘")
	game.swap()
	game.swap()
	check(game.use_station("s0") and game.use_station("s0") and game.hand_stack==4,"换手暂放保留一摞盘")
	check(game.use_station("s6") and game.clean==0,"清洗开始")
	game.tick(2.0)
	check(game.clean==4 and game.orders.washed==4,"一摞整洗")
	check(game.serve_ticket(t.port,t.number) and game.clean==3 and game.dirty_count()==1 and game.reserve.tomato_egg_plated==1,"保温餐扣盘回收")
	game = Kitchen.new()
	game.start(0,Plan.defaults(0))
	game.orders.now = game.orders.stage.seconds-0.01
	game.tick(0.02)
	check(game.state=="lost" and game.orders.failure.begins_with("营业时间"),"到时不跳过剩余客人")
	game.continue_practice()
	game.tick(0.1)
	check(game.practice and game.state=="live","限时失败可继续练习")


func test_summit() -> void:
	game = Kitchen.new()
	game.start(27,Plan.defaults(27))
	chef = Runner.new()
	chef.setup(game)
	chef.pos = Plan.point(Vector2i.ZERO)
	chef.tick(0.016,Vector2.RIGHT)
	var before := chef.pos.x
	chef.tick(0.016)
	check(chef.pos.x>before,"冰面松手保留惯性")
	chef.stop()
	check(chef.glide==0,"点击寻路可停滑")
	game = Kitchen.new()
	game.start(32,Plan.defaults(32))
	check(game.plan.belt_exit("pipe_ne",false)=="pipe_nw" and game.plan.belt_exit("pipe_sw",false)=="pipe_se","竹筒分向")
	for j in [1,2]:
		var next := Plan.new()
		next.setup(32,j,Plan.defaults(32))
		check(next.belt_exit("pipe_nw",false)=="pipe_ne" and (next.belt_exit("pipe_sw",false)=="pipe_se")==(j==1),"竹筒错峰换向")
	check(game.missing_text("assembly",["bun","patty"]).contains("或"),"两种堡的提示区分备选和必选")
	for last in ["patty","fried_egg"]:
		for id in ["bun","patty",last]:
			game.hand = id
			check(game.use_station("s0"),"组装新堡 "+id)
		game.tick(1.0)
		check(game.use_station("s0") and game.hand==("double_burger" if last=="patty" else "egg_burger"),"两份肉饼或一个煎蛋")
		game.hand = ""
	var triple := _first_combo(game,3)
	game.orders.deliver(triple.port,triple.need[0],false,triple.number)
	game.tick(11.99)
	check(not game.orders.failure,"三拼尚有时间")
	game.tick(0.02)
	check(game.orders.failure.contains("12 秒"),"三拼超时")
	game = Kitchen.new()
	game.start(35,Plan.defaults(35))
	game.orders.quick_acts = {0:5,2:4}
	check(game.orders.goal_count()==2,"末关快单不能跨幕抵消")


func test_upgrade() -> void:
	var path := SaveManager.data_root
	SaveManager.data_root += "old_factory/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SaveManager.data_root))
	var old := Passport.new()
	var records := {}
	for n in 27:
		records[Book.STAGES[n].id] = {"stars":3,"best":42.25}
	var saved := Plan.defaults(26)
	saved.gear = Book.STAGES[26].alternate.duplicate()
	SaveManager._write_file(SaveManager.data_root+Passport.FILE,{"version":1,"records":records,
		"layouts":{"sorting_rush":{"bank":1,"1":saved}},"legacy":false})
	old.load_progress()
	check(old.next_stage()==27 and old.can_open(27) and not old.can_open(28) and old.has_mode(9),"旧工厂档开雪山")
	check(old.bank(26)==1 and old.read_layout(26,1).gear==saved.gear,"旧布局原样保留")
	old.finish(26,1,394.25)
	var again := Passport.new()
	again.load_progress()
	var record: Dictionary = again.records.sorting_rush
	check(record.short_best==42.25 and record.best==394.25 and record.stars==3 and record.clears==1,"长短局纪录分开，星章不回退")
	SaveManager.data_root = path


func test_failures() -> void:
	game = Kitchen.new()
	game.start(0,Plan.defaults(0))
	chef = Runner.new()
	chef.setup(game)
	tap("potato")
	tap("s0")
	advance(2)
	tap("s0")
	tap("s1")
	advance(12)
	check(game.state=="lost" and game.orders.burned==1 and not game.orders.missed,"烧焦立即失败")
	game.continue_practice()
	advance(60)
	check(game.practice and game.orders.missed>0 and game.state!="won","继续练习不计成绩")
	game = Kitchen.new()
	game.start(2,Plan.defaults(2))
	var last := _first_combo(game)
	game.hand = last.need[0]
	var remaining: String = last.need[1]
	game.serve_ticket(last.port,last.number)
	check(game.orders.served==0 and last.need==[remaining],"双拼部分交付")
	game.hand = remaining
	game.orders.live = [last]
	game.use_station("east" if last.port=="north" else "north")
	check(game.state=="lost" and game.orders.errors==1,"送错窗口")
	game = Kitchen.new()
	game.start(0,Plan.defaults(0))
	game.tick(game.orders.live.front().wait+0.1)
	check(game.state=="lost" and game.orders.missed==1,"零跑单")
	game = Kitchen.new()
	game.start(5,Plan.defaults(5))
	var pair := _first_combo(game)
	game.hand = pair.need[0]
	game.serve_ticket(pair.port,pair.number)
	game.tick(8.1)
	check(game.state=="lost" and game.orders.failure.contains("8 秒"),"双拼超时")
	game = Kitchen.new()
	game.start(1,Plan.defaults(1))
	for i in game.orders.total:
		var t: Dictionary = game.orders.live.front()
		t.until = game.orders.now+0.5
		game.hand = t.need.front()
		game.serve_ticket(t.port,t.number)
		if i+1<game.orders.total:
			game.tick(game.orders.rush.batches[0][i+2][0]-game.orders.now+0.01)
	check(game.state=="lost" and game.orders.served==game.orders.total and game.orders.fast==0,"全送达但不满足快单仍失败")
	game = Kitchen.new()
	game.start(2,Plan.defaults(2))
	var at: float = game.orders.rush.batches[0][3][0]
	game.tick(at-0.1)
	check(game.orders.arrivals==2 and game.orders.doors(game.plan.ports)==["north"],"前两单只有北窗")
	game.tick(0.2)
	check(game.orders.doors(game.plan.ports).size()==2 and game.orders.live.back().port=="east","东窗准时接客")


func _first_combo(service: Kitchen, size := 2) -> Dictionary:
	var o := service.orders
	for i in o.rush.batches.size():
		var row: Array = o.rush.batches[i]
		for j in range(1,row.size()):
			if row[j][1].split(" ").size()!=size:
				continue
			o.live.clear()
			o.wave = i
			o.cursor = j
			o.now = row[j][0]
			o.arrivals_due(service.plan.ports)
			return o.live.front()
	return {}


func test_tools() -> void:
	var profile = RunMode.campaign
	var a := Arrange.new()
	a.load_slot(0,0,profile)
	var first: Vector2i = a.preview.slots[0]
	var dest: Vector2i = a.preview.slots[5]
	a.place(first)
	a.place(dest)
	check(a.value.gear[5]=="board" and a.save(profile),"换位保存")
	a.load_slot(0,1,profile)
	check(a.value.gear[0]=="board","B 档独立")
	a.load_slot(0,0,profile)
	check(a.value.gear[5]=="board","A 档恢复")
	a.change_mode()
	a.select(3)
	check(a.landing_sites().has(Vector2i(-3,0)) and not a.landing_sites().has(Vector2i(-1,0)),"落点避开主台")
	a.rotate()
	check(a.value.pods[0][2]==0,"副岛旋转")
	a.place(Vector2i(-3,2))
	check(a.value.pods[0][1]==2,"副岛移动")
	a.undo()
	check(a.value.pods[0][1]==0,"撤销")
	a.reset()
	check(a.value==Plan.defaults(0),"恢复推荐")
	check(a.save(profile),"保存推荐")
	game = Kitchen.new()
	game.start(0,Plan.defaults(0))
	chef = Runner.new()
	chef.setup(game)
	tap("potato")
	game.swap()
	check(game.pocket=="potato" and not game.hand,"换手携带")
	game.swap()
	check(chef.visit(Vector2i(-1,1)),"移动到切板前")
	advance(2.8)
	var aim := Plan.point(game.plan.cell_of("s0"))-chef.pos
	check(chef.throw_food(aim) and not game.hand and game.stoves.s0.time>0,"朝切板投掷")
	advance(2.5)
	check(game.stoves.s0.item=="strip" and not chef.flight,"投掷后加工")
	for d in [Vector2.RIGHT,Vector2.UP,Vector2.LEFT,Vector2.DOWN]:
		for i in 80:
			chef.tick(1.0/60.0,d)
		check(game.plan.walkable(Plan.grid(chef.pos)),"手动移动不出界")
	game = Kitchen.new()
	game.start(6,Plan.defaults(6))
	chef = Runner.new()
	chef.setup(game)
	game.stoves.s4.item = "nuggets"
	game.hand = "chicken_raw"
	game.orders.live.clear()
	game.orders.cursor = game.orders.rush.batches[0].size()
	chef.pos = Plan.point(Vector2i(-9,-1))
	advance(6.0)
	check(game.plan.kind=="split" and game.hand=="chicken_raw" and game.stoves.s4.item=="nuggets" and game.plan.reachable(game.plan.spawn).has(Plan.grid(chef.pos)),"换船保留物品且安全落脚")
	check(game.plan.path(game.plan.spawn,game.plan.slots[10]).is_empty(),"离岸后没有隐形道路")
	game.use_station("bin")
	check(game.state=="lost","禁弃目标")


func boxes(scene: Page, context: String) -> void:
	var rects := []
	var labels := []
	var valid := true
	for button: Button in scene.ui.find_children("*","Button",true,false):
		var r := button.get_global_rect()
		if not ScreenFit.safe.grow(0.5).encloses(r):
			print("OUTSIDE ",context," ",button.text,r,ScreenFit.safe)
			valid = false
		if scene.dialog and button.focus_mode==Control.FOCUS_NONE:
			continue
		var text_w := button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,button.get_theme_font_size("font_size")).x
		if text_w>button.size.x-7:
			print("BUTTON ",context," ",button.text," ",text_w,"/",button.size.x)
			valid = false
		for j in rects.size():
			if r.grow(-0.2).intersects(rects[j]):
				print("CLASH ",context," ",button.text,labels[j]," ",r,rects[j])
				valid = false
		rects.append(r)
		labels.append(button.text)
	for l: Label in scene.ui.find_children("*","Label",true,false):
		if l.text and l.autowrap_mode!=TextServer.AUTOWRAP_OFF and l.get_line_count()>l.get_visible_line_count():
			print("LABEL ",context," ",l.text," needs ",l.get_line_count()," lines, visible ",l.get_visible_line_count())
			valid = false
		if not ScreenFit.safe.grow(1.0).encloses(l.get_global_rect()):
			print("LABEL ",context," ",l.text," outside ",l.get_global_rect())
			valid = false
	check(valid and not rects.is_empty(),"按钮 "+context)


func check_touch_access(scene: Page, context: String) -> void:
	if not scene.touch_ui:
		return
	var targets := {}
	for plan: Plan in scene.arrangement.phases:
		for cell in plan.floor:
			if plan.at.has(cell) or plan.fits_pod(cell):
				targets[cell] = plan.at.get(cell,"自选副岛")
	var poses := []
	for control in scene.ui.get_children():
		if control is Button or control is Page.Pad:
			poses.append(control)
	var clear := poses.size()>=6
	for cell in targets:
		var p := scene.deck.get_transform()*(Plan.point(cell)-Vector2(0,13))
		for pos in [p,Vector2(scene.ui.w-p.x,p.y)]:
			for control in poses:
				var local: Vector2 = pos-control.position
				var hit: bool = control._has_point(local) if control is Page.Pad else Rect2(Vector2.ZERO,control.size).has_point(local)
				if hit:
					print("BLOCKED ",context," ",targets[cell]," ",cell," ",pos)
					clear = false
	check(clear,"左右手可点工位 "+context)


func test_ui() -> void:
	var screen := Vector2i(1280,960)
	var scene: Page = load("res://scenes/campaign.tscn").instantiate()
	add_child(scene)
	scene.set_process(false)
	var original := ScreenFit.canvas
	Settings.text_step = 2
	for viewport in [Vector2i(1280,960),Vector2i(844,390),Vector2i(667,375),Vector2i(390,844),Vector2i(1024,768),Vector2i(568,320)]:
		screen = viewport
		ScreenFit.touch = screen.x!=1280
		ScreenFit.canvas = Vector2(screen)*maxf(1280.0/screen.x,960.0/screen.y)
		ScreenFit.measure(Vector2(screen),Vector4(44,0,44,20) if screen.x==844 else Vector4.ZERO)
		scene._select()
		scene._choose(8)
		boxes(scene,str(screen)+" 选关")
		scene._open("preview")
		boxes(scene,str(screen)+" 地图预览")
		scene._close()
		scene.launch.pressed.emit()
		check(scene.state=="edit","布置入口")
		var before: Array = scene.arrangement.value.gear.duplicate()
		var peg := Plan.point(scene.arrangement.preview.slots[0])
		var empty := Plan.point(scene.arrangement.preview.slots[3])
		scene._pointer(0,true,peg)
		scene._pointer(0,false,empty)
		check(scene.arrangement.value.gear[3]=="wok","拖动换位")
		scene._edit_action("undo")
		check(scene.arrangement.value.gear==before,"拖动撤销")
		boxes(scene,str(screen)+" 布置")
		scene._edit_action("phase")
		scene._edit_action("phase")
		check(scene.arrangement.preview.kind=="loft","预览阶段")
		scene._open("guide")
		boxes(scene,str(screen)+" 菜谱")
		scene._plot("tomato_egg_plated")
		check(scene.deck.selected_path.size()>=4,"标路线")
		scene._edit_action("bank")
		scene.launch.pressed.emit()
		boxes(scene,str(screen)+" 营业")
		check(scene.state=="live" and scene.touch_ui==ScreenFit.touch and scene.service.orders.live.size()==1 and scene.service.plan.kind=="dock","从晨市正式开局")
		scene._open("pause")
		boxes(scene,str(screen)+" 暂停")
		scene._process(4.0)
		check(scene.service.orders.now==0.0,"暂停不计时")
		scene._close()
		scene.service.tick(scene.service.orders.live.front().wait+0.1)
		scene._process(0.03)
		boxes(scene,str(screen)+" 失败")
		check(scene.dialog=="lost","失败页")
		scene._launch()
		check(scene.service.orders.now==0.0 and scene.service.orders.live.size()==1 and not scene.service.orders.missed,"重试无残留")
		scene._back_to_edit()
		scene._launch(true)
		scene.service.tick(scene.service.orders.live.front().wait+0.1)
		check(scene.service.practice and scene.service.state=="live" and scene.service.orders.missed==1,"练习允许跑单")
		scene._select()
		scene._prepare(0)
		scene._launch(false)
		scene.service.orders.served = scene.service.orders.total
		scene.service.orders.fast = 2
		scene.service.state = "won"
		scene._end()
		boxes(scene,str(screen)+" 过关")
		scene._select()
		await get_tree().process_frame
	Settings.text_step = 0
	scene.queue_free()
	await get_tree().process_frame
	ScreenFit.canvas = original
	ScreenFit.measure(original)


func test_expansion() -> void:
	# 旧版存档只有九条完成记录和玩家改过的布局，读取后应精确接到第十关。
	var root := SaveManager.data_root
	SaveManager.data_root = root+"upgrade/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SaveManager.data_root))
	var previous := {}
	for id in ["basket","heat","corner","wall","relay","sunrise","tide","tomato","lantern"]:
		previous[id] = {"stars":3,"best":136.8}
	var saved := Plan.defaults(8)
	saved.gear = Book.STAGES[8].alternate.duplicate()
	SaveManager._write_file(SaveManager.data_root+Passport.FILE,{"version":1,"records":previous,
		"layouts":{"lantern":{"bank":1,"1":saved}},"legacy":false})
	var old := Passport.new()
	old.load_progress()
	check(old.next_stage()==9 and old.can_open(9) and not old.can_open(10) and old.has_mode(9),"读九关旧档")
	check(old.bank(8)==1 and old.read_layout(8,1).gear==saved.gear and old.records.lantern.stars==3,"九关布局和星章")
	old.finish(9,2,106)
	var again := Passport.new()
	again.load_progress()
	check(again.next_stage()==10 and again.records.lantern.short_best==136.8 and again.records.lantern.best==0.0 and again.bank(8)==1,"新关重载保留旧成绩")
	SaveManager.data_root = root
	test_transitions(9,18)
	test_tasks()
	await test_screens([11,13,17])


func test_workshop() -> void:
	# 0.9.0 的 18 个固定编号以及自定义过的列车布局。
	var root := SaveManager.data_root
	SaveManager.data_root = root+"old_train/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SaveManager.data_root))
	var records := {}
	for id in "basket heat corner wall relay sunrise tide tomato lantern petal_path two_tastes lotus_heart early_market barter depart dining_car steamed_rice last_stop".split(" "):
		records[id] = {"stars":3,"best":163.8}
	var saved := Plan.defaults(17)
	saved.gear = Book.STAGES[17].alternate.duplicate()
	saved.gear[4] = saved.gear[9]
	saved.gear[9] = ""
	SaveManager._write_file(SaveManager.data_root+Passport.FILE,{"version":1,"records":records,
		"layouts":{"last_stop":{"bank":1,"1":saved}},"legacy":false})
	var old := Passport.new()
	old.load_progress()
	check(old.next_stage()==18 and old.can_open(18) and not old.can_open(19),"十八关旧档接上回转店")
	check(old.has_mode(3) and old.has_mode(6) and old.has_mode(9) and old.bank(17)==1,"保留玩法和列车方案")
	var train := Arrange.new()
	train.load_slot(17,1,old)
	check(train.value.gear==saved.gear and not train.problem,"读取列车自定义摆法")
	old.finish(18,1,143.1)
	var again := Passport.new()
	again.load_progress()
	check(again.next_stage()==19 and again.records.last_stop.short_best==163.8 and again.records.last_stop.best==0.0 and again.records.last_stop.stars==3,"通关不覆盖列车成绩")
	SaveManager.data_root = root
	test_transitions(18,27)
	test_belts()
	test_assembly()
	test_objectives()
	await test_screens([18,19,20,21,22,23,24,25,26])


func test_belts() -> void:
	game = Kitchen.new()
	game.start(19,Plan.defaults(19))
	game.hand = "nuggets"
	check(game.use_station("ring_w") and game.incoming.get("ring_n")=="ring_w","顺时针发货")
	game.hand = "nuggets"
	check(not game.can_receive("ring_n",game.hand) and not game.use_station("ring_n") and game.hand=="nuggets","在途食物预留取货点")
	game.tick(Kitchen.HAUL+0.01)
	check(game.use_station("ring_w") and game.stoves.ring_w.time==0,"满站停在入口")
	game.tick(0.2)
	check(game.use_station("ring_w") and game.hand=="nuggets" and not game.hand_sent,"堵塞的货物可以取回")
	game.use_station("ring_w")
	check(game.use_station("ring_n") and game.hand_sent,"出口取走第一份")
	game.tick(0.1)
	check(game.incoming.has("ring_n"),"腾空后自动发货")
	game.tick(Kitchen.HAUL)
	check(game.stoves.ring_n.item=="nuggets" and not game.stoves.ring_w.item,"满站不丢不重")
	game.orders.live.clear()
	game.orders.cursor = 100
	game.tick(0.01)
	game.tick(Kitchen.WARN-0.4)
	game.hand = "rice"
	game.use_station("ring_e")
	game.tick(0.5)
	game.tick(Kitchen.SHIFT+0.01)
	check(game.plan.kind=="reverse" and game.plan.belt_exit("ring_e",false)=="ring_n","逆时针换向")
	game.tick(Kitchen.HAUL)
	check(game.stoves.ring_s.item=="rice" and game.stoves.ring_n.item=="nuggets","换向不改在途目的地")
	game = Kitchen.new()
	game.start(24,Plan.defaults(24))
	game.hand = "onion_ring"
	check(game.use_station("upper_l"),"工厂上带向右")
	game.hand = "cola"
	check(game.use_station("lower_r"),"工厂下带向左")
	game.use_station("pedal")
	game.tick(Kitchen.HAUL+0.1)
	check(game.flipped and game.stoves.upper_r.item=="onion_ring" and game.stoves.lower_l.item=="cola","踏板不影响已发出的两份货")
	check(game.plan.belt_exit("upper_r",game.flipped)=="upper_l" and not game.can_receive("lower_r","cola"),"两线反转")
	chef = Runner.new()
	chef.setup(game)
	chef.pos = Plan.point(Vector2i(-1,0))
	chef.visit(Vector2i(1,0))
	advance(0.9)
	check(game.flipped and Plan.grid(chef.pos)==Vector2i(1,0),"自动路过踏板不误踩")
	for i in 12:
		chef.tick(1.0/60.0,Vector2.LEFT)
	check(not game.flipped and Plan.grid(chef.pos)==Vector2i.ZERO,"摇杆踩上只翻转一次")


func test_assembly() -> void:
	var ids := ["bun","patty","lettuce"]
	for i in 3:
		for direction in [-1,1]:
			game = Kitchen.new()
			game.start(25,Plan.defaults(25))
			for j in 3:
				game.hand = ids[posmod(i+j*direction,3)]
				check(game.can_receive("s1",game.hand) and game.use_station("s1"),"任意顺序组装 "+str(i)+" "+str(j))
				if j==0:
					game.hand = ids[i]
					check(not game.use_station("s1") and game.hand==ids[i],"拒绝重复配料且不吞食物")
					game.hand = ""
				if j==1:
					check(game.stoves.s1.time==0 and not game.stoves.s1.item,"两种材料不提前出汉堡")
					check(game.use_station("s1") and game.hand==ids[posmod(i+direction,3)] and game.stoves.s1.parts==[ids[i]],"可取回最近一份配料")
					game.use_station("s1")
			game.tick(0.9)
			check(game.use_station("s1") and game.hand=="burger" and game.stoves.s1.parts.is_empty(),"三份到齐再出汉堡")


func test_objectives() -> void:
	game = Kitchen.new()
	game.start(18,Plan.defaults(18))
	game.orders.fast = 7
	check(game.orders.goal_count()<game.orders.target(),"快单不能抵消转送")
	game = Kitchen.new()
	game.start(19,Plan.defaults(19))
	game.orders.deliver("plum","nugget_rice_plated",false)
	check(game.orders.goal_count()==1,"只算指定盖饭快单")
	game = Kitchen.new()
	game.start(20,Plan.defaults(20))
	game.orders.burn()
	game.orders.deliver("plum","cola",false)
	check(not game.orders.failure and game.orders.goal_count()==0,"回转前的快单和烧焦不计入第二幕目标")
	game.orders.next_wave()
	game.orders.burn()
	check(not game.orders.failure.is_empty(),"改向后烧焦判负")
	game = Kitchen.new()
	game.start(22,Plan.defaults(22))
	game.orders.deliver("sun","chicken_steak",false)
	game.tick(17.2)
	game.orders.deliver(game.orders.live.back().port,"chicken_steak",false)
	check(game.orders.goal_count()==1,"两次转位前鸡排快单不能抵消转位后目标")
	game = Kitchen.new()
	game.start(23,Plan.defaults(23))
	var pair := _first_combo(game)
	game.orders.deliver(pair.port,pair.need[0],false,pair.number)
	game.tick(9.9)
	check(game.state=="live" and game.orders.paired==0,"十秒双拼允许九秒且交齐才算")
	game.tick(0.2)
	check(game.state=="lost" and game.orders.failure.contains("10 秒"),"十秒双拼超时")
	game = Kitchen.new()
	game.start(24,Plan.defaults(24))
	game.orders.by_port = {"red":5,"blue":1}
	game.orders.relayed = 4
	check(game.orders.goal_count()<game.orders.target(),"两窗目标独立")
	game = Kitchen.new()
	game.start(26,Plan.defaults(26))
	game.orders.deliver("blue","burger",false)
	check(not game.orders.failure,"移台前退回可重送")
	game.orders.live.clear()
	game.orders.next_wave()
	game.orders.now = game.orders.rush.batches[1][1][0]
	game.orders.arrivals_due(game.plan.ports)
	var correct: Dictionary = game.orders.live[0]
	var other: Dictionary = correct.duplicate(true)
	other.number += 1
	other.need = ["cola" if correct.need[0]!="cola" else "fries"]
	var opposite: Dictionary = correct.duplicate(true)
	opposite.port = "blue"
	opposite.number += 2
	game.orders.live.append_array([other,opposite])
	var mistakes := game.orders.errors
	check(not game.orders.deliver(correct.port,correct.need[0],false,other.number) and not game.orders.failure and game.orders.errors==mistakes and game.orders.live.size()==3,"同一窗口点错顾客时退回餐品，不判错口")
	game.orders.live.erase(opposite)
	game.orders.deliver("blue",game.orders.live[0].need[0],false)
	check(not game.orders.failure.is_empty(),"分拣移台后错口判负")


func test_screens(sample: Array) -> void:
	var scene: Page = load("res://scenes/campaign.tscn").instantiate()
	add_child(scene)
	scene.set_process(false)
	var original := ScreenFit.canvas
	var old_touch := ScreenFit.touch
	var old_step := Settings.text_step
	Settings.text_step = 2
	for viewport in [Vector2i(1280,960),Vector2i(844,390),Vector2i(667,375),Vector2i(390,844),Vector2i(1024,768),Vector2i(568,320),Vector2i(1366,768),Vector2i(1280,720)]:
		ScreenFit.touch = viewport.x!=1280
		ScreenFit.canvas = Vector2(viewport)*maxf(1280.0/viewport.x,960.0/viewport.y)
		ScreenFit.measure(Vector2(viewport),Vector4(44,0,44,20) if viewport.x==844 else Vector4.ZERO)
		for n in sample:
			scene._choose(n)
			var section := "%s #%d"%[viewport,n+1]
			boxes(scene,section+"选关")
			scene._prepare(n)
			boxes(scene,section+"布置")
			scene._open("guide")
			boxes(scene,section+"菜谱")
			scene._close()
			for j in Book.STAGES[n].phases.size():
				for dish in Book.menu(n):
					scene.deck.plot(dish)
					check(not Book.guide(dish).is_empty() and scene.deck.selected_path.size()>=3,section+"动线 "+dish)
				scene._edit_action("phase")
			scene._launch(false)
			scene._sync()
			boxes(scene,section+"营业")
			check_touch_access(scene,section)
			scene._select()
		await get_tree().process_frame
	scene.queue_free()
	await get_tree().process_frame
	ScreenFit.touch = old_touch
	Settings.text_step = old_step
	ScreenFit.canvas = original
	ScreenFit.measure(original)


func test_transitions(first: int, end: int) -> void:
	for n in range(first,end):
		var arrangement := Arrange.new()
		arrangement.load_slot(n,1,RunMode.campaign)
		check(not arrangement.problem and Plan.valid_load(n,arrangement.value),"第 %d 关 B 布局"%(n+1))
		for pod in 2:
			arrangement.move_pod = true
			arrangement.select(arrangement.preview.first_pod+pod*3+1)
			check(arrangement.landing_sites().size()>1,"可挪动副岛 "+str(n+1))
			var before_rotation := arrangement.value
			arrangement.rotate()
			check(arrangement.value!=before_rotation and not arrangement.problem,"第 %d 关副岛 %d 原位转向 %s %s"%[n+1,pod+1,arrangement.problem,arrangement.message])
			arrangement.undo()
			check(arrangement.value==before_rotation,"撤销转向")
		for phase in range(1,arrangement.phases.size()):
			game = Kitchen.new()
			game.start(n,arrangement.value)
			chef = Runner.new()
			chef.setup(game)
			game.plan = arrangement.phases[phase-1]
			game.orders.wave = phase-1
			chef.previous_kind = game.plan.kind
			game.orders.live.clear()
			game.orders.cursor = 100
			game.hand = "cola"
			game.dirty[game.plan.ports[1]] = 1
			game.stoves.s0.item = "fries"
			game.stoves.s0.time = 6.0
			game.tick(0.01)
			var next: Plan = game.next_plan
			var stable := true
			for spot in game.plan.reachable(game.plan.spawn):
				chef.pos = Plan.point(spot)
				var dest := Plan.grid(chef.safe_landing())
				if not next.walkable(dest):
					stable = false
			check(stable,"安全落脚 "+next.kind)
			chef.tick(Kitchen.WARN+0.01)
			var before: float = game.stoves.s0.time
			chef.tick(Kitchen.SHIFT+0.01)
			check(game.plan==next and game.state=="live" and game.hand=="cola" and game.stoves.s0.item=="fries" and is_equal_approx(before,game.stoves.s0.time) and game.dirty.get(next.ports[1])==1,"变形保留物品、火候和餐盘 "+next.kind)


func test_tasks() -> void:
	game = Kitchen.new()
	game.start(10,Plan.defaults(10))
	check(game.partners("wok",["tomato"]).size()==2 and game.partners("wok",["chicken_raw"])==PackedStringArray(["tomato"]),"双配方提示")
	game = Kitchen.new()
	game.start(15,Plan.defaults(15))
	var pair := _first_combo(game)
	game.orders.deliver(pair.port,pair.need[0],false,pair.number)
	check(game.orders.quick_pairs==0,"双拼只交一半不计数")
	game.orders.deliver(pair.port,pair.need[0],false,pair.number)
	check(game.orders.quick_pairs==1,"交齐才算快单")
	game.orders.burn()
	check(not game.orders.failure.is_empty(),"快单不能抵消烧焦")
	game = Kitchen.new()
	game.start(13,Plan.defaults(13))
	var orders = game.orders
	orders.live.clear()
	orders.next_wave()
	orders.now = orders.rush.batches[1][4][0]
	orders.arrivals_due(game.plan.ports)
	var fourth: Dictionary = orders.live.back()
	for id in fourth.need.duplicate():
		orders.deliver(fourth.port,id,false,fourth.number)
	check(orders.fresh==0 and orders.fresh_done==0 and orders.fast==1,"第 4 单抢先完成不计入换岸前三单")
	game = Kitchen.new()
	game.start(17,Plan.defaults(17))
	orders = game.orders
	orders.deliver("head","chicken_fried_rice_plated",false)
	check(orders.best_streak==0,"未到站的快单不能带到最后一波")
	orders.next_wave()
	orders.next_wave()
	orders.now = orders.rush.batches[2][2][0]
	orders.arrivals_due(["stop_w","stop_e"])
	for t in orders.live.duplicate():
		if t.sequence==2:
			orders.now = t.until-t.wait*0.5+0.01
		for food in t.need.duplicate():
			orders.deliver(t.port,food,false,t.number)
	check(orders.streak==0 and orders.best_streak==1,"慢单中断连击")


func test_profile() -> void:
	var profile = RunMode.campaign
	var path := SaveManager.data_root
	SaveManager.data_root = path+"previous/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SaveManager.data_root))
	var old := Passport.new()
	SaveManager._write_file(SaveManager.data_root+"album.json",{"stats":{},"foods":[]})
	old.load_progress()
	check(old.legacy and old.has_mode(9) and not old.can_open(8),"旧玩家入口保留，不虚报通关")
	SaveManager.data_root = path
	check(profile.finish(8,3,10)=="" and not profile.has_mode(3),"锁关不可写成绩")
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	check(menu._primary.is_visible_in_tree() and not menu._career.is_visible_in_tree(),"首页聚焦主线")
	menu._more.pressed.emit()
	check(menu._career.is_visible_in_tree() and not menu._primary.is_visible_in_tree(),"更多玩法展开")
	menu._career.pressed.emit()
	check(is_instance_valid(menu._overlay) and not menu._card.visible,"未解锁的经营入口给出说明")
	menu._close_overlay()
	menu._more.pressed.emit()
	check(menu._festival.is_visible_in_tree() and menu._primary.is_visible_in_tree(),"关闭更多玩法后恢复主线")
	menu.queue_free()
	await get_tree().process_frame
	var scene: Page = load("res://scenes/campaign.tscn").instantiate()
	add_child(scene)
	scene._jump(4)
	check(scene.index==12 and scene.launch.disabled,"翻到第二卷，锁关仍可浏览")
	scene._open("preview")
	check(scene.deck.miniature and scene.deck.board.index==12,"锁关可查看真实厨房")
	scene._close()
	scene._jump(0)
	scene._turn(1)
	check(scene.index==3 and scene.launch.disabled,"下一张图可预览")
	scene._prepare(3)
	check(scene.state=="select","锁关不能开灶")
	scene._turn(-1)
	scene._prepare(0)
	var a := scene.arrangement
	a.place(a.preview.slots[0])
	a.place(a.preview.slots[4])
	scene._select()
	scene._prepare(0)
	check(scene.arrangement.value.gear[4]=="board","回到选关时记住有效方案")
	scene._edit_action("default")
	scene._select()
	scene.queue_free()
	await get_tree().process_frame
	# 新玩家今后产生的收藏文件不会被误认为跨版本升级。
	SaveManager._write_file(path+"album.json",{"stats":{},"foods":[]})
	var reload := Passport.new()
	reload.load_progress()
	check(not reload.legacy and not reload.has_mode(6),"新档重启仍需过关")


func test_guests() -> void:
	var orders := preload("res://core/campaign/orders.gd").new()
	orders.setup(3)
	var wave := ["street"]
	for i in 12:
		wave.append([i,"fries",40,0])
	orders.rush.batches = [wave]
	orders.now = 9.0
	orders.arrivals_due(["west","east"])
	check(orders.live.size()==10 and orders.cursor==11,"满场不挤掉预订订单")
	orders.now = 14.0
	orders.deliver("west","fries",false)
	orders.arrivals_due(["west","east"])
	check(orders.live.size()==9 and orders.arrivals==10,"满场期间暂停后续票钟")
	orders.now += 1.05
	orders.arrivals_due(["west","east"])
	check(orders.live.size()==10 and orders.live.back().port=="west","下一位直接去人少的窗口")
	game = Kitchen.new()
	game.start(5,Plan.defaults(5))
	orders = game.orders
	var pair := _first_combo(game)
	orders.deliver(pair.port,pair.need[0],false)
	orders.now += 8.0
	orders.deliver(pair.port,pair.need[0],false)
	check(orders.paired==1 and not orders.failure,"双拼刚好 8 秒达标")
