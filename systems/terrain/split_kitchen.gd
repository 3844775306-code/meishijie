extends Node2D
## 厨房地形：中间立一列「柜台」（和场景里的岛台同一张贴图、同一格宽），
## 把整间厨房竖着切成左右两半。
##
## 单人：走道的唯一通路是门洞——人走进门洞那一格就直接被送到对面；
## 联机每天分区，隔墙投掷或两人同时踩圆盘临时开门。单机只在每五天的分区日启用。
##
## 坐标全部落在 64 网格上，柜台格心 x=608，左右边界 576..640，门洞是第 8 排那一格。

const CELL := 64.0
const WALL_COL := KitchenPlan.DIVIDER             ## 隔断占第 9 列（格心 608，砖缝 576..640）
const WALL_CX := 608.0          ## 这一列柜台的格心
const WALL_X := 640.0           ## 分界线 = 这一列的右边缘（也是左右两半分色的位置）
const WALL_TOP := 448.0         ## 上排柜台的下沿（第 7 排顶）
const WALL_BOT := 896.0         ## 下排柜台的上沿
const GATE_ROW := KitchenPlan.PORTAL_ROW             ## 门洞 = 第 8 排那一格
const GATE_Y0 := 512.0          ## 门洞上沿
const GATE_Y1 := 576.0          ## 门洞下沿
const SPLIT_EVERY := 5          ## 生涯每 N 天来一次「分区日」

const BLOCK_SIDE := preload("res://assets/textures/clay/blockside_ch1.png")

const SEAM := Color(0.30, 0.19, 0.10, 0.16)
const EDGE := Color(0.28, 0.17, 0.09, 0.55)
const GLOW := Color(0.72, 0.68, 1.0)
const MINT := Color(0.62, 0.83, 0.73)
const MINT_DARK := Color(0.42, 0.64, 0.55)

var active := false              ## 这一局到底有没有这道隔断
var sealed := false              ## 有隔断、且门洞封死（联机）
var _player: Node2D = null
var _glow: Panel
var _light: PointLight2D
var _sign: Label
var _shutter: Panel
var _shape: CollisionShape2D
var _wall_nodes: Array[CanvasItem] = []
var _counter_sprites: Array[Sprite2D] = []
var _counter_tex: Texture2D = BLOCK_SIDE      ## 章节主题会换成当章的木料/石板
var _gate_nodes: Array[CanvasItem] = []
var _tints: Array[ColorRect] = []
var _cooldown := 0.0
var _t := 0.0
var _flash: ColorRect
var _debug_seal := false        ## 截图用：没真的联机也能看卷闸长什么样
var _force_active := -1         ## 截图/测试用：-1 自动，0 强制无隔断，1 强制有


func _ready() -> void:
	z_index = 2
	_player = get_parent().get_node_or_null("Player")
	_build_floor_tint.call_deferred()
	_build_wall()
	_build_gate()
	_build_flash()
	refresh_mode()


var gate_override := false


func coop_open(allowed: bool) -> void:
	if gate_override != allowed:
		gate_override = allowed
		refresh_mode()


func is_sealed() -> bool:
	return sealed


func is_active() -> bool:
	return active


## 生涯每第 SPLIT_EVERY 天（第 5/10/15… 天）是「分区日」；day_index 就是天数本身
static func is_split_day(day_index: int) -> bool:
	return maxi(day_index, 1) % SPLIT_EVERY == 0


func day_label() -> String:
	return "第 %d 天 · 厨房分区" % GameState.day_index


## 这一局该不该有隔断：联机必有，单机只在分区日（每 5 天一次）
func _desired_active() -> bool:
	if RunMode.challenge.trip>=0: return false
	if _force_active >= 0:
		return _force_active == 1
	if Net.is_online():
		return true
	return is_split_day(GameState.day_index)


