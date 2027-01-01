class_name Station
extends Interactable
## 通用工位。一个脚本三种模式，靠 @export 配出原料箱 / 加工台 / 出餐口。
##
## PROCESS 的两种形态共用同一套逻辑：
##   recipes 里每条的 inputs 只有 1 项 → 切板、烤台、煎台（放进去就开始）
##   某条的 inputs 有多项        → 组装台（按顺序补齐，缺一不可，顺序无关）
##   recipes 有 2 条以上         → 共用工位（炸锅既能炸薯条也能炸鸡块 → 争用）
##
## 加工自动推进，不需要按住 E：玩家要跑位，不是被钉在锅前面。
##
## 第 51 轮的 TRAY（托盘）不属于上面任何一类：它就是一个"放东西的台面"。
## 原来那两条传送带（BELT）已删掉——那台机器会自己把料送到下一格，
## 玩家省下来的不是操作而是脑子；托盘反过来，第一次逼玩家"手上腾不出来时先放哪儿"。

enum Mode { SOURCE, PROCESS, DELIVER, WASH, RACK, TRASH, TRAY }

signal delivered(item: ItemDef)
## 联机：慢活儿做完了，成果该交给哪位远端的客人（peer_id）而不是本地玩家
signal remote_result(peer_id: int, item_id: StringName)

@export var mode: Mode = Mode.PROCESS
@export var label_text: String = "工位"
@export var art: Texture2D                   # 工位贴图（不同工位挂不同图）
@export var show_name := true                # 名字贴着物体，个别工位（出餐口）让位给柜台
@export var steam := false                   # 加工时往上冒热气
@export var bubbles := false                 # 油面气泡（只给炸锅）+ 滋滋声
@export var source_item: ItemDef          # SOURCE：无限供料
@export var recipes: Array = []            # PROCESS：可做的配方（Recipe）
@export var wash_time := 1.4               # WASH：洗一只盘子要多久
## 加工时得有人在旁边盯着才推进（灶上的活儿）。饮料机、甜筒机这种自己会转的不填。
@export var needs_company := false

const WATCH_RANGE := 300.0                 # "在身边"的判定半径（像素）
const TICK := 0.1
const DIRTY_MAX := 6                       # 出餐口最多堆这么多脏盘子，再多就挡住台面了
const BURNT_TEX := "res://assets/textures/item_burnt.png"
var slot: ItemDef = null                   # 已出炉、等人取走
var active: Recipe = null                  # 当前正在填/正在加工的配方
var collected: Array[StringName] = []       # 已经收下的料
var progress := 0.0
var burn_accum := 0.0
var _burn_t := 0.0                   ## 倒计时条自己的时间轴（用来做最后三成的闪烁）
## 0 = 空闲/待放料，1 = 加工中，2 = 已出炉，3 = 焦糊
var state: int = 0
var dirty := 0                             # DELIVER：台面上堆了几只脏盘子
var staff_cycle := false
var washing := false                       # WASH：正在洗
var remote_owner := 0                      # 联机：这一下是谁按的，慢活儿做完把成果寄回给他
var _watched := true                       # PROCESS：上一帧有没有人盯着（只在变化时刷 UI）
var _wash_t := 0.0
var _rack_shown := -1
## TRAY：托盘上放着的那一件东西（空手来取、手上有东西来放，一次只放一件）
var tray_item: ItemDef = null
var extra := preload("res://stations/station_extra.gd").new()
## 新手任务标"现在该来这儿"用的：不管玩家离得多远，台子自己在呼吸 + 头顶跳箭头
var hint := false
var _hint_t := 0.0
var _hint_arrow: Label = null

@onready var visual: Sprite2D = $Surface/Visual
@onready var shadow: Sprite2D = $Surface/Shadow
@onready var glow: Panel = $Surface/Glow
@onready var name_label: Label = $Surface/Name
@onready var item_label: Label = $Surface/ItemLabel
@onready var item_icon: Sprite2D = $Surface/ItemIcon
@onready var bar: ProgressBar = $Surface/Bar

var _base_color := Color.WHITE

## 料箱的角标：常态只写"×12"，鼠标悬停 / 手机长按才把名字亮出来。
## 底部那一排料箱原来各挂一行 10px 小字，十二行连成一条噪点，现在收进这颗小牌子。
var badge: Label = null
var _badge_hover := false
var _badge_hold := 0.0
var _badge_release := 0.0
var _badge_named := false

# 动态：热气 / 油泡 / 出锅油星，全部用代码建，不占场景文件
var _fx_steam: CPUParticles2D = null
var _fx_bubbles: CPUParticles2D = null
var _fx_burst: CPUParticles2D = null
var _fx_smoke: CPUParticles2D = null
var _fx_tex: GradientTexture2D = null
## 进度条液面前沿那颗亮珠（_skin_bar 里建）
var _bar_bead: TextureRect = null
var _bar_gloss: TextureRect = null
## 糊了以后锅里那坨东西的焦黑贴图（原图就是一团烧焦的料）
var _tex_burnt: Texture2D = null
var _sizzle: AudioStreamPlayer = null
var cook_visual
var _remote_first := true
var _shimmer := 0.0


const GRID := preload("res://scenes/islands.gd")


func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
		sync_depth()


func sync_depth() -> void:
	# 开局换图、联机同步、玩家把机器搬到另一排时同步画序。
	if is_inside_tree() and get_parent().name == &"Stations":
		z_index = GRID.depth(GRID.cell_of(position).y) + 1


func _ready() -> void:
	super._ready()
	# 只抬高台面上的美术，原点仍用于邻格判断、投掷和存档。
	if get_parent().name == &"Stations":
		set_notify_local_transform(true)
		sync_depth()
		$Surface.position.y = -14
		shadow.position = Vector2(5, 4)
		shadow.scale = Vector2(0.62, 0.21)
		name_label.z_index = 4
		item_label.z_index = 4
		bar.z_index = 4
	if mode == Mode.TRAY or name == &"RiceCooker":
		add_to_group(&"warmers")
	name_label.text = label_text + _stars() if show_name else ""
	if name == &"OnionBox":
		art = preload("res://core/snack_art.gd").icon("onion_box")
		visual.scale = ART_SCALE * (512.0 / 384.0)
	if art:
		visual.texture = art
		_ground_visual(art)
	UIStyle.paint(glow, UIStyle.GOLD, Color(0, 0, 0, 0), 999, 0)
	glow.modulate.a = 0.0
	item_icon.visible = false
	# 设备的贴图是运行时加进来的，会盖住场景里原有的图标；抬一层让"里面有什么"始终看得见
	item_icon.z_index = 2
	item_label.z_index = maxi(item_label.z_index, 2)
	if mode in [Mode.PROCESS, Mode.TRAY, Mode.WASH]:
		cook_visual = preload("res://stations/cook_visual.gd").new()
		$Surface.add_child(cook_visual)
		cook_visual.setup(self)
	_build_fx()
	Settings.changed.connect(_refresh_fx)
	_skin_bar()
	_build_badge()
	_sync_sizzle()
	_keep_label_on_screen()
	_refresh()


