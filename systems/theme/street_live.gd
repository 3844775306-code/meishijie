extends Node2D
## 店面、灯笼和招牌由各章全景图提供。天气、窗灯呼吸和树影叠在整条街上。

const W := 1280.0

var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _clouds: Array = []
var _glows: Array = []
var _shadows: Array = []
var _player: Node2D
var _theme: Node
var _chapter := -1
var _sky := -1
var _rain_bounds := Rect2(0, 0, W, 384)
var _splash := 0.0
var _low := false
const STREET_BOTTOM := 378.0
const ORDER_BAND := Rect2(370, 122, 790, 262)


func _ready() -> void:
	_rng.seed = 7
	_player = get_parent().get_node_or_null("Player")
	var tex := _blob_tex()
	_build_clouds(tex)
	_build_shadows(tex)
	_build_glows(tex)
	_theme = get_parent().get_node("Theme")
	ScreenFit.changed.connect(_fit)
	_fit()
	Settings.changed.connect(_dress)
	_dress()


func _fit() -> void:
	_rain_bounds = ScreenFit.world_bounds()
	queue_redraw()


func _dress() -> void:
	_chapter = int(_theme.chapter)
	_sky = int(GameState.life.active_plan.get("sky", 0))
	_low = Settings.low_motion
	for lamp in _glows:
		lamp.node.modulate.a = 0.72 if _chapter == 4 else 0.29
	queue_redraw()


func _process(dt: float) -> void:
	if _chapter != _theme.chapter or _sky != int(GameState.life.active_plan.get("sky", 0)):
		_dress()
	if _low:
		return
	_t += dt
	if _sky == 2:
		_splash += dt
		if _splash >= 1.0 / 20.0:
			_splash = 0
			queue_redraw()

	# 云：缓缓横移，出界绕回
	for c in _clouds:
		var s: Sprite2D = c["node"]
		s.position.x += float(c["v"]) * dt
		if s.position.x > W + 220.0:
			s.position.x = -220.0
		elif s.position.x < -220.0:
			s.position.x = W + 220.0

	# 树影：跟着玩家让位，做出"隔着一层街"的错位感
	var px := 640.0
	if is_instance_valid(_player):
		px = _player.global_position.x
	for sh in _shadows:
		var s2: Sprite2D = sh["node"]
		s2.position.x = float(sh["x"]) - (px - 640.0) * float(sh["k"])

	# 窗灯：各呼吸各的
	for g in _glows:
		var s3: Sprite2D = g["node"]
		var a: float = 0.30 + 0.45 * (0.5 + 0.5 * sin(_t * float(g["sp"]) + float(g["ph"])))
		s3.modulate.a = a * (1.20 if _chapter == 4 else 0.66)


## 一张"软圆"：中心实、往外透明，用来当云、树影、灯晕的地基。
## 逐像素画一张 64×64 的小图（平方衰减当软边），比靠渐变纹理稳，缩放后一样软。
func _blob_tex() -> Texture2D:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var half := n * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - half, y + 0.5 - half).length() / half
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a * 2.2, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _build_clouds(tex: Texture2D) -> void:
	for i in 4:
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = true
		s.scale = Vector2(_rng.randf_range(3.0, 4.2), _rng.randf_range(0.55, 0.80))
		s.position = Vector2(_rng.randf_range(-100.0, W), _rng.randf_range(324.0, 366.0))
		s.modulate = Color(0.52, 0.46, 0.40, _rng.randf_range(0.38, 0.50))
		add_child(s)
		_clouds.append({"node": s, "v": _rng.randf_range(3.5, 8.0)})


func _build_shadows(tex: Texture2D) -> void:
	# 街对面两团树影：压在街景下半部，颜色比街景暗一档才像"影子"
	for i in 2:
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = true
		s.scale = Vector2(_rng.randf_range(2.2, 3.0), _rng.randf_range(1.1, 1.5))
		var x := 220.0 if i == 0 else 1010.0
		s.position = Vector2(x, _rng.randf_range(276.0, 318.0))
		s.modulate = Color(0.14, 0.22, 0.16, 0.62)
		add_child(s)
		_shadows.append({"node": s, "x": x, "k": 0.05 + 0.02 * float(i)})


func _build_glows(tex: Texture2D) -> void:
	# 窗里的灯：散布在屋檐一带，各有一个自己的呼吸节奏
	for i in 6:
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = true
		s.scale = Vector2.ONE * _rng.randf_range(0.20, 0.34)
		s.position = Vector2(_rng.randf_range(60.0, W - 60.0), _rng.randf_range(51.0, 144.0))
		s.modulate = Color(1.0, 0.86, 0.52, 0.45)
		add_child(s)
		_glows.append({"node": s, "sp": _rng.randf_range(0.9, 2.0), "ph": _rng.randf_range(0.0, 6.28)})


func _draw() -> void:
	# 天气滤色覆盖整条街，包括两侧新店面。
	var street := Rect2(_rain_bounds.position.x, 0, _rain_bounds.size.x, STREET_BOTTOM)
	if _sky == 2:
		draw_rect(street, Color("173a5855"))
	elif _sky == 3:
		draw_rect(street, Color("ffb66a24"))
	elif _sky == 4:
		draw_rect(street, Color("aec9e02b"))
	if _sky == 2:
		_rain()


func rain_line(i: int) -> Rect2:
	var phase := _t if not _low else 0.0
	var x := _rain_bounds.position.x + fposmod(i * 0.618034, 1.0) * (_rain_bounds.size.x - 10) + 8
	var limit := 110.0 if x >= ORDER_BAND.position.x and x <= ORDER_BAND.end.x + 8 else STREET_BOTTOM
	var speed := 224.0 + fmod(37.0 * i, 90.0)
	var y := fposmod(i * 67.49 + phase * speed, limit - 20.0)
	return Rect2(x - 5, y, 5, 9 + i % 11)


func _rain() -> void:
	for i in ceili((48 if _low else 107) * _rain_bounds.size.x / W):
		var line := rain_line(i)
		draw_line(Vector2(line.end.x, line.position.y), Vector2(line.position.x, line.end.y), Color("d9f5ff94"), 1.5, true)
	for i in 8:
		var x := 34 + (i * 79) % 288 if i < 5 else 1190 + (i * 61) % 64
		var age := fposmod(_t * 1.3 + i * 0.34, 1.0) if not _low else 0.55
		draw_set_transform(Vector2(x, 313 + i % 4 * 15), 0.0, Vector2(1, 0.32))
		draw_arc(Vector2.ZERO, 6 + age * 14, 0, TAU, 18, Color(0.80, 0.94, 1, (1.0 - age) * 0.8), 2.5)
	draw_set_transform(Vector2.ZERO)
