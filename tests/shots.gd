extends Node
## 截图测试：在指定场景摆拍。 -- out=目录 set=hold|hud|fight|menu
## 用少量帧，软件渲染也能在一分钟内完成。
var main: Node
var out := ""
var which := "hold"
var cams := OS.get_environment("CAMS")
var only: PackedStringArray = []
var aa := -1
var hold := 4
var qual := int(OS.get_environment("QUAL")) if OS.has_environment("QUAL") else 1

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "out": out = kv[1]
		if kv[0] == "set": which = kv[1]
		if kv[0] == "map": Settings.map_id = kv[1]
		if kv[0] == "cams": cams = kv[1]
		if kv[0] == "only": only = kv[1].split(",")
		if kv[0] == "flat": get_viewport().disable_3d = true         # 只看界面，快很多
		if kv[0] == "qual": qual = int(kv[1])
		if kv[0] == "aa": aa = int(kv[1])
		if kv[0] == "wait": hold = int(kv[1])
		if kv[0] == "dbg": get_tree().root.debug_draw = int(kv[1]) as Viewport.DebugDraw       # 12 只看环境光遮蔽
	seed(5)
	Settings.team = 0
	Settings.quality = 1
	Settings.show_fps = false
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await frames(3)
	await call("set_" + which)
	get_tree().quit()

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func snap(n: String) -> void:
	if DisplayServer.get_name() == "headless":      # 没有画面时只走一遍流程
		print("skip ", n)
		return
	await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	if OS.has_feature("web"):           # 浏览器里没有磁盘：交给网页，由测试脚本取走
		JavaScriptBridge.eval("(window.SHOTS=window.SHOTS||{})['%s']='%s'" % [n, Marshalls.raw_to_base64(im.save_png_to_buffer())])
	else:
		im.save_png("%s/%s.png" % [out, n])
	print("shot ", n)

func begin(team := 0) -> Game:
	Settings.team = team
	main.start_match()
	var g: Game = main.game
	await frames(2)
	return g

func place(g: Game, p: Vector3, look: Vector3) -> void:
	g.player.global_position = p
	g.player.reset_physics_interpolation()
	var to := look - (p + Vector3.UP * 1.63)
	main.pc.look = Vector2(atan2(-to.x, -to.z), atan2(to.y, Vector2(to.x, to.z).length()))

func set_menu() -> void:
	await snap("menu")
	main.menu._show_setup()
	await frames(2)
	await snap("menu_setup")
	main.menu._show_settings()
	await frames(2)
	await snap("menu_settings")
	main.menu._show_help()
	await frames(2)
	await snap("menu_help")
	main.menu._help_tab = 1
	main.menu._show_help()
	await frames(2)
	await snap("menu_help_exp")
	main.menu._help_tab = 0
	main.menu._show_keys()
	await frames(2)
	await snap("menu_keys")
	main.menu._show_practice()
	await frames(2)
	await snap("menu_practice")
	main.menu._show_credits()
	await frames(2)
	await snap("menu_credits")

func set_hold() -> void:
	var g := await begin()
	for id in ["k47", "r4", "n96", "v10", "g9", "u45", "hawk", "knife", "he", "bomb"]:
		g.player.has_bomb = true
		if id in Weapons.NADES:
			g.player.nades.append(id)
			g.player.select(id)
		elif id in ["knife", "bomb"]:
			g.player.select(id)
		else:
			g.player.give(id)
		main.pc.vm._t_draw = 1.0
		g.player.draw_t = 0.0
		await frames(3)
		await snap("hold_" + id)

func set_hud() -> void:
	var g := await begin()
	await frames(2)
	await snap("freeze")
	g.player.money = 4200
	main.buy.open()
	await frames(2)
	await snap("buy")
	main.buy.close()
	g.killed.emit({victim = g.chars[7], attacker = g.player, weapon = "k47", head = true, wall = true, assist = g.chars[2]})
	g.killed.emit({victim = g.chars[1], attacker = g.chars[8], weapon = "n96", head = false, wall = false, assist = null})
	g.banner.emit("赤砂武装 获胜", "炸药包已引爆   MVP  你 · 击杀 3 人", 0)
	Input.action_press("score")
	await frames(3)
	await snap("score")
	Input.action_release("score")
	main.hud.show_score = false
	await frames(10)
	await snap("banner")