## 进度条换皮：深色凹槽 + 胶囊填充，做成"玻璃管里灌液体"。
##
## 填充不能用纯色：ProgressBar 的 fill 只吃 StyleBox，所以这里喂一张
## 24×12 的程序贴图（上亮下暗的竖向渐变 + 两端圆角），再用 9-patch 平铺中间，
## 圆角就不会被拉变形。填充仍是白色亮度，颜色一律由 bar.modulate 染。
## 另有两样补光：上半截的高光条（Gloss）和跟着液面前后走的一颗小亮珠（Bead）。
func _skin_bar() -> void:
	if bar == null:
		return
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.09, 0.06, 0.04, 0.74)
	bg.set_corner_radius_all(5)
	bg.set_border_width_all(1)
	bg.border_color = Color(1.0, 0.96, 0.88, 0.16)
	bg.shadow_color = Color(0.0, 0.0, 0.0, 0.20)
	bg.shadow_size = 2
	bg.shadow_offset = Vector2(0, 1)
	bar.add_theme_stylebox_override("background", bg)

	var fill := StyleBoxTexture.new()
	fill.texture = _bar_fill_tex()
	# 左右各留 6px 原像素（那两段是圆角），中间平铺，横向拉伸不会把胶囊头拉扁
	fill.texture_margin_left = 8.0
	fill.texture_margin_right = 8.0
	fill.texture_margin_top = 0.0
	fill.texture_margin_bottom = 0.0
	fill.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	fill.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	bar.add_theme_stylebox_override("fill", fill)

	# 玻璃感：条的上半截铺一层从白到透明的渐变，无论 fill 被染成什么色，
	# 都像有光从上方打下来
	var gloss := TextureRect.new()
	gloss.name = "Gloss"
	gloss.texture = _gloss_texture()
	gloss.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gloss.stretch_mode = TextureRect.STRETCH_SCALE
	gloss.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gloss.position = Vector2(3, 1)
	gloss.size = Vector2(bar.size.x - 6.0, 3.0)
	bar.add_child(gloss)
	_bar_gloss = gloss

	# 液面前沿那颗小亮珠：走到哪儿亮到哪儿，"还剩多少"不看数字也看得见
	var bead := TextureRect.new()
	bead.name = "Bead"
	bead.texture = _bead_texture()
	bead.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bead.stretch_mode = TextureRect.STRETCH_SCALE
	bead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bead.size = Vector2(10, 10)
	bead.position = Vector2(0, 1)
	bead.modulate = Color(1, 1, 1, 0.0)
	bar.add_child(bead)
	_bar_bead = bead


## 填充贴图：24×12，上亮下暗 + 两端半圆（r=5，几乎就是胶囊头），配 9-patch 用
func _bar_fill_tex() -> ImageTexture:
	var w := 24
	var h := 12
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var r := 5.0
	for x in w:
		for y in h:
			var t := float(y) / float(h - 1)
			# 顶上一道亮边，往下压到 0.52，看着像有体积的液体而不是一张色块
			var lum := 1.0 if t < 0.12 else lerpf(1.0, 0.45, (t - 0.12) / 0.88)
			# 底部再收一点暗，做出"管子内壁"的滚圆感
			if t > 0.86:
				lum *= lerpf(1.0, 0.82, (t - 0.86) / 0.14)
			# 右端（= 液面前沿）挑亮一档：9-patch 会把这段原样保留，
			# 于是不管条多长，液面那儿永远有一道亮边
			if x >= w - 7:
				lum = clampf(lum * 1.28, 0.0, 1.0)
			var cx := clampf(float(x), r, float(w - 1) - r)
			var cy := clampf(float(y), r, float(h - 1) - r)
			var d := Vector2(float(x) - cx, float(y) - cy).length()
			var a := 1.0
			if d > r:
				a = 0.0
			elif d > r - 1.0:
				a = 1.0 - (d - (r - 1.0))
			img.set_pixel(x, y, Color(lum, lum, lum, a))
	return ImageTexture.create_from_image(img)


## 液面前沿的亮珠：中心白、外圈透明的径向渐变
func _bead_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0.0)
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 16
	t.height = 16
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	return t


## 每帧把亮珠挪到液面前沿、把高光条裁到液面宽度；
## 没在显示进度时这两样都藏掉，免得空槽上也挂着一层高光。
func _tick_bar_sheen() -> void:
	if bar == null:
		return
	var shown := bar.modulate.a > 0.05 and bar.value > 0.5 and bar.value < 99.5
	var w := bar.size.x * clampf(bar.value / 100.0, 0.0, 1.0)
	if _bar_gloss:
		_bar_gloss.visible = shown
		if shown:
			_bar_gloss.size.x = maxf(w - 6.0, 1.0)
	if _bar_bead == null:
		return
	_bar_bead.modulate.a = 0.85 if shown else 0.0
	if not shown:
		return
	var x := maxf(w - _bar_bead.size.x * 0.5, 0.0)
	_bar_bead.position = Vector2(minf(x, bar.size.x - _bar_bead.size.x), 1.0)


## 上亮下透的竖直渐变（给进度条当高光用）
func _gloss_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 1.0, 1.0, 0.50))
	grad.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 8
	tex.height = 16
	return tex


## 料箱右下角那颗小牌子：常态只有一个"×12"，指向/长按才把名字亮出来
func _build_badge() -> void:
	if mode != Mode.SOURCE:
		return
	badge = Label.new()
	badge.name = "Badge"
	badge.add_theme_font_size_override("font_size", 13)
	badge.add_theme_color_override("font_color", Color(1, 0.86, 0.42, 1))
	badge.add_theme_color_override("font_outline_color", Color(0.09, 0.06, 0.03, 0.9))
	badge.add_theme_constant_override("outline_size", 4)
	var sb := UIStyle.card(Color(0.15, 0.10, 0.06, 0.72), 9, Color(1, 0.92, 0.72, 0.20), 1, 0)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 2
	badge.add_theme_stylebox_override("normal", sb)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_STOP
	badge.z_index = 3
	badge.mouse_entered.connect(func(): _badge_hover = true; _refresh_badge())
	badge.mouse_exited.connect(func(): _badge_hover = false; _refresh_badge())
	badge.gui_input.connect(_on_badge_input)
	add_child(badge)
	_refresh_badge()


func _on_badge_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton or ev is InputEventScreenTouch:
		if ev.pressed:
			_badge_hold = 0.16          # 按住一会儿就算"长按"（手机上没有悬停）
			_badge_release = 0.0
		else:
			_badge_hold = 0.0
			_badge_release = 1.6        # 松手后再留一会儿名字，够看清
			_badge_named = false


func _tick_badge(delta: float) -> void:
	if badge == null:
		return
	if _badge_hold > 0.0:
		_badge_hold -= delta
		if _badge_hold <= 0.0:
			_badge_named = true
			_refresh_badge()
	elif _badge_release > 0.0:
		_badge_release -= delta
		if _badge_release <= 0.0:
			_refresh_badge()


## 角标文字：常态"×12"；名字亮出来时写"土豆箱 ×12"；空了就写"空"
func _refresh_badge() -> void:
	if badge == null:
		return
	var left := GameState.stock_of(source_item.id) if source_item else 0
	var named := _badge_hover or _badge_named
	if left <= 0:
		badge.text = "%s · 空" % label_text if named else "空"
		badge.add_theme_color_override("font_color", Color(1, 0.56, 0.42, 1))
	elif left <= 2:
		badge.text = "%s ×%d" % [label_text, left] if named else "×%d" % left
		badge.add_theme_color_override("font_color", Color(1, 0.62, 0.35, 1))
	else:
		badge.text = "%s ×%d" % [label_text, left] if named else "×%d" % left
		badge.add_theme_color_override("font_color", Color(1, 0.86, 0.42, 1))
	# Label 按文字算最小尺寸：先 reset 再顶到右下角，不压住料箱主体
	badge.reset_size()
	badge.size = badge.get_minimum_size()
	var bx := 12.0
	if global_position.x > 940.0:
		bx = -badge.size.x - 12.0      # 右半边的料箱往左挂，别被右下投掷轮盘压住
	badge.position = Vector2(bx, -badge.size.y - 16.0)


## 台面文字：名字和动态提示错开两行（提示一长就会横向盖住旁边台子的名字）。
## 不做色块底片——那等于给每个字贴一块深色补丁，压坏了柜台本身的画面；
## 观感照参考图的做法：白字 + 深棕描边 + 一点点投影，直接浮在画面上。
func _keep_label_on_screen() -> void:
	if item_label == null:
		return
	_place_labels()


## 文本变了才重排（_refresh 每帧都在跑）
func _place_labels() -> void:
	if item_label == null or name_label == null:
		return
	var key := "%s|%s|%s" % [name_label.text, name_label.visible, item_label.text]
	if get_meta("label_key", "") == key:
		return
	set_meta("label_key", key)
	_lay_label(name_label, -82.0)
	_lay_label(item_label, -106.0)


