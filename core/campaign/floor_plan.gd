extends RefCounted
## 甲板、摆台、站位、点击寻路统一采用同一张格子图。台面编号随岛移动。
const Book := preload("res://core/campaign/chapters.gd")
const STEP := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]
const CELL := Vector2(66,58)
const ANCHOR := Vector2(800,448)
const NONE := Vector2i(-99,-99)
const RING := ["ring_w","ring_n","ring_e","ring_s"]
const RAILS := [["upper_l","upper_r"],["lower_r","lower_l"]]
var index: int
var spec: Dictionary
var kind: String
var floor := {}
var fixed := {}
var slots := []
var gear := []
var at := {}
var pods := []
var ports := []
var part_origin := {}
var base := Vector2i.ZERO
var invalid := ""
var spawn := Vector2i.ZERO
var first_pod := 0


static func defaults(n: int) -> Dictionary:
	var row: Dictionary = Book.STAGES[n]
	var dx: int = {"street":5,"market":6,"train":7,"carousel":7,"clockwork":7,"factory":8,"snow":8,"bamboo":8,"sky":8}.get(row.map,3)
	var dy: int = {"lotus":1,"market":-1,"clockwork":2}.get(row.map,0)
	return {"gear":row.gear.duplicate(),"pods":[[-dx,dy,1],[dx,dy,1]]}


static func valid_load(n: int, value: Dictionary) -> bool:
	var given = value.get("gear")
	var islands = value.get("pods")
	if not given is Array or not islands is Array or islands.size()!=2 or given.size()!=Book.STAGES[n].gear.size():
		return false
	for item in given:
		if not item is String:
			return false
	var expected: Array = Book.STAGES[n].gear.duplicate()
	var found: Array = given.duplicate()
	expected.sort()
	found.sort()
	if expected != found:
		return false
	for a in islands:
		if not a is Array or a.size()!=3:
			return false
		for v in a:
			if typeof(v) not in [TYPE_INT,TYPE_FLOAT] or absf(v)>15 or int(v)!=v:
				return false
		if int(a[2]) not in [0,1]:
			return false
	return true


static func point(cell: Vector2i) -> Vector2:
	return ANCHOR + Vector2(cell)*CELL


static func grid(p: Vector2) -> Vector2i:
	return Vector2i(((p-ANCHOR)/CELL).round())


func setup(n: int, phase: int, placement: Dictionary) -> void:
	index = n
	spec = Book.STAGES[n]
	kind = spec.phases[phase]
	gear = placement.gear
	pods = placement.pods
	var food := Book.ingredients(index)
	match spec.map:
		"yard": _yard(food)
		"street": _street(food)
		"river": _river(food)
		"lotus": _lotus(food)
		"market": _market(food)
		"train": _train(food)
		"carousel": _carousel(food)
		"clockwork": _clockwork(food)
		"factory": _factory(food)
		"snow": _snow(food)
		"bamboo": _bamboo(food)
		"sky": _sky(food)
	if spec.has("edits"):
		var patch = spec.edits[phase]
		for cell in patch.remove: floor.erase(Vector2i(int(cell[0]),int(cell[1])))
		for cell in patch.add: floor[Vector2i(int(cell[0]),int(cell[1]))]="main"
		for id in patch.move:
			var cell = patch.move[id]
			fixed[id]=Vector2i(int(cell[0]),int(cell[1]))
	for key in fixed:
		_occupy(fixed[key], key)
	for s in slots.size():
		_occupy(slots[s],"s%d"%s)
	spawn = closest(base + Vector2i(-1,1))


func _occupy(cell: Vector2i, id: String) -> void:
	if not floor.has(cell):
		invalid = "台面超出地板，试试向内移动"
	elif at.has(cell):
		invalid = "两座台面重叠了"
	at[cell] = id


func _rectangle(piece: String, center: Vector2i, a: Vector2i, b: Vector2i, cut := false) -> void:
	part_origin[piece] = center
	for x in range(a.x,b.x+1):
		for y in range(a.y,b.y+1):
			if cut and x in [a.x,b.x] and y in [a.y,b.y]:
				continue
			floor[center+Vector2i(x,y)] = piece


