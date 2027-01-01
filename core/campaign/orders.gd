extends RefCounted
## 一张票代表一位顾客，每幕收齐订单才换景。到店立即占用窗口并开始计时，绝不靠打烊跳过尾单。
const Book := preload("res://core/campaign/chapters.gd")
const Rush := preload("res://core/campaign/rush.gd")
const LIMIT := 10
signal dish_served(ticket: int, port: String, food: String)
var rush := Rush.new()
var meal := -1
var alerted := -1
var quick_windows := {}
var quick_acts := {}
var triples := 0
var stage: Dictionary
var wave := 0
var cursor := 1
var now := 0.0
var batch_start := 0.0
var arrival_pause := -1.0
var next_port := 0
var arrivals := 0
var served := 0
var burned := 0
var fast := 0
var errors := 0
var trashed := 0
var washed := 0
var relayed := 0
var paired := 0
var by_port := {}
var quick_dishes := {}
var quick_cutlets := {}
var final_fast := 0
var streak := 0
var best_streak := 0
var quick_pairs := 0
var fresh := 0
var fresh_done := 0
var live := []
var failure := ""
var last_result := ""
var total := 0
var missed := 0
var receipts := []
var first_error := ""
var first_error_meal := -1
var patience_bonus := 0.0
var extended := 0.0
var sales := 0
var tips := 0
var rewards := 0
var combo := 0
var base := 0
var quota := 0
var silver := 0
var gold := 0
var ceiling := 0
var audit := []
var challenge_broken := false
var level := 0


func earned() -> int:
	return sales+tips+rewards


func settled() -> int:
	return served+missed


func price(menu: Array) -> int:
	var sum := 0
	for id in menu:
		var item := StationLibrary.find_item(id)
		if item: sum += item.price
	return sum


func quote() -> void:
	base = 0
	ceiling = 0
	var count := 0
	for i in range(wave,stage.phases.size()):
		for entry in rush.batches[i].slice(1):
			var amount := price(Array(String(entry[1]).split(" ")))
			count += 1
			base += amount
			ceiling += amount + GameState.speedy_tip(amount) + GameState.streak_reward(count)
	quota = maxi(1,roundi(base*Book.percent(level)/100.0))
	# 从原通关线到完美出餐上限分档，保留追分余地，不按固定倍数抬高后期目标。
	silver = quota + maxi(1,roundi((ceiling-quota)*0.40))
	gold = quota + maxi(2,roundi((ceiling-quota)*0.75))


func wrong() -> void:
	errors += 1
	combo = 0
	mistake("送错订单")
	if stage.goal in ["right","station","mist"] or (stage.goal=="sorting" and final_wave()):
		challenge_broken = true


func record(t: Dictionary, delivered: bool, quick: bool) -> void:
	audit.append([t.number,snappedf(now,0.001),int(quick),snappedf(t.get("born",t.until-t.wait),0.001),int(delivered),errors])
	if not delivered:
		combo = 0
		return
	var bill := price(t.menu)
	combo += 1
	sales += bill
	if quick: tips += GameState.speedy_tip(bill)
	rewards += GameState.streak_reward(combo)



func mistake(reason: String) -> void:
	if first_error.is_empty():
		first_error_meal = maxi(0,meal)
		first_error = "%s · %s"%[rush.meals[maxi(0,meal)].title,reason] if rush.meals else reason


# 单波复练保留当时的地形与菜单，使用干净的厨房，不向正式局交成绩。
func drill(which: int) -> void:
	var row: Dictionary = rush.meals[which].duplicate()
	wave = row.phase
	stage = stage.duplicate(true)
	stage.phases.resize(wave+1)
	stage.goal = "fast"
	stage.count = 0
	stage.task = "练习本波"
	var selected := [rush.batches[wave][0]]
	for k in range(1,rush.batches[wave].size()):
		var entry: Array = rush.batches[wave][k]
		if entry[3]==which:
			selected.append([entry[0]-row.start,entry[1],entry[2],0])
	if stage.has("second_at"):
		stage.second_at = maxi(0,stage.second_at-row.first+1)
	row.start = 0.0
	row.first = 1
	rush.meals = [row]
	rush.batches[wave] = selected
	total = row.size
	stage.orders = total
	quote()
	stage.seconds = ceili(selected.back()[0])+int(stage.patience)+16



func setup(index: int, variant := 0) -> void:
	stage = Book.STAGES[index]
	rush.build(index,stage,variant)
	total = Book.count_orders(index)
	level = index
	quote()


