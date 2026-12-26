class_name ExpTactics
extends RefCounted
## 远征里敌人交火时怎么打：找掩体、探头射击、有人躲就有人压、绕到侧面、受了重伤往后撤。
## 每名敌人每帧先来问 think()，返回真表示这一帧它已经安排好了；平时站哪、去哪还是 ExpBrain 说了算。

const NEAR := 6.5                # 这么近就硬拼，不躲
const REACH := 10.0              # 掩体最多跑这么远
const GATHER := 24.0             # 援兵在离小队这么远的地方先停下来等人

var g: ExpGame
var st := {}                     # Character -> {m = 在做什么, ...}
var tally := {cover = 0, none = 0, flank = 0, fall = 0, push = 0, wall = 0}      # 统计，自动测试看难度用
var _blast := 0.0                # 这之前不再炸墙
var _next := 0.0                 # 找掩体要打不少射线：全体轮流来，一次只算一个人

func _init(game: ExpGame) -> void:
	g = game

func of(c: Character) -> Dictionary:
	if not st.has(c):
		st[c] = {m = "", t = 0.0, hp = c.hp, wait = 0.0, hurt = false, n = 0}
	return st[c]

func drop(c: Character) -> void:
	st.erase(c)

## 此刻有几个人在做这件事
func count(m: String) -> int:
	return st.keys().filter(func(c: Character) -> bool: return is_instance_valid(c) and c.alive and st[c].m == m).size()

func think(b: Bot, dt: float) -> bool:
	var c := b.c
	var s := of(c)
	var hit: bool = c.hp < s.hp
	s.hp = c.hp
	var foe := b.target
	var at := foe.global_position if foe else b.last_seen
	if s.m == "" and foe == null:
		_taken(b, s)
	if s.m == "" and foe == null and _start_wall(b, s):
		return true
	if s.m == "wall":
		return _wall(b, s, dt)
	if s.m == "" and foe == null and (_come_round(b, s) or _gather(b, s)):
		return true
	if s.m == "gather":
		return _wait(b, s, dt)
	if at == Vector3.INF or g.clock - b.last_seen_t > 6.0 and s.m not in ["flank", "fall"]:
		s.m = ""
		return false
	if c.blind_t > 0.3 or foe and foe.global_position.distance_to(c.global_position) < NEAR and s.m != "fall":
		s.m = ""                             # 贴脸了：硬拼
		s.wait = g.clock + 1.0
		return false
	match s.m:
		"":
			return _choose(b, s, at, hit)
		"run":
			return _run(b, s, at, dt)
		"hide":
			return _hide(b, s, at, dt)
		"peek":
			return _peek(b, s, at, hit, dt)
		"flank":
			return _flank(b, s, dt)
		"fall":
			return _fall(b, s, at, dt)
	return false

# ---------- 拿主意 ----------

func _choose(b: Bot, s: Dictionary, at: Vector3, hit: bool) -> bool:
	var c := b.c
	if g.clock < s.wait or g.clock < _next:
		return false
	var j: Dictionary = g.brain[0].jobs.get(c, {})
	if j.get("k", "") == "march" or j.get("k", "") == "rush" and c.global_position.distance_to(j.pos) < 9.0:
		return false                         # 要赶路的、要占点的不躲
	_next = g.clock + 0.04
	if hit and _badly(c, s) and _start_fall(b, s, at):
		return true
	if c != g.chief and s.get("flank_t", 0.0) < g.clock and count("flank") < (1 + count("peek") + count("hide")) / 2:
		return _start_flank(b, s, at)        # 没有侧路也等下一帧再找掩体，一帧只算一样
	var v := find(c, at + Vector3.UP * 1.6, REACH)
	if v.is_empty():
		tally.none += 1
		s.wait = g.clock + 1.2
		return false
	tally.cover += 1
	s.merge({m = "run", spot = v, t = g.clock + 4.0, n = 0}, true)
	return true

func _badly(c: Character, s: Dictionary) -> bool:
	return c.hp < 40 and not s.hurt and c != g.chief

