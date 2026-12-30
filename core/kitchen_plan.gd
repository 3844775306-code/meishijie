class_name KitchenPlan
extends RefCounted
## 厨房格局：同一套灶具，八种摆法，**一章一种**（玩家不自己换）。
##
## 一个格局 = 中段柜台占哪些格（`cells`）＋ 那几台"能挪的机器"放哪格（`slots`）。
## 上下两排（顾客侧第 6 行、备料第 14 行）和左右两条竖柜台是所有格局共用的，
## 所以料箱、取餐口、垃圾桶、盘子架、水槽永远在原处，变的只是中间那段路怎么绕。
##
## 格坐标一律 (col,row)：一格 64px，视口 20×15（第 49 轮窗口加高两格，全部行号 +2）。

const COLS := 20
const ROWS := 15
const TOP_ROW := 6
const BOTTOM_ROW := 14
const SIDE_ROWS := [7, 8, 9, 10, 11, 12, 13]

## 会跟着格局搬家的机器（其余台子按 main.tscn 里的原位不动）
const MOVABLE := [
	"CuttingBoard", "Toaster", "Wok", "RiceCooker",
	"Fryer", "Fryer2", "IceCreamMachine", "Grill", "DrinkMachine", "Assemble",
]

## 八种格局。key 存进存档，别随便改。
const PLANS := {
	&"straight": {
		"id": &"straight",
		"name": "直通岛",
		"desc": "中间一条横岛：取料、加工、出餐一条直线，最好上手。",
		"cells": [
			Vector2i(7, 10), Vector2i(8, 10), Vector2i(9, 10),
			Vector2i(10, 10), Vector2i(11, 10), Vector2i(12, 10),
		],
		"slots": {
			"Wok": Vector2i(7, 10), "CuttingBoard": Vector2i(8, 10), "Toaster": Vector2i(9, 10),
			"RiceCooker": Vector2i(12, 10),
			"Fryer": Vector2i(0, 8), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(0, 11),
			"Grill": Vector2i(19, 8), "DrinkMachine": Vector2i(19, 10), "Assemble": Vector2i(19, 11),
		},
	},
	&"twin": {
		"id": &"twin",
		"name": "双岛",
		"desc": "两座小岛错开：切烤在一头、炸煮在另一头，中间留出走道。",
		"cells": [
			Vector2i(3, 8), Vector2i(4, 8), Vector2i(5, 8), Vector2i(6, 8),
			Vector2i(10, 12), Vector2i(11, 12), Vector2i(12, 12), Vector2i(13, 12),
		],
		"slots": {
			"CuttingBoard": Vector2i(6, 8), "Toaster": Vector2i(5, 8),
			"Wok": Vector2i(11, 12), "RiceCooker": Vector2i(12, 12),
			"Fryer": Vector2i(0, 8), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(0, 11),
			"Grill": Vector2i(19, 8), "DrinkMachine": Vector2i(19, 10), "Assemble": Vector2i(19, 11),
		},
	},
	&"cross": {
		"id": &"cross",
		"name": "十字岛",
		"desc": "一横一竖交叉在中场：横的干活、竖的挡路，走位变成绕十字。",
		"cells": [
			Vector2i(4, 10), Vector2i(5, 10), Vector2i(6, 10), Vector2i(7, 10), Vector2i(8, 10),
			Vector2i(9, 10), Vector2i(10, 10), Vector2i(11, 10), Vector2i(12, 10), Vector2i(13, 10),
			Vector2i(14, 10), Vector2i(15, 10),
			Vector2i(9, 9), Vector2i(9, 11), Vector2i(9, 12),
		],
		"slots": {
			"Wok": Vector2i(6, 10), "CuttingBoard": Vector2i(7, 10), "Toaster": Vector2i(8, 10),
			"RiceCooker": Vector2i(11, 10), "Fryer": Vector2i(0, 8), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(0, 11),
			"Grill": Vector2i(19, 8), "DrinkMachine": Vector2i(19, 10), "Assemble": Vector2i(19, 11),
		},
	},
	&"ring": {
		"id": &"ring",
		"name": "回廊",
		"desc": "回字形长台，南北各留出入口，内外两条动线。",
		"cells": [
			Vector2i(5, 8), Vector2i(6, 8),
			Vector2i(12, 8), Vector2i(13, 8), Vector2i(14, 8),
			Vector2i(5, 12), Vector2i(6, 12), Vector2i(7, 12),
			Vector2i(11, 12), Vector2i(12, 12), Vector2i(13, 12), Vector2i(14, 12),
			Vector2i(5, 9), Vector2i(5, 10), Vector2i(5, 11),
			Vector2i(14, 9), Vector2i(14, 10), Vector2i(14, 11),
		],
		"slots": {
			"CuttingBoard": Vector2i(6, 8), "Toaster": Vector2i(7, 12), "Wok": Vector2i(12, 8),
			"RiceCooker": Vector2i(13, 8), "Fryer": Vector2i(5, 10), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(5, 11),
			"Grill": Vector2i(14, 10), "DrinkMachine": Vector2i(19, 10), "Assemble": Vector2i(14, 11),
		},
	},
	&"islets": {
		"id": &"islets",
		"name": "三小岛",
		"desc": "三座小岛斜着排：跑动最多，投掷最省事，熟手用。",
		"cells": [
			Vector2i(4, 8), Vector2i(5, 8), Vector2i(6, 8),
			Vector2i(9, 10), Vector2i(10, 10), Vector2i(11, 10),
			Vector2i(14, 12), Vector2i(15, 12), Vector2i(16, 12),
		],
		"slots": {
			"CuttingBoard": Vector2i(4, 8), "Toaster": Vector2i(5, 8),
			"Wok": Vector2i(9, 10), "RiceCooker": Vector2i(10, 10),
			"Assemble": Vector2i(16, 12),
			"Fryer": Vector2i(0, 8), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(0, 11),
			"Grill": Vector2i(19, 8), "DrinkMachine": Vector2i(19, 10),
		},
	},
	&"stair": {
		"id": &"stair",
		"name": "阶梯",
		"desc": "三级台阶一段比一段低：工序顺着台阶往下走，动线是斜的。",
		"cells": [
			Vector2i(4, 8), Vector2i(5, 8), Vector2i(6, 8),
			Vector2i(9, 9), Vector2i(10, 9), Vector2i(11, 9),
			Vector2i(13, 10), Vector2i(14, 10), Vector2i(15, 10),
		],
		"slots": {
			"CuttingBoard": Vector2i(5, 8), "Toaster": Vector2i(6, 8),
			"Wok": Vector2i(9, 9), "RiceCooker": Vector2i(10, 9),
			"Fryer": Vector2i(0, 8), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(0, 11),
			"Grill": Vector2i(19, 8), "DrinkMachine": Vector2i(19, 10), "Assemble": Vector2i(19, 11),
		},
	},
	&"lane": {
		"id": &"lane",
		"name": "双直道",
		"desc": "两条错开的横道各管一段：一头备料、一头出品，中间那条空走廊全靠跑。",
		"cells": [
			Vector2i(4, 9), Vector2i(5, 9), Vector2i(6, 9), Vector2i(7, 9),
			Vector2i(12, 11), Vector2i(13, 11), Vector2i(14, 11), Vector2i(15, 11),
		],
		"slots": {
			"CuttingBoard": Vector2i(4, 9), "Toaster": Vector2i(5, 9), "Wok": Vector2i(6, 9),
			"RiceCooker": Vector2i(14, 11),
			"Fryer": Vector2i(0, 8), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(0, 11),
			"Grill": Vector2i(19, 8), "DrinkMachine": Vector2i(19, 10), "Assemble": Vector2i(19, 11),
		},
	},
	&"pillars": {
		"id": &"pillars",
		"name": "三墩",
		"desc": "三座两格见方的墩子隔在中场：四面都能站人，隔着墩子投最省事。",
		"cells": [
			Vector2i(5, 9), Vector2i(6, 9), Vector2i(5, 10), Vector2i(6, 10),
			Vector2i(10, 9), Vector2i(11, 9), Vector2i(10, 10), Vector2i(11, 10),
			Vector2i(15, 9), Vector2i(16, 9), Vector2i(15, 10), Vector2i(16, 10),
		],
		"slots": {
			"CuttingBoard": Vector2i(5, 9), "Toaster": Vector2i(6, 9),
			"Wok": Vector2i(10, 9), "RiceCooker": Vector2i(11, 9),
			"Fryer": Vector2i(0, 8), "IceCreamMachine": Vector2i(0, 10), "Fryer2": Vector2i(0, 11),
			"Grill": Vector2i(19, 8), "DrinkMachine": Vector2i(19, 10), "Assemble": Vector2i(19, 11),
		},
	},
}

