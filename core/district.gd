extends RefCounted
## 钱包和菜谱全街共享。随玩家走的厨房与各店代班设备分开，切店只交接库存和路线。
const SITES := [
	{"name": "街头老摊", "tag": "起家小摊", "at": 1, "fav": "fries", "route": 0, "price": 0, "rent": 0},
	{"name": "放学巷", "tag": "炸物小铺", "at": 7, "fav": "nuggets", "route": 1, "price": 220, "rent": 9},
	{"name": "写字楼前", "tag": "汉堡快餐", "at": 13, "fav": "burger", "route": 2, "price": 340, "rent": 14},
	{"name": "巷口食堂", "tag": "家常小炒", "at": 19, "fav": "tomato_egg_plated", "route": 3, "price": 440, "rent": 18},
	{"name": "树下茶座", "tag": "饮品甜点", "at": 25, "fav": "ice_cream", "route": 4, "price": 520, "rent": 22},
	{"name": "灯市广场", "tag": "招牌盖饭", "at": 31, "fav": "chicken_rice_plated", "route": 3, "price": 680, "rent": 29},
]
const FEST_COST := 90
## 基准客数、当地能接受的最高单价、代班底薪。同一份盖饭在校门口很难卖到灯市价。
const FOOTFALL := [5.5, 6.5, 4.6, 5.0, 7.0, 4.2]
const CEILING := [19, 22, 50, 44, 25, 60]
const WAGE := [17, 18, 24, 22, 20, 27]
const SERVICE_LIMIT := 60
const FULL_SUPPORT_ORDERS := 4
var support := 1.0
var sites: Array = []
var active := 0
var seats := 0
var festival := 0
var last_day := 0
var reports: Array = []
var street_sales := 0
var street_orders := 0
var notice := ""


func restore(data: Dictionary) -> void:
	sites.clear()
	var saved: Array = data.get("sites", [])
	for i in SITES.size():
		var site := {"owned": i == 0, "lease": false, "crew": 0, "sign": 0, "stock": {}, "average": {},
			"sales": 0, "orders": 0, "route": SITES[i].route, "dish": SITES[i].fav,
			"gear": 1, "wear": 0, "practice": 0, "opened": 0}
		if i < saved.size():
			site.merge(saved[i], true)
			if not saved[i].has("practice"):
				site.practice = mini(60, int(site.orders))
		site.gear = clampi(int(site.gear), 1, 3)
		site.crew = clampi(int(site.crew), 0, 3)
		site.wear = clampi(int(site.wear), 0, 100)
		site.practice = maxi(0, int(site.practice))
		sites.append(site)
	active = clampi(int(data.get("active", 0)), 0, sites.size() - 1)
	if not sites[active].owned:
		active = 0
	seats = clampi(int(data.get("seats", 0)), 0, 3)
	festival = int(data.get("festival", 0))
	last_day = int(data.get("last", 0))
	reports = data.get("reports", []).duplicate(true)
	support = clampf(float(data.get("support", 1.0)), 0.0, 1.1)
	street_orders = int(data.get("orders", 0))
	street_sales = int(data.get("sales", 0))
	notice = ""


func pack() -> Dictionary:
	return {"sites": sites.duplicate(true), "active": active, "seats": seats, "festival": festival,
		"last": last_day, "support": support, "reports": reports.duplicate(true), "sales": street_sales, "orders": street_orders}


func count() -> int:
	return sites.filter(func(s): return s.owned).size()


func flow() -> float:
	return 1.0 + int(sites[active].sign) * 0.08


func interest(item: ItemDef) -> float:
	return 1.65 if active != 0 and String(item.id) == sites[active].dish else 1.0


func rental(i: int) -> int:
	return SITES[i].rent if sites[i].lease else 0


func price(i: int, lease: bool) -> int:
	return ceili(0.25 * SITES[i].price) if lease else int(SITES[i].price)


func open(i: int, lease: bool) -> bool:
	if i <= 0 or i >= sites.size() or sites[i].owned or GameState.day_index < SITES[i].at:
		return false
	if not GameState.spend(price(i, lease)):
		return false
	sites[i].owned = true
	sites[i].lease = lease
	sites[i].opened = GameState.day_index
	if not GameState.can_cook(StringName(sites[i].dish)):
		sites[i].dish = "fries"
	notice = SITES[i].name + "开张了。请调料或进货，再安排人手。"
	return true


