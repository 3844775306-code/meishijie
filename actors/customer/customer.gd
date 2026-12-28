extends Node2D
## 顾客：从右侧入场 → 走到队列位 → 等餐 → 吃到就走 / 等到耐心耗尽就走。
## 一单可以点不止一道菜（第 56 轮）：气泡里并排几张菜图，交一道划掉一道，全交齐才算这一单成了。

signal finished(customer, served: bool, waited: float)

@export var patience_max := 42.0
## 耐心掉到这个比例以下，客人就开始招手催你
const URGENT := 0.15
const WARNING_RATIO := 0.30
var _bar_tint := Color.TRANSPARENT

## 这一单全部要的菜（1~4 道）
var orders: Array[ItemDef] = []
## 每道菜交没交（和 orders 一一对应）
var done: Array[bool] = []
## 兼容老代码：等于 orders[0]（气泡上第一道）
var order_item: ItemDef:
	get:
		return orders[0] if orders.size() > 0 else null
	set(v):
		orders = [v] if v != null else []
		done = [false]
var patience := 0.0
var waited := 0.0
var active := false
var served := false
## 招呼次数，自检用
var waved_times := 0

# ---------------------------------------------------------------- 排队口与砍价（第 47 轮）
## 站在几号出餐口后面（0=①左 1=②中 2=③右），由 order_manager 分派
var zone := 0
var ticket: Dictionary = {}
const TicketView := preload("res://ui/ticket_view.gd")
var tag_line: Label
var _serial: Label
## 砍过几次价，最多 MAX_DEALS 次
var deals := 0
## 单价折扣：每砍一次 ×0.85（结算时按四舍五入到元）
var pay_mul := 1.0
const MAX_DEALS := 3
## 每砍一次让价 15%
const DEAL_STEP := 0.85
## 每砍一次多给 5 秒
const HAGGLE_SECONDS := 5.0
## 整单等待时间 = 单道菜的等待时间 × (0.4 + 0.6 × 菜数)：两道 1.6 倍、三道 2.2 倍、四道 2.8 倍
const DISH_MUL_BASE := 0.4
const DISH_MUL_PER := 0.6
## 交掉一道菜、还在等别的：剩余等待时间补 5 秒（一道菜到手，人多愿意再等等）
const SERVE_BONUS := 5.0

var _zone_badge: Panel
var _zone_letter: Label
var _deal_tag: Label
## 气泡右下角的价钱（"¥19"）
var _price_tag: Label

var _bob := 0.0
var _nod_off := 0.0
var _wave_cd := 0.0
var _base_body_y := -32.0

@onready var body: Sprite2D = $Body
@onready var bubble: Panel = $Bubble
@onready var order_icon: TextureRect = $Bubble/OrderIcon
@onready var order_label: Label = $Bubble/OrderLabel
@onready var bar: ProgressBar = $Patience
## 气泡上半那排菜图（自己搭的，原来是单独一张 OrderIcon，一道菜时直接复用）
var _icons: GridContainer = null

const Outfit := preload("res://actors/outfit.gd")
var _regular := -1
var _wave_left := 0.0
var _skin := 0
var mood: StringName = &"normal"

## 走路的律动：入场/离场都是"一步一步挪"，不是整体平移
const GAIT_PER_STEP := 40.0
var _gait := 0.0
var _prev_x := 0.0
var _body_scale := Vector2.ONE


