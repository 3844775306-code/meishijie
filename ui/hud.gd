extends CanvasLayer
## HUD：只读 GameState / EventBus，不改任何玩法状态。
## 唯一例外是打烊面板上的升级按钮和菜单勾选——它们直接改 GameState 并落盘。

const PadSkin := preload("res://ui/pad_skin.gd")
const WastePickup := preload("res://actors/waste/waste.gd")

@onready var money_label: Label = $Root/TopBar/Money
@onready var time_bar: ProgressBar = $Root/TimeBar
@onready var time_label: Label = $Root/TimeLabel
@onready var hand_card: Panel = $Root/HandCard
@onready var swatch: TextureRect = $Root/HandCard/Swatch
@onready var hand_label: Label = $Root/HandCard/Hand
@onready var prompt_box: PanelContainer = $Root/PromptBox
@onready var prompt_label: Label = $Root/PromptBox/Prompt
@onready var toast_label: Label = $Root/Toast
var _toast_tween: Tween
@onready var result: Control = $Root/Result
@onready var result_card: PanelContainer = $Root/Result/Card
@onready var result_stats: GridContainer = $Root/Result/Card/Box/Stats
@onready var result_hint: Label = $Root/Result/Card/Box/Hint
@onready var menu_row: HBoxContainer = $Root/Result/Card/Box/MenuRow
@onready var btn_helper: Button = $Root/Result/Card/Box/Upgrades/BuyHelper
@onready var btn_fryer: Button = $Root/Result/Card/Box/Upgrades/BuyFryer
@onready var btn_speed: Button = $Root/Result/Card/Box/Upgrades/BuySpeed
@onready var btn_patience: Button = $Root/Result/Card/Box/Upgrades/BuyPatience
@onready var btn_next: Button = $Root/Result/Card/Box/NextDay
@onready var btn_wipe: Button = $Root/Result/Card/Box/Wipe
@onready var stock_row: HBoxContainer = $Root/Result/Card/Box/StockRow
@onready var guide_btn: Button = $Root/GuideBtn
@onready var tutorial: Control = $Root/Tutorial
@onready var quests: Control = $Root/Quests

## 右下角交互按钮：图标随"这一下到底在干什么"换
const ACT_CAP := {
	&"take": "取料", &"put": "放入", &"out": "取走",
	&"deliver": "出餐", &"wash": "洗盘", &"trash": "扔掉",
	&"rack": "放回", &"back": "取回", &"plate": "装盘", &"carry": "搬台子",
}

var action_pad: Button = null
var action_icon: TextureRect = null
var action_cap: Label = null
var _pad_kind: StringName = &""
var _pad_shown := false

const PRICE_HELPER := 180
const PRICE_FRYER := 150
const PRICE_SPEED := 100
const PRICE_PATIENCE := 80
const MAX_SPEED := 2
const MAX_PATIENCE := 2

var player: Node = null
var btn_menu: Button = null
var desk
## 顶栏右上：营业中开商店 / 提前打烊，以及"今天欠房东多少"
var btn_shop: Button = null
var btn_close: Button = null
var bill_label: Label = null
var _bill_shown := ""
var _time_full := ""


func _ready() -> void:
	_style()

	GameState.money_changed.connect(_on_money)
	GameState.hand_changed.connect(_on_hand)
	EventBus.toast.connect(_on_toast)
	EventBus.coin_fly.connect(_on_coin_fly)
	btn_helper.pressed.connect(_on_buy_helper)
	btn_fryer.pressed.connect(_on_buy_fryer)
	btn_speed.pressed.connect(_on_buy_speed)
	btn_patience.pressed.connect(_on_buy_patience)
	btn_next.pressed.connect(_on_next_day)
	btn_wipe.pressed.connect(_on_wipe)
	guide_btn.pressed.connect(_on_guide)
	tutorial.closed.connect(_on_guide_closed)

	_on_money(GameState.money)
	_on_hand(GameState.hand)
	# 结算卡再加一条「收摊回主菜单」：打完一天可以直接退出，不用去 Alt+F4
	_build_menu_button()
	_build_live_ui()
	toast_label.modulate.a = 0.0
	prompt_box.modulate.a = 0.0
	result.visible = false
	player = get_parent().get_node_or_null("Player")
	_build_action_pad()
	_build_carry_btn()
	_build_wheel()
	_build_stick()
	_build_coach()
	_finger_pad(action_pad)
	_finger_pad(carry_btn)
	ScreenFit.release_inputs.connect(release_pads)
	ScreenFit.changed.connect(_layout_pads)
	ScreenFit.input_changed.connect(_layout_pads)
	_layout_pads()
	# 第一次进游戏：不弹说明页，直接挂任务
	if not GameState.seen_tutorial:
		quests.start()


## 把默认主题盖成本项目的视觉语言
func _style() -> void:
	UIStyle.paint(hand_card, UIStyle.CARD, UIStyle.CARD_EDGE, 18, 1)
	UIStyle.paint_bar(time_bar, UIStyle.GOLD)

	var pill := UIStyle.card(UIStyle.CARD, 20, UIStyle.CARD_EDGE, 1, 14)
	pill.content_margin_left = 22
	pill.content_margin_right = 22
	pill.shadow_color = UIStyle.SHADOW
	pill.shadow_size = 10
	pill.shadow_offset = Vector2(0, 3)
	prompt_box.add_theme_stylebox_override("panel", pill)
	prompt_label.add_theme_color_override("font_color", UIStyle.INK)

	var card := UIStyle.card(UIStyle.CARD, 22, UIStyle.CARD_EDGE, 1)
	card.content_margin_left = 32
	card.content_margin_right = 32
	card.content_margin_top = 12
	card.content_margin_bottom = 12
	card.shadow_color = UIStyle.SHADOW
	card.shadow_size = 26
	card.shadow_offset = Vector2(0, 8)
	result_card.add_theme_stylebox_override("panel", card)

	# 店铺采购：列表行样式，文字靠左，一眼能横着扫（四行，压得紧一点才塞得进 720p）
	# 皮肤统一走 paint_button_row：和商店、面板里的按钮是同一套渐变+描边
	for b in [btn_helper, btn_fryer, btn_speed, btn_patience]:
		UIStyle.paint_button_row(b, 15)

	# 主行动：开下一天，金色实心，和其他按钮区分开（同一套渐变，只换颜色）
	UIStyle.paint_button(btn_next, UIStyle.GOLD, UIStyle.ON_GOLD, 19)

	# 清档：弱化成一行文字，别跟主行动抢注意力
	for k in ["normal", "hover", "pressed"]:
		var flat := StyleBoxEmpty.new()
		flat.content_margin_top = 6
		flat.content_margin_bottom = 6
		btn_wipe.add_theme_stylebox_override(k, flat)
	btn_wipe.add_theme_color_override("font_color", UIStyle.DIM)
	btn_wipe.add_theme_color_override("font_hover_color", UIStyle.RED)

	# 右上角的「?」：随时能把指南调出来（圆角小方钮，同一套幽灵按钮皮肤）
	UIStyle.paint_button_ghost(guide_btn, 16)
	guide_btn.add_theme_stylebox_override("normal",
		UIStyle.grad_box(UIStyle.CARD.lightened(0.04), UIStyle.CARD.darkened(0.07), 12, UIStyle.CARD_EDGE, 1, 0))
	guide_btn.add_theme_stylebox_override("hover",
		UIStyle.grad_box(UIStyle.CARD.lightened(0.10), UIStyle.CARD, 12, UIStyle.GOLD, 2, 0))
	guide_btn.add_theme_stylebox_override("pressed",
		UIStyle.grad_box(UIStyle.BG_SOFT.darkened(0.06), UIStyle.BG_SOFT, 12, UIStyle.GOLD, 2, 0))


