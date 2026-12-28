extends Control
## 门头与操作卡分别布局。存档只读摘要，明确点选后才切换进度。
const Ledger := preload("res://ui/ledger_style.gd")
const Pages := preload("res://ui/ledger_pages.gd")
const SettingsPanel := preload("res://ui/settings_panel.gd")
const NumberPad := preload("res://ui/number_pad.gd")
const STAGES := {"day": "营业中", "result": "已打烊", "shop": "进货中", "pricing": "定价中"}
const SORT := [["modified", "最近"], ["created", "新建"], ["day", "天数"], ["size", "大小"]]
var record_order := 0
var _awning := preload("res://ui/storefront.gd").new()
var _card := PanelContainer.new()
var _body := VBoxContainer.new()
var _summary: Label
var _tools: HBoxContainer
var _primary: Button
var _net: Button
var _playable := false
var _overlay: Control
var _popup_card: Control
var _return_to: Control
var _net_input: LineEdit
var _ip_btn: Button
var _ip_touch := false
var _status: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_awning)
	add_child(_card)
	_card.add_child(_body)
	_card.minimum_size_changed.connect(_refit.bind(_card))
	_build_buttons()
	ScreenFit.changed.connect(_layout)
	Ledger.enter(_card, false)
	_primary.grab_focus()
	Sfx.score.home()
	if OS.has_feature("web") or DisplayServer.get_name() == "headless":
		print("[boot] menu dishes=%d recipes=%d" % [StationLibrary.sellable().size(), StationLibrary.recipes.size()])


func _build_buttons() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	var alive := SaveManager.playable_saves()
	_playable = not alive.is_empty()
	_summary = _text(_body, "街坊小厨   ·   新店开张", 20, Ledger.INK)
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary.autowrap_mode = TextServer.AUTOWRAP_OFF
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if _playable:
		var last: Dictionary = alive[0]
		_summary.text = "%s  ·  第 %d 天  ·  %s" % [last.store, last.day, STAGES.get(last.stage, "营业中")]
	_primary = _action(_body, "继续营业" if _playable else "开张营业", _on_continue, true)
	_primary.icon = Ledger.mark(3)
	_primary.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_primary.expand_icon = true
	var row := _row(_body)
	var start := _action(row, "新开一摊" if _playable else "存档", _on_new_game if _playable else _manage_saves)
	Ledger.icon(start, 0)
	_net = _action(row, "双人联机", _on_net)
	Ledger.icon(_net, 1)
	if OS.has_feature("web"):
		_net.disabled = true
		_net.text = "联机限客户端"
		_net.tooltip_text = "网页版仅支持单机"
	row = _row(_body)
	Ledger.icon(_action(row, "菜谱", _on_recipes), 2)
	Ledger.icon(_action(row, "经营记录", _on_record), 3)
	_body.add_child(UIStyle.hairline(1))
	_tools = _row(_body)
	_action(_tools, "操作说明", _on_help)
	_action(_tools, "设置", _on_settings)
	if not OS.has_feature("web"):
		_action(_tools, "退出", _on_quit)
	for b: Button in _tools.get_children():
		Ledger.button(b, false, Ledger.Kind.FOOTER)
		b.icon = Ledger.mark(b.get_index())
		b.expand_icon = true
		b.add_theme_constant_override("h_separation", 3)
	_layout()


func _row(parent: Node) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	return row


