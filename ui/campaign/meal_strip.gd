extends Control
## 厨房工具栏中的饭点刻度。刻度高度对应这一波的客流，红底倒数只在预警窗口出现。
const Page := preload("res://ui/campaign/page.gd")
const Orders := preload("res://core/campaign/orders.gd")
const Book := preload("res://core/campaign/chapters.gd")
var orders: Orders
var caption := ""
var warning := false
var current := -1
var busy := false
var panel := StyleBoxFlat.new()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	panel.set_corner_radius_all(11)
	panel.set_border_width_all(1)


func sync(value: Orders) -> void:
	orders = value
	var list := orders.rush.meals
	var i := orders.meal
	if i<0:
		return
	var here: Dictionary = list[i]
	var next: Dictionary = list[i+1] if i+1<list.size() else {}
	var seconds := orders.next_meal_in()
	var alert := seconds<=Orders.Rush.NOTICE
	var minutes := floori(orders.service_minutes())
	var time := "%02d:%02d"%[minutes/60,minutes%60]
	var text := "%s %s · 第 %d/%d 波"%[time,here.title,i+1,list.size()]
	var short := size.x<500
	if alert:
		var when := "%d 秒后"%ceili(seconds)
		if seconds<=0 or orders.arrival_pause>=0:
			when = "清台后" if next.phase!=orders.wave else "有空位后"
		var rush := "压轴客潮" if i+2==list.size() else "大客潮" if next.peak>=0.6 else "开席"
		text = "%s  %s%s · %d 单"%[when,next.title,rush,next.size]
		var multi: int = next.pairs+next.triples
		if multi:
			text += "  %d 拼"%multi
		if not short:
			text += "  先备"+Book.name_of(next.main)
	elif next:
		if short:
			text = "%s %s %d/%d   下波 %s %d 单"%[time,here.title,i+1,list.size(),next.title,next.size]
		else:
			text += "    %s %d 单 · %d 秒后"%[next.title,next.size,ceili(seconds)]
	else:
		text += "    最后一波 · 余 %d 单"%(orders.total-orders.settled())
	if caption==text and current==i and warning==alert:
		return
	current = i
	warning = alert
	caption = text
	busy = not next.is_empty() and next.peak>=0.6
	queue_redraw()


func _draw() -> void:
	if current<0:
		return
	var tint := Color("a93521") if busy else Color("955414")
	panel.bg_color = tint if warning else Color("092e2ee6")
	panel.border_color = Page.GOLD if warning else Color("62917e")
	draw_style_box(panel,Rect2(Vector2.ZERO,size))
	var area := 65.0 if size.x<500 else 107.0
	var list := orders.rush.meals
	var dx := area/list.size()
	for j in list.size():
		var height: float = 6.0+13.0*list[j].peak
		var active := j==current or (warning and j==current+1)
		var color := Page.GOLD if active else Color("98dac6") if j<current else Color("fff5cd60")
		var p := Vector2(10+j*dx,size.y*0.5+8.0)
		draw_line(p,p-Vector2(0,height),color,minf(dx*0.55,9),true)
		if active:
			draw_circle(p-Vector2(0,height),minf(dx*0.26,4.0),Page.LIGHT)
	var space := size.x-area-20.0
	var font := get_theme_font("font","Label")
	var fs := 18+mini(1,Settings.text_step)
	while fs>12 and font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>space:
		fs -= 1
	var y := (size.y+font.get_ascent(fs)-font.get_descent(fs))*0.5
	draw_string(font,Vector2(area+9,y),caption,HORIZONTAL_ALIGNMENT_CENTER,space,fs,Page.LIGHT)