func _port(id: String, cell: Vector2i) -> void:
	fixed[id] = cell
	ports.append(id)


func _add_pods() -> void:
	first_pod = slots.size()
	for pod in pods:
		var center := base + Vector2i(int(pod[0]),int(pod[1]))
		var dir := Vector2i.RIGHT if int(pod[2])==0 else Vector2i.DOWN
		for offset in [-1,0,1]:
			var cell: Vector2i = center + dir*offset
			if not fits_pod(cell):
				invalid = "副岛请放在亮点，避开出入口和机关"
			slots.append(cell)


func fits_pod(cell: Vector2i) -> bool:
	if floor.get(cell,"")!="main":
		return false
	return not _reserved(cell)


func _reserved(cell: Vector2i) -> bool:
	var x := absi(cell.x)
	if spec.map in ["snow","sky","bamboo"]:
		return x<7 or x>9 or cell.y < -2 or cell.y>2
	if spec.map=="lotus":
		# 只有桥头需要留空。向外多出的一格让两座副岛在推荐位置也能旋转。
		return cell.y<0 or cell.y>3 or (x==4 and cell.y==2)
	if spec.map=="market":
		return x<3 or x>8 or cell.y < -2 or cell.y>2
	if spec.map=="train":
		return x<6 or x>9 or cell.y < -2 or cell.y>1
	if spec.map=="carousel":
		return x<6 or x>8 or cell.y < -2 or cell.y>2
	if spec.map=="clockwork":
		return x<6 or x>9 or cell.y==0 or cell.y < -2 or cell.y>3
	if spec.map=="factory":
		return x<7 or x>9 or cell.y < -2 or cell.y>3
	if spec.map=="river":
		return absi(cell.x)>=4 or absi(cell.y-base.y)>2
	if spec.map=="street":
		return absi(cell.x)<2 or absi(cell.x)>7 or cell.y < -1 or cell.y>2
	return absi(cell.x)>6 or cell.y < -2 or cell.y > 3


func pod_of(s: int) -> int:
	return floori((s-first_pod)/3.0) if s>=first_pod and s<first_pod+6 else -1


func _yard(food: Array) -> void:
	_rectangle("main",base,Vector2i(-8,-3),Vector2i(8,4),true)
	for x in range(-1,2):
		for y in [2,3,4]:
			floor.erase(Vector2i(x,y))
	for y in [-3,-2]:
		for x in [-8,-7,7,8]:
			floor.erase(Vector2i(x,y))
	_port("north",Vector2i(0,-3))
	if kind=="lane":
		_port("east",Vector2i(7,1))
	fixed["bin"] = Vector2i(-5,3)
	var bins := {"potato":Vector2i(-5,-1),"chicken_raw":Vector2i(-5,1),"cola_cup":Vector2i(5,-1)}
	for id in food:
		fixed[id] = bins[id]
	slots = [Vector2i(-1,0),Vector2i(0,0)]
	_add_pods()


func _street(food: Array) -> void:
	_rectangle("main",base,Vector2i(-9,-3),Vector2i(9,4),true)
	for y in [-3,-1,0,1,2,4]:
		floor.erase(Vector2i(0,y))
	for x in [-9,-8,8,9]:
		floor.erase(Vector2i(x,4))
	_port("west",Vector2i(-5,-3))
	_port("east",Vector2i(5,-3))
	fixed["bin"] = Vector2i(2,4)
	fixed["sendL"] = Vector2i(-1,0)
	fixed["sendR"] = Vector2i(1,0)
	var bins := {"potato":Vector2i(-7,-1),"chicken_raw":Vector2i(-7,-1),"onion_raw":Vector2i(7,-1),"cola_cup":Vector2i(7,1)}
	for id in food:
		fixed[id] = bins[id]
	slots = [Vector2i(-3,0),Vector2i(3,0),Vector2i(3,1)]
	_add_pods()