func _text(parent: Node, value: String, fs: int, color: Color) -> Label:
	var l := Label.new()
	l.text = value
	l.size.x = 320  # 首次计算换行高度时，避免零宽度把整卡撑到一字一行。
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", ScreenFit.font(fs))
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _action(parent: Node, caption: String, cb: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = caption
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Ledger.button(b, primary, Ledger.Kind.OPEN_SHOP if parent == _body and primary else Ledger.Kind.ACTION)
	UIStyle.fit_button(b)
	b.pressed.connect(func():
		Sfx.play(&"ui", -9.0, 1.05)
		cb.call())
	parent.add_child(b)
	return b


func _layout() -> void:
	var k := ScreenFit.unit
	var area := ScreenFit.safe.size / k
	var stack := area.x < 550 or ScreenFit.portrait
	var width := minf(area.x - 22, 472 if stack else clampf(area.x * 0.415, 304, 712))
	var height := minf(area.y - 20, width * 1.09)
	if stack:
		height = minf(area.y - 16, minf(width * 1.16, maxf(306, area.y * 0.53)))
	var tight := height < 370
	var pad := clampi(int(height * 0.06), 13, 40)
	Ledger.board(_card, pad, true)
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.add_theme_constant_override("separation", clampi(int(height * 0.023), 4, 20))
	_summary.visible = height >= 304
	_summary.add_theme_font_size_override("font_size", ScreenFit.font(clampi(int(width / 20), 14, 30)))
	for b: Button in _body.find_children("*", "Button", true, false):
		if b == _primary:
			b.add_theme_constant_override("icon_max_width", clampi(int(width * 0.065), 18, 38))
			UIStyle.fit_button(b, clampi(int(width * 0.067), 20, 46), maxf(46, height * 0.166))
		elif b.get_parent() == _tools:
			var room := (width - pad * 2 - 16) / _tools.get_child_count()
			var space := room - ScreenFit.font(clampi(int(width / 23), 13, 25)) * b.text.length() - 10
			b.icon = Ledger.mark(b.get_index()) if space >= 15 else null
			b.add_theme_constant_override("icon_max_width", clampi(int(minf(space, width / 18)), 15, 31))
			UIStyle.fit_button(b, clampi(int(width / 23), 13, 25), maxf(44, height * 0.104), 2)
		else:
			var fs := clampi(int(width / 20), 14, 32)
			if b.disabled:
				fs = maxi(12, fs - 3)
			UIStyle.fit_button(b, fs, maxf(44, height * 0.16), 3 if tight else 6)
			b.add_theme_constant_override("icon_max_width", int(width * (0.086 if tight else 0.124)))
			b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.clip_text = true
	var offset := Vector2(area.x * 0.773 - width * 0.5, (area.y - height) * 0.5)
	offset.x = minf(area.x - width - 10, offset.x)
	if stack:
		offset = Vector2((area.x - width) * 0.5, area.y - height - 9)
	_card.set_meta("target", Vector2(width, height))
	_card.scale = Vector2.ONE * k
	_card.size = Vector2(width, height)
	_card.position = ScreenFit.safe.position + offset * k
	_awning.arrange(Rect2(ScreenFit.safe.position, offset * k), stack)
	if is_instance_valid(_popup_card):
		_position_popup()


func _suspend() -> void:
	if _card.focus_behavior_recursive != Control.FOCUS_BEHAVIOR_DISABLED:
		_return_to = get_viewport().gui_get_focus_owner()
	_card.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_card.hide()


func _restore() -> void:
	_card.show()
	_card.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if is_instance_valid(_return_to) and _card.is_ancestor_of(_return_to) and _return_to.is_visible_in_tree():
		_return_to.grab_focus()
	else:
		_primary.grab_focus()


func _on_continue() -> void:
	if SaveManager.playable_saves().is_empty():
		_on_new_game()
	else:
		_open_saves("play")


func _manage_saves() -> void:
	_open_saves("play")


func _on_new_game() -> void:
	# 等厨房就绪再创建存档。慢速加载时返回，不会留下没有进过的空档。
	if not await _prepare_room():
		return
	SaveManager.new_run("solo")
	GameState.current_mode = "solo"
	if not SaveManager.save_game():
		_popup("无法建档", "未能保存新摊，请检查可用空间后重试。", [])
		return
	_enter_game()


func _enter_game() -> void:
	if not Net.kitchen_scene and not await _prepare_room():
		return
	get_tree().change_scene_to_packed(Net.kitchen_scene)


func _on_recipes() -> void:
	_close_overlay()
	_suspend()
	var book := preload("res://ui/recipe_book.gd").new()
	book.name = "RecipeBook"
	add_child(book)
	book.closed.connect(func():
		book.queue_free()
		_restore())


func _on_record() -> void:
	_save_purpose = "record"
	var page := Pages.new()
	page.records(self)
	_popup_with(page, Vector2(800, 690))


func _show_record(row: Dictionary) -> void:
	var info := SaveManager.record(row.id)
	if info.is_empty():
		_popup("经营记录", "这份存档已找不到。请返回主菜单重新选择。", [])
		return
	var page := Pages.new()
	page.report(self, row, info)
	_popup_with(page, Vector2(800, 620))


func _on_help() -> void:
	var page := Pages.new()
	page.help_book(self)
	_popup_with(page, Vector2(860, 730))


func _on_settings() -> void:
	# 设置面板自己就带着整屏暗底，直接铺上去就行，不用套弹层
	_close_overlay()
	_suspend()
	var sp: Control = preload("res://ui/settings_panel.gd").new()
	sp.name = "SettingsPanel"
	add_child(sp)
	sp.closed.connect(func():
		if is_instance_valid(sp):
			sp.queue_free()
		_restore())


func _on_net() -> void:
	if _overlay:
		_close_overlay()
	var card := PanelContainer.new()
	var frame := VBoxContainer.new()
	card.add_child(frame)
	var scroll := _scroll(frame)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	var t := Label.new()
	t.text = "联机 · 同一个厨房"
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", UIStyle.INK)
	Ledger.heading(t)
	box.add_child(t)

	var hint := Label.new()
	hint.text = "两台设备连到同一局域网。房主开房并保存进度，搭档填入房主的 IP 加入。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2.ZERO
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", UIStyle.DIM)
	box.add_child(hint)

	# 网页版（尤其手机/iPad 打开的那个）浏览器不给 UDP，联机根本连不上。
	# 早点把话说在明面上，别让人填完 IP 点「加入」才发现没反应。
	if OS.has_feature("web"):
		var web_note := Label.new()
		web_note.text = "⚠ 网页版连不了局域网：浏览器不给联机要用的 UDP 通道。双人请两头都用桌面版。"
		web_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		web_note.custom_minimum_size = Vector2.ZERO
		web_note.add_theme_font_size_override("font_size", 12)
		web_note.add_theme_color_override("font_color", UIStyle.RED)
		box.add_child(web_note)

	var host_btn := Button.new()
	host_btn.text = "当房主 · 新开或继续"
	host_btn.custom_minimum_size = Vector2(0, 44)
	Ledger.button(host_btn, true)
	host_btn.pressed.connect(func(): _open_saves("host"))
	box.add_child(host_btn)

	# IP 输入框：以前预填 127.0.0.1，光标落在末尾，人一敲就变成
	# "127.0.0.1192.168.1.20"——看着像"打不进去字"。桌面版现在点框整段选中，一敲就替换；
	# 手指点的机器则弹自绘数字键盘（系统键盘在网页版安卓/iPad 上都不靠谱）。
	_net_input = LineEdit.new()
	_net_input.text = Net.join_ip
	_net_input.placeholder_text = "房主 IP"
	_net_input.custom_minimum_size = Vector2(0, 44)
	_net_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_input.select_all_on_focus = true
	# 系统软键盘交给下面那个自绘小键盘，LineEdit 自己别再插一手（会两边打架）
	_net_input.virtual_keyboard_enabled = false
	_net_input.add_theme_font_size_override("font_size", 16)
	_net_input.add_theme_color_override("font_color", UIStyle.INK)
	_net_input.add_theme_color_override("caret_color", UIStyle.INK)
	_net_input.add_theme_stylebox_override("normal", UIStyle.card(Color("fff7e7"), 10, Color("b77c4c"), 1, 10))
	_net_input.add_theme_stylebox_override("focus", UIStyle.card(UIStyle.CARD, 12, UIStyle.GOLD, 2, 10))
	_net_input.gui_input.connect(_on_ip_gui_input)
	_net_input.text_changed.connect(func(_t): _refresh_ip_btn())
	# 手机 / 平板（含网页版）：不靠系统软键盘。安卓网页版经常"键盘弹出来但字进不去"，
	# iPad 干脆弹不出来，所以这格改成"一枚长得像输入框的按钮 + 点它弹自绘数字键盘"。
	# 为什么不直接在 LineEdit 上接点击：网页版把触摸交给浏览器 IME 时，那个点击收不到。
	_ip_touch = _is_touch_device()
	if _ip_touch:
		_net_input.editable = false
		_net_input.select_all_on_focus = false
		_net_input.visible = false
		_ip_btn = Button.new()
		_ip_btn.text = _ip_display()
		_ip_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_ip_btn.focus_mode = Control.FOCUS_NONE
		_ip_btn.custom_minimum_size = Vector2(0, 44)
		_ip_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ip_btn.clip_text = true
		_ip_btn.add_theme_font_size_override("font_size", 16)
		Ledger.button(_ip_btn)
		_ip_btn.pressed.connect(_open_ip_pad)
	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 8)
	# LineEdit 一直留在树里当"真数据"（自绘键盘往它里面写），触屏时只是看不见；
	# 看得见的那一格是上面那枚按钮替身。
	ip_row.add_child(_net_input)
	if _ip_touch:
		ip_row.add_child(_ip_btn)
	var clear_btn := Button.new()
	clear_btn.text = "清空"
	clear_btn.focus_mode = Control.FOCUS_NONE
	clear_btn.custom_minimum_size = Vector2(64, 40)
	Ledger.button(clear_btn)
	clear_btn.pressed.connect(func():
		_set_ip_text("")
		if _ip_touch:
			_open_ip_pad()
		else:
			_net_input.grab_focus())
	ip_row.add_child(clear_btn)
	box.add_child(ip_row)

	# 手指点的机器上这格得明说"点它"，不然没人会想到去点一个显示着字的格子
	if _ip_touch:
		var pad_tip := Label.new()
		var tip_text := "点上面的地址框，会弹出小键盘（不用系统的）"
		if OS.has_feature("web"):
			tip_text = "点上面的地址框就能改（网页版弹的是浏览器自己的输入框，iPad 也弹得出）"
		pad_tip.text = tip_text
		pad_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pad_tip.custom_minimum_size = Vector2.ZERO
		pad_tip.add_theme_font_size_override("font_size", 12)
		pad_tip.add_theme_color_override("font_color", UIStyle.GOLD)
		box.add_child(pad_tip)

	# 自己的局域网地址：房主把这串念给对方就行，省得两边都去查网络设置
	var myip := Label.new()
	myip.text = "本机局域网 IP：%s（当房主时把这串告诉对方）" % _local_ip_text()
	myip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	myip.custom_minimum_size = Vector2.ZERO
	myip.add_theme_font_size_override("font_size", 12)
	myip.add_theme_color_override("font_color", UIStyle.DIM)
	box.add_child(myip)

	var join_btn := Button.new()
	join_btn.text = "加入这场厨房"
	join_btn.custom_minimum_size = Vector2(0, 44)
	Ledger.button(join_btn)
	join_btn.pressed.connect(_on_join)
	box.add_child(join_btn)

	_status = Label.new()
	_status.text = "当前状态：单机"
	_status.add_theme_font_size_override("font_size", 13)
	_status.add_theme_color_override("font_color", UIStyle.DIM)
	box.add_child(_status)

	var back := Button.new()
	back.text = "返回"
	back.custom_minimum_size = Vector2(0, 44)
	Ledger.button(back)
	back.pressed.connect(_close_overlay)
	frame.add_child(back)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for b in card.find_children("*", "Button", true, false):
		UIStyle.fit_button(b, 16)

	_popup_with(card)
	# 一打开就把光标放进 IP 框并整段选中：想改地址直接敲，不用先摸清光标在哪。
	# 手指点的机器不抢焦点（那格是按钮替身，抢焦点也打不了字）。
	if _net_input and not _ip_touch:
		_net_input.grab_focus()
		_net_input.select_all()


