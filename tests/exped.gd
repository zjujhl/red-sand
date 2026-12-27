extends Node
## 小队远征。
## 规则检查：godot --headless --fixed-fps 64 --path . res://tests/exped.tscn
## 机器人自己打很多次看难度：… -- sim=10 diff=1 [stage=0..2] [seed=1]
var fails := 0
var g: ExpGame
var map: GameMap
var a := {}
var talk := []
var said := []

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
	g.notice.connect(func(t: String) -> void: said.append(t))
	g.start_run(run, human)

func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	seed(int(a.get("seed", "3")))
	if a.has("sim"):
		await sim()
	elif a.has("gates"):
		await gates()
	elif a.has("flow"):                  # flow=day 只走每日远征，可以和另一半同时跑
		if a.flow == "day":
			await flow_day()
		else:
			await flow()
	else:                                # 几段互不依赖，part=rules|party|more|led|foes|own|day|night|start|tact 可以分开同时跑
		await load_map("town")
		for p: Array in [["rules", rules], ["party", party], ["more", more], ["led", led], ["foes", special], ["own", own], ["day", daily], ["night", night], ["start", start_ok], ["tact", tactics], ["big", big], ["free", on_own], ["worn", worn]]:
			if a.get("part", p[0]) == p[0] and not (a.has("quick") and p[0] == "party"):
				await p[1].call()
		print("exped: 失败 ", fails)
	get_tree().quit(1 if fails else 0)

# ---------- 自动打 ----------

func sim() -> void:
	var ids: Array = GameMap.LIST.map(func(m: Dictionary) -> String: return m.id)
	for i in int(a.sim):
		var run := Expedition.new(ids[(i + int(a.get("seed", "0"))) % 3])
		run.diff = int(a.get("diff", "1"))
		run.ladder = int(a.get("ladder", "0"))
		if a.has("town"):                          # 一镇一夜
			await sim_town(run)
			continue
		run.deal(run.now.map)
		run.choose(0, true)
		if a.has("kind"):                          # 只打某一种任务；at 是第几关（从 0 数）
			run.stage = int(a.get("at", "2"))
			var who: Array = Expedition.FOES.keys()
			who.shuffle()
			run.now = {kind = a.kind, map = run.map_id(), intel = a.get("intel", ""), gifts = ["perk"], cut = "", foes = Array(a.foes.split("+", false)) if a.has("foes") else (["shield", "radio"] if a.kind == "hq" else who.slice(0, 1 if run.stage < 2 else 2))}
			run.boss = a.get("boss", run.boss)
			if a.kind == "hq":
				for k in int(a.get("cuts", "4")):
					run.cuts.append(run.cut_of(["raid", "hold", "bomb", "ambush", "loot", "rescue"].pick_random()))
			for k in run.stage - 1:
				run.take(_best(run))
		while not run.over:
			await load_map(run.map_id())
			await fresh(run)
			var st := run.stage
			var it: String = run.now.intel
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
			print("R %d %s %s win=%d %s %s secs=%.0f kills=%d lost=%d left=%d lead=%d alarm=%.0f peak=%d hp=%s perks=%s foes=%s boss=%s t=%s cuts=%s" % [st, l.kind, l.map, int(l.win), l.why, "@" + it, l.secs, l.kills, l.lost.size(), run.alive().size(), int(g.lead.alive), g.alarm, peak, str(g.team_chars(1).map(func(c: Character) -> int: return c.hp)), ",".join(run.perks), "+".join(run.now.get("foes", [])), g.foes.boss, g.foes.tally, "+".join(run.cuts)])
			for m: Dictionary in run.members:
				if not m.alive and m.died.stage == st:
					print("D ", m.name, " ", Expedition.ROLES[m.role].name, " ", Expedition.fate(m))
			if a.has("kind"):
				break
			if not run.over:
				if run.due:
					run.take(_best(run))
				run.choose(randi() % run.cards.size())
		print("RUN won=%d stages=%d left=%d" % [int(run.won), run.log.size(), run.alive().size()])

## 一镇一夜：机器人自己打一整夜
func sim_town(was: Expedition) -> void:
	var run := Expedition.night(was.map_id())
	run.diff = was.diff
	run.ladder = was.ladder
	if a.has("map"):
		run.now.map = a.map
	await load_map(run.map_id())
	if map.places.is_empty():
		_fake_places()
	await fresh(run)
	if a.has("rush"):                 # 什么都不做，直奔指挥官
		g.job.uses.clear()
	var peak := 0
	var log := ""
	var n := 0
	var fights := 0
	var hot := false
	var sum := 0
	for i in 64 * 1000:
		await get_tree().physics_frame
		peak = maxi(peak, g.alive_foes())
		sum += g.alive_foes()
		if (g.alarm >= 0.0) != hot:
			hot = not hot
			fights += int(hot)
			if a.has("log"):
				print("  %.0f 警报 %s 附近 %d" % [g.secs, hot, g.alive_foes()])
		if g.nt.n_done() > n:
			n = g.nt.n_done()
			log += " %s@%.0f(%d人 %s)" % [run.now.town.at, g.secs, g.team_chars(1).size(), "/".join(g.team_chars(1).map(func(c: Character) -> String: return str(c.hp)))]
			for m: Dictionary in run.crew():
				if not m.offer.is_empty():
					run.pick(m.offer[0], m)
					if is_same(m, run.captain):
						for c in g.team_chars(1):
							g.gear.more(c)
		if a.has("log") and i % (64 * 20) == 0:
			print("  %.0f 队长 %s 任务 %s 敌 %d 警 %.0f 黑 %.2f 剩 %s" % [g.secs, g.lead.global_position.snapped(Vector3.ONE), str(g.brain[1].task(g.lead)).left(110), g.alive_foes(), g.alarm, g.nt.dark, str(g.nt.sites.values().map(func(s: Dictionary) -> int: return s.left))])
		if g.state == Game.State.OVER:
			print("NIGHT win=%d %s %s secs=%.0f kills=%d lost=%d left=%d fights=%d peak=%d avg=%.1f twists=%s%s" % [int(run.won), run.map_id(), run.log[-1].why, run.log[-1].secs, run.log[-1].kills, run.log[-1].lost.size(), run.alive().size(), fights, peak, sum / float(i + 1), "+".join(g.nt.twists), log])
			return
	print("FAIL 卡住了 ", log)
	fails += 1

## 大镇子没到之前：在普通镇子上随便标五处
func _fake_places() -> void:
	var l := [["hq", map.site_center(0)], ["radio", map.site_center(1)], ["armory", map.spawns(1)[0]], ["jail", map.hold_spots(2)[0].pos], ["power", map.spawns(0)[0]]]
	for q: Array in l:
		var holds: Array = []
		for z in 3:
			for s: Dictionary in map.hold_spots(z):
				holds.append(s)
		holds.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.pos.distance_to(q[1]) < y.pos.distance_to(q[1]))
		map.places.append({k = q[0], name = q[0], at = q[1], holds = holds.slice(0, 7)})

## 像会玩的人那样凑套装（set=1）；否则随手拿一样
func _best(run: Expedition) -> String:
	var l := run.offers()
	if a.has("set"):
		l.sort_custom(func(x: String, y: String) -> bool: return Expedition.style_n(run.perks, Expedition.PERKS[x].style) > Expedition.style_n(run.perks, Expedition.PERKS[y].style))
	return l[0]

func perks(l: Array, kind = 0) -> Expedition:
	var r := Expedition.new("town")
	r.now = {kind = ["raid", "hold", "bomb"][kind] if kind is int else kind, map = "town", intel = "", gifts = ["perk"]}
	r.cards = []
	for p: String in l:
		r.take(p)
	return r

func tool(id: String, c: Character = null) -> void:
	c = c if c else g.player
	c.set_meta("tool_" + id, 0.0)
	g.order(c, 10 + Expedition.TOOLS.find(id))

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
	Settings.exp_mode = ""
	Settings.intro_done = true
	Career.load_file()
	for slot in ["solo", "room", "daily"]:       # 上次测试半途停下会留着存档
		Expedition.forget(slot)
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
	ok(main.game.run == run and main.game.player.weapons[0].id == "s12" and run.diff == 0 and main.map_id == run.map_id() and Towns.is_town(main.map_id), "带上选的武器和难度，在 %s" % Towns.title(main.map_id))
	var maps := {}
	for st in 5:
		g = main.game
		maps[main.map_id] = true
		await ticks(6)
		g.time_left = 0.0
		await ticks(20)
		main._pause()
		await get_tree().process_frame
		ok(buttons(main, "返回主菜单（下次").size() == 1, "暂停页写明下次怎么接着打")
		await press(main, "继续")
		if st == 0:
			g._kill(mate(2), g.chief, "k47", false, false, Vector3.FORWARD)
			g._kill(g.player, g.chief, "k47", false, false, Vector3.FORWARD)
			await ticks(80)
			ok(g.take_over(g.player, mate(0)), "倒下后接管")
			main.pc.on_spawn()
			await ticks(6)
		if st in [1, 2]:                       # 有人打倒过敌人：结算之前先放回放
			await ticks(30)
			var foe: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c.alive)[0]
			foe.global_position = mate(0).global_position + Vector3(0.3, 0, 0.3)
			await ticks(8)
			g._kill(foe, g.player, "ak" if st == 1 else "k47", true, false, Vector3.FORWARD)
			await ticks(30)
		g._finish(true, "测试")
		g.time_left = 0.0
		if st in [1, 2]:
			ok(await until(func() -> bool: return main._view != null, 5) and not main.menu.visible and not main.hud.visible, "先放回放")
			var v: ReplayView = main._view
			ok(v.rp.chars.size() == g.chars.size() and v.clip.tags.has("爆头") and get_viewport().get_camera_3d() == v.cam, "回放里人都在 %s" % str(v.clip.tags))
			if st == 1:
				await get_tree().create_timer(0.4).timeout
				var e := InputEventAction.new()
				e.action = "jump"
				e.pressed = true
				Input.parse_input_event(e)
			ok(await until(func() -> bool: return main._view == null, 3 if st == 1 else 25), "按键跳过" if st == 1 else "放完自己结束")
		await until(func() -> bool: return main.menu.visible)
		await get_tree().process_frame
		if st in [1, 2]:
			ok(main.hud.visible and get_viewport().get_camera_3d() == main.pc.cam and main.find_children("*", "Replay", true, false).is_empty(), "收拾干净")
		if st < 4:
			ok(main.menu.exp._go.disabled == (run.due or st < 3), "没挑之前不能出发")
			var offer: Array = main.menu.exp._cards.keys()
			ok(offer.size() == (3 if run.due else 0), "三张强化 %s" % str(offer))
			var got: int = run.perks.size()
			if run.due:
				await press(main, Expedition.PERKS[offer[1]].name)
			var c: Array = run.cards
			ok(c.size() == (2 if st < 3 else 1) and (st == 3) == (c[0].kind == "hq"), "路线卡 %s" % str(c.map(func(q: Dictionary) -> Array: return [q.kind, q.map, q.intel, q.gifts])))
			ok(c.all(func(q: Dictionary) -> bool: return q.map != main.map_id and q.kind != run.log[-1].kind), "换地方、换任务")
			var want: Dictionary = c[-1]
			if st < 3:
				main.menu.exp._roads[1].pressed.emit()
			await press(main, "出发：")
			ok(await until(func() -> bool: return main.game is ExpGame and main.game != g), "进入第 %d 关 %s" % [st + 2, main.map_id])
			ok(run.perks.size() == got + int(not offer.is_empty()) and run.kind() == want.kind and main.map_id == want.map and main.game.intel == want.intel, "选的路和强化生效")
	ok(maps.size() >= 2, "换了地图")
	ok(buttons(main, "再来一次").size() == 1 and run.won, "总结页")
	await press(main, "再来一次")
	ok(await until(func() -> bool: return main.game is ExpGame and main.game.run != run), "再来一次")
	await ticks(6)
	main._pause()
	await get_tree().process_frame
	await press(main, "返回主菜单（下次")
	ok(main.game == null and main.exp_hud == null and main.menu.mode == "main", "回到主菜单")
	ok(Career.data.total.matches == played, "不计入生涯")
	await press(main, "小队远征")
	ok(main.menu.exp.run.stage == 0 and main.menu.exp._roads.size() == 2 and main.menu.exp.run.log.is_empty(), "放弃之后再打开是新的一队")
	main._begin(main.start_match)
	ok(await until(func() -> bool: return main.game != null) and main.map_id == "town" and not main.game.exped and main.game.can_buy(main.game.player), "之后普通对局照常")
	await ticks(10)
	main.to_menu()
	print("exped flow: 失败 ", fails)

