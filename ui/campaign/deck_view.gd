extends Control
## 玩家、客人、地板、工位共用 FloorPlan 的真实位置；动画只在收完一波订单后执行。
const Plan := preload("res://core/campaign/floor_plan.gd")
const Book := preload("res://core/campaign/chapters.gd")
const Cook := preload("res://core/campaign/kitchen.gd")
const Runner := preload("res://core/campaign/runner.gd")
const Arrange := preload("res://core/campaign/arrange.gd")
const Fit := preload("res://ui/campaign/joinery.gd")
var fixture_light := Color.WHITE
var rail_posts := {}
const Scenic := preload("res://ui/campaign/route_art.gd")
const Tea := preload("res://ui/campaign/tea_stage.gd")
var tea: Tea
const Summit := preload("res://ui/campaign/summit_art.gd")
const Workshop := preload("res://ui/campaign/workshop_art.gd")
const Guests := preload("res://actors/outfit.gd")
const Palms := preload("res://assets/textures/clay/palms.gd")
var walking_sheet: Texture2D
var tray_sheet: Texture2D
const FLOOR := preload("res://assets/textures/clay/floor_ch2.png")
const WOOD := preload("res://assets/textures/clay/block_ch1.png")
const ART := {
	"fryer":preload("res://assets/textures/st_fryer.png"),
	"wok":preload("res://assets/textures/st_wok.png"),
	"cooker":preload("res://assets/textures/st_ricecooker.png"),
	"assembly":preload("res://assets/textures/st_assemble.png"),
	"flour":preload("res://assets/textures/st_flour.png"),
	"grill":preload("res://assets/textures/st_grill.png"),
	"toaster":preload("res://assets/textures/st_toaster.png"),
	"chicken_steak_raw":preload("res://assets/textures/st_box_steak.png"),
	"bun_raw":preload("res://assets/textures/st_box_bun.png"),
	"patty_raw":preload("res://assets/textures/st_box_patty.png"),
	"lettuce":preload("res://assets/textures/st_box_lettuce.png"),
	"rice_raw":preload("res://assets/textures/st_box_rice.png"),
	"board":preload("res://assets/textures/st_board.png"),
	"drink":preload("res://assets/textures/st_drink.png"),
	"ice":preload("res://assets/textures/st_icecream.png"),
	"sink":preload("res://assets/textures/st_sink.png"),
	"rack":preload("res://assets/textures/st_rack.png"),
	"tray":preload("res://assets/textures/st_tray.png"),
	"bin":preload("res://assets/textures/st_trash.png"),
	"potato":preload("res://assets/textures/st_box_potato.png"),
	"chicken_raw":preload("res://assets/textures/st_box_chicken.png"),
	"egg":preload("res://assets/textures/st_box_egg.png"),
	"tomato":preload("res://assets/textures/st_box_tomato.png"),
	"cola_cup":preload("res://assets/textures/st_box_cup.png"),
	"onion_raw":preload("res://assets/textures/st_onion.png"),
	"send":preload("res://assets/textures/st_tray.png"),
}
const INK := Color("4b2518")
const CREAM := Color("fff2ce")
const TEAL := Color("15534e")
const RED := Color("bb3922")
const GOLD := Color("ffcd68")
const BRASS := Color("b06d32")
const SHADOW := Color("36180552")
const CELL := Plan.CELL
var board: Plan
var editor: Arrange
var runner: Runner
var game: Cook
var miniature := false
var phase := 0.0
var clock := 0.0
var highlight := ""
var selected_path := []
var sites := []
var path_food := ""
var ticket_boxes := []
var _styles := {}
var terrain_layer
var terrain_cache: SubViewport
var terrain_sprite: TextureRect
var terrain_only := false
var surface_kind := ""


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(1600,860)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func setup(p: Plan, arrangement=null, player=null) -> void:
	board = p
	# 地板占绘制命令的大头，静止时保留已有画布，仅变形时重绘。
	if not terrain_layer:
		terrain_cache = SubViewport.new()
		terrain_cache.size = Vector2i(size)
		terrain_cache.transparent_bg = true
		terrain_cache.disable_3d = true
		terrain_cache.handle_input_locally = false
		add_child(terrain_cache)
		terrain_layer = get_script().new()
		terrain_layer.terrain_only = true
		terrain_cache.add_child(terrain_layer)
		terrain_sprite = TextureRect.new()
		terrain_sprite.mouse_filter = MOUSE_FILTER_IGNORE
		terrain_sprite.texture = terrain_cache.get_texture()
		terrain_sprite.show_behind_parent = true
		add_child(terrain_sprite)
	var use_tea := Tea.supports(p)
	if use_tea and (not tea or tea.theme!=p.spec.map):
		tea = Tea.new(p.spec.map)
	elif not use_tea:
		tea = null
	var cache_key: String = (p.spec.map+"/" if use_tea else "")+p.kind
	if surface_kind!=cache_key or p.spec.has("edits"):
		surface_kind = cache_key
		terrain_layer.tea = tea
		terrain_layer.board = p
		terrain_layer.queue_redraw()
		terrain_cache.render_target_update_mode = SubViewport.UPDATE_ONCE
	terrain_sprite.visible = true
	editor = arrangement
	sites = editor.landing_sites() if editor else []
	runner = player
	if runner:
		var look := RunMode.album.equipped_chef()
		walking_sheet = RunMode.album.chef_sheet(look)
		tray_sheet = RunMode.album.chef_sheet(look,true)
	game = runner.game if runner else null
	if game and not game.orders.dish_served.is_connected(_served):
		game.orders.dish_served.connect(_served)
	selected_path.clear()
	path_food = ""
	queue_redraw()