func _prepare_room() -> bool:
	if Net.kitchen_scene:
		return true
	var card := PanelContainer.new()
	var box := VBoxContainer.new()
	card.add_child(box)
	box.add_theme_constant_override("separation", 12)
	Ledger.heading(_text(box, "准备厨房", 22, UIStyle.INK))
	var hint := _text(box, "正在摆好厨具和食材，点返回可取消。", 15, UIStyle.DIM)
	hint.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var progress := ProgressBar.new()
	progress.name = "Loading"
	progress.max_value = 1.0
	progress.step = 0.001
	progress.custom_minimum_size.y = 12
	progress.show_percentage = false
	UIStyle.paint_bar(progress, Color("ac3920"))
	box.add_child(progress)
	Net.kitchen_progress.connect(progress.set_value)
	_action(box, "返回", _close_overlay)
	_popup_with(card, Vector2(490, 258))
	var prompt := _overlay
	# 先绘制准备页，第一批资源再大也能看见正在做什么。
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(prompt) or prompt != _overlay:
		return false
	var loaded := await Net.prepare_kitchen()
	await get_tree().process_frame
	if not is_instance_valid(prompt) or prompt != _overlay:
		return false
	if not loaded:
		_popup("无法加载厨房", "请确认游戏文件完整，再试一次。", [])
	return loaded


