extends Node2D
## 机关以局内时钟为准。柜台占地固定，移动的是工作台及其食材。
var game
var index := -1
var spec: Dictionary
var tiles: Dictionary
var walls := {}
var step := -1
var t := 0.0
var warning := false
var countdown := 0
var reverse := false
var pressed := false
var batch := 0
var fittings := Node2D.new()
const FLOW := {">":Vector2.RIGHT,"<":Vector2.LEFT,"^":Vector2.UP,"v":Vector2.DOWN}

func setup(main,which: int) -> void:
	game = main
	index = which
	spec = KitchenPlan.journeys[index]
	tiles = KitchenPlan.terrain[KitchenPlan.voyage(index)]
	game.add_child(self)
	add_child(fittings)
	fittings.z_index = 1
	fittings.draw.connect(_details)
	game.move_child(self,game.get_node("Islands").get_index())
	var body := StaticBody2D.new()
	body.collision_mask = 0
	add_child(body)
	var box := RectangleShape2D.new()
	box.size = Vector2(64,64)
	for cell in tiles:
		if tiles[cell] not in ["~","=","+"]: continue
		var shape := CollisionShape2D.new()
		shape.shape = box
		shape.position = center(cell)
		body.add_child(shape)
		walls[cell] = shape
	advance_to(0.0)

func center(cell: Vector2i) -> Vector2:
	return Vector2(cell)*64+Vector2(32,32)

func _exit_tree() -> void:
	KitchenPlan.closed.clear()

func _process(delta: float) -> void:
	if not game.running or Net.is_client() or (Net.is_host() and game.coop.paused): return
	var next := t+delta
	if RunMode.challenge.mode=="arena":
		next = maxf(0,RunMode.arena.clock/1000.0)
	advance_to(next)
	if index==8:
		var touching := on_pad(game.get_node("Player").position)
		if Net.is_host():
			for actor in game.get_node("NetSync").remotes.values():
				touching = touching or on_pad(actor.position)
		if touching and not pressed:
			reverse = not reverse
			Sfx.play(&"lift")
		pressed = touching
		if int(t/4)>batch:
			batch = int(t/4)
			transfer()

func on_pad(at: Vector2) -> bool:
	return tiles.get(Vector2i((at/64).floor()))=="!"

func surface(at: Vector2) -> String:
	return str(tiles.get(Vector2i((at/64).floor()),""))

func push(tile: String) -> Vector2:
	return FLOW.get(tile,Vector2.ZERO) * (-95.0 if reverse else 95.0)

func advance_to(seconds: float) -> void:
	var previous := t
	t = seconds
	var period := float(spec.period)
	var turn := floori(t/period) if period>0 else 0
	var remaining := period-fmod(t,maxf(period,1))
	var lead := 5.0 if index==7 else 3.0
	var soon := period>=7 and remaining<=lead
	countdown = ceili(remaining) if soon else 0
	if soon and not warning and t>0:
		var hint: String = {2:"跳板换岸 · 河口可绕行",3:"荷叶沉浮 · 从池边绕行",4:"鸡肉和土豆换位",5:"换车门 · 上方连廊常开",7:"四座工位顺时针转一格",11:"云桥切换 · 走绿标"}.get(index,"换桥")
		EventBus.toast.emit("%d 秒后 · %s"%[countdown,hint])
		Sfx.play(&"ui",-6,1.35)
	warning = soon
	if step!=turn:
		step = turn
		if turn>0: Sfx.play(&"put",-5,0.86)
		KitchenPlan.closed.clear()
		for cell in walls:
			var tile: String = tiles[cell]
			var shut := tile=="~" or (tile=="=" and step%2==1) or (tile=="+" and step%2==0)
			walls[cell].disabled = not shut
			if shut: KitchenPlan.closed[cell] = true
		if walls:
			game._rescue_spawns()
			for worker in game.workers: worker._path.clear()
		if not Net.is_client() and turn>0 and index in [1,6,10]: transfer()
	if index in [4,7] and not Net.is_client():
		rotate_stations(period)
	if int(previous*20)!=int(t*20) or previous==0:
		queue_redraw()
		fittings.queue_redraw()

func rotate_stations(period: float) -> void:
	var progress := 1.0 if Settings.low_motion else smoothstep(0.0,0.8,fmod(t,period))
	var angle := (step-1+progress if step>0 else 0.0)
	var stations = game.get_node("Stations")
	if index==7:
		var pivot := center(Vector2i(9,10))
		var slots := KitchenPlan.slots(GameState.kitchen_plan)
		for key in ["CuttingBoard","Toaster","Wok","RiceCooker"]:
			stations.get_node(key).position = pivot+(center(slots[key])-pivot).rotated(angle*PI/2)
	else:
		var factor := 0.5-0.5*cos(angle*PI)
		stations.get_node("PotatoBox").position.x = lerpf(288,416,factor)
		stations.get_node("ChickenBox").position.x = lerpf(416,288,factor)

