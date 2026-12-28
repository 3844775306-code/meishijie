extends RefCounted
## 一台机器上的第二条加工线。每个篮子独立计时，切板按顺序工作。
var lane: Recipe
var progress := 0.0
var burn := 0.0
var done := false
var burnt := false
var servings := 1
var second: ItemDef
var wash_count := 0
var auto_cooldown := 0.0


func pack() -> Dictionary:
	return {"output": String(lane.output_item.id) if lane else "", "progress": progress, "burn": burn,
		"done": done, "burnt": burnt, "servings": servings, "second": String(second.id) if second else "",
		"serving": second.serving if second else {}, "wash_count": wash_count}


func restore(st, data: Dictionary) -> void:
	lane = null
	for recipe in st._pool():
		if String(recipe.output_item.id) == data.get("output", ""):
			lane = recipe
			break
	progress = float(data.get("progress", 0.0))
	burn = float(data.get("burn", 0.0))
	done = bool(data.get("done", false))
	burnt = bool(data.get("burnt", false))
	servings = clampi(int(data.get("servings", 1)), 1, 3)
	second = StationLibrary.portion(StringName(data.get("second", "")), data.get("serving", {}))
	wash_count = int(data.get("wash_count", 0))


func can_add(st, item: ItemDef) -> Recipe:
	if lane or not item or st.state == 0 or st.state == 3 or GameState.level_of(st.name) < 2:
		return null
	if String(st.name) not in ["Fryer", "Fryer2", "CuttingBoard", "DrinkMachine"]:
		return null
	for recipe in st._pool():
		if recipe.inputs.size() == 1 and recipe.inputs[0] == item.id and GameState.knows_output(recipe.output_item):
			return recipe
	return null


func add(st, item: ItemDef) -> bool:
	var recipe := can_add(st, item)
	if not recipe:
		return false
	lane = recipe
	if st.name in [&"Fryer", &"Fryer2"]:
		Sfx.play(&"immerse", -9.0)
	progress = 0
	burn = 0
	done = false
	burnt = false
	st._refresh()
	return true


func protected(st) -> bool:
	return String(st.name) in ["Fryer", "Fryer2"] and GameState.level_of(st.name) >= 3


func begin(st) -> void:
	servings = 1
	if st.name == &"RiceCooker" and GameState.level_of("RiceCooker") >= 2:
		while servings < 3 and GameState.take_stock(&"rice_raw"):
			servings += 1


func result(st) -> ItemDef:
	if st.state >= 2:
		return st.slot
	if lane and done:
		return lane.output_item if not burnt else StationLibrary.find_item(&"burnt")
	return null


func take(st) -> ItemDef:
	var item := result(st)
	if not item:
		return null
	if st.state < 2:
		lane = null
		done = false
	elif servings > 1:
		servings -= 1
	else:
		st._clear_slot()
		if lane:
			st.active = null if burnt else lane
			st.state = (3 if burnt else 2) if done else 1
			st.progress = progress
			st.burn_accum = burn
			if done:
				st.slot = StationLibrary.find_item(&"burnt") if burnt else lane.output_item
			else:
				st.collected.append(lane.inputs[0])
			lane = null
			done = false
	st._refresh()
	return item


func tick(st, delta: float) -> void:
	if lane and st._attended():
		var limit := GameState.burn_window(st.name, lane) if done else 0.0
		if not done and (st.name != &"CuttingBoard" or st.state >= 2):
			progress += delta * st._speed() * GameState.plan.speed(st.name, lane.output_item) / maxf(lane.process_time, 0.01)
			if st.state != 1:
				GameState.ledger.busy(st.label_text, delta)
			if progress >= 1.0:
				progress = 1.0
				done = true
				GameState.plan.completed(lane.output_item)
				Sfx.play(&"lift" if st.name in [&"Fryer", &"Fryer2"] else &"done", -10.0)
				st._refresh()
		elif done and not burnt and limit > 0 and not protected(st):
			if burn < limit * 0.7 and burn + delta >= limit * 0.7:
				Sfx.play(&"alarm", -6.0)
			burn += delta
			if burn >= limit:
				burnt = true
				GameState.ledger.add_count("discarded", lane.output_item.display_name)
				EventBus.station_burnt.emit()
				st._refresh()
	if st.state != 0 or st.name not in [&"CuttingBoard", &"DrinkMachine"] or GameState.level_of(st.name) < 3:
		return
	auto_cooldown -= delta
	if auto_cooldown > 0:
		return
	auto_cooldown = 0.35
	_auto_supply(st)


func _auto_supply(st) -> void:
	var main = st.get_parent().get_parent()
	if not main or not main.has_node("Orders") or not main.running or not st.visible:
		return
	var raw: StringName = &"potato" if st.name == &"CuttingBoard" else &"cola_cup"
	var output: StringName = &"strip" if raw == &"potato" else &"cola"
	var wanted: Array = [&"fries", &"potato_shred_plated"] if raw == &"potato" else [&"cola"]
	if GameState.hand and (GameState.hand.id == output or GameState.hand.id == raw or GameState.hand.id in wanted):
		return
	for other in main.get_node("Stations").get_children():
		if other is Station and (other.collected.has(output) or (other.slot and other.slot.id in wanted)
				or (other.tray_item and other.tray_item.id in wanted)):
			return
	for guest in main.orders.customers:
		for id in wanted:
			if guest.wants(StationLibrary.find_item(id)) and GameState.can_cook(id) and GameState.take_stock(raw):
				if not st.feed(StationLibrary.find_item(raw)):
					GameState.add_stock(raw)
				return