func set_fight() -> void:
	var g := await begin()
	g.player.give("k47")
	g.player.draw_t = 0.0
	main.pc.vm._t_draw = 1.0
	g.time_left = 0.0
	var sp := g.map.site_center(0)
	place(g, g.map.floor_height(sp + Vector3(6, 0, 6)) * Vector3.UP + (sp + Vector3(6, 0, 6)) * Vector3(1, 0, 1), sp + Vector3.UP)
	var i := 0
	for c in g.chars:
		if c == g.player:
			continue
		if c.controller:
			c.controller.set_script(null)
			c.controller = null
		var a := TAU * i / 9.0
		var p := sp + Vector3(cos(a) * 2.6, 0, sin(a) * 2.6)
		p.y = g.map.floor_height(p)
		c.global_position = p
		c.cmd.yaw = a
		c.give(["k47", "r4", "n96", "v10"][i % 4])
		i += 1
	await frames(6)
	await snap("chars")
	g.throw_nade(g.player, "smoke", sp + Vector3(-4, 1, 0), Vector3.ZERO)
	g.fx.explosion(sp + Vector3(3, 0.5, -3), false)
	main.pc._on_fired("k47")
	g.fire_bullet(g.player, g.player.eye(), g.player.aim_dir(), "k47")
	await frames(2)
	await snap("boom")
	g.fx.smoke_cloud(sp + Vector3(-3, 0, -3), 18.0)
	for c in g.chars:
		if c.team == 1:
			g.damage(c, g.player, 500, "k47", 0, Vector3(1, 0, 0.3))
	for k in 12:
		await get_tree().process_frame
	await snap("smoke_dead")

## 燃烧瓶落地后的火
func set_fire() -> void:
	var g := await begin()
	g.state = Game.State.LIVE
	for c in g.chars:
		if c != g.player:
			c.controller = null
			c.cmd = Cmd.new()
	var sp: Vector3 = g.map.spawns(1)[0]
	place(g, g.map.floor_height(sp + Vector3(5.5, 0, 5.5)) * Vector3.UP + (sp + Vector3(5.5, 0, 5.5)) * Vector3(1, 0, 1), sp + Vector3.UP * 0.4)
	main.pc.vm.visible = false
	g.throw_nade(g.player, "molly", sp + Vector3(0, 1, 0), Vector3.ZERO)
	for i in 300:
		await get_tree().process_frame
		if not g.fires.is_empty():
			break
	print("fires ", g.fires.size(), " pts ", g.fires[0].pts.size() if g.fires.size() else 0)
	await frames(8)
	await snap("fire_a")
	await frames(16)
	await snap("fire_b")
	place(g, g.map.floor_height(sp + Vector3(-3.5, 0, 3)) * Vector3.UP + (sp + Vector3(-3.5, 0, 3)) * Vector3(1, 0, 1), sp + Vector3.UP * 0.7)
	await frames(6)
	await snap("fire_far")
	g.put_out(g.fires[0])
	await frames(12)
	await snap("fire_out")

func set_views() -> void:
	var g := await begin(1)
	for c in g.chars:
		if c != g.player:
			c.controller = null
			c.cmd = Cmd.new()
	g.state = Game.State.LIVE
	g.time_left = 95.0
	var m := g.map
	# 狙击开镜看长道
	g.player.give("n96")
	g.player.draw_t = 0.0
	var e := g.team_chars(0)[1]
	var s: Dictionary = m.hold_spots(0)[0]
	place(g, s.pos, s.look + Vector3.UP * 1.3)
	e.global_position = m.floor_at_dbg(s.look) if m.has_method("floor_at_dbg") else Vector3(s.look.x, m.floor_height(s.look), s.look.z)
	g.player.zoom = 1
	await frames(12)
	await snap("scope")
	# 隧道内面对敌人
	g.player.zoom = 0
	g.player.give("r4")
	g.player.draw_t = 0.0
	main.pc.vm._t_draw = 1.0
	var a := Vector3(9.0, 0, 50.0)
	place(g, a, a + Vector3(0, 1.4, 12))
	e.global_position = a + Vector3(0.6, 0, 9)
	e.cmd.yaw = 0.0
	e.give("k47")
	await frames(8)
	await snap("tunnel")
	# 换弹中段
	g.player.inst().ammo = 3
	g.player.start_reload()
	for i in 22:
		await get_tree().process_frame
	await snap("reload")
	# 连发 + 受伤 + 闪光尾段
	g.player.reload_t = 0.0
	g.player.inst().ammo = 30
	main.pc._on_fired("r4")
	g.fire_bullet(g.player, g.player.eye(), g.player.aim_dir(), "r4")
	g.damage(g.player, e, 60, "k47", 1, Vector3(0, 0, -1))
	await frames(1)
	await snap("hurt")
	# 观战
	g.damage(g.player, e, 500, "k47", 0, Vector3(0, 0, -1))
	main.pc._dead_t = 3.0
	await frames(14)
	await snap("spectate")

## 实战视角：沿两条路线各看一眼，前方摆三个敌人
## 任意机位看地图：环境变量 CAMS="名称:x,y,z,看向x,y,z[,视角];…"，QUAL=画质
func set_cams() -> void:
	Settings.quality = qual
	main.menu.visible = false
	var map: GameMap = main.find_children("*", "GameMap", true, false)[0] if main.find_children("*", "GameMap", true, false) else null
	if map:
		map.apply_quality(Settings.quality)
	var cam := Camera3D.new()
	add_child(cam)
	cam.far = 900.0
	for t: String in cams.split(";", false):
		var v := t.get_slice(":", 1).split_floats(",")
		cam.position = Vector3(v[0], v[1], v[2])
		cam.look_at(Vector3(v[3], v[4], v[5]))
		cam.fov = v[6] if v.size() > 6 else 74.0
		cam.make_current()
		await frames(4)
		await snap(t.get_slice(":", 0))

