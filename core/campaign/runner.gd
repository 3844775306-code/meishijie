extends RefCounted
## 手动行走、点地移动、点取工位都沿同一套可走区域。只在相邻位置执行动作。
const Plan := preload("res://core/campaign/floor_plan.gd")
const Kitchen := preload("res://core/campaign/kitchen.gd")
const SPEED := 450.0
const ICE_SPEED := 1.46
const GLIDE := 0.17
var glide := 0.0
var ticket := 0
var game: Kitchen
var pos: Vector2
var face := Vector2.DOWN
var stride := 0.0
var walking := false
var route := []
var target := ""
var reach := 0.0
var aim := Vector2.ZERO
var flight := {}
var motion_start := Vector2.ZERO
var motion_end := Vector2.ZERO
var previous_kind := ""
var trace_actions := false


func setup(service: Kitchen) -> void:
	game = service
	pos = Plan.point(game.plan.spawn)
	previous_kind = game.plan.kind


func stop() -> void:
	route.clear()
	target = ""
	ticket = 0
	glide = 0.0
	aim = Vector2.ZERO
	walking = false


func visit(cell: Vector2i) -> bool:
	if not game.active():
		return false
	var plan := game.plan
	if not plan.floor.has(cell):
		game.message("这里没有路，试试点木地板",1.0)
		return false
	var steps := plan.path(Plan.grid(pos),cell)
	if steps.is_empty():
		game.message("外船已离岸，请在主船边的吊篮取料" if plan.kind=="split" else "前面走不通")
		return false
	stop()
	route = steps
	target = plan.at.get(cell,"")
	return true


func visit_ticket(number: int) -> bool:
	if game.carried:
		game.message("先把厨具放下")
		return false
	var order := game.orders.find_ticket(number)
	if order and visit(game.plan.cell_of(order.port)):
		ticket = number
		return true
	return false


func focus(for_carry := false) -> String:
	var plan := game.plan
	var here := Plan.grid(pos)
	var best := ""
	var merit := -INF
	for d in Plan.STEP:
		var q: Vector2i = here + d
		if not plan.at.has(q):
			continue
		var delta := Plan.point(q)-pos
		var rank := face.dot(delta.normalized())*48 - delta.length()
		if for_carry:
			var key: String = plan.at[q]
			if not game.movable_slot(key): continue
			var has_tool: bool = game.placement.gear[int(key.substr(1))]!=""
			if has_tool==game.carried.is_empty() and not game.busy_slot(key):
				rank += 256.0
		if rank>merit:
			merit = rank
			best = plan.at[q]
	return best


func carry() -> void:
	if game.state!="live":
		game.message("等岛台停稳再搬动")
		return
	var key := focus(true)
	stop()
	if flight:
		game.message("等投掷落地")
		return
	if game.move_tool(key): reach = 0.2


func interact() -> void:
	if not game.active():
		return
	if game.carried:
		carry()
		return
	var key := focus()
	stop()
	if not key:
		game.message("靠近工位，或直接点它",1.0)
		return
	_use(key)


func _use(key: String) -> void:
	var cell := game.plan.cell_of(key)
	var gap := cell.distance_squared_to(Plan.grid(pos))
	if gap!=1 and not (key=="pedal" and gap==0):
		return
	if gap:
		face = (Plan.point(cell)-pos).normalized()
	reach = 0.15
	var did := game.serve_ticket(key,ticket) if ticket else game.use_station(key)
	if trace_actions:
		var ready: float = game.orders.now+game.stoves[key].time
		print("[action] %s %d %.3f %.3f %s"%["ticket_%d"%ticket if ticket else key,int(did),game.orders.now,ready,game.note if not did else ""])
	ticket = 0


func landing(direction: Vector2) -> String:
	if not game.hand:
		return ""
	var chosen := ""
	var nearest := INF
	var dir := direction.normalized() if direction.length()>0.2 else face
	for cell in game.plan.at:
		var key: String = game.plan.at[cell]
		var delta := Plan.point(cell)-pos
		var dist := delta.dot(dir)
		if dist<15 or dist>325 or dist>=nearest or absf(delta.cross(dir))>33:
			continue
		if game.can_receive(key,game.hand) and not game.plan.path(Plan.grid(pos),cell).is_empty():
			nearest = dist
			chosen = key
	return chosen