## 按文字实际宽度居中；贴屏幕边才整体挪进来。以前整块固定 124 宽的框一起平移，
## 贴边柜子的字就跑到柜子一边去了。
func _lay_label(lab: Label, y: float) -> void:
	var w := maxf(lab.get_minimum_size().x, 1.0)
	var h := maxf(lab.get_minimum_size().y, 1.0)
	var gx := global_position.x
	var x := -w * 0.5
	if gx + x < 6.0:
		x = 6.0 - gx
	elif gx + x + w > 1274.0:
		x = 1274.0 - w - gx
	lab.size = Vector2(w, h)
	lab.position = Vector2(x, y)


## 道具"站在"台面上：按贴图的不透明包围盒，把**可见底边**对齐到台面前沿。
## 素材 512² 四周留白深浅不一（底边留白 15~95px），只对齐贴图中心必然有一半道具看着在飘。
const GROUND_Y := 8.0        # 可见底边落在工位中心往下 8px（台面前沿内侧，不压柜门）
## 贴图不透明底边距离中心的像素数。关卡加载时不从显卡逐张读回。
## 替换原图后运行 -Cases gear，会报出需更新的文件和新值。
const ART_BOTTOM := {
	"st_assemble.png": 187, "st_board.png": 193, "st_box_bun.png": 173,
	"st_box_chicken.png": 241, "st_box_cup.png": 171, "st_box_egg.png": 173,
	"st_box_lettuce.png": 204, "st_box_patty.png": 161, "st_box_potato.png": 207,
	"st_box_rice.png": 200, "st_box_steak.png": 216, "st_box_tomato.png": 200,
	"st_delivery.png": 209, "st_drink.png": 229, "st_flour.png": 230,
	"st_fryer.png": 199, "st_grill.png": 205, "st_icecream.png": 199,
	"st_onion.png": 206, "st_rack.png": 197, "st_ricecooker.png": 231,
	"st_sink.png": 235, "st_toaster.png": 241, "st_trash.png": 235,
	"st_tray.png": 159, "st_wok.png": 230,
}


func _ground_visual(art: Texture2D) -> void:
	if visual == null or art == null:
		return
	var file := art.resource_path.get_file()
	var bottom_from_center: float
	if ART_BOTTOM.has(file):
		bottom_from_center = float(ART_BOTTOM[file])
	elif art.has_meta(&"art_bottom"):
		bottom_from_center = float(art.get_meta(&"art_bottom"))
	else:
		# 新加的贴图仍能对齐，尺寸只算一次。
		var img := art.get_image()
		if img == null:
			return
		var used := img.get_used_rect()
		if used.size.y <= 0:
			return
		bottom_from_center = used.end.y - img.get_height() * 0.5
		art.set_meta(&"art_bottom", bottom_from_center)
	visual.position.y = GROUND_Y - bottom_from_center * visual.scale.y


## 托盘上的物件只是浮在台面中间的一枚小图标：台子本身是画出来的浅木盘，
## 东西放上去就是"落进盘子里"，不用再铺一层会动的胶带。
func _tray_icon_pose() -> void:
	if item_icon == null:
		return
	item_icon.scale = Vector2(0.17, 0.17)
	item_icon.position = Vector2(0, -16)


# ---------------------------------------------------------------- 配方

func _pool() -> Array[Recipe]:
	var out: Array[Recipe] = []
	for r in recipes:
		if r is Recipe:
			out.append(r)
	return out


## 预览、键盘、触控、投掷和员工共用同一判定。每次都拿已放材料与候选配方逐份比对。
## 不锁死第一样原料命中的菜名，双层堡的两块饼必须各占一个位置。
func _recipe_for(item: ItemDef) -> Recipe:
	if item == null:
		return null
	for r in _pool():
		if not r.inputs.has(item.id) or not GameState.knows_output(r.output_item):
			continue
		var remaining := r.inputs.duplicate()
		var fits := true
		for id in collected:
			if not remaining.has(id):
				fits = false
				break
			remaining.erase(id)
		if fits and remaining.has(item.id):
			return r
	return null


func _accept(item: ItemDef) -> bool:
	return _recipe_for(item) != null


# ---------------------------------------------------------------- 交互

func offline() -> bool:
	return GameState.life.outage_left > 0 and String(name) == GameState.life.breakdown


func prompt(player) -> String:
	if offline():
		return "[E] 花 ¥12 修理，或等 %d 秒" % ceili(GameState.life.outage_left)
	match mode:
		Mode.SOURCE:
			if source_item == null:
				return ""
			if GameState.stock_of(source_item.id) <= 0:
				return "%s · 没货了（打烊后进货）" % label_text
			return "[E] 取一个「%s」" % source_item.display_name
		Mode.PROCESS:
			return _process_prompt()
		Mode.DELIVER:
			return _deliver_prompt()
		Mode.WASH:
			return _wash_prompt()
		Mode.RACK:
			var held := GameState.hand
			if held and held.id == &"plate":
				return "[E] 把盘子放回架子（架上 %d）" % GameState.plates_clean
			if held and held.needs_plate:
				if GameState.plates_clean <= 0:
					return "「%s」要装盘，可架上没干净盘子了" % held.display_name
				return "[E] 给「%s」装盘（用掉 1 只，架上 %d）" % [held.display_name, GameState.plates_clean]
			return "盘子架 · 架上 %d 只" % GameState.plates_clean
		Mode.TRASH:
			if GameState.hand:
				return "[E] 丢掉「%s」" % GameState.hand.display_name
			return "垃圾桶（手上有东西才能扔）"
		Mode.TRAY:
			if GameState.hand and tray_has_room():
				return "[E] 存入「%s」" % GameState.hand.display_name
			if tray_item != null:
				if GameState.hand == null:
					return "[E] 拿起托盘里的「%s」" % tray_item.display_name
				return "托盘上放着「%s」（手先空出来）" % tray_item.display_name
			if GameState.hand:
				return "[E] 把「%s」放在托盘上" % GameState.hand.display_name
			return "空托盘 · 可放两件" if GameState.level_of(name) >= 2 else "空托盘 · 只能放一件"
	return ""


func _deliver_prompt() -> String:
	var hand := GameState.hand
	if hand == null:
		if dirty > 0:
			return "[E] 收起 %d 只脏盘子" % dirty
		return "出餐窗口"
	if hand.id == &"dirty_plate":
		return "脏盘子 → 拿去水槽洗"
	if hand.needs_plate:
		return "「%s」还没装盘 → 先去盘子架装一下" % hand.display_name
	if hand.price <= 0:
		return "这个不能出餐"
	if hand.on_plate and dirty >= DIRTY_MAX:
		return "窗口已满，先收走脏盘子"
	return "[E] 出餐"


func _wash_prompt() -> String:
	if washing:
		return "洗盘子… %d%%" % int(clampf(_wash_t / maxf(wash_time, 0.01), 0.0, 1.0) * 100.0)
	var hand := GameState.hand
	if hand == null:
		return "水槽 · 拿脏盘子来洗"
	if hand.id == &"dirty_plate":
		return "[E] 洗这只盘子"
	if hand.id == &"plate":
		return "手上这只已经干净了 → 放回盘子架"
	return "水槽 · 只洗盘子"


func has_dispenser() -> bool:
	return name == &"IceCreamMachine" and state == 0 and not GameState.hand and GameState.owns_recipe(&"ice_cream")


func _process_prompt() -> String:
	if has_dispenser():
		return "[E] 装蛋筒制冰淇淋" if GameState.stock_of(&"cone") > 0 else "蛋筒用完了，去商店补货"
	if GameState.hand and extra.can_add(self, GameState.hand):
		return "[E] 第二份放入「%s」" % GameState.hand.display_name
	if not GameState.hand and extra.result(self):
		return "[E] 拿走「%s」%s" % [extra.result(self).display_name, "  ×%d" % extra.servings if extra.servings > 1 else ""]
	if state == 1:
		if not _attended():
			return "%s · 回来看一眼才继续" % label_text
		return "%s · %d%%" % [label_text, int(progress * 100.0)]
	if state == 2:
		return "[E] 拿走「%s」" % slot.display_name if GameState.hand == null else "手上先空出来"
	if state == 3:
		return "[E] 拿走焦块（糊了，不能卖）" if GameState.hand == null else "手上先空出来"
	if collected.is_empty():
		if GameState.hand and _accept(GameState.hand):
			return "[E] 放入「%s」" % GameState.hand.display_name
		return "%s · 空闲" % label_text

	if GameState.hand and _accept(GameState.hand):
		return "[E] 放入「%s」（还差 %s）" % [GameState.hand.display_name, _missing_text()]
	if GameState.hand == null:
		return "[E] 取回「%s」（还差 %s）" % [_name_of(collected[-1]), _missing_text()]
	return "还差 %s" % _missing_text()