func _river(food: Array) -> void:
	var split := kind=="split"
	var loft := kind=="loft"
	if loft:
		base = Vector2i(0,1)
	_rectangle("main",base,Vector2i(-4,-3),Vector2i(4,3),true)
	_rectangle("apron",base,Vector2i(-2,4),Vector2i(2,4))
	var west := Vector2i(-7,-2)
	var east := Vector2i(7,1)
	if split:
		west = Vector2i(-9,1)
		east = Vector2i(9,-2)
	if loft:
		west = Vector2i(-9,-3)
		east = Vector2i(9,-3)
	for side in [-1,1]:
		var wing := west if side<0 else east
		var key := "left" if side<0 else "right"
		_rectangle(key,wing,Vector2i(-2,-2),Vector2i(2,2),true)
		if loft:
			_rectangle(key+"Pier",Vector2i(side*7,2),Vector2i(-2,0),Vector2i(2,1))
			_rectangle(key+"Steps",Vector2i(0,0),Vector2i(mini(side*8,side*9),0),Vector2i(maxi(side*8,side*9),1))
			_port(key,wing+Vector2i(side,2))
	if split:
		_port("east",Vector2i(4,1))
		slots = [Vector2i(0,-1),Vector2i(0,0),Vector2i(0,1),Vector2i(0,2)]
	elif loft:
		slots = [Vector2i(0,-1),Vector2i(0,0),Vector2i(0,1),Vector2i(1,1)]
	else:
		_port("north",Vector2i(0,-3))
		slots = [Vector2i(-1,0),Vector2i(0,0),Vector2i(1,0),Vector2i(2,0)]
	for i in slots.size():
		slots[i] += base
	_add_pods()
	for wing in [west,east]:
		for x in [-1,0,1]:
			slots.append(wing+Vector2i(x,0))
	fixed["bin"] = base + Vector2i(0,4)
	for id in food:
		var left: bool = id in ["tomato","egg","potato","chicken_raw"]
		var first: bool = id in ["tomato","potato","chicken_raw","onion_raw","cone"]
		if id=="onion_raw" and food.has("potato"):
			left = true
			first = false
		var wing: Vector2i = west if left else east
		var source := wing + Vector2i(-1 if first else 1,-2)
		if split:
			# 每条索道只服务主甲板的接货格，浮台之间没有可走的隐形道路。
			var berth := Vector2i(-5 if left else 5, -1 if first else 1)
			if not left:
				berth.y -= 1
			fixed[id] = berth
			floor[berth] = "basket"
			part_origin["basket"] = base
		else:
			fixed[id] = source


## 三座独立的亭台。下方木廊始终连通，近桥由可通行的荷叶格组成。
func _lotus(food: Array) -> void:
	_rectangle("main",base,Vector2i(-4,-2),Vector2i(4,4),true)
	for side in [-1,1]:
		var wing := "pond_w" if side<0 else "pond_e"
		var start := Vector2i(side*8,0)
		_rectangle(wing,start,Vector2i(-2 if side<0 else -1,-3),Vector2i(1 if side<0 else 2,2),true)
		floor.erase(Vector2i(side*9,-3))
		_port(wing,start+Vector2i.UP*3)
		for x in [5,6,7]:
			floor[Vector2i(x*side,2)] = "walkway"
		if kind=="petals" or (kind=="lily_w")==(side<0):
			for x in [5,6]:
				floor[Vector2i(x*side,-1)] = "pad"
	fixed["bin"] = Vector2i(0,4)
	var bins := {"tomato":Vector2i(-9,-2),"egg":Vector2i(10,0),"chicken_raw":Vector2i(9,-2),
		"potato":Vector2i(-10,0),"onion_raw":Vector2i(10,0),"cola_cup":Vector2i(-10,0)}
	for id in food:
		fixed[id] = bins[id]
	slots = [Vector2i(-1,0),Vector2i(0,0),Vector2i(1,0),Vector2i(0,1)]
	_add_pods()
	for side in [-1,1]:
		slots.append_array([Vector2i(8*side,-1),Vector2i(8*side,0)])


