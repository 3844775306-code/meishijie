extends Control
const Ledger := preload("res://ui/ledger_style.gd")
## 主菜单、营业暂停共用。标题与返回固定在外面，声音、显示、操作三页独立。
signal closed

var _container := BoxContainer.new()
var _nav := BoxContainer.new()
var _wide := false
var _card := PanelContainer.new()
var _scroll := preload("res://ui/paged_scroll.gd").new()
var _columns := GridContainer.new()
var _back := Button.new()
var _scale_btn := Button.new()
var _hud_btn := Button.new()
var _sample := Label.new()
var _before: Control
var _sliders := {}
var _checks := {}
var _tabs: Array[Button] = []
var _sections: Array[VBoxContainer] = []
var _current := 0


func _ready() -> void:
	add_to_group(&"focus_scope")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_before = get_viewport().gui_get_focus_owner()
	var dim := ColorRect.new()
	dim.color = Ledger.DIM
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_card.name = "Card"
	Ledger.board(_card, 16)
	Ledger.enter(_card)
	add_child(_card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_card.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	box.add_child(top)
	var title := _label(top, "小店设置", 19)
	Ledger.heading(title,Ledger.Art.STAR)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_back.text = "完成"
	_back.custom_minimum_size = Vector2(92, 46)
	Ledger.button(_back, true)
	UIStyle.fit_button(_back, 15, 46)
	_back.pressed.connect(dismiss)
	top.add_child(_back)
	_container.size_flags_vertical = SIZE_EXPAND_FILL
	_container.add_theme_constant_override("separation", 10)
	box.add_child(_container)
	_container.add_child(_nav)
	for title_text in ["声音", "画面", "操作"]:
		var tab := Button.new()
		tab.text = title_text
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		tab.pressed.connect(_select.bind(_tabs.size()))
		_nav.add_child(tab)
		_tabs.append(tab)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.follow_focus = true
	_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_container.add_child(_scroll)
	_columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_theme_constant_override("h_separation", 10)
	_columns.add_theme_constant_override("v_separation", 14)
	_scroll.add_child(_columns)
	var mixer := _column("声音")
	for key in [&"master", &"music", &"sfx", &"street"]:
		_slider(mixer, key, {&"master": "总音量", &"music": "背景音乐", &"sfx": "操作与提示音", &"street": "街道环境声"}[key])
	var opts := _column("画面")
	var controls := _column("操作")
	_scale_btn.custom_minimum_size.y = 46
	Ledger.button(_scale_btn)
	UIStyle.fit_button(_scale_btn, 14, 46)
	_scale_btn.pressed.connect(func(): Settings.preference(&"text_step", (Settings.text_step + 1) % 3))
	var zoom := HBoxContainer.new()
	opts.add_child(zoom)
	_scale_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	_hud_btn.size_flags_horizontal = SIZE_EXPAND_FILL
	zoom.add_child(_scale_btn)
	_hud_btn.custom_minimum_size.y = 46
	Ledger.button(_hud_btn)
	UIStyle.fit_button(_hud_btn, 14, 46)
	_hud_btn.pressed.connect(func(): Settings.preference(&"hud_step", (Settings.hud_step + 1) % Settings.HUD_SCALES.size()))
	zoom.add_child(_hud_btn)
	Ledger.status(_sample)
	_sample.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	opts.add_child(_sample)
	for key in [&"strong_contrast", &"low_motion", &"left_handed", &"force_stick", &"fullscreen"]:
		var label: String = {&"strong_contrast": "增强对比", &"low_motion": "减少动态效果", &"left_handed": "左手操作 · 右手移动", &"force_stick": "始终显示摇杆", &"fullscreen": "全屏显示"}[key]
		_check(controls if key in [&"left_handed", &"force_stick", &"fullscreen"] else opts, key, label)
	_scroll.swipe.connect(func(direction: int): _select(clampi(_current + direction * (2 if _wide else 1), 0, 2)))
	_select(0)
	ScreenFit.changed.connect(_layout)
	_layout()
	_back.grab_focus()


func _select(i: int) -> void:
	_current = 0 if _wide and i == 1 else i
	for j in _tabs.size():
		_sections[j].visible = _current == j or (_wide and _current == 0 and j == 1)
		_tabs[j].visible = not _wide or j != 1
		_tabs[j].text = (["声音与画面", "", "操作与显示"] if _wide else ["声音", "画面", "操作"])[j]
		Ledger.tab(_tabs[j], j == _current)
		UIStyle.fit_button(_tabs[j], 14 if _wide else 15, 46)
	_scroll.scroll_vertical = 0


func _column(caption: String) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.name = caption
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 5)
	_columns.add_child(col)
	_sections.append(col)
	return col


