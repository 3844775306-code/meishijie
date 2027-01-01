extends Node
## 临时挑战和云会话随场景保留，回主菜单后只重置挑战。
var campaign := preload("res://core/campaign/passport.gd").new()
var flavor := preload("res://core/flavor.gd").new()
var album := preload("res://core/album.gd").new()
var arena := preload("res://core/arena.gd").new()
var cloud := preload("res://core/street_cloud.gd").new()
var challenge := preload("res://core/street_round.gd").new()
var live_book := preload("res://core/live_book.gd").new()
var releases := preload("res://core/releases.gd").new()

func _ready() -> void:
	add_child(releases)
	add_child(live_book)
	add_child(cloud)
	add_child(arena)
	album.connect_events()

## 旧营业断点的时长。新营业日由 main._plan_shift 按单量设置。
const DAY_SECONDS := 120.0
## 客人间隔：开场 → 后段（Vector2 = [开始, 结束]）
const SPAWN_INTERVAL := Vector2(7.0, 4.0)



# 只在本地非计分环境启用。联网、冲榜、每日和无尽使用统一速度。
func specialist() -> int:
	if Net.is_online() or not challenge.ticket.is_empty(): return -1
	if challenge.mode not in ["","flavor"]: return -1
	return album.equipped_chef()


func is_career() -> bool:
	return challenge.mode.is_empty()


func title() -> String:
	if challenge.mode=="tour" and challenge.trip>=0:
		return KitchenPlan.journeys[challenge.trip].title
	if challenge.mode=="arena":
		return "厨房大乱斗" if arena.kind=="brawl" else "厨神对决"
	if challenge.mode == "flavor":
		return "百味第%d天" % flavor.day()
	if not is_career():
		return "每日挑战" if challenge.mode == "daily" else "无尽晚高峰"
	if Net.is_host():
		return "生涯 · 联机"
	return "生涯"


func tagline() -> String:
	return "一间小摊，一条街，从一份薯条开始"


func day_duration() -> float:
	if challenge.mode=="tour": return challenge.deadline
	if challenge.mode=="arena":
		return 120.0
	if challenge.mode == "flavor":
		return flavor.duration()
	return DAY_SECONDS if is_career() else 180.0


func end_by_clock() -> bool:
	return challenge.mode != "rush"


func spawn_interval() -> Vector2:
	return SPAWN_INTERVAL


func patience_scale() -> float:
	return 1.0


## 卖第几天的菜：生涯就是"今天第几天"
func unlock_day() -> int:
	return GameState.day_index


func start_money() -> int:
	return 0


## 挑战局保持补货。
func infinite() -> bool:
	return not is_career()


## 跑够几单就收摊（0 = 不按跑单结束）
func lost_limit() -> int:
	return 0
