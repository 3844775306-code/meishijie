extends RefCounted
## 现场协作只由房主记账。认领是给队友的提示，另一人仍能补上余下的菜。
const PINGS := ["我来备菜", "帮忙出餐", "缺原料", "帮忙洗盘", "一起开门", "接住！", "需要米饭", "给我盘子", "锅快糊了"]
var actor := 1
var members: Dictionary = {}
var streak := 0
var reward := 0
var passes := 0
var ping_text := ""
var ping_left := 0.0
var pad_a := Vector2(480, 544)
var pad_b := Vector2(736, 544)
var plates := [false, false]
var gate := 0.0
var cooldown := 0.0
var openings := 0
var closed := -1
var paused := false
var remote_running := true
var handoffs := {}
var lesson := 0.0


func register(id: int) -> Dictionary:
	var key := str(id)
	if not members.has(key):
		members[key] = {"name": "房主" if id == 1 else "搭档 %d" % maxi(members.size(), 1),
			"dishes": 0, "made": 0, "passes": 0, "orders": 0, "claims": 0, "wash": 0}
	return members[key]


func prepare() -> void:
	register(1)
	for side in [0, 1]:
		for y in [8, 9, 7, 11, 12, 13]:
			var x := 7 if side == 0 else 11
			if not KitchenPlan.is_counter(Vector2i(x, y), GameState.kitchen_plan):
				if side == 0:
					pad_a = Vector2(x * 64 + 32, y * 64 + 32)
				else:
					pad_b = Vector2(x * 64 + 32, y * 64 + 32)
				break


func release(orders, id: int) -> void:
	for guest in orders.customers:
		if guest.ticket.get("claim", 0) == id:
			guest.ticket.claim = 0
		var parts: Dictionary = guest.ticket.get("parts", {})
		for k in parts.keys():
			if int(parts[k]) == id:
				parts.erase(k)
		guest.set_ticket(guest.ticket)


func command(orders, id: int, op: String, value: int, part := -1) -> bool:
	if op == "ping" and value >= 0 and value < PINGS.size():
		ping_left = 3.0
		ping_text = "%s　%s" % [register(id).name, PINGS[value]]
		Sfx.play(&"ping", -6.0)
		return true
	for guest in orders.customers:
		if not guest.active or int(guest.ticket.get("id", -1)) != value:
			continue
		if op == "haggle":
			return guest.haggle()
		if op == "claim":
			if part < -1 or part >= guest.orders.size():
				return false
			var parts: Dictionary = guest.ticket.get("parts", {})
			var old := int(parts.get(str(part), 0)) if part >= 0 else int(guest.ticket.get("claim", 0))
			if old != 0 and old != id:
				return false
			if part >= 0:
				if guest.done[part]:
					return false
				if old == id:
					parts.erase(str(part))
				else:
					parts[str(part)] = id
				guest.ticket["parts"] = parts
			else:
				guest.ticket.claim = 0 if old == id else id
			if old == 0:
				register(id).claims += 1
			guest.set_ticket(guest.ticket)
			return true
	return false


func contribution(guest, item: ItemDef = null) -> void:
	if not Net.is_host() or actor <= 0:
		return
	register(actor).dishes += 1
	guest.ticket["server"] = actor
	var hands: Array = guest.ticket.get("hands", [])
	if handoffs.has(actor):
		var pass_info: Array = handoffs[actor]
		handoffs.erase(actor)
		if item and item.id==pass_info[1] and RunMode.challenge.elapsed<=pass_info[2]:
			if not hands.has(pass_info[0]): hands.append(pass_info[0])
	if not hands.has(actor):
		hands.append(actor)
	guest.ticket["hands"] = hands