## 赶来的人：前面已经有人跟他们对上了，就有一半不走正面，绕到侧面去
func _come_round(b: Bot, s: Dictionary) -> bool:
	var c := b.c
	var br: ExpBrain = g.brain[0]
	if br.jobs.get(c, {}).get("k", "") != "hunt" or g.clock - br.seen_t > 5.0 or g.clock - b.last_seen_t < 3.0 or g.clock < _next:
		return false
	if br.seen_pos.distance_to(c.global_position) < 10.0 or c.cid % 2 == 0 and count("flank") > 0:
		return false
	return _start_flank(b, s, br.seen_pos)

## 赶到附近的人不一个个往里冲：先找地方躲好，等人齐了一起上
func _gather(b: Bot, s: Dictionary) -> bool:
	var c := b.c
	var br: ExpBrain = g.brain[0]
	if br.jobs.get(c, {}).get("k", "") != "hunt" or s.get("push", 0.0) > g.clock or g.clock < _next:
		return false
	if br.seen_pos == Vector3.INF or g.clock - br.seen_t > 15.0 or c.global_position.distance_to(br.seen_pos) > GATHER:
		return false
	_next = g.clock + 0.04
	var v := find(c, br.seen_pos + Vector3.UP * 1.6, REACH)
	if v.is_empty():
		s.push = g.clock + 3.0
		return false
	s.merge({m = "gather", spot = v, t = g.clock + 9.0, at = br.seen_pos, there = -1.0}, true)
	return true

func _wait(b: Bot, s: Dictionary, dt: float) -> bool:
	var c := b.c
	if b.target:                             # 看见人了：就地开打
		s.m = ""
		return false
	if not b._go(s.spot.pos, dt, 0.4):
		b._look_ahead(dt)
	else:
		if s.there < 0.0:
			s.there = g.clock
		b._cmd.move = Vector2.ZERO
		b._cmd.crouch = true
		b._look_soft(s.at + Vector3.UP * 1.4, dt, 6.0)
		b._idle_weapon()
	var ready := st.keys().filter(func(o: Character) -> bool: return is_instance_valid(o) and o.alive and st[o].m == "gather" and st[o].there >= 0.0)
	if g.clock > s.t or ready.size() >= 3 or s.there >= 0.0 and g.clock - s.there > 4.5:
		_push(ready if not ready.is_empty() else [c])
	return true

## 一起上：先扔一颗雷，各自抢一个看得见那里的位置开火；抢过一次还没结果，就直接压进去
func _push(l: Array) -> void:
	tally.push += 1
	Voice.say(l[0], "push")
	var at: Vector3 = g.brain[0].seen_pos
	var threw := false
	var used := []
	for o: Character in l:
		var s: Dictionary = st[o]
		var b: Bot = o.controller
		s.m = ""
		s.push = g.clock + 9.0
		s.round = s.get("round", 0) + 1
		var p := at if s.round % 3 == 0 else _view(o, at, used)
		used.append(p)
		s.view = p if p != at else Vector3.INF
		g.brain[0].jobs[o] = {k = "hunt", at = p, t = g.clock + 9.0}
		if not threw and b._nade_cd <= 0.0 and b._try_nade(b._mix(["he", "flash", "molly", "inc"]), at):
			threw = true

## 离那里不远不近、看得见那里、又最近的位置
func _view(c: Character, at: Vector3, used: Array) -> Vector3:
	var l := []
	for p in g.dm_points:
		var d := p.distance_to(at)
		if d > 8.0 and d < 20.0 and not used.any(func(q: Vector3) -> bool: return q.distance_to(p) < 3.0) and g._clear(at + Vector3.UP * 1.5, p + Vector3.UP * 1.5):
			l.append(p)
	l.sort_custom(func(x: Vector3, y: Vector3) -> bool: return x.distance_to(c.global_position) < y.distance_to(c.global_position))
	var best := at
	var bs := 40.0
	for p: Vector3 in l.slice(0, 4):
		var w := g._way(c.global_position, p)
		if w < bs:
			bs = w
			best = p
	return best

## 抢到位置了：朝那里开火，之后照常找掩体打
func _taken(b: Bot, s: Dictionary) -> void:
	if s.get("view", Vector3.INF) != Vector3.INF and b.c.global_position.distance_to(s.view) < 2.0:
		s.view = Vector3.INF
		if b.target == null:
			b.last_seen = g.brain[0].seen_pos
			b.last_seen_t = g.clock

# ---------- 掩体 ----------

