extends Node2D
## 章节主题：一章一整套"街景 + 地砖 + 柜台"。
##
## 八章（见 设计_玩法大纲.md），每章 6 天：① 路边小摊（1–6）② 租下隔壁（7–12）
## ③ 午市高峰（13–18）④ 夜市（19–24）⑤ 一条街（25–30）
## ⑥ 老巷深处（31–36）⑦ 美食节（37–42）⑧ 老字号（43–48）。
## 换章时不重建关卡，只换三样东西：顾客背后的街景横幅、地砖贴图、柜台（台面+柜门）贴图。
## 地砖与柜台贴图由 tools/atelier/bake.cjs 按章渲染，都是 64 格对齐的。
##
signal applied(index: int)

const STREET_W := 1280.0
## 街景横幅高度：第 49 轮窗口加高两格（832 → 960），街景跟着长到 384，
## 顾客和需求气泡整体下移一截，右上角的任务卡不再压到气泡
const STREET_H := 384.0
## 一章几天：改这个数就把整条生涯线拉长/缩短（chapter_of / 天数上限都读它）
const DAYS_PER_CHAPTER := 6

# 路沿下边缘在世界坐标 y=303，顾客站在 y=366，厨房从 y=384 开始。
const CURB_Y := 303.0
const STREET_SCALE := 1.15
## 原图路沿暗线的下边缘，按章节编号索引。
const CURBS := [0, 498, 498, 499, 500, 498, 499, 498, 498]
const STREETS := [
	"",
	"res://assets/textures/panorama_ch1.png",
	"res://assets/textures/panorama_ch2.png",
	"res://assets/textures/panorama_ch3.png",
	"res://assets/textures/panorama_ch4.png",
	"res://assets/textures/panorama_ch5.png",
	"res://assets/textures/panorama_ch6.png",
	"res://assets/textures/panorama_ch7.png",
	"res://assets/textures/panorama_ch8.png",
]

## name / 地砖 / 柜台（带柜门）/ 台面（不带柜门）
const CHAPTERS := [
	{"name": "路边小摊", "floor": "res://assets/textures/clay/floor_ch1.png",
		"block": "res://assets/textures/clay/block_ch1.png",
		"side": "res://assets/textures/clay/blockside_ch1.png"},
	{"name": "租下隔壁", "floor": "res://assets/textures/clay/floor_ch2.png",
		"block": "res://assets/textures/clay/block_ch2.png",
		"side": "res://assets/textures/clay/blockside_ch2.png"},
	{"name": "午市高峰", "floor": "res://assets/textures/clay/floor_ch3.png",
		"block": "res://assets/textures/clay/block_ch3.png",
		"side": "res://assets/textures/clay/blockside_ch3.png"},
	{"name": "夜市", "floor": "res://assets/textures/clay/floor_ch4.png",
		"block": "res://assets/textures/clay/block_ch4.png",
		"side": "res://assets/textures/clay/blockside_ch4.png"},
	{"name": "一条街", "floor": "res://assets/textures/clay/floor_ch5.png",
		"block": "res://assets/textures/clay/block_ch5.png",
		"side": "res://assets/textures/clay/blockside_ch5.png"},
	{"name": "老巷深处", "floor": "res://assets/textures/clay/floor_ch6.png",
		"block": "res://assets/textures/clay/block_ch6.png",
		"side": "res://assets/textures/clay/blockside_ch6.png"},
	{"name": "美食节", "floor": "res://assets/textures/clay/floor_ch7.png",
		"block": "res://assets/textures/clay/block_ch7.png",
		"side": "res://assets/textures/clay/blockside_ch7.png"},
	{"name": "老字号", "floor": "res://assets/textures/clay/floor_ch8.png",
		"block": "res://assets/textures/clay/block_ch8.png",
		"side": "res://assets/textures/clay/blockside_ch8.png"},
]