func finish(guest, served: bool) -> int:
	if not Net.is_host():
		return 0
	if not served:
		streak = 0
		return 0
	var hands: Array = guest.ticket.get("hands", [])
	for id in hands:
		register(int(id)).orders += 1
	if RunMode.challenge.co_op:
		if guest.ticket.get("assisted",false):
			reward += 10
			ping_text = "合力出餐 +¥10 · 累计 ¥%d"%reward
			ping_left = 2.5
		return 0 # 挑战的营业额已由 StreetRound 统一结算。
	if hands.size() < 2:
		return 0
	streak += 1
	var prize := mini(4 + 2 * streak, 16)
	reward += prize
	ping_text = "合做 ×%d　奖励 ¥%d" % [streak, prize]
	ping_left = 3
	return prize


func passed(from_id: int, to_id: int, item: ItemDef = null) -> void:
	handoffs.erase(from_id)
	if item and RunMode.challenge.co_op:
		handoffs[to_id] = [from_id,item.id,RunMode.challenge.elapsed+10.0]
	register(from_id).passes += 1
	passes += 1
	ping_text = "%s 传给 %s" % [register(from_id).name, register(to_id).name]
	ping_left = 2.0


func tick(main, remotes: Dictionary, delta: float) -> void:
	ping_left = maxf(0, ping_left - delta)
	gate = maxf(0, gate - delta)
	cooldown = maxf(0, cooldown - delta)
	var positions := {1: main.get_node("Player").global_position}
	for id in remotes:
		positions[id] = remotes[id].target_pos
	var left_id := 0
	var right_id := 0
	for id in positions:
		if positions[id].distance_to(pad_a) <= 44:
			left_id = int(id)
		if positions[id].distance_to(pad_b) <= 44:
			right_id = int(id)
	plates = [left_id > 0, right_id > 0]
	if left_id and right_id and left_id != right_id and cooldown <= 0:
		gate = 12.0
		cooldown = 22
		openings += 1
		ping_text = "两人同时踩中，卷闸开启 12 秒"
		ping_left = 3.0
	var closure := -1
	if not remotes.is_empty() and GameState.day_index >= 13 and main.time_left <= 55 and main.time_left > 45:
		closure = 0
	if closure != closed:
		closed = closure
		main.orders.closed_zone = closed
		main._apply_windows()
		ping_left = 3
		ping_text = "左窗口检修 10 秒，原单暂停倒计时" if closed == 0 else "左窗口重新开放"
	main.get_node("Split").coop_open(gate > 0 or remotes.is_empty())


func pack() -> Dictionary:
	return {"members": members.duplicate(true), "streak": streak, "reward": reward, "passes": passes,
		"ping": ping_text, "left": ping_left, "gate": gate, "cooldown": cooldown, "switch": plates.duplicate(),
		"closed": closed, "opens": openings, "lesson":lesson}


func restore(data: Dictionary, play_cues := false) -> void:
	var previous := ping_text
	var remaining := ping_left
	members = data.get("members", {}).duplicate(true)
	streak = int(data.get("streak", 0))
	reward = int(data.get("reward", 0))
	passes = int(data.get("passes", 0))
	ping_text = String(data.get("ping", ""))
	ping_left = float(data.get("left", 0))
	# 首次同步、暂停和普通倒计时不重放。合做奖励与卷闸通知也复用这条文字栏。
	if play_cues and ping_left > 0 and (previous != ping_text or ping_left > remaining + 0.35):
		for call in PINGS:
			if ping_text.ends_with("　" + call):
				Sfx.play(&"ping", -6.0)
				break
	gate = float(data.get("gate", 0))
	cooldown = float(data.get("cooldown", 0))
	plates = data.get("switch", [false, false]).duplicate()
	closed = int(data.get("closed", -1))
	openings = int(data.get("opens", 0))
	lesson = float(data.get("lesson",0))


func summary() -> String:
	var lines := ["合作奖励 ¥%d · 传递 %d 次 · 开门 %d 次" % [reward, passes, openings]]
	for m in members.values():
		lines.append("%s　加工 %d　出餐 %d　参与 %d 单　传递 %d　洗盘 %d" % [m.name, m.made, m.dishes, m.orders, m.passes, m.wash])
	return "\n".join(lines)
