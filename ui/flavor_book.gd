extends PanelContainer
const Ledger := preload("res://ui/ledger_style.gd")
var home
var book = RunMode.album
var f = RunMode.flavor
var list := VBoxContainer.new()
var status: Label
var busy := false
var section := 0
var tabs: Array[Button] = []
var gallery: Control

func open(menu, album := false) -> void:
	home = menu
	book.ensure()
	var col := VBoxContainer.new()
	add_child(col)
	var header = home._row(col)
	var heading = home._text(header,"我的收藏" if album else "百味人生",21,Ledger.INK)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	Ledger.heading(heading,Ledger.Art.MEDAL)
	home._action(header,"返回",home._close_overlay).size_flags_horizontal = SIZE_SHRINK_END
	var scroller: ScrollContainer = home._scroll(col)
	if album:
		var row := BoxContainer.new()
		for i in 3:
			tabs.append(home._action(row,["主厨","厨房","成就"][i],collection.bind(i)))
		col.remove_child(scroller)
		Ledger.split(col,row,scroller,95)
		gallery = preload("res://ui/chef_gallery.gd").new()
		scroller.get_parent().add_child(gallery)
	list.add_theme_constant_override("separation",8)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroller.add_child(list)
	status = home._text(col,"",14,Ledger.DIM)
	Ledger.status(status)
	home._popup_with(self,Vector2(814,680))
	if album:
		collection(0)
	else:
		draw_run()

func clear_list() -> void:
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	list.get_parent().scroll_vertical = 0

func text(s: String) -> void:
	home._text(list,s,16,Ledger.INK)

func draw_run() -> void:
	clear_list()
	status.text = "整批营业额不足才扣 1 心 · 天赋分红另算"
	if f.state.is_empty() or f.state.life<=0:
		if not f.state.is_empty():
			text("本轮止步第 %d 天   累计 ¥%d" % [f.day(),f.state.total])
		text("每天任选一间厨房，整批营业额达标后挑一项天赋。分红只进账本。")
		text("每轮初始 3 心。按天独立保存，营业中离开会重开当天。")
		home._action(list,"开一家新店",fresh,true)
		return
	text("第 %d 天   ·   剩余 %d 心   ·   累计 ¥%d" % [f.day(),f.state.life,f.state.total])
	if f.state.offers:
		text("交齐 %d 单 · 快单 %d · 收入 ¥%d" % [f.state.last.get("done",0),f.state.last.get("fast",0),f.state.last.earned])
		if f.day()==15:
			text("美食节通关！下一天起进入无尽经营。")
		text("选择一项带到明天")
		if RunMode.cloud.user:
			_show_result()
		for index in f.state.offers:
			var i := int(index)
			if i<0:
				home._action(list,"已集齐 · 恢复一心",pick.bind(i))
				continue
			var entry = f.TALENTS[i]
			var row = home._row(list)
			home._action(row,entry[0],pick.bind(i),entry[2]>=2)
			var match_tip: String = f.pairing(i)
			home._text(row,"%s · %s\n%s" % [f.QUALITY[entry[2]],f.GROUPS[i/7],entry[1]]+("\n"+match_tip if match_tip else ""),15,Ledger.INK)
		return
	var ev = f.EVENTS[f.event()]
	if f.state.get("last",{}).get("pass",true)==false: text("失去 1 心 · 今天可重试或换一间厨房")
	text("%s · %s"%[ev[0],ev[1]])
	text("稳健 · "+f.route_text(false))
	text("加急 · "+f.route_text(true))
	text("加急多赚 25% 基础营业额，客人少等 2 秒。收入只记入账本。")
	var row = home._row(list)
	home._action(row,"稳健开张",launch.bind(false),true)
	home._action(row,"加急开张",launch.bind(true))
	if f.state.picks:
		for k in f.SETS.size():
			if f.paired(k): text("已点亮 · "+f.SETS[k][2]+" · "+f.SETS[k][3])
		text("本轮天赋")
		for index in f.state.picks:
			var t = f.TALENTS[int(index)]
			text("%s  ·  %s" % [t[0],t[1]])
	status.text = "每日单局取最高分，不影响赛季段位" if RunMode.cloud.user else "离线经营 · 登录后可参加百味榜"

func _show_result() -> void:
	while RunMode.cloud.busy:
		await get_tree().process_frame
	if f.state.offers and RunMode.cloud.notice:
		status.text = RunMode.cloud.notice

func fresh() -> void:
	f.fresh()
	draw_run()

func pick(i: int) -> void:
	f.choose(i)
	book.advance_metric(9,f.state.picks.size())
	book.save()
	draw_run()

func launch(risk: bool) -> void:
	if busy:
		return
	busy = true
	f.state.risk = risk
	f.save()
	var session := {}
	if RunMode.cloud.busy:
		status.text = "正在同步，请稍后再试"
		busy = false
		return
	if RunMode.cloud.user and not has_meta("offline"):
		status.text = "准备挑战…"
		session = await RunMode.cloud.street_request("start",{"mode":"flavor","stage":f.stage_index(risk)})
		if session.has("error"):
			status.text = str(session.error)+" · 再点一次离线开张"
			busy = false
			set_meta("offline",true)
			return
	home._launch_street("flavor",session)

func collection(which: int) -> void:
	section = which
	for i in tabs.size(): Ledger.tab(tabs[i],i==which)
	clear_list()
	status.text = "已收集 %d / 50 项成就   ·   装扮不影响成绩" % book.count()
	gallery.visible = which==0
	list.get_parent().visible = which!=0
	if which==0:
		status.text = "已收集 %d / 50 项成就　·　角标为解锁所需成就数" % book.count()
		gallery.show_equipped()
		return
	if which==2:
		for i in book.GOALS.size():
			var g = book.GOALS[i]
			text("%s    %d" % [g[1],book.amount(i)])
			for j in 5:
				var target := int(g[2][j])
				home._text(list,("★ " if book.amount(i)>=target else "☆ ")+str(g[3][j])+"    ·    "+str(target),15,UIStyle.PRICE if book.amount(i)>=target else Ledger.DIM)
		return
	for i in book.FLOORS.size():
		var row = home._row(list)
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		icon.custom_minimum_size = Vector2(86,72)
		icon.texture = load("res://assets/textures/clay/floor_ch%d.png" % [1,1,6,3,7][i])
		row.add_child(icon)
		var selected: bool = int(book.data.floor)==i
		var locked: bool = book.count()<i*3
		var caption := str(book.FLOORS[i])+(" · 已选" if selected else (" · %d 成就" % (i*3) if locked else ""))
		var button = home._action(row,caption,wear.bind("floor",i),selected)
		button.disabled = locked

func wear(key: String,i: int) -> void:
	book.equip(key,i)
	collection(section)
