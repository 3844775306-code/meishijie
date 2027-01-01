extends RefCounted
## 每种摊车一条队列。正在做的单锁定口味与已扣原料，收起面板也继续加热。
const CATALOG := preload("res://core/snack_catalog.gd")
const FOOD := CATALOG.FOOD
var jobs: Dictionary = {}
var ready: Dictionary = {}
var parcels: Dictionary = {}
var change := 0
var auto_delay := 0.0
var note := ""
var author := 1


func pack() -> Dictionary:
	return {"jobs": jobs.duplicate(true), "ready": ready.duplicate(), "parcels": parcels.duplicate(true), "change": change, "note": note}


func restore(data: Dictionary) -> void:
	jobs = data.get("jobs", {}).duplicate(true)
	ready = data.get("ready", {}).duplicate()
	parcels = data.get("parcels", {}).duplicate(true)
	change = int(data.get("change", 0))
	note = String(data.get("note", ""))


func _roll(id: String) -> Dictionary:
	var picks := {}
	for part in FOOD[id].steps:
		if part[1] is Array:
			var choices: Array = part[1].duplicate()
			choices.shuffle()
			picks[part[0]] = choices.slice(0, int(part[2]))
	return picks


func assign(guest, ticket: Dictionary) -> void:
	var custom := {}
	for dish in guest.orders:
		if FOOD.has(String(dish.id)):
			custom[String(dish.id)] = _roll(String(dish.id))
	if not custom.is_empty():
		ticket["flavors"] = custom


func requests(main, id: String) -> Array:
	var orders: Array = []
	for guest in main.orders.customers:
		if not guest.active:
			continue
		for i in guest.orders.size():
			if not guest.done[i] and String(guest.orders[i].id) == id:
				orders.append({"zone": int(guest.zone), "ticket": int(guest.ticket.get("id", 0)), "order": guest.ticket.get("flavors", {}).get(id, {})})
	return orders


## 同款不同口味按小票分袋。手里、托盘、服务员和搭档已有的成品不重复制作。
func unprepared(main, id: String) -> Array:
	var todo := requests(main, id)
	if not todo:
		return todo
	var packed: Array = [GameState.hand, main.workers[3]._carry]
	for st in main.get_node("Stations").get_children():
		if st is Station and st.mode == Station.Mode.TRAY:
			packed.append_array([st.tray_item, st.extra.second])
	if main.actions.carried and main.actions.carried.mode == Station.Mode.TRAY:
		packed.append_array([main.actions.carried.tray_item, main.actions.carried.extra.second])
	var sync = main.get_node_or_null("NetSync")
	if sync:
		for remote in sync.remotes.values():
			packed.append(remote.hand)
	for item in packed:
		if not item or String(item.id) != id:
			continue
		for i in todo.size():
			if item.matches_order(todo[i].order):
				todo.remove_at(i)
				break
	return todo


func for_dish(id: String) -> Dictionary:
	if not FOOD.has(id):
		return {}
	var job: Dictionary = jobs.get(FOOD[id].cart, {})
	return job if job.get("id", "") == id else {}


func amount(id: String) -> int:
	return int(ready.get(id, 0))


func _message(text: String, ok := false) -> bool:
	note = text
	change += 1
	return ok


func start(main, id: String, automatic := false, batch := 1) -> bool:
	if not FOOD.has(id) or not GameState.can_cook(StringName(id)) or GameState.plan.paused.has(id):
		return _message("需先配齐设备、配方并上架")
	var info: Dictionary = FOOD[id]
	if jobs.has(info.cart):
		return _message("设备正忙，先完成" + String(FOOD[jobs[info.cart].id].name))
	var count := clampi(batch, 1, 3) if id == "bao" else 1
	var raw := StationLibrary.counts_of(StationLibrary.find_item(StringName(id)))
	for key in raw:
		if GameState.stock_of(key) < count * int(raw[key]):
			return _message("缺少%s，进货后再开火" % StationLibrary.find_item(key).display_name)
	var todo := unprepared(main, id)
	if amount(id) > 0:
		return _message("先取走已做好的" + String(info.name))
	var picks: Dictionary = todo[0].order if todo else {}
	if picks.is_empty():
		picks = _roll(id)
	for key in raw:
		for n in count * int(raw[key]):
			GameState.take_stock(key)
	jobs[info.cart] = {"id": id, "step": 0, "t": 0.0, "cooking": false, "selected": [],
		"wait": 0.0, "batch": count, "order": picks.duplicate(true), "auto": automatic,
		"zone": int(todo[0].zone) if todo else -1, "owner": author, "miss": 0,
		"ticket": int(todo[0].ticket) if todo else 0}
	return _message("取料完成，按步骤制作" if not automatic else "厨师接手" + String(info.name), true)


