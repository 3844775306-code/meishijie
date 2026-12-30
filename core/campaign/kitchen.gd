extends RefCounted
## 主线所有食材来自 StationLibrary，不访问生涯库存和账本。stoves 以台面编号为键。
const Book := preload("res://core/campaign/chapters.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
const Orders := preload("res://core/campaign/orders.gd")
const WARN := 3.0
const SHIFT := 2.25
const WASH := 1.15
const PREP := 0.65
const SEND := 1.25
const HAUL := 1.65
const REFILL := 2.0
var orders := Orders.new()
var plan := Plan.new()
var next_plan
var placement: Dictionary
var index: int
var state := "live"
var practice := false
var transition_left := 0.0
var hand := ""
var pocket := ""
var hand_stack := 0
var pocket_stack := 0
var hand_sent := false
var pocket_sent := false
var clean := 0
var dirty := {}
var stoves := {}
var flipped := false
var incoming := {}
var refill := {}
var note := ""
var note_left := 0.0
var recipes := {}
var reserve := {}
var portions := 0
var boosts := {}


func start(n: int, layout: Dictionary, training := false, variant := 0, perks := {}, drill := -1) -> void:
	index = n
	practice = training
	placement = layout.duplicate(true)
	orders.setup(n,variant)
	boosts = perks
	if boosts:
		orders.stage = orders.stage.duplicate(true)
		orders.stage.seconds += boosts.seconds
		orders.patience_bonus = boosts.patience
		orders.extended = boosts.extend
	if drill>=0:
		orders.drill(drill)
		practice = true
	plan.setup(n,orders.wave,placement)
	portions = Book.batch_size(n)
	clean = int(orders.stage.get("plates",0))
	for key in plan.at.values():
		stoves[key] = empty()
	for dish in Book.menu(n):
		reserve[dish] = 0
		for op in StationLibrary.operations(StationLibrary.find_item(dish)):
			var machine: String = Book.GEAR[op.machine]
			if not recipes.has(machine):
				recipes[machine] = []
			if not recipes[machine].has(op.recipe):
				recipes[machine].append(op.recipe)
	orders.arrivals_due(plan.ports)


func empty() -> Dictionary:
	return {"item":"","sent":false,"parts":[],"time":0.0,"full":0.0,"burn":0.0,"limit":0.0,"to":"","batch":false,"stack":0}


func message(text: String, lifetime := 1.65) -> void:
	note = text
	note_left = lifetime


func active() -> bool:
	return state in ["live","warning"]


func swap() -> void:
	if not active():
		return
	var held := hand_stack
	hand_stack = pocket_stack
	pocket_stack = held
	var old := hand
	var marked := hand_sent
	hand = pocket
	hand_sent = pocket_sent
	pocket = old
	pocket_sent = marked
	Sfx.play(&"paper",-12.0)


func _give(id: String, transferred := false, stack := 0) -> void:
	hand_stack = stack if id=="dirty_plate" else 0
	hand = id
	hand_sent = transferred
	if not id.is_empty():
		Sfx.play(&"pickup",-12.0)


## 逐份扣掉已经放入的原料，顺序不限。同样一份不能代替两种配料。
func _missing(recipe: Recipe, parts: Array):
	var remaining: Array = recipe.inputs.duplicate()
	for part in parts:
		var id := StringName(part)
		if not remaining.has(id):
			return null
		remaining.erase(id)
	return remaining


func _feed_recipe(machine: String, parts: Array, ingredient: String):
	for recipe in recipes.get(machine,[]):
		var needed = _missing(recipe,parts)
		if needed!=null and needed.has(StringName(ingredient)):
			return recipe
	return null


func label(key: String) -> String:
	if not key or not plan.at.values().has(key):
		return "交互"
	var kind := plan.equipment_at(key)
	var s: Dictionary = stoves.get(key,empty())
	if plan.ports.has(key):
		if not hand:
			if dirty.get(key,0)>0:
				return "取脏盘×%d"%dirty_count()
			if stocked_ticket(key):
				return "送备餐"
		return "交餐"
	if kind=="bin":
		return "丢弃"
	if kind=="rack":
		return "装盘" if hand else "余盘 %d"%clean
	if kind=="pedal":
		return "换向"
	if s.time>0 or incoming.has(key):
		return "稍等"
	if s.item:
		if s.to:
			return "取回"
		return "取"+Book.name_of(s.item)
	if kind=="belt":
		var dest := plan.belt_exit(key,flipped)
		return "送"+Book.name_of(dest) if dest else "取货口"
	if kind=="sink":
		return "洗盘"
	if kind=="send":
		return "转送"
	if kind in ["","tray"]:
		return "放下"
	if plan.fixed.has(key):
		return "取"+Book.name_of(key)
	if s.parts:
		return "再放料" if hand else "取回"
	return "放入"+Book.name_of(kind)


func can_receive(key: String, item: String) -> bool:
	if not item or not key or plan.ports.has(key) or key=="bin":
		return false
	var kind := plan.equipment_at(key)
	var s: Dictionary = stoves.get(key,empty())
	if s.time>0 or s.item or incoming.has(key):
		return false
	if kind in ["tray",""]:
		return true
	if kind=="sink":
		return item=="dirty_plate"
	if kind=="send":
		return stoves[other_end(key)].item=="" and stoves[other_end(key)].time<=0
	if kind=="belt":
		return not plan.belt_exit(key,flipped).is_empty()
	return _feed_recipe(kind,s.parts,item)!=null


func other_end(key: String) -> String:
	return "sendR" if key=="sendL" else "sendL"


func use_station(key: String) -> bool:
	if not active() or not key or not plan.at.values().has(key):
		return false
	var kind := plan.equipment_at(key)
	if not stoves.has(key):
		stoves[key] = empty()
	var s: Dictionary = stoves[key]
	var did := false
	if plan.ports.has(key):
		did = _serve(key)
	elif kind=="pedal":
		flipped = not flipped
		message("已换向 · 上线向左，下线向右" if flipped else "已换向 · 上线向右，下线向左")
		Sfx.play(&"lift",-13.0)
		did = true
	elif kind=="bin":
		if hand=="dirty_plate":
			message("脏盘送去水槽")
		elif hand:
			if StationLibrary.find_item(hand).on_plate:
				var dest: String = plan.ports[0]
				dirty[dest] = dirty.get(dest,0)+1
			orders.discard()
			_give("")
			did = true
	elif kind=="rack":
		var plated := StationLibrary.plated_of(StationLibrary.find_item(hand)) if hand else null
		if not plated:
			message("把做好的饭菜拿到这里装盘 · 净盘 %d"%clean)
		elif clean<=0:
			message("没有净盘了，去窗口拿脏盘送进水槽")
		else:
			clean -= 1
			_give(plated.id)
			did = true
	elif s.time>0:
		message("还要 %.1f 秒"%s.time,0.7)
	elif incoming.has(key):
		message("送往这里的食物还在路上",0.85)
	elif s.item:
		if hand:
			message("手里有东西，先换手或放到空台")
		else:
			_give(s.item,s.sent,s.stack)
			if s.batch:
				_store_batch(s.item)
			stoves[key] = empty()
			did = true
	elif kind in ["tray",""]:
		if hand:
			s.item = hand
			s.stack = hand_stack
			s.sent = hand_sent
			_give("")
			did = true
		else:
			message("手里有东西时可以暂放在这里")
	elif kind=="belt":
		var destination := plan.belt_exit(key,flipped)
		if not destination:
			message("这里是出口，沿水流反向找入口" if plan.spec.map=="bamboo" else "这里是取货口。点铜踏板换向，再放入食物")
		elif hand:
			s.item = hand
			s.stack = hand_stack
			s.sent = hand_sent
			s.to = destination
			_give("")
			did = true
			if _depart(key,s):
				message("已送往"+Book.name_of(destination)+"，到站取走")
			else:
				message("出口有货，取走后自动发出。空手点这里可取回")
		else:
			message("放入食物，送到"+Book.name_of(destination))
	elif kind=="send":
		if can_receive(key,hand):
			s.item = hand
			s.stack = hand_stack
			s.to = other_end(key)
			s.time = SEND
			s.full = SEND
			_give("")
			did = true
		else:
			message("带上成品，另一头空着时才能转送")
	elif kind=="sink":
		if hand=="dirty_plate":
			s.stack = maxi(1,hand_stack)
			s.time = WASH+0.18*(s.stack-1)
			s.full = s.time
			_give("")
			did = true
		else:
			message("空手去交过餐的窗口拿脏盘")
	elif plan.fixed.has(key):
		if hand:
			message("可以先换手，再取料")
		elif refill.get(key,0.0)>0:
			message("吊篮在路上",0.8)
		else:
			_give(key)
			if plan.kind=="split":
				refill[key] = REFILL
			did = true
	else:
		did = _cook(key,kind,s)
	if did:
		Sfx.play(&"put",-16.0)
	_check_state()
	return did


## 入口与终点都按编号保留。在途的货物不受换向、移窗影响，出口满时留在入口。
func _depart(key: String, s: Dictionary) -> bool:
	if stoves[s.to].item or incoming.has(s.to):
		return false
	incoming[s.to] = key
	s.time = HAUL
	s.full = HAUL
	return true


func partners(kind: String, parts: Array) -> PackedStringArray:
	var matches := PackedStringArray()
	for recipe in recipes.get(kind,[]):
		var remaining = _missing(recipe,parts)
		if remaining==null:
			continue
		for id in remaining:
			if not matches.has(id):
				matches.append(id)
	return matches


func missing_text(kind: String, parts: Array) -> String:
	var options := PackedStringArray()
	for recipe in recipes.get(kind,[]):
		var remaining = _missing(recipe,parts)
		if remaining==null:
			continue
		var names := PackedStringArray()
		for ingredient in remaining:
			names.append(Book.name_of(ingredient))
		options.append("＋".join(names))
	return " 或 ".join(options)


func _cook(key: String, kind: String, s: Dictionary) -> bool:
	if not hand:
		if s.parts:
			_give(s.parts.pop_back())
			if s.parts:
				message("台上还留着"+Book.name_of(s.parts[0]))
			return true
		message("先取食材，再放入"+Book.name_of(kind))
		return false
	var recipe = _feed_recipe(kind,s.parts,hand)
	if recipe==null:
		message(("还缺"+missing_text(kind,s.parts)) if s.parts else "这份食材不能放进"+Book.name_of(kind))
		return false
	s.parts.append(hand)
	if recipe.inputs.size()>s.parts.size():
		message("再放入"+missing_text(kind,s.parts))
	else:
		s.parts.clear()
		s.item = String(recipe.output_item.id)
		s.batch = true
		s.full = recipe.process_time*PREP
		s.time = s.full
		s.limit = recipe.burn_time
		s.burn = s.limit
		Sfx.play(&"cut" if kind=="board" else &"immerse",-12.0)
	_give("")
	return true


## 只有从设备取出本锅成品时，才产生额外份数。托盘、换手、转送都不会重复计入。
## 带盘的菜先存裸餐，实际交付才扣盘。每道菜只保温一锅的余量。
func _store_batch(id: String) -> void:
	if not reserve.has(id):
		var item := StationLibrary.find_item(id)
		var plated := StationLibrary.plated_of(item) if item and item.needs_plate else null
		if not plated or not reserve.has(String(plated.id)):
			return
		id = String(plated.id)
	reserve[id] = portions-1
	message("%s · 保温 %d 份，空手点订单送餐"%[Book.name_of(id),reserve[id]],2.3)


func ready_dish(ticket: Dictionary, require_plate := true) -> String:
	for id in ticket.need:
		if reserve.get(id,0)>0 and (not require_plate or clean>0 or not StationLibrary.find_item(id).on_plate):
			return id
	return ""


func stocked_ticket(port: String) -> int:
	var number := 0
	for t in orders.live:
		if t.port==port and ready_dish(t):
			if t.first>=0:
				return t.number
			if not number:
				number = t.number
	return number


func serve_ticket(port: String, number: int) -> bool:
	if not active():
		return false
	var t := orders.find_ticket(number)
	if not t or t.port!=port:
		message("这桌已离开")
		return false
	if hand:
		var did := _serve(port,number)
		_check_state()
		return did
	var dish := ready_dish(t)
	if not dish:
		message("没有净盘，去窗口取脏盘洗回" if ready_dish(t,false) else "还没有备餐，先做"+Book.name_of(t.need[0]))
		return false
	if not orders.deliver(port,dish,false,number):
		return false
	reserve[dish] -= 1
	if StationLibrary.find_item(dish).on_plate:
		clean -= 1
		dirty[port] = dirty.get(port,0)+1
	message(orders.last_result+" · 保温余 %d"%reserve[dish])
	Sfx.play(&"coin",-9.0)
	_check_state()
	return true


func dirty_count() -> int:
	var count := 0
	for n in dirty.values():
		count += n
	return count


func _serve(key: String, number := 0) -> bool:
	if not hand:
		if dirty.get(key,0)>0:
			# 两窗共用回盘槽，拿走的一摞可以换手、暂放或转送。
			_give("dirty_plate",false,dirty_count())
			dirty.clear()
			message("取回 %d 个脏盘，送到水槽一起洗"%hand_stack)
			return true
		var stocked := stocked_ticket(key)
		if stocked:
			return serve_ticket(key,stocked)
		message("拿着成品到顾客所在的窗口交餐")
		return false
	var item := StationLibrary.find_item(hand)
	if not item or item.price<=0:
		message("先到盘架装盘" if item and item.needs_plate else "这份餐还没做好")
		return false
	if not orders.deliver(key,hand,hand_sent,number):
		message(orders.last_result)
		return false
	if item.on_plate:
		dirty[key] = dirty.get(key,0)+1
	message(orders.last_result,1.25)
	Sfx.play(&"coin",-9.0)
	_give("")
	return true


func _advance_stoves(dt: float) -> void:
	for key in refill:
		refill[key] = maxf(0.0,refill[key]-dt)
	for key in stoves:
		var s: Dictionary = stoves[key]
		if s.time>0:
			var speed := 1.0
			if boosts and key.begins_with("s"):
				speed = boosts.get(plan.equipment_at(key),1.0)*boosts.all
				if boosts.late and orders.left()<20: speed *= 2
				if boosts.outage and orders.now>=32 and orders.now<47: speed *= 0.5
			s.time = maxf(0.0,s.time-dt*speed)
			if s.time<=0:
				if s.to:
					var receive: Dictionary = stoves[s.to]
					receive.stack = s.stack
					receive.item = s.item
					receive.sent = true
					incoming.erase(s.to)
					stoves[key] = empty()
				elif key.begins_with("s") and plan.equipment_at(key)=="sink":
					clean += s.stack
					orders.washed += s.stack
					stoves[key] = empty()
				Sfx.play(&"done",-12.0)
		elif s.to:
			_depart(key,s)
		elif s.burn>0:
			if boosts.get("safe_fry",false) and key.begins_with("s") and plan.equipment_at(key)=="fryer": continue
			s.burn = maxf(0.0,s.burn-dt*float(boosts.get("burn",1.0)))
			if s.burn<=0:
				s.item = "burnt"
				orders.burn()
				message("烧焦了，取走焦块送到垃圾桶")
				Sfx.play(&"burn",-10.0)


func _check_state() -> void:
	if not active():
		return
	if orders.failure and not practice:
		state = "lost"
		Sfx.play(&"lost",-8.0)
		return
	if state=="warning" or not orders.wave_complete():
		return
	if orders.wave+1 < orders.stage.phases.size():
		next_plan = Plan.new()
		next_plan.setup(index,orders.wave+1,placement)
		state = "warning"
		transition_left = WARN
		Sfx.play(&"ping",-8.0)
		return
	orders.finish()
	state = "practiced" if practice else ("lost" if orders.failure else "won")
	Sfx.play(&"lost" if state=="lost" else &"seal",-8.0)


func continue_practice() -> void:
	if state!="lost":
		return
	practice = true
	state = "live"
	_check_state()


func tick(dt: float) -> void:
	note_left = maxf(0.0,note_left-dt)
	if active() or state=="moving":
		orders.now += dt
		if orders.left()<=0 and not practice:
			orders.fail("营业时间到，已交齐 %d / %d 单。趁低谷备好下一波的主菜。"%[orders.served,orders.total])
			if state=="moving":
				_change_deck()
			_check_state()
			return
	if state=="moving":
		transition_left = maxf(0.0,transition_left-dt)
		if transition_left<=0:
			_change_deck()
		return
	if not active():
		return
	_advance_stoves(dt)
	if state=="warning":
		transition_left -= dt
		if transition_left<=0:
			state = "moving"
			transition_left = SHIFT
			Sfx.play(&"lift",-8.0)
		return
	orders.arrivals_due(plan.ports)
	var hint := "试试先看剩余耐心，再决定出餐顺序。"
	if orders.stage.has("plates") and clean==0:
		hint = "盘架已空，记得及时洗回脏盘。"
	orders.expire(hint)
	_check_state()


func _change_deck() -> void:
	# 继续营业的窗口保留脏盘，换边时随对应窗口迁移。
	var remaining := {}
	for key in dirty:
		var dest: String = key
		if not next_plan.ports.has(key):
			dest = next_plan.ports[clampi(plan.ports.find(key),0,next_plan.ports.size()-1)]
		remaining[dest] = remaining.get(dest,0)+dirty[key]
	dirty = remaining
	refill.clear()
	plan = next_plan
	next_plan = null
	for key in plan.at.values():
		if not stoves.has(key):
			stoves[key] = empty()
	orders.next_wave()
	orders.arrivals_due(plan.ports)
	state = "live"
	Sfx.play(&"arrive",-10.0)
