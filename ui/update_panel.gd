extends PanelContainer
const Ledger := preload("res://ui/ledger_style.gd")
var title: Label
var info: Label
var note: Label
var status: Label
var progress: ProgressBar
var action: Button
var check_button: Button
var later: Button
var updates
var code_button: Button
var next_page: Button
var pages: Array[String] = []
var page := 0


func show_in(menu) -> void:
	updates = RunMode.releases
	var box := VBoxContainer.new()
	add_child(box)
	box.add_theme_constant_override("separation",8)
	title = menu._text(box,"版本更新",23,Ledger.INK)
	Ledger.heading(title,Ledger.Art.COMPASS)
	info = menu._text(box,"",16,Ledger.INK)
	Ledger.status(info)
	note = menu._text(box,"",17,Ledger.INK)
	note.size_flags_vertical = Control.SIZE_EXPAND_FILL
	note.clip_text = true
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	note.add_theme_stylebox_override("normal",Ledger.row_card(false,8))
	var line = menu._row(box)
	status = menu._text(line,"",16,Ledger.INK)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_page = menu._action(line,"下一页",_next)
	next_page.size_flags_horizontal = Control.SIZE_SHRINK_END
	progress = ProgressBar.new()
	progress.custom_minimum_size.y = 18
	box.add_child(progress)
	UIStyle.paint_bar(progress,Ledger.Art.TEAL)
	var row = menu._row(box)
	check_button = menu._action(row,"检查更新",_retry)
	code_button = menu._action(row,"测试码",_code)
	action = menu._action(row,"立即更新",_install,true)
	later = menu._action(row,"返回",menu._close_overlay)
	updates.changed.connect(refresh)
	refresh()
	menu._popup_with(self,Vector2(690,424))


func _retry() -> void:
	await updates.check(true)
	if not updates.blocked: RunMode.cloud.restore()


func _code() -> void:
	DisplayServer.clipboard_set(updates.code)
	status.text = "本机测试码已复制，供指定设备试用"


func _next() -> void:
	page = (page+1)%pages.size()
	note.text = pages[page]
	next_page.text = "下页 %d/%d"%[page+1,pages.size()]


func _install() -> void:
	if updates.saved:
		OS.shell_open(updates.saved)
	else:
		updates.download()


func refresh() -> void:
	var m: Dictionary = updates.policy
	var web: bool = updates.platform=="Web"
	title.text = "街坊公告" if not updates.newer() else ("新版本试用" if m.trial else "发现新版本")
	info.text = "%s   ·   %s"%[updates.platform,updates.VERSION]
	if updates.newer():
		info.text += "   →   "+m.version
		if not web: info.text += "   %.1f MB"%(m.size/1048576.0)
	pages.clear()
	var body := (str(m.get("notice",""))+"  "+str(m.get("notes",""))).strip_edges().replace("\n"," ")
	if not body: body = "暂无新公告"
	for i in range(0,body.length(),54):
		pages.append(body.substr(i,54))
	page = -1
	_next()
	next_page.visible = pages.size()>1
	status.text = updates.status
	check_button.disabled = updates.busy
	code_button.visible = not web and not updates.local()
	action.visible = updates.newer()
	action.disabled = updates.busy
	action.text = "刷新" if web else ("打开目录" if updates.saved else ("安装" if updates.status.contains("安装") else "立即更新"))
	later.text = "单机继续" if updates.blocked and not web else ("稍后" if updates.newer() else "返回")
	progress.visible = updates.downloading!=null


func _process(_delta: float) -> void:
	if updates and updates.downloading:
		progress.value = updates.downloading.get_downloaded_bytes()*100.0/updates.policy.size
