extends Node
## 小队远征：由脚本扮演真人队长（is_player 为真，机器人队员跟着他、听他的），记下不对劲的地方。
## godot --headless --fixed-fps 64 --path . res://tests/captain.tscn -- n=12 seed=1 [kind=raid] [map=town] [diff=1] [at=2] [mode=dead] [v]
## mode=dead：开打后故意倒下。takeover=秒：倒下多久后接管队员
var g: ExpGame
var map: GameMap
var a := {}
var odd := {}                    # 哪种怪事 -> 次数
var wins := {}

class Captain extends Bot:
	var fire_ := false
	var move_ := Vector2.ZERO
	var eg: ExpGame
	var phase_t := 0.0
	var search: Array = []
	func _fight(dt: float) -> void:
		super(dt)
		fire_ = _cmd.fire
		move_ = _cmd.move
	func think(dt: float) -> void:
		super(dt)
		if target and not game.is_frozen() and c.blind_t <= 0.5:     # 真人不用等谁
			_cmd.fire = fire_
			_cmd.move = move_
	func _use_at(p: Vector3, dt: float) -> void:
		if c.defuse_t > 0.0 or _travel(p, dt, 1.0):
			_look_soft(p, dt)
			_cmd.use = true
	func _obj_exp(dt: float) -> void:
		for d: Dictionary in eg.downed:                           # 近处有人倒下就去救
			if d.pos.distance_to(c.global_position) < 18.0 and eg.brain[1]._quiet_t > 1.5 and eg.brain[1].rescuer == null:
				_use_at(d.pos, dt)
				return
		if eg.phase == 1:
			if eg.kind == "loot" and eg.job.got < 2 and not eg.job.uses.is_empty():
				_use_at(eg.brain[1]._next_use(c).pos, dt)
				return
			_travel(eg.exit_pos, dt, 1.5)
			return
		match eg.kind:
			"hold":
				_hold({pos = eg.point, look = eg.point + Vector3(0, 1.5, 9)}, dt)
			"bomb":
				if eg.bomb.pos.distance_to(c.global_position) > 5.0:
					_travel(eg.bomb.pos, dt, 4.0)
				else:
					phase_t += dt
					if phase_t > 14.0:
						_use_at(eg.bomb.pos, dt)
			"loot", "rescue":
				_use_at(eg.brain[1]._next_use(c).pos, dt)
			"ambush":
				if eg.alarm < 0.0:
					_hold({pos = eg.point, look = eg.job.path[1] + Vector3.UP * 1.5}, dt)
				else:
					_travel(eg.chief.global_position if eg.spotted.get(eg.chief, 0.0) > eg.clock else eg.job.path[-1], dt, 3.0)
			_:
				if eg.chief_known and eg.chief.alive:
					_travel(eg.chief.global_position, dt, 2.0)
					return
				if search.is_empty():
					var z := randi() % 2
					for q: int in [z, 1 - z]:
						search.append(eg.map.site_center(q))
						search.append_array(eg.map.hold_spots(q).map(func(s: Dictionary) -> Vector3: return s.pos))
				if _travel(search[0], dt, 2.5) or c.global_position.distance_to(search[0]) < 3.0:
					search.append(search.pop_front())

func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	seed(int(a.get("seed", "1")))
	var kinds: Array = [a.kind] if a.has("kind") else Expedition.KINDS.keys()
	var ids: Array = [a.map] if a.has("map") else GameMap.LIST.map(func(m: Dictionary) -> String: return m.id)
	for i in int(a.get("n", "7")):
		var k: String = kinds[i % kinds.size()]
		var id: String = ids[(i / kinds.size() + int(a.get("seed", "1"))) % ids.size()]
		var run := Expedition.new(id)
		run.diff = int(a.get("diff", "1"))
		run.stage = 4 if k == "hq" else int(a.get("at", "2"))
		run.now = {kind = k, map = id, intel = a.get("intel", ""), gifts = ["person" if k == "rescue" else "perk"]}
		run.cards = []
		for p: String in a.perks.split(",") if a.has("perks") else []:
			run.take(p)
		await one(run)
	print("怪事 ", odd)
	print("胜负 ", wins)
	get_tree().quit()

func note(kind: String, t: String) -> void:
	odd[kind] = odd.get(kind, 0) + 1
	if a.has("v"):
		print("  ! [%.0f] %s：%s" % [g.secs, kind, t])