func _on_host(id: String) -> void:
	if not await _prepare_room():
		return
	if not id.is_empty() and not SaveManager.open_save(id):
		_popup("无法读档", "找不到这份存档，请重新选择。", [])
		return
	if not Net.host_room(Net.port):
		_popup("无法开房", Net.last_error, [])
		return
	if id.is_empty():
		# 等确认已开房再建档，取消或端口占用时不留空档。
		SaveManager.new_run("net")
		if not SaveManager.has_save():
			Net.leave_room()
			_popup("无法建档", "未能保存新摊，请检查可用空间后重试。", [])
			return
	else:
		SaveManager.set_mode(id, "net")
		GameState.current_mode = "net"
	_enter_game()


func _on_join() -> void:
	var ip := _net_input.text.strip_edges() if _net_input else ""
	if ip == "":
		ip = "127.0.0.1"
	if not _looks_like_ip(ip):
		if _status:
			_status.text = "地址不对：「%s」不是四段数字（例 192.168.1.20）" % ip
		return
	if not await _prepare_room():
		return
	_popup("加入厨房", "正在连接 %s，等待房主的存档。点返回可取消。" % ip, [])
	var prompt := _overlay
	if not Net.join_room(ip, Net.port):
		_popup("无法加入", Net.last_error, [])
		return
	var connected := await _wait_join(prompt)
	if not is_instance_valid(prompt) or prompt != _overlay:
		return
	if connected:
		_enter_game()
	else:
		_popup("无法加入", Net.last_error if Net.last_error else "请确认房主已开房、地址正确且连接同一局域网。", [])


