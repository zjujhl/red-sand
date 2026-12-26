extends Node
## 死亡竞赛、数据统计、按键绑定：godot --headless --fixed-fps 64 --path . res://tests/dm.tscn -- map=town secs=120
var fails := 0
var g: Game

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func steps(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func key(code: int, down := true) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code as Key
	e.pressed = down
	return e

func _binds() -> void:
	var keep := Settings.binds.duplicate(true)
	Settings.reset_binds()
	ok(Settings.key("reload") == "R" and Settings.key("fire") == "左键" and Settings.key("jump") == "空格", "默认按键名")
	ok(key(KEY_C).is_action_pressed("crouch") and key(KEY_CTRL).is_action_pressed("crouch"), "蹲下有两个键")
	ok(Settings.bind("reload", 0, KEY_K) == "" and key(KEY_K).is_action_pressed("reload") and not key(KEY_R).is_action_pressed("reload"), "换弹改到 K")
	ok(Settings.bind("jump", 1, KEY_E) == "use" and Settings.key("use") == "未设置" and key(KEY_E).is_action_pressed("jump") and key(KEY_SPACE).is_action_pressed("jump"), "冲突时从原动作移除")
	Settings.bind("use", 0, -MOUSE_BUTTON_XBUTTON1)
	ok(Settings.key("use") == "侧键 1", "绑定鼠标侧键")
	ok(Settings.code_of(key(KEY_ESCAPE)) == 0, "Esc 不可绑定")
	var cf := ConfigFile.new()
	for a: String in Settings.binds:
		cf.set_value("keys", a, Settings.binds[a])
	var cf2 := ConfigFile.new()
	cf2.parse(cf.encode_to_text())
	Settings.binds = Settings.default_binds()
	Settings._load_binds(cf2)
	Settings.apply_binds()
	ok(Settings.key("reload") == "K" and Settings.key("use") == "侧键 1", "存档往返")
	var ids := {}
	for a: Array in Settings.default_binds().values():
		for c: int in a:
			if c != 0:
				ids[c] = ids.get(c, 0) + 1
	ok(ids.values().max() == 1, "默认按键无重复")
	Settings.binds = keep
	Settings.apply_binds()

func _ready() -> void:
	seed(7)
	var id := "town"
	var secs := 120
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "map": id = kv[1]
		if kv[0] == "secs": secs = int(kv[1])
	_binds()
	var map := GameMap.create(id)
	add_child(map)
	map.build(0)
	await steps(3)
	g = Game.new()
	add_child(g)
	g.setup(map)
	g.start_match(0, 5, 1, true, (secs + 12) / 60.0)
	var p := g.player
	ok(g.dm_points.size() >= 20, "落点 %d 个" % g.dm_points.size())
	ok(g.state == Game.State.LIVE and g.chars.all(func(c: Character) -> bool: return c.alive and c.armor == 100), "全员带甲开局")
	ok(p.weapons[0] != null and p.weapons[0].id == "k47", "默认长枪")
	var f := g.team_chars(1)[0]
	g.damage(f, p, 500, "k47", 0, Vector3.FORWARD)
	ok(f.alive and f.hp == 100, "重生保护")
	f.spawn_protect = 0.0
	ok(g.buy(p, "n96") == "" and p.cur == "n96" and g.buy(p, "he") != "", "随时换枪，不提供投掷物")
	var n0 := g.items.size()
	p.drop_current()
	ok(g.items.size() == n0 and p.has_item("n96"), "不能丢枪")
	g.damage(f, p, 500, "n96", 0, Vector3.FORWARD)
	ok(not f.alive and p.kills == 1 and p.rec.head_kills == 1 and p.rec.dmg == 100 and p.rec.gun("n96").kills == 1 and g.score[0] == 1, "击杀计入统计")
	ok(g.items.size() == n0, "尸体不掉枪")
	p.spawn_protect = 0.0
	g.damage(p, f, 500, "r4", 1, Vector3.FORWARD)
	ok(not p.alive, "玩家阵亡")
	await steps(64 * 3)
	ok(p.alive and p.cur == "n96" and f.alive, "2 秒后重生并保留所选武器")
	# 玩家不动，看机器人能否正常对战
	p.controller = null
	var spawns := {}
	var stuck := {}
	var worst := 0.0
	var sp_bad := 0
	var sp_all := 0
	var was := {}
	for i in secs * 64:
		await get_tree().physics_frame
		for c in g.chars:
			if c.alive and not was.get(c, true):
				sp_all += 1
				var near := INF
				for o in g.chars:
					if o.alive and o.team != c.team:
						near = minf(near, o.global_position.distance_to(c.global_position))
						if o.global_position.distance_to(c.global_position) < 45.0 and g._clear(o.eye(), c.eye()):
							sp_bad += 1
							break
				worst = maxf(worst, 0.0)
			was[c] = c.alive
			if c != p and c.alive and c.controller.target == null:
				var l: Array = stuck.get(c, [c.global_position, 0])
				l[1] += 1
				if l[0].distance_to(c.global_position) > 1.0:
					l = [c.global_position, 0]
				stuck[c] = l
				worst = maxf(worst, l[1] / 64.0)
			else:
				stuck.erase(c)
			if c.global_position.y < -3.0:
				ok(false, "掉出地图")
	var k := 0
	for c in g.chars:
		k += c.kills
	print("击杀 %d（每分钟 %.1f） 重生 %d 次，其中 %d 次在敌人视线内；最长原地不动 %.1f 秒；比分 %s" % [k, k * 60.0 / secs, sp_all, sp_bad, worst, str(g.score)])
	ok(k > secs / 60.0 * 8, "交火频繁")
	ok(sp_bad <= maxi(2, sp_all * 0.12), "重生点基本不在敌人视线内")
	ok(worst < 12.0, "机器人不发呆")
	ok(g.chars.all(func(c: Character) -> bool: return c.rec.hits <= c.rec.shots), "命中不超过开火")
	var over := [false]
	g.match_over.connect(func(_w: int) -> void: over[0] = true)
	g.time_left = 0.1
	await steps(64)
	ok(over[0] and g.state == Game.State.OVER, "时间到结算")
	var at := g.chars.map(func(c: Character) -> Vector3: return c.global_position)
	await steps(64)
	var mv := 0.0
	for i in at.size():
		if g.chars[i].alive:
			mv = maxf(mv, g.chars[i].global_position.distance_to(at[i]))
	ok(mv < 0.6, "结算后静止 %.2f" % mv)
	print("dm: 失败 ", fails)
	get_tree().quit(fails)
