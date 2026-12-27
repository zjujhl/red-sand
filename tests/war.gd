extends Node
## 大战役的规则检查。part=rules 阵地、占领、援兵、接管、命令、胜负；part=play 真界面里打一小段；part=long 两边机器人打一阵，看推不推得动；part=lead 班长下命令
var fails := 0
var args := {}

func ok(b: bool, what: String) -> void:
	if not b:
		fails += 1
		print("FAIL ", what)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	Sfx.enabled = false
	seed(int(args.get("seed", "3")))
	await call("_" + args.get("part", "rules"))
	print("war ", args.get("part", "rules"), ": ", "OK" if fails == 0 else "%d 处不对" % fails)
	get_tree().quit(1 if fails else 0)

func _steps(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _make(n: int, player := true) -> WarGame:
	var m := GameMap.create(args.get("map", Towns.wars()[0]))
	add_child(m)
	m.build(0)
	await _steps(2)
	var g := WarGame.new()
	add_child(g)
	g.setup(m)
	g.start_war(1, n, player)
	return g

func _rules() -> void:
	ok(Towns.is_war(Towns.war()) and not Towns.is_big(Towns.war()) and Towns.known(Towns.war()), "编号")
	var g := await _make(24)
	ok(g.chars.size() == 48 and g.player != null and g.player.squad == 0, "人数、玩家")
	for t in 2:
		var n := 0
		for q: WarBrain.Squad in g.brain[t].squads:
			n += q.men.size()
			ok(q.men.size() >= 2, "%s只有 %d 人" % [q.name, q.men.size()])
		ok(n == 24, "编制 %d" % n)
	ok(g.brain[1].squads[0].men.size() == 8, "一班八个人")
	ok(g.sectors.size() == 11, "阵地数")
	for s in g.sectors:
		ok(s.name != "" and not s.adj.is_empty() and s.open.size() >= 8 and s.yard.has_point(Vector2(s.pos.x, s.pos.z)), "阵地 %d" % s.id)
		for a: int in s.adj:
			ok(s.id in g.sectors[a].adj, "相邻要对称 %d %d" % [s.id, a])
	# 出生点都站得住：不在墙里、不掉下去
	await _steps(40)
	for c in g.chars:
		ok(c.alive and absf(c.global_position.y - g.map.floor_height(c.global_position)) < 0.6, "%s 站在 %s，地面 %.1f" % [c.display_name, c.global_position, g.map.floor_height(c.global_position)])
	# 能走到指挥部
	var way := g.way(g.sectors[WarGame.CAMP].pos, g.sectors[WarGame.HQ].pos)
	ok(way.size() > 1 and way[-1].distance_to(g.sectors[WarGame.HQ].pos) < 1.0, "营地走不到指挥部")
	# 每块阵地、每个守位都走得到，站得下人
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.1
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1 | 16
	for s in g.sectors:
		var l := g.way(g.sectors[WarGame.CAMP].pos, s.pos)
		ok(s.id == WarGame.CAMP or l.size() > 1 and l[-1].distance_to(s.pos) < 1.0, "走不到" + s.name)
		var spots: Array = s.posts[0] + s.posts[1] + s.open + s.fore
		ok(spots.size() >= 12, "%s守位只有 %d" % [s.name, spots.size()])
		var bad := []
		for i in range(0, spots.size(), 2):
			var p: Vector3 = spots[i].pos
			l = g.way(s.pos, p)
			q.transform.origin = p + Vector3.UP * 0.75
			if (l.is_empty() or l[-1].distance_to(p) > 1.0) and s.pos.distance_to(p) > 1.0 or g.get_world_3d().direct_space_state.intersect_shape(q, 1):
				bad.append(p)
		ok(bad.is_empty(), "%s有守位走不到或站不下 %s" % [s.name, bad])
	# 战线
	ok(g.can_take(g.sectors[8], 1) and not g.can_take(g.sectors[5], 1) and not g.can_take(g.sectors[0], 1), "一开始只能打战壕")
	ok(not g.can_take(g.sectors[10], 0), "营地打不下来")
	ok(g.front.size() >= 2, "战线画得出来")
	# 占领：把别人都挪开，只留几个蓝方在场子里
	g.set_physics_process(false)
	ok(g.player.spawn_protect > 0.0, "刚上来有保护")
	for c in g.chars:
		c.spawn_protect = 0.0
	var put := func(c: Character, p: Vector3) -> void:
		c.global_position = p
		g._pos[c.cid] = p
	for c in g.chars:
		put.call(c, g.sectors[0 if c.team == 0 else 10].pos)
	var s8: WarGame.Sector = g.sectors[8]
	var blue := g.team_chars(1)
	for i in 3:
		put.call(blue[i], s8.pos)
	g._capture(1.0)
	ok(s8.cap > 0.0 and s8.n == [0, 3], "三个人站进去要开始占 %s %s" % [s8.cap, s8.n])
	var k := s8.cap
	for i in 3:
		put.call(g.team_chars(0)[i], s8.pos)
	g._capture(1.0)
	ok(s8.cap == k, "人数一样多时不涨")
	for i in 3:
		put.call(g.team_chars(0)[i], g.sectors[0].pos)
	for i in 30:
		g._capture(1.0)
	ok(s8.own == 1 and g.taken[1] == 1, "占下来了")
	ok(not g.can_take(g.sectors[5], 1), "只有一块战壕还不能往街里打")
	g._flip(g.sectors[7], 1)
	ok(g.can_take(g.sectors[5], 1) and g.can_take(g.sectors[4], 1) and not g.can_take(g.sectors[6], 1) and not g.can_take(g.sectors[2], 1), "两块战壕后能打街口，没挨着的不行")
	ok(g.can_take(s8, 0), "红方能反扑")
	# 够不着的阵地站再多人也占不了
	for i in 6:
		put.call(blue[i], g.sectors[2].pos)
	g._capture(20.0)
	ok(g.sectors[2].own == 0 and g.sectors[2].cap == 0.0, "隔着一排占不了")
	# 援兵：在战线后面、没有敌人的地方上来
	var at := g.entry(1, 5, 6)
	ok(at.size() >= 6, "援兵有地方上来")
	for p: Vector3 in at.slice(0, 6):
		ok(g._calm(p, 1, 20.0) and g.area_at(p) < 255 and g.sectors[g.area_at(p)].own == 1, "援兵落点 %s" % p)
	var before: int = g.men[1]
	var v: Character = g.brain[1].squads[2].men[0]
	g.damage(v, g.team_chars(0)[0], 5000, "k47", 1, Vector3.FORWARD)
	ok(not v.alive and g.men[1] == before - 1, "阵亡一个兵力少一个")
	v.death_t = 4.0
	g._send(1)
	ok(v.alive and v.weapons[0] != null, "援兵补上")
	v.spawn_protect = 0.0
	# 兵力只够场上的人时不再补
	g.damage(v, g.team_chars(0)[0], 5000, "k47", 1, Vector3.FORWARD)
	v.death_t = 4.0
	g.men[1] = g.alive_count(1)
	g._send(1)
	ok(not v.alive, "没有兵力就没有援兵")
	g.men[1] = 200
	# 压制
	var r0 := g.team_chars(0)[0]
	for i in 6:
		g._near_miss(r0, "m80")
	ok(r0.supp > 0.6 and r0.spread() > 0.4, "子弹擦过要被压制 %.2f" % r0.supp)
	# 命令
	var b: WarBrain = g.brain[1]
	var mate: Character = b.squads[0].men[1]
	ok(b.task(mate).k == "follow", "一开始跟着班长")
	for i in 5:
		g.clock += 1.0
		g.order(g.player, i)
		ok(b.order.kind == WarGame.RADIO[i][0], "命令 %s" % WarGame.RADIO[i][0])
		ok(b.task(mate).k in ["follow", "hold", "fire", "go"], "命令的去向")
	ok(not b._led(b.squads[0]), "自由行动后归指挥官")
	# 接管：只能接管自己班的
	g.damage(g.player, r0, 5000, "k47", 1, Vector3.FORWARD)
	ok(not g.player.alive and not g.can_take_over(g.player, b.squads[1].men[0]) and g.can_take_over(g.player, mate), "只能接管一班的")
	before = g.men[1]
	ok(g.take_over(g.player, mate) and g.player.alive and not mate.alive and g.men[1] == before, "接管不另扣兵力")
	# 四个兵种都拿得到枪
	for id: String in WarGame.CLASSES:
		g.role = id
		g.enlist(g.player, g.sectors[10].pos, g.sectors[8].pos)
		ok(g.player.weapons[0].id == WarGame.CLASSES[id].guns[1] and g.player.nades.size() == WarGame.CLASSES[id].nades.size(), "兵种 " + id)
	# 旗帜旁边补给
	g.player.hp = 50
	g.player.weapons[0].reserve = 0
	g.clock += 10.0
	put.call(g.player, g.sectors[10].pos)
	for i in 20:
		g._supply(0.5)
	ok(g.player.hp > 90 and g.player.weapons[0].reserve > 0, "旗帜旁边包扎、补弹药")
	# 胜负
	var over := [-1]
	g.match_over.connect(func(t: int) -> void: over[0] = t)
	g._flip(g.sectors[0], 1)
	ok(over[0] == 1 and g.why == "hq" and g.state == Game.State.OVER, "拿下指挥部就赢")
	g.state = Game.State.LIVE
	g.men[1] = 0
	g.set_physics_process(true)
	await _steps(2)
	ok(over[0] == 0 and g.why == "men", "兵力打光就输")

## 真界面：开一局，玩家走动、开枪、阵亡、随援兵上来、换兵种、看地图、结算
func _play() -> void:
	Settings.war_size = 20
	Settings.difficulty = 0
	Settings.war_role = "mg"
	Settings.replay = true
	PlayerControl.force_captured = true
	var main: Node = load("res://scenes/main.tscn").instantiate() if ResourceLoader.exists("res://scenes/main.tscn") else load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	add_child(main)
	await _steps(5)
	main.menu._show_war()
	await _steps(2)
	await main.start_war()
	var g: WarGame = main.game
	ok(g != null and g.war and g.chars.size() == 40 and Net.host == null, "开局")
	ok(main.exp_hud is WarHud and main.pc.c == g.player and g.player.cur == "m80", "界面和枪 " + g.player.cur)
	var from := g.player.global_position
	Input.action_press("fwd")
	Input.action_press("fire")
	await _steps(100)
	ok(g.player.global_position.distance_to(from) > 2.0, "走得动")
	ok(g.player.weapons[0].ammo < 100, "打得响")
	Input.action_release("fire")
	Input.action_release("fwd")
	Input.action_press("score")
	await _steps(20)
	Input.action_release("score")
	g.damage(g.player, g.team_chars(0)[0], 999, "k47", 1, Vector3.FORWARD)
	await _steps(200)
	ok(not g.player.alive, "倒下")
	var ev := InputEventAction.new()
	ev.action = "slot3"
	ev.pressed = true
	main.pc._unhandled_input(ev)
	ok(g.role == "scout", "换兵种")
	for i in 1400:
		await _steps(1)
		if g.player.alive:
			break
	ok(g.player.alive and g.player.weapons[0].id == "n96" and main.pc.vm_id == "n96", "随援兵上来")
	# 暂停、说明页
	main._pause()
	main.menu._show_help()
	await get_tree().process_frame
	main._resume()
	g.men[0] = 0
	await _steps(260)
	ok(main.menu.visible and main.menu.mode == "over" and g.win == 1, "结算页")
	main.to_menu()
	await _steps(5)
	ok(main.game == null and main.exp_hud == null, "回到主菜单")

## 两边都是机器人：推得动、不卡住、没有人掉出地图
func _long() -> void:
	var h := 0                               # 四张战场的布局；全部名单由导出版自检的 --towns 核对
	for id: String in Towns.wars():
		h = (h * 31 + Towns.plan(id).stamp()) & 0x7fffffff
	ok(h == Seeds.WAR_STAMP, "布局指纹 %d，应为 %d" % [h, Seeds.WAR_STAMP])
	var g := await _make(int(args.get("n", "50")), false)
	g.probe = g.sectors[8].pos
	var secs := float(args.get("secs", "200"))
	var t0 := Time.get_ticks_usec()
	var n := 0
	while g.clock < secs and g.state == Game.State.LIVE:
		await get_tree().physics_frame
		n += 1
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
	print("  %.0f 秒 兵力 %d:%d 占 %s 每拍 %.2f 毫秒" % [g.clock, g.men[0], g.men[1], g.sectors.map(func(s: WarGame.Sector) -> int: return s.own), ms])
	ok(g.taken[1] > 0, "蓝方一块都没拿下")
	ok(g.men[0] < g.full[0] - 20 and g.men[1] < g.full[1] - 20, "双方都有伤亡")
	var up := 0
	for c in g.chars:
		if c.alive:
			up += 1
			ok(c.global_position.y > -1.0 and c.global_position.y < 6.0, "%s 在 %s" % [c.display_name, c.global_position])
	ok(up > g.chars.size() / 3, "场上只剩 %d 人" % up)

## 代替玩家走路
class Driver extends WarBot:
	var to := Vector3.INF

	func think(dt: float) -> void:
		_cmd = c.cmd
		for k: String in ["jump", "crouch", "walk", "fire", "fire2", "reload", "use"]:
			_cmd.set(k, false)
		_cmd.move = Vector2.ZERO
		if to != Vector3.INF:
			_go(to, dt, 1.0)
			_look_ahead(dt)


## 班长走到哪、下什么命令，一班的人跟不跟、听不听
func _lead() -> void:
	var g := await _make(24)
	var b: WarBrain = g.brain[1]
	var d := Driver.new()
	d.setup(g.player, g, 1)
	d.war = g
	g.player.controller = d
	g.player.add_child(d)
	for c in b.squads[0].men:                # 只看听不听话，先不让他们倒下
		c.spawn_protect = 9999.0
	for c in g.team_chars(0):                # 一班面前清出一条路
		if c.squad < 4:
			c.controller.process_mode = Node.PROCESS_MODE_DISABLED
			c.global_position = g.sectors[0].pos + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))
	var mates: Array = b.squads[0].men.filter(func(c: Character) -> bool: return c != g.player)
	var p := g.player
	var far := func(at: Vector3) -> Array: return mates.map(func(c: Character) -> int: return roundi(c.global_position.distance_to(at)))
	var from := p.global_position
	g.order(p, 0)
	d.to = g.sectors[8].pos
	await _steps(64 * 22)
	ok(p.global_position.distance_to(from) > 25.0, "班长走出去了 %.0f 米" % p.global_position.distance_to(from))
	var l: Array = far.call(p.global_position)
	print("  跟我来：各离 ", l)
	ok(l.filter(func(x: int) -> bool: return x <= 16).size() >= 5, "跟得上")
	d.to = Vector3.INF
	var at := g.map.get_world_3d().navigation_map
	var spot := NavigationServer3D.map_get_closest_point(at, p.global_position + Vector3(16, 0, 0))
	g.clock += 2.0
	b.lead(p, "go", spot)
	await _steps(64 * 12)
	l = far.call(spot)
	print("  去那边：各离 ", l)
	ok(l.filter(func(x: int) -> bool: return x <= 11).size() >= 5, "去那边")
	b.lead(p, "hold", p.global_position)
	var was := mates.map(func(c: Character) -> Vector3: return c.global_position)
	d.to = g.sectors[10].pos
	await _steps(64 * 8)
	d.to = Vector3.INF
	l = range(7).map(func(i: int) -> int: return roundi(mates[i].global_position.distance_to(was[i])))
	print("  原地守住：各挪了 ", l)
	ok(l.filter(func(x: int) -> bool: return x <= 5).size() >= 5, "原地守住")
	var shots := [0]
	for c: Character in mates:
		c.fired.connect(func(_i: String) -> void: shots[0] += 1)
	var aim: Vector3 = spot + Vector3(0, 0, -22)
	b.lead(p, "fire", NavigationServer3D.map_get_closest_point(at, aim))
	await _steps(64 * 9)
	print("  压制那里：打了 ", shots[0], " 发")
	ok(shots[0] > 60, "压制那里")
	b.lead(p, "free", p.global_position)
	await _steps(64 * 5)
	ok(b.squads[0].men.all(func(c: Character) -> bool: return c.global_position.y > -1.0), "自由行动")
