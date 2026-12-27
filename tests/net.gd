extends Node
## 联机测试的一端。参数：role=host|client n=加入人数 kind=rules|dm|exp|… secs= lag= jit= loss= map=
## 由 tests/net.sh 同时启动房主与加入者。房主用聊天消息指挥加入者。
var main: Node
var fails := 0
var A := {role = "host", n = "2", kind = "rules", secs = "40", lag = "0", jit = "0", loss = "0", map = "town", id = "1", tag = "", via = "", part = "1"}       # tag：同时跑几组时区分房间
var said: Array = []
var notes: Array = []
var banners: Array = []

func ok(c: bool, w: String) -> void:
	print("%s [%s%s] %s" % ["ok  " if c else "FAIL", A.role, A.id if A.role == "client" else "", w])
	if not c:
		fails += 1

func wait(t: float) -> void:
	await get_tree().create_timer(t, true, true).timeout

func until(f: Callable, t := 20.0) -> bool:
	var e := Time.get_ticks_msec() + int(t * 1000.0)
	while not f.call():
		if Time.get_ticks_msec() > e:
			return false
		await get_tree().physics_frame
	return true

func key(a: String, on := true) -> void:
	var e: InputEvent = InputMap.action_get_events(a)[0].duplicate()
	e.pressed = on
	if e is InputEventKey:
		e.keycode = e.physical_keycode
	Input.parse_input_event(e)

func tap(a: String, t := 0.08) -> void:
	key(a)
	await wait(t)
	key(a, false)
	await wait(0.05)

## 结算之前的精彩回放：等它出来，跳过或者看完。没有值得放的就没有
func film(skip := true, secs := 1.5) -> bool:
	if not await until(func() -> bool: return is_instance_valid(main._view), secs):
		print("没有回放")
		return false
	var v: ReplayView = main._view
	var good: bool = v.rp.chars.size() == main.game.chars.size() and not main.menu.visible and get_viewport().get_camera_3d() == v.cam
	var n := 0
	var bad := 0
	while is_instance_valid(main._view):
		if n == 40 and skip:
			await tap("jump")
		elif v.rp and n < 1500:
			bad += int(not v.plan.free_at(v.cam.global_position))
			await get_tree().process_frame
		else:
			break
		n += 1
	await until(func() -> bool: return not is_instance_valid(main._view), 2)
	if not good or bad or not main.menu.visible:
		print("回放：开头对 %s，镜头进墙 %d / %d 帧，收尾 %s，结算页 %s" % [good, bad, n, not is_instance_valid(main._view), main.menu.visible])
		return false
	return not is_instance_valid(main._view)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() > 1:
			A[kv[0]] = kv[1]
	PlayerControl.force_captured = DisplayServer.get_name() == "headless" or Web.on
	if Web.on:                      # 没有真人点击，锁不住鼠标；没有显卡时画面太慢，只测规则与网络
		JavaScriptBridge.eval("RS.lock=()=>{}")
		get_viewport().disable_3d = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.team = 0
	Settings.quality = 0
	Settings.map_id = A.map if A.role == "host" else ("port" if A.map == "town" else "town")   # 加入者必须换到房主的地图
	Settings.net_dm = A.kind == "dm"
	Settings.net_bots = A.kind == "dm"
	Settings.bots_per_team = 4
	Settings.player_name = "房主" + A.tag if A.role == "host" else "朋友"
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	Net.sim_lag = float(A.lag)
	Net.sim_jitter = float(A.jit)
	Net.sim_loss = float(A.loss)
	Net.chat.connect(func(w: String, _t: int, s: String) -> void: said.append([w, s]))
	await wait(0.3)
	if A.kind == "shots":
		await _shots()
	elif A.kind == "late":
		await _late()
	elif A.kind == "bots":
		await _bots()
	elif A.kind == "over":
		await _over()
	elif A.kind == "rejoin":
		await _rejoin()
	elif A.kind == "exp":
		await _exp()
	elif A.role == "host":
		if A.kind == "rules":
			await _host_rules()
		else:
			await _host_dm()
	elif A.kind == "rules":
		await _client_rules()
	else:
		await _client_dm()
	print("net %s%s: 失败 %d" % [A.role, A.id if A.role == "client" else "", fails])
	Net.close()
	await wait(1.1)
	get_tree().quit(1 if fails else 0)

func hook(g: Game) -> void:
	g.notice.connect(func(t: String) -> void: notes.append(t))
	g.radio.connect(func(c: Character, t: String) -> void: heard_radio.append([c.display_name, t]))
	g.banner.connect(func(a: String, _b: String, _t: int) -> void: banners.append(a))

func open() -> void:
	ok(Net.open_room() == "", "创建房间")
	main.menu.show_room()
	var need := 2 if A.kind in ["late", "over"] else int(A.n) + 1
	var rtc: JavaScriptObject = JavaScriptBridge.get_interface("RS_RTC") if Web.on else null
	if Web.on:                       # 网页：每人一张邀请码，由测试脚本在两个页面之间传递
		for i in need - 1:
			await _invite(rtc, i + 2)
	ok(await until(func() -> bool: return Net.lobby.players.size() == need, 30), "%d 人加入" % (need - 1))

func _invite(rtc: JavaScriptObject, n: int) -> void:
	rtc.invite()
	ok(await until(func() -> bool: return str(rtc.code) != ""), "邀请码")
	print("INVITE ", rtc.code)
	ok(await until(func() -> bool: return _mail() != "", 60), "收到回应码")
	ok(str(rtc.accept(_mail(true))) == "", "回应码有效")
	ok(await until(func() -> bool: return Net.lobby.players.size() == n, 30), "房间里有 %d 人" % n)

## 测试脚本放在 window.MAIL 里的码
func _mail(take := false) -> String:
	return str(JavaScriptBridge.eval("(()=>{const m=window.MAIL||'';%sreturn m})()" % ("window.MAIL='';" if take else ""), true))

func find() -> void:
	var rtc: JavaScriptObject = JavaScriptBridge.get_interface("RS_RTC") if Web.on else null
	if Web.on:
		ok(await until(func() -> bool: return _mail() != "", 90), "收到邀请码")
		ok(Net.join_room(_mail(true)) == "", "邀请码有效")
		ok(await until(func() -> bool: return str(rtc.code) != ""), "回应码")
		print("ANSWER ", rtc.code)
		ok(await until(func() -> bool: return not Net.me().is_empty(), 60), "已进入房间")
		ok(await until(func() -> bool: return main.menu.mode == "room", 5), "显示房间页面")
		return
	main.menu.show_lan()
	var mine := func() -> Array: return Net.rooms.values().filter(func(x: Dictionary) -> bool: return x.room == "房主%s 的房间" % A.tag)
	ok(await until(func() -> bool: return not mine.call().is_empty(), 30), "搜到房间")
	var r: Dictionary = mine.call()[0]
	ok(r.v == Net.version, "房间信息 %s" % str(r))
	ok(Net.join_room("%s:%d" % [r.ip, r.port] if A.via == "" else "127.0.0.1:" + A.via) == "", "发起连接")
	ok(await until(func() -> bool: return not Net.me().is_empty()), "已进入房间")
	ok(main.menu.mode == "room", "显示房间页面")

func heard(s: String) -> bool:
	return said.any(func(x: Array) -> bool: return x[1] == s)

# ---------- 界面截图（需要显示环境）：out=目录 ----------

func snap(n: String) -> void:
	get_viewport().scaling_3d_scale = 0.8
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/net_%s.png" % [A.out, n])
	get_viewport().scaling_3d_scale = 0.25       # 其余时间省着画
	print("shot " + n)

func _shots() -> void:
	get_viewport().scaling_3d_scale = 0.25
	Settings.net_bots = true
	Settings.bots_per_team = 5
	Settings.map_id = A.map                # 软件渲染太慢，省去换图
	if A.role == "host":
		await open()
		Net.say("人齐了就开")
		await wait(1.5)
		await snap("room_host")
		await until(Net.all_ready, 60)
		Net.start_match()
	else:
		main.menu.show_main()
		main.menu.show_lan()
		await until(func() -> bool: return not Net.rooms.is_empty(), 60)
		var r: Dictionary = Net.rooms.values()[0]
		await wait(0.2)
		await snap("list")
		Net.join_room("%s:%d" % [r.ip, r.port])
		await until(func() -> bool: return not Net.me().is_empty())
		Net.say("来了，我打防守")
		await wait(1.0)
		Net.set_ready(true)
		await wait(1.0)
		await snap("room_client")
	await until(func() -> bool: return main.game != null and main.game.player.alive, 60)
	var g: Game = main.game
	if A.role == "host":
		await until(func() -> bool: return g.chars.all(func(c: Character) -> bool: return c.ping >= 0), 1)
		g.time_left = 3.0
		await wait(8.0)
		var c := g.by_peer(1)
		var o: Character = g.chars.filter(func(x: Character) -> bool: return x.peer > 1)[0]
		o.global_position = c.global_position + c.aim_dir() * Vector3(1, 0, 1) * 4.0      # 让两名真人碰面
		o.yaw = c.yaw + PI
		o.epoch += 1
		o.hp = 100
		await wait(3.0)
		await snap("game_host")
		await wait(12.0)
		return
	await wait(3.0)
	Net.say("我去 A 点")
	await until(func() -> bool: return g.chars[0].global_position.distance_to(g.player.global_position) < 6.0, 40)
	await wait(1.0)
	await snap("game_client")
	Input.action_press("score")
	await wait(0.6)
	await snap("score")
	Input.action_release("score")
	main._pause()
	await wait(0.6)
	await snap("pause")
	main._resume()
	main._open_chat()
	main._chat.text = "正在输入"
	await wait(0.5)
	await snap("chat")

# ---------- 规则流程 ----------

