extends Control
## 各地图共用厨房的投影和原点。只有天际线根据安全区外的可见范围向外扩展。
const Tea := preload("res://ui/campaign/tea_stage.gd")
const District := preload("res://ui/campaign/district_art.gd")
var district: District
var minutes := 420.0
const HORIZON := Vector2(800,426)
const HALF := Vector2(1152,648)
var day: Texture2D = load(Tea.ROOT+"day.webp")
var night: Texture2D = load(Tea.ROOT+"night.webp")
var hall: Texture2D
var terrace: Texture2D
var foundation: Texture2D
var art: Tea
var dusk := 0.0
var clock := 0.0
var altitude := 0.0


func sync(deck) -> void:
	art = deck.tea
	minutes = Tea.minutes(deck)
	dusk = Tea.twilight(minutes)
	clock = 0.0 if Settings.low_motion else (deck.game.orders.now if deck.game else deck.clock)
	if art.theme=="sky":
		if not hall:
			hall = load(Tea.ROOT+"hall.png")
			terrace = load(Tea.ROOT+"terrace.png")
			foundation = load(Tea.ROOT+"foundation.png")
		var progress: float = deck.motion_phase()
		altitude = Tea.elevation(deck.board,deck.game.next_plan if progress>0 else null,progress)
	else:
		if not district:
			district = District.new(art)
			add_child(district)
		district.sync(deck.board.kind,clock)
	queue_redraw()


func horizon_extent() -> Vector2:
	var screen := get_global_transform().affine_inverse()*Rect2(Vector2.ZERO,ScreenFit.canvas)
	var reach := (screen.position-HORIZON).abs().max((screen.end-HORIZON).abs())
	var factor := maxf(1.0,maxf((reach.x+15)/HALF.x,(reach.y+18)/HALF.y))
	return HALF*factor


func _halo(center: Vector2, radius: float, strength: float) -> void:
	art._light(self,center,radius*2,radius*1.8,Color("ff9738",strength))
	art._light(self,center,radius*.56,radius*.48,Color("ffdb79",strength*1.5))


func _vapor(p: Vector2, extent: Vector2, alpha: float) -> void:
	var tint := Color("ffe3c7").lerp(Color("a4addc"),dusk)
	art._place(self,art.vapor,p,extent,Color(tint,alpha))


func _draw() -> void:
	if not art: return
	var extent := horizon_extent()*2.0
	var horizon := HORIZON+Vector2(0,altitude*11.0)
	if dusk<1.0:
		art._place(self,day,horizon,extent,Color.WHITE.lerp(Tea.sunlight(minutes),.62))
	if dusk>0:
		art._place(self,night,horizon,extent,Color(1,1,1,dusk))
	_vapor(Vector2(810+sin(clock*.072)*391,139),Vector2(770,114),.34)
	if district: return
	var colors := Tea.sunlight(minutes).lerp(Color.WHITE,.12)
	var glow := lerpf(.08,.45,dusk)
	for side in [-1,1]:
		var u: float = clock*.105+side
		var root := Vector2(800+side*495,0)
		# 山腰塔楼被薄雾分隔，远处只保留屋脊和少量窗光。
		var tower := Vector2(800+side*754,201+side*43+altitude*6)
		art._place(self,hall,tower,Vector2(182,258),Color(colors,.75))
		_vapor(tower+Vector2(42*sin(u),57),Vector2(608,192),.9)
		_vapor(Vector2(800+side*284+sin(u)*71,265+cos(u)*8),Vector2(526,147),.69)
		# 两翼外廊、后厅及承重架固定在厨房边缘。移动的是云与浮台。
		var outer := Vector2(800+side*831,494)
		art._place(self,foundation,outer+Vector2(0,98),Vector2(267,351),colors)
		art._place(self,hall,outer,Vector2(330,468),colors)
		art._place(self,terrace,root+Vector2(0,250),Vector2(434,282),colors)
		art._place(self,foundation,root+Vector2(0,732),Vector2(404,296),colors)
		for s in [-1,1]:
			_halo(outer+Vector2(91*s,-1),44,glow)
			_halo(root+Vector2(78*s,787),48,glow)
		for x in [-156,-52,52,156]:
			_halo(root+Vector2(x,221),46,glow*.85)
		_halo(outer+Vector2(0,-102),89,glow*.73)
		_vapor(outer+Vector2(65*sin(u),184),Vector2(551,192),.85)
		_vapor(root+Vector2(sin(u)*82,865+cos(u)*18),Vector2(764,271),.92)
		_vapor(Vector2(800+side*184+sin(u)*65,673+32*altitude),Vector2(563,190),.83)
	# 细小远灯随上升气流飘动，范围在平台以外。
	for i in 18:
		var t := fposmod(clock*.026+i*.38197,1.0)
		var p := Vector2(800+(-1 if i%2 else 1)*(240+(i*137)%730)+sin(t*PI+i)*29,735-t*531)
		var a := sin(t*PI)*(.36+dusk*.42)
		art._light(self,p,26,33,Color("ff973e",a*.7))
		art._light(self,p,8,12,Color("fff397",a))
