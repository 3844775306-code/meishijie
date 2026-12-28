extends Node2D
## 依照真实的柜台轮廓投影。相邻格共用台面，只在外缘画接触影。
const CELL := 64.0
const INK := Color(0.26, 0.10, 0.045)


func refresh() -> void:
	queue_redraw()


func _draw() -> void:
	var host := get_parent()
	var cells: Array = KitchenPlan.all_cells(host.plan_id())
	cells.append_array(host.outer_cells())
	var known := {}
	for cell in cells:
		known[cell] = true
	for cell in cells:
		var corner := Vector2(cell) * CELL
		var down := not known.has(cell + Vector2i.DOWN)
		var left := not known.has(cell + Vector2i.LEFT)
		var right := not known.has(cell + Vector2i.RIGHT)
		for i in 8:
			var falloff := pow(1.0 - i / 8.0, 2)
			if down:
				draw_rect(Rect2(corner + Vector2(i, CELL - 3 + 3 * i), Vector2(CELL, 3)), Color(INK, 0.38 * falloff))
			if right:
				draw_rect(Rect2(corner + Vector2(CELL + 2 * i, i), Vector2(2, CELL)), Color(INK, 0.23 * falloff))
			if left:
				draw_rect(Rect2(corner - Vector2(i + 1, 0), Vector2(1, CELL)), Color(INK, 0.12 * falloff))
