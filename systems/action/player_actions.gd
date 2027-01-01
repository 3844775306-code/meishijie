extends Node
## 玩家在 E 之外还能干的两件事，都收在这里，方便 flow_test 直接调：
##   · 投掷：落点自动吸附到最近的格子，最远 5 格；砸进台子就是"投喂成功"，
##           砸在台面上/走道上就当场报废 —— 走道上的废料会**堵住那一格**。
##   · 搬台子：G 抱起 / G 放下。顶侧那排（顾客站的地方）不能放，取餐口搬不动。

## 扔出去落地了（新手任务靠它认"你试过轮盘了"）
signal thrown(item: ItemDef, accepted: bool)

const GRID := preload("res://scenes/islands.gd")
const WasteScript := preload("res://actors/waste/waste.gd")

const MAX_STEPS := 5          ## 最远 5 格
const FLIGHT_TIME := 0.24     ## 飞一格的基准时间
const CARRY_SPEED := 0.72     ## 抱着台子走路的减速

var carried: Station = null
## 抱起来之前站在哪一格：放不下时用它跟"那格已有的台子"换位
var carry_from := Vector2i(-1, -1)
var _confirm_cell := Vector2i(-1, -1)
var _confirm_station: Station
var _confirm_until := 0
const REACH := 104.0

var main: Node2D
var player: Node2D
var _stations: Node2D


func _ready() -> void:
	main = get_parent()
	player = main.get_node_or_null("Player") if main else null
	_stations = main.get_node_or_null("Stations") if main else null


func _ensure_refs() -> void:
	if main == null:
		main = get_parent()
	if player == null and main:
		player = main.get_node_or_null("Player")
	if _stations == null and main:
		_stations = main.get_node_or_null("Stations")


# ------------------------------------------------------------------ 投掷

## 这一格会被接住吗（决定预览格子是绿还是红）
func will_be_accepted(cell: Vector2i) -> bool:
	_ensure_refs()
	if partner_at(cell): return true
	var st := station_at(cell)
	if st == null or player == null:
		return false
	return st.can_interact(player)


func partner_at(cell: Vector2i) -> bool:
	if not Net.is_online() or not main: return false
	var sync = main.get_node_or_null("NetSync")
	if not sync: return false
	for rp in sync.remotes.values():
		if is_instance_valid(rp) and not rp.hand and rp.target_pos.distance_to(GRID.center_i(cell))<=58:
			return true
	return false


# 只修正沿瞄准方向差一格的空投。保留投向台面的意图，不扩大接取半径或最远距离。
func assisted_cell(origin: Vector2, direction: Vector2, steps: int, sender := 0) -> Vector2i:
	var aim := direction.normalized()*GRID.CELL
	var cell := GRID.cell_of(origin+aim*steps)
	if not Net.is_online() or not main or station_at(cell) or GRID.is_counter(cell): return cell
	var sync = main.get_node_or_null("NetSync")
	if not sync: return cell
	var targets := []
	if sender and not GameState.hand: targets.append(player.global_position)
	for id in sync.remotes:
		var rp = sync.remotes[id]
		if id!=sender and is_instance_valid(rp) and not rp.hand: targets.append(rp.target_pos)
	for n in [steps,steps+1,steps-1]:
		if n<1 or n>MAX_STEPS: continue
		var candidate := GRID.cell_of(origin+aim*n)
		for at in targets:
			if GRID.center_i(candidate).distance_to(at)<=58: return candidate
	return cell


