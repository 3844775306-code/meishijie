extends Node
## 订单与顾客：生成订单、匹配出餐、结算当日数据。

@export var customer_scene: PackedScene
@export var menu: Array[ItemDef] = []
## 基础耐心，实际耐心 = 基础 + 成品的 patience_bonus
@export var base_patience := 44.0
## 与场景里的左、中、右出餐口对齐。卡片宽 104，放大反馈时也留出间隙。
const ZONE_X := [352.0, 736.0, 1120.0]
const MAX_CUSTOMERS := 10
const GUEST_GAP := 128.0

var customers: Array[Node] = []
var closed_zone := -1
var declined := 0
var unfinished := 0
var changed := 0
var drinks := 0
var personal := 0
@onready var holders: Node2D = get_node_or_null("../Customers")


func _ready() -> void:
	if menu.is_empty():
		menu = StationLibrary.sellable()


## 左中右三口的开放日。站位、可交互、号牌和开店公告都从这里读取。
const ZONE_START := [13, 1, 31]


func zones_open() -> int:
	return active_zones().size()


func active_zones() -> Array[int]:
	var out: Array[int] = []
	for z in ZONE_START.size():
		if GameState.day_index >= ZONE_START[z] and z != closed_zone:
			out.append(z)
	return out


func _count_in(z: int) -> int:
	var n := 0
	for c in customers:
		if is_instance_valid(c) and int(c.zone) == z:
			n += 1
	return n


## 并列最少时等概率选择。只查询容量时不消耗随机序列。
func _open_zone(randomize_ties := true) -> int:
	var options: Array[int] = []
	var least := MAX_CUSTOMERS
	for z in active_zones():
		var count := _count_in(z)
		if count > least:
			continue
		if count < least:
			options.clear()
			least = count
		options.append(z)
	if options.is_empty():
		return -1
	return options.pick_random() if randomize_ties and options.size() > 1 else options[0]


## 每天开张前由 main 按「今天卖什么」重新注入
func set_menu(list: Array[ItemDef]) -> void:
	menu = list


func can_spawn() -> bool:
	return customers.size() < MAX_CUSTOMERS and _open_zone(false) >= 0


func pack_service() -> Dictionary:
	return {"declined": declined, "unfinished": unfinished,
		"changed": changed, "drinks": drinks, "personal": personal}


func restore_service(data: Dictionary) -> void:
	# 旧档的门外候位没有订单，读档时忽略。
	declined = int(data.get("declined", 0))
	unfinished = int(data.get("unfinished", 0))
	changed = int(data.get("changed", 0))
	drinks = int(data.get("drinks", 0))
	personal = int(data.get("personal", mini(GameState.district.FULL_SUPPORT_ORDERS, GameState.orders_done)))


func admit(reserve := false) -> void:
	var quiet := GameState.plan.reserve_feast and GameState.journey.feast(GameState.day_index)
	var cap := 2 if quiet else MAX_CUSTOMERS
	if customers.size() < cap - int(reserve):
		spawn()


func spawn() -> void:
	if menu.is_empty() or customer_scene == null:
		return
	var z := _open_zone()
	if z < 0 or customers.size() >= MAX_CUSTOMERS:
		return
	var c := customer_scene.instantiate()
	holders.add_child(c)
	c.finished.connect(_on_finished)
	c.zone = z
	customers.append(c)
	if not RunMode.is_career():
		RunMode.challenge.order_for(c)
		_reflow()
		return
	var main := get_parent()
	var real_day: bool = is_instance_valid(main) and "running" in main and main.running
	var ticket := GameState.life.profile(main.time_left) if real_day else {}
	if real_day and main.service_plan:
		var k := clampi(GameState.life.serial,1,main.service_count)
		var row: Array = main.service_plan.batches[0][k]
		ticket["wave"] = row[3]
		ticket["number"] = k
		ticket["manual"] = ticket.has("course") or k%4==1
		if not ticket.has("course") and not ticket.has("reserved") and ticket.get("person",-1)<0:
			ticket["planned"] = row[1]
	var items := _pick_order_list(ticket)
	if real_day and main.service_plan and (items.size()>1 or ticket.manual):
		ticket["manual"] = true
		if not ticket.has("course"): ticket["label"] = "亲送"
	c.setup(items, Vector2(ZONE_X[z], 366), base_patience)
	if real_day:
		main.snacks.assign(c, ticket)
	c.set_ticket(ticket, true)
	_reflow()


