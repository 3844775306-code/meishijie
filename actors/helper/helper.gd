extends Node2D
## 取货、移动、交接分别校验。多人共用一份库存，途中改主意也不会多生出一份。
@export var speed := 250.0
@export var rest_time := 0.9
const ARRIVE := 5.0
enum State { REST, TO_CRATE, TO_STATION, RETURN }

var visual := preload("res://actors/clay_actor.gd").new()
@onready var tag: Label = $Tag

var role := 0
var jobs := preload("res://actors/helper/kitchen_jobs.gd").new()
var crew := GameState.crew
var state: State = State.REST
var _wait := 0.0
var _carry: ItemDef = null
var _crate: Station
var _target: Station
var _main: Node
var task: Dictionary = {}
var _path: Array[Vector2] = []
var _goal := Vector2.ZERO
var _walk_travel := 0.0
var _recheck := 0.0


func _ready() -> void:
	_main = get_parent()
	tag.text = crew.NAMES[role]
	tag.z_index = 58
	tag.position.y = -116
	visual.role = role
	add_child(visual)
	set_active(false)


func set_active(on: bool) -> void:
	visible = on
	tag.visible = on
	set_process(on)
	if on and not is_in_group(&"watchers"):
		add_to_group(&"watchers")
	elif not on:
		if is_in_group(&"watchers"):
			remove_from_group(&"watchers")
		_reset_job()


func pack() -> Dictionary:
	return {"x": position.x, "y": position.y, "state": state, "job": task.duplicate(),
		"serving": _carry.serving if _carry else {}, "wait": _wait, "item": String(_carry.id) if _carry else ""}


func restore(data: Dictionary) -> void:
	position = Vector2(float(data.x), float(data.y))
	_wait = float(data.get("wait", 0))
	task = data.get("job", {}).duplicate()
	state = clampi(int(data.get("state", 0)), 0, 3) as State
	_hold(StationLibrary.portion(StringName(data.get("item", "")), data.get("serving", {})))
	if not task.is_empty():
		_set_nodes()
	_path.clear()


func _hold(it: ItemDef) -> void:
	_carry = it


func _reset_job() -> void:
	if _carry:
		if _carry.id == &"burnt":
			# 烧糊时已记损耗。下班或垃圾桶被搬走，不把焦块送回锅里。
			_hold(null)
		elif _carry.is_ingredient():
			GameState.add_stock(_carry.id)
		elif StationLibrary.is_snack(_carry.id):
			_main.snacks.put_back(_carry)
		elif _carry.id == &"dirty_plate" and _crate:
			_crate.dirty += 1
			_crate._refresh()
		else:
			var returned := false
			for st in _stations():
				if st.mode == Station.Mode.TRAY and st.receive_item(_carry):
					returned = true
					break
			if not returned and _crate and _crate.mode == Station.Mode.PROCESS and _crate.state == 0 and _crate.collected.is_empty():
				_crate.slot = _carry
				_crate.state = 2
				_crate._refresh()
				returned = true
			if not returned:
				if _carry.on_plate:
					GameState.add_plate()
				GameState.ledger.add_count("discarded", _carry.display_name)
	_hold(null)
	_target = null
	_crate = null
	task.clear()
	_path.clear()
	state = State.REST
	_wait = rest_time / crew.speed(role)


func _set_nodes() -> void:
	_crate = _main.get_node_or_null("Stations/" + String(task.source))
	_target = _main.get_node_or_null("Stations/" + String(task.target))


func _plan() -> bool:
	_recheck = 0.35
	task = jobs.choose(self)
	if task.is_empty():
		_wait = 0.50
		return false
	_set_nodes()
	state = State.TO_CRATE
	return true


func _process(delta: float) -> void:
	if not _main.running or Net.is_client():
		return
	if role == 2 and _main.snacks.chef_busy() and state == State.REST:
		return
	match state:
		State.REST:
			_wait -= delta
			if _wait <= 0.0:
				_plan()
		State.TO_CRATE:
			_recheck -= delta
			if _recheck <= 0 and not task.get("priority", false):
				_recheck = 0.35
				var urgent := jobs.redirect(self)
				if urgent:
					task = urgent
					_path.clear()
					_set_nodes()
			if not is_instance_valid(_crate) or not _crate.visible or _crate.get_parent().name != &"Stations":
				_reset_job()
			elif _walk_to(_crate, delta):
				_take()
		State.TO_STATION:
			if not is_instance_valid(_target) or not _target.visible or _target.get_parent().name != &"Stations":
				_reset_job()
			elif _walk_to(_target, delta):
				_deliver()