## 每张地图固定的一组机位，用来比较两种渲染方式。 only=0,3 只拍其中几个
func set_spots() -> void:
	Settings.quality = qual
	main.menu.visible = false
	var map: GameMap = main.map
	map.apply_quality(qual)
	if aa >= 0:
		get_tree().root.msaa_3d = aa as Viewport.MSAA
	var up := Vector3.UP * 1.63
	var l: Array = []
	for t in 2:
		var p: Vector3 = map.spawns(t)[0] + up
		l.append([p, p + Vector3(-sin(map.spawn_yaw(t)), -0.05, -cos(map.spawn_yaw(t)))])
	for i in 2:
		for k in 2:
			var h: Dictionary = map.hold_spots(i)[k]
			l.append([h.pos + up, h.look + Vector3.UP * 1.2])
	for i in 2:
		var c := map.site_center(i)
		l.append([c + Vector3(7, 4.5, 6), c + Vector3(0, 0.6, 0)])
	var cam := Camera3D.new()
	add_child(cam)
	cam.far = 900.0
	cam.fov = 74.0
	for i in l.size():
		if not only.is_empty() and str(i) not in only:
			continue
		cam.position = l[i][0]
		cam.look_at(l[i][1])
		cam.make_current()
		await frames(hold)              # 体积雾要累积几十帧才稳定
		await snap("%s%d" % [Settings.map_id, i])

## C9 的光学瞄具与购买菜单
func set_optic() -> void:
	var g := await begin(1)
	for c in g.chars:
		if c != g.player:
			c.controller = null
			c.cmd = Cmd.new()
	g.player.money = 16000
	main.buy.open()
	await frames(3)
	await snap("buy6")
	main.buy.close()
	g.state = Game.State.LIVE
	g.time_left = 95.0
	g.player.give("c9")
	g.player.draw_t = 0.0
	main.pc.vm._t_draw = 1.0
	var s: Dictionary = g.map.hold_spots(0)[0]
	place(g, s.pos, s.look)
	var e := g.team_chars(0)[1]
	var d: Vector3 = (s.look - s.pos) * Vector3(1, 0, 1)
	e.global_position = s.pos + d.normalized() * 14.0
	e.global_position.y = g.map.floor_height(e.global_position)
	g.player.zoom = 1
	await frames(12)
	await snap("optic")

func set_tour() -> void:
	var g := await begin(0)
	g.state = Game.State.LIVE
	g.time_left = 78.0
	for c in g.chars:
		c.controller = null
		c.cmd = Cmd.new()
	var n := 0
	for site in 2:
		var r: Array = g.map.routes(site)[0]
		var i := maxi(0, r.size() - 2)
		var a: Vector3 = r[i]
		var b: Vector3 = g.map.site_center(site)
		a.y = g.map.floor_height(a)
		var f := (b - a) * Vector3(1, 0, 1)
		f = f.normalized()
		var foes := g.team_chars(1)
		var ends := [b, a + f * 9.0 + f.cross(Vector3.UP) * 1.6, a + f * 13.0 - f.cross(Vector3.UP) * 1.2]
		for k in 5:
			var e: Character = foes[k]
			var q: Vector3 = ends[k] if k < 3 else Vector3(0, -30, 0)
			if k < 3:
				q.y = g.map.floor_height(q)
			else:
				e.set_physics_process(false)
			e.global_position = q
			e.give("r4")
			e.cmd.yaw = atan2(f.x, f.z)
			e.cmd.crouch = k == 1
		g.player.give("k47" if site == 0 else "n96")
		place(g, a, a + f * 12.0 + Vector3.UP * 1.45)
		await frames(26)
		await snap("tour_%s_%d" % [Settings.map_id, n])
		n += 1

## 按键设置、死亡竞赛、赛后两页
func set_new() -> void:
	main.menu._show_keys()
	await frames(2)
	await snap("keys")
	main.menu._show_dm()
	await frames(2)
	await snap("menu_dm")
	main.menu._show_help()
	await frames(2)
	await snap("help")
	main.start_dm()
	var g: Game = main.game
	await frames(8)
	_fake(g)
	await snap("dm")
	main.buy.open()
	await frames(3)
	await snap("dm_buy")
	main.buy.close()
	g.time_left = 0.01
	await frames(4)
	await snap("dm_over")
	main.menu._view.visible = true
	main.hud.board = false
	await frames(3)
	await snap("dm_stats")

## 霰弹枪拉护木、步枪换弹
func set_pump() -> void:
	var g := await begin(1)
	g.state = Game.State.LIVE
	g.time_left = 90.0
	for c in g.chars:
		c.controller = main.pc if c == g.player else null
		c.cmd = Cmd.new()
	var r: Array = g.map.routes(0)[0]
	place(g, r[0], r[1] + Vector3.UP * 1.4)
	for id: String in ["s12", "k47"]:
		g.player.give(id)
		g.player.draw_t = 0.0
		main.pc.vm._t_draw = 1.0
		await frames(10)
		if id == "s12":
			main.pc.vm._pump = 0.44
		else:
			g.player.inst().ammo = 4
			g.player.start_reload()
			main.pc.vm._reload = 0.50
		await frames(2)
		await snap("act_" + id)