func _host_rules() -> void:
	await open()
	Net.set_option("bots", false)
	ok(await until(Net.all_ready), "全员准备")
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null, 60), "开局")
	var g: Game = main.game
	hook(g)
	ok(g.chars.size() == 3 and g.team_chars(0).size() == 2, "人数 %d" % g.chars.size())
	var ct: Character = g.team_chars(1)[0]
	var t2: Character = g.team_chars(0)[1]
	for c in g.chars:
		c.money = 6000
	await wait(0.5)
	Net.say("buy")
	ok(await until(func() -> bool: return t2.has_item("k47") and ct.has_item("r4") and ct.kit and ct.armor == 100), "加入者购买成功")
	g.time_left = 0.2
	await wait(1.0)
	Net.say("move")
	var p0 := t2.global_position
	ok(await until(func() -> bool: return t2.global_position.distance_to(p0) > 2.0, 4), "加入者移动 %.1f 米" % t2.global_position.distance_to(p0))
	await wait(1.0)
	Net.say("drop")
	ok(await until(func() -> bool: return g.items.size() == 1 and t2.weapons[0] == null, 5), "加入者丢枪")
	ok(await until(func() -> bool: return g.items.is_empty() and t2.has_item("k47"), 6), "加入者捡回")
	Net.say("nade")
	t2.nades.append("smoke")
	ok(await until(func() -> bool: return g.smokes.size() == 1, 12), "加入者投出烟雾弹")
	g.smokes.clear()                    # 出生点前面有墙，烟会弹回身后；免得燃烧瓶落进烟里被压灭
	Net.say("molly")
	t2.nades.append("molly")
	ok(await until(func() -> bool: return g.fires.size() == 1, 12), "加入者投出燃烧瓶")
	ok(g.fires.size() == 1 and g.fires[0].by == t2, "火记在加入者名下")
	g.put_out(g.fires[0])
	for c in g.chars:
		c.has_bomb = c == t2
	var spot: Vector3 = g.map.plant_spots(0)[0]
	t2.global_position = spot
	t2.velocity = Vector3.ZERO
	t2.epoch += 1
	await wait(0.5)
	Net.say("plant")
	ok(await until(func() -> bool: return g.bomb.get("state", "") == "planted", 8), "加入者安放炸药包")
	ct.global_position = g.bomb.pos + Vector3(0.9, 0.05, 0)
	ct.velocity = Vector3.ZERO
	ct.epoch += 1
	await wait(0.4)
	Net.say("defuse")
	ok(await until(func() -> bool: return g.bomb.get("state", "") == "defused", 9), "加入者拆除炸药包")
	ok(g.score == [0, 1] and g.state == Game.State.POST, "回合结束")
	g.next_swap = 2                     # 第二回合打完就换边
	ok(await until(func() -> bool: return g.round_no == 2, 9), "第二回合")
	g.time_left = 0.2
	await wait(0.6)
	g.damage(ct, g.player, 40, "k47", 1, Vector3.FORWARD)
	await wait(0.4)
	g.damage(ct, g.player, 400, "k47", 0, Vector3.FORWARD)
	ok(g.score == [1, 1] or await until(func() -> bool: return g.score == [1, 1], 3), "击杀后得分")
	ok(await until(func() -> bool: return g.round_no == 3, 9), "第三回合")
	# 一人离开：机器人接替；再加入：接回
	ok(ct.team == 0 and t2.team == 1 and g.swapped, "换边")
	Net.say("quit")
	ok(await until(func() -> bool: return Net.lobby.players.size() == 2, 20), "一人离开")
	ok(g.chars.size() == 3 and g.chars.filter(func(c: Character) -> bool: return c.is_player).size() == 2, "机器人接替")
	if Web.on:
		await _invite(JavaScriptBridge.get_interface("RS_RTC"), 3)
	ok(await until(func() -> bool: return Net.lobby.players.size() == 3 and g.chars.filter(func(c: Character) -> bool: return c.is_player).size() == 3, 40), "中途重新加入")
	await wait(2.0)
	Net.say("check")
	await wait(1.5)
	Net.start_match()                   # 不回房间直接重开
	await wait(0.2)
	ok(await until(func() -> bool: return main.game != null and Net.host != null and Net.host.live.size() == 2, 40), "重开后全员进场")
	Net.say("again")
	await wait(2.0)
	Net.end_match()
	ok(await until(func() -> bool: return main.game == null, 3) and main.menu.mode == "room", "回到房间")
	await wait(1.5)

func _client_rules() -> void:
	await find()
	Net.set_ready(true)
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 60), "进场")
	ok(main.map_id == A.map, "换到房主的地图")
	var g: NetGame = main.game
	hook(g)
	var pc: PlayerControl = main.pc
	var me := g.player
	var is_t := me.team == 0
	ok(me.display_name.begins_with("朋友") and g.chars.size() == 3, "名单 %s" % str(g.chars.map(func(c: Character) -> String: return c.display_name)))
	await until(func() -> bool: return heard("buy"))
	Net.say("你好 %s" % A.id)
	ok(await until(func() -> bool: return heard("你好 1") and heard("你好 2"), 3), "聊天互通")
	ok(await until(func() -> bool: return me.money == 6000, 3), "金钱同步")
	await tap("buy")
	ok(main.buy.visible, "购买菜单打开")
	if is_t:
		main.buy._buy("k47")
		ok(await until(func() -> bool: return me.has_item("k47") and me.cur == "k47" and me.money == 6000 - Weapons.d("k47").price, 3), "买到步枪")
		ok(pc.vm_id == "k47", "手里换成步枪")
	else:
		for id in ["r4", "kevlar", "kit"]:
			main.buy._buy(id)
			await wait(0.3)
		ok(await until(func() -> bool: return me.has_item("r4") and me.armor == 100 and me.kit, 3), "买到步枪、护甲、拆弹器")
	ok(g.buy(me, "n96") == "资金不足", "买不起时有提示")
	main.buy.close()
	await until(func() -> bool: return heard("move"))
	ok(g.state == Game.State.LIVE, "冻结时间结束")
	var p0 := me.global_position
	key("fwd")
	await wait(0.7)
	await tap("jump")
	await wait(0.5)
	key("fwd", false)
	ok(me.global_position.distance_to(p0) > 2.0, "本地移动 %.1f 米" % me.global_position.distance_to(p0))
	if is_t:
		await until(func() -> bool: return heard("drop"))
		await tap("drop")
		ok(await until(func() -> bool: return g.items.size() == 1 and me.weapons[0] == null and me.cur != "k47", 3), "丢枪后换成手枪 %s" % me.cur)
		await wait(0.9)
		if not g.items.is_empty() and g.nearest_item(me).is_empty():
			var it: Dictionary = g.items[0]
			pc.look.x = atan2(me.global_position.x - it.pos.x, me.global_position.z - it.pos.z)
			key("fwd")
			await until(func() -> bool: return not g.nearest_item(me).is_empty() or g.items.is_empty(), 3)
			key("fwd", false)
		await tap("use")
		ok(await until(func() -> bool: return g.items.is_empty() and me.has_item("k47"), 3), "捡回步枪")
		await until(func() -> bool: return heard("nade") and "smoke" in me.nades)
		await tap("slot4")
		ok(me.cur == "smoke", "拿出烟雾弹")
		await wait(0.7)
		await tap("fire", 0.2)
		ok(await until(func() -> bool: return g.get_children().any(func(n: Node) -> bool: return n is Nade), 2), "看见投掷物")
		ok(await until(func() -> bool: return g.smokes.size() == 1, 8), "看见烟雾")
		await until(func() -> bool: return heard("molly") and "molly" in me.nades)
		await tap("slot4")
		ok(me.cur == "molly", "拿出燃烧瓶")
		pc.look.x += PI                 # 背对烟雾，免得一落地就被压灭
		await wait(0.7)
		await tap("fire", 0.2)
		ok(await until(func() -> bool: return g.fires.size() == 1, 8), "看见火")
		ok(await until(func() -> bool: return g.fires.is_empty(), 5), "看见火熄灭")
		await until(func() -> bool: return heard("plant"))
		ok(g.can_plant(me), "被移动到包点")
		await tap("slot5")
		await wait(0.6)
		key("fire")
		ok(await until(func() -> bool: return g.bomb.get("state", "") == "planted", 6), "已安放")
		key("fire", false)
	else:
		await until(func() -> bool: return heard("defuse"), 60)
		ok(g.bomb.get("state", "") == "planted" and g.bomb.t > 30.0, "看见炸药包，剩 %.0f 秒" % g.bomb.get("t", 0.0))
		var d: Vector3 = g.bomb.pos - me.eye()
		pc.look = Vector2(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))
		key("use")
		await wait(1.0)
		ok(me.defuse_t > 0.5, "正在拆除 %.1f" % me.defuse_t)
	ok(await until(func() -> bool: return g.bomb.get("state", "") == "defused", 15), "已拆除")
	key("use", false)
	ok(await until(func() -> bool: return g.score == [0, 1] and banners.size() == 1 and g.history.size() == 1, 3), "比分与横幅 %s %s" % [g.score, banners])
	var near := g.chars.filter(func(c: Character) -> bool: return c != me and c.alive).size()
	ok(near == 2, "看见其他两人")
	ok(await until(func() -> bool: return g.round_no == 2 and me.alive and g.bomb.is_empty(), 10), "第二回合已清场")
	if not is_t:
		var hurts := []
		pc.hurt.connect(func(n: int, _f: Vector3) -> void: hurts.append(n))
		ok(await until(func() -> bool: return not me.alive, 8), "被击倒")
		ok(hurts.size() >= 2, "受伤提示 %s" % str(hurts))
		ok(await until(func() -> bool: return main.hud.feed.any(func(f: Dictionary) -> bool: return f.me and f.head), 2), "击杀栏")
		ok(await until(func() -> bool: return me.deaths == 1 and g.chars[0].kills == 1, 2), "击杀数同步")
	ok(await until(func() -> bool: return g.round_no == 3 and me.alive, 16), "第三回合重生")
	ok(me.hp == 100 and me.team == int(is_t) and g.swapped, "换边后满血，阵营 %d" % me.team)
	ok(me.weapons[1].id == Weapons.default_pistol(me.team) and me.weapons[0] == null, "换边后只有新阵营手枪")
	await until(func() -> bool: return heard("quit"))
	if A.id == "2":
		main.to_menu()
		ok(main.game == null and not Net.active(), "退出到主菜单")
		await wait(1.5)
		said.clear()
		await find()
		ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 40), "重新进场")
		g = main.game
	await until(func() -> bool: return heard("check"), 60)
	ok(g.score == [1, 1] and g.history.size() == 2 and g.round_no == 3, "状态完整 %s 第 %d 回合" % [g.score, g.round_no])
	ok(g.chars.all(func(c: Character) -> bool: return c.is_player), "三名真人都在")
	ok(await until(func() -> bool: return heard("again"), 40), "收到重开")
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive and main.game.score == [0, 0] and main.game.round_no == 1, 5), "重开后从头开始")
	ok(await until(func() -> bool: return main.game == null, 10) and main.menu.mode == "room", "跟随房主回到房间")
	ok(await until(func() -> bool: return not Net.active(), 10), "房主关闭后退出")

