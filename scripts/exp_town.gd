class_name ExpTown
extends RefCounted
## 一镇一夜：一整轮就在一座大镇子里连着打。五处地方自己定先后，前面做的事影响后面，
## 天越来越黑。守军按地方驻扎，小队走近了才上场；甩掉追兵之后警报会消下去。

const NIGHT := 900.0             # 从黄昏到天亮
const DUSK := 240.0              # 多久黑透
const DAWN := 120.0              # 最后这么久天又亮起来
const NEAR := 46.0               # 小队离这么近，那里的守军上场
const FAR := 74.0                # 走这么远，没动过的守军撤下去
const USE_T := 3.5
const FUSE := 15.0
const LOSE := 14.0               # 这么久没人看见小队，警报就消
const BUSY := 8                  # 附近已经有这么多，别处的守军先不上
const CREW := 9                  # 附近的敌人多到这个数，暂时不再添

const SITES := {
	"radio": {name = "电台", use = "安放炸药", done = "电台炸了", cut = "chase", gain = "敌人再也叫不来增援"},
	"armory": {name = "军火库", use = "安放炸药", done = "军火库炸了", cut = "armor", gain = "敌人没了护甲和手雷，你们每人多两颗手雷"},
	"jail": {name = "俘虏营", use = "松绑", done = "俘虏救出来了", cut = "where", gain = "多一名队员，还知道指挥官在哪"},
	"power": {name = "配电房", use = "拉掉电闸", done = "全镇停电了", cut = "guards", gain = "敌人看得更近，指挥官少两名护卫"},
}
const ORDER := ["radio", "armory", "jail", "power"]

var g: ExpGame
var sites := {}                  # 名字 -> {k, i, at, left 还没上场几人, out 在场的, done, used}
var dark := 0.0                  # 0 黄昏 1 深夜
var black := false               # 全镇停电
var boss_at := "hq"              # 指挥官现在在哪
var twists: Array = []           # 这一夜会发生的意外，发生过就拿掉
var alarms := 0                  # 被发现过几次
var _fuses: Array = []           # 点着的炸药 {k, t, at, by}
var _roam := 25.0                # 过多久再来一队巡逻的
var _blink := 0.0                # 意外停电还剩多久
var _twist_t := 0.0
var _warned := false
var _base := 0.0                 # 接着打：前面已经过了多久
var _out_t := 0.0
var _stay := 0.0                 # 撤离点还等多久

func _init(game: ExpGame) -> void:
	g = game

func secs() -> float:
	return _base + g.secs

func n_done() -> int:
	return ORDER.filter(func(k: String) -> bool: return sites[k].done).size()

func saved() -> Dictionary:
	return g.run.now.get("town", {})

# ---------- 布置 ----------

func setup() -> void:
	var was := saved()
	_base = was.get("secs", 0.0)
	for i in g.map.places.size():
		var p: Dictionary = g.map.places[i]
		sites[p.k] = {k = p.k, i = i, at = g.floor_at(p.at), left = _force(p.k), out = [], done = p.k in was.get("done", []), used = []}
	twists = was.get("twists", [])
	if was.is_empty():
		twists = ["dark", "hunt", "move", "exit"]
		twists.shuffle()
		twists = twists.slice(0, 3)
	boss_at = was.get("boss", "hq")
	alarms = was.get("alarms", 0)
	_twist_t = secs() + randf_range(100.0, 160.0)
	for k: String in ORDER:
		var s: Dictionary = sites[k]
		if s.done:
			s.left = 0
			g.map.place_off(k)
		elif k == "jail":
			g.job.captive_at(s.at)
			g.job.uses[-1].site = k
		else:
			g.job.uses.append({pos = s.at, text = SITES[k].use, need = USE_T, k = 0.0, by = null, kind = "site", site = k})
	black = sites.power.done
	g.point = _next()
	g.chief_known = sites.jail.done
	_dusk()

func _force(k: String) -> int:
	return g._n(9.0 if k == "hq" else 4.0 + minf(g.run.heat(), 1.0))

func time() -> float:
	return maxf(NIGHT - secs(), 1.0)

func boss_pos() -> Vector3:
	return g.chief.global_position if g.chief and g.chief.alive else sites[boss_at].at

## 没做的里面离小队最近的；都做了就是指挥官
func _next() -> Vector3:
	var here: Vector3 = g.lead.global_position if g.lead else g.start
	var best := Vector3.INF
	for k: String in ORDER:
		if not sites[k].done and (best == Vector3.INF or sites[k].at.distance_to(here) < best.distance_to(here)):
			best = sites[k].at
	return best if best != Vector3.INF else boss_pos()

# ---------- 每帧 ----------

