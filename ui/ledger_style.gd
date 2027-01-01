extends RefCounted
## 纸页、题签和分类共用旅途地图的材质。布局边距与绘制的木框独立。
const Art := preload("res://ui/journey_style.gd")
const FRAME := preload("res://assets/textures/journey_frame.svg")
const MARKS := preload("res://assets/textures/ledger_marks.svg")
const INK := Art.INK
const CREAM := Art.CREAM
const DIM := Color("102c29bf")
enum Kind { ACTION, DISH }


static func sheet(pad: int) -> StyleBoxTexture:
	var paper := StyleBoxTexture.new()
	paper.texture = FRAME
	paper.set_texture_margin_all(60)
	paper.set_content_margin_all(pad)
	paper.set_expand_margin_all(clampi(17-pad,0,6))
	return paper


static func board(panel: PanelContainer, pad: int, spacious := false) -> void:
	panel.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	var paper := sheet(pad)
	if spacious:
		paper.content_margin_top = pad * 1.85
		paper.content_margin_bottom = pad * 1.1
	panel.add_theme_stylebox_override("panel",paper)


static func row_card(selected: bool, pad: int) -> StyleBox:
	if Settings.strong_contrast:
		return UIStyle.card(Color("ffdfa0") if selected else Color("fff6de"),9,INK,2,pad)
	var box := Art.tile(Art.PICKED if selected else Art.PAPER)
	box.set_content_margin_all(pad)
	return box


static func sidebar(box: BoxContainer, vertical: bool, width := 100) -> void:
	box.vertical = vertical
	box.custom_minimum_size.x = width if vertical else 0
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 7)
	for b in box.get_children():
		b.size_flags_horizontal = Control.SIZE_FILL if vertical else Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 46 if vertical else 44


# 只有整列热区都能放下时才把分类放到侧边。
static func split(parent: Control, rail: BoxContainer, content: Control, width := 100) -> void:
	var holder := BoxContainer.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.add_theme_constant_override("separation", 9)
	parent.add_child(holder)
	holder.add_child(rail)
	holder.add_child(content)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.resized.connect(func():
		var side := holder.size.x >= 525 and holder.size.y >= rail.get_child_count()*53-7
		holder.vertical = not side
		sidebar(rail,side,width))


static func button(b: Button, accent := false, kind := Kind.ACTION) -> void:
	if kind==Kind.DISH:
		Art.skin(b,Art.PICKED if accent else Art.PAPER)
	else:
		Art.skin(b,Art.RED if accent else Art.HONEY)


# 让整张卡接收触摸，价格、名称和提示分别排版，避免大字号挤掉最后一行。
static func catalog_item(title: String, hint: String, price: String, image: Texture2D) -> Button:
	var item := Button.new()
	item.accessibility_name = title + " " + hint + " " + price
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var art := TextureRect.new()
	art.texture = image
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.add_child(art)
	for pair in [[title,INK],[hint,INK if Settings.strong_contrast else Color("845132")],[price,Color("a22e13")]]:
		var label := Label.new()
		label.text = pair[0]
		label.add_theme_color_override("font_color",pair[1])
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		item.add_child(label)
	item.resized.connect(_arrange_item.bind(item))
	return item


static func _arrange_item(item: Button) -> void:
	var area := item.size
	var icon: TextureRect = item.get_child(0)
	var side := floorf(minf(area.y-10,area.x*0.33))
	icon.size = Vector2.ONE * maxf(0,side)
	icon.position = Vector2(6,(area.y-side)/2)
	var width := maxf(1, area.x-side-19)
	var line := floorf((area.y-6)/3)
	var base := clampi(int(width/7),13,16)
	for i in 3:
		var text: Label = item.get_child(i+1)
		var fs := mini(ScreenFit.font(base if i==0 else (12 if i==1 else 14)),floori(line/1.45))
		text.add_theme_font_size_override("font_size",maxi(11,fs))
		text.position = Vector2(side+11,(area.y-line*3)/2+i*line)
		text.size = Vector2(width,line)


static func tab(b: Button, picked: bool) -> void:
	Art.skin(b,Art.JADE if picked else Art.HONEY)
	b.accessibility_description = "已选中" if picked else ""


static func heading(label: Label, symbol := Art.COMPASS) -> void:
	var ribbon := Art.tile(Art.JADE)
	ribbon.content_margin_left = 47
	ribbon.content_margin_right = 14
	ribbon.content_margin_top = 4
	ribbon.content_margin_bottom = 8
	label.add_theme_color_override("font_color", CREAM)
	Art.headline(label)
	label.add_theme_stylebox_override("normal",ribbon)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.y = 43
	var icon := TextureRect.new()
	icon.texture = Art.mark(symbol)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_child(icon)
	icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	icon.position = Vector2(9,(label.size.y-35)/2-2)
	icon.size = Vector2(35,35)


static func input_field(field: LineEdit) -> void:
	field.add_theme_color_override("font_color",INK)
	field.add_theme_color_override("font_placeholder_color",Color("82593b"))
	field.add_theme_color_override("caret_color",Art.TEAL)
	field.add_theme_color_override("selection_color",Color("1d756b55"))
	field.add_theme_stylebox_override("normal",UIStyle.card(Color("fff9e7"),12,Color("ac6a39"),1,9))
	field.add_theme_stylebox_override("focus",UIStyle.card(Color.TRANSPARENT,12,Art.TEAL,2,9))


static func status(label: Label) -> void:
	var band := UIStyle.card(Color("fae3b7"),9,Color("c8944e"),1,0)
	band.content_margin_left = 9
	band.content_margin_right = 9
	label.add_theme_stylebox_override("normal",band)
	label.add_theme_color_override("font_color",Art.TEAL)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.y = 29


static func mark(index: int) -> AtlasTexture:
	var picture := AtlasTexture.new()
	picture.atlas = MARKS
	picture.region = Rect2(index * 32, 0, 32, 32)
	picture.filter_clip = true
	return picture


static func enter(node: Control, turn := true) -> void:
	if turn:
		Sfx.play(&"paper", -15)
	if Settings.low_motion:
		return
	node.modulate.a = 0
	node.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(
		node, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