## 联机状态 / 玩法 / 天数都可能在进场景之后才定，所以对外留一个重算入口
func refresh_mode() -> void:
	active = _desired_active()
	sealed = active and (_debug_seal or (Net.is_online() and not gate_override))
	_sync_visuals()


func _sync_visuals() -> void:
	# 横岛与这列竖柜交叉的那一格：竖柜立起来才让位，收起来要跟旁边一样露柜门
	var islands := get_parent().get_node_or_null("Islands")
	if islands and islands.has_method("set_split_active"):
		islands.set_split_active(active)
	for n in _wall_nodes:
		if is_instance_valid(n):
			n.visible = active
	for n in _gate_nodes:
		if is_instance_valid(n):
			n.visible = active
	for t in _tints:
		if is_instance_valid(t):
			t.visible = active
	if _shape:
		_shape.disabled = not active
	if _glow:
		_glow.visible = active and not sealed
	if _light:
		_light.visible = active and not sealed
	if _shutter:
		_shutter.visible = active and sealed
	if _sign:
		_sign.visible = active
		_sign.text = "同时踩亮两侧圆盘开门" if sealed and Net.is_online() else "卷闸落下 · 只能投掷传物" if sealed else "传送门"
		_sign.add_theme_color_override("font_color",
			Color(0.72, 0.20, 0.16) if sealed else Color(0.36, 0.26, 0.52))


## 截图 / 测试用：不真的开房也能切到「卷闸」外观
func debug_seal(on: bool) -> void:
	_debug_seal = on
	refresh_mode()


## 截图 / 测试用：强行开关这道隔断（-1 = 回到自动）
func debug_force(on: int) -> void:
	_force_active = on
	refresh_mode()


func gate_center() -> Vector2:
	return Vector2(WALL_CX, (GATE_Y0 + GATE_Y1) * 0.5)


# ---------------------------------------------------------------- 每帧：门的呼吸 + 传送

func _process(delta: float) -> void:
	_t += delta
	_cooldown = maxf(_cooldown - delta, 0.0)
	if _glow and _glow.visible:
		_glow.modulate.a = 0.62 + sin(_t * 3.2) * 0.18
	# 联机可能中途开/断（回主菜单、房主掉线）：门的样子跟着走
	if _desired_active() != active or (active and sealed != (_debug_seal or (Net.is_online() and not gate_override))):
		refresh_mode()
	if not active or sealed:
		return
	try_portal()


## 人站进门洞那一格就送过去；返回 true 表示这一帧真传送了
func try_portal() -> bool:
	if not active or sealed or _cooldown > 0.0:
		return false
	if _player == null or not is_instance_valid(_player):
		return false
	var p: Vector2 = _player.global_position
	# 门洞就是那一整格：站在它左右的格子里、贴到墙面上就算"走进门了"
	if p.x < WALL_CX - 56.0 or p.x > WALL_CX + 56.0:
		return false
	if p.y < GATE_Y0 - 8.0 or p.y > GATE_Y1 + 8.0:
		return false
	# 沿墙转弯时几像素惯性就能碰到门洞，只有明确朝门内走才穿过去。
	var intent: Vector2 = _player.move_intent()
	if intent.x * signf(WALL_CX - p.x) < maxf(0.12, absf(intent.y) * 0.5):
		return false
	_teleport()
	return true


func _teleport() -> void:
	var p: Vector2 = _player.global_position
	# 直接落到对面那一格的格心（左右都是 64 网格上的格子中心）
	var dest := Vector2(WALL_CX + 64.0 if p.x < WALL_CX else WALL_CX - 64.0,
		(GATE_Y0 + GATE_Y1) * 0.5)
	if _player is CharacterBody2D:
		_player.velocity = Vector2.ZERO
	_player.global_position = dest
	_cooldown = 0.6
	Sfx.play(&"ui", -4.0, 1.62)
	Sfx.play(&"step", -12.0, 1.35)
	_pulse_flash()
	EventBus.toast.emit("穿过传送门 → 到另外半边")


