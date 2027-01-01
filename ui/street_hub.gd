extends PanelContainer

const Ledger := preload("res://ui/ledger_style.gd")
const FACES := ["薯条","汉堡","奶茶","甜筒"]
const ICONS := ["fries","burger","milk_tea","ice_cream"]
var cloud = RunMode.cloud
var menu
var list := VBoxContainer.new()
var status: Label
var scroll: ScrollContainer
var gallery := 0
var page := 0
var busy := false
var tabs := []
var mail_address := ""
var resend_after := 0

func show_in(owner_menu) -> void:
	menu = owner_menu
	var col := VBoxContainer.new()
	add_child(col)
	var top = menu._row(col)
	var heading = menu._text(top,"竞技大厅",21,Ledger.INK)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	Ledger.heading(heading,Ledger.Art.MEDAL)
	menu._action(top,"返回",menu._close_overlay).size_flags_horizontal = SIZE_SHRINK_END
	var row := BoxContainer.new()
	for name_text in ["挑战","榜单","店主","云档","竞技","地图"]:
		tabs.append(menu._action(row,name_text,draw_page.bind(tabs.size())))
	scroll = menu._scroll(col)
	col.remove_child(scroll)
	Ledger.split(col,row,scroll,83)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",9)
	scroll.add_child(list)
	status = menu._text(col,"",14,Ledger.DIM)
	Ledger.status(status)
	menu._popup_with(self,Vector2(782,642))
	draw_page(0)
	while cloud.busy:
		await get_tree().process_frame
	if not busy and page == 0:
		draw_page(0)

func note(s: String) -> void:
	menu._text(list,s,16,Ledger.INK)

func entry(hint: String, hidden := false) -> LineEdit:
	var input := LineEdit.new()
	input.placeholder_text = hint
	Ledger.input_field(input)
	input.secret = hidden
	input.custom_minimum_size.y = 46
	input.max_length = 128
	if hidden:
		input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD
	list.add_child(input)
	return input

