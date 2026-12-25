extends Node
## 小队远征。
## 规则检查：godot --headless --fixed-fps 64 --path . res://tests/exped.tscn
## 机器人自己打很多次看难度：… -- sim=10 diff=1 [stage=0..2] [seed=1]
var fails := 0
var g: ExpGame
var map: GameMap
var a := {}
var talk := []

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func mate(i: int) -> Character:
	return g.roster[i + 1][0]

## 倒下之后没人救
func bleed() -> void:
	for d: Dictionary in g.downed:
		d.t = 0.0
	g._care(0.01)

func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func load_map(id: String) -> void:
	if map:
		if g:
			g.free()
			g = null
		remove_child(map)
		map.free()
	map = GameMap.create(id)
	add_child(map)
	map.build(0)
	await ticks(3)

func fresh(run: Expedition, human := false) -> void:
	if g:
		g.queue_free()
		await ticks(2)
	g = ExpGame.new()
	add_child(g)
	g.setup(map)
	g.map_id = run.map_id()
	talk.clear()
	g.radio.connect(func(c: Character, t: String) -> void: talk.append("%s：%s" % [c.display_name, t]))
	g.start_run(run, human)

func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	seed(int(a.get("seed", "3")))
	if a.has("sim"):
		await sim()
	elif a.has("flow"):
		await flow()
	else:
		await rules()
	get_tree().quit(1 if fails else 0)

# ---------- 自动打 ----------

func sim() -> void:
	var ids: Array = GameMap.LIST.map(func(m: Dictionary) -> String: return m.id)
	for i in int(a.sim):
		var run := Expedition.new(ids[(i + int(a.get("seed", "0"))) % 3])
		run.diff = int(a.get("diff", "1"))
		if a.has("stage"):
			run.stage = int(a.stage)
			for k in run.stage:
				run.take(run.offers()[0])
		while not run.over:
			await load_map(run.map_id())
			await fresh(run)
			var st := run.stage
			var peak := 0
			var guard := 0
			while g.state != Game.State.OVER and guard < 64 * 330:
				await get_tree().physics_frame
				peak = maxi(peak, g.alive_foes())
				guard += 1
			if guard >= 64 * 330:
				print("FAIL 卡住了 %s %s 波 %d 目标 %s 占 %.1f" % [g.kind, run.map_id(), g.wave, g.point, g.cap])
				for c in g.chars:
					if c.alive:
						print("  %s 队%d 血%d 在 %s 任务 %s" % [c.display_name, c.team, c.hp, c.global_position, str(g.brain[c.team].task(c)).left(150)])
				fails += 1
				return
			var l: Dictionary = run.log[-1]
			print("R %d %s %s win=%d %s secs=%.0f kills=%d lost=%d left=%d lead=%d alarm=%.0f peak=%d hp=%s perks=%s" % [st, l.kind, l.map, int(l.win), l.why, l.secs, l.kills, l.lost.size(), run.alive().size(), int(g.lead.alive), g.alarm, peak, str(g.team_chars(1).map(func(c: Character) -> int: return c.hp)), ",".join(run.perks)])
			for m: Dictionary in run.members:
				if not m.alive and m.died.stage == st:
					print("D ", m.name, " ", Expedition.ROLES[m.role].name, " ", Expedition.fate(m))
			if a.has("stage"):
				break
			if not run.over:
				run.take(run.offers()[0])
		print("RUN won=%d stages=%d left=%d" % [int(run.won), run.log.size(), run.alive().size()])

func perks(l: Array, stage := 0) -> Expedition:
	var r := Expedition.new("town")
	r.stage = stage
	r.maps = ["town", "town", "town"]
	for p: String in l:
		r.take(p)
	return r

func buttons(main: Node, text: String) -> Array:
	return main.menu.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree() and not b.disabled and (text in b.text or b.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return text in l.text)))

func press(main: Node, text: String) -> bool:
	var l := buttons(main, text)
	ok(not l.is_empty(), "按“%s”" % text)
	if l.is_empty():
		return false
	l[0].button_pressed = true if l[0].toggle_mode else false
	l[0].pressed.emit()
	for i in 4:
		await get_tree().process_frame
	return true

