extends RefCounted
## 地形细节只读取厨房的通行格与泊位。静止部分随地板缓存，预告和涟漪跟随画面时钟。
const Plan := preload("res://core/campaign/floor_plan.gd")
const INK := Color("412423")
const BRASS := Color("c17b38")
const GOLD := Color("ffcf78")
const IVORY := Color("fff4bf")
const JET := Color("243637")
const TEAL := Color("166560")
const RED := Color("b83328")
const GLOW := Color("a8ffee")


static func leaves(v, plan: Plan, next: Plan, t: float) -> void:
	for side in [-1,1]:
		for x in [5,6]:
			var q := Vector2i(side*x,-1)
			var active := float(plan.floor.has(q))
			if next:
				active = lerpf(active,float(next.floor.has(q)),t)
			var p := Plan.point(q)
			if active<0.95:
				v._oval(p+Vector2(0,9),27,11,Color("205e5870"))
				v.draw_arc(p,22,0.3,PI-0.3,16,Color("bcffe790"),2,true)
			if active<=0.01:
				continue
			# 叶面开缝、浅色筋脉、水滴和浮起时露出的深色叶底。
			p.y += (1-active)*17
			var scale := 0.3+0.7*active
			var notch := 0.6 if x==5 else -1.35
			v._oval(p+Vector2(0,7),35*scale,29*scale,Color("14463b",active))
			v._oval(p+Vector2(0,3),35*scale,29*scale,Color("519544",active))
			v._oval(p,35*scale,29*scale,Color("bbdf62",active))
			v._oval(p+Vector2(0,1),32*scale,26*scale,Color("6eaf50",active))
			for vein in 9:
				var angle := notch+vein*TAU/9.0
				var tip := p+Vector2.from_angle(angle)*Vector2(32,26)*scale
				v.draw_line(p,tip,Color("d7eb80",0.54*active),2,true)
			var n := Vector2.from_angle(notch)*34*scale
			v.draw_colored_polygon(PackedVector2Array([p,p+n.rotated(-0.16),p+n.rotated(0.16)]),Color("28665c",active))
			v.draw_circle(p,4*scale,Color("f6e493",active))
			v._oval(p+Vector2(-13,-9)*scale,5*scale,4*scale,Color("eaffed",active))


static func sampan(v, p: Vector2, jade: bool) -> void:
	# 两只船的船帆分别带一条和两条浅色纹，低饱和度显示下也能区分。
	var stripe := TEAL if jade else RED
	var sail := Color("2d9482") if jade else Color("e98337")
	var sign_x := 1.0 if p.x>=800.0 else -1.0
	var hull := p-Vector2(sign_x*17,0)
	v._oval(hull+Vector2(0,15),63,123,Color("14323282"))
	var points := PackedVector2Array()
	for j in 32:
		var angle := TAU*j/32
		points.append(hull+Vector2(55*cos(angle),118*sin(angle)))
	v.draw_colored_polygon(points,Color("914022"))
	points.append(points[0])
	v.draw_polyline(points,INK,9,true)
	v.draw_polyline(points,GOLD,3.5,true)
	v._oval(hull,46,106,Color("c57138"))
	for j in range(-4,5):
		var width := 46.0*sqrt(1.0-pow(j/5.0,2))
		var offset := Vector2(0,21*j)
		v.draw_line(hull+offset-Vector2(width,0),hull+offset+Vector2(width,0),Color("8f4226"),3)
	for side in [-1,1]:
		var tip := hull+Vector2(0,side*99)
		v.draw_line(tip-Vector2(18,0),tip+Vector2(18,0),BRASS,7)
		v.draw_circle(tip,8,INK)
		v.draw_circle(tip,5,GOLD)
	var mast := hull-Vector2(sign_x*16,2)
	v.draw_line(mast+Vector2(0,37),mast-Vector2(0,62),INK,8,true)
	v.draw_circle(mast-Vector2(0,64),6,GOLD)
	var p1 := mast+Vector2(-sign_x*41,0)
	var cloth := PackedVector2Array([mast+Vector2(0,-57),p1+Vector2(0,-39),p1+Vector2(0,10),mast+Vector2(0,19)])
	v.draw_colored_polygon(cloth,sail)
	cloth.append(cloth[0])
	v.draw_polyline(cloth,stripe,6,true)
	for j in (1 if jade else 2):
		v.draw_line(mast+Vector2(0,-31+17*j),p1+Vector2(0,-23+14*j),IVORY,5,true)
	v._oval(p+Vector2(0,3),32,20,INK)
	v._oval(p,31,17,stripe)
	v._oval(p-Vector2(0,3),30,12,sail)
	v._oval(p-Vector2(0,5),26,7,Color("7b3823"))
	for i in range(-2,3):
		v.draw_circle(p+Vector2(i*10,-6+abs(i)*2),7,Color("febe40") if jade else Color("91b343"))
		v.draw_circle(p+Vector2(i*10-1,-9+abs(i)*2),2,IVORY)