func throw_item(item: ItemDef, from: Vector2, cell: Vector2i) -> void:
	_ensure_refs()
	if item == null or main == null:
		return
	var to := GRID.center_i(cell)
	var cells := maxi(1, int(round(from.distance_to(to) / GRID.CELL)))
	var dur := FLIGHT_TIME * float(cells)

	var ghost := Sprite2D.new()
	ghost.name = "Flying"
	ghost.texture = item.icon
	if item.icon:
		var side := maxf(float(item.icon.get_width()), float(item.icon.get_height()))
		ghost.scale = Vector2.ONE * clampf(46.0 / maxf(side, 1.0), 0.001, 1.0)
	ghost.z_index = 64
	ghost.global_position = from
	main.add_child(ghost)

	if player and player.has_method("set_hand_hidden"):
		player.set_hand_hidden(true)
	Sfx.play(&"ui", -4.0, 0.68)

	var fly := func(t: float) -> void:
		if not is_instance_valid(ghost):
			return
		# 直线飞过去：不再抬一道弧。目标是"东西落哪一格"，走直线眼睛才跟得住，
		# 也不用玩家猜"弧线最高点过去了是不是就偏了"。
		ghost.global_position = from.lerp(to, t)
	var tw := create_tween()
	tw.tween_method(fly, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void: _land(item, cell, ghost))


func _land(item: ItemDef, cell: Vector2i, ghost: Sprite2D, from_peer := 0) -> void:
	if is_instance_valid(ghost):
		ghost.queue_free()
	# 联机：先看搭档是不是正好站在落点上、手还空着 —— 空手接住，这才叫"扔给搭档"
	if from_peer == 0 and GameState.hand != item:
		if player:
			player.set_hand_hidden(false)
		return
	if _catch_by_teammate(item, cell, from_peer):
		return

	if from_peer != 0:
		_land_remote(item, cell, from_peer)
		return

	if player and is_instance_valid(player) and player.has_method("set_hand_hidden"):
		player.set_hand_hidden(false)
	# 飞行途中手上的东西被别的系统换掉了：这一投作废，别动玩家的手
	if GameState.hand != item:
		return

	var st := station_at(cell)
	if st != null and st.can_interact(player):
		st.on_press(player)          # 台子自己把手上的东西拿走
		thrown.emit(item, true)
		return

	GameState.clear_hand()
	_spawn_waste(item, GRID.center_i(cell), not GRID.is_counter(cell))
	Sfx.play(&"burn", -6.0, 1.26)
	EventBus.toast.emit("「%s」摔坏了，捡起后丢进垃圾桶" % item.display_name)
	thrown.emit(item, false)


## 客户端扔的那一投：房主这边替它落地。
## 台子照吃（借用"换手-还原"的老办法），摔了就把客户端的手也清空。
func _land_remote(item: ItemDef, cell: Vector2i, from_peer: int) -> void:
	var st := station_at(cell)
	var sync = main.get_node_or_null("NetSync")
	if st != null and sync and _remote_of(from_peer):
		var old_hand := GameState.hand
		var marked := GameState.hand_dirty_marked
		GameState.pick(item)
		var ok := st.can_interact(player)
		if ok:
			sync.main.coop.actor = from_peer
			if st.mode == Station.Mode.WASH:
				st.remote_owner = from_peer
			st.on_press(player)
			sync.main.coop.actor = 1
			var after := GameState.hand
			GameState.pick(old_hand)
			GameState.hand_dirty_marked = marked
			if after and not _remote_of(from_peer).hand:
				sync._send_hand(from_peer, after)
			thrown.emit(item, true)
			return
		GameState.pick(old_hand)
		GameState.hand_dirty_marked = marked
	if _remote_of(from_peer) and not _remote_of(from_peer).hand:
		Net.hand_to(from_peer, "")
	_spawn_waste(item, GRID.center_i(cell), not GRID.is_counter(cell))
	Sfx.play(&"burn", -6.0, 1.26)
	EventBus.toast.emit("搭档的「%s」摔坏了" % item.display_name)