## 每日远征从主菜单走到成绩
func flow_day() -> void:
	Settings.intro_done = true
	Career.load_file()
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await ticks(4)
	var run: Expedition
	# 每日远征：打到一半退出，接着打，打完有成绩，再打是练习
	var day := Expedition.today()
	Career.data.daily.erase(day)
	Expedition.forget("daily")
	await press(main, "每日远征")
	await press(main, "开始今天的远征")
	ok(await until(func() -> bool: return main.game is ExpGame) and main.game.run.daily == day and main.game.run.diff == 1, "开始每日远征")
	ok(Career.daily(day).score == -1, "开打就记下")
	await ticks(6)
	main._pause()
	await get_tree().process_frame
	await press(main, "返回主菜单（下次")
	await press(main, "每日远征")
	await press(main, "接着打：")
	ok(await until(func() -> bool: return main.game is ExpGame) and main.game.run.retries == 1, "接着打，记一次重打")
	run = main.game.run
	for st in 5:
		g = main.game
		await ticks(6)
		g.time_left = 0.0
		await ticks(6)
		g._finish(true, "测试")
		g.time_left = 0.0
		await until(func() -> bool: return main.menu.visible and main.game.state == Game.State.OVER)
		await get_tree().process_frame
		if st < 4:
			if run.due:
				await press(main, Expedition.PERKS[main.menu.exp._cards.keys()[0]].name)
			if run.cards.size() > 1:
				main.menu.exp._roads[0].pressed.emit()
			await press(main, "出发：")
			await until(func() -> bool: return main.game is ExpGame and main.game != g)
	ok(run.won and Career.daily(day).score == run.score() and run.score() > 5000 and Expedition.saved("daily") == null, "每日成绩 %d" % run.score())
	ok(buttons(main, "复制成绩").size() == 1, "能复制成绩")
	await press(main, "回到每日远征")
	ok(main.game == null and buttons(main, "再练一次").size() == 1 and buttons(main, "开始今天").is_empty(), "当天只能再练")
	await press(main, "再练一次")
	ok(await until(func() -> bool: return main.game is ExpGame) and main.game.run.practice, "练习")
	await ticks(6)
	main.to_menu()
	ok(Career.daily(day).score == run.score() and Expedition.saved("daily") == null, "练习不动成绩也不存盘")
	print("exped flow_day: 失败 ", fails)

## 只留规则，机器人都不动
func still() -> void:
	g.time_left = 0.0
	await ticks(2)
	for c in g.chars:
		if c.alive and c.controller is Bot:
			c.controller.queue_free()
			c.controller = null
			c.cmd.move = Vector2.ZERO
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
	# --- 队伍与强化 ---
	var run := perks([])
	ok(run.members.size() == 3 and run.alive().size() == 3 and run.members.map(func(m: Dictionary) -> String: return m.name).size() == 3, "三名队员")
	ok(run.offers().size() == 3, "三选一")
	for p: String in Expedition.PERKS:
		run.take(p)
		ok(Expedition.perk_text(p).length() > 10 and not "%s" in Expedition.perk_text(p), "强化说明 " + Expedition.PERKS[p].name)
	ok(run.offers().is_empty(), "拿过的不再出现")
	for st: String in Expedition.STYLES:
		ok(Expedition.PERKS.values().filter(func(q: Dictionary) -> bool: return q.style == st).size() == 3, "每种打法三样 " + st)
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
	tool("drone")
	await ticks(2)
	ok(g.gear.left.drone == 2 and g.xs.scanned(foe) > 0.0, "无人机标出敌人 %d 个" % g.xs.scans.size())
	var open := Vector3.INF
	for p in g.dm_points:
		if not map.is_roofed(int(p.x / GameMap.CELL), int(p.z / GameMap.CELL)) and g._world_ray(p + Vector3.UP * 40.0, p + Vector3.UP * 0.5).is_empty():
			open = p
	g.player.global_position = open + Vector3(0.5, 0, 0)
	g.player.pitch = -1.2
	tool("mortar")
	ok(g.gear.left.mortar == 2 and g.gear.rounds.size() == 6, "呼叫迫击炮")
	g.gear.rounds.clear()
	g.player.hp = 100
	foe.global_position = open + Vector3(3, 0, 0)
	g.player.global_position = open + Vector3(40, 0, 0)
	for i in 4:
		g.blast(open + Vector3(3, 0, 1))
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
	ok(run.stage == 1 and run.cards.size() == 2, "发出下一关的路线")
	run = perks([], 2)
	await fresh(run, true)
	await still()
	g.bomb.t = 0.05
	await ticks(8)
	ok(g.state == Game.State.POST and not g.win, "炸了就输")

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
	run.take("rush", g.souls[h[1].cid])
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
	g.blast(h[1].global_position, h[0])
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
	run.now = {kind = "hold", map = "town", intel = "", gifts = ["perk"]}
	var kept: Array = run.cards.duplicate(true)
	h = await crew(run, 3)
	run.cards = kept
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
	ok(copy.stage == 1 and copy.members.size() == 3 and not copy.members[0].has("who") and copy.cards.size() == 2 and Expedition.fate(copy.members[0]) == Expedition.fate(run.members[0]), "整轮进度传得过去")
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

# ---------- 0.11.0：路线、新任务、道具、伤势 ----------

## 让所有敌人别动、别碍事
func clear_foes(keep: Array = []) -> void:
	for c in g.team_chars(0):
		if not c in keep:
			g._bench(c)

func hold_use(c: Character, p: Vector3, secs := 2.8) -> void:
	c.global_position = p + Vector3(0.7, 0.05, 0)
	c.cmd.use = true
	await ticks(int(secs * 64))
	c.cmd.use = false

## 一块 14 米长的开阔地：[起点, 方向]
func lane(l := 14.0) -> Array:
	for p in g.dm_points:
		for d: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
			if [-1.6, 0.0, 1.6].all(func(k: float) -> bool: return g._clear(p + d.cross(Vector3.UP) * k + Vector3.UP * 1.3, p + d.cross(Vector3.UP) * k + d * l + Vector3.UP * 1.3) and not g._clear(p + d * (l - 2.0 + absf(k)) + Vector3.UP, p + d * (l - 2.0 + absf(k)) + Vector3.DOWN)):
				return [p, d]
	return [Vector3.INF, Vector3.ZERO]

## 一名真人带着机器人队员时：忍着、跟上、上车、扔雷
func led() -> void:
	var run := perks([], "raid")
	await fresh(run, true)
	g.time_left = 0.0
	await ticks(3)
	var ln := lane(20.0)
	var open: Vector3 = ln[0]
	var side: Vector3 = ln[1]
	ok(open != Vector3.INF, "找到长一点的开阔地")
	var foe: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief)[0]
	for c in g.team_chars(0):
		c.controller.queue_free()
		c.controller = null
		if c != foe:
			c.global_position.y = -30.0
			c.process_mode = Node.PROCESS_MODE_DISABLED
	var b := mate(0)
	for i in [1, 2]:
		g.mems.erase(mate(i))
		g._bench(mate(i))
	var at := func(c: Character, p: Vector3, d: Vector3) -> void:
		c.global_position = p
		c.velocity = Vector3.ZERO
		c.yaw = atan2(-d.x, -d.z)
		c.cmd.yaw = c.yaw
	at.call(foe, open + side * 16.0, side)
	at.call(b, open, side)
	at.call(g.player, open + side * 1.5, side)
	b.controller.lvl = 2
	b.hp = 60
	b.nades.assign(["he", "he"])
	await ticks(64 * 3)
	ok(b.controller.target == foe and foe.hp == 100, "没被发现时只瞄着不开枪，自己带着伤也一样")
	foe.global_position.y = -30.0
	b.controller._nade_cd = 0.0
	b.controller._chase = true
	for i in 64 * 5:
		await get_tree().physics_frame
		b.controller._nade_cd = 0.0
		b.controller.last_seen_t = maxf(b.controller.last_seen_t, g.clock - 4.0)
	ok(b.nades.size() == 2 and b.global_position.distance_to(g.player.global_position) < 7.0, "看不见了也不扔雷、不追出去")
	at.call(foe, open + side * 17.0, side)
	at.call(b, open + side * 13.0, side)
	at.call(g.player, open, side)
	await ticks(64 * 4)
	ok(b.global_position.distance_to(g.player.global_position) < 6.5 and foe.hp == 100, "队长走开就跟上，不盯着敌人发呆 %.1f 米" % b.global_position.distance_to(g.player.global_position))
	# 队长扔的雷也算动手
	g.player.global_position = open
	g.noise(open, 45.0, g.player)
	ok(not g.brain[1].hushed_up(b), "队长扔了手雷，队员可以开火")
	foe.global_position = open + side * 16.0
	g.brain[0].alert.clear()
	g.alarm = -1.0
	g.noise(open, 45.0, g.player)
	ok(not g.brain[0].alert.is_empty(), "手雷响了，附近的敌人会喊人")
	# 倒数时还在打的人也得上车
	g.exit_pos = g.map.spawns(1)[0]
	g.phase = 1
	g.job.uses.clear()
	g.kind = "hq"
	g.time_left = 3.0
	g._more = 99.0
	g._queue = 0
	g.player.global_position = g.exit_pos
	var out := NavigationServer3D.map_get_path(g.get_world_3d().navigation_map, g.exit_pos, map.site_center(0), true)
	var k := 1
	while k < out.size() - 1 and out[k].distance_to(g.exit_pos) < 9.0:
		k += 1
	var away := (out[k] - g.exit_pos).normalized() * Vector3(1, 0, 1)
	var from := NavigationServer3D.map_get_closest_point(g.get_world_3d().navigation_map, g.exit_pos + away * 12.0)
	at.call(b, from, away)
	at.call(foe, from + away * 5.0, -away)
	foe.hp = 9000
	b.nades.clear()
	await ticks(64 * 8 + 10)
	ok(g.win and run.members[0].alive and b.global_position.distance_to(g.exit_pos) < 6.0, "倒数时边打边上车，时间到了也算 %s %.1f 米" % [g.why, b.global_position.distance_to(g.exit_pos)])
	# 救起来之后，掉在旁边的枪不再多一把
	run = perks([], "raid")
	await fresh(run, true)
	await still()
	b = mate(0)
	g._kill(b, g.chief, "k47", false, false, Vector3.FORWARD)
	ok(g.items.size() == 1, "倒下时枪掉在旁边")
	g.player.global_position = g.downed[0].pos + Vector3(0.8, 0, 0)
	g.player.cmd.use = true
	await ticks(64 * 3 + 6)
	g.player.cmd.use = false
	ok(b.alive and g.items.is_empty() and b.weapons[0] != null, "救起来就拿回自己的枪")
	# 伏击也有神枪手；搜刮每多一箱都有东西
	run = perks([], "ambush")
	run.now.intel = "snipe"
	await fresh(run, true)
	ok(g.team_chars(0).any(func(c: Character) -> bool: return c.weapons[0] and c.weapons[0].id == "n96"), "伏击：情报说有神枪手就真有")
	var seen := func(p: Vector3) -> int: return g.dm_points.filter(func(q: Vector3) -> bool: return q.distance_to(p) > 14.0 and g._clear(q + Vector3.UP * 1.6, p + Vector3.UP * 1.4)).size()
	ok(seen.call(g.job.path[0]) < seen.call(map.spawns(1)[0]) and g._way(g.job.path[0], g.job.path[3]) > 20.0, "通讯员等在隐蔽处 %d 处看得见，原来 %d 处" % [seen.call(g.job.path[0]), seen.call(map.spawns(1)[0])])
	run = perks([], "loot")
	run._hire("medic")
	run.now.gifts = ["perk", "supply"]
	run.finish(true, "", 1.0, 1, [], 3)
	ok(run.log[0].gifts.size() == 4 and run.perks.size() == 2 and run.due and "“" in Expedition.gift_text(run.log[0].gifts), "三箱都有奖励 %s" % Expedition.gift_text(run.log[0].gifts))

