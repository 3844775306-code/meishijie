extends Node
## 厨房坐标始终是 20 × 15 格。外层按可用区域摆放，触控尺寸以可见像素计算。
signal changed
signal input_changed
signal release_inputs

const BASE := Vector2(1280, 960)
var canvas := BASE
var safe := Rect2(Vector2.ZERO, BASE)
var pixels := BASE
var unit := 1.0
var compact := false
var portrait := false
var touch := false
var touch_device := false
var world := Transform2D.IDENTITY
var _kitchen: Node
var _hud: CanvasLayer
var _poll := 0.0
var _last_metrics := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	touch_device = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	if OS.has_feature("web"):
		_prepare_web_canvas()
		touch_device = touch_device or bool(JavaScriptBridge.eval("navigator.maxTouchPoints > 0"))
	touch = touch_device
	set_process(OS.has_feature("web"))
	get_tree().root.size_changed.connect(refresh)
	Settings.changed.connect(_apply)
	refresh()


## Web 单线程模板每次交换画面前要查询裁剪开关。只对游戏的 WebGL2 上下文
## 用 isEnabled 读取同一布尔值，避免浏览器逐帧同步等待。其他查询仍走浏览器原实现。
func _prepare_web_canvas() -> void:
	JavaScriptBridge.eval("""(function(){
		const canvas = document.querySelector('canvas');
		if (!canvas) return;
		const gl = canvas.getContext('webgl2');
		if (!gl || !Object.isExtensible(gl) || Object.prototype.hasOwnProperty.call(gl, 'getParameter')) return;
		const query = gl.getParameter;
		gl.getParameter = function getParameter(p) {
			if (this === gl && p === gl.SCISSOR_TEST && !gl.isContextLost()) {
				return gl.isEnabled(p);
			}
			return query.call(this, p);
		};
	})()""")


func _process(delta: float) -> void:
	# iOS 地址栏和手势条可只改变安全区，根窗口未必同时发出 resized。
	_poll += delta
	if _poll >= 0.5:
		_poll = 0.0
		_measure_browser(false)


func _measure_browser(force: bool) -> void:
	var value = JavaScriptBridge.eval("""(function(){
		const el = document.querySelector('canvas');
		if (!el) return '';
		const r = el.getBoundingClientRect(), s = getComputedStyle(document.documentElement);
		const p = name => parseFloat(s.getPropertyValue('--mtj-' + name)) || 0;
		return [r.width,r.height,p('left'),p('top'),p('right'),p('bottom')].join(',');
	})()""")
	if typeof(value) != TYPE_STRING or String(value).is_empty():
		return
	if not force and value == _last_metrics:
		return
	_last_metrics = value
	var v := _last_metrics.split_floats(",")
	if v.size() == 6 and v[0] > 1 and v[1] > 1:
		measure(Vector2(v[0], v[1]), Vector4(v[2], v[3], v[4], v[5]))


func refresh() -> void:
	canvas = get_viewport().get_visible_rect().size
	if OS.has_feature("web"):
		_measure_browser(true)
		if not _last_metrics.is_empty():
			return
	var visible_px := Vector2(get_window().size)
	if DisplayServer.get_name().begins_with("headless") or visible_px.x <= 1:
		visible_px = canvas
	var inset := Vector4.ZERO
	if OS.has_feature("mobile"):
		var r := DisplayServer.get_display_safe_area()
		if r.has_area():
			inset = Vector4(r.position.x, r.position.y, maxf(0, visible_px.x - r.end.x), maxf(0, visible_px.y - r.end.y))
	# Android 窗口给的是物理像素，安全边距也要同时换算成逻辑尺寸。
	if OS.has_feature("android"):
		var density := maxf(1.0, DisplayServer.screen_get_dpi() / 160.0)
		visible_px /= density
		inset /= density
	measure(visible_px, inset)


func measure(view: Vector2, insets := Vector4.ZERO) -> void:
	var k := canvas / view.max(Vector2.ONE)
	var start := Vector2(insets.x, insets.y).max(Vector2.ZERO) * k
	var end := Vector2(insets.z, insets.w).max(Vector2.ZERO) * k
	safe = Rect2(start, (canvas - start - end).max(Vector2.ONE))
	pixels = safe.size / k
	unit = maxf(1.0, maxf(k.x, k.y))
	portrait = pixels.y > pixels.x * 1.08
	compact = pixels.y < 605 or pixels.x < 960 or portrait
	_apply()