func bounds() -> Rect2:
	match board.spec.map:
		"yard": return Rect2(177,83,1246,680)
		"street": return Rect2(113,83,1374,685)
		_: return Rect2(15,48,1570,756)


func _box(r: Rect2, fill: Color, radius := 7, edge := Color.TRANSPARENT, w := 0) -> void:
	var id := hash([fill,radius,edge,w])
	if not _styles.has(id):
		var style := StyleBoxFlat.new()
		style.bg_color = fill
		style.set_corner_radius_all(radius)
		style.set_border_width_all(w)
		style.border_color = edge
		style.anti_aliasing = true
		_styles[id] = style
	draw_style_box(_styles[id],r)


func _label(p: Vector2, text: String, fs: int, tint: Color, outline := false) -> void:
	var f := get_theme_default_font()
	var sz := f.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs)
	var start := p+Vector2(-sz.x*0.5,(f.get_ascent(fs)-f.get_descent(fs))*0.5)
	if outline:
		draw_string_outline(f,start,text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,3 if fs>=18 else 2,Color("412014ed"))
	draw_string(f,start,text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,tint)


func _oval(p: Vector2, rx: float, ry: float, color: Color) -> void:
	draw_set_transform(p,0,Vector2(1,ry/rx))
	draw_circle(Vector2.ZERO,rx,color,true,-1,true)
	draw_set_transform(Vector2.ZERO)


func _icon(id: String, p: Vector2, size_px: float) -> void:
	if id.is_empty():
		return
	var item := StationLibrary.find_item(id)
	if item and item.icon:
		draw_texture_rect(item.icon,Rect2(p-Vector2.ONE*size_px/2,Vector2.ONE*size_px),false)


func _lamp(p: Vector2) -> void:
	var sway := 0.0 if Settings.low_motion else sin(clock*2.0+p.x)*1.7
	if tea:
		tea._light(self,p,68,69,Color("ff9d41",.27+.48*tea._dusk(self)))
	Fit.piece(self,Fit.LANTERN,p+Vector2(sway,8),68,sway*.038)


func _motion(plan: Plan, part: String) -> Vector2:
	if not game or not game.next_plan or phase==0.0:
		return Vector2.ZERO
	var next: Plan = game.next_plan
	if not next.part_origin.has(part):
		return Vector2.ZERO
	var delta := Vector2(next.part_origin[part]-plan.part_origin[part])*CELL
	if part in ["jade","amber"]:
		# 青篷先退到外航道，两条船不会穿过彼此。
		return Vector2(delta.x*smoothstep(0.18,0.82,phase),sin(PI*phase)*(252.0 if part=="jade" else 7.0))
	if part in ["left","right"]:
		# 先离开主船再换泊位，靠岸后才抬升。
		return Vector2(delta.x*smoothstep(0,0.65,phase),delta.y*smoothstep(0.16,1,phase))
	return delta*phase


func _island_pos(s: int) -> Vector2:
	var p := Plan.point(board.slots[s])
	if phase<=0:
		return p
	if board.spec.map=="sky":
		return Summit.joint(board,game.next_plan,s,phase)
	if board.spec.map=="clockwork" and s<6:
		return Workshop.rotor(board,s,phase)
	if board.spec.map!="river":
		return p.lerp(Plan.point(game.next_plan.slots[s]),phase)
	if s<4:
		var c := Plan.point(board.base)
		var b := Plan.point(game.next_plan.base)
		if board.kind=="dock":
			var local := Vector2(board.slots[s]-board.base).rotated(phase*PI/2)
			return c.lerp(b,phase)+local*CELL
		if s==3:
			var pivot := c.lerp(b,phase)+Vector2.DOWN*CELL.y
			return pivot+Vector2.DOWN.rotated(-phase*PI/2)*CELL
	return p+_motion(board,board.floor[board.slots[s]])


