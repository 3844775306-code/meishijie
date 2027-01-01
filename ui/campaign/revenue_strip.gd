extends Control
## 每段单独显示这一档还差的金额。满条表示达到金额，金星表示同时符合任务。
const Orders := preload("res://core/campaign/orders.gd")
const Art := preload("res://ui/journey_style.gd")
const MINT := Color("85ebc0")
const HONEY := Color("ffcc66")
var star := Art.mark(Art.STAR)
var thresholds := []
var amount := -1
var pulse := 0.0
var bounce: Tween
var qualified := -1
var bar := StyleBoxFlat.new()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	bar.set_corner_radius_all(4)


func sync(orders: Orders) -> void:
	if not thresholds:
		thresholds = [orders.quota,orders.silver,orders.gold]
	var value := orders.earned()
	var tier := orders.projected_stars()
	if amount==value and qualified==tier: return
	if amount>=0 and value>amount and not Settings.low_motion and is_inside_tree():
		if bounce and bounce.is_valid(): bounce.kill()
		bounce = create_tween()
		bounce.tween_method(_pulse,0.0,1.0,.08)
		bounce.tween_method(_pulse,1.0,0.0,.21).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	amount = value
	qualified = tier
	accessibility_name = "营业额 ¥%d，一星 ¥%d，二星 ¥%d，三星 ¥%d"%[amount,orders.quota,orders.silver,orders.gold]
	queue_redraw()


func _pulse(value: float) -> void:
	pulse = value
	queue_redraw()


func _draw() -> void:
	if not thresholds: return
	var font := get_theme_font("font","Label")
	var narrow := size.y>45
	var lead := 0.0 if narrow else 87.0
	var step := (size.x-lead)/3.0
	var y := 12.0 if not narrow else 34.0
	var fs := 19 if narrow else 21
	var line := 11.0 if narrow else size.y*0.5
	var width := size.x if narrow else lead
	var cash := "¥%d"%amount
	while fs>12 and font.get_string_size(cash,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>width-7:
		fs -= 1
	draw_set_transform(Vector2(width*.5,line),0,Vector2(1+.06*pulse,1+.13*pulse))
	draw_string(font,Vector2(-width*.5,(font.get_ascent(fs)-font.get_descent(fs))*.5),cash,HORIZONTAL_ALIGNMENT_CENTER,width,fs,MINT if qualified else Art.CREAM)
	draw_set_transform(Vector2.ZERO)
	var start := 0
	for i in 3:
		var goal: int = thresholds[i]
		var x := lead+i*step+3
		var w := step-6.0
		var fraction := clampf(float(amount-start)/maxi(1,goal-start),0,1)
		var eligible := qualified>i
		var color := HONEY if eligible else Art.CREAM if amount>=goal else Color("aacbc1")
		var text := "¥%d"%goal
		fs = 17
		while fs>12 and font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x+1.76*fs>w: fs -= 1
		var tx := x+(w-font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x-1.76*fs)*0.5
		var baseline := y+(font.get_ascent(fs)-font.get_descent(fs))*0.5
		draw_string(font,Vector2(tx,baseline),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,fs,color)
		draw_texture_rect(star,Rect2(tx+fs*0.59,y-fs*0.53,fs*1.06,fs*1.06),false,Color.WHITE if eligible else Color("9bb5ad"))
		draw_string(font,Vector2(tx+fs*1.76,baseline),"¥%d"%goal,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,color)
		var track := Rect2(x,y+12,w,7)
		bar.bg_color = Color("082c2c")
		draw_style_box(bar,track)
		if fraction>0:
			track.size.x = w*fraction
			bar.bg_color = HONEY if eligible else MINT
			draw_style_box(bar,track)
		start = goal
