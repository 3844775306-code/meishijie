extends RefCounted
## 打烊后至下次打烊是一个记账周期。备货、设备、预付工资立即影响钱包。
## 当天真正消耗的原料和用掉的工时才计入当日成本。

var average: Dictionary = {}
var balance := 0
var prepaid := 0.0
var today: Dictionary = {}


func next_day(cash: int) -> void:
	balance = cash
	today = {"food": 0.0, "wages": 0.0, "stock": 0, "capital": 0, "payroll": 0,
		"repair": 0, "promotion": 0, "bonus": 0, "branches": 0, "sold": {}, "used": {}, "busy": {},
		"discarded": {}, "jobs": {}, "staff_cost": {}, "late": {}, "plates": 0}


func restore(data: Dictionary, cash: int) -> void:
	next_day(int(data.get("opening", cash)))
	average = data.get("average", {}).duplicate()
	prepaid = float(data.get("prepaid", 0.0))
	today.merge(data.get("today", {}).duplicate(true), true)


func pack() -> Dictionary:
	return {"opening": balance, "average": average.duplicate(), "prepaid": prepaid,
		"today": today.duplicate(true)}


func unit(id: StringName) -> float:
	var item := StationLibrary.find_item(id)
	return float(average.get(String(id), item.cost if item else 0))


func buy(id: StringName, old_count: int, count: int, paid: int) -> void:
	average[String(id)] = (unit(id) * old_count + paid) / maxf(old_count + count, 1.0)


func use(id: StringName, count := 1) -> void:
	today.food = maxf(0.0, float(today.food) + unit(id) * count)
	add_count("used", String(id), count)


func work(seconds: float, remaining: float) -> void:
	if remaining <= 0.0:
		return
	var part := prepaid * minf(seconds / remaining, 1.0)
	prepaid -= part
	today.wages += part


func add_count(key: String, label: String, n := 1) -> void:
	var d: Dictionary = today[key]
	d[label] = int(d.get(label, 0)) + n


func busy(label: String, seconds: float) -> void:
	today.busy[label] = float(today.busy.get(label, 0.0)) + seconds


func dish_cost(dish: ItemDef) -> float:
	var cost := 0.0
	var ings := StationLibrary.counts_of(dish)
	for id in ings:
		cost += unit(id) * int(ings[id])
	return cost


func sale(dishes: Array, paid: int) -> void:
	# 多菜让价按各菜当日价分摊，尾差归末道。不把小费算作菜价。
	var total := 0
	for dish in dishes:
		total += GameState.sell_price(dish)
	var left := paid
	for i in dishes.size():
		var dish: ItemDef = dishes[i]
		var amount := left if i == dishes.size() - 1 else roundi(
			float(GameState.sell_price(dish)) * paid / maxi(total, 1))
		amount = mini(amount, left)
		left -= amount
		var k := String(dish.id)
		var line: Dictionary = today.sold.get(k, {"units": 0, "price": 0, "cost": 0.0})
		line.units += 1
		line.price += amount
		line.cost += dish_cost(dish)
		today.sold[k] = line


## 打烊后厨房归空。已出库量扣掉整单成交用料，余量含焦糊、未售品、未结清的半单。
## 按原料核算，不再把同一份土豆在切板、炸锅和垃圾桶里算三遍。
func unsold_raw() -> Dictionary:
	var raw: Dictionary = today.used.duplicate()
	for key in today.sold:
		var dish := StationLibrary.find_item(StringName(key))
		var counts := StationLibrary.counts_of(dish)
		for id in counts:
			raw[String(id)] = int(raw.get(String(id), 0)) - int(counts[id]) * int(today.sold[key].units)
	var lost := {}
	for id in raw:
		if int(raw[id]) > 0:
			lost[String(id)] = int(raw[id])
	return lost


func summary(revenue: int, rent: int, tax: int, cash: int) -> Dictionary:
	var data := today.duplicate(true)
	data.unsold_raw = unsold_raw()
	data.food = roundi(data.food)
	data.wages = roundi(data.wages)
	data.cash = cash - balance
	data.profit = revenue + int(data.bonus) + int(data.branches) - rent - tax \
		- int(data.food) - int(data.wages) - int(data.repair) - int(data.promotion)
	return data
