extends RefCounted
## 每卷四站。地图和关卡均从当前目录取，活动新增站点也可翻页。
const Art := preload("res://ui/journey_style.gd")
const Page := preload("res://ui/campaign/page.gd")
const Book := preload("res://core/campaign/chapters.gd")
const LAND := preload("res://assets/textures/journey_land.svg")
const NAMES := ["水乡初味","烟火漫游","云山寻味"]
const WIDE := [Vector2(.15,.51),Vector2(.38,.37),Vector2(.62,.59),Vector2(.84,.41)]
const TALL := [Vector2(.26,.34),Vector2(.70,.30),Vector2(.30,.72),Vector2(.74,.68)]


static func build(scene) -> Button:
	var ui: Page = scene.ui
	var all := Book.maps()
	var pos := all.find(scene.chapter)
	var volume := floori(pos/4.0)
	var count := ceili(all.size()/4.0)
	var bounds := Vector2(ui.w,ui.h-(298 if ui.portrait else 166))
	var land := ui.picture(ui,LAND,Rect2(Vector2.ZERO,bounds))
	land.stretch_mode = TextureRect.STRETCH_SCALE
	land.self_modulate = [Color.WHITE,Color("fff6e4"),Color("e1f4ff")][volume%3]
	var places := TALL if ui.portrait else WIDE
	var points := PackedVector2Array()
	for j in mini(4,all.size()-volume*4):
		points.append(places[j]*bounds)
	land.draw.connect(_road.bind(land,points))
	var d := minf(154,minf(bounds.x*0.163,bounds.y*0.30)) if not ui.portrait else minf(146,minf(bounds.x*.266,bounds.y*.231))
	for j in points.size():
		var idx := volume*4+j
		var key: String = all[idx]
		var nums := Book.on_map(key)
		var active := idx==pos
		var destination: int = scene.profile.next_stage()
		if not nums.has(destination): destination = nums[0]
		var size := d if active else d*.87
		var p := points[j]-Vector2.ONE*size/2
		var pin := ui.action(ui,"",Rect2(p,Vector2(size,size+34)),scene._choose.bind(destination))
		Art.skin(pin,Art.CLEAR)
		pin.name = "Station%d"%(idx+1)
		pin.accessibility_name = Book.MAPS[key].title
		var image := Control.new()
		ui.put(pin,image,Rect2(0,0,size,size))
		Art.cover(image,key,true,active)
		var name_box := Rect2((size-124)/2,size-27,124,42)
		Art.frame(pin,name_box,Art.RED if active else Art.JADE)
		ui.text(pin,Book.MAPS[key].title,name_box.grow_individual(-6,-1,-6,-5),19,Art.CREAM)
		Art.frame(pin,Rect2(size/2-44,size+13,88,30),Art.WOOD)
		ui.picture(pin,Art.mark(Art.STAR),Rect2(size/2-35,size+16,20,20))
		ui.text(pin,"%d / %d"%[Art.stars(scene.profile,nums),nums.size()*3],Rect2(size/2-16,size+12,53,27),16,Art.CREAM)
		if active:
			Art.frame(pin,Rect2(size/2-45,-18,90,35),Art.RED)
			ui.text(pin,"第 %02d 站"%(idx+1),Rect2(size/2-45,-21,90,35),16,Art.CREAM)
	var name: String = NAMES[volume] if volume<NAMES.size() else "街坊新篇"
	ui.text(ui,name,Rect2(ui.w/2-119,5,238,54),32,Art.TEAL)
	var back := ui.action(ui,"",Rect2(16,10,52,52),scene._return_home)
	Art.icon_button(back,Art.BACK,"返回主菜单")
	Art.frame(ui,Rect2(ui.w-144,12,133,45),Art.JADE)
	ui.picture(ui,Art.mark(Art.STAR),Rect2(ui.w-135,20,25,25))
	ui.text(ui,"%d / %d"%[Art.stars(scene.profile,range(Book.STAGES.size())),Book.STAGES.size()*3],Rect2(ui.w-110,10,91,45),19,Art.GOLD)
	if count>1:
		for dir in [-1,1]:
			var next := posmod(volume+dir,count)*4
			var arrow := ui.action(ui,"‹" if dir<0 else "›",Rect2(9 if dir<0 else ui.w-61,bounds.y*.52,52,52),scene._jump.bind(next),false,32)
			Art.skin(arrow,Art.ROUND)
			arrow.tooltip_text = "上一卷" if dir<0 else "下一卷"
	ui.text(ui,"第 %d / %d 卷"%[volume+1,count],Rect2(ui.w/2-72,bounds.y-34,144,30),17,Art.CREAM).add_theme_color_override("font_shadow_color",Art.INK)
	return _footer(scene,bounds.y)