## 这台子现在有没有人盯着。needs_company = false 的（机器类）一律算有人。
## 拉回玩家/小工的判定走 group，别在这儿硬编码玩家路径。
func _attended() -> bool:
	var extra_range := 0
	if RunMode.flavor.playing:
		var f = RunMode.flavor
		if f.has(19) or (f.has(18) and String(name).begins_with("Fryer")) or (f.has(6) and name==&"CuttingBoard"):
			return true
		if f.has(20):
			extra_range = 60
	if not needs_company or (name == &"CuttingBoard" and GameState.level_of(name) >= 3):
		return true
	for n in get_tree().get_nodes_in_group(&"watchers"):
		if n is Node2D and n.is_visible_in_tree() \
			and global_position.distance_to((n as Node2D).global_position) <= WATCH_RANGE + extra_range:
			return true
	return false


func can_interact(player) -> bool:
	if GameState.preparing:
		return false
	if offline():
		return GameState.hand == null
	match mode:
		Mode.SOURCE:
			return GameState.hand == null and source_item != null \
				and GameState.stock_of(source_item.id) > 0
		Mode.PROCESS:
			if has_dispenser():
				return GameState.stock_of(&"cone") > 0
			if GameState.hand and extra.can_add(self, GameState.hand):
				return true
			if not GameState.hand and extra.result(self):
				return true
			if state == 1:
				return false
			if state == 2:
				return GameState.hand == null
			# 糊了：空手就能把焦块拎走（锅堵着，得先清出来）
			if state == 3:
				return GameState.hand == null and slot != null
			if GameState.hand == null:
				return not collected.is_empty()
			return _accept(GameState.hand)
		Mode.DELIVER:
			if GameState.hand == null:
				return dirty > 0
			if GameState.hand.on_plate and dirty >= DIRTY_MAX:
				return false
			if GameState.hand.price <= 0 or not GameState.owns_recipe(GameState.hand.id):
				return false
			return true
		Mode.WASH:
			return not washing and GameState.hand != null and GameState.hand.id == &"dirty_plate"
		Mode.RACK:
			var held := GameState.hand
			if held == null:
				return false
			if held.id == &"plate":
				return true
			# 要装盘的菜：架上有干净盘子才能换盘装版
			return held.needs_plate and GameState.knows_output(held) and GameState.plates_clean > 0
		Mode.TRASH:
			return GameState.hand != null
		Mode.TRAY:
			return tray_has_room() if GameState.hand else tray_item != null
	return false


## 这一下按下去到底在干什么。HUD 右下角的交互按钮靠它换图标，
## 所以判定必须和 can_interact() / prompt() 说同一件事。
func action_kind() -> StringName:
	match mode:
		Mode.SOURCE:
			return &"take"
		Mode.PROCESS:
			if has_dispenser():
				return &"put"
			if state == 2 and not GameState.hand:
				return &"out"
			if GameState.hand == null:
				return &"back"
			return &"put"
		Mode.DELIVER:
			return &"take" if GameState.hand == null else &"deliver"
		Mode.WASH:
			return &"wash"
		Mode.RACK:
			var held := GameState.hand
			if held and held.id != &"plate" and held.needs_plate:
				return &"plate"
			return &"rack"
		Mode.TRASH:
			return &"trash"
		Mode.TRAY:
			return &"out" if GameState.hand == null else &"put"
	return &""


## 任务高亮：头顶浮一个会跳的小箭头，台子自己也会呼吸
func set_hint(v: bool) -> void:
	if hint == v:
		return
	hint = v
	if v and _hint_arrow == null:
		var l := Label.new()
		l.text = "▼"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.size = Vector2(44, 30)
		l.position = Vector2(-22, -110)
		l.add_theme_font_size_override("font_size", 26)
		l.add_theme_color_override("font_color", Color(1.0, 0.63, 0.16))
		l.add_theme_color_override("font_outline_color", Color(0.30, 0.21, 0.13))
		l.add_theme_constant_override("outline_size", 6)
		l.z_index = 5
		add_child(l)
		_hint_arrow = l
	if _hint_arrow:
		_hint_arrow.visible = v
	_refresh()


func _glow_alpha() -> float:
	if hint:
		return 0.52 if Settings.low_motion else 0.34 + 0.30 * absf(sin(_hint_t * 2.2))
	return 0.5 if focused else 0.0


func on_press(player) -> void:
	var was_busy := state == 1
	var had_lane := extra.lane != null
	var was_washing := washing
	if offline():
		GameState.life.repair(true)
		return
	match mode:
		Mode.SOURCE:
			if GameState.hand == null and source_item:
				if GameState.take_stock(source_item.id):
					GameState.pick(source_item)
					if player and player.has_method("reach_for"):
						player.reach_for(global_position)
					Sfx.play(&"paper" if source_item.id == &"potato" else &"pickup", -9.0, randf_range(0.96, 1.05))
				else:
					EventBus.toast.emit("「%s」用完了，打烊后进货" % source_item.display_name)
		Mode.PROCESS:
			_process_press()
		Mode.DELIVER:
			_deliver_press()
		Mode.WASH:
			_wash_press()
		Mode.RACK:
			var held := GameState.hand
			if held == null:
				pass
			elif held.id == &"plate":
				GameState.clear_hand()
				GameState.add_plate()
				Sfx.play(&"put", -6.0, 1.08)
				EventBus.toast.emit("盘子架 +1（共 %d 只）" % GameState.plates_clean)
			elif held.needs_plate:
				var plated := StationLibrary.plated_of(held)
				if plated and GameState.owns_recipe(plated.id) and GameState.plates_clean > 0:
					GameState.plates_clean -= 1
					GameState.pick(plated)
					Sfx.play(&"put", -6.0, 1.16)
					EventBus.toast.emit("装好盘了：%s（架上还剩 %d 只）" % [plated.display_name, GameState.plates_clean])
		Mode.TRASH:
			if GameState.hand:
				var gone := GameState.hand.display_name
				if GameState.hand.id not in [&"burnt", &"waste"]:
					GameState.ledger.add_count("discarded", gone)
				GameState.clear_hand()
				Sfx.play(&"put", -4.0, 0.72)
				EventBus.toast.emit("扔掉了「%s」" % gone)
		Mode.TRAY:
			_tray_press()
	if Net.is_host() and is_instance_valid(Net.kitchen):
		var coop = Net.kitchen.coop
		if (not was_busy and state == 1 and not had_lane) or (not had_lane and extra.lane):
			coop.register(coop.actor).made += 1
		if not was_washing and washing:
			coop.register(coop.actor).wash += 1
	_refresh()


func tray_has_room() -> bool:
	return tray_item == null or (GameState.level_of(name) >= 2 and extra.second == null)


func take_tray() -> ItemDef:
	var item := tray_item
	tray_item = extra.second
	extra.second = null
	_refresh()
	return item


func _tray_press() -> void:
	if GameState.hand and tray_has_room():
		receive_item(GameState.take_hand())
		Sfx.play(&"put", -6.0, 1.18)
	elif not GameState.hand and tray_item:
		GameState.pick(take_tray())
		Sfx.play(&"pickup", -8.0, 1.04)


func keeps_warm(guest) -> bool:
	if not visible or GameState.level_of(name) < 3:
		return false
	if mode == Mode.TRAY:
		return (tray_item != null and guest.wants(tray_item)) or (extra.second != null and guest.wants(extra.second))
	if name == &"RiceCooker" and state == 2:
		for i in guest.orders.size():
			if not guest.done[i] and StationLibrary.inputs_of(guest.orders[i]).has(&"rice_raw"):
				return true
	return false