## 摆好一个人：位置、朝向，不动
func put(c: Character, p: Vector3, d: Vector3) -> void:
	c.global_position = p
	c.velocity = Vector3.ZERO
	c.yaw = atan2(-d.x, -d.z)
	c.pitch = 0.0
	c.cmd.yaw = c.yaw
	c.cmd.pitch = 0.0

## 从 a 的眼睛朝 p 开一枪，返回 v 掉了多少血
func shoot(a: Character, v: Character, id: String, p: Vector3) -> int:
	var was := v.hp
	v.hp = maxi(v.hp, 250)             # 一枪打不死，后面还要接着试
	var h0 := v.hp
	g.fire_bullet(a, a.eye(), (p - a.eye()).normalized(), id)
	var out := h0 - v.hp
	v.hp = was
	return out

## 0.12.0：特殊敌人、指挥官、削弱、出发点
func special() -> void:
	# --- 路线卡 ---
	var bosses := {}
	for i in 40:
		var q := Expedition.new("town")
		bosses[q.boss] = true
		q.choose(0)
		for st in 4:
			q.finish(true, "", 1.0, 1, [], 1)
			if q.due:
				q.take(q.offers()[0])
			if q.cards.size() == 2 and (q.cards.any(func(c: Dictionary) -> bool: return c.foes.is_empty() or c.cut == "" or (c.kind == "hold" and "radio" in c.foes)) or q.cards[0].foes[0] == q.cards[1].foes[0] or (q.cards[0].cut == q.cards[1].cut and q.cuts.size() < 3)):
				ok(false, "路线卡上的特殊敌人不对 %s" % str(q.cards))
			q.choose(randi() % q.cards.size())
		if q.now.kind != "hq" or q.cuts.size() != 4 or ["armor", "where", "chase"].any(func(c: String) -> bool: return q.cuts.count(c) > 1):
			ok(false, "削弱不对 %s" % str(q.cuts))
	ok(bosses.size() == 2, "两名指挥官都会遇到")
	var run := perks([])
	run.humans = 1
	ok(range(60).any(func(_i: int) -> bool: return "sync" in run.offers()), "有机器人队员时能抽到同步开火")
	run.humans = 4
	ok(not range(60).any(func(_i: int) -> bool: return "sync" in run.offers()), "四名真人时不给同步开火")
	# --- 出发点 ---
	for id in ["town", "port", "frost"]:
		await load_map(id)
		run = perks([], "raid")
		run.now.map = id
		await fresh(run, true)
		var l: Array = g.ways_in()
		ok(l.size() >= 2 and l.all(func(p: Vector3) -> bool: return g._around(p).size() >= 5 and l.all(func(o: Vector3) -> bool: return o == p or g._way(o, p) > 16.0)), "%s 有 %d 处出发点，站得下、隔得远" % [id, l.size()])
		ok(g.start in l and mate(0).global_position.distance_to(g.start) < 4.0 and g.team_chars(0).all(func(c: Character) -> bool: return c.global_position.distance_to(g.start) > 18.0), "%s 小队从其中一处出发，周围没有敌人" % id)
	# --- 盾兵 ---
	await load_map("town")
	run = perks([], "raid")
	run.now.foes = ["shield"]
	await fresh(run, true)
	ok(g.team_chars(0).filter(func(c: Character) -> bool: return c.special == "shield").size() == 1 and g.xs != null, "这一关有一名盾兵")
	await still()
	var ln := lane(20.0)
	var o: Vector3 = ln[0]
	var d: Vector3 = ln[1]
	var s: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c.special == "shield")[0]
	clear_foes([s, g.chief])
	put(g.chief, o + Vector3.DOWN * 0.0 + d * 200.0, d)
	put(g.player, o, d)
	put(s, o + d * 10.0, -d)
	s.armor = 0
	s.helmet = false
	await ticks(2)
	ok(s.shield_up() and shoot(g.player, s, "k47", s.chest_pos()) == 0 and shoot(g.player, s, "k47", s.head_pos()) == 0, "正面打胸口、打头都被盾挡住")
	ok(shoot(g.player, s, "k47", s.global_position + Vector3.UP * 0.17) > 0 or shoot(g.player, s, "k47", s.global_position + Vector3.UP * 0.17 + d.cross(Vector3.UP) * 0.1) > 0, "盾下面露出来的脚打得到")
	ok(shoot(g.player, s, "n96", s.chest_pos()) > 0, "N96 打得穿")
	put(s, o + d * 10.0, d)
	ok(shoot(g.player, s, "k47", s.chest_pos()) > 0, "从背后打得到")
	put(s, o + d * 10.0, d.cross(Vector3.UP))
	ok(shoot(g.player, s, "k47", s.chest_pos()) > 0, "从侧面打得到")
	put(s, o + d * 10.0, -d)
	s.blind_t = 2.0
	ok(shoot(g.player, s, "k47", s.chest_pos()) > 0, "被闪到就举不住盾")
	s.blind_t = 0.0
	s.model._reload = 1.0
	ok(shoot(g.player, s, "k47", s.chest_pos()) > 0, "换子弹时盾是放下的")
	s.model._reload = 0.0
	ok(s.controller == null and s.cur == "g9", "盾兵只用手枪")
	# --- 通讯兵：喊完才有增援；先打掉就没有 ---
	for kill in [false, true]:
		run = perks([], "raid")
		run.now.foes = ["radio"]
		await fresh(run, true)
		await still()
		var r: Character = g.foes.radio
		ok(r != null and r.alive and r.special == "radio", "这一关有通讯兵")
		var n := g.alive_foes()
		g.alarm = 0.1
		g._more = 0.0
		await ticks(64 * 2)
		ok(g.alive_foes() == n and g._queue == 0, "他不喊就没有增援")
		g.foes.calling = ExpFoes.CALL_T - 1.0
		await ticks(16)
		ok(g.xs.call.size() == 2 and g.xs.call[0] == r.cid, "界面上看得到他在喊")
		if kill:
			g._kill(r, g.player, "r4", false, false, Vector3.FORWARD)
		await ticks(64 * 3)
		ok((g._queue + g.alive_foes() > n) != kill, "打掉他，增援就不来了" if kill else "喊完了，增援来了")
		ok(g.foes.calling < 0.0, "不再喊")
	# --- 猎手：先瞄后打，打完换地方（机器人自己来） ---
	run = perks([], "raid")
	run.now.foes = ["hunter"]
	await fresh(run, true)
	g.time_left = 0.0
	await ticks(2)
	var h: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c.special == "hunter")[0]
	for c in g.team_chars(1):
		if c != g.player:
			g.mems.erase(c)
			g._bench(c)
	clear_foes([h, g.chief])
	g.chief.controller.queue_free()
	g.chief.controller = null
	put(g.chief, o + d * 200.0, d)
	put(g.player, o, d)
	put(h, o + d * 18.0, -d)
	h.controller.lvl = 2
	g.player.hp = 9000
	g.alarm = 1.0
	var t0 := -1.0
	var fired := -1.0
	for i in 64 * 12:
		await get_tree().physics_frame
		g.player.velocity = Vector3.ZERO
		if t0 < 0.0 and not g.xs.lasers.is_empty():
			t0 = g.clock
		if g.foes.tally.shots > 0:
			fired = g.clock
			break
	ok(t0 > 0.0 and fired - t0 > 1.2 and fired - t0 < 5.0, "先亮激光，%.1f 秒之后才开枪" % (fired - t0))
	var from := h.global_position
	await ticks(64 * 6)
	ok(h.global_position.distance_to(from) > 5.0, "开完枪换了地方 %.0f 米" % h.global_position.distance_to(from))
	# --- 指挥官 ---
	for b: String in Expedition.BOSSES:
		run = perks([], "hq")
		run.stage = 4
		run.boss = b
		await fresh(run, true)
		var full := g.alive_foes()
		ok(g.chief.special == b and g.chief.display_name == Expedition.BOSSES[b].name and not g.chief_known, "%s坐镇，位置不明，共 %d 人" % [g.chief.display_name, full])
		run = perks([], "hq")
		run.stage = 4
		run.boss = b
		run.cuts = ["guards", "guards", "armor", "where"]
		await fresh(run, true)
		ok(g.chief_known and full - g.alive_foes() >= 3, "削弱之后：知道位置，人从 %d 减到 %d" % [full, g.alive_foes()])
		ok(g.foes.bare if b == "tu" else g.chief.armor == 0, "护甲没了")
	run = perks([], "hq")
	run.stage = 4
	run.boss = "tu"
	await fresh(run, true)
	await still()
	clear_foes([g.chief])
	put(g.player, o, d)
	put(g.chief, o + d * 10.0, -d)
	g.chief.hp = 250
	var front := shoot(g.player, g.chief, "k47", g.chief.chest_pos())
	put(g.chief, o + d * 10.0, d)
	var back := shoot(g.player, g.chief, "k47", g.chief.chest_pos())
	ok(front > 0 and back > front * 1.5, "屠夫正面 %d 点，背后 %d 点" % [front, back])
	g._queue_t = 9.0
	g.chief.hp = 120
	await ticks(4)
	ok(g.foes.second and g.foes.bare and g._queue > 0, "剩一半血：甲碎了，喊来护卫")
	g._queue = 0
	# --- 带伤进下一关 ---
	run = perks([], "raid")
	await fresh(run, true)
	await still()
	g._kill(g.player, g.chief, "k47", false, false, Vector3.FORWARD)
	bleed()
	g._kill(g.chief, mate(0), "k47", false, false, Vector3.FORWARD)
	await ticks(2)
	g.time_left = 0.0
	await ticks(2)
	ok(run.captain.hurt, "队长没被救起来，下一关也带着伤")
	run = perks([], "raid")
	await fresh(run, true)
	await still()
	g._kill(mate(1), g.chief, "k47", false, false, Vector3.FORWARD)
	g._kill(g.chief, mate(0), "k47", false, false, Vector3.FORWARD)
	await ticks(2)
	g.time_left = 0.0
	await ticks(2)
	ok(run.members[1].alive and run.members[1].hurt, "打赢时还倒着的人抬回来，带着伤")

