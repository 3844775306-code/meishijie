extends Control
## 选关、试摆、营业、复盘共享同一个关卡与同一套布局。
const Art := preload("res://ui/journey_style.gd")
const Page := preload("res://ui/campaign/page.gd")
const Pad := preload("res://ui/campaign/pad.gd")
const Book := preload("res://core/campaign/chapters.gd")
const Arrange := preload("res://core/campaign/arrange.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
const Kitchen := preload("res://core/campaign/kitchen.gd")
const Runner := preload("res://core/campaign/runner.gd")
const MealStrip := preload("res://ui/campaign/meal_strip.gd")
const Deck := preload("res://ui/campaign/deck_view.gd")
const Ledger := preload("res://ui/ledger_style.gd")
const INK := Page.INK
const LIGHT := Page.LIGHT
const GOLD := Page.GOLD
const RED := Page.RED
const JADE := Page.JADE
const CHANGE_TIPS := {
	"split":"两艘外船将离岸，回主船从吊篮取料",
	"loft":"回廊升起后，沿两侧楼梯去东西两楼送餐",
	"lily_w":"东桥下沉，去东亭走下方木廊",
	"lily_e":"西桥下沉，去西亭走下方木廊",
	"ferry":"青篷船向右，红篷船向左，空台上的备料不动",
	"aisle":"左门上移，右门下移，中岛带锅滑向下方",
	"stop":"站台在下方，两扇出餐窗一起换边",
	"reverse":"外环改为逆时针，去下方两阁出餐。在途的菜仍送原站",
	"quarter":"左台顺时针、右台逆时针转成竖排，留意桥头变化",
	"half":"两组转台再转一格，横排两端对调",
	"sort":"分拣台向右移，短桥换边，红蓝窗口移到下方",
	"thaw":"河冰融化，改走上方索桥或下方栈道",
	"snowfall":"上方索桥封闭，松屋前的冰道可以抄近路",
	"cascade":"上筒转向，两条竹筒都向东送，已发货的照走原路",
	"rapids":"下筒向西、上筒向东，先看水流再发货",
	"rise":"中岛和两扇窗一起升高，留意两边的新桥头",
	"fold":"上桥收起，两排岛台向内折叠，两扇窗改到下方",
}
var profile
var side_mode := ""
var drill := -1
var summary := ""
var index := 0
var chapter := ""
var stages := []
var spec: Dictionary
var state := "select"
var dialog := ""
var ui: Page
var backdrop := TextureRect.new()
var background := ColorRect.new()
var arrangement := Arrange.new()
var deck: Deck
var service: Kitchen
var runner: Runner
var stick: Pad
var pad_dir := Vector2.ZERO
var clock := 0.0
var redraw_after := 0.0
var touch_ui := false
var grab := -1
var start_cell := Plan.NONE
var down := Vector2.ZERO
var status: Label
var feedback: Label
var info: Label
var elapsed: Label
var strip: MealStrip
var phase_name: Label
var last_tables := ""
var start_ticket := 0
var interact: Button
var launch: Button
var guide_dish := ""
var hand_strip: Control
var previous_items := "?"
var reward := ""
var selected_wave := -1
var trace_play := false
var next_log := 0.0


func _ready() -> void:
	trace_play = OS.has_feature("web") and bool(JavaScriptBridge.eval("location.hash === \"#journey-log\""))
	if RunMode.challenge.mode in ["daily","flavor"]:
		side_mode = RunMode.challenge.mode
		profile = preload("res://core/campaign/passport.gd").new()
	else:
		profile = RunMode.campaign
		profile.load_progress()
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	for node in [backdrop,background]:
		add_child(node)
		node.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		node.mouse_filter = MOUSE_FILTER_IGNORE
	ScreenFit.changed.connect(_build)
	ScreenFit.input_changed.connect(_input_style)
	ScreenFit.release_inputs.connect(_clear_controls)
	if side_mode:
		_prepare(RunMode.challenge.stage_index())
	elif profile.enter_kitchen:
		profile.enter_kitchen = false
		_prepare(profile.next_stage())
	else:
		_choose(profile.selected)
	Sfx.score.home()


func _exit_tree() -> void:
	_clear_controls()


func _input_style() -> void:
	if state=="live" and touch_ui!=(ScreenFit.touch or Settings.force_stick):
		_build()


func _clear_controls() -> void:
	grab = -1
	pad_dir = Vector2.ZERO
	if is_instance_valid(stick):
		stick.cancel()
	if runner:
		runner.stop()


func _choose(n: int) -> void:
	index = clampi(n,0,Book.STAGES.size()-1)
	spec = Book.STAGES[index]
	chapter = spec.get("chapter",spec.map)
	stages = Book.on_map(chapter)
	if not side_mode and profile.can_open(index):
		profile.selected = index
	backdrop.texture = load("res://assets/textures/campaign/"+spec.map+".png") if state!="select" else preload("res://assets/textures/journey_land.svg")
	_build()


func _return_home() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _select() -> void:
	if side_mode:
		if side_mode=="flavor": RunMode.flavor.reopen = true
		_return_home()
		return
	if state=="edit" and not arrangement.problem:
		arrangement.save(profile)
	_clear_controls()
	state = "select"
	dialog = ""
	runner = null
	service = null
	guide_dish = ""
	Sfx.score.home()
	_choose(index)


func _turn(change: int) -> void:
	var all := Book.maps()
	var key: String = all[posmod(all.find(chapter)+change,all.size())]
	var options := Book.on_map(key)
	var next: int = profile.next_stage()
	_choose(next if options.has(next) else options.front())


func _build() -> void:
	if not profile or spec.is_empty():
		return
	_clear_controls()
	if ui:
		remove_child(ui)
		ui.queue_free()
	deck = null
	ui = Page.new()
	add_child(ui)
	ui.adapt()
	stick = null
	interact = null
	status = null
	feedback = null
	elapsed = null
	touch_ui = ScreenFit.touch or Settings.force_stick
	background.color = Color("122b2e88") if state=="select" else _tint()
	if state=="select":
		launch = preload("res://ui/campaign/journey_map.gd").build(self)
	elif state=="edit":
		_build_edit()
	else:
		_build_live()
	if dialog:
		_build_modal()
	if OS.has_feature("web") or DisplayServer.get_name()=="headless":
		print("[journey] %s stage=%d view=%dx%d overlay=%s"%[state,index+1,ui.w,ui.h,dialog])


func _tint() -> Color:
	var plan = arrangement.preview if state=="edit" else service.plan
	return _phase_tint(plan.kind)


func _phase_tint(kind: String) -> Color:
	match kind:
		"loft": return Color("08194396")
		"street": return Color("08142113")
		"aisle": return Color("10203d99")
		"stop": return Color("ed9e2712")
		"ferry": return Color("8a391718")
		"reverse": return Color("4a11273d")
		"quarter": return Color("50250728")
		"half": return Color("25144148")
		"sort": return Color("0a3d4b39")
		"thaw": return Color("517f951d")
		"snowfall": return Color("152b5e54")
		"cascade": return Color("155b542b")
		"rapids": return Color("88482232")
		"rise": return Color("74204629")
		"fold": return Color("24134f53")
	return Color("10262310")


func _deck(area: Rect2, plan: Plan) -> void:
	deck = Deck.new()
	ui.add_child(deck)
	deck.miniature = state=="select"
	deck.setup(plan,arrangement if state=="edit" else null,runner if state=="live" else null)
	var scene := deck.bounds()
	var k := minf(area.size.x/scene.size.x,area.size.y/scene.size.y)
	deck.scale = Vector2.ONE*k
	deck.position = area.get_center()-scene.get_center()*k
	if state=="edit" and guide_dish:
		deck.plot(guide_dish)


func _jump(page: int) -> void:
	var options := Book.on_map(Book.maps()[page])
	var next: int = profile.next_stage()
	_choose(next if options.has(next) else options.front())


func _prepare(n: int) -> void:
	if not side_mode and not profile.can_open(n):
		return
	state = "edit"
	dialog = ""
	guide_dish = ""
	service = null
	runner = null
	arrangement = Arrange.new()
	arrangement.load_slot(n,profile.bank(n),profile)
	_choose(n)


func _plan_update() -> void:
	deck.setup(arrangement.preview,arrangement)
	if guide_dish:
		deck.plot(guide_dish)
	background.color = _tint()
	var tip: String = arrangement.message
	if arrangement.problem:
		tip = arrangement.problem
	if not tip:
		if guide_dish:
			tip = Book.name_of(guide_dish)+" · "+Book.guide(guide_dish)
			if StationLibrary.find_item(guide_dish).on_plate:
				tip += " → 出餐 → 洗盘"
		else:
			tip = "点有编号的副岛，再选亮点或旋转" if arrangement.move_pod else "点两格交换厨具 · 一锅 %d 份，空手点绿标订单送保温餐"%spec.batch
			if not arrangement.move_pod and arrangement.phase>0:
				tip = CHANGE_TIPS.get(arrangement.preview.kind,tip)
	if side_mode and not arrangement.problem and not guide_dish and not arrangement.message:
		tip = "%d 单 · 零跑单 · %s"%[spec.orders,spec.task]
	feedback.text = tip
	feedback.add_theme_color_override("font_color",Color("ffb395") if arrangement.problem else LIGHT)
	launch.disabled = not arrangement.problem.is_empty()
	launch.tooltip_text = arrangement.problem


func _toggle_pod() -> void:
	arrangement.change_mode()
	_build()


func _edit_action(what: String) -> void:
	match what:
		"rotate": arrangement.rotate()
		"undo": arrangement.undo()
		"default": arrangement.reset()
		"phase":
			arrangement.view_phase()
			_build()
			return
		"bank":
			if not side_mode and not arrangement.save(profile):
				_plan_update()
				return
			arrangement.load_slot(index,1-arrangement.bank,profile)
			_build()
			return
	_plan_update()
	if trace_play and what in ["rotate","undo"]:
		print("[island] %s stage=%d turns=%d,%d valid=%d"%[what,index+1,arrangement.value.pods[0][2],arrangement.value.pods[1][2],int(not arrangement.problem)])


func _build_edit() -> void:
	var w := ui.w
	var h := ui.h
	var head := 132 if ui.portrait else 76
	var foot := 211 if ui.portrait else 121
	ui.band(ui,Rect2(12,10,w-24,head-8))
	ui.action(ui,"返回" if side_mode else "选关",Rect2(19,16,92,54),_select)
	ui.text(ui,(RunMode.title()+" · "+spec.title) if side_mode else "%02d  %s"%[index+1,spec.title],Rect2(120,14,w-240 if ui.portrait else w-586,56),25,LIGHT,HORIZONTAL_ALIGNMENT_CENTER if ui.portrait else HORIZONTAL_ALIGNMENT_LEFT)
	var py := 72 if ui.portrait else 16
	var button_x := 19.0 if ui.portrait else w-432.0
	if spec.phases.size()>1:
		ui.action(ui,"%s  %d/%d  ›"%[Book.PHASES[arrangement.preview.kind],arrangement.phase+1,spec.phases.size()],Rect2(button_x,py,186,53),_edit_action.bind("phase"),false,20)
	else:
		ui.text(ui,"%d 单 · %d 道菜"%[Book.count_orders(index),Book.menu(index).size()],Rect2(button_x,py,186,53),19,GOLD)
	ui.action(ui,"方案 "+("A" if not arrangement.bank else "B"),Rect2(w-234 if not ui.portrait else w-142,py,113,53),_edit_action.bind("bank"))
	ui.action(ui,"菜谱",Rect2(w-113,16,94,53),_open.bind("guide"))
	_deck(Rect2(8,head+5,w-16,h-head-foot-7),arrangement.preview)
	ui.band(ui,Rect2(12,h-foot,w-24,foot-8))
	feedback = ui.text(ui,"",Rect2(24,h-foot+2,w-48,40 if not ui.portrait else 70),19,LIGHT,HORIZONTAL_ALIGNMENT_CENTER,ui.portrait)
	var tools := [
		["摆厨具" if arrangement.move_pod else "移副岛",_toggle_pod,arrangement.move_pod,1.14],
		["旋转",_edit_action.bind("rotate"),false],["撤销",_edit_action.bind("undo"),false],
		["恢复推荐",_edit_action.bind("default"),false,1.32]]
	var go := [["试做",_launch.bind(true),false,1.1],["开灶",_launch.bind(false),true,1.7]]
	if ui.portrait:
		ui.compact_row(ui,Rect2(22,h-135,w-44,55),tools)
		launch = ui.compact_row(ui,Rect2(22,h-74,w-44,57),go).back()
	else:
		launch = ui.compact_row(ui,Rect2(22,h-75,w-44,57),tools+go).back()
	launch.name = "StartCooking"
	_plan_update()
	if not launch.disabled:
		launch.grab_focus()


func _launch(training := false, only_wave := -1) -> void:
	if side_mode and RunMode.challenge.ended and not training:
		_select()
		return
	if (not side_mode and not profile.can_open(index)) or arrangement.problem:
		return
	# 允许存储空间不足时继续本次挑战，结算页会提示尚未落盘。
	if not side_mode: arrangement.save(profile)
	drill = only_wave
	guide_dish = ""
	dialog = ""
	reward = ""
	state = "live"
	service = Kitchen.new()
	var variant := int(profile.records.get(spec.id,{}).get("clears",0))
	var perks := {}
	if side_mode:
		variant = RunMode.challenge.rotation
		if side_mode=="flavor": perks = RunMode.flavor.perks()
	service.start(index,arrangement.value,training,variant,perks,drill)
	last_tables = ""
	runner = Runner.new()
	runner.setup(service)
	runner.trace_actions = trace_play
	selected_wave = service.orders.wave
	next_log = 0.0
	previous_items = "?"
	Sfx.score.service(1,0)
	_build()
	service.message(spec.learn,6.5)


func _back_to_edit() -> void:
	_clear_controls()
	state = "edit"
	service = null
	runner = null
	dialog = ""
	guide_dish = ""
	arrangement.message = ""
	arrangement.selected = -1
	arrangement.move_pod = false
	Sfx.score.home()
	_build()


func _build_live() -> void:
	var w := ui.w
	var h := ui.h
	var head := 125 if ui.portrait else 72
	var foot := 205 if ui.portrait else 50
	var title := "单波练习" if drill>=0 else "试做" if service.practice else ("每日" if side_mode=="daily" else "百味" if side_mode else "第 %d 关"%(index+1))
	Art.frame(ui,Rect2(12,7,221,66),Art.JADE)
	ui.text(ui,title,Rect2(17,10,92,29),20,Art.CREAM)
	phase_name = ui.text(ui,"",Rect2(16,37,94,26),16,Art.GOLD)
	status = ui.text(ui,"",Rect2(108,12,119,50),20,Art.GOLD)
	var cx := 310.0 if ui.portrait else w*.5
	Art.frame(ui,Rect2(cx-73,7,146,62 if ui.portrait else 41),Art.JADE)
	elapsed = ui.text(ui,"",Rect2(cx-70,5,140,62 if ui.portrait else 41),25,Art.GOLD)
	var rail_w := w-32 if ui.portrait else minf(w-500,673)
	var rail_x := (w-rail_w)*.5
	info = ui.text(ui,"",Rect2(14,68,w-28,29) if ui.portrait else Rect2(cx+79,8,w-cx-222,34),18,LIGHT)
	info.add_theme_constant_override("outline_size",5)
	info.add_theme_color_override("font_outline_color",Color("10352f"))
	strip = MealStrip.new()
	ui.put(ui,strip,Rect2(rail_x,97 if ui.portrait else 44,rail_w,29))
	var recipes := ui.action(ui,"",Rect2(w-130,10,54,54),_open.bind("guide"))
	Art.icon_button(recipes,Art.BOOK,"菜谱")
	var pause := ui.action(ui,"",Rect2(w-66,10,54,54),_open.bind("pause"))
	Art.icon_button(pause,Art.PAUSE,"暂停")
	_deck(Rect2(7,head+4,w-14,h-head-foot-4),service.plan)
	# 最大字号每行 29 像素，加上行距和上下留白，触屏的两行提示至少需要 63 像素。
	var large := Settings.text_step>0
	var bar_w := w-492.0 if touch_ui else minf(w-28,810.0 if large else 730.0)
	if ui.portrait:
		bar_w = w-24
	var bar_y := h-52 if not ui.portrait else h-199
	if touch_ui:
		_stick_controls()
		if not ui.portrait:
			bar_y = h-68 if large else h-66
	var bar_height := 70.0 if ui.portrait else (64.0 if large else 58.0) if touch_ui else 45.0
	var box := Rect2((w-bar_w)*0.5,bar_y,bar_w,bar_height)
	Art.frame(ui,box,Art.JADE)
	hand_strip = Control.new()
	ui.put(ui,hand_strip,Rect2(box.position+Vector2(4,0),Vector2(114,bar_height)))
	previous_items = "?"
	feedback = ui.text(ui,"",Rect2(box.position+Vector2(116,1),box.size-Vector2(129,2)),17,LIGHT,HORIZONTAL_ALIGNMENT_CENTER,true)
	if ui.portrait and not touch_ui:
		ui.text(ui,"WASD 行走    E 操作    H 换手    F 投掷",Rect2(0,h-108,w,50),23,LIGHT)
	_sync()


func _stick_controls() -> void:
	var w := ui.w
	var h := ui.h
	var left := Settings.left_handed
	var cy := h-111.0 if not ui.portrait else h-66.0
	var d := 145 if not ui.portrait else 115
	# 16:9 下副岛最外侧可到第 9 列。只有多出侧边或底部留白时，摇杆才向内靠。
	var room := clampf(maxf(w-1080.0,h-680.0)/130.0,0.0,1.0)
	var x := lerpf(110.0,137.0,room) if not ui.portrait else 86.0
	var stick_y := h-lerpf(90.0,111.0,room) if not ui.portrait else cy
	stick = Pad.new()
	ui.put(ui,stick,Rect2((w-x if left else x)-d*0.5,stick_y-d*0.5,d,d))
	stick.mouse_filter = MOUSE_FILTER_STOP
	stick.moved.connect(func(dir):
		pad_dir = dir
		if trace_play and dir.length()>0.1:
			print("[pad] steering ",dir))
	stick.dropped.connect(func(_dir):pad_dir=Vector2.ZERO)
	var reach := 91.0 if ui.portrait else 115.0
	var ax := reach if left else w-reach
	interact = ui.action(ui,"交互",Rect2(ax-46,cy-46,92,92),runner.interact,true,20)
	interact.focus_mode = FOCUS_NONE
	interact.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	interact.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	interact.expand_icon = true
	interact.add_theme_constant_override("icon_max_width",37)
	interact.add_theme_constant_override("v_separation",0)
	for key in ["normal","hover","pressed","hover_pressed"]:
		var face := StyleBoxFlat.new()
		face.set_corner_radius_all(46)
		face.set_border_width_all(3)
		face.border_color = Art.GOLD
		face.bg_color = Color("d04116") if key=="normal" else Color("ef6222") if key=="hover" else Color("972313")
		face.shadow_color = Color("78300d")
		face.shadow_offset = Vector2(0,4)
		face.shadow_size = 3
		face.set_content_margin_all(5)
		face.content_margin_bottom = 10
		interact.add_theme_stylebox_override(key,face)
	var sx := ax+(-1 if not left else 1)*(122 if not ui.portrait else 128)
	var swap_action := ui.action(ui,"换手",Rect2(sx-45,cy+4,90,57),service.swap)
	swap_action.focus_mode = FOCUS_NONE
	var aim := Pad.new()
	aim.aim = true
	var size_px := 76 if not ui.portrait else 60
	# 投掷放在交互键的外上方，给下方出餐窗留出触点。竖屏仍用独立底栏。
	var center := Vector2(sx,cy-size_px*0.5-2) if ui.portrait else Vector2(68 if left else w-68,h-196)
	ui.put(ui,aim,Rect2(center-Vector2.ONE*size_px*0.5,Vector2.ONE*size_px))
	aim.mouse_filter = MOUSE_FILTER_STOP
	aim.moved.connect(func(dir):runner.aim=dir)
	aim.dropped.connect(runner.throw_food)


func _sync() -> void:
	if not is_instance_valid(status) or service==null:
		return
	var orders := service.orders
	phase_name.text = Book.PHASES[service.plan.kind]
	var target := "练习 · 交齐本波订单" if drill>=0 else orders.objective()
	status.text = "已送 %d/%d"%[orders.served,orders.total]
	var seconds := ceili(orders.left())
	elapsed.text = "练习中" if service.practice and seconds<=0 else "%02d:%02d"%[floori(seconds/60.0),seconds%60]
	elapsed.add_theme_color_override("font_color",Color("ff926a") if seconds<=30 else GOLD)
	strip.sync(orders)
	info.text = target
	if service.state in ["moving","warning"]:
		var coming: String = Book.PHASES[service.next_plan.kind]
		info.text = "即将转到%s · %d 秒"%[coming,ceili(service.transition_left)] if service.state=="warning" else "正在转到"+coming
		info.add_theme_color_override("font_color",GOLD)
	else:
		info.add_theme_color_override("font_color",LIGHT)
	if service.state=="moving":
		background.color = _tint().lerp(_phase_tint(service.next_plan.kind),1.0-service.transition_left/Kitchen.SHIFT)
	if interact:
		var action := service.label(runner.focus())
		if action!=interact.text or not interact.icon:
			var icon: Texture2D = preload("res://assets/textures/act_take.png")
			if action in ["送备餐","交餐"]: icon = preload("res://assets/textures/act_deliver.png")
			elif action=="放下": icon = preload("res://assets/textures/act_putdown.svg")
			elif action=="洗盘": icon = preload("res://assets/textures/act_wash.png")
			elif action=="丢弃": icon = preload("res://assets/textures/act_trash.png")
			elif action=="装盘": icon = preload("res://assets/textures/act_plate.png")
			elif action.begins_with("放"): icon = preload("res://assets/textures/act_put.png")
			elif action=="交互": icon = preload("res://assets/textures/act_carry.png")
			interact.icon = icon
			interact.text = action
			interact.tooltip_text = action
			var fs := 21
			var font := interact.get_theme_font("font")
			while fs>11 and font.get_string_size(action,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>78:
				fs -= 1
			interact.add_theme_font_size_override("font_size",fs)
	var caption := service.note if service.note_left>0 and service.state=="live" else _prompt()
	if feedback.text!=caption:
		feedback.text = caption
	var held := "%s/%s %d %d"%[service.hand,service.pocket,service.hand_stack,service.pocket_stack]
	if previous_items!=held:
		previous_items = held
		for node in hand_strip.get_children():
			node.queue_free()
		for i in 2:
			var food := service.hand if not i else service.pocket
			var box := Rect2(5+54*i,(hand_strip.size.y-37)*0.5,49,37)
			ui.band(hand_strip,box,Page.PAPER if not i else Color("dabc8e"),GOLD if not i else Page.MUTED,10)
			if food:
				ui.item(hand_strip,food,box.grow(-1))
				if food=="dirty_plate":
					ui.text(hand_strip,str(service.hand_stack if not i else service.pocket_stack),Rect2(box.position+Vector2(29,0),Vector2(20,24)),17,RED)
			else:
				ui.text(hand_strip,"手" if not i else "备",box,16,INK)


func _prompt() -> String:
	if service.state=="warning":
		return CHANGE_TIPS.get(service.next_plan.kind,"收好手上物品，台面和锅内进度随岛移动")
	if service.state=="moving":
		return "岛台移动中，手中物品保留，锅内计时暂停"
	if index==0 and service.orders.served==0:
		for i in [1,0]:
			var s: Dictionary = service.stoves["s%d"%service.placement.gear.find("fryer" if i else "board")]
			if s.item:
				return "等进度条走满，点同一个工位取走" if s.time>0 else ("趁热取出炸薯条" if i else "再点切板，拿起薯条坯")
		return {"":"点击土豆箱取土豆","potato":"点切板切条","strip":"点炸锅下锅","fries":"送到北窗，点击顾客也可以"}.get(service.hand,"点工位自动走近操作")
	if not service.hand:
		for t in service.orders.live:
			var dish := service.ready_dish(t)
			if dish:
				return "%s保温 %d 份 · 空手点带绿标的订单交餐"%[Book.name_of(dish),service.reserve[dish]]
	if spec.has("plates") and service.clean==0 and not service.hand and service.dirty.values().any(func(v):return v>0):
		return "空手点有脏盘的窗口，整摞送去水槽"
	if service.hand=="rice_raw":
		return "大米先送进电饭煲，米饭煮好后可以保温"
	if service.hand=="rice":
		var gear: Array = service.placement.gear
		if "assembly" in gear:
			return "做盖饭送组装台，做炒饭送炒锅" if "wok" in gear else "熟米饭放进组装台，再加入"+service.missing_text("assembly",["rice"])
		return "熟米饭放进炒锅，再加入"+service.missing_text("wok",["rice"])
	if service.hand=="chicken_steak_raw":
		return "先在裹粉台裹粉，取回后放入炸锅"
	if service.hand=="chicken_steak_floured":
		return "裹好粉的鸡排放入炸锅"
	if service.hand=="egg" and "egg_burger" in spec.menu:
		return "煎台做煎蛋，搭配面包和肉饼做加蛋汉堡"
	if service.hand in ["bun","patty","lettuce","fried_egg"] and index>=28:
		return "送组装台 · 烤面包＋煎肉饼，再加"+service.missing_text("assembly",["bun","patty"])
	if service.hand in ["bun","patty","lettuce"]:
		return "烤好的面包、煎肉饼和生菜送到同一张组装台"
	if service.hand in ["bun_raw","patty_raw"]:
		return "面包送烤面包机" if service.hand=="bun_raw" else "生肉饼放到煎台，亮绿后取出"
	if service.hand in ["nugget_rice","chicken_rice"]:
		return "去盘架装盘，再送到顾客所在的窗口"
	if service.hand in ["chicken_steak","nuggets"] and "assembly" in service.placement.gear:
		if not service.partners("assembly",[service.hand]).is_empty():
			return "做盖饭就去组装台加米饭，单点的炸物直接送客"
	if spec.map=="factory" and not service.hand:
		return "上带向左 · 下带向右 · 点踏板换向" if service.flipped else "上带向右 · 下带向左 · 点踏板换向"
	if spec.map=="carousel" and service.orders.stage.goal=="circuit" and service.orders.relayed==0:
		return "放上外环，沿箭头到下一站取走，再送给顾客"
	if service.hand=="strip" and "potato_shred_plated" in Book.menu(index):
		return "炒土豆丝送去炒锅加洋葱，炸薯条送去炸锅" if "fryer" in service.placement.gear else "送去炒锅，再加生洋葱圈"
	if touch_ui:
		return "点工位可自动走近操作 · 拖动投掷键瞄准"
	return "WASD 行走    E %s    H 换手    F 投掷    Q 菜谱"%service.label(runner.focus())


func _open(kind: String) -> void:
	dialog = kind
	_build()


func _close() -> void:
	dialog = ""
	_build()


func _plot(id: String) -> void:
	guide_dish = "" if guide_dish==id else id
	_close()


func _continue_training() -> void:
	service.continue_practice()
	dialog = ""
	if service.state=="practiced":
		dialog = "practiced"
	_build()


func _build_modal() -> void:
	var bg := ColorRect.new()
	bg.color = Color("082b26cf") if dialog=="won" else Color("18160fab")
	ui.put(ui,bg,Rect2(Vector2.ZERO,ui.size))
	bg.mouse_filter = MOUSE_FILTER_STOP
	for b in ui.find_children("*","Button",true,false):
		b.focus_mode = FOCUS_NONE
	if dialog=="preview":
		var area := Rect2(15,15,ui.w-30,ui.h-30)
		ui.picture(ui,load("res://assets/textures/campaign/"+spec.map+".png"),area,true)
		var overview := Arrange.new()
		overview.load_slot(index,profile.bank(index),profile)
		_deck(area.grow_individual(-5,-60,-5,-65),overview.preview)
		ui.band(ui,Rect2(20,20,ui.w-40,52))
		ui.text(ui,Book.MAPS[chapter].title+" · "+Book.progression(index),Rect2(22,20,ui.w-44,52),22,LIGHT)
		ui.action(ui,"返回选关",Rect2(ui.w/2-90,ui.h-78,180,56),_close,true).grab_focus()
		return
	var w := minf(755.0,ui.w-28)
	var h := minf(ui.h-32,620 if ui.portrait else 508) if dialog=="guide" else (445.0 if ui.portrait else 368.0)
	var box := Rect2((ui.w-w)*0.5,(ui.h-h)*0.5,w,h)
	var x := box.position.x+23
	var y := box.position.y+19
	var bw := w-46
	var bottom := box.end.y-82
	if dialog in ["pause","guide"]:
		Art.frame(ui,box,Art.PAPER)
		var headline := "本关菜谱  ·  一锅 %d 份"%spec.batch if dialog=="guide" else "歇一会"
		ui.text(ui,headline,Rect2(x,y,bw,47),32,RED)
	var actions := []
	if dialog=="guide":
		ui.text(ui,spec.learn,Rect2(x,y+47,bw,72),20,INK,HORIZONTAL_ALIGNMENT_CENTER,true)
		var foods := Book.menu(index)
		var avail := bottom-y-127
		var rh := minf(avail/foods.size(),86)
		for j in foods.size():
			var dish: String = foods[j]
			var cy := y+120+rh*j
			var area := Rect2(x,cy,bw,rh-5)
			ui.band(ui,area,Color("ffedc7"),Color("d49249"),10)
			var s := minf(rh-7,65)
			ui.item(ui,dish,Rect2(x+7,cy+1,s,s))
			var label := Book.name_of(dish)
			if state=="live" and service.reserve.get(dish,0)>0:
				label += " · 保温 %d 份"%service.reserve[dish]
			elif Book.first_seen(index,dish):
				label += " · 新"
			var detail_w := bw-s-27-(102 if state=="edit" else 0)
			ui.text(ui,label,Rect2(x+s+16,cy+1,detail_w,(rh-3)/2),20,JADE,HORIZONTAL_ALIGNMENT_LEFT)
			ui.text(ui,Book.guide(dish),Rect2(x+s+16,cy+(rh-5)/2,detail_w,(rh-5)/2),17,INK,HORIZONTAL_ALIGNMENT_LEFT)
			if state=="edit":
				ui.action(ui,"收起" if guide_dish==dish else "看动线",Rect2(x+bw-102,cy+4,96,rh-13),_plot.bind(dish),guide_dish==dish,17)
		actions = [["返回",_close,true]]
	elif dialog=="pause":
		ui.text(ui,"第 %d 关 · %s"%[index+1,spec.title],Rect2(x,y+54,bw,42),26,INK)
		ui.text(ui,"零跑单 · "+spec.task,Rect2(x,y+96,bw,69),21,JADE,HORIZONTAL_ALIGNMENT_CENTER,true)
		ui.compact_row(ui,Rect2(x,bottom-78,bw,64),[["返回" if side_mode else "回到选关",_select,false],["重新布置",_back_to_edit,false]])
		actions = [["重新开始",_launch.bind(service.practice,drill),false],["继续",_close,true]]
	else:
		var orders := service.orders
		var result := orders.failure
		var foot := "重试保留开灶时的布局"
		if side_mode and not service.practice:
			result = (spec.task) if dialog=="won" else orders.failure
			foot = summary
			actions = [["返回",_select,true]]
			if side_mode=="daily" and dialog=="lost": actions.append(["重试",_launch.bind(false),true])
		elif dialog=="won":
			result = spec.task
			var best: float = profile.records[spec.id].best
			foot = "解锁「"+reward+"」" if reward else "本机关卡最佳 %.1f 秒"%best
			if index+1<Book.STAGES.size():
				foot += "    下一关 · "+Book.STAGES[index+1].title
			actions = [["选关",_select,false],["再来",_launch.bind(false),false]]
			actions.append(["下一关",_prepare.bind(index+1),true,1.4] if index+1<Book.STAGES.size() else ["回主菜单",_return_home,true,1.4])
		elif dialog=="lost":
			actions = [["布置",_back_to_edit,false],["选关",_select,false]]
			if not orders.wave_complete():
				actions.append(["继续练习",_continue_training,false,1.5])
			actions.append(["重试",_launch.bind(false),true,1.2])
		else:
			result = result if result else "试做成功，可以正式开灶了"
			foot = "练习不记星章和进度"
			actions = [["选关",_select,false],["布置",_back_to_edit,false],["正式开灶",_launch.bind(false),true,1.45]]
		if dialog=="lost" or dialog=="practiced":
			var meal := orders.first_error_meal if orders.first_error_meal>=0 else maxi(0,orders.meal)
			if drill>=0: meal = drill
			actions.insert(0,["练这波",_launch.bind(true,meal),false])
			if orders.first_error:
				result = orders.first_error if orders.first_error.ends_with(result) else orders.first_error+" · "+result
				if result.length()>32: result = result.get_slice("。",0)+"。"
			if side_mode and dialog=="practiced": actions = [["返回",_select,false],["再练这波",_launch.bind(true,meal),true]]
		if side_mode=="daily" and dialog=="won" and RunMode.challenge.ticket and not RunMode.cloud.busy:
			foot = RunMode.cloud.notice
		if profile.write_failed:
			foot = "本机存储失败，本次进度仅在内存中"
		var finish := preload("res://ui/campaign/journey_finish.gd").new()
		finish.present(ui,orders,dialog,"第 %d 关  ·  %s"%[index+1,spec.title],result,foot,actions)
		return
	var row := ui.compact_row(ui,Rect2(x,bottom,bw,60),actions)
	row.back().grab_focus()


func _end() -> void:
	if side_mode and not service.practice:
		summary = RunMode.challenge.finish_shift(service.orders,service.state=="won")
	elif service.state=="won" and not service.practice:
		reward = profile.finish(index,service.orders.stars(),service.orders.now)
		RunMode.live_book.record(spec.id,service.orders)
	_open(service.state)
	if side_mode=="daily" and dialog=="won" and RunMode.challenge.ticket:
		while is_inside_tree() and RunMode.cloud.busy: await get_tree().process_frame
		if is_inside_tree() and dialog=="won": _build()


func _process(dt: float) -> void:
	if not is_instance_valid(deck) or dialog:
		return
	clock += minf(dt,0.1)
	if state=="live":
		var keys := Input.get_vector("move_left","move_right","move_up","move_down")
		var dir := pad_dir if pad_dir.length()>0.05 else keys
		var remaining := minf(0.16,dt)
		while remaining>0:
			var step := minf(remaining,1.0/60)
			runner.tick(step,dir)
			remaining -= step
			if service.state in ["won","lost","practiced"]:
				_end()
				return
		if selected_wave!=service.orders.wave:
			selected_wave = service.orders.wave
			deck.setup(service.plan,null,runner)
			background.color = _tint()
			if service.plan.kind=="loft":
				Sfx.score.evening()
		_sync()
		if trace_play and clock>=next_log:
			next_log = clock+0.2
			var seats := PackedStringArray()
			for box in deck.ticket_boxes:
				var center: Vector2 = box.box.get_center()
				seats.append("%d,%d,%d"%[box.number,roundi(center.x),roundi(center.y)])
			var tables := " ".join(seats)
			if tables!=last_tables:
				last_tables = tables
				print("[tables] ",tables)
			print("[meal] %d %d %.2f %d"%[service.orders.meal,service.orders.rush.meals.size(),minf(999,service.orders.next_meal_in()),service.orders.live.size()])
			print("[chef] %.3f %s %d %d %d %s/%s %d"%[service.orders.now,service.state,service.orders.wave,service.orders.arrivals,service.orders.served,service.hand,service.pocket,Engine.get_frames_per_second()])
	redraw_after -= dt
	if redraw_after<=0:
		redraw_after = 0.0 if state=="live" else 1.0/15.0
		deck.clock = clock
		deck.queue_redraw()


func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_PAUSED or what==NOTIFICATION_APPLICATION_FOCUS_OUT:
		if state=="live" and dialog=="" and is_inside_tree() and is_instance_valid(ui):
			_open("pause")


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode in [KEY_ESCAPE,KEY_BACK]:
			if dialog in ["guide","pause","preview"]:
				_close()
			elif dialog or state=="edit":
				_select()
			elif state=="select":
				_return_home()
			else:
				_open("pause")
		elif not dialog:
			if e.keycode==KEY_Q:
				_open("guide")
			elif state=="live":
				match e.keycode:
					KEY_E: runner.interact()
					KEY_H: service.swap()
					KEY_F: runner.throw_food(runner.face)
					KEY_P: _open("pause")
			elif state=="edit":
				match e.keycode:
					KEY_R: _edit_action("rotate")
					KEY_Z: _edit_action("undo")
			elif state=="select":
				match e.keycode:
					KEY_LEFT: _turn(-1)
					KEY_RIGHT: _turn(1)
		get_viewport().set_input_as_handled()
	elif not dialog and state!="select" and (e is InputEventScreenTouch or e is InputEventMouseButton):
		if e is InputEventMouseButton and (e.button_index!=MOUSE_BUTTON_LEFT or e.device==InputEvent.DEVICE_ID_EMULATION):
			return
		var local: Vector2 = deck.get_global_transform_with_canvas().affine_inverse()*e.position
		_pointer(e.index if e is InputEventScreenTouch else 100,e.pressed,local)
		get_viewport().set_input_as_handled()


func _pointer(id: int, pressed: bool, local: Vector2) -> void:
	if pressed:
		if grab!=-1 and grab!=id:
			return
		grab = id
		down = local
		start_cell = deck.pick(local)
		start_ticket = deck.ticket_at(local) if state=="live" else 0
		return
	if grab!=id:
		return
	grab = -1
	if state=="live":
		var cell := deck.pick(local)
		if trace_play:
			print("[tap] %.2f %s %s"%[service.orders.now,cell,service.plan.at.get(cell,"floor")])
		if start_ticket:
			runner.visit_ticket(start_ticket)
		else:
			runner.visit(cell)
	elif state=="edit":
		var here := deck.pick(local)
		if down.distance_to(local)>30 and start_cell!=here:
			arrangement.select(arrangement.slot(start_cell))
		arrangement.place(here)
		_plan_update()
