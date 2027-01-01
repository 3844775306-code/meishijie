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
var chef := -1
var carried := ""
var origin := -1
var hand := ""
var platter := []
var hand_stack := 0
var hand_sent := false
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
	return {"item":"","extra":[],"sent":false,"parts":[],"time":0.0,"full":0.0,"burn":0.0,"limit":0.0,"to":"","batch":false,"stack":0}


func message(text: String, lifetime := 1.65) -> void:
	note = text
	note_left = lifetime


func active() -> bool:
	return state in ["live","warning"]


func return_tool() -> void:
	if carried:
		placement.gear[origin] = carried
		carried = ""
		origin = -1


func movable_slot(key: String) -> bool:
	return stoves.has(key) and not plan.fixed.has(key) and key.begins_with("s")


func busy_slot(key: String) -> bool:
	var s: Dictionary = stoves[key]
	return s.item!="" or not s.parts.is_empty() or s.time>0 or s.to!="" or incoming.has(key)


func move_tool(key: String) -> bool:
	if state!="live":
		message("等岛台停稳再搬动")
		return false
	if hand or platter:
		message("先放下手里的东西，再搬厨具")
		return false
	if not movable_slot(key):
		message("走到空台旁放下，或点原位放回" if carried else "走到岛台厨具旁再搬，固定工位不能搬")
		return false
	var slot := int(key.substr(1))
	var kind: String = placement.gear[slot]
	if busy_slot(key):
		message("先取走食物，等工位空闲")
		return false
	if not carried:
		if not kind:
			message("这里是空台")
			return false
		origin = slot
		carried = kind
		placement.gear[slot] = ""
		message("搬起"+Book.name_of(carried)+" · 点空台放下")
	else:
		if kind:
			message("请找空台，不能覆盖其他厨具")
			return false
		placement.gear[slot] = carried
		# 台位编号随机关转场。不能把唯一设备留在下一幕够不到的位置。
		for phase in range(orders.wave,orders.stage.phases.size()):
			var probe := Plan.new()
			probe.setup(index,phase,placement)
			if probe.verify():
				placement.gear[slot] = ""
				message("这台厨具换幕后够不到，请换个空位")
				return false
		message("已放下"+Book.name_of(carried))
		carried = ""
		origin = -1
	Sfx.play(&"lift",-10)
	return true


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
	if platter:
		if plan.ports.has(key): return "整盘送"
		return "拆餐" if kind=="tray" and not s.item else "端盘中"
	if kind=="tray" and s.item:
		if hand: return "拼盘" if _can_stack(s,hand) else "已占用"
		if s.extra: return "端整盘"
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
	if platter or not item or not key or plan.ports.has(key) or key=="bin":
		return false
	var kind := plan.equipment_at(key)
	var s: Dictionary = stoves.get(key,empty())
	if s.time>0 or incoming.has(key):
		return false
	if s.item:
		return kind=="tray" and _can_stack(s,item)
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


# 普通空台仍只收一件。托盘的首件沿用 item，后两件各自记录是否走过传菜机关。
func _finished(id: String) -> bool:
	var food := StationLibrary.find_item(id)
	return food!=null and food.price>0 and not food.needs_plate


func _can_stack(s: Dictionary, id: String) -> bool:
	return s.extra.size()<2 and _finished(s.item) and _finished(id)


func _use_tray(key: String, s: Dictionary) -> bool:
	if platter:
		if s.item:
			message("请找空托盘拆餐，或点匹配的订单整盘送出")
			return false
		# 拆餐取最上面的一份，其余原样放回，防止客人离开后整盘卡在手里。
		var top: Dictionary = platter.pop_back()
		_give(top.item,top.sent)
		var first: Dictionary = platter.pop_front()
		s.item = first.item
		s.sent = first.sent
		s.extra = platter
		platter = []
		message("已取下一份，其余留在托盘")
	elif hand:
		if not s.item:
			s.item = hand
			s.sent = hand_sent
			s.stack = hand_stack
		elif _can_stack(s,hand):
			s.extra.append({"item":hand,"sent":hand_sent})
		else:
			message("托盘已满" if s.extra.size()>=2 else "拼盘只收可以直接上桌的成品")
			return false
		_give("")
		if _finished(s.item):
			message("拼盘 %d/3 · 再放成品，空手端走"%(1+s.extra.size()))
	elif s.extra:
		platter = [{"item":s.item,"sent":s.sent}]
		platter.append_array(s.extra)
		stoves[key] = empty()
		message("整盘送给同一桌 · 点空托盘可拆餐")
	elif s.item:
		_give(s.item,s.sent,s.stack)
		stoves[key] = empty()
	else:
		message("托盘可拼 2 至 3 份成品，一次送齐同一桌")
		return false
	return true