static func _road(c: Control, points: PackedVector2Array) -> void:
	var path := PackedVector2Array([Vector2(-10,c.size.y*.65)])
	for p in points:
		var a := path[-1]
		for j in range(1,29):
			var t := j/28.0
			path.append(a.bezier_interpolate(Vector2(lerpf(a.x,p.x,.45),a.y),Vector2(lerpf(a.x,p.x,.55),p.y),p,t))
	c.draw_polyline(path,Color("ffe5ac"),11,true)
	for j in range(0,path.size()-1,2):
		c.draw_line(path[j],path[j+1],Color("a65a26"),4,true)


static func _footer(scene, y: float) -> Button:
	var ui: Page = scene.ui
	var spec: Dictionary = scene.spec
	var stages: Array = scene.stages
	var selected: int = scene.index
	var enabled: bool = scene.profile.can_open(selected)
	var wide := not ui.portrait
	var width := minf(ui.w-32,1440.0)
	var left := (ui.w-width)/2
	var control_w := 208.0 if wide else width
	var info_w := width*.27 if wide else width
	Art.frame(ui,Rect2(0,y,ui.w,ui.h-y),Art.PAPER)
	ui.text(ui,"%02d   %s"%[selected+1,spec.title],Rect2(left,y+10,info_w,43),25,Art.INK,HORIZONTAL_ALIGNMENT_LEFT)
	ui.text(ui,"%d 单   ·   %02d:%02d   ·   零跑单"%[spec.orders,floori(spec.seconds/60.0),int(spec.seconds)%60],Rect2(left,y+52,info_w,30),19,Art.TEAL,HORIZONTAL_ALIGNMENT_LEFT)
	ui.text(ui,spec.task,Rect2(left,y+83,info_w-6,68 if wide else 31),18,Art.INK,HORIZONTAL_ALIGNMENT_LEFT,wide)
	var first := floori(stages.find(selected)/4.0)*4
	var shown := mini(4,stages.size()-first)
	var row_x := left+info_w if wide else left
	var space := width-info_w-control_w-14 if wide else width
	var row_y := y+20 if wide else y+118
	var height := 119 if wide else 91
	if stages.size()>4:
		for dir in [-1,1]:
			var n := posmod(first/4+dir,ceili(stages.size()/4.0))*4
			ui.action(ui,"‹" if dir<0 else "›",Rect2(row_x if dir<0 else row_x+space-44,row_y,44,height),scene._choose.bind(stages[n]),false,24)
		row_x += 49
		space -= 98
	var step := minf(155,space/shown)
	row_x += (space-step*shown)/2
	for j in shown:
		var n: int = stages[first+j]
		var active := n==selected
		var b := ui.action(ui,"",Rect2(row_x+j*step+3,row_y,step-6,height),scene._choose.bind(n))
		var label: String = Book.STAGES[n].title
		b.name = "Level%d"%(n+1)
		b.accessibility_name = "第%d关 %s"%[n+1,label]
		Art.skin(b,Art.JADE if active else Art.PAPER)
		var ink := Art.CREAM if active else Art.INK
		var span := step-6
		ui.text(b,"%02d"%(n+1),Rect2(0,4,span,height*.31),22,Art.GOLD if active else Art.INK)
		ui.text(b,label,Rect2(3,height*.32,span-6,height*.32),18,ink)
		var stars := Art.stars(scene.profile,[n])
		if stars>0:
			for k in stars:
				ui.picture(b,Art.mark(Art.STAR),Rect2((span-stars*21)/2+21*k,height*.65,21,21))
		else:
			ui.text(b,"可挑战" if scene.profile.can_open(n) else "未解锁",Rect2(0,height*.61,span,height*.31),16,ink)
	var x := left+width-control_w
	var by := y+22 if wide else y+217
	var go := "进入厨房" if enabled else "先通过第 %d 关"%selected
	var launch := ui.action(ui,go,Rect2(x if wide else x+196,by,control_w if wide else control_w-196,63),scene._prepare.bind(selected),true,22)
	launch.name = "Prepare"
	launch.disabled = not enabled
	var small := (control_w-6)/2 if wide else 92.0
	ui.action(ui,"菜谱",Rect2(x,by+69 if wide else by,small,51 if wide else 63),scene._open.bind("guide"),false,19)
	ui.action(ui,"预览",Rect2(x+small+6,by+69 if wide else by,small,51 if wide else 63),scene._open.bind("preview"),false,19)
	if enabled: launch.grab_focus()
	return launch