## 两艘船的舷边只有货箱，不能隔水步行。货箱的键与原料相同，换岸不会变成另一样菜。
func _market(food: Array) -> void:
	_rectangle("main",base,Vector2i(-9,-3),Vector2i(9,0),true)
	for side in [-1,1]:
		for x in range(5,11):
			for y in range(0,5):
				if x==10 and y in [0,3,4] or x>=8 and y==4:
					continue
				floor[Vector2i(x*side,y)] = "main"
	_port("inner",Vector2i(-6,-3))
	_port("outer",Vector2i(6,-3))
	fixed["bin"] = Vector2i(0,0)
	var sign_x := -1 if kind=="ferry" else 1
	part_origin["jade"] = Vector2i(-4*sign_x,2)
	part_origin["amber"] = Vector2i(4*sign_x,2)
	for id in food:
		var ship := "jade" if id in ["tomato","potato","egg","cone"] else "amber"
		var offset := 1 if id in ["egg","cone","chicken_raw"] else -1
		var dock: Vector2i = part_origin[ship]+Vector2i(0,offset)
		fixed[id] = dock
		floor[dock] = ship
	slots = [Vector2i(-2,-1),Vector2i(-1,-1),Vector2i(1,-1),Vector2i(2,-1)]
	_add_pods()
	for side in [-1,1]:
		slots.append_array([Vector2i(6*side,2),Vector2i(7*side,2)])


## 两个车厢连接处只可从当前开放的门通行。中间四格跟随滑轨，靠站后下方站台可绕行。
func _train(food: Array) -> void:
	_rectangle("main",base,Vector2i(-3,-3),Vector2i(3,2),true)
	for side in [-1,1]:
		_rectangle("main",Vector2i(side*7,0),Vector2i(-3 if side<0 else -2,-3),Vector2i(2 if side<0 else 3,2))
		var opening: int = side if kind=="aisle" else -side if kind=="stop" else 0
		floor[Vector2i(side*4,opening)] = "gate"
	if kind=="stop":
		_rectangle("platform",Vector2i(0,4),Vector2i(-7,-1),Vector2i(7,0))
		_port("stop_w",Vector2i(-5,3))
		_port("stop_e",Vector2i(5,3))
	else:
		_port("head",Vector2i(-8,-3))
		_port("tail",Vector2i(8,-3))
	fixed["bin"] = Vector2i(0,-3)
	var bins := {"tomato":Vector2i(-9,1),"egg":Vector2i(6,-2),"onion_raw":Vector2i(-6,1),
		"chicken_raw":Vector2i(6,1),"cola_cup":Vector2i(2,-2),"rice_raw":Vector2i(-6,-2),"potato":Vector2i(-9,1)}
	for id in food:
		fixed[id] = bins[id]
	var rail := 1 if kind=="aisle" else -1
	for x in range(-2,2):
		slots.append(Vector2i(x,rail))
	_add_pods()
	for side in [-1,1]:
		slots.append_array([Vector2i(9*side,-1),Vector2i(9*side,0)])


## 两座池心留空，穿过中央回廊比绕外圈快。外环托盘一次送到相邻一站。
func _carousel(food: Array) -> void:
	for y in range(-3,5):
		var radius: int = [7,9,10,10,10,10,9,7][y+3]
		for x in range(-radius,radius+1):
			if y in [0,1] and absi(x) in [3,4,5]:
				continue
			floor[Vector2i(x,y)] = "main"
	var end := -3 if kind=="orbit" else 4
	_port("plum",Vector2i(-6,end))
	_port("bamboo",Vector2i(6,end))
	fixed["ring_w"] = Vector2i(-9,0)
	fixed["ring_n"] = Vector2i(0,-3)
	fixed["ring_e"] = Vector2i(9,0)
	fixed["ring_s"] = Vector2i(0,4)
	fixed["bin"] = Vector2i(2,4)
	var bins := {"rice_raw":Vector2i(-2,-3),"egg":Vector2i(2,-3),"onion_raw":Vector2i(9,-2),
		"cone":Vector2i(-9,2),"chicken_raw":Vector2i(-9,-2),"cola_cup":Vector2i(9,2)}
	for id in food:
		fixed[id] = bins[id]
	slots = [Vector2i(-1,0),Vector2i(0,0),Vector2i(1,0),Vector2i(0,1)]
	_add_pods()
	for side in [-1,1]:
		slots.append_array([Vector2i(3*side,-2),Vector2i(4*side,-2),Vector2i(4*side,3)])