func _apply() -> void:
	var factor := minf(safe.size.x / BASE.x, safe.size.y / BASE.y)
	var origin := safe.position + (safe.size - BASE * factor) * 0.5
	if portrait:
		# 竖屏把厨房放在可换行的顶栏下方，底部留给双手。
		var head := 268.0 if safe.size.x / unit / hud_zoom() < 900 else 124.0
		origin.y = safe.position.y + minf(head * unit * hud_zoom(), (safe.size.y - BASE.y * factor) * 0.5)
	world = Transform2D(0, Vector2.ONE * factor, 0, origin)
	release_inputs.emit()
	_apply_world()
	changed.emit()


func mount(kitchen: Node, hud: CanvasLayer) -> void:
	_kitchen = kitchen
	_hud = hud
	_apply_world()


func _apply_world() -> void:
	if is_instance_valid(_kitchen):
		get_viewport().canvas_transform = world
		if is_instance_valid(_hud):
			_hud.transform = Transform2D(0, Vector2.ONE * unit, 0, safe.position)
			_hud.get_node("Root").size = local_safe().size


func unmount(kitchen: Node) -> void:
	if kitchen == _kitchen:
		get_viewport().canvas_transform = Transform2D.IDENTITY
		_kitchen = null
		_hud = null


## 营业界面以安全区为原点。只有跟随厨房的菜单、任务卡和边板需要换算。
func local_safe() -> Rect2:
	return Rect2(Vector2.ZERO, safe.size / unit)


func world_bounds() -> Rect2:
	return world.affine_inverse() * Rect2(Vector2.ZERO, canvas)


func kitchen_rect() -> Rect2:
	return Rect2((world.origin - safe.position) / unit, BASE * world.x.length() / unit)


# 横屏与厨房共用 1280×960 设计比例，手动放大时给顶栏留出最小宽度。
# 竖屏可用高度充足，顶栏分行显示，不随缩小的厨房一起缩到不可读。
func hud_zoom() -> float:
	var space := safe.size / unit
	var preference: float = Settings.HUD_SCALES[Settings.hud_step]
	if portrait or space.x < 480:
		return minf(preference, space.x / 350.0)
	var fit := minf(space.x / BASE.x, space.y / BASE.y)
	return minf(fit * preference, space.x / 1120.0)


func font(base: int) -> int:
	return roundi(base * (1.0 + 0.12 * Settings.text_step))


## 通用弹层使用安全区的中心。较长页面自带固定页脚和滚动区。
func center(control: Control, extent: Vector2, zoom := 1.0, border := 8.0) -> void:
	var space := (safe.size - Vector2.ONE * border * unit * 2.0).max(Vector2.ONE)
	var f := minf(zoom, minf(space.x / maxf(1, extent.x), space.y / maxf(1, extent.y)))
	control.pivot_offset = Vector2.ZERO
	control.scale = Vector2.ONE * f
	control.size = extent
	control.position = safe.get_center() - extent * f * 0.5


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		release_inputs.emit()


func _input(event: InputEvent) -> void:
	# 触屏产生的模拟鼠标事件带有 -1，不应一边按摇杆一边跳回键鼠提示。
	var before := touch
	if event is InputEventScreenTouch and event.device != InputEvent.DEVICE_ID_EMULATION:
		touch = true
	elif event is InputEventKey or (event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION):
		touch = false
	if before != touch:
		input_changed.emit()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB and not event.ctrl_pressed and not event.alt_pressed:
		if cycle_focus(-1 if event.shift_pressed else 1):
			get_viewport().set_input_as_handled()


## 只让最上层可见弹窗接收 Tab。列表重排后再读取当下的可用控件，跳过停售、缺货等禁用按钮。
func cycle_focus(direction: int) -> bool:
	var current: Control
	var layer := -1000
	for root in get_tree().get_nodes_in_group(&"focus_scope"):
		if not root.is_visible_in_tree() or root.is_queued_for_deletion():
			continue
		var canvas_layer: CanvasLayer = root.get_canvas_layer_node()
		var height := canvas_layer.layer if canvas_layer else 0
		if height >= layer:
			current = root
			layer = height
	if current == null:
		return false
	var stops: Array[Control] = []
	for c in current.find_children("*", "Control", true, false):
		if c.focus_mode != Control.FOCUS_ALL or not c.is_visible_in_tree() or c.is_queued_for_deletion():
			continue
		if c is BaseButton and c.disabled or c is ScrollBar or c is ScrollContainer:
			continue
		if c is BaseButton or c is LineEdit or c is Slider:
			stops.append(c)
	if stops.is_empty():
		return true
	var index := stops.find(get_viewport().gui_get_focus_owner())
	if index < 0:
		index = -1 if direction > 0 else 0
	stops[posmod(index + direction, stops.size())].grab_focus()
	return true