func until(f: Callable, secs := 25.0) -> bool:
	var end := Time.get_ticks_msec() + int(secs * 1000)
	while not f.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return f.call()

## 从主菜单一路点到底：换地图、挑强化、总结、再来一次、中途退出
func flow() -> void:
	Settings.map_id = "town"
	Settings.intro_done = true
	Career.load_file()
	var played: int = Career.data.total.matches
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await ticks(4)
	await press(main, "小队远征")
	await press(main, "换一队人")
	var run: Expedition = main.menu.exp.run
	await press(main, "S12")
	await press(main, "简单")
	await press(main, "出发")
	ok(await until(func() -> bool: return main.game is ExpGame), "进入第一关")
	ok(main.game.run == run and main.game.player.weapons[0].id == "s12" and run.diff == 0 and main.map_id == "town", "带上选的武器和难度")
	var maps := {}
	for st in 3:
		g = main.game
		maps[main.map_id] = true
		await ticks(6)
		g.time_left = 0.0
		await ticks(20)
		main._pause()
		await get_tree().process_frame
		ok(buttons(main, "放弃远征").size() == 1, "暂停页写明会放弃远征")
		await press(main, "继续")
		if st == 0:
			g._kill(mate(2), g.chief, "k47", false, false, Vector3.FORWARD)
			g._kill(g.player, g.chief, "k47", false, false, Vector3.FORWARD)
			await ticks(80)
			ok(g.take_over(g.player, mate(0)), "倒下后接管")
			main.pc.on_spawn()
			await ticks(6)
		g._finish(true, "测试")
		g.time_left = 0.0
		await until(func() -> bool: return main.menu.visible)
		await get_tree().process_frame
		if st < 2:
			ok(buttons(main, "先挑一样").is_empty(), "没挑之前不能出发")
			var offer: Array = main.menu.exp._cards.keys()
			ok(offer.size() == 3, "三张强化 %s" % str(offer))
			await press(main, Expedition.PERKS[offer[1]].name)
			await press(main, "，出发")
			ok(await until(func() -> bool: return main.game is ExpGame and main.game != g), "进入第 %d 关 %s" % [st + 2, main.map_id])
			ok(run.perks.size() == st + 1 and run.has(offer[1]), "强化生效")
	ok(maps.size() == 3, "三关三张地图")
	ok(buttons(main, "再来一次").size() == 1 and run.won, "总结页")
	await press(main, "再来一次")
	ok(await until(func() -> bool: return main.game is ExpGame and main.game.run != run), "再来一次")
	await ticks(6)
	main._pause()
	await get_tree().process_frame
	await press(main, "放弃远征")
	ok(main.game == null and main.exp_hud == null and main.menu.mode == "main", "回到主菜单")
	ok(Career.data.total.matches == played, "不计入生涯")
	main._begin(main.start_match)
	ok(await until(func() -> bool: return main.game != null) and main.map_id == "town" and not main.game.exped and main.game.can_buy(main.game.player), "之后普通对局照常")
	await ticks(10)
	main.to_menu()
	print("exped flow: 失败 ", fails)

## 只留规则，机器人都不动
func still() -> void:
	g.time_left = 0.0
	await ticks(2)
	for c in g.chars:
		if c.alive and c.controller is Bot:
			c.controller.queue_free()
			c.controller = null
	g.brain[1].set_block_signals(true)
	await ticks(1)

## 真人角色照着路走
func walk(to: Vector3, secs: float) -> void:
	var c := g.player
	var path := NavigationServer3D.map_get_path(g.get_world_3d().navigation_map, c.global_position, to, true)
	var i := 0
	for k in int(secs * 64):
		while i < path.size() - 1 and Vector2(path[i].x - c.global_position.x, path[i].z - c.global_position.z).length() < 0.6:
			i += 1
		var d := path[i] - c.global_position
		c.cmd.yaw = atan2(-d.x, -d.z)
		c.cmd.move = Vector2(0, 1) if c.global_position.distance_to(to) > 1.0 else Vector2.ZERO
		await get_tree().physics_frame
	c.cmd.move = Vector2.ZERO