## 结算卡上的「收摊回主菜单」：存好档再切场景
func _build_menu_button() -> void:
	btn_menu = Button.new()
	btn_menu.name = "ToMenu"
	btn_menu.text = "收摊回主菜单"
	btn_menu.custom_minimum_size = Vector2(0, 38)
	UIStyle.paint_button_ghost(btn_menu, 16)
	btn_menu.pressed.connect(_on_to_menu)
	btn_next.get_parent().add_child(btn_menu)


func _on_to_menu() -> void:
	Net.leave_room()
	SaveManager.save_game()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


## 顶栏右上角那两件事：逛商店和暂停。打烊要在暂停页确认。
## 底下一行小字写着"今天欠房东多少"，账单不让玩家自己算。
func _build_live_ui() -> void:
	var root := get_node("Root")
	_build_top_pills()
	bill_label = Label.new()
	bill_label.name = "Bills"
	bill_label.position = Vector2(468, 54)
	bill_label.size = Vector2(324, 22)
	bill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bill_label.add_theme_font_size_override("font_size", 13)
	bill_label.add_theme_color_override("font_color", UIStyle.DIM)
	bill_label.add_theme_color_override("font_outline_color", Color(1, 0.99, 0.96, 1))
	bill_label.add_theme_constant_override("outline_size", 4)
	bill_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bill_label)

	btn_close = _top_button("PauseBtn", "暂停 Esc", Vector2(874, 14), Vector2(122, 38), _on_pause)
	btn_shop = _top_button("ShopBtn", "商店 +20%", Vector2(1004, 14), Vector2(122, 38), _on_shop)
	_build_rating()
	_build_special()
	forecast = Label.new()
	forecast.name = "StreetNow"
	forecast.position = Vector2(405, 125)
	forecast.size = Vector2(470, 22)
	forecast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	forecast.add_theme_color_override("font_color", Color("fff8dd"))
	forecast.add_theme_color_override("font_outline_color", Color("452718"))
	forecast.add_theme_constant_override("outline_size", 5)
	forecast.add_theme_font_size_override("font_size", 15)
	forecast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(forecast)


var forecast: Label


func set_forecast(text: String) -> void:
	if forecast and text != forecast.text:
		forecast.text = text
		forecast.position.y = 124 if special_panel.visible else 88


## 特殊日子横幅：顶栏底下一条窄条，写着"今天得做到什么 + 现在做到哪"。
## 没有特殊日的日子整条不出现，别让一块空牌子天天占着视线。
var special_panel: Panel = null
var special_label: Label = null
var _special_shown := ""


func _build_special() -> void:
	special_panel = Panel.new()
	special_panel.name = "Special"
	special_panel.position = Vector2(390, 92)
	special_panel.size = Vector2(500, 32)
	special_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UIStyle.card(Color(1.0, 0.92, 0.76, 0.94), 16, UIStyle.GOLD, 2, 0)
	sb.shadow_color = UIStyle.SHADOW
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 2)
	special_panel.add_theme_stylebox_override("panel", sb)
	special_panel.visible = false
	get_node("Root").add_child(special_panel)

	special_label = Label.new()
	special_label.name = "Text"
	special_label.position = Vector2(10, 0)
	special_label.size = Vector2(480, 32)
	special_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	special_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	special_label.add_theme_font_size_override("font_size", 13)
	special_label.add_theme_color_override("font_color", UIStyle.INK)
	special_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	special_panel.add_child(special_label)


## 每帧喂一行（GameState.special_line()）；空串就把横幅收起来。
## 只在文字变了的时候写一次，免得每帧重排。
func set_special(text: String) -> void:
	if special_panel == null:
		return
	if text != _special_shown:
		_special_shown = text
		special_label.text = text
	special_panel.visible = text != ""


## 顶栏收成三组：左「钱 · 盘子 · 口碑」一块胶囊、中「时间 + 今天欠多少」一块、
## 右「三颗按钮」。三块底板都压在文字下面，读起来是三件事而不是八个数字。
func _build_top_pills() -> void:
	var top: Control = get_node("Root/TopBar")
	var left := _pill("PillLeft", Vector2(22, 8), Vector2(412, 52), Color(1.0, 0.98, 0.94, 0.86), 26)
	top.add_child(left)
	top.move_child(left, 0)
	var mid := _pill("PillMid", Vector2(452, 6), Vector2(356, 78), Color(1.0, 0.98, 0.94, 0.72), 22)
	top.add_child(mid)
	top.move_child(mid, 1)


func _pill(n: String, pos: Vector2, sz: Vector2, col: Color, radius: int) -> Panel:
	var p := Panel.new()
	p.name = n
	p.position = pos
	p.size = sz
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UIStyle.card(col, radius, UIStyle.CARD_EDGE, 1, 0)
	sb.shadow_color = UIStyle.SHADOW
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 2)
	p.add_theme_stylebox_override("panel", sb)
	return p


## 顶栏那格「口碑 ★3.4」：跑单 / 做错菜会掉，多做成几单会涨。
## 位置卡在盘子数和时间条之间（346–466），不压任何常驻读数
var rating_label: Label = null
var _rating_shown := ""


func _build_rating() -> void:
	rating_label = Label.new()
	rating_label.name = "Rating"
	rating_label.position = Vector2(288, 16)
	rating_label.size = Vector2(140, 36)
	rating_label.add_theme_font_size_override("font_size", 17)
	rating_label.add_theme_color_override("font_outline_color", Color(1, 0.99, 0.96, 1))
	rating_label.add_theme_constant_override("outline_size", 4)
	rating_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rating_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rating_label.tooltip_text = "店铺口碑：跑单 / 做错菜会掉，多做成几单会涨。分高街上人更多、客人更耐等"
	get_node("Root/TopBar").add_child(rating_label)
	_refresh_rating(true)


func _refresh_rating(force := false) -> void:
	if rating_label == null:
		return
	var txt := GameState.rating_text()
	if not force and txt == _rating_shown:
		return
	_rating_shown = txt
	rating_label.text = "口碑 " + txt
	var r := GameState.rating
	rating_label.add_theme_color_override("font_color",
		UIStyle.GREEN if r >= 4.0 else (UIStyle.RED if r < 2.5 else UIStyle.INK))


func _top_button(name: String, text: String, pos: Vector2, sz: Vector2, cb: Callable) -> Button:
	var b := Button.new()
	b.name = name
	b.text = text
	b.position = pos
	b.size = sz
	b.focus_mode = Control.FOCUS_NONE
	# 顶栏小钮：同一套幽灵按钮皮肤，只是内边距压到 4，塞进 38 像素高的壳里
	UIStyle.paint_button_ghost(b, 15)
	for k in ["normal", "hover", "pressed"]:
		var c := UIStyle.CARD if k == "normal" else UIStyle.CARD.lightened(0.10)
		var e := UIStyle.CARD_EDGE if k != "hover" else UIStyle.GOLD
		b.add_theme_stylebox_override(k, UIStyle.grad_box(c.lightened(0.04), c.darkened(0.07), 12, e, 1, 4))
	b.add_theme_stylebox_override("disabled",
		UIStyle.grad_box(UIStyle.BG_SOFT, UIStyle.BG_SOFT.darkened(0.06), 12, Color("b6ada0"), 1, 4))
	b.pressed.connect(func():
		if Sfx.has_sound(&"ui"):
			Sfx.play(&"ui", -12.0, 1.04)
		cb.call())
	get_node("Root").add_child(b)
	return b


