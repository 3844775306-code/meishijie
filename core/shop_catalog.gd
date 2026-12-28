class_name ShopCatalog
extends RefCounted
## 商店价目表：哪些工位卖多少钱、每级升级多少钱、每道菜的配方卖多少钱。
## 只放数据，不管存档（存档在 GameState），也不碰界面（界面在 ui/shop.gd）。

## 开局就有的东西：一袋土豆、一块切板、一口炸锅、一个垃圾桶，够第一天做薯条。
## 其余全部要花钱买——工位不随天数白送，天数只管"这道菜的配方什么时候开卖"。
const STARTER_STATIONS := ["PotatoBox", "CuttingBoard", "Fryer", "Trash"]
const STARTER_RECIPES := ["fries"]

## 工位售价（¥）。0 = 不能买（开局自带 / 随天数开的取餐口）
## 第 44 轮整体下调：前期一道菜"从零买齐"要控制在一天收入（约 ¥200）上下一点，
## 否则客人到点就点、玩家买不起也做不出，只能眼睁睁跑单。
const STATION_PRICE := {
	&"GriddleCart": 74, &"CoalCart": 64, &"PotCart": 85, &"SweetCart": 68,
	&"PotatoBox": 30, &"ChickenBox": 32, &"BunBox": 30, &"PattyBox": 32,
	&"LettuceBox": 20, &"OnionBox": 25, &"SteakBox": 38, &"RiceBox": 25,
	&"TomatoBox": 25, &"EggBox": 28, &"CupBox": 28,
	&"CuttingBoard": 45, &"Toaster": 62, &"Grill": 70, &"Fryer": 78,
	&"Fryer2": 120, &"Assemble": 62, &"DrinkMachine": 80, &"IceCreamMachine": 88,
	&"FlourStation": 62, &"Wok": 95, &"RiceCooker": 90,
	&"Tray": 55, &"PlateRack": 60, &"Sink": 60,
	&"Trash": 0,
}

## 商店卡片上的中文名（和场上工位牌一致）
const STATION_NAME := {
	&"GriddleCart": "街口铁板", &"CoalCart": "炭烤架", &"PotCart": "汤蒸炉", &"SweetCart": "糖水台",
	&"PotatoBox": "土豆箱", &"ChickenBox": "鸡块箱", &"BunBox": "面包篮", &"PattyBox": "肉饼箱",
	&"LettuceBox": "生菜筐", &"OnionBox": "洋葱筐", &"SteakBox": "鸡排箱", &"RiceBox": "米袋",
	&"TomatoBox": "番茄筐", &"EggBox": "鸡蛋筐", &"CupBox": "纸杯架",
	&"CuttingBoard": "切板", &"Toaster": "烤台", &"Grill": "煎台", &"Fryer": "炸锅",
	&"Fryer2": "炸锅 2 号", &"Assemble": "组装台", &"DrinkMachine": "饮料机",
	&"IceCreamMachine": "甜筒机", &"FlourStation": "裹粉台", &"Wok": "炒锅",
	&"RiceCooker": "电饭煲", &"Tray": "托盘",
	&"PlateRack": "盘子架", &"Sink": "水槽", &"Trash": "垃圾桶",
}