func more() -> void:
	# --- 路线与奖励 ---
	var seen := {}
	var hands := 0
	for i in 60:
		var q := Expedition.new("town")
		if q.cards.size() != 2 or q.cards[0].map == q.cards[1].map or not q.cards.all(func(c: Dictionary) -> bool: return Towns.is_town(c.map) and Towns.pack(c.map) == "town"):
			ok(false, "第一关两张卡是用同一套素材的两座新镇子 %s" % str(q.cards))
		q.choose(randi() % 2)
		for st in 4:
			var was: Dictionary = q.now
			q.finish(true, "", 1.0, 1, [], 1 + randi() % 3 if was.kind == "loot" else 1)
			if q.due:
				var l := q.offers()
				if l.is_empty() or l.any(func(p: String) -> bool: return q.has(p)):
					ok(false, "强化重复")
				q.take(l[0])
			if st < 3:
				if q.cards.size() != 2 or q.cards[0].kind == q.cards[1].kind or q.cards.any(func(c: Dictionary) -> bool: return c.kind == was.kind or c.map == was.map or c.gifts.is_empty()):
					ok(false, "路线卡不对 %s" % str(q.cards))
				if q.cards.filter(func(c: Dictionary) -> bool: return Expedition.INTEL[c.intel].risk == 1 and c.gifts.size() == 2).size() != 1:
					ok(false, "应该一稳一险 %s" % str(q.cards))
				for c: Dictionary in q.cards:
					seen[c.kind] = true
			q.choose(randi() % q.cards.size())
		if q.now.kind != "hq" or q.alive().size() > Expedition.MATES:
			ok(false, "最后一关 %s 队员 %d" % [q.now.kind, q.alive().size()])
		q.finish(true, "", 1.0, 1, [])
		if not q.won:
			ok(false, "五关打完要算赢")
		var all := []
		for l: Array in q.places.values():
			all.append_array(l)
		var hand := all.filter(func(id: String) -> bool: return not Towns.is_town(id))
		hands += hand.size()
		if hand.size() > 1 or not Towns.is_town(q.now.map) or all.map(func(id: String) -> int: return Towns.seed_of(id) if Towns.is_town(id) else hash(id)).any(func(s: int) -> bool: return all.filter(func(id: String) -> bool: return Towns.is_town(id) and Towns.seed_of(id) == s).size() > 1) or not all.all(Towns.known):
			ok(false, "镇子重复，或手工图太多 %s" % str(all))
	ok(hands > 20 and hands < 58, "60 轮里有 %d 轮出现手工图" % hands)
	ok(seen.size() == 6, "六种任务都会出现 %s" % str(seen.keys()))
	# --- 伤势 ---
	var run := perks([], "raid")
	run.members[0].saved = true
	run.captain.saved = true
	run.finish(true, "", 1.0, 1, [])
	ok(run.members[0].hurt and run.captain.hurt and not run.members[1].hurt and not run.members[0].saved, "被救过的人带伤")
	run.now = {kind = "bomb", map = "town", intel = "armor", gifts = ["supply"]}
	await fresh(run, true)
	await still()
	ok(g.player.hp == 75 and mate(0).hp == 75 and mate(1).hp == 100 and g.max_hp(mate(0)) == 75, "带伤上场 %d" % mate(0).hp)
	ok(g.team_chars(0).all(func(c: Character) -> bool: return c.armor == 100 and c.helmet), "情报：重甲")
	run.finish(true, "", 1.0, 1, [])
	ok(run.stock and not run.members[0].hurt, "补给治好伤")
	run.now = {kind = "raid", map = "town", intel = "snipe", gifts = ["recruit"]}
	await fresh(run, true)
	ok("he" in mate(1).nades and g.team_chars(0).any(func(c: Character) -> bool: return c.weapons[0] and c.weapons[0].id == "n96"), "多带手雷；情报：神枪手")
	run.finish(true, "", 1.0, 1, [])
	ok(run.alive().size() == 4 and run.members[3].role == "medic", "新队员先补医护兵")
	# --- 伏击 ---
	run = perks([], "ambush")
	await fresh(run, true)
	g.time_left = 0.0
	await ticks(3)
	for c in g.team_chars(1):
		c.global_position = map.spawns(0)[0] + Vector3(0, 0, randf())
		c.process_mode = Node.PROCESS_MODE_DISABLED
	ok(g.chief.display_name == "通讯员" and g.team_chars(0).size() >= 6 and g.xs.ends.size() == 1, "通讯员和护卫 %d 人" % g.team_chars(0).size())
	await ticks(64 * 4)
	ok(g.chief.global_position.distance_to(g.job.path[0]) < 4.0 and not g.job.gone, "先等着")
	g.time_left = 0.0
	var est := 0.0
	for i in 64 * 100:
		await get_tree().physics_frame
		if i == 64:
			est = g.time_left
		if g.state != Game.State.LIVE:
			ok(not g.win and absf(i / 64.0 - est) < est * 0.45, "走到终点就跑了：估 %.0f 秒，实际 %.0f 秒" % [est, i / 64.0])
			break
	ok(g.state == Game.State.POST, "走得到终点，还差 %.0f 米" % g.job._far)
	run = perks([], "ambush")
	await fresh(run, true)
	await still()
	g._kill(g.chief, g.player, "r4", false, false, Vector3.FORWARD)
	await ticks(2)
	ok(g.win, "截下就赢")
	# --- 搜刮 ---
	run = perks([], "loot")
	await fresh(run, true)
	await still()
	clear_foes()
	ok(g.xs.uses.size() == 3 and g.xs.things.size() == 3 and g.phase == 0, "三箱补给")
	var first: Vector3 = g.job.uses[0].pos
	g.player.global_position = first + Vector3(0.7, 0.05, 0)
	ok(g.use_taken(g.player), "使用键用来开箱")
	await hold_use(g.player, first)
	ok(g.job.got == 1 and g.phase == 1 and g.alarm >= 0.0 and g.xs.uses.size() == 2, "拿到一箱就能撤")
	clear_foes()
	g._more = 99.0
	var second: Vector3 = g.job.uses[0].pos
	await hold_use(mate(1), second)
	ok(g.job.got == 2, "再拿一箱 人在 %s 箱在 %s 活着 %s 状态 %s" % [mate(1).global_position, second, mate(1).alive, g.job.uses])
	clear_foes()
	g._more = 99.0
	g._queue = 0
	for c in g.team_chars(1):
		c.global_position = g.exit_pos + Vector3(randf(), 0, randf())
	await ticks(64 * 8 + 10)
	ok(g.win and "2 箱" in g.why, "带着两箱撤离 %s" % g.why)
	g.time_left = 0.0
	await ticks(2)
	ok(run.log[0].gifts.size() == 2, "多拿一箱多一样奖励 %s" % str(run.log[0].gifts))
	# --- 营救：陌生人、自己人 ---
	for own in 2:
		run = perks([], "rescue")
		if own:
			run.members[0].alive = false
			run.members[0].died = {left = true, map = "port", stage = 0}
			ok(run.captives().size() == 1, "没赶上的人被俘")
			run.now.who = run.members[0].name
		await fresh(run, true)
		await still()
		clear_foes()
		var cap: Character = g.job.captive
		ok(cap.bound and cap.alive and not cap in g.team_chars(1) and g.team_chars(1).size() == (3 if own else 4), "绑着的人不算在队里")
		g.damage(cap, g.chief, 999, "k47", 0, Vector3.FORWARD)
		ok(cap.alive, "绑着的时候打不死")
		await hold_use(g.player, cap.global_position)
		ok(not cap.bound and cap in g.team_chars(1) and cap.controller is Bot and g.phase == 1 and is_same(g.mems[cap], g.job.person), "松绑后跟着走 %s" % cap.display_name)
		ok(run.members.size() == (3 if own else 4) and run.members.all(func(q: Dictionary) -> bool: return q.alive), "他算队里的人了")
		clear_foes()
		g._more = 99.0
		g._queue = 0
		cap.controller.queue_free()
		cap.controller = null
		for c in g.team_chars(1):
			if c != cap:
				c.global_position = g.exit_pos + Vector3(randf(), 0, randf())
		await ticks(20)
		ok(not g.leaving, "他没到就不能走")
		if own:
			cap.global_position = g.exit_pos
			await ticks(64 * 8 + 10)
			ok(g.win and run.members[0].alive, "把自己人救回来了")
		else:
			g.mems[cap].saved = true
			cap.spawn_protect = 0.0
			g._kill(cap, null, "he", false, false, Vector3.FORWARD)
			await ticks(3)
			ok(g.state == Game.State.POST and not g.win, "他死了就失败：%s" % g.why)
	# --- 指挥部 ---
	run = perks([], "hq")
	run.stage = 4
	await fresh(run, true)
	await still()
	ok(g.chief.display_name == Expedition.BOSSES[run.boss].name and g.alive_foes() >= 9, "指挥部 %d 人" % g.alive_foes())
	g._kill(g.chief, g.player, "r4", false, false, Vector3.FORWARD)
	await ticks(2)
	ok(g.phase == 1 and g.state == Game.State.LIVE and g._way(g.point, g.exit_pos) > 28.0, "击毙后还要撤离")
	clear_foes()
	g._more = 99.0
	g._queue = 0
	for c in g.team_chars(1):
		c.global_position = g.exit_pos + Vector3(randf(), 0, randf())
	await ticks(64 * 8 + 10)
	g.time_left = 0.0
	await ticks(2)
	ok(run.over and run.won, "端掉指挥部，远征成功")
	# --- 死守：布置时间与来路 ---
	run = perks([], "hold")
	await fresh(run, true)
	await still()
	ok(g.next_wave > 24.0, "先有时间布置")
	mate(2).nades.clear()
	g.next_wave = 11.9
	await ticks(2)
	ok(g.gates.size() > 1 and g.xs.ends.size() == 1, "头一波从一个口子来，据点有 %d 个口子" % g.gates.size())
	var from: Vector3 = g.doors[0]
	g.next_wave = 0.0
	await ticks(2)
	ok(g.team_chars(0).any(func(c: Character) -> bool: return c.global_position.distance_to(from) < 4.0) and mate(2).nades.size() == 1, "真从那里来，还补了一颗投掷物")
	var used_ways := {}
	for w in g.waves.size():
		g.wave = w
		g._plan_wave()
		ok(g.ways.size() == g.doors.size() and g.ways.all(func(p: Vector3) -> bool: return p.distance_to(g.point) < 20.0), "第 %d 波走 %d 路：%s" % [w + 1, g.ways.size(), said[-1]])
		for p: Vector3 in g.ways:
			used_ways[p] = true
	ok(used_ways.size() == g.gates.size() and g.ways.size() == mini(3, g.gates.size()), "每个口子都会来人，最后一波全都来")
	ok(g.brain[1]._spots.size() >= 2, "队员跟着换位置")
	# --- 每样道具一个键 ---
	var keys := {}
	for t: String in Expedition.TOOLS:
		keys[Settings.key("tool_" + t)] = true
		ok(Settings.key("tool_" + t) in Expedition.perk_text(t), "%s 的说明写着自己的键" % t)
	ok(keys.size() == Expedition.TOOLS.size(), "道具的键互不相同")
	# --- 忍着不开枪、同步开火 ---
	run = perks(["sync", "quiet"], "raid")
	await fresh(run, true)
	g.time_left = 0.0
	await ticks(3)
	for c in g.team_chars(0):
		c.controller.queue_free()
		c.controller = null
	var ln := lane()
	var open: Vector3 = ln[0]
	var side: Vector3 = ln[1]
	ok(open != Vector3.INF, "找到开阔地")
	var foes := g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief).slice(0, 3)
	for c in g.team_chars(0):
		if not c in foes:
			c.global_position = Vector3(c.global_position.x, -30, c.global_position.z)
			c.process_mode = Node.PROCESS_MODE_DISABLED
	var yaw := atan2(-side.x, -side.z)
	var ac := side.cross(Vector3.UP)
	for i in 3:
		foes[i].global_position = open + side * 12.0 + ac * (i - 1) * 1.6
		foes[i].yaw = yaw
		foes[i].cmd.yaw = yaw
		mate(i).global_position = open + ac * (i - 1) * 1.6
		mate(i).yaw = yaw
		mate(i).cmd.yaw = yaw
	g.player.global_position = open - side * 1.5
	g.player.yaw = yaw
	g.player.cmd.yaw = yaw
	g.player.pitch = 0.0
	await ticks(64 * 3)
	ok(foes.all(func(c: Character) -> bool: return c.alive and c.hp == 100), "队员看见了也忍着不开枪")
	tool("sync")
	ok(g.gear.marks.size() == 3 and g.xs.sync_t >= 0.0, "标出三个")
	await ticks(32)
	ok(foes.all(func(c: Character) -> bool: return c.alive), "等着")
	g.noise(g.player.global_position, 60.0, g.player)
	await ticks(2)
	ok(foes.all(func(c: Character) -> bool: return not c.alive) and g.alarm < 0.0, "一起开火，三个同时倒下，没惊动别人")
	# --- 遥控炸药、诱饵 ---
	run = perks(["charge", "decoy", "armor", "fire"], "raid")
	await fresh(run, true)
	await still()
	ok(g.player.nades.count("inc") == 2, "火攻多带燃烧弹")
	g.player.global_position = open
	g.player.pitch = -1.2
	var foe: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief)[0]
	tool("charge")
	await ticks(2)
	ok(g.gear.left.charge == 2 and g.gear.charges.size() == 1 and g.xs.things.size() == 1, "放下炸药")
	var at0: Vector3 = g.gear.charges[0].pos
	foe.global_position = at0 + side * 1.5 + Vector3.UP * 0.05
	g.player.global_position = open + Vector3(40, 0, 0)
	tool("charge")
	await ticks(2)
	ok(not foe.alive and g.gear.charges.is_empty() and g.xs.things.is_empty() and g.gear.left.charge == 2, "再按一次引爆 %s %d 炸药 %s 人 %s 炸点 %s 玩家 %s" % [foe.alive, foe.hp, g.gear.charges, foe.global_position, at0, g.player.global_position])
	mate(1).set_meta("tool_charge", 0.0)
	g.gear.bags[mate(1).cid] = {charge = 1}
	g.gear.use(mate(1), Expedition.TOOLS.find("charge"))
	mate(1).alive = false
	tool("charge")
	await ticks(2)
	mate(1).alive = true
	ok(g.gear.charges.is_empty() and g.gear.left.charge == 2, "放的人倒下了，别人也能引爆")
	mate(0).hp = 100
	mate(1).hp = 100
	mate(2).hp = 100
	g.start_fire(990, "molly", PackedVector3Array([mate(0).global_position]), 5.0, g.chief)
	await ticks(64)
	ok(mate(0).hp == 100, "不怕火")
	g.damage(mate(1), g.chief, 40, "k47", 3, Vector3.FORWARD)
	var lost := 100 - mate(1).hp
	run.perks.erase("armor")
	g.damage(mate(2), g.chief, 40, "k47", 3, Vector3.FORWARD)
	ok(lost < 100 - mate(2).hp, "重甲少受伤 %d 对 %d" % [lost, 100 - mate(2).hp])
	await fresh(perks(["decoy"], "raid"), true)
	await still()
	var guard: Character = null
	for c in g.team_chars(0):
		var j: Dictionary = g.brain[0].jobs[c]
		if c != g.chief and not j.get("stay", false):
			guard = c
	g._make_bot(guard)
	guard.controller.on_spawn()
	var old: String = g.brain[0].jobs[guard].k
	g.brain[0].lure(guard.global_position + Vector3(6, 0, 0), 3.0)
	ok(g.brain[0].jobs[guard].k == "lure" and g.brain[0].task(guard).k == "go", "诱饵引走守军")
	g.clock += 8.0
	g.brain[0].task(guard)
	ok(g.brain[0].jobs[guard].k == old and g.alarm < 0.0, "过一会儿回去，没有警报")

