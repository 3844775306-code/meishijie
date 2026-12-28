extends Node
## 一局是"单机"还是"联机"。
##
## 第 48 轮把原来那三种额外玩法（冲刺 / 无尽 / 沙盒）删掉了：那三套各自带一套
## 时钟、耐心、评级和"不写存档"的例外，和现在的"多存档、联机开房"越拧越冲突。
## 现在只剩一种玩法——生涯，以及它跑在单机上还是联机房主上（后者看 Net）。
##
## 这个节点保留下来，是因为主场景、章节主题、HUD 有一批调用点仍然问它"这局是什么规则"；
## 它们的答案现在都是固定的生涯口径。

## 一天 120 秒：够跑完一条长动线，也不至于让人干等
const DAY_SECONDS := 120.0
## 客人间隔：开场 → 后段（Vector2 = [开始, 结束]）
const SPAWN_INTERVAL := Vector2(7.0, 4.0)


## 现在一律是生涯（保留这个函数是为了不改一票调用点）
func is_career() -> bool:
	return true


func title() -> String:
	if Net.is_host():
		return "生涯 · 联机"
	return "生涯"


func tagline() -> String:
	return "一间小摊，一条街，从一份薯条开始"


func day_duration() -> float:
	return DAY_SECONDS


func end_by_clock() -> bool:
	return true


func spawn_interval() -> Vector2:
	return SPAWN_INTERVAL


func patience_scale() -> float:
	return 1.0


## 卖第几天的菜：生涯就是"今天第几天"
func unlock_day() -> int:
	return GameState.day_index


func start_money() -> int:
	return 0


## 钱和料用不完（以前只有沙盒这么干，现在没有了）
func infinite() -> bool:
	return false


## 跑够几单就收摊（0 = 不按跑单结束）
func lost_limit() -> int:
	return 0