## 点一下地址格就让人输地址。
## 网页版：借浏览器自带的输入框（window.prompt）——iPad Safari 只在浏览器自己的输入框里
## 才肯弹键盘，Godot 画布里的 LineEdit 怎么求它都没用；安卓网页版也是同样毛病。
## 原生手机 / 平板：没有浏览器可用，走自绘数字键盘（ui/number_pad.gd）。
## 桌面：什么都不用做，LineEdit 本来就能打字。
func _on_ip_gui_input(event: InputEvent) -> void:
	var hit := false
	if event is InputEventScreenTouch:
		hit = event.pressed
	elif event is InputEventMouseButton:
		hit = event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if not hit:
		return
	if _is_touch_device():
		_open_ip_pad()


## 是不是"用手指点"的机器：手机 / 平板（含网页版）
static func _is_touch_device() -> bool:
	if OS.has_feature("mobile"):
		return true
	if not OS.has_feature("web"):
		return false
	if OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return true
	return DisplayServer.is_touchscreen_available()


func _open_ip_pad() -> void:
	if _net_input == null:
		return
	if OS.has_feature("web"):
		# 网页版交给浏览器自己的输入框：iPad Safari 只在浏览器自己的弹框里才肯弹键盘，
		# 安卓网页版同样——Godot 画布里的 LineEdit 要不出键盘，要不键盘出来了字进不去。
		var js := "window.prompt(%s, %s)" % [
			JSON.stringify("房主的局域网 IP，例如 192.168.1.20"),
			JSON.stringify(str(_net_input.text)),
		]
		var res = JavaScriptBridge.eval(js, true)
		# 返回 null = 用户点了取消，保持原来的地址不动
		if res != null:
			_set_ip_text(str(res).strip_edges())
		return
	NumberPad.open(_net_input, "房主的局域网 IP", true, 15,
		func():
			_refresh_ip_btn()
			if not _ip_touch:
				_net_input.call_deferred("select_all"))


## 输入框里显示的地址：空着就提示一句，别让人对着白框发呆
func _ip_display() -> String:
	var t := _net_input.text.strip_edges() if _net_input else ""
	return t if t != "" else "点这里输地址"


func _refresh_ip_btn() -> void:
	if _ip_btn != null and is_instance_valid(_ip_btn):
		_ip_btn.text = _ip_display()


## 改地址统一走这里：面板上的按钮文字和 LineEdit 里的字始终对得上
func _set_ip_text(s: String) -> void:
	if _net_input == null:
		return
	_net_input.text = s
	_refresh_ip_btn()


## 四段数字、每段 0~255
static func _looks_like_ip(s: String) -> bool:
	var parts := s.split(".")
	if parts.size() != 4:
		return false
	for p in parts:
		if p == "" or not p.is_valid_int():
			return false
		var n := int(p)
		if n < 0 or n > 255:
			return false
	return true


