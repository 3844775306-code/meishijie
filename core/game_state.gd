extends Node
## 全局状态：金币、手上物品、当日统计、跨天进度与存档序列化。
## 只管数据与信号，不含任何玩法判断，也不碰 UI。

signal money_changed(total: int)
signal hand_changed(item: ItemDef)
## 买了工位 / 升了级 / 买了配方，商店和其它面板重新画一遍
signal shop_changed

var journey := preload("res://core/journey.gd").new()
var district := preload("res://core/district.gd").new()
var crew := preload("res://core/workforce.gd").new()
var plan := preload("res://core/menu_plan.gd").new()
var life := preload("res://core/street_life.gd").new()
var ledger := preload("res://core/ledger.gd").new()
var money: int = 0
var hand: ItemDef = null
## 手上这盘菜是不是已经往出餐口记过一只脏盘了。
## 送错口把菜退回手上时置 true——不然同一盘菜送两回就凭空多一只脏盘，盘子越玩越多。
var hand_dirty_marked := false

var day_revenue: int = 0
var orders_done: int = 0
var orders_lost: int = 0
var wait_total: float = 0.0

# ---------------------------------------------------------------- 奖励（第 57 轮）
## 连续"没跑单、没送错"的成交单数。跑一单或送错一次就归零
var combo: int = 0
## 今天到手的小费总额（快速服务 + 连击赏）。已经算进 day_revenue，单独记一份只为结算页报得出
var day_tips: int = 0
## 今天有几单是"客人刚到 9 秒内就上齐"的
var fast_served: int = 0
## 到店多久以内上齐算"快速服务"（秒）
const TIP_FAST_WINDOW := 9.0
## 快速服务小费 = 这一单实付的两成
const TIP_FAST_RATE := 0.20
## 小费最少给这么多，免得便宜菜单上"快速服务"一点感觉都没有
const TIP_MIN := 2
## 连击每满这么多单，街坊给一笔赏钱
const COMBO_STEP := 5
## 每档加 5 元，15 连起保持顶档。跨天累计的连击数不封顶。
const COMBO_REWARD := 10
const COMBO_CAP := 20
## 每满一档顺手加一点口碑：不出错本身就是口碑
const RATING_COMBO := 0.03

## 跨天保留
var day_index: int = 1
## 这个档是怎么开的："solo" 单机 / "net" 联机（存档列表里显示，房主开房时写进去）
var current_mode := "solo"
## 这一章的"客单行情"：出餐进账乘这个数（第 6/8 章的老主顾给得多，美食节薄利）。
## 由 day_cycle/main.gd 每天开门时按章节写进来，order_manager 结算时读它。
var chapter_pay: float = 1.0

## 每天开门就欠的租金：第 1 天 ¥15，之后每天多 ¥8（街面越做越大，房东越要得多）
const RENT_BASE := 15
const RENT_STEP := 8
## 八章后签长租，继续营业仍能靠经营维持，不会因天数而必然关店。
const RENT_LAST_RISE := 48
## 每 7 天结一次税：这一周营业额的 6%
const TAX_RATE := 0.06
const WEEK_DAYS := 7
## 开局启动资金：够买一份新配方或一台小机器，不至于第一天就被租金卡死
const START_MONEY := 40
## 营业中开商店的加价（打烊后按原价）
const PRICE_LIVE := 1.2
## 本周累计营业额（含今天；交完税清零）
var week_revenue: int = 0
## 这局倒没倒闭（租金或税交不上）
var failed := false
var fail_reason := ""
## 商店加价倍率：营业中开张买贵两成，打烊后是原价
var price_markup := 1.0

var up_fryer: int = 0        # 额外炸锅，0/1
var up_speed: int = 0        # 移速等级，0..2
var up_patience: int = 0     # 耐心等级，0..2
var best_revenue: int = 0
## 累计统计（主菜单的「经营记录」用）
var total_revenue: int = 0
var days_played: int = 0
var orders_total: int = 0
## 今天卖什么（ItemDef.id）。空 = 全卖
var menu_ids: Array[StringName] = []
## 原料库存：ItemDef.id -> 份数。用完就得打烊后花钱进
var stock: Dictionary = {}
## 看过新手指南没有（只弹一次）
var seen_tutorial := false
## 这一局进过打烊商店没有（新手任务最后一步认它；不写存档）
var visited_shop := false
## 一次性教学（场上的教练条 / 结算里的那一块）看过哪些，键是提示 id。
## 只记"说过没说过"，跟天数无关——同一局里第二次遇到就不再啰嗦
var tips_seen: Array[String] = []
## 雇工还剩多少秒（只干取料送料）。按秒计费，到点走人；打烊不算钟
var helper_left := 0.0
## 雇工一分钟多少钱（每秒 ¥1）
const HELPER_RATE := 1.0
## 买一段雇工：30 秒起、30 秒一档、最长 300 秒（默认一口气买一天）
const HELPER_MIN := 30
const HELPER_MAX := 300
const HELPER_STEP := 30
const HELPER_DEFAULT := 120


## 雇工现在在不在岗
func helper_on() -> bool:
	return helper_left > 0.0


# ---------------------------------------------------------------- 断点续玩：上次停在哪一帧
## day = 营业中（含还没开张）/ result = 打烊结算卡 / shop = 商店 / pricing = 今日价目表
var stage: StringName = &"day"
var preparing := false  # 单人生涯，价目表选择先布置，开门才开始计时。
## 打烊那天的统计（恢复结算卡、商店要用）
var day_stats: Dictionary = {}
## 商店停在哪一页
var shop_tab := 0
## 营业中的现场快照（玩家位置、手上、每个工位、排队的人、剩余秒数）
var snap: Dictionary = {}

## 买过哪些工位（节点名 -> true）。没买的从场上撤掉，走道空着
var owned_stations: Dictionary = {}
## 每台工位的等级（节点名 -> 1..3）。只有会反复运转的机器能升级
var station_levels: Dictionary = {}
## 买过哪些菜的配方（成品 ItemDef.id -> true）。没买的做不了，需求仍然存在
var owned_recipes: Dictionary = {}
## 这一局厨房用哪套格局（KitchenPlan 的 key）。**一章一种、由章节算出来**，
## 商店里不再让玩家自己换；这里存的是"今天铺的是哪套"，读档后 main 会按章节重算
var kitchen_plan: StringName = &"straight"
## 钉住格局：只在截图 / 回归测试里用（`--plan=twin`），平时是空的
var plan_pin: StringName = &""
## 玩家自己挪过的台子：节点名 -> 格坐标（col,row）。比格局给的默认位优先，跟存档走
var station_cells: Dictionary = {}
## 上面那批自定位是"哪套格局"下摆出来的。换章换了格局，旧位置一律作废——
## 否则搬过的台子会按上一套的坐标落到新厨房的走道上，或者和侧柜机器叠成一堆
var cells_plan: StringName = &""

