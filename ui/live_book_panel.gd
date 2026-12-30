extends PanelContainer

const Ledger = preload("res://ui/ledger_style.gd")
var live
var book: Label
var foot: Label
var prev: Button
var next: Button
var page := 0
var send: Button

func show_in(menu):
	live = RunMode.live_book
	var box = VBoxContainer.new()
	add_child(box)
	box.add_theme_constant_override("separation",8)
	Ledger.heading(menu._text(box,"街坊活动与成就",22,Ledger.INK),Ledger.Art.MEDAL)
	var content = menu._scroll(box)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.size_flags_vertical = SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(body)
	book = menu._text(body,"",18,Ledger.INK)
	book.add_theme_stylebox_override("normal",Ledger.row_card(false,12))
	book.add_theme_constant_override("line_spacing",6)
	book.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	book.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	book.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	book.size_flags_vertical = Control.SIZE_EXPAND_FILL
	foot = menu._text(box,"",15,Ledger.INK)
	Ledger.status(foot)
	var row = menu._row(box)
	prev = menu._action(row,"上一页",turn.bind(-1))
	next = menu._action(row,"下一页",turn.bind(1))
	send = menu._action(row,"同步摘要",confirm_report)
	send.visible = not OS.has_feature("web")
	menu._action(row,"返回",menu._close_overlay,true)
	live.changed.connect(refresh)
	refresh()
	menu._popup_with(self,Vector2(740,432))

func turn(delta):
	page += delta
	refresh()

func confirm_report():
	if send.text!="确认同步":
		foot.text = "仅上传本机通关数、星数、胜场、成就数及内容版本到当前账号"
		send.text = "确认同步"
		return
	send.disabled = true
	foot.text = await live.report()
	send.text = "同步摘要"
	send.disabled = false

func refresh():
	book.get_parent().get_parent().scroll_vertical = 0
	var cards = []
	for e in live.data.get("events",[]):
		var now = Time.get_unix_time_from_system()
		if now>=e.end and live.progress(e)<e.target: continue
		var start = Time.get_datetime_string_from_unix_time(int(e.start)+28800,true).substr(5,11)
		var end = Time.get_datetime_string_from_unix_time(int(e.end)+28800,true).substr(5,11)
		var where := "任意主线关卡"
		if e.stage:
			for r in live.data.levels+live.Book.ORIGINAL:
				if r.id==e.stage:
					where = r.title
					break
		cards.append(("限时活动" if live.running(e) else ("预告" if now<e.start else "已结束"))+" · "+e.title+"\n北京时间 "+start+" 至 "+end+"\n"+where+" · "+line(e))
	for e in live.data.get("badges",[]):
		cards.append("主线成就 · "+e.title+"\n"+line(e))
	var total = maxi(1,cards.size())
	page = clampi(page,0,total-1)
	book.text = "暂无新活动和成就\n主线胜场 %d  ·  快单 %d"%[live.totals.get("wins",0),live.totals.get("fast",0)] if cards.is_empty() else cards[page]
	prev.disabled = page==0
	next.disabled = page+1>=total
	foot.text = "%d / %d   仅统计升级后主线通关局   %s"%[page+1,total,live.status]
	send.text = "同步摘要"

func line(e):
	var n = live.progress(e)
	return "%s  %d / %d   %s"%[live.METRICS[e.metric],mini(n,int(e.target)),e.target,"★ 已获得徽章" if n>=e.target else "进行中"]