func _take() -> void:
	var id := StringName(task.id)
	var item := StationLibrary.find_item(id)
	var has_item := false
	if task.action == "watch":
		_reset_job()
		return
	if task.get("priority", false) and _crate.state == 1 and _crate.active and _crate.active.output_item == item and not _crate.offline():
		return
	if task.action == "dispose" and (not item or item.id != &"burnt" or _crate.extra.result(_crate) != item):
		_reset_job()
		return
	if task.action in ["repair", "buy"]:
		var free := GameState.money - crew.reserve_cash()
		if task.action == "repair" and _crate.offline() and free >= 12:
			GameState.life.repair(true)
			crew.job(role)
		elif task.action == "buy" and free >= GameState.shop_price(GameState.crate_price_today(id)) and GameState.buy_crate(id):
			crew.job(role)
			EventBus.toast.emit("店长补了一箱" + item.display_name)
		_reset_job()
		return
	if task.action == "serve" and StationLibrary.is_snack(id):
		if _crate.mode == Station.Mode.TRAY and _crate.tray_item and _crate.tray_item.id == id:
			item = _crate.take_tray()
		else:
			item = _main.snacks.take(String(id))
		has_item = item != null
	elif task.action == "wash":
		if _crate.dirty > 0:
			_crate.dirty -= 1
			has_item = true
	elif task.action == "feed" and not _target_can_take(item):
		_reset_job()
		return
	elif _crate.mode == Station.Mode.SOURCE or id == &"cone":
		has_item = GameState.take_stock(id)
	elif _crate.mode == Station.Mode.TRAY and _crate.tray_item == item:
		has_item = _crate.take_tray() == item
	elif _crate.mode == Station.Mode.PROCESS and _crate.extra.result(_crate) == item:
		has_item = _crate.extra.take(_crate) == item
	if not has_item:
		_reset_job()
		return
	_hold(item)
	_crate._refresh()
	Sfx.play(&"pickup", -18.0, 1.06)
	state = State.TO_STATION


func _target_can_take(item: ItemDef) -> bool:
	if _target == null or _target.offline():
		return false
	return _target._accept(item) if _target.state == 0 else _target.extra.can_add(_target, item) != null


func _deliver() -> void:
	var ok := false
	if _carry:
		match task.action:
			"dispose": ok = _target.mode == Station.Mode.TRASH and _carry.id == &"burnt"
			"feed": ok = _target.feed(_carry)
			"store": ok = _target.receive_item(_carry)
			"serve": ok = _serve()
			"wash": ok = _target.staff_wash()
	if ok:
		crew.job(role)
		_hold(null)
	_reset_job()


func _serve() -> bool:
	var dish := StationLibrary.plated_of(_carry) if _carry.needs_plate else _carry
	if not dish or not _target.visible or (_carry.needs_plate and GameState.plates_clean < 1):
		return false
	if not GameState.owns_recipe(dish.id) or (dish.on_plate and _target.dirty >= _target.DIRTY_MAX):
		return false
	var zone: int = _main._zone_of_station(_target)
	for guest in _main.orders.customers:
		if guest.zone == zone and guest.wants(dish) and not guest.ticket.get("manual",false):
			if _carry.needs_plate:
				GameState.take_plate()
			var actor: int = _main.coop.actor
			_main.coop.actor = 0
			var served := _target.receive_item(dish)
			_main.coop.actor = actor
			if not served and _carry.needs_plate:
				GameState.add_plate()
			return served
	return false


func _stations() -> Array:
	return _main.get_node("Stations").get_children().filter(func(s): return s is Station and s.visible)


## 用当前厨房的柜台格找最短路线。台子被搬走后重新寻路。
func _route(point: Vector2) -> void:
	_goal = point
	_path.clear()
	var start := Vector2i((global_position / 64.0).floor())
	var end := Vector2i((point / 64.0).floor())
	var queue: Array[Vector2i] = [start]
	var prev := {start: start}
	var split = _main.get_node_or_null("Split")
	var wall: bool = split and split.is_active()
	var blocked := {}
	for debris in get_tree().get_nodes_in_group(&"kitchen_debris"):
		if debris.blocks_cell():
			blocked[Vector2i((debris.global_position / 64.0).floor())] = true
	var found := start
	var dist := INF
	var i := 0
	while i < queue.size():
		var tile := queue[i]
		i += 1
		var gap := tile.distance_to(end)
		if gap < dist:
			found = tile
			dist = gap
			if gap <= 1:
				break
		for offset in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var next: Vector2i = tile + offset
			if blocked.has(next) or prev.has(next) or not KitchenPlan.walkable(next, GameState.kitchen_plan, wall, wall and not split.is_sealed()):
				continue
			prev[next] = tile
			queue.append(next)
	if dist > 1.5:
		_reset_job()
		return
	while found != start:
		_path.push_front(Vector2(found) * 64.0 + Vector2(32, 32))
		found = prev[found]


func _walk_to(st: Station, delta: float) -> bool:
	if _path.is_empty() or st.global_position != _goal:
		_route(st.global_position)
	if _path.is_empty():
		return state != State.REST
	var goal := _path[0]
	var before := global_position
	global_position = global_position.move_toward(goal, speed * crew.speed(role) * delta)
	_footsteps(before.distance_to(global_position))
	if global_position.distance_to(goal) < ARRIVE:
		_path.pop_front()
	if _path.is_empty():
		visual.reach(st.global_position - global_position)
		return true
	return false


# ---------------------------------------------------------------- 表现

func _footsteps(dist: float) -> void:
	# 脚步：按走过的距离触发，别按时间
	_walk_travel += dist
	if _walk_travel > 110.0:
		_walk_travel = 0.0
		Sfx.play(&"step", -22.0, randf_range(0.95, 1.2))