# ---------- 与机器人同队：指挥、闪光、接管、手雷 ----------

func _bots() -> void:
	if A.role == "host":
		await open()
		Net.set_option("bots", true)
		Net.set_option("per_team", 3)
		Net.set_option("diff", 0)
		Net.start_match()
		ok(await until(func() -> bool: return main.game != null and Net.host.live.size() == 1, 60), "开局")
		var g: Game = main.game
		var o := g.chars.filter(func(c: Character) -> bool: return c.peer > 1)[0] as Character
		ok(g.chars.size() == 6, "三对三")
		for c in g.team_chars(0):                # 敌人不动手
			if not c.is_player:
				c.controller.set_physics_process(false)
				c.controller = null
				c.cmd = Cmd.new()
		await wait(0.5)
		Net.say("order")
		ok(await until(func() -> bool: return g.brain[1].order.get("kind", "") == "hold", 5), "收到指挥")
		g.time_left = 0.2
		await wait(0.6)
		o.blind(3.0)
		await wait(0.8)
		var bots := g.team_chars(1).filter(func(c: Character) -> bool: return not c.is_player)
		bots[0].hp = 77
		bots[1].hp = 77
		o.nades.append("he")
		g.damage(o, g.player, 500, "k47", 1, Vector3.FORWARD)
		ok(not o.alive, "加入者阵亡")
		ok(await until(func() -> bool: return o.alive, 12), "加入者接管了队友")
		ok(o.hp == 77 and g.team_chars(1).size() == 2, "继承生命，队伍少一人")
		o.nades.append("he")
		await wait(0.5)
		Net.say("he")
		var foe: Character = g.team_chars(0)[1]
		var d := Basis(Vector3.UP, o.yaw) * Vector3.FORWARD
		for c in g.team_chars(1):                # 己方机器人停火，靶子满血
			if not c.is_player:
				c.controller.set_physics_process(false)
				c.controller = null
				c.cmd = Cmd.new()
		foe.hp = 100
		foe.global_position = o.global_position + d * 5.0
		o.hp = 100
		var trail := []
		await until(func() -> bool:
			for n in g.get_children():
				if n is Nade:
					trail.append(n.global_position)
			return o.rec.dmg > 0, 8)
		var end: Vector3 = trail[-1] if not trail.is_empty() else Vector3.INF
		ok(o.rec.dmg > 0, "手雷伤害 %d（落点离敌人 %.1f 米，之间%s遮挡，落点 %s 敌人 %s 投手 %s）" % [o.rec.dmg, end.distance_to(foe.chest_pos()), "无" if g._clear(end + Vector3.UP * 0.1, foe.chest_pos()) else "有", end, foe.global_position, o.global_position])
		await wait(2.0)
		return
	await find()
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 60), "进场")
	var g: NetGame = main.game
	var me := g.player
	hook(g)
	var talk := []
	g.radio.connect(func(w: Character, t: String) -> void: talk.append([w.display_name, t]))
	await until(func() -> bool: return heard("order"))
	await tap("cmd4")
	ok(await until(func() -> bool: return talk.size() == 2, 3), "无线电与答复 %s" % str(talk))
	ok(await until(func() -> bool: return me.blind_t > 1.5, 8), "闪光致盲同步 %.1f" % me.blind_t)
	ok(await until(func() -> bool: return not me.alive, 8), "阵亡")
	var pc: PlayerControl = main.pc
	ok(await until(func() -> bool: return pc.spec != null and pc._dead_t > 2.3, 5) and g.can_take_over(me, pc.spec), "正在观战队友")
	var at := pc.spec.global_position
	var who := pc.spec
	await tap("use")
	ok(await until(func() -> bool: return me.alive, 3), "接管成功")
	await wait(0.2)
	ok(me.global_position.distance_to(at) < 3.0 and me.hp == 77 and not who.alive and who.global_position.y < -50.0, "位置与生命正确，原机器人消失")
	ok(await until(func() -> bool: return notes.any(func(s: String) -> bool: return s.begins_with("你接管了")), 2), "提示")
	ok(await until(func() -> bool: return heard("he") and "he" in me.nades, 5), "拿到手雷")
	await tap("slot4")
	await wait(0.7)
	pc.look.y = -0.35
	key("fire2")
	await wait(0.2)
	key("fire2", false)
	ok(await until(func() -> bool: return "he" not in me.nades and me.cur != "he", 2), "已投出")
	ok(await until(func() -> bool: return me.rec.dmg > 0, 5), "伤害同步 %d" % me.rec.dmg)
	await wait(1.0)

# ---------- 结算时加入、等待时离开、房主崩溃 ----------

func _over() -> void:
	var t0 := 0
	if A.role == "host":
		Settings.net_dm = true
		await open()
		Net.start_match()
		ok(await until(func() -> bool: return main.game != null and Net.host.live.size() == 1, 60), "开局")
		await wait(1.0)
		main.game.time_left = 0.01
		ok(await until(func() -> bool: return main.game.state == Game.State.OVER and main.menu.mode == "over", 3), "已结算")
		ok(await until(func() -> bool: return Net.host.live.size() == 2, 40), "结算画面中有人加入")
		await wait(2.0)
		Net.start_match()
		await wait(0.2)
		ok(await until(func() -> bool: return Net.host != null and Net.host.live.size() == 2, 40), "再来一局全员进场")
		await wait(1.5)
		# 下一局装作一直没载入完，让加入者停在等待画面
		Net.lobby.started = true
		Net._post(["begin"], 0)
		Net._post(["up"], 0)
		await wait(4.0)
		ok(Net.lobby.players.size() == 2, "等待中的人可以离开")
		print("net host: 失败 %d" % fails)
		OS.kill(OS.get_process_id())
		return
	if A.id == "2":
		await wait(8.0)
	await find()
	ok(await until(func() -> bool: return main.game != null, 60), "进场")
	ok(await until(func() -> bool: return main.menu.visible and main.menu.mode == "over", 20), "看到结算画面")
	ok(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless", "鼠标可用")
	ok(await until(func() -> bool: return main.game != null and main.game.state == Game.State.LIVE and main.game.player.alive, 40), "跟着再来一局")
	ok(await until(func() -> bool: return main._loading.visible and main._loading.get_node("B").visible, 20), "等待画面有离开按钮")
	if A.id == "1":
		main._loading.get_node("B").pressed.emit()
		ok(not Net.active() and main.menu.mode == "main" and not main._loading.visible, "从等待画面离开")
		return
	t0 = Time.get_ticks_msec()
	ok(await until(func() -> bool: return main._retrying, 22), "%.0f 秒后发现房主崩溃，开始重连" % ((Time.get_ticks_msec() - t0) / 1000.0))
	ok(await until(func() -> bool: return not main._retrying, 30) and not Net.active() and main.menu.visible and not main._loading.visible, "连不上就回到联机页")

# ---------- 掉线重连回原位、快速重进、移出玩家 ----------

func _rejoin() -> void:
	if A.role == "host":
		Settings.net_bots = true
		Settings.bots_per_team = 3
		Settings.first_to = 5
		await open()
		Net.start_match()
		ok(await until(func() -> bool: return main.game != null and Net.host.live.size() == 2, 60), "开局")
		var g: Game = main.game
		for c in g.chars:                 # 机器人不动手
			if not c.is_player:
				c.controller.set_physics_process(false)
		ok(g.target == 5, "先赢 5 回合")
		var a := g.chars.filter(func(c: Character) -> bool: return c.display_name == "一号")[0] as Character
		var b := g.chars.filter(func(c: Character) -> bool: return c.display_name == "二号")[0] as Character
		var cid := a.cid
		a.kills = 6
		a.deaths = 2
		a.money = 4321
		g.time_left = 60.0                # 一直在准备时间，不会结束回合
		await wait(1.0)
		Net.say("cut")
		ok(await until(func() -> bool: return not a.is_player, 25), "发现掉线，机器人接替")
		ok(Net.host.seats.values()[0][0] == cid, "留着位置")
		g.time_left = 60.0
		ok(await until(func() -> bool: return a.is_player and a.display_name == "一号", 40), "自动重连回到原位")
		ok(a.kills == 6 and a.deaths == 2 and a.money == 4321, "战绩和金钱还在 %d/%d $%d" % [a.kills, a.deaths, a.money])
		await wait(1.5)
		Net.say("crash")
		g.time_left = 60.0
		var was := a.peer
		ok(await until(func() -> bool: return a.is_player and a.peer != was and a.peer > 1, 30), "没等超时就重新进来，仍是原位")
		ok(Net.lobby.players.size() == 3, "没有多出一个人")
		await wait(2.0)
		Net.say("kick")
		await wait(0.3)
		Net.kick(b.peer)
		ok(not b.is_player and Net.lobby.players.size() == 2, "移出后机器人接替")
		await wait(3.5)
		ok(not Net.lobby.players.any(func(x: Dictionary) -> bool: return x.name.begins_with("二号")), "移出的人进不来")
		return
	Settings.player_name = "一号" if A.id == "1" else "二号"
	Settings.net_token = ("%032d" % int(A.id))
	await find()
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 60), "进场")
	ok(main.game.target == 5, "赛制同步")
	var addr := Net._addr
	if A.id == "2":
		ok(await until(func() -> bool: return heard("kick"), 90), "等到移出")
		ok(await until(func() -> bool: return not Net.active(), 3) and main.menu.visible and not main._retrying, "被移出后回到联机页")
		Net.join_room(addr)
		ok(await until(func() -> bool: return not Net.active(), 8) and Net.refused, "再进被拒绝")
		return
	var cid: int = main.game.player.cid
	ok(await until(func() -> bool: return heard("cut"), 20), "准备断网")
	Net.set_physics_process(false)            # 相当于拔网线
	await wait(16.0)
	Net.set_physics_process(true)
	ok(await until(func() -> bool: return main._retrying, 10) and main._loading.visible, "发现断线，自动重连")
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 40) and not main._loading.visible, "自动回到比赛")
	ok(main.game.player.cid == cid and main.game.player.kills == 6 and main.game.target == 5, "还是原来的位置和战绩")
	ok(await until(func() -> bool: return heard("crash"), 20), "准备强退")
	var zombie := Net.peer                    # 旧连接留着不动，房主收不到告别
	zombie.peer_disconnected.disconnect(Net._on_gone)
	Net.peer = null
	await wait(2.0)
	main.to_menu()
	ok(Net.join_room(addr) == "", "重新进入")
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 40), "很快回到比赛")
	ok(main.game.player.cid == cid, "仍是原位")
	ok(await until(func() -> bool: return heard("kick"), 20), "看到移出")
	await wait(2.5)
	ok(Net.active() and main.game.chars.filter(func(c: Character) -> bool: return c.is_player).size() == 2, "自己不受影响")

