extends RefCounted
## 章节目标与日常挑战分开。每枚纪念章只发一次奖金，错过的可以在后续营业补齐。
const GOALS := [
	["路边小摊", "累计接待 10 单", 10, 40, "第一盏灯"],
	["租下隔壁", "同一天卖出 3 种菜", 3, 65, "三味招牌"],
	["午市高峰", "累计 8 笔快手小费", 8, 80, "快手勺"],
	["夜市", "累计卖出 5 份装盘菜", 5, 100, "一桌热菜"],
	["一条街", "分店卖 12 份，或单店 12 天满 5 单且 80 分", 12, 125, "街角新店"],
	["老巷深处", "接待 3 位不同熟客", 3, 160, "街坊合照"],
	["美食节", "美食节单日接待 5 单", 5, 200, "灯市金牌"],
	["老字号", "街坊宴三人、拼桌、压轴和 70 分", 6, 300, "老字号匾额"],
]
var awarded: Dictionary = {}
var high: Array = []
var fast := 0
var plated := 0
var favorites: Dictionary = {}
var final_card: Dictionary = {}
var banquet: Array = []
var banquet_day := 0
var last_day := 0
var good_shifts := 0
var projects: Dictionary = {}
var courses: Dictionary = {}
const INVESTMENTS := {
	"prep": [19, 680, "备餐间", "亲营加工和洗盘提速 8%"],
	"lounge": [22, 4800, "候餐茶座", "亲营顾客基础耐心增加 5 秒"],
	"school": [25, 980, "带徒班", "亲营员工移动与小吃代做提速 12%"],
	"care": [31, 1280, "维修队", "代班设备每日磨损减半，向上取整"],
	"express": [32, 9600, "快送专席", "亲营每笔快单的小费再加 ¥6"],
	"pantry": [37, 1680, "街坊菜园", "所有店整箱采购和补货便宜 12%"],
	"workshop": [38, 15600, "精工厨房", "亲营满级工位加工和洗盘再快 15%"],
}
const DINNER := ["拼桌", "压轴"]
const AT := [85, 45]
const TARGET := 70


func restore(data: Dictionary) -> void:
	awarded = data.get("awarded", {}).duplicate()
	high = data.get("high", []).duplicate()
	while high.size() < GOALS.size():
		high.append(0)
	fast = int(data.get("fast", 0))
	plated = int(data.get("plated", 0))
	favorites = data.get("favorites", {}).duplicate()
	final_card = data.get("final", {}).duplicate(true)
	banquet = data.get("banquet", []).duplicate()
	banquet_day = int(data.get("banquet_day", 0))
	last_day = int(data.get("day", 0))
	good_shifts = int(data.get("good_shifts", 0))
	courses = data.get("courses", {}).duplicate(true)
	projects = data.get("projects", {}).duplicate()
	if awarded.has("7"):
		high[7] = GOALS[7][2]


func pack() -> Dictionary:
	return {"awarded": awarded.duplicate(), "high": high.duplicate(), "fast": fast, "plated": plated,
		"favorites": favorites.duplicate(), "final": final_card.duplicate(true), "banquet": banquet.duplicate(),
		"banquet_day": banquet_day, "day": last_day, "good_shifts": good_shifts,
		"projects": projects.duplicate(), "courses": courses.duplicate(true)}


func feast(day: int) -> bool:
	return day >= 48 and day % 6 == 0


func invest(id: String) -> bool:
	if not INVESTMENTS.has(id) or projects.has(id) or GameState.stage == &"day":
		return false
	var info: Array = INVESTMENTS[id]
	if GameState.day_index < info[0] or not GameState.spend(int(info[1])):
		return false
	projects[id] = GameState.day_index
	return true


func _arrange(day: int) -> void:
	if day == banquet_day:
		return
	banquet_day = day
	banquet.clear()
	courses.clear()


## 只从已学会并上架的菜里挑选。暂停一道菜或更换招牌时，价目表会重列宴席菜单。
func feast_menu() -> Array:
	var choices: Array = GameState.active_menu().filter(func(it): return GameState.can_cook(it.id))
	var group := []
	var finish := []
	for id in ["burger", "nuggets", "ice_cream"]:
		if choices.has(StationLibrary.find_item(StringName(id))):
			group.append(id)
	for it in choices:
		if group.size() == 3:
			break
		if not group.has(String(it.id)):
			group.append(String(it.id))
	var star := StationLibrary.find_item(StringName(GameState.plan.signature))
	if star and choices.has(star):
		finish.append(String(star.id))
	if not star or not star.on_plate or not choices.has(star):
		for it in choices:
			if it.on_plate:
				finish.append(String(it.id))
				break
	for id in ["fried_rice_plated", "chicken_steak", "fries", "cola"]:
		if finish.size() == 2:
			break
		if not finish.has(id) and choices.has(StationLibrary.find_item(StringName(id))):
			finish.append(id)
	for it in choices:
		if finish.size() == 2:
			break
		if not finish.has(String(it.id)):
			finish.append(String(it.id))
	return [group, finish]