## 别的工位往这儿塞东西用（出餐口、托盘都走这一条）
func receive_item(item: ItemDef) -> bool:
	match mode:
		Mode.TRAY:
			if item == null or not tray_has_room():
				return false
			if tray_item:
				extra.second = item
			else:
				tray_item = item
			_refresh()
			return true
		Mode.DELIVER:
			if not visible or item == null or item.price <= 0 or item.needs_plate or not GameState.owns_recipe(item.id):
				return false
			if item.on_plate and dirty >= DIRTY_MAX:
				return false
			delivered.emit(item)
			_refresh()
			return true
		Mode.PROCESS:
			return feed(item)
	return false


## 出餐：手上有能出的成品就收下。带盘的成品只在台面留一只脏盘（盘子早在装盘时就用掉了）
## 联机客户端专用：房主那边已经算完了，这边只照着摆样子，绝不推进任何逻辑。
## 数据格式和 systems/net/net_sync.gd 里的 _pack_station() 一一对应。
func apply_remote(d: Array) -> void:
	var previous := state
	var old_progress := progress
	var old_done: bool = extra.done
	var old_warn: bool = cook_visual and not cook_visual.warning().is_empty()
	slot = StationLibrary.find_item(StringName(d[0])) if String(d[0]) != "" else null
	state = int(d[1])
	progress = float(d[2])
	dirty = int(d[3])
	washing = bool(d[4])
	collected.clear()
	for x in d[5]:
		collected.append(StringName(x))
	tray_item = StationLibrary.portion(StringName(d[6]), d[12] if d.size() > 12 else {})
	if d.size() > 7:
		extra.restore(self, d[7])
	if d.size() > 11:
		global_position = d[8]
		var idx := int(d[9])
		active = _pool()[idx] if idx >= 0 and idx < _pool().size() else null
		burn_accum = float(d[10])
		_wash_t = float(d[11])
	_refresh()
	if cook_visual:
		if _remote_first:
			cook_visual.reset()
		elif Net.is_client() and not Net.inputs_locked():
			if name in [&"Fryer", &"Fryer2"]:
				if previous == 1 and state == 2 or (extra.done and not old_done):
					Sfx.play(&"lift", -10)
				elif state == 1 and previous == 0:
					Sfx.play(&"immerse", -9)
			elif name == &"CuttingBoard" and state == 1:
				if previous == 0:
					Sfx.play(&"cut", -9)
				elif old_progress < 0.53 and progress >= 0.53:
					Sfx.play(&"cut_second", -12)
			if not old_warn and not cook_visual.warning().is_empty():
				Sfx.play(&"alarm", -6)
		_remote_first = false
	if washing:
		bar.value = clampf(_wash_t / maxf(wash_time, 0.01), 0.0, 1.0) * 100.0


## 出餐口台面上那几只脏盘子（客户端照着画）
func apply_remote_dish_count(n: int) -> void:
	dirty = n
	_refresh()


func _deliver_press() -> void:
	var hand := GameState.hand
	if hand == null:
		if dirty > 0:
			dirty -= 1
			GameState.pick(StationLibrary.find_item(&"dirty_plate"))
			Sfx.play(&"pickup", -9.0, 1.02)
		return
	if hand.price <= 0 or not GameState.owns_recipe(hand.id):
		if hand.needs_plate:
			EventBus.toast.emit("「%s」得先去盘子架装盘" % hand.display_name)
			Sfx.play(&"lost", -16.0, 1.2)
		return
	if hand.on_plate and dirty >= DIRTY_MAX:
		return
	# 只有真正交到顾客手里才算用过一只盘子，送错窗口的整盘退回。
	delivered.emit(GameState.take_hand())
	if not GameState.hand:
		GameState.hand_dirty_marked = false


func staff_wash() -> bool:
	if washing or mode != Mode.WASH:
		return false
	staff_cycle = true
	extra.wash_count = 1 + (_collect_dirty(2) if GameState.level_of("Sink") >= 2 else 0)
	washing = true
	_wash_t = 0
	_refresh()
	return true


func _wash_press() -> void:
	if washing:
		return
	if GameState.hand == null or GameState.hand.id != &"dirty_plate":
		return
	GameState.clear_hand()
	extra.wash_count = 1
	if GameState.level_of("Sink") >= 2:
		extra.wash_count += _collect_dirty(2)
	washing = true
	_wash_t = 0.0
	Sfx.play(&"put", -8.0, 1.24)


func _process_press() -> void:
	if has_dispenser():
		if GameState.take_stock(&"cone") and not feed(StationLibrary.find_item(&"cone")):
			GameState.add_stock(&"cone")
		return
	if state > 0:
		if GameState.hand:
			if extra.add(self, GameState.hand):
				GameState.clear_hand()
				Sfx.play(&"put", -8.0)
		else:
			var item := extra.take(self)
			if item:
				GameState.pick(item)
				_burst()
				Sfx.play(&"pickup", -6.0)
				if item.id == &"burnt":
					EventBus.toast.emit("走近垃圾桶点「扔掉」" if ScreenFit.touch else "走近垃圾桶按 E 扔掉焦块")
		return

	# 空手：把刚放进去的料退回来（放错了能自救）
	if GameState.hand == null:
		if collected.is_empty():
			return
		var last_id: StringName = collected.pop_back()
		GameState.pick(_item_of(last_id))
		Sfx.play(&"put", -10.0, 1.15)
		if collected.is_empty():
			active = null
			state = 0
		return

	var match_recipe := _recipe_for(GameState.hand)
	if match_recipe == null:
		return
	active = match_recipe
	collected.append(GameState.take_hand().id)
	Sfx.play(&"put", -8.0, randf_range(0.95, 1.05))
	if active and collected.size() >= active.needed_count():
		state = 1
		progress = 0.0
		extra.begin(self)
		_splash_fx()


## 硬边小圆：油点是"溅出来的一颗"，边缘不能像雾那样散
func _dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.58, 0.84, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.98),
		Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.0),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 32
	t.height = 32
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


# ---------------------------------------------------------------- 下锅那一下

## 料刚进锅/进烤盘：几粒油点往外炸开，配一声"滋"。
## 只用 CPUParticles2D 现场生成，不新增任何素材；暂停时定时器也照跑（process_always）。
func _splash_fx() -> void:
	if not is_inside_tree():
		return
	if name in [&"Fryer", &"Fryer2"]:
		Sfx.play(&"immerse", -6.0)
	elif name in [&"Grill", &"Wok"]:
		Sfx.play(&"scrape", -9.0)
	elif name == &"CuttingBoard":
		Sfx.play(&"cut", -7.0)
		return
	else:
		return
	if Settings.low_motion:
		return
	# 先闪一下：一小团暖光从锅底铺开又收掉，油点有了它才"炸得开"
	var flash := Sprite2D.new()
	flash.texture = _blob()
	flash.position = Vector2(0, -24)
	flash.scale = Vector2(0.35, 0.28)
	flash.modulate = Color(1.0, 0.84, 0.56, 0.42)
	flash.z_index = 2
	add_child(flash)
	var ft := create_tween()
	ft.set_parallel(true)
	ft.tween_property(flash, "scale", Vector2(1.7, 1.1), 0.26)
	ft.tween_property(flash, "modulate:a", 0.0, 0.26)

	var p := CPUParticles2D.new()
	p.name = "Sizzle"
	p.one_shot = true
	p.emitting = false
	p.amount = 18
	p.lifetime = 0.44
	p.explosiveness = 0.95
	p.texture = _dot()
	p.position = Vector2(0, -24)
	p.direction = Vector2(0, -1)
	p.spread = 72.0
	p.initial_velocity_min = 95.0
	p.initial_velocity_max = 185.0
	p.gravity = Vector2(0, 320)
	p.scale_amount_min = 0.14
	p.scale_amount_max = 0.28
	p.color = Color(1.0, 0.60, 0.16, 1.0)
	p.z_index = 3
	add_child(p)
	p.emitting = true
	var t := get_tree().create_timer(1.1, true)
	# 换场景时节点会先于计时器释放。直接绑定目标，释放时引擎会自动断开连接。
	t.timeout.connect(p.queue_free)
	t.timeout.connect(flash.queue_free)


