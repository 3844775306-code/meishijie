extends Node2D
## 联机专用。脚边的轮廓、颜色和号码都能辨认位置，不挡厨师手里的菜。
var seat := 0
const COLORS := [Color("186470"), Color("a4422d"), Color("62458c"), Color("2d6440")]


static func write(actor: Node2D, number: int) -> void:
	var node := actor.get_node_or_null("SeatMark") as Node2D
	if node == null and number == 0:
		return
	if not node:
		node = new()
		node.name = "SeatMark"
		actor.add_child(node)
		actor.move_child(node, 1)
	node.visible = number > 0
	if node.get("seat") != number:
		node.set("seat", number)
		node.queue_redraw()


func _ready() -> void:
	Settings.changed.connect(queue_redraw)


func _draw() -> void:
	if seat < 1:
		return
	var color: Color = COLORS[(seat - 1) % COLORS.size()]
	var points := PackedVector2Array()
	var n: int = [40, 4, 6, 8][(seat - 1) % 4]
	for i in n + 1:
		var a := TAU * i / n
		points.append(Vector2(cos(a) * 39, 13 + sin(a) * 17))
	draw_polyline(points, Color.WHITE, 9 if Settings.strong_contrast else 7, true)
	draw_polyline(points, color, 5 if Settings.strong_contrast else 4, true)
	var p := Vector2(31, 24)
	draw_circle(p, 15, Color.WHITE, true, -1, true)
	draw_circle(p, 13, color, true, -1, true)
	draw_string(ThemeDB.fallback_font, p + Vector2(-12, 6), str(seat), HORIZONTAL_ALIGNMENT_CENTER, 24, 17, Color.WHITE)