func set_over() -> void:
	var g := await begin(0)
	_fake(g)
	for i in 21:
		var w := int(i % 5 in [1, 4])
		g.history.append({team = w, group = w, reason = "elim", round = i + 1, kills = [0, 2, 1, 0, 3, 1][i % 6], died = false})
	g.player.rec.multi = [6, 8, 4, 3, 0, 0]
	g.player.mvps = 5
	g.score = [13, 8]
	g.state = Game.State.OVER
	g.match_over.emit(0)
	await frames(4)
	await snap("over")
	main.menu._view.visible = true
	main.hud.board = false
	await frames(3)
	await snap("over_stats")

func _fake(g: Game) -> void:
	for c in g.chars:
		c.kills = randi_range(6, 24)
		c.deaths = randi_range(5, 18)
		c.assists = randi_range(0, 7)
		for id in ["k47", "r4", "n96", "g9", "knife", "he"]:
			var d := c.rec.gun(id)
			d.kills = randi_range(0, 8)
			d.dmg = d.kills * 96 + 40
			c.rec.dmg += d.dmg
			if id not in ["knife", "he"]:
				d.shots = 60 + d.kills * 11
				d.hits = d.shots / 4
				d.heads = d.hits / 5
				c.rec.shots += d.shots
				c.rec.hits += d.hits
		c.rec.head_kills = c.kills / 3
		c.rec.best_streak = 5
		c.rec.longest = 47.3

## 训练场：伤害数字与靶子
func set_range() -> void:
	Settings.team = 0
	Settings.practice_count = 6
	main.start_practice()
	var g: Game = main.game
	await frames(6)
	var p := g.player
	p.give("s12")
	var best: Character = null
	for c in g.team_chars(1):
		if g._clear(p.eye(), c.chest_pos()) and (best == null or c.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position)):
			best = c
	if best:
		var to := best.chest_pos() - p.eye()
		main.pc.look = Vector2(atan2(-to.x, -to.z), atan2(to.y, Vector2(to.x, to.z).length()))
		await frames(18)
		g.damage(best, p, 37, "s12", 1, to.normalized())
	await frames(3)
	await snap("range")
	p.inst().ammo = 3
	p.next_fire = 0.0
	p.draw_t = 0.0
	p.start_reload()
	await frames(6)
	await snap("range_reload")

## 人物近景：双方小队在包点摆拍
func set_cine0() -> void:
	await _cine(0)

func set_cine1() -> void:
	await _cine(1)

func _cine(t: int) -> void:
	var g := await begin(1)
	main.hud.visible = false
	main.pc.vm.visible = false
	g.state = Game.State.LIVE
	g.time_left = 95.0
	for c in g.chars:
		c.controller = null
		c.cmd = Cmd.new()
	var sp := g.map.site_center(0)
	var sun: Vector3 = g.map.sun.global_basis.z
	var face := Vector3(sun.x, 0, sun.z).normalized().rotated(Vector3.UP, 0.7)      # 侧光
	var side := face.cross(Vector3.UP)
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 38
	cam.cull_mask = 0xFFFFF & ~WeaponModel.FP_LAYER
	var team := g.team_chars(t)
	for i in team.size():
		var c: Character = team[i]
		var on := i < 3
		var p := sp + (side * (i - 1) * 1.05 + face * (0.0 if i != 1 else 0.55) if on else Vector3(0, 0, 60 + i)) + face * 1.5
		p.y = g.map.floor_height(p) if on else -20.0
		c.global_position = p
		c.cmd.yaw = atan2(-face.x, -face.z) + [0.35, 0.0, -0.35, 0, 0][i]
		c.cmd.pitch = 0.0
		c.cmd.crouch = i == 2 and t == 1
		c.give([["k47", "k47", "v10"], ["r4", "r4", "n96"]][t][i % 3])
		c.set_physics_process(on)
		c.model.visible = on
	for o in g.team_chars(1 - t):
		o.global_position = Vector3(0, -30, 0)
		o.set_physics_process(false)
	await frames(8)
	for n in g.team_chars(t):
		n.model.visible = true
		for q in n.model.find_children("*", "GeometryInstance3D", true, false):
			q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var o := sp + face * 1.5
	o.y = g.map.floor_height(o)
	cam.global_position = o + face * 4.3 + Vector3.UP * 1.45 + side * 0.4
	cam.look_at(o + Vector3.UP * 1.08)
	cam.make_current()
	await frames(5)
	await snap("cine_%d" % t)
	cam.global_position = o + face * 2.1 + Vector3.UP * 1.62 + side * 0.35
	cam.look_at(o + Vector3.UP * 1.42 + face * 0.55)
	await frames(3)
	await snap("cine_%d_close" % t)

