extends Control
## 指南可从营业界面打开。第一单直接在厨房内逐步教学。
## 打开时把整棵树暂停（本节点是 PROCESS_MODE_ALWAYS，所以按钮照样能点）。
##
## 第一天只讲开张要做的四件事，翻完就上工。砍价、投掷、托盘、分区、八章、打烊这些
## 等玩家真撞上了再教（HUD 的教练卡会露头），不在开局一口气灌完。
## 每页底下挂一枚"键帽"：写的就是游戏里那枚按钮上的字，玩家低头就能对上号。

signal closed

@onready var icon_rect: TextureRect = $Card/Box/Icon
@onready var title_label: Label = $Card/Box/Title
@onready var body_label: Label = $Card/Box/Read/Body
@onready var dots: Label = $Card/Box/Foot/Dots
@onready var btn_prev: Button = $Card/Box/Foot/Prev
@onready var btn_next: Button = $Card/Box/Foot/Next
@onready var btn_skip: Button = $Card/Box/Foot/Skip
@onready var card: PanelContainer = $Card
@onready var box: VBoxContainer = $Card/Box

const PAGES := [
	{
		"title": "第一单 · 炸薯条",
		"body": "先看客人头顶的菜品。今天从一份薯条开始。\n取土豆、切条、油炸，再送到客人面前。",
		"icon": "res://assets/textures/ch_chef.png",
		"key": "按钮",
		"hint": "走近工位，动作按钮就会写出能做什么。",
	},
	{
		"title": "① 取一份土豆",
		"body": "走到土豆箱前，拿一份土豆。\n箱子旁的数字是库存，用完可以去商店补货。",
		"icon": "res://assets/textures/item_potato.png",
		"key": "取土豆",
		"hint": "看手里的图案，拿对了再往切板走。",
	},
	{
		"title": "② 切条，再下锅",
		"body": "把土豆放在切板上，切好取走。把薯条坯放进炸锅，留在旁边看火。\n见到「可取」及时起锅，放久了会糊。",
		"icon": "res://assets/textures/item_fries.png",
		"key": "放入",
		"hint": "同一枚按钮，出锅时会变成取餐提示。",
	},
	{
		"title": "③ 送到中间窗口",
		"body": "拿着薯条走到中间出餐口，交给点单的客人。\n客人头顶的进度条代表耐心。以后有多个窗口，先看气泡上的窗口号。",
		"icon": "res://assets/textures/item_fries.png",
		"key": "出餐",
		"hint": "点头顶气泡查单。点客人本人会让价。",
	},
	{
		"title": "④ 清掉焦块",
		"body": "炸糊后，空手从锅里取出焦块，走到垃圾桶旁丢掉。\n拿错的东西也可以这样处理。腾出手，就能继续做菜。",
		"icon": "res://assets/textures/st_trash.png",
		"key": "扔掉",
		"hint": "看准垃圾桶再丢，免得把下一份薯条丢了。",
	},
]

var index := 0
var _key_row: HBoxContainer
var _key_cap: PanelContainer
var _key_text: Label
var _key_hint: Label
var _before: Control
var _paused_here := false


func _ready() -> void:
	add_to_group(&"focus_scope")
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	card.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	var ledger = preload("res://ui/ledger_style.gd")
	ledger.button(btn_prev)
	ledger.button(btn_skip)
	ledger.button(btn_next, true)
	btn_skip.add_theme_color_override("font_color", UIStyle.DIM)
	dots.add_theme_color_override("font_color", UIStyle.DIM)
	_build_key_row()
	$Card/Box/Read.swipe.connect(func(direction: int):
		if direction < 0:
			_prev()
		elif index < PAGES.size() - 1:
			_next())
	btn_prev.pressed.connect(_prev)
	btn_next.pressed.connect(_next)
	btn_skip.pressed.connect(close)
	ScreenFit.changed.connect(_arrange)
	ScreenFit.input_changed.connect(_hint)
	card.minimum_size_changed.connect(_fit_card)


func _fit_card() -> void:
	if visible:
		var area := ScreenFit.local_safe()
		var dims := (area.size - Vector2(16, 16)).min(Vector2(703, 525))
		card.size = dims
		card.position = area.get_center() - dims * 0.5