## 开局白送的量：够头几天跑，之后靠进货。开局给厚一点，别让新手第一天就断料
const START_STOCK := 12
## 开局的干净盘子数。出餐要占用一只，脏盘子洗回来才能再用
const START_PLATES := 8
var plates_clean := START_PLATES

## 由易到难：菜品在第几天上架。没写的 = 第一天就有。
## 第 1 天只有薯条（一条 3 步的线、一只炸锅），第 4 天加鸡块（同一口锅换配方），
## 第 6 天才上汉堡（两段加工 + 三步组装；拿着就走，不碰盘子），
## 第 9 天饮料机、第 11 天洋葱圈、第 14 天甜筒机，厨房一格一格填满。
## 第 16 天上炸鸡排：它多一步"裹粉"，而且生鸡排箱和裹粉台都在店里最远那一头，
## 从此一份菜要走两趟，动线第一次变成要算的东西。
## 第 19 天开中式正餐这条线：先是最简单的番茄炒蛋（两样料下锅一炒），
## 第 21 天蛋炒饭（得先煮饭，多一段工序），第 26 天宫保鸡丁，第 31 天鸡排饭（饭 + 炸鸡排拼一盘）。
## 正餐必须装盘才能端走 —— 盘子架 / 水槽也是这一天起才上场。
## 主线 18 道菜按天产生需求，街口的 10 道小吃可选购。实际派单还要看停售、预约和经营偏好。
const UNLOCK_DAY := {
	&"jianbing": 12,
	&"wrap": 15,
	&"skewers": 18,
	&"malatang": 22,
	&"noodles": 25,
	&"bao": 28,
	&"milk_tea": 33,
	&"wok_rice": 35,
	&"haw": 38,
	&"grilled_noodles": 43,
	&"fries": 1,
	&"nuggets": 4,
	# 第 57 轮：汉堡要烤面包 + 煎肉饼 + 生菜组装、六台设备，第 6 天就让新手上手太硬；
	# 洋葱圈只要一箱洋葱 + 已经有的炸锅，先上它，汉堡挪到原来洋葱圈的位置
	&"onion_ring": 6,
	&"cola": 9,
	&"burger": 11,
	&"ice_cream": 14,
	&"chicken_steak": 16,
	&"tomato_egg_plated": 19,
	&"fried_rice_plated": 21,
	&"onion_egg_plated": 24,
	&"kungpao_plated": 26,
	&"tomato_chicken_plated": 29,
	&"chicken_rice_plated": 31,
	&"potato_shred_plated": 34,
	&"egg_burger": 36,
	&"double_burger": 39,
	&"nugget_rice_plated": 41,
	&"chicken_fried_rice_plated": 44,
}
## 每个成品要哪些工位 —— 台子不再随天数白送，全靠买；
## 这张表用来判断"配方齐了、台子也齐了没有"，用于开门前提示
const STATIONS_OF := {
	&"jianbing": ["GriddleCart"],
	&"wrap": ["GriddleCart"],
	&"skewers": ["CoalCart"],
	&"malatang": ["PotCart"],
	&"noodles": ["PotCart"],
	&"bao": ["PotCart"],
	&"milk_tea": ["SweetCart"],
	&"wok_rice": ["GriddleCart"],
	&"haw": ["SweetCart"],
	&"grilled_noodles": ["GriddleCart"],
	&"fries": ["PotatoBox", "CuttingBoard", "Fryer"],
	&"nuggets": ["ChickenBox", "Fryer"],
	&"burger": ["BunBox", "PattyBox", "LettuceBox", "Toaster", "Grill", "Assemble"],
	&"cola": ["CupBox", "DrinkMachine"],
	&"onion_ring": ["OnionBox", "Fryer"],
	&"ice_cream": ["IceCreamMachine"],
	&"chicken_steak": ["SteakBox", "FlourStation", "Fryer"],
	&"tomato_egg_plated": ["Wok", "TomatoBox", "EggBox", "PlateRack", "Sink"],
	&"fried_rice_plated": ["RiceCooker", "RiceBox", "EggBox", "Wok", "PlateRack", "Sink"],
	&"kungpao_plated": ["Wok", "ChickenBox", "OnionBox", "PlateRack", "Sink"],
	&"chicken_rice_plated": ["Assemble", "RiceCooker", "RiceBox", "Fryer", "SteakBox", "FlourStation", "PlateRack", "Sink"],
	&"onion_egg_plated": ["Wok", "OnionBox", "EggBox", "PlateRack", "Sink"],
	&"tomato_chicken_plated": ["Wok", "TomatoBox", "ChickenBox", "PlateRack", "Sink"],
	&"potato_shred_plated": ["Wok", "PotatoBox", "CuttingBoard", "OnionBox", "PlateRack", "Sink"],
	&"egg_burger": ["BunBox", "PattyBox", "Toaster", "Grill", "EggBox", "Assemble"],
	&"double_burger": ["BunBox", "PattyBox", "Toaster", "Grill", "Assemble"],
	&"nugget_rice_plated": ["Assemble", "RiceCooker", "RiceBox", "ChickenBox", "Fryer", "PlateRack", "Sink"],
	&"chicken_fried_rice_plated": ["Wok", "RiceCooker", "RiceBox", "ChickenBox", "PlateRack", "Sink"],
}


# ---------------------------------------------------------------- 特殊日子：那一天多一个通关目标
## 常年一个玩法总归会腻：一周里挑几天，除了照常营业还多一个"今天得做到什么"。
## 达成了给赏钱、开张时就写在横幅上；没达成只掉一点口碑——
## 一天的手感不该被一次失手直接判死，掉 0.05★ 是"街坊记住了"，不是"店没了"。
## 阈值按第 44 轮的经济口径写：一天二十来单、营业额两百上下，所以 12 份 / ¥380 是要跑起来的量。
## 只走生涯模式（别的模式按天算的口径不一样，硬套会变成白送钱）。
const SPECIAL_DAYS := {
	7: {"title": "街坊口碑日", "goal": "lost", "target": 0.0, "reward": 60,
		"hint": "今天一个客人都不能被气走"},
	13: {"title": "团建包场", "goal": "done", "target": 12.0, "reward": 80,
		"hint": "今天要完成 12 单"},
	20: {"title": "美食评分日", "goal": "rating", "target": 3.6, "reward": 100,
		"hint": "打烊时口碑不能低于 3.6★"},
	28: {"title": "爆单日", "goal": "revenue", "target": 380.0, "reward": 120,
		"hint": "今天营业额要冲到 ¥380"},
	36: {"title": "零差错日", "goal": "wrong", "target": 0.0, "reward": 140,
		"hint": "今天不能送错一次口"},
}
## 这几个目标是"越少越好"（跑单、送错），其余都是"越多越好"
const SPECIAL_LESS := ["lost", "wrong"]