## 点哪道菜不是等概率：贵了的少人点、便宜了多人点（GameState.price_weight）。
## 整家店的客流由 GameState.flow_mul() 在生成间隔上体现，两层是分开的：
## 间隔决定"来几个人"，这里决定"这批人往哪道菜上挤"。
func _pick_order(pool: Array[ItemDef] = []) -> ItemDef:
	var source := pool if not pool.is_empty() else menu
	if source.size() < 2:
		return source[0] if source.size() == 1 else null
	var weights := PackedFloat32Array()
	for it in source:
		weights.append(GameState.price_weight(it.id) * GameState.life.demand(it) * GameState.plan.interest(it) * GameState.district.interest(it))
	var roll := randf()
	var total := 0.0
	for w in weights:
		total += w
	roll *= total
	for i in source.size():
		roll -= weights[i]
		if roll <= 0:
			return source[i]
	return source.back()


func _preferred(ticket: Dictionary) -> ItemDef:
	if ticket.has("reserved"):
		var reserved := StationLibrary.find_item(StringName(ticket.reserved))
		if menu.has(reserved):
			return reserved
	var kind := int(ticket.get("kind", 0))
	var person := int(ticket.get("person", ticket.get("party", -1)))
	if person < 0:
		person = int(ticket.get("party", -1))
	var choices: Array[ItemDef] = []
	for it in menu:
		if person >= 0 and GameState.can_cook(it.id):
			if String(it.id) == GameState.life.PEOPLE[person].fav:
				return it
			if (person == 0 and String(it.id) in GameState.life.FRIED) or (person == 1 and it.on_plate) \
					or (person == 2 and String(it.id) in GameState.life.COLD):
				choices.append(it)
		elif kind == 2 and GameState.sell_price(it) <= 25:
			choices.append(it)
		elif kind == 3 and GameState.can_cook(it.id):
			if it.id == &"tomato_egg_plated":
				return it
			choices.append(it)
		elif kind == 1 and (it.price <= 28 or String(it.id) in GameState.life.GRAB):
			choices.append(it)
	if kind == 3 and not choices.is_empty():
		return choices[0]
	return _pick_order(choices)


## 一单最多几道菜（第 57 轮从 2 道放到 4 道：气泡会自己按菜数长高，等待时间也按道数放宽）
const MAX_DISHES := 4


## 一单要几道菜：第 1~3 天一律一道（先把单线跑熟），第 4 天起慢慢有人点两样，
## 到第 10 天以后四成客人会点第二道菜。菜单不够几道就上几道。
func multi_chance() -> float:
	var d := maxi(GameState.day_index, 1)
	if d <= 3:
		return 0.0
	if menu.size() < 2:
		return 0.0
	return clampf(0.10 + float(d - 4) * 0.05, 0.0, 0.40)


## 第 k 道追加菜的概率：第二道按 multi_chance，第三、四道逐级收窄（四道菜本来就该少见）
func _extra_chance(k: int) -> float:
	if k <= 2:
		return multi_chance()
	if k == 3:
		return multi_chance() * 0.50
	return multi_chance() * 0.28


## 避免两个出餐位被同一道复杂菜锁死。熟客、预订和玩家配置的套餐仍按原约定。
func _overloaded(dish: ItemDef) -> bool:
	if not dish or (GameState.can_cook(dish.id) and not dish.on_plate and GameState.STATIONS_OF.get(dish.id, []).size() < 3):
		return false
	for c in customers:
		if is_instance_valid(c) and c.active and c.wants(dish):
			return true
	return false


