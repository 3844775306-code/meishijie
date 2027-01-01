extends Node
## 房主推进整间厨房。客机只处理自己的移动和显示，操作请求按可靠通道执行。
const RemotePlayerScript := preload("res://actors/player/remote_player.gd")
var main
var hud
var stations: Node2D
var player: Node2D
var remotes := {}
const SeatMark := preload("res://actors/player/seat_mark.gd")
var _seats: Array = []
var _ghosts: Array = []
var _ghosts_root: Node2D
var _marked: Dictionary = {}
var _client_locked := false
var _last_recipe := ""
var _stamp := 0
var _received := -1
var _next_chef_send := 0
var panel


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	main = get_parent()
	stations = main.get_node("Stations")
	player = main.get_node("Player")
	hud = main.hud
	Net.kitchen = main
	main.coop.prepare()
	if Net.is_host():
		Net.round_serial += 1
		Net.peer_joined.connect(_on_peer_joined)
		Net.peer_left.connect(_on_peer_left)
		Net.interact_requested.connect(_on_interact)
		Net.throw_requested.connect(_on_throw)
		Net.command_requested.connect(_on_command)
		for id in Net.peer_ids():
			_on_peer_joined(id)
			Net.sync_state(id)
		for c in stations.get_children():
			if c is Station:
				c.remote_result.connect(_on_remote_result)
	else:
		Net.snapshot.connect(_on_snapshot)
		Net.hand_back.connect(_on_hand_back)
		Net.room_failed.connect(_on_room_failed)
		_ghosts_root = Node2D.new()
		_ghosts_root.name = "GhostGuests"
		main.add_child(_ghosts_root)
		_spawn_remote(1, "房主")
		player.global_position = _right_entry()
		var actions = main.actions
		if actions.carried != null:
			actions.drop_carried_back()
	panel = preload("res://ui/coop_panel.gd").new()
	hud.add_child(panel)
	panel.setup(main)


func _right_entry() -> Vector2:
	for col in [14, 15, 12, 16, 13]:
		if not KitchenPlan.is_counter(Vector2i(col, 12), GameState.kitchen_plan):
			return Vector2(64 * col + 32, 800)
	return Vector2(928, 800)


func _exit_tree() -> void:
	if Net.kitchen == main:
		Net.kitchen = null


func _spawn_remote(id: int, who := "") -> void:
	if remotes.has(id):
		return
	var rp := RemotePlayerScript.new()
	rp.name = "Remote%d" % id
	rp.global_position = _right_entry() if id != 1 else Vector2(544, 788)
	main.add_child(rp)
	rp.setup(id, who if not who.is_empty() else main.coop.register(id).name)
	rp.add_to_group(&"watchers")
	remotes[id] = rp
	if Net.is_host():
		_mark_players([1] + remotes.keys())


func _mark_players(roster: Array) -> void:
	# 两端都按房主快照里的出场顺序标号，不改网络包和实际认领人。
	if _seats == roster:
		return
	_seats = roster
	var local := str(Net.local_id())
	SeatMark.write(player, 0)
	if roster.size() <= 1:
		return
	for i in roster.size():
		if str(roster[i]) == local:
			SeatMark.write(player, i + 1)
		elif remotes.has(int(roster[i])):
			SeatMark.write(remotes[int(roster[i])], i + 1)


func _on_peer_joined(id: int) -> void:
	main.coop.register(id)
	_spawn_remote(id)
	Net.hand_to(id, "")


func _on_peer_left(id: int) -> void:
	for c in stations.get_children():
		if c is Station and c.remote_owner == id:
			c.remote_owner = 0
			c.staff_cycle = true
	main.coop.release(main.orders, id)
	_marked.erase(id)
	if remotes.has(id):
		var rp = remotes[id]
		remotes.erase(id)
		main.recover_partner_item(rp.hand)
		rp.queue_free()
	_mark_players([1] + remotes.keys())
	EventBus.toast.emit("搭档离开厨房了")


func _process(delta: float) -> void:
	if not Net.is_host():
		_animate_ghosts(delta)
		return
	for id in remotes.keys():
		var pose := Net.take_pose(id)
		if pose.size() == 3:
			remotes[id].set_remote_pos(Vector2(float(pose[0]), float(pose[1])))
	if main.running and not get_tree().paused:
		main.coop.tick(main, remotes, delta)
	if Net.due():
		Net.broadcast_snapshot(_pack())


