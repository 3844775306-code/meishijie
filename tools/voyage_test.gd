extends Node

var errors := 0
func check(ok: bool,msg: String) -> void:
	if not ok:
		errors += 1
		push_error(msg)

func _ready() -> void:
	if DisplayServer.get_name()!="headless":
		get_tree().quit(2)
		return
	process_mode = PROCESS_MODE_ALWAYS
	run.call_deferred()

func run() -> void:
	RunMode.campaign.load_progress()
	for n in 6:
		RunMode.campaign.finish(n,1,120)
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	menu._street()
	var hub = menu._popup_card
	for resolution in [Vector2(667,375),Vector2(390,844),Vector2(1280,960),Vector2(844,390)]:
		ScreenFit.canvas = resolution*maxf(1280/resolution.x,960/resolution.y)
		ScreenFit.measure(resolution,Vector4.ZERO)
		menu._layout()
		for i in 4:
			hub.gallery = i
			hub.draw_page(5)
			for frame in 4: await get_tree().process_frame
			check(hub.size.x<=ScreenFit.safe.size.x/ScreenFit.unit+1 and hub.size.y<=ScreenFit.safe.size.y/ScreenFit.unit+1,"panel "+str(resolution)+str(hub.size))
	menu.queue_free()
	await get_tree().process_frame
	for i in 12:
		var r = preload("res://core/street_round.gd").new()
		RunMode.challenge = r
		r.begin("tour",{"map":i})
		var game = load("res://scenes/main.tscn").instantiate()
		add_child(game)
		game.set_process(false)
		var terrain = game.voyage
		terrain.set_process(false)
		check(GameState.kitchen_plan==KitchenPlan.voyage(i),"map")
		check(not SaveManager.save_game(),"save")
		var tray = game.get_node("Stations/Tray")
		var tray2 = game.get_node_or_null("Stations/Tray2")
		if i in [1,6,8,10]:
			check(tray.visible and tray2.visible,"trays "+str(i))
			tray.receive_item(StationLibrary.find_item(&"potato"))
			terrain.transfer()
			check(tray2.tray_item!=null,"transfer "+str(i))
		if i in [2,5,11]:
			await get_tree().process_frame
			check(game.has_node("VoyageView") and not game.has_node("StreetBackdrop"),"exclusive view")
			terrain.advance_to(terrain.spec.period-2.5)
			check(terrain.warning and terrain.step==0,"warning")
			terrain.advance_to(terrain.spec.period+0.01)
			check(not terrain.warning and terrain.step==1,"transition")
			for cell in terrain.walls:
				check(terrain.walls[cell].disabled!=KitchenPlan.closed.has(cell),"collision")
		for phase in 4:
			terrain.advance_to(phase*maxi(1,terrain.spec.period)+1)
			await get_tree().physics_frame
			var start := Vector2i((game.get_node("Player").position/64).floor())
			var seen := {start:true}
			var todo := [start]
			while todo:
				var pos: Vector2i = todo.pop_front()
				for d in KitchenPlan.STEPS:
					var q: Vector2i = pos+d
					if not seen.has(q) and KitchenPlan.walkable(q,GameState.kitchen_plan):
						seen[q]=true
						todo.append(q)
			for st in game.get_node("Stations").get_children():
				if not st is Station or not st.visible: continue
				var cell := Vector2i((st.position/64).floor())
				var accessible := false
				for d in KitchenPlan.STEPS:
					if seen.has(cell+d): accessible = true
				if cell.x>0 and cell.x<19:
					check(accessible,"route %s %s %s"%[i,phase,st.name])
		r.tick(game,1.5)
		var guest = game.orders.customers[0]
		check(game.orders.try_deliver(guest.orders[0],guest.zone),"delivery")
		r.tick(game,120)
		check(r.ended,"settle")
		get_tree().paused = false
		game.queue_free()
		await get_tree().process_frame
		print("MAP ",i," errors=",errors)
	print("VOYAGE errors=",errors)
	get_tree().quit(1 if errors else 0)