func rules() -> void:
	await load_map("town")
	# --- 队伍与强化 ---
	var run := perks([])
	ok(run.members.size() == 3 and run.alive().size() == 3 and run.members.map(func(m: Dictionary) -> String: return m.name).size() == 3, "三名队员")
	ok(run.offers().size() == 3, "三选一")
	for p: String in Expedition.PERKS:
		run.take(p)
		ok(Expedition.perk_text(p).length() > 10 and not "%s" in Expedition.perk_text(p), "强化说明 " + Expedition.PERKS[p].name)
	ok(run.members.size() == 4 and run.offers().is_empty(), "医护兵加入，拿过的不再出现")
	# --- 突袭 ---
	run = perks([])
	await fresh(run, true)
	ok(g.kind == "raid" and g.team_chars(1).size() == 4 and g.alive_foes() >= 7 and g.chief.alive, "突袭 4 对 %d" % g.alive_foes())
	ok(g.team_chars(0).all(func(c: Character) -> bool: return g.team_chars(1).all(func(o: Character) -> bool: return o.global_position.distance_to(c.global_position) > 18.0)), "开局离敌人够远")
	ok(not g.can_buy(g.player) and g.is_frozen(), "没有购买，开局先看简报")
	await still()
	ok(g.alarm < 0.0, "还没被发现")
	var m: Character = mate(0)
	var foe: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief)[0]
	g.damage(m, foe, 60, "k47", 1, Vector3.FORWARD)
	ok(m.hp > 60, "队员更耐打 剩 %d" % m.hp)
	g._kill(m, foe, "k47", true, false, Vector3.FORWARD)
	ok(run.members[0].alive and g.can_save(m), "倒下但还能救")
	bleed()
	ok(not run.members[0].alive and run.members[0].died.by == foe.display_name and "爆头" in Expedition.fate(run.members[0]), "阵亡就没了：" + Expedition.fate(run.members[0]))
	# 队长倒下：接管队员，再倒下时死的是那名队员
	g._kill(g.player, foe, "k47", false, false, Vector3.FORWARD)
	ok(run.alive().size() == 2 and g.state == Game.State.LIVE, "队长倒下不算输")
	var b: Character = mate(1)
	ok(g.take_over(g.player, b) and is_same(g.mems[g.player], run.members[1]) and g.player.alive, "接管队员")
	g._kill(g.player, foe, "v10", false, false, Vector3.FORWARD)
	bleed()
	ok(not run.members[1].alive, "用他的身子倒下，他就没了")
	g._kill(g.chief, mate(2), "k47", false, false, Vector3.FORWARD)
	await ticks(2)
	ok(g.state == Game.State.POST and g.win, "击毙头目就赢")
	g.damage(mate(2), foe, 500, "k47", 0, Vector3.FORWARD)
	ok(mate(2).alive, "打完之后不会再死人")
	g.time_left = 0.0
	await ticks(2)
	ok(run.stage == 1 and run.alive().size() == 1 and run.members[2].rank == 1 and run.members[2].kills == 1 and run.log[0].lost.size() == 2, "进入下一关，活着的人升级")
	# --- 全灭 ---
	run = perks([])
	await fresh(run, true)
	await still()
	for c in g.team_chars(1):
		g._kill(c, g.chief, "k47", false, false, Vector3.FORWARD)
	await ticks(2)
	g.time_left = 0.0
	await ticks(2)
	ok(run.over and not run.won and g.state == Game.State.OVER, "全队覆没，远征结束")
	# --- 急救 ---
	run = perks([])
	await fresh(run, true)
	await still()
	m = mate(0)
	var gun: String = m.weapons[0].id
	g._kill(m, g.chief, "k47", false, false, Vector3.FORWARD)
	g.player.global_position = g.downed[0].pos + Vector3(0.8, 0, 0)
	g.player.cmd.use = true
	await ticks(64 * 3 + 6)
	ok(m.alive and m.hp == 45 and m.weapons[0].id == gun and g.downed.is_empty(), "救回来 %d 血" % m.hp)
	g.player.cmd.use = false
	m.spawn_protect = 0.0
	g._kill(m, g.chief, "k47", false, false, Vector3.FORWARD)
	ok(not run.members[0].alive and g.downed.is_empty(), "一关只能救一次")
	g._kill(mate(1), g.chief, "k47", false, false, Vector3.FORWARD)
	g.downed[0].t = 0.05
	await ticks(8)
	ok(not run.members[1].alive, "没人救就没了")
	# 队员来救队长
	run = perks([])
	await fresh(run, true)
	g.time_left = 0.0
	await ticks(3)
	for c in g.team_chars(0):
		if c != g.chief:
			g._bench(c)
	g._bench(g.chief)
	g.chief.alive = true
	g.chief.process_mode = Node.PROCESS_MODE_DISABLED
	g._kill(g.player, null, "fall", false, false, Vector3.FORWARD)
	await ticks(64 * 14)
	ok(g.player.alive, "队员救起队长 %s" % str(talk.slice(-3)))
	# --- 跟随、指令、拆弹、撤离：真人带着走 ---
	run = perks([], 2)
	await fresh(run, true)
	g.time_left = 0.0
	await ticks(3)
	for c in g.team_chars(0):
		g._bench(c)
	await walk(map.routes(g.zone)[0][0], 9.0)
	var far := g.team_chars(1).map(func(c: Character) -> float: return c.global_position.distance_to(g.player.global_position))
	ok(far.max() < 9.0, "队员跟得上 最远 %.1f 米" % far.max())
	g.order(g.player, 3)
	await walk(g.bomb.pos, 5.0)
	far = g.team_chars(1).map(func(c: Character) -> float: return c.global_position.distance_to(g.player.global_position))
	ok(far.max() > 9.0, "原地防守就不跟来 %.1f 米" % far.max())
	var post: Vector3 = map.site_center(1 - g.zone)
	g.brain[1].command_go(g.player, post)
	await ticks(64 * 26)
	ok(g.team_chars(1).filter(func(c: Character) -> bool: return c != g.player and c.global_position.distance_to(post) < 4.0).size() == 3, "去指定的地方守着")
	g.order(g.player, 0)
	await walk(g.bomb.pos + Vector3(2, 0, 0), 14.0)
	await ticks(64 * 22)
	ok(g.phase == 1 and mate(2).rec.defuses == 1, "队长到了包旁边，爆破手自己来拆")
	for c in g.team_chars(0):
		g._bench(c)
	g._more = 99.0
	g.time_left = 99.0
	await walk(g.exit_pos, 26.0)
	await ticks(64 * 6)
	ok(g.win and run.alive().size() == 3, "全队撤离 %s" % g.why)
	# --- 消音器、惊动 ---
	for q in 2:
		run = perks(["quiet"] if q else [])
		await fresh(run, true)
		await still()
		foe = g.team_chars(0)[0]
		for c in g.team_chars(0):
			if c != foe:
				g._bench(c)
		g.chief = foe
		g.player.global_position = foe.global_position + Vector3(0, 0, 30)
		g.noise(g.player.global_position, 60.0, g.player)
		await ticks(64 * 3)
		ok((g.alarm >= 0.0) == (q == 0), "有消音器不会惊动" if q else "开枪会惊动据点")
	# --- 无人机、迫击炮、越战越勇 ---
	run = perks(["drone", "mortar", "rush"])
	await fresh(run, true)
	await still()
	foe = g.team_chars(0)[1]
	g.player.global_position = foe.global_position + Vector3(6, 0, 0)
	g.scan_t = 0.0
	await ticks(2)
	ok(g.xs.scanned(foe) > 0.0, "无人机标出敌人 %d 个" % g.xs.scans.size())
	var open := Vector3.INF
	for p in g.dm_points:
		if not map.is_roofed(int(p.x / GameMap.CELL), int(p.z / GameMap.CELL)) and g._world_ray(p + Vector3.UP * 40.0, p + Vector3.UP * 0.5).is_empty():
			open = p
	g.player.global_position = open + Vector3(0.5, 0, 0)
	g.player.pitch = -1.2
	g.order(g.player, 2)
	ok(g.shells == 1 and g._rounds.size() == 6, "呼叫迫击炮")
	g._rounds.clear()
	g.player.hp = 100
	foe.global_position = open + Vector3(3, 0, 0)
	g.player.global_position = open + Vector3(40, 0, 0)
	for i in 4:
		g._shell(open + Vector3(3, 0, 1))
	ok(not foe.alive, "炮弹炸得死人")
	g.player.hp = 40
	g._kill(g.team_chars(0)[1], g.player, "r4", false, false, Vector3.FORWARD)
	ok(g.player.hp == 60 and g.player.haste > 1.1, "打倒一人回血加速")
	# --- 死守 ---
	run = perks([], 1)
	await fresh(run, true)
	await still()
	ok(g.team_chars(1).all(func(c: Character) -> bool: return c.global_position.distance_to(g.point) < 16.0), "死守时在据点里开始")
	g.next_wave = 0.0
	await ticks(3)
	ok(g.wave == 1 and g.alive_foes() >= 2, "第一波 %d 人" % g.alive_foes())
	ok(g.team_chars(0).all(func(c: Character) -> bool: return c.global_position.distance_to(g.point) > 20.0), "从远处来")
	for c in g.team_chars(1):
		c.global_position = map.spawns(0)[0]
	for c in g.team_chars(0):
		c.process_mode = Node.PROCESS_MODE_DISABLED
	foe = g.team_chars(0)[0]
	foe.global_position = g.point
	await ticks(64 * 8)
	ok(g.cap > 6.0, "没人守就会被占 %.1f" % g.cap)
	await ticks(64 * 8)
	ok(g.state == Game.State.POST and not g.win, "占满就输")
	run = perks([], 1)
	await fresh(run, true)
	await still()
	for i in g.waves.size():
		g.next_wave = 0.0
		await ticks(3)
		for c in g.team_chars(0):
			g._kill(c, g.player, "r4", false, false, Vector3.FORWARD)
	await ticks(3)
	ok(g.state == Game.State.POST and g.win, "打退所有进攻就赢")
	# 敌人进了据点，却看不见躲在里面的人：不能一直僵着
	run = perks([], 1)
	await fresh(run, true)
	await still()
	g.wave = g.waves.size() - 1
	g.next_wave = 0.0
	await ticks(3)
	foe = g.team_chars(0)[0]
	g.brain[0].jobs[foe].via = []
	foe.global_position = g.brain[0].jobs[foe].pos
	ok(g.brain[0].task(foe).k == "hold", "到位后先守着")
	g.clock += 6.0
	ok(g.brain[0].task(foe).k == "go" and g.brain[0].jobs[foe].k == "hunt", "占不下来就去搜人")
	for c in g.team_chars(0):
		c.process_mode = Node.PROCESS_MODE_DISABLED
	g.last_t = g.LAST_CALL - 0.02
	await ticks(64 * 4)
	ok(g.xs.scanned(foe) > 0.0, "拖太久会标出剩下的敌人")
	g.last_t = g.LAST_CALL * 2.5
	await ticks(3)
	ok(g.state == Game.State.POST and g.win, "再拖下去敌人就撤走")
	# --- 拆弹与撤离 ---
	run = perks([], 2)
	await fresh(run, true)
	await still()
	ok(g.bomb.state == "planted" and g._way(g.bomb.pos, g.exit_pos) > 28.0, "撤离点离得够远 %.0f 米" % g._way(g.bomb.pos, g.exit_pos))
	g.player.global_position = g.bomb.pos + Vector3(0.7, 0, 0)
	ok(g.can_defuse(mate(2)) == false and mate(2).kit, "爆破手带拆弹器")
	g.defused(g.player)
	ok(g.phase == 1 and g.state == Game.State.LIVE, "拆完要撤离")
	await ticks(64 * 8)
	ok(g.alive_foes() > 5, "追兵来了")
	for c in g.team_chars(0):
		g._bench(c)
	g._more = 99.0
	g.player.global_position = g.exit_pos
	mate(0).global_position = g.exit_pos + Vector3(1, 0, 0)
	await ticks(64 * 8 + 10)
	ok(g.win and run.members[0].alive and not run.members[1].alive and run.members[1].died.has("left"), "没到的人留下了：" + Expedition.fate(run.members[1]))
	g.time_left = 0.0
	await ticks(2)
	ok(run.over and run.won, "三关打完，远征成功")
	run = perks([], 2)
	await fresh(run, true)
	await still()
	g.bomb.t = 0.05
	await ticks(8)
	ok(g.state == Game.State.POST and not g.win, "炸了就输")
	await party()
	print("exped: 失败 ", fails)