const ORDER := [
	&"straight", &"twin", &"cross", &"stair", &"lane", &"ring", &"pillars", &"islets",
]

## 一章一种，按"动线越来越绕"排：第 1 章最好上手，第 8 章跑动最多。
## 改这张表等于改整条生涯线的手感，别在别处再写一份。
const CHAPTER_PLANS := [
	&"straight", &"twin", &"cross", &"stair", &"lane", &"ring", &"pillars", &"islets",
]


## 第 n 章（1 起）的厨房格局；章号越界就夹紧到两端
static func for_chapter(n: int) -> StringName:
	return CHAPTER_PLANS[clampi(n, 1, CHAPTER_PLANS.size()) - 1]


static var journeys: Array = JSON.parse_string(FileAccess.get_file_as_string("res://core/voyages.json"))
static var special := {}
static var closed := {}
static var terrain := {}

static func voyage(index: int) -> StringName:
	if index<0 or index>=journeys.size(): return &""
	var key := StringName("trip%d"%index)
	if special.has(key): return key
	var spec: Dictionary = journeys[index]
	var positions := {"C":"CuttingBoard","T":"Toaster","W":"Wok","R":"RiceCooker","A":"Tray","B":"Tray2"}
	var layout := {"name":spec.title,"desc":spec.hint,"cells":[],"slots":PLANS[&"straight"].slots.duplicate()}
	terrain[key] = {}
	for y in 7:
		for x in 18:
			var tile: String = spec.grid[y][x]
			if tile==".": continue
			var cell := Vector2i(x+1,y+7)
			terrain[key][cell] = tile
			if tile=="#" or positions.has(tile):
				layout.cells.append(cell)
			if positions.has(tile):
				layout.slots[positions[tile]] = cell
	special[key] = layout
	return key

