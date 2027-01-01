extends RefCounted
## 本机主线护照独立于经营槽位。只保存通关结果和开局前的摆法。
const Book := preload("res://core/campaign/chapters.gd")
const FILE := "journey_v1.json"
const GATES := {3:"开店经营", 6:"双人合作", 9:"百味人生"}
var records := {}
var layouts := {}
var legacy := false
var loaded := false
var selected := 0
var enter_kitchen := false  # 仅传递本次主菜单的快捷入口，不写入进度文件。
var write_failed := false


func load_progress() -> void:
	if loaded:
		return
	loaded = true
	var path := SaveManager.data_root + FILE
	var previous = SaveManager._read_file(path)
	if previous is Dictionary and previous.get("version") == 1:
		legacy = previous.get("legacy") == true
		if previous.get("records") is Dictionary:
			for key in previous.records:
				var r = previous.records[key]
				if r is Dictionary and r.get("stars") is float and r.get("best") is float:
					# 短局旧纪录不能和饭点长局直接比较。旧星章、布局和解锁照常生效。
					var current: bool = previous.get("rush",false)==true
					records[key] = {"stars":clampi(int(r.stars),1,3),
						"best":maxf(0.0,r.best) if current else 0.0,
						"revenue":maxi(0,int(r.get("revenue",0))),
						"short_best":maxf(0.0,r.get("short_best",0.0) if current else r.best),
						"clears":maxi(0,int(r.get("clears",0)))}
		if previous.get("layouts") is Dictionary:
			layouts = previous.layouts
	else:
		# 首次升级时只判断一次。新玩家以后产生的经营数据不应解锁其他模式。
		legacy = not SaveManager.list_saves().is_empty()
		for old in ["flavor_v1.json","album.json","street.cfg"]:
			if FileAccess.file_exists(SaveManager.data_root + old):
				legacy = true
		if not FileAccess.file_exists(path):
			save()
	selected = next_stage()


func save() -> bool:
	if DisplayServer.get_name()=="headless" and not OS.has_feature("editor"):
		return false
	var path := SaveManager.data_root + FILE
	var tmp := path + ".part"
	var data := {"version":1,"rush":true,"legacy":legacy,"records":records,"layouts":layouts}
	write_failed = true
	if not SaveManager._write_file(tmp,data):
		return false
	var check = SaveManager._read_file(tmp)
	if not check is Dictionary or not check.has("records"):
		return false
	write_failed = DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),ProjectSettings.globalize_path(path)) != OK
	return not write_failed


func cleared(index: int) -> bool:
	return index >= 0 and index < Book.STAGES.size() and records.has(Book.STAGES[index].id)


func can_open(index: int) -> bool:
	return index >= 0 and index < Book.STAGES.size() and (index == 0 or cleared(index-1) or cleared(index))


func has_mode(after: int) -> bool:
	return legacy or cleared(after-1)


func next_stage() -> int:
	for i in Book.STAGES.size():
		if not cleared(i):
			return i
	return Book.STAGES.size()-1


func finish(index: int, stars: int, seconds: float, earned := 0) -> String:
	if not can_open(index):
		return ""
	var key: String = Book.STAGES[index].id
	var old: Dictionary = records.get(key,{})
	var award := ""
	if old.is_empty() and not legacy:
		award = GATES.get(index+1,"")
	var best: float = old.get("best",0.0)
	records[key] = {"stars":maxi(old.get("stars",0),clampi(stars,1,3)),
		"revenue":maxi(earned,int(old.get("revenue",0))),
		"best":minf(best if best>0 else INF,snappedf(seconds,0.01)),
		"short_best":old.get("short_best",0.0),"clears":int(old.get("clears",0))+1}
	selected = next_stage()
	save()
	return award


func bank(index: int) -> int:
	var entry = layouts.get(Book.STAGES[index].id)
	if entry is Dictionary and entry.get("bank") in [1,1.0]:
		return 1
	return 0


func read_layout(index: int, slot: int) -> Dictionary:
	var entry = layouts.get(Book.STAGES[index].id)
	if entry is Dictionary and entry.get(str(slot)) is Dictionary:
		return entry[str(slot)].duplicate(true)
	return {}


func remember(index: int, slot: int, arrangement: Dictionary) -> bool:
	if not can_open(index):
		return false
	var key: String = Book.STAGES[index].id
	if not layouts.get(key) is Dictionary:
		layouts[key] = {}
	layouts[key].bank = slot
	layouts[key][str(slot)] = arrangement.duplicate(true)
	return save()