func buy_out(i: int) -> bool:
	if not sites[i].lease or not GameState.spend(price(i, false) - price(i, true)):
		return false
	sites[i].lease = false
	return true


func attend(i: int) -> bool:
	if not sites[i].owned or active == i or GameState.stage == &"day":
		return false
	sites[active].stock = GameState.stock.duplicate()
	sites[active].average = GameState.ledger.average.duplicate()
	sites[active].route = GameState.plan.route
	active = i
	GameState.stock.clear()
	for it in GameState.ingredients():
		GameState.stock[it.id] = int(sites[i].stock.get(it.id, 0))
	GameState.ledger.average = sites[i].average.duplicate()
	sites[i].stock.clear()
	sites[i].average.clear()
	GameState.plan.route = int(sites[i].route)
	GameState.plan.signature = ""
	GameState.plan.paused.clear()
	notice = "明天亲自看守" + String(SITES[i].name) + "，进货页已切换到该店。"
	return true


func warehouse(i: int) -> Dictionary:
	return GameState.stock if i == active else sites[i].stock


func _average(i: int) -> Dictionary:
	return GameState.ledger.average if i == active else sites[i].average


func stock(i: int, id: StringName) -> int:
	return int(warehouse(i).get(id, 0))


func _unit(i: int, id: StringName) -> float:
	return float(_average(i).get(String(id), StationLibrary.find_item(id).cost))


func _add(i: int, id: StringName, n: int, value: float) -> void:
	var old := stock(i, id)
	var average := _average(i)
	average[String(id)] = (_unit(i, id) * old + value) / (old + n)
	var bin := warehouse(i)
	bin[id] = old + n


func transfer(from: int, to: int, id: StringName, n: int) -> bool:
	var material := StationLibrary.find_item(id)
	if from == to or n <= 0 or not material or not material.is_ingredient():
		return false
	if not sites[from].owned or not sites[to].owned or stock(from, id) < n:
		return false
	var src := warehouse(from)
	_add(to, id, n, _unit(from, id) * n)
	src[id] = stock(from, id) - n
	return true


func dish(i: int) -> ItemDef:
	return StationLibrary.find_item(StringName(sites[i].dish))


func switch_dish(i: int, dir := 1) -> void:
	var choices := GameState.day_menu().filter(func(it): return GameState.can_cook(it.id))
	if choices.is_empty():
		return
	var current := choices.find(dish(i))
	sites[i].dish = String(choices[posmod(current + dir, choices.size())].id)


func portions(i: int) -> int:
	var counts := StationLibrary.counts_of(dish(i))
	var total := 99999
	for raw in counts:
		total = mini(total, stock(i, raw) / int(counts[raw]))
	return 0 if counts.is_empty() else total


func kit_cost(i: int, n: int) -> int:
	var amount := 0
	var counts := StationLibrary.counts_of(dish(i))
	for raw in counts:
		amount += ceili(float(GameState.crate_price_today(raw)) * n * counts[raw] / StationLibrary.find_item(raw).crate_size)
	return amount


func supply(i: int, n: int) -> bool:
	if not sites[i].owned or n < 1 or not GameState.spend(kit_cost(i, n), "stock"):
		return false
	var counts := StationLibrary.counts_of(dish(i))
	for raw in counts:
		var units := int(counts[raw]) * n
		var paid := ceili(float(GameState.crate_price_today(raw)) * units / StationLibrary.find_item(raw).crate_size)
		_add(i, raw, units, paid)
	notice = "%s 已补足 %d 份%s原料" % [SITES[i].name, n, dish(i).display_name]
	return true


func upgrade_sign(i: int) -> bool:
	if not sites[i].owned or sites[i].sign >= 3 or not GameState.spend(65 + 65 * int(sites[i].sign)):
		return false
	sites[i].sign += 1
	return true


func add_seats() -> bool:
	if seats >= 3 or not GameState.spend(120 + 90 * seats):
		return false
	seats += 1
	return true