func _available_alternatives() -> Array[ItemDef]:
	var options: Array[ItemDef] = []
	for dish in menu:
		if GameState.can_cook(dish.id) and not _overloaded(dish):
			options.append(dish)
	return options


## 散点去重，预设套餐允许重复。
func _pick_order_list(ticket: Dictionary = {}) -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	if ticket.has("course"):
		for id in ticket.dishes:
			out.append(StationLibrary.find_item(StringName(id)))
		return out
	GameState.plan.terms(ticket)
	var bundle := GameState.plan.choose_meal(ticket, menu)
	if not bundle.is_empty():
		return bundle
	if ticket.has("planned"):
		for id in String(ticket.planned).split(" "):
			out.append(StationLibrary.find_item(id))
		return out
	var first := _preferred(ticket)
	if first == null:
		return out
	var kind := int(ticket.get("kind", 0))
	if not ticket.has("reserved") and kind != 8 and _overloaded(first):
		var options := _available_alternatives()
		if options:
			first = _pick_order(options)
	out.append(first)
	if ticket.has("reserved") or kind in [1, 2, 3, 5, 8]:
		return out
	var minimum := mini(3, menu.size()) if kind == 6 else 1
	while out.size() < MAX_DISHES:
		if out.size() >= minimum and randf() >= _extra_chance(out.size() + 1):
			break
		var pool: Array[ItemDef] = []
		for it in menu:
			if not out.has(it) and not _overloaded(it):
				pool.append(it)
		if pool.is_empty():
			break
		out.append(_pick_order(pool))
	return out


## 交付一件成品。成功返回 true。
## zone = 出餐口下标（-1 表示不挑口，老调用方式保持原样）。
## 只认"这一个口上、点的是这道菜"的客人——送错口要退回去，所以这里不能顺手塞给别人。
## 一单可能两道菜：这道交上去只划掉一道，人还站着等另一样。
func try_deliver(item: ItemDef, zone := -1, by_player := true) -> bool:
	if item == null:
		return false
	var recipient = null
	for c in customers:
		if not is_instance_valid(c) or not c.active or not c.wants(item) or (zone >= 0 and int(c.zone) != zone):
			continue
		if not by_player and c.ticket.get("manual",false):
			continue
		if not recipient or c.table_order() < recipient.table_order():
			recipient = c
	if not recipient or int(recipient.zone) == closed_zone:
		return false
	if by_player:
		recipient.ticket["personal"] = true
	if int(item.serving.get("miss", 0)) > 0:
		recipient.ticket["mistake"] = true
	if Net.is_host():
		get_parent().coop.contribution(recipient,item)
	if recipient.pending_items().size() > 1:
		Sfx.play(&"bowl", -9.0)
	recipient.serve_dish(item, get_parent().coop.actor if Net.is_host() else 0)
	return true


## 这道菜今天有没有人在等（不管在哪个口）
func has_order_for(item: ItemDef) -> bool:
	if item == null:
		return false
	for c in customers:
		if is_instance_valid(c) and c.active and c.wants(item):
			return true
	return false


## 这道菜该送几号口：找点它、站得最靠前的那位（送错时给玩家一句准话）
func zone_for(item: ItemDef) -> int:
	for c in customers:
		if is_instance_valid(c) and c.active and c.wants(item):
			return int(c.zone)
	return -1


## 1 / 2 / 3，玩家看到的编号就是屏幕从左到右
func zone_label(z: int) -> String:
	return ["1 号口", "2 号口", "3 号口"][clampi(z, 0, 2)]


