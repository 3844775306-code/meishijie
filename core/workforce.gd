extends RefCounted
## 一岗一人，预付工时，没用完的顺延。第一个岗位沿用旧存档里的小工。
const NAMES := ["备菜员", "洗碗工", "厨师", "服务员", "店长"]
const NOTES := ["从料箱搬到前处理台，可放托盘备两份", "收脏盘、清洗、归架", "按单做菜、照看炉火，清理焦块",
	"抢救将糊的菜，装盘送到对应窗口", "补货维修，留足账单钱，可跨岗救火"]
const RATE := [1.0, 0.45, 1.25, 0.8, 0.5]
const RULES := [["常备两份", "只按单备"], ["一只就洗", "攒两只洗"], ["先接先做", "急单优先"], ["急单优先", "先接先送"], ["按单补货", "常备两份", "只修不买"]]
const COLORS := ["ffffff", "88ddff", "ffb17f", "bdd965", "dbb4ff"]
var team: Array = []


func restore(data: Array) -> void:
	team.clear()
	for i in NAMES.size():
		var seat := {"xp": 0, "left": 0.0, "paid": 0.0, "rule": 0, "station": ""}
		if i < data.size():
			seat.merge(data[i], true)
		seat.rule = clampi(int(seat.rule), 0, RULES[i].size() - 1)
		if i == 4 and not seat.has("dispatch"):
			seat["dispatch"] = true
		team.append(seat)


func left(role: int) -> float:
	return GameState.helper_left if role == 0 else float(team[role].left)


func cost(role: int, seconds: int) -> int:
	return maxi(1, ceili(GameState.helper_price_mul() * RATE[role] * seconds))


func hire(role: int, seconds: int) -> bool:
	if role < 0 or role >= team.size() or seconds != GameState.clamp_hire(seconds) or left(role) + seconds > GameState.HELPER_MAX:
		return false
	if role == 0:
		return GameState.hire(seconds)
	var price := cost(role, seconds)
	if not GameState.spend(price, "payroll"):
		return false
	team[role].left += seconds
	team[role].paid += price
	return true


func level(role: int) -> int:
	return 1 + mini(4, int(team[role].xp) / 10)


func speed(role: int) -> float:
	return (1.0 + 0.10 * (level(role) - 1)) * (1.12 if GameState.journey.projects.has("school") else 1.0)


func job(role: int) -> void:
	team[role].xp += 1
	GameState.ledger.add_count("jobs", NAMES[role])


func work(role: int, delta: float) -> bool:
	var remaining := left(role)
	if remaining <= 0:
		return false
	var seconds := minf(remaining, delta)
	if remaining - seconds < 0.0001:
		seconds = remaining
	var fee := 0.0
	if role == 0:
		fee = GameState.ledger.prepaid * seconds / remaining
		GameState.ledger.work(seconds, remaining)
		GameState.helper_left = maxf(0, remaining - seconds)
	else:
		fee = float(team[role].paid) * seconds / remaining
		team[role].paid -= fee
		team[role].left = maxf(0, remaining - seconds)
		GameState.ledger.today.wages += fee
	var costs: Dictionary = GameState.ledger.today.staff_cost
	costs[NAMES[role]] = float(costs.get(NAMES[role], 0.0)) + fee
	return left(role) <= 0


## 店长只改变当下的优先级，玩家指定的工位和班次不变。
func directing() -> bool:
	return left(4) > 0 and bool(team[4].get("dispatch", true))


func under_pressure(guests: Array) -> bool:
	if not directing():
		return false
	if guests.size() >= 3:
		return true
	return guests.any(func(g): return g.active and g.patience < g.patience_max * 0.35)


func reserve_cash() -> int:
	var required := GameState.rent_for()
	if GameState.is_tax_day():
		required += GameState.pending_tax()
	var street := GameState.district
	for i in street.sites.size():
		var site: Dictionary = street.sites[i]
		if site.owned:
			required += street.rental(i)
			if i != street.active:
				required += street.payroll(i)
	return required


func labels(role: int) -> Array:
	var stations: Array = [[] , [], [], [], []]
	stations[0] = ["CuttingBoard", "Grill", "Toaster", "FlourStation", "RiceCooker", "DrinkMachine", "IceCreamMachine"]
	stations[2] = ["Fryer", "Fryer2", "Wok", "Assemble", "GriddleCart", "SweetCart", "CoalCart", "PotCart"] + stations[0]
	var out := [""]
	if role == 3 or role == 1:
		for z in range(3):
			if GameState.day_index >= [13, 1, 31][z]:
				out.append(["DeliveryZone3", "DeliveryZone", "DeliveryZone2"][z])
	else:
		for station in stations[role]:
			if GameState.owns_station(station):
				out.append(station)
	return out


func target_name(role: int) -> String:
	var choice := String(team[role].station)
	if choice == "":
		return "全部工位"
	if choice.begins_with("DeliveryZone"):
		return {"DeliveryZone": "中间窗口", "DeliveryZone2": "右侧窗口", "DeliveryZone3": "左侧窗口"}[choice]
	return ShopCatalog.station_label(StringName(choice))


func rotate(role: int) -> void:
	var choices := labels(role)
	team[role].station = choices[(choices.find(team[role].station) + 1) % choices.size()]