func host_festival() -> bool:
	if GameState.day_index < 19 or GameState.life.day_plan(GameState.day_index).event != 0:
		return false
	if not GameState.spend(FEST_COST, "promotion"):
		return false
	festival = GameState.day_index
	notice = "美食节已安排。聚餐增多，全街小摊更热闹。"
	return true


## 新店用一个章节积累回头客。旧档、老摊按成熟店算。
func awareness(i: int) -> float:
	var opened := int(sites[i].opened)
	if opened <= 0:
		return 1.0
	return clampf(0.64 + 0.06 * (GameState.day_index - opened) + 0.06 * int(sites[i].sign), 0.64, 1.0)


func crew_level(i: int) -> int:
	return mini(4, 1 + int(sites[i].practice) / 20)


func payroll(i: int) -> int:
	return (int(WAGE[i]) + (crew_level(i) - 1) * 2) * int(sites[i].crew)


func gear_cost(i: int) -> int:
	return (120 + 24 * i) * int(sites[i].gear) if sites[i].gear < 3 else 0


func upgrade_gear(i: int) -> bool:
	var cost := gear_cost(i)
	if not sites[i].owned or cost <= 0 or not GameState.spend(cost):
		return false
	sites[i].gear += 1
	sites[i].wear = 0
	notice = "%s 代班设备已升级，磨损清零。" % SITES[i].name
	return true


func service_cost(i: int) -> int:
	return 22 + 10 * int(sites[i].gear)


func maintain(i: int) -> bool:
	if not sites[i].owned or sites[i].wear <= 0 or not GameState.spend(service_cost(i), "repair"):
		return false
	sites[i].wear = 0
	notice = "%s 的代班设备已保养。" % SITES[i].name
	return true


func production_speed(i: int) -> float:
	# 新班组从八成效率起步。过了磨合期，练熟的收益逐渐变小。
	var factor := (1 + 0.20 * (int(sites[i].gear) - 1)) * float([0.80, 0.94, 1.04, 1.12][crew_level(i) - 1])
	return factor * (0.60 if sites[i].wear >= 100 else (0.80 if sites[i].wear >= SERVICE_LIMIT else 1.0))


func fit(i: int, item: ItemDef) -> int:
	if String(item.id) == SITES[i].fav:
		return 2
	if i == 5:
		return int("rice" in String(item.id))
	if i == 0:
		return int(item.price <= 22)
	return int(GameState.plan.liked(item, SITES[i].route))


func rivals(i: int) -> int:
	var copies := 0
	for k in sites.size():
		if k != active and k != i and sites[k].owned and sites[k].crew > 0 and sites[k].dish == sites[i].dish and portions(k) > 0:
			copies += 1
	return copies


## 街坊靠亲营店带来。没有成交时仍有少量路人，员工照常领工钱。
func customer_support(done: int, quality: int, personal := FULL_SUPPORT_ORDERS) -> float:
	if done <= 0:
		return 0.12
	var service := 0.20 + 0.50 * minf(1, done / 10.0) + 0.38 * clampf(quality / 100.0, 0, 1)
	# 只认有玩家参与交付并结清的订单。两人合作、同一桌多次送菜都算一桌。
	return service * (0.55 + 0.45 * clampi(personal, 0, FULL_SUPPORT_ORDERS) / float(FULL_SUPPORT_ORDERS))