func throw_food(direction: Vector2) -> bool:
	if not game.active():
		return false
	var key := landing(direction)
	stop()
	if not key:
		game.message("朝向空台、托盘或能接收食材的设备再投")
		return false
	var goal := Plan.point(game.plan.cell_of(key))
	var food := game.hand
	face = (goal-pos).normalized()
	if not game.use_station(key):
		return false
	flight = {"from":pos,"to":goal,"food":food,"elapsed":0.0}
	reach = 0.16
	return true


func _standable(p: Vector2) -> bool:
	for d in [Vector2(-13,-10),Vector2(13,-10),Vector2(-13,10),Vector2(13,10)]:
		if not game.plan.walkable(Plan.grid(p+d)):
			return false
	return true


func _step(delta: float, dir: Vector2) -> void:
	var before := pos
	var icy: bool = game.plan.floor.get(Plan.grid(pos))=="iceway"
	var speed := (SPEED+float(game.boosts.get("walk",0.0)))*(ICE_SPEED if icy else 1.0)
	if game.carried:
		speed *= 0.8
	elif game.chef>=0:
		var plated := false
		if game.hand and game.chef==5:
			var food := StationLibrary.find_item(StringName(game.hand))
			plated = food!=null and food.on_plate
		speed *= RunMode.album.walk_rate(game.chef,not game.hand and not game.platter,plated)
	if not icy:
		glide = 0.0
	elif dir.length()>0.07:
		glide = GLIDE
	elif glide>0:
		dir = face*glide/GLIDE
		glide = maxf(0.0,glide-delta)
	if dir.length()>0.07:
		route.clear()
		ticket = 0
		target = ""
		face = dir.normalized()
		var change := dir.limit_length(1.0)*speed*delta
		for component in [Vector2(change.x,0),Vector2(0,change.y)]:
			if _standable(pos+component):
				pos += component
		# 摇杆踩上去触发一次。点远处工位自动路过时不误切方向。
		if game.plan.fixed.has("pedal") and Plan.grid(pos)==game.plan.fixed.pedal and Plan.grid(before)!=Plan.grid(pos):
			_use("pedal")
	elif not route.is_empty():
		var goal := Plan.point(route[0])
		if goal.distance_to(pos)>1:
			face = (goal-pos).normalized()
		pos = pos.move_toward(goal,speed*delta)
		if pos.is_equal_approx(goal):
			route.pop_front()
			if route.is_empty() and target:
				var key := target
				target = ""
				_use(key)
	walking = before.distance_to(pos)>0.05
	if walking:
		var past := stride
		stride = fposmod(stride+before.distance_to(pos)/59.0,1.0)
		if stride<past:
			Sfx.play(&"step",-21)


func safe_landing() -> Vector2:
	if game.next_plan==null:
		return pos
	var old := Plan.grid(pos)
	var piece: String = game.plan.floor.get(old,"main")
	var dest: Vector2i = old-game.plan.part_origin.get(piece,game.plan.base)+game.next_plan.part_origin.get(piece,game.next_plan.base)
	if game.next_plan.kind=="split" and piece in ["left","right"]:
		dest = game.next_plan.spawn
	elif not game.next_plan.walkable(dest):
		# 收桥或关门时就近让到旁边，保留原来的所在区域。
		dest = game.next_plan.closest(dest)
	if not game.next_plan.walkable(dest) or not game.next_plan.reachable(game.next_plan.spawn).has(dest):
		dest = game.next_plan.spawn
	return Plan.point(dest)


func tick(dt: float, dir := Vector2.ZERO) -> void:
	reach = maxf(0,reach-dt)
	if not flight.is_empty():
		flight.elapsed += dt
		if flight.elapsed>=0.28:
			flight.clear()
	if game.active():
		_step(dt,dir)
	elif game.state!="moving":
		stop()
	var before := game.state
	game.tick(dt)
	if before=="warning" and game.state=="moving":
		stop()
		motion_start = pos
		motion_end = safe_landing()
	if game.state=="moving":
		var u := smoothstep(0,1,1.0-game.transition_left/Kitchen.SHIFT)
		pos = motion_start.lerp(motion_end,u)
	elif previous_kind != game.plan.kind:
		pos = motion_end
		previous_kind = game.plan.kind
