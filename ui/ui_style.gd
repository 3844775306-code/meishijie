extends Node
## 统一的视觉语言：色板 + Theme + 圆角卡片工具。
## 所有 UI 都从这里取样式——改配色只改这一个文件。

const BG := Color("f7ecdd")          # 奶油底
const BG_SOFT := Color("efe1cd")     # 次级面
const CARD := Color("fff9e7")        # 卡片（牛奶白）
const CARD_EDGE := Color("c58e4e")   # 卡片描边（焦糖边）
const INK := Color("572810")         # 主文字（可可棕）
const DIM := Color("805033")         # 次要文字
const PRICE := Color("8a4e0d")       # 小号价格
const READY := Color("276242")       # 深底白字的完成标
const DANGER := Color("9d342f")      # 火候与错误文字
const GOLD := Color("f39c33")        # 钱 / 高亮（橘子糖）
const GREEN := Color("4fae6a")       # 完成
const RED := Color("d9534f")         # 失败
const WARM := Color("f2a03c")        # 夜市暖光
const ON_GOLD := Color("5c3312")     # 橘色底上的字（深可可）
const SHADOW := Color(0.35, 0.24, 0.14, 0.28)  # 卡片投影


func _ready() -> void:
	# 根 Window 挂主题，全场景 Control 自动继承
	get_tree().root.theme = build_theme()


func focus_ring() -> StyleBoxFlat:
	var edge := card(Color.TRANSPARENT, 10, Color("18605c"), 3)
	edge.set_expand_margin_all(2)
	edge.set_content_margin_all(0)
	return edge