## 今天有没有特殊日子（没有就返回空字典）
func special_today() -> Dictionary:
	if not RunMode.is_career():
		return {}
	return SPECIAL_DAYS.get(day_index, {})


## HUD 横幅那一行：今天的目标 + 现在的进度。空串 = 今天没特殊日
func special_line() -> String:
	var s := special_today()
	if s.is_empty():
		return ""
	var goal := String(s["goal"])
	var target := float(s["target"])
	var body := String(s["hint"])
	match goal:
		"done":
			body = "%s · 已完成 %d/%d 单" % [String(s["hint"]), orders_done, int(target)]
		"lost":
			body = "%s · 已被气走 %d 单" % [String(s["hint"]), orders_lost]
		"wrong":
			body = "%s · 已送错 %d 次" % [String(s["hint"]), orders_wrong]
		"revenue":
			body = "%s · 现在 ¥%d" % [String(s["hint"]), day_revenue]
		"rating":
			body = "%s · 现在 %.2f★" % [String(s["hint"]), rating]
	return "「%s」%s" % [String(s["title"]), body]


## 打烊时结这一天的特殊目标：达成给赏钱，没达成扣一点口碑
func settle_special(done: int, lost: int, wrong: int, revenue: int) -> Dictionary:
	var s := special_today()
	if s.is_empty():
		return {}
	var goal := String(s["goal"])
	var target := float(s["target"])
	var got := 0.0
	match goal:
		"done": got = float(done)
		"lost": got = float(lost)
		"wrong": got = float(wrong)
		"revenue": got = float(revenue)
		"rating": got = rating
	var ok: bool = got <= target if SPECIAL_LESS.has(goal) else got >= target
	var reward := int(s["reward"]) if ok else 0
	if reward > 0:
		bonus(reward)
	else:
		add_rating(-0.05)
	return {
		"title": String(s["title"]),
		"ok": ok,
		"reward": reward,
		"hint": String(s["hint"]),
	}


func _ready() -> void:
	reset_run()
	sync_menu()


## 这道菜现在算不算"有"：天数到了配方开卖 + 配方买了（台子另看 can_cook）
func is_unlocked(id: StringName) -> bool:
	if day_index < int(UNLOCK_DAY.get(id, 1)):
		return false
	return owned_recipes.has(id)


## 中间材料可以自由加工。装盘菜购买的是上桌版本的配方。
func knows_output(item: ItemDef) -> bool:
	if item == null:
		return false
	if item.needs_plate:
		var dish := StationLibrary.plated_of(item)
		return dish != null and owns_recipe(dish.id)
	return item.price <= 0 or owns_recipe(item.id)


## 缺了前置的炸物配方也不能完成盖饭。
const REQUIRES_RECIPE := {&"chicken_rice_plated": &"chicken_steak", &"nugget_rice_plated": &"nuggets"}
func can_cook(id: StringName) -> bool:
	if not is_unlocked(id):
		return false
	if REQUIRES_RECIPE.has(id) and not can_cook(REQUIRES_RECIPE[id]):
		return false
	for name in STATIONS_OF.get(id, []):
		if not owns_station(String(name)):
			return false
	return true


## 配方在商店里开卖了没有（天数到了、还没买）
func recipe_on_sale(id: StringName) -> bool:
	return day_index >= int(UNLOCK_DAY.get(id, 1)) and not owned_recipes.has(id)


## 今天能卖的成品（按价格升序）
func unlocked_sellable() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for it in StationLibrary.sellable():
		if is_unlocked(it.id):
			out.append(it)
	return out


## 商店：买贵两成时的实际价（打烊后 markup = 1.0，就是这个价）
func shop_price(base: int) -> int:
	if price_markup <= 1.0001:
		return base
	return int(ceilf(float(base) * price_markup))


# ---------------------------------------------------------------- 每天的市场（原料涨跌 + 自己定价）

## 一箱原料的价每天在基准的 0.80–1.25 之间浮动
const VOL_MIN := 0.80
const VOL_MAX := 1.25
## 菜价能自己调的范围与步长（±20%，5% 一档）
const PRICE_MIN := 0.80
const PRICE_MAX := 1.20
const PRICE_STEP := 0.05
## 整本菜单涨过一成后，街坊对价格更敏感。
const FLOW_SLOPE := 1.2

## 当天每种原料的倍率（不存盘：按天数能重算出同一个数）
var market_vol: Dictionary = {}
## 玩家给每道菜定的价（倍率），默认 1.0 = 基准价
var day_price: Dictionary = {}


## 摇一遍这一天的原料价。用「天数 + 货名」算，所以同一天重进游戏、
## 读档、联机两个人的机器上，看到的都是同一个价（真随机就得存盘，读档还会跳价）。
func roll_market() -> void:
	market_vol.clear()
	var scarce := String(life.day_plan(day_index).scarce)
	for it in ingredients():
		market_vol[it.id] = lerpf(VOL_MIN, VOL_MAX, _day_hash(day_index, it.id))
		if String(it.id) == scarce:
			market_vol[it.id] *= 1.5


func _day_hash(day: int, id: StringName) -> float:
	var mixed: int = absi(int(String(id).hash()) * 2654435761 + day * 7919)
	return float(mixed % 10007) / 10007.0


func vol_of(id: StringName) -> float:
	return float(market_vol.get(id, 1.0))


## 这一箱今天多少钱（不含"营业中商店贵两成"那层）
func crate_price_today(id: StringName) -> int:
	var it := StationLibrary.find_item(id)
	if it == null:
		return 0
	var discount := 0.88 if journey.projects.has("pantry") else 1.0
	return maxi(roundi(it.crate_price() * vol_of(id) * discount), 1)


func price_mul(id: StringName) -> float:
	return float(day_price.get(id, 1.0))


## 玩家在「今日价目表」上调价：自动落到 5% 的档上，越界就夹回来
func set_price(id: StringName, m: float) -> void:
	day_price[id] = clampf(snappedf(m, PRICE_STEP), PRICE_MIN, PRICE_MAX)


## 这道菜今天卖多少钱（不含章节给的加减成）
func sell_price(item: ItemDef) -> int:
	if item == null:
		return 0
	var specialty := 1.10 if plan.route == 3 and item.on_plate else 1.0
	return maxi(roundi(item.price * price_mul(item.id) * specialty * (1.15 if plan.improved(item.id) else 1.0)), 1)


## 超过一成的加价，对日常小食的点单影响更明显。
func price_weight(id: StringName) -> float:
	var delta := price_mul(id) - 1.0
	return clampf(1.0 - delta * 2.0 - maxf(0, delta - 0.1) * 1.5, 0.45, 1.4)