func transfer() -> void:
	var left = game.get_node("Stations/Tray")
	var right = game.get_node("Stations/Tray2")
	if not left.visible or not right.visible: return
	if reverse or (index==1 and not left.tray_item):
		var temp = left
		left = right
		right = temp
	if left.tray_item and right.tray_has_room():
		right.receive_item(left.take_tray())
		Sfx.play(&"pickup",-6,1.1)

func _draw() -> void:
	var pulse := 0.0 if Settings.low_motion else t
	if index in [2,5,11]:
		# 分区地面留在操作层下方，脚底和可通行区域始终对应。
		var cuts := [1,9,19] if index==2 else ([1,6,13,19] if index==5 else [1,6,12,19])
		for i in range(cuts.size()-1):
			var deck := Rect2(cuts[i]*64+3,451,(cuts[i+1]-cuts[i])*64-6,442)
			draw_rect(deck,[Color("a34e293a"),Color("48aeac38"),Color("ecc06a36")][i])
			draw_rect(deck,Color("ffe19388"),false,3)
			if index==5:
				for j in 7:
					draw_rect(Rect2(deck.position+Vector2(7,12+j*61),Vector2(5,28)),Color("e4d181"))
	if index==9:
		for i in 38:
			var flake := Vector2(74+fmod(i*173+sin(pulse+i)*11,1120),455+fmod(i*73+pulse*41,425))
			draw_circle(flake,2+i%3,Color(1,1,1,0.57))
	if index==7:
		var pivot := center(Vector2i(9,10))
		draw_circle(pivot,126,Color("54291788"))
		draw_arc(pivot,122,0,TAU,60,Color("ffbd51" if warning else "d1904a"),5,true)
		for j in 12:
			var axis := Vector2.from_angle(j*TAU/12+pulse*0.12)
			draw_line(pivot+axis*118,pivot+axis*128,Color("ffe4a1"),6)

	for cell in tiles:
		var tile: String = tiles[cell]
		var p := center(cell)
		var rect := Rect2(p-Vector2(32,32),Vector2(64,64))
		if walls.has(cell):
			if index in [2,5,11]:
				_crossing(cell,p,tile,pulse)
				continue
			draw_rect(rect,Color("91b7d9" if index==11 else ("41302b" if index==5 else "347e84")))
			for i in 3:
				var q := p+Vector2(6*sin(pulse*2+cell.y+i),-18+i*17)
				draw_line(q-Vector2(13,0),q+Vector2(12,0),Color(0.84,1,1,0.42),2,true)
			if tile=="~": continue
			if not KitchenPlan.closed.has(cell):
				if index==3:
					draw_circle(p,31,Color("276440"))
					draw_circle(p-Vector2(0,3),28,Color("88b94c"))
					for j in 7: draw_line(p,p+Vector2.from_angle(j*TAU/7)*25,Color("baca62"),2)
				else:
					for i in 4:
						draw_rect(Rect2(p+Vector2(-31,-31+i*16),Vector2(62,14)),Color("e9ad60"))
			if warning: draw_rect(rect.grow(-2),Color(1,0.78,0.18,0.7+0.3*sin(pulse*9)),false,5)
		elif FLOW.has(tile):
			draw_rect(rect,Color("553f34"))
			draw_rect(rect.grow(-3),Color("827059"))
			var dir := push(tile).normalized()
			for i in 2:
				var q := p+dir*(fmod(pulse*35,28)-28+28*i)
				draw_polyline(PackedVector2Array([q-dir.orthogonal()*11,q+dir*10,q+dir.orthogonal()*11]),Color("ffdb88"),4,true)
		elif tile=="!":
			draw_circle(p,28,Color("794324"))
			draw_circle(p,22,Color("f9ae3f" if not reverse else "5bd4b3"))
			draw_arc(p,13,0,PI*1.7,18,Color.WHITE,3,true)
		elif tile=="*":
			draw_rect(rect,Color(0.58,0.91,1.0,0.76))
			draw_line(p+Vector2(-18,18),p+Vector2(16,-17),Color("eaffff"),3,true)
			draw_line(p+Vector2(1,19),p+Vector2(15,5),Color.WHITE,1,true)