func step(job: Dictionary) -> Array:
	return FOOD[job.id].steps[int(job.step)]


func _advance(job: Dictionary) -> void:
	job.step += 1
	job.t = 0.0
	job.cooking = false
	job.selected.clear()
	job.wait = 0.0
	change += 1
	note = ""
	var info: Dictionary = FOOD[job.id]
	if job.step < info.steps.size():
		return
	for i in int(job.batch):
		GameState.plan.completed(StationLibrary.find_item(StringName(job.id)))
	if not parcels.has(job.id):
		parcels[job.id] = []
	for i in int(job.batch):
		parcels[job.id].append({"order": job.order.duplicate(true), "zone": int(job.zone),
			"ticket": int(job.get("ticket", 0)), "miss": int(job.miss)})
	ready[job.id] = amount(job.id) + int(job.batch)
	jobs.erase(info.cart)
	if job.auto:
		GameState.crew.job(2)
	elif Net.is_host() and is_instance_valid(Net.kitchen):
		Net.kitchen.coop.register(int(job.owner)).made += int(job.batch)
	note = "%s ×%d 做好，空手取餐" % [info.name, job.batch]
	EventBus.toast.emit(note)
	_completion(job.id)


func _completion(id: String) -> void:
	var cue: StringName = {"milk_tea": &"seal", "bao": &"steam", "malatang": &"bowl", "noodles": &"bowl", "jianbing": &"paper", "wrap": &"paper"}.get(id, &"done")
	Sfx.play(cue, -8.0)


## 仅比较相邻有效的快照。进入房间或中途续玩时只恢复画面。
func sync_live(data: Dictionary, quiet: bool) -> void:
	var old_jobs := jobs
	var old_ready := ready
	var before := change
	restore(data)
	if quiet or change <= before:
		return
	for cart in old_jobs:
		var previous: Dictionary = old_jobs[cart]
		var id: String = previous.id
		if amount(id) > int(old_ready.get(id, 0)):
			_completion(id)
	var alert := false
	for cart in jobs:
		var job: Dictionary = jobs[cart]
		var old: Dictionary = old_jobs.get(cart, {})
		var same: bool = old and old.id == job.id and old.step == job.step
		if window(job) and (not same or not window(old)):
			alert = true
		if job.id == "milk_tea" and old.get("id", "") == job.id and old.step < 2 and job.step >= 2:
			if not job.order.get("冰量", []).has("去冰"):
				Sfx.play(&"ice", -8.0)
	if alert:
		Sfx.play(&"alarm", -7)


func window(job: Dictionary) -> bool:
	var part := step(job)
	return job.cooking and part.size() == 3 and not part[1] is Array and job.t >= float(part[1])


func act(id: String, index := 0, automatic := false) -> bool:
	var job := for_dish(id)
	if job.is_empty() or float(job.wait) > 0 or (not automatic and job.auto):
		return false
	var part := step(job)
	if part[1] is Array:
		if index < 0 or index >= part[1].size():
			return false
		var pick: String = part[1][index]
		if not job.order[part[0]].has(pick):
			job.miss += 1
			job.wait = 0.65
			return _message("口味不对，重新核对小票")
		if job.selected.has(pick):
			return false
		if part[0] == "冰量" and pick != "去冰":
			Sfx.play(&"ice", -8.0)
		job.selected.append(pick)
		change += 1
		if job.selected.size() >= int(part[2]):
			_advance(job)
		return true
	if not job.cooking:
		job.cooking = true
		if part[0] in ["摊匀面糊", "煎饼皮", "翻炒", "煎面皮", "翻面"]:
			Sfx.play(&"scrape", -9.0)
		job.t = 0.0
		return _message("进行中…", true)
	if not window(job) or index < 0 or index >= int(part[2]) or job.selected.has(index):
		return false
	job.selected.append(index)
	change += 1
	if job.selected.size() >= int(part[2]):
		_advance(job)
	return true