## 提价过高还会挤压交付时间。
func patience_mul(id: StringName) -> float:
	var delta := price_mul(id) - 1.0
	return clampf(1.0 - delta * 0.8 - maxf(0, delta - 0.10), 0.74, 1.16)


## 这家店给人的整体印象：按菜价加权——贵的菜更能代表"你这家店贵不贵"
func avg_price_mul() -> float:
	var wsum := 0.0
	var msum := 0.0
	for it in active_menu():
		var w := float(item_weight(it))
		wsum += w
		msum += w * price_mul(it.id)
	if wsum <= 0.0:
		return 1.0
	return msum / wsum


func item_weight(it: ItemDef) -> int:
	return maxi(it.price, 1)


## 今天大概来多少人（相对基准）：全场涨价，街上愿意进店的人就少
func flow_mul() -> float:
	var delta := avg_price_mul() - 1.0
	return clampf(1.0 - delta * FLOW_SLOPE - maxf(0, delta - 0.10) * 1.6, 0.55, 1.35)


# ---------------------------------------------------------------- 店铺评分（口碑）

## 0–5 星，开张 3 星。跑单扣得比错单重：客人饿着走了，街坊会传话
const RATING_MIN := 0.0
const RATING_MAX := 5.0
const RATING_START := 3.0
const RATING_SERVED := 0.02
const RATING_LOST := 0.12
const RATING_WRONG := 0.08
## 收摊时按当日成交率再挪一下：八成以上的客人吃到了，加一点；六成以下，掉一点
const RATING_GOOD_DAY := 0.05

var rating: float = RATING_START
## 今天评分净变化（结算卡上"今天 -0.18"用；每天开门清零）
var rating_day_delta := 0.0


## 改评分，返回实际变了多少（夹在 0–5 之后）。UI 拿这个决定要不要飘数字
func add_rating(d: float) -> float:
	var before := rating
	rating = clampf(rating + d, RATING_MIN, RATING_MAX)
	var real := rating - before
	rating_day_delta += real
	return real


func rating_on_served() -> float:
	return add_rating(RATING_SERVED)


func rating_on_lost() -> float:
	combo_break()
	return add_rating(-RATING_LOST)


func rating_on_wrong() -> float:
	combo_break()
	return add_rating(-RATING_WRONG)


## 送错出餐口：菜退回来了、客人还在等，比"做错菜"轻一点（-0.05★）
const RATING_MISROUTE := 0.05
## 今天送错了几回（只记账，不影响别的数值）
var orders_wrong := 0
## 这一局一共砍成几回价（点客人那个动作）。只给新手任务判断"他真砍过一刀"用
var deals_total := 0


## 出餐口编号牌的颜色：①金 ②绿 ③蓝（厨房那块牌和客人气泡上的小圆用同一个色，认号不认字）
static func zone_color(z: int) -> Color:
	match clampi(z, 0, 2):
		0:
			return Color(0.95, 0.61, 0.2, 1)
		1:
			return Color(0.31, 0.68, 0.42, 1)
		_:
			return Color(0.25, 0.56, 0.69, 1)


func rating_on_misroute() -> float:
	orders_wrong += 1
	combo_break()
	return add_rating(-RATING_MISROUTE)


## 收摊评分：未交与婉拒已计入 lost。高完成率仍需兼顾速度、送错和浪费。
func service_score(done: int, lost: int, avg_wait: float) -> int:
	var total := done + lost
	if total == 0:
		return 0
	var score := 100.0 * done / total
	score -= clampf((avg_wait - 15) * 0.6, 0, 18)
	score -= mini(20, orders_wrong * 5)
	var waste := 0
	for amount in ledger.today.get("discarded", {}).values():
		waste += int(amount)
	score -= mini(12, waste * 2)
	return clampi(roundi(score), 0, 100)


func rating_on_day_end(done: int, lost: int, quality := -1) -> float:
	var total := done + lost
	if total <= 0:
		return 0.0
	if quality < 0:
		quality = roundi(100.0 * done / total)
	if quality >= 90 and done >= 3:
		return add_rating(RATING_GOOD_DAY)
	if quality < 60:
		return add_rating(-RATING_GOOD_DAY)
	return 0.0


## 0 = 最差那一星，1 = 最满那一星。评分低于 1 星就按最低算
func _rating_t() -> float:
	return clampf((rating - 1.0) / (RATING_MAX - 1.0), 0.0, 1.0)


## 口碑好，街上更愿意进店（客流出客间隔除以它）
func rating_flow() -> float:
	return lerpf(0.70, 1.20, _rating_t())


## 口碑好，客人愿意多等一会儿
func rating_patience() -> float:
	return lerpf(0.85, 1.15, _rating_t())


## 口碑好，雇工开价便宜（1★ 加价 35%，5★ 打 75 折）
func helper_price_mul() -> float:
	return lerpf(1.35, 0.75, _rating_t())


## 雇一段雇工要多少钱（每秒 ¥1 × 口碑系数）
func hire_price(seconds: int) -> int:
	return maxi(int(ceilf(float(seconds) * HELPER_RATE * helper_price_mul())), 1)


## 把秒数夹到能买的档位上（30–300，30 秒一跳）
func clamp_hire(seconds: int) -> int:
	return clampi(int(round(float(seconds) / float(HELPER_STEP))) * HELPER_STEP, HELPER_MIN, HELPER_MAX)


## "★3.4" 这种给界面看
func rating_text() -> String:
	return "★%.1f" % rating


## 第 day 天（不给就按今天）的租金
func rent_for(day := -1) -> int:
	var d := day_index if day <= 0 else day
	return RENT_BASE + RENT_STEP * (clampi(d, 1, RENT_LAST_RISE) - 1)


## 今天是这一周的第几天（1..7）
func week_day(day := -1) -> int:
	var d := day_index if day <= 0 else day
	return ((d - 1) % WEEK_DAYS) + 1


## 今天是不是结税日（每周最后一天）
func is_tax_day(day := -1) -> bool:
	return week_day(day) == WEEK_DAYS


## 今天要交的税：不是结税日就是 0，是的话按本周累计营业额算
func tax_today() -> int:
	if not is_tax_day():
		return 0
	return int(ceilf(float(week_revenue) * TAX_RATE))


## 打烊结税前，今天的收入还没有并到本周。结算后的商店则已经是明天。
func pending_tax() -> int:
	var sales := week_revenue + (day_revenue if stage == &"day" else 0)
	return ceili(sales * TAX_RATE)


## 今天要交的钱（租金 + 税），HUD 和结算都用它
func bills_today() -> int:
	return rent_for() + tax_today()


## 离下一次结税还有几天（今天交就是 0）
func days_to_tax() -> int:
	return WEEK_DAYS - week_day()


