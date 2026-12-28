class_name ItemDef
extends Resource
## 物品定义（原料 / 中间态 / 成品共用一张表）。
## 成品 price > 0，会被订单系统自动收进菜单。

@export var id: StringName = &""
@export var display_name: String = ""
@export var color: Color = Color.WHITE
@export var price: int = 0
## 顾客对这一单额外愿意等的秒数（工序越长给得越多）
@export var patience_bonus: float = 0.0
## 图标（空着就退回用 color 画色块）
@export var icon: Texture2D
## 原料进价（每个）。0 = 不进这个货（中间态和成品都是 0）
@export var cost: int = 0
## 一次进货多少份
@export var crate_size: int = 10
## 这件东西端出去必须先装盘（生汉堡就是这种：得先去盘子架换盘装版）
@export var needs_plate: bool = false
## 这件东西已经装在盘子里了（端完会在出餐台留一只脏盘）
@export var on_plate: bool = false


## 定制小吃才有独立小票，公共模板永远保持空白。托盘、员工和联机传菜都带着它。
var serving: Dictionary = {}


func matches_order(request: Dictionary) -> bool:
	if serving.is_empty() or request.is_empty():
		return true
	var picks: Dictionary = serving.get("order", {})
	for key in request:
		if not picks.has(key) or picks[key].size() != request[key].size():
			return false
		for value in request[key]:
			if not picks[key].has(value):
				return false
	return true


func serving_label() -> String:
	var parts: Array[String] = []
	for picks in serving.get("order", {}).values():
		parts.append("、".join(picks))
	return " · ".join(parts)


## 一箱多少钱
func crate_price() -> int:
	return cost * crate_size


## 是不是要花钱进的原料
func is_ingredient() -> bool:
	return cost > 0
