extends Node2D
## 预渲染帧的脚点和托盘坐标都来自同一台正交相机。逻辑位置仍由角色控制。
const GRID := preload("res://scenes/islands.gd")
const PALMS := preload("res://assets/textures/clay/palms.gd")
var chef_index := -1
var _idle_time := 0.0
var _gesture_turn := 0
var walking_sheet: Texture2D
var tray_sheet: Texture2D
const MODEL := Vector2(144, 180)
const FOOT := Vector2(56, 148)
const STRIDE := 68.0
var role := -1
var local := false
var angle := 0
var pose := 10
var held: ItemDef
var sheet: Texture2D
var _last := Vector2.ZERO
var _stride := 0.0
var _blink := 0.0
var _turn := 0.0
var _reach := 0.0
var _face := Vector2.DOWN
var _food_at := Vector2.ZERO
var _scale := 0.91
var _drawn_pose := -1
var _drawn_icon: Texture2D
var _drawn_at := Vector2.ZERO
@onready var actor := get_parent()


func _ready() -> void:
	name = "ClayActor"
	_last = actor.position
	position.y = 14
	z_as_relative = false
	if role >= 0:
		_scale = 0.83
		pose = 6
	else:
		set_chef(RunMode.album.equipped_chef() if local else 0)
	_process(0)


func set_chef(value: Variant) -> void:
	var index := RunMode.album.chef_index(value)
	if role >= 0 or index == chef_index:
		return
	chef_index = index
	walking_sheet = RunMode.album.chef_sheet(index)
	tray_sheet = RunMode.album.chef_sheet(index,true)
	sheet = tray_sheet if held else walking_sheet
	_drawn_pose = -1
	queue_redraw()


func reach(direction: Vector2) -> void:
	_reach = 0.16
	if direction.length_squared() > 1:
		_face = direction


func _process(delta: float) -> void:
	var step: Vector2 = actor.position - _last
	_last = actor.position
	if not is_visible_in_tree():
		return
	var staff := role >= 0
	if staff and not sheet:
		sheet = load("res://assets/textures/clay/staff%d.png" % role)
	var movement := step.length()
	var walking := movement > 0.06 and movement < 80
	if walking and _reach <= 0:
		_face = step
	var item: ItemDef
	if local:
		item = null if actor._hand_hidden else GameState.hand
		if actor.charging or actor._kick > 0:
			_face = actor.aiming
		elif actor._reach_t > 0:
			_face = actor._reach_start - actor.global_position + Vector2(0, 21)
	elif staff:
		item = actor._carry
	else:
		item = actor.hand
	var target := posmod(roundi(atan2(_face.x, _face.y) * 4.0 / PI), 8)
	_turn -= delta
	if target != angle and (_turn <= 0 or Settings.low_motion):
		var turn := posmod(target - angle, 8)
		angle = target if Settings.low_motion else posmod(angle + (1 if turn <= 4 else -1), 8)
		_turn = 0.036
	_blink = fposmod(_blink + delta, 3.7)
	_reach = maxf(0, _reach - delta)
	var idle := 6 if staff else 10
	pose = idle
	if not Settings.low_motion:
		if walking:
			_stride = fposmod(_stride + movement / (STRIDE * _scale), 1)
			pose = int(_stride * idle)
		elif not staff and _blink > 3.56:
			pose = 11
		if staff and _reach > 0:
			pose = 7
		if local:
			if actor._kick > 0:
				pose = 15
			elif actor._reach_t > 0 or actor.charging or actor._carry_k > 0.5:
				pose = 12
			elif actor._hop_t > 0 or (not walking and actor.mood == &"happy"):
				pose = 13
			elif not walking and actor.mood == &"upset":
				pose = 14
	_gesture_turn = 0
	if not staff and not item and not walking and pose in [10,11] and not Settings.low_motion:
		_idle_time += delta
		var gesture := RunMode.album.gesture(chef_index,_idle_time)
		if gesture[0]!=10:
			pose = gesture[0]
			_gesture_turn = gesture[1]
	else:
		_idle_time = 0
	held = item
	if not staff:
		sheet = tray_sheet if held else walking_sheet
	if held:
		var pt: Array = (PALMS.CREW if staff else PALMS.PLATE)[angle][pose]
		_food_at = Vector2(pt[0], pt[1]) * _scale
		if local and actor._reach_t > 0 and not Settings.low_motion:
			_food_at = _food_at.lerp(to_local(actor._reach_start), pow(actor._reach_t * 10, 2))
	# 以碰撞脚点排序，站在两排之间时，只被前方那排挡住。
	z_index = GRID.depth(GRID.cell_of(actor.global_position).y) + 5
	var ring := actor.get_node_or_null("SeatMark") as Node2D if not staff else null
	if ring:
		ring.z_as_relative = false
		ring.z_index = z_index - 1
	# 站定时复用上一帧的绘制命令，托盘上换菜或取菜时立即刷新。
	var frame_key := pose + 16 * posmod(angle+_gesture_turn,8) + (128 if held else 0)
	var icon := held.icon if held else null
	if frame_key != _drawn_pose or icon != _drawn_icon or _food_at != _drawn_at:
		_drawn_pose = frame_key
		_drawn_icon = icon
		_drawn_at = _food_at
		queue_redraw()


func _draw() -> void:
	if not sheet:
		return
	var back := angle in [3, 4, 5]
	if back:
		_food()
	var size := Vector2(80, 100) if role >= 0 else Vector2(112, 140)
	var row := posmod(angle+_gesture_turn,8) + (8 if held and role >= 0 else 0)
	draw_texture_rect_region(sheet, Rect2(-FOOT * _scale, MODEL * _scale), Rect2(Vector2(pose, row) * size, size))
	if not back:
		_food()


func _food() -> void:
	if held and held.icon:
		var side := 29.0 if role >= 0 else 34.0
		draw_texture_rect(held.icon, Rect2(_food_at - Vector2(side * 0.5, side * 0.58), Vector2.ONE * side), false)