func draw_page(which: int) -> void:
	if busy:
		return
	if page==4 and which!=4:
		RunMode.arena.close_panel(self)
	page = which
	for i in tabs.size():
		Ledger.tab(tabs[i],page==i)
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	scroll.scroll_vertical = 0
	status.text = "正在恢复登录…" if cloud.busy else ("游客 · 进度留在本机" if cloud.user.is_empty() else "店主 · " + str(cloud.user.nick))
	if cloud.notice and not cloud.busy:
		status.text = cloud.notice
	if page == 5:
		if RunMode.campaign.has_mode(6):
			_gallery()
		else:
			note("通过主线第 6 关后，可以在这里自由练习 12 张经营地图。")
	elif page == 0:
		menu._action(list,"奇趣厨房   ·   12 张地图自由练习",draw_page.bind(5),true)
		if not RunMode.campaign.has_mode(9):
			note("通过主线第 9 关后，开放每日挑战和无尽晚高峰。")
			note("账号、排行榜和云档可直接从上方查看。" if not OS.has_feature("web") else "网页版支持离线练习。")
			return
		var rules = preload("res://core/street_round.gd")
		var day: int = rules.today()
		var theme: Array = rules.THEMES[day%rules.THEMES.size()]
		note("每日挑战 · %s · %s · 本机最佳 ¥%d\n%s，按营业额排名。"%[rules.daily_difficulty(day),theme[0],rules.daily_best(day),theme[1]])
		_starts("daily")
		note("无尽晚高峰 · 每轮 20 单\n每轮四波，逐轮提速。营业额不足才结束，快单和连击可追回差额。")
		_starts("rush")
		note("跑单和错单会中断连击。练习不写入生涯。登录后可冲榜。")
	elif OS.has_feature("web"):
		note("网页版支持离线挑战。云档和排行榜请使用原生客户端。")
	elif cloud.busy:
		note("登录完成后请重新点选。")
	elif cloud.user.is_empty():
		note("用邮箱登录或创建账号。本机存档由你选择上传。")
		note("登录后可验证邮箱。请使用独立密码。")
		var email := entry("邮箱")
		email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
		var password := entry("密码，至少 8 位",true)
		var keep := CheckBox.new()
		keep.text = "在私人设备记住登录（本地保存会话）"
		keep.add_theme_color_override("font_color",Ledger.INK)
		list.add_child(keep)
		var row = menu._row(list)
		for create in [false,true]:
			menu._action(row,"注册" if create else "登录",_login.bind(email,password,create,keep))
		menu._action(list,"忘记密码",func(): _mail(false,email.text))
	elif page == 4:
		if RunMode.campaign.has_mode(6):
			RunMode.arena.open(self)
		else:
			note("通过主线第 6 关后开放好友房和竞技匹配。")
	elif page == 1:
		var row = menu._row(list)
		menu._action(row,"今日厨神",_rank.bind("daily"))
		menu._action(row,"本周晚高峰",_rank.bind("rush"))
		var season = menu._row(list)
		menu._action(season,"百味榜",_rank.bind("flavor"))
		menu._action(season,"赛季段位",_rank.bind("season"))
		note("北京时间零点换榜，晚高峰每周一更新。每人只保留最高分。")
	elif page == 2:
		var user: Dictionary = cloud.user
		note("%s  ·  %s    最佳送达 %d 单\n店主编号 %s" % [user.nick,_title(user.best),user.best,str(user.uid).left(8)])
		note("挑战勋章   %s 首次上榜    %s 送达 5 单    %s 送达 15 单" % [
			"★" if user.best>=1 else "☆","★" if user.best>=5 else "☆","★" if user.best>=15 else "☆"])
		note("昵称和头像将展示在榜单上，请勿用真实姓名或联系方式。")
		var nickname := entry("公开昵称")
		nickname.text = user.nick
		nickname.max_length = 12
		var faces := OptionButton.new()
		faces.custom_minimum_size.y = 52
		faces.add_theme_constant_override("icon_max_width",44)
		for i in ICONS.size():
			faces.add_icon_item(StationLibrary.find_item(StringName(ICONS[i])).icon,FACES[i])
		faces.selected = int(user.face)
		list.add_child(faces)
		menu._action(list,"保存名片",_profile.bind(nickname,faces))
		var security = menu._row(list)
		var verified: bool = user.get("verified",false)
		menu._action(security,"邮箱已验证" if verified else "验证邮箱",_mail.bind(true)).disabled = verified
		menu._action(security,"修改密码",_mail.bind(false)).disabled = not verified
		menu._action(list,"退出账号",_logout)
	else:
		note("手动同步 · 下载不会覆盖本机同名档。每档保留最近三次上传。")
		menu._action(list,"查看云端版本",_slots)
		for rec in SaveManager.playable_saves():
			note("本机 · %s  第 %d 天  ¥%d  %s" % [rec.store,rec.day,rec.money,rec.modified])
			var actions = menu._row(list)
			menu._action(actions,"上传此档",_push.bind(rec.id))
			var enabled: bool = cloud.automatic(rec.id)
			menu._action(actions,"停止自动备份" if enabled else "回菜单时备份",_auto.bind(rec.id,enabled))

func _title(best: int) -> String:
	return "金牌掌勺" if best>=15 else ("街坊熟手" if best>=5 else "新晋店主")

func _starts(kind: String) -> void:
	var row = menu._row(list)
	menu._action(row,"本机挑战",_start.bind(kind,false))
	if not cloud.user.is_empty():
		menu._action(row,"冲榜",_start.bind(kind,true),true)

func _start(kind: String, ranked: bool) -> void:
	if busy:
		return
	var home = menu
	busy = true
	status.text = "准备厨房…"
	var session := {"seed":preload("res://core/street_round.gd").today() if kind=="daily" else 0}
	if ranked:
		session = await cloud.street_request("start",{"mode":kind})
		if session.has("error"):
			status.text = session.error
			busy = false
			return
	home._launch_street(kind,session)

func _lock() -> bool:
	if busy or cloud.busy:
		return false
	status.text = "正在连接…"
	busy = true
	return true