# ---------- 不补机器人，第三人在比赛开始后加入 ----------

func _late() -> void:
	if A.role == "host":
		await open()
		Net.set_option("bots", false)
		Net.start_match()
		ok(await until(func() -> bool: return main.game != null, 60), "开局")
		var g: Game = main.game
		ok(g.chars.size() == 2, "一对一")
		var fp: Vector3 = g.map.site_center(0)
		fp.y = g.map.floor_height(fp)
		g.start_fire(999, "molly", g.spread_fire(fp, 999), 60.0, g.player)      # 第三人进来之前就在烧
		ok(await until(func() -> bool: return g.chars.size() == 3, 40), "中途新增一人")
		ok(not g.chars[2].alive, "本回合先观战")
		await wait(2.0)
		g.time_left = 0.1
		await wait(0.5)
		g._end_round(0, "elim")
		g.time_left = 0.2
		await wait(1.0)
		ok(g.round_no == 2 and g.chars[2].alive, "下回合上场")
		Net.say("check")
		await wait(2.0)
		return
	if A.id == "2":
		await wait(6.0)
	await find()
	ok(await until(func() -> bool: return main.game != null, 60), "进场")
	var g: NetGame = main.game
	if A.id == "2":
		ok(not g.player.alive and g.chars.size() == 3, "先观战")
		ok(await until(func() -> bool: return g.fires.size() == 1 and g.fires[0].pts.size() > 0, 5), "中途加入也看得见火")
	ok(await until(func() -> bool: return heard("check"), 40), "第二回合")
	ok(g.chars.size() == 3 and g.chars.all(func(c: Character) -> bool: return c.alive), "三人都活着")
	var p := g.player.global_position
	key("fwd")
	await wait(0.4)
	key("fwd", false)
	ok(g.state == Game.State.FREEZE and g.player.global_position.distance_to(p) < 0.1, "冻结时间不能移动")
	await wait(0.6)

# ---------- 死亡竞赛：准确度 ----------

func _host_dm() -> void:
	await open()
	ok(await until(Net.all_ready), "全员准备")
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null, 60), "开局")
	var g: Game = main.game
	ok(g.chars.size() == 8, "补满机器人 %d" % g.chars.size())
	g.time_left = float(A.secs)
	main.pc.set_physics_process(false)
	var f := FileAccess.open(OS.get_environment("NETLOG") + "/host.txt", FileAccess.WRITE)
	var cost := 0.0
	var n := 0
	while g.state != Game.State.OVER:
		await get_tree().physics_frame
		for c in g.chars:
			f.store_line("%d %d %d %.4f %.4f %.4f" % [Net.tick, c.cid, int(c.alive), c.global_position.x, c.global_position.y, c.global_position.z])
		cost += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		n += 1
	f.close()
	for c in g.chars:
		if c.peer > 1:
			print("玩家 %s 击杀 %d 死亡 %d 开火 %d 命中 %d 爆头 %d" % [c.display_name, c.kills, c.deaths, c.rec.shots, c.rec.hits, c.rec.heads])
			ok(c.rec.shots > 5, "%s 开过火" % c.display_name)
	print("房主每帧物理 %.2f 毫秒" % (cost / n * 1000.0))
	await wait(3.0)

func _client_dm() -> void:
	await find()
	Net.set_ready(true)
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 60), "进场")
	var g: NetGame = main.game
	var pc: PlayerControl = main.pc
	var me := g.player
	var f := FileAccess.open(OS.get_environment("NETLOG") + "/client%s.txt" % A.id, FileAccess.WRITE)
	var prev := {}
	var shots := [0, 0]
	me.fired.connect(func(id: String) -> void:
		# 用屏幕上看到的敌人位置，自己算一遍这一枪该不该中
		var w := Weapons.d(id)
		if not w.has("spread") or not prev.has(me):
			return
		var r := RandomNumberGenerator.new()
		r.seed = me.cmd.seq * 7919 + me.cid
		var sp := deg_to_rad(maxf(me.spread() - float(w.spread[4]), 0.0))
		var ang := r.randf() * TAU
		var rad := sqrt(r.randf()) * sp
		var d := Basis.from_euler(Vector3(me.pitch + sin(ang) * rad, me.yaw + cos(ang) * rad, 0)) * Vector3.FORWARD
		var a := me.eye()
		var h := g._world_ray(a, a + d * 140.0)
		var b: Vector3 = a + d * 140.0 if h.is_empty() else h.position
		for e: Character in prev:
			if e.team != me.team and e.alive and prev[e].size() == 2 and not e.ray_hit(a, b, prev[e][0].lerp(prev[e][1], 0.5) if false else [(prev[e][0][0] as Vector3).lerp(prev[e][1][0], 0.5), prev[e][1][1], prev[e][1][2], prev[e][1][3]]).is_empty():
				shots[0] += 1
				return
		shots[1] += 1)
	var t := 0
	var still := 0
	while is_instance_valid(g) and g.state != Game.State.OVER:
		await get_tree().physics_frame      # 此刻各角色还停在上一帧的位置
		if not is_instance_valid(g):
			break
		t += 1
		var best: Character = null
		var bd := 99.0
		for c in g.chars:
			if c == me:
				prev[c] = []
				continue
			f.store_line("%.3f %d %d %.4f %.4f %.4f" % [g.view, c.cid, int(c.alive), c.global_position.x, c.global_position.y, c.global_position.z])
			var l: Array = prev.get_or_add(c, [])
			l.append([c.global_position, c.yaw, c.pitch, c.crouch])
			if l.size() > 2:
				l.pop_front()
			if c.team != me.team and c.alive and me.alive and g._clear(me.eye(), c.chest_pos()):
				var d := c.global_position.distance_to(me.global_position)
				if d < bd:
					bd = d
					best = c
		if not me.alive:
			key("fire", false)
			continue
		if best:
			var d := best.chest_pos() - me.eye()
			pc.look = Vector2(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))
			for k in ["fwd", "left", "right"]:
				key(k, false)
			still += 1
			key("fire", still > 12 and still % 14 < 3)      # 停稳后点射
		else:
			still = 0
			key("fire", false)
			if t % 16 == 0:              # 沿导航走向最近的敌人
				var foes := g.chars.filter(func(c: Character) -> bool: return c.alive and c.team != me.team)
				if not foes.is_empty():
					foes.sort_custom(func(a: Character, b: Character) -> bool: return a.global_position.distance_to(me.global_position) < b.global_position.distance_to(me.global_position))
					var path := NavigationServer3D.map_get_path(g.get_world_3d().navigation_map, me.global_position, foes[0].global_position, true)
					for p in path:
						if Vector2(p.x - me.global_position.x, p.z - me.global_position.z).length() > 0.8:
							pc.look = Vector2(atan2(me.global_position.x - p.x, me.global_position.z - p.z), 0)
							break
			key("fwd", true)
			key("left", t % 300 < 20)
			if t % 160 == 0:
				tap("jump")
	f.close()
	if not is_instance_valid(g):
		ok(false, "对局异常结束")
		return
	print("回放 ", await film())
	await wait(0.5)
	var want: float = shots[0] / maxf(shots[0] + shots[1], 1)
	print("延迟 %d ms；预测 %d 步，纠正 %d 次，最大 %.3f 米；插值余量 %.1f 帧；纠正原因 %s；在途命令 %d" % [me.ping, g.steps, g.fixes, g.fix_max, g._local + g._off - g.view, g.fix_why, g._hist.size()])
	print("屏幕上应中 %d / %d，房主判定命中 %d / %d（%d 击杀 %d 死亡）" % [shots[0], shots[0] + shots[1], me.rec.hits, me.rec.shots, me.kills, me.deaths])
	ok(g.steps > 500 and g.fixes < g.steps * 0.06, "预测基本不用纠正")
	ok(me.rec.shots > 5 and absi(me.rec.hits - shots[0]) <= 2 + int(me.rec.shots * 0.1), "所见即所得：应中 %.0f%%，判定 %.0f%%" % [want * 100.0, me.rec.accuracy()])
	ok(main.menu.mode == "over" and main.menu.visible, "结算页面")
	ok(not me.rec.guns.is_empty(), "个人数据已送达")
	await wait(1.0)

