extends Control
## 分工和让价各自有入口。面板按票号发送请求，队列移动不会把旧按钮转给新客人。
const TicketView := preload("res://ui/ticket_view.gd")
var main
var coop
var launch: Button
var pop := Control.new()
var notice := ""
var waiting := Label.new()
var state: Label
var tickets: Array[Button] = []
var parts: Array[Button] = []
var status: Label
var _last := ""
var _tick := 0.0
var _sheet := preload("res://ui/paper_sheet.gd").new()
var _scroll: ScrollContainer
var _groups: Array[GridContainer] = []
var _pings := GridContainer.new()
var _lines: Array[Label] = []
var _before: Control
var _back: Button


func setup(game) -> void:
	name = "CoopPanel"
	main = game
	coop = main.coop
	mouse_filter = MOUSE_FILTER_IGNORE
	launch = main.hud._top_button("Together", "分工 C", Vector2(1110, 65), Vector2(145, 44), toggle)
	var layer := CanvasLayer.new()
	layer.layer = 72
	add_child(layer)
	layer.add_child(pop)
	_sheet.mount(pop, Vector2(842, 747))
	var top := _sheet.row(_sheet.body)
	_sheet.line(top, "双人分工", 19)
	_back = _sheet.action(top, "收起", toggle)
	_back.custom_minimum_size.x = 80
	_scroll = _sheet.scroll(_sheet.body)
	var list := _sheet.col(_scroll, 7)
	state = _sheet.line(list, "", 14, UIStyle.DIM)
	for i in main.orders.MAX_CUSTOMERS:
		var group := GridContainer.new()
		group.add_theme_constant_override("h_separation", 6)
		group.add_theme_constant_override("v_separation", 4)
		_groups.append(group)
		list.add_child(group)
		var ticket := _button(group, "", claim.bind(i), true)
		tickets.append(ticket)
		for j in 4:
			parts.append(_button(group, "", claim.bind(i, j)))
		_lines.append(_sheet.line(list, "", 14, UIStyle.PRICE))
	_sheet.line(list, "喊话", 16)
	_pings.columns = 3
	_pings.add_theme_constant_override("v_separation", 6)
	_pings.add_theme_constant_override("h_separation", 6)
	list.add_child(_pings)
	for i in coop.PINGS.size():
		_button(_pings, coop.PINGS[i], func(): Net.request_command("ping", [i]))
	status = _sheet.line(list, "", 14, UIStyle.DIM)
	pop.hide()
	pop.visibility_changed.connect(_focus)
	waiting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	waiting.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	waiting.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	waiting.mouse_filter = MOUSE_FILTER_IGNORE
	waiting.add_theme_stylebox_override("normal", preload("res://ui/ledger_style.gd").sheet(16))
	layer.add_child(waiting)
	waiting.hide()
	ScreenFit.changed.connect(_layout)
	_layout()
	if main.hud.desk:
		main.hud.desk.layout()


func _layout() -> void:
	var width := _sheet.room.x
	for group in _groups:
		group.columns = 5 if width >= 650 else (3 if width >= 425 else 2)
	_pings.columns = 3 if width >= 336 else 2
	var area := ScreenFit.safe.size / ScreenFit.unit
	ScreenFit.center(waiting, (area - Vector2(24, 24)).min(Vector2(720, 292)), ScreenFit.unit)
	waiting.add_theme_font_size_override("font_size", ScreenFit.font(14 if ScreenFit.compact else 18))


func _button(parent: Control, caption: String, action: Callable, primary := false) -> Button:
	var b := _sheet.action(parent, caption, action, primary, 14)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	return b


func _focus() -> void:
	if pop.visible:
		_before = get_viewport().gui_get_focus_owner()
		_back.grab_focus()
	elif is_instance_valid(_before) and _before.is_visible_in_tree():
		_before.grab_focus()


func toggle() -> void:
	if waiting.visible or (not main.running and not Net.is_client()) or main.hud.tutorial.visible:
		return
	pop.visible = not pop.visible
	if pop.visible:
		ScreenFit.release_inputs.emit()
		main.snack_panel.hide()
		_refresh()
	_tick = 0


func claim(index: int, part := -1) -> void:
	if index >= main.orders.customers.size() or index < 0:
		return
	var guest = main.orders.customers[index]
	var id := int(guest.ticket.get("id", 0))
	if int(tickets[index].get_meta("ticket", -1)) == id:
		Net.request_command("claim", [id, part])


