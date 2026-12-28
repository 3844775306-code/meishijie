extends RefCounted
## 摊车用工序驱动，和厨房共用食材、售价、图鉴、熟练度及订单。
const RAW := {"batter": ["面糊", 3], "fixings": ["什锦配菜", 4], "dough": ["面团", 3],
	"soup": ["鲜汤", 3], "tea": ["奶茶基底", 4], "fruit": ["鲜果", 4], "sugar": ["冰糖", 2]}
## 步骤第二项为秒数时要加热。可选的第三项是分别操作的份数。第二项为选项时，按第三项挑指定种数。
const FOOD := {
	"jianbing": {"name": "煎饼果子", "cart": "GriddleCart", "price": 27, "raw": ["batter","egg"],
		"steps": [["摊匀面糊",0.55],["打蛋",0.65],["刷酱",["甜面酱","香辣酱"],1],["折叠装袋",0.5]]},
	"wrap": {"name": "手抓饼", "cart": "GriddleCart", "price": 29, "raw": ["batter","fixings"],
		"steps": [["煎饼皮",1.25],["加两样",["鸡蛋","火腿","生菜"],2],["卷起装袋",0.5]]},
	"skewers": {"name": "烧烤串", "cart": "CoalCart", "price": 35, "raw": ["chicken_raw","onion_raw"],
		"steps": [["穿三串",0.6],["翻面",1.35,3],["撒料",["孜然","辣椒","原味"],1]]},
	"malatang": {"name": "麻辣烫", "cart": "PotCart", "price": 39, "raw": ["fixings","fixings","soup"],
		"steps": [["拣三样",["藕片","鱼丸","青菜","豆腐","宽粉"],3],["滚汤煮熟",2.3],["浇汁",["麻酱","红油","清汤"],1]]},
	"noodles": {"name": "兰州拉面", "cart": "PotCart", "price": 36, "raw": ["dough","soup"],
		"steps": [["拉出面条",0.5],["下锅煮面",1.75],["辣度",["不辣","微辣","加辣"],1],["浇汤",0.4]]},
	"bao": {"name": "小笼包", "cart": "PotCart", "price": 35, "raw": ["dough","fixings"],
		"steps": [["包馅收口",0.7],["上笼蒸制",3.2],["揭盖分装",0.4]]},
	"milk_tea": {"name": "奶茶", "cart": "SweetCart", "price": 26, "raw": ["tea","cola_cup"],
		"steps": [["糖度",["无糖","半糖","全糖"],1],["冰量",["去冰","少冰","正常冰"],1],["加料",["珍珠","椰果","红豆"],1],["摇匀封杯",0.8]]},
	"wok_rice": {"name": "铁板炒饭", "cart": "GriddleCart", "price": 36, "raw": ["rice_raw","egg","fixings"],
		"steps": [["备料",["火腿","虾仁","玉米","青豆"],2],["翻炒",1.5,1],["装盒",0.55]]},
	"haw": {"name": "冰糖葫芦", "cart": "SweetCart", "price": 31, "raw": ["fruit","sugar"],
		"steps": [["串水果",["山楂","草莓","葡萄"],1],["熬至琥珀色，裹糖",1.7,1],["晾凉",0.9]]},
	"grilled_noodles": {"name": "烤冷面", "cart": "GriddleCart", "price": 37, "raw": ["dough","egg","onion_raw"],
		"steps": [["煎面皮",0.7],["打蛋",0.55],["翻面",1.1,1],["切段装盒",0.5]]},
}


static func register(library) -> void:
	for id in RAW:
		var raw := ItemDef.new()
		raw.id = StringName(id)
		raw.display_name = RAW[id][0]
		raw.cost = RAW[id][1]
		raw.icon = preload("res://core/snack_art.gd").icon(id)
		library.items[raw.id] = raw
	for id in FOOD:
		var row: Dictionary = FOOD[id]
		var it := ItemDef.new()
		it.id = StringName(id)
		it.display_name = row.name
		it.price = row.price
		it.patience_bonus = 10 if row.steps.size() >= 4 else 6
		it.icon = preload("res://core/snack_art.gd").icon(id)
		library.items[it.id] = it
		var recipe := Recipe.new()
		recipe.output_item = it
		for raw in row.raw:
			recipe.inputs.append(StringName(raw))
		recipe.process_time = 0.0
		for part in row.steps:
			recipe.process_time += float(part[1]) + 0.35 if not part[1] is Array else 0.6 * int(part[2])
		library.recipes.append(recipe)


static func instructions(id: StringName) -> Array[String]:
	var out: Array[String] = []
	var dish: Dictionary = FOOD.get(String(id), {})
	if dish.is_empty():
		return out
	out.append("按 K 或点小吃摊，选「%s」" % ShopCatalog.station_label(StringName(dish.cart)))
	for part in dish.steps:
		if part[1] is Array:
			out.append("%s，按客人要求选 %d 样" % [part[0], part[2]])
		elif part.size() == 3:
			out.append("指针进入绿区时%s，分别点 %d 次" % [part[0], part[2]])
		else:
			out.append("%s，等 %.1f 秒" % [part[0], part[1]])
	out.append("空手取餐，送至对应的出餐口")
	return out