func _ok(r: Dictionary) -> bool:
	busy = false
	status.text = r.get("error","已完成")
	return not r.has("error")

func _login(email, password, create, keep) -> void:
	if not _lock():
		return
	var address: String = email.text.strip_edges()
	var r = await cloud.login(address,password.text,create,keep.button_pressed)
	password.clear()
	if _ok(r):
		mail_address = address
		if create and not cloud.user.get("verified",false):
			draw_page(2)
			_mail(true,address)
			status.text = "注册成功 · 验证后可找回密码，也可以稍后验证"
			return
		draw_page(page)

func _profile(nickname,faces) -> void:
	if _lock() and _ok(await cloud.street_request("profile",{"nick":nickname.text,"face":faces.selected})):
		draw_page(2)
		status.text = "已保存名片"

func _logout() -> void:
	if not busy:
		mail_address = ""
		cloud.logout()
		draw_page(2)

func _rank(kind: String) -> void:
	if not _lock():
		return
	var r = await cloud.street_request("rank",{"mode":kind})
	if not _ok(r):
		return
	draw_page(1)
	note(str({"daily":"今日厨神","rush":"本周晚高峰","flavor":"百味单日榜","season":"月度赛季"}[kind]) + "  ·  前 100 名与附近名次")
	if kind=="season":
		note("每月 1 日换季。每日挑战和晚高峰各取当日最高分的 1/5，百味不计入。")
		note("我的段位 · %s   %d 分" % [RunMode.album.tier(int(r.get("points",0))),r.get("points",0)])
	if r.rows.is_empty():
		note("还没有成绩，来抢第一名吧！")
	for line in r.rows:
		var row = menu._row(list)
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = Vector2(42,42)
		icon.texture = StationLibrary.find_item(StringName(ICONS[int(line.face)])).icon
		row.add_child(icon)
		var detail := RunMode.album.tier(int(line.score)) if kind=="season" else "送达 %d 单" % line.served
		menu._text(row,"#%d   %s   %d 分   %s" % [line.pos,line.nick,line.score,detail],16,Ledger.INK)
		if line.mine:
			status.text = "我的名次  #%d    %d 分" % [line.pos,line.score]

func _auto(id: String, enabled: bool) -> void:
	if busy:
		return
	cloud.automatic(id,0 if enabled else 1)
	draw_page(3)
	status.text = "已关闭" if enabled else "此档回主菜单时自动上传"

func _push(id: String) -> void:
	if _lock() and _ok(await cloud.upload(id)):
		status.text = "已备份至云端"

func _slots() -> void:
	if not _lock():
		return
	var r = await cloud.street_request("list")
	if not _ok(r):
		return
	draw_page(3)
	var i := 2
	if r.slots.is_empty():
		status.text = "云端还没有存档"
	for rec in r.slots:
		note("云端 · %s   第 %s 天   ¥%s" % [rec.slot,rec.day,rec.money])
		list.move_child(list.get_child(-1),i)
		var row = menu._row(list)
		list.move_child(row,i+1)
		i += 2
		for j in int(rec.total):
			menu._action(row,["取最新","前一版","前两版"][j],_pull.bind(rec.slot,j))

func _pull(id: String,index: int) -> void:
	if _lock() and _ok(await cloud.download(id,index)):
		menu._build_buttons()
		menu._card.hide()
		status.text = "已存到本机，返回后从继续营业选择"

func _mail(verify: bool, initial := "") -> void:
	if busy: return
	scroll.scroll_vertical = 0
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	note("验证注册邮箱，便于日后找回密码" if verify else "用已验证的邮箱重置密码")
	var address := entry("注册邮箱")
	address.text = initial if initial else mail_address
	address.max_length = 254
	address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	var pin := entry("6 位验证码，5 分钟内有效")
	pin.max_length = 6
	pin.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	var password = null if verify else entry("新密码，至少 10 位",true)
	var repeat = null if verify else entry("再次输入新密码",true)
	var row = menu._row(list)
	var send: Button = menu._action(row,"获取验证码",_deliver.bind("send",address,pin,password,repeat))
	menu._action(row,"确认验证" if verify else "重置密码",_deliver.bind("confirm",address,pin,password,repeat),true)
	menu._action(row,"稍后验证" if verify else "返回",draw_page.bind(2))
	var timer := Timer.new()
	send.add_child(timer)
	var update := func():
		var left := ceili((resend_after-Time.get_ticks_msec())/1000.0)
		send.disabled = left>0 or busy
		send.text = "%d 秒后重发" % left if left>0 else "获取验证码"
	timer.timeout.connect(update)
	update.call()
	timer.start(0.25)

