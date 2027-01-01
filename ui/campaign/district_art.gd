extends Node2D
## 局内世界坐标。背景及动态零件均在所有可走地板、顾客和触控层之下。
const Tea := preload("res://ui/campaign/tea_stage.gd")
const CENTER := Vector2(800,426)
const HALF := Vector2(1080,550)
var art: Tea
var image: Texture2D
var t := 0.0
var travel := 0.0
var last_tick := 0.0


func _init(style: Tea) -> void:
	art = style
	image = load(Tea.DISTRICTS+style.theme+".webp")


func sync(kind: String, clock: float) -> void:
	t = clock
	# 列车到站后保留最后的位置，避免树木突然回跳。
	if kind!="stop": travel += maxf(0,t-last_tick)
	last_tick = t
	queue_redraw()


func _halo(p: Vector2, radius: float, strength: float) -> void:
	art._light(self,p,radius*2,radius*1.8,Color("ff9738",strength))
	art._light(self,p,radius*.56,radius*.48,Color("ffdb79",strength*1.5))


func _vapor(p: Vector2, extent: Vector2, alpha: float) -> void:
	var tint := Color("ffe3c7").lerp(Color("a4addc"),get_parent().dusk)
	art._place(self,art.vapor,p,extent,Color(tint,alpha))


func _steam(base: Vector2, drift: float) -> void:
	for i in 4:
		var u := fposmod(t*.25+i*.25,1.0)
		_vapor(base+Vector2(drift*u+sin(u*6)*9,-117*u),Vector2(80,50)*(1+u),.68*sin(PI*u))


func _drift(color: Color, snow := false) -> void:
	for i in (92 if snow else 38):
		var u := fposmod(t*(.043+.006*(i%5))+i*.618,1.0)
		var p := Vector2(-240+posmod(i*419,2080)+sin(i+8*u)*36+90*u,u*1190-160)
		if snow:
			draw_circle(p,1.6+i%3,Color(color,.77*sin(u*PI)),true,-1,true)
		else:
			var d := Vector2.from_angle(i+11*u)*(3+i%5)
			draw_line(p-d,p+d,Color(color,.86*sin(u*PI)),3.8,true)


func _water(light: Color) -> void:
	for i in 22:
		var u := fposmod(t*.32+i*.37,1.0)
		var p := Vector2(800+(1 if i%2 else -1)*(545+posmod(83*i,478)),311+posmod(i*101,545))
		draw_set_transform(p,0,Vector2(1,.32))
		draw_arc(Vector2.ZERO,9+u*39,0,TAU,28,Color(light,.52*sin(PI*u)),2,true)
		draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	var v = get_parent()
	var minutes: float = v.minutes
	var light := Tea.sunlight(minutes)
	var tint := light.lerp(Color.WHITE,.12)
	var glow: float = .06+v.dusk*.51
	# 超宽屏只向外扩展布景，厨房保持相同尺度。动态配件使用同一变换。
	var frame: Rect2 = v.get_global_transform().affine_inverse()*Rect2(Vector2.ZERO,ScreenFit.canvas)
	var span := (frame.position-CENTER).abs().max((frame.end-CENTER).abs())
	var zoom := maxf(1,maxf(span.x/HALF.x,span.y/HALF.y))
	position = CENTER*(1-zoom)
	scale = Vector2.ONE*zoom
	if art.theme=="train":
		var shift := fposmod(travel*56,HALF.x*2)
		for x in [-shift,HALF.x*2-shift]:
			art._place(self,image,CENTER+Vector2(x,0),HALF*2,tint)
	else:
		art._place(self,image,CENTER,HALF*2,tint)
	if art.theme in ["yard","river","lotus","market","bamboo"]: _water(tint)
	match art.theme:
		"yard": _drift(Color("ffad46"))
		"street":
			for x in [260,910,1300]: _steam(Vector2(x,222),38)
		"river","market":
			var direction := 1 if art.theme=="river" else -1
			var x := 800+direction*(fposmod(t*41,2410)-1205)
			var p := Vector2(x,775+5*sin(t*1.7))
			_vapor(p-Vector2(102*direction,-21),Vector2(146,27),.56)
			art.prop(self,1,p,Vector2(254,127),.033*sin(t),tint)
			_halo(p-Vector2(0,14),56,glow)
		"lotus":
			for i in 23:
				var p := Vector2(-120+i*84+10*sin(i+t*.7),771+sin(i*2.3)*49+5*cos(t+i))
				art.prop(self,2,p,Vector2(149,75),.13*sin(t*.6+i),tint)
				_halo(p+Vector2(14*sin(t+i),-23+9*sin(i+t)),17,glow*(1+.33*sin(t*2+i)))
		"train":
			_steam(Vector2(1485,222),-184)
		"carousel":
			_drift(Color("ffc5cb"))
			for i in 17:
				var x := fposmod(i*132+t*36,2244)-322
				art.prop(self,5,Vector2(x,781),Vector2(173,86),0,tint)
		"clockwork","factory":
			var fan := art.theme=="factory"
			for s in [-1,1]:
				for j in 4:
					var p := Vector2(800+s*(739+20*(j%2)),281+j*139)
					var spin: float = s*t*(1.05 if fan else (.32 if j%2 else -.32))
					art.prop(self,4 if fan else 0,p,Vector2(250,125) if fan else Vector2(325,163),spin,tint)
					_halo(p,40,glow*.73)
				if fan: _steam(Vector2(800+616*s,171),45)
		"snow":
			_drift(Color.WHITE,true)
			for s in [-1,1]: _steam(Vector2(800+s*324,144),46)
		"bamboo":
			_drift(Color("c7d968"))
			for s in [-1,1]:
				_vapor(Vector2(800+s*538+43*sin(t*.45),807),Vector2(545,107),.68)
	if art.theme!="train":
		for s in [-1,1]:
			for j in 4:
				var p := Vector2(800+s*(143+j*211),195+24*sin(j*2))
				var angle := .12*sin(t*1.85+j*2+s)
				p.x += 33*angle
				art.prop(self,3,p,Vector2(160,80),angle,tint.lerp(Color("fff7bd"),v.dusk))
				_halo(p,79,glow)
	draw_set_transform(Vector2.ZERO)