func build_theme() -> Theme:
	# 启动、菜单、CanvasLayer 和直接调用 draw_string 的控件共用一条字体回退链。
	var t := preload("res://ui/default_theme.tres").duplicate() as Theme
	ThemeDB.fallback_font = t.default_font
	t.set_color("font_color", "Label", INK)

	# 未单独着色的控件也使用绘卷的蜜色按钮与纸卡。
	var art = load("res://ui/journey_style.gd")
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var tint := Color.WHITE
		if state == "hover":
			tint = Color(1.08,1.08,1.08)
		elif state == "disabled":
			tint = Color("c9c5b9")
		elif "pressed" in state:
			tint = Color("e6c39c")
		var base: StyleBox = art.tile(art.HONEY, tint)
		base.set_content_margin_all(6)
		t.set_stylebox(state, "Button", base)
	for kind in ["Button", "CheckButton", "HSlider", "LineEdit", "OptionButton"]:
		t.set_stylebox("focus", kind, focus_ring())
	t.set_color("font_color", "Button", INK)
	t.set_color("font_focus_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_disabled_color", "Button", Color(0.47, 0.4, 0.33))
	t.set_font_size("font_size", "Button", 17)

	# --- CheckBox ---
	t.set_color("font_color", "CheckBox", INK)
	t.set_color("font_hover_color", "CheckBox", INK)
	t.set_color("font_pressed_color", "CheckBox", INK)
	t.set_font_size("font_size", "CheckBox", 16)

	# --- ProgressBar：细槽 + 白色填充（颜色由各处 modulate 决定）---
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.42, 0.31, 0.2, 0.16)
	bg.set_corner_radius_all(5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOLD
	fill.set_corner_radius_all(5)
	t.set_stylebox("background", "ProgressBar", bg)
	t.set_stylebox("fill", "ProgressBar", fill)

	# --- HSlider：同一条细槽，走过的一段是金色（设置面板里用）---
	var track := card(Color(0.42, 0.31, 0.20, 0.18), 4, Color(0, 0, 0, 0), 0, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var walked := card(GOLD, 4, Color(0, 0, 0, 0), 0, 0)
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", walked)
	t.set_stylebox("grabber_area_highlight", "HSlider", walked)

	# --- Panel / PanelContainer ---
	t.set_stylebox("panel", "Panel", art.tile(art.PAPER))
	var paper: StyleBox = art.tile(art.PAPER)
	paper.set_content_margin_all(18)
	t.set_stylebox("panel", "PanelContainer", paper)
	return t


## 一个圆角卡片 stylebox。radius / 描边 / 内边距都能调。
func card(color: Color, radius := 14, edge := Color(0, 0, 0, 0), edge_width := 0, margin := 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	if edge_width > 0:
		sb.set_border_width_all(edge_width)
		sb.border_color = edge
	if margin > 0.0:
		sb.set_content_margin_all(margin)
	return sb


## 给任意 Panel 换底色：只在值真变了才改，且只改这个面板自己的 override
## （绝不能去改主题里那份共享的 stylebox，否则一改全场景面板全变）
func paint(p: Panel, color: Color, edge := Color(0, 0, 0, 0), radius := 14, edge_width := 0) -> void:
	var sb: StyleBoxFlat = null
	if p.has_theme_stylebox_override("panel"):
		sb = p.get_theme_stylebox("panel") as StyleBoxFlat
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.anti_aliasing = true
		sb.set_corner_radius_all(radius)
		p.add_theme_stylebox_override("panel", sb)
	if sb.bg_color != color:
		sb.bg_color = color
	if sb.corner_radius_top_left != radius:
		sb.set_corner_radius_all(radius)
	if sb.border_width_top != edge_width:
		sb.set_border_width_all(edge_width)
	if edge_width > 0 and sb.border_color != edge:
		sb.border_color = edge


## 实心主按钮（金 / 绿 / 红）：菜单、暂停这些"要人一眼看见"的地方用
## 和商店按钮（paint_button_rich）共用同一份皮肤：上亮下深 + 深一圈描边 + 按下时反过来。
## 以前这两套是各写各的，差在内边距和一点点明暗上，同一屏并排就能看出"两种按钮"。
func paint_button(b: Button, bg: Color, fg: Color, font_size := 18, radius := 14) -> void:
	paint_button_rich(b, bg, fg, font_size, radius)


## 次要按钮（描边卡片），和实心主按钮搭着用。
## 形状、圆角、描边宽度、按下反向都和主按钮一致，只换颜色——
## 不然同一块界面上两种按钮像是两套皮肤拼起来的。
func paint_button_ghost(b: Button, font_size := 17, radius := 14) -> void:
	var edge := CARD.darkened(0.16)
	b.add_theme_stylebox_override("normal",
		grad_box(CARD.lightened(0.04), CARD.darkened(0.07), radius, edge, 1, 12))
	b.add_theme_stylebox_override("hover",
		grad_box(CARD.lightened(0.10), CARD.lightened(0.0), radius, GOLD, 2, 12))
	b.add_theme_stylebox_override("pressed",
		grad_box(BG_SOFT.darkened(0.06), BG_SOFT.lightened(0.06), radius, GOLD, 2, 12))
	var off := Color("ded6c9")
	b.add_theme_stylebox_override("disabled",
		grad_box(off.lightened(0.10), off.darkened(0.07), radius, Color("b6ada0"), 1, 12))
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, INK)
	b.add_theme_color_override("font_disabled_color", Color(0.47, 0.41, 0.35))
	b.add_theme_font_size_override("font_size", font_size)


## 列表里的"一行一个"按钮（商店四行、进货行）：同一套渐变皮肤，只是内边距压小、圆角小一格，
## 才塞得进 30 多像素的行高。形状语言和别的按钮仍然一致。
func paint_button_row(b: Button, font_size := 15, align_left := true) -> void:
	var edge := CARD.darkened(0.16)
	b.add_theme_stylebox_override("normal",
		grad_box(CARD.lightened(0.04), CARD.darkened(0.06), 12, edge, 1, 6))
	b.add_theme_stylebox_override("hover",
		grad_box(CARD.lightened(0.10), CARD.lightened(0.0), 12, GOLD, 1, 6))
	b.add_theme_stylebox_override("pressed",
		grad_box(BG_SOFT.darkened(0.06), BG_SOFT.lightened(0.05), 12, GOLD, 1, 6))
	var off := Color("ded6c9")
	b.add_theme_stylebox_override("disabled",
		grad_box(off.lightened(0.10), off.darkened(0.07), 12, Color("b6ada0"), 1, 6))
	if align_left:
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, INK)
	b.add_theme_color_override("font_disabled_color", Color(0.47, 0.41, 0.35))
	b.add_theme_font_size_override("font_size", font_size)


## 进度条填充色（只改填充，底槽走主题）——老接口，保留给不想换皮的调用
func paint_bar_fill(bar: ProgressBar, color: Color) -> void:
	var sb: StyleBoxFlat = null
	if bar.has_theme_stylebox_override("fill"):
		sb = bar.get_theme_stylebox("fill") as StyleBoxFlat
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", sb)
	if sb.bg_color != color:
		sb.bg_color = color


## 统一进度条皮肤：内凹底槽 + 渐变填充（顶亮底暗），全工程的条都长这一根。
## 顾客耐心条、今天倒计时、加工进度都用它——以前这三种各画各的，粗细和圆角都不一样。
func paint_bar(bar: ProgressBar, color: Color) -> void:
	var h := maxf(bar.size.y, bar.custom_minimum_size.y)
	var r := int(clampf(floor(h * 0.5), 2.0, 5.0))
	if h <= 0.0:
		r = 4
	var track := grad_box(Color(0.36, 0.27, 0.18, 0.34), Color(0.36, 0.27, 0.18, 0.16),
		r, Color(0.36, 0.27, 0.18, 0.42), 1)
	track.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	track.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	bar.add_theme_stylebox_override("background", track)
	bar.add_theme_stylebox_override("fill",
		grad_box(color.lightened(0.32), color.darkened(0.14), r, color.darkened(0.30), 1))


# ---------------------------------------------------------------- 面板三件套
#
# 一块大面板 = 外框（卡片本身）+ 内缩一格的细金线 + 题头。全工程的面板都照这个来，
# 一眼看过去才是同一家店的招牌。

## 内缩一格的细金线：塞进 Panel 里，尺寸给面板自己的 size
func inner_frame(sz: Vector2, inset := 10.0, radius := 18, alpha := 0.22) -> Panel:
	var p := Panel.new()
	p.position = Vector2(inset, inset)
	p.size = sz - Vector2(inset * 2.0, inset * 2.0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel",
		card(Color(0, 0, 0, 0), radius, Color(1.0, 0.90, 0.72, alpha), 1))
	return p


## 一条极细的分隔线（标题下、行之间、底条上）
func hairline(w: float, alpha := 0.16, color := Color(0.62, 0.50, 0.36)) -> ColorRect:
	var l := ColorRect.new()
	l.color = Color(color.r, color.g, color.b, alpha)
	l.custom_minimum_size = Vector2(w, 1)
	l.size = Vector2(w, 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## 一块小分节标题：前面一颗金点，后面疏字
func section(text: String, font_size := 15) -> Label:
	var l := Label.new()
	l.text = "● " + text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", GOLD)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ---------------------------------------------------------------- 质感：渐变 + 高光（程序生成，不新增素材）
#
# 第 51 轮的商店卡原来是"平涂单一底色 + 一圈描边"，四列摆开像四张便利贴。
# 这里用两张程序贴图把"厚度"做出来，全部运行时生成、进缓存，不占仓库：
#   · `_shape_tex()`  竖渐变 + 圆角 + 顶部 1px 高光 + 底部 2px 压暗 + 可选描边；
#   · `sheen()`       叠在卡片上的一层"顶亮底透"，不改底色、不改圆角。
# 生成一次缓存一份，四五十张卡也是同一张纹理在复用。

static var _shape_cache := {}


## 一张"竖渐变 + 圆角 + 高光"的小方图：角上 alpha 按圆角算，中间靠 9-patch 拉伸。
## 之所以不用 StyleBoxFlat，是因为它只认单色底，渐变只能靠贴图。
static func _shape_tex(top: Color, bottom: Color, radius: int, edge: Color, edge_w: int) -> ImageTexture:
	var key := "%s|%s|%d|%s|%d" % [top.to_html(), bottom.to_html(), radius, edge.to_html(), edge_w]
	if _shape_cache.has(key):
		return _shape_cache[key]
	var s := radius * 2 + 8
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		var k := float(y) / float(maxi(s - 1, 1))
		var base := top.lerp(bottom, k)
		for x in s:
			var a := _round_alpha(x, y, s, radius)
			if a <= 0.004:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var col := base
			if y == 0:
				col = base.lerp(Color(1, 1, 1), 0.52)      # 顶沿一点反光
			elif y <= 2:
				col = base.lerp(Color(1, 1, 1), 0.22)
			elif y >= s - 2:
				col = base.lerp(Color(0, 0, 0), 0.15)      # 底沿压暗，做出厚度
			if edge_w > 0 and a > 0.02 and _near_edge(x, y, s, radius, edge_w):
				col = col.lerp(edge, 0.85)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a * base.a))
	var tex := ImageTexture.create_from_image(img)
	_shape_cache[key] = tex
	return tex