func setup_desk(game) -> void:
	desk = preload("res://ui/service_desk.gd").new()
	$Root.add_child(desk)
	desk.setup(game)


func _on_shop() -> void:
	var m := get_parent()
	if m and m.has_method("open_shop_live"):
		if GameState.preparing:
			m.begin_business()
		else:
			m.open_shop_live()


func _on_pause() -> void:
	var m := get_parent()
	if m and m.pause_menu:
		m.pause_menu.open()


## 今天该交的钱：租金每天算，税只在第 7/14/… 天出现
func _bill_text() -> String:
	var s := "房租 ¥%d" % GameState.rent_for()
	var tax := GameState.pending_tax()
	if GameState.is_tax_day():
		s += "　周税约 ¥%d（今天结）" % tax
	else:
		s += "　%d 天后结税" % GameState.days_to_tax()
	return s


## 右下角的交互按钮：手边有可操作的东西才出现，图标说明这一下在干什么。## 只替玩家点一下 target.on_press()，判定仍然走工位自己的 can_interact()。
func _build_action_pad() -> void:
	action_pad = Button.new()
	action_pad.name = "ActionPad"
	action_pad.anchor_left = 1.0
	action_pad.anchor_top = 1.0
	action_pad.anchor_right = 1.0
	action_pad.anchor_bottom = 1.0
	action_pad.offset_left = -126.0
	action_pad.offset_top = -126.0
	action_pad.offset_right = -24.0
	action_pad.offset_bottom = -24.0
	action_pad.focus_mode = Control.FOCUS_NONE
	action_pad.pivot_offset = Vector2(51, 51)
	action_pad.tooltip_text = "和按 E 一样"
	action_pad.add_theme_stylebox_override("normal", UIStyle.grad_box(UIStyle.CARD.lightened(0.04), UIStyle.CARD.darkened(0.07), 26, UIStyle.CARD_EDGE, 2, 0))
	action_pad.add_theme_stylebox_override("hover", UIStyle.grad_box(UIStyle.CARD.lightened(0.10), UIStyle.CARD, 26, UIStyle.GOLD, 2, 0))
	action_pad.add_theme_stylebox_override("pressed", UIStyle.grad_box(UIStyle.BG_SOFT.darkened(0.06), UIStyle.BG_SOFT.lightened(0.06), 26, UIStyle.GOLD, 2, 0))
	action_pad.pressed.connect(_on_action_pad)
	$Root.add_child(action_pad)

	action_icon = TextureRect.new()
	action_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	action_icon.offset_left = 8.0
	action_icon.offset_top = 6.0
	action_icon.offset_right = -8.0
	action_icon.offset_bottom = -32.0
	action_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	action_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	action_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	action_pad.add_child(action_icon)

	action_cap = Label.new()
	action_cap.set_anchors_preset(Control.PRESET_FULL_RECT)
	action_cap.offset_bottom = -6.0
	action_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_cap.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	action_cap.add_theme_font_size_override("font_size", 14)
	action_cap.add_theme_color_override("font_color", UIStyle.INK)
	action_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	action_pad.add_child(action_cap)

	action_pad.visible = false


## 搬台子的第二颗按钮：空手站在台子边是「搬起」，抱着台子站在空柜台边是「放下」。
## 手机上没有 G，这两步全靠它；键盘玩家按 G 走的是同一套逻辑（player_actions.toggle_carry）。
var carry_btn: Button = null
var carry_icon: TextureRect = null
var carry_cap: Label = null
var _carry_kind: StringName = &""


func _build_carry_btn() -> void:
	carry_btn = Button.new()
	carry_btn.name = "CarryBtn"
	carry_btn.anchor_left = 1.0
	carry_btn.anchor_top = 1.0
	carry_btn.anchor_right = 1.0
	carry_btn.anchor_bottom = 1.0
	# 贴在动作按钮左边，别压住右下角的主交互键
	carry_btn.offset_left = -226.0
	carry_btn.offset_top = -118.0
	carry_btn.offset_right = -140.0
	carry_btn.offset_bottom = -32.0
	carry_btn.focus_mode = Control.FOCUS_NONE
	carry_btn.pivot_offset = Vector2(43, 43)
	carry_btn.add_theme_stylebox_override("normal", UIStyle.grad_box(UIStyle.CARD.lightened(0.04), UIStyle.CARD.darkened(0.07), 22, UIStyle.CARD_EDGE, 2, 0))
	carry_btn.add_theme_stylebox_override("hover", UIStyle.grad_box(UIStyle.CARD.lightened(0.10), UIStyle.CARD, 22, UIStyle.GOLD, 2, 0))
	carry_btn.add_theme_stylebox_override("pressed", UIStyle.grad_box(UIStyle.BG_SOFT.darkened(0.06), UIStyle.BG_SOFT.lightened(0.06), 22, UIStyle.GOLD, 2, 0))
	carry_btn.pressed.connect(_on_carry_btn)
	$Root.add_child(carry_btn)

	carry_icon = TextureRect.new()
	carry_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	carry_icon.offset_left = 8.0
	carry_icon.offset_top = 6.0
	carry_icon.offset_right = -8.0
	carry_icon.offset_bottom = -31.0
	carry_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	carry_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	carry_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	carry_btn.add_child(carry_icon)

	carry_cap = Label.new()
	carry_cap.set_anchors_preset(Control.PRESET_FULL_RECT)
	carry_cap.offset_bottom = -5.0
	carry_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	carry_cap.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	carry_cap.add_theme_font_size_override("font_size", 13)
	carry_cap.add_theme_color_override("font_color", UIStyle.INK)
	carry_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	carry_btn.add_child(carry_cap)

	carry_btn.visible = false


func _show_carry(kind: StringName, text: String) -> void:
	if carry_btn == null:
		return
	if _carry_kind != kind or carry_cap.text != text:
		_carry_kind = kind
		carry_icon.texture = preload("res://assets/textures/act_putdown.svg") if kind == &"putdown" else preload("res://assets/textures/act_carry.png")
		carry_cap.text = text
	if carry_btn.visible:
		return
	carry_btn.visible = true
	if Settings.low_motion:
		carry_btn.modulate.a = 1.0
		return
	carry_btn.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(carry_btn, "modulate:a", 1.0, 0.14)


func _hide_carry() -> void:
	if carry_btn == null:
		return
	carry_btn.visible = false
	_carry_kind = &""


func _on_carry_btn() -> void:
	if Net.is_client():
		return
	if player == null:
		return
	var pa = player.get("actions")
	if pa == null:
		return
	Sfx.play(&"ui", -16.0, 1.06)
	pa.toggle_carry(_carry_target() if pa.carried == null else null)


## 投掷力度条画在玩家头顶（player.gd 里），HUD 只负责在能搬的台子旁补一句 G 的提示
func _set_pad(kind: StringName) -> void:
	if kind == &"":
		_hide_pad()
		return
	if _pad_shown and kind == _pad_kind:
		return
	var changed_icon := kind != _pad_kind
	_pad_kind = kind
	if changed_icon:
		var path := "res://assets/textures/act_%s.png" % String(kind)
		action_icon.texture = load(path) if ResourceLoader.exists(path) else null
		action_cap.text = String(ACT_CAP.get(kind, ""))
	if _pad_shown:
		return
	_pad_shown = true
	action_pad.visible = true
	action_pad.modulate.a = 1.0
	if not Settings.low_motion:
		action_icon.modulate = Color("ffd17b")
		create_tween().tween_property(action_icon, "modulate", Color.WHITE, 0.14)


