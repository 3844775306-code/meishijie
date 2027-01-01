extends RefCounted
## 地形细节只读取厨房的通行格与泊位。静止部分随地板缓存，预告和涟漪跟随画面时钟。
const Fit := preload("res://ui/campaign/joinery.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
const GOLD := Color("ffcf78")
const IVORY := Color("fff4bf")
const JET := Color("243637")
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
			p.y += (1-active)*17
			Fit.piece(v,Fit.LILY,p,84*(.3+.7*active),.46 if x==5 else -.37,Color(Color.WHITE,active))


static func sampan(v, p: Vector2, jade: bool) -> void:
	var side := 1 if p.x>=800 else -1
	var center := p-Vector2(side*15,0)
	if v.tea: v.tea._light(v,center+Vector2(7,15),161,289,Color("102e3285"))
	Fit.piece(v,Fit.JADE if jade else Fit.AMBER,center,292,0,Color.WHITE,Vector2(side,1))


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
		Fit.piece(v,Fit.ENGINE,nose-Vector2(0,16),266,0,Color.WHITE if side<0 else Color("ffc0a4"))
		for y in range(-1,2):
			var q := Vector2i(side*4,y)
			var p := Plan.point(q)
			var open := float(plan.floor.has(q))
			if next:
				open = lerpf(open,float(next.floor.has(q)),t)
			if open>.01:
				Fit.piece(v,Fit.GATE,p,90,0,Color.WHITE,Vector2(1,open))
			for x in [-38,38]:
				Fit.piece(v,Fit.HINGE,p+Vector2(x,0),86,0,GLOW if open>=.5 else Color("ff7560"))
	for car in [-1,0,1]:
		var top := Vector2(800+495*car,242)
		var half := 228 if car==0 else 195
		for center in [top,top+Vector2(0,354)]:
			Fit.strip(v,Fit.BUMPER,center-Vector2(half,0),center+Vector2(half,0),84,67)
		if not stopped and (not next or next.kind!="stop" or t<=.55):
			var center := top+Vector2(0,366)
			Fit.strip(v,Fit.TRACK,center-Vector2(half,0),center+Vector2(half,0),84,68)
	for side in [-1,1]:
		var p := Plan.point(Vector2i(-2 if side<0 else 1,0))
		Fit.strip(v,Fit.TRACK,p-Vector2(0,81),p+Vector2(0,81),60,48)
	if stopped:
		for x in range(-7,8):
			Fit.piece(v,Fit.GRILLE,Plan.point(Vector2i(x,4))+Vector2(0,17),55)


static func accents(v, plan: Plan, clock: float, phase: float) -> void:
	match plan.spec.map:
		"lotus":
			for side in [-1,1]:
				var p := Plan.point(Vector2i(side*6,2))
				for x in [-33,33]:
					Fit.piece(v,Fit.RAIL+9,p+Vector2(x,19),88)
				for x in [-66,0,66]:
					Fit.piece(v,Fit.POST+9,p+Vector2(x,18),40)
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
			if plan.kind!="stop" and (phase<=.55 or v.game.next_plan.kind!="stop"):
				for car in [-1,0,1]:
					for side in [-1,1]:
						Fit.piece(v,Fit.WHEEL,Vector2(800+495*car+126*side,615),64,clock*2.8)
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