func eligible(menu: Array) -> bool:
	return menu[0].size() == 3 and menu[1].size() == 2 and menu[1].any(func(id): return StationLibrary.find_item(StringName(id)).on_plate)


func preview() -> String:
	var menu := feast_menu()
	var rows: Array[String] = ["先招待小满、周伯和阿晴"]
	for i in DINNER.size():
		var labels: Array[String] = []
		for id in menu[i]:
			labels.append(StationLibrary.find_item(StringName(id)).display_name)
		rows.append("余 %d 秒%s · %s" % [AT[i], DINNER[i], "、".join(labels)])
	rows.append("全席交齐且服务 ≥70 分可授匾" if eligible(menu) else "授匾还需上架至少三道会做的菜，其中一道要装盘")
	rows.append(gold_rule())
	return "\n".join(rows)


func served(person: int, day: int) -> void:
	if not feast(day):
		return
	_arrange(day)
	if not banquet.has(person):
		banquet.append(person)
		EventBus.toast.emit("街坊宴　%s 已入席　%d/3" % [GameState.life.PEOPLE[person].name, banquet.size()])


## 留一位给下一桌预约。入场标记与顾客小票一起存盘，续玩不会再来一桌。
func next_course(day: int, left: float, soon := 0.0) -> int:
	if not feast(day):
		return -1
	for i in AT.size():
		if left <= float(AT[i]) + soon and (banquet_day != day or not courses.has(str(i))):
			return i
	return -1


func reservation(day: int, left: float, serial: int) -> Dictionary:
	if serial <= 3:
		return {}
	var i := next_course(day, left)
	if i < 0:
		return {}
	_arrange(day)
	if not courses.has("menu"):
		courses["menu"] = feast_menu()
	var ids: Array = courses.menu[i]
	if ids.is_empty():
		courses[str(i)] = "missed"
		return {}
	courses[str(i)] = "waiting"
	var label := "街坊宴 · " + String(DINNER[i])
	EventBus.toast.emit(label + "入席了，整桌交齐才算完成")
	return {"id": day * 1000 + serial, "kind": 6 if i == 0 else 7, "person": -1,
		"label": label, "meal": label, "course": i, "dishes": ids.duplicate(), "claim": 0,
		"scale": 1.25, "paid": 1.12 if i == 0 else 1.25, "hands": [], "skin": i}


func finish_course(i: int, day: int, success: bool) -> void:
	if day != banquet_day or courses.get(str(i)) != "waiting":
		return
	courses[str(i)] = "done" if success else "missed"
	EventBus.toast.emit("街坊宴 · " + String(DINNER[i]) + ("上齐了" if success else "未完成"))


func headline(day: int, left: float) -> String:
	var text := "熟客 %d/3" % (banquet.size() if day == banquet_day else 0)
	for i in AT.size():
		var state: String = courses.get(str(i), "") if day == banquet_day else ""
		if state.is_empty():
			return text + " · %s %d秒后" % [DINNER[i], maxi(0, ceili(left - AT[i]))]
		text += " · " + String(DINNER[i]) + str({"done":"✓", "missed":"×", "waiting":"待上"}[state])
	return text


func _record(day: int, done: int, quality: int) -> void:
	for id in GameState.ledger.today.sold:
		var units := int(GameState.ledger.today.sold[id].units)
		favorites[id] = int(favorites.get(id, 0)) + units
		var dish := StationLibrary.find_item(StringName(id))
		if dish and dish.on_plate:
			plated += units
	fast += GameState.fast_served
	var festival := int(GameState.life.active_plan.get("event", 0)) == 6
	if quality >= 80 and done >= 5 and GameState.district.count() == 1:
		good_shifts += 1
	var banquet_points := 0
	if day == banquet_day:
		banquet_points = banquet.size()
		for i in AT.size():
			banquet_points += int(courses.get(str(i)) == "done")
		if banquet_points == 5 and eligible(courses.menu) and quality >= TARGET:
			banquet_points += 1
	var scores := [GameState.orders_total + done, GameState.ledger.today.sold.size(), fast, plated,
		maxi(GameState.district.street_orders, good_shifts), GameState.life.visits.size(), done if festival else 0, banquet_points]
	for i in GOALS.size():
		if day >= i * 6 + 1:
			high[i] = maxi(int(high[i]), int(scores[i]))


