extends Control
## 收藏只用一张高清转身图，试动作时才读对应的厨房帧图。
const Art := preload("res://ui/journey_style.gd")
const Ledger := preload("res://ui/ledger_style.gd")
const LOOKS := preload("res://assets/textures/clay/portraits.png")
const ACTIONS := ["试走", "端盘", "欢呼", "站立"]
const PORTRAIT := Vector2(240,300)
const FRAME := Vector2(112,140)
var album = RunMode.album
var chosen := 0
var direction := 0
var action := 0
var enlarged := false
var cards: Array[Button] = []
var stage := Button.new()
var left: Button
var right: Button
var zoom: Button
var act: Button
var equip: Button
var nameplate := Label.new()
var detail := Label.new()
var _sheet: Texture2D
var _elapsed := 0.0
var _frame := 10
var _turn_offset := 0


func _ready() -> void:
	name = "ChefGallery"
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	stage.name = "Model"
	stage.accessibility_name = "放大或缩小主厨"
	Art.skin(stage,Art.JADE)
	stage.draw.connect(_draw_model)
	stage.pressed.connect(_zoom)
	add_child(stage)
	left = _button("‹",_turn.bind(-1))
	right = _button("›",_turn.bind(1))
	left.accessibility_name = "向左转身"
	right.accessibility_name = "向右转身"
	zoom = _button("放大",_zoom)
	act = _button(ACTIONS[0],_next_action)
	equip = _button("穿戴",_equip)
	for label in [nameplate,detail]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_child(label)
	nameplate.add_theme_color_override("font_color",Art.TEAL)
	detail.add_theme_color_override("font_color",UIStyle.DIM)
	for i in album.CHEFS.size():
		var card := Button.new()
		card.name = "Look%d" % i
		card.pressed.connect(_choose.bind(i))
		card.draw.connect(_draw_card.bind(card,i))
		add_child(card)
		cards.append(card)
	resized.connect(_layout)
	visibility_changed.connect(_motion)
	show_equipped()


func _button(title: String, callback: Callable) -> Button:
	var key := Button.new()
	add_child(key)
	key.text = title
	key.pressed.connect(callback)
	Ledger.button(key)
	key.add_theme_font_size_override("font_size",24 if title in ["‹","›"] else 14)
	return key


func show_equipped() -> void:
	enlarged = false
	direction = 0
	_choose(album.equipped_chef())


func _choose(id: int) -> void:
	chosen = id
	_set_action(0)
	var current: int = album.equipped_chef()
	var points: int = album.count()
	nameplate.text = album.CHEFS[id]
	detail.text = album.SPECIALS[id]
	detail.tooltip_text = "单机闯关、营业和离线百味生效，联机及冲榜统一数值"
	stage.tooltip_text = album.SIGN_NAMES[id]+" · "+detail.text
	for i in cards.size():
		var card := cards[i]
		var state := "已穿戴" if i==current else ("需 %d 项成就" % (i*3) if points<i*3 else "可穿戴")
		card.accessibility_name = "%s，%s" % [album.CHEFS[i],state]
		Ledger.button(card,i==chosen,Ledger.Kind.DISH)
		card.queue_redraw()
	equip.disabled = current==id or points<id*3
	equip.text = "已穿戴" if current==id else ("还差 %d 项成就" % (id*3-points) if points<id*3 else "穿戴")
	Art.skin(equip,Art.JADE if equip.disabled else Art.RED)
	_layout()


func _turn(step: int) -> void:
	direction = posmod(direction+step,8)
	stage.queue_redraw()


func _zoom() -> void:
	enlarged = not enlarged
	_layout()


func _equip() -> void:
	album.equip("chef",chosen)
	_choose(chosen)
	Sfx.play(&"ui",-10)


func _next_action() -> void:
	_set_action((action+1)%4)


func _set_action(index: int) -> void:
	action = index
	_elapsed = 0
	_turn_offset = 0
	_frame = [10,2,10,13][index]
	_sheet = null if index==0 else album.chef_sheet(chosen,index==2)
	act.text = album.SIGN_NAMES[chosen] if action==2 else ACTIONS[action]
	_motion()
	stage.queue_redraw()


func _motion() -> void:
	set_process(is_visible_in_tree() and action!=0 and not Settings.low_motion)


func _process(delta: float) -> void:
	_elapsed += delta
	var f := int(_elapsed*11)%10
	var offset := 0
	if action==3:
		var step: Array = album.gesture(chosen,_elapsed,true)
		f = step[0]
		offset = step[1]
	if f!=_frame or offset!=_turn_offset:
		_turn_offset = offset
		_frame = f
		stage.queue_redraw()


func _place(c: Control,x: float,y: float,w: float,h: float) -> void:
	c.position = Vector2(roundf(x),roundf(y))
	c.size = Vector2(floorf(w),floorf(h))