func _deck() -> void:
	rail_posts.clear()
	if tea and tea.theme=="sky":
		tea.terrain(self,board,game.next_plan if phase>0 else null,phase)
		return
	var shape: Plan = board
	var lift := 55.0 if board.kind=="loft" else 0.0
	if phase>0 and game.next_plan.kind=="loft":
		lift = 55*smoothstep(0.55,1,phase)
	# 岛下投影、船舷、甲板分层。边缘只绘制相邻格之间的外轮廓。
	for q in shape.floor:
		var part: String = shape.floor[q]
		if part in ["pad","jade","amber","gate","overpass"]:
			continue
		var p := Plan.point(q)+_motion(shape,part)
		var h := lift if part in ["left","right"] else 0.0
		var rect := Rect2(p-CELL/2,CELL)
		if not shape.floor.has(q+Vector2i.DOWN) or phase>0 and shape.floor.get(q+Vector2i.DOWN)!=part:
			draw_rect(Rect2(rect.position+Vector2(-4,21+h),CELL+Vector2(8,11)),Color("10333161"))
			if h>1.0:
				for dx in [-25,25]:
					Fit.piece(self,Fit.PISTON,p+Vector2(dx,35+h*.5),110,0,Color.WHITE,Vector2(.8,(23+h)/72.0))
			if tea and tea.parts:
				var metal := tea.theme in ["train","factory","river","lotus","market"]
				var support := Rect2(567,159,146,66) if metal else Rect2(817,159,158,66)
				draw_rect(Rect2(p+Vector2(-CELL.x*.5,26),Vector2(CELL.x+1,27)),tea.trim*Tea.floor_light(self))
				draw_texture_rect_region(tea.parts,Rect2(p+Vector2(-CELL.x*.5,19),Vector2(CELL.x+1,39)),support,Tea.floor_light(self))
				continue
			draw_rect(Rect2(rect.position+Vector2(0,23),CELL+Vector2(1,1)),Color("552f26"))
			draw_rect(Rect2(rect.position+Vector2(0,16),CELL+Vector2(1,1)),Color("a6502f"))
			draw_rect(Rect2(rect.position+Vector2(0,10),CELL+Vector2(1,1)),TEAL)
			draw_rect(Rect2(rect.position+Vector2(0,5),CELL+Vector2(1,1)),BRASS)
			draw_rect(Rect2(p+Vector2(-3,30),Vector2(6,21)),GOLD)
	if phase>0 and game.next_plan.kind=="loft":
		for q in game.next_plan.floor:
			var part: String = game.next_plan.floor[q]
			if part.ends_with("Pier") or part.ends_with("Steps"):
				var p := Plan.point(q)+Vector2(0,52*(1-phase))
				_tile(q,p,part,game.next_plan,phase)
	for q in shape.floor:
		var part: String = shape.floor[q]
		if part in ["basket","pad","jade","amber","gate","overpass"]:
			continue
		if phase>0 and part in ["rope","iceway","cloudbridge"] and game.next_plan.floor.get(q)!=part:
			_tile(q,Plan.point(q)+Vector2(0,26*phase),part,shape,1.0-phase)
			if game.next_plan.floor.has(q):
				_tile(q,Plan.point(q),game.next_plan.floor[q],game.next_plan,phase)
			continue
		if phase>0 and part in ["main","hearth"] and game.next_plan.floor.get(q)=="iceway":
			_tile(q,Plan.point(q),part,shape,1.0)
			_tile(q,Plan.point(q),"iceway",game.next_plan,phase)
			continue
		if phase>0 and board.spec.map=="clockwork" and not game.next_plan.floor.has(q):
			_tile(q,Plan.point(q)+Vector2(0,32*phase),part,shape,1-phase)
			continue
		_tile(q,Plan.point(q)+_motion(shape,part),part,shape,1.0)
	var upcoming: Plan = game.next_plan if phase>0 else null
	match shape.spec.map:
		"carousel","factory": Workshop.tracks(self,shape)
		"clockwork":
			if upcoming:
				for q in upcoming.floor:
					if not board.floor.has(q):
						_tile(q,Plan.point(q)+Vector2(0,32*(1-phase)),"main",upcoming,phase)
		"lotus": Scenic.leaves(self,shape,upcoming,phase)
		"market":
			for name in ["jade","amber"]:
				var p := Plan.point(shape.part_origin[name])+_motion(shape,name)
				Scenic.sampan(self,p,name=="jade")
		"train": Scenic.railway(self,shape,upcoming,phase)
		"bamboo": Summit.pipes(self,shape)
		"snow","sky":
			if upcoming:
				for q in upcoming.floor:
					if not board.floor.has(q) and upcoming.floor[q] in ["iceway","cloudbridge"]:
						_tile(q,Plan.point(q)+Vector2(0,26*(1-phase)),upcoming.floor[q],upcoming,phase)


func _tile(q: Vector2i, p: Vector2, part: String, shape: Plan, alpha: float) -> void:
	if part.ends_with("Steps"): part = "stairs"
	if part in ["iceway","rope","stairs","cloudbridge","timber"] and Summit.tile(self,p,part,q,alpha):
		return
	var corner := p-CELL/2
	var fill := Color("e5ae76") if shape.spec.map!="street" else Color("cc946b")
	if shape.spec.map=="lotus":
		fill = Color("e7cc92") if part=="main" else Color("a37252") if part=="walkway" else Color("d9b681")
	elif shape.spec.map=="market":
		fill = Color("ce955e")
	elif shape.spec.map=="train":
		fill = Color("8ca1ae") if part=="platform" else Color("deae73") if absi(q.x)<4 else Color("bb8763")
	elif shape.spec.map=="carousel":
		fill = Color("db9458") if absi(q.x)>=6 or q.y in [-3,4] else Color("f3c783")
	elif shape.spec.map=="clockwork":
		fill = Color("d3a26a") if absi(q.x)>2 else Color("e7bf87")
	elif shape.spec.map=="factory":
		fill = Color("9dc7b6") if q.y in [0,1] else Color("dac6a6") if posmod(q.x+q.y,2)==0 else Color("c2bda2")
	elif shape.spec.map=="snow":
		fill = Color("e5b383") if part=="hearth" else Color("d99c66")
	elif shape.spec.map=="bamboo":
		fill = Color("c8ce88") if part=="upper" else Color("c59b5a") if part=="lower" else Color("e4c588")
	elif shape.spec.map=="sky":
		fill = Color("efc895") if part=="lift" else Color("e8b5a1") if posmod(q.y,2) else Color("f5d5a8")
	elif part.ends_with("Pier"):
		fill = Color("ecaa57")
	elif part in ["left","right"]:
		fill = Color("d99758")
	var region := Rect2(Vector2(posmod(q.x,7)*68,posmod(q.y,8)*60),Vector2(68,60))
	var timber: bool = tea and tea.parts
	if timber:
		var plank := posmod(q.y*3+q.x,4)
		var grain := Rect2(5+plank*256,272,246,96)
		var tint := fill.lightened(.51)*Tea.floor_light(self)
		draw_texture_rect_region(tea.parts,Rect2(corner,CELL+Vector2(.8,.8)),grain,Color(tint,alpha))
	else:
		draw_texture_rect_region(FLOOR,Rect2(corner,CELL+Vector2(.8,.8)),region,Color(fill,alpha))
	var step := 0 if timber else 2
	for i in step:
		var y := corner.y+(CELL.y/step)*i
		draw_line(Vector2(corner.x,y),Vector2(corner.x+CELL.x,y),Color("72361b7d"),1.6)
		draw_line(Vector2(corner.x,y+2),Vector2(corner.x+CELL.x,y+2),Color("fff5b762"),1.5)
	if not timber and posmod(q.x*5+q.y,3)==0:
		draw_line(corner+Vector2(0,1),corner+Vector2(0,29),Color("79432063"),1.1)
		draw_line(corner+Vector2(28,30),corner+Vector2(28,58),Color("79432063"),1.1)
	for d in Plan.STEP:
		var near: String = shape.floor.get(q+d,"")
		if near and near not in ["basket","jade","amber"] and (phase==0 or near==part or near=="apron" or part=="apron" or shape.spec.map!="river"):
			continue
		# 侧轨只在不可通行的边界出现。过道、开门位和下一幕的桥头必须留空。
		if phase>0 and game.next_plan.floor.has(q+d) and shape.spec.map!="river": continue
		Fit.railing(self,p,Vector2(d),Fit.rail_style(shape.spec.map),alpha)