# ---------- 联机的规则（真人由测试直接操作，不经过网络） ----------

func crew(run: Expedition, n: int) -> Array[Character]:
	if g:
		g.queue_free()
		await ticks(2)
	g = ExpGame.new()
	add_child(g)
	g.setup(map)
	g.map_id = run.map_id()
	var l := []
	for i in n:
		l.append({peer = i + 1, name = ["房主", "小明", "小红", "小刚"][i], token = Net.token(i + 1), slot = i})
	g.start_party(run, l)
	await still()
	var out: Array[Character] = []
	for i in n:
		var c := g.by_peer(i + 1)
		if c.controller:
			c.controller.queue_free()
			c.controller = null
		out.append(c)
	await ticks(1)
	return out

func party() -> void:
	var run := perks([])
	var h: Array[Character] = await crew(run, 3)
	ok(g.team_chars(1).size() == 4 and h[0] == g.lead and g.mems[h[1]].role == "assault" and h[1].weapons[0].id == "r4" and h[2].weapons[0].id == "n96" and not g.roster[3][0].is_player, "三名真人一名机器人")
	ok(run.humans == 3 and run.members[0].by == "小明" and Expedition.label(run.members[0]).ends_with("（小明）"), "记住谁是谁")
	var foe: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief)[0]
	# 真人救真人
	g._kill(h[1], foe, "k47", false, false, Vector3.FORWARD)
	h[2].global_position = g.downed[0].pos + Vector3(0.8, 0, 0)
	h[2].cmd.use = true
	await ticks(64)
	ok(g.xs.downed.size() == 1 and g.xs.downed[0][4] == h[2].cid and g.xs.downed[0][3] > 0.8, "界面知道谁在救")
	await ticks(64 * 2 + 8)
	h[2].cmd.use = false
	ok(h[1].alive and h[1].hp == 45, "朋友把朋友救起来")
	# 倒下的人先接管机器人，自己的身子还能救
	g._kill(h[2], foe, "k47", false, false, Vector3.FORWARD)
	var bot: Character = g.roster[3][0]
	h[2].death_t = 1.0
	ok(g.take_over(h[2], bot) and is_same(g.mems[h[2]], run.members[2]) and h[2].kit, "接管爆破手")
	ok(g.downed.size() == 1 and g.downed[0].c == bot and run.members[1].alive, "原来的身子还躺着")
	h[0].global_position = g.downed[0].pos + Vector3(0.5, 0, 0)
	h[0].cmd.use = true
	await ticks(64 * 3 + 6)
	h[0].cmd.use = false
	ok(bot.alive and is_same(g.mems[bot], run.members[1]) and bot.display_name == run.members[1].name and bot.weapons[0].id == "n96", "救起来由机器人继续用")
	# 越战越勇对每个人都有效；击杀记在各自名下
	run.take("rush")
	h[1].hp = 50
	g._kill(foe, h[1], "r4", false, false, Vector3.FORWARD)
	ok(h[1].hp == 70 and h[1].haste > 1.1 and run.members[0].kills == 1, "朋友打倒一人")
	await ticks(64 * 4 + 8)
	ok(h[1].haste == 1.0, "加速会结束")
	# 命令：跟着喊的人
	g.brain[1].command(h[1], "follow")
	ok(g.brain[1]._lead(bot) == h[1], "跟着喊的人走")
	# 炮弹伤不死自己人
	h[1].hp = 5
	h[1].armor = 0
	g._shell(h[1].global_position, h[0])
	ok(h[1].alive and h[1].hp >= 1, "自己的炮弹不会炸死自己人 剩 %d" % h[1].hp)
	# 离开与回来
	var cid := h[1].cid
	g.leave(2)
	ok(not h[1].is_player and h[1].controller is Bot and h[1].display_name == run.members[0].name and g.team_chars(1).size() == 4, "离开后由机器人接替")
	var back := g.join(2, "小明", cid)
	ok(back == h[1] and back.is_player and run.members[0].by == "小明", "回到原来的角色")
	back.controller.queue_free()
	back.controller = null
	# 没救回来：下一关是补充兵
	h[1].spawn_protect = 0.0
	g._kill(h[1], g.chief, "k47", false, false, Vector3.FORWARD)
	ok(not run.members[0].alive, "救过一次就没有第二次")
	g._kill(h[0], g.chief, "k47", false, false, Vector3.FORWARD)
	bleed()
	ok(run.captain.alive == false and g.state == Game.State.LIVE, "队长倒下，朋友接着打")
	g._finish(true, "测试")
	g.time_left = 0.0
	await ticks(2)
	ok(run.stage == 1 and run.log[0].lost == [Expedition.label(run.members[0])], "只算队员的损失 %s" % str(run.log[0].lost))
	h = await crew(run, 3)
	ok(h[0].weapons[0].id == "v10" and h[0].nades.is_empty(), "队长没救回来，这一关只有基本的枪")
	ok(g.mems[h[1]].role == "recruit" and h[1].weapons[0].id == "v10" and is_same(g.mems[h[2]], run.members[1]) and h[2].weapons[0].id == "n96", "补充兵和活着的队员")
	ok(g.team_chars(1).size() == 4 and not g.roster[2][0].is_player, "爆破手由机器人扮演")
	# 半路来的新朋友接一名机器人；再来一个就先看着
	var n := g.join(9, "新人")
	ok(is_same(g.mems[n], run.members[2]) and n.alive, "新来的接机器人队员")
	var n2 := g.join(10, "又一个")
	ok(not n2.alive and not g.mems.has(n2) and g.team_chars(1).size() == 4, "没有机器人就先观战")
	# 传给朋友看的那份
	var copy := Expedition.from(bytes_to_var(var_to_bytes(run.dump())))
	ok(copy.stage == 1 and copy.members.size() == 3 and not copy.members[0].has("who") and copy.kind() == "hold" and Expedition.fate(copy.members[0]) == Expedition.fate(run.members[0]), "整轮进度传得过去")
	# 撤离：一半真人到了才倒数
	run = perks([], 2)
	h = await crew(run, 4)
	ok(g.alive_foes() >= 7 and g.team_chars(1).size() == 4, "四人时敌人更多 %d" % g.alive_foes())
	g.defused(h[1])
	for c in g.team_chars(1):
		c.global_position = g.bomb.pos
	for c in g.team_chars(0):
		g._bench(c)
	g._more = 99.0
	h[1].global_position = g.exit_pos
	await ticks(8)
	ok(not g.leaving and not g.xs.leaving, "四个人只到一个，不走")
	h[2].global_position = g.exit_pos + Vector3(1, 0, 0)
	await ticks(64 * 8 + 8)
	ok(g.win and run.members[0].alive and run.members[1].alive and not run.members[2].alive and not run.captain.alive, "到了的人撤离，没到的留下")
	# 全队覆没：真人和机器人都算
	run = perks([])
	h = await crew(run, 2)
	for c in [h[0], h[1], g.roster[2][0]]:
		g._kill(c, g.chief, "k47", false, false, Vector3.FORWARD)
	await ticks(1)
	ok(g.state == Game.State.LIVE, "还有人站着就没输")
	g._kill(g.roster[3][0], g.chief, "k47", false, false, Vector3.FORWARD)
	await ticks(2)
	ok(g.state == Game.State.POST and not g.win, "都倒下就输了")
	g.time_left = 0.0
	await ticks(2)
