class_name ExpJobs
extends RefCounted
## 远征后来加的四种任务：伏击、搜刮、营救、端掉指挥部。每种一个布置、一个每帧结算。

const LOOT_TIME := 240.0
const RESCUE_TIME := 260.0
const HQ_TIME := 300.0
const RIDE := 10.0               # 到了终点还要等车
const WAIT := 18.0               # 通讯员出发前等多久
const OPEN_TIME := 2.5           # 开箱、解绳子要按多久

var g: ExpGame
var uses: Array = []             # 要按住使用键的东西 {pos, text, need, k, by, kind}
var got := 0                     # 搜到几箱
var path: Array = []             # 通讯员要走的几个点
var gone := false                # 通讯员已经出发
var captive: Character
var person := {}                 # 被救的人的资料
var _ride := RIDE
var _direct := false            # 通讯员改走近路了
var _far := 0.0

func _init(game: ExpGame) -> void:
	g = game

func setup() -> void:
	match g.kind:
		"ambush":
			_ambush()
		"loot":
			_loot()
		"rescue":
			_rescue()
		"hq":
			_hq()

func time() -> float:
	return {"ambush": WAIT, "loot": LOOT_TIME, "rescue": RESCUE_TIME, "hq": HQ_TIME}[g.kind]

func tick(dt: float) -> void:
	_use(dt)
	if g.state != Game.State.LIVE:
		return
	match g.kind:
		"ambush":
			_ambush_tick(dt)
		"loot":
			_loot_tick(dt)
		"rescue":
			_rescue_tick(dt)
		"hq":
			_hq_tick(dt)

# ---------- 按住使用 ----------

func near(p: Vector3) -> Dictionary:
	var best := {}
	for u: Dictionary in uses:
		if u.pos.distance_to(p) < ExpGame.SAVE_R and (best.is_empty() or u.pos.distance_to(p) < best.pos.distance_to(p)):
			best = u
	return best

func _use(dt: float) -> void:
	for u: Dictionary in uses.duplicate():
		u.by = null
		for c in g.team_chars(1):
			if c.cmd.use and g.down_near(c).get("pos", Vector3.INF).distance_to(c.global_position) >= ExpGame.SAVE_R and is_same(near(c.global_position), u):
				u.by = c
		u.k = maxf(0.0, u.k + (dt if u.by else -dt))
		if u.k >= u.need:
			uses.erase(u)
			Sfx.at("pickup", u.pos, 14.0)
			if u.has("site"):
				g.nt.did(u)
			elif u.kind == "crate":
				_open(u)
			else:
				_free(u.by)

# ---------- 伏击 ----------

func _ambush() -> void:
	var a := _hideout()
	var mid: Vector3 = g._posts(2).pick_random().pos
	path = [a, g.map.site_center(g.zone), mid, g.map.site_center(1 - g.zone)]
	g.point = mid
	g.chief = g._foe(a, {k = "march", pts = path, i = 1}, 1)
	g.chief.display_name = "通讯员"
	g.chief.hp = 150
	g.chief_known = false
	g._tell_name(g.chief)
	for i in g._n(4.0 + minf(g.run.heat(), 1.0)):
		g._foe(a + Vector3(cos(i * 1.3), 0, sin(i * 1.3)) * 2.0, {k = "escort", who = g.chief}, 2 if i < 2 else 1)
	g._patrols(g._n(2))
	g._ring(path[-1], 3.0, UiKit.BAD)
	_far = _left()

## 通讯员出发前躲在哪：对面营地里，别处最难远远看见的地方
func _hideout() -> Vector3:
	var home: Array[Vector3] = g.map.spawns(1)
	var out := []                            # 至多三处，彼此隔开；第二处放宽些，免得每次都在一个地方
	for reach: float in [15.0, 26.0]:        # 近处只有一处够隐蔽，就再往外找
		var best := []
		var goal := g.map.site_center(1 - g.zone)
		for p: Vector3 in home + g.dm_points.filter(func(q: Vector3) -> bool: return g._way(q, home[0]) < reach):
			var s := randf() * 1.5 + (0.0 if g.dark(p) else 30.0) + (0.0 if g._way(p, goal) > 24.0 else 60.0)      # 一出门就到终点，谁也拦不住
			for q in g.dm_points:
				s += int(q.distance_to(p) > 14.0 and g._clear(q + Vector3.UP * 1.6, p + Vector3.UP * 1.4))
			best.append([s, p])
		best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		out = []
		for q: Array in best:
			if out.is_empty() or q[0] < (30.0 if out.size() == 1 else best[0][0] + 6.0) and out.all(func(o: Array) -> bool: return o[1].distance_to(q[1]) > 3.0):
				out.append(q)
			if out.size() == 3:
				break
		if out.size() > 1:
			break
	return out.pick_random()[1]

