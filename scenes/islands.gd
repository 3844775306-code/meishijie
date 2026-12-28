extends Node2D
## 环台 + 中岛：全部按 64 网格程序化摆位。
##
## 逻辑格保持 64×64。柜体朝上延伸，脚线与碰撞格的下沿对齐。

const CELL := 64.0
const COLS := 20          ## 1280 / 64
const ROWS := 15          ## 960 / 64

const TOP_ROW := 6        ## 上排（顾客侧）：y0 = 384，上方留出顾客站位 + 需求气泡的整条空间
const BOTTOM_ROW := 14    ## 下排（备料）：y0 = 896，柜门正面正好压到屏幕底边
const ISLAND_ROW := 10    ## 中岛：y0 = 640，上下两条走道各 192px
const SIDE_ROWS := [7, 8, 9, 10, 11, 12, 13]   ## 两侧柜台从上排下沿一直铺到下排上沿
const ISLAND_COLS := [7, 8, 9, 10, 11, 12]   ## 中岛 6 格：448..832，居中在 640
const CROSS_COL := 9      ## 隔断列占的那一列：横岛与竖柜在这格交叉，这里只画台面

const BLOCK := preload("res://assets/textures/clay/block_ch1.png")
## 两侧柜台是顺着屏幕边竖着摞的，不该露出"每块一格"的薄荷绿立面 —— 用纯木台面拼成一条连续柜台
const BLOCK_SIDE := preload("res://assets/textures/clay/blockside_ch1.png")

var _island_body: StaticBody2D
var _blocks: Array[Sprite2D] = []
var _cells: Array[Vector2i] = []        ## 每块对应的格坐标（换贴图时要按格重算规则）
var _fronts: Array[bool] = []      ## 这一格画不画柜门立面（章节换贴图时要按规则重贴）
var _tex_front: Texture2D = BLOCK
var _tex_side: Texture2D = BLOCK_SIDE
## 中间那条竖隔断这一局有没有立着：立着才需要把交叉那一格的柜门让出去
var _split_active := false
var _extension := 0
var _top_shadow: Sprite2D
## 这一局用哪套厨房格局（KitchenPlan 的 key）——静态也要能查，投掷 / 搬台子都在用
static var _plan: StringName = &"straight"


# 两端只增加画面中的柜台，投掷、碰撞和搬台始终使用 KitchenPlan 的原始格子。
func extend_counters(columns: int) -> void:
	if columns == _extension:
		return
	_extension = columns
	queue_redraw()
	_ensure_edges()
	_fit_shadow()


func outer_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for i in _extension:
		for row in [TOP_ROW, BOTTOM_ROW]:
			cells.append(Vector2i(-1 - i, row))
			cells.append(Vector2i(COLS + i, row))
	return cells


func _draw() -> void:
	for cell in outer_cells():
		draw_texture_rect_region(_tex_front, Rect2(Vector2(cell) * CELL, Vector2.ONE * CELL), _slice(cell))


func _fit_shadow() -> void:
	if is_instance_valid(_top_shadow):
		_top_shadow.scale.x = 10.6 + _extension


func _ready() -> void:
	_build_shadows()
	_build_blocks()


## 换格局：把中段那些块拆了按新格局重铺（静态表也跟着换，投掷判定立刻生效）
func set_plan(id: StringName) -> void:
	if not KitchenPlan.has_plan(id):
		return
	_plan = id
	for s in _blocks:
		if is_instance_valid(s):
			# 先摘下来再排队释放：queue_free 是延迟的，留在树上会占着"Block00"这些名字，
			# 新块 add_child 时只能被改名叫 @Block00@2，按名字找块的地方就全找不到
			remove_child(s)
			s.queue_free()
	_blocks.clear()
	_cells.clear()
	_fronts.clear()
	_build_blocks()
	_build_shadows()


static func plan_id() -> StringName:
	return _plan


## 章节换景：每章一套台面/柜门，按建块时记下的规则重贴一遍
func set_chapter_textures(front: Texture2D, side: Texture2D) -> void:
	if front:
		_tex_front = front
	if side:
		_tex_side = side
	_apply_textures()
	queue_redraw()