## 四瓣地板围着双轴。台面序号与载物一起旋转，两个方向的短桥交替接通。
func _clockwork(food: Array) -> void:
	_rectangle("main",base,Vector2i(-10,-3),Vector2i(10,4),true)
	for x in range(-10,11):
		if absi(x)>5:
			floor.erase(Vector2i(x,0))
		if absi(x)<=1:
			for y in [-3,4]:
				floor.erase(Vector2i(x,y))
	var turn := ["brass","quarter","half"].find(kind)
	for side in [-1,1]:
		var open_y: int = side if turn==1 else -side
		for x in [2,3]:
			floor.erase(Vector2i(side*x,open_y))
		var dir := Vector2i.RIGHT if turn==0 else Vector2i(0,-side) if turn==1 else Vector2i.LEFT
		for step in [-1,0,1]:
			slots.append(Vector2i(side*4,0)+dir*step)
	_port("sun",Vector2i(-7,-3))
	_port("moon",Vector2i(7,-3))
	fixed["bin"] = Vector2i(0,3)
	var bins := {"rice_raw":Vector2i(-4,-3),"egg":Vector2i(4,-3),"cone":Vector2i(-9,-2),
		"chicken_raw":Vector2i(9,-2),"chicken_steak_raw":Vector2i(-9,-2),
		"potato":Vector2i(4,-3),"cola_cup":Vector2i(9,2)}
	for id in food:
		fixed[id] = bins[id]
	_add_pods()
	slots.append_array([Vector2i(-2,3),Vector2i(-3,3),Vector2i(2,3),Vector2i(3,3)])


## 两条轨道横穿厂房，中间是可步行的分拣廊。上下各一条天桥，随分拣台换边。
func _factory(food: Array) -> void:
	_rectangle("main",base,Vector2i(-10,-3),Vector2i(10,4),true)
	var offset := -1 if kind=="lines" else 1
	for y in [-1,2]:
		for x in range(-5,6):
			if x==0 or x==offset*(4 if y==-1 else -4):
				floor[Vector2i(x,y)] = "overpass"
			else:
				floor.erase(Vector2i(x,y))
	for side in [-1,1]:
		for y in [0,1]:
			floor.erase(Vector2i(side*10,y))
	_port("red",Vector2i(-7,-3 if kind=="lines" else 4))
	_port("blue",Vector2i(7,-3 if kind=="lines" else 4))
	fixed["upper_l"] = Vector2i(-6,-1)
	fixed["upper_r"] = Vector2i(6,-1)
	fixed["lower_l"] = Vector2i(-6,2)
	fixed["lower_r"] = Vector2i(6,2)
	fixed["pedal"] = Vector2i(0,0)
	fixed["bin"] = Vector2i(0,4)
	var bins := {"rice_raw":Vector2i(-3,-3),"chicken_steak_raw":Vector2i(-9,-2),
		"onion_raw":Vector2i(9,-2),"cola_cup":Vector2i(3,-3),"potato":Vector2i(-9,-2),
		"bun_raw":Vector2i(-4,4),"patty_raw":Vector2i(4,4),"lettuce":Vector2i(3,0),
		"chicken_raw":Vector2i(9,-2),"cone":Vector2i(3,-3)}
	for id in food:
		fixed[id] = bins[id]
	for side in [-1,1]:
		var x: int = side*3+offset
		slots.append_array([Vector2i(x,1),Vector2i(x+1,1)])
	_add_pods()
	for side in [-1,1]:
		slots.append_array([Vector2i(side*1,-3),Vector2i(side*5,-3),Vector2i(side*2,4)])