## 通讯员离终点还有多远
func _left() -> float:
	var j: Dictionary = g.brain[0].jobs.get(g.chief, {})
	var l := 0.0
	var at := g.chief.global_position
	var pts: Array = j.get("pts", path)
	for i in range(j.get("i", pts.size() - 1), pts.size()):
		l += g._way(at, pts[i])
		at = pts[i]
	return l

func _ambush_tick(dt: float) -> void:
	if not g.chief.alive:
		g._finish(true, "通讯员被截下了")
		return
	var fast := g.alarm >= 0.0
	if fast:
		g.trickle(dt, 22.0, 2.0)
		if not _direct:                      # 暴露了：护卫先顶上去，他自己抄近路直奔终点
			_direct = true
			g.brain[0].jobs[g.chief] = {k = "march", pts = [path[0], path[-1]], i = 1}
			g.brain[0]._kick(g.chief)
			_far = _left()
			g._more = minf(g._more, 10.0)
			if not gone:
				g.time_left = maxf(g.time_left, 18.0)
	if not gone:
		if g.time_left > 0.0:
			return
		gone = true
		Voice.say(g.chief, "courier", 45.0)
		g.tell("通讯员出发了")
	if g._tick % 32 == 0:
		_far = _left()
	_far -= dt * (4.6 if fast else 2.4)
	g.time_left = maxf(1.0, _far / (4.6 if fast else 2.4)) + _ride
	if g.chief.global_position.distance_to(path[-1]) < 3.0:
		if _ride == RIDE:
			g.tell("通讯员到了，%d 秒后有车来接他" % int(RIDE))
		_ride -= dt
		g.time_left = maxf(_ride, 0.0)
		if _ride <= 0.0:
			g._finish(false, "通讯员跑了")

## 挑一个四面开阔的位置，别塞在箱子和花盆中间
func _open_spot(l: Array) -> Vector3:
	var room := func(p: Vector3) -> int:
		return range(8).filter(func(i: int) -> bool: return g._clear(p + Vector3.UP * 0.5, p + Vector3(cos(i * TAU / 8), 0.35, sin(i * TAU / 8)) * 1.8)).size()
	var best: int = l.map(room).max()
	return l.filter(func(p: Vector3) -> bool: return room.call(p) >= mini(best, 7)).pick_random()

# ---------- 搜刮 ----------

func _loot() -> void:
	var at: Array = [_open_spot(g.map.plant_spots(0)), _open_spot(g.map.plant_spots(1))]
	var mids := g.map.hold_spots(2).duplicate()
	mids.shuffle()
	at.append(mids[0].pos)
	for i in 3:
		var p := g.floor_at(at[i])
		uses.append({pos = p, text = "打开补给箱", need = OPEN_TIME, k = 0.0, by = null, kind = "crate"})
		g.things.append(["crate", p, randf() * TAU, 0])
	g._guards(0, g._n(2), [])
	g._guards(1, g._n(2), [])
	g._patrols(g._n(3))
	g.point = at[randi() % 2]
	g.set_exit(at)

func _open(u: Dictionary) -> void:
	got += 1
	for t: Array in g.things:
		if t[0] == "crate" and t[1] == u.pos:
			t[3] = 1
	g.tell("第 %d 箱到手" % got + ("，都拿齐了" if got == 3 else "，敌人正在赶来"))
	if got == 1:
		g.open_exit("补给到手", "可以撤离，也可以再拿一箱", 150.0)
	else:
		g.time_left = minf(g.time_left + 35.0, 180.0)
	g.raise_alarm(u.pos)
	g._more = 5.0

