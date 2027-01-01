extends SceneTree
## 用编辑器的无头运行时外接已打包的资源，走真实主菜单和第一单。脚本自身不随包分发。

func _initialize() -> void:
	_verify.call_deferred()


func _first_order(scene, route: Array) -> bool:
	for key in route:
		if not scene.runner.visit(scene.service.plan.cell_of(key)):
			printerr("PACK FAIL unreachable ",scene.index+1," ",key)
			return false
		while scene.runner.route or scene.service.stoves[key].time>0:
			await process_frame
	return scene.service.orders.served==1 and not root.get_node("SaveManager").has_save()


func _verify() -> void:
	if DisplayServer.get_name() != "headless" or not root.has_node("SaveManager"):
		quit(2)
		return
	var saves = root.get_node("SaveManager")
	var game = root.get_node("GameState")
	var library = root.get_node("StationLibrary")
	if not saves.data_root.begins_with("res://.cache/") or FileAccess.file_exists("res://tools/flow_test.gd"):
		printerr("PACK FAIL test needs an isolated export")
		quit(2)
		return
	var theme: Theme = load("res://ui/default_theme.tres")
	if not theme or not theme.default_font or not theme.default_font.has_char("锅".unicode_at(0)):
		printerr("PACK FAIL Chinese font")
		quit(1)
		return
	if library.sellable().size() != 28 or library.recipes.size() != 43:
		printerr("PACK FAIL item catalog")
		quit(1)
		return
	if change_scene_to_file("res://scenes/main_menu.tscn") != OK:
		quit(1)
		return
	await scene_changed
	var start: Button
	for button in current_scene.find_children("*", "Button", true, false):
		if button.text=="开始闯关" and button.is_visible_in_tree():
			start = button
	if not start:
		printerr("PACK FAIL fresh start button")
		quit(1)
		return
	var mixer = root.get_node("Sfx")
	if not mixer.has_sound(&"seal_alt") or mixer.score.track != mixer.score.NIGHT:
		printerr("PACK FAIL missing kitchen audio")
		quit(1)
		return
	start.pressed.emit()
	await scene_changed
	var campaign = current_scene
	if campaign.state!="select" or campaign.profile.has_mode(3) or campaign.profile.can_open(1):
		printerr("PACK FAIL first level gate")
		quit(1)
		return
	campaign.launch.pressed.emit()
	campaign.launch.pressed.emit()
	if campaign.state!="live" or campaign.service.orders.live.size()!=1:
		printerr("PACK FAIL campaign did not start")
		quit(1)
		return
	if not await _first_order(campaign,["potato","s0","s0","s1","s1","north"]):
		printerr("PACK FAIL campaign order or career isolation")
		quit(1)
		return
	# 隔离测试档模拟九关旧进度，检查新版的点餐、背景和设备是否随包分发。
	for n in 9:
		campaign.profile.finish(n,1,120)
	if campaign.profile.next_stage()!=9 or not campaign.profile.can_open(9) or campaign.profile.can_open(10):
		printerr("PACK FAIL campaign upgrade")
		quit(1)
		return
	for n in range(9,18):
		campaign._prepare(n)
		if not campaign.backdrop.texture or campaign.arrangement.problem or campaign.arrangement.value.gear.size()!=14:
			printerr("PACK FAIL campaign layout ",n+1)
			quit(1)
			return
		if n==9:
			var fixed: Dictionary = campaign.arrangement.value.duplicate(true)
			campaign._pointer(1,true,Vector2(734,390))
			campaign._pointer(1,false,Vector2(800,390))
			if campaign.arrangement.value!=fixed or campaign.launch.disabled or campaign.deck.editor!=null:
				printerr("PACK FAIL preview must be read-only")
				quit(1)
				return
		campaign.profile.finish(n,2,150)
	campaign._launch(false)
	if not await _first_order(campaign,["rice_raw","s0","s0","s1","chicken_raw","s1","s1","s2","head"]):
		printerr("PACK FAIL first chicken rice order")
		quit(1)
		return
	var restored = campaign.profile.get_script().new()
	restored.load_progress()
	if restored.next_stage()!=18 or not restored.can_open(18) or restored.can_open(19) or not restored.has_mode(9):
		printerr("PACK FAIL train upgrade")
		quit(1)
		return
	for n in range(18,27):
		campaign._prepare(n)
		if campaign.index!=n or not campaign.backdrop.texture or campaign.arrangement.problem or campaign.arrangement.value.gear.size()!=16:
			printerr("PACK FAIL workshop ",n+1)
			quit(1)
			return
		if n==18:
			campaign._launch(false)
			if not await _first_order(campaign,["cone","s5","s5","ring_w","ring_n","plum"]) or campaign.service.orders.relayed!=1:
				printerr("PACK FAIL carousel transfer")
				quit(1)
				return
		campaign.profile.finish(n,2,175)
	campaign._launch(false)
	if not await _first_order(campaign,["bun_raw","s7","s7","s0","patty_raw","s3","s3","s0","lettuce","s0","s0","red"]):
		printerr("PACK FAIL burger")
		quit(1)
		return
	var previous = campaign.profile.get_script().new()
	previous.load_progress()
	if previous.next_stage()!=27 or not previous.can_open(27) or previous.can_open(28):
		printerr("PACK FAIL factory upgrade")
		quit(1)
		return
	for n in range(27,36):
		campaign._prepare(n)
		if campaign.index!=n or not campaign.backdrop.texture or campaign.arrangement.problem or campaign.arrangement.value.gear.size()!=16:
			printerr("PACK FAIL summit ",n+1)
			quit(1)
			return
		campaign.profile.finish(n,2,350)
	campaign._launch(false)
	var live = campaign.service
	if live.orders.total!=50 or live.orders.rush.meals.size()!=6 or live.orders.rush.triples<2 or live.orders.stage.seconds>600:
		printerr("PACK FAIL rush schedule")
		quit(1)
		return
	if not await _first_order(campaign,["bun_raw","s2","s2","s0","patty_raw","s1","s1","s0","patty_raw","s1","s1","s0","s0","mist_w"]) or live.reserve.double_burger!=live.portions-1:
		printerr("PACK FAIL double burger and warming shelf")
		quit(1)
		return
	campaign._return_home()
	await scene_changed
	# 从包内的菜单加载新版挑战，失败和练习都不能改写主线进度。
	var modes = root.get_node("RunMode")
	var records: Dictionary = modes.campaign.records.duplicate(true)
	for kind in ["daily","flavor"]:
		if kind=="flavor":
			modes.flavor.fresh()
		current_scene._launch_street(kind,{"seed":0})
		await scene_changed
		var level = current_scene
		if level.side_mode!=kind or level.state!="edit" or level.index!=(2 if kind=="daily" else 0):
			printerr("PACK FAIL challenge entry ",kind)
			quit(1)
			return
		level._launch(false)
		level.service.orders.fail("出餐超时")
		level.service.tick(0.02)
		level._end()
		if level.dialog!="lost" or (kind=="flavor" and (modes.flavor.state.life!=2 or modes.flavor.day()!=1)):
			printerr("PACK FAIL challenge loss ",kind)
			quit(1)
			return
		level._launch(true,1)
		if not level.service.practice or level.service.orders.rush.meals.size()!=1:
			printerr("PACK FAIL single meal ",kind)
			quit(1)
			return
		level._return_home()
		await scene_changed
	if modes.campaign.records!=records or modes.challenge.arena_version!=8:
		printerr("PACK FAIL progress isolation or match version")
		quit(1)
		return
	current_scene._career.pressed.emit()
	await scene_changed
	var kitchen = current_scene
	if kitchen.service_count!=20 or not kitchen.service_plan or kitchen.service_plan.meals.size()!=4:
		printerr("PACK FAIL career schedule")
		quit(1)
		return
	print("PACK RULES OK daily flavor drill career protocol=8")
	var player = kitchen.get_node("Player")
	var beginning: int = game.money
	var stock: int = game.stock_of(&"potato")
	if mixer.score.track != mixer.score.DAY or not kitchen.hud.desk.is_visible_in_tree():
		printerr("PACK FAIL service screen")
		quit(1)
		return
	var stages := [["PotatoBox", 0.0, "potato"], ["CuttingBoard", 1.8, "strip"], ["Fryer", 3.2, "fries"], ["DeliveryZone", 0.0, ""]]
	for stage in stages:
		var station = kitchen.get_node("Stations/" + stage[0])
		var pos: Vector2 = station.global_position
		player.global_position = pos + Vector2(0, 70 if pos.y < 680 else -70)
		if not station.can_interact(player):
			printerr("PACK FAIL cannot use ", stage[0])
			quit(1)
			return
		station.on_press(player)
		if stage[1] > 0:
			await create_timer(stage[1]).timeout
			station.on_press(player)
		if (String(game.hand.id) if game.hand else "") != stage[2]:
			printerr("PACK FAIL wrong output ", stage[0])
			quit(1)
			return
	await process_frame
	if game.orders_done != 1 or game.stock_of(&"potato") != stock - 1 or game.money <= beginning or game.deals_total != 0:
		printerr("PACK FAIL day one receipts")
		quit(1)
		return
	if not saves.save_game() or not saves.has_save():
		printerr("PACK FAIL sandbox save")
		quit(1)
		return
	print("PACK OK  campaign=1,10-36  font=ok  fixed_preview=ok  transfer=ok  last=double_burger  meals=6  orders=50  warming=ok  dishes=28  first order=fries  stock=", game.stock_of(&"potato"), "  cash=", game.money, "  save=ok")
	kitchen.queue_free()
	await process_frame
	mixer.stop_all()
	OS.delay_msec(160)
	await process_frame
	quit()
