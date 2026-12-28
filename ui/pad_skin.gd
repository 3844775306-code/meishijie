extends Control
## 触屏那两个圆盘的盘面：落地投影 + 径向渐变盘面 + 一圈盘沿 + 刻度。
## 之前是两块半透明白圆贴片扣在木地板上，没边没厚度，看着像地上的一滩水渍；
## 现在至少能看出是"一块嵌在地板上的实体圆盘"。
## mode 0 = 左下走路摇杆（中央凹槽 + 四向箭头），mode 1 = 右下投掷轮盘（距离环 + 八向刻度）。

@export var mode := 0
## 轮盘最远距离环的半径占比。要和 player.wheel 的 5 格判定对齐，所以由外面算好传进来。
@export var tick_ratio := 0.85


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5 - 2.0
	if r < 8.0:
		return
	var c := size * 0.5

	# 投影：往下偏 3~4px，让圆盘"压"在地板上
	draw_circle(c + Vector2(0, 4), r + 1.0, Color(0.28, 0.18, 0.10, 0.09))
	draw_circle(c + Vector2(0, 3), r, Color(0.28, 0.18, 0.10, 0.10))

	# 盘面：边缘略暗、中心最亮，16 圈近似径向渐变；半透明让底下的地板透出来一点
	var face := Color(1.0, 0.98, 0.94) if mode == 1 else Color(1.0, 0.975, 0.93)
	var rim := face.darkened(0.10)
	var alpha := 0.93 if mode == 1 else 0.86
	for i in 16:
		var t := float(i) / 15.0
		draw_circle(c, r * (1.0 - t) + 1.0, Color(face.lerp(rim, t), alpha))

	# 盘沿：外圈一道深棕，内圈一道细高光，边缘就硬了，不再和地板糊在一起
	draw_arc(c, r - 0.6, 0.0, TAU, 128, Color(0.52, 0.39, 0.27, 0.55), 2.2, true)
	draw_arc(c, r - 2.6, 0.0, TAU, 128, Color(1.0, 1.0, 1.0, 0.75), 1.2, true)

	if mode == 1:
		# 轮盘：两道虚线距离环 + 八向刻度，拖多远等于扔几格，一眼能对上
		_dashed(c, r * tick_ratio, Color(0.52, 0.39, 0.27, 0.34))
		_dashed(c, r * tick_ratio * 0.55, Color(0.52, 0.39, 0.27, 0.20))
		for i in 8:
			var a := TAU * i / 8.0 - PI * 0.5
			var d := Vector2(cos(a), sin(a))
			draw_line(c + d * (r - 5.0), c + d * (r - 13.0), Color(0.52, 0.39, 0.27, 0.42), 2.0, true)
	else:
		# 摇杆：中央凹槽（上沿压暗、下沿提亮 = 陷下去）+ 四向小箭头，替掉原来那个"走"字
		var groove := r * 0.5
		draw_circle(c, groove, Color(0.88, 0.82, 0.72, 0.26))
		draw_arc(c, groove, PI * 1.05, TAU - PI * 0.05, 64, Color(0.52, 0.39, 0.27, 0.26), 2.0, true)
		draw_arc(c, groove, PI * 0.06, PI * 0.94, 64, Color(1.0, 1.0, 1.0, 0.55), 1.6, true)
		for i in 4:
			var a := TAU * i / 4.0 - PI * 0.5
			var d := Vector2(cos(a), sin(a))
			var tip := c + d * r * 0.82
			var base := tip - d * 9.0
			var side := d.orthogonal() * 5.0
			draw_colored_polygon(PackedVector2Array([tip, base + side, base - side]), Color(0.52, 0.39, 0.27, 0.30))


func _dashed(c: Vector2, r: float, col: Color) -> void:
	var seg := 40
	for i in seg:
		if i % 2 == 0:
			continue
		draw_arc(c, r, TAU * i / seg, TAU * (i + 1) / seg, 3, col, 1.4, true)