# ---------------------------------------------------------------- 地面：左右两半各自的底色

## 两半地板各铺一层极淡的色，一眼就能看出"这边 / 那边"（压在 Islands 下面，不盖方块）
func _build_floor_tint() -> void:
	var main := get_parent()
	if not is_inside_tree() or main == null or is_queued_for_deletion():
		return
	var tints := [
		[Vector2(0, WALL_TOP), Color(1.0, 0.82, 0.56, 0.055)],
		[Vector2(WALL_X, WALL_TOP), Color(0.62, 0.80, 1.0, 0.055)],
	]
	for t in tints:
		var r := ColorRect.new()
		r.name = "HalfTint"
		r.color = t[1]
		r.position = t[0]
		r.size = Vector2(WALL_X, WALL_BOT - WALL_TOP)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tints.append(r)
		r.visible = active
		main.add_child(r)
		main.move_child(r, 1)   # 夹在 Floor 和 Islands 之间


# ---------------------------------------------------------------- 隔断本体：一列柜台

func _build_wall() -> void:
	# 一整条实体：柜台的碰撞和场景里的岛台一样，占满一格宽（门洞也一起挡住，
	# 人要"走进去"必须靠传送，双人干脆走不了）
	var body := StaticBody2D.new()
	body.name = "Wall"
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector2(WALL_CX, (WALL_TOP + WALL_BOT) * 0.5)
	_shape = CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(CELL, WALL_BOT - WALL_TOP)
	_shape.shape = rect
	body.add_child(_shape)
	add_child(body)

	# 三段柜台：门洞上面一格、门洞下面一格，隔过中岛那一排再往下一整段
	_counter_run(WALL_TOP, GATE_Y0)
	_counter_run(GATE_Y1, 640.0)
	_counter_run(704.0, WALL_BOT)

	# 左右各一层柔和投影：人从两边看这列柜台，两边都得立得住
	for sgn in [1.0, -1.0]:
		var sh := Sprite2D.new()
		sh.name = "WallShadow" if sgn > 0.0 else "WallShadowL"
		sh.texture = _side_shadow()
		sh.flip_h = sgn < 0.0
		sh.position = Vector2(WALL_CX + sgn * (CELL * 0.5 + 7.0),
			(WALL_TOP + WALL_BOT) * 0.5)
		sh.scale = Vector2(0.14, (WALL_BOT - WALL_TOP) / 128.0)
		add_child(sh)
		_wall_nodes.append(sh)


## 一格一格的柜台，贴图与侧列柜台完全相同（纯木台面 + 每格一道接缝）
## 中间这一列同样不该看到柜体侧面：全部用无立面的木台面，只靠接缝和压边分层
func _counter_run(y0: float, y1: float) -> void:
	var y := y0
	var first := true
	while y < y1 - 0.5:
		var s := Sprite2D.new()
		s.name = "Counter"
		s.texture = _counter_tex
		s.position = Vector2(WALL_CX, y + CELL * 0.5)
		add_child(s)
		_wall_nodes.append(s)
		_counter_sprites.append(s)

		if not first:
			var seam := ColorRect.new()
			seam.name = "Seam"
			seam.color = SEAM
			seam.position = Vector2(WALL_CX - CELL * 0.5, y)
			seam.size = Vector2(CELL, 2.0)
			seam.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(seam)
			_wall_nodes.append(seam)
		first = false
		y += CELL

	# 左右两侧各一条渐变侧立面：这一列是人从两边看的柜体，两边都得有厚度，
	# 靠外缘压深、往里渐隐，台面才像一块立起来的板子。
	for axis in [0, 1]:
		var band := Sprite2D.new()
		band.name = "SideBand"
		band.texture = _side_band(axis == 1)
		band.centered = false
		band.position = Vector2(WALL_CX - CELL * 0.5, y0)
		band.scale = Vector2(1.0, (y1 - y0) / 128.0)
		add_child(band)
		_wall_nodes.append(band)

	# 两侧各一条压边，柜台边缘才利落
	for dx in [-CELL * 0.5 + 1.0, CELL * 0.5 - 2.0]:
		var e := ColorRect.new()
		e.name = "Edge"
		e.color = EDGE
		e.position = Vector2(WALL_CX + dx, y0)
		e.size = Vector2(2.0, y1 - y0)
		e.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(e)
		_wall_nodes.append(e)


