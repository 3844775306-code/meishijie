extends Control
## 新手任务：把"现在该干什么"直接插在实机上，边玩边教。
## 不再用一叠说明页堵在开头——只读 GameState / 工位状态，不暂停、不改玩法。

## 第 50 轮改：以前钉在右上 (916,62)。顾客的取餐口在右边（②③号），
## ③ 号口那位的气泡伸到 x≈1140，任务卡一展开（+4 行 → 底边 286）
## 就把气泡整个盖住——玩家看不见客人要什么。挪到左边这一列后，
## 气泡最左也到 x≈436，两边从此不在同一片区域，展开多长都压不着。
const CARD_X := 22.0
const CARD_GAP := 8.0
const CARD_WIDTH := 348.0
const COLLAPSED_H := 160.0
const STEP_H := 23.0
## 展开最多列 4 行，剩下的收成「…还有 N 步」：卡长到 286 也不会伸进厨房操作区
const MAX_ROWS := 4

var _steps: Array = []
var _index := 0
var _done := false
var _expanded := false
var _at_start := 0
var _tick := 0.0
var _hinted: Station = null
var _main: Node = null

var _card: Panel
var _box: VBoxContainer
var _head: Label
var _title: Label
var _tip: Label
var _list: VBoxContainer
var _arrow: Label
const STEPS := ["去土豆箱取料", "在切板放入土豆", "拿薯条坯", "放进炸锅", "起锅取薯条", "送到中间出餐口"]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main = _find_main()
	_build_ui()
	_build_steps()
	ScreenFit.changed.connect(_place_card)
	visible = false


## HUD 在主场景 _ready 之后叫它：第一次进游戏才出现
func start() -> void:
	if _done:
		return
	_at_start = GameState.orders_done
	visible = true
	_place_card()
	if _index >= _steps.size():
		_finish()
		return
	_refresh()


func is_active() -> bool:
	return visible and not _done


# ---------------------------------------------------------------- 建界面

func _build_ui() -> void:
	_card = Panel.new()
	_card.position = Vector2(CARD_X, 196.0)
	_card.size = Vector2(CARD_WIDTH, COLLAPSED_H)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := UIStyle.card(UIStyle.CARD, 16, UIStyle.CARD_EDGE, 1, 14)
	sb.shadow_color = UIStyle.SHADOW
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 5)
	_card.add_theme_stylebox_override("panel", sb)
	_card.gui_input.connect(_on_card_input)
	add_child(_card)

	_box = VBoxContainer.new()
	_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box.offset_left = 16
	_box.offset_top = 12
	_box.offset_right = -16
	_box.offset_bottom = -12
	_box.add_theme_constant_override("separation", 6)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_box)

	_head = Label.new()
	_head.add_theme_font_size_override("font_size", 14)
	_head.add_theme_color_override("font_color", UIStyle.PRICE)
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_head)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	_title.add_theme_color_override("font_color", UIStyle.INK)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_title)

	_tip = Label.new()
	_tip.add_theme_font_size_override("font_size", 13)
	_tip.add_theme_color_override("font_color", UIStyle.DIM)
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_tip)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_list)

	_arrow = Label.new()
	_arrow.text = "▾"
	_arrow.add_theme_font_size_override("font_size", 14)
	_arrow.add_theme_color_override("font_color", UIStyle.DIM)
	_arrow.position = Vector2(CARD_WIDTH - 30, 8)
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_arrow)


## 从自己往上找主场景（HUD 挂在哪一层都不影响）
func _find_main() -> Node:
	var n: Node = self
	while n:
		if n.has_node("Stations"):
			return n
		n = n.get_parent()
	return null


## 任务卡留出顶部资产栏的高度。
func _place_card() -> void:
	if _card == null:
		return
	if _done:
		return
	if ScreenFit.compact:
		_card.visible = _expanded
		var area := ScreenFit.local_safe()
		var scale_factor := minf(1.0, minf(area.size.x / (_card.size.x + 12), area.size.y / (_card.size.y + 16)))
		_card.scale = Vector2.ONE * scale_factor
		_card.position = area.get_center() - _card.size * scale_factor * 0.5
		return
	_card.visible = true
	var kitchen := ScreenFit.kitchen_rect()
	var ratio := kitchen.size.y / ScreenFit.BASE.y
	_card.scale = Vector2.ONE * ratio
	_card.position = kitchen.position + Vector2(CARD_X, 60 + CARD_GAP) * ratio


func _station(node_name: String) -> Station:
	if _main == null:
		return null
	return _main.get_node_or_null("Stations/" + node_name) as Station


# ---------------------------------------------------------------- 任务链

func _build_steps() -> void:
	_steps = [
		{
			"text": "走到「土豆箱」前，拿一袋土豆",
			"tip": "靠近土豆箱，等操作键变成「取土豆」再拿一份。",
			"target": "PotatoBox",
			"check": func() -> bool: return _hand_is(&"potato"),
		},
		{
			"text": "把土豆放到「切板」上",
			"tip": "切板在中间那张岛台上。放进去就自己切，不用一直按住。",
			"target": "CuttingBoard",
			"check": func() -> bool: return not _hand_is(&"potato") and _loaded("CuttingBoard"),
		},
		{
			"text": "拿走切好的「薯条坯」",
			"tip": "切完后空手取走，手上还有东西就先放下。",
			"target": "CuttingBoard",
			"check": func() -> bool: return _hand_is(&"strip"),
		},
		{
			"text": "放进「炸锅」",
			"tip": "薯条炸 3 秒。油面翻起来就是在炸，别急着捞。",
			"target": "Fryer",
			"check": func() -> bool: return not _hand_is(&"strip") and _loaded("Fryer"),
		},
		{
			"text": "拿走炸好的「炸薯条」",
			"tip": "看见可取提示就起锅，别等到焦糊。",
			"target": "Fryer",
			"check": func() -> bool: return _hand_is(&"fries"),
		},
		{
			"text": "到「出餐口」把成品交给客人",
			"tip": "薯条这种拿着就走，直接交。客人头顶那条是耐心，走空就走人。",
			"target": "DeliveryZone",
			"check": func() -> bool: return GameState.orders_done > _at_start,
		},
	]


