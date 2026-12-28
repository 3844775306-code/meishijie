extends Control
## 招牌、店主与柜台共用同一透视。按招牌及人物的画面坐标取景。
const STALL := preload("res://assets/textures/home_stall.png")
var _dest := Rect2()
var _effects := Node2D.new()
var _t := 0.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_effects)
	_effects.draw.connect(_vapor)


func arrange(area: Rect2, stack: bool) -> void:
	var view := get_viewport_rect().size
	if stack:
		var height := maxf(area.end.y + 42 * ScreenFit.unit, view.x * 0.89)
		_dest = Rect2(view.x * 0.5 - height * 0.55, 0, height * STALL.get_size().aspect(), height)
	else:
		# 窄窗口从两边裁去街道，左侧店名字样与右侧手账之间保留间距。
		var h := maxf(view.y, view.x / 2.46)
		var width := maxf(view.x, minf(h * STALL.get_size().aspect(), area.end.x * 2.32))
		var x := clampf(area.end.x - width * 0.49, view.x - width, 0)
		_dest = Rect2(x, (view.y - h) * 0.34, width, h)
	_effects.position = _dest.position
	_effects.scale = _dest.size / STALL.get_size()
	_effects.visible = not Settings.low_motion
	set_process(_effects.visible)
	queue_redraw()


func _draw() -> void:
	if not _dest.has_area():
		return
	# 竖屏手账下方延续柜台的木纹。
	if _dest.end.y < size.y:
		draw_texture_rect_region(STALL, Rect2(0, _dest.end.y - 1, size.x, size.y - _dest.end.y + 1),
			Rect2(310, 765, 496, 71))
	draw_texture_rect(STALL, _dest, false)


func _process(delta: float) -> void:
	var prev := _t
	_t += delta
	if int(_t * 20) != int(prev * 20):
		_effects.queue_redraw()


func _vapor() -> void:
	for origin in [Vector2(289, 457), Vector2(538, 592)]:
		for i in 3:
			var age := fmod(_t * 0.45 + i / 3.0, 1.0)
			var points := PackedVector2Array()
			for j in 14:
				points.append(origin + Vector2((i - 1) * 26 + sin(j * 0.45 + age * TAU) * 7, -age * 68 - j * 3))
			_effects.draw_polyline(points, Color(1, 0.98, 0.89, 0.5 * sin(age * PI)), 5.0, true)
	for lantern in [Vector2(195, 384), Vector2(802, 386)]:
		for i in 5:
			_effects.draw_circle(lantern, 54 - i * 7, Color(1, 0.86, 0.36, 0.035 + 0.023 * sin(_t * 1.7)))