func _pack() -> Dictionary:
	_stamp += 1
	var st := {}
	for c in stations.get_children():
		if c is Station and c.visible:
			var row := [String(c.slot.id) if c.slot else "", c.state, c.progress, c.dirty, c.washing,
				_ids(c.collected), String(c.tray_item.id) if c.tray_item else "",
				c.extra.pack() if c.extra.lane or c.extra.second or c.extra.servings > 1 else {},
				c.global_position, c._active_index(), c.burn_accum, c._wash_t, c.tray_item.serving if c.tray_item else {}]
			st[String(c.name)] = row
	var pl := {"1": [player.global_position.x, player.global_position.y, String(GameState.hand.id) if GameState.hand else "", GameState.hand.serving if GameState.hand else {}, player.get_node("ClayActor").chef_index]}
	for id in remotes:
		var rp = remotes[id]
		pl[str(id)] = [rp.target_pos.x, rp.target_pos.y, String(rp.hand.id) if rp.hand else "", rp.hand.serving if rp.hand else {}, rp.visual.chef_index]
	var cus := []
	for c in main.orders.customers:
		if not is_instance_valid(c) or not c.active:
			continue
		var ids := []
		for it in c.orders:
			ids.append(String(it.id))
		cus.append({"pos": c.global_position, "ids": ids, "done": c.done, "ticket": c.ticket,
			"wait": c.waited, "left": c.patience, "max": c.patience_max, "zone": c.zone,
			"price": c.price_now(), "mul": c.pay_mul, "deals": c.deals})
	var staff := []
	for w in main.workers:
		if w.visible:
			staff.append([w.role, w.position, String(w._carry.id) if w._carry else "", w._carry.serving if w._carry else {}])
	return {"terrain":[main.voyage.t,main.voyage.reverse] if main.voyage else [],"seq": _stamp, "round": Net.round_serial, "day": GameState.day_index if main.running else main.opened_day,
		"money": GameState.money, "plates": GameState.plates_clean, "clock": main.time_left,
		"grace": main.grace_left, "personal": main.orders.personal,
		"running": main.running, "shift_failed": main.shift_failed, "blocked": get_tree().paused or not main.running,
		"st": st, "pl": pl, "cus": cus, "stock": GameState.stock, "rating": GameState.rating,
		"lv": GameState.station_levels, "trays": GameState.tray_count, "recipes": GameState.owned_recipes,
		"owned": GameState.owned_stations, "staff": staff, "tips": GameState.day_tips,
		"done": GameState.orders_done, "lost": GameState.orders_lost, "revenue": GameState.day_revenue,
		"coop": main.coop.pack(), "snacks": main.snacks.pack(), "special": GameState.special_line(),
		"forecast": RunMode.challenge.forecast if RunMode.challenge.co_op else (main.wave_caption if main.service_plan else GameState.life.headline(main.time_left)),
		"turnover":RunMode.challenge.revenue, "quota":RunMode.challenge.goal, "shop_goal":main.service_quota, "joint": RunMode.challenge.joint, "wave": RunMode.challenge.wave, "duration": main.day_duration, "outage": GameState.life.outage_left,
		"broken": GameState.life.breakdown, "xp": GameState.plan.xp, "failed": GameState.failed}


func _ids(arr: Array) -> Array:
	var out := []
	for x in arr:
		out.append(String(x))
	return out


func _allowed(peer: int) -> bool:
	return main.running and not get_tree().paused and (peer == 1 or remotes.has(peer))


func _send_hand(peer: int, item: ItemDef) -> void:
	if not remotes.has(peer):
		return
	remotes[peer].set_hand(item)
	Net.hand_to(peer, String(item.id) if item else "", item.serving if item else {})


func _as_peer(peer: int, action: Callable) -> void:
	var host_hand := GameState.hand
	var dirty := GameState.hand_dirty_marked
	main.coop.actor = peer
	GameState.pick(remotes[peer].hand)
	GameState.hand_dirty_marked = bool(_marked.get(peer, false))
	action.call()
	var after := GameState.hand
	_marked[peer] = GameState.hand_dirty_marked if after else false
	GameState.pick(host_hand)
	GameState.hand_dirty_marked = dirty
	main.coop.actor = 1
	_send_hand(peer, after)


func _on_interact(station_name: String, hand_id: String, peer: int) -> void:
	if not _allowed(peer):
		return
	var rp = remotes[peer]
	var st := stations.get_node_or_null(NodePath(station_name)) as Station if station_name.is_valid_identifier() else null
	var expected := String(rp.hand.id) if rp.hand else ""
	if not st or not st.visible or rp.target_pos.distance_to(st.global_position) > 157 or expected != hand_id:
		_send_hand(peer, rp.hand)
		return
	_as_peer(peer, func():
		if st.can_interact(rp):
			if st.mode == Station.Mode.WASH and GameState.level_of("Sink") == 1:
				st.remote_owner = peer
			st.on_press(rp))


