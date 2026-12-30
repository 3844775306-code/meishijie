extends Node
## 官方签名的主线调整。进入关卡选择时锁定，在回到主菜单时还原其它模式使用的内置关卡。
const Book = preload("res://core/campaign/chapters.gd")
const Plan = preload("res://core/campaign/floor_plan.gd")
const METRICS := {"wins":"通关","fast":"快单","stars":"获得星星","perfect":"三星通关","served":"完成订单"}
var data := {}
var revision := 0
var pending := {}
var status := ""
var totals := {}
var active := false
signal changed

func _ready():
	var f = ConfigFile.new()
	if f.load(SaveManager.data_root+"festival.cfg")==OK:
		totals = f.get_value("live","counts",{})
	for ext in ["live-book.json","live-book.next"]:
		var path = SaveManager.data_root+ext
		if FileAccess.file_exists(path):
			accept(JSON.parse_string(FileAccess.get_file_as_string(path)),true)

func reset():
	if active:
		Book.STAGES = Book.ORIGINAL.duplicate(true)
		Book.MAPS = Book.BUILTIN.duplicate(true)
		active = false

func activate() -> bool:
	reset()
	active = true
	if data.is_empty(): return true
	var layouts := {}
	for m in data.layouts:
		layouts[m.id] = m
		if m.id!=m.base:
			var base = template(m.base)
			Book.MAPS[m.id] = {"title":m.title,"line":"街坊新图 · "+Book.BUILTIN[base.map].title,"cover":Book.BUILTIN[base.map].cover}
	for row in data.levels:
		var spec = template(row.base).duplicate(true)
		var added = row.id!=row.base
		if added:
			spec.id = row.id
			spec.chapter = row.layout
			spec.learn = "根据窗口位置摆好厨具，留意客流预警"
			spec.erase("second_at")
		for field in ["title","orders","seconds","patience","span","menu"]:
			spec[field] = row[field]
		spec.stock = template(row.base).menu
		spec.weights = row.weights
		spec.pair_rate = int(row.pair)
		spec.trio_rate = int(row.trio)
		if row.goal!="original":
			spec.goal = row.goal
			spec.count = int(row.target) if row.goal=="fast" else 1
			spec.task = ("完成 %d 单快单"%spec.count) if row.goal=="fast" else ("全程不烧焦" if row.goal=="golden" else "全程不丢弃")
		if added:
			Book.STAGES.append(spec)
		else:
			Book.STAGES[builtin_index(row.id)] = spec
	for i in Book.STAGES.size():
		var spec = Book.STAGES[i]
		for field in ["orders","seconds","patience","span"]:
			spec[field] = int(spec[field])
		var balance = data.balance
		spec.patience = maxi(5,roundi(spec.patience*balance.patience/100.0))
		spec.bonus_time = int(balance.bonus)
		spec.pressure = int(balance.pressure)
		var key = spec.get("chapter",spec.id)
		if layouts.has(key):
			spec.edits = layouts[key].edits
			for phase in spec.phases.size():
				var plan = Plan.new()
				plan.setup(i,phase,Plan.defaults(i))
				if plan.verify():
					reset()
					return false
	return true

func builtin_index(id):
	for i in Book.ORIGINAL.size():
		if Book.ORIGINAL[i].id==id: return i
	return -1

func template(id):
	return Book.ORIGINAL[builtin_index(id)]

func accept(envelope,cached:=false) -> bool:
	if not envelope is Dictionary or not envelope.get("body") is String or not envelope.get("signature") is String: return false
	var key = CryptoKey.new()
	if key.load_from_string(RunMode.releases.PUBLIC_KEY,true)!=OK: return false
	if not Crypto.new().verify(HashingContext.HASH_SHA256,envelope.body.sha256_buffer(),Marshalls.base64_to_raw(envelope.signature),key): return false
	var m = JSON.parse_string(envelope.body)
	if not m is Dictionary or m.get("project")!="wok-book-1" or m.revision<revision: return false
	if not cached and absf(Time.get_unix_time_from_system()-m.issued)>86400: return false
	if revision==m.revision and not data.is_empty(): return true
	if active:
		pending = envelope
		return true
	var before = data
	data = m.data
	if not activate():
		data = before
		return false
	reset()
	revision = int(m.revision)
	if not cached:
		var path = SaveManager.data_root+"live-book."
		var f = FileAccess.open(path+"next",FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(envelope))
			f.close()
			DirAccess.rename_absolute(ProjectSettings.globalize_path(path+"next"),ProjectSettings.globalize_path(path+"json"))
	changed.emit()
	return true

func refresh():
	var u = RunMode.releases
	if pending:
		var message = pending
		pending = {}
		accept(message)
	if u.local() or u.platform=="Web" or u.blocked: return
	var req = u._request_node()
	if not req: return
	req.timeout = 8
	req.body_size_limit = 524288
	status = "正在同步活动"
	var ok := false
	if req.request(RunMode.cloud.SHANGHAI+"/updates/book/"+u.code)==OK:
		var r = await req.request_completed
		if r[0]==HTTPRequest.RESULT_SUCCESS and r[1]==200:
			ok = accept(JSON.parse_string(r[3].get_string_from_utf8()))
	req.queue_free()
	status = "" if ok else "同步失败，沿用已验证内容"
	changed.emit()

func running(e) -> bool:
	var now = Time.get_unix_time_from_system()
	return now>=e.start and now<e.end

func progress(item) -> int:
	return int(totals.get("event_"+item.id if item.has("start") else item.metric,0))

func record(id,orders):
	var earned = {"wins":1,"served":orders.served,"fast":orders.fast,"perfect":int(orders.stars()==3),"stars":orders.stars()}
	for k in earned:
		totals[k] = int(totals.get(k,0))+earned[k]
	for event in data.get("events",[]):
		if running(event) and (not event.stage or event.stage==id):
			totals["event_"+event.id] = progress(event)+earned[event.metric]
	var f = ConfigFile.new()
	f.set_value("live","counts",totals)
	f.save(SaveManager.data_root+"festival.cfg")

func report():
	if RunMode.cloud.user.is_empty(): return "请先登录云端账号"
	var logs = RunMode.campaign.records
	var stars := 0
	for item in logs.values(): stars += int(item.stars)
	var medals := 0
	for b in data.get("badges",[]):
		if progress(b)>=b.target: medals+=1
	var r = await RunMode.cloud.street_request("journey_summary",{"cleared":logs.size(),"stars":stars,"wins":int(totals.get("wins",0)),"medals":medals,"revision":revision})
	return r.get("error","已同步本机主线摘要")