## 章节主题要给柜台换色时调这个（和 Islands 的方块同一个色）
func set_counter_tint(c: Color) -> void:
	for s in _counter_sprites:
		if is_instance_valid(s):
			s.modulate = c


## 章节主题要换柜台贴图（每章一套木料/石板）时调这个
func set_counter_texture(t: Texture2D) -> void:
	if t == null:
		return
	_counter_tex = t
	for s in _counter_sprites:
		if is_instance_valid(s):
			s.texture = _counter_tex


# ---------------------------------------------------------------- 门洞 / 传送门 / 卷闸

func _build_gate() -> void:
	# 门洞上下两条门框线：看起来是"柜台中间断开一格"
	for gy in [GATE_Y0, GATE_Y1]:
		var fr := ColorRect.new()
		fr.name = "GateFrame"
		fr.color = EDGE
		fr.position = Vector2(WALL_CX - CELL * 0.5, gy - 3.0 if gy > GATE_Y0 else gy)
		fr.size = Vector2(CELL, 3.0)
		fr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(fr)
		_gate_nodes.append(fr)

	# 门里的那层光幕（单人可见）：一条紫色光帘，从地面一直顶到柜台面
	_glow = Panel.new()
	_glow.name = "Glow"
	_glow.position = Vector2(WALL_CX - 21.0, GATE_Y0 + 7.0)
	_glow.size = Vector2(42.0, GATE_Y1 - GATE_Y0 - 14.0)
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gsb := _flat(Color(0.58, 0.47, 0.98, 0.70), 13)
	gsb.border_width_left = 2
	gsb.border_width_right = 2
	gsb.border_color = Color(0.90, 0.86, 1.0, 0.85)
	_glow.add_theme_stylebox_override("panel", gsb)
	add_child(_glow)
	# 光帘中间一条更亮的心
	var core := Panel.new()
	core.name = "GlowCore"
	core.position = Vector2(11.0, 5.0)
	core.size = Vector2(20.0, GATE_Y1 - GATE_Y0 - 24.0)
	core.mouse_filter = Control.MOUSE_FILTER_IGNORE
	core.add_theme_stylebox_override("panel", _flat(Color(0.96, 0.93, 1.0, 0.6), 9))
	_glow.add_child(core)
	_gate_nodes.append(_glow)

	# 门边一盏淡紫色的灯，站在远处也能看见"那儿有个门"
	_light = PointLight2D.new()
	_light.name = "GateLight"
	_light.position = gate_center()
	_light.color = Color(0.86, 0.82, 1.0, 1.0)
	_light.energy = 0.3
	_light.texture = _radial(256)
	_light.texture_scale = 2.6
	add_child(_light)

	# 卷闸（联机可见）：薄荷绿的闸片把门洞整个放下来
	_shutter = Panel.new()
	_shutter.name = "Shutter"
	_shutter.position = Vector2(WALL_CX - 28.0, GATE_Y0 + 4.0)
	_shutter.size = Vector2(56.0, GATE_Y1 - GATE_Y0 - 8.0)
	_shutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ssb := _flat(Color(0.55, 0.74, 0.66), 4)
	ssb.border_width_left = 2
	ssb.border_width_right = 2
	ssb.border_width_top = 3
	ssb.border_width_bottom = 3
	ssb.border_color = MINT_DARK
	_shutter.add_theme_stylebox_override("panel", ssb)
	add_child(_shutter)
	_gate_nodes.append(_shutter)
	for i in 4:
		var slat := ColorRect.new()
		slat.name = "Slat%d" % i
		slat.color = Color(MINT_DARK, 0.45)
		slat.size = Vector2(52.0, 2.0)
		slat.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shutter.add_child(slat)
		slat.position = Vector2(2.0, 10.0 + float(i) * 12.0)

	_sign = Label.new()
	_sign.name = "Sign"
	_sign.position = Vector2(WALL_CX - 110.0, GATE_Y0 - 44.0)
	_sign.size = Vector2(220.0, 22.0)
	_sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sign.text = "传送门"
	_sign.add_theme_font_size_override("font_size", 13)
	_sign.add_theme_color_override("font_color", Color(0.36, 0.26, 0.52))
	_sign.add_theme_color_override("font_outline_color", Color(1.0, 0.99, 0.94, 0.95))
	_sign.add_theme_constant_override("outline_size", 5)
	add_child(_sign)
	_gate_nodes.append(_sign)