func _on_throw(peer: int, origin: Vector2, direction: Vector2, steps: int, hand_id: String) -> void:
	if not _allowed(peer):
		return
	var rp = remotes[peer]
	var item: ItemDef = rp.hand
	if not item or String(item.id) != hand_id or rp.target_pos.distance_to(origin) > 130:
		_send_hand(peer, item)
		return
	var n := clampi(steps, 1, 5)
	var cell: Vector2i = main.actions.assisted_cell(origin + Vector2(0, 26), direction, n, peer)
	main.actions.throw_remote(peer, item, origin, cell)


func _on_command(peer: int, op: String, data: Array) -> void:
	# 造型绑定发送者，每间厨房只接受一次，准备阶段也能同步。
	if op == "chef":
		if data.size() == 1 and remotes.has(peer) and not remotes[peer].appearance_received:
			remotes[peer].visual.set_chef(data[0])
			remotes[peer].appearance_received = true
		return
	if not _allowed(peer):
		return
	if op in ["ping", "claim", "haggle"] and data.size() == 1:
		main.coop.command(main.orders, peer, op, int(data[0]))
	elif op == "claim" and data.size() == 2:
		main.coop.command(main.orders, peer, op, int(data[0]), int(data[1]))
	elif op == "snack" and data.size() == 4 and peer != 1 and main.snacks.FOOD.has(String(data[1])):
		_as_peer(peer, func():
			main.snacks.author = peer
			match data[0]:
				"start": main.snacks.start(main, String(data[1]), false, int(data[3]))
				"act": main.snacks.act(String(data[1]), int(data[2]))
				"collect": main.snacks.collect(String(data[1]))
			main.snacks.author = 1)


func _on_remote_result(peer: int, id: StringName) -> void:
	if remotes.has(peer) and not remotes[peer].hand:
		_send_hand(peer, StationLibrary.find_item(id))
	else:
		GameState.add_plate()