## 隔断立起来 / 收起来时，交叉那一格要跟着换：立着让位给竖柜（只留台面），
## 收起来它就是横岛的一部分，该跟旁边一样露柜门。
func set_split_active(on: bool) -> void:
	if _split_active == on:
		return
	_split_active = on
	_apply_textures()
	queue_redraw()


## 这一格到底画不画柜门：先看"它在哪一列"，再看"它在哪一排"，最后看"它下面那格是不是柜台"
## 左右两条竖柜是顺着屏幕边摞的，**从头到尾只露台面**——包括下排那两角。
## 第 50 轮改：以前把"下排整排画柜门"写在了最前面，屏幕左下 / 右下角因此冒出两块
## 朝镜头的绿柜门，跟旁边一路横过去的台面接不上，看着像柜台侧面立了起来。
## 下面还有柜台，说明这一格是台面的中段，被挡着只露顶面；
## 下面空了（是走道），这一格就是这一列的临边，露柜门才对。
## 上排（顾客那侧）中间那十几格下面是走道，照旧露柜门——只有左右两个角归"竖柜"那条规则。
func _draws_front(cell: Vector2i) -> bool:
	if cell.x == 0 or cell.x == COLS - 1:
		return false                    # 左右两条竖柜顺着屏幕边摞，只露台面（含下排两角）
	if cell.y == BOTTOM_ROW:
		return true                     # 中间那一段下排压着屏幕底边，整段露柜门
	return not _covered_from_below(cell)


## 这一格下面紧挨着的那格是不是柜台（立着竖隔断时，隔断列也算挡着）
func _covered_from_below(cell: Vector2i) -> bool:
	var below := Vector2i(cell.x, cell.y + 1)
	if _split_active and cell.x == CROSS_COL and below.y >= 5 and below.y <= 11:
		return true
	return KitchenPlan.is_counter(below, _plan)


func _apply_textures() -> void:
	for i in _blocks.size():
		if not is_instance_valid(_blocks[i]):
			continue
		var front := _draws_front(_cells[i])
		_fronts[i] = front
		_dress(_blocks[i], _cells[i], front)
	_ensure_edges()


# 六格图集两端有封边，中间四格可重复。外环另有竖柜承接，不在接头画封边。
func _slice(cell: Vector2i) -> Rect2:
	var col := posmod(cell.x, 4) + 1
	if cell.y != TOP_ROW and cell.y != BOTTOM_ROW:
		if not is_counter(cell + Vector2i.LEFT):
			col = 0
		elif not is_counter(cell + Vector2i.RIGHT):
			col = 5
	return Rect2(col * 128, 0, 128, 176)


func _dress(s: Sprite2D, cell: Vector2i, front: bool) -> void:
	s.texture = _tex_front if front else _tex_side
	s.z_index = depth(cell.y)
	s.region_enabled = front
	if front:
		s.region_rect = _slice(cell)
		s.region_filter_clip_enabled = true
	# 仅对走道旁的独立台面加高。上下相接、出餐口及边柜沿用原网格。
	var raised := cell.y > TOP_ROW and cell.y < BOTTOM_ROW and not is_counter(cell + Vector2i.UP) and cell.x not in [0, COLS - 1]
	var height := 80.0 if raised else CELL
	s.scale = Vector2(0.5, height / 176) if front else Vector2(1, height / CELL)
	s.position = cell_center(cell.x, cell.y)
	s.offset.y = (CELL - height) * 0.5 / s.scale.y


static func cell_center(col: int, row: int) -> Vector2:
	return Vector2(CELL * (col + 0.5), CELL * (row + 0.5))


# ---------------------------------------------------------------- 网格查询（投掷 / 搬台子都要用）

static func depth(row: int) -> int:
	# 每排依次放置柜体、设备、食物与动作、人物。最高一排从 1 开始，最下面一排到 54。
	return 1 + 6 * (clampi(row, TOP_ROW, BOTTOM_ROW) - TOP_ROW)


static func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL)), int(floor(p.y / CELL)))


## 格坐标 -> 格心（工位和落点都摆在这里）
static func center_i(cell: Vector2i) -> Vector2:
	return Vector2(CELL * (float(cell.x) + 0.5), CELL * (float(cell.y) + 0.5))