func _hide_pad() -> void:
	if not _pad_shown:
		return
	_pad_shown = false
	action_pad.visible = false
	_pad_kind = &""


func _on_action_pad() -> void:
	if Net.inputs_locked() or player == null or player.target == null:
		return
	var t = player.target
	if not t.can_interact(player):
		Sfx.play(&"lost", -18.0, 1.3)
		return
	if Net.is_client():
		Net.request_interact(String(t.name), String(GameState.hand.id) if GameState.hand else "")
	else:
		t.on_press(player)
	Sfx.play(&"ui", -16.0, 1.06)


# ---------------------------------------------------------------- 投掷轮盘（右下）
#
# 手里有东西才出现。按住 → 往哪拖就是往哪扔，拖多远就是扔几格（1..5），松手扔出去。
# 手势只在这儿解释，真正的判定交给 player.wheel_*() 和 actions.throw_item()。

const WHEEL_SIZE := 136.0
const WHEEL_R := 58.0                 # 拖到这么远 = 最远 5 格

var wheel: Control = null
var wheel_knob: Panel = null
var wheel_icon: TextureRect = null
var wheel_cap: Label = null
var wheel_tip: Label = null
var _wheel_dragging := false


func _build_wheel() -> void:
	var c := Vector2(WHEEL_SIZE, WHEEL_SIZE) * 0.5

	wheel = Control.new()
	wheel.name = "ThrowWheel"
	# 右下角：缩到 136 并整体让开交互按钮的左侧，盘边不再压到底部标签
	wheel.anchor_left = 1.0
	wheel.anchor_top = 1.0
	wheel.anchor_right = 1.0
	wheel.anchor_bottom = 1.0
	wheel.offset_left = -280.0
	wheel.offset_top = -WHEEL_SIZE - 6.0
	wheel.offset_right = -144.0
	wheel.offset_bottom = -6.0
	wheel.mouse_filter = Control.MOUSE_FILTER_STOP
	wheel.pivot_offset = c
	wheel.gui_input.connect(_on_wheel_input)
	wheel.visible = false
	$Root.add_child(wheel)

	# 盘面：投影 + 渐变 + 盘沿 + 距离刻度，都在 pad_skin 里画
	var face := PadSkin.new()
	face.name = "Face"
	face.mode = 1
	face.tick_ratio = WHEEL_R / (WHEEL_SIZE * 0.5)
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel.add_child(face)

	# 手柄：跟着手指走，里面放手上的东西
	wheel_knob = Panel.new()
	wheel_knob.name = "Knob"
	wheel_knob.size = Vector2(58, 58)
	wheel_knob.position = c - wheel_knob.size * 0.5
	wheel_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wheel_knob_box := UIStyle.card(UIStyle.CARD, 29, UIStyle.GOLD, 2, 0)
	wheel_knob_box.shadow_color = Color(0.26, 0.16, 0.08, 0.30)
	wheel_knob_box.shadow_size = 5
	wheel_knob_box.shadow_offset = Vector2(0, 2)
	wheel_knob.add_theme_stylebox_override("panel", wheel_knob_box)
	wheel.add_child(wheel_knob)

	wheel_icon = TextureRect.new()
	wheel_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	wheel_icon.offset_left = 8.0
	wheel_icon.offset_top = 8.0
	wheel_icon.offset_right = -8.0
	wheel_icon.offset_bottom = -14.0
	wheel_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wheel_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wheel_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel_knob.add_child(wheel_icon)

	# 手柄上写"几格"，拖的时候数字跟着变
	wheel_cap = Label.new()
	wheel_cap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wheel_cap.offset_bottom = 4.0
	wheel_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wheel_cap.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	wheel_cap.add_theme_font_size_override("font_size", 13)
	wheel_cap.add_theme_color_override("font_color", UIStyle.INK)
	wheel_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel_knob.add_child(wheel_cap)

	wheel_tip = Label.new()
	wheel_tip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	wheel_tip.offset_left = -80.0
	wheel_tip.offset_top = -60.0
	wheel_tip.offset_right = 80.0
	wheel_tip.offset_bottom = -12.0
	wheel_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wheel_tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	wheel_tip.add_theme_font_size_override("font_size", 13)
	wheel_tip.add_theme_color_override("font_color", UIStyle.INK)
	wheel_tip.add_theme_color_override("font_outline_color", Color(1, 0.99, 0.96, 1))
	wheel_tip.add_theme_constant_override("outline_size", 4)
	wheel_tip.text = "拖着扔"
	wheel_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel.add_child(wheel_tip)


const NO_FINGER := -99
const MOUSE_FINGER := -2
var _wheel_finger := NO_FINGER
var _stick_finger := NO_FINGER
var _pressed_pads := {}


func _pointer(event: InputEvent) -> int:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return NO_FINGER
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		return event.index
	if event is InputEventMouseMotion or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return MOUSE_FINGER
	return NO_FINGER


## Button 的模拟鼠标只能跟一根手指，第二根在摇杆按住时也要能取菜。
func _finger_pad(btn: Button) -> void:
	var target := Control.new()
	target.name = "HitArea"
	target.mouse_filter = Control.MOUSE_FILTER_STOP
	target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	target.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	target.gui_input.connect(func(event: InputEvent):
		if event is InputEventScreenTouch or event is InputEventMouseButton:
			_pad_input(btn, event)
			target.accept_event())
	btn.visibility_changed.connect(func():
		if not btn.is_visible_in_tree():
			_pressed_pads.erase(btn)
			btn.modulate = Color.WHITE)
	btn.add_child(target)


func _pad_input(btn: Button, event: InputEvent) -> void:
	var finger := _pointer(event)
	if finger == NO_FINGER or btn.disabled or Net.inputs_locked():
		return
	if event.is_pressed() and not _pressed_pads.has(btn):
		_pressed_pads[btn] = finger
		btn.modulate = Color("ffda9c")
	elif _pressed_pads.get(btn, NO_FINGER) == finger:
		_pressed_pads.erase(btn)
		btn.modulate = Color.WHITE
		if not event.is_canceled() and Rect2(Vector2.ZERO, btn.size).has_point(event.position) and btn.is_visible_in_tree():
			btn.pressed.emit()


func _on_wheel_input(event: InputEvent) -> void:
	if player == null or Net.inputs_locked():
		return
	var finger := _pointer(event)
	if finger == NO_FINGER:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.is_pressed() and not _wheel_dragging and player.wheel_begin():
			_wheel_dragging = true
			_wheel_finger = finger
			_move_knob(Vector2.ZERO)
			Sfx.play(&"ui", -20, 1.12)
		elif _wheel_finger == finger and not event.is_pressed():
			_wheel_dragging = false
			_wheel_finger = NO_FINGER
			if event.is_canceled():
				player.cancel_charge()
			else:
				player.wheel_release()
			_move_knob(Vector2.ZERO)
		wheel.accept_event()
	elif _wheel_dragging and _wheel_finger == finger:
		var off: Vector2 = event.position - Vector2.ONE * WHEEL_SIZE * 0.5
		player.wheel_drag(off, WHEEL_R)
		_move_knob(off)
		# 距离放在手指上方。触屏按住轮盘时，手指正好遮住中心。
		wheel_tip.text = "松手扔%d格" % player.throw_steps() if player.charge_power > 0.02 else "拖动瞄准"
		wheel.accept_event()


