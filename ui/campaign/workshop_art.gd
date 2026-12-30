extends RefCounted
## 三处厨房的活动设备直接取用地板和收发站的坐标。底轨只在换景时重画。
const Summit := preload("res://ui/campaign/summit_art.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
const Book := preload("res://core/campaign/chapters.gd")
const INK := Color("47231d")
const STEEL := Color("27484d")
const BLACK := Color("142e34")
const COPPER := Color("af582f")
const BRASS := Color("d78a3e")
const GOLD := Color("ffe195")
const TEA := Color("22726a")
const GREEN := Color("85ffe0")
const IVORY := Color("fff6c7")
const CHILI := Color("c63b28")
const SKY := Color("2875ac")
const QUARTER := PI*0.5


static func turn(index: int, phase: float) -> float:
	return QUARTER*smoothstep(0,0.69,phase) if index<3 else -QUARTER*smoothstep(0.31,1.0,phase)


static func rotor(plan: Plan, index: int, phase: float) -> Vector2:
	var pivot: Vector2i = plan.slots[1 if index<3 else 4]
	return Plan.point(pivot)+Vector2(plan.slots[index]-pivot).rotated(turn(index,phase))*Plan.CELL


static func _tooth(angle: float, radius: float) -> Vector2:
	return Vector2(cos(angle),sin(angle)*0.88)*radius


static func _cog(v, p: Vector2, r: float, angle: float, face: Color, teeth: int) -> void:
	# 外齿、下层铸件、内辐与偏心铆钉。椭圆比例与台面旋转时的投影一致。
	var ring := PackedVector2Array()
	for i in teeth:
		for pt in [Vector2(0,0.85),Vector2(0.1,1),Vector2(0.53,1),Vector2(0.63,0.85)]:
			ring.append(p+_tooth(angle+(i+pt.x)*TAU/teeth,r*pt.y))
	var lower := PackedVector2Array()
	for q in ring:
		lower.append(q+Vector2(0,7))
	v.draw_colored_polygon(lower,INK)
	v.draw_colored_polygon(ring,BRASS)
	ring.append(ring[0])
	v.draw_polyline(ring,INK,5,true)
	v.draw_polyline(ring,GOLD,1.7,true)
	for band in [[0.8,INK],[0.77,COPPER],[0.71,GOLD],[0.68,face],[0.51,BLACK]]:
		v._oval(p,r*band[0],r*0.88*band[0],band[1])
	for i in 6:
		var a := angle+i*TAU/6
		v.draw_line(p,p+_tooth(a,r*0.56),BRASS,r*0.12,true)
		var pin := p+_tooth(a,r*0.6)
		v.draw_circle(pin,r*0.046,INK)
		v.draw_circle(pin-Vector2(0,1),r*0.033,GOLD)
	v._oval(p,r*0.28,r*0.245,COPPER)
	v._oval(p,r*0.22,r*0.195,GOLD)


static func _arrow(v, p: Vector2, dir: Vector2, length: float, color: Color) -> void:
	var n := dir.orthogonal()
	var tip := p+dir*length*0.45
	var wing := tip-dir*length*0.83
	var points := PackedVector2Array([wing+n*length*0.57,tip,wing-n*length*0.57])
	v.draw_polyline(points,BLACK,length*0.63,true)
	v.draw_polyline(points,color,length*0.36,true)


static func _lane(v, spine: PackedVector2Array, tint: Color) -> void:
	for layer in [[36,INK],[31,COPPER],[27,GOLD],[22,BLACK],[17,tint]]:
		v.draw_polyline(spine,layer[1],layer[0],true)


## 盘子沿外圈的四段椭圆弧运行。使用同一个参数方程绘制轨道、箭头和菜品。
static func _arc(i: float) -> Vector2:
	var a := PI+i*QUARTER
	var jut := pow(sin(a*2),2.0)
	var x := cos(a)*(9.0+1.95*jut)
	var y := sin(a)*((3.0 if sin(a)<0 else 4.0)+1.19*jut)
	return Plan.ANCHOR+Vector2(x,y)*Plan.CELL


static func tracks(v, plan: Plan) -> void:
	if plan.spec.map=="carousel":
		var points := PackedVector2Array()
		for j in 97:
			points.append(_arc(j/24.0))
		_lane(v,points,TEA)
		for i in 48:
			v.draw_circle(_arc(i/12.0),2.7,GOLD)
	elif plan.spec.map=="factory":
		for rail in Plan.RAILS:
			var a := Plan.point(plan.fixed[rail[0]])
			var b := Plan.point(plan.fixed[rail[1]])
			_lane(v,PackedVector2Array([a,b]),STEEL)
			for j in range(1,36):
				var p := a.lerp(b,j/36.0)
				v.draw_line(p-Vector2(0,10),p+Vector2(0,10),BLACK,4)
				v.draw_line(p-Vector2(1,9),p+Vector2(-1,9),Color("64868a"),2)


static func _bridge(v, p: Vector2, show: float) -> void:
	if show<0.001:
		return
	var rect := Rect2(p-Vector2(31,31*show),Vector2(62,62*show))
	v._box(rect,STEEL,6,BLACK,3)
	for i in 5:
		var center := p+Vector2(0,(i-2)*12*show)
		v._box(Rect2(center-Vector2(23,4*show),Vector2(46,8*show)),Color("e2c38a"),2)
		for side in [-1,1]:
			v.draw_circle(center+Vector2(27*side,-1),2.2,GOLD)


static func detail(v, plan: Plan, game, clock: float, phase: float) -> void:
	var next: Plan = game.next_plan if phase>0 else null
	match plan.spec.map:
		"carousel":
			var d := -1.0 if (next.kind if phase>0.5 else plan.kind)=="reverse" else 1.0
			for i in 24:
				var r := fposmod(i/6.0+d*clock*0.145,4.0)
				_arrow(v,_arc(r),_arc(r).direction_to(_arc(r+d*0.02)),13,IVORY)
			for side in [-1,1]:
				var pool := Plan.point(Vector2i(side*4,0))+Vector2(0,26)
				for j in 3:
					var t := fposmod(clock*0.47+j*0.33,1.0)
					v.draw_arc(pool,12+34*t,0.12*PI,0.88*PI,18,Color("abebd8",0.66*(1-t)),2.7,true)
				v._lamp(pool+Vector2(-52*side,6))
		"clockwork":
			var start := ["brass","quarter","half"].find(plan.kind)
			for i in [0,3]:
				var left: bool = i==0
				var p := Plan.point(plan.slots[i+1])
				var color := CHILI if left else TEA
				var angle := turn(i,phase)+(1 if left else -1)*start*QUARTER
				_cog(v,p,107.0,angle,color,15)
				var a := rotor(plan,i,phase)
				var b := rotor(plan,i+2,phase)
				v.draw_line(a,b,INK,59,true)
				v.draw_line(a,b,GOLD,53,true)
				v.draw_line(a,b,color,44,true)
				for mark in [0.0,PI]:
					var theta: float = mark+angle+0.7
					_arrow(v,p+_tooth(theta,92),_tooth(theta+(QUARTER if left else -QUARTER),1).normalized(),16.0,IVORY)
				var side := -1 if left else 1
				_cog(v,Plan.point(Vector2i(9*side,0)),38,clock*side*0.53,TEA,10)
		"factory":
			var d := -1.0 if game and game.flipped else 1.0
			for rail in Plan.RAILS:
				var a := Plan.point(plan.fixed[rail[0]])
				var b := Plan.point(plan.fixed[rail[1]])
				for j in 13:
					var t := fposmod(j/13.0+clock*0.094*d,1.0)
					_arrow(v,a.lerp(b,t),a.direction_to(b)*d,15.5,GREEN if d<0 else GOLD)
			for y in [-1,2]:
				for x in [-4,0,4]:
					var q := Vector2i(x,y)
					var show := float(plan.floor.has(q))
					if next:
						show = lerpf(show,float(next.floor.has(q)),phase)
					_bridge(v,Plan.point(q),show)
			for sign_x in [-1,1]:
				var q := Plan.point(Vector2i(sign_x*3,1))+Vector2(33,4)
				v.draw_line(q-Vector2(131,0),q+Vector2(131,0),INK,19,true)
				v.draw_line(q-Vector2(131,0),q+Vector2(131,0),BRASS,11,true)
				for j in range(-5,6):
					v.draw_circle(q+Vector2(24*j,0),3,BLACK)


static func pedal(v, p: Vector2, flipped: bool) -> void:
	v._oval(p+Vector2(0,6),32,26,INK)
	v._oval(p,31,26,BRASS)
	v._oval(p,26,22,GOLD)
	v._oval(p,23,19,TEA if flipped else COPPER)
	var d := Vector2.LEFT if flipped else Vector2.RIGHT
	_arrow(v,p-Vector2(0,8),d,13,IVORY)
	_arrow(v,p+Vector2(0,9),-d,13,IVORY)
	if not v.miniature:
		v._label(p+Vector2(0,-36),"换向",17,IVORY,true)


static func station(v, p: Vector2, key: String, plan: Plan, game) -> void:
	var exit := plan.belt_exit(key,game.flipped if game else false)
	var tray: Dictionary = game.stoves[key] if game else {}
	var ready: bool = game!=null and tray.item!="" and tray.time<=0
	var pending: bool = game!=null and game.incoming.has(key)
	var lamp: Color = GOLD if ready else GREEN if pending else IVORY
	var seat := p-Vector2(0,17)
	v._oval(p+Vector2(0,11),36,25,INK)
	v._oval(p+Vector2(0,6),34,24,COPPER)
	v._oval(seat+Vector2(0,8),35,26,INK)
	v._oval(seat+Vector2(0,4),34,23,BRASS)
	v._oval(seat,33,23,lamp)
	v._oval(seat,27,19,TEA if exit else STEEL)
	if ready:
		v._icon(tray.item,seat-Vector2(0,6),45)
		v._label(seat+Vector2(17,-24),"取" if not tray.to else "等",18,lamp,true)
	elif pending:
		v.draw_circle(seat,10,GREEN,false,4,true)
	elif exit:
		var a := Plan.point(plan.fixed[key])
		var b := Plan.point(plan.fixed[exit])
		_arrow(v,seat,a.direction_to(b),22,lamp)
	else:
		v._label(seat,"取",21,IVORY,true)
	if not v.miniature:
		var label: String = Book.name_of(key)
		if plan.spec.map=="carousel":
			label = label.left(1)+"→"+Book.name_of(exit).left(1)
		else:
			label += "进" if exit else "出"
		v._box(Rect2(p+Vector2(-31,7),Vector2(62,24)),BLACK,7,lamp,1)
		v._label(p+Vector2(0,18),label,16,lamp)


static func cargo(v, game) -> void:
	var plan: Plan = game.plan
	for dest in game.incoming:
		var start: String = game.incoming[dest]
		var tray: Dictionary = game.stoves[start]
		var u: float = 1.0-tray.time/tray.full
		var p := Plan.point(plan.fixed[start])
		if plan.spec.map=="carousel":
			var i := Plan.RING.find(start)
			var d := 1 if Plan.RING[(i+1)%4]==dest else -1
			p = _arc(i+d*u)
		elif plan.spec.map=="bamboo":
			p = Summit.arc(p,Plan.point(plan.fixed[dest]),u)
		else:
			p = p.lerp(Plan.point(plan.fixed[dest]),u)
		if Settings.low_motion:
			p = Plan.point(plan.fixed[start])
		v._oval(p+Vector2(1,1),30,16,INK)
		v._oval(p-Vector2(0,4),28,16,GOLD)
		v._oval(p-Vector2(0,7),24,14,IVORY)
		v._icon(tray.item,p-Vector2(0,19),43)


static func preview(v, plan: Plan, next: Plan) -> void:
	if plan.spec.map=="clockwork":
		for index in [0,2,3,5]:
			var pivot := Plan.point(plan.slots[1 if index<3 else 4])
			var a := Plan.point(plan.slots[index])-pivot
			var p := Plan.point(next.slots[index])
			var angle := QUARTER if index<3 else -QUARTER
			for i in 8:
				v.draw_circle(pivot+a.rotated(angle*i/8.0),3.5,IVORY)
			v.draw_circle(p,30,GREEN,false,4,true)
			_arrow(v,p,(p-pivot).rotated(angle).normalized(),19,GREEN)
	else:
		for port in next.ports:
			var p := Plan.point(next.fixed[port])
			v._box(Rect2(p-Vector2(45,20),Vector2(90,40)),BLACK,10,GREEN,3)
			v._label(p,Book.name_of(port),23,GREEN)
		if plan.spec.map=="factory":
			for i in 4:
				_arrow(v,Plan.point(next.slots[i]),Vector2.RIGHT,26,GREEN)