## 隔断把厨房切成两半之后，联机里"递东西"就靠这一手：
## 落点离搭档够近、他又空着手 → 直接进他的手，谁都不用跑过去捡。
func _catch_by_teammate(item: ItemDef, cell: Vector2i, from_peer: int) -> bool:
	if not Net.is_online() or main == null:
		return false
	var sync = main.get_node_or_null("NetSync")
	if sync == null:
		return false
	var remotes = sync.get("remotes")
	if not (remotes is Dictionary):
		return false
	var center := GRID.center_i(cell)
	if from_peer > 0 and GameState.hand == null and player.global_position.distance_to(center) <= 58.0:
		GameState.pick(item)
		main.coop.passed(from_peer, 1, item)
		thrown.emit(item, true)
		return true
	for id in remotes.keys():
		if int(id) == from_peer:
			continue
		var rp = remotes[id]
		if not is_instance_valid(rp):
			continue
		if rp.hand != null:
			continue
		if rp.target_pos.distance_to(center) > 58.0:
			continue
		Net.hand_to(id, String(item.id), item.serving)
		rp.set_hand(item)
		main.coop.passed(from_peer if from_peer > 0 else 1, int(id), item)
		if from_peer == 0:
			GameState.clear_hand()
			if player and player.has_method("set_hand_hidden"):
				player.set_hand_hidden(false)
		Sfx.play(&"put", -6.0, 1.3)
		EventBus.toast.emit("「%s」传到搭档手上了" % item.display_name)
		thrown.emit(item, true)
		return true
	return false


func _remote_of(peer_id: int):
	var sync = main.get_node_or_null("NetSync") if main else null
	if sync == null:
		return null
	var remotes = sync.get("remotes")
	if not (remotes is Dictionary):
		return null
	return remotes.get(peer_id, null)


## 房主收到"客户端要扔"：从它站的位置、按它给的方向和格数，把它手里那件东西扔出去
func throw_remote(peer_id: int, item: ItemDef, from: Vector2, cell: Vector2i) -> void:
	_ensure_refs()
	if item == null or main == null:
		return
	Net.hand_to(peer_id, "")
	var rp = _remote_of(peer_id)
	if rp and is_instance_valid(rp):
		rp.set_hand(null)
	var to := GRID.center_i(cell)
	var cells := maxi(1, int(round(from.distance_to(to) / GRID.CELL)))
	var dur := FLIGHT_TIME * float(cells)
	var ghost := Sprite2D.new()
	ghost.name = "FlyingRemote"
	ghost.texture = item.icon
	if item.icon:
		var side := maxf(float(item.icon.get_width()), float(item.icon.get_height()))
		ghost.scale = Vector2.ONE * clampf(46.0 / maxf(side, 1.0), 0.001, 1.0)
	ghost.z_index = 64
	ghost.global_position = from
	main.add_child(ghost)
	Sfx.play(&"ui", -4.0, 0.68)
	var fly := func(t: float) -> void:
		if not is_instance_valid(ghost):
			return
		ghost.global_position = from.lerp(to, t)
	var tw := create_tween()
	tw.tween_method(fly, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void: _land(item, cell, ghost, peer_id))


## 废料：台面上的只是脏，走道上的带一块 StaticBody，**那一格就走不过去**
func _spawn_waste(item: ItemDef, at: Vector2, on_floor: bool) -> void:
	_ensure_refs()
	if main == null:
		return
	if item and item.id not in [&"burnt", &"waste"]:
		GameState.ledger.add_count("discarded", item.display_name)
	var w := WasteScript.new()
	w.name = "Waste"
	w.setup(item, on_floor)
	w.position = at + (Vector2.ZERO if on_floor else Vector2(0, -6))
	w.z_index = GRID.depth(GRID.cell_of(at).y) + 3
	main.add_child(w)


# ------------------------------------------------------------------ 搬台子

func is_movable(st) -> bool:
	return st is Station and st.mode != Station.Mode.DELIVER


func nearest_station(radius := REACH) -> Station:
	_ensure_refs()
	if _stations == null or player == null:
		return null
	var best: Station = null
	for c in _stations.get_children():
		if c is Station and c.visible and player.global_position.distance_squared_to(c.global_position) < radius * radius:
			if player.prefers_target(c, best):
				best = c
	return best


func station_at(cell: Vector2i) -> Station:
	_ensure_refs()
	if _stations == null:
		return null
	for c in _stations.get_children():
		if c is Station and c.visible and GRID.cell_of(c.global_position) == cell:
			return c
	return null