## 交租金和税：交得起就扣掉（交完税这一周的营业额清零），交不起返回 false
func pay_bills(rent: int, tax: int) -> bool:
	var total := rent + tax
	if money < total:
		return false
	if total > 0:
		money -= total
		money_changed.emit(money)
	if tax > 0:
		week_revenue = 0
	return true


# ---------------------------------------------------------------- 商店：工位

func owns_station(name: String) -> bool:
	return owned_stations.has(name)


## 托盘能买几只。第一只是场景里那台，后面两只买的时候现造（见 main._ensure_trays）
const TRAY_MAX := 3
var tray_count := 1


## 已经有一只了、还没到 3 只，就能再买
func can_buy_tray() -> bool:
	return owns_station("Tray") and tray_count < TRAY_MAX


## 再买一只托盘：价钱和第一只一样，钱够就 +1
func buy_tray() -> bool:
	if not can_buy_tray():
		return false
	var price := shop_price(ShopCatalog.station_price(&"Tray"))
	if price <= 0 or not spend(price):
		return false
	tray_count += 1
	shop_changed.emit()
	return true


## 所有倒计时、员工和烧焦判定共用同一宽限。0 表示本来就不会糊。
func burn_window(machine: StringName, recipe: Recipe) -> float:
	if not recipe or recipe.burn_time <= 0:
		return 0.0
	if machine in [&"Grill", &"Toaster", &"Wok"]:
		return recipe.burn_time + 2.0 * (level_of(machine) - 1)
	if plan.route == 1 and machine in [&"Fryer", &"Fryer2"]:
		return recipe.burn_time + 1.5
	return recipe.burn_time


func level_of(name: String) -> int:
	if name.begins_with("Tray"):
		name = "Tray"
	return clampi(int(station_levels.get(name, 1)), 1, ShopCatalog.MAX_LEVEL)


## 这台机器比原速快多少（1.0 / 1.12 / 1.24），工位脚本直接拿它除加工时间
func station_speed(name: String) -> float:
	var base := 1.0 + ShopCatalog.LEVEL_BOOST * float(level_of(name) - 1)
	if journey.projects.has("workshop") and level_of(name)==ShopCatalog.MAX_LEVEL:
		base *= 1.15
	return base * (1.08 if journey.projects.has("prep") else 1.0)


## 买一台工位：钱够就摆上，返回 true
func buy_station(name: String) -> bool:
	if owns_station(name):
		return false
	var price := shop_price(ShopCatalog.station_price(StringName(name)))
	if price <= 0 or not spend(price):
		return false
	owned_stations[name] = true
	station_levels[name] = 1
	if name == "Tray":
		tray_count = 1
	# 炸锅 2 号是老存档里的 up_fryer，两套写法保持同步
	if name == "Fryer2":
		up_fryer = 1
	shop_changed.emit()
	return true


## 升一级：钱够、没满级就升
func upgrade_station(name: String) -> bool:
	if not owns_station(name):
		return false
	var lv := level_of(name)
	var price := shop_price(ShopCatalog.upgrade_price(StringName(name), lv))
	if price <= 0 or not spend(price):
		return false
	station_levels[name] = lv + 1
	shop_changed.emit()
	return true


# ---------------------------------------------------------------- 商店：配方

func owns_recipe(id: StringName) -> bool:
	return owned_recipes.has(id)


func buy_recipe(id: StringName) -> bool:
	if owns_recipe(id) or not recipe_on_sale(id):
		return false
	var price := shop_price(ShopCatalog.recipe_price(id))
	if price < 0 or not spend(price):
		return false
	owned_recipes[id] = true
	sync_menu()
	shop_changed.emit()
	return true


## 今天要摆出来的工位名单（main.tscn 里 Stations 下的节点名）—— 就是"没买的"
func locked_stations() -> Array[String]:
	var out: Array[String] = []
	for name in ShopCatalog.station_names():
		if name == &"Fryer2":
			continue                      # 炸锅 2 号单独走 up_fryer，不占主循环
		if not owns_station(String(name)):
			out.append(String(name))
	return out


## 按已购内容扣减。共用的工位只需买一次。
func missing_cost(id: StringName) -> int:
	var total := 0 if owns_recipe(id) else shop_price(ShopCatalog.recipe_price(id))
	if REQUIRES_RECIPE.has(id) and not owns_recipe(REQUIRES_RECIPE[id]):
		total += shop_price(ShopCatalog.recipe_price(REQUIRES_RECIPE[id]))
	for station in STATIONS_OF.get(id, []):
		if not owns_station(station):
			total += shop_price(ShopCatalog.station_price(StringName(station)))
	return total


func prepare_dish(id: StringName) -> bool:
	if not day_open(id) or not STATIONS_OF.has(id) or missing_cost(id) > money or can_cook(id):
		return false
	for station in STATIONS_OF[id]:
		if not owns_station(station):
			buy_station(station)
	if REQUIRES_RECIPE.has(id) and not owns_recipe(REQUIRES_RECIPE[id]):
		buy_recipe(REQUIRES_RECIPE[id])
	if not owns_recipe(id):
		buy_recipe(id)
	return can_cook(id)


## 今天刚"开卖"的配方（开门时说一声；买不买由玩家在商店里决定）
func fresh_unlocks() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for it in StationLibrary.sellable():
		if int(UNLOCK_DAY.get(it.id, 1)) == day_index and not owns_recipe(it.id):
			out.append(it)
	return out


## 进货清单跟着"客人会点的那一桌"走：天数到了的菜用得上什么，就能进什么料。
## 不能按"台子买齐了没有"筛——客人不会等你去买台子。
func unlocked_ingredients() -> Array[ItemDef]:
	var need := {}
	for p in day_menu():
		for id in StationLibrary.inputs_of(p):
			need[id] = true
	var out: Array[ItemDef] = []
	for it in ingredients():
		if need.has(it.id):
			out.append(it)
	return out


## 全开：沙盒 / 冲刺 / 无尽 / 联机房主用，不走购买那一套
func grant_all() -> void:
	for name in ShopCatalog.station_names():
		owned_stations[String(name)] = true
		if not station_levels.has(String(name)):
			station_levels[String(name)] = 1
	for it in StationLibrary.sellable():
		owned_recipes[it.id] = true
	up_fryer = 1
	sync_menu()
	shop_changed.emit()


## 开局：只有一袋土豆、一块切板、一口炸锅、一个垃圾桶，够做薯条
func grant_starters() -> void:
	owned_stations.clear()
	station_levels.clear()
	owned_recipes.clear()
	for name in ShopCatalog.STARTER_STATIONS:
		owned_stations[name] = true
		station_levels[name] = 1
	for id in ShopCatalog.STARTER_RECIPES:
		owned_recipes[StringName(id)] = true
	up_fryer = 0