func _bank(p: Vector2, kind: String, key: String, s: int) -> void:
	var appliance := s>=0
	var chosen := key==highlight
	if game and game.carried and appliance and not kind:
		chosen = true
	var pod := -1
	if editor and appliance:
		pod = board.pod_of(s)
		if editor.move_pod:
			chosen = pod>=0 and editor.pod_index()==pod
		else:
			chosen = editor.selected==s
	var edge := GOLD if chosen else Color("774322")
	var hot := kind in ["fryer","wok","grill","toaster"]
	var main := Rect2(p+Vector2(-32,-39),Vector2(64,54))
	if tea:
		tea.counter(self,p,kind,key,chosen,hot)
	else:
		_oval(p+Vector2(1,19),42,15,SHADOW)
		if chosen:
			_box(main.grow(7),Color("ffdc5960"),13,Color("fffa9a"),4)
		_box(Rect2(p+Vector2(-30,-15),Vector2(60,42)),INK,8)
		_box(Rect2(p+Vector2(-29,-14),Vector2(58,37)),Color("b9512b") if hot else TEAL if appliance else BRASS,5)
		draw_rect(Rect2(p+Vector2(-9,17),Vector2(18,3)),GOLD)
		_box(main,Color("ffdc98") if appliance else Color("e5ab61"),9,edge,3)
		draw_texture_rect_region(WOOD,main.grow(-3),Rect2(0,0,128,107),Color(1,1,1,0.43))
		if not appliance or (editor and pod>=0):
			for dx in [-23,23]:
				draw_circle(p+Vector2(dx,-30),3.7,INK)
				draw_circle(p+Vector2(dx,-30.5),2.6,GOLD)
	if ART.has(kind):
		var extent := 72.0 if kind in ["ice","drink","wok"] else 65.0
		var center := p+Vector2(0,-26 if kind not in ["tray","send"] else -15)
		if tea:
			center.y -= 7
		else:
			_oval(center+Vector2(0,16),27,10,SHADOW)
		draw_texture_rect(ART[kind],Rect2(center-Vector2.ONE*extent/2,Vector2.ONE*extent),false)
	elif kind:
		_icon(kind,p-Vector2(0,32 if tea else 25),57)
	elif editor or (game and game.carried):
		var middle := p-Vector2(0,12)
		draw_line(middle-Vector2(11,0),middle+Vector2(11,0),BRASS,4)
		draw_line(middle-Vector2(0,11),middle+Vector2(0,11),BRASS,4)
	if kind=="send":
		_label(p+Vector2(0,-19),"→" if key=="sendL" else "←",28,CREAM,true)
	if game:
		_status(p-Vector2(0,7) if tea else p,kind,key)
	if not miniature and kind and (editor or chosen or not appliance):
		var caption := Book.name_of(kind)
		if kind=="rack" and game:
			caption += " %d"%game.clean
		if kind=="send":
			caption = "转送"
		var w := maxf(50,caption.length()*17+10)
		_box(Rect2(p.x-w/2,p.y+6,w,24),TEAL if not chosen else Color("af3f21"),6,Color("ffcd88"),1)
		_label(p+Vector2(0,18),caption,16,CREAM)


func _meter(p: Vector2, amount: float, color: Color) -> void:
	_box(Rect2(p-Vector2(31,6),Vector2(62,12)),INK,5,CREAM,1)
	if amount>0:
		_box(Rect2(p-Vector2(28,3),Vector2(56*clampf(amount,0,1),6)),color,3)


