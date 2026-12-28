extends RefCounted
## 经营选择属于这一摊，营业期间锁定。临时停售次日自动恢复。
const ROUTES := ["综合餐厅", "炸物专营", "汉堡快餐", "中式小炒", "饮品甜点"]
const EFFECTS := ["套餐加价 5%，适合搭配快菜与主食", "炸物点单权重 ×2，炸锅提速 15%，多 1.5 秒起锅",
	"汉堡和卷饼点单权重 ×2，烤台、煎台和组装台提速 15%", "中餐点单权重 ×2，炒锅与铁板、汤蒸炉提速 15%，装盘菜多卖 10%",
	"冷饮甜品点单权重 ×2，饮料机、甜筒机和糖水台提速 15%，客流增加 8%"]
const MEALS := ["学生套餐", "双人套餐", "午市快餐", "夜市拼盘", "家庭套餐"]
const SAMPLES := [["nuggets", "fries", "cola"], ["burger", "burger", "cola", "cola"],
	["chicken_rice_plated", "cola"], ["skewers", "fries", "cola"],
	["burger", "nuggets", "fried_rice_plated", "chicken_rice_plated"]]
const SERVICE := ["照常接待", "写字楼快单", "聚餐预约"]

var route := 0
var service := 0
var reserve_feast := false
var signature := ""
var paused: Array = []
var sets: Array = []
var xp: Dictionary = {}
var refined: Dictionary = {}
var last_choice := 0


func restore(d: Dictionary) -> void:
	route = clampi(int(d.get("route", 0)), 0, ROUTES.size() - 1)
	service = clampi(int(d.get("service", 0)), 0, 2)
	reserve_feast = bool(d.get("reserve_feast", false))
	last_choice = int(d.get("choice", 0))
	signature = String(d.get("signature", ""))
	paused = d.get("paused", []).duplicate()
	xp = d.get("xp", {}).duplicate()
	refined = d.get("refined", {}).duplicate()
	sets.clear()
	var rows: Array = d.get("sets", [])
	for i in MEALS.size():
		var raw: Dictionary = rows[i] if i < rows.size() else {}
		var ids: Array = raw.get("ids", SAMPLES[i]).duplicate()
		sets.append({"ids": ids.slice(0, 4), "mult": clampi(int(raw.get("mult", 90)), 80, 120),
			"on": bool(raw.get("on", false))})


func pack() -> Dictionary:
	return {"route": route, "service": service, "reserve_feast": reserve_feast, "choice": last_choice, "signature": signature,
		"paused": paused.duplicate(), "sets": sets.duplicate(true), "xp": xp.duplicate(), "refined": refined.duplicate()}


func turnover(day: int) -> void:
	reserve_feast = false
	paused.clear()
	signature = ""
	if day % 6 == 1:
		service = 0


func flip_pause(id: StringName) -> bool:
	if paused.has(String(id)):
		paused.erase(String(id))
		return true
	if paused.size() >= 2 or GameState.day_menu().size() <= paused.size() + 1 or not GameState.day_open(id):
		return false
	paused.append(String(id))
	if signature == String(id):
		signature = ""
	return true


func toggle_star(id: StringName) -> void:
	if not paused.has(String(id)) and GameState.can_cook(id):
		signature = "" if signature == String(id) else String(id)


func liked(dish: ItemDef, style: int) -> bool:
	match style:
		1: return String(dish.id) in GameState.life.FRIED
		2: return String(dish.id) in ["burger", "double_burger", "egg_burger", "wrap", "jianbing"]
		3: return dish.on_plate or String(dish.id) in ["wok_rice", "bao", "malatang", "noodles"]
		4: return String(dish.id) in GameState.life.COLD
	return false


func interest(dish: ItemDef) -> float:
	var factor := 2.0 if liked(dish, route) else 1.0
	if String(dish.id) == signature:
		factor *= 2.5
	if skill(dish.id) >= 100:
		factor *= 1.4
	return factor


func skill(id: StringName) -> int:
	return int(xp.get(String(id), 0))


func improved(id: StringName) -> bool:
	return skill(id) >= 50 and bool(refined.get(String(id), false))


func completed(output: ItemDef) -> void:
	var dish := StationLibrary.plated_of(output) if output.needs_plate else output
	if dish == null or dish.price <= 0:
		return
	var number := skill(dish.id) + 1
	xp[String(dish.id)] = number
	if number in [20, 50, 100]:
		var text := {20: "熟手，制作提速 12%", 50: "可研发改良版，去经营页开启", 100: "成为老招牌，吸引慕名客"}
		var note := "%s × %d · %s" % [dish.display_name, number, text[number]]
		GameState.life.news.append(note)
		EventBus.toast.emit(note)