func _all_sellable_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for it in unlocked_sellable():
		out.append(it.id)
	if out.is_empty():
		for it in StationLibrary.sellable():
			out.append(it.id)
	return out


func reset_run() -> void:
	money = START_MONEY
	life.reset()
	plan.restore({})
	crew.restore([])
	district.restore({})
	journey.restore({})
	ledger.restore({}, money)
	combo = 0
	orders_wrong = 0
	deals_total = 0
	visited_shop = false
	prev_net = 0
	has_prev_net = false
	hand_dirty_marked = false
	station_cells.clear()
	cells_plan = &""
	plan_pin = &""
	hand = null
	day_index = 1
	up_fryer = 0
	up_speed = 0
	up_patience = 0
	best_revenue = 0
	total_revenue = 0
	days_played = 0
	orders_total = 0
	seen_tutorial = false
	helper_left = 0.0
	rating = RATING_START
	rating_day_delta = 0.0
	week_revenue = 0
	failed = false
	fail_reason = ""
	price_markup = 1.0
	plates_clean = START_PLATES
	tray_count = 1
	grant_starters()
	menu_ids = _all_sellable_ids()
	stock.clear()
	for it in ingredients():
		stock[it.id] = START_STOCK
	day_price.clear()
	roll_market()
	stage = &"day"
	preparing = false
	day_stats.clear()
	shop_tab = 0
	snap.clear()
	reset_day()
	tips_seen.clear()
	money_changed.emit(money)
	hand_changed.emit(hand)
	shop_changed.emit()


func reset_day() -> void:
	day_revenue = 0
	orders_done = 0
	orders_lost = 0
	wait_total = 0.0
	rating_day_delta = 0.0
	orders_wrong = 0
	day_sold.clear()
	day_tips = 0
	fast_served = 0
	# 连击是跨天连着算的：昨天没出错，今天接着连——所以这里不清 combo


## 快速服务：整单在 TIP_FAST_WINDOW 秒内上齐，给这单实付的两成当小费（最少 ¥2）。
## 返回小费金额，调用方负责把钱加进去。
func speedy_tip(paid: int) -> int:
	return maxi(roundi(paid * TIP_FAST_RATE), TIP_MIN)


func streak_reward(count: int) -> int:
	if count<=0 or count%COMBO_STEP!=0: return 0
	return mini(COMBO_CAP, COMBO_REWARD + (count / COMBO_STEP - 1) * 5)


func tip_fast(paid: int) -> int:
	var t := speedy_tip(paid)
	if journey.projects.has("express"): t += 6
	day_tips += t
	fast_served += 1
	return t


## 一单顺利成交（没跑单、没送错）：连击 +1；每满 COMBO_STEP 单给一笔赏钱并加一点口碑。
## 返回这一单的赏钱（没到档就是 0）。
func combo_hit() -> int:
	combo += 1
	if combo % COMBO_STEP != 0:
		return 0
	var r := streak_reward(combo)
	day_tips += r
	add_rating(RATING_COMBO)
	return r


## 出错（跑单 / 送错口）：连击断开
func combo_break() -> void:
	combo = 0


# ---------------------------------------------------------------- 今天卖了什么（第 46 轮 ⑧）
## 只给结算卡讲故事用：菜名 -> 今天卖出几份。不参与任何数值计算。
var day_sold: Dictionary = {}
## 上一天的净赚，结算卡上写"比昨天多赚/少赚多少"用
var prev_net: int = 0
var has_prev_net := false


func day_sold_add(dish_name: String) -> void:
	day_sold[dish_name] = int(day_sold.get(dish_name, 0)) + 1


## 今天卖得最多的一道：[菜名, 份数]；一份都没卖出去就返回空数组
func best_dish() -> Array:
	var best := ""
	var n := 0
	for k in day_sold:
		var c := int(day_sold[k])
		if c > n:
			best = String(k)
			n = c
	if n <= 0:
		return []
	# 并列第一时按名字排一下，免得每天顺序随机跳
	var tie: Array = []
	for k in day_sold:
		if int(day_sold[k]) == n:
			tie.append(String(k))
	tie.sort()
	return [tie[0] if not tie.is_empty() else best, n]


## 这条一次性教学说过没有：没说过就记下来并返回 true，说过返回 false。
## 只记账，存档交给调用方（UI 那边顺手 SaveManager.save_game()）。
func tip_once(id: String) -> bool:
	if tips_seen.has(id):
		return false
	tips_seen.append(id)
	return true


func add_money(v: int) -> void:
	money += v
	day_revenue += v
	money_changed.emit(money)


func bonus(v: int) -> void:
	ledger.today.bonus += v
	money += v
	money_changed.emit(money)


func hire(seconds: int) -> bool:
	if seconds < HELPER_MIN or seconds > HELPER_MAX or seconds % HELPER_STEP != 0:
		return false
	if helper_left + seconds > HELPER_MAX + 0.001:
		return false
	var price := hire_price(seconds)
	if not spend(price, "payroll"):
		return false
	ledger.prepaid += price
	helper_left += seconds
	return true


func spend(v: int, account := "capital") -> bool:
	if v < 0 or money < v:
		return false
	ledger.today[account] += v
	money -= v
	money_changed.emit(money)
	return true


func pick(item: ItemDef) -> void:
	hand = item
	hand_dirty_marked = false
	hand_changed.emit(hand)


func take_hand() -> ItemDef:
	var it: ItemDef = hand
	hand = null
	hand_changed.emit(null)
	return it


func clear_hand() -> void:
	if hand != null:
		hand = null
		hand_changed.emit(null)


## 天数到了就该卖：客人点什么只看天数，不管你配方买没买、台子齐不齐
func day_open(id: StringName) -> bool:
	return day_index >= int(UNLOCK_DAY.get(id, 1))


## 今天这条街上会有人点的全部成品（按天数开，价格升序）
func day_menu() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for it in StationLibrary.sellable():
		if day_open(it.id) and (not StationLibrary.is_snack(it.id) or owns_recipe(it.id)):
			out.append(it)
	return out


## 按 menu_ids 过滤出今天的菜单。客人只看天数，所以这里**不再**筛"做不做得出来"——
## 做不出来那就是玩家自己的问题，得先去商店把台子 / 配方补齐。
func active_menu() -> Array[ItemDef]:
	var pool := day_menu()
	var out: Array[ItemDef] = []
	for it in pool:
		if not plan.paused.has(String(it.id)) and (menu_ids.is_empty() or menu_ids.has(it.id)):
			out.append(it)
	if out.is_empty():
		return pool
	return out


## 每天开门前对一遍菜单：天数没到的摘掉，到了的默认上架
func sync_menu() -> void:
	for id in menu_ids.duplicate():
		if not day_open(id):
			menu_ids.erase(id)
	for it in day_menu():
		if not menu_ids.has(it.id):
			menu_ids.append(it.id)
	if menu_ids.is_empty():
		for it in day_menu():
			menu_ids.append(it.id)