func _ready() -> void:
	UIStyle.paint(bubble, Color(0.96, 0.94, 0.9, 0.96), Color(0.16, 0.15, 0.14, 1), 8, 2)
	UIStyle.paint_bar(bar, UIStyle.GREEN)
	_base_body_y = body.position.y
	_body_scale = body.scale
	bubble.z_index = 10
	_prev_x = global_position.x
	bubble.pivot_offset = bubble.size * 0.5
	# 菜图改成格子排（一单可能 1~4 道菜）：单/双菜一行，三菜以上两列两行
	order_icon.visible = false
	_icons = GridContainer.new()
	_icons.name = "Items"
	_icons.columns = 1
	_icons.position = Vector2(22, 3)
	_icons.size = Vector2(40, 40)
	_icons.add_theme_constant_override("h_separation", 2)
	_icons.add_theme_constant_override("v_separation", 2)
	_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_child(_icons)
	_make_badges()
	_make_tag()
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	order_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 耐心条搬进需求面板底部：它说的是"这张单还能等多久"，属于卡片里的内容，
	# 不该像一根小棍儿飘在卡片和头顶之间的缝里。
	remove_child(bar)
	bubble.add_child(bar)
	tag_line.clip_text = true
	# 普通订单不挂名字，宴会主桌例外。
	tag_line.visible = false
	Settings.changed.connect(_contrast)
	_contrast()


func _make_tag() -> void:
	tag_line = Label.new()
	tag_line.name = "GuestRole"
	# 名字签不是另一张贴纸，是这张需求卡的"顶栏"：边色、边宽、圆角都跟气泡同一套，
	# 底色比气泡深一档，底下不留缝——看起来是一张卡的抬头，而不是两块拼在一起。
	tag_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tag_line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_line.size = Vector2(104, 20)
	tag_line.add_theme_font_size_override("font_size", 12)
	tag_line.add_theme_color_override("font_color", UIStyle.INK)
	tag_line.add_theme_stylebox_override("normal",
		UIStyle.card(Color("f6e9d7"), 8, Color(0.16, 0.15, 0.14, 1), 2, 0))
	# 左留 7 放名字、右留 34 给"-15%"的砍价签，名字永远不会钻到它底下
	var tag_sb := tag_line.get_theme_stylebox("normal")
	tag_sb.content_margin_left = 7
	tag_sb.content_margin_right = 34
	bubble.add_child(tag_line)
	tag_line.visible = false


func set_ticket(data: Dictionary, new_guest := false) -> void:
	ticket = data.duplicate(true)
	var person := int(ticket.get("person", -1))
	if person != _regular:
		_regular = person if person in [0, 1, 2] else -1
	if new_guest:
		patience_max *= float(ticket.get("scale", 1))
		patience = patience_max
		bar.max_value = patience_max
		bar.value = patience
	if _regular >= 0 or ticket.has("skin"):
		_skin = _regular if _regular >= 0 else clampi(int(ticket.skin), 0, 2)
		mood = &"normal"
	body.texture = Outfit.PEOPLE[_skin + (3 if _regular >= 0 else 0)]
	body.frame = _idle_frame()
	var label := String(ticket.get("label", ""))
	if int(ticket.get("kind", 0)) == 0 and label == "普通客":
		label = ""
	if ticket.has("meal"):
		label = String(ticket.meal)
	if Net.is_online() and multiplayer.multiplayer_peer and int(ticket.get("claim", 0)) > 0:
		label = ("我接" if int(ticket.claim) == multiplayer.get_unique_id() else "队友接") + " " + label
	tag_line.text = "宴 · " + String(GameState.journey.DINNER[int(ticket.course)]) if ticket.has("course") else label
	tag_line.visible = ticket.has("course")
	_refresh_price()


func _contrast() -> void:
	if active or not served:
		# 回到原来那套：米白圆气泡 + 深棕细描边（强对比时描边加粗、底色更实）
		UIStyle.paint(bubble, Color(0.96, 0.94, 0.9, 0.96) if not Settings.strong_contrast else UIStyle.CARD,
			Color("291d16") if Settings.strong_contrast else Color(0.16, 0.15, 0.14, 1), 8, 3 if Settings.strong_contrast else 2)
	_price_tag.add_theme_font_size_override("font_size", 15 if Settings.text_step else 14)
	if _serial:
		_serial.visible = false