## 0.8.0：新手试玩、生涯、报点
func set_career() -> void:
	Settings.quality = 0                # 这里只看界面
	Settings.render_scale = 50
	Settings.apply()
	Settings.intro_done = false
	main.menu.show_main()
	await frames(2)
	await snap("c_main")
	Career.load_file()
	var d := Career.blank()
	d.merge({streak = 2}, true)
	d.total.merge({matches = 23, wins = 14, rounds = 260, kills = 311, deaths = 214, assists = 40, heads = 96, shots = 5200, hits = 1290, plants = 27, defuses = 9, mvps = 41, multi3 = 12, multi5 = 1, secs = 31000, hard_wins = 2, dm_matches = 5, dm_first = 1}, true)
	d.best = {kills = 27, rating = 1.62, longest = 47.2, multi = 5, streak = 5, dm_kills = 41}
	d.guns = {"k47": {k = 122, s = 2100, h = 560}, "r4": {k = 88, s = 1700, h = 430}, "n96": {k = 31, s = 90, h = 41}, "knife": {k = 2, s = 0, h = 2}, "he": {k = 4, s = 0, h = 0}}
	d.maps = {"town": {n = 12, w = 8}, "port": {n = 8, w = 5}, "frost": {n = 3, w = 1}}
	for i in 23:
		d.last.append({map = "town", dm = false, win = i % 5 < 3, k = 12 + i % 7, d = 9, r = 0.7 + fmod(i * 0.37, 1.0)})
	Career.data = d
	for i in 3:
		main.menu._show_career(i)
		await frames(2)
		await snap("c_career%d" % i)
	main.start_intro()
	await frames(12)
	await snap("c_intro")
	main.buy.open()
	await frames(8)
	await snap("c_buy")
	main.buy.rebuy()
	await frames(3)
	await snap("c_buy2")
	main.buy.close()
	var g: Game = main.game
	g.time_left = 0.0
	await frames(40)
	for x: Array in [[1, "慢慢来，这把打 A 点"], [2, "A大道，两个"], [3, "包掉在A小道，我去捡"]]:
		g.radio.emit(g.chars[x[0]], x[1])
	await frames(8)
	await snap("c_live")
	Settings.first_to = 5
	main.start_match()
	g = main.game
	await frames(3)
	g.player.kills = 21
	g.player.deaths = 6
	g.player.rec.dmg = 2100
	g.player.rec.multi = [2, 3, 2, 1, 0, 1]
	for r in 8:
		g.history.append({team = 0, group = 0, reason = "elim", round = r + 1, kills = 2, died = false, by = []})
	g.score = [5, 3]
	g.state = Game.State.OVER
	main._on_over(g.group(g.player))
	await frames(3)
	await snap("c_over")

## 小队远征：出发页、每种任务的简报与局内、救人、撤离、挑强化和路线、总结
func _freeze(g: ExpGame) -> void:         # 只看画面，别真打起来
	for c in g.chars:
		if c.controller is Bot:
			c.set_process_mode(Node.PROCESS_MODE_DISABLED)

func _face(c: Character, p: Vector3) -> void:
	c.yaw = atan2(c.global_position.x - p.x, c.global_position.z - p.z)
	c.cmd.yaw = c.yaw
	main.pc.look = Vector2(c.yaw, -0.25)

func set_exp() -> void:
	if not only.is_empty():               # only=ambush,loot 只拍这几种任务
		main.menu.exp.show_start()
		await _exp_kinds(main.menu.exp.run, only)
		return
	main.menu.exp.show_start()
	await frames(2)
	await snap("exp_start")
	var pg: ExpPage = main.menu.exp
	var day := Expedition.today()
	Career.data = Career.blank()
	Career.data.best.exp_ladder = 5
	pg.run.diff = 1
	pg.run.ladder = 5
	pg.show_start(true)
	await frames(2)
	await snap("exp_ladder")
	pg.show_daily()
	await frames(2)
	await snap("exp_daily")
	Career.data.daily[day] = {day = day, score = 5210, stages = 5, left = 2, kills = 40, secs = 700}
	pg.show_daily("朋友的成绩 " + Expedition.code({day = day, score = 5873, stages = 5, left = 3, kills = 47, secs = 512}))
	await frames(2)
	await snap("exp_daily_done")
	Career.data.total.exp_runs = 12
	Career.data.total.exp_wins = 5
	Career.data.total.exp_days = 3
	main.menu._show_career(1)
	await frames(2)
	await snap("career_marks")
	main.menu._show_career(0)
	await frames(2)
	await snap("career_all")
	Career.data = Career.blank()
	pg.show_start()
	var run: Expedition = main.menu.exp.run
	run.perks = ["drone", "mortar", "charge"]
	run.captain.hurt = true
	run.members[1].hurt = true
	run.now = {kind = "raid", map = main.map_id, intel = "snipe", gifts = ["perk"]}
	run.ladder = 5                         # 简报里字最多的情况
	await main.start_exp(run)
	var g: ExpGame = main.game
	await frames(3)
	await snap("exp_brief")
	g.time_left = 0.0
	await frames(12)
	_freeze(g)
	g.gear.use(g.player, Expedition.TOOLS.find("drone"))
	g.gear.use(g.player, Expedition.TOOLS.find("charge"))
	await frames(6)
	await snap("exp_raid")
	var c: Character = g.roster[2][0]
	c.global_position = g.player.global_position + g.player.aim_dir() * Vector3(1, 0, 1) * 1.6
	g._kill(c, g.chief, "k47", true, false, Vector3.FORWARD)
	Input.action_press("use")
	await frames(10)
	await snap("exp_save")
	Input.action_release("use")
	g._gone(run.members[2], {by = "刀疤", w = "n96", head = true, dist = 31.0, place = "中路"})
	g.roster[3][0].alive = false
	await frames(6)
	await snap("exp_lost")
	Input.action_press("score")
	await frames(4)
	await snap("exp_board")
	Input.action_release("score")
	g._finish(true, "头目已击毙")
	g.time_left = 0.0
	await frames(6)
	await snap("exp_pick")