func toggle_menu(id: StringName, on: bool) -> void:
	if on:
		if not menu_ids.has(id):
			menu_ids.append(id)
	else:
		menu_ids.erase(id)
		# 不允许一件都不卖
		if menu_ids.is_empty():
			menu_ids.append(id)


# ---------------------------------------------------------------- 备货

## 所有要花钱进的原料，按进价升序
func ingredients() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for it in StationLibrary.all_items():
		if it.is_ingredient():
			out.append(it)
	out.sort_custom(func(a, b): return a.cost < b.cost)
	return out


func stock_of(id: StringName) -> int:
	return int(stock.get(id, 0))


## 从料箱里取一份：有货就扣掉返回 true
func take_stock(id: StringName) -> bool:
	var left := stock_of(id)
	if left <= 0:
		return false
	stock[id] = left - 1
	ledger.use(id)
	return true


## 把东西塞回库存（小工送了没人要的料，不能凭空消失）
func add_stock(id: StringName, n := 1) -> void:
	stock[id] = stock_of(id) + n
	ledger.use(id, -n)


## 进一箱，钱不够或没这个货就返回 false
func buy_crate(id: StringName) -> bool:
	var it := StationLibrary.find_item(id)
	if it == null or not it.is_ingredient():
		return false
	var paid := shop_price(crate_price_today(id))
	if not spend(paid, "stock"):
		return false
	ledger.buy(id, stock_of(id), it.crate_size, paid)
	stock[id] = stock_of(id) + it.crate_size
	# 商店的卡片要立刻显示新数量与新的余额（以前这里漏了，进完货那一格还是旧数字）
	shop_changed.emit()
	return true


## 把囤的料卖回给市场：按"今天的箱价"的八成回收，钱立刻到账。
## 只按整箱卖（一箱就是 crate_size 份），剩半箱就留着做菜——半箱卖不出钱来，
## 否则玩家会拿它当"随时退款"，进货就没有风险了。
const CRATE_REFUND := 0.8


func crate_sell_price(id: StringName) -> int:
	var it := StationLibrary.find_item(id)
	if it == null or not it.is_ingredient():
		return 0
	return maxi(int(round(float(crate_price_today(id)) * CRATE_REFUND)), 1)


## 能卖几箱整箱
func crate_sellable(id: StringName) -> int:
	var it := StationLibrary.find_item(id)
	if it == null:
		return 0
	return floori(float(stock_of(id)) / float(maxi(it.crate_size, 1)))


## 卖一箱：库存不够一箱就返回 false（界面上那颗按钮也会是灰的）
func sell_crate(id: StringName) -> bool:
	var it := StationLibrary.find_item(id)
	if it == null or not it.is_ingredient():
		return false
	if stock_of(id) < maxi(it.crate_size, 1):
		return false
	var money_back := crate_sell_price(id)
	stock[id] = stock_of(id) - it.crate_size
	# 不算营业额（不是卖菜，别拿去交税）：只进钱包
	ledger.today.stock -= money_back
	money += money_back
	money_changed.emit(money)
	EventBus.toast.emit("卖回一箱%s ＋¥%d" % [it.display_name, money_back])
	shop_changed.emit()
	return true


## 今天能不能做出这道成品（原料都还有）
func can_make(item: ItemDef) -> bool:
	var need := StationLibrary.counts_of(item)
	for id in need:
		if stock_of(id) < int(need[id]):
			return false
	return true


# ---------------------------------------------------------------- 盘子

## 出餐前扣一只干净盘子；没有就返回 false，让玩家先去洗
func take_plate() -> bool:
	if plates_clean <= 0:
		return false
	plates_clean -= 1
	return true


func add_plate(n := 1) -> void:
	plates_clean += n


# ---------------------------------------------------------------- 存档

func day_counters() -> Dictionary:
	return {"revenue": day_revenue, "done": orders_done, "lost": orders_lost,
		"wrong": orders_wrong, "wait": wait_total, "rating_change": rating_day_delta,
		"tips": day_tips, "quick": fast_served, "sales": day_sold.duplicate()}


func restore_counters(d: Dictionary) -> void:
	day_revenue = int(d.get("revenue", 0))
	orders_done = int(d.get("done", 0))
	orders_lost = int(d.get("lost", 0))
	orders_wrong = int(d.get("wrong", 0))
	wait_total = float(d.get("wait", 0))
	rating_day_delta = float(d.get("rating_change", 0))
	day_tips = int(d.get("tips", 0))
	fast_served = int(d.get("quick", 0))
	day_sold = d.get("sales", {}).duplicate()


func to_dict() -> Dictionary:
	var ids: Array[String] = []
	for id in menu_ids:
		ids.append(String(id))
	var st := {}
	for k in stock:
		st[String(k)] = int(stock[k])
	var own := {}
	for k in owned_stations:
		own[String(k)] = true
	var lv := {}
	for k in station_levels:
		lv[String(k)] = int(station_levels[k])
	var rc := []
	for k in owned_recipes:
		rc.append(String(k))
	var dp := {}
	for k in day_price:
		dp[String(k)] = float(day_price[k])
	return {
		"money": money,
		"ledger": ledger.pack(),
		"life": life.pack(),
		"menu_plan": plan.pack(),
		"staff": crew.team.duplicate(true),
		"district": district.pack(),
		"journey": journey.pack(),
		"prev_net": prev_net,
		"has_prev": has_prev_net,
		"deals_total": deals_total,
		"visited_shop": visited_shop,
		"day": day_index,
		"up_fryer": up_fryer,
		"up_speed": up_speed,
		"up_patience": up_patience,
		"best_revenue": best_revenue,
		"total_revenue": total_revenue,
		"days_played": days_played,
		"orders_total": orders_total,
		"week_revenue": week_revenue,
		"menu": ids,
		"stock": st,
		"tutorial": seen_tutorial,
		"helper_left": helper_left,
		"rating": rating,
		"stage": String(stage), "preparing": preparing,
		"day_stats": day_stats,
		"shop_tab": shop_tab,
		"snap": snap,
		"plates": plates_clean,
		"owned_stations": own,
		"station_levels": lv,
		"trays": tray_count,
		"owned_recipes": rc,
		"day_price": dp,
		"plan": String(kitchen_plan),
		"cells": _cells_dict(),
		"cells_plan": String(cells_plan),
		"tips": tips_seen,
		"combo": combo,
		"day_tips": day_tips,
		"fast_served": fast_served,
	}


func _cells_dict() -> Dictionary:
	var out := {}
	for k in station_cells:
		var v: Vector2i = station_cells[k]
		out[String(k)] = [v.x, v.y]
	return out