## 玩家正前方那一格
func _front_cell() -> Vector2i:
	_ensure_refs()
	if player == null:
		return Vector2i.ZERO
	var dir: Vector2 = player.aim_dir() if player.has_method("aim_dir") else Vector2.DOWN
	return GRID.cell_of(player.global_position + dir * GRID.CELL)


## 直接把一台台子塞进手里（商店买了托盘就走这条）。
## 和 G 搬台子是同一套状态：再点一下 / 按 G 就放下，放下时落存档。
## 手里已经抱着一台时不抢——那台新买的先留在它落地的位置，等人腾出手再挪。
func take_station_in_hand(st: Station, announce := true) -> bool:
	_ensure_refs()
	if st == null or player == null:
		return false
	if carried != null:
		st.set_enabled(true)
		st.visible = true
		return false
	carry_from = Vector2i(-1, -1)
	_confirm_until = 0
	carried = st
	st.reparent(player, true)
	st.position = Vector2(0, -96)
	st.scale = Vector2(0.82, 0.82)
	st.z_index = 57
	st.set_enabled(false)
	st.visible = true
	st.modulate = Color(1, 1, 1, 0.96)
	if announce:
		Sfx.play(&"heave", -13.0, 1.0)
		EventBus.toast.emit("拿到「%s」，找空台面%s" % [st.label_text, "点「放下」" if ScreenFit.touch else "按 G 放下"])
	return true


## 明确面向占用格时允许二次确认换位，方向无效时只吸附到身边的空位。
func placement_cell() -> Vector2i:
	_ensure_refs()
	if player == null:
		return Vector2i.ZERO
	var front := _front_cell()
	if placement_error(front) == "":
		return front
	var here := GRID.cell_of(player.global_position)
	var closest := front
	var best := INF
	for step in KitchenPlan.STEPS:
		var cell: Vector2i = here + step
		if placement_error(cell) != "" or station_at(cell):
			continue
		var dist := GRID.center_i(cell).distance_squared_to(player.global_position)
		if dist < best:
			best = dist
			closest = cell
	return closest


func _divided() -> bool:
	var split := main.get_node_or_null("Split") if main else null
	return split != null and split.is_active()


func confirmed(cell: Vector2i, other: Station) -> bool:
	return cell == _confirm_cell and other == _confirm_station and Time.get_ticks_msec() < _confirm_until


## 那一格上已经有别的台子 —— 但它也能搬、而且我抱起来之前那格还空着：可以换位
func swap_target(cell: Vector2i) -> Station:
	var other := station_at(cell)
	if other == null or other == carried or not is_movable(other):
		return null
	if carry_from.x < 0:
		return null
	if not KitchenPlan.usable(carry_from, GameState.kitchen_plan, _divided()):
		return null
	if station_at(carry_from) != null:
		return null
	return other


## 空串 = 可以放；否则是给玩家看的原因
func placement_error(cell: Vector2i) -> String:
	if GRID.is_top_row(cell):
		return "顶侧那排是顾客站的地方，空出来"
	if not GRID.is_counter(cell):
		return "台子只能摆在柜台上（走道不行）"
	if not KitchenPlan.usable(cell, GameState.kitchen_plan, _divided()):
		return "这格靠不到，换个位置"
	var other := station_at(cell)
	if other != null and other != carried and swap_target(cell) == null:
		return "这一格已经有「%s」了" % other.label_text
	return ""


