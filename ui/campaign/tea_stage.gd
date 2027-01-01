extends RefCounted
## 闯关公共布景。平面坐标由 FloorPlan 决定，贴图原点都是地面中心。
## 只在进入该关时加载；预览、静态地面缓存和机关动画共用同一组纹理。
const Plan := preload("res://core/campaign/floor_plan.gd")
const ROOT := "res://assets/textures/campaign/tea/"
const LAMP := Color("ffad493d")
var wing: Texture2D
var lift: Texture2D
var bridge: Texture2D
var cabinet: Texture2D = load(ROOT+"counter.png")
const Fit := preload("res://ui/campaign/joinery.gd")
var shutters := {}
var deliveries := {}
var vapor: Texture2D = load(ROOT+"vapor.webp")
var shade: Texture2D = load(ROOT+"shade.png")


const DISTRICTS := "res://assets/textures/campaign/districts/"
const TRIM := {
	"yard":"9a5135","street":"aa3226","river":"235e67","lotus":"437461",
	"market":"1c6676","train":"4b5367","carousel":"933950","clockwork":"805036",
	"factory":"365a67","snow":"556d88","bamboo":"466335","sky":"525678"}
var theme: String
var trim: Color
var parts: Texture2D


func _init(id: String) -> void:
	theme = id
	trim = Color(TRIM[id])
	if id=="sky":
		wing = load(ROOT+"wing.png")
		lift = load(ROOT+"lift.png")
		bridge = load(ROOT+"bridge.png")
	else:
		parts = load(DISTRICTS+"props.webp")


static func supports(plan: Plan) -> bool:
	# 后台改动的云桥仍逐格绘制，保证缺口、通路和碰撞一致。
	return TRIM.has(plan.spec.map) and not (plan.spec.map=="sky" and plan.spec.has("edits"))


static func minutes(v) -> float:
	if v.game: return v.game.orders.service_minutes()
	var phases: Array = v.board.spec.phases
	return 420.0+840.0*maxi(0,phases.find(v.board.kind))/maxi(1,phases.size()-1)


static func twilight(at: float) -> float:
	return smoothstep(990.0,1230.0,at)


static func sunlight(at: float) -> Color:
	var noon := Color("ffdab6").lerp(Color("faffff"),smoothstep(420.0,740.0,at))
	var evening := noon.lerp(Color("ffbd82"),smoothstep(740.0,1050.0,at))
	return evening.lerp(Color("8786bf"),twilight(at))


static func floor_light(v) -> Color:
	return Color.WHITE if v.terrain_only else Color.WHITE.lerp(sunlight(minutes(v)),.44)


func prop(v: CanvasItem, frame: int, center: Vector2, size: Vector2, angle: float, tint: Color) -> void:
	v.draw_set_transform(center,angle)
	v.draw_texture_rect_region(parts,Rect2(-size*.5,size),Rect2(frame%4*256,frame/4*128,256,128),tint)
	v.draw_set_transform(Vector2.ZERO)


static func elevation(plan: Plan, next: Plan, progress: float) -> float:
	var y := float(plan.part_origin.lift.y)
	if next: y = lerpf(y,next.part_origin.lift.y,progress)
	return clampf((1.0-y)*.5,0,1)


func _dusk(v) -> float:
	return twilight(minutes(v))


func _place(v: CanvasItem, image: Texture2D, p: Vector2, size: Vector2, tint := Color.WHITE) -> void:
	v.draw_texture_rect(image,Rect2(p-size*0.5,size),false,tint)


func _light(v: CanvasItem, p: Vector2, w: float, h: float, tint: Color) -> void:
	_place(v,shade,p,Vector2(w,h),tint)


func _span(v: CanvasItem, cell: Vector2i, amount: float, tint: Color) -> void:
	if amount<=0.001: return
	var p := Plan.point(cell)+Vector2(0,24*(1-amount))
	_light(v,p+Vector2(4,14),105,82,Color("341622",amount*.45))
	_place(v,bridge,p,Vector2(88,116),Color(tint,amount))