## 死守：敌人都从哪些口子进来。… -- gates [map=town]
func gates() -> void:
	for id: String in [a.map] if a.has("map") else ["town", "port", "frost"]:
		await load_map(id)
		for z in 2:
			var hits := {}
			var cl := []
			for rep in 5:
				var run := perks([], 1)
				await fresh(run, true)
				if g.zone != z:
					g.zone = z
					g.point = map.site_center(z)
				var i := 1
				for c in g.team_chars(1):
					c.global_position = map.hold_spots(z)[i % map.hold_spots(z).size()].pos
					i += 1
				if rep == 0:
					for p: Vector3 in g.dm_points:
						_gate(p, cl)
					print("== %s %s 点：%d 个落点 -> %s" % [id, "AB"[z], g.dm_points.size(), str(cl.map(func(q: Array) -> String: return "%s(%d,%d) %d处" % [g.brain[1]._place(q[0]), q[0].x, q[0].z, q[1]]))])
				g.wave = 0
				g._find_gates()
				for w in g.waves.size():
					g.wave = w
					g._plan_wave()
					for q: Vector3 in g.ways:
						var k := "%s(%d,%d)" % [g.gates.filter(func(o: Dictionary) -> bool: return o.at == q)[0].name if g.gates.any(func(o: Dictionary) -> bool: return o.at == q) else "?", q.x, q.z]
						hits[k] = hits.get(k, 0) + 1
					if rep == 0:
						print("   ", said[-1])
			print("   现在实际：", hits)

func _gate(p: Vector3, cl: Array) -> Vector3:
	var seg := NavigationServer3D.map_get_path(g.get_world_3d().navigation_map, p, g.point, true)
	var l := 0.0
	for i in range(seg.size() - 1, 0, -1):
		var d := seg[i].distance_to(seg[i - 1])
		if l + d > 15.0:
			var at := seg[i].lerp(seg[i - 1], (15.0 - l) / d)
			for q: Array in cl:
				if q[0].distance_to(at) < 6.0:
					q[1] += 1
					return q[0]
			cl.append([at, 1])
			return at
		l += d
	return Vector3.INF


## 敌人交火：找得到掩体、受压就躲、有人躲有人压、绕得到侧面、重伤后撤
func tactics() -> void:
	for k: String in Voice.LINES:
		ok(Voice.TEXT.get(k, []).size() == Voice.LINES[k][1], "字幕 " + k)
	ok(Voice.text("vo_2_flank1") == "我从侧面绕！" and Voice.text("vo_4_boss_tu2") == "就凭你们？" and Voice.text("vo_6_m_see1") == "", "录音对得上字幕")
	for id in ["town", "port", "frost"]:
		await load_map(id)
		var run := perks([], "raid")
		run.now.map = id
		await fresh(run, true)
		await still()
		g.hush = false
		var c: Character = g.team_chars(0).filter(func(o: Character) -> bool: return o != g.chief and o.special == "")[0]
		var found := 0
		var peeks := 0
		var n := 0
		var flank := 0
		for z in 3:
			for s: Dictionary in map.hold_spots(z):
				for p in g.dm_points:
					if n >= 40 or p.distance_to(s.pos) < 12.0 or p.distance_to(s.pos) > 40.0 or not g._clear(p + Vector3.UP * 1.6, s.pos + Vector3.UP * 1.5):
						continue
					n += 1
					c.global_position = s.pos
					var v := g.tact.find(c, p + Vector3.UP * 1.6, ExpTactics.REACH)
					found += int(not v.is_empty() and not g._clear(p + Vector3.UP * 1.6, v.pos + Vector3.UP * 0.75))
					peeks += int(not v.is_empty() and g._clear(p + Vector3.UP * 1.6, v.peek + Vector3.UP * 1.62))
					flank += int(not g.tact.route(c, p).is_empty())
					break
		ok(n >= 12 and found >= n * 0.85 and peeks >= n * 0.6 and flank >= n * 0.35, "%s %d 处：有掩体 %d，能探头 %d，有侧路 %d" % [id, n, found, peeks, flank])
	# 炸墙：去的地方隔着能炸的墙，近得多就炸开进去；喊一声、响之前有空当
	var blown := 0
	for i in 4:
		var id := Towns.make(Seeds.LIST[(i * 41 + 7) % Seeds.LIST.size()], "sand")
		await load_map(id)
		var run := perks([], "raid")
		run.now.map = id
		await fresh(run, true)
		await still()
		g.hush = false
		var c: Character = g.team_chars(0).filter(func(o: Character) -> bool: return o != g.chief and o.special == "")[0]
		var b := Bot.new()
		b.setup(c, g, 1)
		c.controller = b
		c.add_child(b)
		var w: Dictionary = map.breaches[0]
		c.global_position = w.pos + w.normal * 6.0 if g._way(w.pos + w.normal * 6.0, w.pos + w.normal * 1.8) < 9.0 else w.pos + w.normal * 2.5
		var goal: Vector3 = NavigationServer3D.map_get_closest_point(g.get_world_3d().navigation_map, w.pos - w.normal * 9.0)
		for o in g.team_chars(1):
			o.global_position = g.exit_pos + Vector3.UP * 0.1
		g.brain[0].seen_pos = goal
		g.brain[0].seen_t = g.clock
		g.brain[0].jobs[c] = {k = "hunt", at = goal, t = g.clock + 30.0}
		var said_t := -1.0
		for k in 64 * 14:
			g.brain[0].seen_t = g.clock
			g.brain[0].seen_pos = goal
			await get_tree().physics_frame
			if said_t < 0.0 and g.tact.of(c).get("fuse", -1.0) > 0.0:
				said_t = g.clock
			if w.open:
				break
		blown += int(w.open and g.clock - said_t > 1.5)
	ok(blown >= 3, "隔着能炸的墙，4 座镇子里有 %d 座会炸开，响之前至少留一秒半" % blown)
	# 真打一场：看他们是不是真的会这几样
	await load_map("town")
	for i in 3:
		var run := perks([], ["raid", "loot", "bomb"][i])
		await fresh(run)
		for j in 64 * 120:
			await get_tree().physics_frame
			if g.state == Game.State.OVER:
				break
		var t := g.tact.tally
		ok(t.cover >= 5, "打一场 %s：躲 %d、绕 %d、后撤 %d、没地方躲 %d" % [run.now.kind, t.cover, t.flank, t.fall, t.none])
		if i == 2:
			ok(g.tact.st.keys().all(func(c: Character) -> bool: return c.team == 0), "只管敌人")

