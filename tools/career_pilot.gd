extends RefCounted
## 试玩只借用员工的菜谱拆解函数，取放与移动走玩家本人的交互入口。
var m
var player
var split := false
var trace: FileAccess
var jobs := preload("res://actors/helper/kitchen_jobs.gd").new()
var stations := {}
var task := {}
var elapsed := 0.0
var pause := 0.0
var actions := 0
var stuck := 0
var burnt := 0
var clog := 0.0
var longest := 0.0
var blocked := 0.0
var anchor := Vector2.ZERO
var path: Array = []
var route_to := ""
var next_check := 0.0
var gs := GameState


func begin(main, file: FileAccess) -> void:
	m = main
	trace = file
	player = m.get_node("Player")
	split = m.get_node("Split").is_active()
	jobs.main = m
	jobs.role = 8
	for st in m.get_node("Stations").get_children():
		if st is Station and st.visible:
			jobs.stations.append(st)
			stations[String(st.name)] = st
	anchor = player.position
	EventBus.station_burnt.connect(_on_burnt)


func _on_burnt() -> void:
	burnt += 1


func _log(op: String, name: String, before: String = "") -> void:
	var after: String = str(gs.hand.id) if gs.hand else ""
	trace.store_csv_line([str(gs.day_index), "%.2f" % elapsed, op, name, before, after,
		str(roundi(player.position.x)), str(roundi(player.position.y))])


func advance(delta: float, play := true) -> void:
	elapsed += delta
	player.touch_move = Vector2.ZERO
	for st in jobs.stations:
		if st.state == 3 or (st.extra.lane and st.extra.burnt):
			clog += delta
	# 员工独立工作时仍按帧记录营业时长和烧焦占锅，不给玩家下达任何任务。
	if not play:
		return
	if pause > 0:
		pause -= delta
		return
	if elapsed > next_check:
		next_check = elapsed + 1
		for guest in m.orders.customers:
			var missing := false
			for it in guest.pending_items():
				if not gs.can_cook(it.id):
					missing = true
				for raw in StationLibrary.inputs_of(it):
					if gs.stock_of(raw) == 0 and gs.money >= gs.shop_price(gs.crate_price_today(raw)):
						m.open_shop_live()
						if gs.buy_crate(raw):
							_log("buy", String(raw))
						m._close_live_shop()
						pause = 0.45
						return
			if missing:
				var offer: Dictionary = m.orders.suggest(guest)
				if offer and m.orders.recommend(guest, offer.index, offer.dish.id):
					_log("change", String(offer.dish.id))
				elif m.orders.decline(guest):
					_log("decline", str(guest.ticket.id))
				pause = 0.25
				return
	if not task:
		task = _next()
	if not task:
		pause = 0.08
		_reset_walk()
		return
	var carrying: bool = gs.hand != null
	# 客机在移动时可能收到房主的空手快照。重新规划已失效的送餐任务。
	if not carrying and not task.has("source"):
		_cancel()
		return
	var dest := String(task.target if carrying else task.source)
	if carrying:
		if gs.hand.needs_plate:
			dest = "PlateRack" if gs.plates_clean > 0 else _stash()
		elif gs.hand.on_plate or (gs.hand.price > 0 and task.action != "feed"):
			var window := _window(gs.hand)
			if window != "":
				dest = window
			elif task.action == "serve":
				dest = _stash()
	var st: Station = stations.get(dest)
	if not st:
		_cancel()
		return
	if task.action == "watch" and st.state != 1:
		_cancel()
		return
	if not carrying and task.action != "watch":
		if st.mode == Station.Mode.PROCESS and not st.has_dispenser():
			var ready := st.extra.result(st)
			if not ready or String(ready.id) != String(task.id):
				_cancel()
				return
		elif not st.can_interact(player):
			_cancel()
			return
	if task.action == "watch" and player.position.distance_to(st.position) <= Station.WATCH_RANGE - 8:
		_reset_walk()
		pause = 0.09
		return
	if player.target == st and task.action != "watch":
		if st.can_interact(player):
			var before: String = str(gs.hand.id) if gs.hand else ""
			m.hud._on_action_pad()
			actions += 1
			_log("E", dest, before)
			pause = 0.13
			if not gs.hand or dest == "Trash" or (carrying and dest != "PlateRack"):
				task = {}
			_reset_walk()
			return
		if carrying:
			if gs.hand.id == &"dirty_plate" and st.washing:
				pause = 0.08
				return
			task = {"target": _stash(), "action":"store"}
			if dest == task.target:
				task.target = "Trash"
			_reset_walk()
			return
		_cancel()
		return
	_walk(st, delta)


