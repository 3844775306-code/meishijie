extends Node

const SKILLS := ["冰封耐心","旺火快炒","加塞两单","蒸汽","护盾","土豆雨","三单双倍","清洁","已格挡"]
const PINGS := ["我来！","请支援","做得好！","加油！"]
var ws: WebSocketPeer
var authed := false
var sent := false
var connecting := false
var retry := 0
var offline := 0
var panel
var lobby := {}
var choice := -1
var kind := ""
var side := 0
var names := []
var code := ""
var queued := false
var invite := {}
var page := 0
var allow := false
var active := false
var result := {}
var frame := []
var tickets := []
var seen := {}
var clock := -3000
var skill := 0
var cooldown := 0
var freeze_until := 0
var fast_until := 0
var potato_until := 0
var steam_until := 0
var wrong := 0
var last_pos := 0
var lead := 0
var last_call := false
var btn: Button
var steam: ColorRect
var playback := []
var play_at := 0
var view: Label
var watching := false
var rain: Control
var markers := []
var ping_index := 0
var waiting := false

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	EventBus.station_burnt.connect(func():
		if active and kind!="coop": send("burn"))

func open(h) -> void:
	panel = h
	if not h.tree_exiting.is_connected(close_panel.bind(h)):
		h.tree_exiting.connect(close_panel.bind(h))
	if authed:
		send("lobby")
		draw()
	else:
		h.note("正在连接竞技大厅…")
		connect_live()

func close_panel(h) -> void:
	if panel==h:
		panel = null
		if not kind:
			leave()

func connect_live() -> void:
	if connecting or ws or authed:
		return
	connecting = true
	var cloud = RunMode.cloud
	var profile = await cloud.street_request("me")
	connecting = false
	if not profile.has("uid") or cloud.token.is_empty():
		retry = Time.get_ticks_msec()+3000
		message("登录失效，请重新登录")
		return
	ws = WebSocketPeer.new()
	ws.outbound_buffer_size = 262144
	ws.inbound_buffer_size = 524288
	var err: int
	if cloud.endpoint==cloud.SHANGHAI:
		var cert := X509Certificate.new()
		cert.load_from_string(cloud.PUBLIC_CERT)
		err = ws.connect_to_url("wss://139.224.40.126/street/live",TLSOptions.client(cert,"rooms.cr.internal"))
	else:
		err = ws.connect_to_url("ws://127.0.0.1:17360")
	if err!=OK:
		ws = null
		retry = Time.get_ticks_msec()+3000

func disconnect_live() -> void:
	leave()
	if ws: ws.close()
	ws = null
	authed = false
	sent = false
	lobby = {}
	invite = {}
	offline = 0

func send(op: String,args: Dictionary={}) -> void:
	if ws and authed and ws.get_ready_state()==WebSocketPeer.STATE_OPEN:
		args.op = op
		ws.send_text(JSON.stringify(args))

func leave() -> void:
	if queued or code or kind or watching or waiting:
		send("leave")
	watching = false
	waiting = false
	playback.clear()
	active = false
	kind = ""
	code = ""
	queued = false
	allow = false
	tickets.clear()
	seen.clear()
	offline = 0

func _process(_d: float) -> void:
	var now := Time.get_ticks_msec()
	if not playback.is_empty() and now>=play_at and is_instance_valid(view):
		show_frame(playback.pop_front())
		play_at = now+250
	if offline and now-offline>21000:
		offline = 0
		ended({"played":false})
	if not ws:
		if offline and now>=retry: connect_live()
		return
	ws.poll()
	if ws.get_ready_state()==WebSocketPeer.STATE_CLOSED:
		var reason := ws.get_close_code()
		ws = null
		authed = false
		sent = false
		retry = now+1500
		if (kind or code or queued or waiting) and not offline: offline = now
		message("账号已在线" if reason==4002 else ("掉线重连中…" if offline else "连接关闭，请重新点竞技"))
		return
	if ws.get_ready_state()!=WebSocketPeer.STATE_OPEN:
		return
	if not sent:
		ws.send_text(JSON.stringify({"token":RunMode.cloud.token,"v":8}))
		sent = true
	while ws and ws.get_available_packet_count():
		var m = JSON.parse_string(ws.get_packet().get_string_from_utf8())
		if m is Dictionary: receive(m)