## 每章的"街坊脾气"：三章以后不再只是换皮，节奏也要变。
## spawn = 客人来的间隔倍数（<1 更挤）；patience = 耐心倍数；pay = 出餐进账倍数。
## ⑥ 老巷：人稀、客慢、给钱痛快；⑦ 美食节：人挤人、量大价薄；⑧ 老字号：客少而贵。
const TUNING := [
	{"spawn": 1.00, "patience": 1.00, "pay": 1.00},
	{"spawn": 0.96, "patience": 1.00, "pay": 1.00},
	{"spawn": 0.90, "patience": 0.95, "pay": 1.02},
	{"spawn": 0.88, "patience": 0.92, "pay": 1.05},
	{"spawn": 0.85, "patience": 0.90, "pay": 1.08},
	{"spawn": 1.10, "patience": 1.12, "pay": 1.22},
	{"spawn": 0.74, "patience": 0.84, "pay": 0.92},
	{"spawn": 0.80, "patience": 0.88, "pay": 1.30},
]

var chapter := 1
var _street: Sprite2D
var _floor: TextureRect
var _islands: Node2D


func _ready() -> void:
	_floor = get_parent().get_node_or_null("Floor") as TextureRect
	_islands = get_parent().get_node_or_null("Islands") as Node2D
	refresh()
	# 等主场景装好再创建兄弟节点。若这一帧已经重开，旧场景不会留下游离节点。
	_mount_street.call_deferred()


func _mount_street() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var main = get_parent()
	if RunMode.challenge.trip in [2,5,11] and main.get("voyage"):
		var layer := preload("res://systems/theme/voyage_view.gd").new()
		layer.name = "VoyageView"
		main.add_child(layer)
		main.move_child(layer,main.get_node("StreetWings").get_index()+1)
	else:
		_build_street()
	_build_light()


## 厨房光：白天一道斜向暖光、夜市压暗开灯池。换章由 kitchen_light.gd 自己跟着 chapter 走。
func _build_light() -> void:
	var main := get_parent()
	if main == null or main.get_node_or_null("KitchenLight") != null:
		return
	var l := Node2D.new()
	l.name = "KitchenLight"
	l.set_script(preload("res://systems/theme/kitchen_light.gd"))
	main.add_child(l)


## 中景摆件已按用户要求整批撤掉：厨房里不留任何纯装饰物，视线落点交给工位和客人。
## （`systems/theme/mid_props.gd` 一并删除。）


## 第几章：按天数走（1–6、7–12…），八章到头就停在第八章
static func chapter_of(day_index: int) -> int:
	return clampi((maxi(day_index, 1) - 1) / DAYS_PER_CHAPTER + 1, 1, CHAPTERS.size())


## 生涯一共几天：八章 × 六天 = 第 48 天之后不再换章（但日子照过）
static func last_day() -> int:
	return DAYS_PER_CHAPTER * CHAPTERS.size()


## 这一章的节奏修饰（按章号，1 起）
static func tuning(n: int) -> Dictionary:
	return TUNING[clampi(n, 1, TUNING.size()) - 1]


## 换章那天开门时的一句话，讲清这一章的"街坊规矩"
static func flavor(n: int) -> String:
	match n:
		2:
			return "客人多了，菜单也更长了"
		3:
			return "午市人挤人，手脚要快"
		4:
			return "夜市熬人，客人等不久"
		5:
			return "整条街都是你的客人"
		6:
			return "老巷人稀，客慢，但给钱痛快"
		7:
			return "美食节人山人海，薄利多销"
		8:
			return "老字号门面，一单顶三单"
	return ""


## 今天这一章的节奏修饰
static func tuning_now() -> Dictionary:
	return tuning(chapter_of(GameState.day_index))


func chapter_name() -> String:
	return CHAPTERS[chapter - 1]["name"]


func label() -> String:
	return "第 %d 章 · %s" % [chapter, chapter_name()]


## 开局 / 换天之后调一次
func refresh() -> void:
	if RunMode.challenge.trip>=0:
		apply(int(KitchenPlan.journeys[RunMode.challenge.trip].theme))
	else:
		apply(chapter_of(GameState.day_index))


## 截图用：把章节钉死，不看天数
func debug_chapter(n: int) -> void:
	apply(clampi(n, 1, CHAPTERS.size()))