func next_wave() -> void:
	wave += 1
	cursor = 1
	arrival_pause = -1.0
	batch_start = maxf(batch_start,now-float(rush.batches[wave][1][0]))
	next_port = 0


func doors(ports: Array) -> Array:
	if stage.has("second_at") and arrivals < stage.second_at:
		return [ports[0]]
	return ports


func _choose(ports: Array) -> String:
	var least := LIMIT+1
	var choice := 0
	for off in ports.size():
		var i := (next_port+off)%ports.size()
		var count := 0
		for t in live:
			if t.port == ports[i]:
				count += 1
		if count < least:
			least = count
			choice = i
	next_port = (choice+1)%ports.size()
	return ports[choice]


## 每个窗口从中心向两侧分配空位。新客入座或旧客离开不会移动其他人的点击区域。
func _seat(port: String) -> int:
	var mask := 0
	for t in live:
		if t.port==port:
			mask |= 1<<t.seat
	for pos in LIMIT:
		if not (mask & (1<<pos)):
			return pos
	return 0


# 天色和表盘共用出单进度。满座、等清台和换景都不能把时钟拨回去。
func service_minutes() -> float:
	if not rush.meals: return 420.0
	var i := maxi(0,meal)
	var here: Dictionary = rush.meals[i]
	var elapsed: float = (arrival_pause if arrival_pause>=0 else now)-batch_start-here.start
	var end: float = rush.batches[here.phase].back()[0]+5.0
	var target := minf(1320.0,here.minute+120.0)
	if i+1<rush.meals.size():
		var upcoming: Dictionary = rush.meals[i+1]
		end = upcoming.start
		target = upcoming.minute
	return lerpf(here.minute,target,clampf(elapsed/maxf(.01,end-here.start),0,1))


func next_meal_in() -> float:
	if meal+1>=rush.meals.size():
		return INF
	var clock := arrival_pause if arrival_pause>=0.0 else now
	return maxf(0.0,batch_start+rush.meals[meal+1].start-clock)


func arrivals_due(ports: Array) -> void:
	var row: Array = rush.batches[wave]
	if live.size()>=LIMIT:
		if arrival_pause<0:
			arrival_pause = now
		return
	if arrival_pause>=0:
		batch_start += now-arrival_pause
		arrival_pause = -1.0
	while cursor<row.size() and live.size()<LIMIT:
		var spec: Array = row[cursor]
		if now-batch_start < float(spec[0]):
			break
		meal = spec[3]
		arrivals += 1
		if arrivals==stage.get("second_at",-1):
			next_port = 1
		var place := _choose(doors(ports))
		var dishes := Array(String(spec[1]).split(" "))
		live.append({"number":arrivals,"born":now,"meal":meal,"sequence":cursor,"port":place,"seat":_seat(place),"need":dishes,"menu":dishes.duplicate(),"wait":float(spec[2])+patience_bonus,
			"until":now+float(spec[2])+patience_bonus,"first":-1.0,"pieces":dishes.size()})
		cursor += 1
		if live.size()==LIMIT:
			arrival_pause = now
		Sfx.play(&"arrive",-14.0)
	if alerted<=meal and next_meal_in()<=Rush.NOTICE:
		alerted = meal+1
		Sfx.play(&"ping",-9.0,1.14)


func wave_complete() -> bool:
	return live.is_empty() and cursor>=rush.batches[wave].size()


func fail(reason: String) -> void:
	if failure.is_empty():
		failure = reason
		mistake(reason)


func expire() -> void:
	for i in range(live.size()-1,-1,-1):
		var ticket: Dictionary = live[i]
		if ticket.until<=now:
			missed += 1
			if first_error.is_empty() and rush.meals:
				first_error_meal = ticket.meal
				first_error = "%s第 %d 单超时"%[rush.meals[ticket.meal].title,ticket.number]
			record(ticket,false,false)
			if pair_limit(ticket)>0 and ticket.pieces>1: challenge_broken = true
			live.remove_at(i)


func pair_limit(ticket: Dictionary = {}) -> int:
	if ticket.get("pieces",0)==3 and (stage.goal=="tubes" or (stage.goal=="feast" and final_wave())):
		return 12
	if stage.goal=="banquet":
		return 10
	return 8 if stage.goal=="pair" else 0


func find_ticket(number: int) -> Dictionary:
	for t in live:
		if number==t.number:
			return t
	return {}