func _exp_kinds(run: Expedition, kinds: Array) -> void:
	run.perks = ["sync", "decoy", "armor"]
	var g: ExpGame
	for k: String in kinds:
		if k == "hq":
			await _exp_hq(run)
			continue
		if k == "foes":
			await _exp_foes(run)
			continue
		run.due = false
		run.stage = 2
		run.now = {kind = k, map = main.map_id, intel = "" if k != "loot" else "nades", gifts = ["perk"]}
		run.members[0].died = {left = true, map = main.map_id, stage = 0}
		await main.start_exp(run)
		g = main.game
		await frames(3)
		await snap("exp_%s_brief" % k)
		g.time_left = 0.0
		await frames(12)
		_freeze(g)
		if k == "rescue":
			g.job.captive.yaw = atan2(-1.0, -0.6)
			g.job.captive.cmd.yaw = g.job.captive.yaw
		if not g.job.uses.is_empty():
			var p: Vector3 = g.job.uses[0].pos
			for d: Vector3 in [Vector3(1.9, 0, 0), Vector3(-1.9, 0, 0), Vector3(0, 0, 1.9), Vector3(0, 0, -1.9)]:
				if g._clear(p + Vector3.UP, p + d + Vector3.UP):
					g.player.global_position = p + d + Vector3.UP * 0.05
					break
			g.player.reset_physics_interpolation()
			_face(g.player, p)
			for f in g.team_chars(0):             # 别让守军挡住镜头
				if f.global_position.distance_to(p) < 6.0:
					f.global_position.y -= 30.0
			Input.action_press("use")
		elif k == "hold":
			g.wave = g.waves.size() - 1
			g.next_wave = 11.9
		elif k == "ambush":
			g.job.gone = true
			g.chief.global_position = g.player.global_position + g.player.aim_dir() * Vector3(1, 0, 1) * 7.0
		await frames(10)
		await snap("exp_%s" % k)
		Input.action_release("use")

## 特殊敌人站成一排：近、中、远各一张，看剪影认不认得出
func _exp_foes(run: Expedition) -> void:
	run.stage = 4
	run.boss = "tu"
	run.cuts = ["guards", "where"]
	run.now = {kind = "hq", map = main.map_id, intel = "", gifts = [], foes = ["shield", "radio"], cut = ""}
	run.cards = []
	await main.start_exp(run)
	var g: ExpGame = main.game
	await frames(3)
	await snap("exp_foes_brief")
	g.time_left = 0.0
	await frames(6)
	_freeze(g)
	var l := g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief)
	g.foes.make(l[0], "radio")
	g.foes.make(l[1], "hunter")
	g.foes.make(l[2], "shield")
	g.foes.make(l[3], "ying")
	g.foes.boss = "tu"
	var row: Array = [l[0], l[1], l[2], g.chief, l[3], l[4]]
	var way := g.player.aim_dir() * Vector3(1, 0, 1)
	var far := 8.0
	for d: float in [18.0, 14.0]:                 # 找一个前面开阔的方向
		for i in 24:
			var w := Vector3(sin(i * TAU / 24), 0, cos(i * TAU / 24))
			if g._clear(g.player.eye(), g.player.eye() + w * d):
				way = w
				far = d
				break
	_face(g.player, g.player.global_position + way * 10.0)
	main.pc.look.y = -0.03
	for m in g.team_chars(1):
		if m != g.player:
			m.global_position.y -= 40.0
	for d: float in [3.4, minf(far - 2.0, 13.0)]:
		for i in row.size():
			var c: Character = row[i]
			c.global_position = g.floor_at(g.player.global_position + way * d + way.cross(Vector3.UP) * (i - 2.5) * 1.05 + Vector3.UP)
			c.yaw = atan2(way.x, way.z) + (0.5 if i % 2 else -0.35)
			c.cmd.yaw = c.yaw
			c.reset_physics_interpolation()
			for t in 12:                      # 人是冻住的，手动让动作跟上
				c.model.animate(c, 0.05)
		g.foes.calling = 3.0
		g.foes.st[l[1]].aim = 1.0
		l[1].yaw = atan2(way.x, way.z)
		l[1].cmd.yaw = l[1].yaw
		l[1].controller.target = g.player
		g.chief.hp = 170
		g.spotted[g.chief] = g.clock + 9.0
		await frames(8)
		await snap("exp_foes_%d" % int(d))

