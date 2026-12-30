extends Node
## 存档：一局一个文件，放在 user://saves/ 下。主菜单列出来给人挑。
##
## 每个档里除了 GameState 的全部字段，还有一小块 "meta"：
##   created  建这个档的时刻（本地时间字符串，排序和显示都用它）
##   mode     "solo" 单机 / "net" 联机
##   failed   这一摊是不是已经倒闭了（倒闭的档不给继续，但留在列表里当记录）
## 文件本身的大小、最后修改时间直接从文件系统读，不重复记。
##
## 断点续玩要多存一段"现场"（玩家在哪、锅里有几成熟、排队的人还剩多少耐心），
## 而这些只有场景知道——所以场景挂一个 provider，存盘前先让它把现场填进 GameState。
##
## path 这个变量是给回归测试用的：指到一个临时文件就退回"单档"行为，
## 不会把测试数据写进玩家的真存档目录。

## 无头自检不读写玩家目录。每个进程独立，联机对测也不会共用一份存档。
var data_root := "user://"
var saves_dir := "user://saves"
## 老版本的单一存档：第一次跑新版时把它搬进 saves/ 当一个普通档
var legacy_path := "user://save.json"

## 现在正在玩的那个档（空 = 还没选档）
var current_id := ""
## 测试用：非空就把所有读写都指向这个文件，忽略多档目录
var path := ""
## 由 day_cycle/main.gd 挂上：返回时把 stage / day_stats / snap 写进 GameState
var snapshot_provider: Callable = Callable()


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		data_root = "res://.cache/test_%d_%d/" % [OS.get_process_id(), Time.get_ticks_usec()]
		saves_dir = data_root + "saves"
		# 导出包的无头启动只验收菜单和资源，不改玩家存档，也不向只读包写数据。
		if not OS.has_feature("editor"):
			return
	elif OS.get_name() in ["Windows","Linux","macOS","FreeBSD"] and not OS.has_feature("web"):
		# 桌面平台的 user:// 跟随应用名改变。旧安装继续共用原存档、设置和会话。
		var previous := OS.get_user_data_dir().get_base_dir().path_join("美食街") + "/"
		if DirAccess.dir_exists_absolute(previous+"saves") or FileAccess.file_exists(previous+"street.cfg") or FileAccess.file_exists(previous+"save.json"):
			data_root = previous
			saves_dir = previous+"saves"
			legacy_path = previous+"save.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(saves_dir))
	if DisplayServer.get_name() != "headless":
		_import_legacy()


## 旧版只有一个 user://save.json。搬进 saves/ 一次，之后就按多档走。
func _import_legacy() -> void:
	if path != "":
		return
	if not FileAccess.file_exists(legacy_path):
		return
	if not list_saves().is_empty():
		return
	var raw := FileAccess.get_file_as_string(legacy_path)
	var data = JSON.parse_string(raw)
	if typeof(data) != TYPE_DICTIONARY:
		return
	data["meta"] = {
		"created": Time.get_datetime_string_from_system(false, true),
		"mode": "solo",
		"failed": false,
		"legacy": true,
	}
	_write("run_legacy", data)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(legacy_path))


# ---------------------------------------------------------------- 路径

func path_of(id: String) -> String:
	return "%s/%s.json" % [saves_dir, id]


func current_path() -> String:
	if path != "":
		return path
	return path_of(current_id) if current_id != "" else ""


# ---------------------------------------------------------------- 读写

## 开一局新的：清空 GameState → 落一个新文件 → 记住它
func new_run(mode := "solo") -> String:
	GameState.reset_run()
	GameState.day_index = 1
	GameState.seen_tutorial = false
	GameState.current_mode = mode
	if path != "":
		current_id = "flow"
		_write_file(path, GameState.to_dict())
		return current_id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(saves_dir))
	var stamp := Time.get_datetime_string_from_system(false, true)
	var base := "run_" + stamp.replace("-", "").replace(":", "").replace(" ", "_")
	var id := base
	var n := 1
	while FileAccess.file_exists(path_of(id)):
		n += 1
		id = "%s_%d" % [base, n]
	current_id = id
	var data := GameState.to_dict()
	data["meta"] = {"created": stamp, "mode": mode, "failed": false}
	_write(id, data)
	return id


func save_game() -> bool:
	if not RunMode.is_career() or Net.is_client():
		return false
	# 先把现场拿下来（没有场景在跑时 provider 是空的，比如回归测试里）
	if snapshot_provider.is_valid():
		snapshot_provider.call()
	if path != "":
		var ok := _write_file(path, GameState.to_dict())
		if ok:
			current_id = "flow"
		return ok
	if current_id == "":
		return false
	var data := GameState.to_dict()
	var old := _read_meta(current_id)
	data["meta"] = {
		"created": String(old.get("created", Time.get_datetime_string_from_system(false, true))),
		"mode": String(old.get("mode", GameState.current_mode)),
		"failed": bool(old.get("failed", false)),
	}
	return _write(current_id, data)


func load_game(id := "") -> bool:
	if path != "":
		var d = _read_file(path)
		if typeof(d) != TYPE_DICTIONARY:
			return false
		GameState.from_dict(d)
		current_id = "flow"
		return true
	var use := id if id != "" else current_id
	if use == "" or not FileAccess.file_exists(path_of(use)):
		return false
	var data = _read(use)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("存档格式不对，已忽略")
		return false
	GameState.from_dict(data)
	current_id = use
	return true


## 切一个档进来玩（读档 + 记住模式）
func open_save(id: String) -> bool:
	if not load_game(id):
		return false
	var m := _read_meta(id)
	GameState.current_mode = String(m.get("mode", "solo"))
	return true