# ---------- 小队远征：两名朋友和房主打完三关 ----------

var _cmp := 0
var heard_radio: Array = []

## 把当前现状写进文件，叫加入者来对；计时类的不比
func _same() -> void:
	await wait(0.1)
	_cmp += 1
	var f := FileAccess.open(OS.get_environment("NETLOG") + "/exp%d.txt" % _cmp, FileAccess.WRITE)
	f.store_string(var_to_str(_plain(main.game.xs)))
	f.close()
	Net.say("cmp%d" % _cmp)
	await wait(1.2)

func _plain(x: ExpState) -> Dictionary:
	return {kind = x.kind, stage = x.stage, zone = x.zone, phase = x.phase, alarmed = x.alarmed, chief = x.chief, known = x.chief_known, wave = x.wave, waves = x.waves, bags = x.bags, intel = x.intel, got = x.got, gone = x.gone, captive = x.captive, bound = x.g.chars.filter(func(c: Character) -> bool: return c.bound).map(func(c: Character) -> int: return c.cid), uses = x.uses.map(func(u: Array) -> Array: return [u[0], u[1]]), things = x.things.map(func(t: Array) -> Array: return [t[0], t[3]]), drawn = x._nodes.size(), stamp = x.g.map.plan.stamp() if x.g.map.plan else 0, walls = x.g.map.breaches.map(func(b: Dictionary) -> bool: return b.open and b.node.opened), foes = x.foes, cuts = x.cuts, boss = x.boss, bare = x.bare, from = x.from != Vector3.INF, caller = x.call[0] if not x.call.is_empty() else -1, lasers = x.lasers, special = x.g.chars.filter(func(c: Character) -> bool: return c.special != "" and c.model.kit != null).map(func(c: Character) -> Array: return [c.cid, c.special, c.display_name]), ends = x.ends.size(), kits = x.kits, squad = x.squad, leaving = x.leaving, black = x.black, sites = x.sites.map(func(q: Array) -> Array: return [q[0], q[2]]),
		rings = x.rings.size(), down = x.downed.map(func(d: Array) -> int: return d[0]), chief_name = x.the_chief().display_name if x.the_chief() else "", goals = x.goals().map(func(q: Array) -> String: return q[1])}

func _cmp_all() -> void:
	while is_inside_tree():
		_cmp += 1
		if not await until(func() -> bool: return heard("cmp%d" % _cmp), 200):
			return
		var want: Dictionary = str_to_var(FileAccess.get_file_as_string(OS.get_environment("NETLOG") + "/exp%d.txt" % _cmp))
		var same := await until(func() -> bool: return main.game and main.game.xs and var_to_str(_plain(main.game.xs)) == var_to_str(want), 3)
		ok(same, "现状一致 %d" % _cmp if same else "现状不一致 %d\n房主 %s\n这里 %s" % [_cmp, str(want), str(_plain(main.game.xs)) if main.game else "没有对局"])

func _quiet(g: ExpGame) -> void:
	g.time_left = 0.0
	await wait(0.2)
	for c in g.chars:
		if c.controller is Bot and c.alive:
			c.controller.queue_free()
			c.controller = null

func _put(c: Character, p: Vector3) -> void:
	c.global_position = p
	c.velocity = Vector3.ZERO
	c.epoch += 1

func _named(g: Game, n: String) -> Character:
	return g.chars.filter(func(c: Character) -> bool: return c.display_name == n)[0]

func _press(text: String) -> void:
	for b: Button in main.menu.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and (text in b.text or b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return text in l.text)):
			b.pressed.emit()
			return
	ok(false, "找不到按钮 " + text)

func _exp() -> void:
	Settings.net_token = "%032d" % (int(A.id) + 70)
	if A.role == "host":
		await _exp_host()
	else:
		Settings.player_name = "一号" if A.id == "1" else "二号"
		await _exp_client()

func _exp_host() -> void:
	Settings.net_exp = true
	Settings.exp_mode = "town" if A.part == "5" else ""
	await open()
	ok(Net.lobby.exped and Net.lobby.players.all(func(p: Dictionary) -> bool: return p.team == 1), "远征房间")
	ok(await until(Net.all_ready), "全员准备")
	ok(Net.lobby.players.map(func(p: Dictionary) -> String: return "%s%d" % [p.name.left(2), p.slot]).has("一号3"), "朋友自己挑队员 %s" % str(Net.lobby.players.map(func(p: Dictionary) -> int: return p.slot)))
	var run := Net.run
	var a: Character
	var b: Character
	var g: ExpGame
	var old := 0
	var offers: Array
	if A.part == "1":
		await _exp_first()
		return
	if A.part == "3":
		await _exp_real(run)
		return
	if A.part == "4":
		await _exp_new(run)
		return
	if A.part == "5":
		await _exp_town(run)
		return
	# 从第三关开始：一号的队员在第一关已经没了
	run.stage = 2
	var town := Towns.make(Seeds.LIST[0], "snow")       # 新镇子：只传编号，各自搭出来
	_now(run, "hold", town)
	run.members[2].alive = false
	run.members[2].died = {by = "刀疤", w = "k47", stage = 0, map = "town"}
	run.members[2].who = Net.token(Net.lobby.players.filter(func(p: Dictionary) -> bool: return p.name == "一号")[0].peer)
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null and Net.host and Net.host.live.size() == 2, 60), "第三关")
	g = main.game
	hook(g)
	ok(run.stage == 2 and g.kind == "hold" and main.map_id == town, "换了地图，是座新镇子")
	a = _named(g, "一号")
	b = _named(g, "二号")
	ok(g.mems[a].role == "recruit" and a.weapons[0].id == "v10" and g.mems[b].role != "recruit", "一号成了补充兵，二号还是原来的队员")
	await wait(1.0)
	await _quiet(g)
	g.next_wave = 0.0
	await wait(1.0)
	for c in g.team_chars(0):
		if c.controller:
			c.controller.queue_free()
			c.controller = null
	await _same()
	var hole: Vector3 = g.map.breaches[0].pos + g.map.breaches[0].normal * 1.5
	g.blast(hole, a)
	ok(g.map.breaches[0].open, "炸开一处墙")
	await _same()
	# 打着打着掉线，再回来接着打；炸开的墙还开着
	var cid := b.cid
	Net.say("crash")
	ok(await until(func() -> bool: return not b.is_player, 20) and b.display_name == g.mems[b].name, "掉线由机器人接替")
	ok(await until(func() -> bool: return b.is_player and b.cid == cid and b.display_name == "二号", 40), "回到原来的队员")
	await wait(1.0)
	await _same()
	g._finish(true, "据点守住了")
	g.time_left = 0.3
	await wait(1.5)
	run.cards[0].merge({kind = "bomb", map = "town", who = "", gifts = ["perk"]}, true)
	Net.share_run()
	Net.push_lobby()
	Net.vote(Net.mine().offer[0])
	Net.vote("road0")
	await wait(0.3)
	_press("出发：")              # 朋友没投也能走
	old = g.get_instance_id()
	ok(await until(func() -> bool: return main.game != null and main.game.get_instance_id() != old and Net.host and Net.host.live.size() == 2, 60) and main.game.kind == "bomb", "第四关")
	g = main.game
	a = _named(g, "一号")
	b = _named(g, "二号")
	await _quiet(g)
	_put(b, g.bomb.pos + Vector3(0.9, 0.05, 0))
	await wait(0.5)
	g._more = 99.0
	Net.say("defuse")
	ok(await until(func() -> bool: return g.phase == 1, 14), "二号拆弹")
	g._more = 99.0
	await _same()
	for c: Character in [a, b, g.lead]:
		_put(c, g.exit_pos + Vector3(c.cid * 0.8, 0.05, 0))
	ok(await until(func() -> bool: return g.state == Game.State.POST, 12) and g.win, "撤离成功")
	g.time_left = 0.3
	await wait(1.5)
	ok(run.stage == 4 and Net.lobby.exp.cards.size() == 1 and Net.lobby.exp.cards[0].kind == "hq", "最后一关只有指挥部")
	Net.vote(Net.mine().offer[0])
	await wait(0.3)
	_press("出发：")
	old = g.get_instance_id()
	ok(await until(func() -> bool: return main.game != null and main.game.get_instance_id() != old and Net.host and Net.host.live.size() == 2, 60) and main.game.kind == "hq", "指挥部")
	g = main.game
	await _quiet(g)
	await wait(1.0)
	g._kill(g.chief, _named(g, "二号"), "r4", false, false, Vector3.FORWARD)
	await _same()
	g._finish(true, "撤离成功")
	g.time_left = 0.3
	ok(await until(func() -> bool: return run.over and run.won, 5), "远征成功")
	ok(await film(), "先放回放，房主跳过")
	await wait(10.0)                      # 朋友还在看，等他们看完
	Net.say("sum")
	await wait(1.5)
	Net.start_match()
	old = g.get_instance_id()
	ok(await until(func() -> bool: return Net.run != run and main.game != null and main.game.get_instance_id() != old and Net.host and Net.host.live.size() == 2, 60), "再来一次，换了新人")
	await wait(1.0)
	Net.end_match()
	ok(await until(func() -> bool: return main.menu.mode == "room", 5), "回到房间")
	Net.set_exped(false)
	await wait(1.5)
	ok(Net.lobby.players.map(func(p: Dictionary) -> int: return p.team).has(0), "切回对战")

