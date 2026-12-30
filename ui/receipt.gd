extends Control
const Ledger := preload("res://ui/ledger_style.gd")
## 查单不触发交易。每次操作前按原始 id 重新找顾客，防止队列前移后让错价。
const TicketView := preload("res://ui/ticket_view.gd")
var main
var selected := -1
var _before: Control
var _paper := PanelContainer.new()
var _slots := GridContainer.new()
var _heading := Label.new()
var _seal: TextureRect
var _back := Button.new()
var _detail := Label.new()
var _scroll := preload("res://ui/paged_scroll.gd").new()
var _rows: Array[HBoxContainer] = []
var _deal := Button.new()
var _decline := Button.new()
var _recommend := Button.new()
var _gift := Button.new()
var _offer := {}
var _confirmation := -1
var _summary := Label.new()
var _extras := Label.new()
var _menu := Label.new()
var _open_menu := Button.new()
var _slow := 0.0


func setup(game) -> void:
	add_to_group(&"focus_scope")
	name = "Receipt"
	main = game
	mouse_filter = MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Ledger.DIM
	dim.mouse_filter = MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(dim)
	Ledger.board(_paper,12)
	add_child(_paper)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_paper.add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	_seal = UIStyle.add_seal(top)
	_label(top, _heading, 20, UIStyle.INK)
	_button(top, _back, "收起", close)
	_slots.columns = 5
	_slots.add_theme_constant_override("h_separation", 6)
	box.add_child(_slots)
	for i in main.orders.MAX_CUSTOMERS:
		var b := Button.new()
		_button(_slots, b, "", func(): choose(int(b.get_meta("ticket", -1))))
		b.size_flags_horizontal = SIZE_EXPAND_FILL
	_label(box, _detail, 16, UIStyle.PRICE)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.follow_focus = true
	box.add_child(_scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 5)
	_scroll.add_child(body)
	for i in 4:
		var row := HBoxContainer.new()
		row.name = "Serving%d" % i
		row.custom_minimum_size.y = 47
		row.add_theme_constant_override("separation", 7)
		body.add_child(row)
		_rows.append(row)
		var icon := TextureRect.new()
		icon.name = "Icon"
		icon.custom_minimum_size = Vector2(44, 44)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(icon)
		var info := VBoxContainer.new()
		info.name = "Dish"
		info.size_flags_horizontal = SIZE_EXPAND_FILL
		info.size_flags_vertical = SIZE_SHRINK_CENTER
		info.add_theme_constant_override("separation", 0)
		row.add_child(info)
		var dish := Label.new()
		dish.name = "Title"
		_label(info, dish, 17, UIStyle.INK)
		dish.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var flavor := Label.new()
		flavor.name = "Flavor"
		_label(info, flavor, 14, UIStyle.DIM)
		flavor.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var status := Label.new()
		status.name = "Status"
		_label(row, status, 15, UIStyle.READY)
		status.size_flags_horizontal = SIZE_SHRINK_END
	_label(body, _summary, 15, UIStyle.INK)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(body, _recommend, "", _offer_change)
	_button(body, _gift, "送出手中冰可乐 · 多等 10 秒", _offer_cola)
	_button(body, _decline, "婉拒此单", _turn_away)
	_decline.add_theme_color_override("font_color", UIStyle.DANGER)
	_label(body, _extras, 14, UIStyle.DIM)
	_extras.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(body, _open_menu, "今日菜单", _toggle_menu)
	_label(body, _menu, 15, UIStyle.INK)
	_menu.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_menu.hide()
	_button(box, _deal, "", haggle)
	_deal.add_theme_color_override("font_color", UIStyle.DANGER)
	hide()


func _label(parent: Node, l: Label, fs: int, color: Color) -> void:
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(l)


func _button(parent: Node, b: Button, caption: String, action: Callable) -> void:
	b.custom_minimum_size = Vector2(50, 44)
	b.text = caption
	b.clip_text = true
	Ledger.button(b)
	b.add_theme_font_size_override("font_size",16)
	b.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	b.pressed.connect(action)
	parent.add_child(b)