func _arrange() -> void:
	if not visible:
		return
	var bg: Rect2 = Rect2(-ScreenFit.safe.position / ScreenFit.unit, ScreenFit.canvas / ScreenFit.unit)
	$Dim.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	$Dim.position = bg.position
	$Dim.size = bg.size
	var area := ScreenFit.local_safe().size
	var short := area.y < 497
	var narrow := area.x < 484
	var spacing := 7 if short or narrow else 13
	var sb := preload("res://ui/ledger_style.gd").sheet(11 if short or narrow else 22)
	card.add_theme_stylebox_override("panel", sb)
	box.add_theme_constant_override("separation", spacing)
	$Card/Box/Foot.add_theme_constant_override("separation", spacing)
	for b in [btn_prev, btn_next, btn_skip]:
		b.custom_minimum_size.x = (58.0 if b == btn_skip else 80.0) if narrow else 115.0
		UIStyle.fit_button(b, 14 if narrow else 16)
	dots.custom_minimum_size.x = 40
	dots.visible = area.x > 360
	icon_rect.visible = not short
	icon_rect.custom_minimum_size.y = 88 if narrow else 102
	title_label.add_theme_font_size_override("font_size", ScreenFit.font(20 if short or narrow else 24))
	body_label.add_theme_font_size_override("font_size", ScreenFit.font(16 if short or narrow else 18))
	_key_hint.add_theme_font_size_override("font_size", ScreenFit.font(14))
	_key_text.add_theme_font_size_override("font_size", ScreenFit.font(14))
	_fit_card()


func _build_key_row() -> void:
	_key_row = HBoxContainer.new()
	_key_row.name = "KeyRow"
	_key_row.add_theme_constant_override("separation", 10)
	_key_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_key_row)
	box.move_child(_key_row, $Card/Box/Read.get_index() + 1)

	_key_cap = PanelContainer.new()
	_key_cap.custom_minimum_size = Vector2(0, 30)
	var cap := UIStyle.card(UIStyle.GOLD, 10, UIStyle.GOLD.darkened(0.35), 1, 12)
	_key_cap.add_theme_stylebox_override("panel", cap)
	_key_row.add_child(_key_cap)

	_key_text = Label.new()
	_key_text.add_theme_font_size_override("font_size", 15)
	_key_text.add_theme_color_override("font_color", UIStyle.ON_GOLD)
	_key_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_key_cap.add_child(_key_text)

	_key_hint = Label.new()
	_key_hint.size.x = 270
	_key_hint.size_flags_horizontal = SIZE_EXPAND_FILL
	_key_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_key_hint.add_theme_font_size_override("font_size", 13)
	_key_hint.add_theme_color_override("font_color", UIStyle.DIM)
	_key_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_key_row.add_child(_key_hint)


func open() -> void:
	if visible:
		return
	_before = get_viewport().gui_get_focus_owner()
	index = 0
	move_to_front()
	show()
	_render()
	_arrange()
	btn_next.grab_focus()
	_paused_here = not get_tree().paused and not Net.is_client()
	if _paused_here:
		get_tree().paused = true


func close() -> void:
	if not visible:
		return
	hide()
	GameState.seen_tutorial = true
	if not Net.is_client():
		SaveManager.save_game()
	if _paused_here:
		get_tree().paused = false
	if is_instance_valid(_before) and _before.is_visible_in_tree():
		_before.grab_focus()
	closed.emit()


func _input(e: InputEvent) -> void:
	if visible and e.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()


func _prev() -> void:
	if index == 0:
		return
	index -= 1
	_render()


func _next() -> void:
	if index >= PAGES.size() - 1:
		close()
		return
	index += 1
	_render()


func _render() -> void:
	var page: Dictionary = PAGES[index]
	icon_rect.texture = load(page.icon)
	title_label.text = page.title
	body_label.text = page.body
	dots.text = "%d / %d" % [index + 1, PAGES.size()]
	btn_prev.disabled = index == 0
	btn_next.text = "开始营业" if index == PAGES.size() - 1 else "下一步"
	$Card/Box/Read.scroll_vertical = 0
	_hint()


func _hint() -> void:
	if not visible:
		return
	var page: Dictionary = PAGES[index]
	_key_text.text = page.key
	_key_hint.text = ("" if ScreenFit.touch else "按 E 或点按钮。") + page.hint