## 附近能挡住这双眼睛的地方。{pos 躲的地方, peek 探头的地方, low 是不是矮掩体（站起来就能打）}
func find(c: Character, eye: Vector3, reach: float, far := 0.0) -> Dictionary:
	var nav := g.get_world_3d().navigation_map
	var here := c.global_position
	var used := []
	for o: Character in st:
		if o != c and is_instance_valid(o) and o.alive and st[o].has("spot") and st[o].m in ["run", "hide", "peek", "gather"]:
			used.append(st[o].spot.pos)
	var l := []
	var turn := randf() * TAU
	for r: float in ([0.0, 1.6, 3.2, 5.0, 7.0] if far == 0.0 else [far, far * 1.4]):
		for i in (1 if r == 0.0 else 12):
			var a := turn + i * TAU / 12.0
			var p := NavigationServer3D.map_get_closest_point(nav, here + Vector3(cos(a), 0, sin(a)) * r)
			if p.distance_to(eye) < NEAR + 1.0 or absf(p.y - here.y) > 2.5 or used.any(func(q: Vector3) -> bool: return q.distance_to(p) < 1.7):
				continue
			if g._clear(eye, p + Vector3.UP * 0.75) or g._clear(eye, p + Vector3.UP * 1.1):
				continue
			l.append([here.distance_to(p) - eye.distance_to(p) * 0.15, p])
	l.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var plain := {}
	for q: Array in l.slice(0, 8):
		var p: Vector3 = q[1]
		if g._way(here, p) > reach:
			continue
		var low := g._clear(eye, p + Vector3.UP * 1.62)
		var side := (eye - p).cross(Vector3.UP).normalized()
		var peek := p if low else Vector3.INF
		if not low:
			for k: float in [0.8, -0.8, 1.4, -1.4]:
				var o := NavigationServer3D.map_get_closest_point(nav, p + side * k)
				if o.distance_to(p) < 1.9 and g._clear(eye, o + Vector3.UP * 1.55) and g._clear(p + Vector3.UP, o + Vector3.UP):
					peek = o
					break
		if peek != Vector3.INF:
			return {pos = p, peek = peek, low = low}
		if plain.is_empty():
			plain = {pos = p, peek = p, low = false}
	return plain

## 跑向掩体，看得见人就边跑边打
func _run(b: Bot, s: Dictionary, at: Vector3, dt: float) -> bool:
	if g.clock > s.t:
		s.m = ""
		s.wait = g.clock + 1.5
		return false
	if b.target:
		b._fight(dt)
	else:
		b._look_soft(at + Vector3.UP * 1.45, dt, 8.0)
	b._cmd.crouch = false
	if b._go(s.spot.pos, dt, 0.35):
		_to_hide(b, s)
	return true

func _to_hide(b: Bot, s: Dictionary) -> void:
	s.m = "hide"
	s.t = g.clock + b.rng.randf_range(0.35, 0.9)
	s.since = g.clock

func _hide(b: Bot, s: Dictionary, at: Vector3, dt: float) -> bool:
	var c := b.c
	if b.target and g.visible_between(b.target.eye(), c.global_position + Vector3.UP * 0.9):       # 人绕过来了，这里挡不住了
		s.m = ""
		return false
	if b._go(s.spot.pos, dt, 0.3):
		b._cmd.move = Vector2.ZERO
	b._cmd.crouch = true
	b._look_soft(at + Vector3.UP * 1.45, dt, 9.0)
	var it := c.inst()
	if it and it.id != "knife" and it.ammo < it.data().mag * 0.5 and it.reserve > 0 and c.reload_t <= 0.0:
		b._cmd.reload = true
		Voice.say(c, "reload", 26.0)
	if c.reload_t > 0.0:
		return true
	if s.n >= 3 and g.clock - b.last_seen_t > 3.0:       # 老不见人：不等了
		s.m = ""
		s.wait = g.clock + 2.0
		return false
	# 别人在压着就多躲一会儿；没人开火了就轮到自己
	if g.clock > s.t and (count("peek") < 2 or g.clock - s.since > 1.4):
		s.m = "peek"
		s.n += 1
		s.t = g.clock + b.rng.randf_range(1.8, 3.2)
		s.met = false
	return true