# ---------------------------------------------------------------- 给小工用
## 加工中、已出炉、组装台（多输入）一律返回空——小工不管这些，那是玩家的活。
func wanted_input() -> StringName:
	if mode != Mode.PROCESS or offline():
		return &""
	if state == 1 or state == 2 or state == 3:
		return &""
	if active == null:
		var pool := _pool()
		if pool.is_empty() or pool[0].inputs.size() != 1:
			return &""
		return pool[0].inputs[0]
	if active.inputs.size() != 1:
		return &""
	if collected.size() >= active.needed_count():
		return &""
	return active.inputs[0]


## 小工专用放料：不走 GameState.hand，直接把一件料塞进去。
## 玩家那条路径（on_press）保持不动，两条路互不影响。
func feed(item: ItemDef) -> bool:
	if mode != Mode.PROCESS or item == null or offline():
		return false
	if state != 0:
		return extra.add(self, item)
	var match_recipe := _recipe_for(item)
	if match_recipe == null:
		return false
	active = match_recipe
	collected.append(item.id)
	Sfx.play(&"put", -14.0, 0.92)
	if active and collected.size() >= active.needed_count():
		state = 1
		progress = 0.0
		burn_accum = 0.0
		extra.begin(self)
		_splash_fx()
	_refresh()
	return true


func _missing_text() -> String:
	if active == null:
		return ""
	var pool: Array[StringName] = []
	for x in active.inputs:
		pool.append(x)
	for c in collected:
		var i := pool.find(c)
		if i >= 0:
			pool.remove_at(i)
	var names: PackedStringArray = []
	for id in pool:
		names.append(_name_of(id))
	return "、".join(names)


func _name_of(id: StringName) -> String:
	var it := _item_of(id)
	return it.display_name if it else String(id)


func _item_of(id: StringName) -> ItemDef:
	if source_item and source_item.id == id:
		return source_item
	for r in _pool():
		if r.output_item and r.output_item.id == id:
			return r.output_item
	return StationLibrary.find_item(id)


# ---------------------------------------------------------------- 推进

## 用真实 delta 推，不用数 tick，这样帧率再低也按秒走
func _process(delta: float) -> void:
	if hint:
		_hint_t = 0.0 if Settings.low_motion else _hint_t + delta
		if glow:
			glow.modulate.a = _glow_alpha()
		if _hint_arrow:
			_hint_arrow.position.y = -110.0 + sin(_hint_t * 4.2) * 5.0
	_tick_badge(delta)
	_tick_bar_sheen()
	if Net.is_client() or offline() or (Net.is_host() and is_instance_valid(Net.kitchen) and not Net.kitchen.running):
		return
	if mode == Mode.PROCESS:
		extra.tick(self, delta)
	if mode == Mode.WASH:
		_wash_tick(delta)
		return
	# 盘子数量随时在变，架子上的数字要跟着变
	if mode == Mode.RACK and GameState.plates_clean != _rack_shown:
		_rack_shown = GameState.plates_clean
		_refresh()
	if mode != Mode.PROCESS or active == null:
		# 糊了以后 active 已经清空，但烟得继续冒
		if mode == Mode.PROCESS and state == 3:
			_tick_burn_fx()
		return
	match state:
		1:
			# 灶上的活儿得有人盯着：走开了就停在那儿，不推进
			var watched := _attended()
			if watched:
				GameState.ledger.busy(label_text, delta)
				var before := progress
				progress = minf(progress + delta * RunMode.arena.speed() * _speed() * GameState.plan.speed(String(name), active.output_item) / maxf(active.process_time, 0.01), 1.0)
				if name == &"CuttingBoard" and before < 0.53 and progress >= 0.53:
					Sfx.play(&"cut_second", -11.0)
				bar.value = progress * 100.0
			if _watched != watched:
				_watched = watched
				_refresh()
			# 油锅在滚：贴图轻微起伏，比粒子更能传达"正在炸"
			if bubbles and visual and not Settings.low_motion:
				_shimmer += delta
				var k := 1.0 + 0.05 * sin(_shimmer * 12.0)
				var base := _modulate()
				visual.modulate = Color(base.r * k, base.g * k, base.b * k, base.a)
			if progress >= 1.0:
				slot = active.output_item
				GameState.plan.completed(slot)
				state = 2
				burn_accum = 0.0
				collected.clear()
				_pop()
				_burst()
				Sfx.play(&"lift" if name in [&"Fryer", &"Fryer2"] else &"done", -9.0)
				_refresh()
			return
		2:
			var limit := GameState.burn_window(name, active)
			if RunMode.flavor.playing and String(name).begins_with("Fryer"):
				if RunMode.flavor.has(4):
					limit = 0
				elif RunMode.flavor.has(2):
					limit *= 2.0
				if RunMode.flavor.event()==13:
					limit *= 1.5
			if limit > 0.0 and not extra.protected(self):
				if burn_accum < limit * 0.7 and burn_accum + delta >= limit * 0.7:
					Sfx.play(&"alarm", -6.0)
				burn_accum += delta
				if burn_accum >= limit:
					# 糊了就变成一团「焦块」卡在锅里：不能卖、也堵着下一单，
					# 得空手按 E 拎起来丢进垃圾桶，锅才腾得出来（state 3）
					GameState.ledger.add_count("discarded", slot.display_name)
					slot = StationLibrary.find_item(&"burnt")
					active = null
					state = 3
					Sfx.play(&"burn", -8.0)
					EventBus.toast.emit("「%s」糊了——焦块得拿走扔掉" % label_text)
					EventBus.station_burnt.emit()
					_refresh()
				else:
					_tick_burn_bar()
			return


## 出炉之后那一小段"还能吃"的时间：进度条从满格往回收，颜色由橙转深红，
## 剩最后三成开始闪——看条就知道离糊还有多久，不用盯灶上的小字。
func _tick_burn_bar() -> void:
	var limit := GameState.burn_window(name, active)
	if limit <= 0.0:
		return
	_burn_t += get_process_delta_time()
	var left := clampf(1.0 - burn_accum / limit, 0.0, 1.0)
	bar.value = left * 100.0
	bar.modulate = _burn_tint(left)
	if not extra.lane:
		item_label.text = ("▲ 快起锅 %.1f 秒" if left <= 0.3 else "还有 %.1f 秒") % (left * limit)
	_tick_burn_fx()


## 红条的颜色：刚出炉偏橙，越接近糊越深，最后 30% 闪一下
func _burn_tint(left: float) -> Color:
	var c := Color(1.0, 0.44, 0.24, 1.0).lerp(Color(0.84, 0.11, 0.09, 1.0), clampf(1.0 - left, 0.0, 1.0))
	if left < 0.3 and not Settings.low_motion:
		c.a = 0.62 + 0.38 * absf(sin(_burn_t * 9.0))
	return c


func _clear_slot() -> void:
	slot = null
	progress = 0.0
	burn_accum = 0.0
	collected.clear()
	active = null
	state = 0


# ---------------------------------------------------------------- 断点续玩：把这一台的状态存成字典 / 摆回去

## 存进存档的一小段：正在加工几成、里面收了哪些料、台面上有几只脏盘子……
## 只存"会变的"，静止的东西（位置、贴图）由场景自己给
func to_snap() -> Dictionary:
	var col: Array = []
	for c in collected:
		col.append(String(c))
	return {
		"state": state,
		"prog": progress,
		"col": col,
		"slot": String(slot.id) if slot else "",
		"active": _active_index(),
		"burn": burn_accum,
		"dirty": dirty,
		"wash": washing,
		"staff_cycle": staff_cycle,
		"wash_t": _wash_t,
		"extra": extra.pack(),
		"tray": String(tray_item.id) if tray_item else "",
		"serving": tray_item.serving if tray_item else {},
	}


## 当前配方在可做列表里的位置（Recipe 没有 id，只能用下标认）
func _active_index() -> int:
	if active == null:
		return -1
	return _pool().find(active)