func tick(dt: float) -> void:
	g.time_left = time()
	_dusk()
	for f: Dictionary in _fuses.duplicate():
		f.t -= dt
		if f.t <= 0.0:
			_fuses.erase(f)
			_boom(f)
	if g.phase == 1:
		_away(dt)
		return
	if secs() >= NIGHT:
		g._finish(false, "天亮了，没能撤出来")
		return
	if g.chief and not g.chief.alive:
		_got_him()
		return
	if g._tick % 16 == 0:
		_garrison()
	if g.alarm >= 0.0:
		_calm()
		if not sites.radio.done:
			g.trickle(dt, 42.0, 2.0)
	_patrol(dt)
	_twist()

## 天色：先黑下来，快天亮时又浅一点
func _dusk() -> void:
	var t := secs()
	dark = clampf(t / DUSK, 0.0, 1.0)
	if NIGHT - t < DAWN:
		dark = lerpf(0.45, 1.0, clampf((NIGHT - t) / DAWN, 0.0, 1.0))
		if not _warned and g.state == Game.State.LIVE:
			_warned = true
			g.tell("天快亮了，只剩两分钟")
			Sfx.ui("round_start", -8.0)
	if _blink > 0.0 and not sites.power.done:
		_blink -= 1.0 / 64.0
		if _blink <= 0.0:
			black = false
			g.tell("来电了")

func eyes() -> Array:
	return g.team_chars(1).map(func(c: Character) -> Vector3: return c.global_position)

func _seen(p: Vector3, l: Array) -> bool:
	return l.any(func(e: Vector3) -> bool: return e.distance_to(p) < 16.0 or g._clear(e + Vector3.UP * 1.6, p + Vector3.UP * 1.5))

func _gap(p: Vector3, l: Array) -> float:
	var d := INF
	for e: Vector3 in l:
		d = minf(d, e.distance_to(p))
	return d

## 守军：小队走近了才上场，站在小队看不见的地方；走远了又没惊动过的撤下去
func _garrison() -> void:
	var l := eyes()
	if l.is_empty():
		return
	for k: String in sites:
		var s: Dictionary = sites[k]
		s.out = s.out.filter(func(c: Character) -> bool: return c.alive)
		var d := _gap(s.at, l)
		if d < NEAR and (s.left > 0 or k == boss_at and g.chief == null) and (k == boss_at or g.alive_foes() < BUSY):
			_post(k, s, l)
		elif d > FAR and g.alarm < 0.0:
			for c: Character in s.out.duplicate():
				if c != g.chief and g.brain[0].jobs.get(c, {}).get("k", "") == "guard" and not _seen(c.global_position, l):
					s.out.erase(c)
					s.left += 1
					g._bench(c)
					c.death_t = 99.0

func _post(k: String, s: Dictionary, l: Array) -> void:
	var spots: Array = g.map.place_holds(s.i).filter(func(q: Dictionary) -> bool: return g.team_chars(0).all(func(c: Character) -> bool: return c.global_position.distance_to(q.pos) > 1.2))
	spots.shuffle()
	var ok := spots.filter(func(q: Dictionary) -> bool: return not _seen(q.pos, l))
	if k == boss_at and g.chief == null:
		if ok.is_empty():
			return
		ok.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _gap(a.pos, l) > _gap(b.pos, l))
		_boss(ok.pop_front(), s)
	if ok.is_empty() and s.left > 0 and _gap(s.at, l) < 34.0 and not spots.is_empty():     # 岗位都在小队眼皮底下：从旁边看不见的地方赶过来
		for p: Vector3 in g.dm_points:
			if p.distance_to(s.at) < 34.0 and _gap(p, l) > 14.0 and not _seen(p, l):
				ok.append(spots[ok.size() % spots.size()].merged({pos = p}, true))
				if ok.size() >= 2:
					break
	for q: Dictionary in ok:
		if s.left <= 0:
			break
		var c := g._foe(q.pos, {k = "guard", spot = q, stay = s.out.is_empty()}, 2 if k == boss_at else (1 if secs() > DUSK else -1))
		if c == null:                         # 场上人满了，过会儿再来
			return
		s.left -= 1
		s.out.append(c)
		_strip(c)
		if not s.has("special") and s.out.size() == 2:      # 每处有一名特殊敌人
			s.special = true
			g.foes.make(c, {"radio": "hunter", "armory": "shield", "jail": "hunter", "power": "shield"}.get(k, "shield"))
			_strip(c)
		elif g.run.hard(2) and s.out.size() == 3 and not s.has("more"):
			s.more = true
			g.foes.make(c, ["hunter", "shield"].pick_random())
			_strip(c)

## 指挥部少几个人：先从还没上场的里扣，不够就让没人看见的撤走
func _thin(n: int) -> void:
	var s: Dictionary = sites.hq
	var l := eyes()
	for i in n:
		if s.left > 0:
			s.left -= 1
			continue
		for c: Character in s.out:
			if c.alive and c != g.chief and not _seen(c.global_position, l):
				s.out.erase(c)
				g._bench(c)
				c.death_t = 99.0
				break

