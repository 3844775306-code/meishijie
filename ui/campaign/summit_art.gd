extends RefCounted
## 山地三图。只负责绘制，所有桥、冰道和筒口都从寻路格子取坐标。
const Plan := preload("res://core/campaign/floor_plan.gd")
const GOLD := Color("ffdb8e")
const DARK := Color("3c291f")
const JADE := Color("196658")
const MINT := Color("abf0cd")
const PINE := Color("3c582e")
const ICE := Color("c9f6ff")
const PLUM := Color("844239")
const BLUE := Color("40536c")


static func tile(v, p: Vector2, part: String, q: Vector2i, alpha: float) -> bool:
	if part=="iceway":
		var rect := Rect2(p-Plan.CELL/2,Plan.CELL+Vector2.ONE)
		v.draw_rect(rect,Color("327687",alpha))
		v.draw_rect(rect.grow_individual(0,-2,0,-6),Color("7ecad5",alpha))
		v.draw_rect(rect.grow_individual(0,-7,0,-12),Color("b9ecf1",alpha))
		for dx in [-17,8]:
			v.draw_line(p+Vector2(dx-7,13),p+Vector2(dx+8,-17),Color(ICE,alpha),6,true)
		v.draw_line(p-Vector2(33,25),p+Vector2(33,-25),Color(ICE,alpha),4.0)
		v.draw_line(p-Vector2(33,-21),p+Vector2(33,21),Color(ICE,alpha),2.0)
		if q.x%2==0:
			for x in [-9,1]:
				var dx := -1 if q.x<0 else 1
				v.draw_polyline(PackedVector2Array([p+Vector2(dx*x,-9),p+Vector2(dx*(x+9),0),p+Vector2(dx*x,9)]),Color("438fa1",alpha*0.83),3.5,true)
		return true
	if part in ["rope","cloudbridge","stairs","timber"]:
		var cloud := part=="cloudbridge"
		var step := part=="stairs"
		var dark := BLUE if cloud else PINE if step else DARK
		var edge := Color("eaa85a") if cloud else Color("b18045")
		var fill := Color("fff1cb") if cloud else Color("c8cd8f") if step else Color("dfaf76")
		v.draw_rect(Rect2(p-Vector2(33,28),Vector2(66,61)),Color(dark,alpha))
		for j in (4 if step else 5):
			var plank := Rect2(p+Vector2(-32,-27+14*j),Vector2(64,11)) if step else Rect2(p+Vector2(-32+13*j,-25),Vector2(11,51))
			v.draw_rect(plank,Color(edge,alpha))
			v.draw_rect(plank.grow_individual(0,0,-1,-3),Color(fill,alpha))
		for d in [-1,1]:
			var a := p+Vector2(30*d,-28) if step else p+Vector2(-34,23*d)
			var b := a+(Vector2(0,56) if step else Vector2(68,0))
			v.draw_line(a,b,Color(dark,alpha),8,true)
			v.draw_line(a-Vector2(0,2),b-Vector2(0,2),Color(GOLD,alpha),4,true)
			for u in [0.13,0.87]:
				var post := a.lerp(b,u)
				v.draw_circle(post,5.2,Color(dark,alpha))
				v.draw_circle(post-Vector2(0,1),3.4,Color(GOLD,alpha))
		return true
	return false


static func arc(a: Vector2, b: Vector2, t: float) -> Vector2:
	return a.lerp(b,t)+Vector2(0,sin(PI*t)*(65.0 if a.y<448 else -68.0))


static func pipes(v, plan: Plan) -> void:
	for rail in [["pipe_nw","pipe_ne"],["pipe_sw","pipe_se"]]:
		var a := Plan.point(plan.fixed[rail[0]])
		var b := Plan.point(plan.fixed[rail[1]])
		var line := PackedVector2Array()
		for i in 33:
			line.append(arc(a,b,i/32.0))
		v.draw_polyline(line,DARK,27,true)
		v.draw_polyline(line,PINE,22,true)
		v.draw_polyline(line,Color("adc36b"),17,true)
		v.draw_polyline(line,JADE,11,true)
		v.draw_polyline(line,Color("78d6bc"),6,true)
		for j in range(1,10):
			var p := arc(a,b,j/10.0)
			v.draw_line(p-Vector2(0,13),p+Vector2(0,13),PINE,6,true)
			v.draw_line(p-Vector2(0,12),p+Vector2(0,12),GOLD,3,true)


