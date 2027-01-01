extends Node
## 仅连接本机测试服。模拟另一个客户端登录和同档竞争，绝不读取用户存档。
var count := 0
var failed := false

func check(ok: bool, msg: String) -> void:
	if not ok:
		failed = true
		push_error(msg)
		get_tree().quit(1)
	count += 1

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	go.call_deferred()

func go() -> void:
	var c = RunMode.cloud
	if DisplayServer.get_name() != "headless" or (c.endpoint != c.DEFAULT_URL and not "--shanghai" in OS.get_cmdline_user_args()):
		get_tree().quit(2)
		return
	var tag := Crypto.new().generate_random_bytes(12).hex_encode()
	var email := tag+"@example.com"
	var password := Crypto.new().generate_random_bytes(16).hex_encode()
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	menu._street()
	var panel = menu._popup_card
	for size in [Vector2(667,375),Vector2(844,390),Vector2(390,844),Vector2(1280,960)]:
		ScreenFit.canvas = size * maxf(1280.0 / size.x, 960.0 / size.y)
		ScreenFit.measure(size,Vector4.ZERO)
		menu._layout()
		panel.draw_page(2)
		for frame in 5:
			await get_tree().process_frame
		check(panel.size.x <= ScreenFit.safe.size.x/ScreenFit.unit and panel.size.y <= ScreenFit.safe.size.y/ScreenFit.unit,"云面板越界 "+str(size)+" "+str(panel.size))
	if "--mail" in OS.get_cmdline_user_args() and c.endpoint == c.DEFAULT_URL:
		var fields = panel.list.find_children("*","LineEdit",true,false)
		fields[0].text = email
		fields[1].text = password
		await panel._login(fields[0],fields[1],true,panel.list.find_children("*","CheckBox",true,false)[0])
		check(c.user.get("verified",true)==false,"新账号等待验证")
		fields = panel.list.find_children("*","LineEdit",true,false)
		check(fields.size()==2 and fields[0].text==email and fields[1].max_length==6,"注册后验证引导")
		await panel._deliver("confirm",fields[0],fields[1],null,null)
		check(panel.status.text.contains("6 位"),"提示缺少验证码")
		panel.draw_page(2)
		panel._logout()
		panel._mail(false,email)
		fields = panel.list.find_children("*","LineEdit",true,false)
		check(fields.size()==4 and fields[2].secret and fields[3].secret,"重置时隐藏密码")
		fields[1].text = "123456"
		fields[2].text = password
		await panel._deliver("confirm",fields[0],fields[1],fields[2],fields[3])
		check(panel.status.text.contains("一致"),"两次密码必须一致")
		if not failed: print("MAIL UI OK ",count)
		get_tree().quit(1 if failed else 0)
		return
	var response = await c.login(email,password,true,true)
	check(response.has("uid"),"注册失败 " + str(response.get("error","")))
	if not response.has("uid"):
		return
	var uid = response.uid
	panel.draw_page(2)
	panel.draw_page(1)
	await panel._rank("daily")
	for board in ["season","flavor"]:
		var ranking = await c.street_request("rank",{"mode":board})
		check(ranking.has("rows") and (ranking.has("points") if board=="season" else ranking.board.begins_with("v10_flavor_")),"新榜单 "+board)
		await panel._rank(board)
	var slot := SaveManager.new_run()
	panel.draw_page(3)
	check((await c.upload(slot)).get("rev")==1,"上传")
	GameState.money += 100
	SaveManager.save_game()
	c.automatic(slot,1)
	await c.on_home()
	check(c.revision(slot)==2,"自动备份")
	c.automatic(slot,0)
	await panel._slots()
	var copy = await c.download(slot,1)
	check(copy.has("local") and copy.local != slot,"恢复副本")
	check(SaveManager._read(copy.local).money != SaveManager._read(slot).money,"历史金额")
	check((await c.street_request("push",{"slot":slot,"rev":1,"save":SaveManager._read(slot)})).has("error"),"拒绝旧版本")
	c.token = ""
	check((await c.street_request("me")).get("uid")==uid,"刷新会话")
	c.logout()
	check((await c.login(tag+"b@example.com",password,true,false)).uid!=uid,"另一账号")
	check((await c.street_request("pull",{"slot":slot,"index":0})).has("error"),"账号隔离")
	c.logout()
	check((await c.login(email,password,false,false)).uid==uid,"重新登录")
	var profile = await c.street_request("profile",{"nick":"试菜员","face":2})
	check(profile.get("nick")=="试菜员","名片")
	menu.queue_free()
	await get_tree().process_frame
	for mode in ["daily","rush","flavor"]:
		var session = await c.street_request("start",{"mode":mode,"stage":0})
		check(session.has("ticket") and session.get("rules")==10,"新版开赛")
		var answer = await c.street_request("finish",{"mode":mode,"ticket":session.ticket,"elapsed":2,"events":[[1,1.3,1,0]]})
		check(answer.has("error"),"拦截未完成的成绩")
		var board = await c.street_request("rank",{"mode":mode})
		check(board.board.begins_with("v10_") and not board.rows.any(func(row):return row.mine),"新旧榜隔离")
	if not failed: print("CLOUD OK ",count)
	get_tree().quit(1 if failed else 0)
