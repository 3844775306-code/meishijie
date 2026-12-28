extends Node2D
## 街景里偶尔走过的那个人的剪影（第 46 轮 ⑤）
##
## 只用两个色块拼：一个圆脑袋、一个上宽下窄的身子。远看是个走过街的背影，近看也不用有脸。

var _t := 0.0
var _phase := 0.0


func _ready() -> void:
	_phase = randf() * 6.28


func _process(dt: float) -> void:
	_t += dt
	queue_redraw()


func _draw() -> void:
	var c := Color(0.17, 0.12, 0.15, 0.55)
	var sway := sin(_t * 7.0 + _phase) * 1.4
	# 身子：肩宽脚窄的梯形，比一根方条像人
	draw_colored_polygon(PackedVector2Array([
		Vector2(-8.5 + sway * 0.3, -22.0),
		Vector2(8.5 + sway * 0.3, -22.0),
		Vector2(6.0 + sway * 0.6, -1.0),
		Vector2(-6.0 + sway * 0.6, -1.0),
	]), c)
	# 脖子收一下，脑袋才不悬空
	draw_rect(Rect2(-2.6 + sway * 0.35, -26.0, 5.2, 5.0), c)
	draw_circle(Vector2(sway * 0.4, -29.5), 5.2, c)