## 一句人话：这玩意是干什么的（商店卡片上第二行）
const STATION_DESC := {
	&"GriddleCart": "饼、炒饭、烤冷面", &"CoalCart": "三串同时翻面",
	&"PotCart": "麻辣烫、拉面、小笼包", &"SweetCart": "奶茶、糖葫芦",
	&"PotatoBox": "取土豆", &"ChickenBox": "取生鸡块", &"BunBox": "取面包胚",
	&"PattyBox": "取生肉饼", &"LettuceBox": "取生菜", &"OnionBox": "取生洋葱",
	&"SteakBox": "取生鸡排", &"RiceBox": "取大米", &"TomatoBox": "取番茄",
	&"EggBox": "取鸡蛋", &"CupBox": "取空纸杯",
	&"CuttingBoard": "切：土豆 → 薯条坯", &"Toaster": "烤：面包胚 → 面包",
	&"Grill": "煎：生肉饼 → 肉饼", &"Fryer": "炸：薯条 / 鸡块 / 洋葱圈 / 鸡排",
	&"Fryer2": "第二口炸锅，两锅一起开火", &"Assemble": "组装汉堡、拼鸡排饭",
	&"DrinkMachine": "打可乐", &"IceCreamMachine": "打甜筒",
	&"FlourStation": "裹粉：生鸡排 → 裹粉鸡排", &"Wok": "炒：三样中式小炒",
	&"RiceCooker": "煮饭：大米 → 米饭", &"Tray": "放手上的东西，一次一件（能搬着走）",
	&"Sink": "洗脏盘子", &"Trash": "扔掉手里的废料",
}

## 位置：买回来就摆在这一格（格心像素坐标）。环台外周 + 中间岛台，和 main.tscn 里现有的摆位一致。
const STATION_CELL := {
	&"EggBox": Vector2(32, 800), &"TomatoBox": Vector2(96, 800), &"RiceBox": Vector2(160, 800),
	&"SteakBox": Vector2(224, 800), &"PotatoBox": Vector2(288, 800), &"OnionBox": Vector2(352, 800),
	&"ChickenBox": Vector2(416, 800), &"Trash": Vector2(480, 800), &"BunBox": Vector2(544, 800),
	&"FlourStation": Vector2(608, 800), &"PattyBox": Vector2(672, 800), &"LettuceBox": Vector2(800, 800),
	&"PlateRack": Vector2(864, 800), &"Sink": Vector2(928, 800), &"CupBox": Vector2(992, 800),
	&"Wok": Vector2(480, 544), &"CuttingBoard": Vector2(544, 544), &"Toaster": Vector2(608, 544),
	&"RiceCooker": Vector2(800, 544), &"Tray": Vector2(672, 544),
	&"Fryer": Vector2(32, 416), &"IceCreamMachine": Vector2(32, 544), &"Fryer2": Vector2(32, 608),
	&"Grill": Vector2(1248, 416), &"DrinkMachine": Vector2(1248, 544), &"Assemble": Vector2(1248, 608),
}

## 每道菜的配方要多少钱。薯条是开局送的。
## 天数只决定"什么时候开卖"（GameState.UNLOCK_DAY），买不买由玩家决定。
## 第 44 轮整体下调，越靠前期降得越多（前六道降四成上下），后期只降三成多，
## 让"这道菜值不值得上"仍然是玩家自己的选择，而不是被价格一刀切挡在门外。
const RECIPE_PRICE := {
	&"jianbing": 65,
	&"wrap": 78,
	&"skewers": 82,
	&"malatang": 98,
	&"noodles": 102,
	&"bao": 126,
	&"milk_tea": 110,
	&"wok_rice": 138,
	&"haw": 136,
	&"grilled_noodles": 172,
	&"fries": 0, &"nuggets": 35, &"burger": 72, &"cola": 45, &"onion_ring": 50,
	&"ice_cream": 55, &"chicken_steak": 95, &"tomato_egg_plated": 105,
	&"fried_rice_plated": 115, &"kungpao_plated": 125, &"chicken_rice_plated": 165,
	&"onion_egg_plated": 140, &"tomato_chicken_plated": 150, &"potato_shred_plated": 125,
	&"egg_burger": 175, &"double_burger": 200, &"nugget_rice_plated": 210,
	&"chicken_fried_rice_plated": 235,
}

