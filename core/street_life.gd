extends RefCounted
## 一个存档一份日历。预报、库存行情与开门时使用的日期一致。
const WEATHER := ["晴", "多云", "暴雨", "高温", "寒潮"]
const SKY_HINT := ["平常客流", "散步客多一些", "散客减少，骑手增多", "冷饮、甜筒畅销", "热饭热汤更受欢迎"]
const EVENTS := ["平常日", "学校放学", "演唱会散场", "原料短缺", "探店直播", "设备检修", "街头美食节"]
const EVENT_HINT := ["照常营业", "剩 80 秒时学生涌入，持续 25 秒", "最后 40 秒集中到店", "指定原料整箱贵五成",
	"博主到访，招待好后明天客流增加", "剩 75 秒一台空机停转 18 秒，可提前修好", "家庭团客增加，套餐更受欢迎"]
const NAMES := ["普通客", "上班族", "学生", "老街坊", "美食博主", "外卖骑手", "家庭客", "品鉴客", "熟客"]
const PEOPLE := [
	{"name": "小满", "tag": "炸物", "fav": "fries", "first": 6, "again": 13, "gift": "学生团购",
		"hi": "放学啦，来份热乎的炸物吧！", "back": "同学们都说你家薯条香，明天带他们来。"},
	{"name": "周伯", "tag": "家常", "fav": "tomato_egg_plated", "first": 19, "again": 31, "gift": "邻里家宴",
		"hi": "老巷口那份家常味，还做吗？", "back": "还是这个味道，明天我带老街坊来。"},
	{"name": "阿晴", "tag": "饮品", "fav": "cola", "first": 9, "again": 22, "gift": "写字楼预订",
		"hi": "刚下班，想喝点清凉的。", "back": "办公室的下午茶，明天就订你家的。"}
]
const COLD := ["ice_cream", "cola", "milk_tea", "haw"]
const FRIED := ["fries", "nuggets", "onion_ring", "chicken_steak"]
const GRAB := ["burger", "egg_burger", "double_burger", "jianbing", "wrap", "skewers", "grilled_noodles", "bao"]
const STAPLE := ["rice_raw", "egg", "chicken_raw", "onion_raw", "potato"]

var calendar_seed := 0
var visits: Dictionary = {}
var appointments: Dictionary = {}
var publicity_day := 0
var serial := 0
var reservation := ""
var rider_sent := false
var breakdown := ""
var outage_left := 0.0
var checked := false
var played_day := 0
var news: Array = []
var active_plan: Dictionary = {}
var phase := ""
var event_timer := 0.0


func reset() -> void:
	restore({"seed": randi_range(1, 999999)})


## 提前三天公布热卖菜。只从按天开放的菜选，购买可选小吃不会让已公布的预报跳号。
func popular(day: int, sky: int, event: int) -> String:
	var pool := []
	var themed := []
	for id in GameState.UNLOCK_DAY:
		if int(GameState.UNLOCK_DAY[id]) > day or StationLibrary.is_snack(id):
			continue
		pool.append(String(id))
		var item := StationLibrary.find_item(id)
		if (sky == 3 and String(id) in COLD) or (sky == 4 and item and item.on_plate) \
				or (event == 1 and (String(id) in FRIED or String(id) == "cola")):
			themed.append(String(id))
	if not themed.is_empty():
		pool = themed
	return pool[(calendar_seed + day * 11) % pool.size()] if pool else ""


func day_plan(day: int) -> Dictionary:
	var sky := 0
	var event := 0
	if day >= 4:
		sky = (day + calendar_seed + day / 5) % WEATHER.size()
	if day >= 5:
		event = (day + calendar_seed + day / 7) % EVENTS.size()
	# 首次登场和章节约定固定，玩家提前查看也不会刷走。
	if day == 6:
		event = 1
	elif day in [20, 33]:
		event = 4
	elif day in [37, 42, 48]:
		event = 6
	elif day in [7, 11, 13, 19]:
		event = 0
	if GameState.district.festival == day or GameState.journey.feast(day):
		event = 6
	var scarcity := STAPLE[(day + calendar_seed) % STAPLE.size()] as String
	if day < 19:
		scarcity = "potato" if day < 8 else "chicken_raw"
	var text: String = EVENT_HINT[event]
	if event == 3:
		var raw := StationLibrary.find_item(StringName(scarcity))
		if raw:
			text = raw.display_name + "进价上涨 50%"
	var person := scheduled(day)
	var msg := String(WEATHER[sky]) + " · " + String(SKY_HINT[sky])
	if event != 0:
		msg += "　" + String(EVENTS[event]) + " · " + text
	if GameState.journey.feast(day):
		msg += "　街坊宴 · 先迎三位熟客，余 85 秒拼桌、45 秒压轴，服务 70 分可授匾"
	elif person >= 0:
		msg += "　" + String(PEOPLE[person].name) + "来访"
	var party := int(appointments.get(str(day), -1))
	if day == 13 and visits.has("0") and party < 0:
		party = 0
	if party >= 0:
		msg += "　预约 " + String(PEOPLE[party].gift)
	if publicity_day == day:
		msg += "　探店推荐，客流 +25%"
	var trending := popular(day, sky, event)
	var star := StationLibrary.find_item(StringName(trending))
	if day >= 4 and star:
		msg += "　热门 " + star.display_name
	return {"sky": sky, "event": event, "hot": trending, "scarce": scarcity if event == 3 else "",
		"note": msg, "person": person, "party": party}


