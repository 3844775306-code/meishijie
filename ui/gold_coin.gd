extends Control
## 收钱时从柜台飞向顶栏的一枚金币（第 46 轮 ⑥）。
## 纯自绘：外圈暗金压底、里圈亮金、左上一点高光，32px 大小在深色和奶油底上都看得清。

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	draw_circle(c, r, Color(0.70, 0.44, 0.10, 0.55))
	draw_circle(c - Vector2(0, 1.5), r * 0.90, Color(0.93, 0.62, 0.16, 1.0))
	draw_circle(c - Vector2(0, 1.5), r * 0.70, Color(1.0, 0.82, 0.36, 1.0))
	draw_circle(c - Vector2(r * 0.26, r * 0.30), r * 0.20, Color(1.0, 0.96, 0.84, 0.85))