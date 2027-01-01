extends RefCounted
## 手绘图标共用一张图集，按钮的边饰按九宫格拉伸，文字和焦点由原生控件绘制。
const MARKS := preload("res://assets/textures/journey_marks.svg")
const TILES := preload("res://assets/textures/journey_tiles.svg")
const PHOTOS := preload("res://assets/textures/voyages.png")
const Book := preload("res://core/campaign/chapters.gd")
enum { HONEY, RED, JADE, WOOD, PAPER, PICKED, CLEAR, ROUND }
enum { STAR, COMPASS, BOOK, MEDAL, SOUND, MUTED, OPTIONS, BACK, NEXT, PAUSE, KNOT }
const GOLD := Color("ffdc86")
const INK := Color("572810")
const TEAL := Color("0b4a43")
const CREAM := Color("fff1cb")


static func mark(id: int) -> AtlasTexture:
	var tex := AtlasTexture.new()
	tex.atlas = MARKS
	tex.region = Rect2(2008,0,88,320) if id==KNOT else Rect2(id*200,0,200,200)
	tex.filter_clip = true
	return tex


static func tile(kind: int, shade := Color.WHITE) -> StyleBox:
	if kind==CLEAR:
		return StyleBoxEmpty.new()
	if kind==ROUND:
		var circle := StyleBoxFlat.new()
		circle.set_corner_radius_all(64)
		circle.set_border_width_all(3)
		circle.bg_color = CREAM*shade
		circle.border_color = Color("af6228")
		circle.shadow_offset = Vector2(0,3)
		circle.shadow_size = 3
		circle.shadow_color = Color("52230d99")
		circle.set_content_margin_all(1)
		return circle
	var box := StyleBoxTexture.new()
	box.texture = TILES
	box.region_rect = Rect2(kind*128,0,128,80)
	box.modulate_color = shade
	box.set_texture_margin_all(12)
	box.set_content_margin_all(2)
	box.content_margin_bottom = 4
	return box


static func headline(label: Label, large := false) -> void:
	label.add_theme_color_override("font_outline_color",Color("47210ded") if large else Color("113830d9"))
	label.add_theme_constant_override("outline_size",3 if large else 1)
	label.add_theme_color_override("font_shadow_color",Color("35150599"))
	label.add_theme_constant_override("shadow_offset_x",0)
	label.add_theme_constant_override("shadow_offset_y",3 if large else 2)


static func skin(b: Button, kind: int) -> void:
	var strong := kind in [RED,JADE,WOOD]
	var ink := CREAM if strong else INK
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var tone := Color.WHITE
		if state=="hover": tone = Color(1.13,1.09,1.04)
		if state in ["pressed","hover_pressed"]: tone = Color("e6c39c")
		if state=="disabled": tone = Color("bbb4a6")
		var style := tile(kind,tone)
		if kind==CLEAR and state in ["hover","pressed","hover_pressed"]:
			style = UIStyle.card(Color("ce802932"),12,Color("ad6020"),1,0)
		b.add_theme_stylebox_override(state,style)
	for key in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		b.add_theme_color_override(key,ink)
	b.add_theme_color_override("font_disabled_color",Color("fff7df") if strong else INK)
	b.add_theme_constant_override("outline_size",1 if strong else 0)
	b.add_theme_color_override("font_outline_color",Color("073a35") if kind==JADE else Color("6b250e"))
	var focus := UIStyle.card(Color.TRANSPARENT,54 if kind==ROUND else 15,GOLD if strong else Color("9e4514"),2,0)
	focus.set_expand_margin_all(2)
	b.add_theme_stylebox_override("focus",focus)
	b.focus_mode = Control.FOCUS_ALL


static func frame(parent: Control, area: Rect2, kind: int) -> Panel:
	var panel := Panel.new()
	parent.add_child(panel)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.position = area.position
	panel.size = area.size
	panel.add_theme_stylebox_override("panel",tile(kind))
	return panel


static func icon_button(b: Button, id: int, caption: String) -> void:
	skin(b,ROUND)
	b.tooltip_text = caption
	b.accessibility_name = caption
	b.icon = mark(id)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width",int(b.size.x*(0.78 if id==BOOK else 0.53)))


static func cover(layer: Control, chapter: String, round_pic := false, active := false) -> void:
	var idx: int = Book.MAPS[chapter].cover
	layer.draw.connect(_paint.bind(layer,idx,round_pic,active))


static func _paint(c: Control, idx: int, round_pic: bool, active: bool) -> void:
	var unit := PHOTOS.get_size()/Vector2(4,3)
	var src := Rect2(Vector2(idx%4,floori(idx/4.0))*unit,unit).grow(-2)
	var p := c.size/2
	if round_pic:
		var r := p.x-7
		c.draw_circle(p+Vector2(0,4),r+8,Color("52280894"),true,-1,true)
		c.draw_circle(p,r+7,Color("ffe492"),true,-1,true)
		c.draw_circle(p,r+5,Color("cf3b13") if active else INK,true,-1,true)
		c.draw_circle(p,r+2,CREAM,true,-1,true)
		var vertices := PackedVector2Array()
		var uv := PackedVector2Array()
		for j in 72:
			var v := Vector2.from_angle(TAU*j/72.0)
			vertices.append(p+v*r)
			uv.append((src.get_center()+v*src.size*0.49)/PHOTOS.get_size())
		c.draw_polygon(vertices,PackedColorArray([Color.WHITE]),uv,PHOTOS)
	else:
		src.position.y += src.size.y*0.15
		src.size.y *= 0.60
		c.draw_texture_rect_region(PHOTOS,Rect2(Vector2.ZERO,c.size),src)
		var dark := Color("0d211bea")
		var clear := Color("0d211b00")
		c.draw_polygon(PackedVector2Array([Vector2(0,p.y*0.57),Vector2(c.size.x,p.y*0.57),c.size,Vector2(0,c.size.y)]),PackedColorArray([clear,clear,dark,dark]))
		c.draw_rect(Rect2(Vector2.ZERO,c.size),GOLD,false,2)


static func stars(profile, levels: Array) -> int:
	var count := 0
	for n in levels:
		count += int(profile.records.get(Book.STAGES[n].id,{}).get("stars",0))
	return count