func _next() -> Dictionary:
	if gs.hand:
		if gs.hand.id == &"dirty_plate":
			return {"target": "Sink", "action": "wash"}
		return {"target": _stash(), "action": "store"}
	var guests: Array = m.orders.customers.filter(func(g): return g.active and not g.served)
	guests.sort_custom(func(a, b): return _cost(a) < _cost(b))
	jobs.guests = guests
	# 员工跳过亲送单，试玩角色本人可以拿走这些成品。
	# 否则当锅里的成品只剩亲送客需要时，AI 会一直等到客人离开。
	for guest in guests:
		if not guest.ticket.get("manual",false):
			continue
		for dish in guest.pending_items():
			if StationLibrary.is_snack(dish.id):
				continue
			var ready = dish if jobs._source(dish) else jobs._preplate(dish)
			var source = jobs._source(ready)
			var dest = _window(dish)
			if source and dest and (not ready.needs_plate or gs.plates_clean>0):
				return jobs._task("serve",source,stations[dest],ready.id)
	var deliver := jobs._serve()
	if deliver:
		return deliver
	for st in jobs.stations:
		if st.mode == Station.Mode.PROCESS and st.state == 3:
			return {"source":String(st.name), "target":"Trash", "action":"dispose", "id":"burnt"}
	if gs.plates_clean <= 1 and gs.level_of("Sink") < 3:
		var wash := jobs._wash()
		if wash:
			return wash
	for st in jobs.stations:
		if st.state == 1 and st.needs_company and not st.offline() and not (st.name == &"CuttingBoard" and gs.level_of(st.name) == 3):
			if not st._attended() or player.position.distance_to(st.position) <= Station.WATCH_RANGE:
				return {"source":String(st.name), "target":String(st.name), "action":"watch"}
	for guest in guests:
		for dish in guest.pending_items():
			if not gs.can_cook(dish.id):
				continue
			var next := jobs._prepare(dish)
			if next:
				return next
	for st in jobs.stations:
		if st.mode != Station.Mode.PROCESS or st.state != 2:
			continue
		var ready: ItemDef = st.extra.result(st)
		if ready and ready.price > 0 and _window(ready) == "" and not _ingredient_needed(ready, guests):
			return {"source":String(st.name), "target":_stash(), "action":"store", "id":String(ready.id)}
	return {}


func _ingredient_needed(item: ItemDef, guests: Array) -> bool:
	for guest in guests:
		for dish in guest.pending_items():
			for op in StationLibrary.operations(dish):
				if op.recipe.inputs.has(item.id):
					return true
	return false


func _cost(guest) -> float:
	return guest.patience - (100 if guest.ticket.has("course") or guest.ticket.kind == 8 else 0)


func _stash() -> String:
	for st in jobs.stations:
		if st.mode == Station.Mode.TRAY and st.tray_has_room():
			return String(st.name)
	return "Trash"


func _window(item: ItemDef) -> String:
	var candidates: Array = m.orders.customers.filter(func(g): return g.active and g.wants(item))
	candidates.sort_custom(func(a, b): return _cost(a) < _cost(b))
	for g in candidates:
		var name := String(m.ZONE_NAMES[g.zone])
		if not item.on_plate or stations[name].dirty < Station.DIRTY_MAX:
			return name
	return ""


func _cancel() -> void:
	task = {}
	_reset_walk()
	pause = 0.08


func _reset_walk() -> void:
	anchor = player.position
	blocked = 0
	route_to = ""
	path.clear()


func _walk(st: Station, delta: float) -> void:
	if route_to != String(st.name) or path.is_empty():
		route_to = String(st.name)
		path = _route(Vector2i((st.position / 64).floor()))
		blocked = 0
		anchor = player.position
	if player.position.distance_to(anchor) >= 12:
		anchor = player.position
		blocked = 0
	else:
		blocked += delta
		longest = maxf(longest, blocked)
		if blocked > 1.1:
			stuck += 1
			_log("blocked", route_to)
			_cancel()
			return
	while path.size() > 1 and player.position.distance_to(path[0]) < 14:
		path.pop_front()
	if path.is_empty():
		return
	var point: Vector2 = path[0]
	if path.size() == 1:
		point = point.move_toward(st.position, 13)
	var v: Vector2 = point - player.position
	player.touch_move = v.normalized() * minf(1.0, v.length() / 22.0)


func _route(dest: Vector2i) -> Array:
	var start := Vector2i((player.position / 64).floor())
	var queue := [start]
	var came := {start:start}
	var current := start
	while queue:
		current = queue.pop_front()
		if current.distance_squared_to(dest) == 1:
			break
		for dir in KitchenPlan.STEPS:
			var cell: Vector2i = current + dir
			if split and cell == Vector2i(9,8):
				cell += dir
			if not came.has(cell) and KitchenPlan.walkable(cell, gs.kitchen_plan, split):
				came[cell] = current
				queue.append(cell)
	var points := []
	while current != start:
		points.push_front(Vector2(current) * 64 + Vector2.ONE * 32)
		current = came[current]
	if points.is_empty():
		points.append(Vector2(start) * 64 + Vector2.ONE * 32)
	return points
