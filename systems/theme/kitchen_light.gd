extends Node2D
## 厨房光（第 46 轮 ④）
##
## 街景自带落日金光，厨房原本却是平涂的奶油色，上下半屏像两个时辰。这里补两层：
##   Wash  —— 从街景那条接缝往下渗的一层暖调，把厨房染成同一个黄昏；
##   Shaft —— 从街景那一侧斜打进厨房的一道光带（加法混合，真"发光"而不是糊一层橘色）。
## 夜市（第四章）反过来：整间压暗、色调偏暖暗，五盏灯的光池开大三倍。
##
## 全部现场生成渐变，不新增任何素材；也不动任何玩法数值。

const NIGHT_CHAPTER := 4
const TINT_DAY := Color(0.94, 0.92, 0.88)
const TINT_NIGHT := Color(0.74, 0.69, 0.72)
const LAMP_ENERGY_NIGHT := 3.00
const LAMP_SCALE_NIGHT := 2.60
const WARM := Color(1.0, 0.80, 0.50)
const NIGHT_WARM := Color(1.0, 0.72, 0.44)
## 打烊后的夜：比夜市更沉，偏蓝一点，白天的暖调必须退干净
const CLOSING_TINT := Color(0.50, 0.45, 0.55)

signal lights_out

var _wash: Sprite2D
var _shaft: Sprite2D
var _night: CanvasModulate
var _lamps: Array = []
var _lamp_base: Array = []          # [Vector2(energy, texture_scale)]
var _is_night := false
var _theme: Node
var _last_chapter := -1


func _ready() -> void:
	var main := get_parent()
	_theme = main.get_node_or_null("Theme")
	_night = main.get_node_or_null("Night") as CanvasModulate
	var lights := main.get_node_or_null("Lights")
	if lights:
		for c in lights.get_children():
			if c is PointLight2D:
				_lamps.append(c)
				_lamp_base.append(Vector2(c.energy, c.texture_scale))
	_build_wash()
	_build_shaft()
	ScreenFit.changed.connect(_fit_wash)
	_fit_wash()
	var ch := 1
	if _theme and "chapter" in _theme:
		ch = int(_theme.chapter)
	_last_chapter = ch
	apply_night(ch == NIGHT_CHAPTER)


func _fit_wash() -> void:
	var bounds := ScreenFit.world_bounds()
	_wash.position.x = bounds.position.x
	_wash.scale.x = bounds.size.x / _wash.texture.get_width()


func _process(_d: float) -> void:
	# 换章由 Theme 自己 apply，这边只跟着章号走，免得踩 deferred 挂节点的时序
	if _theme and "chapter" in _theme:
		var ch := int(_theme.chapter)
		if ch != _last_chapter:
			_last_chapter = ch
			apply_night(ch == NIGHT_CHAPTER)


## 昼夜总开关：夜市压暗厨房 + 灯池开大 + 光带换冷色
func apply_night(night: bool) -> void:
	_is_night = night
	if _night:
		_night.color = TINT_NIGHT if night else TINT_DAY
	for i in _lamps.size():
		var l: PointLight2D = _lamps[i]
		var b: Vector2 = _lamp_base[i]
		l.energy = b.x * (LAMP_ENERGY_NIGHT if night else 1.0)
		l.texture_scale = b.y * (LAMP_SCALE_NIGHT if night else 1.0)
	if _wash:
		_wash.modulate = Color(NIGHT_WARM.r, NIGHT_WARM.g, NIGHT_WARM.b, 0.88) if night else Color(1, 1, 1, 1)
	if _shaft:
		_shaft.modulate = Color(NIGHT_WARM.r, NIGHT_WARM.g, NIGHT_WARM.b, 0.06) if night else Color(1, 1, 1, 1)


## 打烊：街景和厨房一起沉进夜色，五盏柜台灯一盏一盏灭掉，暖光慢慢退干净。
## 结算卡挂着的时候整棵树是暂停的，所以这层（连同它的 tween）得自己动。
func closing() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if Settings.low_motion:
		if _night:
			_night.color = CLOSING_TINT
		for light in _lamps:
			light.energy = 0.0
		for sprite in [_wash, _shaft]:
			if sprite:
				sprite.modulate.a = 0.0
		lights_out.emit()
		return
	var tw := create_tween()
	if _night:
		tw.tween_property(_night, "color", CLOSING_TINT, 1.30)
	for i in _lamps.size():
		var l: PointLight2D = _lamps[i]
		tw.tween_interval(0.16)
		tw.tween_property(l, "energy", 0.0, 0.26)
	tw.tween_callback(func(): lights_out.emit())
	var fade := create_tween()
	fade.set_parallel(true)
	if _wash:
		fade.tween_property(_wash, "modulate:a", 0.0, 1.60)
	if _shaft:
		fade.tween_property(_shaft, "modulate:a", 0.0, 1.60)


func _add_mat() -> CanvasItemMaterial:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return m


## 厨房暖调：只在街景那条接缝（y=384）以下才起来，street 区不动，往下慢慢收
func _build_wash() -> void:
	var g := Gradient.new()
	# 接缝在整幅 960 里的位置是 384/960 = 0.40，暖调从那儿起
	g.offsets = PackedFloat32Array([0.0, 0.40, 0.46, 0.76, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 0.0),
		Color(1, 1, 1, 0.0),
		Color(1, 1, 1, 0.12),
		Color(1, 1, 1, 0.09),
		Color(1, 1, 1, 0.04),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 64
	t.height = 64
	t.fill = GradientTexture2D.FILL_LINEAR
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	_wash = Sprite2D.new()
	_wash.name = "Wash"
	_wash.texture = t
	_wash.centered = false
	_wash.scale = Vector2(20, 15)          # 64×20 = 1280，64×15 = 960
	_wash.modulate = WARM if not _is_night else Color(NIGHT_WARM.r, NIGHT_WARM.g, NIGHT_WARM.b, 0.62)
	_wash.z_index = 95
	add_child(_wash)


## 从街景那一侧（右上）斜插进厨房的一道光带：径向渐变，四边都软，不会切出硬边
func _build_shaft() -> void:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 0.055),
		Color(1, 1, 1, 0.035),
		Color(1, 1, 1, 0.0),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	_shaft = Sprite2D.new()
	_shaft.name = "Shaft"
	_shaft.texture = t
	_shaft.position = Vector2(600, 598)
	_shaft.scale = Vector2(5.6, 4.2)        # 1434 × 537，椭圆形柔光
	_shaft.rotation = deg_to_rad(-14.0)
	_shaft.modulate = WARM
	_shaft.z_index = 94
	_shaft.material = _add_mat()
	add_child(_shaft)



