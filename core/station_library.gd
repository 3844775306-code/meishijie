extends Node
## 物品索引：启动时扫一遍 res://data/items，按 id 反查。
## 往那个目录丢一个 .tres 就是一件新物品/新菜品，不用改代码。

const SNACKS := preload("res://core/snack_catalog.gd")
var items: Dictionary = {}
var recipes: Array = []


func _ready() -> void:
	_reload()


func _reload() -> void:
	items.clear()
	_raw_counts.clear()
	_operations.clear()
	for f in _files_in("res://data/items"):
		var res = load("res://data/items/" + f)
		if res is ItemDef and res.id != &"":
			items[res.id] = res

	recipes.clear()
	for f in _files_in("res://data/recipes"):
		var r = load("res://data/recipes/" + f)
		if r is Recipe:
			recipes.append(r)
	SNACKS.register(self)


func is_snack(id: StringName) -> bool:
	return SNACKS.FOOD.has(String(id))


## 列一个 res:// 目录里的 .tres。
##
## 这里必须走 ResourceLoader.list_directory()，不能只靠 DirAccess：
## 导出成 pck（网页版尤其明显）之后，DirAccess.open("res://…").get_files() 会返回空表，
## 目录里的文件在包里明明都在，却一个也列不出来。后果是物品表整个为空——
## 开局原料 0 份、菜谱一条没有、客人一个不来、料箱和加工台全被 set_enabled(false) 藏起来。
## list_directory 是给"导出后"准备的接口；万一某个平台也不支持，再退回 DirAccess。
func _files_in(path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in ResourceLoader.list_directory(path):
		if String(f).ends_with(".tres"):
			out.append(String(f).get_file())
	if not out.is_empty():
		return out
	var d := DirAccess.open(path)
	if d:
		for f in d.get_files():
			if String(f).ends_with(".tres"):
				out.append(String(f))
	return out


func find_item(id: StringName) -> ItemDef:
	return items.get(id, null)


func portion(id: StringName, serving: Dictionary = {}) -> ItemDef:
	var original := find_item(id)
	if not original or serving.is_empty() or not is_snack(id):
		return original
	var item := original.duplicate() as ItemDef
	item.serving = serving.duplicate(true)
	return item


func all_items() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for k in items:
		out.append(items[k])
	return out


## 沿配方展开到原料，路径只防循环，不会把第二块肉饼去重。
var _raw_counts: Dictionary = {}


func counts_of(item: ItemDef, path: Array = []) -> Dictionary:
	if item == null or path.has(item.id):
		return {}
	if item.is_ingredient():
		return {item.id: 1}
	if _raw_counts.has(item.id):
		return _raw_counts[item.id]
	var amounts := {}
	for recipe in recipes:
		if recipe.output_item != item:
			continue
		for raw in recipe.inputs:
			var part := counts_of(find_item(raw), path + [item.id])
			for id in part:
				amounts[id] = int(amounts.get(id, 0)) + int(part[id])
		break
	_raw_counts[item.id] = amounts
	return amounts


func inputs_of(item: ItemDef) -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(counts_of(item).keys())
	return out


func base_cost(item: ItemDef) -> int:
	var total := 0
	var amounts := counts_of(item)
	for id in amounts:
		total += find_item(id).cost * int(amounts[id])
	return total


## 这件东西装盘之后变成什么（没这种规则就返回 null）。
## 装盘规则只写在 data/recipes 里（inputs 含它、output 是 on_plate 的成品），代码不用另开一张表。
func plated_of(item: ItemDef) -> ItemDef:
	if item == null:
		return null
	for r in recipes:
		if r.output_item and r.output_item.on_plate and r.inputs.has(item.id):
			return r.output_item
	return null


## 所有可售成品（price > 0），按价格升序，用作菜单
func sellable() -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for k in items:
		var it: ItemDef = items[k]
		if it.price > 0:
			out.append(it)
	out.sort_custom(func(a, b): return a.price < b.price)
	return out


## 串行加工时间，作为选菜时的比较基准。多工位并行可以做得更快。
func seconds_of(item: ItemDef, path: Array = []) -> float:
	if item == null or item.is_ingredient() or path.has(item.id):
		return 0.0
	for recipe in recipes:
		if recipe.output_item != item:
			continue
		var seconds: float = recipe.process_time
		for raw in recipe.inputs:
			seconds += seconds_of(find_item(raw), path + [item.id])
		return seconds
	return 0.0


## 只缓存不随进度变化的配方工序。按投入次数展开，双层堡会煎两块肉。
const PRODUCER := {
	"bun":"Toaster", "strip":"CuttingBoard", "rice":"RiceCooker", "patty":"Grill",
	"fried_egg":"Grill", "chicken_steak_floured":"FlourStation",
	"cola":"DrinkMachine", "ice_cream":"IceCreamMachine",
	"fries":"Fryer", "nuggets":"Fryer", "onion_ring":"Fryer", "chicken_steak":"Fryer",
	"burger":"Assemble", "egg_burger":"Assemble", "double_burger":"Assemble",
	"nugget_rice":"Assemble", "chicken_rice":"Assemble",
}
var _operations := {}


func machine_for(item: ItemDef) -> String:
	if is_snack(item.id):
		return String(SNACKS.FOOD[String(item.id)].cart)
	return String(PRODUCER.get(item.id, "Wok"))


func operations(item: ItemDef, path: Array = []) -> Array:
	if not item or item.is_ingredient() or path.has(item.id):
		return []
	if _operations.has(item.id):
		return _operations[item.id]
	var parts := []
	for r: Recipe in recipes:
		if r.output_item != item:
			continue
		for raw in r.inputs:
			parts.append_array(operations(find_item(raw), path + [item.id]))
		if r.process_time > 0:
			parts.append({"machine": machine_for(item), "recipe": r})
		break
	_operations[item.id] = parts
	return parts