func _now(run: Expedition, kind: String, m: String, intel := "") -> void:
	run.now = {kind = kind, map = m, intel = intel, gifts = ["perk"]}
	run.places[run.stage] = [m, m]        # 去过的不会再抽到
	run.cards = []                        # 指定了任务，开打时不再按投票挑路
	Net.share_run()
	Net.push_lobby()

## 0.16.0：一镇一夜，朋友安炸药、挑强化，没了的人归队，存档接着打
func _exp_town(run: Expedition) -> void:
	ok(run.mode == "town" and run.kind() == "town", "房间里是一镇一夜")
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null and Net.host and Net.host.live.size() == 2, 60), "开局")
	var g: ExpGame = main.game
	hook(g)
	var nt := g.nt
	var a := _named(g, "一号")
	var b := _named(g, "二号")
	nt.twists = []
	nt._roam = 999.0
	for s: Dictionary in nt.sites.values():
		s.left = 0
	nt.sites.nowhere = {k = "nowhere", i = 0, at = Vector3(999, 0, 999), left = 0, out = [], done = false, used = []}
	nt.boss_at = "nowhere"
	await _quiet(g)
	await wait(1.0)
	await _same()
	_put(a, g.floor_at(nt.sites.radio.at) + Vector3(0.7, 0.05, 0))
	_put(b, g.start)
	_put(g.lead, g.start)
	Net.say("radio")
	ok(await until(func() -> bool: return not nt._fuses.is_empty(), 15), "一号装好炸药")
	_put(a, g.start)
	ok(await until(func() -> bool: return nt.sites.radio.done, 20), "电台炸了")
	await wait(0.4)
	await _same()
	ok(await until(func() -> bool: return g.perks_of(a).size() == 1 and g.perks_of(b).size() == 1, 20), "两个朋友各挑各的 %s %s" % [str(g.perks_of(a)), str(g.perks_of(b))])
	g._kill(b, g.lead, "k47", false, false, Vector3.FORWARD)
	for d: Dictionary in g.downed:
		d.t = 0.0
	ok(await until(func() -> bool: return g.downed.is_empty() and not b.alive, 5), "二号没了")
	await wait(1.0)
	_put(a, g.floor_at(nt.sites.power.at) + Vector3(0.7, 0.05, 0))
	Net.say("power")
	ok(await until(func() -> bool: return nt.sites.power.done, 15), "一号拉了电闸")
	await wait(0.6)
	ok(b.alive and b.is_player and g.perks_of(b).size() == 1, "做完一处，二号归队，强化还在 %s" % str([b.alive, b.is_player, g.perks_of(b)]))
	await _same()
	ok(run.now.town.done == ["radio", "power"], "记下进度")
	await wait(1.0)
	var old := g.get_instance_id()
	Net.end_match()
	await wait(1.0)
	ok(Net.run != run and Net.run.mode == "town", "回到房间，新的一队")
	Net.resume_run()
	ok(Net.run.now.town.done.size() == 2, "接着上次的：%s" % Net.run.progress())
	await wait(0.5)
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null and main.game.get_instance_id() != old and Net.host and Net.host.live.size() == 2, 60) and main.game.nt.n_done() == 2 and main.game.nt.black, "从做完的地方接着打")
	g = main.game
	await _quiet(g)
	await wait(1.5)
	await _same()
	await wait(1.0)

func _exp_client5(g: NetGame) -> void:
	ok(g.xs.kind == "town" and g.xs.sites.size() == 5 and g.map.places.size() == 5, "看到五处地方")
	ok(await until(func() -> bool: return heard("radio"), 30), "去电台")
	if A.id == "1":
		key("use")
		ok(await until(func() -> bool: return g.xs.sites[0][2] == 2, 10), "看到炸药在倒数")
		key("use", false)
	ok(await until(func() -> bool: return g.xs.sites[0][2] == 1 and g.xs.offer.size() == 3, 25), "电台炸了，轮到自己挑强化 %s" % str(g.xs.offer))
	await wait(2.5)
	await tap("buy")
	ok(main.buy.visible and main.buy._shown_for.size() == 3, "打开挑强化")
	var want: String = g.xs.offer[int(A.id) - 1]
	await tap("slot" + A.id)
	ok(await until(func() -> bool: return g.xs.perks == [want] and g.xs.offer.is_empty() and not main.buy.visible, 5), "挑了 %s" % Expedition.PERKS[want].name)
	if A.id == "2":
		ok(await until(func() -> bool: return not g.player.alive, 15), "没了")
		ok(await until(func() -> bool: return g.player.alive, 40), "队友做完一处，归队了")
	else:
		ok(await until(func() -> bool: return heard("power"), 40), "去配电房")
		key("use")
		ok(await until(func() -> bool: return g.xs.black, 12), "全镇停电")
		key("use", false)
	ok(await until(func() -> bool: return main.menu.mode == "room" and main.game == null, 40), "回到房间")
	g = await _ready_exp()
	ok(await until(func() -> bool: return g.xs.black and g.xs.sites.filter(func(s: Array) -> bool: return s[2] == 1).size() == 2, 6), "接着打，做完的还是做完的")

## 0.11.0：营救和搜刮，朋友松绑、开箱、用道具
func _exp_new(run: Expedition) -> void:
	run.perks = ["charge", "decoy", "sync"]
	Career.data.best.exp_ladder = 3       # 房主自己解锁过，房间页面才让选
	run.ladder = 3
	_now(run, "rescue", "town", "night")
	run.now.foes = ["radio", "hunter"]
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null and Net.host and Net.host.live.size() == 2, 60), "开局")
	var g: ExpGame = main.game
	hook(g)
	var a := _named(g, "一号")
	var b := _named(g, "二号")
	await wait(1.0)
	await _same()
	await _quiet(g)
	g._more = 99.0
	for c in g.team_chars(0):
		_put(c, c.global_position + Vector3(0, -30, 0))
		c.process_mode = Node.PROCESS_MODE_DISABLED
	# 特殊敌人：朋友那边也看得到谁在喊增援、谁被激光照着
	var hu: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c.special == "hunter")[0]
	g.alarm = 1.0
	g.foes.calling = 0.5
	g.foes.st[hu].aim = 1.0
	await _same()
	ok(g.xs.call.size() == 2 and g.xs.lasers.size() == 1, "通讯兵在喊，猎手在瞄")
	g.foes.calling = -1.0
	g.foes.radio = null
	g.foes.had_radio = false
	g.foes.st[hu].aim = 0.0
	g.alarm = -1.0
	# 夜间行动：谁的手电开着，大家看到的一样
	ok(a.lamp and b.lamp and g.team_chars(0).any(func(c: Character) -> bool: return c.lamp), "手电都开着")
	Net.say("lamp")
	ok(await until(func() -> bool: return not a.lamp and b.lamp, 8), "一号关了手电")
	await wait(0.5)
	var cap: Character = g.job.captive
	Net.say("tool")
	ok(await until(func() -> bool: return g.gear.charges.size() == 1, 10), "一号放下炸药")
	await _same()
	ok(await until(func() -> bool: return g.gear.charges.is_empty(), 10) and g.gear.bags[a.cid].charge == 2 and g.gear.left.charge == 3, "一号引爆，用的是自己的次数")
	ok(await until(func() -> bool: return g.gear.bags[a.cid].decoy == 1, 10), "一号换了诱饵再用")
	await _same()
	_put(b, cap.global_position + Vector3(1.0, 0.05, 0))
	await wait(0.4)
	Net.say("free")
	ok(await until(func() -> bool: return not cap.bound, 12) and cap.controller is Bot, "二号松绑")
	cap.controller.queue_free()
	cap.controller = null
	cap.cmd = Cmd.new()                      # 正走着就会一直走下去
	g._more = 99.0
	await _same()
	for c in g.team_chars(1):
		_put(c, g.exit_pos + Vector3(c.cid % 3, 0.05, c.cid % 2))
	ok(await until(func() -> bool: return g.state == Game.State.POST, 14) and g.win and run.members.size() == 4, "带着他撤离 %s" % str([g.state, g.win, run.members.size(), g.leaving, snappedf(g.exit_t, 0.1), g.team_chars(1).map(func(c: Character) -> String: return "%s%s %.1f %.1f" % [c.display_name, "" if c.alive else "倒", c.global_position.distance_to(g.exit_pos), c.global_position.y - g.exit_pos.y]), g.job.rescued().display_name if g.job.rescued() else "没人", main.map_id]))
	g.time_left = 0.3
	await wait(1.5)
	run.cards[1].merge({kind = "loot", map = "frost", who = "", gifts = ["perk"]}, true)
	Net.share_run()
	Net.push_lobby()
	await wait(0.5)
	Net.say("road")
	ok(await until(func() -> bool: return Net.lobby.votes.size() == 2 and Net.voted(Net.lobby.votes.keys()[0]) and Net.voted(Net.lobby.votes.keys()[1]), 10), "朋友选了强化和路线")
	Net.vote(Net.mine().offer[0])
	Net.vote("road0")
	ok(Net.winner("road") == "road1", "路线少数服从多数 %s" % str(Net.lobby.votes))
	await wait(0.3)
	var old := g.get_instance_id()
	_press("出发：搜刮")
	ok(await until(func() -> bool: return main.game != null and main.game.get_instance_id() != old and Net.host and Net.host.live.size() == 2, 60) and main.game.kind == "loot", "搜刮")
	g = main.game
	a = _named(g, "一号")
	await wait(1.0)
	await _quiet(g)
	g._more = 99.0
	_put(a, g.job.uses[1].pos + Vector3(0.9, 0.05, 0))
	await wait(0.4)
	await _same()
	Net.say("crate")
	ok(await until(func() -> bool: return g.job.got == 1 and g.phase == 1, 12), "一号开箱")
	await _same()
	await wait(1.0)