## 一镇一夜：五处地方、警报消退、天色、意外、存档接着打。part=big
func big() -> void:
	var run := Expedition.night("town")
	await load_map(run.map_id())
	if map.places.is_empty():
		_fake_places()
	ok(map.places.map(func(p: Dictionary) -> String: return p.k).filter(func(k: String) -> bool: return k in ["radio", "armory", "jail", "power", "hq"]).size() == 5, "%s 五处地方都在" % run.map_id())
	await fresh(run)
	var nt := g.nt
	var hq: Vector3 = nt.sites.hq.at
	ok(g.team_chars(0).is_empty() and g.start.distance_to(hq) > 45.0 and g.chief == null, "开局附近没有敌人，离指挥部 %.0f 米" % g.start.distance_to(hq))
	ok(g.xs.sites.size() == 5 and g.xs.sites.all(func(s: Array) -> bool: return s[2] == 0) and g.xs.boss == run.boss, "界面知道五处地方")
	nt.twists = []
	nt.sites.nowhere = {k = "nowhere", i = 0, at = Vector3(999, 0, 999), left = 0, out = [], done = false, used = []}      # 先把指挥官支开
	nt.boss_at = "nowhere"
	for c in g.team_chars(1):
		if c.controller:
			c.controller.queue_free()
			c.controller = null
		c.cmd = Cmd.new()
	g.time_left = 0.0
	await until(func() -> bool: return g.state == Game.State.LIVE, 3)
	ok(g.time_left > ExpTown.NIGHT - 5.0, "离天亮还有 %.0f 秒" % g.time_left)
	# 走近了守军才上场，而且站在看不见的地方
	var go := func(k: String, near := 1.0) -> void:
		var p: Vector3 = NavigationServer3D.map_get_closest_point(g.get_world_3d().navigation_map, nt.sites[k].at)
		for c in g.team_chars(1):
			c.global_position = p + Vector3(randf_range(-near, near), 0.1, randf_range(-near, near))
			c.velocity = Vector3.ZERO
			c.reset_physics_interpolation()
	var calm := func() -> void:
		for c in g.team_chars(0):
			g._bench(c)
		for s: Dictionary in nt.sites.values():
			s.left = 0
			s.out = []
		g.alarm = -1.0
		g._queue = 0
		nt._roam = 999.0
		g.brain[0].alert.clear()
	var by := g.dm_points.filter(func(p: Vector3) -> bool: return p.distance_to(nt.sites.radio.at) > 24.0 and p.distance_to(nt.sites.radio.at) < 50.0)
	for c in g.team_chars(1):
		c.global_position = by[0] + Vector3(0.1 * c.cid, 0.1, 0)
	await ticks(40)
	var out: Array = nt.sites.radio.out
	ok(not out.is_empty() and out.size() + nt.sites.radio.left <= nt._force("radio"), "电台的守军上场 %d 人" % out.size())
	calm.call()
	# 走远了撤下去
	nt.sites.radio.left = 3
	nt.sites.radio.erase("special")
	await ticks(40)
	var there := nt.sites.radio.out.size() as int
	var spot := g.dm_points.duplicate()
	spot.sort_custom(func(x: Vector3, y: Vector3) -> bool: return x.distance_to(nt.sites.radio.at) > y.distance_to(nt.sites.radio.at))
	if spot[0].distance_to(nt.sites.radio.at) > ExpTown.FAR:
		var stop: Array = nt.sites.radio.out.duplicate()
		for c: Character in stop:
			c.controller.process_mode = Node.PROCESS_MODE_DISABLED
			c.cmd = Cmd.new()
		for c in g.team_chars(1):
			c.global_position = spot[0]
		g.alarm = -1.0
		await ticks(40)
		ok(there > 0 and nt.sites.radio.out.is_empty() and nt.sites.radio.left == 3, "走远了，没惊动的 %d 人撤下去" % there)
		for c: Character in stop:
			c.controller.process_mode = Node.PROCESS_MODE_INHERIT
	calm.call()
	# 电台：安炸药，到时候炸，治伤、补子弹、挑强化
	go.call("radio")
	var me := g.lead
	me.hp = 40
	me.weapons[0].reserve = 0
	me.nades.clear()
	me.global_position = g.floor_at(nt.sites.radio.at) + Vector3(0.7, 0.05, 0)
	me.cmd.use = true
	ok(await until(func() -> bool: return not nt._fuses.is_empty(), 5), "炸药装好了")
	ok(not nt.sites.radio.done and g.xs.sites[0][2] in [0, 2], "还没炸")
	me.cmd = Cmd.new()
	for c in g.team_chars(1):
		c.global_position = g.start
	calm.call()
	ok(await until(func() -> bool: return nt.sites.radio.done, 10), "炸了")
	await ticks(12)
	ok("chase" in run.cuts and g.alarm >= 0.0 and me.hp == g.max_hp(me) and me.weapons[0].reserve > 0 and not me.nades.is_empty(), "暴露，伤治好了，子弹补满")
	ok(run.captain.offer.size() == 3 and g.xs.offer.size() == 3 and g.xs.sites[0][2] == 1, "可以挑强化 %s" % str(run.captain.offer))
	ok(run.now.town.done == ["radio"] and run.now.town.secs > 0.0, "记下进度")
	var tool: String = Expedition.TOOLS[0]
	run.captain.offer[1] = tool
	g.order(me, ExpGame.PICK + 1)
	ok(tool in run.perks and g.gear.bags.get(me.cid, {}).get(tool, 0) > 0 and run.captain.offer.is_empty(), "挑到 %s，马上能用" % Expedition.PERKS[tool].name)
	g.order(me, ExpGame.PICK)
	ok(run.perks.size() == 1, "没有可挑的就不给")
	# 没人叫增援
	g._queue = 0
	for i in 64 * 50:
		if g._queue > 0:
			break
		await get_tree().physics_frame
		if i % 64 == 0:
			g.brain[0].seen_t = g.clock
	ok(g.alive_foes() == 0, "电台没了，暴露着也没人来增援")
	# 甩掉
	g.brain[0].seen_t = g.clock - ExpTown.LOSE - 1.0
	g.alarm = maxf(g.alarm, 20.0)
	await ticks(4)
	ok(g.alarm < 0.0, "没人看见小队一阵子，警报消了")
	# 俘虏营
	calm.call()
	var n := g.team_chars(1).size()
	go.call("jail")
	me.global_position = g.job.uses.filter(func(u: Dictionary) -> bool: return u.get("site", "") == "jail")[0].pos + Vector3(0.7, 0.05, 0)
	me.cmd.use = true
	ok(await until(func() -> bool: return nt.sites.jail.done, 5) and g.team_chars(1).size() == n + 1 and g.chief_known and g.phase == 0, "救出一个人，知道指挥官在哪，还得接着打")
	# 配电房
	calm.call()
	me.cmd = Cmd.new()
	me.cmd.lamp = false
	await ticks(3)
	var far := g.sight(me)
	var hq_n: int = nt._force("hq")
	nt.sites.hq.left = hq_n - nt.sites.hq.out.filter(func(c: Character) -> bool: return c != g.chief).size()
	go.call("power")
	me.cmd.lamp = false
	me.global_position = g.floor_at(nt.sites.power.at) + Vector3(0.7, 0.05, 0)
	me.cmd.use = true
	ok(await until(func() -> bool: return nt.sites.power.done, 5) and nt.black and g.sight(me) < far * 0.85 and nt.sites.hq.left + nt.sites.hq.out.filter(func(c: Character) -> bool: return c != g.chief).size() == hq_n - 3, "停电：敌人原来看 %.0f 米，现在 %.0f 米，指挥部 %d 人剩 %d + %d" % [far, g.sight(me), hq_n, nt.sites.hq.left, nt.sites.hq.out.size()])
	# 军火库
	calm.call()
	me.cmd = Cmd.new()
	var foe := g._foe(nt.sites.hq.at, {k = "guard", spot = map.place_holds(nt.sites.hq.i)[0], stay = true}, 2)
	foe.armor = 100
	foe.nades.append("he")
	g.gear.bags[me.cid][tool] = 0
	go.call("armory")
	me.global_position = g.floor_at(nt.sites.armory.at) + Vector3(0.7, 0.05, 0)
	me.cmd.use = true
	await until(func() -> bool: return not nt._fuses.is_empty(), 5)
	me.cmd = Cmd.new()
	for c in g.team_chars(1):
		c.global_position = g.start
	ok(await until(func() -> bool: return nt.sites.armory.done, 10) and foe.armor == 0 and foe.nades.is_empty() and g.gear.bags.get(me.cid, {}).get(tool, 0) > 0 and me.nades.count("he") >= 2, "军火库没了：敌人没护甲没手雷，道具补满，多两颗手雷")
	nt.sites.erase("nowhere")
	nt.boss_at = "hq"
	ok(run.captain.owed == 3 and run.captain.offer.size() == 3, "攒了 %d 样没挑" % run.captain.owed)
	ok(run.result().stages == 4, "做完的地方算进成绩")
	# 退出再来：做完的还是做完的，从最后做完的那处出发
	nt._base = 200.0
	nt.keep("armory")
	run.save(false)
	var again := Expedition.saved("solo")
	ok(again != null and again.mode == "town" and "做完 4 处" in again.progress(), "存档：%s" % (again.progress() if again else "没有"))
	Expedition.forget("solo")
	await fresh(again)
	nt = g.nt
	ok(nt.n_done() == 4 and nt.black and g.job.uses.is_empty() and g.start.distance_to(nt.sites.armory.at) < 12.0 and nt.secs() > 200.0 and g.xs.offer.size() == 3, "接着打：离军火库 %.0f 米，已经过了 %.0f 秒" % [g.start.distance_to(nt.sites.armory.at), nt.secs()])
	ok(g.xs.dark > 0.6, "天已经黑了 %.2f" % g.xs.dark)
	# 指挥官：打死之后撤离，路上被堵就换一处
	g.time_left = 0.0
	await until(func() -> bool: return g.state == Game.State.LIVE, 3)
	for c in g.team_chars(1):
		if c.controller:
			c.controller.queue_free()
			c.controller = null
		c.cmd = Cmd.new()
	nt.twists = ["exit"]
	go.call("hq", 2.0)
	for i in 200:
		await get_tree().physics_frame
		if g.chief:
			break
		for c in g.team_chars(1):
			c.global_position = g.dm_points.pick_random()
	ok(g.chief != null and g.foes.boss == again.boss, "指挥官在指挥部")
	if g.chief == null:
		return
	g._kill(g.chief, g.lead, "r4", false, false, Vector3.FORWARD)
	await ticks(4)
	ok(g.phase == 1 and g.exit_pos != Vector3.ZERO, "击毙之后去撤离")
	var ex := g.exit_pos
	for c in g.team_chars(1):                # 刚打完指挥官，人还在指挥部
		c.global_position = nt.sites.hq.at + Vector3(randf_range(-1, 1), 0.1, randf_range(-1, 1))
	for i in 64 * 24:
		await get_tree().physics_frame
		for c in g.team_chars(1):
			c.hp = 100
		if g.exit_pos != ex:
			break
	ok(g.exit_pos.distance_to(ex) > 25.0 and g.xs.rings.size() == 1 and g.xs.rings[0][0] == g.exit_pos, "撤离点被堵，换到 %.0f 米外" % g.exit_pos.distance_to(ex))
	for c in g.team_chars(1):
		c.global_position = g.exit_pos + Vector3(randf_range(-1, 1), 0.1, randf_range(-1, 1))
	ok(await until(func() -> bool:
		for c in g.team_chars(1):
			c.hp = 100
			c.global_position = g.exit_pos + Vector3(0.1 * c.cid, 0.1, 0)
		return g.state == Game.State.OVER, 25) and again.won and again.over and again.result().stages == 5, "撤离成功 %s" % str(again.log[-1] if not again.log.is_empty() else ""))
	# 意外：停电会来电；指挥官会挪窝；天亮就输
	run = Expedition.night(run.map_id())
	run.now.map = again.map_id()
	await fresh(run)
	nt = g.nt
	nt.twists = []
	g.time_left = 0.0
	await until(func() -> bool: return g.state == Game.State.LIVE, 3)
	for c in g.team_chars(1):
		if c.controller:
			c.controller.queue_free()
			c.controller = null
		c.cmd = Cmd.new()
	nt._base = 200.0
	nt.twists = ["dark"]
	nt._twist_t = 0.0
	await ticks(3)
	ok(nt.black and nt.twists.is_empty(), "意外停电")
	nt._blink = 0.05
	await ticks(8)
	ok(not nt.black, "过一阵来电")
	nt._base = ExpTown.NIGHT - nt.g.secs - 60.0
	await ticks(3)
	ok(nt.dark < 0.75 and nt.dark > 0.4, "天亮前泛白 %.2f" % nt.dark)
	nt._base += 61.0
	await until(func() -> bool: return g.state == Game.State.OVER, 6)
	ok(g.state == Game.State.OVER and not run.won and "天亮" in run.log[-1].why, "天亮了还没撤：%s" % (run.log[-1].why if not run.log.is_empty() else ""))