## 手柄跟手，但不许拖出最远圈
func _move_knob(off: Vector2) -> void:
	if wheel_knob == null:
		return
	var c := Vector2(WHEEL_SIZE, WHEEL_SIZE) * 0.5
	var v := off.limit_length(WHEEL_R)
	wheel_knob.position = c + v - wheel_knob.size * 0.5
	if off.length() <= WHEEL_R * 0.12:
		wheel_cap.text = ""


## 手里有东西、没抱台子、没在结算，才把轮盘摆出来
func _refresh_wheel() -> void:
	if wheel == null:
		return
	var carrying: bool = player != null and player.actions != null and player.actions.carried != null
	var show := GameState.hand != null and not carrying and not result.visible and not Net.inputs_locked()
	if wheel.visible != show:
		wheel.visible = show
		if not show:
			_wheel_dragging = false
			_wheel_finger = NO_FINGER
			if player and player.charging:
				player.cancel_charge()
	if not show:
		return
	if _wheel_dragging:
		return
	wheel_icon.texture = GameState.hand.icon if GameState.hand else null
	wheel_cap.text = ""
	wheel_tip.text = "拖着扔"


# ---------------------------------------------------------------- 移动摇杆（左下 · 仅移动端）
#
# 桌面用 WASD，这块盘根本不出现；手机 / 网页版才摆出来，只做一件事：
# 把手指相对盘心的偏移（归一化，0..1 = 慢走..快走）写进 player.touch_move。

const STICK_SIZE := 168.0
const STICK_R := 62.0

var stick: Control = null
var stick_knob: Panel = null
var _stick_dragging := false
var force_stick := false            # 截图工具用它把摇杆亮出来看看效果


func _build_stick() -> void:
	var c := Vector2(STICK_SIZE, STICK_SIZE) * 0.5

	stick = Control.new()
	stick.name = "MoveStick"
	stick.anchor_top = 1.0
	stick.anchor_bottom = 1.0
	stick.offset_left = 8.0
	stick.offset_top = -STICK_SIZE - 6.0
	stick.offset_right = 8.0 + STICK_SIZE
	stick.offset_bottom = -6.0
	stick.mouse_filter = Control.MOUSE_FILTER_STOP
	stick.pivot_offset = c
	stick.gui_input.connect(_on_stick_input)
	$Root.add_child(stick)

	var face := PadSkin.new()
	face.name = "Face"
	face.mode = 0
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stick.add_child(face)

	stick_knob = Panel.new()
	stick_knob.name = "Knob"
	stick_knob.size = Vector2(72, 72)
	stick_knob.position = c - stick_knob.size * 0.5
	stick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var knob_box := UIStyle.card(Color(1.0, 0.99, 0.96, 0.96), 36, UIStyle.CARD_EDGE, 2, 0)
	knob_box.shadow_color = Color(0.26, 0.16, 0.08, 0.26)
	knob_box.shadow_size = 6
	knob_box.shadow_offset = Vector2(0, 3)
	stick_knob.add_theme_stylebox_override("panel", knob_box)
	stick.add_child(stick_knob)

	stick.visible = stick_wanted()


## 真机触摸屏 / 手机导出 / 网页版手机浏览器，才需要这块盘
func stick_wanted() -> bool:
	return force_stick or Settings.force_stick or ScreenFit.touch or ScreenFit.touch_device


func _on_stick_input(event: InputEvent) -> void:
	if player == null or not stick.visible or Net.inputs_locked():
		return
	var finger := _pointer(event)
	if finger == NO_FINGER:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.is_pressed() and not _stick_dragging:
			_stick_finger = finger
			_stick_dragging = true
			_stick_move(event.position)
		elif finger == _stick_finger and not event.is_pressed():
			_stick_release()
		stick.accept_event()
	elif _stick_dragging and _stick_finger == finger:
		_stick_move(event.position)
		stick.accept_event()


func release_pads() -> void:
	if not is_instance_valid(stick):
		return
	_stick_release()
	_wheel_dragging = false
	_wheel_finger = NO_FINGER
	_move_knob(Vector2.ZERO)
	if is_instance_valid(player) and player.charging:
		player.cancel_charge()
	for b in _pressed_pads:
		b.modulate = Color.WHITE
	_pressed_pads.clear()


func _layout_pads() -> void:
	var u := ScreenFit.hud_zoom()
	var area := ScreenFit.local_safe()
	var px := area.size / u
	var reach := 14.0 if ScreenFit.portrait else 22.0
	var d := maxf(64 / u, 80 if ScreenFit.portrait else 96)
	var move := maxf(60 / u, 116 if ScreenFit.portrait else 150)
	var other := maxf(44 / u, 96 if ScreenFit.portrait else 112)
	var pocket := maxf(44 / u, 60 if ScreenFit.portrait else 74)
	var gap := 12.0
	var move_pos := Vector2(move * 0.5 + reach + 6.0, px.y - move * 0.5 - reach - 10.0)
	var wheel_pos := Vector2(px.x - reach - maxf(other, d) * 0.5, px.y - reach - other * 0.5)
	var button_pos := Vector2(wheel_pos.x, wheel_pos.y - other * 0.5 - maxf(gap, 20 / u) - d * 0.5)
	var carry_pos := Vector2(wheel_pos.x - maxf(other, d) * 0.5 - gap - pocket * 0.5, wheel_pos.y - other * 0.36)
	if not ScreenFit.portrait and area.size.x >= 480 and (ScreenFit.compact or ScreenFit.touch_device):
		# 手机以安全区短边估算拇指落点。主键固定，投掷在左上、搬运在右上。
		# 下限用逻辑像素，保持小屏可点，上限避免平板上离边过远。
		var span := clampf(area.size.y, 320, 500)
		move = span * 0.22 / u
		d = maxf(64, span * 0.185) / u
		other = maxf(48, span * 0.14) / u
		pocket = maxf(44, span * 0.12) / u
		var inset := minf(area.size.x * 0.21, span * 0.26) / u
		move_pos = Vector2(inset, px.y - span * 0.23 / u)
		button_pos = Vector2(px.x - inset, move_pos.y)
		wheel_pos = button_pos - Vector2((d + other) * 0.5 + 9 / u, d * 0.52)
		carry_pos = button_pos + Vector2(d * 0.4, -(d + pocket) * 0.5 - 10 / u)
	elif button_pos.y < px.y * 0.42:
		button_pos = Vector2(wheel_pos.x - other * 0.5 - gap - d * 0.5, wheel_pos.y)
		carry_pos = Vector2(wheel_pos.x, wheel_pos.y - other * 0.5 - gap - pocket * 0.5)
	if Settings.left_handed:
		move_pos.x = px.x - move_pos.x
		button_pos.x = px.x - button_pos.x
		wheel_pos.x = px.x - wheel_pos.x
		carry_pos.x = px.x - carry_pos.x
	_place_pad(stick, area.position + move_pos * u, move * u)
	_place_pad(action_pad, area.position + button_pos * u, d * u)
	_place_pad(carry_btn, area.position + carry_pos * u, pocket * u)
	_place_pad(wheel, area.position + wheel_pos * u, other * u)
	# 先按点击区域反算字号。否则小屏 64 像素的轮盘会把字缩到 10 像素以下。
	action_cap.add_theme_font_size_override("font_size", mini(23, ceili(ScreenFit.font(14) * action_pad.size.x / (d * minf(1, u)))))
	carry_cap.add_theme_font_size_override("font_size", ceili(ScreenFit.font(14) * carry_btn.size.x / (pocket * minf(1, u))))
	wheel_tip.add_theme_font_size_override("font_size", mini(41, ceili(ScreenFit.font(13) * WHEEL_SIZE / (other * minf(1, u)))))
	stick.visible = stick_wanted()
	action_pad.tooltip_text = "" if ScreenFit.touch else "和按 E 一样"
	_fit_coach()