## 纸票抬头只放窗口、单号和整单金额。
func _make_badges() -> void:
	_zone_badge = Panel.new()
	_zone_badge.position = Vector2(2, 2)
	_zone_badge.size = Vector2(20, 20)
	_zone_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_child(_zone_badge)
	_zone_letter = Label.new()
	_zone_letter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_zone_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_zone_letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zone_letter.add_theme_font_size_override("font_size", 11)
	_zone_letter.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	_zone_badge.add_child(_zone_letter)

	_deal_tag = Label.new()
	_deal_tag.position = Vector2(36, -19)
	_deal_tag.size = Vector2(32, 16)
	_deal_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_deal_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deal_tag.add_theme_font_size_override("font_size", 11)
	_deal_tag.add_theme_color_override("font_color", Color(0.72, 0.18, 0.14, 1))
	_deal_tag.text = ""
	bubble.add_child(_deal_tag)

	_serial = Label.new()
	_serial.name = "Serial"
	_serial.position = Vector2(26, 1)
	_serial.size = Vector2(29, 20)
	_serial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_serial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_serial.add_theme_color_override("font_color", UIStyle.INK)
	_serial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 单号牌先收起来：气泡回到"菜图为主体 + 价签右下角"那套，抬头只留窗口小圆牌
	_serial.visible = false
	bubble.add_child(_serial)
	_price_tag = Label.new()
	_price_tag.name = "Price"
	_price_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_price_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_price_tag.add_theme_font_size_override("font_size", 15)
	_price_tag.add_theme_color_override("font_color", Color(0.42, 0.24, 0.04, 1))
	_price_tag.add_theme_color_override("font_outline_color", Color(1.0, 0.98, 0.93, 0.95))
	_price_tag.add_theme_constant_override("outline_size", 4)
	_price_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_price_tag.text = ""
	bubble.add_child(_price_tag)


## 出餐口编号牌的颜色：①金 ②绿 ③蓝，和厨房里那块牌子一致
static func zone_color(z: int) -> Color:
	return GameState.zone_color(z)


