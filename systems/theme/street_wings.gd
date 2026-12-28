extends Node2D
## 仅延展厨房地面、两侧柜台和摆件。街景由整张长图覆盖。
const BLOCK := 64
var decor := SideDecor.new()
const GROUT := Color(1, 0.94, 0.83, 0.027)
var chapter := 0
var columns := 0
var _floor_rect: Rect2


func _ready() -> void:
	add_child(decor)
	var theme = get_parent().get_node("Theme")
	theme.applied.connect(_dress)
	ScreenFit.changed.connect(_fit)
	_dress(theme.chapter)


func _dress(index: int) -> void:
	chapter = index
	_fit()


func _fit() -> void:
	var bounds := ScreenFit.world_bounds()
	var extra := maxf(-bounds.position.x, bounds.end.x - ScreenFit.BASE.x)
	columns = maxi(0, ceili((extra - 0.01) / BLOCK))
	get_parent().get_node("Islands").extend_counters(columns)
	# 同一张地板延伸到整个窗口，起点移动整块纹理，原厨房的木纹不漂移。
	var floor_node: TextureRect = get_parent().get_node("Floor")
	var tile := floor_node.texture.get_size()
	var origin := (bounds.position / tile).floor() * tile
	_floor_rect = Rect2(origin, (bounds.end - origin).ceil())
	floor_node.position = origin
	floor_node.size = _floor_rect.size
	decor.visible = columns > 0
	queue_redraw()


func _draw() -> void:
	for x in range(int(_floor_rect.position.x), ceili(_floor_rect.end.x), BLOCK):
		draw_rect(Rect2(x, _floor_rect.position.y, 1, _floor_rect.size.y), GROUT)
	for y in range(int(_floor_rect.position.y) + BLOCK, ceili(_floor_rect.end.y), BLOCK):
		draw_rect(Rect2(_floor_rect.position.x, y, _floor_rect.size.x, 1), GROUT)


# 只在厨房两侧的空地绘制，不占用工位、导航或输入。
class SideDecor extends Node2D:
	const ART := preload("res://assets/textures/kitchen_decor.png")
	var elapsed := 0.0
	var still := false

	func _process(delta: float) -> void:
		if not visible or (still and Settings.low_motion):
			return
		still = Settings.low_motion
		var previous := elapsed
		elapsed += delta
		if still or int(previous * 20) != int(elapsed * 20):
			queue_redraw()

	func _piece(index: int, center: Vector2, width: float, angle := 0.0) -> void:
		var cell := ART.get_size() * 0.5
		var source := Rect2(Vector2(index % 2, index >> 1) * cell, cell)
		var extent := cell * (width / cell.x)
		var base := center + Vector2(0, extent.y * 0.39)
		draw_set_transform(base, 0, Vector2(1, 0.18))
		for i in 5:
			draw_circle(Vector2.ZERO, width * (0.44 - i * 0.04), Color(0.15, 0.06, 0.02, 0.065))
		draw_set_transform(base, angle)
		draw_texture_rect_region(ART, Rect2(center - base - extent * 0.5, extent), source)
		draw_set_transform(Vector2.ZERO)

	func _draw() -> void:
		var sway := 0.0 if still else sin(elapsed * 1.6) * 0.018
		_piece(2, Vector2(-234, 521), 148, sway)
		_piece(0, Vector2(-109, 565), 206)
		_piece(3, Vector2(-285, 633), 140)
		_piece(1, Vector2(1395, 569), 222)
		_piece(2, Vector2(1524, 606), 156, -sway)
		if still:
			return
		for i in 3:
			var points := PackedVector2Array()
			for j in 12:
				var x := 1357 + i * 9 + sin(elapsed * 2.2 + j * 0.48 + i) * 3
				points.append(Vector2(x, 505 - j * 3))
			draw_polyline(points, Color(1, 0.97, 0.88, 0.28 + 0.1 * sin(elapsed * 2 + i)), 2, true)