func predict(i: int, fraction := 1.0) -> Dictionary:
	var staff := int(sites[i].crew)
	var item := dish(i)
	var cal := GameState.life.day_plan(GameState.day_index)
	var match_level := fit(i, item)
	var copies := rivals(i)
	var popularity := float([0.54, 0.94, 1.15][match_level]) * (1.0 + int(sites[i].sign) * 0.09 + seats * 0.03)
	popularity *= support * awareness(i) / (1.0 + copies * 0.25)
	if int(cal.event) == 6:
		popularity *= 1.5
	if int(cal.sky) == 2:
		popularity *= 0.8
	if int(cal.sky) == 3 and String(item.id) in GameState.life.COLD:
		popularity *= 1.3
	var duration := clampf(fraction, 0, 1)
	var demand := floori(float(FOOTFALL[i]) * (0.76 + GameState.rating * 0.08) * popularity * duration)
	var speed := production_speed(i)
	# 后厨流水作业，长工序和装盘都要占人手。不能把一份盖饭当作一杯饮料来卖。
	var work := 5.5 + StationLibrary.seconds_of(item) + (2.5 if item.on_plate else 0.0)
	for n in StationLibrary.counts_of(item).values():
		work += float(n) * 0.9
	var capacity := floori(staff * 31.0 / work * speed * duration)
	var possible := GameState.can_cook(item.id)
	var sales := mini(mini(demand, capacity), portions(i)) if possible else 0
	var tip := "客流已满足"
	if not possible:
		tip = "缺设备或配方"
	elif staff == 0:
		tip = "尚未排班"
	elif demand == 0:
		tip = "亲营店需先接好订单" if support < 0.5 else "换本地偏爱的菜"
	elif sales < mini(demand, capacity):
		tip = "缺料 %d 份" % (mini(capacity, demand) - sales)
	elif capacity < demand:
		tip = "设备需要保养" if sites[i].wear >= SERVICE_LIMIT else "可增员或升级本店设备"
	elif copies:
		tip = "同菜分流，试试别的菜"
	elif match_level == 0:
		tip = "当地不太爱点"
	var wages := ceili(payroll(i) * duration)
	var price_each := clampi(roundi(item.price * float([0.60, 0.78, 0.90][match_level])), 1, int(CEILING[i]))
	var utilities := ceili(sales * (1.0 + 0.25 * StationLibrary.seconds_of(item)))
	var gross := sales * price_each
	var cost := 0.0
	var counts := StationLibrary.counts_of(item)
	for raw in counts:
		cost += _unit(i, raw) * int(counts[raw]) * sales
	var cash := gross - wages - rental(i) - utilities
	return {"site": i, "name": SITES[i].name, "dish": item.display_name, "sold": sales, "gross": gross,
		"food": roundi(cost), "wage": wages, "rent": rental(i), "cash": cash, "net": cash - roundi(cost),
		"demand": demand, "capacity": capacity, "speed": speed, "tip": tip, "price": price_each,
		"fit": match_level, "copies": copies, "utilities": utilities, "support": support,
		"lost": maxi(mini(capacity, demand) - sales, 0) if possible else 0}


func settle(fraction: float, quality := -1, personal := FULL_SUPPORT_ORDERS) -> Array:
	var day := GameState.day_index
	if last_day == day:
		return reports
	last_day = day
	if quality < 0:
		quality = GameState.service_score(GameState.orders_done, GameState.orders_lost, GameState.wait_total / maxi(1, GameState.orders_done), 0)
	support = customer_support(GameState.orders_done, quality, personal)
	reports.clear()
	# 同菜分流按开店时库存判断。先统一计算，避免排在前面的店清空库存后改变后店需求。
	var forecasts := {}
	for i in sites.size():
		if i != active and sites[i].owned:
			forecasts[i] = predict(i, fraction)
	sites[active].orders += GameState.orders_done
	sites[active].sales += GameState.day_revenue
	for i in sites.size():
		if not sites[i].owned:
			continue
		var row: Dictionary
		if i == active:
			var rent := rental(i)
			if rent == 0:
				continue
			row = {"site": i, "name": SITES[i].name, "dish": "亲自看店", "sold": 0, "gross": 0, "food": 0,
				"wage": 0, "rent": rent, "cash": -rent, "net": -rent, "lost": 0}
		else:
			row = forecasts[i]
			sites[i].practice += int(row.sold)
			var wear := int(row.sold) + (1 if row.sold > 0 else 0)
			if GameState.journey.projects.has("care"):
				wear = ceili(wear * 0.5)
			sites[i].wear = mini(100, int(sites[i].wear) + wear)
			var counts := StationLibrary.counts_of(dish(i))
			for raw in counts:
				sites[i].stock[raw] = stock(i, raw) - int(counts[raw]) * int(row.sold)
			sites[i].sales += row.gross
			sites[i].orders += row.sold
			street_orders += int(row.sold)
			street_sales += int(row.gross)
		reports.append(row)
		GameState.money += int(row.cash)
		GameState.week_revenue += int(row.gross)
		GameState.ledger.today.branches += int(row.net)
	if reports:
		GameState.money_changed.emit(GameState.money)
	return reports.duplicate(true)