func _loot_tick(dt: float) -> void:
	if g.phase == 0:
		g.trickle(dt, 45.0, 2.0)
		if g.time_left <= 0.0:
			g._finish(false, "天亮了，什么也没拿到")
		return
	g.pull_out(dt, [26.0, 19.0, 13.0][clampi(got - 1, 0, 2)], [2.0, 3.0, 3.0][clampi(got - 1, 0, 2)])

# ---------- 营救 ----------

func _rescue() -> void:
	var p := _open_spot(g.map.plant_spots(g.zone))
	captive_at(p)
	g.point = p
	g._guards(g.zone, g._n(4), [])
	g._patrols(g._n(2))
	g.set_exit([p])

## 把被俘的人摆在这里，等人来松绑
func captive_at(p: Vector3) -> void:
	for m: Dictionary in g.run.captives():
		if m.name == g.run.now.get("who", ""):
			person = m
	if person.is_empty():
		person = g.run.stranger()
	captive = g._new_char(1, 7)
	captive.bound = true
	captive.reset_gear()
	captive.weapons[1] = null
	captive.select("knife", true)
	captive.spawn(p, randf() * TAU)
	captive.display_name = person.name
	captive.controller = null
	captive.cmd.crouch = true
	captive.cmd.pitch = -0.45                # 低着头
	captive.pitch = -0.45
	uses.append({pos = p, text = "给 %s 松绑" % person.name, need = OPEN_TIME, k = 0.0, by = null, kind = "captive"})

func _free(by: Character) -> void:
	var c := join_us(by)
	g.open_exit("%s 救出来了" % person.name, "护着他到撤离点", 130.0)
	g.raise_alarm(c.global_position)
	g._more = 6.0

## 松了绑：他从现在起是小队的人
func join_us(by: Character) -> Character:
	var c := captive
	c.bound = false
	c.cmd = Cmd.new()
	person.alive = true
	person.died = {}
	person.saved = false
	if not person in g.run.members:
		g.run.members.append(person)
	g._make_bot(c)
	g._bot_is(c, person)
	var ro: Dictionary = Expedition.ROLES[person.role]
	g._gear(c, "v10", [])
	c.kit = person.role == "engineer"
	c.select_best(true)
	c.controller.on_spawn()
	g.mems[c] = person
	g.roster.append([c, person])
	g._tell_name(c)
	g.say_radio(c, ["谢了，快带我走", "我还能打，走", "总算来了"].pick_random())
	Voice.mate(c, "thanks")
	if by and by.is_player and g.brain[1].order.get("kind", "") != "free":       # 自由行动的接着自由行动
		g.brain[1].order = {kind = "follow", who = by}
	return c

## 被救的人现在是哪个角色
func rescued() -> Character:
	for c: Character in g.mems:
		if is_same(g.mems[c], person):
			return c
	return null

func _rescue_tick(dt: float) -> void:
	if g.phase == 0:
		g.trickle(dt, 45.0, 2.0)
		if g.time_left <= 0.0:
			g._finish(false, "来晚了，人已经被带走")
		return
	if not person.alive:
		g._finish(false, "%s 没能活着出来" % person.name)
		return
	g.pull_out(dt, 14.0, 2.5)

# ---------- 端掉指挥部 ----------

func _hq() -> void:
	g._setup_raid()
	g.foes.make(g.chief, g.run.boss)
	g._guards(g.zone, g._n(3) + (2 if g.run.hard(5) else 0), [g.chief.global_position])
	for i in g.run.cuts.count("guards") * 2:          # 前几关打掉的护卫
		var l := g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief)
		if l.size() > 3:
			g._bench(l.pick_random())
	g.chief_known = "where" in g.run.cuts
	g.set_exit([g.chief.global_position])

func _hq_tick(dt: float) -> void:
	if g.phase == 0:
		g.trickle(dt, 40.0, 2.0)
		if not g.chief.alive:
			g.raise_alarm(g.chief.global_position)
			g.open_exit("%s已击毙" % Expedition.BOSSES[g.run.boss].name, "赶到撤离点", ExpGame.LEAVE_TIME)
			g._more = 6.0
		elif g.time_left <= 0.0:
			g._finish(false, "%s跑了" % Expedition.BOSSES[g.run.boss].name)
		return
	g.pull_out(dt, 13.0, 3.0)
