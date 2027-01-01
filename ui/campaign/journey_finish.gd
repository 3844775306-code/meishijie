extends Control
## 结算只读本局数据。重排、关闭窗口时节点自己的动画自动结束。
const Art := preload("res://ui/journey_style.gd")
const Page := preload("res://ui/campaign/page.gd")
const Orders := preload("res://core/campaign/orders.gd")
const CONFETTI := [Color("ffe07a"),Color("ff7044"),Color("73d6b0"),Color("fff4ad")]
var victory := false
var elapsed := 0.0
var origin := Vector2.ZERO


func present(ui: Page, orders: Orders, outcome: String, level: String, goal: String, note: String, actions: Array) -> void:
	victory = outcome=="won"
	ui.put(ui,self,Rect2(Vector2.ZERO,ui.size))
	set_process(victory and not Settings.low_motion)
	var width := minf(605.0,ui.w-36)
	var h := 402.0 if victory else 420.0
	var x := (ui.w-width)/2
	var y := (ui.h-h)*0.5+(48 if victory else 0)
	var center := ui.w/2
	origin = Vector2(center,y+32)
	var ink := Art.TEAL if outcome!="lost" else Page.RED
	Art.frame(ui,Rect2(x,y,width,h),Art.PAPER)
	var stars := orders.stars() if victory else 0
	var title: String = ["顺利过关","一星通关","二星通关","三星通关"][stars] if victory else "再试一次" if outcome=="lost" else "试做结束"
	var crest := Rect2(x+44,y-27,width-88,77)
	Art.frame(ui,crest,Art.RED if victory else Art.JADE)
	ui.text(ui,title,crest.grow_individual(0,-1,0,-6),34,Art.CREAM)
	ui.text(ui,level,Rect2(x+15,y+50,width-30,42),24,Art.INK)
	var stat_y := y+130 if victory else y+97
	if victory:
		for i in 3:
			var s := 104.0 if i==1 else 78.0
			var cy := y-76 if i==1 else y-59
			var icon := ui.picture(ui,Art.mark(Art.STAR),Rect2(center+(i-1)*99-s*.5,cy-s*.5,s,s))
			icon.pivot_offset = icon.size/2
			icon.rotation = (i-1)*.18
			if i>=stars:
				icon.modulate = Color("533d26b5")
			elif not Settings.low_motion:
				icon.scale = Vector2.ONE*.01
				var pop := icon.create_tween()
				pop.tween_interval(i*.16)
				pop.tween_property(icon,"scale",Vector2.ONE,.37).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var next := "三星达成 · 营业额 ¥%d · 快单 %d/%d"%[orders.gold,orders.fast,orders.total]
		if stars==1:
			next = "二星 ¥%d · "%orders.silver+("任务已完成" if orders.bonus_star() else "未完成："+goal)
		elif stars==2:
			next = "三星 ¥%d · 快单 %d/%d（75%%）"%[orders.gold,orders.fast,orders.quick_goal()]
		ui.text(ui,next,Rect2(x+21,y+91,width-42,33),19,Art.TEAL)
		if ui.w>width+205:
			ui.picture(ui,RunMode.album.chef_frame(RunMode.album.equipped_chef(),13),Rect2(x+width-32,y+h-176,146,180))
	var stats := [["营业额 / 目标","¥%d / %d"%[orders.earned(),orders.quota]],["送达 / 跑单","%d / %d"%[orders.served,orders.missed]],
		["快单 / 错单","%d / %d"%[orders.fast,orders.errors]]]
	var col := (width-44)/3
	for i in 3:
		var sx := x+22+i*col
		ui.text(ui,stats[i][0],Rect2(sx,stat_y+3,col,30),18,Page.MUTED)
		var number := ui.text(ui,stats[i][1],Rect2(sx,stat_y+34,col,47),22,Art.TEAL)
		if i==0 and victory: UIStyle.pop_number(number,.14)
		if i:
			var line := ColorRect.new()
			line.color = Color("d9ad72")
			ui.put(ui,line,Rect2(sx,stat_y+9,1,64))
	var bill := "菜价 ¥%d   +   小费 ¥%d   +   连击 ¥%d"%[orders.sales,orders.tips,orders.rewards]
	if victory:
		ui.text(ui,bill,Rect2(x+18,y+217,width-36,36),17,Page.MUTED)
	else:
		ui.text(ui,bill+"\n"+goal,Rect2(x+18,y+177,width-36,103),18,ink,HORIZONTAL_ALIGNMENT_CENTER,true)
	ui.text(ui,note,Rect2(x+20,y+h-145,width-40,60),18,Page.MUTED,HORIZONTAL_ALIGNMENT_CENTER,true)
	var row := ui.compact_row(ui,Rect2(x+23,y+h-81,width-46,60),actions)
	row.back().grab_focus()


func _process(dt: float) -> void:
	elapsed += dt
	queue_redraw()
	if elapsed>2.15: set_process(false)


func _draw() -> void:
	if not victory: return
	for j in 21:
		var a := TAU*j/21
		draw_colored_polygon(PackedVector2Array([origin,origin+Vector2.from_angle(a)*size.length(),origin+Vector2.from_angle(a+.14)*size.length()]),Color("ffe89014"))
	if Settings.low_motion or elapsed>=2.15: return
	for j in 68:
		var f := elapsed*.55-j%11*.037
		if f<0 or f>1: continue
		var p := Vector2(size.x*((j*137)%101)/101.0+sin(j+f*8)*27,size.y*f)
		var tint: Color = CONFETTI[j%4]
		tint.a = minf(1.0,(1.0-f)*5)
		draw_line(p,p+Vector2.from_angle(f*7+j)*13,tint,6,true)