static func railway(v, plan: Plan, next: Plan, t: float) -> void:
	var stopped := plan.kind=="stop"
	if next and next.kind=="stop":
		for cell in next.floor:
			if next.floor[cell]=="platform":
				v._tile(cell,Plan.point(cell)+Vector2(0,(1-t)*166), "platform",next,t)
	# 在列车两侧保留弧形车头、黄铜防撞条、轮组和车窗。
	for side in [-1,1]:
		var tip := Plan.point(Vector2i(side*10,0))
		var nose := tip+Vector2(54*side,-30)
		v._box(Rect2(nose-Vector2(29,102),Vector2(58,204)),TEAL,25,INK,5)
		v._box(Rect2(nose-Vector2(20,96),Vector2(40,192)),Color("297977"),18,BRASS,3)
		for j in [-1,1]:
			var center := nose+Vector2(5*side,65*j)
			v.draw_circle(center,16,INK)
			v.draw_circle(center,13,BRASS)
			v.draw_circle(center,10,IVORY if side<0 else Color("fe5b38"))
		for y in range(-2,2):
			var panel := nose+Vector2(-4,25*y+14)
			v.draw_line(panel-Vector2(11,0),panel+Vector2(11,0),JET,9,true)
			v.draw_line(panel-Vector2(11,5),panel+Vector2(11,-5),BRASS,3,true)
		for y in range(-1,2):
			var q := Vector2i(side*4,y)
			var p := Plan.point(q)
			var open := float(plan.floor.has(q))
			if next:
				open = lerpf(open,float(next.floor.has(q)),t)
			if open>0.01:
				v._box(Rect2(p-Vector2(38,27*open),Vector2(76,54*open)),Color("b5b9a2"),6,JET,3)
				for x in [-25,-13,0,13,25]:
					v.draw_line(p+Vector2(x,-23*open),p+Vector2(x,23*open),Color("778280"),4)
			for x in [-38,38]:
				var hinge := p+Vector2(x,0)
				v.draw_line(hinge-Vector2(0,28),hinge+Vector2(0,28),JET,9)
				v.draw_line(hinge-Vector2(0,26),hinge+Vector2(0,26),GLOW if open>=0.5 else RED,6)
	for car in [-1,0,1]:
		var accent := Color("a94029") if car==0 else TEAL
		var top := Vector2(800+495*car,242)
		var half := 228 if car==0 else 195
		for center in [top,top+Vector2(0,354)]:
			v._box(Rect2(center-Vector2(half,8),Vector2(2*half,16)),accent,5,INK,3)
			for d in [-1,1]:
				v.draw_circle(center+Vector2((half-9)*d,0),3.5,GOLD)
		if stopped or (next and next.kind=="stop" and t>0.55):
			continue
		for d in [-1,1]:
			var wheel := top+Vector2(d*126,373)
			for rad in [20,15,10,5]:
				v.draw_circle(wheel,rad,JET if rad%10==0 else BRASS)
		var center := top+Vector2(0,366)
		v.draw_line(center-Vector2(half,0),center+Vector2(half,0),JET,6)
	for side in [-1,1]:
		var p := Plan.point(Vector2i(-2 if side<0 else 1,0))
		v.draw_line(p-Vector2(0,81),p+Vector2(0,81),Color("573323"),9)
		v.draw_line(p-Vector2(0,81),p+Vector2(0,81),BRASS,5)
		for y in [-81,81]:
			v.draw_circle(p+Vector2(0,y),5,INK)
	if stopped:
		for x in range(-7,8):
			var p := Plan.point(Vector2i(x,4))+Vector2(0,17)
			v.draw_line(p-Vector2(25,0),p+Vector2(25,0),GOLD,5)