## 雪河穿过两座木屋。上方索桥与下方长廊是慢路，冰路在两次换景时分段融化。
func _snow(food: Array) -> void:
	_rectangle("hearth",base,Vector2i(-3,-3),Vector2i(3,4),true)
	for side in [-1,1]:
		_rectangle("main",Vector2i(side*7,0),Vector2i(-3,-3),Vector2i(3,3),true)
		for y in range(-3,4):
			floor.erase(Vector2i(side*4,y))
		floor[Vector2i(side*4,2)] = "timber"
		if kind!="snowfall":
			floor[Vector2i(side*4,-2)] = "rope"
		if kind=="frost" or (kind=="snowfall" and side<0):
			for x in [3,4,5,6]:
				floor[Vector2i(side*x,0)] = "iceway"
		_port("chalet_w" if side<0 else "chalet_e",Vector2i(side*8,-3))
	for x in range(-2,3):
		floor[Vector2i(x,0)] = "iceway"
	fixed["bin"] = Vector2i(0,4)
	_supply(food,[Vector2i(-2,-3),Vector2i(2,-3),Vector2i(-6,-2),Vector2i(6,-2),
		Vector2i(-6,3),Vector2i(6,3),Vector2i(-10,1),Vector2i(10,1),Vector2i(10,-2),Vector2i(-10,-2)])
	for side in [-1,1]:
		for x in [0,1,2]:
			slots.append(Vector2i(side*x,side))
		slots.append_array([Vector2i(side*6,-1),Vector2i(side*6,1)])
	_add_pods()


## 三段露台只有石阶相通，两个不同高度的水筒分别换向，在途食物仍去原来的出口。
func _bamboo(food: Array) -> void:
	_rectangle("upper",base,Vector2i(-8,-3),Vector2i(8,-2))
	_rectangle("main",base,Vector2i(-10,0),Vector2i(10,1))
	_rectangle("lower",base,Vector2i(-8,3),Vector2i(8,4))
	for side in [-1,1]:
		for x in [7,8,9]:
			floor[Vector2i(side*x,-1)] = "main"
			floor[Vector2i(side*x,2)] = "main"
		for y in [-1,2]:
			for x in [2,6]:
				floor[Vector2i(side*x,y)] = "stairs"
		_port("jade_w" if side<0 else "jade_e",Vector2i(side*6,-3))
		fixed["pass_w" if side<0 else "pass_e"] = Vector2i(side*5,-3)
		fixed["pipe_nw" if side<0 else "pipe_ne"] = Vector2i(side*4,-2)
		fixed["pipe_sw" if side<0 else "pipe_se"] = Vector2i(side*4,3)
	floor[Vector2i(0,-1)] = "stairs"
	fixed["bin"] = Vector2i(0,4)
	_supply(food,[Vector2i(-3,0),Vector2i(3,0),Vector2i(-8,-3),Vector2i(8,-3),
		Vector2i(-2,4),Vector2i(2,4),Vector2i(-8,4),Vector2i(8,4)])
	slots = [Vector2i(-1,1),Vector2i(0,1),Vector2i(1,1),Vector2i(0,-3)]
	for side in [-1,1]:
		slots.append_array([Vector2i(side*4,1),Vector2i(side*7,3),Vector2i(side*1,-2)])
	_add_pods()


## 云梯抬起中央厨房，外岛不动。第二次变形收去上桥，台面向中间折成两列。
func _sky(food: Array) -> void:
	var lift := Vector2i(0,1 if kind=="cloud" else -1 if kind=="rise" else 0)
	_rectangle("lift",lift,Vector2i(-3,-2),Vector2i(3,2),true)
	for side in [-1,1]:
		_rectangle("main",Vector2i(side*7,0),Vector2i(-3,-3),Vector2i(3,4),true)
		for y in range(-3,5):
			floor.erase(Vector2i(side*4,y))
		var bridges := [0,2] if kind=="cloud" else [-2,0] if kind=="rise" else [1]
		for y in bridges:
			floor[Vector2i(side*4,y)] = "cloudbridge"
		var window := Vector2i(side*8,-3 if kind=="rise" else 4)
		var edge := "_w" if side<0 else "_e"
		_port(("tea" if kind=="rise" else "mist")+edge,window)
		fixed["pass"+edge] = window-Vector2i(side,0)
		for k in [-1,0,1]:
			var offset := Vector2i(side,-k) if kind=="fold" else Vector2i(k,side)
			slots.append(lift+offset)
		slots.append_array([Vector2i(side*6,-1),Vector2i(side*6,2)])
	fixed["bin"] = Vector2i(-10,2)
	_supply(food,[lift+Vector2i(-2,-1),lift+Vector2i(2,1),Vector2i(-6,-3),Vector2i(6,-3),
		Vector2i(-5,3),Vector2i(5,3),Vector2i(-10,-2),Vector2i(10,2),Vector2i(10,-2),Vector2i(-10,0)])
	_add_pods()