func _read_cells(raw) -> void:
	station_cells.clear()
	if typeof(raw) != TYPE_DICTIONARY:
		return
	for k in raw:
		var v = raw[k]
		if typeof(v) == TYPE_ARRAY and (v as Array).size() == 2:
			station_cells[String(k)] = Vector2i(int(v[0]), int(v[1]))


func from_dict(d: Dictionary) -> void:
	money = int(d.get("money", 0))
	ledger.restore(d.get("ledger", {}), money)
	plan.restore(d.get("menu_plan", {}))
	crew.restore(d.get("staff", []))
	district.restore(d.get("district", {}))
	journey.restore(d.get("journey", {}))
	prev_net = int(d.get("prev_net", 0))
	has_prev_net = bool(d.get("has_prev", false))
	deals_total = int(d.get("deals_total", 0))
	visited_shop = bool(d.get("visited_shop", false))
	hand_dirty_marked = false
	clear_hand()
	day_index = int(d.get("day", 1))
	up_fryer = clampi(int(d.get("up_fryer", 0)), 0, 1)
	up_speed = clampi(int(d.get("up_speed", 0)), 0, 2)
	up_patience = clampi(int(d.get("up_patience", 0)), 0, 2)
	best_revenue = int(d.get("best_revenue", 0))
	total_revenue = int(d.get("total_revenue", 0))
	days_played = int(d.get("days_played", 0))
	orders_total = int(d.get("orders_total", 0))
	week_revenue = int(d.get("week_revenue", 0))
	failed = false
	fail_reason = ""
	price_markup = 1.0
	seen_tutorial = bool(d.get("tutorial", false))
	# 老存档是"¥180 买断一辈子"：折成还剩一天的雇工，别一夜之间把人开了
	if d.has("helper_left"):
		helper_left = clampf(float(d.get("helper_left", 0.0)), 0.0, 9999.0)
	else:
		helper_left = float(HELPER_DEFAULT) if bool(d.get("helper", false)) else 0.0
	rating = clampf(float(d.get("rating", RATING_START)), RATING_MIN, RATING_MAX)
	rating_day_delta = 0.0
	# 断点：老存档没这些字段 = 从今天开头开张
	stage = StringName(String(d.get("stage", "day")))
	preparing = stage == &"day" and bool(d.get("preparing", false))
	if not ["day", "result", "shop", "pricing"].has(String(stage)):
		stage = &"day"
	var raw_stats = d.get("day_stats", {})
	day_stats = raw_stats if typeof(raw_stats) == TYPE_DICTIONARY else {}
	shop_tab = clampi(int(d.get("shop_tab", 0)), 0, 8)
	var raw_snap = d.get("snap", {})
	snap = raw_snap if typeof(raw_snap) == TYPE_DICTIONARY else {}
	plates_clean = clampi(int(d.get("plates", START_PLATES)), 0, 99)
	var layout_id := StringName(String(d.get("plan", "straight")))
	kitchen_plan = layout_id if KitchenPlan.has_plan(layout_id) else &"straight"
	_read_cells(d.get("cells", {}))
	cells_plan = StringName(String(d.get("cells_plan", "")))
	tray_count = clampi(int(d.get("trays", 1)), 1, TRAY_MAX)
	# 调价是玩家的选择，得跟着存档走；原料价不用存 —— 按天数能重算出同一个数
	day_price.clear()
	var raw_price = d.get("day_price", {})
	if typeof(raw_price) == TYPE_DICTIONARY:
		for k in raw_price:
			set_price(StringName(String(k)), float(raw_price[k]))
	tips_seen.clear()
	for raw in d.get("tips", []):
		tips_seen.append(String(raw))
	combo = maxi(int(d.get("combo", 0)), 0)
	day_tips = maxi(int(d.get("day_tips", 0)), 0)
	fast_served = maxi(int(d.get("fast_served", 0)), 0)

	# 老存档没有 stock：按开局量补齐，别让人一读档就没货
	stock.clear()
	var raw_stock = d.get("stock", {})
	if typeof(raw_stock) == TYPE_DICTIONARY:
		for k in raw_stock:
			stock[StringName(String(k))] = int(raw_stock[k])
	for it in ingredients():
		if not stock.has(it.id):
			stock[it.id] = START_STOCK

	var ids: Array[StringName] = []
	for raw in d.get("menu", []):
		var id := StringName(String(raw))
		if StationLibrary.find_item(id) != null:
			ids.append(id)
	menu_ids = ids if not ids.is_empty() else _all_sellable_ids()

	_restore_shop(d)
	life.restore(d.get("life", {}))
	roll_market()
	money_changed.emit(money)
	shop_changed.emit()


## 商店状态：工位 / 等级 / 配方。老存档（那时台子随天数白送）按"那时场上有的"补成已购，
## 这样读档不会一夜之间把厨房搬空；要不要从头体验购买，重开一局就行。
func _restore_shop(d: Dictionary) -> void:
	owned_stations.clear()
	station_levels.clear()
	owned_recipes.clear()
	if d.has("owned_stations"):
		var raw = d.get("owned_stations", {})
		if typeof(raw) == TYPE_DICTIONARY:
			for k in raw:
				if bool(raw[k]) and StringName(String(k)) in ShopCatalog.STATION_PRICE:
					owned_stations[String(k)] = true
		var raw_lv = d.get("station_levels", {})
		if typeof(raw_lv) == TYPE_DICTIONARY:
			for k in raw_lv:
				station_levels[String(k)] = clampi(int(raw_lv[k]), 1, ShopCatalog.MAX_LEVEL)
		for k in owned_stations:
			if not station_levels.has(k):
				station_levels[k] = 1
		for raw_id in d.get("owned_recipes", []):
			var id := StringName(String(raw_id))
			if StationLibrary.find_item(id) != null:
				owned_recipes[id] = true
		if up_fryer >= 1:
			owned_stations["Fryer2"] = true
			if not station_levels.has("Fryer2"):
				station_levels["Fryer2"] = 1
		if owned_recipes.is_empty():
			for id in ShopCatalog.STARTER_RECIPES:
				owned_recipes[StringName(id)] = true
		return

	# 老存档：天数到哪，就把那之前会摆上场的台子和配方都算作已购
	for name in ShopCatalog.STARTER_STATIONS:
		owned_stations[name] = true
		station_levels[name] = 1
	for id in STATIONS_OF:
		if day_index >= int(UNLOCK_DAY.get(id, 1)):
			owned_recipes[id] = true
			for name in STATIONS_OF[id]:
				owned_stations[String(name)] = true
				if not station_levels.has(String(name)):
					station_levels[String(name)] = 1
	if up_fryer >= 1:
		owned_stations["Fryer2"] = true
		station_levels["Fryer2"] = 1
	for id in ShopCatalog.STARTER_RECIPES:
		owned_recipes[StringName(id)] = true