func peek(id: String) -> ItemDef:
	if amount(id) <= 0:
		return null
	var queue: Array = parcels.get(id, [])
	return StationLibrary.portion(StringName(id), queue.front() if queue else {})


func put_back(item: ItemDef) -> void:
	var id := String(item.id)
	if not parcels.has(id):
		parcels[id] = []
	parcels[id].push_front(item.serving.duplicate(true))
	ready[id] = amount(id) + 1
	change += 1


func take(id: String) -> ItemDef:
	if amount(id) < 1:
		return null
	var item := peek(id)
	ready[id] = amount(id) - 1
	if parcels.get(id, []):
		parcels[id].pop_front()
	change += 1
	return item


func collect(id: String) -> bool:
	if GameState.hand:
		return _message("先放下手里的东西")
	var item := take(id)
	if not item:
		return false
	GameState.pick(item)
	var detail := item.serving_label()
	return _message("取到" + item.display_name + (" · " + detail if detail else ""), true)


func duration(job: Dictionary) -> float:
	var part := step(job)
	return float(part[1]) + (2.0 if int(part[2]) == 3 else 1.35) if part.size() == 3 and not part[1] is Array else float(part[1])


func tick(main, delta: float) -> void:
	if Net.is_client():
		return
	for cart in jobs.keys():
		var job: Dictionary = jobs[cart]
		if job.auto and GameState.crew.left(2) <= 0:
			job.auto = false
			_message("厨师下班，请接手余下的工序")
		if job.wait > 0.0:
			job.wait -= delta
			if job.wait <= 0:
				change += 1
			continue
		if not job.cooking:
			continue
		var part := step(job)
		var item := StationLibrary.find_item(StringName(job.id))
		var speed := GameState.station_speed(cart) * GameState.plan.speed(cart, item)
		GameState.ledger.busy(ShopCatalog.station_label(StringName(cart)), delta)
		var before := window(job)
		job.t += delta * (1.0 if before else speed)
		if part.size() < 3:
			if job.t >= float(part[1]):
				_advance(job)
			continue
		if window(job) and not before:
			change += 1
			Sfx.play(&"alarm", -7.0)
		if job.t >= duration(job):
			job.miss += 1
			job.selected.clear()
			job.cooking = false
			job.t = 0
			if job.miss >= 2 and GameState.level_of(cart) < 3:
				GameState.ledger.add_count("discarded", item.display_name)
				jobs.erase(cart)
				_message("火候过头，食材焦糊了，请重新取料")
				Sfx.play(&"burn", -10.0)
			else:
				_message("错过火候，重新加热，再进绿区时点按")
	_chef(main, delta)


func chef_busy() -> bool:
	return jobs.values().any(func(job): return job.auto)


func _chef(main, delta: float) -> void:
	if GameState.crew.left(2) <= 0 or main.workers.size() <= 2 or main.workers[2].state != 0:
		return
	auto_delay -= delta
	if auto_delay > 0:
		return
	auto_delay = 0.42 / GameState.crew.speed(2)
	for job in jobs.values():
		if not job.auto:
			continue
		var part := step(job)
		if part[1] is Array:
			var choices: Array = job.order[part[0]]
			act(job.id, part[1].find(choices[job.selected.size()]), true)
		elif not job.cooking or window(job):
			act(job.id, job.selected.size(), true)
		return
	var focused: String = GameState.crew.team[2].station
	var waiting: Array = main.orders.customers.duplicate()
	if GameState.crew.under_pressure(waiting) or GameState.crew.team[2].rule == 1:
		waiting.sort_custom(func(a, b): return a.patience < b.patience)
	for guest in waiting:
		for i in guest.orders.size():
			var dish: ItemDef = guest.orders[i]
			var id := String(dish.id)
			if not FOOD.has(id) or guest.done[i] or jobs.has(FOOD[id].cart) or amount(id) > 0:
				continue
			if focused != "" and focused != FOOD[id].cart:
				continue
			if unprepared(main, id).is_empty():
				continue
			if GameState.can_cook(dish.id) and GameState.can_make(dish):
				start(main, id, true)
				return


func clear_unsold() -> void:
	for id in ready:
		if amount(id) > 0:
			GameState.ledger.add_count("discarded", FOOD[id].name, amount(id))
	for job in jobs.values():
		GameState.ledger.add_count("discarded", FOOD[job.id].name, int(job.batch))
	jobs.clear()
	ready.clear()
	parcels.clear()
	change += 1
