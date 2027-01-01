extends CharacterBody2D
## 玩家：八向移动 + 最近可交互对象聚焦 + E 交互 + F 蓄力投掷 + G 搬台子。

@export var speed := 330.0
## 可走区域（脚点坐标）：先给空值，_ready 里按 KitchenPlan 的格子推导。
## 以前这里是写死的 Rect2(92, 326, 1096, 426)，那是 720 高窗口时代的老数；
## 第 49 轮窗口加高到 960（第 6/14 行柜台）后没跟着改，于是下界只到 752——
## 人走不到第 14 行那排备料台；上界 326 又能翻过第 6 行柜台站到顾客那边去。
@export var bounds := Rect2()
## 脚点离柜台边留多少：正好贴着台边站住，不钻进去（碰撞盒 26×26 的半径）
const WALK_PAD := 13.0
@export var max_throw_cells := 5      ## 投掷最远几格（力度只决定 1..5）

@onready var detector: Area2D = $Detector
@onready var hand_sprite: Sprite2D = $Hand
@onready var body: Sprite2D = $Body
@onready var shadow: Sprite2D = $Shadow
## 两只脚：身体贴图在脚踝处截断（region），脚单独画，走路时交替抬落
@onready var foot_l: Sprite2D = $Body/FootL
@onready var foot_r: Sprite2D = $Body/FootR

## 表情：同一套画风的三个心情，只是换了脸（其余完全一致，切换不会跳位）
const FACES := {
	&"normal": preload("res://assets/textures/ch_chef.png"),
	&"happy": preload("res://assets/textures/ch_chef_happy.png"),
	&"upset": preload("res://assets/textures/ch_chef_upset.png"),
}
var mood: StringName = &"normal"
var _mood_t := 0.0                   ## 心情还能挂多久，到点自动回平常脸

var target: Interactable = null
var actions: Node = null              ## 由 main 在 _ready 里塞进来（PlayerActions）

## 手里那件东西画出来多大（像素）。美术是 512² 的大图，要按不透明面积缩
const HAND_ICON := 52.0
const HAND_X := 30.0
var _facing := 1.0
var _hand_t := 0.0
var _reach_start := Vector2.ZERO
var _reach_t := 0.0
var _hand_hidden := false            ## 投掷飞行中：手上先空一下，落点才交接

## 投掷力度：按住越久丢得越远，0.9 秒拉满
const CHARGE_TIME := 0.9
const GRID := preload("res://scenes/islands.gd")
const WHEEL_DEAD := 10.0             ## 轮盘中心死区：没拖出去这么多像素就当没在瞄准
var charging := false
var touch_move := Vector2.ZERO       ## 左下虚拟摇杆给的移动向量（桌面恒为 0）
var charge_power := 0.0
var aiming := Vector2(0, 1)          ## 最近一次朝向（吸附成八向，便于对准格子）
var _power_bg: ColorRect = null
var _power_fill: ColorRect = null
## 投掷预览：只画靠近玩的那半截抛物线（不标落点，留给玩家自己估）
var _arc_on := false
var _place_frame: Line2D
var _arc_color := Color(1, 1, 1, 0.5)

## 脚步：按走过的距离算，不是按时间，慢走时自然就慢了
var _step_travel := 0.0
const STEP_DISTANCE := 96.0

## 走路的律动：按走过的距离推进步相，脚落地那一下压扁、抬起来那一下拉长
const GAIT_PER_STEP := 46.0          ## 走这么多像素算一步
const BODY_BASE := Vector2(0, -37)
## 两只脚的静止位置（相对身体贴图的像素坐标）与走路时的抬脚高度
const FOOT_L := Vector2(-19.0, 248.0)
const FOOT_R := Vector2(61.0, 248.0)
## 两只脚连线的中点 x（局部坐标）：贴图里人偏右，镜像时用它把身子补回正中
const FOOT_CENTER := 21.0
const FOOT_LIFT := 16.0
const BODY_SCALE := Vector2(0.25, 0.25)
const SHADOW_SCALE := Vector2(0.42, 0.15)
var _gait := 0.0                     ## 步相（弧度）
var _gait_amp := 0.0                 ## 0 = 站着，1 = 走起来（起停都有缓冲）
var _breathe := 0.0

