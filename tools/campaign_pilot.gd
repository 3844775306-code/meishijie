extends RefCounted
## 同一位厨师。按到店先后出餐，能用保温餐就用，不查看下一桌的菜单。
## 逐帧模式走真实点击寻路，批测缓存相同起点到工位的格子，按相同的 30 Hz 步数推进事件。
const Book := preload("res://core/campaign/chapters.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
const Runner := preload("res://core/campaign/runner.gd")
const Kitchen := preload("res://core/campaign/kitchen.gd")
const FRAME := 1.0/30.0
var chef: Runner
var game: Kitchen
var steps := 0
var fastest := 1.0
var distance := 0.0
var walking_time := 0.0
var reaction := 0.25
var trace := []
var ticks := 0
var peak := 0
var idle := 0.0
var history := []
var error := ""
var compressed := false
var varying := false
var rng := RandomNumberGenerator.new()
var cache := {}


func _delay() -> float:
	if not varying:
		return reaction
	# 全关同分布。既有连续快速点击，也有看菜单、换目标的停顿。
	var gap := clampf(rng.randfn(reaction,0.15),0.15,1.65)
	if rng.randf()<0.075:
		gap += rng.randf_range(0.6,1.9)
	return gap


func _active() -> bool:
	return not error and game.state in ["live","moving","warning"]


func _advance(seconds: float) -> void:
	var frames := ceili(seconds*30-0.000001)
	while frames>0 and _active():
		var count := 1
		if compressed and game.state=="live":
			# 不跨过到客时刻、倒计时、出锅、烧焦或洗完的帧。游戏本身负责所有判定。
			var until := frames*FRAME
			var queue: Array = game.orders.rush.batches[game.orders.wave]
			if game.orders.cursor<queue.size() and game.orders.live.size()<game.orders.LIMIT:
				until = minf(until,queue[game.orders.cursor][0]+game.orders.batch_start-game.orders.now)
			for s in game.stoves.values():
				if s.time>0.0:
					until = minf(until,s.time)
				elif s.burn>0.0:
					until = minf(until,s.burn)
			for t in game.orders.live:
				until = minf(until,t.until-game.orders.now)
			count = clampi(ceili(until*30-0.000001),1,frames)
		chef.tick(count*FRAME)
		ticks += count
		frames -= count
		peak = maxi(peak,game.orders.live.size())
		if game.orders.live:
			var t: Dictionary = game.orders.live[0]
			fastest = minf(fastest,(t.until-game.orders.now)/t.wait)


func _record(key: String, place: Vector2i) -> void:
	if not compressed:
		trace.append([ticks,place.x,place.y,key,game.orders.wave,game.orders.arrivals,game.hand,""])


func _walk(key: String, number: int, place: Vector2i) -> void:
	var start := Plan.grid(chef.pos)
	var speed := Runner.SPEED+float(game.boosts.get("walk",0))
	var tag := "%d:%s:%d,%d:%s:%s:%d"%[game.index,game.plan.kind,start.x,start.y,key,place,speed]
	if not cache.has(tag):
		var path := game.plan.path(start,place)
		if path.is_empty():
			error = "工位不可达 "+key
			return
		var frames := 1
		var length := 0.0
		for i in range(1,path.size()):
			var a := Plan.point(path[i-1])
			var dist := a.distance_to(Plan.point(path[i]))
			var spent := 0
			var pos := a
			while pos!=Plan.point(path[i]):
				var scale := Runner.ICE_SPEED if game.plan.floor[Plan.grid(pos)]=="iceway" else 1.0
				pos = pos.move_toward(Plan.point(path[i]),speed*scale*FRAME)
				spent += 1
			frames += spent
			length += dist
		cache[tag] = [frames,length,Plan.point(path.back())]
	var entry: Array = cache[tag]
	var prior := game.plan
	_advance((entry[0]-1)*FRAME)
	if prior!=game.plan or game.state=="moving":
		if not number: tap(key)
		return
	if not _active():
		return
	chef.pos = entry[2]
	chef.ticket = number
	chef._use(key)
	_advance(FRAME)
	walking_time += entry[0]*FRAME
	distance += entry[1]


func tap(key: String, number := 0) -> void:
	while _active() and game.state=="moving":
		_advance(maxf(FRAME,game.transition_left))
	if number and not game.orders.find_ticket(number): return
	if not _active():
		return
	steps += 1
	var place := game.plan.cell_of(key)
	_record("ticket_%d"%number if number else key,place)
	if compressed:
		_walk(key,number,place)
	else:
		var ok := chef.visit_ticket(number) if number else chef.visit(place)
		if not ok:
			error = "走不到 "+key
			return
		var frames := 0
		while not chef.route.is_empty() and game.active():
			var old := chef.pos
			_advance(FRAME)
			distance += old.distance_to(chef.pos)
			walking_time += FRAME
			frames += 1
			if frames>400 or not game.plan.walkable(Plan.grid(chef.pos)):
				error = "路线越界 "+key
				return
	_advance(_delay())


func _slot(kind: String) -> String:
	if kind=="wok" and game.plan.kind=="loft" and game.placement.gear[10]=="wok":
		return "s10"
	return "s%d"%game.placement.gear.find(kind)


func _make(id: String) -> void:
	if not _active():
		return
	var item := StationLibrary.find_item(id)
	if item.is_ingredient():
		if game.refill.get(id,0)>0:
			_advance(game.refill[id]+0.08)
		tap(id)
	elif item.on_plate:
		for r in StationLibrary.recipes:
			if r.output_item==item:
				for part in r.inputs:
					if part!=&"plate":
						_make(part)
				break
		tap(_slot("rack"))
	else:
		var key := _slot(Book.GEAR[StationLibrary.machine_for(item)])
		for r in StationLibrary.recipes:
			if r.output_item!=item:
				continue
			for part in r.inputs:
				_make(part)
				tap(key)
			break
		if _active():
			while _active() and game.stoves[key].time>0:
				_advance(game.stoves[key].time+0.12)
			tap(key)
	if _active() and game.hand!=id:
		error = "制作%s 得到%s %s"%[id,game.hand,game.note]


func _wash(needed: int) -> void:
	var wash_attempts := 0
	while _active() and game.clean<needed:
		if game.state in ["warning","moving"]:
			_advance(maxf(FRAME,game.transition_left))
			continue
		wash_attempts += 1
		if wash_attempts>8:
			error = "回盘未完成"
			return
		var sink := _slot("sink")
		if game.stoves[sink].time>0:
			_advance(game.stoves[sink].time+0.1)
			continue
		var source := ""
		for key in game.dirty:
			if game.dirty[key]>0:
				source = key
				break
		if not source:
			error = "缺少可洗的盘子"
			return
		tap(source)
		tap(sink)
		if _active() and game.hand:
			error = "洗盘失败 "+game.note


func _relay() -> void:
	var goal: String = game.orders.stage.goal
	var count := game.orders.relayed
	if goal=="relay" and count<2:
		tap("sendL")
		_advance(Kitchen.SEND+0.1)
		tap("sendR")
	elif (goal in ["circuit","lines"] and count==0) or (goal=="tubes" and count<3):
		var key := "ring_w"
		if goal=="lines":
			tap("pedal")
			key = "upper_r"
		elif goal=="tubes":
			key = "pipe_ne" if game.plan.belt_exit("pipe_ne",false) else "pipe_nw"
		var outlet := game.plan.belt_exit(key,game.flipped)
		tap(key)
		_advance(Kitchen.HAUL+0.1)
		tap(outlet)

# 多菜制作途中客人可能已经走了。清掉手中成品，盘子仍需回收清洗。
func _send_or_clear(t: Dictionary) -> void:
	if game.orders.live.has(t):
		tap(t.port,t.number)
	if game.hand: tap("bin")


func _complete(t: Dictionary) -> void:
	var cook := []
	var plates := 0
	for dish in t.need:
		if StationLibrary.find_item(dish).on_plate:
			plates += 1
		if game.reserve[dish]<=0:
			cook.append(dish)
	_wash(plates)
	var tray := "pass_w" if game.plan.cell_of(t.port).x<0 else "pass_e"
	if not game.plan.fixed.has(tray): tray = _slot("tray")
	var stack: bool = cook.size()>1 and cook.size()==t.need.size() and game.stoves.has(tray)
	for j in cook.size():
		_make(cook[j])
		if not _active():
			return
		_relay()
		if stack: tap(tray)
		else: _send_or_clear(t)
	if not _active():
		return
	if stack:
		tap(tray)
		_send_or_clear(t)
		while _active() and game.platter:
			tap(tray)
			if not game.hand:
				error = "托盘未能拆餐"
				return
			tap("bin")
			tap(tray)
		if game.hand: tap("bin")
	if _active() and not game.orders.live.has(t):
		return
	var left: int = t.need.size()
	for j in left:
		if game.orders.live.has(t): tap(t.port,t.number)
	if _active() and t.need and game.orders.live.has(t):
		error = "第 %d 单漏送 %s %s"%[t.number,str(t.need),game.note]


func play(n: int, layout: Dictionary, variant := 0, trial := -1, perks := {}) -> void:
	if trial>=0:
		varying = true
		rng.seed = 104729*trial+1789
		reaction = clampf(rng.randfn(1.04,0.22),0.30,1.52)
	game = Kitchen.new()
	game.start(n,layout,false,variant,perks)
	chef = Runner.new()
	chef.setup(game)
	var loops := 0
	while _active() and steps<1500 and loops<5500:
		loops += 1
		if game.state!="live":
			_advance(maxf(FRAME,game.transition_left))
			continue
		if game.orders.live.is_empty():
			var pending: Array = game.orders.rush.batches[game.orders.wave]
			var next: float = pending[game.orders.cursor][0]+game.orders.batch_start
			var rest := maxf(FRAME,next-game.orders.now)
			idle += rest
			_advance(rest)
			continue
		var t: Dictionary = game.orders.live[0]
		_complete(t)
		history.append([t.number,snappedf(game.orders.now,0.01),snappedf(game.orders.now-t.until+t.wait,0.01),t.wait,t.meal,t.port,t.menu])
	if _active():
		error = "停在第 %d 单，%s"%[game.orders.served+1,game.note]


func summary() -> String:
	return "PLAY %d %s %.2fs %d actions %d served %d fast %.1fs idle peak %d min %.1f%% %s %s"%[
		game.index+1,game.state,game.orders.now,steps,game.orders.served,game.orders.fast,idle,peak,
		fastest*100,game.orders.failure,error]