## 圆角遮罩：到圆角圆心的距离，软一格做抗锯齿
static func _round_alpha(x: int, y: int, s: int, r: int) -> float:
	var cx := clampi(x, r, s - 1 - r)
	var cy := clampi(y, r, s - 1 - r)
	var d := Vector2(x - cx, y - cy).length()
	return clampf(float(r) + 0.5 - d, 0.0, 1.0)


## 是不是压在轮廓线上（描边）
static func _near_edge(x: int, y: int, s: int, r: int, w: int) -> bool:
	var cx := clampi(x, r, s - 1 - r)
	var cy := clampi(y, r, s - 1 - r)
	var d := Vector2(x - cx, y - cy).length()
	return d >= float(r) - float(w) - 0.5


## 渐变九宫格 stylebox：卡片底、按钮底都用它
static func grad_box(top: Color, bottom: Color, radius := 14, edge := Color(0, 0, 0, 0),
		edge_w := 0, pad := 0.0) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _shape_tex(top, bottom, radius, edge, edge_w)
	sb.set_texture_margin_all(radius)
	if pad > 0.0:
		sb.set_content_margin_all(pad)
	return sb


## 给一张卡片 / 面板叠一层"顶亮底暗"：不动它原本的底色和描边，只借一层明暗做出厚度。
## 整块卡片就靠它从"便利贴"变成"有厚度的塑料片"——顶沿一点点反光，底沿一点点压暗。
static func sheen(parent: Control, radius := 16, strength := 0.16, fade := 0.52) -> void:
	var lay := Panel.new()
	lay.name = "Sheen"
	lay.set_anchors_preset(Control.PRESET_FULL_RECT)
	lay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxTexture.new()
	sb.texture = _depth_tex(radius, strength, strength * 0.9)
	sb.set_texture_margin_all(radius)
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	lay.add_theme_stylebox_override("panel", sb)
	lay.set_meta("fade", fade)
	parent.add_child(lay)
	# 关键：塞到最底层。光只该打在卡片的底色上，不该糊在标题和图标上——
	# 之前挂在最上层，白色把字和图标一起洗淡，整张卡像蒙了层雾。
	parent.move_child(lay, 0)


