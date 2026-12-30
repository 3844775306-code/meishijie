extends RefCounted
## 图鉴与解锁记录留在本机。联机只发送本局穿戴的主厨编号。
const CHEFS := ["原味主厨","青瓷围裙","莓果甜心","竹林小厨","暮色紫苏","金牌主厨"]
const FLOORS := ["随章节","原木小馆","老巷茶楼","樱花食堂","美食夜市"]
const COLORS := ["ffffff","57cbe0","f873a6","69c894","aa8df1","ffbc41"]
const RANKS := ["路边小摊","街坊小店","人气餐馆","金牌老店","城市名厨","美食宗师","厨神传说"]
const LEVELS := [0,300,800,1500,2500,4000,6000]
const GOALS := [
	["接客","累计送达", [1,10,50,100,500],["开张啦","小有名气","半条街的熟客","百单斩","门庭若市"]],
	["营业","累计营业额", [100,1000,5000,10000,50000],["第一桶金","积少成多","财源广进","万元掌柜","生意兴隆"]],
	["连击","连续交单",[3,5,10,15,25],["三连发","顺风顺水","十全十美","行云流水","一气呵成"]],
	["快手","累计快手单",[1,5,20,50,100],["眼疾手快","趁热吃","快马加鞭","风一样快","极速厨神"]],
	["完美","零跑单且送达至少三单的天数",[1,3,7,15,30],["完美营业","三日红","好评如潮","金字招牌","满街赞誉"]],
	["火候","累计烧焦",[1,3,10,30,100],["谁的锅","烟雾报警","焦香四溢","烟熏厨房","炸锅杀手"]],
	["菜谱","交过的不同菜品",[1,3,5,10,18],["拿手菜","三味小食","五味俱全","丰富菜单","街头百味"]],
	["高峰","晚高峰坚持秒数",[30,60,120,180,300],["守摊","忙而不乱","稳住阵脚","分秒必争","夜市守护者"]],
	["百味","百味最高完成日",[1,3,7,15,20],["另起炉灶","初露锋芒","站稳脚跟","百味人生","长盛不衰"]],
	["钻研","单轮获得天赋",[1,3,6,10,14],["初学","学徒","专精","自成一派","融会贯通"]]
]
var data := {"chef":0,"floor":0,"foods":[],"stats":{}}
var initialized := false
var today_fast := 0
var today_cash := 0

static func tier(points: int) -> String:
	var i := 0
	while i+1<LEVELS.size() and points>=LEVELS[i+1]:
		i += 1
	return RANKS[i]

func connect_events() -> void:
	EventBus.order_served.connect(_serve)
	EventBus.station_burnt.connect(_burn)
	EventBus.day_started.connect(_start)
	EventBus.day_ended.connect(_end)

func ensure() -> void:
	if initialized:
		return
	initialized = true
	var file := SaveManager.data_root+"album.json"
	if FileAccess.file_exists(file):
		var d = JSON.parse_string(FileAccess.get_file_as_string(file))
		if d is Dictionary and d.get("stats") is Dictionary and d.get("foods") is Array:
			data.merge(d,true)

func save() -> void:
	if OS.has_feature("editor") or DisplayServer.get_name()!="headless":
		SaveManager._write_file(SaveManager.data_root+"album.json",data)

func amount(i: int) -> int:
	return int(data.stats.get(str(i),0))

func count() -> int:
	var total := 0
	for i in GOALS.size():
		for level in GOALS[i][2]:
			total += int(amount(i)>=int(level))
	return total

func advance_metric(i: int,value: int) -> void:
	if value>amount(i):
		data.stats[str(i)] = value

func _start() -> void:
	ensure()
	today_fast = 0
	today_cash = 0

func _burn() -> void:
	ensure()
	advance_metric(5,amount(5)+1)
	save()

func _serve(item) -> void:
	ensure()
	var before := count()
	advance_metric(0,amount(0)+1)
	advance_metric(1,amount(1)+maxi(0,GameState.day_revenue-today_cash))
	today_cash = GameState.day_revenue
	advance_metric(2,GameState.combo)
	advance_metric(3,amount(3)+maxi(0,GameState.fast_served-today_fast))
	today_fast = GameState.fast_served
	if item and not data.foods.has(String(item.id)):
		data.foods.append(String(item.id))
	advance_metric(6,data.foods.size())
	if count()>before:
		EventBus.toast.emit("解锁成就 · 已收集 %d / 50" % count())
	save()

func _end(_stats: Dictionary) -> void:
	finished()

func finished() -> void:
	ensure()
	if GameState.orders_lost==0 and GameState.orders_done>=3:
		advance_metric(4,amount(4)+1)
	if RunMode.challenge.mode=="rush":
		advance_metric(7,int(RunMode.challenge.elapsed))
	if RunMode.challenge.mode=="flavor" and RunMode.flavor.state.life>0:
		advance_metric(8,RunMode.flavor.day())
		advance_metric(9,RunMode.flavor.state.picks.size())
	save()

func equip(slot: String, index: int) -> void:
	ensure()
	if slot in ["chef","floor"] and index>=0 and index<(CHEFS.size() if slot=="chef" else FLOORS.size()) and count()>=index*3:
		data[slot] = index
		save()

func equipped_chef() -> int:
	ensure()
	return chef_index(data.chef)


# JSON 中的整数会读成 float。旧档、旧战报和未知造型统一回到原味主厨。
static func chef_index(value: Variant) -> int:
	if (value is int or value is float) and value >= 0 and value < CHEFS.size() and value == int(value):
		return int(value)
	return 0


static func chef_frame(index: int, pose := 10) -> AtlasTexture:
	var frame := AtlasTexture.new()
	frame.atlas = chef_sheet(index)
	frame.region = Rect2(pose * 112, 0, 112, 140)
	return frame


# 只在进厨房或试动作时加载所选主厨。所有造型共用脚点和掌心坐标。
static func chef_sheet(index: int, serving := false) -> Texture2D:
	var base := "tray" if serving else "chef"
	var suffix := str(index) if index > 0 and index < CHEFS.size() else ""
	return load("res://assets/textures/clay/%s%s.png" % [base,suffix]) as Texture2D
