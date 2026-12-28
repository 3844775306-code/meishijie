extends Interactable
## 摔坏的废料：投掷落空后留在原地。台面上的废料挡不了路（台子本来就挡），
## 走道上的废料带一个 StaticBody，**那一格就走不过去了**，必须捡起来扔进垃圾桶。

const ICON_PX := 42.0
const GRID := preload("res://scenes/islands.gd")

var item: ItemDef
var on_floor := true

var _sprite: Sprite2D
var _body: StaticBody2D


func setup(what: ItemDef, floor: bool) -> void:
	item = what
	on_floor = floor


func _ready() -> void:
	add_to_group(&"kitchen_debris")
	super._ready()

	# 影子：压在地砖上，看起来才有重量
	var sh := Sprite2D.new()
	sh.name = "Shadow"
	sh.texture = _shadow_tex()
	sh.modulate = Color(0, 0, 0, 0.5)
	sh.position = Vector2(0, 14)
	sh.scale = Vector2(0.44, 0.16)
	add_child(sh)

	_sprite = Sprite2D.new()
	_sprite.name = "Icon"
	if item and item.icon:
		_sprite.texture = item.icon
		var side := maxf(float(item.icon.get_width()), float(item.icon.get_height()))
		_sprite.scale = Vector2.ONE * clampf(ICON_PX / maxf(side, 1.0), 0.001, 1.0)
	# 报废的东西是灰的，一眼就能和正常道具分开
	_sprite.modulate = Color(0.78, 0.72, 0.66, 1.0)
	_sprite.rotation = randf_range(-0.25, 0.25)
	add_child(_sprite)

	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 30.0
	shape.shape = circle
	add_child(shape)

	if on_floor:
		_body = StaticBody2D.new()
		_body.name = "Blocker"
		_body.collision_layer = 1
		_body.collision_mask = 0
		var cs := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(58, 52)
		cs.shape = rect
		_body.add_child(cs)
		add_child(_body)


func prompt(_player) -> String:
	if item == null:
		return ""
	return "[E] 捡起摔坏的「%s」拿去丢" % item.display_name


func can_interact(_player) -> bool:
	return GameState.hand == null


func action_kind() -> StringName:
	return &"take"


func on_press(_player) -> void:
	if item == null or GameState.hand != null:
		return
	# 手上拿的是"废料"而不是摔坏的那件东西：摔过的东西不能再上桌卖钱
	var junk := StationLibrary.find_item(&"waste")
	GameState.pick(junk if junk else item)
	Sfx.play(&"pickup", -8.0, 0.9)
	EventBus.toast.emit("捡起了废料——扔进垃圾桶才算清干净")
	queue_free()


## 这格现在能不能走（自检用）
func blocks_cell() -> bool:
	return on_floor and _body != null


func _shadow_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0.0)
	])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	return t