func _status(p: Vector2, kind: String, key: String) -> void:
	var s: Dictionary = game.stoves.get(key,{})
	if s.is_empty():
		return
	if kind=="rack":
		_label(p+Vector2(19,-38),str(game.clean),23,CREAM,true)
	if s.parts:
		for i in s.parts.size():
			_icon(s.parts[i],p+Vector2((i-(s.parts.size()-1)*0.5)*28,-23),32)
		var options := game.partners(kind,s.parts)
		for j in options.size():
			var center := p+Vector2(8+(j-(options.size()-1)*0.5)*27,-61)
			draw_circle(center,14,CREAM)
			_icon(options[j],center,27)
		_label(p+Vector2(-7-options.size()*12,-60),"+",21,CREAM,true)
	if s.time>0:
		_meter(p-Vector2(0,64),1-s.time/s.full,Color("88e5cc"))
		if kind=="send" and s.to:
			var end := Plan.point(board.fixed[s.to])
			_icon(s.item,p.lerp(end,1-s.time/s.full)-Vector2(0,30),40)
		elif kind in ["wok","fryer","drink","ice","board","cooker","assembly","flour","grill","toaster"]:
			if not Settings.low_motion:
				for i in 4:
					var v := fposmod(clock*1.8+i*0.25,1)
					draw_circle(p+Vector2(sin(5*v+i*8)*12,-31-27*v),4+v*5,Color(1,0.96,0.8,(1-v)*0.51))
			_icon(s.item,p-Vector2(0,30),29)
	elif s.extra:
		var items := [{"item":s.item}]
		items.append_array(s.extra)
		_platter_icons(items,p-Vector2(0,25))
	elif s.item:
		var pos := p-Vector2(0,24)
		if kind not in ["tray","","send"]:
			pos.y -= 35
			draw_circle(pos,23,Color("85361f") if s.item=="burnt" else TEAL)
			draw_circle(pos,21,CREAM)
		_icon(s.item,pos,40)
		if s.burn>0:
			_meter(pos-Vector2(0,29),s.burn/s.limit,Color("ff5d30") if s.burn<2 else Color("82cf64"))
		if s.sent:
			_label(p+Vector2(20,-42),"✓",20,GOLD,true)


func _display_cell(key: String) -> Vector2:
	var p := Plan.point(board.cell_of(key))
	if phase<=0:
		return p
	if board.spec.map=="market":
		return p+_motion(board,board.floor[board.cell_of(key)])
	if key in board.ports and not game.next_plan.fixed.has(key):
		return p.lerp(Plan.point(game.next_plan.fixed[game.next_plan.ports[board.ports.find(key)]]),phase)
	if game.next_plan.fixed.has(key):
		return p.lerp(Plan.point(game.next_plan.fixed[key]),phase)
	return p+_motion(board,board.floor[board.cell_of(key)])


func _cables() -> void:
	if board.kind!="split":
		return
	for id in Book.ingredients(board.index):
		var p := _display_cell(id)
		var sign_x := signf(p.x-800.0)
		var q := p+Vector2(sign_x*139,-3)
		Fit.strip(self,Fit.CABLE,p,q,86,70)
		Fit.piece(self,Fit.WHEEL,q,51)
		var remaining: float = game.refill.get(id,0.0) if game else 0.0
		var f := 1.0-remaining/Cook.REFILL
		var u := sin(PI*f) if remaining>0 else 0.14+0.035*sin((0.0 if Settings.low_motion else clock)*1.4)
		var bag := p.lerp(q,u)
		Fit.piece(self,Fit.BASKET,bag,60)
		if f>=0.5:
			_icon(id,bag+Vector2(0,-15),35)


func _stall(p: Vector2, port: String) -> void:
	var open := not game or phase>0.0 or game.orders.doors(board.ports).has(port)
	if tea:
		tea.stall(self,p,port,Book.name_of(port) if open else "待开",open)
	else:
		var shade := RED if open else Color("78574b")
		_oval(p+Vector2(0,19),61,16,SHADOW)
		_box(Rect2(p+Vector2(-45,-20),Vector2(90,47)),Color("ab5832"),8,INK,3)
		_box(Rect2(p+Vector2(-49,-29),Vector2(98,41)),Color("f8cf88"),7,INK,2)
		_oval(p+Vector2(0,-8),22,8,CREAM)
		for dx in [-40,40]:
			draw_line(p+Vector2(dx,-7),p+Vector2(dx,-52),INK,7)
			if open:
				_lamp(p+Vector2(dx*1.26,-25))
		for j in 7:
			_box(Rect2(p+Vector2(-52+15*j,-63),Vector2(16,30)),shade if j%2==0 else Color("fff2c9"),6,Color("9a4826"),1)
		_box(Rect2(p+Vector2(-35,-55),Vector2(70,29)),shade,6,GOLD,2)
		_label(p+Vector2(0,-41),Book.name_of(port) if open else "待开",18,CREAM)
	if game and game.dirty.get(port,0)>0:
		_icon("dirty_plate",p+Vector2(-13,-9),36)
		_label(p+Vector2(14,-6),str(game.dirty[port]),19,CREAM,true)


func _served(ticket: int, port: String, food: String) -> void:
	if Settings.low_motion or not is_inside_tree():
		return
	if tea: tea.deliveries[port] = clock
	var target := Plan.point(board.cell_of(port))-Vector2(0,40)
	for entry in ticket_boxes:
		if entry.number==ticket:
			target = entry.box.get_center()
			break
	var pic := TextureRect.new()
	pic.texture = StationLibrary.find_item(food).icon
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.size = Vector2(54,54)
	pic.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(pic)
	var start := runner.pos-Vector2(0,47)
	var flight := pic.create_tween()
	flight.tween_method(func(t: float):
		pic.position = start.lerp(target,t)-pic.size/2-Vector2(0,65*sin(PI*t))
		pic.modulate.a = minf(1,(1-t)*4),0.0,1.0,0.29)
	flight.tween_callback(pic.queue_free)


func _platter_icons(items: Array, center: Vector2) -> void:
	for i in items.size():
		var offset := Vector2((i-0.5)*28,0)
		if items.size()==3:
			offset = [Vector2(0,-13),Vector2(-15,6),Vector2(15,6)][i]
		_icon(items[i].item,center+offset,29)