## 真正的换景：街景 + 地砖 + 柜台，三样一起换
func apply(n: int) -> void:
	chapter = clampi(n, 1, CHAPTERS.size())
	RunMode.album.ensure()
	var skin := clampi(int(RunMode.album.data.floor),0,4)
	var cfg: Dictionary = CHAPTERS[chapter-1 if skin==0 else [0,0,5,2,6][skin]]

	if _floor:
		var ft := _tex(cfg["floor"])
		if ft:
			_floor.texture = ft
		# 贴图自带颜色，这里只压一点"室内光"的暗，别让它亮过道具
		_floor.modulate = Color(0.90, 0.88, 0.85)

	if _islands:
		_islands.modulate = Color(1, 1, 1, 1)
		if _islands.has_method("set_chapter_textures"):
			_islands.set_chapter_textures(_tex(cfg["block"]), _tex(cfg["side"]))

	var split = get_parent().get_node_or_null("Split")
	if split and split.has_method("set_counter_tint"):
		split.set_counter_tint(Color(1, 1, 1, 1))
	if split and split.has_method("set_counter_texture"):
		split.set_counter_texture(_tex(cfg["side"]))

	if _street:
		_street.texture = _street_texture()
		_street.visible = _street.texture != null
		_fit_street()
	applied.emit(chapter)


func _tex(path: String) -> Texture2D:
	if path == "" or not ResourceLoader.exists(path):
		return null
	# 由当前节点持有贴图，换章后不在字典中额外保留历章的大图。
	return load(path)


func _street_texture() -> Texture2D:
	return _tex(STREETS[chapter])


# ---------------------------------------------------------------- 街景横幅

func _build_street() -> void:
	var main := get_parent()
	if main == null:
		return
	_street = Sprite2D.new()
	_street.name = "StreetBackdrop"
	_street.centered = true
	_street.position = Vector2(STREET_W * 0.5, STREET_H * 0.5)
	_street.texture = _street_texture()
	_street.visible = _street.texture != null
	_street.add_child(_haze_sprite())
	ScreenFit.changed.connect(_fit_street)
	_fit_street()
	main.add_child(_street)
	# 地板、两翼、中央街景及通栏薄雾、动态窗景、柜台，按此顺序合成。
	main.move_child(_street, main.get_node("StreetWings").get_index() + 1)
	_build_street_live()


## 天气与环境光单独合成，避免继承街景的缩放。
func _build_street_live() -> void:
	var main := get_parent()
	if main == null or main.get_node_or_null("StreetLive") != null:
		return
	var l := Node2D.new()
	l.name = "StreetLive"
	l.set_script(preload("res://systems/theme/street_live.gd"))
	main.add_child(l)
	main.move_child(l, _street.get_index() + 1)


## 压在街景上的一层"空气"：顶上一点暖雾把店铺推远，底下压一道接地阴影，
## 好让这条街看着是厨房外面的一块景，而不是贴上来的一张照片。
func _fit_street() -> void:
	var bounds := ScreenFit.world_bounds()
	if not _street.texture:
		return
	# 全章共用一张连续画面。窄屏只裁两端，超过原图覆盖宽度才延展。
	var span := float(_street.texture.get_width())
	var half := maxf(_street.position.x - bounds.position.x, bounds.end.x - _street.position.x)
	_street.region_enabled = true
	_street.region_rect = Rect2(0, CURBS[chapter] - CURB_Y, span, STREET_H)
	_street.scale = Vector2(maxf(STREET_SCALE, 2 * half / span), 1)
	var haze := _street.get_node("Haze") as Sprite2D
	haze.position.x = (bounds.get_center().x - _street.position.x) / _street.scale.x
	haze.scale.x = bounds.size.x / (_street.scale.x * haze.texture.get_width())


func _haze_sprite() -> Sprite2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([
		Color(1.0, 0.96, 0.90, 0.12),
		Color(1.0, 1.0, 1.0, 0.0),
		Color(0.14, 0.10, 0.08, 0.24),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 8
	t.height = 384
	t.fill = GradientTexture2D.FILL_LINEAR
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	var s := Sprite2D.new()
	s.name = "Haze"
	s.texture = t
	s.scale = Vector2(240.0, 1.0)      # 8 × 240 = 1920，正好铺满街景
	return s
