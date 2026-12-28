extends RefCounted
## 主页与子页共用的木夹板。画面只提供材质，命中、文字与焦点仍由原控件负责。
const ATLAS := preload("res://assets/textures/home_ledger.png")
const MARKS := preload("res://assets/textures/ledger_marks.svg")
const INK := Color("532915")
const CREAM := Color("fff2d1")
const DIM := Color("301807af")
const BUTTONS := preload("res://assets/textures/ledger_buttons.svg")
const HERO := Rect2(0, 0, 160, 64)
const MAPLE := Rect2(0, 64, 160, 48)
const SELECTED := Rect2(0, 112, 160, 48)
const ICONS := [Rect2(834, 468, 269, 233), Rect2(1170, 469, 290, 237),
	Rect2(823, 728, 272, 270), Rect2(1175, 728, 289, 250)]


static func board(panel: PanelContainer, pad: int, home := false) -> void:
	# 纸页按安全区二次缩放，文字也按最终显示尺寸采样。
	panel.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	var inset := StyleBoxEmpty.new()
	inset.set_content_margin_all(pad)
	if home:
		inset.content_margin_top = pad * 1.85
		inset.content_margin_bottom = pad * 1.1
	panel.add_theme_stylebox_override("panel", inset)
	panel.set_meta("board_pad", pad)
	if not panel.has_meta("ledger"):
		panel.set_meta("ledger", home)
		panel.draw.connect(_draw_board.bind(panel))
	panel.queue_redraw()


static func _draw_board(panel: PanelContainer) -> void:
	# 顶边拆为五段，宽屏展开纸面时不拉长正中的黄铜夹。
	var home: bool = panel.get_meta("ledger")
	var pad := float(panel.get_meta("board_pad"))
	var w := panel.size.x
	var h := panel.size.y
	var rim := clampf(pad * 0.91, 10, 31)
	var top := pad * 1.82 if home else minf(pad + 6, 31)
	var half := minf(w * 0.19, top * 1.06)
	var sx := [29, 107, 279, 522, 690, 769]
	var sy := [6, 142, 914, 1013]
	var dx := [0.0, rim, w * 0.5 - half, w * 0.5 + half, w - rim, w]
	var dy := [0.0 if home else -6.0, top - (0 if home else 6), h - rim, h]
	for y in 3:
		for x in 5:
			var dest := Rect2(dx[x], dy[y], dx[x + 1] - dx[x], dy[y + 1] - dy[y])
			var src := Rect2(sx[x], sy[y], sx[x + 1] - sx[x], sy[y + 1] - sy[y])
			panel.draw_texture_rect_region(ATLAS, dest, src)


static func _tile(region: Rect2, tint: Color) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = BUTTONS
	box.region_rect = region
	box.modulate_color = tint
	# 九宫格切线要落在圆角之外，避免把两端的弧线拉进按钮中心。
	box.set_texture_margin_all(21 if region == HERO else 12)
	box.set_content_margin_all(6)
	return box


static func row_card(selected: bool, pad: int) -> StyleBoxFlat:
	var fill := Color("ffdfa8") if selected else Color("fff3d9")
	var edge := Color("bd3b19") if selected else Color("dbab72")
	return UIStyle.card(fill, 10, INK if Settings.strong_contrast else edge, 2 if selected else 1, pad)


enum Kind { ACTION, OPEN_SHOP, DISH, FOOTER }


static func button(b: Button, accent := false, kind := Kind.ACTION) -> void:
	var red := accent and kind != Kind.DISH
	var color := CREAM if red else INK
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, color)
	b.add_theme_color_override("font_disabled_color", Color("70523c"))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var shade := Color.WHITE
		if state == "hover":
			shade = Color(1.08, 1.045, 1.02)
		elif state == "pressed" or state == "hover_pressed":
			shade = Color("eccda7")
		elif state == "disabled":
			shade = Color("e5d6c0")
		var style: StyleBox
		if kind == Kind.DISH:
			var card := row_card(accent, 6)
			card.bg_color *= shade
			style = card
		elif kind == Kind.FOOTER and state == "normal":
			style = StyleBoxEmpty.new()
		else:
			var region := HERO if kind == Kind.OPEN_SHOP else SELECTED
			style = _tile(region if red and state != "disabled" else MAPLE, shade)
		b.add_theme_stylebox_override(state, style)
	var radius := 22 if kind == Kind.OPEN_SHOP else 12
	var focus := UIStyle.card(Color.TRANSPARENT, radius, Color("873813"), 2, 0)
	focus.set_expand_margin_all(2)
	b.add_theme_stylebox_override("focus", focus)
	b.add_theme_constant_override("outline_size", 1 if red else 0)
	b.add_theme_color_override("font_outline_color", Color("7e240d"))
	b.focus_mode = Control.FOCUS_ALL


static func icon(b: Button, index: int) -> void:
	var picture := AtlasTexture.new()
	picture.atlas = ATLAS
	picture.region = ICONS[index]
	picture.filter_clip = true
	b.icon = picture
	b.expand_icon = true
	b.add_theme_constant_override("h_separation", 6)


static func mark(index: int) -> AtlasTexture:
	var picture := AtlasTexture.new()
	picture.atlas = MARKS
	picture.region = Rect2(index * 32, 0, 32, 32)
	picture.filter_clip = true
	return picture


static func heading(label: Label) -> void:
	label.add_theme_color_override("font_color", INK)
	label.add_theme_stylebox_override("normal", heading_rule())


static func heading_rule() -> StyleBoxFlat:
	var rule := StyleBoxFlat.new()
	rule.bg_color = Color.TRANSPARENT
	rule.border_color = Color("b75c2b")
	rule.border_width_left = 4
	rule.content_margin_left = 10
	return rule


static func enter(node: Control, turn := true) -> void:
	if turn:
		Sfx.play(&"paper", -15)
	if Settings.low_motion:
		return
	node.modulate.a = 0
	node.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(
		node, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