func _held_item(held: Vector2) -> void:
	if game.platter:
		draw_texture_rect(ART.tray,Rect2(held-Vector2(32,23),Vector2(64,60)),false)
		_platter_icons(game.platter,held)
	elif game.hand:
		_icon(game.hand,held,32)


func _actor() -> void:
	var p := runner.motion_start if game.state=="moving" and Settings.low_motion else runner.pos
	var holding := not game.hand.is_empty() or not game.platter.is_empty()
	var turn := posmod(roundi(atan2(runner.face.x,runner.face.y)*4.0/PI),8)
	var pose := int(runner.stride*10) if runner.walking else 10
	if runner.reach>0:
		pose = 12
	elif not runner.walking and fposmod(clock,3.7)>3.56:
		pose = 11
	const SCALE := 0.66
	if not Settings.low_motion and not runner.walking and not holding and not game.carried and runner.reach<=0:
		var sign_step := RunMode.album.gesture(RunMode.album.equipped_chef(),clock)
		if sign_step[0]!=10:
			pose = sign_step[0]
			turn = posmod(turn+int(sign_step[1]),8)
	var plate: Array = Palms.PLATE[turn][pose]
	var held := p+Vector2(plate[0],plate[1])*SCALE-Vector2(0,7)
	var behind := turn in [3,4,5]
	_oval(p+Vector2(0,6),34,12,SHADOW)
	_oval(p+Vector2(0,4),25,9,GOLD)
	_oval(p+Vector2(0,4),21,7,Color("976138"))
	if behind and holding:
		_held_item(held)
	draw_texture_rect_region(tray_sheet if holding or game.carried else walking_sheet,Rect2(p-Vector2(56,148)*SCALE,Vector2(144,180)*SCALE),Rect2(pose*112,turn*140,112,140))
	if not behind and holding:
		_held_item(held)
	if game.carried and ART.has(game.carried):
		draw_texture_rect(ART[game.carried],Rect2(p-Vector2(31,134),Vector2(62,62)),false)
	if runner.flight:
		var u: float = runner.flight.elapsed/0.28
		_icon(runner.flight.food,runner.flight.from.lerp(runner.flight.to,u)-Vector2(0,35+sin(PI*u)*56),42)
	if runner.aim.length_squared()>0.1:
		var key := runner.landing(runner.aim)
		var to := Plan.point(board.cell_of(key)) if key else p+runner.aim.normalized()*250.0
		draw_dashed_line(p-Vector2(0,28),to,Color("a5ffb4") if key else Color("ff9776"),5.0,11)


func layout_tickets() -> void:
	ticket_boxes.clear()
	for port in board.ports:
		var guests := game.orders.live.filter(func(t): return t.port==port)
		if guests.is_empty():
			continue
		var origin := Plan.point(board.fixed[port])
		var x := origin.x
		var y := 126.0
		var max_width := 610.0
		if board.ports.size()==1:
			max_width = 1080.0 if board.spec.map=="yard" else 775.0
			if board.kind=="dock":
				y = 98.0
		elif board.kind=="lane":
			x = 519.0
			max_width = 595.0
		if port=="east" and board.kind=="lane":
			x = 1090.0
			max_width = 522.0
		elif port=="east" and board.kind=="split":
			x = 800.0
			y = 108.0
			max_width = 1090.0
		elif board.spec.map in ["lotus","market","train","carousel","clockwork","factory","snow","bamboo","sky"]:
			x = 354.0 if origin.x<800 else 1246.0
			y = 104.0
			max_width = 570.0
		elif port in ["left","right"]:
			# 票据和客人留在两楼之间，避开楼梯、下层回廊和触屏按键。
			x = 590.0 if port=="left" else 1010.0
			y = 96.0
			max_width = 396.0
		var single := board.ports.size()==1
		var gap := max_width/(10.0 if single else 5.0)
		var w := gap-8
		for i in guests.size():
			var t: Dictionary = guests[i]
			var seat: int = t.seat
			var col := floorf((seat+1)/2.0)*(-1 if seat%2==1 else 1)
			if single:
				col = (floorf(seat/2.0)+0.5)*(-1 if seat%2==0 else 1)
			var center := Vector2(x+col*gap,y)
			var foot := center+Vector2(0,117)
			var r := Rect2(center-Vector2(w/2,38),Vector2(w,76))
			ticket_boxes.append({"number":t.number,"ticket":t,"gap":gap,"box":r,"port":port,"guest":Rect2(foot-Vector2(34,75),Vector2(68,76))})


