extends Node2D
## 同一张图集，按联机时钟驱动远景与近景。相邻画幅镜像接缝。
const ART := preload("res://assets/textures/voyage_views.png")
var trip
var band := 0
var last := -1

func _ready() -> void:
	trip = get_parent().voyage
	band = [2,5,11].find(trip.index)
	ScreenFit.changed.connect(queue_redraw)

func _process(_delta: float) -> void:
	var frame := 0 if Settings.low_motion else int(trip.t*30)
	if frame!=last:
		last = frame
		queue_redraw()

func _draw() -> void:
	var world := ScreenFit.world_bounds()
	var left := minf(0,world.position.x)-2
	var span := maxf(1280,world.end.x)+2-left
	var t := 0.0 if Settings.low_motion else float(trip.t)
	var h := ART.get_height()/3.0
	var src := Rect2(3,h*band+4,ART.get_width()-6,h-8)
	var offset := t*float([6,52,3][band])
	for i in range(floori((left+offset)/1280),ceili((left+span+offset)/1280)):
		var x := 1280*i-offset
		var flip := posmod(i,2)==1
		draw_set_transform(Vector2(x+1280 if flip else x,0),0,Vector2(-1 if flip else 1,1))
		draw_texture_rect_region(ART,Rect2(0,0,1280,384),src)
	draw_set_transform(Vector2.ZERO)
	match band:
		0: canal(t,left,span)
		1: rail(t,left,span)
		2: sky(t,left,span)
	for y in [349,366,383]:
		draw_rect(Rect2(left,y,span,18),Color("75422c"))
		draw_rect(Rect2(left,y,span,14),Color("c6884e"))
		draw_line(Vector2(left,y),Vector2(left+span,y),Color("f7ce88"),2)

func canal(t: float,left: float,span: float) -> void:
	for i in 86:
		var x := left+fposmod(i*317.0-t*23,span)
		var y := 242+fposmod(i*43,102)
		draw_line(Vector2(x,y),Vector2(x+14+8*sin(t+i),y),Color(1,0.96,0.72,0.36),2,true)
	var pos := Vector2(left-150+fposmod(386+t*54,span+300),302+sin(t*1.8)*3)
	draw_set_transform(pos,sin(t*1.4)*0.022)
	for i in 5:
		draw_line(Vector2(-62,15+i*3),Vector2(-100-i*9,17+i*4),Color(1,1,0.83,0.4-i*0.06),2,true)
	draw_colored_polygon(PackedVector2Array([Vector2(-98,-7),Vector2(98,-7),Vector2(65,14),Vector2(-71,14)]),Color("51291d"))
	draw_line(Vector2(-98,-6),Vector2(98,-6),Color("eaa553"),5)
	for i in 8:
		var x := -66+i*12
		draw_rect(Rect2(x,-41,12,32),Color("29363a"))
		draw_arc(Vector2(x,-41),19,PI,TAU,16,Color("354446"),13,true)
		draw_line(Vector2(x,-54),Vector2(x,-10),Color("ad7944"),2)
	draw_line(Vector2(59,-48),Vector2(59,-8),Color("51291d"),5)
	draw_circle(Vector2(59,-38),10,Color("cd401d"))
	draw_circle(Vector2(56,-40),4,Color("ffbd54"))
	draw_set_transform(Vector2.ZERO)

func rail(t: float,left: float,span: float) -> void:
	for i in range(floori((left+t*245)/440),ceili((left+span+t*245)/440)+1):
		var x := i*440-t*245
		draw_rect(Rect2(x,95,9,254),Color("614d37"))
		draw_rect(Rect2(x-23,115,55,6),Color("473723"))
		draw_line(Vector2(x,105),Vector2(x+220,137),Color("64462e"),2)
		draw_line(Vector2(x+220,137),Vector2(x+440,105),Color("64462e"),2)
	for i in range(floori(left/420)-1,ceili((left+span)/420)+1):
		var x := 10+i*420
		draw_rect(Rect2(x-11,0,22,349),Color("37251e"))
		draw_rect(Rect2(x-8,0,16,349),Color("925231"))
		draw_rect(Rect2(x-8,0,3,349),Color("e6b977"))
		for y in [130,329]: draw_circle(Vector2(x,y),4,Color("ffcf75"))
	draw_rect(Rect2(left,332,span,17),Color("543727"))
	draw_rect(Rect2(left,332,span,4),Color("f1b767"))

func sky(t: float,left: float,span: float) -> void:
	for i in 23:
		var x := left-120+fposmod(i*233-t*(9+i%4*4),span+240)
		var y := 311+23*sin(i*11+t*0.4)
		for j in 4:
			draw_circle(Vector2(x+j*21,y+7*sin(j*2)),19+4*j,Color(1,0.96,0.91,0.13))
	for i in 26:
		var x := left+fposmod(i*101+t*27+13*sin(i+t),span)
		var y := fposmod(i*53+t*(14+i%6),338)
		draw_set_transform(Vector2(x,y),t+i,Vector2(1,0.48))
		draw_circle(Vector2.ZERO,5,Color("ffb1a8"))
	draw_set_transform(Vector2.ZERO)
