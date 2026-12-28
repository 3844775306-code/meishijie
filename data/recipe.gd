class_name Recipe
extends Resource
## 一条加工规则。
## inputs 有 1 个 = 单工序（切 / 炸 / 烤）；有多个 = 组装（顺序无关，缺一不可）。
## burn_time > 0 表示成品出炉后放置太久会焦糊——这是当前唯一的时间压力来源。

@export var inputs: Array[StringName] = []
@export var output_item: ItemDef
@export var process_time: float = 1.5
@export var burn_time: float = 0.0


func needed_count() -> int:
	return inputs.size()