## 军火库没了：护甲和手雷都没得补
func _strip(c: Character) -> void:
	if sites.armory.done and c != g.chief:
		c.armor = 0
		c.helmet = false
		c.nades = []

func _boss(q: Dictionary, s: Dictionary) -> void:
	var c := g._foe(q.pos, {k = "guard", spot = q, stay = true}, 2)
	if c == null:
		return
	g.chief = c
	c.controller.lvl = g.difficulty
	g.foes.make(c, g.run.boss)
	s.out.append(c)

## 一队两人在小队附近走动，免得路上空荡荡；刚打完一仗先让人喘口气
func _patrol(dt: float) -> void:
	_roam -= dt * (1.0 if g.alarm < 0.0 else 0.0)
	if _roam > 0.0 or g.state != Game.State.LIVE or g.alive_foes() > CREW:
		return
	_roam = randf_range(55.0, 80.0) * (0.7 if g.run.hard(4) else 1.0)
	var at := g._target()
	var from := g._entry(at, 40.0)
	var pts := [from]
	var l := g.dm_points.filter(func(p: Vector3) -> bool: return p.distance_to(at) < 38.0 and p.distance_to(from) > 14.0)
	l.shuffle()
	pts.append_array(l.slice(0, 3))
	for i in 2:
		var c := g._foe(from + Vector3(randf_range(-0.8, 0.8), 0, randf_range(-0.8, 0.8)), {k = "patrol", pts = pts, i = 1 % pts.size()})
		if c:
			_strip(c)

# ---------- 警报 ----------

## 甩掉了：追兵散开去搜，警报解除，又可以摸着走
func _calm() -> void:
	var b: ExpBrain = g.brain[0]
	if g.alarm < 12.0 or g.clock - b.seen_t < LOSE or g._queue > 0:
		return
	for c in g.team_chars(0):
		if c.controller is Bot and c.controller.target:
			return
	g.alarm = -1.0
	alarms += 1
	b.alert.clear()
	b.seen_pos = Vector3.INF
	_roam = maxf(_roam, 30.0)
	for c in g.team_chars(0):
		if b.jobs.get(c, {}).get("k", "") == "hunt":
			var l := g.dm_points.filter(func(p: Vector3) -> bool: return p.distance_to(c.global_position) < 35.0)
			l.shuffle()
			b.jobs[c] = {k = "patrol", pts = [c.global_position] + l.slice(0, 3), i = 1 if not l.is_empty() else 0}
			b._kick(c)
	g.tell("他们跟丢了，又没人知道你们在哪")

# ---------- 五处地方 ----------

func did(u: Dictionary) -> void:
	var k: String = u.site
	var at: Vector3 = sites[k].at
	match k:
		"radio", "armory":
			_fuses.append({k = k, t = FUSE, at = at, by = u.by})
			g.things.append(["fuse", at, 0.0, 0])
			g.tell("炸药装好了，%d 秒后炸，离远点" % int(FUSE))
			Sfx.at("bomb_beep", at, 30.0)
		"jail":
			g.job.join_us(u.by)
			_done(k, u.by)
		"power":
			_done(k, u.by)

func _boom(f: Dictionary) -> void:
	g.gear._drop("fuse", f.at)
	g.blast(f.at, f.by, 170.0, 9.0)
	_done(f.k, f.by)

func _done(k: String, by: Character) -> void:
	var s: Dictionary = sites[k]
	s.done = true
	g.map.place_off(k)
	if k == "power":
		black = true
		_blink = 0.0
	if not SITES[k].cut in g.run.cuts:
		g.run.cuts.append(SITES[k].cut)
	match k:
		"radio":
			g._queue = 0
		"armory":
			for c in g.team_chars(0):
				_strip(c)
			if g.chief and g.chief.alive and g.run.boss == "tu":
				g.foes.bare = true
		"jail":
			g.chief_known = true
		"power":
			_thin(2)
	_thin(1)            # 每拔掉一处，指挥部就少一个人
	if k != "jail" and g.alarm < 0.0:
		g.raise_alarm(s.at)
	g.supply(k == "armory", by)
	g.run.owe()
	g.banner.emit(SITES[k].done, SITES[k].gain, 1)
	if Net.host:
		Net.host.ev(["title", SITES[k].done, SITES[k].gain, 1])
	Sfx.ui("round_win", -10.0)
	g.point = _next()
	if n_done() == ORDER.size():
		g.brain[1]._later(g.brain[1]._talker(), "last", "就剩他了，去%s" % SITES.get(boss_at, {name = "指挥部"}).name, 2.0, 5.0)
	keep(k)

