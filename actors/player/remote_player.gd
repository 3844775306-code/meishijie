extends Node2D
## 联机里"别人家的厨师"。穿戴、走动、名字和手持物按玩家分别显示。
## 在房主那边它还会被塞进 watchers 组 —— 也就是说**对方的厨师站在灶边，锅就不算没人看**。

var peer_id := 0
var hand: ItemDef = null
var target_pos := Vector2.ZERO

var tag: Label
var visual := preload("res://actors/clay_actor.gd").new()
var appearance_received := false


func setup(id: int, who: String) -> void:
	peer_id = id
	target_pos = position
	add_child(visual)
	tag = Label.new()
	tag.text = who
	tag.size = Vector2(140, 22)
	tag.position = Vector2(-70, -122)
	tag.z_index = 58
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", 13)
	tag.add_theme_color_override("font_color", Color(0.98, 0.97, 0.94))
	tag.add_theme_color_override("font_outline_color", Color(0.26, 0.18, 0.12))
	tag.add_theme_constant_override("outline_size", 5)
	add_child(tag)


## 房主/客户端拿到远端位置时调它；这里不做插值以外的逻辑
func set_remote_pos(p: Vector2) -> void:
	target_pos = p


func set_hand(item: ItemDef) -> void:
	hand = item


func _process(delta: float) -> void:
	var d := target_pos - position
	if d.length() > 900.0:
		position = target_pos            # 瞬移（刚进房）别演一路小跑
	elif d.length() > 0.7:
		position = position.lerp(target_pos, clampf(delta * 12.0, 0.0, 1.0))
