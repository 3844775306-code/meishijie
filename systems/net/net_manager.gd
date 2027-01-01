extends Node
## 局域网由房主统一结算。客机请求交互，手持物、交付和奖励都以房主回复为准。
const DEFAULT_PORT := 7777
const MAX_CLIENTS := 3
const SNAP_HZ := 10.0      ## 房主 → 客户端：整包快照
const POSE_HZ := 20.0      ## 客户端 → 房主：自己的位置

signal room_opened(port: int)
signal room_joined
signal room_failed(reason: String)
signal peer_joined(id: int)
signal peer_left(id: int)
signal snapshot(data: Dictionary)
signal command_requested(peer_id: int, op: String, data: Array)
signal hand_back(item_id: String, serving: Dictionary)
signal state_synced
signal interact_requested(station_name: String, hand_id: String, peer_id: int)
signal throw_requested(peer_id: int, from: Vector2, dir: Vector2, steps: int, hand_id: String)

enum Mode { OFF, HOST, CLIENT }

var mode := Mode.OFF
var port := DEFAULT_PORT
var join_ip := "127.0.0.1"
## 客人这边有没有收到房主的存档（进场景前要先拿到，不然厨房是空的）
var got_state := false
## 每次新厨房加一，打烊商店里日期已经翻到明天，不能拿日期当场景编号。
var round_serial := 0
## 最近一次开房/进房为什么没成——界面上照原话说，别让按钮点了像没反应
var last_error := ""

var _snap_t := 0.0
var _pose_t := 0.0
var _pending := {}
var kitchen: Node
var kitchen_scene: PackedScene
const KITCHEN_PATH := "res://scenes/main.tscn"
const LOAD_SLICE_USEC := 6000
var _loading_kitchen := false
signal kitchen_progress(fraction: float)


## 进入厨房前分批读入场景依赖，跨帧保留引用，等场景接手后再释放。
## 网页和桌面走同一路径，开房与单机复用进度，不在退场时等后台线程。
func prepare_kitchen() -> bool:
	if kitchen_scene:
		return true
	if _loading_kitchen:
		while _loading_kitchen:
			await get_tree().process_frame
		return kitchen_scene != null
	_loading_kitchen = true
	var dependencies := ResourceLoader.get_dependencies(KITCHEN_PATH)
	var warm: Array[Resource] = []
	var started := Time.get_ticks_usec()
	for i in dependencies.size():
		var entry := dependencies[i]
		var path := entry.get_slice("::", 2) if entry.contains("::") else entry
		if not path.is_empty() and not ResourceLoader.has_cached(path):
			warm.append(ResourceLoader.load(path))
		if Time.get_ticks_usec() - started >= LOAD_SLICE_USEC:
			kitchen_progress.emit(float(i + 1) / (dependencies.size() + 1))
			await get_tree().process_frame
			started = Time.get_ticks_usec()
	kitchen_scene = ResourceLoader.load(KITCHEN_PATH, "PackedScene") as PackedScene
	_loading_kitchen = false
	if kitchen_scene:
		kitchen_progress.emit(1.0)
	return kitchen_scene != null


func preparing_kitchen() -> bool:
	return _loading_kitchen


func _exit_tree() -> void:
	kitchen_scene = null


func is_online() -> bool:
	return mode != Mode.OFF


func is_host() -> bool:
	return mode == Mode.HOST


func is_client() -> bool:
	return mode == Mode.CLIENT


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


# ---------------------------------------------------------------- 开房 / 进房

func host_room(p := DEFAULT_PORT) -> bool:
	leave_room()
	last_error = ""
	if OS.has_feature("web"):
		last_error = "网页版跑不了局域网联机（浏览器不给 UDP），要双人请用桌面版开房间"
		room_failed.emit(last_error)
		return false
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(p, MAX_CLIENTS)
	if err != OK:
		last_error = "端口 %d 用不了，换一个再试" % p
		room_failed.emit(last_error)
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	port = p
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	set_process(true)
	room_opened.emit(p)
	return true


func join_room(ip := "127.0.0.1", p := DEFAULT_PORT) -> bool:
	leave_room()
	last_error = ""
	if OS.has_feature("web"):
		last_error = "网页版跑不了局域网联机（浏览器不给 UDP），要双人请用桌面版开房间"
		room_failed.emit(last_error)
		return false
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, p)
	if err != OK:
		last_error = "连不上 %s:%d" % [ip, p]
		room_failed.emit(last_error)
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	port = p
	join_ip = ip
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_conn_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	set_process(true)
	return true