## 这一格是不是柜台（能摆台子、能落东西）；其余都是走道
static func is_counter(cell: Vector2i) -> bool:
	return KitchenPlan.is_counter(cell, _plan)


## 顶侧那排（顾客站着点单的那排）不能摆台子
static func is_top_row(cell: Vector2i) -> bool:
	return cell.y == TOP_ROW


func _build_collision() -> void:
	# 外沿由 Player.walk_rect 限定。中岛与柜台图共用同一组格子，换章时立即脱离旧物理空间。
	if _island_body:
		remove_child(_island_body)
		_island_body.queue_free()
	_island_body = StaticBody2D.new()
	_island_body.name = "IslandCollision"
	_island_body.collision_mask = 0
	var box := RectangleShape2D.new()
	box.size = Vector2(CELL, CELL)
	for cell in KitchenPlan.cells(_plan):
		var shape := CollisionShape2D.new()
		shape.shape = box
		shape.position = center_i(cell)
		_island_body.add_child(shape)
	add_child(_island_body)


func _build_blocks() -> void:
	_build_collision()
	# 画序 = 遮挡关系：越靠下（y 越大）越在前面，后画。
	# 格子由 KitchenPlan 给（上下两排 + 左右竖柜 + 这个格局的中段），按行再按列排。
	var order: Array = KitchenPlan.all_cells(_plan)
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or (a.y == b.y and a.x < b.x))

	var i := 0
	for cell in order:
		var s := Sprite2D.new()
		s.name = "Block%02d" % i
		# 只有朝向镜头的那一排画柜门；侧列中段、上排两端只露台面。
		# 上排两端（左右两侧柜台的**顶侧**）不要再露出朝向画面的绿立面 ——
		# 那一小段绿在屏幕角上像半截柜子，纯木顶面反而更像一路铺过去的台面。
		var front := _draws_front(cell)
		_dress(s, cell, front)
		_blocks.append(s)
		_cells.append(cell)
		_fronts.append(front)
		add_child(s)
		i += 1
	_ensure_edges()


## 落影在地面之上、柜体之下。
func _ensure_edges() -> void:
	var e := get_node_or_null("Edges")
	if e == null:
		e = Node2D.new()
		e.name = "Edges"
		e.set_script(preload("res://scenes/island_edges.gd"))
		add_child(e)
	move_child(e, get_child_count() - 1)
	if e.has_method("refresh"):
		e.refresh()


func _build_shadows() -> void:
	for c in get_children():
		if c is Sprite2D and String(c.name).begins_with("Shadow"):
			c.queue_free()
	var tex := _shadow_texture()
	# pos / scale / alpha：贴着柜台立面根部铺开的一层柔和投影
	var strips := [
		# 投影贴着每排方块的**底边**（= 砖缝 64k）往下铺，别浮在上一格里
		# 下排已经压到屏幕底边，底下没有地板了，所以不再给下排铺投影
		["ShadowTop", Vector2(640, 466), Vector2(10.6, 0.55), 0.85],
		["ShadowLeft", Vector2(72, 672), Vector2(0.5, 3.5), 0.8],
		["ShadowRight", Vector2(1208, 672), Vector2(0.5, 3.5), 0.8],
	]
	# 中岛那条投影只在"中间一横条"的直通岛下成立；别的格局中段位置都变了，
	# 固定坐标的投影会浮在走道上，索性不给，靠方块自带的立面明暗撑体积
	if _plan == &"straight":
		strips.append(["ShadowIsland", Vector2(640, 722), Vector2(3.0, 0.5), 0.8])
	for st in strips:
		var s := Sprite2D.new()
		s.name = st[0]
		if st[0] == "ShadowTop":
			_top_shadow = s
		s.texture = tex
		s.position = st[1]
		s.scale = st[2]
		s.modulate = Color(1, 1, 1, st[3])
		add_child(s)
	_fit_shadow()


func _shadow_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([
		Color(0, 0, 0, 0.42), Color(0, 0, 0, 0.18), Color(0, 0, 0, 0.0)
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	return t