func message(s: String) -> void:
	if is_instance_valid(panel): panel.status.text = s
	else: EventBus.toast.emit(s)

func receive(m: Dictionary) -> void:
	match m.op:
		"auth":
			authed = true
			offline = 0
			if kind and not m.resume: ended({"played":false})
			elif not kind and not code and m.resume: send("leave")
			elif not m.resume:
				waiting = false
				queued = false
				code = ""
		"lobby":
			lobby = m
			if not watching and not kind:
				if is_instance_valid(panel) and panel.get_viewport().gui_get_focus_owner() is LineEdit:
					return
				draw()
		"note":
			waiting = false
			message(m.text)
		"invite":
			invite = m
			message(m.nick+" 邀请你进房")
			draw()
		"room":
			code = m.code
			draw()
		"queue":
			queued = true
			draw()
		"launch": launch(m)
		"go":
			if kind=="coop" and side==0: get_tree().change_scene_to_packed(Net.kitchen_scene)
			active = true
		"relay": Net.receive(m.a)
		"resume":
			for k in m.tickets: enqueue(int(k))
			if Net.relay and Net.is_host(): Net.sync_state(2)
		"ticket": enqueue(int(m.id))
		"ping": message(PINGS[int(m.i)])
		"effect": effect(int(m.s),int(m.target))
		"score":
			clock = int(m.t)
			frame = m.f
			skill = int(m.skill)
			cooldown = ceili(m.cd/1000.0)
		"end": ended(m)
		"view","replay":
			names = m.names
			if m.op=="replay":
				playback = m.frames
				play_at = 0
			else: show_frame(m.f)

func launch(m: Dictionary) -> void:
	if not is_instance_valid(panel) or not (waiting or code or queued):
		send("leave")
		return
	kind = m.kind
	side = int(m.side)
	names = m.names
	if int(m.get("map",-1))>=0: KitchenPlan.voyage(int(m.map))
	result = {}
	frame = []
	clock = -3000
	wrong = 0
	last_pos = 0
	lead = 0
	last_call = false
	freeze_until = 0
	fast_until = 0
	steam_until = 0
	potato_until = 0
	if allow: send("allow",{"yes":true})
	var menu = panel.menu
	if not await menu._prepare_room() or not kind:
		leave()
		return
	if kind=="coop":
		Net.leave_room()
		Net.relay = true
		Net.mode = Net.Mode.HOST if side==0 else Net.Mode.CLIENT
		Net.set_process(true)
		if int(m.get("map",-1))>=0:
			RunMode.challenge.begin("tour",m)
			if side==1: Net.state_synced.connect(menu._enter_game,CONNECT_ONE_SHOT)
		elif side==0:
			SaveManager.new_run("net")
			if not SaveManager.has_save():
				Net.leave_room()
				menu._popup("无法建档","请检查可用空间后重试。",[])
				return
		else:
			SaveManager.current_id = ""
			Net.state_synced.connect(menu._enter_game,CONNECT_ONE_SHOT)
		send("ready")
	else:
		RunMode.challenge.begin("arena",m)
		menu._enter_game()

func ended(m: Dictionary) -> void:
	result = m
	active = false
	if Net.relay:
		Net.relay = false
		if Net.is_client():
			Net._on_server_gone()
		else:
			Net._on_peer_disconnected(2)
			message("队友离开，可继续经营")
	elif kind and RunMode.challenge.mode=="arena":
		var game = get_tree().current_scene
		if game and game.has_method("_end_day"):
			if game.pause_menu and game.pause_menu.visible: game.pause_menu.close()
			game._end_day()
			return
	leave()
	draw()
	message("房间已关闭或匹配超时")

func frozen() -> bool:
	return active and kind=="brawl" and clock<freeze_until and clock>=0