## 点客人砍价：命中返回那位客人，没点着返回 null
func pick_customer(at: Vector2) -> Node:
	var best: Node = null
	var best_d := 1e9
	for c in customers:
		if not is_instance_valid(c) or not c.active or c.served:
			continue
		var p: Vector2 = c.global_position
		# 人物大约 44 宽、气泡在头顶：点身上和气泡下半都算点到人
		var d := Vector2(at.x - p.x, (at.y - (p.y - 34.0)) * 0.75).length()
		if d < 42.0 and d < best_d:
			best_d = d
			best = c
	return best


## 只有本机店主能改票。点开小票后再对照原顾客，队伍前移不会伤及下一位。
func _modifiable(c) -> bool:
	return RunMode.is_career() and not Net.is_client() and is_instance_valid(c) and c.active and customers.has(c) and not c.served


func suggest(c) -> Dictionary:
	if not _modifiable(c) or c.ticket.has("changed") or c.ticket.has("meal") or c.ticket.has("reserved") \
			or int(c.ticket.get("person", -1)) >= 0 or c.ticket.has("flavors") or c.ticket.has("parts"):
		return {}
	var index := -1
	var work := -1
	for i in c.orders.size():
		var it: ItemDef = c.orders[i]
		if c.done[i] or StationLibrary.is_snack(it.id):
			continue
		var difficulty: int = GameState.STATIONS_OF.get(it.id, []).size() if GameState.can_cook(it.id) else 99
		if difficulty > work:
			index = i
			work = difficulty
	if index < 0:
		return {}
	var old: ItemDef = c.orders[index]
	var best: ItemDef
	var top := -INF
	for it in menu:
		if not GameState.can_cook(it.id) or c.orders.has(it) or StationLibrary.is_snack(it.id):
			continue
		var counts := StationLibrary.counts_of(it)
		if not counts.keys().all(func(id): return GameState.stock_of(id) >= counts[id]):
			continue
		if GameState.sell_price(it) > GameState.sell_price(old):
			continue
		var score := -float(GameState.STATIONS_OF.get(it.id, []).size())
		for family in [GameState.life.COLD, GameState.life.FRIED, GameState.life.GRAB]:
			if String(old.id) in family and String(it.id) in family:
				score += 2.0
		if score > top:
			best = it
			top = score
	return {"index": index, "dish": best} if best else {}


func recommend(c, index: int, id: StringName) -> bool:
	var offer := suggest(c)
	if offer.is_empty() or offer.index != index or offer.dish.id != id:
		return false
	c.orders[index] = offer.dish
	c.ticket.changed = true
	c.pay_mul *= 0.9
	c.restore_done(c.done.duplicate())
	c.set_ticket(c.ticket)
	changed += 1
	EventBus.toast.emit("客人改点%s，整单九折" % offer.dish.display_name)
	return true


func offer_drink(c) -> bool:
	if not _modifiable(c) or c.ticket.has("drink") or not GameState.hand or GameState.hand.id != &"cola":
		return false
	GameState.take_hand()
	c.ticket.drink = true
	c.patience_max += 10.0
	c.patience += 10.0
	c.bar.max_value = c.patience_max
	c.sync_patience_bar()
	drinks += 1
	EventBus.toast.emit("赠送手中冰可乐，客人多等 10 秒")
	return true


func decline(c) -> bool:
	if RunMode.challenge.paced_shift or not _modifiable(c):
		return false
	c.ticket.declined = true
	c._leave(false)
	return true


func account_unfinished() -> void:
	for c in customers:
		if is_instance_valid(c) and c.active and not c.served:
			unfinished += 1
			GameState.orders_lost += 1
			for dish in c.pending_items():
				GameState.ledger.add_count("late", dish.display_name)
			if Net.is_host():
				get_parent().coop.finish(c, false)
			GameState.life.reward(c.ticket, false, c.waited, 0)
			GameState.combo_break()
			GameState.add_rating(-0.07)
			c.freeze_quiet()