func speed(station: String, output: ItemDef) -> float:
	var factor := 1.0
	if (route == 1 and station in ["Fryer", "Fryer2"]) or (route == 2 and station in ["Assemble", "Toaster", "Grill"]) \
			or (route == 3 and station in ["Wok", "GriddleCart", "PotCart"]) or (route == 4 and station in ["DrinkMachine", "IceCreamMachine", "SweetCart"]):
		factor = 1.15
	if output:
		var dish := StationLibrary.plated_of(output) if output.needs_plate else output
		if dish and skill(dish.id) >= 20:
			factor *= 1.12
			if improved(dish.id):
				factor /= 1.1
	return factor


## 比较时统一按单人依次加工，使用固定平均跑动耗时，不把排队和并行效率当成已实现收入。
func estimate(it: ItemDef) -> Dictionary:
	var cart := StationLibrary.is_snack(it.id)
	var moves := 0
	for n in StationLibrary.counts_of(it).values():
		moves += int(n)
	var cook := 0.0
	var risky := 0
	var steps := StationLibrary.operations(it)
	for op in steps:
		var machine: String = op.machine
		var recipe: Recipe = op.recipe
		cook += recipe.process_time / (GameState.station_speed(machine) * speed(machine, recipe.output_item))
		if recipe.burn_time > 0.0 and not (machine == "Fryer" and GameState.level_of(machine) == 3):
			risky += 1
	# 小吃在面板配齐，出摊后仍需送餐。厨房每添一次投料或转台都会多走一趟。
	var handling := 2.6 if cart else 1.8 + 1.65 * moves + 1.1 * maxi(0, steps.size() - 1)
	if it.id == &"ice_cream" or (it.id == &"cola" and GameState.level_of("DrinkMachine") == 3):
		handling = 2.1
	if it.id == &"fries" and GameState.level_of("CuttingBoard") == 3:
		handling -= 1.4
	if it.on_plate:
		var sink := GameState.level_of("Sink")
		handling += 0.6
		if sink < 3:
			handling += (2.2 + 1.4 / GameState.station_speed("Sink")) / (3 if sink == 2 else 1)
	var seconds := maxf(0.1, cook + handling + 0.5 * risky)
	var margin := GameState.sell_price(it) - GameState.ledger.dish_cost(it)
	return {"time": seconds, "rate": 60 * margin / seconds, "margin": margin, "risk": risky,
		"processing": cook, "handling": handling}


func dishes(i: int) -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for id in sets[i].ids:
		var item := StationLibrary.find_item(StringName(id))
		if item:
			out.append(item)
	return out


func available(i: int) -> bool:
	var items := dishes(i)
	if items.size() < 2 or items.size() != sets[i].ids.size():
		return false
	for dish in items:
		if not GameState.can_cook(dish.id) or paused.has(String(dish.id)):
			return false
	return true


func price_factor(i: int) -> float:
	return int(sets[i].mult) * 0.01 * (1.05 if route == 0 else 1.0)


func bundle_price(i: int) -> int:
	var amount := 0
	for it in dishes(i):
		amount += GameState.sell_price(it)
	return roundi(amount * price_factor(i))


func choose_meal(ticket: Dictionary, menu: Array[ItemDef], force := false) -> Array[ItemDef]:
	var none: Array[ItemDef] = []
	var kind := int(ticket.get("kind", 0))
	if ticket.is_empty() or ticket.has("reserved") or kind in [1, 3, 5, 8] or service == 1:
		return none
	var chance := 0.24
	if service == 2 or kind == 6 or GameState.life.active_plan.get("event", 0) == 6:
		chance = 0.68
	if not force and randf() >= chance:
		return none
	var options: Array[int] = []
	for i in sets.size():
		if not sets[i].on or not available(i):
			continue
		if kind == 2 and bundle_price(i) > 45:
			continue
		if kind == 6 and sets[i].ids.size() < 3:
			continue
		if dishes(i).all(func(it): return menu.has(it)):
			options.append(i)
	if options.is_empty():
		return none
	var index: int = options.pick_random()
	ticket["meal"] = MEALS[index]
	ticket["paid"] = float(ticket.get("paid", 1.0)) * price_factor(index)
	return dishes(index)


func terms(ticket: Dictionary) -> void:
	if ticket.is_empty() or ticket.has("reserved") or ticket.get("kind", 0) != 0:
		return
	if service == 1:
		ticket.kind = 1
		ticket.label = "写字楼"
		ticket.scale = 0.75
	elif service == 2:
		ticket.kind = 6
		ticket.label = "聚餐"
		ticket.scale = 1.1


func flow() -> float:
	if reserve_feast and GameState.journey.feast(GameState.day_index):
		return 0.55
	return [1.0, 1.22, 0.80][service] * (1.08 if route == 4 else 1.0)