func _exp_hq(run: Expedition) -> void:
	run.stage = 4
	run.now = {kind = "hq", map = main.map_id, intel = "", gifts = []}
	run.cards = []
	await main.start_exp(run)
	var g: ExpGame = main.game
	await frames(3)
	await snap("exp_hq_brief")
	g.time_left = 0.0
	await frames(4)
	_freeze(g)
	g._kill(g.chief, g.player, "r4", false, false, Vector3.FORWARD)
	g.player.global_position = g.exit_pos
	await frames(12)
	await snap("exp_leave")
	g._go_home()
	g.time_left = 0.0
	await frames(6)
	await snap("exp_end")

## 联机远征：房间、投票、局内、总结（其他玩家是假的）
func set_party() -> void:
	Settings.net_exp = true
	Settings.map_id = main.map_id
	Settings.player_name = "赤砂队长"
	Net.open_room()
	Net.lobby.players.append({peer = 2, name = "小明同学", team = 1, ready = true, ping = 31, slot = 3})
	Net.lobby.players.append({peer = 3, name = "一二三四五六七八九十甲乙", team = 1, ready = false, ping = 48, slot = 1})
	main.menu.show_room()
	Net.push_lobby()
	await frames(4)
	await snap("party_room")
	Net.set_exped(false)
	await frames(4)
	await snap("party_room_off")
	Net.set_exped(true)
	main.menu.hide_menu()
	var run := Net.run
	var party: Array = Net.lobby.players.map(func(p: Dictionary) -> Dictionary: return {peer = p.peer, name = p.name, token = Net.token(p.peer), slot = p.slot})
	var g := ExpGame.new()
	main.game = g
	main.add_child(g)
	g.setup(main.map)
	g.map_id = main.map_id
	g.start_party(run, party)
	main._enter()
	await frames(4)
	g.time_left = 0.0
	await frames(6)
	for c in g.chars:
		if c != g.player:
			c.set_process_mode(Node.PROCESS_MODE_DISABLED)
	var a := g.by_peer(3)
	a.global_position = g.player.global_position + g.player.aim_dir() * Vector3(1, 0, 1) * 3.0
	g._kill(a, g.chief, "k47", true, false, Vector3.FORWARD)
	g._kill(g.player, g.chief, "k47", true, false, Vector3.FORWARD)
	await frames(8)
	await snap("party_down")
	g._gone(run.members[0], {by = "刀疤", w = "n96", head = true, dist = 31.0, place = "中路"})
	g.downed.clear()
	run.captain.alive = false
	g._finish(true, "头目已击毙")
	Net.lobby.started = true
	g.time_left = 0.0
	await frames(6)
	Net._vote(2, Net.lobby.exp.offers[1])
	Net._vote(2, "road1")
	await frames(3)
	await snap("party_vote")
	Net._vote(1, Net.lobby.exp.offers[1])
	Net._vote(3, Net.lobby.exp.offers[0])
	Net._vote(1, "road1")
	Net._vote(3, "road0")
	await frames(3)
	await snap("party_vote2")
	run.over = true
	run.won = true
	Net.share_run()
	main.menu.exp.show_result(run, true)
	await frames(3)
	await snap("party_end")
	Net.close()

## 夜间行动：同一处地方，开手电和关手电；前面 7、17 米各站一个敌人，都打着手电
func set_town() -> void:
	Settings.exp_mode = "town"
	main.menu.exp.show_start()
	await frames(2)
	await snap("town_start")
	await main.start_exp(main.menu.exp.run)
	var g: ExpGame = main.game
	await frames(4)
	await snap("town_brief")
	g.time_left = 0.0
	await frames(10)
	_freeze(g)
	await snap("town_live")
	var nt := g.nt
	nt.twists = []
	for q: Array in [["radio", 0.0, "arr"], ["armory", 120.0, "dusk"], ["power", 200.0, "late"]]:
		var s: Dictionary = nt.sites[q[0]]
		var from := g.dm_points.filter(func(p: Vector3) -> bool: return p.distance_to(s.at) > 9.0 and p.distance_to(s.at) < 17.0 and g._clear(p + Vector3.UP * 1.6, s.at + Vector3.UP * 1.6))
		if not from.is_empty():
			g.player.global_position = from[0]
		nt._base = q[1]
		_face(g.player, s.at)
		main.pc.look.y = -0.05
		await frames(30)
		_freeze(g)
		await snap("town_%s_%s" % [q[0], q[2]])