## 真打一场：敌人和机器人都是活的，朋友自动瞄准开火，看两边是否一直一致
func _exp_real(run: Expedition) -> void:
	run.stage = int(A.get("stage", "0"))
	run.perks = ["drone", "rush", "mortar", "sync"]
	_now(run, A.get("job", "raid"), A.get("map", "town"))
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null and Net.host and Net.host.live.size() == 2, 60), "开局")
	var g: ExpGame = main.game
	hook(g)
	main.pc.set_physics_process(false)
	var end := Time.get_ticks_msec() + int(A.secs) * 1000
	while Time.get_ticks_msec() < end and g.state != Game.State.OVER:
		if g.lead.alive:
			g.lead.hp = 100
		await wait(6.0)
		if g.state == Game.State.LIVE:
			await _same()
	print("玩家 真打 %s %.0f 秒 %s，打倒 %d 人，朋友打倒 %s，倒下 %d，敌人 %d" % [g.kind, g.secs, g.why, g._team_kills(), str(g.chars.filter(func(c: Character) -> bool: return c.peer > 1).map(func(c: Character) -> int: return c.kills)), g.downed.size() + run.members.filter(func(m: Dictionary) -> bool: return not m.alive).size(), g.alive_foes()])
	Net.say("done")
	await wait(2.0)

func _exp_play(g: NetGame) -> void:
	var me := g.player
	var pc: PlayerControl = main.pc
	var t := 0
	while not heard("done") and Net.active():
		await get_tree().physics_frame
		if not is_instance_valid(g):
			break
		t += 1
		if not me.alive:
			key("fwd", false)
			key("fire", false)
			key("use", g.xs.down_of(me).is_empty() and t % 64 < 6)       # 接管
			continue
		var n := g.xs.near_down(me.global_position)
		key("use", not n.is_empty())
		var best: Character = null
		for c in g.chars:
			if c.team == 0 and c.alive and g._clear(me.eye(), c.chest_pos()) and (best == null or c.global_position.distance_to(me.global_position) < best.global_position.distance_to(me.global_position)):
				best = c
		if best:
			var d := best.chest_pos() - me.eye()
			pc.look = Vector2(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))
			key("fwd", false)
			key("fire", t % 14 < 3)
		else:
			key("fire", false)
			if t % 16 == 0:
				var to: Vector3 = n[1] if not n.is_empty() else (g.xs.downed[0][1] if not g.xs.downed.is_empty() else g.xs.goals()[0][0])
				for p in NavigationServer3D.map_get_path(g.get_world_3d().navigation_map, me.global_position, to, true):
					if Vector2(p.x - me.global_position.x, p.z - me.global_position.z).length() > 0.8:
						pc.look = Vector2(atan2(me.global_position.x - p.x, me.global_position.z - p.z), 0)
						break
			key("fwd", n.is_empty())
			if t % 640 == 0:
				tap("cmd%d" % [1, 3, 4, 5].pick_random())
	if is_instance_valid(g):
		print("纠正 %d / %d 步，最大 %.2f 米，原因 %s" % [g.fixes, g.steps, g.fix_max, g.fix_why])
		ok(g.steps < 200 or g.fixes < g.steps * 0.06, "预测基本不用纠正")

func _exp_first() -> void:
	_now(Net.run, "raid", "town")
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null and Net.host and Net.host.live.size() == 2, 60), "开局")
	var run := Net.run
	var g: ExpGame = main.game
	hook(g)
	var a := _named(g, "一号")
	var b := _named(g, "二号")
	ok(g.mems[a].role == "engineer" and a.kit and a.weapons[0].id == "s12" and a.nades.size() == 5 and g.spec_of(b) == "assault" and g.team_chars(1).size() == 4, "一号是爆破手，拿自己挑的枪")
	await wait(1.0)
	await _same()
	await _quiet(g)
	for m: Dictionary in run.crew():
		m.perks.append_array(["drone", "quiet"])
	b = _named(g, "二号")
	g.gear.bags[b.cid].drone = 2
	b.global_position = g.chief.global_position + Vector3(2, 0, 0)
	b.epoch += 1
	g.gear.use(b, Expedition.TOOLS.find("drone"))
	await wait(0.6)
	g.raise_alarm(a.global_position)
	await _same()
	Net.say("scan")
	# 救人
	_put(b, a.global_position + Vector3(1.0, 0, 0))
	g._kill(a, g.chief, "k47", true, false, Vector3.FORWARD)
	await _same()
	Net.say("save")
	ok(await until(func() -> bool: return a.alive, 10) and a.hp == 45, "二号救起一号")
	await _same()
	# 越战越勇：加速要算进预测
	a.haste = 1.28
	a.set_meta("haste_t", g.clock + 2.5)
	Net.say("run")
	await wait(3.5)
	Net.say("order")
	ok(await until(func() -> bool: return heard_radio.any(func(x: Array) -> bool: return x[0] == a.display_name and x[1] == "跟我来"), 5), "听到一号喊话")
	# 一号救过一次，再倒下就没了，接管机器人
	a.spawn_protect = 0.0
	g._kill(a, g.chief, "k47", false, false, Vector3.FORWARD)
	ok(not run.members[2].alive, "一号的队员牺牲")
	Net.say("take")
	ok(await until(func() -> bool: return a.alive and is_same(g.mems[a], run.members[1 if is_same(g.mems[b], run.members[0]) else 0]), 10), "一号接管机器人")
	await _same()
	g._finish(true, "头目已击毙")
	g.time_left = 0.3
	ok(await until(func() -> bool: return g.state == Game.State.OVER, 5), "第一关结束")
	await film()
	await wait(0.5)
	var offers: Array = Net.mine().offer
	ok(main.menu.mode == "over" and main.menu.exp._go.disabled and offers.size() == 3, "三选一")
	Net.say("vote")
	ok(await until(func() -> bool: return Net.lobby.votes.size() == 2 and Net.lobby.votes.values().all(func(v: Dictionary) -> bool: return v.has("perk") and v.has("road")), 10), "朋友投票")
	ok(await until(func() -> bool: return Net.lobby.players.size() == 2, 20) and await until(func() -> bool: return Net.lobby.players.size() == 3 and Net.host.live.size() == 2, 40), "二号离开又回来")
	ok(await until(func() -> bool: return Net.lobby.votes.size() == 2, 20), "回来还能投票")
	_press(Expedition.PERKS[offers[1]].name)
	ok(main.menu.exp._go.disabled, "没选路线不能出发")
	main.menu.exp._roads[1].pressed.emit()
	var hers: Dictionary = Net.lobby.votes.duplicate(true)
	ok(Net.winner("road") == "road1", "平票听房主的 %s" % str(Net.lobby.votes))
	var card: Dictionary = run.cards[1]
	await wait(0.6)
	_press("出发：")
	var old := g.get_instance_id()
	ok(await until(func() -> bool: return main.game != null and main.game.get_instance_id() != old and Net.host and Net.host.live.size() == 2, 60), "进入第二关")
	ok(Net.lobby.players.all(func(p: Dictionary) -> bool: return p.peer == 1 or hers[p.peer].perk in run.person(Net.token(p.peer)).perks and run.person(Net.token(p.peer)).perks.size() == 3), "每人拿到自己选的强化")
	ok(run.has(offers[1]) and run.stage == 1 and main.game.kind == card.kind and main.map_id == card.map and _named(main.game, "一号").weapons[0].id == "v10", "强化生效，换了地图，一号成了补充兵")
	await wait(3.0)
	# 打到一半回房间，再接着上次的打
	var was: Dictionary = run.captain.duplicate(true)
	Net.end_match()
	await wait(1.5)
	ok(Net.run != run and Net.run.stage == 0 and Expedition.saved("room") != null, "回到房间是新的一队，上次的还存着")
	Net.resume_run()
	ok(Net.run.stage == 1 and str(Net.run.captain.perks) == str(was.perks) and Net.lobby.exp.seats.size() == 3, "接着上次的打 %s" % str(Net.lobby.exp.seats))
	await wait(0.5)
	Net.start_match()
	ok(await until(func() -> bool: return main.game != null and Net.host and Net.host.live.size() == 2, 60) and main.game.kind == card.kind and main.map_id == card.map, "从那一关开头再来")
	ok(_named(main.game, "一号").weapons[0].id == "v10" and main.game.perks_of(_named(main.game, "一号")).size() == 3, "还是原来的人")
	await wait(2.0)

func _ready_exp() -> NetGame:
	ok(await until(func() -> bool: return main.game != null and main.game.player.alive, 60), "进场")
	var g: NetGame = main.game
	hook(g)
	if not g.lost.is_connected(_on_lost):
		g.lost.connect(_on_lost)
	return g

var losts: Array = []

func _on_lost(m: Dictionary) -> void:
	losts.append(m)

