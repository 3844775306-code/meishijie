extends RefCounted
## 可在任一阶段选格。设备跟着台面编号走，副岛坐标相对主甲板保存。
const Book := preload("res://core/campaign/chapters.gd")
const Plan := preload("res://core/campaign/floor_plan.gd")
var index: int
var bank := 0
var phase := 0
var value := {}
var preview := Plan.new()
var phases := []
var undo_stack := []
var selected := -1
var move_pod := false
var problem := ""
var message := ""


func fixed_layout(n: int) -> void:
	index = n
	phase = 0
	value = Plan.defaults(n)
	_refresh()


func load_slot(n: int, slot: int, profile) -> void:
	index = n
	bank = slot
	selected = -1
	phase = 0
	undo_stack.clear()
	move_pod = false
	value = profile.read_layout(n,slot)
	if not Plan.valid_load(n,value):
		value = Plan.defaults(n)
		if slot==1 and Book.STAGES[n].has("alternate"):
			value.gear = Book.STAGES[n].alternate.duplicate()
		elif n>0 and Book.STAGES[n-1].map==Book.STAGES[n].map:
			_inherit(profile.read_layout(n-1,slot))
	_refresh()
	if problem:
		value = Plan.defaults(n)
		_refresh()
	message = ""


func _inherit(previous: Dictionary) -> void:
	if not Plan.valid_load(index-1,previous):
		return
	# 未动过推荐布局时，下一关直接使用为新工序设计的布局。
	var original := Plan.defaults(index-1)
	if previous.gear==original.gear and previous.pods==original.pods:
		return
	var remaining: Array = value.gear.duplicate()
	for i in previous.gear.size():
		var kind: String = previous.gear[i]
		if kind and remaining.has(kind):
			value.gear[i] = kind
			remaining.erase(kind)
		else:
			value.gear[i] = null
	for i in value.gear.size():
		if value.gear[i]==null:
			value.gear[i] = remaining.pop_front()
	value.pods = previous.pods.duplicate(true)


func _refresh() -> void:
	problem = ""
	phases.clear()
	for i in Book.STAGES[index].phases.size():
		var candidate := Plan.new()
		candidate.setup(index,i,value)
		phases.append(candidate)
		if i==phase:
			preview = candidate
		if not problem:
			var reason := candidate.verify()
			if reason:
				problem = Book.PHASES[candidate.kind]+" · "+reason


func view_phase() -> void:
	phase = (phase+1)%Book.STAGES[index].phases.size()
	selected = -1
	message = ""
	_refresh()


func change_mode() -> void:
	move_pod = not move_pod
	selected = -1
	message = ""


func _apply(proposal: Dictionary) -> bool:
	if value==proposal:
		return false
	# 占格冲突不能落台。动线暂时不通时允许继续调，但不能开灶。
	for i in Book.STAGES[index].phases.size():
		var candidate := Plan.new()
		candidate.setup(index,i,proposal)
		if candidate.invalid:
			message = Book.PHASES[candidate.kind]+" · "+candidate.invalid
			return false
	undo_stack.append(value)
	if undo_stack.size()>32:
		undo_stack.pop_front()
	value = proposal
	message = ""
	_refresh()
	return true


func undo() -> void:
	if not undo_stack.is_empty():
		value = undo_stack.pop_back()
		selected = -1
		message = "已撤销"
		_refresh()


func reset() -> void:
	_apply(Plan.defaults(index))
	message = "已恢复推荐布局"
	selected = -1


func pod_index() -> int:
	return preview.pod_of(selected)


## 只标出各阶段都不与其他台面重叠的中心格。整条路线在落台时检查。
func landing_sites() -> Array:
	var pod := pod_index()
	var results := []
	if not move_pod or pod<0:
		return results
	var dir := Vector2i.RIGHT if int(value.pods[pod][2])==0 else Vector2i.DOWN
	for cell in preview.floor:
		var fits := true
		for plan: Plan in phases:
			for offset in [-1,0,1]:
				var spot: Vector2i = cell-preview.base+plan.base+dir*offset
				if not plan.fits_pod(spot) or (plan.at.has(spot) and plan.pod_of(plan.slots.find(spot))!=pod):
					fits = false
					break
			if not fits:
				break
		if fits:
			results.append(cell)
	return results


func rotate() -> void:
	var pod := pod_index()
	if pod<0:
		message = "点一座带铜钉的副岛，再旋转"
		return
	var proposal := value.duplicate(true)
	proposal.pods[pod][2] = 1-int(proposal.pods[pod][2])
	_apply(proposal)


func slot(cell: Vector2i) -> int:
	return preview.slots.find(cell)


func select(s: int) -> void:
	selected = s
	if move_pod and pod_index()<0:
		selected = -1
		message = "选有铜钉的三格副岛，主岛随地形变化"
	elif s<0:
		message = "请选择木台上的厨具或空格"
	else:
		message = "亮点是可放的位置。点亮点移到新岛心，或点旋转" if move_pod else "已选%s，点另一格交换"%Book.name_of(value.gear[s])


func place(cell: Vector2i) -> void:
	var s := slot(cell)
	if selected<0:
		select(s)
		return
	var proposal := value.duplicate(true)
	if move_pod:
		var pod := pod_index()
		if pod<0:
			return
		var other := preview.pod_of(s)
		if other>=0 and other!=pod:
			select(s)
			return
		var offset := cell-preview.base
		proposal.pods[pod][0] = offset.x
		proposal.pods[pod][1] = offset.y
		if _apply(proposal):
			selected = preview.first_pod+pod*3+1
			message = "副岛已移动，可继续调整"
		elif not message:
			selected = -1
	else:
		if s<0:
			message = "只能放到可布置的岛台上"
			return
		proposal.gear[s] = value.gear[selected]
		proposal.gear[selected] = value.gear[s]
		_apply(proposal)
		selected = -1
		message = ""


func save(profile) -> bool:
	if problem:
		message = problem
		return false
	if not profile.remember(index,bank,value):
		message = "布局本次有效，但本机写入失败"
		return false
	return true