## 本机的局域网地址：优先 192.168. / 10. / 172. 开头那种私网地址
func _local_ip_text() -> String:
	var fallback := ""
	for a in IP.get_local_addresses():
		var s := String(a)
		if s == "" or s.contains(":") or s.begins_with("127.") or s.begins_with("169.254."):
			continue
		if s.begins_with("192.168.") or s.begins_with("10.") or s.begins_with("172."):
			return s
		if fallback == "":
			fallback = s
	if fallback != "":
		return fallback
	# 网页版查不到本机内网地址（浏览器不给），别教人用 ipconfig
	return "没查到（浏览器不给看本机地址）" if OS.has_feature("web") else "没查到，用 ipconfig 看一眼"


func _wait_join(prompt: Control, timeout := 12.0) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000.0)
	while is_instance_valid(prompt) and prompt == _overlay and Net.is_client():
		if Net.got_state:
			return true
		if Time.get_ticks_msec() >= end:
			Net.leave_room()
			break
		await get_tree().process_frame
	return false


var _save_sort := "modified"
var _save_list_box: VBoxContainer
var _save_purpose := "play"


func _open_saves(purpose: String) -> void:
	_save_purpose = purpose
	var card := PanelContainer.new()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	var caption := "联机 · 新开或继续" if purpose == "host" else "挑一个存档"
	Ledger.heading(_text(box, caption, 20, UIStyle.INK))
	var note := "进度由房主保存。" if purpose == "host" else "每次新开一摊都会单独存档。收摊的旧档可在经营记录里查看。"
	var hint := _text(box, note, 14, UIStyle.DIM)
	hint.name = "Hint"
	var sort_row := _row(box)
	for pair in SORT:
		var key := String(pair[0])
		_action(sort_row, pair[1], func():
			_save_sort = key
			_refresh_saves(sort_row))
	var scroll := _scroll(box)
	_save_list_box = VBoxContainer.new()
	_save_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_list_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_save_list_box)
	_refresh_saves(sort_row)
	var foot := _row(box)
	if purpose in ["play", "host"]:
		_action(foot, "新开一摊并开房" if purpose == "host" else "新开一摊", func():
			_close_overlay()
			if purpose == "host":
				_on_host("")
			else:
				_on_new_game())
	_action(foot, "返回", _close_overlay)
	_popup_with(card, Vector2(820, 694))