func _details() -> void:
	var pulse := 0.0 if Settings.low_motion else t
	if warning:
		for cell in walls:
			if tiles[cell]=="~": continue
			var opening := KitchenPlan.closed.has(cell)
			_mark(center(cell),("开" if opening else "关")+str(countdown),opening)
		if index==7:
			var pivot := Vector2i(9,10)
			for offset in [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
				var next := Vector2i(-offset.y,offset.x)
				var mid := center(pivot)+Vector2(offset+next)*53
				var dir := Vector2(next-offset).normalized()
				var tip := mid+dir*14
				fittings.draw_line(mid-dir*14,tip,Color("ffe591"),5,true)
				fittings.draw_polyline(PackedVector2Array([mid+dir.orthogonal()*10,tip,mid-dir.orthogonal()*10]),Color("ffe591"),5,true)
			_mark(center(pivot),str(countdown),false)
		if index==4:
			_mark(Vector2(288,872),("鸡" if step%2==0 else "薯")+str(countdown),true)
			_mark(Vector2(416,872),("薯" if step%2==0 else "鸡")+str(countdown),true)
	if index in [1,6,8,10]:
		var slots := KitchenPlan.slots(GameState.kitchen_plan)
		var a := center(slots.Tray)+Vector2(34,7)
		var b := center(slots.Tray2)-Vector2(34,-7)
		var bamboo := index==10
		fittings.draw_line(a,b,Color("56331e"),23)
		fittings.draw_line(a,b,Color("94ad54" if bamboo else "996332"),18)
		fittings.draw_line(a,b,Color("516d34" if bamboo else "513f37"),11)
		for n in 7:
			var v := fmod(n/7.0+pulse*0.28,1.0)
			var point := a.lerp(b,1.0-v if reverse else v)
			fittings.draw_circle(point,3.5,Color("fff39c"))
	if index in [0,4]:
		for i in 3:
			var x := sin(pulse*0.84+i*2)
			var pos := Vector2(640+92*x,670+sin(i*4.0+pulse)*16)
			if index==4:
				if i>0: break
				fittings.draw_arc(pos,20,0,PI,16,Color("703e29"),8,true)
				fittings.draw_line(pos-Vector2(24,1),pos+Vector2(24,-1),Color("ffd78c"),4)
				fittings.draw_circle(pos-Vector2(6,6),6,Color("fca73b"))
				fittings.draw_circle(pos+Vector2(7,-6),7,Color("a2bd4e"))
			else:
				var dir := signf(cos(pulse*0.84+i*2))
				fittings.draw_line(pos,pos+Vector2(10*dir,3),Color("fa9740"),8,true)
				fittings.draw_circle(pos+Vector2(6*dir,2),3,Color("ffecd9"))
				fittings.draw_line(pos,pos-Vector2(5*dir,5),Color("ffb86d"),3)
				fittings.draw_line(pos,pos-Vector2(5*dir,-2),Color("ffb86d"),3)

# 通行由 advance_to 统一切换，预告只改变灯光，不提前撤掉脚下的桥。
func _mark(p: Vector2, caption: String, opening: bool) -> void:
	fittings.draw_circle(p,21,Color("164536" if opening else "743617"))
	fittings.draw_arc(p,21,0,TAU,24,Color("87f5bf" if opening else "ffce67"),2,true)
	fittings.draw_string(ThemeDB.fallback_font,p+Vector2(-20,6),caption,HORIZONTAL_ALIGNMENT_CENTER,40,17,Color.WHITE)


func _crossing(cell: Vector2i,p: Vector2,tile: String,pulse: float) -> void:
	var box := Rect2(p-Vector2(32,32),Vector2(64,64))
	var shut := KitchenPlan.closed.has(cell)
	var train := index==5
	var clouds := index==11
	draw_rect(box,Color("49372d" if train else ("8c95c1" if clouds else "206865")))
	for j in 4:
		var y := p.y-24+j*16
		if train:
			draw_rect(Rect2(p.x-28,y-6,56,11),Color("624331"))
			draw_line(Vector2(p.x-28,y-6),Vector2(p.x+28,y-6),Color("ae7650"),2)
		elif clouds:
			draw_circle(Vector2(p.x+12*sin(pulse+j),y),14,Color(1,0.91,0.97,0.38))
		else:
			var q := Vector2(p.x+8*sin(j+pulse*1.4),y)
			draw_line(q-Vector2(11,0),q+Vector2(11,0),Color("8de1ca"),2,true)
	if tile=="~": return
	if not shut:
		for j in 5:
			var r := Rect2(p.x-31,p.y-30+j*12,62,11)
			draw_rect(r,Color("e6d6f1" if clouds else ("c0ad90" if train else "ddb069")))
			draw_line(r.position,r.position+Vector2(62,0),Color("fff2c2"),2)
			for dx in [-23,23]: draw_circle(Vector2(p.x+dx,r.position.y+5),1.8,Color("875d35"))
	elif train:
		for dx in [-16,16]:
			draw_rect(Rect2(p.x+dx-15,p.y-30,30,60),Color("33726b"))
			draw_rect(Rect2(p.x+dx-10,p.y-23,20,22),Color("b8dcd8"))
			draw_circle(p+Vector2(dx*0.45,9),3,Color("ffc75b"))
	var light := Color("ee6646" if shut else "62d58b")
	if warning:
		light = Color("ffca44")
		draw_rect(box.grow(-2),light,false,3)
		# 显示即将开放或即将关闭的方向。
		var inward := -1 if shut else 1
		for side in [-1,1]:
			var a := p+Vector2(15*side,0)
			var b := a-Vector2(side*inward*9,0)
			draw_polyline(PackedVector2Array([b+Vector2(0,-9),a,b+Vector2(0,9)]),Color("533523"),7,true)
			draw_polyline(PackedVector2Array([b+Vector2(0,-9),a,b+Vector2(0,9)]),light,4,true)
	for dy in [-26,26]:
		var lamp := p+Vector2(0,dy)
		draw_circle(lamp,7,Color("5d3826"))
		draw_circle(lamp,5,light)
		if warning: draw_circle(lamp,10+3*sin(pulse*8),Color(1,0.78,0.21,0.27))