## 内凹槽：跟 sheen 反着来——顶沿压暗、底沿提亮，看起来像在卡片上凿出来一个坑。
## 图标托、价格条用它，就不会再是一片"贴上去的白方块"。
static func groove(parent: Control, radius := 13, strength := 0.12) -> void:
	var lay := Panel.new()
	lay.name = "Groove"
	lay.set_anchors_preset(Control.PRESET_FULL_RECT)
	lay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxTexture.new()
	sb.texture = _depth_tex(radius, strength, strength * 0.9, true)
	sb.set_texture_margin_all(radius)
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	lay.add_theme_stylebox_override("panel", sb)
	lay.modulate = Color(1, 1, 1)
	parent.add_child(lay)
	parent.move_child(lay, 0)


## 一张"上白下棕"的透明遮罩：顶部一点白反光、底部一点棕压暗，中间全透。
## 用它叠在卡片上，底子是什么颜色都行，不用为每种卡片各生成一套渐变。
static func _depth_tex(radius: int, light: float, dark: float, flip := false) -> ImageTexture:
	var key := "depth|%d|%.3f|%.3f|%s" % [radius, light, dark, str(flip)]
	if _shape_cache.has(key):
		return _shape_cache[key]
	var s := radius * 2 + 12
	var top_col := Color(0.42, 0.29, 0.17) if flip else Color(1, 1, 1)
	var bot_col := Color(1, 1, 1) if flip else Color(0.42, 0.29, 0.17)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		var k := float(y) / float(maxi(s - 1, 1))
		var col := top_col
		var a := 0.0
		if k < 0.10:
			a = light * (1.0 - 0.30 * (k / 0.10))
		elif k < 0.46:
			a = light * 0.70 * (1.0 - (k - 0.10) / 0.36)
		elif k > 0.90:
			col = bot_col
			a = dark * ((k - 0.90) / 0.10)
		for x in s:
			var ra := _round_alpha(x, y, s, radius)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a * ra))
	var tex := ImageTexture.create_from_image(img)
	_shape_cache[key] = tex
	return tex