func leave_room() -> void:
	if relay:
		relay = false
		RunMode.arena.leave()
	set_process(false)
	for pair in [[multiplayer.peer_connected, _on_peer_connected], [multiplayer.peer_disconnected, _on_peer_disconnected],
			[multiplayer.connected_to_server, _on_connected], [multiplayer.connection_failed, _on_conn_failed],
			[multiplayer.server_disconnected, _on_server_gone]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])
	kitchen = null
	_snap_t = 0.0
	_pose_t = 0.0
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	mode = Mode.OFF
	got_state = false
	round_serial = 0
	_pending.clear()


func _on_peer_connected(id: int) -> void:
	peer_joined.emit(id)
	# 新来的先给它一份满的：房主这个档的全套状态（钱、天数、菜单、升级、台子摆放）+ 口令
	_route(id, "hello", [port])
	sync_state(id)


func sync_state(id: int) -> void:
	_route(id, "state", [JSON.stringify(GameState.to_dict()), round_serial])


func _on_peer_disconnected(id: int) -> void:
	_pending.erase(id)
	peer_left.emit(id)


func _on_connected() -> void:
	room_joined.emit()


func _on_conn_failed() -> void:
	leave_room()
	last_error = "连不上房主（IP / 端口 / 防火墙）"
	room_failed.emit(last_error)


func _on_server_gone() -> void:
	leave_room()
	last_error = "房主断线了"
	room_failed.emit(last_error)


func _process(delta: float) -> void:
	_snap_t = maxf(_snap_t - delta, 0.0)
	_pose_t = maxf(_pose_t - delta, 0.0)
	if not is_client() or not got_state:
		return
	# 客户端：位置 + 手持物一直喊给房主（无脑覆盖，丢包也没事）
	if _pose_t <= 0.0:
		_pose_t = 1.0 / POSE_HZ
		var pl := _local_player()
		if pl:
			var hand := ""
			if GameState.hand:
				hand = String(GameState.hand.id)
			_route(1, "pose", [pl.global_position.x, pl.global_position.y, hand])


func _local_player() -> Node2D:
	var sc := kitchen if is_instance_valid(kitchen) else get_tree().current_scene
	return sc.get_node_or_null("Player") if sc else null


# ---------------------------------------------------------------- 对外动作

func inputs_locked() -> bool:
	if get_tree().has_group(&"kitchen_book"):
		return true
	return is_client() and (not is_instance_valid(kitchen) or kitchen.coop.paused)


## 客户端按 E：不发本地，交给房主
func request_interact(station_name: String, hand_id: String) -> void:
	if not is_client() or inputs_locked():
		return
	_route(1, "interact", [station_name, hand_id])


## 客户端松手投掷：落点 / 废料 / 接住都在房主端算，这边只上报
func request_throw(from: Vector2, dir: Vector2, steps: int, hand_id: String) -> void:
	if not is_client() or inputs_locked():
		return
	_route(1, "throw", [from.x, from.y, dir.x, dir.y, steps, hand_id])


## 房主把这一帧的整包状态发下去
func due() -> bool:
	return is_host() and _snap_t <= 0.0 and not _peers().is_empty()


func request_command(op: String, data: Array) -> void:
	if is_client() and got_state:
		_route(1, "command", [op, data])
	elif is_host():
		command_requested.emit(1, op, data)


@rpc("any_peer", "reliable")
func rpc_command(op: String, data: Array) -> void:
	if is_host():
		command_requested.emit((2 if relay else multiplayer.get_remote_sender_id()), op, data)


func broadcast_snapshot(data: Dictionary) -> void:
	if not is_host():
		return
	if _snap_t > 0.0:
		return
	_snap_t = 1.0 / SNAP_HZ
	# 多菜、摊位和工位的完整状态大于单个 UDP 包，压缩后走独立的可靠通道。
	var raw := var_to_bytes(data)
	var payload := raw.compress(FileAccess.COMPRESSION_ZSTD)
	for id in _peers():
		_route(id, "snapshot", [payload, raw.size()])


func hand_to(peer_id: int, item_id: String, serving: Dictionary = {}) -> void:
	if is_host() and _peers().has(peer_id):
		_route(peer_id, "hand", [item_id, serving])


# ---------------------------------------------------------------- RPC

@rpc("any_peer", "reliable")
func rpc_hello(_p: int) -> void:
	pass


## 房主把整个档的状态塞给新来的客人：客人这边一进厨房就是同一摊的同一个位置
@rpc("authority", "reliable")
func rpc_state(raw: String, serial: int) -> void:
	if not is_client():
		return
	var data = JSON.parse_string(raw)
	if typeof(data) != TYPE_DICTIONARY:
		return
	var refresh := got_state and is_instance_valid(kitchen) and serial != round_serial
	round_serial = serial
	GameState.from_dict(data)
	GameState.current_mode = "net"
	# 客人这边别按"上次停在哪一屏"弹面板（那是房主的屏），统一从营业中起，现场等快照覆盖
	GameState.stage = &"day"
	GameState.snap.clear()
	GameState.day_stats.clear()
	got_state = true
	state_synced.emit()
	if refresh and get_tree().current_scene == kitchen:
		get_tree().paused = false
		get_tree().call_deferred("reload_current_scene")