func _place_pad(node: Control, center: Vector2, side: float) -> void:
	node.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	node.pivot_offset = node.size * 0.5
	node.position = center - node.pivot_offset
	node.scale = Vector2.ONE * side / maxf(node.size.x, 1.0)


func _stick_move(pos: Vector2) -> void:
	var c := Vector2(STICK_SIZE, STICK_SIZE) * 0.5
	var off: Vector2 = pos - c
	var v := off.limit_length(STICK_R)
	stick_knob.position = c + v - stick_knob.size * 0.5
	if player:
		player.touch_move = v / STICK_R      # 推一半就半速走，推到底才全速


func _stick_release() -> void:
	_stick_dragging = false
	_stick_finger = NO_FINGER
	stick_knob.position = Vector2(STICK_SIZE, STICK_SIZE) * 0.5 - stick_knob.size * 0.5
	if player:
		player.touch_move = Vector2.ZERO


func _process(_delta: float) -> void:
	_refresh_live_ui()
	_refresh_rating()
	if player == null:
		return
	_refresh_wheel()
	var t = player.target
	if result.visible:
		prompt_box.modulate.a = lerpf(prompt_box.modulate.a, 0.0, 0.2)
		_hide_pad()
		_hide_carry()
		return
	var pa = player.get("actions")
	# 已经抱着一台台子：只关心"面前那格能不能放"，能放才给「放下」
	if pa != null and pa.carried != null:
		_hide_pad()
		var cell = pa.placement_cell()
		var why := String(pa.placement_error(cell))
		prompt_box.modulate.a = lerpf(prompt_box.modulate.a, 1.0, 0.2)
		if why == "":
			var other: Station = pa.swap_target(cell)
			prompt_label.modulate.a = 1.0
			if other:
				var pending: bool = pa.confirmed(cell, other)
				prompt_label.text = ("再按一次确认换位" if pending else "黄框 · 与「%s」交换位置" % other.label_text)
				_show_carry(&"putdown", "确认" if pending else "换位")
			else:
				prompt_label.text = "绿框 · 放下「%s」" % pa.carried.label_text
				_show_carry(&"putdown", "放下")
		else:
			prompt_label.text = why
			prompt_label.modulate.a = 0.45
			_hide_carry()
		return
	# 空手站在能搬的台子边上：多给一颗「搬起」（手机没有 G 键就走这条）
	var carry_st: Station = _carry_target()
	if carry_st != null:
		_show_carry(&"carry", "搬起")
	else:
		_hide_carry()
	if t == null or not t.can_interact(player):
		if carry_st != null:
			prompt_box.modulate.a = lerpf(prompt_box.modulate.a, 1.0, 0.2)
			prompt_label.text = "「%s」——点「搬起」抱着走" % carry_st.label_text
			prompt_label.modulate.a = 1.0
		elif t == null:
			prompt_box.modulate.a = lerpf(prompt_box.modulate.a, 0.0, 0.2)
		else:
			prompt_box.modulate.a = lerpf(prompt_box.modulate.a, 1.0, 0.2)
			prompt_label.text = t.prompt(player).replace("[E] ", "") if ScreenFit.touch else t.prompt(player)
			prompt_label.modulate.a = 0.45
		_hide_pad()
		return
	prompt_box.modulate.a = lerpf(prompt_box.modulate.a, 1.0, 0.2)
	prompt_label.text = t.prompt(player).replace("[E] ", "") if ScreenFit.touch else t.prompt(player)
	prompt_label.modulate.a = 1.0
	_set_pad(t.action_kind())
	# 按钮上只写这一下"在干什么"（取料/放入/出餐…），别再拼"可搬"——
	# 能搬台子是另一枚「搬起」按钮的事，混在一起两个意思都变糊。
	if _pad_shown:
		action_cap.text = _short_action(t)


func _short_action(target: Interactable) -> String:
	if target is WastePickup:
		return "捡起废料"
	var t := target as Station
	if t and t.offline():
		return "修理"
	if t and not GameState.hand:
		var item: ItemDef
		match t.mode:
			Station.Mode.SOURCE: item = t.source_item
			Station.Mode.TRAY: item = t.tray_item
			Station.Mode.PROCESS: item = t.extra.result(t)
		if item and item.display_name.length() <= 3:
			return "取" + item.display_name
	return String(ACT_CAP.get(_pad_kind, "操作"))


## 手边（够得着）能搬的台子：空手、且不是钉死的取餐口
func _carry_target() -> Station:
	if Net.is_client() or player == null or GameState.hand != null:
		return null
	var pa = player.get("actions")
	if pa == null:
		return null
	var st = pa.nearest_station()
	if st == null or not pa.is_movable(st):
		return null
	return st


## 顶栏那两颗按钮和账单小字：只在"自己一个人在跑生涯"的时候出现
func _refresh_live_ui() -> void:
	if bill_label == null or btn_shop == null or btn_close == null:
		return
	var main_node := get_parent()
	var live: bool = RunMode.is_career() and not Net.is_client() and not result.visible
	var running_now: bool = live and main_node != null and "running" in main_node and bool(main_node.running)
	bill_label.visible = live
	btn_shop.visible = live
	btn_close.visible = not result.visible
	btn_shop.disabled = not running_now
	btn_close.disabled = not (Net.is_client() or main_node.running)
	if not live:
		return
	var text := _bill_text()
	if text != _bill_shown:
		_bill_shown = text
		fit_readings()


# 短屏保留秒数和模式，优先省略章节名，不能让省略号吞掉倒计时。
func fit_readings() -> void:
	var line := _time_full
	var parts := line.split(" · ")
	var font := time_label.get_theme_font("font")
	var fs := time_label.get_theme_font_size("font_size")
	if parts.size() > 2 and font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > time_label.size.x:
		line = parts[0] + " · " + parts[-1]
	time_label.text = line
	bill_label.text = _bill_shown if bill_label.size.x >= 232 else _bill_shown.replace("房租 ", "租").replace("周税约 ", "税").replace("（今天结）", "今日").replace(" 天后结税", "天后结税")


func set_time(ratio: float, text := "") -> void:
	time_bar.value = clampf(ratio, 0.0, 1.0) * 100.0
	time_bar.modulate = Color(1, 1, 1, 1).lerp(Color(1.25, 0.55, 0.5, 1), 1.0 - ratio)
	var line: String = text if text != "" else "第 %d 天 · %d 秒" % [GameState.day_index, ceili(ratio * get_parent().day_duration)]
	if line != _time_full:
		_time_full = line
		fit_readings()


func show_result(stats: Dictionary) -> void:
	for c in result_stats.get_children():
		result_stats.remove_child(c)
		c.queue_free()
	_add_stat("营业额", "¥%d" % stats.revenue, UIStyle.GOLD)
	_add_stat("历史最高", "¥%d" % GameState.best_revenue, UIStyle.DIM)
	_add_stat("成交", "%d 单" % stats.done)
	_add_stat("跑单", "%d 单" % stats.lost, UIStyle.RED if stats.lost > 0 else UIStyle.INK)
	_add_stat("平均等待", "%.1f 秒" % stats.avg_wait, UIStyle.DIM)
	result_hint.text = "手上 ¥%d · 明天还能买更好的" % GameState.money
	btn_next.text = "开第 %d 天  （R）" % (GameState.day_index + 1)
	refresh_upgrades()
	_refresh_menu()
	_refresh_stock()
	result.visible = true