## 升级：最高 3 级，每级这台东西快 12%（洗盘更快、加工更快）
const MAX_LEVEL := 3
const LEVEL_BOOST := 0.12
## 只有这些模式反复运转的工位谈得上升级；料箱、垃圾桶、出餐口是固定设施
const PERKS := {
	"Wok": ["加厚锅底，出锅宽限多 2 秒", "小火保温，出锅宽限共多 4 秒"],
	"Grill": ["定时翻面，起锅多 2 秒", "离火保温，起锅共多 4 秒"],
	"Toaster": ["低温保脆，取餐多 2 秒", "降温保脆，取餐共多 4 秒"],
	"Fryer": ["双篮并行，能炸两种菜", "自动控温，不再焦糊"],
	"Fryer2": ["双篮并行，能炸两种菜", "自动控温，不再焦糊"],
	"CuttingBoard": ["可排队连切两份", "按订单自动取土豆切条"],
	"DrinkMachine": ["双出口同时打两杯", "按订单自动取杯打可乐"],
	"RiceCooker": ["一锅最多三份，按份扣米", "保温，等饭的客人慢 25% 着急"],
	"Sink": ["一次洗三只，自动归架", "自动收集脏盘并洗净归架"],
	"Tray": ["全部托盘可放两件", "保温，等菜的客人慢 25% 着急"],
}
const FIXED_STATIONS := ["Trash", "PlateRack",
	"PotatoBox", "ChickenBox", "BunBox", "PattyBox", "LettuceBox", "OnionBox",
	"SteakBox", "RiceBox", "TomatoBox", "EggBox", "CupBox"]


static func station_price(name: StringName) -> int:
	return int(STATION_PRICE.get(name, 0))


static func station_desc(name: StringName) -> String:
	return String(STATION_DESC.get(name, ""))


static func station_label(name: StringName) -> String:
	return String(STATION_NAME.get(name, String(name)))


static func station_cell(name: StringName) -> Vector2:
	return STATION_CELL.get(name, Vector2.ZERO)


static func upgradable(name: StringName) -> bool:
	return station_price(name) > 0 and not FIXED_STATIONS.has(name)


## 双工位和自动化按实际产能收费，单纯加速的设备便宜一些。
static func upgrade_price(name: StringName, level: int) -> int:
	if not upgradable(name) or level >= MAX_LEVEL:
		return 0
	var base := float(station_price(name))
	var k := 0.5 if level < 2 else 0.8
	if PERKS.has(String(name)):
		k = 0.8 if level < 2 else 1.4
	if level >= 2 and String(name) in ["CuttingBoard", "DrinkMachine", "Sink", "Fryer", "Fryer2"]:
		k = 2.6
	return int(round(base * k))


static func recipe_price(id: StringName) -> int:
	return int(RECIPE_PRICE.get(id, 0))


## main.tscn 里 Stations 下所有能买的工位名（取餐口不在里面：它随天数开）
static func station_names() -> Array[StringName]:
	var out: Array[StringName] = []
	for k in STATION_PRICE:
		out.append(k)
	return out


## 商店里工位分三组摆：料箱 / 机器 / 传送与设施 —— 顺序固定，别每次重排
const STATION_GROUPS := [
	["料箱", ["PotatoBox", "ChickenBox", "BunBox", "PattyBox", "LettuceBox", "OnionBox",
		"SteakBox", "RiceBox", "TomatoBox", "EggBox", "CupBox"]],
	["机器", ["CuttingBoard", "Toaster", "Grill", "Fryer", "Fryer2", "Assemble",
		"DrinkMachine", "IceCreamMachine", "FlourStation", "Wok", "RiceCooker"]],
	["街口小吃摊 · 按 K 或点小吃摊打开，不占厨房格子", ["GriddleCart", "CoalCart", "PotCart", "SweetCart"]],
	["托盘与设施", ["Tray", "PlateRack", "Sink", "Trash"]],
]

## 料箱 → 箱子贴图名（assets/textures/st_box_<x>.png）。洋葱没有专属箱图，借生菜箱调紫
const BOX_TEX := {
	&"PotatoBox": "potato",
	&"ChickenBox": "chicken",
	&"BunBox": "bun",
	&"PattyBox": "patty",
	&"LettuceBox": "lettuce",
	&"OnionBox": "lettuce",
	&"SteakBox": "steak",
	&"RiceBox": "rice",
	&"TomatoBox": "tomato",
	&"EggBox": "egg",
	&"CupBox": "cup",
}