static func detail(v, plan: Plan, clock: float, phase: float) -> void:
	match plan.spec.map:
		"snow":
			for side in [-1,1]:
				var a := Plan.point(Vector2i(side*4,-2))
				if plan.floor.get(Vector2i(side*4,-2))=="rope":
					for y in [-23,23]:
						var p := a+Vector2(-38,y)
						v.draw_polyline(PackedVector2Array([p-Vector2(0,23),p+Vector2(38,-13),p+Vector2(76,-23)]),DARK,5,true)
						for x in [0,76]:
							v.draw_line(p+Vector2(x,0),p+Vector2(x,-25),DARK,8,true)
							v.draw_circle(p+Vector2(x,-26),6,ICE)
				v._lamp(Plan.point(Vector2i(side*9,3))-Vector2(0,16))
			for k in 26:
				var t := k*43.0+clock*29.0
				var at := Vector2(fposmod(k*153.0+sin(t*0.026)*28,1540)+30,fposmod(t,490)+252)
				if absi(Plan.grid(at).x)>3:
					v.draw_circle(at,1.5+(k%3),Color("fffcffcf"))
		"bamboo":
			var visible: Plan = v.game.next_plan if phase>0.5 else plan
			for rail in [["pipe_nw","pipe_ne"],["pipe_sw","pipe_se"]]:
				var a := Plan.point(plan.fixed[rail[0]])
				var b := Plan.point(plan.fixed[rail[1]])
				var sign_x := 1.0 if visible.belt_exit(rail[0],false) else -1.0
				for j in 7:
					var t := fposmod((j+0.5)/7.0+clock*0.112*sign_x,1.0)
					var p := arc(a,b,t)
					v.draw_polyline(PackedVector2Array([p+Vector2(-7*sign_x,-6),p+Vector2(3*sign_x,0),p+Vector2(-7*sign_x,6)]),MINT,4,true)
		"sky":
			for side in [-1,1]:
				var foot: Vector2 = Plan.point(plan.part_origin.lift+Vector2i(side*3,1))+v._motion(plan,"lift")
				for j in 4:
					var p: Vector2 = foot+Vector2(16*j*side+sin(clock*0.9+j)*6,53+12*sin(j*2.0))
					v._oval(p,25.0+j*2,11.0+j*2,Color("dfedff8c"))
				v.draw_line(foot+Vector2(0,18),foot+Vector2(0,53),BLUE,13,true)
				v.draw_line(foot+Vector2(0,18),foot+Vector2(0,53),GOLD,7,true)
				v._lamp(foot+Vector2(0,45))


static func preview(v, plan: Plan, next: Plan) -> void:
	if plan.spec.map=="bamboo":
		for key in ["pipe_ne","pipe_nw","pipe_se","pipe_sw"]:
			if not next.belt_exit(key,false) or plan.belt_exit(key,false):
				continue
			var p := Plan.point(plan.fixed[key])
			v.draw_circle(p,45,GOLD,false,4,true)
			v._label(p-Vector2(0,69),"即将换向",21,GOLD,true)
	elif plan.spec.map=="sky":
		for port in next.ports:
			var p := Plan.point(next.fixed[port])
			v._box(Rect2(p-Vector2(45,25),Vector2(90,46)),BLUE,9,GOLD,2)
			v._label(p,Plan.Book.name_of(port),20,GOLD)


static func joint(plan: Plan, next: Plan, s: int, phase: float) -> Vector2:
	# 两排台面随升降平台一起内折，转动时保持台面间距。
	var p := Plan.point(plan.slots[s])
	var q := Plan.point(next.slots[s])
	if next.kind!="fold" or s>=10 or s%5>=3:
		return p.lerp(q,phase)
	var center := Plan.point(plan.part_origin.lift).lerp(Plan.point(next.part_origin.lift),phase)
	var offset := Vector2(plan.slots[s]-plan.part_origin.lift)
	var angle := -PI*phase/2.0
	var move := offset.rotated(angle)
	return center+move*Plan.CELL
