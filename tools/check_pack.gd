extends SceneTree
## 用编辑器的无头运行时外接已打包的资源，走真实主菜单和第一单。脚本自身不随包分发。

func _initialize() -> void:
	_verify.call_deferred()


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
		if button.text.ends_with("开张营业") and button.is_visible_in_tree():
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
	var kitchen = current_scene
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
	print("PACK OK  dishes=28  first order=fries  stock=", game.stock_of(&"potato"), "  cash=", game.money, "  save=ok")
	kitchen.queue_free()
	await process_frame
	mixer.stop_all()
	OS.delay_msec(160)
	await process_frame
	quit()