func scheduled(day: int) -> int:
	if day == 30:
		return 0
	for i in PEOPLE.size():
		if day in [PEOPLE[i].first, PEOPLE[i].again]:
			return i
	if day > 22 and day % 4 == 0:
		return (day / 4 + calendar_seed) % PEOPLE.size()
	return -1


func begin(day: int) -> void:
	if played_day == day:
		return
	played_day = day
	active_plan = day_plan(day)
	serial = 0
	news.clear()
	reservation = ""
	rider_sent = false
	breakdown = ""
	outage_left = 0.0
	checked = false
	phase = ""
	event_timer = 0
	if day >= 9 and not GameState.journey.feast(day):
		var options: Array = []
		for dish in GameState.active_menu():
			if GameState.can_cook(dish.id):
				options.append(String(dish.id))
		if not options.is_empty():
			reservation = options[(day + calendar_seed) % options.size()]
	for key in appointments.keys():
		if int(key) < day:
			appointments.erase(key)


func pack() -> Dictionary:
	return {"seed": calendar_seed, "visits": visits.duplicate(), "parties": appointments.duplicate(),
		"publicity": publicity_day, "serial": serial, "reservation": reservation, "rider": rider_sent,
		"machine": breakdown, "outage": outage_left, "checked": checked, "day": played_day, "news": news.duplicate()}


func restore(d: Dictionary) -> void:
	calendar_seed = int(d.get("seed", 26))
	visits = d.get("visits", {}).duplicate()
	appointments = d.get("parties", {}).duplicate()
	publicity_day = int(d.get("publicity", 0))
	serial = int(d.get("serial", 0))
	reservation = String(d.get("reservation", ""))
	rider_sent = bool(d.get("rider", false))
	breakdown = String(d.get("machine", ""))
	outage_left = float(d.get("outage", 0))
	checked = bool(d.get("checked", false))
	played_day = int(d.get("day", 0))
	news = d.get("news", []).duplicate()
	active_plan = day_plan(played_day) if played_day > 0 else {}
	phase = ""
	event_timer = 0


func demand(dish: ItemDef) -> float:
	var sky := int(active_plan.get("sky", 0))
	var hot := 1.6 if String(dish.id) == String(active_plan.get("hot", "")) else 1.0
	if sky == 3 and COLD.has(String(dish.id)):
		return hot * 2.7
	if sky == 4 and (dish.on_plate or String(dish.id) in ["bao", "noodles", "malatang"]):
		return hot * 2.1
	return hot


func school(left: float) -> bool:
	return int(active_plan.get("event", 0)) == 1 and left <= 80.0 and left > 55.0


func flow(left: float) -> float:
	var sky := int(active_plan.get("sky", 0))
	var event := int(active_plan.get("event", 0))
	var rate := 0.82 if sky == 2 else (1.08 if sky == 1 else 1.0)
	if publicity_day == played_day:
		rate *= 1.25
	if school(left) or (event == 2 and left <= 40):
		rate *= 1.65
	if event == 6:
		rate *= 1.12
	return rate


func tick(main: Node, left: float, delta: float) -> void:
	if outage_left > 0:
		outage_left = maxf(outage_left - delta, 0.0)
		if outage_left <= 0:
			repair(false)
	if int(active_plan.get("event", 0)) == 5 and not checked and left <= 75:
		checked = true
		for machine in main.get_node("Stations").get_children():
			if machine is Station and machine.visible and machine.mode == Station.Mode.PROCESS \
					and machine.state == 0 and machine.collected.is_empty():
				breakdown = String(machine.name)
				outage_left = 18.0
				EventBus.toast.emit(machine.label_text + "停机 18 秒，靠近可花 ¥12 修理")
				break
	event_timer -= delta
	if event_timer <= 0:
		event_timer = 0.3
		phase = "早市" if left > 80 else ("正市" if left > 40 else "晚市")
		if school(left):
			phase = "学生潮"
		elif left <= 40 and int(active_plan.get("event", 0)) == 2:
			phase = "散场高峰"


func repair(paid: bool) -> void:
	if breakdown.is_empty():
		return
	if paid and not GameState.spend(12, "repair"):
		EventBus.toast.emit("维修需要 ¥12，也可以等它恢复")
		return
	var title := ShopCatalog.station_label(StringName(breakdown))
	breakdown = ""
	outage_left = 0.0
	EventBus.toast.emit(title + "恢复营业")