func _on_snapshot(d: Dictionary) -> void:
	if not Net.is_client() or int(d.round) != Net.round_serial or int(d.seq) <= _received:
		return
	if d.running and int(d.day) != main.opened_day:
		return
	if main.voyage and d.get("terrain",[]).size()==2:
		main.voyage.reverse = d.terrain[1]
		main.voyage.advance_to(d.terrain[0])
	var first := _received < 0
	if first or bool(d.running) != main.coop.remote_running:
		if d.running:
			Sfx.score.service(main.opened_day, main.day_duration - float(d.clock))
		else:
			Sfx.score.evening()
	if not first and int(d.done) > GameState.orders_done:
		Sfx.play(&"coin", -5.0)
	_received = int(d.seq)
	GameState.money = int(d.money)
	GameState.money_changed.emit(GameState.money)
	GameState.plates_clean = int(d.plates)
	GameState.rating = float(d.rating)
	GameState.day_revenue = int(d.revenue)
	GameState.orders_done = int(d.done)
	GameState.orders_lost = int(d.lost)
	GameState.day_tips = int(d.tips)
	GameState.station_levels = d.lv
	GameState.owned_stations = d.owned
	GameState.owned_recipes = d.recipes
	GameState.stock = d.stock
	GameState.plan.xp = d.xp
	GameState.life.breakdown = String(d.broken)
	GameState.life.outage_left = float(d.outage)
	GameState.failed = d.failed
	main.shift_failed = d.get("shift_failed",false)
	main.day_duration = float(d.get("duration",main.day_duration))
	main.time_left = float(d.clock)
	main.coop.restore(d.coop, not first and d.running and not d.blocked)
	main.coop.remote_running = d.running
	main.coop.paused = d.blocked
	main.snacks.sync_live(d.snacks, first or d.blocked)
	if _client_locked != bool(d.blocked):
		_client_locked = bool(d.blocked)
		player.set_physics_process(not _client_locked)
		player.set_process_unhandled_input(not _client_locked)
		if _client_locked:
			player.cancel_charge()
			main.snack_panel.hide()
	if GameState.tray_count != int(d.trays):
		GameState.tray_count = int(d.trays)
		main._ensure_trays()
	var current := str(d.recipes.size()) + "/" + str(d.owned.size())
	if current != _last_recipe:
		_last_recipe = current
		GameState.sync_menu()
	if main.orders.closed_zone != main.coop.closed:
		main.orders.closed_zone = main.coop.closed
		main._apply_windows()
	main.get_node("Split").coop_open(main.coop.gate > 0)
	main.grace_left = float(d.get("grace", 0))
	main.orders.personal = int(d.get("personal", 0))
	main.refresh_clock()
	if RunMode.challenge.co_op:
		RunMode.challenge.revenue = int(d.get("turnover",0))
		RunMode.challenge.goal = maxi(1,int(d.get("quota",1)))
		hud.set_time(minf(1.0,float(RunMode.challenge.revenue)/RunMode.challenge.goal),RunMode.challenge.progress())
		hud.set_special("第 %d 波 · 送达 %d/20 · 合做 %d"%[int(d.get("wave",0))+1,d.done,int(d.get("joint",0))])
	elif int(d.get("shop_goal",0))>0:
		hud.set_time(minf(1.0,float(GameState.day_revenue)/d.shop_goal),"营业额 ¥%d / %d"%[GameState.day_revenue,d.shop_goal])
		hud.set_special(d.special)
	elif main.voyage:
		hud.set_special("%s · 送达 %d · 跑单 %d" % [main.voyage.spec.title,d.done,d.lost])
	else:
		hud.set_special(d.special)
	hud.set_forecast(d.forecast)
	for st in stations.get_children():
		if st is Station:
			var enabled: bool = d.st.has(String(st.name))
			if st.visible != enabled:
				st.set_enabled(enabled)
			if enabled:
				st.apply_remote(d.st[String(st.name)])
	for member in main.workers:
		member.visible = false
	for row in d.staff:
		var worker = main.workers[int(row[0])]
		worker.visible = true
		worker.tag.visible = true
		worker.position = row[1]
		worker._hold(StationLibrary.portion(StringName(row[2]), row[3]))
	for id in remotes.keys():
		if not d.pl.has(str(id)):
			remotes[id].queue_free()
			remotes.erase(id)
	for key in d.pl:
		var id := int(key)
		var row: Array = d.pl[key]
		var look := RunMode.album.chef_index(row[4]) if row.size() > 4 else 0
		if id == Net.local_id():
			# 旧房主只发四列。新房主若尚未收到穿戴，低频重试，断线也能恢复。
			var mine: int = player.get_node("ClayActor").chef_index
			if row.size() > 4 and look != mine and Time.get_ticks_msec() >= _next_chef_send:
				Net.request_command("chef", [mine])
				_next_chef_send = Time.get_ticks_msec() + 2000
			continue
		if not remotes.has(id):
			_spawn_remote(id, "房主" if id == 1 else "")
		var rp = remotes[id]
		rp.visual.set_chef(look)
		rp.set_remote_pos(Vector2(float(row[0]), float(row[1])))
		rp.set_hand(StationLibrary.portion(StringName(row[2]), row[3]))
	_mark_players(d.pl.keys())
	_sync_ghosts(d.cus)


## 复用真正的顾客气泡，禁用客机的耐心倒计时和结算。
func _sync_ghosts(list: Array) -> void:
	while _ghosts.size() > list.size():
		var extra = _ghosts.pop_back()
		main.orders.customers.erase(extra)
		extra.queue_free()
	while _ghosts.size() < list.size():
		var guest = main.orders.customer_scene.instantiate()
		_ghosts_root.add_child(guest)
		guest.set_process(false)
		_ghosts.append(guest)
		main.orders.customers.append(guest)
	for i in list.size():
		var row: Dictionary = list[i]
		var g = _ghosts[i]
		var id := int(row.ticket.get("id", -1))
		var revised: bool = row.ticket.has("changed") and not g.ticket.has("changed")
		if g.orders.is_empty() or int(g.ticket.get("id", -2)) != id or g.zone != row.zone or revised:
			var items: Array[ItemDef] = []
			for raw in row.ids:
				items.append(StationLibrary.find_item(StringName(raw)))
			g.zone = int(row.zone)
			g.setup(items, row.pos, 44, true)
		g.global_position = row.pos
		g.set_ticket(row.ticket)
		g.pay_mul = float(row.mul)
		g.deals = int(row.deals)
		g.restore_done(row.done)
		g.waited = float(row.wait)
		g.patience = float(row.left)
		g.patience_max = float(row.max)
		g.bar.max_value = g.patience_max
		g.sync_patience_bar()


func _animate_ghosts(delta: float) -> void:
	for g in _ghosts:
		g._animate_gait(delta)


func _on_hand_back(item_id: String, serving: Dictionary) -> void:
	GameState.pick(StationLibrary.portion(StringName(item_id), serving))


func _on_room_failed(reason: String) -> void:
	EventBus.toast.emit(reason)
	GameState.clear_hand()
	get_tree().paused = false
	if get_tree().current_scene == main:
		get_tree().call_deferred("change_scene_to_file", "res://scenes/main_menu.tscn")
