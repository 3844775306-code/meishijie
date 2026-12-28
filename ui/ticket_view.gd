extends RefCounted
## 顾客气泡、纸票、分工卡共用相同编号和份序，始终用真实的订单 id 操作。
const PORTS := ["左 1", "中 2", "右 3"]


static func number(ticket: Dictionary) -> String:
	var id := int(ticket.get("id", 0))
	return "%02d" % (id % 1000) if id > 0 else "—"


static func port(zone: int) -> String:
	return PORTS[clampi(zone, 0, 2)]


static func name_at(guest, index: int) -> String:
	var dish: ItemDef = guest.orders[index]
	var count := 0
	var n := 0
	for i in guest.orders.size():
		if guest.orders[i].id == dish.id:
			if i < index:
				n += 1
			count += 1
	return dish.display_name + (" " + String.chr(65 + n) if count > 1 else "")


static func flavor_at(guest, index: int) -> String:
	var flavors: Dictionary = guest.ticket.get("flavors", {}).get(String(guest.orders[index].id), {})
	var result := PackedStringArray()
	for options in flavors.values():
		for option in options:
			result.append(String(option))
	return " · ".join(result)


static func owner_for(guest, index: int) -> int:
	return int(guest.ticket.get("parts", {}).get(str(index), guest.ticket.get("claim", 0)))


static func status(guest, index: int, me: int) -> String:
	if guest.done[index]:
		return "✓ 已交"
	var who := owner_for(guest, index)
	if who == 0:
		return "○ 待接" if Net.is_online() else "○ 待做"
	return "● 我接" if me == who else "◆ 队友"


static func ready_lines(main) -> Dictionary:
	# 只能从实物推断哪一篮有该菜，不能从认领人反推。多篮都好时只报菜名。
	var bins := {}
	for name in ["Fryer", "Fryer2"]:
		var fryer = main.get_node_or_null("Stations/" + name)
		if not fryer or fryer.offline():
			continue
		var first: ItemDef = fryer.slot if fryer.state == 2 else null
		var other: ItemDef
		if fryer.extra.lane and fryer.extra.done and not fryer.extra.burnt:
			other = fryer.extra.lane.output_item
		for item in [first, other]:
			if not item:
				continue
			var label := ""
			if GameState.level_of(name) >= 2:
				label = "左篮" if item == first else "右篮"
			if bins.has(item.id):
				label = ""
			bins[item.id] = label
	return bins