func wants(port: String, food: String, number := 0) -> Dictionary:
	var ticket := {}
	for t in live:
		if (number and number!=t.number) or t.port!=port or not t.need.has(food):
			continue
		# 同窗有重样时先交齐已经开送的拼单，再按到店次序分配。
		if ticket.is_empty() or (t.first>=0 and ticket.first<0) or ((t.first>=0)==(ticket.first>=0) and t.number<ticket.number):
			ticket = t
	return ticket


func deliver(port: String, food: String, transferred: bool, number := 0) -> bool:
	var t := wants(port,food,number)
	var dish := Book.name_of(food)
	if t.is_empty():
		if number and not wants(port,food).is_empty():
			last_result = "同一扇窗的另一位顾客点了"+dish
			return false
		wrong()
		last_result = "这扇窗还没有人点"+dish
		for other in live:
			if other.port!=port and other.need.has(food):
				last_result = dish+"请送到"+Book.name_of(other.port)
				break
		last_result += " · 连击中断"
		return false
	if transferred:
		relayed += 1
	t.need.erase(food)
	dish_served.emit(t.number,port,food)
	if not t.need.is_empty():
		if t.first<0:
			t.first = now
		last_result = "已送"+dish+"，还差"+Book.name_of(t.need[0])
		return true
	if t.pieces>1 and pair_limit(t)>0 and now-t.first>pair_limit(t):
		challenge_broken = true
	if t.pieces==2 and now-t.first<=maxi(8,pair_limit()):
		paired += 1
	if t.pieces==3 and now-t.first<=12.0:
		triples += 1
	var quick: bool = t.until-now >= t.wait*0.5
	if quick:
		fast += 1
		quick_acts[wave] = quick_acts.get(wave,0)+1
		by_port[port] = by_port.get(port,0)+1
		if final_wave():
			final_fast += 1
		for id in t.get("menu", [food]):
			quick_dishes[id] = quick_dishes.get(id,0)+1
			if id=="chicken_steak":
				quick_cutlets[wave] = true
		if t.pieces==2:
			quick_pairs += 1
			quick_windows[port] = true
	# 连击按交齐顺序算。换岸前三单按到店编号算，后来的简单订单不能顶替。
	if stage.goal=="streak" or (stage.goal=="station" and final_wave()):
		streak = streak+1 if quick else 0
		best_streak = maxi(best_streak,streak)
	if stage.goal=="fresh" and final_wave() and t.sequence<=3:
		fresh_done += 1
		if quick:
			fresh += 1
	var before := earned()
	record(t,true,quick)
	receipts.append([t.number,snappedf(now,0.001),int(quick),snappedf(t.get("born",t.until-t.wait),0.001),t.menu])
	if extended>0:
		for other in live:
			if other!=t: other.until = minf(now+other.wait,other.until+extended)
	served += 1
	live.erase(t)
	last_result = ("快单" if quick else "送达")+" +¥%d · %d 连"%[earned()-before,combo]
	return true


func burn() -> void:
	burned += 1
	mistake("烧焦")
	if stage.goal in ["golden","combo","banquet","double"] or (stage.goal=="turn" and final_wave()):
		challenge_broken = true


func discard() -> void:
	trashed += 1
	mistake("丢弃食物")
	if stage.goal in ["tidy","snow_fast"]:
		challenge_broken = true


func final_wave() -> bool:
	return wave==stage.phases.size()-1


func goal_ports() -> Array:
	match stage.map:
		"river": return ["left","right"]
		"train": return ["head","tail"]
	return ["west","east"]


func goal_count() -> int:
	match stage.goal:
		"fast","snow_fast": return fast
		"cabins": return quick_windows.size()
		"double": return quick_dishes.get("double_burger",0)
		"tubes": return relayed
		"floors": return mini(2,quick_acts.get(0,0))+mini(2,quick_acts.get(1,0))
		"mist": return quick_pairs
		"feast": return quick_acts.size()
		"both":
			var ends := goal_ports()
			return int(by_port.has(ends[0]))+int(by_port.has(ends[1]))
		"variety": return int(quick_dishes.has("fries"))+int(quick_dishes.has("potato_shred_plated"))
		"streak","station": return best_streak
		"fresh": return fresh
		"combo": return quick_pairs
		"circuit": return mini(3,fast)+int(relayed>0)
		"signature": return quick_dishes.get(stage.dish,0)
		"turn","sorting": return final_fast
		"cutlet": return quick_cutlets.size()
		"lines": return mini(2,by_port.get("red",0))+mini(2,by_port.get("blue",0))+int(relayed>0)
		"relay": return relayed
		"pair","banquet": return paired
		"wash": return washed
		"golden": return int(burned==0)
		"right": return int(errors==0)
		"tidy": return int(trashed==0)
	return 0