func _scroll(parent: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	return scroll


func _refresh_saves(sort_row: Control) -> void:
	for i in SORT.size():
		var chip := sort_row.get_child(i) as Button
		var selected: bool = _save_sort == SORT[i][0]
		Ledger.button(chip, selected)
		chip.text = ("↓" if selected else "") + String(SORT[i][1])
		UIStyle.fit_button(chip, 13, 44, 3)
	for child in _save_list_box.get_children():
		_save_list_box.remove_child(child)
		child.queue_free()
	var rows := SaveManager.list_saves(_save_sort)
	if rows.is_empty():
		_text(_save_list_box, {"host": "点下方「新开一摊并开房」，和搭档从第一天开始。", "play": "点下方「新开一摊」开始营业。"}.get(_save_purpose, "开张后可以来这里查看进度。"), 16, UIStyle.DIM)
	for r in rows:
		_save_row(_save_list_box, r, sort_row)


func _save_row(parent: Node, r: Dictionary, sort_row: Control) -> void:
	var failed := bool(r.failed)
	var is_net := String(r.mode) == "net"
	var row := PanelContainer.new()
	var tone := UIStyle.DANGER if failed else (UIStyle.READY if is_net else UIStyle.PRICE)
	var style := Ledger.row_card(false, 12)
	if failed:
		style.bg_color = UIStyle.BG
	style.border_color = tone if Settings.strong_contrast else tone.lightened(0.44)
	style.border_width_left = 5
	row.add_theme_stylebox_override("panel", style)
	parent.add_child(row)
	var box := VBoxContainer.new()
	row.add_child(box)
	var mode := "联机" if is_net else "单机"
	var stage := "已收摊" if failed else String(STAGES.get(r.stage, "营业中"))
	_text(box, "%s · 第 %d 天" % [r.store, r.day], 18, UIStyle.INK)
	_text(box, "%s  %s    ¥%d   口碑 %.1f" % [mode, stage, r.money, r.rating], 14, tone)
	_text(box, "上次 %s   ·   建于 %s   ·   %.1f KB" % [r.modified, String(r.created).left(10), float(r.size) / 1024.0], 13, UIStyle.DIM)
	var actions := _row(box)
	actions.add_theme_constant_override("separation", 18)
	var go := _action(actions, "用这档开房" if _save_purpose == "host" else "继续", _pick_save.bind(r), true)
	go.disabled = failed
	if _save_purpose == "play":
		var del := Button.new()
		del.text = "删除"
		Ledger.button(del)
		UIStyle.fit_button(del, 14)
		del.custom_minimum_size.x = 92
		del.pressed.connect(_ask_delete.bind(r, del, sort_row))
		actions.add_child(del)


func _pick_save(r: Dictionary) -> void:
	if _save_purpose == "record":
		_show_record(r)
		return
	if _save_purpose == "host":
		_on_host(String(r.id))
		return
	if not await _prepare_room():
		return
	if SaveManager.open_save(String(r.id)):
		_enter_game()
	else:
		_popup("无法读档", "找不到这份存档，请重新选择。", [])


func _ask_delete(r: Dictionary, del: Button, sort_row: Control) -> void:
	if del.text == "确认删除":
		SaveManager.delete_save(String(r.id))
		_refresh_saves(sort_row)
		_build_buttons()
		_layout()
		sort_row.get_child(0).grab_focus()
		return
	del.text = "确认删除"
	Ledger.button(del, true)
	UIStyle.fit_button(del, 14)
	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(del) and del.text == "确认删除":
		del.text = "删除"
		Ledger.button(del)
		UIStyle.fit_button(del, 14)


func _on_quit() -> void:
	Sfx.stop_all()
	await get_tree().create_timer(0.10).timeout
	get_tree().quit()


func _popup(title: String, text: String, _extra: Array) -> void:
	var card := PanelContainer.new()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	Ledger.heading(_text(box, title, 20, UIStyle.INK))
	var paper := VBoxContainer.new()
	paper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paper.add_theme_constant_override("separation", 9)
	_scroll(box).add_child(paper)
	var lines := text.split("\n")
	for i in lines.size():
		var row := _row(paper)
		if lines.size() > 1:
			var number := _text(row, "%02d" % (i + 1), 14, UIStyle.DANGER)
			number.custom_minimum_size.x = 26
		var body := _text(row, lines[i], 15, UIStyle.INK)
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_theme_constant_override("line_spacing", 5)
	_action(box, "返回", _close_overlay)
	_popup_with(card, Vector2(664, clampf(text.count("\n") * 50 + 252, 252, 730)))


func _popup_with(node: PanelContainer, extent := Vector2(560, 570)) -> void:
	_close_overlay()
	_suspend()
	_overlay = Control.new()
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Ledger.DIM
	_overlay.add_child(dim)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	node.set_meta("extent", extent)
	_overlay.add_child(node)
	Ledger.enter(node)
	node.add_to_group(&"focus_scope")
	_popup_card = node
	node.minimum_size_changed.connect(_refit.bind(node))
	_position_popup()
	var buttons := node.find_children("*", "Button", true, false)
	if not buttons.is_empty():
		buttons[0].grab_focus()


func _position_popup() -> void:
	var area := ScreenFit.safe.size / ScreenFit.unit
	var extent: Vector2 = _popup_card.get_meta("extent")
	extent = extent.min(area - Vector2(16, 16)).max(Vector2(286, 236))
	var hint := _popup_card.find_child("Hint", true, false) as Label
	if hint:
		hint.visible = extent.y > 441
	Ledger.board(_popup_card, 12 if ScreenFit.compact else 23)
	_popup_card.set_meta("target", extent)
	ScreenFit.center(_popup_card, extent, ScreenFit.unit)


func _refit(card: Control) -> void:
	if card.has_meta("target") and card.is_inside_tree():
		card.size = card.get_meta("target")


func _close_overlay() -> void:
	if Net.is_client() and not is_instance_valid(Net.kitchen):
		Net.leave_room()
	if is_instance_valid(_overlay):
		_overlay.hide()
		_overlay.queue_free()
		_overlay = null
		_popup_card = null
		_restore()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and _overlay:
		if _popup_card is Pages and _popup_card.is_detail:
			_on_record()
		else:
			_close_overlay()
		get_viewport().set_input_as_handled()