func terrain(v, plan: Plan, next: Plan, progress: float) -> void:
	var at := Plan.point(plan.part_origin.lift)
	if next:
		at = at.lerp(Plan.point(next.part_origin.lift),progress)
	var height := elevation(plan,next,progress)
	var dusk := 0.0 if v.terrain_only else _dusk(v)
	var tint := floor_light(v)
	var light := LAMP.lerp(Color("ff9938a1"),dusk)
	for side in [-1,1]:
		_light(v,Vector2(800+side*491+21,537),576,655,Color("2a1b4866"))
	_light(v,Vector2(834+54*height,616),574+113*height,274+77*height,Color("322044",.56-.28*height))
	for side in [-1,1]:
		# 两翼各 6×8 格，中心在横向第 ±7.5 格、纵向第 0.5 格。
		var wing_at := Plan.ANCHOR+Plan.CELL*Vector2(7.5*side,0.5)
		_place(v,wing,wing_at,Vector2(432,620),tint)
		for dx in [-1,1]:
			_light(v,wing_at+Vector2(dx*173,279),96,81,light)
			_light(v,wing_at+Vector2(dx*170,-228),134,122,Color(light,light.a*.76))
	for x in [-161,161]:
		var shaft := 49+height*76
		Fit.piece(v,Fit.PISTON,at+Vector2(x,156+shaft*.5),110,0,Color.WHITE,Vector2(1.3,shaft/74.0))
	_place(v,lift,at,Vector2(494,448),tint)
	for dx in [-1,1]:
		_light(v,at+Vector2(dx*206,192),94,81,light)
		_light(v,at+Vector2(dx*202,-141),131,123,Color(light,light.a*.73))
	for q in plan.floor:
		if plan.floor[q]=="cloudbridge":
			var retract: bool = next!=null and next.floor.get(q)!="cloudbridge"
			_span(v,q,1.0-smoothstep(0.0,0.59,progress) if retract else 1.0,tint)
	if next:
		for q in next.floor:
			if next.floor[q]=="cloudbridge" and plan.floor.get(q)!="cloudbridge":
				_span(v,q,smoothstep(.41,1.0,progress),tint)


func mist(v, clock: float) -> void:
	var tint := Color("ffe8cea6").lerp(Color("b3b1dfae"),_dusk(v))
	for side in [-1,1]:
		var t: float = clock*.19+side*1.3
		_place(v,vapor,Vector2(800+side*241+sin(t)*47,773+cos(t)*6),Vector2(372,126),tint)
		_place(v,vapor,Vector2(800+side*98+sin(t)*18,805),Vector2(287,91),tint)


func shadows(v, objects: Array, ports: Array) -> void:
	# 在绘制所有柜体之前落影，避免后排的影子涂黑前排台面。
	var offset := lerpf(1.25,-.65,smoothstep(420.0,1140.0,minutes(v)))
	for row in objects:
		var at: Vector2 = row[1]
		if row[2]=="actor":
			_light(v,at+Vector2(18*offset,9),84,38,Color("4b211566"))
		elif row[2] in ports:
			_light(v,at+Vector2(22*offset,13),147,81,Color("48182091"))
		else:
			_light(v,at+Vector2(14*offset,13),99,76,Color("48211a80"))
			_light(v,at+Vector2(1,15),88,52,Color("33182391"))


func counter(v, p: Vector2, kind: String, key: String, selected: bool, hot: bool) -> void:
	if selected:
		v._box(Rect2(p-Vector2(38,54),Vector2(76,86)),Color("ffdb6854"),12,Color("fff18d"),4)
	_place(v,cabinet,p+Vector2(0,4),Vector2(76,116),floor_light(v).lerp(trim,.085))
	if kind:
		_light(v,p+Vector2(5,-16),64,36,Color("532319a6"))
	if hot and v.game:
		var s: Dictionary = v.game.stoves.get(key,{})
		if s.get("time",0)>0 and v.phase==0:
			_light(v,p+Vector2(0,6),74,42,Color("ff791879"))


func stall(v, p: Vector2, port: String, label: String, opened: bool) -> void:
	var moving: bool = v.game!=null and not Settings.low_motion
	var opening := float(opened)
	if moving:
		if not shutters.has(port) or shutters[port].open!=opened:
			shutters[port] = {"open":opened,"start":v.clock}
		var amount := smoothstep(0.0,.42,v.clock-shutters[port].start)
		opening = amount if opened else 1.0-amount
		if v.phase>0: opening *= 1.0-sin(PI*v.phase)
	var pulse := 0.0
	if moving and deliveries.has(port):
		pulse = 1.0-smoothstep(0.0,.54,v.clock-deliveries[port])
	var body := Color("928596").lerp(Color.WHITE,opening)
	if theme=="factory" and port=="red": body *= Color("ffb58c")
	if theme=="factory" and port=="blue": body *= Color("a9d6ff")
	_light(v,p+Vector2(1,13),128,53,Color("301a21bd"))
	Fit.piece(v,Fit.WINDOWS.find(theme),p-Vector2(0,32),148,0,body)
	Fit.shutter(v,p,opening)
	if opening>0:
		var light := LAMP.lerp(Color("ffb146aa"),_dusk(v))
		for side in [-1,1]:
			_light(v,p+Vector2(side*47,-36),56,56,Color(light,opening*light.a))
	if pulse>0:
		_light(v,p-Vector2(0,16),128,72,Color("ffdc73",pulse*.92))
		Fit.piece(v,Fit.DISH,p-Vector2(0,14+9*(1-pulse)),49,0,Color(Color.WHITE,pulse))
	v._label(p+Vector2(0,-36),label,17,Color("fff4d2"),true)