func _on_finished(c, was_served: bool, waited: float) -> void:
	if not customers.has(c):
		return
	customers.erase(c)
	if RunMode.flavor.playing and was_served:
		RunMode.flavor.delivery(c,customers)
	if not RunMode.is_career():
		RunMode.challenge.record(c,was_served)
	var joint: int = get_parent().coop.finish(c, was_served) if Net.is_host() else 0
	if joint:
		GameState.bonus(joint)
	if was_served:
		GameState.orders_done += 1
		if c.ticket.get("personal", false):
			personal += 1
		for dish in c.orders:
			GameState.day_sold_add(dish.display_name)
		GameState.wait_total += waited
		# 章节价：老巷与老字号给得痛快，美食节薄利多销；菜价里已经含玩家自己调的那部分
		# 砍过价的客人按他自己认的价付（砍一次 -15%，四舍五入到元）
		var paid: int = int(round(float(c.price_now()) * GameState.chapter_pay))
		GameState.add_money(maxi(paid, 1))
		GameState.ledger.sale(c.orders, maxi(paid, 1))
		Sfx.play(&"coin", -4.0, randf_range(0.98, 1.05))
		# 奖励（第 57 轮）：一单利索就该多给点
		#  ① 快速服务：客人到店 TIP_FAST_WINDOW 秒内就把整单上齐 → 小费
		#  ② 连击：连着不跑单不送错，每满 5 单街坊给一笔赏钱
		var notes: Array[String] = []
		var tip := GameState.life.reward(c.ticket, true, waited, paid)
		if tip > 0:
			GameState.day_tips += tip
			notes.append("%s +¥%d" % [c.ticket.label, tip])
		if c.waited <= GameState.TIP_FAST_WINDOW:
			var ft := GameState.tip_fast(maxi(paid, 1))
			if ft > 0:
				tip += ft
				notes.append("快手上菜 +¥%d" % ft)
		var cb := GameState.combo_hit()
		if cb > 0:
			tip += cb
			notes.append("连击 ×%d 赏 ¥%d" % [GameState.combo, cb])
		if tip > 0:
			GameState.add_money(tip)
		var toast_text := "+%d" % paid
		if not notes.is_empty():
			toast_text += "　" + "　".join(notes)
		EventBus.toast.emit(toast_text)
		# 钱是"看见"才踏实的：让一枚金币从柜台那儿飞向顶栏的钱袋
		if c is Node2D:
			EventBus.coin_fly.emit((c as Node2D).global_position, paid)
		EventBus.order_served.emit(c.order_item)
		# 客人吃上了，街坊嘴里就有句好话（+0.02★）
		GameState.rating_on_served()
	else:
		if RunMode.is_career() and c.ticket.has("wave") and not get_parent().first_missed:
			get_parent().first_missed = "%s第%d单"%[get_parent().service_plan.meals[int(c.ticket.wave)].title,int(c.ticket.number)]
		GameState.life.reward(c.ticket, false, waited, 0)
		GameState.orders_lost += 1
		for dish in c.pending_items():
			GameState.ledger.add_count("late", dish.display_name)
		Sfx.play(&"lost", -10.0)
		# 饿着走了：街上会传"那家店让人干等"，口碑掉得比做错一道重（-0.12★）
		if c.ticket.get("declined", false):
			declined += 1
			GameState.combo_break()
			GameState.add_rating(-0.06)
			EventBus.toast.emit("已婉拒 · 连击中断，口碑 −0.06")
		else:
			var drop := GameState.rating_on_lost()
			EventBus.toast.emit("跑单 -1" + ("　口碑 %.2f★" % drop if drop < -0.001 else ""))
		EventBus.order_lost.emit(c.order_item)
	_reflow()