func _shown_pos() -> int:
	return _index + 1


func _shown_total() -> int:
	return _steps.size()


func _hand_is(id: StringName) -> bool:
	return GameState.hand != null and GameState.hand.id == id


## 看台子前还要先确认手中原料已放下，避免员工预先开工让任务跳步。
func _loaded(node_name: String) -> bool:
	var s := _station(node_name)
	if s == null:
		return false
	return s.state != 0 or not s.collected.is_empty()


# ---------------------------------------------------------------- 推进

func _process(delta: float) -> void:
	if not visible or _done:
		return
	_place_card()
	if GameState.orders_done > _at_start:
		_finish()
		return
	_tick += delta
	if _tick < 0.12:
		return
	_tick = 0.0
	var step: Dictionary = _steps[_index]
	var c: Callable = step.check
	if c.call():
		_advance()


func _advance() -> void:
	var done_text: String = _steps[_index].text
	Sfx.play(&"done", -10.0, 1.12)
	EventBus.toast.emit("✓ " + done_text)
	_index += 1
	if _index >= _steps.size():
		_finish()
		return
	_refresh()


func _finish() -> void:
	_done = true
	_clear_hint()
	_title.text = "这一套你已经会了"
	_tip.text = "第一单成交！打烊后可以进货、添置设备。"
	_head.text = "新手任务 · 全部完成"
	_count_box(false)
	# 到账音由订单结算统一播放。
	EventBus.toast.emit("新手任务全清！接下来靠手快和路线熟")
	GameState.seen_tutorial = true
	SaveManager.save_game()
	if _card:
		var tw := create_tween()
		tw.tween_property(_card, "modulate:a", 0.0, 0.6).set_delay(4.0)
		tw.tween_callback(_hide_card)


func _hide_card() -> void:
	if _card:
		_card.visible = false


func _refresh() -> void:
	if _done or _index >= _steps.size():
		return
	var step: Dictionary = _steps[_index]
	_head.text = "新手任务　%d / %d" % [_shown_pos(), _shown_total()]
	_title.text = step.text
	_tip.text = step.tip
	_arrow.text = "▴" if _expanded else "▾"
	_set_hint(String(step.target))
	_count_box(_expanded)


## 展开时把整条任务链列出来，已完成的打勾（今天没上场的步骤不列）
func _count_box(expanded: bool) -> void:
	for c in _list.get_children():
		c.queue_free()
	_list.visible = expanded
	var rows := 0
	if expanded:
		var shown := 0
		var hidden := 0
		for i in _steps.size():
			if shown >= MAX_ROWS:
				hidden += 1
				continue
			shown += 1
			rows += 1
			var l := Label.new()
			var mark := "✓ " if i < _index else ("▶ " if i == _index else "· ")
			l.text = mark + String(_steps[i].text)
			l.add_theme_font_size_override("font_size", 13)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.add_theme_color_override("font_color",
				UIStyle.DIM if i > _index else (UIStyle.PRICE if i == _index else UIStyle.INK))
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_list.add_child(l)
		if hidden > 0:
			var more := Label.new()
			more.text = "…还有 %d 步" % hidden
			more.add_theme_font_size_override("font_size", 12)
			more.add_theme_color_override("font_color", UIStyle.DIM)
			more.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_list.add_child(more)
	_card.size = Vector2(CARD_WIDTH, COLLAPSED_H + _tip_extra() + (STEP_H * rows + 24.0 if expanded else 0.0))
	_place_card()


## 这一步的说明文字实际要占几行：卡片高度以前钉死 122，句子长一点，
## 最后一行就被卡片边沿切掉半截（"台子和配方都是花钱买的…"那类长句子）。
func _tip_extra() -> float:
	if _tip == null or _tip.text == "":
		return 0.0
	var f: Font = _tip.get_theme_font("font")
	if f == null:
		return 0.0
	var fs := int(_tip.get_theme_font_size("font_size"))
	var h := f.get_multiline_string_size(_tip.text, HORIZONTAL_ALIGNMENT_LEFT, CARD_WIDTH - 32.0, fs).y
	return maxf(0.0, h - 40.0)


func _set_hint(node_name: String) -> void:
	var s := _station(node_name)
	if s == _hinted:
		return
	_clear_hint()
	_hinted = s
	if _hinted:
		_hinted.set_hint(true)


func _clear_hint() -> void:
	if _hinted and is_instance_valid(_hinted):
		_hinted.set_hint(false)
	_hinted = null


func short_step() -> String:
	return "%d/%d   %s   %s" % [mini(_index + 1, STEPS.size()), STEPS.size(), STEPS[mini(_index, STEPS.size() - 1)], "收起" if _expanded else "详情"]


func toggle_steps() -> void:
	if _done:
		_hide_card()
		return
	_expanded = not _expanded
	Sfx.play(&"ui", -14.0, 1.05)
	_count_box(_expanded)
	_arrow.text = "▴" if _expanded else "▾"


func _on_card_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		toggle_steps()
		_card.accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if visible and _expanded and event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		toggle_steps()
