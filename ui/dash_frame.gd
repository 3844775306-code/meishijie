extends Control
## 一条虚线边框（第 46 轮 ⑦）
##
## Godot 的 StyleBoxFlat 只画实线边，而"这张还没买"要一眼和"已经装好"分开，
## 所以这里用 draw_dashed_line 自己描一圈虚线，盖在卡片外沿内侧。

var color := Color(0.66, 0.59, 0.50, 0.72)
var dash := 7.0
var width := 1.5
var radius_inset := 2.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var a := Vector2(radius_inset, radius_inset)
	var b := size - Vector2(radius_inset, radius_inset)
	if b.x <= a.x or b.y <= a.y:
		return
	draw_dashed_line(Vector2(a.x, a.y), Vector2(b.x, a.y), color, width, dash)
	draw_dashed_line(Vector2(b.x, a.y), Vector2(b.x, b.y), color, width, dash)
	draw_dashed_line(Vector2(b.x, b.y), Vector2(a.x, b.y), color, width, dash)
	draw_dashed_line(Vector2(a.x, b.y), Vector2(a.x, a.y), color, width, dash)