func _layout() -> void:
	if size.x<1 or size.y<1:
		return
	var w := size.x
	var h := size.y
	var tall := w<455 and h>355
	var stage_w := w if tall or enlarged else clampf(w*0.34,160,310)
	var stage_h := floorf(h*0.44) if tall and not enlarged else h-51
	_place(stage,0,0,stage_w,stage_h)
	var x := 0.0 if tall else stage_w+10
	var y := stage_h+5 if tall else 0.0
	var room := w-x
	var title_h := 47 if h>240 else 26
	nameplate.visible = not enlarged
	detail.visible = not enlarged and title_h>26
	nameplate.text = album.CHEFS[chosen] if title_h>26 else album.CHEFS[chosen]+" · "+album.SPECIALS[chosen]
	nameplate.add_theme_font_size_override("font_size",18 if title_h>26 else 13)
	detail.add_theme_font_size_override("font_size",13)
	_place(nameplate,x,y,room,24)
	_place(detail,x,y+24,room,21)
	var cw := (room-12)/3
	var ch := (h-y-title_h-58)/2
	for i in cards.size():
		cards[i].visible = not enlarged
		if not enlarged:
			_place(cards[i],x+(i%3)*(cw+6),y+title_h+floori(i/3.0)*(ch+6),cw,ch)
	zoom.text = "缩小" if enlarged else "放大"
	var button_w := minf(60,maxf(44,(w-186)/3))
	var row := h-45
	var center := minf(102,maxf(48,w-2*button_w-195))
	_place(left,0,row,button_w,44)
	_place(zoom,button_w+5,row,center,44)
	_place(right,button_w+center+10,row,button_w,44)
	var edge := right.position.x+right.size.x+6
	var space := w-edge
	var action_w := minf(110,maxf(58,space*0.38))
	act.add_theme_font_size_override("font_size",12 if action_w<80 else 14)
	_place(act,edge,row,action_w,44)
	_place(equip,edge+action_w+6,row,space-action_w-6,44)
	equip.add_theme_font_size_override("font_size",12 if equip.size.x<114 else 14)
	if album.count()<chosen*3:
		equip.text = ("差%d项" if equip.size.x<98 else "还差 %d 项成就") % (chosen*3-album.count())
	stage.queue_redraw()


func _draw_card(card: Button, index: int) -> void:
	var rect := card.size
	var height := minf(rect.y-19,rect.x*1.1)
	var origin := Vector2(rect.x*0.5,height*0.5+1)
	_draw_look(card,index,0,origin,height)
	var font := card.get_theme_font("font")
	var fs := clampi(int(rect.x/6.4),11,15)
	var ink := Art.TEAL if index==chosen else Art.INK
	card.draw_string(font,Vector2(0,rect.y-7),album.CHEFS[index],HORIZONTAL_ALIGNMENT_CENTER,rect.x,fs,ink)
	if album.equipped_chef()==index or album.count()<index*3:
		var worn := album.equipped_chef()==index
		var pos := Vector2(rect.x-14,14)
		card.draw_circle(pos,10,Art.TEAL if worn else Color("754127"),true,-1,true)
		card.draw_string(font,pos+Vector2(-10,4),"✓" if worn else str(index*3),HORIZONTAL_ALIGNMENT_CENTER,20,11,Art.CREAM)


func _draw_look(canvas: Control, index: int, turn: int, center: Vector2, height: float) -> void:
	var area := Vector2(0.8,1)*height
	# 正交机为投影留了右边空白，转台对齐脚点，不按整张图片居中。
	var dst := Rect2(center-area*Vector2(56.0/144,0.46),area)
	canvas.draw_texture_rect_region(LOOKS,dst,Rect2(Vector2(turn,index)*PORTRAIT,PORTRAIT))


func _draw_model() -> void:
	var bounds := stage.size
	if bounds.x<4 or bounds.y<4:
		return
	var height := minf(bounds.y-7,bounds.x*1.26)
	var pos := Vector2(bounds.x*0.5,bounds.y*0.5)
	if enlarged:
		# 在横屏短边固定时也能放大，裁出面部和上衣，避免跨入相邻动作帧。
		var full := minf(height*1.6, bounds.x*1.4)
		var cut := minf(1.0,height/full)
		var image: Texture2D = LOOKS if action==0 else _sheet
		var cell := PORTRAIT if action==0 else FRAME
		var index := Vector2(direction,chosen) if action==0 else Vector2(_frame,posmod(direction+_turn_offset,8))
		var dst := Rect2(pos-Vector2(full*56/180,height/2),Vector2(full*0.8,height))
		stage.draw_texture_rect_region(image,dst,Rect2((index+Vector2(0,(1-cut)*0.12))*cell,cell*Vector2(1,cut)))
		return
	var base := pos+Vector2(0,height*0.36)
	var radius := height*0.295
	stage.draw_set_transform(base,0,Vector2(1,0.29))
	for ring in [[1.04,Color("58301a")],[1.0,Art.GOLD],[0.96,Color("bc6a32")],[0.9,Art.CREAM]]:
		stage.draw_circle(Vector2.ZERO,radius*ring[0],ring[1],true,-1,true)
	stage.draw_set_transform(Vector2.ZERO)
	if action==0:
		_draw_look(stage,chosen,direction,pos,height)
	else:
		var dst := Vector2(0.8,1)*height
		stage.draw_texture_rect_region(_sheet,Rect2(pos-dst*Vector2(56.0/144,0.46),dst),
			Rect2(Vector2(_frame,posmod(direction+_turn_offset,8))*FRAME,FRAME))