func target() -> int:
	match stage.goal:
		"circuit": return 4
		"lines": return 5
		"banquet","pair": return rush.pairs
	return stage.get("count",1 if stage.goal in ["golden","right","tidy","wash"] else 2)


func objective() -> String:
	match stage.goal:
		"snow_fast": return "不丢弃 · 快单 %d/3"%mini(fast,3)
		"double": return "不烧焦 · 双层堡快单 %d/1"%mini(goal_count(),1)
		"cabins": return "双拼快单 · 松屋%s 杉屋%s"%["✓" if quick_windows.has("chalet_w") else "○","✓" if quick_windows.has("chalet_e") else "○"]
		"tubes": return "竹筒交付 %d/3 · 三拼 12 秒"%mini(relayed,3)
		"floors": return "快单 · 下层 %d/2 上层 %d/2"%[mini(2,quick_acts.get(0,0)),mini(2,quick_acts.get(1,0))]
		"mist": return "零错口 · 双拼快单 %d/2"%mini(2,quick_pairs)
		"feast": return "快单 %d/3 幕 · 末幕三拼 12 秒"%quick_acts.size()
		"circuit": return "快单 %d/3 · 转送交付 %d/1"%[mini(fast,3),mini(relayed,1)]
		"signature": return "%s快单 %d/2"%[Book.name_of(stage.dish),mini(2,goal_count())]
		"turn": return "不烧焦 · 改向后快单 %d/2"%mini(2,final_fast) if final_wave() else "改向后不烧焦，完成 2 次快单"
		"cutlet": return "鸡排快单 · 转前%s  转后%s"%["✓" if quick_cutlets.has(0) else "○","✓" if quick_cutlets.has(1) else "○"]
		"banquet": return "不烧焦 · 10 秒双拼 %d/%d"%[paired,target()]
		"lines": return "快单 红%d/2 蓝%d/2 · 转送%d/1"%[mini(2,by_port.get("red",0)),mini(2,by_port.get("blue",0)),mini(1,relayed)]
		"sorting": return "零错口 · 移台后快单 %d/3"%mini(final_fast,3) if final_wave() else "移台后零错口，完成 3 次快单"
	if stage.goal in ["golden","right","tidy"]:
		return stage.task
	if stage.goal=="both":
		var ends := goal_ports()
		return "%s%s · %s%s 快单"%[Book.name_of(ends[0]),"✓" if by_port.has(ends[0]) else "○",Book.name_of(ends[1]),"✓" if by_port.has(ends[1]) else "○"]
	if stage.goal=="variety":
		return "土豆丝%s · 薯条%s 快单"%["✓" if quick_dishes.has("potato_shred_plated") else "○","✓" if quick_dishes.has("fries") else "○"]
	if stage.goal=="fresh":
		return stage.task if not final_wave() else "前三单快单 %d / 2 · 余 %d 单"%[fresh,3-fresh_done]
	if stage.goal=="station" and not final_wave():
		return stage.task
	if stage.goal in ["streak","station"]:
		var rule := "零错口 · " if stage.goal=="station" else ""
		return rule+("连续快单 ✓" if best_streak>=target() else "连续快单 %d / %d"%[streak,target()])
	if stage.goal=="combo":
		return "不烧焦 · 双拼快单 %d / 2"%quick_pairs
	return "%s  %d / %d"%[{"fast":"快单","relay":"转送交付","pair":"8 秒双拼","wash":"洗回盘子"}[stage.goal],goal_count(),target()]


func finish() -> void:
	if settled()!=total or not live.is_empty(): return
	if earned()<quota:
		fail("营业额还差 ¥%d · 半程内上齐有小费，每 5 连有赏钱"%(quota-earned()))


func bonus_star() -> bool:
	return not challenge_broken and goal_count()>=target()


func quick_goal() -> int:
	return ceili(total*0.75)


func projected_stars() -> int:
	if failure or earned()<quota: return 0
	if earned()<silver or not bonus_star(): return 1
	if earned()<gold or fast<quick_goal(): return 2
	return 3


func stars() -> int:
	return projected_stars() if settled()==total else 0