## 同上的后半段，分开好同时跑
func set_town2() -> void:
	Settings.exp_mode = "town"
	main.menu.exp.show_start()
	await main.start_exp(main.menu.exp.run)
	var g: ExpGame = main.game
	g.time_left = 0.0
	await frames(6)
	_freeze(g)
	var nt := g.nt
	nt.twists = []
	nt._base = 200.0
	nt._done("radio", g.player)
	await frames(8)
	main.buy.open()
	await frames(2)
	await snap("town_pick")
	main.buy.close()
	nt._done("power", g.player)
	await frames(30)
	_freeze(g)
	await snap("town_black")
	main._pause()
	await frames(3)
	await snap("town_pause")
	main._resume()
	nt._done("jail", g.player)
	await frames(4)
	g._finish(true, "撤离成功")
	g.time_left = 0.0
	await frames(6)
	await snap("town_over")

func set_night() -> void:
	main.menu.exp.show_start()
	var run: Expedition = main.menu.exp.run
	run.now = {kind = "raid", map = main.map_id, intel = "night", gifts = ["perk"]}
	main.start_exp(run)
	await frames(3)
	var g: ExpGame = main.game
	g.time_left = 0.0
	_freeze(g)
	var foes := g.team_chars(0)
	for c: Character in g.chars:
		if c != g.player and c not in foes.slice(0, 2):
			c.global_position = Vector3(0, -60, 0)
	for i in 3:
		if not only.is_empty() and str(i) not in only:
			continue
		var h: Dictionary = main.map.hold_spots(i % 2)[i / 2]
		place(g, h.pos, h.look + Vector3.UP * 1.3)
		var d: Vector3 = (h.look - h.pos) * Vector3(1, 0, 1)
		d = d.normalized()
		for k in 2:
			var p: Vector3 = h.pos + d * [7.0, 17.0][k] + d.cross(Vector3.UP) * [1.0, -1.2][k]
			foes[k].global_position = Vector3(p.x, main.map.floor_height(p), p.z)
			foes[k].reset_physics_interpolation()
			foes[k].yaw = atan2(d.x, d.z) + [0.9, 0.12][k]
			foes[k].cmd.yaw = foes[k].yaw
			foes[k].lamp = true
		for on in [true, false]:
			main.pc.lamp = on
			g.player.lamp = on
			await frames(6)
			await snap("%s%d%s" % [main.map_id, i, "a" if on else "b"])

## 精彩回放：先用 replay.gd 的 save= 存几段，再在这里放：clips=路径,路径
func set_replay() -> void:
	main.menu.hide_menu()
	var n := 0
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("clips="):
			continue
		for f in a.trim_prefix("clips=").split(","):
			var c := Recorder.unpack(FileAccess.get_file_as_bytes(f))
			await main._load_map(c.map)
			var v := ReplayView.new()
			v.theme = UiKit.theme()
			main.ui.add_child(v)
			v.setup(main.map, main, c)
			v.set_process(false)
			for t: int in [c.at - 70, c.at - 20, c.at + 8, c.at + 50]:
				v.rp.set_physics_process(true)
				v.rp.set_process(true)
				while v.rp.view < t:
					v.t = 1.0
					v.rp.rate = 1.0
					await get_tree().physics_frame
				v.rp.rate = 0.0
				v._aim()
				v._bright()
				v.rp.rate = 0.0
				v.queue_redraw()
				await frames(3)
				await snap("replay_%d_%+d" % [n, t - c.at])
			v.finish()
			await frames(2)
			n += 1

## 五处要地近看：黄昏、深夜、停电、做完之后。look=sand|snow
func set_places() -> void:
	var id: String = Towns.big(OS.get_environment("LOOK") if OS.has_environment("LOOK") else "sand", 3)
	await main._load_map(id)
	main.menu.hide_menu()
	var m: GameMap = main.map
	var c := Camera3D.new()
	main.add_child(c)
	c.fov = 70
	c.make_current()
	var w := get_viewport().find_world_3d().direct_space_state
	for i in m.places.size():
		var p: Dictionary = m.places[i]
		var best := Vector3.ZERO
		var far := 0.0
		for k in 24:                      # 找一个看得最全的方向
			var d := Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 24)
			var h := w.intersect_ray(PhysicsRayQueryParameters3D.create(p.at + Vector3.UP * 2.2, p.at + Vector3.UP * 2.2 + d * 13.0, 1))
			var r: float = 13.0 if h.is_empty() else p.at.distance_to(h.position) - 0.6
			if r > far + 0.5:
				far = r
				best = p.at + Vector3.UP * 2.2 + d * r
		c.global_position = best
		c.look_at(p.at + Vector3.UP * 1.6)
		c.reset_physics_interpolation()
		Night.power(m, true)
		Night.dusk(m, [0.0, 0.35, 1.0, 0.7, 1.0][i])
		await frames(4)
		await snap("p_%s_a" % p.k)
		if p.k != "hq":
			m.place_off(p.k)
		Night.dusk(m, 1.0)
		Night.power(m, p.k != "power")
		await frames(4)
		await snap("p_%s_b" % p.k)