## 把一个档在列表里标成"已倒闭"，不再允许继续
func mark_failed(id := "") -> void:
	var use := id if id != "" else current_id
	if use == "" or not FileAccess.file_exists(path_of(use)):
		return
	var data = _read(use)
	if typeof(data) != TYPE_DICTIONARY:
		return
	var m: Dictionary = data.get("meta", {})
	m["failed"] = true
	data["meta"] = m
	_write(use, data)


func set_mode(id: String, mode: String) -> void:
	if id == "" or not FileAccess.file_exists(path_of(id)):
		return
	var data = _read(id)
	if typeof(data) != TYPE_DICTIONARY:
		return
	var m: Dictionary = data.get("meta", {})
	m["mode"] = mode
	data["meta"] = m
	_write(id, data)


func delete_save(id: String) -> void:
	if id == "":
		return
	if path != "":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	elif FileAccess.file_exists(path_of(id)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path_of(id)))
	if current_id == id:
		current_id = ""


func has_save() -> bool:
	if path != "":
		return FileAccess.file_exists(path)
	return current_id != "" and FileAccess.file_exists(current_path())


func wipe() -> void:
	if path != "":
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return
	if current_id != "":
		delete_save(current_id)


# ---------------------------------------------------------------- 列表

## 列表里的一行：这个档现在是什么样（给主菜单排版用）
## sort_mode: "modified" 最近玩过 / "created" 建得最晚 / "day" 天数最多 / "size" 文件最大
func list_saves(sort_mode := "modified") -> Array:
	var out: Array = []
	if path != "":
		return out
	var d := DirAccess.open(saves_dir)
	if d == null:
		return out
	for fn in d.get_files():
		if not String(fn).ends_with(".json"):
			continue
		var id := String(fn).get_basename()
		var p := path_of(id)
		var data = _read(id)
		if typeof(data) != TYPE_DICTIONARY:
			continue
		var m: Dictionary = data.get("meta", {})
		var slots := GameState.district.SITES
		var active := clampi(int(data.get("district", {}).get("active", 0)), 0, slots.size() - 1)
		out.append({
			"store": slots[active].name,
			"stage": String(data.get("stage", "day")),
			"id": id,
			"path": p,
			"day": int(data.get("day", 1)),
			"money": int(data.get("money", 0)),
			"rating": float(data.get("rating", 3.0)),
			"mode": String(m.get("mode", "solo")),
			"failed": bool(m.get("failed", false)),
			"created": String(m.get("created", "—")),
			"modified": _mtime_text(p),
			"mtime": FileAccess.get_modified_time(p),
			"size": _size_of(p),
		})
	match String(sort_mode):
		"created":
			out.sort_custom(func(a, b): return String(a["created"]) > String(b["created"]))
		"day":
			out.sort_custom(func(a, b): return int(a["day"]) > int(b["day"]))
		"size":
			out.sort_custom(func(a, b): return int(a["size"]) > int(b["size"]))
		_:
			out.sort_custom(func(a, b): return int(a["mtime"]) > int(b["mtime"]))
	return out


## 还有没有能接着玩的档（联机开房要用这个判断）
func playable_saves() -> Array:
	return list_saves().filter(func(r): return not bool(r["failed"]))


## 读单个存档的经营记录，不切换玩家当前的进度。
func record(id: String) -> Dictionary:
	if id.is_empty() or id != id.get_file():
		return {}
	var data = _read(id)
	if not data is Dictionary:
		return {}
	var street: Dictionary = data.get("district", {})
	var sites: Array = street.get("sites", [])
	var staff: Array = data.get("staff", [])
	var jobs := []
	for role in GameState.crew.NAMES.size():
		var seconds := float(data.get("helper_left", 0.0)) if role == 0 else 0.0
		if role > 0 and role < staff.size():
			seconds = float(staff[role].get("left", 0.0))
		if seconds > 0:
			jobs.append(GameState.crew.NAMES[role])
	var gross := int(data.get("total_revenue", 0)) + int(street.get("sales", 0))
	var served := int(data.get("orders_total", 0)) + int(street.get("orders", 0))
	return {"sales": gross, "served": served, "days": int(data.get("days_played", 0)),
		"best": int(data.get("best_revenue", 0)), "jobs": jobs,
		"stores": maxi(1, sites.filter(func(site): return site.get("owned", false)).size()),
		"medals": data.get("journey", {}).get("awarded", {}).size(),
		"plates": int(data.get("plates", GameState.START_PLATES)), "branch": int(street.get("sales", 0))}


func _size_of(p: String) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return 0
	var n := int(f.get_length())
	f.close()
	return n


func _mtime_text(p: String) -> String:
	var t := FileAccess.get_modified_time(p)
	if t <= 0:
		return "—"
	var d := Time.get_datetime_dict_from_unix_time(t + _tz_offset())
	return "%04d-%02d-%02d %02d:%02d" % [d.year, d.month, d.day, d.hour, d.minute]


## 文件系统给的是 UTC 秒，显示的时候按本机时区挪一下
func _tz_offset() -> int:
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0))
	return bias * 60


# ---------------------------------------------------------------- 底层

func _write(id: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(saves_dir))
	return _write_file(path_of(id), data)


func _write_file(p: String, data: Dictionary) -> bool:
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		push_error("存档写入失败: %s" % p)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true


func _read(id: String) -> Variant:
	return _read_file(path_of(id))


func _read_file(p: String) -> Variant:
	if not FileAccess.file_exists(p):
		return null
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return null
	var raw := f.get_as_text()
	f.close()
	return JSON.parse_string(raw)


func _read_meta(id: String) -> Dictionary:
	var data = _read(id)
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	var m = data.get("meta", {})
	return m if typeof(m) == TYPE_DICTIONARY else {}
