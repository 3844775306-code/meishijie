extends PanelContainer
const Ledger := preload("res://ui/ledger_style.gd")
## 独立 CanvasLayer 或主菜单下的纸页。标题和操作留在两端，正文滚动。
var ledger := false
var body := VBoxContainer.new()
var extent := Vector2.ZERO
var cap := Vector2(890, 720)
var room := Vector2.ZERO


func mount(parent: Control, limit: Vector2, with_ledger := false) -> void:
	ledger = with_ledger
	add_to_group(&"focus_scope")
	cap = limit
	parent.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Ledger.DIM if ledger else Color("2b190fb0")
	parent.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	name = "Sheet"
	parent.add_child(self)
	if ledger:
		Ledger.enter(self)
	add_child(body)
	minimum_size_changed.connect(_refit)
	ScreenFit.changed.connect(layout)
	layout()


func layout() -> void:
	extent = (ScreenFit.safe.size / ScreenFit.unit - Vector2(16, 16)).min(cap).max(Vector2(286, 244))
	var small := extent.x < 615 or extent.y < 498
	var pad := 10 if small else 20
	if ledger:
		Ledger.board(self, pad)
	else:
		var edge := UIStyle.INK if Settings.strong_contrast else UIStyle.CARD_EDGE
		var sb := UIStyle.card(UIStyle.CARD, 14 if small else 22, edge, 2, pad)
		sb.shadow_color = UIStyle.SHADOW
		sb.shadow_size = 12
		sb.shadow_offset = Vector2(0, 6)
		add_theme_stylebox_override("panel", sb)
	body.add_theme_constant_override("separation", 7 if small else 11)
	room = extent - Vector2.ONE * pad * 2
	ScreenFit.center(self, extent, ScreenFit.unit)


func _refit() -> void:
	if is_inside_tree() and extent.x > 0:
		size = extent


func row(parent: Control, gap := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	parent.add_child(h)
	return h


func col(parent: Control, gap := 5) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(v)
	return v


func scroll(parent: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.follow_focus = true
	parent.add_child(s)
	return s


func line(parent: Control, caption: String, fs: int, ink := UIStyle.INK, wrap := true) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", ScreenFit.font(fs))
	l.add_theme_color_override("font_color", ink)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.size.x = 320
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = caption
	parent.add_child(l)
	return l


func action(parent: Control, caption: String, handler: Callable, accent := false, fs := 15) -> Button:
	var b := Button.new()
	b.text = caption
	b.custom_minimum_size.x = 44
	if ledger:
		Ledger.button(b, accent)
	elif accent:
		UIStyle.paint_button(b, UIStyle.GOLD, UIStyle.ON_GOLD)
	else:
		UIStyle.paint_button_ghost(b)
	UIStyle.fit_button(b, fs)
	b.pressed.connect(handler)
	parent.add_child(b)
	return b


func icon(parent: Control, tex: Texture2D, side := 44.0) -> TextureRect:
	var picture := TextureRect.new()
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.texture = tex
	picture.custom_minimum_size = Vector2.ONE * side
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(picture)
	return picture


func clear(parent: Node) -> void:
	for c in parent.get_children():
		parent.remove_child(c)
		c.queue_free()