static func accents(v, plan: Plan, clock: float, phase: float) -> void:
	match plan.spec.map:
		"lotus":
			for side in [-1,1]:
				var p := Plan.point(Vector2i(side*6,2))
				v.draw_line(p+Vector2(-65,26),p+Vector2(68,26),INK,7,true)
				v.draw_line(p+Vector2(-65,23),p+Vector2(68,23),GOLD,3,true)
				for dx in [-60,0,60]:
					v._oval(p+Vector2(dx,26),7,8,BRASS)
					v._oval(p+Vector2(dx,21),7,5,GOLD)
				var pond := Plan.point(Vector2i(side*5,0))
				for j in 2:
					var f := fposmod(clock*0.45+j*0.5,1.0)
					v.draw_arc(pond+Vector2(side*26,22),15+f*26,0.1,PI-0.6,16,Color("c6ffe9",0.55*(1-f)),2,true)
		"market":
			for side in [-1,1]:
				var p := Plan.point(Vector2i(side*9,1))
				v._lamp(p+Vector2(side*87,-130))
				v._lamp(p+Vector2(side*106,-106))
				var sail := "jade" if side<0 else "amber"
				var hull: Vector2 = Plan.point(plan.part_origin[sail])+v._motion(plan,sail)
				for i in 3:
					var f := fposmod(clock*0.7+i/3.0,1.0)
					v.draw_arc(hull,114+f*30,1.16,1.98,12,Color("edfff4",(1-f)*0.6),2.5,true)
		"train":
			if plan.kind!="stop" and phase==0 and clock>0:
				for i in 10:
					var p := Vector2(fposmod(clock*255.0+i*181,1740.0)-80,670+(i*83)%78)
					v.draw_line(p,p+Vector2(50+i*6,0),Color("fef9d545"),2,true)


static func preview(v, plan: Plan, next: Plan) -> void:
	for cell in plan.floor:
		if not next.floor.has(cell):
			_warning(v,Plan.point(cell),false)
	for cell in next.floor:
		if not plan.floor.has(cell) and next.floor[cell]!="platform":
			_warning(v,Plan.point(cell),true)
	match plan.spec.map:
		"market":
			for ship in ["jade","amber"]:
				var p := Plan.point(plan.part_origin[ship])
				var dir := p.direction_to(Plan.point(next.part_origin[ship]))
				var tip := p+dir*172
				v.draw_dashed_line(p+dir*51,tip,IVORY,5,14)
				v.draw_colored_polygon(PackedVector2Array([tip+dir*18,tip+Vector2.UP*14,tip+Vector2.DOWN*14]),GOLD)
		"train":
			for port in next.ports:
				if not plan.fixed.has(port):
					var p := Plan.point(next.fixed[port])
					v._box(Rect2(p-Vector2(52,23),Vector2(104,46)),JET,12,GLOW,3)
					v._label(p,Plan.Book.name_of(port),23,GLOW)
			for j in 4:
				_warning(v,Plan.point(next.slots[j]),true)


static func _warning(v, p: Vector2, opens: bool) -> void:
	var ink := GLOW if opens else Color("ff8b54")
	v.draw_circle(p,20,JET)
	v.draw_circle(p,19,ink,false,3,true)
	v.draw_line(p-Vector2(9,0),p+Vector2(9,0),ink,4,true)
	if opens:
		v.draw_line(p-Vector2(0,9),p+Vector2(0,9),ink,4,true)