func _peek(b: Bot, s: Dictionary, at: Vector3, hit: bool, dt: float) -> bool:
	var c := b.c
	if hit and _badly(c, s) and _start_fall(b, s, at):
		return true
	if hit and b.rng.randf() < 0.45 or g.clock > s.t or c.inst() and c.inst().ammo == 0:
		_to_hide(b, s)
		return true
	var there := b._go(s.spot.peek, dt, 0.25)
	var move := b._cmd.move
	if b.target:
		s.met = true
		b._fight(dt)
	else:
		b._look_soft(at + Vector3.UP * 1.3, dt, 9.0)
		if there and g.clock - b.last_seen_t < 5.0:
			_press(b, at)
	b._cmd.move = Vector2.ZERO if there else move
	b._cmd.crouch = false
	return true

## 压制：朝他刚才露头的地方打短点射，让他不敢出来
func _press(b: Bot, at: Vector3) -> void:
	var c := b.c
	var it := c.inst()
	if it == null or it.id == "knife" or not it.data().auto or it.ammo < it.data().mag * 0.3:
		return
	var to := at + Vector3.UP * 1.3 - c.eye()
	if to.normalized().dot(c.aim_dir()) > 0.995:
		b._cmd.fire = fmod(g.clock + c.bot_index * 0.37, 0.9) < 0.4
		if b._cmd.fire:
			Voice.say(c, "press", 34.0)

# ---------- 绕侧 ----------

## 从他看不见的路绕到侧面。没有这样的路就不绕
func _start_flank(b: Bot, s: Dictionary, at: Vector3) -> bool:
	var c := b.c
	if s.get("flank_t", 0.0) > g.clock or c.special != "" or c.cur == "n96":
		return false
	s.flank_t = g.clock + 4.0
	_next = g.clock + 0.04
	if g.team_chars(0).filter(func(o: Character) -> bool: return o != c and o.global_position.distance_to(at) < 45.0 and o.controller.last_seen_t > g.clock - 5.0).is_empty():
		return false                         # 得有别人在正面牵着他
	var way := route(c, at)
	if way.is_empty():
		return false
	tally.flank += 1
	s.merge({m = "flank", way = way, t = g.clock + 14.0}, true)
	Voice.say(c, "flank", 40.0)
	return true

func route(c: Character, at: Vector3) -> Array:
	var here := c.global_position
	var from := Vector2(here.x - at.x, here.z - at.z)
	var ends := []
	for p in g.dm_points:
		var to := Vector2(p.x - at.x, p.z - at.z)
		var d := to.length()
		if d > 7.0 and d < 19.0 and absf(from.angle_to(to)) > 1.05 and g._clear(at + Vector3.UP * 1.5, p + Vector3.UP * 1.5):
			ends.append(p)
	ends.shuffle()
	var nav := g.get_world_3d().navigation_map
	var best := []
	var bs := 55.0
	for e: Vector3 in ends.slice(0, 8):
		var path := NavigationServer3D.map_get_path(nav, here, e, true)
		var v := 0.0
		var left := 0.0
		for i in range(1, path.size()):
			var seg := path[i].distance_to(path[i - 1])
			v += seg
			left += seg
			if left > 3.0 and path[i].distance_to(e) > 4.0:
				left = 0.0
				if path[i].distance_to(at) < 7.0:
					v += 40.0
				elif g._clear(at + Vector3.UP * 1.6, path[i] + Vector3.UP * 1.4):
					v += 7.0
		if v < bs:
			bs = v
			best = [e]
	return best

func _flank(b: Bot, s: Dictionary, dt: float) -> bool:
	if b.target or g.clock > s.t:
		s.m = ""
		s.wait = g.clock + (0.8 if b.target and b.target.global_position.distance_to(b.c.global_position) < 16.0 else 0.0)       # 绕到近处了：先开火；还远就先找掩体
		return false
	if b._travel(s.way[0], dt, 1.2):
		s.m = ""
		var at: Vector3 = g.brain[0].seen_pos
		b.last_seen_t = -99.0
		g.brain[0].jobs[b.c] = {k = "hunt", at = at, t = g.clock + 8.0}
	return true

# ---------- 炸墙 ----------