func headline(left: float) -> String:
	if active_plan.is_empty():
		return ""
	var parts := [phase, WEATHER[int(active_plan.sky)]]
	if GameState.journey.feast(played_day):
		parts = [GameState.journey.headline(played_day, left)]
	elif active_plan.event != 0:
		parts.append(EVENTS[int(active_plan.event)])
	if not breakdown.is_empty():
		parts.append("%s停机 %ds" % [ShopCatalog.station_label(breakdown), ceili(outage_left)])
	elif not rider_sent and not reservation.is_empty() and left <= 85:
		var dish := StationLibrary.find_item(StringName(reservation))
		if dish:
			parts.append("外卖 %s · %s" % [dish.display_name, "%d 秒后取" % ceili(left - 65) if left > 65 else "骑手快到了"])
	return " · ".join(parts)


func profile(left: float) -> Dictionary:
	serial += 1
	var table := GameState.journey.reservation(played_day, left, serial)
	if table:
		return table
	var k := 0
	var person := -1
	var party := int(active_plan.get("party", -1))
	if GameState.journey.feast(played_day) and serial <= 3:
		person = serial - 1
	elif not reservation.is_empty() and not rider_sent and left <= 65:
		k = 5
		rider_sent = true
	elif serial == 1 and int(active_plan.get("person", -1)) >= 0:
		person = int(active_plan.person)
	elif serial <= 3 and party >= 0:
		k = [2, 6, 1][party]
	elif active_plan.get("event", 0) == 4 and serial == 2:
		k = 4
	elif school(left):
		k = 2
	elif played_day >= 4:
		var picks := [0, 0, 1, 2, 3]
		if played_day >= 9:
			picks.append_array([6, 5])
		if played_day >= 13:
			picks.append_array([7, 4])
		if active_plan.get("sky", 0) == 2:
			picks.append_array([5, 5, 5])
		if active_plan.get("event", 0) == 6:
			picks.append_array([6, 6, 6])
		k = int(picks.pick_random())
	if person >= 0:
		k = 8
	var desc: String = NAMES[k]
	var ticket := {"id": played_day * 1000 + serial, "kind": k, "person": person, "label": desc,
		"scale": [1.0, 0.69, 0.96, 1.36, 1.0, 0.82, 1.08, 0.92, 1.15][k],
		"paid": 1.0, "claim": 0, "hands": [], "skin": randi_range(0, 2)}
	# 老招牌每五位带来一位点名客，给熟客、提前预约和博主让位。
	if serial % 5 == 0 and person < 0 and not (k == 5 and rider_sent and not reservation.is_empty()) and not school(left):
		var names: Array = []
		for dish in GameState.active_menu():
			if GameState.plan.skill(dish.id) >= 100 and GameState.can_cook(dish.id):
				names.append(String(dish.id))
		if names:
			ticket.kind = 0
			ticket.scale = 1.1
			ticket.label = "慕名客"
			ticket["reserved"] = names[(played_day + serial / 5) % names.size()]
			return ticket
	if k == 5 and rider_sent and not reservation.is_empty():
		ticket["reserved"] = reservation
		reservation = ""
	if person >= 0:
		ticket.skin = person
		ticket.label = PEOPLE[person].name
		ticket.paid = 1.0 + 0.04 * mini(5, int(visits.get(str(person), 0)))
		var text := String(PEOPLE[person].hi) if not visits.has(str(person)) else "还是老样子，老板！"
		if person == 0 and played_day == 13 and visits.has("0"):
			text = "带同学来了！还是一起吃薯条。"
		elif person == 0 and played_day == 30:
			text = "今天考完试，想吃开学那天的味道。"
		elif GameState.journey.feast(played_day):
			text = ["我从学生吃成老街坊啦！", "这条巷子又热闹起来了。", "今天不赶时间，和大家一起吃。"][person]
		EventBus.toast.emit("%s说「%s」" % [ticket.label, text])
	elif serial <= 3 and party >= 0:
		ticket["party"] = party
		ticket.label = PEOPLE[party].gift
	return ticket


func reward(ticket: Dictionary, served: bool, waited: float, paid: int) -> int:
	var kind := int(ticket.get("kind", 0))
	if ticket.has("course"):
		GameState.journey.finish_course(int(ticket.course), played_day, served)
	if not served:
		if kind == 7:
			GameState.add_rating(-0.04)
		return 0
	match kind:
		1:
			return maxi(4, roundi(paid * 0.25)) if waited <= 14 else 0
		4:
			publicity_day = played_day + 1
			_notify("博主发布好评，明天客流增加 25%")
		5:
			return 6 if waited <= 20 else 0
		7:
			if waited <= 18 and not ticket.get("mistake", false):
				GameState.add_rating(0.08)
				return 10
		8:
			var i := int(ticket.person)
			GameState.journey.served(i, played_day)
			var n := int(visits.get(str(i), 0)) + 1
			visits[str(i)] = n
			if not GameState.journey.feast(played_day) and (n == 2 or n % 3 == 0):
				appointments[str(played_day + 1)] = i
				_notify("%s说「%s」" % [PEOPLE[i].name, PEOPLE[i].back])
			else:
				_notify("%s第 %d 次来吃，记住了你的手艺" % [PEOPLE[i].name, n])
			return 3 * mini(n, 5)
	return 0


func _notify(text: String) -> void:
	if not news.has(text):
		news.append(text)
		EventBus.toast.emit(text)