func matches_platter(t: Dictionary) -> bool:
	if not platter or t.need.size()!=platter.size(): return false
	var needs: Array = t.need.duplicate()
	for dish in platter:
		if not needs.has(dish.item): return false
		needs.erase(dish.item)
	return true


func _serve_platter(port: String, number: int) -> bool:
	# 先核对全盘（包含重复菜），再逐道交付到同一张小票，只结一次账。
	var target := {}
	for t in orders.live:
		if t.port!=port or (number and t.number!=number) or not matches_platter(t): continue
		if target.is_empty() or (target.first<0 and t.first>=0):
			target = t
	if not target:
		orders.wrong()
		message("拼盘与这桌不符 · 连击中断，点空托盘可拆餐")
		return false
	for dish in platter:
		orders.deliver(port,dish.item,dish.sent,target.number)
		if StationLibrary.find_item(dish.item).on_plate:
			dirty[port] = dirty.get(port,0)+1
	platter.clear()
	message("整盘送齐 · "+orders.last_result)
	Sfx.play(&"coin",-9.0)
	return true


func use_station(key: String) -> bool:
	if carried: return move_tool(key)
	if not active() or not key or not plan.at.values().has(key):
		return false
	var kind := plan.equipment_at(key)
	if not stoves.has(key):
		stoves[key] = empty()
	var s: Dictionary = stoves[key]
	var did := false
	if plan.ports.has(key):
		did = _serve(key)
	elif kind=="tray":
		did = _use_tray(key,s)
	elif platter:
		message("点同一桌整盘送出，或点空托盘拆餐")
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
			message("手里有东西，先放到空台或托盘")
		else:
			_give(s.item,s.sent,s.stack)
			if s.batch:
				_store_batch(s.item)
			stoves[key] = empty()
			did = true
	elif kind=="":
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
			message("先放下手里的东西，再取料")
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


## 只有从设备取出本锅成品时，才产生额外份数。托盘、暂存、转送都不会重复计入。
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
	if carried: return false
	if not active():
		return false
	var t := orders.find_ticket(number)
	if not t or t.port!=port:
		message("这桌已离开")
		return false
	if hand or platter:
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
	if platter: return _serve_platter(key,number)
	if not hand:
		if dirty.get(key,0)>0:
			# 两窗共用回盘槽，拿走的一摞可以暂放或转送。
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
				if boosts.late and orders.total-orders.settled()<=4: speed *= 2
				if boosts.outage and orders.now>=32 and orders.now<47: speed *= 0.5
			if chef>=0 and not plan.fixed.has(key): speed *= RunMode.album.work_rate(chef,plan.equipment_at(key))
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
		elif s.burn>0 and not guiding:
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
		return_tool()
		state = "lost"
		Sfx.play(&"lost",-8.0)
		return
	if state=="warning" or not orders.wave_complete():
		return
	return_tool()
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


var guiding := false


# 每一步都由实际手持物与工位决定，放错台或移动厨具后也能接着学。
func lesson() -> Array:
	if platter: return ["","点空托盘拆餐，取出一份薯条"]
	if carried: return ["s%d"%origin,"点原位放回厨具"]
	if hand=="fries": return [plan.ports.front(),"5/5 点北窗送餐 · 半程内有小费"]
	if hand=="strip": return ["s%d"%placement.gear.find("fryer"),"4/5 点炸锅，下锅炸薯条"]
	if hand=="potato": return ["s%d"%placement.gear.find("board"),"2/5 点切板，把土豆切条"]
	for machine in ["fryer","board"]:
		var key := "s%d"%placement.gear.find(machine)
		var s: Dictionary = stoves[key]
		if s.item:
			if s.time>0: return [key,"等绿条走满，再点一次取出"]
			return [key,"4/5 点炸锅取薯条" if machine=="fryer" else "3/5 再点切板拿薯条坯"]
	return ["potato","1/5 点土豆箱取料 · 首单耐心暂停"]


func tick(dt: float) -> void:
	note_left = maxf(0.0,note_left-dt)
	if guiding and orders.served>0:
		guiding = false
		message("首单完成！第二份已保温，空手点下一张薯条订单送餐。" if reserve.get("fries",0)>0 else "首单完成！看订单继续出餐。",5.5)
	if not guiding and (active() or state=="moving"):
		orders.now += dt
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
	var missed := orders.missed
	orders.expire()
	if missed!=orders.missed:
		message("跑单断连 · 营业额已达标，继续收尾" if orders.earned()>=orders.quota else "跑单断连 · 还差 ¥%d，可用快单追回"%(orders.quota-orders.earned()),2.5)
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
