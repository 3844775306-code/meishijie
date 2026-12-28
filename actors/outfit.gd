extends RefCounted
## 前三张是普通顾客，后三张是小满、周伯和阿晴。配件与人物一起烘焙。
const PEOPLE := [
	preload("res://assets/textures/clay/guest0.png"),
	preload("res://assets/textures/clay/guest1.png"),
	preload("res://assets/textures/clay/guest2.png"),
	preload("res://assets/textures/clay/guest3.png"),
	preload("res://assets/textures/clay/guest4.png"),
	preload("res://assets/textures/clay/guest5.png"),
]


static func portrait(parent: Control, index: int) -> void:
	var holder := Panel.new()
	holder.name = "Regular%d" % index
	holder.custom_minimum_size = Vector2(64, 64)
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.clip_contents = true
	UIStyle.paint(holder, [Color("fae3ac"), Color("d9ebd4"), Color("e2e5f5")][index], UIStyle.CARD_EDGE, 17, 2)
	parent.add_child(holder)
	var image := AtlasTexture.new()
	image.atlas = PEOPLE[index + 3]
	image.region = Rect2(6 * 96 + 3, 16, 68, 68)
	var piece := TextureRect.new()
	piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
	piece.texture = image
	piece.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	piece.size = Vector2(64, 64)
	holder.add_child(piece)
