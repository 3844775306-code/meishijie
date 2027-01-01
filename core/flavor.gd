extends RefCounted
## 每一轮只在开店前和结算时改变进度，游戏中途退出可重试当天。
const QUALITY := ["普通","稀有","史诗","传说"]
const GROUPS := ["火候","精品","帮厨","身法","街坊","招牌"]
const TALENTS := [
	["快刀","切配速度 +50%",0],["旺火","炸锅速度 +35%",1],["稳火","烧焦时间翻倍",0],
	["一刀成形","切配近乎瞬间完成",2],["文火慢守","炸锅不再烧焦",3],["热锅","所有加工速度 +20%",1],["双线开工","切配提速 25%",1],
	["讲究用料","每单多赚 ¥4",0],["精美包装","每日前 3 单各加 ¥12",1],["压轴菜","最后 4 桌每单多赚 ¥15",1],
	["熟客回访","每第 4 单奖励 ¥25",2],["开张红包","每日保底 ¥25",0],["全勤奖","当天零跑单奖励 ¥65",2],["名厨招牌","每日实际营业收入加成 35%",3],
	["备料学徒","切配和洗盘快 25%",1],["后厨班长","全台加工快 12%",3],["送餐拍档","移速 +30",2],["轻快步伐","移速 +25",0],
	["自动炸篮","炸锅提速 20%",2],["自助厨房","全台加工快 15%",3],["专注","防焦时间延长 25%",0],
	["跑堂","移速 +50",0],["健步如飞","移速 +90",2],["利落身手","移速 +25，洗盘再快 35%",2],
	["加时赛","顾客多等 10 秒",1],["抢收","最后 4 桌加工速度翻倍",2],["闪送","10 秒内交单加 ¥8",0],
	["迎宾茶","顾客多等 8 秒",0],["小板凳","顾客多等 14 秒",1],["多一条命","立刻恢复 1 颗心，最多 5",1],
	["宽限","顾客多等 10 秒",0],["街坊互助","出锅防焦时间延长 25%",1],["回头客","每次交单给在场其他客人加 3 秒",2],["保底","顾客多等 3 秒",2],
	["薯条专家","含薯条的订单多赚 ¥9",0],["炸鸡达人","含炸鸡块的订单多赚 ¥10",0],["饮品达人","含冰可乐的订单多赚 ¥15",1],
	["套餐大师","多菜单额外奖励 ¥25",2],["买一送一","每第 5 单赚取额外 ¥40",2],["美食之王","每单额外 ¥14，客人少等 5 秒",3]
]
const EVENTS := [
	["细雨","客人多等 10 秒"],["旅行团","顾客少等 2 秒"],["美食博主","首单额外 ¥25"],
	["原料紧缺","每单成本增加 ¥3"],["限电","中段 15 秒加工速度减半"],["批发折扣","每单节约 ¥4"],
	["街坊聚会","多菜单额外 ¥20"],["神秘来客","第四单额外 ¥36"],["酷暑","快单额外奖励 ¥10"],
	["赶早市","移速提升 40"],["老顾客","每单额外 ¥5"],["冷空气","客人少等 6 秒"],
	["刀工交流","切配速度翻倍"],["设备维护","炸锅多 50% 防糊时间"],["丰收日","顾客多等 10 秒"],
	["晚市","顾客多等 12 秒"],["见习日","切配提速 25%"],["夜跑团","最后 5 桌每单多赚 ¥12"],
	["快闪店","顾客少等 10 秒，收入加成 30%"],["全街美食节","全场收入加成 40%"],
	["热油夜市","炸锅提速 50%，出锅后烧焦更快"],["慢工细活","全台慢 15%，客人多等 8 秒"],
	["收摊冲刺","最后 4 桌加工翻倍，快单另分红 ¥6"],["结伴逛街","移速 +30，拼单分红 ¥18"]
]
const SETS := [
	[0,1,"刀火双绝","全台再快 12%"],
	[14,15,"后厨默契","洗盘再快 50%"],
	[21,26,"飞毛腿","移速再加 35"],
	[34,35,"炸物双拼","双拼含薯条和鸡块分红 ¥28"],
	[27,28,"街坊茶座","客人再多等 5 秒"]
]
var state := {}
var clock := 0.0
var remaining := 99
var premium := 0
const Book := preload("res://core/campaign/chapters.gd")
var playing := false
var last := {}
var reopen := false