## 特殊敌人倒下以后，头盔、背包、重甲跟着身体，不留在半空。part=worn
func worn() -> void:
	for id: String in ["radio", "hunter", "shield", "tu", "ying"]:
		await fresh(perks([]), true)
		g.time_left = 0.0
		await ticks(3)
		for c in g.team_chars(1):
			if c.controller is Bot:
				c.controller.process_mode = Node.PROCESS_MODE_DISABLED
				c.cmd = Cmd.new()
		for c in g.team_chars(0):
			g._bench(c)
		var bad := ""
		for i in 5:
			var c := g._foe(g.floor_at(g.dm_points.pick_random()), {k = "guard", spot = map.hold_spots(0)[0]}, 1)
			c.controller.process_mode = Node.PROCESS_MODE_DISABLED
			c.controller.set_physics_process(false)
			c.cmd = Cmd.new()
			c.set_special(id)
			await ticks(20)
			g._kill(c, g.player, ["r4", "r4", "r4", "s12", "he"][i], i == 1, false, Vector3(randf() - 0.5, 0, randf() - 0.5).normalized())
			for t in 100:
				await get_tree().physics_frame
				var m := c.model
				for q: Array in [[m.kit.chest, "spine_03"], [m.kit.head, "head"]]:
					var d: float = q[0].position.distance_to(m.rig.pose[m.rig.ix[q[1]]].origin)
					if d > 0.12:
						bad = "%s 离 %s %.2f 米（倒下后 %d 帧）" % [id, q[1], d, t]
			if c.model.kit.hand.is_visible_in_tree() and id == "shield":
				bad = "盾还立着"
		ok(bad == "", "%s 倒下后身上的东西跟着人 %s" % [Expedition.FOES[id].name if Expedition.FOES.has(id) else Expedition.BOSSES[id].name, bad])

func _stuck(nt: ExpTown) -> void:
	print("  %s 警报 %.1f 阶段 %d 剩 %s 倒下 %d 清静 %.1f 手上 %s" % [run_id(), g.alarm, g.phase, str(g.job.uses.map(func(u: Dictionary) -> String: return "%s %s 按 %.1f" % [u.site, u.pos, u.k])), g.downed.size(), g.brain[1]._quiet_t, g.brain[1].defuser.display_name if g.brain[1].defuser else "无"])
	for c in g.team_chars(1):
		print("  %s 血%d 在 %s 任务 %s 目标 %s" % [c.display_name, c.hp, c.global_position, str(g.brain[1].task(c)).left(110), c.controller.target.display_name if c.controller is Bot and c.controller.target else "无"])

func run_id() -> String:
	return g.map_id

## 队长活着、叫了自由行动：任务也自己去做；叫“跟我来”就不擅自动手。part=free only=town
func on_own() -> void:
	for kind: String in ["loot", "rescue", "bomb"] if a.get("only", "") != "town" else []:
		var run := perks([], kind)
		await fresh(run, true)
		g.time_left = 0.0
		await ticks(3)
		for c in g.team_chars(0):
			g._bench(c)
		var n: int = g.job.uses.size()
		var at := g.player.global_position
		g.order(g.player, 0)
		await ticks(64 * 25)
		var kept: bool = g.job.uses.size() == n and g.bomb.get("state", "planted") == "planted"
		g.order(g.player, 4)
		for i in 64 * 100:
			await get_tree().physics_frame
			g.player.global_position = at
			for c in g.team_chars(0):
				if c.alive:
					g._bench(c)
			if (g.job.uses.size() <= n - (2 if kind == "loot" else 1)) if kind != "bomb" else g.bomb.get("state", "") != "planted":
				break
		ok(kept and g.player.alive and (g.job.uses.size() <= n - (2 if kind == "loot" else 1) if kind != "bomb" else g.bomb.get("state", "") != "planted"), "%s：跟着我时不动手 %s，自由行动后自己去做，剩 %d / %d，%.0f 秒" % [kind, kept, g.job.uses.size(), n, g.secs])
	if a.get("only", "town") != "town":
		return
	var run := Expedition.night("town")
	await load_map(run.map_id())
	await fresh(run, true)
	var nt := g.nt
	nt.twists = []
	nt.sites.nowhere = {k = "nowhere", i = 0, at = Vector3(999, 0, 999), left = 0, out = [], done = false, used = []}      # 先把指挥官支开
	nt.boss_at = "nowhere"
	g.time_left = 0.0
	await ticks(3)
	var home := g.player.global_position
	g.order(g.player, 4)
	var log := []
	var real := a.has("real")                 # real=1：敌人照常，看他们真打起来还做不做
	for i in 64 * 180:
		await get_tree().physics_frame
		g.player.global_position = home
		g.player.hp = 100
		if nt.n_done() > log.size():
			log.append("%s@%.0f" % [run.now.town.at, g.secs])
		if nt.n_done() == 4 or g.state == Game.State.OVER:
			break
		if real:
			continue
		nt._roam = 999.0
		g._queue = 0
		for s: Dictionary in nt.sites.values():
			s.left = 0
		for c in g.team_chars(0):
			if c.alive:
				g._bench(c)
	if real:
		if nt.n_done() < 4:
			_stuck(nt)
		print("REAL %s 做完 %d 处 %s 队员剩 %d，%.0f 秒 %s" % [run.map_id(), nt.n_done(), str(log), g.team_chars(1).size() - 1, g.secs, g.why])
		return
	if nt.n_done() < 4:
		_stuck(nt)
	ok(g.brain[1].order.kind == "free", "救出俘虏后，“自由行动”没有被悄悄改掉")
	ok(nt.n_done() == 4 and g.player.alive, "一镇一夜：队长站着不动，队员自己做完 %d 处 %s" % [nt.n_done(), str(log)])

## 开局：出发的地方不会被远处的守军看见，头目和伏击的藏身处也不总在一处。part=start map=frost
func start_ok() -> void:
	await load_map(a.get("map", "town"))
	var chief := {}
	var from := {}
	var bad := 0
	var n := 24
	for i in n:
		await fresh(perks([], "raid" if i % 3 else ["bomb", "loot", "rescue", "ambush"][i / 3 % 4]))
		from[g.start.round()] = 1
		if g.kind == "raid":
			var k := g.chief.global_position.round()
			chief[k] = chief.get(k, 0) + 1
		for c in g.team_chars(1):
			c.controller.queue_free()
			c.controller = null
			c.cmd = Cmd.new()
		g.time_left = 0.0
		await ticks(64 * 2)
		bad += int(g.alarm >= 0.0 or not g.brain[0].alert.is_empty())
		ok(g.hush, "没动过")
	ok(bad == 0, "站着不动被发现 %d / %d" % [bad, n])
	ok(from.size() >= 2, "出发点 %d 处" % from.size())
	ok(chief.values().max() <= 7 and chief.size() >= 5, "头目位置 %s" % str(chief.values()))
	var hid := {}
	for i in 12:
		hid[g.job._hideout().round()] = 1
	ok(hid.size() >= 2, "通讯员藏身处 %d 处" % hid.size())
	g.team_chars(1)[0].global_position += Vector3(8, 0, 0)
	g._hush_tick()
	ok(not g.hush and g.sight(g.team_chars(1)[0]) > 90.0, "走出去就照常了")

## 0.13.0：每个人自己的专长、枪、强化、套装，和存盘
## 夜间行动：看得多远、谁打手电、天亮之后恢复原样
func night() -> void:
	var run := perks([], "raid")
	run.now.intel = "night"
	await fresh(run, true)
	await still()
	var p := g.player
	ok(g.sight(p) == 18.0, "没走出出发的地方，走到跟前才会被看见")
	g.hush = false
	g._lamps()
	p.lamp = true
	ok(g.sight(p) == 45.0, "开着手电 45 米能看见")
	p.lamp = false
	p.crouch = 0.0
	ok(g.sight(p) == 24.0, "关了手电 24 米")
	p.crouch = 1.0
	ok(g.sight(p) == 17.0, "蹲着更近")
	p.flash_t = g.clock
	ok(g.sight(p) == 95.0, "开了枪老远就看得见")
	p.flash_t = -99.0
	run = perks([], "raid")
	await fresh(run, true)
	g.hush = false
	ok(g.sight(g.player) == 95.0, "白天照旧")
	run = perks([], "raid")
	run.now.intel = "night"
	await fresh(run, true)
	g.time_left = 0.0
	await ticks(20)
	var foes := g.team_chars(0)
	ok(foes.any(func(c: Character) -> bool: return c.lamp) and foes.all(func(c: Character) -> bool: return c.lamp == (c.special not in ["hunter", "ying"] and c.cur != "n96")) and not mate(0).lamp, "敌人打着手电，猎手和队员不打")
	var look := func() -> Array:
		var e := map.environment
		return [map.sun.light_energy, map.sun.light_color, e.tonemap_exposure, e.ambient_light_energy, e.sky.sky_material.get_shader_parameter("gain"), map._far_mat.get_shader_parameter("haze_col"), map._gi_mats[0].get_shader_parameter("gi_gain"), map._gi_mats[0].get_shader_parameter("gi_floor")]
	for id: String in ["town", "port", "frost", "g1-5305-sand", "g1-30253-snow"]:
		await load_map(id)
		var day: Array = look.call()
		Night.fall(map)
		Night.fall(map)
		var dark: Array = look.call()
		Night.rise(map)
		ok(str(look.call()) == str(day) and dark[0] < day[0] * 0.2, "%s 天黑再天亮，和原来一样" % id)
	await load_map("town")

