extends Button
## 美术与点击分开。热区沿垂直方向向下延伸，横向由各自的槽位保证。
var hit_height := 0.0
var hit_top := 0.0


func hit_rect() -> Rect2:
	return Rect2(0, -hit_top, size.x, maxf(hit_height, size.y + hit_top))


func _has_point(point: Vector2) -> bool:
	return hit_rect().has_point(point)
