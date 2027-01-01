extends Control
## 闯关的纸页、工具条都按安全区域布局。子控件只负责显示或接收按钮点击。
const Art := preload("res://ui/journey_style.gd")
const Ledger := preload("res://ui/ledger_style.gd")
const INK := Color("592e1c")
const MUTED := Color("7e4b31")
const PAPER := Color("ffefcbfa")
const SEA := Color("123e3def")
const LIGHT := Color("ffedc3")
const GOLD := Color("ffcc70")
const RED := Color("ac391b")
const JADE := Color("166956")
var portrait := false
var w := 0.0
var h := 0.0
var factor := 1.0


func adapt() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	var safe := ScreenFit.safe
	portrait = safe.size.x<safe.size.y*0.98
	var design := Vector2(540,894) if portrait else Vector2(1080,588)
	factor = minf(safe.size.x/design.x,safe.size.y/design.y)
	size = safe.size/factor
	scale = Vector2.ONE*factor
	position = safe.position
	w = size.x
	h = size.y


func put(parent: Control, node: Control, area: Rect2) -> void:
	node.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(node)
	node.position = area.position
	node.size = area.size


func paper(parent: Control, area: Rect2) -> PanelContainer:
	var node := PanelContainer.new()
	Ledger.board(node,16)
	put(parent,node,area)
	return node


func band(parent: Control, area: Rect2, color := SEA, edge := Color("d6ab65"), radius := 17) -> Panel:
	var node := Panel.new()
	if color==SEA:
		node.add_theme_stylebox_override("panel",Art.tile(Art.JADE))
	else:
		UIStyle.paint(node,color,edge,radius,2)
	put(parent,node,area)
	return node


func text(parent: Control, caption: String, area: Rect2, fs := 23, color := INK, align := HORIZONTAL_ALIGNMENT_CENTER, wrap := false) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	l.add_theme_color_override("font_color",color)
	l.text = caption
	put(parent,l,area)
	var font := l.get_theme_font("font")
	var wanted := fs+mini(2,Settings.text_step)
	if not wrap:
		while wanted>14 and font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,wanted).x>area.size.x-1:
			wanted -= 1
	l.add_theme_font_size_override("font_size",wanted)
	if not wrap and color==Art.CREAM and wanted>=22:
		Art.headline(l,wanted>=30)
	l.size = area.size
	return l


func action(parent: Control, caption: String, area: Rect2, clicked: Callable, accent := false, fs := 22) -> Button:
	var b := Button.new()
	b.text = caption
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	Art.skin(b,Art.RED if accent else Art.HONEY)
	parent.add_child(b)
	UIStyle.fit_button(b,fs,area.size.y,4)
	# 用户的大字偏好会在 fit_button 中生效，量取最终字号，避免二次放大。
	var font := b.get_theme_font("font")
	var wanted := b.get_theme_font_size("font_size")
	while wanted>14:
		var bounds := font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,wanted)
		if bounds.x<=area.size.x-15 and bounds.y<=area.size.y-8: break
		wanted -= 1
	b.add_theme_font_size_override("font_size",wanted)
	b.position = area.position
	b.size = area.size
	b.pressed.connect(func():
		Sfx.play(&"ui",-11.0,1.03)
		clicked.call())
	return b


func picture(parent: Control, tex: Texture2D, area: Rect2, cover := false) -> TextureRect:
	var t := TextureRect.new()
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if cover else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture = tex
	put(parent,t,area)
	return t


func item(parent: Control, id: String, area: Rect2) -> void:
	if not id:
		return
	var data := StationLibrary.find_item(id)
	if data and data.icon:
		picture(parent,data.icon,area)


func compact_row(parent: Control, area: Rect2, buttons: Array) -> Array:
	var weight := 0.0
	for info in buttons:
		weight += float(info[3]) if info.size()>3 else 1.0
	var unit := (area.size.x-(buttons.size()-1)*6)/weight
	var left := area.position.x
	var out := []
	for info in buttons:
		var width := unit*(float(info[3]) if info.size()>3 else 1.0)
		var b := action(parent,info[0],Rect2(left,area.position.y,width,area.size.y),info[1],info[2],21)
		out.append(b)
		left += width+6
	return out