func _customers() -> void:
	layout_tickets()
	for entry in ticket_boxes:
		var port: String = entry.port
		var t: Dictionary = entry.ticket
		var r: Rect2 = entry.box
		var center := r.get_center()
		var foot := center+Vector2(0,117)
		var w := r.size.x
		var gap: float = entry.gap
		if board.spec.map=="river":
			_oval(foot+Vector2(0,6),gap*0.45,18,INK)
			_oval(foot,gap*0.46,15,BRASS)
			_oval(foot,gap*0.4,10,Color("874129"))
		var s := minf(0.81,gap/100.0)
		var img: Texture2D = Guests.PEOPLE[(t.number+board.index)%6]
		var frame := 7 if fposmod(clock+t.number,3.9)>3.78 else 6
		_oval(foot+Vector2(0,3),24,8,SHADOW)
		draw_texture_rect_region(img,Rect2(foot-Vector2(40,106)*s,Vector2(96,120)*s),Rect2(frame*96,0,96,120))
		var frac := clampf((t.until-game.orders.now)/t.wait,0,1)
		var urgent := frac<0.15
		var ready: bool = game.matches_platter(t) if game.platter else (t.need.has(game.hand) if game.hand else not game.ready_dish(t).is_empty())
		var active: bool = runner.ticket==t.number
		var edge := RED if urgent else Color("3a9360") if ready else Color("9c5025")
		_box(r,Color("ffe4cc") if urgent else Color("fff1ce"),14,GOLD if active else edge,4 if active or ready else 3)
		_box(r.grow(-4),Color.TRANSPARENT,10,Color("e6b267"),1)
		var d := minf((w-4)/t.need.size(),44)
		for a in t.need.size():
			var p := center+Vector2((a-(t.need.size()-1)*0.5)*d,1)
			_icon(t.need[a],p,d)
			var stock: int = 0 if game.platter else game.reserve.get(t.need[a],0)
			if stock:
				var marker := p+Vector2(d*0.31,12)
				draw_circle(marker,10,CREAM,true,-1,true)
				draw_circle(marker,9,Color("187856") if ready else BRASS,true,-1,true)
				_label(marker,str(stock),14,Color.WHITE)
		var head := "%s  %d秒"%[Book.name_of(port),maxi(0,ceili(t.until-game.orders.now))]
		if board.kind=="ferry" and game.orders.stage.goal=="fresh" and t.sequence<=3:
			_label(center+Vector2(-w/2+9,-30),str(t.sequence),20,GOLD,true)
		if game.orders.pair_limit(t) and t.first>=0:
			head = "%s %.1f秒"%["三拼" if t.pieces==3 else "双拼",maxf(0,game.orders.pair_limit(t)+t.first-game.orders.now)]
		var fs := 17
		var font := get_theme_default_font()
		var space := w-10
		if board.kind=="ferry" and game.orders.stage.goal=="fresh" and t.sequence<=3: space -= 22
		while fs>11 and font.get_string_size(head,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>space:
			fs -= 1
		_label(center+Vector2((w-10-space)*.5,-25),head,fs,RED if urgent else TEAL)
		var start := center+Vector2(-w/2+8,25)
		_box(Rect2(start,Vector2(w-16,7)),INK,3)
		_box(Rect2(start,Vector2(maxf(1,(w-16)*frac),7)),Color("e45427") if urgent else Color("eca337") if frac<0.5 else Color("389651"),3)
		draw_line(center+Vector2(0,23),center+Vector2(0,33),CREAM,2)


func _points(list: Array, color: Color) -> void:
	for i in range(1,list.size()):
		var a := Plan.point(list[i-1])
		var b := Plan.point(list[i])
		draw_dashed_line(a,b,Color("5933159a"),7,12)
		draw_dashed_line(a,b,color,4.5,12)
	if list:
		draw_circle(Plan.point(list.back()),9,CREAM)
		draw_circle(Plan.point(list.back()),6,TEAL)


func plot(dish: String) -> void:
	selected_path.clear()
	var item := StationLibrary.find_item(dish)
	var from := _recipe_route(board.spawn,item)
	if item.on_plate:
		from = _leg(from,_nearest(from,"rack"))
	from = _leg(from,_nearest(from,"pass"))
	if item.on_plate:
		_leg(from,_nearest(from,"sink"))
	path_food = dish
	queue_redraw()


## 一份半成品先送到组装台，再去做下一份。三份材料始终使用同一张台。
func _recipe_route(from: Vector2i, item: ItemDef) -> Vector2i:
	var operations := StationLibrary.operations(item)
	if operations.is_empty():
		return _leg(from,item.id)
	var action: Dictionary = operations.back()
	var station := ""
	for ingredient in action.recipe.inputs:
		from = _recipe_route(from,StationLibrary.find_item(ingredient))
		if not station:
			station = _nearest(from,Book.GEAR[action.machine])
		from = _leg(from,station)
	return from


func _nearest(from: Vector2i, kind: String) -> String:
	var station := ""
	var count := 10000
	for id in board.at.values():
		if board.equipment_at(id)==kind or (kind=="pass" and id in board.ports):
			var steps := board.path(from,board.cell_of(id))
			if steps and steps.size()<count:
				station = id
				count = steps.size()
	return station


func _leg(from: Vector2i, id: String) -> Vector2i:
	if id:
		var walk := board.path(from,board.cell_of(id))
		if walk:
			selected_path.append(walk)
			return walk.back()
	return from


func ticket_at(local: Vector2) -> int:
	for t in ticket_boxes:
		if t.box.has_point(local) or t.guest.has_point(local):
			return t.number
	return 0


func pick(local: Vector2) -> Vector2i:
	for t in ticket_boxes:
		if t.box.has_point(local) or t.guest.has_point(local):
			return board.fixed[t.port]
	var cell := Plan.grid(local+Vector2(0,12))
	if board.at.has(cell):
		return cell
	for id in board.ports:
		if Rect2(Plan.point(board.fixed[id])-Vector2(48,64),Vector2(96,88)).has_point(local):
			return board.fixed[id]
	return Plan.grid(local)


func _frame_decor() -> void:
	if tea and tea.theme=="sky":
		tea.mist(self,0.0 if Settings.low_motion else clock)
		return
	if board.spec.map in ["snow","sky","bamboo"]:
		Summit.detail(self,board,clock if not Settings.low_motion else 0.0,phase)
		return
	if board.spec.map in ["carousel","clockwork","factory"]:
		Workshop.detail(self,board,game,clock if not Settings.low_motion else 0.0,phase)
		return
	if board.spec.map in ["lotus","market","train"]:
		Scenic.accents(self,board,clock if not Settings.low_motion else 0.0,phase)
		return
	if board.kind=="split":
		_cables()
	if board.kind=="street":
		for y in [0,1]:
			var p := Plan.point(Vector2i(0,y))
			Fit.piece(self,Fit.SCREEN,p-Vector2(0,15),122)
		_lamp(Plan.point(Vector2i(0,1)))
	elif board.spec.map=="yard":
		for side in [-1,1]:
			var p := Plan.point(Vector2i(7*side,3))
			Fit.piece(self,Fit.FLOWERS,p-Vector2(0,20),86)
	for s in [-1,1]:
		var p := Plan.point(board.base+Vector2i(s*2,4)) if board.spec.map=="river" else Plan.point(Vector2i(s*4,-3))
		_lamp(p-Vector2(0,28))
	if board.spec.map=="river" and board.kind=="loft":
		for s in [-1,1]:
			for x in [s*7.52,s*9.48]:
				var p := Plan.ANCHOR+Vector2(x,0.0)*CELL
				Fit.strip(self,Fit.CABLE,p-Vector2(0,28),p+Vector2(0,82),86,70)
				_lamp(p+Vector2(0,78))


func _show_transition() -> void:
	var next: Plan = game.next_plan
	if board.spec.map!="river":
		Scenic.preview(self,board,next)
	if board.spec.map in ["carousel","clockwork","factory"]:
		Workshop.preview(self,board,next)
	elif board.spec.map in ["snow","sky","bamboo"]:
		Summit.preview(self,board,next)
	for piece in (["left","right"] if board.spec.map=="river" else []):
		var p := Plan.point(board.part_origin[piece])
		var to := Plan.point(next.part_origin[piece])
		var dir := p.direction_to(to)
		if not dir:
			continue
		var tip := p+dir*112
		draw_line(p,tip,INK,12,true)
		draw_line(p,tip,Color("ffe28c"),8,true)
		draw_colored_polygon(PackedVector2Array([tip+dir*21,tip-dir*3+dir.orthogonal()*14,tip-dir*3-dir.orthogonal()*14]),GOLD)
	var here := runner.safe_landing()
	var color := Color("9dffd1")
	var radius := 24.0 if Settings.low_motion else 24.0+3.0*sin(clock*7)
	draw_circle(here,radius,Color("173934c3"))
	draw_circle(here,radius,color,false,4,true)
	if here.distance_to(runner.pos)>60:
		draw_dashed_line(runner.pos,here,color,4,10)
		_label(here+Vector2(0,41),"落脚点",21,color,true)


func motion_phase() -> float:
	if not game or game.state!="moving" or Settings.low_motion: return 0.0
	return smoothstep(0.0,1.0,1.0-game.transition_left/Cook.SHIFT)


func _draw() -> void:
	if board==null:
		return
	fixture_light = Tea.floor_light(self) if tea else Color.WHITE
	if terrain_only:
		_deck()
		return
	phase = motion_phase()
	terrain_sprite.visible = phase<=0
	terrain_sprite.self_modulate = Tea.floor_light(self) if tea else Color.WHITE
	if phase>0:
		_deck()
	_frame_decor()
	highlight = runner.focus() if runner and game.active() else ""
	if runner and runner.route:
		_points([Plan.grid(runner.pos)]+runner.route,Color("fff9a4"))
	for j in selected_path.size():
		_points(selected_path[j],Color("fff791") if j%2==0 else Color("83fee0"))
	var objects := []
	for key in board.fixed:
		var p := _display_cell(key)
		if key=="pedal":
			Workshop.pedal(self,p,game.flipped if game else false)
			continue
		objects.append([p.y,p,key,-1])
	for s in board.slots.size():
		var p := _island_pos(s)
		objects.append([p.y,p,"s%d"%s,s])
	if runner:
		objects.append([runner.pos.y,runner.pos,"actor",-1])
	objects.sort_custom(func(a,b):return a[0]<b[0])
	if tea:
		tea.shadows(self,objects,board.ports)
	ticket_boxes.clear()
	if game and game.state=="live":
		_customers()
	for entry in objects:
		var key: String = entry[2]
		if key=="actor":
			_actor()
		elif key in board.ports:
			var window := key
			if phase>=0.5 and not game.next_plan.fixed.has(key):
				window = game.next_plan.ports[board.ports.find(key)]
			_stall(entry[1],window)
		elif board.equipment_at(key)=="belt":
			Workshop.station(self,entry[1],key,board,game)
		else:
			_bank(entry[1],board.equipment_at(key),key,entry[3])
	if game and game.guiding:
		var key: String = game.lesson()[0]
		if key:
			var at := Plan.point(board.cell_of(key))-Vector2(0,14)
			var lift := 0.0 if Settings.low_motion else 5.0*sin(clock*5)
			draw_arc(at,39+lift,0,TAU,48,Color("185443"),8,true)
			draw_arc(at,39+lift,0,TAU,48,GOLD,4,true)
			var tip := at-Vector2(0,47+lift)
			draw_colored_polygon(PackedVector2Array([tip,tip+Vector2(-13,-17),tip+Vector2(13,-17)]),GOLD)
	if game and game.incoming:
		Workshop.cargo(self,game)
	if game and game.state=="warning":
		_show_transition()
	if editor and editor.move_pod:
		for cell in sites:
			var p := Plan.point(cell)-Vector2(0,8)
			draw_circle(p,12,TEAL)
			draw_circle(p,10,Color("a1edbf"))
			draw_circle(p,6,CREAM)
		for i in 2:
			var p := _island_pos(board.first_pod+i*3+1)
			draw_circle(p-Vector2(0,71),17,GOLD)
			_label(p-Vector2(0,71),str(i+1),21,INK)
