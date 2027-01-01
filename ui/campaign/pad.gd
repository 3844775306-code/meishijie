extends Control
## 同一套触点跟踪用于摇杆和投掷。第二根手指仍可点交互或搬动。
signal moved(direction: Vector2)
signal dropped(direction: Vector2)
var finger := -1
var aim := false
var direction := Vector2.ZERO


func cancel() -> void:
	finger = -1
	direction = Vector2.ZERO
	queue_redraw()


func _has_point(p: Vector2) -> bool:
	return p.distance_to(size/2)<size.x*0.56


func _gui_input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouseButton or e is InputEventMouseMotion):
		return
	var id: int = e.index if e is InputEventScreenTouch or e is InputEventScreenDrag else 100
	if e is InputEventScreenTouch or e is InputEventMouseButton:
		if e.pressed and finger<0:
			finger = id
		elif not e.pressed and finger==id:
			var old := direction
			cancel()
			dropped.emit(old)
			accept_event()
			return
	if finger==id:
		direction = ((e.position-size/2)/(size.x*0.35)).limit_length()
		moved.emit(direction)
		accept_event()
		queue_redraw()


func _draw() -> void:
	var p := size/2
	var r := p.x-3
	var rim := Color("ffe6a4")
	draw_circle(p+Vector2(0,4),r,Color("50261380"))
	draw_circle(p,r,Color("fff0bd88"),true,-1,true)
	draw_circle(p,r,Color("ffe6a4"),false,2.0,true)
	draw_circle(p,r-5,rim,false,2.5,true)
	draw_circle(p,r*0.55,Color("b4875b66"))
	for i in 4:
		var normal := Vector2.from_angle(PI/2*i)
		var at := p+normal*r*0.75
		draw_colored_polygon(PackedVector2Array([at+normal*5,at-normal*3+normal.orthogonal()*6,at-normal*3-normal.orthogonal()*6]),Color("86502a"))
	if aim:
		draw_line(p,p+direction*r,Color("ad501c"),4)
		draw_string(get_theme_default_font(),Vector2(0,p.y+7),"投",HORIZONTAL_ALIGNMENT_CENTER,size.x,20,Color("63321d"))
	else:
		var thumb := p+direction*r*0.6
		draw_circle(thumb+Vector2(1,4),r*0.44,Color("813b2055"))
		draw_circle(thumb,r*0.44,Color("ffedbe"),true,-1,true)
		draw_circle(thumb,r*0.44,Color("bb8051"),false,2,true)