## 读档恢复：把 to_snap() 那一小段原样摆回去。不动动画、不播声音（避免读档一进来叮当乱响）
func apply_snap(d: Dictionary) -> void:
	collected.clear()
	for c in d.get("col", []):
		collected.append(StringName(String(c)))
	state = clampi(int(d.get("state", 0)), 0, 3)
	progress = clampf(float(d.get("prog", 0.0)), 0.0, 1.0)
	burn_accum = float(d.get("burn", 0.0))
	var sid := StringName(String(d.get("slot", "")))
	slot = StationLibrary.find_item(sid) if sid != &"" else null
	var ai := int(d.get("active", -1))
	var pool := _pool()
	active = pool[ai] if ai >= 0 and ai < pool.size() else null
	dirty = clampi(int(d.get("dirty", 0)), 0, DIRTY_MAX)
	washing = bool(d.get("wash", false))
	staff_cycle = bool(d.get("staff_cycle", false))
	_wash_t = float(d.get("wash_t", 0.0))
	extra.restore(self, d.get("extra", {}))
	if washing and not d.has("extra") and GameState.hand and GameState.hand.id == &"dirty_plate":
		GameState.clear_hand()
	var tid := StringName(String(d.get("tray", "")))
	tray_item = StationLibrary.portion(tid, d.get("serving", {}))
	_watched = true
	_refresh()
	if cook_visual:
		cook_visual.reset()


func _collect_dirty(limit: int) -> int:
	var quantity := 0
	for window in get_parent().get_children():
		if window is Station and window.mode == Mode.DELIVER and window.dirty > 0:
			var amount := mini(limit - quantity, window.dirty)
			window.dirty -= amount
			window._refresh()
			quantity += amount
			if quantity >= limit:
				break
	return quantity


func _wash_tick(delta: float) -> void:
	if not washing and GameState.level_of("Sink") >= 3 and visible:
		extra.auto_cooldown -= delta
		if extra.auto_cooldown <= 0:
			extra.auto_cooldown = 0.45
			extra.wash_count = _collect_dirty(3)
			if extra.wash_count > 0:
				washing = true
				_refresh()
	if not washing:
		return
	GameState.ledger.busy(label_text, delta)
	_wash_t += delta * _speed()
	bar.value = clampf(_wash_t / maxf(wash_time, 0.01), 0.0, 1.0) * 100.0
	if _wash_t < wash_time:
		return
	washing = false
	_wash_t = 0.0
	bar.value = 0.0
	var clean := StationLibrary.find_item(&"plate")
	var washed := maxi(extra.wash_count, 1)
	extra.wash_count = 0
	GameState.ledger.today.plates += washed
	if GameState.level_of("Sink") >= 2 or staff_cycle:
		staff_cycle = false
		GameState.add_plate(washed)
		remote_owner = 0
	elif remote_owner > 0:
		# 这盘是联机搭档按下洗的：干净盘子寄给他，别塞进房主手里
		var who := remote_owner
		remote_owner = 0
		remote_result.emit(who, clean.id if clean else &"")
	elif clean and GameState.hand == null:
		GameState.pick(clean)
	else:
		GameState.add_plate()
	Sfx.play(&"done", -11.0, 1.1)
	EventBus.toast.emit("洗干净了 %d 只盘子" % washed)
	_refresh()


# ---------------------------------------------------------------- 动态

## 一张柔边白点，所有粒子共用；比加载 png 稳，也不会因为贴图过滤出毛边
func _blob() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0),
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 64
	t.height = 64
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


## 边缘淡出的色带：粒子一生出来是透明的，中途最实，最后又淡回去
func _ramp(peak: float) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.7, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, peak), Color(1, 1, 1, peak * 0.6), Color(1, 1, 1, 0.0),
	])
	return g


## 只放大不缩小
func _grow(from: float, to: float) -> Curve:
	var c := Curve.new()
	c.max_value = to + 0.2
	c.add_point(Vector2(0.0, from))
	c.add_point(Vector2(1.0, to))
	return c


func _build_fx() -> void:
	_fx_tex = _blob()

	if steam:
		var p := CPUParticles2D.new()
		p.name = "Steam"
		p.texture = _fx_tex
		p.position = Vector2(0, -66)
		p.amount = 22
		p.lifetime = 1.8
		p.preprocess = 1.0
		p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		p.emission_rect_extents = Vector2(26, 3)
		p.direction = Vector2(0, -1)
		p.spread = 15.0
		p.gravity = Vector2(0, -26)          # 热气自己往上走
		p.initial_velocity_min = 16.0
		p.initial_velocity_max = 34.0
		p.damping_min = 8.0
		p.damping_max = 16.0
		p.angle_min = -14.0
		p.angle_max = 14.0
		p.scale_amount_min = 0.22
		p.scale_amount_max = 0.28
		p.scale_amount_curve = _grow(0.5, 1.7)
		p.color = Color(1.0, 0.97, 0.92, 0.58)
		p.color_ramp = _ramp(0.9)
		p.emitting = false
		add_child(p)
		_fx_steam = p

	if bubbles:
		var b := CPUParticles2D.new()
		b.name = "Bubbles"
		b.texture = _fx_tex
		b.position = Vector2(0, -60)
		b.amount = 16
		b.lifetime = 0.45
		b.preprocess = 0.4
		b.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		b.emission_rect_extents = Vector2(20, 2)
		b.direction = Vector2(0, -1)
		b.spread = 28.0
		b.gravity = Vector2(0, -45)
		b.initial_velocity_min = 26.0
		b.initial_velocity_max = 58.0
		b.scale_amount_min = 0.05
		b.scale_amount_max = 0.1
		b.color = Color(1.0, 0.86, 0.52, 0.9)
		b.color_ramp = _ramp(1.0)
		b.emitting = false
		add_child(b)
		_fx_bubbles = b

	# 出锅油星：平时不开，取走/出炉时打一发
	var s := CPUParticles2D.new()
	s.name = "Burst"
	s.texture = _fx_tex
	s.position = Vector2(0, -54)
	s.amount = 16
	s.lifetime = 0.55
	s.one_shot = true
	s.explosiveness = 0.92
	s.emitting = false
	s.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	s.emission_rect_extents = Vector2(17, 2)
	s.direction = Vector2(0, -1)
	s.spread = 55.0
	s.gravity = Vector2(0, 250)
	s.initial_velocity_min = 70.0
	s.initial_velocity_max = 150.0
	s.scale_amount_min = 0.02
	s.scale_amount_max = 0.045
	s.color = Color(1.0, 0.83, 0.46, 0.9)
	s.color_ramp = _ramp(1.0)
	add_child(s)
	_fx_burst = s

	if bubbles:
		_sizzle = Sfx.loop_player(&"sizzle", -18.0)
		add_child(_sizzle)
		# 搬台时父节点先变为可见，播放器稍后才重新入树。
		_sizzle.tree_entered.connect(_sync_sizzle)
		visibility_changed.connect(_sync_sizzle)

	# 糊锅黑烟：平时不冒，条快见底了才起，真糊了就一直往上卷
	var k := CPUParticles2D.new()
	k.name = "Smoke"
	k.texture = _fx_tex
	k.position = Vector2(0, -52)
	k.amount = 18
	k.lifetime = 1.9
	k.preprocess = 0.8
	k.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	k.emission_rect_extents = Vector2(16, 3)
	k.direction = Vector2(0, -1)
	k.spread = 26.0
	k.gravity = Vector2(0, -30)
	k.initial_velocity_min = 20.0
	k.initial_velocity_max = 40.0
	k.angle_min = -20.0
	k.angle_max = 20.0
	k.scale_amount_min = 0.42
	k.scale_amount_max = 0.68
	k.scale_amount_curve = _grow(1.0, 2.6)
	k.color = Color(0.13, 0.11, 0.10, 0.95)
	k.color_ramp = _ramp(1.0)
	k.emitting = false
	add_child(k)
	_fx_smoke = k

	if ResourceLoader.exists(BURNT_TEX):
		_tex_burnt = load(BURNT_TEX)


## 油锅在做菜时才有滋滋声，闲着时世界是安静的
func _sync_sizzle() -> void:
	if not is_instance_valid(_sizzle) or not _sizzle.is_inside_tree():
		return
	var want: bool = is_visible_in_tree() and (state == 1 or (extra.lane and not extra.done)) and not offline()
	if _sizzle.playing != want:
		_sizzle.playing = want


## 出锅/取走时溅一把油星
func _burst() -> void:
	if _fx_burst == null or Settings.low_motion:
		return
	_fx_burst.restart()


