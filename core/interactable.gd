class_name Interactable
extends Area2D
## 所有可交互对象的基类。玩家只认识 Interactable，
## 新增工位不需要改玩家代码。

var focused := false


func _ready() -> void:
	collision_layer = 2   # layer 2 = interactable
	collision_mask = 0
	monitoring = false
	monitorable = true
	modulate = Color.WHITE


## 焦点提示文案，玩家靠近时显示在 HUD 底部。
func prompt(player) -> String:
	return ""


## 当前是否允许交互（决定提示是否高亮）。
func can_interact(player) -> bool:
	return true


## 按下 E。
func on_press(player) -> void:
	pass


func set_focused(v: bool) -> void:
	if focused == v:
		return
	focused = v
	modulate = Color(1.2, 1.2, 1.2) if v else Color.WHITE


## 关掉 / 打开这个工位（买升级才出现的设备用这个，别只 set visible）
func set_enabled(v: bool) -> void:
	visible = v
	monitorable = v
	var shape := get_node_or_null("Shape")
	if shape:
		shape.set_deferred("disabled", not v)