func _label(parent: Node, caption: String, fs: int, color := UIStyle.INK) -> Label:
	var l := Label.new()
	l.text = caption
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", fs)
	parent.add_child(l)
	return l


func _layout() -> void:
	var available := ScreenFit.safe.size / ScreenFit.unit - Vector2(14, 14)
	Ledger.board(_card,12 if available.y<400 else 20)
	_wide = available.x >= 692 + Settings.text_step * 56
	_container.vertical = not _wide
	Ledger.sidebar(_nav, _wide, 108)
	_columns.columns = 2 if _wide else 1
	_select(_current)
	var wanted := Vector2(865, 418) if _wide else Vector2(672, 480)
	ScreenFit.center(_card, wanted.min(available).max(Vector2(286, 214)), ScreenFit.unit, 7)
	_hud_btn.text = "界面 %d%% ›" % roundi(Settings.HUD_SCALES[Settings.hud_step] * 100)
	_scale_btn.text = "文字 %s ›" % ["标准", "大", "特大"][Settings.text_step]
	_sample.text = "预览   02 号 · 薯条可取"
	_sample.add_theme_font_size_override("font_size", ScreenFit.font(16))
	_sample.add_theme_color_override("font_color", Color("20170f") if Settings.strong_contrast else UIStyle.READY)
	for key in _checks:
		_checks[key].set_pressed_no_signal(Settings.get(key))


func _slider(parent: VBoxContainer, key: StringName, title: String) -> void:
	var row := HBoxContainer.new()
	var tray := PanelContainer.new()
	tray.add_theme_stylebox_override("panel",Ledger.row_card(false,5))
	parent.add_child(tray)
	tray.add_child(row)
	var label := _label(row, title, 14)
	label.custom_minimum_size.x = 130
	var slider := HSlider.new()
	slider.name = String(key).capitalize() + "Level"
	slider.min_value = 0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.scrollable = false
	slider.custom_minimum_size = Vector2(0, 44)
	slider.value = Settings.get(String(key) + "_volume")
	var track := UIStyle.card(Color("c8a57a"), 5)
	var bar := UIStyle.card(Ledger.Art.TEAL, 5)
	for part in [track, bar]:
		part.content_margin_top = 4
		part.content_margin_bottom = 4
	for state in ["grabber", "grabber_highlight"]:
		slider.add_theme_icon_override(state, Ledger.mark(4))
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", bar)
	slider.add_theme_stylebox_override("grabber_area_highlight", bar)
	slider.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	label.text = "%s    %d%%" % [title, roundi(slider.value * 100)]
	slider.value_changed.connect(func(v: float):
		label.text = "%s    %d%%" % [title, roundi(v * 100)]
		Settings.set_level(key, v)
		if key in [&"sfx", &"master"]:
			Sfx.play(&"ui", -10))
	_sliders[key] = slider
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(slider)


func _check(parent: VBoxContainer, key: StringName, title: String) -> void:
	var check := CheckButton.new()
	check.text = title
	check.custom_minimum_size.y = 44
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		check.add_theme_color_override(state, UIStyle.INK)
	check.add_theme_stylebox_override("focus", UIStyle.focus_ring())
	check.add_theme_font_size_override("font_size", 14)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		check.add_theme_stylebox_override(state, Ledger.row_card("pressed" in state,6))
	check.add_theme_icon_override("unchecked", Ledger.mark(5))
	check.add_theme_icon_override("checked", Ledger.mark(6))
	check.button_pressed = Settings.get(key)
	check.toggled.connect(func(on: bool):
		if key == &"fullscreen":
			Settings.set_fullscreen(on)
		else:
			Settings.preference(key, on)
		Sfx.play(&"ui", -10))
	_checks[key] = check
	parent.add_child(check)


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		dismiss()


func dismiss() -> void:
	if is_queued_for_deletion():
		return
	Sfx.play(&"ui", -10)
	hide()
	closed.emit()
	if is_instance_valid(_before) and _before.is_visible_in_tree():
		_before.grab_focus()
	queue_free()