## 存一次盘：退出以后从这里接着打
func keep(k: String) -> void:
	g.run.now.town = {done = ORDER.filter(func(q: String) -> bool: return sites[q].done), secs = secs(), at = k, twists = twists.duplicate(), boss = boss_at, alarms = alarms}
	if g.chars.any(func(c: Character) -> bool: return c.team == 1 and c.is_player):
		g.run.save(g.net)

func _got_him() -> void:
	g.set_exit([g.chief.global_position])
	g.raise_alarm(g.chief.global_position)
	_stay = 150.0
	g.open_exit("%s已击毙" % Expedition.BOSSES[g.run.boss].name, "赶到撤离点", _stay)
	g._more = 6.0
	_out_t = 0.0

## 撤离：路上可能被堵
func _away(dt: float) -> void:
	_out_t += dt
	if "exit" in twists and not g.leaving and _out_t > 5.0:
		var l := eyes()
		if _gap(g.exit_pos, l) < 42.0 or _out_t > 22.0:
			twists.erase("exit")
			var was := g.exit_pos
			var ends := g.ways_in().filter(func(p: Vector3) -> bool: return p.distance_to(was) > 25.0)
			var me := g._target()
			ends.sort_custom(func(a: Vector3, b: Vector3) -> bool: return g._way(me, a) < g._way(me, b))
			if not ends.is_empty():
				g.exit_pos = ends[0]
				g.exit_t = 8.0
				g._rings = [[g.exit_pos, ExpGame.EXIT_R, UiKit.GOOD]]
				_stay += 40.0
				for i in g._n(3.0):
					g._foe(was + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5)), {k = "hunt", at = Vector3.INF})
				g.tell("撤离点被堵了，改去%s" % g.brain[1]._place(g.exit_pos).strip_edges())
				g.brain[1]._later(g.brain[1]._talker(), "leave", "那边有人堵着，换个地方走", 0.6, 5.0)
	_stay -= dt
	g.time_left = maxf(_stay, 0.0)
	g.pull_out(dt, 15.0 if sites.radio.done else 12.0, 3.0)

# ---------- 意外 ----------

func _twist() -> void:
	if secs() < _twist_t or g.state != Game.State.LIVE:
		return
	var l := twists.filter(func(k: String) -> bool: return k != "exit" and _can(k))
	if l.is_empty():
		_twist_t = secs() + 15.0
		return
	var k: String = l.pick_random()
	twists.erase(k)
	_twist_t = secs() + randf_range(110.0, 170.0)
	match k:
		"dark":
			black = true
			_blink = 75.0
			g.tell("镇上突然停电了，趁黑走")
			Sfx.ui("round_start", -10.0)
		"hunt":
			var from := g._entry(g._target(), 42.0)
			for i in g._n(4.0):
				var c := g._foe(from + Vector3(randf_range(-1.2, 1.2), 0, randf_range(-1.2, 1.2)), {k = "patrol", pts = [from] + g.dm_points.filter(func(p: Vector3) -> bool: return p.distance_to(g._target()) < 25.0).slice(0, 5), i = 1})
				if c:
					_strip(c)
			g.tell("搜索队出来了，正往你们这边来")
		"move":
			var to: Array = ORDER.filter(func(q: String) -> bool: return sites[q].done)
			boss_at = to[-1]
			sites[boss_at].left = _force("") + (0 if sites.power.done else 1)
			sites.hq.left = mini(sites.hq.left, 2)
			sites[boss_at].erase("special")
			var name_: String = Expedition.BOSSES[g.run.boss].name
			g.tell("%s离开指挥部，去了%s" % [name_, SITES[boss_at].name] if g.chief_known else "%s离开指挥部，去看被你们毁掉的地方了" % name_)

func _can(k: String) -> bool:
	match k:
		"dark":
			return not sites.power.done and dark > 0.4
		"hunt":
			return g.alarm < 0.0 and g.alive_foes() < 8
		"move":                              # 他还没露面，而且去的地方离小队远，看不见他凭空出现
			return g.chief == null and n_done() > 0 and _gap(sites.hq.at, eyes()) > 45.0 and _gap(sites[ORDER.filter(func(q: String) -> bool: return sites[q].done)[-1]].at, eyes()) > 45.0
	return true

# ---------- 给界面 ----------

## [名字, 位置, 0 没做 1 做完了 2 炸药点着了, 还剩几秒]
func show() -> Array:
	var out := []
	for k: String in ORDER:
		var f := _fuses.filter(func(q: Dictionary) -> bool: return q.k == k)
		out.append([k, sites[k].at, 1 if sites[k].done else (2 if not f.is_empty() else 0), ceilf(f[0].t) if not f.is_empty() else 0.0])
	out.append(["hq", sites[boss_at].at if g.chief_known else sites.hq.at, 1 if g.phase == 1 else 0, 0.0])
	return out