func _refresh_fx() -> void:
	if _fx_steam:
		# 加工中足量，出炉后余温还在冒一点
		_fx_steam.emitting = not Settings.low_motion and (state == 1 or state == 2)
		_fx_steam.modulate.a = 1.0 if state == 1 else 0.5
	if _fx_bubbles:
		_fx_bubbles.emitting = not Settings.low_motion and (state == 1 or (extra.lane and not extra.done))
	_tick_burn_fx()


## 离糊还有多久：条自己在缩，这里再补两样让余光也能扫到的东西——
## 锅口冒黑烟（越接近糊越浓），以及锅里那坨东西转成焦黑贴图。
func _tick_burn_fx() -> void:
	var limit := GameState.burn_window(name, active)
	var heat := 0.0
	if state == 3:
		heat = 1.0
	elif state == 2 and limit > 0.0 and not extra.protected(self):
		var left := clampf(1.0 - burn_accum / limit, 0.0, 1.0)
		# 最后 45% 才开始冒，越往后越急
		if left < 0.45:
			heat = clampf(1.0 - left / 0.45, 0.0, 1.0)
	if _fx_smoke:
		_fx_smoke.emitting = heat > 0.0 and not Settings.low_motion
		if heat > 0.0:
			_fx_smoke.amount = int(round(lerpf(6.0, 18.0, heat)))
			_fx_smoke.modulate.a = lerpf(0.55, 1.0, heat)
	if item_icon and item_icon.visible:
		if heat > 0.0 and _tex_burnt:
			item_icon.texture = _tex_burnt
			item_icon.modulate = Color(1, 1, 1, 1).lerp(Color(0.62, 0.55, 0.50, 1), heat)
		elif heat <= 0.0:
			item_icon.modulate = Color(1, 1, 1, 1)


# ---------------------------------------------------------------- 表现

const ART_SCALE := Vector2(0.130, 0.130)


## 商店里升过级就在名字后面挂星（Lv2 一颗、Lv3 两颗），一眼看出哪台是养过的
func _stars() -> String:
	var lv := GameState.level_of(String(name))
	if lv <= 1:
		return ""
	return " " + "★".repeat(lv - 1)


## 这台机器的速度系数：升一级快 12%，加工 / 洗盘 / 传送带都吃这一项
func _speed() -> float:
	# 与主线相同的备餐时长。老营业断点和竞技对战保留原速度。
	var paced: bool = RunMode.challenge.paced_shift or RunMode.challenge.mode in ["rush","tour"]
	var bonus := RunMode.album.work_rate(RunMode.specialist(),String(name))
	return bonus*GameState.station_speed(String(name))/(0.65 if paced else 1.0)


func _refresh() -> void:
	if cook_visual:
		cook_visual.sync()
	# 台子是被 _apply_plan 摆完位才落到真实坐标的，_ready 那一次避让多半还算在 (0,0)。
	# 每次刷新再对一遍（函数里靠 meta 记住原始 y，重复调用不会越抬越高）
	_keep_label_on_screen()
	if visual:
		visual.modulate = _modulate()
	if glow:
		glow.modulate.a = _glow_alpha()

	# 现在里面有什么，用图标说，不用字
	var shown: ItemDef = null
	if (state == 2 or state == 3) and slot:
		shown = slot
	elif state < 2 and not collected.is_empty():
		shown = _item_of(collected[-1])
	item_icon.visible = shown != null and shown.icon != null and not (cook_visual and cook_visual.replaces_icon())
	if item_icon.visible:
		item_icon.texture = shown.icon

	match state:
		0:
			bar.value = 0.0
			bar.modulate = Color(1, 1, 1, 0.0)
			item_label.text = "" if collected.is_empty() else "还差 %s" % _missing_text()
		1:
			bar.value = progress * 100.0
			if needs_company and not _watched:
				bar.modulate = Color(0.72, 0.72, 0.74, 0.85)
				item_label.text = "回来盯着"
			else:
				bar.modulate = Color(1.0, 0.82, 0.32, 1)
				item_label.text = ""
		2:
			# 有烧焦时限的（炸锅 / 烤台 / 煎锅）：条从满格往回收、转红，就是"离糊还有多久"
			var limit := GameState.burn_window(name, active)
			if limit > 0.0 and not extra.protected(self):
				var left := clampf(1.0 - burn_accum / limit, 0.0, 1.0)
				bar.value = left * 100.0
				bar.modulate = _burn_tint(left)
				item_label.text = "还有 %.1f 秒" % (left * limit)
			else:
				bar.value = 100.0
				bar.modulate = Color(0.45, 0.9, 0.5, 1)
				item_label.text = "取走 ✔"
		3:
			bar.value = 0.0
			bar.modulate = Color(0.8, 0.32, 0.26, 1)
			item_label.text = "糊了 · 拿走"
	if mode == Mode.PROCESS:
		if extra.lane:
			item_label.text = ("两份好了" if state == 2 else "第二份可取") if extra.done else ("一份可取" if state == 2 else "双份加工")
			if extra.burnt:
				item_label.text = "第二份糊了"
		elif extra.servings > 1:
			item_label.text = ("保温" if state == 2 and GameState.level_of(name) >= 3 else "米饭") + " ×%d" % extra.servings
	# 非加工类的工位，显示各自那一套
	match mode:
		Mode.DELIVER:
			if dirty > 0:
				item_label.text = "脏盘 ×%d" % dirty
				var dp := StationLibrary.find_item(&"dirty_plate")
				item_icon.visible = dp != null and dp.icon != null
				if item_icon.visible:
					item_icon.texture = dp.icon
					# 脏盘堆在台面左侧的空白处，别跟出餐托盘的花纹叠在一起（也别顶到上方的进度条）
					item_icon.scale = Vector2(0.12, 0.12)
					item_icon.position = Vector2(-26, -24)
			else:
				item_label.text = ""
				item_icon.visible = false
		Mode.WASH:
			if washing:
				bar.modulate = Color(0.45, 0.8, 1.0, 1)
				item_label.text = ""
			else:
				bar.modulate = Color(1, 1, 1, 0.0)
		Mode.RACK:
			name_label.text = "盘子架 ×%d" % GameState.plates_clean
			name_label.modulate = Color(1, 0.86, 0.5) if GameState.plates_clean <= 1 else Color.WHITE
		Mode.TRASH:
			item_label.text = ""
		Mode.TRAY:
			# 托盘上那件东西用图标说（在"现在里面有什么"那一段之后单独画，别跟加工台的图标叠）
			item_label.text = ""
			if tray_item and GameState.level_of(name) >= 2:
				item_label.text = ("保温 " if GameState.level_of(name) >= 3 else "") + ("2/2" if extra.second else "1/2")
			item_icon.visible = tray_item != null and tray_item.icon != null
			if item_icon.visible:
				item_icon.texture = tray_item.icon
				_tray_icon_pose()
	# 一个位置只放一句：要提示时用金色提示顶掉名字
	name_label.visible = item_label.text == ""
	# 料箱的名字和份数都收进右下角那颗小牌子：常态只有"×12"，不看名字也不乱
	if mode == Mode.SOURCE and source_item:
		name_label.text = ""
		_refresh_badge()
	_refresh_fx()
	_sync_sizzle()
	_place_labels()


## 状态靠贴图本身的明暗与偏色表达，不额外描边
func _modulate() -> Color:
	var m := Color.WHITE
	if mode == Mode.SOURCE and source_item and GameState.stock_of(source_item.id) <= 0:
		m = Color(0.44, 0.42, 0.43)          # 空箱子：压暗，不用再点
		return m
	match state:
		1:
			m = Color(1.04, 1.0, 0.94)
		2:
			m = Color(1.12, 1.12, 1.08)
		3:
			m = Color(0.42, 0.34, 0.32)
	if focused:
		m = m.lightened(0.14)
	return m


## 出炉时轻轻弹一下，让"该取了"这件事自己跳出来
func _pop() -> void:
	if visual == null or Settings.low_motion:
		return
	var tw := create_tween()
	visual.scale = ART_SCALE * 1.1
	tw.tween_property(visual, "scale", ART_SCALE, 0.2).set_trans(Tween.TRANS_BACK)


func set_focused(v: bool) -> void:
	if focused == v:
		return
	super.set_focused(v)
	_refresh()