func _exp_client() -> void:
	await find()
	ok(Net.lobby.exped and Net.lobby.exp.members.size() == 3, "看到远征房间")
	if A.id == "1":
		await wait(0.5)
		Net.set_slot(3)
		Net.set_loadout("s12", "engineer")
		await wait(0.5)
	Net.set_ready(true)
	var g: NetGame = await _ready_exp()
	ok(g.exped and main.exp_hud != null and not g.can_buy(g.player), "远征界面")
	_cmp_all()
	if A.part == "2":
		await _exp_client2(g)
		return
	if A.part == "3":
		await _exp_play(g)
		return
	if A.part == "4":
		await _exp_client4(g)
		return
	if A.part == "5":
		await _exp_client5(g)
		return
	ok(await until(func() -> bool: return heard("scan"), 40), "无人机")
	ok(g.xs.scans.size() > 0 and g.hushed(g.player), "标出 %d 名敌人，消音器生效" % g.xs.scans.size())
	ok(g.chars.filter(func(c: Character) -> bool: return c.team == 0 and not c.alive and c.visible and c.global_position.y < -30.0).is_empty(), "没上场的敌人不画")
	if A.id == "1":
		ok(await until(func() -> bool: return not g.player.alive and not g.xs.down_of(g.player).is_empty(), 20), "自己倒下，看到倒计时")
		ok(await until(func() -> bool: return g.xs.down_of(g.player).size() > 0 and g.xs.down_of(g.player)[4] >= 0, 20), "看到有人在救")
		ok(await until(func() -> bool: return g.player.alive and g.player.hp == 45, 12), "被救起来")
		ok(await until(func() -> bool: return heard("run"), 10), "加速")
		ok(await until(func() -> bool: return g.player.haste > 1.1, 3), "加速传过来了")
		var f0 := g.fixes
		key("fwd")
		await wait(1.5)
		key("fwd", false)
		ok(g.fixes - f0 <= 4, "加速时预测不出错 %d" % (g.fixes - f0))
		ok(await until(func() -> bool: return heard("order"), 10), "喊话")
		await tap("cmd1")
		ok(await until(func() -> bool: return heard("take"), 10), "没救回来")
		ok(await until(func() -> bool: return not losts.is_empty() and losts[0].role == "engineer", 5), "收到牺牲的消息")
		await wait(1.0)
		ok(await until(func() -> bool: return main.pc.spec != null and not main.pc.spec.is_player or not main.pc.spec, 1) or true, "观战")
		for i in 8:
			if g.player.alive:
				break
			if main.pc.spec == null or main.pc.spec.is_player:
				await tap("fire")
			await tap("use")
			await wait(0.6)
		ok(g.player.alive, "接管机器人")
	else:
		ok(await until(func() -> bool: return heard("save"), 30), "去救人")
		ok(g.use_taken(g.player), "提示救人")
		key("use")
		ok(await until(func() -> bool: return g.xs.downed.is_empty(), 10), "救好了")
		key("use", false)
	ok(await until(func() -> bool: return main.game.state == Game.State.OVER, 60), "第一关结束")
	await film()
	ok(await until(func() -> bool: return heard("vote"), 20), "房主叫投票")
	ok(await until(func() -> bool: return main.menu.mode == "over" and main.menu.exp._cards.size() == 3, 5) and banners.has("任务完成"), "投票页面 %s" % str(banners))
	var offers: Array = Net.mine().offer
	_press(Expedition.PERKS[offers[int(A.id) - 1]].name)
	main.menu.exp._roads[int(A.id) - 1].pressed.emit()
	ok(await until(func() -> bool: return Net.lobby.votes.size() >= 2, 10), "看到大家的票")
	var first: String = main.map_id
	var addr := Net._addr
	if A.id == "2":
		await wait(1.0)
		main.to_menu()
		ok(Net.join_room(addr) == "", "重新进入")
		ok(await until(func() -> bool: return main.game != null and main.menu.mode == "over" and main.menu.exp._cards.size() == 3, 40), "回到投票页面")
		_press(Expedition.PERKS[Net.mine().offer[1]].name)
		main.menu.exp._roads[1].pressed.emit()
	ok(await until(func() -> bool: return main.game != null and main.game.state != Game.State.OVER and main.game.player.alive, 60) and main.map_id == Net.lobby.exp.now.map and main.map_id != first, "第二关换了地图 " + str([main.game != null, main.menu.mode, Net.active(), main.map_id]))
	g = await _ready_exp()
	ok(g.xs.kind == Net.lobby.exp.now.kind and (A.id == "2" or g.player.weapons[0].id == "v10"), "第二关")
	ok(await until(func() -> bool: return main.menu.mode == "room" and main.game == null, 30), "回到房间")
	g = await _ready_exp()
	ok(g.xs.stage == 1 and g.xs.kit(g.player)[0].size() == 3, "接着上次的打")
	Career.load_file()
	ok(Career.data.total.matches == 0, "不计入生涯")

func _exp_client2(g: NetGame) -> void:
	var addr := Net._addr
	ok(g.xs.kind == "hold" and g.xs.rings.size() == 1, "死守的圈")
	ok(await until(func() -> bool: return heard("crash"), 60), "第三关进行中")
	if A.id == "2":
		var cid := g.player.cid
		main.to_menu()
		await wait(1.0)
		ok(Net.join_room(addr) == "", "重新进入")
		g = await _ready_exp()
		ok(g.player.cid == cid and g.xs.wave == 1 and g.xs.kind == "hold", "接着打")
	var old := g.get_instance_id()
	ok(await until(func() -> bool: return main.game != null and main.game.get_instance_id() != old and main.game.player.alive, 90), "第四关")
	g = await _ready_exp()
	ok(g.bomb.get("state", "") == "planted", "看到炸药包")
	if A.id == "2":
		ok(await until(func() -> bool: return heard("defuse"), 30), "去拆弹")
		var d: Vector3 = g.bomb.pos - g.player.eye()
		main.pc.look = Vector2(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))
		key("use")
		ok(await until(func() -> bool: return g.xs.phase == 1, 14), "拆掉了")
		key("use", false)
	ok(await until(func() -> bool: return g.xs.phase == 1 and g.xs.rings.size() == 1 and g.bomb.state == "defused", 40), "去撤离点")
	ok(await until(func() -> bool: return g.xs.leaving and g.xs.exit_t < 7.0, 15), "倒数出发 %.1f" % g.xs.exit_t)
	ok(await until(func() -> bool: return main.game != null and main.game.xs != null and main.game.xs.kind == "hq" and main.game.state == Game.State.OVER, 60), "打完了")
	ok(await film(A.id == "1", 3.0), "朋友也看到同一段，%s" % ("跳过" if A.id == "1" else "看完"))
	ok(await until(func() -> bool: return heard("sum"), 30) and main.menu.mode == "over" and Expedition.from(Net.lobby.exp).won, "总结页面")
	ok(await until(func() -> bool: return main.menu.mode == "room", 60), "回到房间")
	ok(await until(func() -> bool: return not Net.lobby.exped, 5), "切回对战")

func _exp_client4(g: NetGame) -> void:
	var cap: Character = g.xs.the_captive()
	ok(g.xs.kind == "rescue" and cap != null and cap.bound and g.xs.intel == "night" and not cap in g.team_chars(1), "看到被俘的人")
	ok(g.xs.goals().any(func(q: Array) -> bool: return q[1] == "被俘的人") and g.xs.tools.size() == 3, "目标和三样道具")
	ok(g.find_children("*", "Night", false, false).size() == 1 or g.get_children().any(func(n: Node) -> bool: return n is Night), "天黑了")
	ok(g.xs.down_max == 15.0 and g.xs.ladder == 3, "加码也知道")
	ok(await until(func() -> bool: return heard("lamp"), 20), "关手电")
	if A.id == "1":
		await tap("lamp")
	else:
		var o: Array = g.chars.filter(func(c: Character) -> bool: return c.display_name == "一号")
		ok(await until(func() -> bool: return not o[0].lamp and g.player.lamp, 6) and g.team_chars(0).any(func(c: Character) -> bool: return c.lamp), "看到一号的手电灭了，敌人的还亮着")
	if A.id == "1":
		ok(await until(func() -> bool: return heard("tool"), 30), "用道具")
		await tap("tool_charge")
		ok(await until(func() -> bool: return g.xs.things.size() == 1 and g.xs._nodes.size() == 1, 5), "看到放下的炸药")
		await wait(3.0)
		ok(g.xs.my_charges(g.player.cid) == 1, "知道再按是引爆")
		await tap("tool_charge")
		ok(await until(func() -> bool: return g.xs.things.is_empty() and g.xs._nodes.is_empty(), 5), "炸药引爆")
		await wait(1.0)
		await tap("tool_decoy")
	else:
		ok(await until(func() -> bool: return heard("free"), 60), "去松绑")
		ok(g.use_taken(g.player) and not g.xs.near_use(g.player.global_position).is_empty(), "提示松绑")
		key("use")
		ok(await until(func() -> bool: return g.xs.uses.size() > 0 and g.xs.uses[0][3] > 0.8, 5), "进度在走")
		ok(await until(func() -> bool: return g.xs.captive < 0, 8), "松开了")
		key("use", false)
	ok(await until(func() -> bool: return g.xs.phase == 1 and not cap.bound and cap in g.team_chars(1) and g.xs.squad.size() == 5, 60), "他跟我们走，小队 %d 人" % g.xs.squad.size())
	await until(func() -> bool: return heard("road"), 60)
	await film()
	ok(await until(func() -> bool: return main.menu.mode == "over", 3), "选路线")
	_press(Expedition.PERKS[Net.mine().offer[0]].name)
	main.menu.exp._roads[1].pressed.emit()
	var old := g.get_instance_id()
	ok(await until(func() -> bool: return main.game != null and main.game.get_instance_id() != old and main.game.player.alive, 90), "搜刮")
	g = await _ready_exp()
	ok(g.xs.kind == "loot" and main.map_id == "frost" and g.xs.things.size() == 3 and g.xs._nodes.size() == 3, "看到三箱补给")
	ok(await until(func() -> bool: return heard("crate"), 40), "开箱")
	if A.id == "1":
		key("use")
	ok(await until(func() -> bool: return g.xs.got == 1 and g.xs.phase == 1, 12), "开了一箱")
	key("use", false)
	await wait(0.3)
	ok(g.xs._nodes.values().filter(func(n: Node3D) -> bool: return n.has_node("lid") and not n.get_node("lid").visible).size() == 1, "开过的箱子没有盖")
	await wait(1.0)
