extends RefCounted
## 饭点是时间表，幕次是地形。一次换景可以跨过多个饭点。
## 每个饭点先分配桌数和拼单名额，再按工序加权抽菜，不受帧率与其他系统的随机数影响。
const NOTICE := 8.0
const MEALS := [
	["07:00","早餐"],["10:00","早茶"],["12:00","午市"],
	["15:00","午后"],["18:00","晚市"],["20:30","夜宵"]]
const WORK := {
	"cola":1,"ice_cream":1,"nuggets":1,"onion_ring":1,
	"fries":2,"tomato_egg_plated":2,"tomato_chicken_plated":2,"onion_egg_plated":2,
	"kungpao_plated":2,"chicken_steak":2,"potato_shred_plated":3,
	"fried_rice_plated":3,"chicken_fried_rice_plated":3,"nugget_rice_plated":4,
	"burger":4,"chicken_rice_plated":5,"egg_burger":5,"double_burger":5
}
var meals := []
var batches := []
var items := 0
var pairs := 0
var triples := 0
var rng := RandomNumberGenerator.new()


func _dish(menu: Array, taken: Array, pressure: float) -> String:
	var pool := PackedStringArray()
	for id in menu:
		if taken.has(id) and taken.size()<menu.size():
			continue
		# 低谷更常见饮品、小食。压轴桌偏向煎烤组装、盖饭等多步菜。
		var effort := int(WORK.get(id,3))
		var weight := roundi(lerpf(7.0-effort,effort*2.0-1.0,pressure))
		for k in weight:
			pool.append(id)
	return pool[rng.randi_range(0,pool.size()-1)]


func _shuffle(entries: Array) -> void:
	for i in range(entries.size()-1,0,-1):
		var j := rng.randi_range(0,i)
		var hold = entries[i]
		entries[i] = entries[j]
		entries[j] = hold


func build(index: int, stage: Dictionary, variant := 0) -> void:
	rng.seed = 73939+index*2731+variant*104729
	var ids := [0,2,3,4] if index<8 else [0,1,2,3,4] if index<18 else [0,1,2,3,4,5]
	var weights := [20,30,14,36] if index<8 else [16,10,27,12,35] if index<18 else [14,8,22,10,19,27]
	if stage.has("weights") and stage.weights.size()>0:
		weights = stage.weights
		ids = [0,2,3,4] if weights.size()==4 else [0,1,2,3,4] if weights.size()==5 else [0,1,2,3,4,5]
	var sizes := []
	var count := 0
	var boundary := 0
	for w in weights:
		boundary += int(w)
		var end := roundi(stage.orders*boundary/100.0)
		sizes.append(end-count)
		count = end
	count = 0
	var phases: int = stage.phases.size()
	for name in stage.phases:
		batches.append([name])
	var base := 0.0
	for i in ids.size():
		var size: int = sizes[i]
		var peak := float(size-sizes.min())/float(maxi(1,sizes.max()-sizes.min()))
		var phase := floori(float(i*phases)/ids.size())
		var gap := lerpf(1.05,0.55,peak)
		var stamp := String(MEALS[ids[i]][0]).split(":")
		var row := {"minute":int(stamp[0])*60+int(stamp[1]),"title":MEALS[ids[i]][1],"clock":MEALS[ids[i]][0],"phase":phase,
			"peak":peak,"start":base,"size":size,"first":count+1,
			"pairs":0,"triples":0,"cost":0,"dishes":0,"main":""}
		var rate := (0.055+0.245*mini(35,index)/35.0)+peak*(0.18+0.17*mini(35,index)/35.0)
		if index<2 or stage.menu.size()==1:
			rate = 0.0
		if stage.get("pair_rate",-1)>=0:
			rate = stage.pair_rate/100.0
		rate = clampf(rate*stage.get("pressure",100)/100.0,0.0,1.0)
		var multi := roundi(rate*size) if stage.menu.size()>1 else 0
		var trio := 0
		if stage.menu.size()<3:
			trio = 0
		elif index>=32 and i==ids.size()-1:
			trio = 1 if index==32 else 2
		elif index>=33 and peak>=0.66:
			trio = 1
		if stage.get("trio_rate",-1)>=0 or stage.menu.size()<3:
			trio = roundi(stage.get("trio_rate",0)*size/100.0) if stage.menu.size()>=3 else 0
		trio = clampi(trio,0,size)
		var parts := []
		for j in size:
			parts.append(3 if j<trio else 2 if j<multi else 1)
		_shuffle(parts)
		# 每幕第一单给单品，留出辨认新地形的时间。压轴三拼总是摆在最后。
		if batches[phase].size()==1 and parts.has(1):
			parts[parts.find(1)] = parts[0]
			parts[0] = 1
		if trio and i==ids.size()-1:
			parts[parts.find(3)] = parts.back()
			parts[-1] = 3
		var popular := {}
		for j in size:
			var food := []
			for course in parts[j]:
				var id := _dish(stage.menu,food,peak)
				if course==0:
					if i==0 and j<stage.menu.size():
						id = stage.menu[j]
					elif stage.goal=="cutlet" and batches[phase].size()==1:
						id = "chicken_steak"
					elif stage.goal in ["signature","double"] and j==0:
						id = stage.get("dish","double_burger")
				food.append(id)
				row.cost += int(WORK.get(id,3))
				popular[id] = popular.get(id,0)+1
				if popular[id]>popular.get(row.main,0):
					row.main = id
			row.pairs += int(food.size()==2)
			row.triples += int(food.size()==3)
			row.dishes += food.size()
			var patience: int = stage.patience + int(stage.get("bonus_time",8))*(food.size()-1)
			batches[phase].append([base+j*gap," ".join(food),patience,i])
			count += 1
		meals.append(row)
		pairs += row.pairs
		triples += row.triples
		items += row.dishes
		base += (size-1)*gap
		if i+1<ids.size():
			base += 2.6 if phase==floori(float((i+1)*phases)/ids.size()) else 3.5
	# 最后一桌准点出现。波与波之间留白，忙的时候同样的时间能到更多客人。
	var scale: float = stage.span/base
	for row in meals:
		row.start *= scale
	for batch in batches:
		for j in range(1,batch.size()):
			batch[j][0] *= scale