## 抱起 / 放下。st 由 UI 传（手机点「搬起」时已经知道是哪台），键盘走 G 就自己找身边的。
func toggle_carry(st: Station = null) -> void:
	if carried != null:
		place_carried()
		return
	_ensure_refs()
	if player == null:
		return
	if st == null:
		st = nearest_station()
	if st == null:
		EventBus.toast.emit("手边没有能搬的台子")
		return
	if not is_movable(st):
		EventBus.toast.emit("「%s」是钉死的，搬不动" % st.label_text)
		return
	if player.has_method("cancel_charge"):
		player.cancel_charge()
	carry_from = GRID.cell_of(st.global_position)
	_confirm_until = 0
	carried = st
	st.reparent(player, true)
	st.position = Vector2(0, -96)
	st.scale = Vector2(0.82, 0.82)
	st.z_index = 57
	st.set_enabled(false)
	st.visible = true                 # set_enabled(false) 会顺手隐藏，抱着的时候要看得见
	st.modulate = Color(1, 1, 1, 0.96)
	Sfx.play(&"put", -8.0, 0.84)
	Sfx.play(&"heave", -14.0, randf_range(0.95, 1.06))
	EventBus.toast.emit("抱起「%s」，%s" % [st.label_text, "找空位点「放下」" if ScreenFit.touch else "再按 G 放下"])


func place_carried() -> bool:
	if carried == null:
		return false
	var cell := placement_cell()
	var err := placement_error(cell)
	if err != "":
		EventBus.toast.emit(err)
		return false
	var st := carried
	var other := swap_target(cell)          # 那格有别的台子：跟它换位
	if other and not confirmed(cell, other):
		_confirm_cell = cell
		_confirm_station = other
		_confirm_until = Time.get_ticks_msec() + 2000
		EventBus.toast.emit("将与「%s」交换，2 秒内再按一次确认" % other.label_text)
		return false
	_confirm_until = 0
	carried = null
	if other != null:
		var back := carry_from
		other.reparent(_stations, true)
		other.global_position = GRID.center_i(back)
		other.scale = Vector2.ONE
		other.rotation = 0.0
		other.sync_depth()
		other.set_enabled(true)
		GameState.station_cells[String(other.name)] = back
	st.reparent(_stations, true)
	st.global_position = GRID.center_i(cell)
	st.scale = Vector2.ONE
	st.rotation = 0.0
	st.modulate = Color.WHITE
	st.sync_depth()
	st.set_enabled(true)
	# 手搬的位置也要落存档：和商店换格局时的"自挪位置"读的是同一张表
	GameState.station_cells[String(st.name)] = cell
	SaveManager.save_game()
	Sfx.play(&"put", -6.0, 1.05)
	Sfx.play(&"heave", -16.0, randf_range(1.02, 1.12))
	if other != null:
		EventBus.toast.emit("「%s」和「%s」换了位置" % [st.label_text, other.label_text])
	else:
		EventBus.toast.emit("「%s」挪到第 %d 列了" % [st.label_text, cell.x])
	carry_from = Vector2i(-1, -1)
	return true


## 给备用工位找一格真柜台，优先空岛和没有为将来机器预留的位置。
func park_station(st: Station, preferred := Vector2i(-1, -1)) -> bool:
	_ensure_refs()
	var occupied := {}
	var reserved := {}
	for other in _stations.get_children():
		if not other is Station or other == st:
			continue
		var spot := GRID.cell_of(other.global_position)
		reserved[spot] = true
		if other.visible:
			occupied[spot] = true
	if carried and carried != st:
		occupied[carry_from] = true
	var plan := GameState.kitchen_plan
	var choices: Array = [preferred]
	choices.append_array(KitchenPlan.cells(plan))
	choices.append_array(KitchenPlan.all_cells(plan))
	for allow_reserved in [false, true]:
		for cell in choices:
			if not KitchenPlan.usable(cell, plan, _divided()) or occupied.has(cell):
				continue
			if not allow_reserved and cell != preferred and reserved.has(cell):
				continue
			st.global_position = GRID.center_i(cell)
			GameState.station_cells[String(st.name)] = cell
			return true
	return false


func drop_carried_back() -> void:
	if carried == null:
		return
	var st := carried
	carried = null
	st.reparent(_stations, true)
	st.scale = Vector2.ONE
	st.sync_depth()
	st.rotation = 0
	st.modulate = Color.WHITE
	st.set_enabled(true)
	park_station(st, carry_from)
	carry_from = Vector2i(-1, -1)