func _deliver(op: String,address,pin,password,repeat) -> void:
	if not address.text.strip_edges().contains("@"):
		status.text = "请填写注册邮箱"
		return
	if op=="confirm" and (pin.text.length()!=6 or not pin.text.is_valid_int()):
		status.text = "请输入邮件中的 6 位验证码"
		return
	if op=="confirm" and password and (password.text!=repeat.text or password.text.length()<10 or password.text.to_utf8_buffer().size()>72):
		status.text = "两次密码需一致，至少 10 个字符，最多 72 字节"
		return
	if not _lock(): return
	var payload := {"email":address.text,"action":op,"purpose":"reset" if password else "verify"}
	if op=="confirm":
		payload.code = pin.text
		if password: payload.password = password.text
	var answer = await cloud._post("mail",payload,"" if password else cloud.token)
	if not _ok(answer) or not answer.get("ok",false): return
	if op=="send":
		resend_after = Time.get_ticks_msec()+60000
		status.text = "符合条件的邮箱将收到验证码，请同时检查垃圾邮件"
		pin.grab_focus()
		return
	var changed := password!=null
	if changed:
		mail_address = ""
		cloud.logout()
	else:
		cloud.user.verified = true
		mail_address = address.text.strip_edges()
	draw_page(2)
	status.text = "密码已修改，请重新登录" if changed else "邮箱已验证"

func _gallery() -> void:
	var arena = RunMode.arena
	var nav = menu._row(list)
	menu._action(nav,"上一组",_turn.bind(-1))
	menu._action(nav,"第 %d / 4 组"%(gallery+1) if cloud.user.is_empty() else "恢复轮换 · %d / 4"%(gallery+1),_choose.bind(-1)).disabled = cloud.user.is_empty()
	menu._action(nav,"下一组",_turn.bind(1))
	for i in range(gallery*3,gallery*3+3):
		var spec: Dictionary = KitchenPlan.journeys[i]
		var row = menu._row(list)
		var cover := TextureRect.new()
		var tex := AtlasTexture.new()
		tex.atlas = preload("res://assets/textures/voyages.png")
		tex.region = Rect2(i%4*384+4,floori(i/4.0)*341+5,376,330)
		cover.texture = tex
		cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		cover.custom_minimum_size = Vector2(115,98)
		row.add_child(cover)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		menu._text(info,spec.title+"  ·  "+spec.hint,15,Ledger.INK)
		var actions = menu._row(info)
		menu._action(actions,"练习",menu._launch_street.bind("tour",{"map":i,"seed":7}))
		menu._action(actions,"选波",_drills.bind(i))
		if not cloud.user.is_empty(): menu._action(actions,"已选 ✓" if arena.choice==i else "联机选用",_choose.bind(i),arena.choice==i)

func _drills(i: int) -> void:
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	scroll.scroll_vertical = 0
	note(KitchenPlan.journeys[i].title+" · 单波练习，失误后仍可继续")
	for m in 4:
		var plan = RunMode.challenge
		menu._action(list,"%s · %d 单"%[plan.MEALS[m],plan.START[m+1]-plan.START[m]],menu._launch_street.bind("tour",{"map":i,"seed":7,"drill":m}))
	menu._action(list,"返回",draw_page.bind(5))


func _turn(delta: int) -> void:
	gallery = posmod(gallery+delta,4)
	draw_page(5)

func _choose(i: int) -> void:
	RunMode.arena.choice = i
	draw_page(4)
