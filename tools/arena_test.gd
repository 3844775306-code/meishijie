extends Node

var pilot
var game
var arena
var sample := 0.0
var log_file: FileAccess
var dropped := false
var start := 0
var side := ""
var packets := 0
var trip := -1
var checked_looks := false

func _ready() -> void:
	if DisplayServer.get_name()!="headless" or not OS.has_feature("editor"):
		get_tree().quit(2)
		return
	process_mode = PROCESS_MODE_ALWAYS
	go.call_deferred()

func go() -> void:
	# 场景切换后仍然观察真实游戏。
	var tree := get_tree()
	tree.current_scene = null
	var args := OS.get_cmdline_user_args()
	side = args[0]
	RunMode.album.ensure()
	RunMode.album.data.chef = 1 if side=="a" else 4
	var cloud = RunMode.cloud
	var rng := Crypto.new()
	var email := rng.generate_random_bytes(12).hex_encode()+"@example.com"
	var secret := rng.generate_random_bytes(16).hex_encode()
	var account = await cloud.login(email,secret,true,false)
	if cloud.endpoint==cloud.DEFAULT_URL and not account.has("uid"):
		account = await cloud.login(email,secret,true,false)
	if not account.has("uid"):
		push_error("登录失败")
		tree.quit(1)
		return
	arena = RunMode.arena
	RunMode.campaign.load_progress()
	for n in 6:
		RunMode.campaign.finish(n,1,120)
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	tree.root.add_child(menu)
	tree.current_scene = menu
	menu._street()
	var h = menu._popup_card
	h.draw_page(4)
	while arena.lobby.is_empty():
		await tree.process_frame
	print("LOBBY ",h.size)
	Net.snapshot.connect(func(_data): packets+=1)
	var trace := SaveManager.data_root if "--looks" in args else "res://.cache/cloud060/"
	log_file = FileAccess.open(trace+side+".jsonl",FileAccess.WRITE)
	if "--trip" in args: trip = 2
	if "--rail" in args: trip = 5
	if "--sky" in args: trip = 11
	arena.choice = trip
	arena.request("match",{"kind":args[1],"rank":""})

func _process(delta: float) -> void:
	if not arena or not log_file: return
	if arena.result:
		print("END ",arena.result," side=",arena.side)
		log_file.close()
		get_tree().quit(0 if arena.result.get("played",false) else 1)
		return
	var scene = get_tree().current_scene
	if not scene or not scene.has_method("_end_day"): return
	if not game:
		game = scene
		start = Time.get_ticks_msec()
		print("KITCHEN ",arena.side," ",arena.kind," map=",GameState.kitchen_plan)
		if trip>=0 and GameState.kitchen_plan!=KitchenPlan.voyage(trip):
			push_error("wrong map")
			get_tree().quit(1)
		if arena.kind!="coop":
			pilot = preload("res://tools/career_pilot.gd").new()
			pilot.begin(game,FileAccess.open(SaveManager.data_root+"pilot.csv",FileAccess.WRITE))
	if not checked_looks:
		var mine := 1 if side=="a" else 4
		var matched: bool = game.get_node("Player/ClayActor").chef_index == mine
		if arena.kind=="coop":
			var peers: Array = game.get_node("NetSync").remotes.values()
			matched = matched and peers.size()==1 and peers[0].visual.chef_index==5-mine
		else:
			matched = matched and arena.frame_chef(arena.frame,arena.side)==mine and arena.frame_chef(arena.frame,1-arena.side)==5-mine
		if matched:
			checked_looks = true
			print("CHEFS ",arena.kind," ",mine," vs ",5-mine)
		elif Time.get_ticks_msec()-start>8000:
			push_error("双方主厨造型未同步")
			get_tree().quit(1)
			return
	if arena.kind=="coop":
		var age := Time.get_ticks_msec()-start
		if "--service" in OS.get_cmdline_user_args() and RunMode.cloud.endpoint==RunMode.cloud.DEFAULT_URL:
			# 验证真实双端收据与结算同步，不作为操作或难度样本。
			var round_data = RunMode.challenge
			if Net.is_host() and age>3000 and not round_data.ended:
				for i in 20:
					round_data.tick(game,maxf(0.0,round_data.arrival(i)+0.01-round_data.elapsed))
					var guest = game.orders.customers[0]
					if i==0:
						guest._leave(false)
						continue
					for j in guest.orders.size():
						game.coop.actor = j+1
						game.orders.try_deliver(guest.orders[j],guest.zone)
				game.coop.actor = 1
				round_data.tick(game,0.01)
			if round_data.ended and age>4600:
				print("COOP SETTLED ",arena.side," ",GameState.orders_done," ",GameState.orders_lost," ",round_data.joint," ",round_data.revenue,"/",round_data.goal," ",round_data.reason)
				get_tree().quit(0 if checked_looks and GameState.orders_done==19 and GameState.orders_lost==1 and round_data.revenue>=round_data.goal and round_data.goal>0 and round_data.joint==6 and not round_data.reason else 1)
			if age>12500:
				push_error("合作未结算")
				get_tree().quit(1)
			return
		var weak := "--weak" in OS.get_cmdline_user_args()
		if weak and game.voyage and not dropped and age>int(game.voyage.spec.period*1000)-1250 and Net.is_client():
			dropped = true
			arena.ws.close()
		if age>(16000 if weak else 10500):
			if weak and (not game.voyage or game.voyage.step!=1 or not arena.authed):
				push_error("bridge after reconnect")
				get_tree().quit(1)
				return
			if weak: print("BRIDGE ",game.voyage.step," t=",game.voyage.t," dropped=",dropped)
			print("COOP ",Net.is_host()," snapshots=",packets," peers=",Net.peer_ids())
			get_tree().quit(0 if packets>15 or Net.is_host() else 1)
		return
	if not arena.active or arena.clock<0:return
	if game.running: pilot.advance(delta)
	if not arena.cooldown and arena.kind=="brawl": arena.use_skill()
	if side=="a" and not dropped and arena.clock>28000:
		dropped = true
		arena.ws.close()
	sample -= delta
	if sample<=0:
		sample = 0.1
		var pos = game.get_node("Player").position
		var hand := str(GameState.hand.id) if GameState.hand else ""
		log_file.store_line(JSON.stringify([arena.clock,pos.x,pos.y,hand,arena.frame,arena.skill,GameState.orders_done,arena.side]))
		log_file.flush()