## 商店用的实心按钮：上亮下深的渐变 + 一圈深描边 + 按下时反过来（像真被按进去）
## 置灰也走这里：同一枚按钮只把颜色退成灰米，形状/描边/圆角一模一样，
## 不然"能点"和"点不了"长得像两种不同的东西。
static func paint_button_rich(b: Button, bg: Color, fg: Color, font_size := 15, radius := 12) -> void:
	var edge := bg.darkened(0.38)
	b.add_theme_stylebox_override("normal",
		grad_box(bg.lightened(0.17), bg.darkened(0.14), radius, edge, 1, 10))
	b.add_theme_stylebox_override("hover",
		grad_box(bg.lightened(0.28), bg.darkened(0.05), radius, INK, 1, 10))
	b.add_theme_stylebox_override("pressed",
		grad_box(bg.darkened(0.22), bg.lightened(0.04), radius, edge, 1, 10))
	var off := Color("d3ccbe")
	b.add_theme_stylebox_override("disabled",
		grad_box(off.lightened(0.10), off.darkened(0.08), radius, Color("aaa294"), 1, 10))
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, fg)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.41, 0.36))
	b.add_theme_color_override("font_outline_color", bg.darkened(0.55))
	b.add_theme_constant_override("outline_size", 0)
	b.add_theme_font_size_override("font_size", font_size)




func add_seal(parent: Control, side := 32.0) -> TextureRect:
	var seal := TextureRect.new()
	seal.texture = preload("res://core/snack_art.gd").icon("street_seal")
	seal.custom_minimum_size = Vector2.ONE * side
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	seal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(seal)
	return seal


## 只弹一次，快速连续得分时从原尺寸重播，避免文字越放越大。
func pop_number(label: Label, strength := .09) -> void:
	if Settings.low_motion or not label.is_inside_tree(): return
	if label.has_meta(&"number_pop"):
		var previous: Tween = label.get_meta(&"number_pop")
		if previous and previous.is_valid(): previous.kill()
	label.pivot_offset = label.size*.5
	label.scale = Vector2.ONE
	var tw := label.create_tween()
	label.set_meta(&"number_pop",tw)
	tw.tween_property(label,"scale",Vector2(1+strength*.55,1+strength),.08).set_trans(Tween.TRANS_SINE)
	tw.tween_property(label,"scale",Vector2.ONE,.21).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 小屏保留按钮的点按面积，收紧的只是文字周围的留白。
func fit_button(b: Button, fs := 15, height := 44.0, side := 6.0) -> void:
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size.y = height
	b.add_theme_font_size_override("font_size", ScreenFit.font(fs))
	for kind in ["normal", "hover", "pressed", "disabled"]:
		var box := b.get_theme_stylebox(kind).duplicate() as StyleBox
		box.content_margin_left = side
		box.content_margin_right = side
		box.content_margin_top = 4.0
		box.content_margin_bottom = 4.0
		b.add_theme_stylebox_override(kind, box)