## 去的地方隔着一道能炸的墙，炸开近得多、或者能从他们没防的一边进去：炸
func _start_wall(b: Bot, s: Dictionary) -> bool:
	var c := b.c
	var br: ExpBrain = g.brain[0]
	if g.map.breaches.is_empty() or g.clock < _blast or g.clock < _next or s.get("wall_t", 0.0) > g.clock or c.special != "" or c == g.chief or count("wall") > 0:
		return false
	var j: Dictionary = br.jobs.get(c, {})
	var goal: Vector3 = j.pos if j.get("k", "") == "rush" else br.seen_pos
	if j.get("k", "") not in ["rush", "hunt"] or goal == Vector3.INF or j.k == "hunt" and g.clock - br.seen_t > 12.0:
		return false
	s.wall_t = g.clock + 3.0
	_next = g.clock + 0.04
	var here := c.global_position
	if here.distance_to(goal) < 9.0:
		return false
	var best := -1
	var near := Vector3.INF
	var bs := 45.0
	for i in g.map.breaches.size():
		var w: Dictionary = g.map.breaches[i]
		if w.open or w.pos.distance_to(goal) > 26.0 or w.pos.distance_to(here) > 34.0:
			continue
		for k: float in [1.0, -1.0]:
			var p: Vector3 = w.pos + w.normal * 1.8 * k
			var far := g._way(w.pos - w.normal * 1.8 * k, goal)
			var to := g._way(here, p)
			if to + far < bs and far < 28.0 and far < g._way(p, goal) - 8.0:       # 炸开要真的近一截
				bs = to + far
				best = i
				near = p
	if best < 0:
		return false
	tally.wall += 1
	_blast = g.clock + 14.0
	s.merge({m = "wall", i = best, near = near, fuse = -1.0, t = g.clock + 16.0, goal = goal}, true)
	return true

func _wall(b: Bot, s: Dictionary, dt: float) -> bool:
	var c := b.c
	var w: Dictionary = g.map.breaches[s.i]
	if b.target or g.clock > s.t or w.open:
		s.m = ""
		return false
	if s.fuse < 0.0:
		if b._travel(s.near, dt, 0.7):
			s.fuse = g.clock + 1.9
			Voice.say(c, "wall", 45.0)
		return true
	# 安好了：退开两步，蹲下等它响
	var back: Vector3 = (s.near - w.pos).normalized()
	b._go(NavigationServer3D.map_get_closest_point(g.get_world_3d().navigation_map, w.pos + back * 5.0 + back.cross(Vector3.UP) * 2.5), dt, 0.5)
	b._cmd.crouch = s.fuse - g.clock < 0.6
	b._look_soft(w.pos + Vector3.UP * 1.3, dt, 8.0)
	if g.clock > s.fuse:
		g.breach(s.i, w.pos + back * 0.6)
		g._fx("explosion", [w.pos + back * 0.4 + Vector3.UP, false])
		Sfx.at("he_explode", w.pos + Vector3.UP, 150.0, 2.0)
		s.m = ""
		# 炸墙的人和正在外面等着的，一起从新口子进去
		var br: ExpBrain = g.brain[0]
		for o: Character in g.team_chars(0):
			if o == c or st.has(o) and st[o].m == "gather" and o.global_position.distance_to(w.pos) < 22.0:
				of(o).m = ""
				st[o].push = g.clock + 9.0
				if br.jobs.get(o, {}).get("k", "") == "rush":
					br.jobs[o].via = []
				else:
					br.jobs[o] = {k = "hunt", at = s.goal, t = g.clock + 9.0}
	return true

# ---------- 后撤 ----------

func _start_fall(b: Bot, s: Dictionary, at: Vector3) -> bool:
	s.hurt = true
	var v := find(b.c, at + Vector3.UP * 1.6, 22.0, 9.0)
	if v.is_empty():
		return false
	tally.fall += 1
	s.merge({m = "fall", spot = v, t = g.clock + 9.0}, true)
	Voice.say(b.c, "hurt", 34.0)
	return true

func _fall(b: Bot, s: Dictionary, at: Vector3, dt: float) -> bool:
	if g.clock > s.t or b.target and b.target.global_position.distance_to(b.c.global_position) < 5.0:
		s.m = ""
		return false
	if b._travel(s.spot.pos, dt, 0.5):
		if s.t - g.clock > 3.0:
			s.t = g.clock + 3.0
		b._cmd.crouch = true
		b._look_soft(at + Vector3.UP * 1.4, dt, 8.0)
		if b.target:
			b._fight(dt)
			b._cmd.move = Vector2.ZERO
	return true