## 读档恢复：按快照把客人原地摆回去（不走入场动画、不放"来了"的音效）
## 耐心和已等时间用存档里的值覆盖——不然一读档所有人都"满血重来"，等于白嫖
## src 可以是单道菜，也可以是一整单（Array[ItemDef]）
func restore_customer(src: Variant, _slot: int, patience_left: float, waited_in: float,
		zone := -1, pay_mul := 1.0, deals := 0) -> void:
	var empty: bool = src == null or (src is Array and (src as Array).is_empty())
	if empty or customer_scene == null or customers.size() >= MAX_CUSTOMERS:
		return
	var z := zone
	if z < 0:
		# 旧存档只记了"第几个"，按原来那条横队的顺序摊回去（都算 2 号口）
		z = 1
	z = clampi(z, 0, ZONE_X.size() - 1)
	var c := customer_scene.instantiate()
	holders.add_child(c)
	c.finished.connect(_on_finished)
	customers.append(c)
	c.zone = z
	c.setup(src, Vector2(ZONE_X[z], 366), base_patience, true)
	_reflow()
	c.patience = clampf(patience_left, 0.1, c.patience_max)
	c.waited = maxf(waited_in, 0.0)
	if c.has_method("restore_deal"):
		c.call("restore_deal", int(deals), float(pay_mul))
	if c.has_method("sync_patience_bar"):
		c.call("sync_patience_bar")


## 打烊：排队的人安静站住——不掉耐心、不算跑单，也不再接新单。
## 以前打烊后这批人还在跑，会一直往"跑单"里加数，第二天的账都不准。
func freeze_all() -> void:
	for c in customers:
		if is_instance_valid(c) and c.has_method("freeze_quiet"):
			c.freeze_quiet()


## 每组对准自己的窗口。先给右侧顾客留出必要空间，再按从左到右的顺序落位。
## 点单和交单同时发生时，直接更新所有卡片的位置，避免相向移动的动画穿过邻单。
func _reflow() -> void:
	var remaining := customers.size()
	var edge := 64.0
	for z in ZONE_X.size():
		var count := _count_in(z)
		if count == 0:
			continue
		var center: float = ZONE_X[z]
		var start := clampf(center - (count - 1) * GUEST_GAP / 2, edge, 1216.0 - (remaining - 1) * GUEST_GAP)
		for c in customers:
			if is_instance_valid(c) and int(c.zone) == z:
				c.global_position = Vector2(start, 366)
				start += GUEST_GAP
		edge = start
		remaining -= count


func _unhandled_input(event: InputEvent) -> void:
	var pos := Vector2.ZERO
	var hit := false
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
		hit = true
	elif event is InputEventScreenTouch and event.pressed:
		pos = event.position
		hit = true
	if not hit or event.device == InputEvent.DEVICE_ID_EMULATION or Net.inputs_locked():
		return
	var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * pos
	var c := _guest_under(world)
	if c == null:
		return
	if c.bubble.visible and c.bubble.get_global_rect().has_point(world):
		get_parent().hud.desk.receipt.open(int(c.ticket.get("id", 0)))
	else:
		_tap_guest(c)
	get_viewport().set_input_as_handled()


## 点得着的地方算两处：客人身上，或者他头顶那块订单气泡。
## 手指本来就习惯去戳气泡，只认身体会老是戳空。
func _guest_under(world: Vector2) -> Node:
	for guest in customers:
		if not is_instance_valid(guest) or not guest.active or guest.served:
			continue
		if guest.bubble.visible and guest.bubble.get_global_rect().has_point(world):
			return guest
	return pick_customer(world)


## 点一下就整单让价；三次砍满之后再点，就翻出他的小票看明细
func _tap_guest(c: Node) -> void:
	if Net.inputs_locked() or not c.active:
		return
	if c.deals < int(c.MAX_DEALS):
		if Net.is_client():
			Net.request_command("haggle", [int(c.ticket.get("id", 0))])
		else:
			c.haggle()
		return
	var game := get_parent()
	if game and "hud" in game and game.hud and game.hud.desk:
		game.hud.desk.receipt.open(int(c.ticket.get("id", 0)))