func layout() -> void:
	size = get_parent().size
	var space := size - Vector2(12, 12)
	var limit := Vector2(548, 575) if Settings.text_step == 0 else Vector2(628, 668)
	_paper.size = limit.min(space)
	_paper.position = (size - _paper.size) * 0.5
	_slots.columns = 3 if _paper.size.x < 440 else 5
	_seal.visible = size.x > 440
	_back.custom_minimum_size.x = 68
	_heading.add_theme_font_size_override("font_size", ScreenFit.font(18 if size.x < 420 else 21))
	_detail.add_theme_font_size_override("font_size", ScreenFit.font(14 if size.x < 420 else 16))
	_detail.clip_text = true
	for row in _rows:
		row.get_node("Dish/Title").add_theme_font_size_override("font_size", ScreenFit.font(17))
		row.get_node("Dish/Flavor").add_theme_font_size_override("font_size", ScreenFit.font(14))
		row.get_node("Status").add_theme_font_size_override("font_size", ScreenFit.font(15))


func _toggle_menu() -> void:
	_menu.visible = not _menu.visible
	_open_menu.text = "收起菜单" if _menu.visible else "今日菜单"
	if _menu.visible:
		var dishes := PackedStringArray()
		for it in GameState.active_menu():
			var note := ShopCatalog.recipe_note(it.id)
			dishes.append("%s  ¥%d   %s%s" % [it.display_name, GameState.sell_price(it), note,
				"" if GameState.can_cook(it.id) else "   暂时做不了"])
		_menu.text = "\n\n".join(dishes)
		_menu.add_theme_font_size_override("font_size", ScreenFit.font(15))
		await get_tree().process_frame
		_scroll.scroll_vertical = int(_open_menu.position.y)


func open(id := -1) -> void:
	if _menu.visible:
		_toggle_menu()
	if not visible:
		_before = get_viewport().gui_get_focus_owner()
	ScreenFit.release_inputs.emit()
	if main.snack_panel:
		main.snack_panel.hide()
	if main.hud.has_node("CoopPanel"):
		main.hud.get_node("CoopPanel").pop.hide()
	show()
	choose(id)
	_back.grab_focus()


func choose(id: int) -> void:
	_confirmation = -1
	selected = id
	_scroll.scroll_vertical = 0
	_refresh()
	layout()


func close() -> void:
	hide()
	if is_instance_valid(_before) and _before.is_visible_in_tree():
		_before.grab_focus()
	_before = null


func _current():
	for guest in main.orders.customers:
		if is_instance_valid(guest) and guest.active and int(guest.ticket.get("id", 0)) == selected:
			return guest
	return null


func _turn_away() -> void:
	var guest = _current()
	if not visible or not guest or Net.is_client() or Net.inputs_locked():
		return
	if _confirmation != selected:
		_confirmation = selected
		_refresh()
		return
	if main.orders.decline(guest):
		close()


func _offer_change() -> void:
	if visible and not Net.inputs_locked() and _offer and main.orders.recommend(_current(), _offer.index, _offer.dish.id):
		_confirmation = -1
	_refresh()


func _offer_cola() -> void:
	if visible and not Net.inputs_locked() and main.orders.offer_drink(_current()):
		_confirmation = -1
	_refresh()


func haggle() -> void:
	var guest = _current()
	if not visible or not guest or Net.inputs_locked() or guest.deals >= guest.MAX_DEALS:
		return
	if Net.is_client():
		Net.request_command("haggle", [selected])
	else:
		guest.haggle()
	_refresh()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.keycode in [KEY_E, KEY_G, KEY_F, KEY_K, KEY_C, KEY_T, KEY_B, KEY_H]:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible:
		return
	if Net.inputs_locked() or (not main.running and not Net.is_client()):
		close()
		return
	_slow -= delta
	if _slow <= 0:
		_slow = 0.15
		_refresh()