# ---------------------------------------------------------------- 传送的白闪

func _build_flash() -> void:
	var layer := CanvasLayer.new()
	layer.name = "SplitFlash"
	layer.layer = 95
	add_child(layer)
	_flash = ColorRect.new()
	_flash.name = "Flash"
	_flash.color = Color(0.94, 0.92, 1.0, 0.0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_flash)


func _pulse_flash() -> void:
	if _flash == null:
		return
	_flash.color = Color(0.94, 0.92, 1.0, 0.0)
	var tw := create_tween()
	tw.tween_property(_flash, "color:a", 0.55, 0.06)
	tw.tween_property(_flash, "color:a", 0.0, 0.24)


# ---------------------------------------------------------------- 小工具

func _flat(c: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	return sb


func _side_band(flip: bool) -> GradientTexture2D:
	# 只在靠外缘约 16px 内收边，别往格子中间铺 —— 铺满整格会把整条柜台压成一片暗褐色，
	# 和旁边横岛台面就对不上色了。
	var offs := [0.0, 0.10, 0.20, 0.30, 1.0]
	var cols := [
		Color(0.16, 0.09, 0.04, 0.46),
		Color(0.16, 0.09, 0.04, 0.30),
		Color(0.16, 0.09, 0.04, 0.10),
		Color(0.16, 0.09, 0.04, 0.0),
		Color(0.16, 0.09, 0.04, 0.0),
	]
	if flip:
		for i in range(offs.size()):
			offs[i] = 1.0 - float(offs[i])
		offs.reverse()
		cols.reverse()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offs)
	g.colors = PackedColorArray(cols)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 64
	t.height = 128
	t.fill = GradientTexture2D.FILL_LINEAR
	t.fill_from = Vector2(0.0, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func _side_shadow() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([
		Color(0.22, 0.13, 0.06, 0.26), Color(0.22, 0.13, 0.06, 0.10), Color(0.22, 0.13, 0.06, 0.0)
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill = GradientTexture2D.FILL_LINEAR
	t.fill_from = Vector2(0.0, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


func _radial(size: int) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 1), Color(1, 1, 1, 0.28), Color(1, 1, 1, 0.0)
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = size
	t.height = size
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	return t


func _draw() -> void:
	if not Net.is_online() or not active or not "coop" in get_parent():
		return
	var coop = get_parent().coop
	for i in 2:
		var at: Vector2 = coop.pad_a if i == 0 else coop.pad_b
		var tint := Color("67e1ac") if coop.plates[i] or coop.gate > 0 else Color("ffd074")
		draw_circle(at, 29, Color("674332af"))
		draw_circle(at, 25, tint, false, 4.0, true)
		draw_circle(at, 17, Color(tint, 0.42))
		draw_string(ThemeDB.fallback_font, at + Vector2(-6, 6), "A" if i == 0 else "B", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
