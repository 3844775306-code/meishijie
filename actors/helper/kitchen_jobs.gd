extends RefCounted
## 规划只读取订单、工位和库存。等人走到料箱/台子，才实际拿货。
var main
var crew := GameState.crew
var stations: Array
var role: int
var focus: String
var rule: int
var guests: Array


func _observe(worker) -> void:
	main = worker.get_parent()
	stations = worker._stations()
	role = worker.role
	focus = crew.team[role].station
	rule = int(crew.team[role].rule)
	guests = main.orders.customers.filter(func(g): return g.active and not g.served)


func choose(worker) -> Dictionary:
	_observe(worker)
	var urgent := _emergency(worker)
	if urgent:
		return urgent
	var rush := crew.under_pressure(guests)
	if crew.directing() and role == 1 and GameState.plates_clean <= 2:
		rule = 0
	if rush or guests.any(func(g): return g.is_urgent()) or (role == 2 and rule == 1) or (role == 3 and rule == 0):
		guests.sort_custom(func(a, b): return a.patience < b.patience)
	# 街坊宴两桌有独立交付目标。保留组内原本的排班顺序，先完成已到店的宴席。
	if guests.any(func(g): return g.ticket.has("course")):
		guests = guests.filter(func(g): return g.ticket.has("course")) + guests.filter(func(g): return not g.ticket.has("course"))
	# 店长开调度时，闲下来的备菜员可先送急单，厨师不用停下手里的锅。
	if role == 0 and rush and focus.is_empty() and guests and guests[0].is_urgent():
		var delivery := _serve()
		if delivery:
			return delivery
	match role:
		1: return _wash()
		3: return _serve()
		4: return _manage()
	for guest in guests:
		for i in guest.orders.size():
			var dish: ItemDef = guest.orders[i]
			if not guest.done[i] and GameState.can_cook(dish.id):
				var next := _prepare(dish)
				if not next.is_empty():
					return next
	if role == 2:
		# 灶具离人太远会停火。没料可投时让厨师回到需要照看的锅边。
		for stove in stations:
			if stove.state == 1 and stove.needs_company and not stove._attended() and not stove.offline() \
					and (focus == "" or focus == String(stove.name)):
				return _task("watch", stove, stove)
	if role == 0 and rule == 0 and not rush:
		return _reserve(worker)
	return {}


# 出发拿料后仍可改派；已经拿在手上的物品必须交接完，不能凭空消失。
func redirect(worker) -> Dictionary:
	_observe(worker)
	return _emergency(worker)


func _emergency(worker) -> Dictionary:
	# 先找马上要糊、送得出去或有位置暂存的菜，再找已经糊住的锅。
	# 只有服务员或启用店长跨岗调度的员工能代送；专岗仍遵守指定工位。
	var assist := crew.directing() and focus == ""
	var choice := {}
	var earliest := INF
	var cleanup := {}
	var nearest := INF
	for st in stations:
		if st.mode != Station.Mode.PROCESS or st.offline():
			continue
		if role in [0, 2] and focus != "" and st.name != StringName(focus):
			continue
		var ready: ItemDef = st.extra.result(st)
		var distance: float = worker.position.distance_to(st.position)
		if ready and ready.id == &"burnt":
			if (role == 2 or role == 4 or assist or (role == 3 and focus == "")) and distance < nearest:
				var clear := _task("dispose", st, _station("Trash"), &"burnt")
				if clear:
					nearest = distance
					cleanup = clear
			continue
		if role == 1 and not assist:
			continue
		var recipe: Recipe = st.active
		var limit := GameState.burn_window(st.name, recipe)
		if limit <= 0 or st.extra.protected(st):
			continue
		var until_ready: float = maxf(0, 1.0 - st.progress) * recipe.process_time / st._speed()
		if not ready and (st.state != 1 or until_ready > minf(1.8, distance / worker.speed + 0.4)):
			continue
		var item := ready if ready else recipe.output_item
		if not item:
			continue
		var left: float = until_ready + limit - st.burn_accum
		if left >= earliest:
			continue
		var rescue := {}
		if role == 3 or assist:
			var dish := StationLibrary.plated_of(item) if item.needs_plate else item
			if dish and dish.price > 0 and (not item.needs_plate or GameState.plates_clean > 0):
				var soon := INF
				for guest in guests:
					if guest.ticket.get("manual",false): continue
					var window := _station(main.ZONE_NAMES[guest.zone])
					if not window or (focus != "" and role == 3 and focus != String(window.name)):
						continue
					if dish.on_plate and window.dirty >= window.DIRTY_MAX:
						continue
					var priority: float = guest.patience - (120 if guest.ticket.has("course") else 0)
					if priority < soon and guest.wants(dish):
						soon = priority
						rescue = _task("serve", st, window, item.id)
		if not rescue and (role == 2 or assist) and left < limit * 0.70:
			for tray in stations:
				if tray.mode == Station.Mode.TRAY and tray.tray_has_room():
					rescue = _task("store", st, tray, item.id)
					if rescue:
						break
		if rescue:
			earliest = left
			choice = rescue
	if not choice:
		choice = cleanup
	if choice:
		choice["priority"] = true
	return choice