## 每日远征、加码、成绩码
func daily() -> void:
	var one := func(day: String, picks: Array) -> Array:       # 一路打赢，把看到的都记下来
		var r := Expedition.new("", day)
		var out := [r.boss, r.members.map(func(m: Dictionary) -> String: return m.name)]
		for i in Expedition.LENGTH:
			out.append(r.cards.map(func(c: Dictionary) -> Array: return [c.kind, c.map, c.intel, c.foes, c.cut, c.gifts]) if i > 0 else [r.now.kind, r.now.map, r.now.foes])
			if i > 0:
				r.choose(mini(picks[i], r.cards.size() - 1))
			r.finish(true, "", 60.0, 5, [])
			if r.captain.due:
				out.append(r.captain.offer.duplicate())
				r.take(r.captain.offer[0])
		out.append(r.won)
		return out
	var x: Array = one.call("2026-12-26", [0, 0, 0, 0, 0])
	ok(str(x) == str(one.call("2026-12-26", [0, 0, 0, 0, 0])), "同一天两个人看到的一样")
	ok(x[-1] == true and str(x) != str(one.call("2026-12-27", [0, 0, 0, 0, 0])), "打得完，换一天就不一样")
	var roads := func(l: Array) -> Array: return l.filter(func(q: Variant) -> bool: return q is Array and q[0] is Array).map(func(q: Array) -> Array: return q.map(func(c: Array) -> Array: return c.slice(0, 4)))
	ok(str(roads.call(x)) == str(roads.call(one.call("2026-12-26", [1, 1, 1, 1, 1]))), "前面选了不同的路，后面的任务和敌情也一样")
	var bad := 0
	for i in 60:                                               # 两个月里每天都有两条不同的路
		var r := Expedition.new("", Time.get_date_string_from_unix_time(Expedition.EPOCH + i * 86400))
		for k in 4:
			r.stage = k
			r.deal()
			bad += int(r.cards.size() != 2 or r.cards[0].kind == r.cards[1].kind or r.cards[0].foes.is_empty())
	ok(bad == 0, "每天每关都有两条不同的路 %d" % bad)
	var run := Expedition.new("", "2026-12-26")
	var at := []
	for i in 2:
		await load_map(run.map_id())
		await fresh(run, true)
		at.append([g.player.global_position.snappedf(0.01), g.point.snappedf(0.01)])
	ok(at[0] == at[1], "出发点和目标也一样 %s" % str(at))
	# --- 成绩码 ---
	var r1 := {day = "2026-12-26", score = 5873, stages = 5, left = 3, kills = 47, secs = 512}
	var c := Expedition.code(r1)
	ok(c.length() == 19 and Expedition.read_code("朋友发来的：" + c.to_lower() + "（快来）") == r1, "成绩码能写能读 " + c)
	ok(Expedition.read_code(Expedition.code({day = "2060-01-01", score = 16383, stages = 5, left = 4, kills = 255, secs = 8191})).score == 16383, "最大的数也不出错")
	var wrong := 0
	for i in range(4, c.length()):
		if c[i] != "-":
			wrong += int(not Expedition.read_code(c.substr(0, i) + ("A" if c[i] != "A" else "B") + c.substr(i + 1)).is_empty())
	ok(wrong == 0 and Expedition.read_code("RSD-") == {} and Expedition.read_code("") == {}, "抄错一位认得出来 %d" % wrong)
	# --- 加码 ---
	run = perks([], "raid")
	run.ladder = 5
	await load_map(run.map_id())
	await fresh(run, true)
	ok(g.team_chars(0).all(func(q: Character) -> bool: return q.armor > 0 and q.helmet or q.special != ""), "加码一：都有护甲和头盔")
	ok(run.down_time() == 15.0 and g.xs != null, "加码三：只等 15 秒")
	await still()
	g.damage(mate(0), g.chief, 999, "k47", 1, Vector3.FORWARD)
	ok(g.downed.size() == 1 and g.downed[0].t <= 15.0, "倒下的人 %.0f 秒" % g.downed[0].t if g.downed.size() else "没倒下")
	run.stage = 2
	run.deal()
	ok(run.cards.all(func(q: Dictionary) -> bool: return q.foes.size() == (2 if q.kind == "hold" else 3)), "加码二：多一名特殊敌人")
	# --- 生涯 ---
	Career.data = Career.blank()
	Career.locked = false
	run = Expedition.new("town")
	run.over = true
	run.won = true
	run.log.append({win = true, kills = 9, secs = 60.0})
	var news := Career.record_exp(run, 5)
	ok(Career.data.best.exp_ladder == 1 and Career.data.total.exp_wins == 1 and Career.data.total.exp_kills == 5 and str(news).contains("解锁加码第 1 级"), "打赢普通解锁加码 %s" % str(news))
	Career.record_exp(run, 0)
	ok(Career.data.best.exp_ladder == 1, "不加码再赢不会再解锁")
	run.ladder = 1
	Career.record_exp(run, 0)
	run.diff = 0
	Career.record_exp(run, 0)
	ok(Career.data.best.exp_ladder == 2, "逐级解锁，简单不算")
	for i in 3:
		Career.data.daily["2026-12-%d" % (23 + i)] = r1.merged({day = "2026-12-%d" % (23 + i)}, true)
	ok(Career.daily_streak("2026-12-26") == 3, "昨天为止连着三天")
	run = Expedition.new("", "2026-12-26")
	Career.daily_begun(run.daily)
	ok(Career.daily(run.daily).score == -1 and Career.clean(JSON.parse_string(JSON.stringify(Career.data))).daily["2026-12-26"].score == -1, "开打就记下，存取后还在")
	run.over = true
	run.log.append({win = true, kills = 4, secs = 100.0})
	Career.record_exp(run, 1)
	ok(Career.daily(run.daily).score == 1000 + 140 + 40 + 450 and Career.daily_streak(run.daily) == 4, "成绩 %d 分，连着四天" % Career.daily(run.daily).score)
	run.retries = 1
	ok(run.score() == 1430 and Expedition.from(run.dump()).retries == 1, "重打一关扣 200 分")
	run.practice = true
	run.log[-1].kills = 50
	Career.record_exp(run, 1)
	ok(Career.daily(run.daily).kills == 4 and Career.data.total.exp_days == 1, "练习不改成绩")
	ok(Career.clean({v = 1, total = {}}).daily == {}, "旧存档照样能读")

func own() -> void:
	# --- 专长 ---
	var run := perks(["rush", "armor"], "raid")
	run.gun = "c9"
	run.captain.spec = "assault"
	await fresh(run, true)
	await still()
	var p := g.player
	var c9: float = Weapons.d("c9").reload
	ok(p.weapons[0].id == "c9" and p.nades.size() == 3 and not p.kit and g.spec_of(p) == "assault", "突击手拿自己挑的枪")
	p.select("c9", true)
	p.draw_t = 0.0
	p.inst().ammo = 1
	p.start_reload()
	ok(absf(p.reload_t - c9 * 0.75 * 0.8) < 0.01, "突击手加强攻两样，换弹 %.2f 秒，原来 %.2f 秒" % [p.reload_t, c9])
	ok(is_equal_approx(g.reload_k(mate(0)), 0.8) and g.reload_k(g.chief) == 1.0, "机器人队员只跟着强化快，敌人不变")
	run = perks([], "raid")
	run.captain.spec = "engineer"
	await fresh(run, true)
	ok(g.player.kit and g.player.nades.size() == 5, "爆破手有拆弹器，多两颗投掷物")
	run = perks([], "raid")
	run.captain.spec = "medic"
	await fresh(run, true)
	await still()
	var m0 := mate(0)
	m0.hp = 80
	m0.global_position = g.player.global_position + Vector3(2, 0, 0)
	await ticks(64)
	ok(m0.hp >= 86, "医护兵身边的人回血 %d" % m0.hp)
	g._kill(m0, g.chief, "k47", false, false, Vector3.FORWARD)
	g.player.global_position = g.downed[0].pos + Vector3(0.8, 0, 0)
	g.player.cmd.use = true
	await ticks(roundi(64 * ExpGame.SAVE_TIME * 0.5) + 6)
	ok(m0.alive, "医护兵救人快一倍")
	g.player.cmd.use = false
	# --- 神枪手标人，陷阱三样打标出来的更疼 ---
	run = perks(["mortar", "charge", "drone"], "raid")
	run.captain.spec = "sniper"
	await fresh(run, true)
	await still()
	ok(g.gear.left == {mortar = 3, charge = 4, drone = 3}, "陷阱两样：道具多用一次 %s" % str(g.gear.left))
	p = g.player
	var ln := lane()
	var foe: Character = g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief and c.special == "")[0]
	put(p, ln[0], ln[1])
	put(foe, ln[0] + ln[1] * 10.0, -ln[1])
	foe.armor = 0
	foe.helmet = false
	foe.hp = 400
	g.damage(foe, p, 40, "r4", 1, ln[1])
	var plain := 400 - foe.hp
	ok(g.xs.scanned(foe) <= 0.0, "还没标出来")
	await ticks(48)
	ok(g.xs.scanned(foe) > 5.0, "准星压住半秒就标出来")
	foe.hp = 400
	g.damage(foe, p, 40, "r4", 1, ln[1])
	ok(400 - foe.hp == roundi(plain * 1.3), "陷阱三样：标出来的人多受三成 %d 对 %d" % [400 - foe.hp, plain])
	# --- 潜入三样、强攻三样 ---
	run = perks(["quiet", "sync", "decoy"], "raid")
	await fresh(run, true)
	ok(g.shy(g.player) > 1.5 and g.shy(g.chief) == 1.0, "潜入两样：敌人认得慢")
	foe = g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief and c.special == "")[0]
	foe.armor = 0
	foe.hp = 400
	foe.controller.target = null
	g.time_left = 0.0
	g.state = Game.State.LIVE
	g.damage(foe, g.player, 40, "r4", 1, Vector3.FORWARD)
	ok(400 - foe.hp == plain * 2, "潜入三样：没发现你们的人挨双倍 %d" % (400 - foe.hp))
	run = perks(["rush", "armor", "fire"], "raid")
	await fresh(run, true)
	await still()
	p = g.player
	p.spawn_protect = 0.0
	g.damage(p, g.chief, 900, "k47", 1, Vector3.FORWARD)
	ok(p.alive and p.hp == 30, "强攻三样：撑住一次")
	p.spawn_protect = 0.0
	g.damage(p, g.chief, 900, "k47", 1, Vector3.FORWARD)
	ok(not p.alive, "第二次就倒下了")
	# --- 三名真人各有各的 ---
	run = perks(["drone"], "raid")
	run.members[0].perks = ["armor"]
	run.members[1].perks = ["quiet", "charge"]
	var h: Array[Character] = await crew(run, 3)
	ok(g.owns(h[0], "drone") and not g.owns(h[1], "drone") and g.owns(h[1], "armor") and g.hushed(h[2]) and not g.hushed(h[0]) and g.owns(g.roster[3][0], "drone"), "强化各算各的，机器人跟队长")
	ok(g.gear.bags[h[0].cid] == {drone = 2} and g.gear.bags[h[1].cid].is_empty() and g.gear.bags[h[2].cid] == {charge = 3}, "道具各用各的")
	var bot: Character = g.roster[3][0]
	run.members[0].saved = true
	g._kill(h[1], g.chief, "k47", false, false, Vector3.FORWARD)
	h[1].death_t = 1.0
	ok(not run.members[0].alive and g.take_over(h[1], bot) and g.owns(h[1], "armor") and not g.owns(h[1], "drone"), "接管机器人，本事还是自己的")
	run.finish(true, "", 1.0, 1, [], 1)
	ok([run.captain, run.members[0], run.members[1]].all(func(m: Dictionary) -> bool: return m.due and m.offer.size() == 3 and not m.offer.any(func(q: String) -> bool: return q in m.perks)) and not run.members[2].due, "每名真人三选一，倒下的也有")
	run.take(run.members[0].offer[0], run.members[0])
	var r := run.seat(Net.token(2), "小明", [Net.token(1), Net.token(2), Net.token(3)])
	ok(r.role == "recruit" and r.perks.size() == 2 and "armor" in r.perks, "成了补充兵，强化还在")
	# --- 长相跟着名字 ---
	ok(g.roster.all(func(q: Array) -> bool: return q[1].role in ["lead", "recruit"] or q[0].bot_index % 3 == Expedition.look(q[1].name)), "同一个名字总是同一副长相")
	var looks := {}
	for m: Dictionary in run.members:
		looks[Expedition.look(m.name)] = true
	ok(looks.size() == 3, "三名队员三副长相")
	# --- 存盘 ---
	run.save(true)
	var back := Expedition.saved("room")
	ok(back != null and var_to_str(back.captain) == var_to_str(run.captain) and var_to_str(back.members) == var_to_str(run.members) and back.stage == run.stage and var_to_str(back.cards) == var_to_str(run.cards) and back.boss == run.boss, "存下来再读出来一样")
	run.over = true
	run.save(true)
	ok(Expedition.saved("room") == null, "打完了就不再接着")
	var f := FileAccess.open(Expedition._file("solo"), FileAccess.WRITE)
	f.store_string("{坏掉的")
	f.close()
	ok(Expedition.saved("solo") == null, "坏掉的存档当没有")
	Expedition.forget("solo")