func speed() -> float:
	return 1.8 if active and kind=="brawl" and clock<fast_until and clock>=0 else 1.0

func effect(s: int,target: int) -> void:
	message(("我方 · " if target==side else "对方 · ")+SKILLS[s])
	if target!=side: return
	match s:
		0: freeze_until = clock+5000
		1: fast_until = clock+8000
		3: steam_until = clock+3500
		5:
			potato_until = clock+4000
			if is_instance_valid(rain) and not Settings.low_motion:
				rain.show()
				for i in 12:
					var chip := TextureRect.new()
					chip.texture = preload("res://assets/textures/item_potato.png")
					chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
					chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
					chip.size = Vector2(56,56)
					chip.position = Vector2(rain.size.x*(i+0.5)/12,-60)
					rain.add_child(chip)
					var tween := chip.create_tween()
					tween.tween_interval((i*5%12)*0.15)
					tween.tween_property(chip,"position:y",rain.size.y,2.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
					tween.tween_callback(chip.queue_free)
		7:
			steam_until = 0
			potato_until = 0
			var game = get_tree().current_scene
			if game and game.has_node("Stations"):
				for st in game.get_node("Stations").get_children():
					if st is Station and st.slot and st.slot.id==&"burnt": st._clear_slot()
			if GameState.hand and GameState.hand.id in [&"burnt",&"waste"]: GameState.clear_hand()

func tick(game,round_data) -> void:
	if not is_instance_valid(btn):
		btn = game.hud._top_button("Skill",PINGS[ping_index],Vector2(20,136),Vector2(158,48),use_skill)
		steam = ColorRect.new()
		steam.mouse_filter = Control.MOUSE_FILTER_IGNORE
		steam.color = Color(1,0.95,0.83,0.38)
		game.hud.get_node("Root").add_child(steam)
		steam.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		steam.hide()
		rain = Control.new()
		rain.mouse_filter = Control.MOUSE_FILTER_IGNORE
		steam.get_parent().add_child(rain)
		rain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		send("ready",{"chef":RunMode.album.equipped_chef()})
	if frame.is_empty() or clock<0:
		game.hud.set_special("等待对手 · %d" % ceili(-clock/1000.0))
		return
	var pl = game.get_node("Player")
	if kind=="brawl":
		btn.text = SKILLS[skill]+(" %ds"%cooldown if cooldown else "")
		btn.disabled = cooldown>0
		steam.visible = steam_until>clock
		rain.visible = potato_until>clock
		pl.speed = 215 if potato_until>clock else 330
	if clock>=last_pos:
		last_pos = clock+250
		send("pos",{"x":pl.position.x,"y":pl.position.y})
	while wrong<GameState.orders_wrong:
		wrong += 1
		send("wrong")
	round_data.elapsed = clock/1000.0
	if round_data.arena_version==8: round_data.preview(game)
	game.time_left = 120.0-round_data.elapsed
	game.refresh_clock()
	while tickets and game.orders.can_spawn():
		round_data.serial = tickets.pop_front()
		if round_data.serial<=20:
			if round_data.warned==round_data.serial-1: game.hud.set_forecast("")
			round_data.arena_serial = round_data.serial
			round_data.wave = round_data.meal_for(round_data.serial-1)
		game.orders.spawn()
		for it in GameState.ingredients(): GameState.stock[it.id] = 99
	var mine := int(frame[1+4*side])
	var rival := int(frame[5-4*side])
	var diff := signi(mine-rival)
	if diff!=lead and diff!=0: message("领先！" if diff>0 else "对手领先")
	lead = diff
	if clock>=110000 and not last_call:
		last_call = true
		message("最后 10 秒！")
	game.hud.set_special("我方 %d    ·    %s %d" % [mine,names[1-side],rival])

func use_skill() -> void:
	if kind=="brawl": send("skill")
	else:
		send("ping",{"i":ping_index})
		ping_index = (ping_index+1)%PINGS.size()
		btn.text = PINGS[ping_index]

func settle(game) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 155
	layer.process_mode = PROCESS_MODE_ALWAYS
	game.add_child(layer)
	var center := CenterContainer.new()
	layer.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var board := PanelContainer.new()
	center.add_child(board)
	var style := preload("res://ui/ledger_style.gd")
	style.board(board,26,true)
	var col := VBoxContainer.new()
	board.add_child(col)
	if result.get("played",false):
		var pair := HBoxContainer.new()
		pair.alignment = BoxContainer.ALIGNMENT_CENTER
		pair.add_theme_constant_override("separation",32)
		col.add_child(pair)
		for seat in [side,1-side]:
			var icon := TextureRect.new()
			var look := RunMode.album.equipped_chef() if seat == side else frame_chef(frame,seat)
			icon.texture = RunMode.album.chef_frame(look,13 if result.win == seat else 10)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.custom_minimum_size = Vector2(84,105)
			pair.add_child(icon)
	var label := Label.new()
	col.add_child(label)
	style.heading(label)
	label.text = "对局中断"
	if result.get("played",false):
		label.text = ("平局" if result.win<0 else ("胜利" if result.win==side else "惜败"))
		label.text += "   %d ∶ %d\n排位 %d   周末杯 %d" % [result.scores[side],result.scores[1-side],result.rating,result.cup]
		if result.quit: label.text += "\n对方离开"
	var back := Button.new()
	col.add_child(back)
	style.button(back,true)
	back.text = "回主菜单"
	back.pressed.connect(game._back_to_menu)
	game.get_tree().paused = true

# 前九列仍为旧战报的时间、分数、位置、待做数；末两列按原始座次排列。
func frame_chef(f: Array, seat: int) -> int:
	return RunMode.album.chef_index(f[9+seat]) if f.size() > 9+seat else 0


func show_frame(f: Array) -> void:
	if is_instance_valid(view):
		for i in 2:
			if markers.size()==2 and is_instance_valid(markers[i]):
				var look := frame_chef(f,i)
				if markers[i].get_meta("chef",0) != look:
					markers[i].texture = RunMode.album.chef_frame(look)
					markers[i].set_meta("chef",look)
				var box = markers[i].get_parent()
				var pos := Vector2(f[2+i*4]/1280.0,f[3+i*4]/960.0)
				markers[i].position = (box.size-markers[i].size)*pos.clamp(Vector2.ZERO,Vector2.ONE)
		view.text = "%d 秒    %s   %d 分   %d 单待做\n             %s   %d 分   %d 单待做" % [f[0],names[0],f[1],f[4],names[1],f[5],f[8]]

func draw() -> void:
	if not is_instance_valid(panel) or panel.page!=4 or lobby.is_empty(): return
	panel.scroll.scroll_vertical = 0
	var h = panel
	for c in h.list.get_children():
		h.list.remove_child(c)
		c.queue_free()
	var menu = h.menu
	var row = menu._row(h.list)
	for i in 3: menu._action(row,["厨神争霸","好友","周末杯"][i],switch.bind(i),page==i)
	h.note("%s   ·   ID %s   ·   测试排位 %s %d" % [lobby.me.nick,lobby.me.id,division(lobby.me.rating),lobby.me.rating])
	if code or queued or watching:
		menu._action(h.list,("房号 "+code if code else ("观赛中" if watching else "匹配中"))+"   ·   退出",cancel)
		if watching:
			view = menu._text(h.list,"等待比赛数据…",17,h.Ledger.INK)
			markers.clear()
			row = menu._row(h.list)
			for i in 2:
				var map := TextureRect.new()
				map.texture = preload("res://assets/textures/clay/floor_ch1.png")
				map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				map.custom_minimum_size.y = 164
				map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.add_child(map)
				var marker := TextureRect.new()
				marker.texture = RunMode.album.chef_frame(0)
				marker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				marker.size = Vector2(40,50)
				map.add_child(marker)
				markers.append(marker)
			return
	elif invite:
		menu._action(h.list,invite.nick+" 邀请你 · 加入",request.bind("join",{"code":invite.code}))
	if page==0 and not code and not queued:
		var title := "今日轮换" if choice<0 else str(KitchenPlan.journeys[choice].title)
		menu._action(h.list,"选图 · "+title+"   /   单人练习",h.draw_page.bind(5))
		for k in ["coop","duel","brawl"]:
			row = menu._row(h.list)
			menu._text(row,{"coop":"双人合作","duel":"厨神对决","brawl":"厨房大乱斗"}[k],16,h.Ledger.INK).custom_minimum_size.x = 116
			menu._action(row,"开房",request.bind("create",{"kind":k}))
			menu._action(row,"匹配",request.bind("match",{"kind":k,"rank":""}))
			if k!="coop": menu._action(row,"电脑",request.bind("bot",{"kind":k}))
		row = menu._row(h.list)
		var input = h.entry("六位房号")
		h.list.remove_child(input)
		row.add_child(input)
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.max_length = 6
		menu._action(row,"加入",func(): request("join",{"code":input.text.strip_edges()}))
		menu._action(row,"排位",request.bind("match",{"kind":"duel","rank":"rank"}))
		row = menu._row(h.list)
		menu._action(row,"允许好友观战 "+("✓" if allow else "×"),toggle)
		menu._action(row,"上局战报 ×4",watch.bind("replay",""))
		h.note("双人闯关限时 210 秒，零跑单交齐 20 单，其中 2 单须两人分别交菜。排位和周末杯使用轮换图。对战 120 秒，厨房会收到薯条、鸡块、冰可乐、番茄炒蛋。电脑局不计排位。\n送达 +100，12 秒内 +20，双份 +30，每五连 +50。\n跑单 −30，烧焦 −15，错送 −10。乱斗每 12 秒可用技能。\n冰封 5 秒、旺火 8 秒、加塞两单、蒸汽、护盾、土豆减速、三单双倍、清理焦糊。")
	elif page==1:
		var input = h.entry("输入店主编号")
		input.max_length = 8
		menu._action(h.list,"申请好友",func(): send("add",{"id":input.text.strip_edges()}))
		for key in ["pending","friends","recent","blocked"]:
			if lobby[key].is_empty(): continue
			h.note({"pending":"好友请求","friends":"好友排位","recent":"最近同玩","blocked":"黑名单"}[key])
			for p in lobby[key]:
				row = menu._row(h.list)
				menu._text(row,p.nick+(" %d %s"%[p.rating,"在线" if p.online else "离线"] if key=="friends" else ""),15,h.Ledger.INK).custom_minimum_size.x = 158
				var actions = ["unblock"] if key=="blocked" else (["invite" if code else "watch","delete","block"] if key=="friends" else ["add","block"])
				for a in actions:
					menu._action(row,{"add":"同意" if key=="pending" else "添加","invite":"邀请","watch":"观战","delete":"移除","block":"屏蔽","unblock":"解除"}[a],send.bind(a,{"id":p.id}))
	elif page==2:
		h.note("北京时间周六、周日 · 胜 3 分，平 1 分，负 0 分。每周重置。")
		if lobby.weekend and not queued and not code: menu._action(h.list,"参加周末杯",request.bind("match",{"kind":"duel","rank":"cup"}))
		for p in lobby.top: h.note("%s    %d 分"%[p.nick,p.points])

func toggle() -> void:
	allow = not allow
	draw()

func switch(i: int) -> void:
	page = i
	draw()

func request(op: String,data: Dictionary) -> void:
	if waiting: return
	invite = {}
	waiting = true
	data.map = choice
	send(op,data)

func cancel() -> void:
	leave()
	draw()

func watch(op: String,id: String) -> void:
	if code or queued: return
	watching = true
	draw()
	send(op,{"id":id})

func enqueue(k: int) -> void:
	if not seen.has(k):
		seen[k] = true
		tickets.append(k)

func division(score: int) -> String:
	if score>=1400: return "厨神"
	if score>=1200: return "金勺"
	if score>=1000: return "银勺"
	return "铜勺"