func one(run: Expedition) -> void:
	if g:
		g.free()
	if map == null or map.get_meta("id", "") != run.map_id():
		if map:
			remove_child(map)
			map.free()
		map = GameMap.create(run.map_id())
		map.set_meta("id", run.map_id())
		add_child(map)
		map.build(0)
		await ticks(3)
	g = ExpGame.new()
	add_child(g)
	g.setup(map)
	g.map_id = run.map_id()
	print("== %s %s" % [run.kind(), run.map_id()])
	if a.has("v"):
		g.radio.connect(func(c: Character, t: String) -> void: print("  [%.0f] %s：%s" % [g.secs, c.display_name, t]))
		g.notice.connect(func(t: String) -> void: print("  [%.0f] 提示 %s" % [g.secs, t]))
		g.killed.connect(func(k: Dictionary) -> void: print("  [%.0f] %s 被 %s %s 打倒 距队长 %.0f" % [g.secs, k.victim.display_name, k.attacker.display_name if k.attacker else "-", k.weapon, k.victim.global_position.distance_to(g.player.global_position)]))
	g.start_run(run, true)
	var p := g.player
	var cap := Captain.new()
	cap.setup(p, g, 1)
	cap.eg = g
	p.controller = cap
	p.add_child(cap)
	cap.on_spawn()
	var st := {}                   # 每个机器人盯着的几个秒表
	var human_shot := [false]
	p.fired.connect(func(_i: String) -> void: human_shot[0] = true)
	for c in g.team_chars(1):
		if c != p:
			c.fired.connect(func(id: String) -> void:
				if not human_shot[0] and g.kind != "hold" and g.alarm < 0.0 and g.brain[0].alert.is_empty() and g.state == Game.State.LIVE and id != "knife":
					human_shot[0] = true
					note("队员先动手", "%s 用 %s 血 %d" % [c.display_name, id, c.hp]))
	var n := 0
	var dead_t := 0.0
	while g.state != Game.State.OVER and n < 64 * 330:
		await get_tree().physics_frame
		n += 1
		if g.state != Game.State.LIVE:
			continue
		if a.get("mode", "") == "dead" and p.alive and g.secs > float(a.get("die", "15")) and dead_t == 0.0:
			g._kill(p, null, "fall", false, false, Vector3.FORWARD)
		if not p.alive:
			if dead_t < 0.01:
				note("队长倒下", "")
			dead_t += 1.0 / 64.0
			var l := g.team_chars(1).filter(func(c: Character) -> bool: return not c.is_player)
			if dead_t > float(a.get("takeover", "26")) and not l.is_empty():
				note("接管", "")
				g.take_over(p, l[0])
		elif dead_t > 0.01:
			note("队长被救起" if dead_t < 26.0 else "队长回来", "%.0f 秒" % dead_t)
			dead_t = 0.001
		if n % 16:
			continue
		for c in g.chars:
			if not c.alive or c.is_player or c.bound:
				continue
			var q: Dictionary = st.get_or_add(c, {pos = c.global_position, still = 0.0, far = 0.0, hush = 0.0, foe = 0.0})
			var moved := c.global_position.distance_to(q.pos) > 0.8
			q.still = 0.0 if moved else q.still + 0.25
			if moved:
				q.pos = c.global_position
			var b: Bot = c.controller
			if c.team == 1:
				var d := c.global_position.distance_to(p.global_position)
				var fol: bool = p.alive and g.brain[1].task(c).k == "follow"
				q.far = q.far + 0.25 if fol and d > 16.0 else 0.0
				if q.far >= 6.0:
					q.far = -8.0
					note("掉队", "%s 离队长 %.0f 米 停 %.0f 秒 看着 %s 忍着 %s 上次见敌 %.0f 秒前 追 %s 路 %.0f" % [c.display_name, d, q.still, b.target.display_name if b.target else "无", g.brain[1].hushed_up(c), g.clock - b.last_seen_t, b._chase, g._way(c.global_position, p.global_position)])
				if b.target and g.brain[1].hushed_up(c):
					q.hush += 0.25
					if q.hush >= 5.0 and d > 9.0:
						q.hush = -20.0
						note("忍着发呆", "%s 离队长 %.0f 米，敌人 %.0f 米" % [c.display_name, d, c.global_position.distance_to(b.target.global_position)])
				else:
					q.hush = 0.0
				# 敌人盯着他打，他却没在打
				var hot := g.team_chars(0).any(func(e: Character) -> bool: return e.controller is Bot and e.controller.target == c and e.global_position.distance_to(c.global_position) < 30.0)
				q.foe = q.foe + 0.25 if hot and b.target == null else 0.0
				if q.foe >= 2.5:
					q.foe = -6.0
					note("挨打不还手", "%s 血 %d 任务 %s" % [c.display_name, c.hp, str(g.brain[1].task(c)).left(80)])
			else:
				var k: String = g.brain[0].jobs.get(c, {}).get("k", "")
				if k in ["hunt", "rush", "patrol", "escort", "march"] and q.still >= 12.0 and b.target == null and (g.alarm > 12.0 or k == "patrol") and not (k == "rush" and c.global_position.distance_to(g.brain[0].jobs[c].pos) < 2.5):
					q.still = -20.0
					note("敌人发呆", "%s %s 在 %s 去 %s" % [c.display_name, k, c.global_position, str(g.brain[0].task(c)).left(100)])
	var l: Dictionary = run.log[-1] if not run.log.is_empty() else {win = false, why = "没打完", kills = 0, lost = [], kind = g.kind}
	if n >= 64 * 330:
		note("打不完", g.kind)
	var left := run.members.filter(func(m: Dictionary) -> bool: return m.died.get("left", false))
	for m: Dictionary in left:
		for r: Array in g.roster:
			if is_same(r[1], m):
				note("被落下", "%s 离撤离点 %.0f 米" % [m.name, r[0].global_position.distance_to(g.exit_pos)])
	var w: Array = wins.get_or_add(l.kind, [0, 0])
	w[0] += int(l.win)
	w[1] += 1
	print("   %s %s %.0f 秒 击倒 %d（队长 %d）没了 %d 被落下 %d 报警 %.0f" % ["赢" if l.win else "输", l.why, g.secs, l.kills, p.kills, l.lost.size(), left.size(), g.alarm])