func _refresh_zone_badge() -> void:
	if _zone_badge == null:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = [Color("874b12"), UIStyle.READY, Color("244f80")][clampi(zone, 0, 2)]
	sb.border_color = Color(1, 1, 1, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	_zone_badge.add_theme_stylebox_override("panel", sb)
	_zone_letter.text = ["1", "2", "3"][clampi(zone, 0, 2)]


## 现在这位客人愿意出多少（整单合计，砍过价就便宜，四舍五入到元）
func price_now() -> int:
	if orders.is_empty():
		return 0
	var total := 0
	for it in orders:
		total += GameState.sell_price(it)
	return maxi(int(round(float(total) * pay_mul * float(ticket.get("paid", 1.0)))), 1)


## 还有几道没交
func dishes_left() -> int:
	var n := 0
	for i in orders.size():
		if not done[i]:
			n += 1
	return n


## 这道菜他点了没有、还没交
func wants(it: ItemDef) -> bool:
	if it == null or not it.matches_order(ticket.get("flavors", {}).get(String(it.id), {})):
		return false
	for i in orders.size():
		if not done[i] and orders[i].id == it.id:
			return true
	return false


## 还没交的那几道（HUD / 队列在用到）
func pending_items() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for i in orders.size():
		if not done[i]:
			out.append(orders[i])
	return out


## 气泡上的价签（右下角）：只写 "¥19"，不再写菜名和"几道菜"
func _refresh_price() -> void:
	if orders.is_empty():
		return
	_refresh_icons()
	# 名字不再因为砍价而缩窄：砍价签固定落在名字签右端，顶栏始终整宽，
	# 这样一排顾客头顶的名片一样大，不会有人窄一截。
	tag_line.size.x = maxf(tag_line.size.x, 104.0)
	if _price_tag:
		_price_tag.text = "¥%d" % price_now()
		_price_tag.add_theme_color_override("font_color",
			Color(0.42, 0.24, 0.04, 1) if deals <= 0 else Color(0.62, 0.16, 0.12, 1))
	if _deal_tag:
		_deal_tag.visible = deals > 0
		_deal_tag.text = "" if deals <= 0 else "-%d%%" % int(round((1.0 - pay_mul) * 100.0))


## 气泡上半：每道菜一张小图，交掉的那张变灰打勾
func _refresh_icons() -> void:
	if _icons == null:
		return
	while _icons.get_child_count() < orders.size():
		var cell := Control.new()
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.custom_minimum_size = Vector2(_icon_side(), _icon_side())
		_icons.add_child(cell)
		var tr := TextureRect.new()
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.name = "Img"
		cell.add_child(tr)
		var tick := Label.new()
		# 交掉那道菜的"已收到"小徽章：右上角一枚 16px 小牌，不遮菜图主体，
		# 联机时同一枚牌子改字显示"我 / 友"，不再往图下面挤一行。
		tick.anchor_left = 1.0
		tick.anchor_top = 0.0
		tick.anchor_right = 1.0
		tick.anchor_bottom = 0.0
		tick.offset_left = -18.0
		tick.offset_top = 0.0
		tick.offset_right = 0.0
		tick.offset_bottom = 16.0
		tick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tick.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tick.add_theme_font_size_override("font_size", 10)
		tick.add_theme_color_override("font_color", Color(1, 1, 1, 1))
		tick.add_theme_stylebox_override("normal",
			UIStyle.card(UIStyle.GREEN, 8, Color(1, 1, 1, 0.95), 1, 0))
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.name = "Tick"
		cell.add_child(tick)
	for i in _icons.get_child_count():
		var cell := _icons.get_child(i) as Control
		cell.visible = i < orders.size()
		if i >= orders.size():
			continue
		cell.custom_minimum_size = Vector2(_icon_side(), _icon_side())
		var tr := cell.get_node("Img") as TextureRect
		var tick := cell.get_node("Tick") as Label
		tr.texture = orders[i].icon
		tr.modulate = Color(0.55, 0.52, 0.5, 0.9) if done[i] else Color(1, 1, 1, 1)
		var owner_id := TicketView.owner_for(self, i) if Net.is_online() and multiplayer.multiplayer_peer else 0
		var mine := owner_id > 0 and owner_id == multiplayer.get_unique_id()
		tick.text = "✓" if done[i] else ("我" if mine else "友")
		tick.visible = done[i] or owner_id > 0
		if tick.visible:
			var tone := UIStyle.READY if done[i] else (Color("265873") if mine else Color("794124"))
			var style := tick.get_theme_stylebox("normal") as StyleBoxFlat
			if style.bg_color != tone:
				style.bg_color = tone


## 菜图边长：菜图是这个气泡的主角，能多大就多大（顶到气泡内宽为止）
func _icon_side() -> float:
	var n := maxi(orders.size(), 1)
	if n <= 1:
		return 56.0
	if n == 2:
		return 48.0
	return 44.0


## 气泡按菜数摆：宽度固定 104（站位只隔 108，再宽就压到旁边那位），
## 一道 56px 居中、两道 48px 并排、三道以上 44px 两列两行（宁可长高，也不把菜图缩小）。
## 气泡高度只跟"排了几行"有关（一行 96、两行 140），底边钉在头顶，长高只往上长。
## 菜图区上收 12，把卡片最底那一条留给耐心条——剩多少耐心是这张单的一部分，直接看卡片就知道。
func _layout_bubble() -> void:
	var n := maxi(orders.size(), 1)
	var cols := n if n <= 2 else 2
	var rows := 1 if n <= 2 else 2
	var bw := 104.0
	var bh := 140.0 if rows == 2 else 96.0
	bubble.offset_left = -bw * 0.5
	bubble.offset_right = bw * 0.5
	bubble.offset_top = -70.0 - bh
	bubble.offset_bottom = -70.0
	bubble.pivot_offset = Vector2(bw, bh) * 0.5
	var side := _icon_side()
	var sep := 2.0
	var total_w := float(cols) * side + float(cols - 1) * sep
	var total_h := float(rows) * side + float(rows - 1) * sep
	_icons.columns = cols
	# 菜图区在气泡里居中：下方留 18 给价签、再留 13 给耐心条，别把东西压在气泡边线上
	var ix := roundf((bw - total_w) * 0.5)
	var iy := roundf((bh - 18.0 - 13.0 - total_h) * 0.5 + 1.0)
	_icons.position = Vector2(ix, iy)
	_icons.size = Vector2(total_w, total_h)
	if _price_tag:
		# 价签压在菜图区的右下角（就是最后一张菜的右下角），描一圈奶白，压在图上也能读。
		# 尺寸取"最小可用"和实际字迹大小的较大者：中文字体带描边会把 Label 撑高，硬给 17 高会顶出图区。
		var need := _price_tag.get_combined_minimum_size()
		var pw := maxf(46.0, need.x)
		var ph := maxf(17.0, need.y)
		_price_tag.position = Vector2(ix + total_w - pw, iy + total_h - ph)
		_price_tag.size = Vector2(pw, ph)
	# 平时这行字是空的（只留给"谢谢！/不吃了"）
	order_label.position = Vector2(4.0, bh * 0.5 - 13.0)
	order_label.size = Vector2(bw - 8.0, 26.0)
	if _deal_tag:
		_deal_tag.position = Vector2(bw - 36.0, 3.0)
		_deal_tag.size = Vector2(32, 16)
	# 耐心条钉在卡片最底：左留 8、右留 8，高度 7，与全站进度条同一套皮肤
	if bar:
		bar.position = Vector2(10.0, bh - 14.0)
		bar.size = Vector2(bw - 20.0, 6.0)
		_bar_tint = Color.TRANSPARENT
		_update_bar_color()
	if tag_line:
		# 名字签就是这张卡的顶栏：与气泡同宽、同边、同圆角，底边贴在气泡顶上
		tag_line.position = Vector2(0, -20.0)
		tag_line.size = Vector2(bw, 20.0)


## 点他一下砍价：最多三次，每次 -15%（四舍五入）+ 多等 5 秒。砍成了返回 true
func haggle() -> bool:
	if not active or served or order_item == null:
		return false
	if deals >= MAX_DEALS:
		Sfx.play(&"mutter", -22.0, 0.85)
		return false
	deals += 1
	GameState.deals_total += 1        # 新手任务靠它认"他真砍过一刀"
	pay_mul *= DEAL_STEP
	# 便宜了，就多等他一会儿：耐心上限和剩余耐心一起加，条子不会突然"回满"
	patience_max += HAGGLE_SECONDS
	patience += HAGGLE_SECONDS
	bar.max_value = patience_max
	_refresh_price()
	if Settings.low_motion:
		Sfx.play(&"mutter", -16)
		return true
	# 回应：气泡弹一下 + 一声讨价还价似的咕哝 + 人物点个头
	var tw := create_tween()
	tw.tween_property(bubble, "scale", Vector2(1.1, 0.94), 0.08)
	tw.tween_property(bubble, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK)
	var nt := create_tween()
	nt.tween_property(self, "_nod_off", 5.0, 0.07)
	nt.tween_property(self, "_nod_off", 0.0, 0.14)
	Sfx.play(&"mutter", -16.0, randf_range(1.0, 1.1))
	return true


## 读档恢复：把砍过几次、折扣多少摆回去（不弹动画）
func restore_deal(n: int, mul: float) -> void:
	deals = clampi(n, 0, MAX_DEALS)
	pay_mul = clampf(mul, 0.3, 1.0)
	patience_max += HAGGLE_SECONDS * float(deals)
	bar.max_value = patience_max
	_refresh_price()


## 读档恢复：哪几道已经交过了（一单可能两道菜）
func restore_done(flags: Array) -> void:
	for i in mini(done.size(), flags.size()):
		done[i] = bool(flags[i])
	_refresh_price()


## 换脸：同一身材的三套五官，切过去不会挪位置
func set_mood(m: StringName) -> void:
	if m != mood:
		mood = m
		body.frame = _idle_frame()


func _idle_frame() -> int:
	if mood == &"upset":
		return 10
	if mood == &"happy":
		return 9
	return 6


func setup(src: Variant, slot_pos: Vector2, base_patience := 20.0, instant := false) -> void:
	var list: Array[ItemDef] = []
	if src is Array:
		for it in src:
			if it is ItemDef:
				list.append(it)
	elif src is ItemDef:
		list.append(src)
	orders = list
	ticket = {}
	tag_line.visible = false
	done = []
	for i in orders.size():
		done.append(false)
	if orders.is_empty():
		return
	# 定价贵的菜客人等得急一点、便宜的愿意多等（GameState.patience_mul）
	# 店铺口碑也掺一脚：分高的店，客人愿意多站一会儿
	# 一单多道菜时按"最难缠的那道"算基础耐心，再按道数放宽：
	# 每多要一道，整单等待时间 ×1.6（两道 1.6 倍、三道 2.2 倍、四道 2.8 倍）——
	# 不然点了四样还按一单的时间等，谁都跑单
	var mul := 0.0
	var bonus := 0.0
	for it in orders:
		mul = maxf(mul, GameState.patience_mul(it.id))
		bonus = maxf(bonus, it.patience_bonus)
	var dish_mul := DISH_MUL_BASE + DISH_MUL_PER * float(orders.size())
	patience_max = (base_patience + bonus) * mul * GameState.rating_patience() * dish_mul
	patience = patience_max
	waited = 0.0
	active = true
	served = false

	deals = 0
	pay_mul = 1.0
	order_label.text = ""
	order_label.add_theme_font_size_override("font_size", 15)
	order_label.add_theme_color_override("font_color", Color(0.12, 0.11, 0.1, 1))
	_layout_bubble()
	_refresh_price()
	_refresh_zone_badge()
	_regular = -1
	_wave_left = 0
	_skin = randi() % 3
	mood = &"normal"
	body.texture = Outfit.PEOPLE[_skin]
	body.frame = 6
	body.modulate = Color.WHITE
	body.scale = _body_scale
	_gait = 0.0
	_nod_off = 0.0
	_prev_x = global_position.x
	bubble.visible = true
	bubble.modulate = Color.WHITE
	bubble.scale = Vector2.ONE
	_icons.show()
	_icons.modulate = Color.WHITE
	bar.visible = true
	bar.max_value = patience_max
	bar.value = patience_max
	bar.modulate = Color(1, 1, 1, 1)

	global_position = Vector2(1360, slot_pos.y)
	_prev_x = global_position.x
	if instant:
		# 读档恢复：直接站到该站的位置，别放"从右边走进来"的入场动画
		global_position = slot_pos
		_prev_x = slot_pos.x
		return
	var tw := create_tween()
	tw.tween_property(self, "global_position", slot_pos, 1.1).set_trans(Tween.TRANS_SINE)
	Sfx.play(&"arrive", -13.0, randf_range(0.94, 1.06))


## 打烊了：人还站在那儿，但不再点单、不再掉耐心，也不算跑单。
## 气泡和耐心条一并收起来，免得结算面板后面还挂着一排"要吃饭"的框。
func freeze_quiet() -> void:
	active = false
	bar.visible = false
	bubble.visible = false


func remaining_ratio() -> float:
	return clampf(patience / maxf(patience_max, 0.01), 0.0, 1.0)


## 同口同菜优先给压轴和拼桌。其余客人仍按原先的队列交付。
func table_order() -> int:
	return 0 if ticket.has("course") else 1


func is_urgent() -> bool:
	return remaining_ratio() < URGENT


func patience_color() -> Color:
	if is_urgent():
		return UIStyle.RED
	return UIStyle.GOLD if remaining_ratio() < WARNING_RATIO else UIStyle.GREEN


func _update_bar_color() -> void:
	var tint := patience_color()
	if tint != _bar_tint:
		_bar_tint = tint
		UIStyle.paint_bar(bar, tint)


func sync_patience_bar() -> void:
	bar.value = patience
	_update_bar_color()
	set_mood(&"upset" if remaining_ratio() < WARNING_RATIO else &"normal")


func _process(delta: float) -> void:
	_animate_gait(delta)
	if not active:
		return
	if Net.is_host():
		var manager := get_node_or_null("../../Orders")
		if manager and zone == manager.closed_zone:
			return
	waited += delta
	var factor := 1.0
	if GameState.level_of("Tray") >= 3 or GameState.level_of("RiceCooker") >= 3:
		for warmer in get_tree().get_nodes_in_group(&"warmers"):
			if warmer.keeps_warm(self):
				factor = 0.75
				break
	patience -= delta * factor
	sync_patience_bar()
	if is_urgent() and patience > 0:
		if not GameState.tips_seen.has("haggle") and not Net.is_client():
			var hud := get_node_or_null("../../HUD")
			if hud and hud.has_method("coach_tip"):
				hud.coach_tip("haggle", "客人快等不及了", "点客人可给整单让价 15%，换 5 秒时间，最多三次。来得及就原价交菜。")
		_wave_cd -= delta
		if _wave_cd <= 0.0:
			wave()
			_wave_cd = randf_range(1.8, 3.0)
	if patience <= 0.0:
		_leave(false)


## 走路的律动：入场、离场都是"一步一步挪"；站着等时是小口呼吸，
## 快没耐心时在原地上身发抖（发抖只在站着时叠，不跟步频打架）。
func _animate_gait(delta: float) -> void:
	var dx: float = global_position.x - _prev_x
	_prev_x = global_position.x
	body.frame = _idle_frame()
	body.position = Vector2(0, _base_body_y)
	body.rotation = 0
	if Settings.low_motion:
		bubble.scale = Vector2.ONE
		return
	_wave_left = maxf(0, _wave_left - delta)
	_bob += delta
	body.position.y += _nod_off
	if absf(dx) > 0.08:
		_gait = fposmod(_gait + minf(absf(dx), 40.0) / (GAIT_PER_STEP * 2), 1)
		body.frame_coords = Vector2i(int(_gait * 6), 1 if dx > 0 else 2)
		return
	if _wave_left > 0:
		body.frame = 8
		body.rotation = sin(_wave_left * 23) * 0.09
	elif mood == &"normal" and fposmod(_bob, 3.9) > 3.78:
		body.frame = 7
	var phase := fposmod(_bob, 5.6)
	if active and _regular == 0 and phase < 0.95:
		body.position.y -= 4.2 * pow(sin(phase * TAU / 0.95), 2)
	elif active and _regular == 2 and phase > 3.5 and phase < 4.8:
		body.rotation += 0.10 * sin((phase - 3.5) * PI / 1.3)


## 招手催单：身体晃两下 + 一声咕哝 + 气泡鼓一下
func wave() -> void:
	if not active:
		return
	waved_times += 1
	Sfx.play(&"mutter", -19.0, randf_range(0.9, 1.12))
	if Settings.low_motion:
		return
	_wave_left = 0.52
	var bt := create_tween()
	bt.tween_property(bubble, "scale", Vector2(1.07, 1.07), 0.09)
	bt.tween_property(bubble, "scale", Vector2.ONE, 0.13)


## 交一道菜：点的那道在、还没交，就划掉一道。整单交齐了才算这单成了。
## 返回 true = 这道菜他收下了（不管是不是最后一道）
func serve_dish(it: ItemDef, cook := 0) -> bool:
	if not active or served or not wants(it):
		return false
	# 同一张单里可能有两份同样的菜，先划掉交菜人自己认领的那一份。
	var indices := range(orders.size())
	if cook > 0 and ticket.has("parts"):
		for index in indices:
			if not done[index] and orders[index].id == it.id and int(ticket.parts.get(str(index), 0)) == cook:
				indices.erase(index)
				indices.push_front(index)
				break
	for i in indices:
		if not done[i] and orders[i].id == it.id:
			done[i] = true
			_refresh_price()
			if dishes_left() > 0:
				# 还有别的菜没上：高兴一下、催一句，但人还站着等。
				# 到手的这一道抵 5 秒——剩余等待和上限一起加，条子不会突然回满
				patience_max += SERVE_BONUS
				patience += SERVE_BONUS
				bar.max_value = patience_max
				_peek_progress()
				return true
			serve()
			return true
	return false


## 收到一道、还差别的：气泡晃一下 + 一声"嗯嗯"，耐心不重置
func _peek_progress() -> void:
	if Settings.low_motion:
		return
	var tw := create_tween()
	tw.tween_property(bubble, "scale", Vector2(1.05, 0.96), 0.07)
	tw.tween_property(bubble, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK)
	# 对应菜格的落碗声由交付结算统一触发。


func serve() -> void:
	if not active:
		return
	active = false
	served = true
	bar.visible = false
	for i in orders.size():
		done[i] = true
	_refresh_icons()
	order_label.text = "谢谢！"
	order_label.add_theme_font_size_override("font_size", 19)
	order_label.add_theme_color_override("font_color", Color(0.1, 0.35, 0.16, 1))
	UIStyle.paint(bubble, Color(0.78, 0.93, 0.8, 0.97), Color(0.18, 0.45, 0.24, 1), 8, 2)
	Sfx.play(&"thanks", -14.0, randf_range(0.96, 1.06))
	set_mood(&"happy")
	_take_bag()
	if Settings.low_motion:
		_finish()
		return
	if _regular == 1:
		# 周伯点头致意。收款和腾出队列位仍在同一帧。
		var nod := create_tween()
		nod.tween_property(self, "_nod_off", 5.5, 0.13).set_trans(Tween.TRANS_SINE)
		nod.tween_property(self, "_nod_off", 0.0, 0.18)
		_finish()
		return
	# 其余客人收餐后轻轻跳起。
	var hop := create_tween()
	hop.tween_property(self, "_nod_off", -11.0, 0.10) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	hop.tween_property(self, "_nod_off", 0.0, 0.22) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var sq := create_tween()
	sq.tween_property(self, "scale", Vector2(1.07, 1.07), 0.09)
	sq.tween_property(self, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK)
	_finish()


func _take_bag() -> void:
	# 只在整单成交后出现，提袋与纸票收起同时播放，始终让出下一单的点击区域。
	var bag := Sprite2D.new()
	bag.name = "Takeaway"
	bag.texture = preload("res://core/snack_art.gd").icon("takeaway_bag")
	bag.scale = Vector2.ONE * (42.0 / bag.texture.get_width())
	bag.position = Vector2(26, -9)
	add_child(bag)
	if Settings.low_motion:
		_icons.hide()
		return
	bag.position = Vector2(0, 30)
	var tw := create_tween().set_parallel()
	tw.tween_property(bag, "position", Vector2(26, -9), 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_icons, "modulate:a", 0.0, 0.14)
	tw.tween_property(bubble, "modulate:a", 0.0, 0.18).set_delay(0.24)
	tw.tween_property(bubble, "scale", Vector2.ONE * 0.72, 0.18).set_delay(0.24)


func _leave(_ok: bool) -> void:
	if not active:
		return
	active = false
	served = false
	set_mood(&"upset")
	body.modulate = Color(0.55, 0.53, 0.52)
	order_icon.modulate = Color(0.6, 0.55, 0.55, 0.85)
	_icons.hide()
	order_label.text = "不吃了"
	order_label.add_theme_font_size_override("font_size", 16)
	order_label.add_theme_color_override("font_color", Color(0.5, 0.16, 0.13, 1))
	UIStyle.paint(bubble, Color(0.95, 0.86, 0.84, 0.97), Color(0.55, 0.24, 0.2, 1), 8, 2)
	_finish()


func _finish() -> void:
	# 成交那一刻记账，离场动画不再占用队列或导致最后一秒漏单。
	finished.emit(self, served, waited)
	var tw := create_tween()
	tw.tween_property(self, "global_position", Vector2(1380, global_position.y), 0.9) \
		.set_trans(Tween.TRANS_SINE)
	tw.tween_callback(queue_free)