func _supply(food: Array, positions: Array) -> void:
	for i in food.size():
		fixed[food[i]] = positions[i]


func belt_exit(key: String, flipped: bool) -> String:
	if spec.map=="bamboo":
		for lane in [["pipe_ne","pipe_nw"],["pipe_se","pipe_sw"]]:
			var change := int(kind!="spring" if lane[0]=="pipe_ne" else kind!="rapids")
			if lane[change]==key:
				return lane[1-change]
	if spec.map=="carousel":
		var i := RING.find(key)
		return RING[posmod(i+(-1 if kind=="reverse" else 1),4)] if i>=0 else ""
	if spec.map=="factory":
		for lane in RAILS:
			if key==lane[int(flipped)]:
				return lane[1-int(flipped)]
	return ""


func equipment_at(key: String) -> String:
	if fixed.has(key):
		if key.begins_with("pass_"):
			return "tray"
		if key.begins_with("pipe_") or key in RING or key in RAILS[0] or key in RAILS[1]:
			return "belt"
		return "send" if key in ["sendL","sendR"] else key
	return gear[int(key.substr(1))]


func cell_of(key: String) -> Vector2i:
	return fixed[key] if fixed.has(key) else slots[int(key.substr(1))]


func walkable(cell: Vector2i) -> bool:
	return floor.has(cell) and (not at.has(cell) or at[cell]=="pedal")


func closest(cell: Vector2i) -> Vector2i:
	if walkable(cell):
		return cell
	var result := NONE
	var distance := INF
	for q in floor:
		if walkable(q) and cell.distance_squared_to(q)<distance:
			distance = cell.distance_squared_to(q)
			result = q
	return result


func reachable(start: Vector2i) -> Dictionary:
	var previous := {start:start}
	var open := [start]
	var cursor := 0
	while cursor < open.size():
		var here: Vector2i = open[cursor]
		cursor += 1
		for d in STEP:
			var q: Vector2i = here + d
			if walkable(q) and not previous.has(q):
				previous[q] = here
				open.append(q)
	return previous


func path(start: Vector2i, target: Vector2i) -> Array:
	var previous := reachable(start)
	var path_cells := []
	var end := NONE
	for q in previous:
		if q==target or (at.has(target) and at[target]!="pedal" and (q as Vector2i).distance_squared_to(target)==1):
			end = q
			break
	if end == NONE:
		return []
	while end != start:
		path_cells.push_front(end)
		end = previous[end]
	path_cells.push_front(start)
	return path_cells


func verify() -> String:
	if invalid or spawn==NONE:
		return invalid if invalid else "没有能站人的位置"
	var seen := reachable(spawn)
	var available := []
	for cell in at:
		var key: String = at[cell]
		var usable := false
		for d in STEP:
			if seen.has(cell+d):
				usable = true
				break
		if usable:
			available.append(equipment_at(key))
		elif fixed.has(key):
			return Book.name_of(equipment_at(key))+" 前没有可走通道"
	for id in Book.equipment(index):
		if not available.has(id):
			return "够不到"+Book.name_of(id)+"，请移到可走的主通道旁"
	for cell in floor:
		if walkable(cell) and not seen.has(cell) and not (kind=="split" and floor[cell] in ["left","right"]):
			return "有一块地板被堵住了，请留一条通路"
	return ""
