extends RefCounted
## 图集由 tools/atelier/fixtures.cjs 从厨房相同的镜头烘焙。每格四边保留透明间隙。
const SHEET := preload("res://assets/textures/campaign/fittings/fixtures.webp")
const WINDOWS := ["yard","street","river","lotus","market","train","carousel","clockwork","factory","snow","bamboo","sky"]
enum { SHUTTER=12, LANTERN, FLOWERS, SCREEN, RAIL, SIDE, POST }
enum { ICE=28, ROPE, TIMBER, STEPS, LILY, JADE, AMBER, ENGINE, GATE, HINGE, WHEEL, BUMPER,
	BELT, RING, BRIDGE, TRACK, ROTOR, PEDAL, STATION, DISH, PIPE, BASKET, CABLE, PISTON,
	GRILLE, LIGHT, ROLLER, SOCKET, GEAR }


static func piece(v, id: int, p: Vector2, span: float, angle := 0.0, tint := Color.WHITE, stretch := Vector2.ONE) -> void:
	var size := stretch.abs()*span
	var transform := angle!=0.0 or stretch.x<0
	var src := Rect2(id%8*256,id/8*256,256,256)
	if transform:
		v.draw_set_transform(p,angle,stretch.sign())
		p = Vector2.ZERO
	v.draw_texture_rect_region(SHEET,Rect2(p-size*.5,size),src,v.fixture_light*tint)
	if transform: v.draw_set_transform(Vector2.ZERO)


static func rail_style(theme: String) -> int:
	if theme in ["lotus","market","bamboo"]: return 9
	if theme in ["clockwork","train","factory"]: return 6
	if theme in ["river","snow","carousel"]: return 3
	return 0


static func railing(v, p: Vector2, normal: Vector2, style: int, alpha: float) -> void:
	var mid: Vector2 = p+normal*v.CELL*.5
	var half: Vector2 = Vector2(normal.y,normal.x)*v.CELL*.5
	var tint := Color(Color.WHITE,alpha)
	var shift := Vector2(0,-7)
	if v.tea:
		v.tea._light(v,mid+Vector2(3,3),84 if normal.y else 22,21 if normal.y else 77,Color("482221",.52*alpha))
	piece(v,style+(RAIL if normal.y else SIDE),mid+shift,88,0,tint)
	for sign_x in [-1,1]:
		var corner: Vector2 = mid+half*sign_x
		if v.rail_posts.has(corner): continue
		v.rail_posts[corner] = true
		piece(v,style+POST,corner-Vector2(0,8),40,0,tint)


static func strip(v, id: int, a: Vector2, b: Vector2, span: float, width: float) -> void:
	var length := a.distance_to(b)
	var n := maxi(1,ceili(length/width))
	var angle := a.angle_to_point(b)
	for i in n:
		piece(v,id,a.lerp(b,(i+.5)/n),span,angle,Color.WHITE,Vector2((length/n+1)/width,1))


static func gear(v, p: Vector2, angle: float, size: float) -> void:
	var frame := posmod(roundi(angle*64.0/PI),8)
	if v.tea: v.tea._light(v,p+Vector2(5,11),size*1.09,size*.89,Color("3b2018c9"))
	piece(v,GEAR+frame,p-Vector2(0,5*size/244),size)


static func shutter(v, p: Vector2, opening: float) -> void:
	# 向上卷进檐下，保持木板厚度。覆盖接餐台上方的窗口。
	var drop := 1.0-opening
	if drop<.001: return
	var src := Rect2(4*256+5,256+188-120*drop,246,120*drop)
	v.draw_texture_rect_region(SHEET,Rect2(p+Vector2(-36,-27),Vector2(72,30*drop)),src,v.fixture_light)