static func box_tex_name(box: String) -> String:
	return String(BOX_TEX.get(StringName(box), ""))


## 商店卡片上每台工位自己的那张图（`assets/textures/st_*.png`）。
## 第 51 轮之前只有料箱有图，切板 / 烤台 / 炸锅这些卡一直是白底三行字；
## 现在一格里放什么、配哪只箱子，扫一眼就分得出来。
const STATION_TEX := {
	&"PotatoBox": "st_box_potato", &"ChickenBox": "st_box_chicken", &"BunBox": "st_box_bun",
	&"PattyBox": "st_box_patty", &"LettuceBox": "st_box_lettuce", &"OnionBox": "st_onion",
	&"SteakBox": "st_box_steak", &"RiceBox": "st_box_rice", &"TomatoBox": "st_box_tomato",
	&"EggBox": "st_box_egg", &"CupBox": "st_box_cup",
	&"CuttingBoard": "st_board", &"Toaster": "st_toaster", &"Grill": "st_grill",
	&"Fryer": "st_fryer", &"Fryer2": "st_fryer", &"Assemble": "st_assemble",
	&"DrinkMachine": "st_drink", &"IceCreamMachine": "st_icecream",
	&"FlourStation": "st_flour", &"Wok": "st_wok", &"RiceCooker": "st_ricecooker",
	&"Tray": "st_tray", &"PlateRack": "st_rack", &"Sink": "st_sink", &"Trash": "st_trash",
}


static func station_tex_name(name: String) -> String:
	return String(STATION_TEX.get(StringName(name), ""))


## 配方卡片上的工序短句
const RECIPE_NOTE := {
	&"jianbing": "摊·摊糊·打蛋·刷酱·折叠",
	&"wrap": "摊·选两样配菜·煎饼·卷起",
	&"skewers": "摊·穿串·三串翻面·撒料",
	&"malatang": "摊·选三样·煮汤·调味",
	&"noodles": "摊·拉面·下锅·加辣",
	&"bao": "摊·包馅·蒸一笼·分三份",
	&"milk_tea": "摊·选糖·选冰·加料·封杯",
	&"wok_rice": "摊·选料·翻炒·出锅",
	&"haw": "摊·串水果·熬糖·裹糖",
	&"grilled_noodles": "摊·煎制·打蛋·翻面·切段",
	&"fries": "土豆 → 切 → 炸",
	&"nuggets": "生鸡块直接下炸锅",
	&"burger": "面包烤 + 肉饼煎 + 生菜组装",
	&"cola": "空纸杯 → 饮料机",
	&"onion_ring": "生洋葱圈 → 炸锅",
	&"ice_cream": "蛋筒 → 甜筒机",
	&"chicken_steak": "生鸡排 → 裹粉 → 炸",
	&"tomato_egg_plated": "番茄 + 蛋 → 炒 → 装盘",
	&"fried_rice_plated": "煮饭 + 蛋 → 炒 → 装盘",
	&"kungpao_plated": "鸡块 + 洋葱 → 炒 → 装盘",
	&"chicken_rice_plated": "米饭 + 炸鸡排 → 装盘",
	&"onion_egg_plated": "洋葱 + 蛋 → 炒 → 装盘",
	&"tomato_chicken_plated": "番茄 + 鸡块 → 炒 → 装盘",
	&"potato_shred_plated": "先下洋葱，再下土豆丝 → 炒 → 装盘",
	&"egg_burger": "面包烤 + 肉饼煎 + 煎蛋 → 组装",
	&"double_burger": "面包烤 + 两块肉饼 → 组装",
	&"nugget_rice_plated": "米饭 + 炸鸡块 → 装盘",
	&"chicken_fried_rice_plated": "米饭 + 鸡块 → 炒 → 装盘",
}


static func recipe_note(id: StringName) -> String:
	return String(RECIPE_NOTE.get(id, ""))