static func has_plan(id: StringName) -> bool:
	return PLANS.has(id) or special.has(id)


static func plan(id: StringName) -> Dictionary:
	return special.get(id,PLANS.get(id, PLANS[&"straight"]))


static func plan_name(id: StringName) -> String:
	return String(plan(id)["name"])


static func plan_desc(id: StringName) -> String:
	return String(plan(id)["desc"])


## 这个格局的中段格子（不含上下两排与左右竖柜）
static func cells(id: StringName) -> Array:
	return plan(id)["cells"]


static func slots(id: StringName) -> Dictionary:
	return plan(id)["slots"]


## 某一格是不是柜台（上下两排 + 左右竖柜 + 这个格局的中段）
static func is_counter(cell: Vector2i, id: StringName = &"straight") -> bool:
	if cell.x < 0 or cell.x >= COLS or cell.y < 0 or cell.y >= ROWS:
		return false
	if cell.y == TOP_ROW or cell.y == BOTTOM_ROW:
		return true
	if cell.x == 0 or cell.x == COLS - 1:
		return SIDE_ROWS.has(cell.y)
	return cells(id).has(cell)


## 顶上那排是顾客站的台面：能看能放餐，但不许把灶具摆过去
static func is_top_row(cell: Vector2i) -> bool:
	return cell.y <= TOP_ROW


## 整张场上该有柜台的全部格子（islands 建块用）
## 左右两条竖柜都要铺满——少铺一边，那一侧的机器就像直接摆在地板上
static func all_cells(id: StringName) -> Array:
	var out: Array = []
	for c in COLS:
		out.append(Vector2i(c, TOP_ROW))
	for r in SIDE_ROWS:
		out.append(Vector2i(0, r))
		out.append(Vector2i(COLS - 1, r))
	for c in cells(id):
		out.append(c)
	for c in COLS:
		out.append(Vector2i(c, BOTTOM_ROW))
	return out


## 分区日门洞只供穿行。机位需要至少一个可以站人的相邻格。
const DIVIDER := 9
const PORTAL_ROW := 8
const STEPS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]


static func walkable(cell: Vector2i, id: StringName, split := false, gate_open := false) -> bool:
	if cell.x < 1 or cell.x >= COLS - 1 or cell.y <= TOP_ROW or cell.y >= BOTTOM_ROW:
		return false
	if split and cell.x == DIVIDER and not (gate_open and cell.y == PORTAL_ROW):
		return false
	if terrain.has(id) and (terrain[id].get(cell)=="~" or closed.has(cell)):
		return false
	return not is_counter(cell, id)


static func usable(cell: Vector2i, id: StringName, split := false) -> bool:
	if is_top_row(cell) or not is_counter(cell, id):
		return false
	for step in STEPS:
		if walkable(cell + step, id, split):
			return true
	return false


## 老存档可能停在新柜台里面。合法坐标保持原样，包括走道中途的非格心位置。
static func safe_position(pos: Vector2, id: StringName, split: bool) -> Vector2:
	var overlap := false
	for x in [pos.x - 12.99, pos.x + 12.99]:
		for y in [pos.y - 12.99, pos.y + 12.99]:
			if not walkable(Vector2i(floori(x / 64.0), floori(y / 64.0)), id, split):
				overlap = true
	if not overlap:
		return pos
	var best := INF
	var result := pos
	for y in range(TOP_ROW + 1, BOTTOM_ROW):
		for x in range(1, COLS - 1):
			if not walkable(Vector2i(x, y), id, split):
				continue
			var center := Vector2(x * 64 + 32, y * 64 + 32)
			var dist := pos.distance_squared_to(center)
			if dist < best:
				result = center
				best = dist
	return result