func path() -> String:
	return SaveManager.data_root+"flavor_v1.json"

func resume() -> void:
	playing = false
	if FileAccess.file_exists(path()):
		var data = JSON.parse_string(FileAccess.get_file_as_string(path()))
		if data is Dictionary and data.has_all(["day","life","picks","offers","key","total","event"]):
			state = data
			if not state.get("last",{}).get("pass",true): state.offers = []
			for key in ["day","life","key","total","event"]:
				state[key] = int(state[key])
			for key in ["offers","picks"]:
				for i in state[key].size():
					state[key][i] = int(state[key][i])

func save() -> void:
	if not SaveManager._write_file(path(),state):
		EventBus.toast.emit("百味存档失败，请检查可用空间")

func fresh() -> void:
	state = {"day":1,"life":3,"total":0,"key":randi_range(1,1000000),"picks":[],"offers":[],"event":0,"risk":false}
	next_event()
	save()

func next_event() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(state.key)*1009+day()
	var draw := rng.randi_range(0,EVENTS.size()-2)
	state.event = 19 if day()%15==0 else draw+int(draw>=19)
	if day()<4 and state.event==8:
		state.event = 5
	state.risk = false

func has(i: int) -> bool:
	return state.picks.has(float(i)) or state.picks.has(i)

func day() -> int:
	return int(state.day)

func event() -> int:
	return int(state.event)

func offer() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(state.key)*997 + day()
	var pool := []
	for i in TALENTS.size():
		if not has(i):
			pool.append(i)
	state.offers = []
	while state.offers.size()<3 and not pool.is_empty():
		var weights := PackedFloat32Array()
		for i in pool:
			weights.append([10,6,3,1][TALENTS[i][2]])
		state.offers.append(pool.pop_at(rng.rand_weighted(weights)))
	if state.offers.is_empty():
		state.offers = [-1]

func choose(i: int) -> void:
	if not (state.offers.has(i) or state.offers.has(float(i))):
		return
	if i>=0:
		state.picks.append(i)
	if i in [29,-1]:
		state.life = mini(5,int(state.life)+1)
	state.offers = []
	state.day = day()+1
	next_event()
	save()

func stage_index(risk: bool) -> int:
	var base := mini(33,(day()-1)*2)
	if day()>17: base = 24+(day()-18)%10
	return base+int(risk)*2


func route_text(risk: bool) -> String:
	var stage: Dictionary = Book.STAGES[stage_index(risk)]
	return "%s · %d 单 · %s"%[Book.MAPS[stage.map].title,stage.orders,stage.task]


func paired(index: int) -> bool:
	return has(SETS[index][0]) and has(SETS[index][1])


func pairing(i: int) -> String:
	for pair in SETS:
		if i==pair[0] or i==pair[1]:
			var other: int = pair[1] if i==pair[0] else pair[0]
			return ("已搭配" if has(i) else "点亮")+pair[2]+" · "+pair[3] if has(other) else "搭配"+TALENTS[other][0]+" · "+pair[3]
	return ""