## ---- 动作层：让这个小人别像一张平移的贴纸 -------------------------------
## 起步有一点加速、急停有一点滑，身体朝运动方向倾；转身不是瞬间翻面，
## 而是压扁一下再转过去；抱台子会弯腰；蓄力时后仰、松手时前甩；
## 出餐小跳一下、糊锅抖一抖；站久了会自己吹口哨 / 叹气 / 擦汗。
const ACCEL_LERP := 15.0             ## 起步加速的软硬（越大越跟手）
const BRAKE_LERP := 20.0             ## 松手刹车的软硬
const MAX_LEAN := 0.10               ## 跑起来最大的前倾（弧度）
var _last_vel := Vector2.ZERO
var _lean := 0.0                     ## 当前前倾（弧度，带符号）
var _facing_v := 1.0                 ## 平滑朝向：-1..1，中间值就是"正在转身"
var _turn_squash := 0.0              ## 转身挤压，1 → 0 衰减
var _carry_k := 0.0                  ## 抱台子的姿态权重（平滑）
var _kick := 0.0                     ## 松手甩出去的那一下，1 → 0 衰减
var _hop_t := 0.0                    ## 出餐小跳的计时（秒，0 = 没在跳）
var _shake_t := 0.0                  ## 糊锅/被烫抖一抖的计时
var _idle_t := 0.0                   ## 站着不动的累计秒数
var _idle_kind := 0                  ## 0 没有 / 1 吹口哨 / 2 叹气 / 3 擦汗
var _idle_act := 0.0                 ## 当前小动作演了多久
var _next_idle := 4.5                ## 下一次小动作的等待（随机）
var _dust: CPUParticles2D = null     ## 落脚扬尘


func _ready() -> void:
	if bounds.size == Vector2.ZERO:
		bounds = walk_rect()
	GameState.hand_changed.connect(_on_hand)
	_on_hand(GameState.hand)
	_build_preview()
	_build_dust()
	body.texture = FACES[&"normal"]
	EventBus.order_served.connect(func(_item): set_mood(&"happy", 1.6); _celebrate())
	EventBus.order_lost.connect(func(_item): set_mood(&"upset", 1.8))
	EventBus.station_burnt.connect(func(): set_mood(&"upset", 1.4); _flinch())


## 厨房里真正能站人的那块地：上排柜台（第 6 行）下沿 → 下排柜台（第 14 行）上沿，
## 左右各让开一条竖柜（第 0 / 第 19 列）。八种格局的中段怎么摆都不碰这四条边，
## 所以这套边界对所有格局都成立，不用跟着格局重算。
static func walk_rect() -> Rect2:
	var c := float(GRID.CELL)
	var x0 := c + WALK_PAD
	var y0 := (float(KitchenPlan.TOP_ROW) + 1.0) * c + WALK_PAD
	var x1 := c * float(KitchenPlan.COLS - 1) - WALK_PAD
	var y1 := float(KitchenPlan.BOTTOM_ROW) * c - WALK_PAD
	return Rect2(x0, y0, x1 - x0, y1 - y0)


## 出餐成功：高兴地蹦一下（配合 mood 换脸）
func _celebrate() -> void:
	_hop_t = 0.001
	Sfx.play(&"cheer", -13.0, randf_range(0.96, 1.08))


## 糊锅 / 被烫：缩一下、抖一下，嘴里"咝"一声
func _flinch() -> void:
	_shake_t = 0.001
	Sfx.play(&"hiss", -12.0, randf_range(0.94, 1.06))