func _refresh() -> void:
	var active := 0
	for guest in main.orders.customers:
		if not is_instance_valid(guest) or not guest.active or active >= _slots.get_child_count():
			continue
		var id := int(guest.ticket.get("id", 0))
		if selected == -1:
			selected = id
		var tab := _slots.get_child(active) as Button
		tab.set_meta("ticket", id)
		tab.text = TicketView.number(guest.ticket) + "号"
		if tab.get_meta("picked", -1) != int(id == selected):
			tab.set_meta("picked", int(id == selected))
			preload("res://ui/ledger_style.gd").button(tab, id == selected)
		tab.show()
		active += 1
	for i in range(active, _slots.get_child_count()):
		_slots.get_child(i).hide()
	_slots.visible = active > 1 or (active > 0 and not _current())
	var guest = _current()
	_detail.visible = guest != null
	_deal.visible = guest != null
	var host := guest != null and not Net.is_client() and RunMode.is_career()
	_decline.visible = host and not RunMode.challenge.paced_shift
	_decline.text = "确认婉拒 · 中断连击，口碑 −0.06" if _confirmation == selected else "婉拒此单"
	_gift.visible = host and not guest.ticket.has("drink") and GameState.hand and GameState.hand.id == &"cola"
	_offer = main.orders.suggest(guest) if host else {}
	_recommend.visible = not _offer.is_empty()
	if _offer:
		_recommend.text = "%s换%s · 整单九折" % [guest.orders[_offer.index].display_name, _offer.dish.display_name]
	_extras.text = "\n".join(PackedStringArray([main.hud.bill_label.text, main.hud.forecast.text, main.hud.special_label.text])).strip_edges()
	if GameState.journey.feast(GameState.day_index):
		_extras.text += "\n金匾 · 玩家参与送餐 %d/%d 单" % [mini(main.orders.personal, GameState.district.FULL_SUPPORT_ORDERS), GameState.district.FULL_SUPPORT_ORDERS]
	if not guest:
		_heading.text = "这张单已结束" if selected != -1 else "等候第一位客人"
		_summary.text = "选上方的单号查看下一单。" if active else "有客人后可在这里查看菜品与口味。点客人本人会让价。"
		for row in _rows:
			row.hide()
		return
	_heading.text = "%s号  ·  %s  ·  ¥%d" % [TicketView.number(guest.ticket), TicketView.port(guest.zone), guest.price_now()]
	_detail.text = "已交 %d/%d   ·   还剩 %d 秒" % [guest.orders.size() - guest.dishes_left(), guest.orders.size(), ceili(guest.patience)]
	_detail.add_theme_color_override("font_color", UIStyle.DANGER if guest.is_urgent() else UIStyle.PRICE)
	var me := Net.local_id() if Net.is_online() else 1
	var ready := TicketView.ready_lines(main)
	var ready_text := PackedStringArray()
	for i in 4:
		var row := _rows[i]
		row.visible = i < guest.orders.size()
		if not row.visible:
			continue
		var dish: ItemDef = guest.orders[i]
		row.get_node("Icon").texture = dish.icon
		row.get_node("Dish/Title").text = TicketView.name_at(guest, i)
		var flavor := TicketView.flavor_at(guest, i)
		row.get_node("Dish/Flavor").text = flavor
		row.get_node("Dish/Flavor").visible = not flavor.is_empty()
		var status := row.get_node("Status") as Label
		status.text = TicketView.status(guest, i, me)
		var tone := UIStyle.READY if guest.done[i] else (UIStyle.INK if TicketView.owner_for(guest, i) else UIStyle.DIM)
		status.add_theme_color_override("font_color", tone)
		if not guest.done[i] and ready.has(dish.id):
			ready_text.append(String(ready[dish.id]) + dish.display_name + "可取")
			ready.erase(dish.id)
	_summary.text = " · ".join(ready_text)
	if guest.ticket.has("label"):
		_summary.text += ("\n" if not _summary.text.is_empty() else "") + String(guest.ticket.label) + "  ·  点人让价"
	_deal.disabled = guest.deals >= guest.MAX_DEALS or Net.inputs_locked()
	_deal.text = "已让价三次" if _deal.disabled else "让价 15%%  ·  多等 5 秒   (%d/3)" % guest.deals