func perks() -> Dictionary:
	var bonus := 10*int(has(24))+10*int(has(30))+int(event()==14)*10+int(event()==15)*12-int(event()==18)*10
	var help := 1.25 if has(14) or event()==16 else 1.0
	var extra := 5*int(paired(4))+8*int(event()==21)
	return {"seconds":bonus,"patience":float(extra+bonus+8*int(has(27))+14*int(has(28))+3*int(has(33))-5*int(has(39))+10*int(event()==0)-6*int(event()==11)-2*int(event()==1)-2*int(state.risk)),
		"walk":50*int(has(21))+90*int(has(22))+30*int(has(16))+25*int(has(17))+25*int(has(23))+40*int(event()==9)+35*int(paired(2))+30*int(event()==23),
		"board":help*(20 if has(3) else 1.0+0.5*int(has(0))+0.25*int(has(6)))*(2 if event()==12 else 1),
		"sink":help*(1.5 if paired(1) else 1.0)*(1.35 if has(23) else 1.0),"fryer":1.0+0.35*int(has(1))+0.2*int(has(18))+0.5*int(event()==20),
		"all":(1.0+0.2*int(has(5))+0.12*int(has(15))+0.15*int(has(19))+0.12*int(paired(0)))*(0.85 if event()==21 else 1.0),
		"burn":(0.5 if has(2) else 1.0)*(1.4 if event()==20 else 1.0)/(1.0+0.25*int(has(20))+0.25*int(has(31))+0.5*int(event()==13)),
		"safe_fry":has(4),"late":has(25) or event()==22,"outage":event()==4,"extend":3.0 if has(32) else 0.0}


func duration() -> float:
	return Book.STAGES[stage_index(state.risk)].seconds+perks().seconds


func start() -> void:
	playing = true
	clock = 0.0
	premium = 0
	last = {}


func delivery(c, others: Array) -> void:
	var n := GameState.orders_done+1
	var bonus := {2:25 if n==1 else 0,3:-3,5:4,6:20 if c.orders.size()>1 else 0,7:36 if n==4 else 0,10:5,17:12 if remaining<=5 else 0}
	premium += int(bonus.get(event(),0))
	if event()==23 and c.orders.size()>1: premium += 18
	for pair in [[7,4],[8,12 if n<=3 else 0],[9,15 if remaining<=4 else 0],[10,25 if n%4==0 else 0],[26,8 if c.waited<=10 else 0],[37,25 if c.orders.size()>1 else 0],[38,40 if n%5==0 else 0],[39,14]]:
		if has(pair[0]):
			premium += int(pair[1])
	var seen := {}
	for dish in c.orders:
		if seen.has(dish.id):
			continue
		seen[dish.id] = true
		if dish.id==&"fries" and has(34): premium += 9
		if dish.id==&"nuggets" and has(35): premium += 10
		if dish.id==&"cola" and has(36): premium += 15
	if paired(3) and seen.has(&"fries") and seen.has(&"nuggets"): premium += 28
	if has(32):
		for guest in others:
			guest.patience = minf(guest.patience_max,guest.patience+3)
			guest.sync_patience_bar()

func income() -> int:
	var rate := (1.35 if has(13) else 1.0)*(1.3 if event()==18 else (1.4 if event()==19 else 1.0))*(1.25 if state.risk else 1.0)
	var penalty := maxi(0,GameState.orders_lost-(2 if has(33) else 0))*(3 if has(31) else 6)
	return maxi(0,roundi(GameState.day_revenue*rate)+premium-penalty+(25 if has(11) else 0)+(65 if has(12) and GameState.orders_lost==0 and GameState.orders_done>0 else 0))

func finish(orders, won: bool) -> void:
	if not playing: return
	playing = false
	GameState.orders_done = 0
	GameState.orders_lost = orders.missed
	GameState.day_revenue = orders.tips+orders.rewards
	for row in orders.receipts:
		remaining = orders.total-row[0]+1
		clock = row[1]
		var items := []
		for id in row[4]:
			var item := StationLibrary.find_item(id)
			items.append(item)
			GameState.day_revenue += item.price
		delivery({"orders":items,"waited":row[1]-row[3]},[])
		GameState.orders_done += 1
	if event()==8: premium += orders.fast*10
	if event()==22: premium += orders.fast*6
	var earned := income() if won else 0
	state.total += earned
	state.offers = []
	if won:
		offer()
	else:
		state.life -= 1
	last = {"earned":earned,"pass":won,"day":day(),"done":orders.served,"fast":orders.fast,"error":orders.failure}
	state.last = last
	save()