func _station(key: String) -> Station:
	for st in stations:
		if st.name == StringName(key):
			return st
	return null


func _task(action: String, source: Station, target: Station, id: StringName = &"") -> Dictionary:
	if not source or not target:
		return {}
	for colleague in main.workers:
		if not colleague.visible or colleague.role == role or colleague.task.is_empty():
			continue
		if colleague._target == target and action in ["feed", "store", "repair", "buy"] and colleague.task.action == action:
			return {}
		if colleague._crate == source and colleague.state == 1 and source.mode in [Station.Mode.PROCESS, Station.Mode.TRAY]:
			return {}
	return {"action": action, "source": String(source.name), "target": String(target.name), "id": String(id)}


func _source(item: ItemDef) -> Station:
	if not item:
		return null
	if StationLibrary.is_snack(item.id) and main.snacks.amount(String(item.id)) > 0:
		return _station("PotatoBox")
	for st in stations:
		if st.mode == Station.Mode.TRAY and st.tray_item == item:
			return st
		if st.mode == Station.Mode.PROCESS and not st.offline() and st.extra.result(st) == item:
			return st
	if item.is_ingredient() and GameState.stock_of(item.id) > 0:
		if item.id == &"cone":
			return _station("IceCreamMachine")
		for st in stations:
			if st.mode == Station.Mode.SOURCE and st.source_item == item:
				return st
	return null


func _preplate(it: ItemDef) -> ItemDef:
	if not it.on_plate:
		return it
	for recipe in StationLibrary.recipes:
		if recipe.output_item == it:
			for raw in recipe.inputs:
				if raw != &"plate":
					return StationLibrary.find_item(raw)
	return it


func _prepare(dish: ItemDef, depth := 0) -> Dictionary:
	if depth > 7 or not dish or _source(dish) or GameState.hand == dish:
		return {}
	var item := _preplate(dish)
	if _source(item) or GameState.hand == item:
		return {}
	for person in main.workers:
		if person._carry == item:
			return {}
	for st in stations:
		if st.offline():
			continue
		if st.state == 1 and st.active and st.active.output_item == item:
			return {}
		if st.extra.lane and st.extra.lane.output_item == item and not st.extra.burnt:
			return {}
	for st in stations:
		if st.mode != Station.Mode.PROCESS or st.offline():
			continue
		for recipe in st._pool():
			if recipe.output_item != item:
				continue
			var can_load: bool = (focus == "" or st.name == StringName(focus))
			if st.state != 0:
				if can_load and recipe.inputs.size() == 1 and (role != 0 or crew.labels(0).has(String(st.name))):
					var single := StationLibrary.find_item(recipe.inputs[0])
					var src := _source(single)
					if src and st.extra.can_add(st, single):
						var second := _task("feed", src, st, single.id)
						if second:
							return second
				continue
			if role == 0 and (recipe.inputs.size() > 1 or not crew.labels(0).has(String(st.name))):
				can_load = false
			var remaining: Array = recipe.inputs.duplicate()
			for id in st.collected:
				if not remaining.has(id):
					can_load = false
					break
				remaining.erase(id)
			for id in remaining:
				var raw := StationLibrary.find_item(id)
				var source := _source(raw)
				if source and can_load and st._accept(raw):
					var next := _task("feed", source, st, id)
					if not next.is_empty():
						return next
				if not source and raw and not raw.is_ingredient():
					var sub := _prepare(raw, depth + 1)
					if not sub.is_empty():
						return sub
	return {}