## 结算表的一行：左边项目名，右边数值
func _add_stat(key: String, value: String, value_color := UIStyle.INK) -> void:
	var k := Label.new()
	k.text = key
	k.add_theme_color_override("font_color", UIStyle.DIM)
	k.add_theme_font_size_override("font_size", 17)
	result_stats.add_child(k)

	var v := Label.new()
	v.text = value
	v.add_theme_color_override("font_color", value_color)
	v.add_theme_font_size_override("font_size", 19)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result_stats.add_child(v)


func hide_result() -> void:
	result.visible = false


func refresh_upgrades() -> void:
	# 小工改成按时计费：按钮永远能点（在岗时是「再续一段」），价钱进面板里拨
	if GameState.helper_on():
		btn_helper.text = "小工在岗 · 还剩 %d 秒（再雇一段）" % ceili(GameState.helper_left)
	else:
		btn_helper.text = "雇小工（按时计费 ¥1/秒）"
	btn_helper.disabled = false

	btn_fryer.text = "炸锅已满配" if GameState.up_fryer >= 1 else "再买一口炸锅    ¥%d" % PRICE_FRYER
	btn_fryer.disabled = GameState.up_fryer >= 1 or GameState.money < PRICE_FRYER

	btn_speed.text = ("移速 满级" if GameState.up_speed >= MAX_SPEED
		else "练手速 +40 移速    ¥%d（%d/%d）" % [PRICE_SPEED, GameState.up_speed, MAX_SPEED])
	btn_speed.disabled = GameState.up_speed >= MAX_SPEED or GameState.money < PRICE_SPEED

	btn_patience.text = ("耐心 满级" if GameState.up_patience >= MAX_PATIENCE
		else "招呼客人 +4s 耐心    ¥%d（%d/%d）" % [PRICE_PATIENCE, GameState.up_patience, MAX_PATIENCE])
	btn_patience.disabled = GameState.up_patience >= MAX_PATIENCE or GameState.money < PRICE_PATIENCE


# ---------------------------------------------------------------- 菜单

## 重建菜单勾选项（每件已解锁的成品一行）
func _refresh_menu() -> void:
	for c in menu_row.get_children():
		c.queue_free()
	for it in GameState.unlocked_sellable():
		var cb := CheckBox.new()
		cb.text = "%s ¥%d" % [it.display_name, it.price]
		cb.add_theme_font_size_override("font_size", 16)
		cb.add_theme_color_override("font_color", UIStyle.INK)
		cb.add_theme_color_override("font_hover_color", UIStyle.GOLD)
		cb.add_theme_color_override("font_pressed_color", UIStyle.INK)
		cb.button_pressed = GameState.menu_ids.has(it.id)
		cb.toggled.connect(_on_menu_toggled.bind(it.id))
		menu_row.add_child(cb)


func _on_menu_toggled(on: bool, id: StringName) -> void:
	GameState.toggle_menu(id, on)
	SaveManager.save_game()
	_refresh_menu.call_deferred()


# ---------------------------------------------------------------- 进货

## 今天用得上的原料按进价排一行，点一下就进一箱
func _refresh_stock() -> void:
	for c in stock_row.get_children():
		stock_row.remove_child(c)
		c.queue_free()
	for it in GameState.unlocked_ingredients():
		var b := Button.new()
		var price := it.crate_price()
		b.text = "%s  %d / ¥%d" % [it.display_name, GameState.stock_of(it.id), price]
		b.tooltip_text = "点一下进 %d 个%s（¥%d），卖不完留到明天" % [it.crate_size, it.display_name, price]
		b.custom_minimum_size = Vector2(128, 42)
		UIStyle.paint_button_row(b, 14, false)
		b.disabled = GameState.money < price
		b.pressed.connect(_on_buy_stock.bind(it.id))
		stock_row.add_child(b)


func _on_buy_stock(id: StringName) -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.buy_crate(id):
		Sfx.play(&"coin", -14.0, 0.86)
		_summary_after_buy()


# ---------------------------------------------------------------- 指南

func open_tutorial() -> void:
	ScreenFit.release_inputs.emit()
	tutorial.open()


func _on_guide() -> void:
	Sfx.play(&"ui", -12.0)
	open_tutorial()


func _on_guide_closed() -> void:
	Sfx.play(&"ui", -12.0)


# ---------------------------------------------------------------- 升级

func _on_buy_helper() -> void:
	Sfx.play(&"ui", -12.0)
	# 时长和价钱都在面板里定（每秒 ¥1 × 口碑），这里只负责叫出来
	var m := get_parent()
	if m and m.has_method("open_hire"):
		m.call("open_hire")


func _on_buy_fryer() -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.up_fryer >= 1:
		return
	if GameState.spend(PRICE_FRYER):
		GameState.up_fryer = 1
		_summary_after_buy()


func _on_buy_speed() -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.up_speed >= MAX_SPEED:
		return
	if GameState.spend(PRICE_SPEED):
		GameState.up_speed += 1
		_summary_after_buy()


func _on_buy_patience() -> void:
	Sfx.play(&"ui", -12.0)
	if GameState.up_patience >= MAX_PATIENCE:
		return
	if GameState.spend(PRICE_PATIENCE):
		GameState.up_patience += 1
		_summary_after_buy()


func _summary_after_buy() -> void:
	result_hint.text = "手上 ¥%d · 明天还能买更好的" % GameState.money
	btn_next.text = "开第 %d 天  （R）" % (GameState.day_index + 1)
	refresh_upgrades()
	_refresh_stock()
	SaveManager.save_game()


func _on_next_day() -> void:
	Sfx.play(&"ui", -10.0)
	# 冲刺 / 无尽 / 沙盒没有"下一天"，再开就是同一套规则重来
	if not RunMode.is_career():
		get_tree().reload_current_scene()
		return
	var m = get_parent()
	if m and m.has_method("next_day"):
		m.next_day()
	else:
		get_tree().reload_current_scene()


func _on_wipe() -> void:
	SaveManager.wipe()
	GameState.reset_run()
	get_tree().reload_current_scene()


# ---------------------------------------------------------------- 数据回调

func _on_money(total: int) -> void:
	money_label.text = "¥ %d" % total


## 收钱的三下之一：金币从顾客站的柜台飞向顶栏钱袋，落袋时数字弹一下。
## 起点是世界坐标（顾客位置），先换算成屏幕坐标，HUD 这层不跟相机走，所以直接就是屏幕位。
func _on_coin_fly(at: Vector2, amount: int) -> void:
	if money_label == null or not money_label.is_inside_tree():
		return
	if Settings.low_motion:
		return
	var from: Vector2 = transform.affine_inverse() * get_viewport().get_canvas_transform() * at
	from.y -= 30.0
	var to: Vector2 = money_label.get_global_rect().get_center()
	var coin_size := 28.0 if amount >= 20 else 22.0
	var coin := Control.new()
	coin.set_script(preload("res://ui/gold_coin.gd"))
	coin.size = Vector2(coin_size, coin_size)
	coin.position = from - coin.size * 0.5
	coin.z_index = 300
	$Root.add_child(coin)

	var arc := 56.0 + clampf(from.distance_to(to) * 0.10, 0.0, 90.0)
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		var p: Vector2 = from.lerp(to, t)
		p.y -= sin(t * PI) * arc
		if is_instance_valid(coin):
			coin.position = p - coin.size * 0.5
	, 0.0, 1.0, 0.58).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if is_instance_valid(coin):
			coin.queue_free()
		_pop_money())