## 落脚扬尘：一次性粒子，落地那一下从鞋底炸开几个小点
func _build_dust() -> void:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 1.0])
	g.colors = PackedColorArray([Color(1.0, 0.98, 0.94, 0.5), Color(1.0, 0.98, 0.94, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 32
	tex.height = 32

	_dust = CPUParticles2D.new()
	_dust.name = "Dust"
	_dust.texture = tex
	_dust.emitting = false
	_dust.one_shot = true
	_dust.amount = 7
	_dust.lifetime = 0.42
	_dust.explosiveness = 0.92
	_dust.direction = Vector2(0, -1)
	_dust.spread = 78.0
	_dust.gravity = Vector2(0, -26)
	_dust.initial_velocity_min = 26.0
	_dust.initial_velocity_max = 62.0
	_dust.scale_amount_min = 2.4
	_dust.scale_amount_max = 4.6
	_dust.damping_min = 30.0
	_dust.damping_max = 52.0
	_dust.position = Vector2(0, -6)
	_dust.z_index = -1
	add_child(_dust)


## 换个心情（只换脸，身体位置/缩放在同一个画布里，切换不会跳）
func set_mood(m: StringName, hold := 1.5) -> void:
	if not FACES.has(m):
		return
	mood = m
	_mood_t = hold
	if body:
		body.texture = FACES[m]


## 手上有的东西就贴在右边手上；空手就把手藏起来
func _on_hand(item: ItemDef) -> void:
	_reach_t = 0.0
	if item == null or item.icon == null:
		hand_sprite.visible = false
		hand_sprite.texture = null
		return
	hand_sprite.texture = item.icon
	var side := maxf(float(item.icon.get_width()), float(item.icon.get_height()))
	hand_sprite.scale = Vector2.ONE * clampf(HAND_ICON / maxf(side, 1.0), 0.001, 1.0)
	hand_sprite.visible = not _hand_hidden


func reach_for(source: Vector2) -> void:
	if Settings.low_motion or not GameState.hand:
		return
	_reach_start = source + Vector2(0, -21)
	_reach_t = 0.10


## 投掷飞行期间把手上的东西藏起来（不然会看到两件东西同时在飞）
func set_hand_hidden(v: bool) -> void:
	_hand_hidden = v
	hand_sprite.visible = (not v) and GameState.hand != null


func aim_dir() -> Vector2:
	return aiming


## 门洞和行走读取同一份意图。顶着柜台时物理速度可能已经归零。
func move_intent() -> Vector2:
	if touch_move.length() > 0.02:
		return touch_move
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")


func _physics_process(delta: float) -> void:
	if Net.inputs_locked() or (Net.is_client() and get_parent().get("pause_menu") and get_parent().pause_menu.visible):
		velocity = Vector2.ZERO
		return
	var input := move_intent()
	# 瞄准方向平时跟着走位；轮盘拖着的时候以轮盘为准，别被 W/A/S/D 抢走
	if input.length() > 0.15 and not charging:
		aiming = _snap_dir(input)

	var mul := 1.0
	if charging:
		mul = 0.45
	elif actions and actions.carried != null:
		mul = 0.72
	# 速度不是"赋值"而是"追上去"：起步要零点几秒、松手还会滑半步，
	# 否则整个人看起来就是被鼠标拖着走
	if not charging and not (actions and actions.carried):
		mul *= RunMode.album.walk_rate(RunMode.specialist(),GameState.hand==null,GameState.hand!=null and GameState.hand.on_plate)
	var want := input * speed * mul
	var k := ACCEL_LERP if want.length() > velocity.length() * 0.9 else BRAKE_LERP
	if RunMode.challenge.trip>=0:
		var trip = get_parent().get("voyage")
		if trip:
			var tile: String = trip.surface(global_position)
			want += trip.push(tile)
			if tile=="*": k *= 0.28
	velocity = velocity.lerp(want, clampf(delta * k, 0.0, 1.0))
	if velocity.length() < 2.0:
		velocity = Vector2.ZERO
	move_and_slide()
	global_position = global_position.clamp(bounds.position, bounds.end)
	_update_focus()
	_update_carry_frame()
	var moved: float = velocity.length() * delta
	_footsteps(moved)
	_animate_body(delta, moved)
	_animate_hand(delta)


func _snap_dir(v: Vector2) -> Vector2:
	# 八方向按实际夹角取整。轻微横向漂移不会把正上方的落点跳到左上角。
	var s := Vector2(signf(v.x), signf(v.y))
	if absf(v.x) < absf(v.y) * 0.414214:
		s.x = 0
	elif absf(v.y) < absf(v.x) * 0.414214:
		s.y = 0
	if s == Vector2.ZERO:
		return aiming
	# 斜着走时保留斜向（预览格仍然吸到格心，看起来没问题）
	return s.normalized()


# ------------------------------------------------------------------ 投掷（右下轮盘驱动）
#
# 按下去 = 握住手上的东西，拖出去 = 同时定方向（吸成八向）和距离（1..5 格），
# 松手 = 扔。距离靠拖多远，方向靠往哪边拖，一件事一个手势。

## 按下轮盘：手上没东西就投不了
func wheel_begin() -> bool:
	if GameState.hand == null:
		EventBus.toast.emit("手上没东西，投什么？")
		return false
	if actions and actions.carried != null:
		EventBus.toast.emit("抱着台子呢，先放下再投")
		return false
	charging = true
	charge_power = 0.0
	_update_preview()
	return true


## 拖动：offset 是相对轮盘圆心的偏移（像素），radius 是轮盘半径
func wheel_drag(offset: Vector2, radius: float) -> void:
	if not charging:
		return
	var d := offset.length()
	if d <= WHEEL_DEAD:
		charge_power = 0.0
	else:
		aiming = _snap_dir(offset)
		charge_power = clampf(d / maxf(radius, 1.0), 0.0, 1.0)
	_update_preview()


## 松手：没拖出死区就算取消（不至于手一抖就摔东西）
func wheel_release() -> void:
	if not charging:
		return
	if charge_power <= 0.02:
		cancel_charge()
		return
	release_throw()


## 当前手势折算成几格
func throw_steps() -> int:
	return clampi(int(round(charge_power * float(max_throw_cells))), 1, max_throw_cells)


func cancel_charge() -> void:
	charging = false
	charge_power = 0.0
	_arc_on = false
	z_index = 0
	queue_redraw()
	if _power_bg:
		_power_bg.visible = false


func release_throw() -> void:
	if not charging:
		return
	charging = false
	_arc_on = false
	z_index = 0
	queue_redraw()
	if _power_bg:
		_power_bg.visible = false
	# 甩出去的那一下：身子往前探、手伸出去，配一声破风
	_kick = 1.0
	Sfx.play(&"whoosh", -11.0, randf_range(0.92, 1.10))
	var item := GameState.hand
	if item == null or actions == null or Net.inputs_locked():
		return
	var cell := throw_cell(throw_steps())
	# 客户端：落点、接住、废料都由房主算，这边只把"从哪、冲哪、几格、扔什么"喊上去
	if Net.is_client():
		Net.request_throw(global_position + Vector2(0, -26), aiming, throw_steps(), String(item.id))
		# 交给房主扣除，避免投掷与采购暂停撞在同一帧时本地误丢食材。
		return
	actions.throw_item(item, global_position + Vector2(0, -26), cell)


func throw_cell(steps: int) -> Vector2i:
	if actions and Net.is_online():
		return actions.assisted_cell(global_position,aiming,steps)
	var p := global_position + aiming * GRID.CELL * float(steps)
	return GRID.cell_of(p)


func _update_carry_frame() -> void:
	if not actions or not actions.carried:
		if _place_frame:
			_place_frame.hide()
		return
	if not _place_frame:
		_place_frame = Line2D.new()
		_place_frame.name = "CarryFrame"
		_place_frame.z_index = 61
		_place_frame.z_as_relative = false
		_place_frame.width = 4.0
		_place_frame.closed = true
		_place_frame.joint_mode = Line2D.LINE_JOINT_ROUND
		_place_frame.points = PackedVector2Array([Vector2(-30, -30), Vector2(30, -30), Vector2(30, 30), Vector2(-30, 30)])
		add_child(_place_frame)
	var cell: Vector2i = actions.placement_cell()
	_place_frame.visible = true
	_place_frame.global_position = GRID.center_i(cell)
	_place_frame.default_color = Color("74e5a1")
	if actions.placement_error(cell) != "":
		_place_frame.default_color = Color("ff6655")
	elif actions.swap_target(cell):
		_place_frame.default_color = Color("ffc544")


func _build_preview() -> void:
	# 力度条就画在头顶：和抛物线起点挨得近，眼睛不用在屏幕两头来回跳
	_power_bg = ColorRect.new()
	_power_bg.name = "PowerBg"
	_power_bg.size = Vector2(72, 11)
	_power_bg.position = Vector2(-36, -104)
	_power_bg.color = Color(0.12, 0.10, 0.10, 0.62)
	_power_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_power_bg.z_index = 9
	_power_bg.visible = false
	add_child(_power_bg)

	_power_fill = ColorRect.new()
	_power_fill.name = "PowerFill"
	_power_fill.size = Vector2(0, 11)
	_power_fill.color = Color(1.0, 0.80, 0.36)
	_power_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_power_bg.add_child(_power_fill)


func _update_preview() -> void:
	if _power_bg == null:
		return
	# 没拖出死区：先别给轨迹，免得玩家以为自己已经瞄准了
	if GameState.hand == null or actions == null or charge_power <= 0.02:
		_arc_on = false
		z_index = 0
		queue_redraw()
		_power_bg.visible = false
		return
	# 只按"会不会接"给绿/红，不给落点框：落点得玩家自己看着估
	var ok: bool = actions.will_be_accepted(throw_cell(throw_steps()))
	_arc_color = Color(0.36, 0.86, 0.45, 0.75) if ok else Color(0.95, 0.42, 0.34, 0.7)
	_arc_on = true
	# 轨迹要压过柜台上那些工位贴图，不然一往货架方向瞄就被挡住
	z_index = 60
	queue_redraw()

	_power_bg.visible = true
	_power_fill.size = Vector2(72.0 * clampf(charge_power, 0.04, 1.0), 11)
	_power_fill.color = Color(1.0, 0.80, 0.36).lerp(Color(1.0, 0.42, 0.30), maxf(charge_power - 0.55, 0.0) * 2.2)


## 投掷预览：直接把"东西会落在哪一格"框出来（绿色=有人接，红色=会摔），
## 再用一条虚线从手上连到那格。不再画抛物线——弧线看着花，反而看不出落点在哪。
func _draw() -> void:
	if not _arc_on:
		return
	var cell := throw_cell(throw_steps())
	var mid := GRID.center_i(cell)
	var c := mid - global_position
	var half := GRID.CELL * 0.46
	var r := Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0)
	# 底下一层淡色填充，再压四条硬边：远处也看得见是哪一格
	draw_rect(r, Color(_arc_color, 0.16), true)
	var w := 2.5
	draw_line(r.position, r.position + Vector2(r.size.x, 0), Color(_arc_color, 1.0), w)
	draw_line(r.position + Vector2(r.size.x, 0), r.end, Color(_arc_color, 1.0), w)
	draw_line(r.end, r.position + Vector2(0, r.size.y), Color(_arc_color, 1.0), w)
	draw_line(r.position + Vector2(0, r.size.y), r.position, Color(_arc_color, 1.0), w)
	# 四个角各压一段更粗的记号，像瞄准框
	var arm := half * 0.55
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := c + Vector2(half * sx, half * sy)
			draw_line(corner, corner - Vector2(arm * sx, 0), Color(_arc_color, 1.0), 4.0)
			draw_line(corner, corner - Vector2(0, arm * sy), Color(_arc_color, 1.0), 4.0)
	# 从手上到落点的虚线：一条直线，眼睛跟着走就到落点了
	draw_dashed_line(Vector2(0, -30), c, Color(_arc_color, 0.55), 2.0, 7.0)
	draw_circle(c, 4.0, Color(_arc_color, 0.95))


# ------------------------------------------------------------------ 其它

## 手要跟着身体朝向换边，拿着的那个东西轻轻晃，别像焊在胸口。
## 朝向是"转过去"的而不是翻面：_facing_v 穿过 0 时就等于在扭身，
## 这时候手上那件东西正好从胸前扫过去，看起来才像真的转身。
func _animate_hand(delta: float) -> void:
	var want := _facing_v
	var vx := velocity.x
	if vx > 6.0:
		want = 1.0
	elif vx < -6.0:
		want = -1.0
	if not is_equal_approx(want, _facing_v):
		_facing_v = move_toward(_facing_v, want, delta * 8.0)
		# 转身的一瞬间把身子横向压扁一点（侧过身的错觉）
		_turn_squash = maxf(_turn_squash, 1.0 - absf(_facing_v))
	else:
		_facing_v = want
	if absf(_facing_v) > 0.35:
		_facing = signf(_facing_v)
	_turn_squash = maxf(_turn_squash - delta * 3.6, 0.0)

	_hand_t = 0.0 if Settings.low_motion else _hand_t + delta
	# 蓄力时把手上的东西往身后拽，松手那一下甩出去
	var pull := charge_power * 13.0
	var reach := _kick * 16.0
	hand_sprite.position = Vector2(
		HAND_X * _facing_v * (1.0 - 0.35 * _turn_squash) - pull * _facing + reach * _facing,
		-30.0 + sin(_hand_t * 3.4) * 1.4 + _kick * -4.0 - _carry_k * 6.0)
	if _reach_t > 0 and not Settings.low_motion:
		_reach_t = maxf(0, _reach_t - delta)
		var t := 1.0 - _reach_t * 10.0
		hand_sprite.position = to_local(_reach_start).lerp(hand_sprite.position, t * (2 - t)) - Vector2(0, sin(t * PI) * 6)
	hand_sprite.rotation = sin(_hand_t * 2.1) * 0.06 * _facing + charge_power * 0.5 * -_facing - _kick * 0.7 * _facing


## 走起来：不是让贴纸平移，而是"一步一步颠"——
## 按走过的距离推进步相（走得慢步频就慢），起跳拉长、落地压扁，影子跟着收一下。
## 站着不动时只留一口很轻的呼吸，完全静止反而像贴图。
func _animate_body(delta: float, moved: float) -> void:
	# 角度每帧从 0 重新叠：下面的前倾 / 抱台 / 甩手 / 蓄力都是"此刻的姿态"，
	# 一旦写成累加，走起来就会一直朝一个方向转下去（整只人打转）。
	body.rotation = 0.0
	_mood_t -= delta
	if _mood_t <= 0.0 and mood != &"normal":
		set_mood(&"normal", 0.0)
	_breathe += delta
	# 各种一次性动作的计时往下走
	_kick = maxf(_kick - delta * 5.0, 0.0)
	_hop_t = maxf(_hop_t - delta, 0.0) if _hop_t > 0.0 else 0.0
	_shake_t = maxf(_shake_t - delta, 0.0) if _shake_t > 0.0 else 0.0

	var walking := moved > 0.05
	_gait_amp = lerpf(_gait_amp, 1.0 if walking else 0.0, clampf(delta * 11.0, 0.0, 1.0))
	if walking:
		_gait = fmod(_gait + moved / GAIT_PER_STEP * PI, TAU)
	# 抱台子：越抱越低、越抱越慢
	var carrying := actions != null and actions.carried != null
	_carry_k = lerpf(_carry_k, 1.0 if carrying else 0.0, clampf(delta * 7.0, 0.0, 1.0))
	if Settings.low_motion:
		_kick = 0
		_gait_amp = 0
		_facing_v = _facing
		body.position = BODY_BASE + Vector2(FOOT_CENTER * BODY_SCALE.x * (1.0 - _facing), 0)
		body.scale = BODY_SCALE * Vector2(_facing, 1.0)
		shadow.scale = SHADOW_SCALE
		shadow.modulate.a = 0.45
		foot_l.position = FOOT_L
		foot_r.position = FOOT_R
		return
	_update_idle(delta, walking)

	var hop := absf(sin(_gait))                       # 0 落地 / 1 抬到最高
	var squash := cos(_gait * 2.0)                    # 落地时 -1（压扁），最高处 +1（拉长）
	var idle := 1.0 - _gait_amp

	# 前倾：朝哪边走就往哪边压一点身子，站住时回正
	var lean_want := clampf(velocity.x * 0.00034, -MAX_LEAN, MAX_LEAN)
	_lean = lerpf(_lean, lean_want, clampf(delta * 8.0, 0.0, 1.0))

	body.position = Vector2(
		BODY_BASE.x + sin(_gait) * 1.6 * _gait_amp,
		BODY_BASE.y - hop * 4.6 * _gait_amp - sin(_breathe * 1.5) * 0.8 * idle)
	body.position += Vector2(0.0, 3.4 * _carry_k)
	body.position.y -= sin(clampf(_hop_t / 0.34, 0.0, 1.0) * PI) * 8.5
	# 甩手那一下人朝"面朝的方向"冲半步。镜像是作用在 body 局部的，
	# 局部 +x 永远就是面朝方向，所以这里不能再乘 _facing（乘了就变成往后退）。
	body.position.x += 7.0 * _kick
	if _shake_t > 0.0:
		body.position.x += sin(_shake_t * 64.0) * 2.2 * clampf(_shake_t / 0.4, 0.0, 1.0)
	# 空闲小动作
	if _idle_kind == 2:                                # 叹气：塌一下肩
		body.position.y += sin(clampf(_idle_act / 0.7, 0.0, 1.0) * PI) * 1.9
	elif _idle_kind == 3:                              # 擦汗：抹两下额头
		body.rotation += sin(_idle_act * 17.0) * 0.05 * clampf(1.0 - _idle_act / 0.9, 0.0, 1.0)

	# 左右朝向：真镜像（scale.x 带符号）。平滑朝向穿过 0 的那一下宽度天然归零，
	# 看上去就是"侧过身去"，所以不再额外叠一层转身压扁。
	# 贴图里脚的位置相对原点偏右 21px，镜像后整个人会横跳 10 像素 —— 补回来。
	var flip := _facing_v
	body.scale = Vector2(
		BODY_SCALE.x * flip * (1.0 - squash * 0.045 * _gait_amp),
		BODY_SCALE.y * (1.0 + squash * 0.06 * _gait_amp) * (1.0 - 0.05 * _carry_k))
	body.position.x += FOOT_CENTER * BODY_SCALE.x * (1.0 - flip)
	# 镜像会把角度也翻过来（视觉角度 = −rotation），所以下面照旧乘 _facing 才不歪
	body.rotation += _lean * _gait_amp * _facing
	body.rotation += 0.07 * _carry_k * _facing
	body.rotation += 0.17 * _kick * _facing
	body.rotation -= 0.16 * charge_power * _facing      # 蓄力：身子往后仰
	shadow.scale = SHADOW_SCALE * (1.0 - hop * 0.16 * _gait_amp - 0.05 * _carry_k)
	shadow.modulate.a = 0.45 * (1.0 - hop * 0.22 * _gait_amp)

	# 两只脚交替踩地：一步之内左脚先抬、右脚后抬，落地那只压回原位。
	# 幅度只有 12 像素（原图）≈ 3 个屏幕像素，不会把脚踝从裤腿底下拽出来。
	var ph := sin(_gait)
	foot_l.position = Vector2(FOOT_L.x + ph * 3.0 * _gait_amp,
		FOOT_L.y - maxf(ph, 0.0) * FOOT_LIFT * _gait_amp)
	foot_r.position = Vector2(FOOT_R.x - ph * 3.0 * _gait_amp,
		FOOT_R.y - maxf(-ph, 0.0) * FOOT_LIFT * _gait_amp)


## 站久了会自己找点事做：吹口哨 / 叹气 / 擦汗，各配一点声音，
## 让"等人来的空档"不是一尊雕像。
func _update_idle(delta: float, walking: bool) -> void:
	var busy := walking or charging or (actions != null and actions.carried != null)
	if _idle_kind != 0:
		_idle_act += delta
		if _idle_act > 0.95:
			_idle_kind = 0
			_idle_act = 0.0
			_next_idle = randf_range(5.0, 9.5)
		return
	if busy:
		_idle_t = 0.0
		return
	_idle_t += delta
	if _idle_t < _next_idle:
		return
	_idle_t = 0.0
	_idle_act = 0.0
	_idle_kind = randi_range(1, 3)
	match _idle_kind:
		1:
			Sfx.play(&"whistle", -15.0, randf_range(0.94, 1.08))
		2:
			Sfx.play(&"sigh", -16.0, randf_range(0.95, 1.05))
		3:
			Sfx.play(&"hiss", -19.0, randf_range(0.7, 0.8))


func _footsteps(dist: float) -> void:
	if dist <= 0.01:
		return
	_step_travel += dist
	if _step_travel < STEP_DISTANCE:
		return
	_step_travel = 0.0
	# 抱着台子：脚步更闷、更沉、更慢（移动本来就慢，音也低下去）
	var heavy := actions != null and actions.carried != null
	if heavy:
		Sfx.play(&"step", -12.0, randf_range(0.74, 0.82))
	else:
		Sfx.play(&"step", -16.0, randf_range(0.88, 1.14))
	_puff(heavy)


## 落脚扬尘：一次性粒子重放（抱台子时扬得更凶，像真的踩得沉）
func _puff(heavy: bool) -> void:
	if _dust == null:
		return
	_dust.amount = 11 if heavy else 7
	_dust.initial_velocity_max = 74.0 if heavy else 62.0
	_dust.emitting = false
	_dust.restart()
	_dust.emitting = true


## 窄走道两侧的台子可能一样近。交互和搬台都先看距离，等距时看朝向。
func prefers_target(candidate: Node2D, current: Node2D) -> bool:
	if not current:
		return true
	var offset := candidate.global_position - global_position
	var other := current.global_position - global_position
	if not is_equal_approx(offset.length_squared(), other.length_squared()):
		return offset.length_squared() < other.length_squared()
	var front := offset.dot(aiming)
	var previous := other.dot(aiming)
	if not is_equal_approx(front, previous):
		return front > previous
	# 探测区返回顺序和场景树不一定相同。
	return String(candidate.name) < String(current.name)


func _update_focus() -> void:
	var best: Interactable = null
	for a in detector.get_overlapping_areas():
		if not a is Interactable or not a.visible:
			continue
		if a is Station and actions and global_position.distance_squared_to(a.global_position) >= actions.REACH * actions.REACH:
			continue
		if prefers_target(a, best):
			best = a
	if best == target:
		return
	if target:
		target.set_focused(false)
	target = best
	if target:
		target.set_focused(true)
	EventBus.focus_changed.emit(target)


func _unhandled_input(event: InputEvent) -> void:
	if Net.inputs_locked():
		return
	if event.is_action_pressed("interact") and target and target.can_interact(self):
		# 联机客户端：这一下让房主代跑，本地只等快照回来（否则两边手对不上）
		if Net.is_client():
			var hid := ""
			if GameState.hand:
				hid = String(GameState.hand.id)
			Net.request_interact(String(target.name), hid)
		else:
			target.on_press(self)
	elif event.is_action_pressed("carry"):
		if Net.is_client():
			EventBus.toast.emit("联机中搬台子只有房主能做")
		elif actions:
			actions.toggle_carry()