func progress_text(i: int) -> String:
	var goal: Array = GOALS[i]
	var detail := "已获得「%s」" % goal[4] if awarded.has(str(i)) else "%d/%d · 奖 ¥%d" % [mini(high[i], goal[2]), goal[2], goal[3]]
	return "第 %d 章 · %s　%s　%s" % [i + 1, goal[0], goal[1], detail]


func gold_rule() -> String:
	return "金匾还需八枚章、零送错、90 分和亲手参与送餐 %d 单" % GameState.district.FULL_SUPPORT_ORDERS


func _card(day: int, done: int, quality: int, personal := 0) -> Dictionary:
	var best := ""
	for key in favorites:
		if best.is_empty() or favorites[key] > favorites[best]:
			best = key
	var item := StationLibrary.find_item(StringName(best))
	var crew := GameState.crew
	var members: Array[String] = []
	for i in crew.team.size():
		if crew.team[i].xp > 0 or crew.left(i) > 0:
			members.append("%s Lv%d · %d 次" % [crew.NAMES[i], crew.level(i), int(crew.team[i].xp)])
	var group: bool = day == banquet_day and courses.get("0") == "done"
	var finale: bool = day == banquet_day and courses.get("1") == "done"
	var reunion := day == banquet_day and banquet.size() == 3
	var complete := reunion and group and finale
	var name := "老友团聚" if reunion else "街坊宴纪念"
	var hint := "补齐三位熟客、拼桌和压轴菜"
	if complete:
		name = "满堂彩"
		hint = "服务达到 70 分可授匾"
		if not eligible(courses.menu):
			hint = "三道不同的拼桌菜，压轴两道含装盘菜"
		elif quality >= TARGET:
			name = "老字号授匾"
			hint = gold_rule()
			if quality >= 90 and awarded.size() == GOALS.size() and GameState.orders_wrong == 0 \
					and personal >= GameState.district.FULL_SUPPORT_ORDERS:
				name = "全街金匾"
				hint = "街坊一起为老店挂上了金匾"
	return {"day": day, "staff": "　".join(members) if members else "独立掌勺", "name": name,
		"group": group, "finale": finale, "quality": quality, "hint": hint, "personal": personal,
		"favorite": item.display_name if item else "尚未出餐", "quantity": int(favorites.get(best, 0)),
		"orders": GameState.orders_total + done + GameState.district.street_orders,
		"sales": GameState.total_revenue + GameState.day_revenue + GameState.district.street_sales,
		"stores": GameState.district.count(), "rating": GameState.rating, "medals": awarded.size(),
		"friends": banquet.size() if day == banquet_day else 0}


func card_text(card: Dictionary) -> String:
	if card.is_empty():
		return ""
	var detail := ""
	if card.has("quality"):
		detail = "\n拼桌%s · 压轴%s · 服务 %d 分　%s" % [
			"完成" if card.group else "未齐", "完成" if card.finale else "未齐", card.quality, card.hint]
		if card.has("personal"):
			detail += "\n玩家参与交付并结清 %d 单" % int(card.personal)
	return "%s · 第 %d 天　%d 位老朋友入席%s\n全街 %d 家店，接待 %d 单，营业额 ¥%d，口碑 %.2f 星\n人气菜 %s ×%d　获得 %d/8 枚纪念章\n同行伙伴　%s\n明天继续营业。每六天再办街坊宴，可以补齐纪念章。" % [
		card.name, card.day, card.friends, detail, card.stores, card.orders, card.sales,
		card.rating, card.favorite, card.quantity, card.medals, card.get("staff", "未记录")]


func close(stats: Dictionary) -> void:
	var day := GameState.day_index
	if last_day == day:
		return
	last_day = day
	var quality := int(stats.get("service", {}).get("quality", 0))
	_record(day, int(stats.done), quality)
	for i in GOALS.size():
		var goal: Array = GOALS[i]
		if awarded.has(str(i)) or high[i] < goal[2]:
			continue
		awarded[str(i)] = day
		GameState.bonus(int(goal[3]))
		stats.news.append("第 %d 章达成，收下「%s」和奖金 ¥%d" % [i + 1, goal[4], goal[3]])
	stats["chapter"] = progress_text(clampi((day - 1) / 6, 0, 7))
	if feast(day):
		final_card = _card(day, int(stats.done), quality, int(stats.get("service", {}).get("personal", 0)))
		stats["feast"] = final_card.duplicate(true)