@rpc("any_peer", "reliable")
func rpc_interact(station_name: String, hand_id: String) -> void:
	if not is_host():
		return
	interact_requested.emit(station_name, hand_id, (2 if relay else multiplayer.get_remote_sender_id()))


@rpc("any_peer", "reliable")
func rpc_throw(fx: float, fy: float, dx: float, dy: float, steps: int, hand_id: String) -> void:
	if not is_host():
		return
	throw_requested.emit((2 if relay else multiplayer.get_remote_sender_id()),
		Vector2(fx, fy), Vector2(dx, dy), steps, hand_id)


@rpc("any_peer", "unreliable_ordered")
func rpc_pose(x: float, y: float, hand_id: String) -> void:
	if not is_host():
		return
	var id := (2 if relay else multiplayer.get_remote_sender_id())
	_pending[id] = [x, y, hand_id]


@rpc("authority", "call_remote", "reliable", 1)
func rpc_snapshot(payload: PackedByteArray, length: int) -> void:
	if not is_client() or length <= 0 or length > 1048576:
		return
	var data = bytes_to_var(payload.decompress(length, FileAccess.COMPRESSION_ZSTD))
	if data is Dictionary:
		snapshot.emit(data)


@rpc("authority", "reliable")
func rpc_hand(item_id: String, serving: Dictionary) -> void:
	if is_client():
		hand_back.emit(item_id, serving)


## 房主每帧取一次"客户端刚喊上来的位置"，取完就清（不重复用旧数据）
func take_pose(id: int) -> Array:
	var v = _pending.get(id, [])
	_pending.erase(id)
	return v


func peer_ids() -> Array:
	return _peers() if is_host() else []

var relay := false

func local_id() -> int:
	return (2 if is_client() else 1) if relay else multiplayer.get_unique_id()

func _peers() -> PackedInt32Array:
	return PackedInt32Array([2]) if relay and is_host() else multiplayer.get_peers()

func _route(id: int, op: String, args: Array) -> void:
	if not relay:
		Callable(self,"rpc_id").callv([id,"rpc_"+op]+args)
		return
	if op == "hello":
		return
	if op == "snapshot":
		args[0] = Marshalls.raw_to_base64(args[0])
	RunMode.arena.send("relay",{"a":[op]+args})

func receive(a: Array) -> void:
	if not relay or a.is_empty():
		return
	var op = a.pop_front()
	if is_client():
		if op=="finish" and a.size() in [3,6] and RunMode.challenge.mode=="tour" and is_instance_valid(kitchen) and not RunMode.challenge.ended:
			if a[0] is float and a[1] is float and a[2] is float:
				GameState.orders_done = int(a[0])
				GameState.orders_lost = int(a[1])
				RunMode.challenge.elapsed = a[2]
				if a.size()==6 and a[3] is float and a[4] is float and a[5] is Dictionary:
					RunMode.challenge.joint = int(a[3])
					RunMode.challenge.revenue = int(a[5].get("revenue",0))
					RunMode.challenge.goal = int(a[5].get("goal",1))
					RunMode.challenge.fast = int(a[4])
					RunMode.challenge.reason = str(a[5].get("message","")).left(60)
					RunMode.challenge.relay_passes = int(a[5].get("passes",0))
					RunMode.challenge.double_windows = int(a[5].get("windows",0))
					RunMode.challenge.contributions = str(a[5].get("roles","")).left(150)
				RunMode.challenge.settle(kitchen)
		elif op=="state" and a.size()==2 and a[0] is String and a[1] is float:
			rpc_state(a[0],int(a[1]))
		elif op=="hand" and a.size()==2 and a[0] is String and a[1] is Dictionary:
			rpc_hand(a[0],a[1])
		elif op=="snapshot" and a.size()==2 and a[0] is String and a[1] is float:
			rpc_snapshot(Marshalls.base64_to_raw(a[0]),int(a[1]))
	elif is_host():
		if op=="command" and a.size()==2 and a[0] is String and a[1] is Array:
			for v in a[1]:
				if not (v is String or v is float):
					return
			rpc_command(a[0],a[1])
		elif op=="interact" and a.size()==2 and a[0] is String and a[1] is String:
			rpc_interact(a[0],a[1])
		elif op=="pose" and a.size()==3 and a[0] is float and a[1] is float and a[2] is String:
			rpc_pose(a[0],a[1],a[2])
		elif op=="throw" and a.size()==6 and a[5] is String:
			for i in 5:
				if not a[i] is float or absf(a[i])>5000:
					return
			rpc_throw(a[0],a[1],a[2],a[3],int(a[4]),a[5])
