extends Control
## 触屏地址键盘。输入第一位即覆盖预填地址，取消时保留原值。
var _le: LineEdit = null
var _title := ""
var _allow_dot := false
var _max_len := 15
var _buf := ""
## 打开时把文本框里原有的地址"当成已全选"：第一下按数字就整段换掉，
## 跟桌面上点输入框全选再打字是一个意思，免得 127.0.0.1 后面又粘一长串
var _fresh := true
var _disp: Label = null
var _tip: Label = null
var _layer: CanvasLayer = null
var _on_ok := Callable()

var _sheet := preload("res://ui/paper_sheet.gd").new()
var _caption: Label
var _grid := GridContainer.new()
var _before: Control
## 同一时刻只留一个键盘（连点两下输入框别叠两层）
static var _current: Control = null


## 打开键盘：le 是最终要写入的输入框，on_ok 可选（点「确定」后额外回调）
static func open(le: LineEdit, title := "输入数字", allow_dot := false,
		max_len := 15, on_ok := Callable()) -> void:
	if le == null or not is_instance_valid(le):
		return
	if _current != null and is_instance_valid(_current):
		_current.close()
	var pad = load("res://ui/number_pad.gd").new()
	pad._le = le
	pad._title = title
	pad._allow_dot = allow_dot
	pad._max_len = max_len
	pad._on_ok = on_ok
	var layer := CanvasLayer.new()
	layer.name = "NumberPadLayer"
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.layer = 600
	layer.add_child(pad)
	pad._layer = layer
	var tree := le.get_tree()
	var host: Node = tree.current_scene if tree else null
	if host == null:
		host = tree.root
	host.add_child(layer)
	_current = pad



func _ready() -> void:
	_before = get_viewport().gui_get_focus_owner()
	_buf = str(_le.text).strip_edges() if is_instance_valid(_le) else ""
	_sheet.mount(self, Vector2(408, 512), true)
	_caption = _sheet.line(_sheet.body, _title, 18)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_disp = _sheet.line(_sheet.body, "", 20)
	_disp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_disp.add_theme_stylebox_override("normal", UIStyle.card(UIStyle.BG_SOFT, 10, UIStyle.CARD_EDGE, 1, 5))
	_refresh()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	_grid.size_flags_vertical = SIZE_EXPAND_FILL
	_sheet.body.add_child(_grid)
	for ch in ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "←"]:
		var key := _sheet.action(_grid, ch, _del if ch == "←" else _press.bind(ch), false, 18)
		key.size_flags_horizontal = SIZE_EXPAND_FILL
		key.size_flags_vertical = SIZE_EXPAND_FILL
		if ch == "." and not _allow_dot:
			key.text = ""
			key.disabled = true
	var row := _sheet.row(_sheet.body)
	for b in [_sheet.action(row, "取消", _cancel), _sheet.action(row, "清空", _clear), _sheet.action(row, "确定", _ok, true)]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
	_tip = _sheet.line(_sheet.body, "输入第一位就会替换原来的地址", 13, UIStyle.DIM)
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ScreenFit.changed.connect(_arrange)
	_arrange()
	_grid.get_child(0).grab_focus()


func _arrange() -> void:
	var short := _sheet.room.y < 364
	_caption.visible = not short
	_tip.visible = not short
	_grid.columns = 4 if _sheet.room.y < 306 else 3
	_disp.add_theme_font_size_override("font_size", ScreenFit.font(17 if _sheet.room.x < 330 else 20))


func _input(e: InputEvent) -> void:
	if e.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_cancel()


func _press(ch: String) -> void:
	# 第一下按键：把原来的地址整个换掉（"点全了再打"的手感）
	if _fresh:
		_fresh = false
		_buf = ""
	if _buf.length() >= _max_len:
		return
	# 点号：不许开头、不许连着两个（IP 里点很多，别只让输一个）
	if ch == "." and (_buf == "" or _buf.ends_with(".")):
		return
	_buf += ch
	_refresh()


func _del() -> void:
	_fresh = false
	if _buf.length() > 0:
		_buf = _buf.substr(0, _buf.length() - 1)
		_refresh()


func _clear() -> void:
	_fresh = false
	_buf = ""
	_refresh()


func _refresh() -> void:
	if _disp == null:
		return
	_disp.text = _buf if _buf != "" else "还没输"


func _ok() -> void:
	if _le != null and is_instance_valid(_le):
		_le.text = _buf
		_le.caret_column = _le.text.length()
		_le.text_changed.emit(_le.text)
		_le.text_submitted.emit(_le.text)
	var cb := _on_ok
	close()
	if cb.is_valid():
		cb.call()


func _cancel() -> void:
	close()


func close() -> void:
	if is_instance_valid(_before) and _before.is_visible_in_tree():
		_before.grab_focus()
	if _current == self:
		_current = null
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	else:
		queue_free()