func _input(event: InputEvent) -> void:
	if get_tree().has_group(&"kitchen_book"):
		return
	if main.hud.tutorial.visible or main.pause_menu.visible or (main.hud.desk and main.hud.desk.receipt.visible):
		return
	if not event is InputEventKey or not event.pressed or event.echo or not Net.is_online():
		return
	if event.keycode == KEY_C:
		toggle()
	elif pop.visible and event.keycode == KEY_ESCAPE:
		pop.hide()
	elif pop.visible and event.keycode >= KEY_0 and event.keycode <= KEY_9:
		claim(9 if event.keycode == KEY_0 else event.keycode - KEY_1)
	else:
		return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_tick -= delta
	if _tick > 0 or not Net.is_online():
		return
	_tick = 0.10
	waiting.visible = Net.is_client() and coop.paused
	if waiting.visible:
		var reason := "房主正在采购，稍候…" if coop.remote_running else "今日打烊，等房主开下一天"
		if main.shift_failed: reason = "今日未过关，等房主重试当天"
		waiting.text = ("本次经营已结束" if GameState.failed else reason) + "\n\n" + coop.summary()
	if main.snack_panel.visible or waiting.visible:
		pop.hide()
	var switch_key := str(coop.plates) + str(coop.gate > 0)
	if switch_key != _last:
		_last = switch_key
		main.get_node("Split").queue_redraw()
	var label := ""
	if coop.closed >= 0:
		label = "左口暂停 %d 秒" % ceili(main.time_left - 45)
	elif coop.gate > 0:
		label = "开门 %d 秒" % ceili(coop.gate)
	if coop.ping_left > 0:
		label = coop.ping_text
	if coop.lesson>0:
		if coop.lesson>6 and not coop.openings:
			label = "各踩一侧圆盘 · 同时踩亮开门"
		else:
			label = "对准空手搭档 · 蓄力到绿框松手"
	notice = label
	launch.text = ("收起" if pop.visible else "分工") + ("" if ScreenFit.touch or ScreenFit.compact else " C")
	if pop.visible:
		_refresh()


func _refresh() -> void:
	state.text = "点整单或单独点菜认领，再点取消。合做奖励 ¥%d\n两人同时踩亮左右圆盘，开门 12 秒。" % coop.reward
	if Net.relay:
		state.text = "分菜合做、传菜后 10 秒内交付，或两人 8 秒内分别在两窗交单。\n每单最多 +¥10，点单可认领。"
	var me_id := Net.local_id() if Net.is_online() else 1
	for i in main.orders.MAX_CUSTOMERS:
		var b := tickets[i]
		b.visible = i < main.orders.customers.size()
		_groups[i].visible = b.visible
		_lines[i].hide()
		if not b.visible:
			b.set_meta("ticket", -1)
			continue
		var guest = main.orders.customers[i]
		b.set_meta("ticket", int(guest.ticket.get("id", 0)))
		var owner_id := int(guest.ticket.get("claim", 0))
		var mine := owner_id == me_id
		b.disabled = owner_id != 0 and not mine
		b.text = "%s号 · %s\n%s" % [TicketView.number(guest.ticket), TicketView.port(guest.zone),
			"我接整单" if mine else ("搭档接单" if b.disabled else "接整单")]
		var notes := PackedStringArray()
		for j in 4:
			var part := parts[i * 4 + j]
			part.visible = j < guest.orders.size()
			if not part.visible:
				continue
			var cook := int(guest.ticket.get("parts", {}).get(str(j), 0))
			part.disabled = guest.done[j] or (cook != 0 and cook != me_id)
			var dish := TicketView.name_at(guest, j)
			part.text = dish + "\n" + TicketView.status(guest, j, me_id)
			var flavor := TicketView.flavor_at(guest, j)
			if not flavor.is_empty() and not guest.done[j]:
				notes.append(dish + "  " + flavor)
		_lines[i].text = "\n".join(notes)
		_lines[i].visible = not notes.is_empty()
	var me: Dictionary = coop.members.get(str(me_id), {})
	if me:
		status.text = "我出餐 %d 份  ·  参与 %d 单  ·  传递 %d 次" % [me.dishes, me.orders, me.passes]
		if not ScreenFit.touch:
			status.text += "\n按 1 到 9、0 认领第 1 至 10 单，点客人本人可以让价。"