func _reserve(worker) -> Dictionary:
	var options: Array = []
	var tray: Station
	for st in stations:
		if st.mode == Station.Mode.TRAY and st.tray_has_room():
			tray = st
		if st.name in [&"CuttingBoard", &"Grill", &"Toaster", &"FlourStation", &"RiceCooker"] and not st.offline() and (focus == "" or focus == String(st.name)):
			options.append(st)
	options.sort_custom(func(a, b): return worker.global_position.distance_to(a.global_position) < worker.global_position.distance_to(b.global_position))
	for st in options:
		var output: ItemDef = st._pool()[0].output_item
		var stored := 0
		for other in stations:
			if other.mode == Station.Mode.TRAY:
				stored += int(other.tray_item == output) + int(other.extra.second == output)
		if st.state == 2 and tray and stored < 1 and st.slot == output and st.extra.servings == 1:
			return _task("store", st, tray, output.id)
		if st.state != 0 or stored >= 2:
			continue
		var input: StringName = st.wanted_input()
		var source := _source(StationLibrary.find_item(input))
		if source:
			return _task("feed", source, st, input)
	return {}


func _wash() -> Dictionary:
	var sink := _station("Sink")
	if not sink or sink.washing:
		return {}
	for st in stations:
		if st.mode == Station.Mode.DELIVER and st.dirty > 0 and (focus == "" or focus == String(st.name)):
			if rule == 0 or st.dirty >= 2 or GameState.plates_clean == 0:
				return _task("wash", st, sink, &"dirty_plate")
	return {}


func _serve() -> Dictionary:
	for guest in guests:
		if guest.ticket.get("manual",false): continue
		var target := _station(main.ZONE_NAMES[guest.zone])
		if not target or (focus != "" and focus != String(target.name)):
			continue
		for i in guest.orders.size():
			if guest.done[i]:
				continue
			var item: ItemDef = guest.orders[i]
			if item.on_plate and target.dirty >= target.DIRTY_MAX:
				continue
			if StationLibrary.is_snack(item.id):
				var packet: ItemDef = main.snacks.peek(String(item.id))
				if packet and guest.wants(packet):
					return _task("serve", _station("PotatoBox"), target, item.id)
				for tray in stations:
					if tray.mode == Station.Mode.TRAY and tray.tray_item and tray.tray_item.id == item.id and guest.wants(tray.tray_item):
						return _task("serve", tray, target, item.id)
				continue
			var source := _source(item)
			if source:
				return _task("serve", source, target, item.id)
			if item.on_plate and GameState.plates_clean > 0:
				item = _preplate(item)
				source = _source(item)
				if source:
					return _task("serve", source, target, item.id)
	return {}


func _manage() -> Dictionary:
	var reserve := crew.reserve_cash()
	var broken := _station(GameState.life.breakdown)
	if broken and GameState.money >= reserve + 12:
		return _task("repair", broken, broken)
	if rule == 2:
		return {}
	var needed := {}
	for guest in guests:
		for i in guest.orders.size():
			if not guest.done[i] and GameState.can_cook(guest.orders[i].id):
				var counts := StationLibrary.counts_of(guest.orders[i])
				for id in counts:
					needed[id] = int(needed.get(id, 0)) + int(counts[id])
	if rule == 1:
		for raw in GameState.unlocked_ingredients():
			needed[raw.id] = maxi(2, int(needed.get(raw.id, 0)))
	for id in needed:
		if GameState.stock_of(id) >= int(needed[id]) or GameState.money < reserve + GameState.shop_price(GameState.crate_price_today(id)):
			continue
		for st in stations:
			if st.source_item and st.source_item.id == id:
				return _task("buy", st, st, id)
		return _task("buy", _station("PotatoBox"), _station("PotatoBox"), id)
	return {}