## 钱数被"敲"了一下：放大再回弹
func _pop_money() -> void:
	if money_label == null or Settings.low_motion:
		return
	var target: Label = money_label
	target.pivot_offset = target.size * 0.5
	var tw := create_tween()
	tw.tween_property(target, "scale", Vector2(1.18, 1.18), 0.08)
	tw.tween_property(target, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK)


func _on_hand(item: ItemDef) -> void:
	if item == null:
		hand_label.text = "空手"
		hand_label.tooltip_text = ""
		hand_label.modulate = Color(1, 1, 1, 1)
		hand_label.add_theme_color_override("font_color", Color(0.47, 0.4, 0.33))
		swatch.texture = null
	else:
		var window := int(item.serving.get("zone", -1))
		hand_label.text = item.display_name + (" · %d 号口" % (window + 1) if window >= 0 else "")
		hand_label.tooltip_text = item.serving_label()
		hand_label.modulate = Color(1, 1, 1, 1)
		hand_label.add_theme_color_override("font_color", UIStyle.INK)
		swatch.texture = item.icon


func _on_toast(text: String) -> void:
	# 营业台在事件栏统一显示临时提醒，避免与头顶菜图重叠。
	toast_label.text = text
	toast_label.modulate.a = 1.0
	if _toast_tween and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(clampf(text.length() * 0.075, 1.25, 3.2))
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.1)


# ---------------------------------------------------------------- 教练条（一次性教学）
## 遇到"这事第一次发生"时在厨房空地上横一条说明：扔地上了 / 糊锅了。
## 每条只说一次（GameState.tip_once），可点「知道了」或等它自己淡出。

const COACH_POS := Vector2(300, 566)
const COACH_SIZE := Vector2(680, 116)

var coach: Panel = null
var _coach_title: Label = null
var _coach_body: Label = null
var _coach_tw: Tween = null
var _coach_ok: Button


func _build_coach() -> void:
	var root: Control = $Root
	coach = Panel.new()
	coach.name = "Coach"
	coach.position = COACH_POS
	coach.size = COACH_SIZE
	coach.visible = false
	coach.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := UIStyle.card(Color(0.14, 0.11, 0.08, 0.94), 16, UIStyle.GOLD, 2, 18)
	sb.shadow_color = UIStyle.SHADOW
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 6)
	coach.add_theme_stylebox_override("panel", sb)
	root.add_child(coach)

	_coach_title = Label.new()
	_coach_title.position = Vector2(20, 14)
	_coach_title.size = Vector2(COACH_SIZE.x - 130, 26)
	_coach_title.add_theme_font_size_override("font_size", 18)
	_coach_title.add_theme_color_override("font_color", UIStyle.GOLD)
	_coach_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coach.add_child(_coach_title)

	_coach_body = Label.new()
	_coach_body.position = Vector2(20, 44)
	_coach_body.size = Vector2(COACH_SIZE.x - 150, 62)
	_coach_body.add_theme_font_size_override("font_size", 14)
	_coach_body.add_theme_color_override("font_color", Color(0.95, 0.92, 0.86))
	_coach_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_coach_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coach.add_child(_coach_body)

	var ok := Button.new()
	_coach_ok = ok
	ok.text = "知道了"
	ok.position = Vector2(COACH_SIZE.x - 108, 12)
	ok.size = Vector2(88, 32)
	ok.focus_mode = Control.FOCUS_NONE
	UIStyle.paint_button_ghost(ok, 13)
	ok.pressed.connect(_hide_coach)
	coach.add_child(ok)

	# 投掷摔在地上（accepted=false）才教；糊锅走 EventBus
	var acts := get_parent().get_node_or_null("Actions")
	if acts:
		acts.thrown.connect(_on_throw_tip)
	EventBus.station_burnt.connect(_on_burnt_tip)


func _fit_coach() -> void:
	if not coach or not _coach_ok:
		return
	var area := ScreenFit.local_safe()
	var px := area.size
	var slim := ScreenFit.compact
	var available := area.grow(-11)
	var bottom := px.y - (144 if ScreenFit.portrait else (53 if slim else 200))
	if slim and not ScreenFit.portrait:
		# 按镜像和缩放后的按钮边界留出整块空位，窄屏放不下时上移。
		var left := 0.0
		var right := px.x
		var top := px.y
		for pad: Control in [stick, action_pad, wheel, carry_btn]:
			var rect := (pad.get_transform() * Rect2(Vector2.ZERO, pad.size)).grow(8)
			top = minf(top, rect.position.y)
			if rect.get_center().x < px.x * 0.5:
				left = maxf(left, rect.end.x)
			else:
				right = minf(right, rect.position.x)
		if right - left >= 278:
			available.position.x = left
			available.size.x = right - left
		else:
			bottom = top
	var w := minf(available.size.x, 602)
	var font_size := ScreenFit.font(14 if slim else 15)
	_coach_title.add_theme_font_size_override("font_size", ScreenFit.font(16 if slim else 18))
	_coach_title.position = Vector2(12, 10)
	_coach_title.size = Vector2(w - 109, 32)
	_coach_title.clip_text = true
	_coach_body.add_theme_font_size_override("font_size", font_size)
	var font := _coach_body.get_theme_font("font")
	var h := maxf(30, ceili(font.get_multiline_string_size(_coach_body.text, HORIZONTAL_ALIGNMENT_LEFT, w - 30, font_size).y) + 7)
	_coach_body.position = Vector2(12, 51)
	_coach_body.size = Vector2(w - 24, h)
	UIStyle.fit_button(_coach_ok, 14)
	_coach_ok.size = Vector2(83, 44)
	_coach_ok.position = Vector2(w - 89, 5)
	coach.size = Vector2(w, 63 + h)
	coach.position = Vector2(available.get_center().x - w * 0.5, maxf(5, bottom - coach.size.y))


func coach_tip(id: String, title: String, body: String, hold := 9.0) -> void:
	if coach == null or not GameState.tip_once(id):
		return
	SaveManager.save_game()
	_coach_title.text = title
	_coach_body.text = body
	_fit_coach()
	coach.visible = true
	coach.modulate.a = 0.0
	if _coach_tw and _coach_tw.is_valid():
		_coach_tw.kill()
	_coach_tw = create_tween()
	_coach_tw.tween_property(coach, "modulate:a", 1.0, 0.0 if Settings.low_motion else 0.22)
	_coach_tw.tween_interval(hold)
	_coach_tw.tween_property(coach, "modulate:a", 0.0, 0.5)
	_coach_tw.tween_callback(_hide_coach)


func _hide_coach() -> void:
	if _coach_tw and _coach_tw.is_valid():
		_coach_tw.kill()
	if coach:
		coach.visible = false


func _on_throw_tip(item: ItemDef, accepted: bool) -> void:
	if accepted:
		return
	coach_tip("tip_throw_waste", "扔偏了，清一下地面",
		"空手靠近废料，捡起来送到垃圾桶。留在地上会挡路。")


func _on_burnt_tip() -> void:
	coach_tip("tip_burnt", "糊了，先把锅腾出来",
		"空手拿走焦块，丢到垃圾桶。下一锅留在灶旁，看见可取就起锅。")
