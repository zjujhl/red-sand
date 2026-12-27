class_name ExpGear
extends RefCounted
## 远征的主动道具：迫击炮、无人机、诱饵、遥控炸药、同步开火。每关有次数，每个人用自己的。

const NEXT := 0.7               # 同一样道具连按两下，第二下不算
const SYNC_T := 12.0
const DECOY_T := 9.0

var g: ExpGame
var bags := {}                   # 角色编号 -> {道具 -> 还剩几次}
var left: Dictionary:            # 队长的那一份
	get: return bags.get(g.lead.cid, {})
var rounds: Array = []           # 飞在路上的炮弹 [剩余秒数, 落点, 谁叫的]
var charges: Array = []          # 放好的炸药 {pos, by}
var decoys: Array = []           # {pos, t, by}
var marks: Array = []            # 同步开火标出的敌人
var mark_t := 0.0
var mark_by: Character
var _auto_t := 3.0

func _init(game: ExpGame) -> void:
	g = game

## 开局每个真人发一份；没有真人时（自动测试）记在队长头上
func fill() -> void:
	hand(g.lead)
	for c in g.team_chars(1, false):
		if c.is_player:
			hand(c)

func hand(c: Character) -> void:
	if bags.has(c.cid):                  # 掉线回来的人接着用剩下的
		return
	bags[c.cid] = {}
	for t: String in Expedition.TOOLS:
		if g.owns(c, t):
			bags[c.cid][t] = Expedition.PERKS[t].uses + int(g.set_n(c, "trap") >= 2)

## 局内新挑到的强化：道具发一份，火攻补两颗燃烧弹
func more(c: Character) -> void:
	for t: String in (Expedition.TOOLS if c.is_player or c == g.lead else []):
		if g.owns(c, t) and not bags.get_or_add(c.cid, {}).has(t):
			bags[c.cid][t] = Expedition.PERKS[t].uses + int(g.set_n(c, "trap") >= 2)
	if g.owns(c, "fire") and not c.has_meta("fire_set"):
		c.set_meta("fire_set", true)
		c.nades.append_array(["inc", "inc"])

func use(c: Character, i: int) -> void:
	if i < 0 or i >= Expedition.TOOLS.size() or g.state != Game.State.LIVE:
		return
	var id: String = Expedition.TOOLS[i]
	if g.clock < c.get_meta("tool_" + id, 0.0):
		return
	if id == "charge" and charges.any(_mine.bind(c)):
		_blow(c)
		return
	var bag: Dictionary = bags.get(c.cid, {})
	if bag.get(id, 0) <= 0:
		g.tell("%s用完了" % Expedition.PERKS[id].name if bag.has(id) else "没有可用的道具", c)
		return
	if call("_" + id, c):
		bag[id] -= 1
		c.set_meta("tool_" + id, g.clock + NEXT)

func _mortar(c: Character) -> bool:
	return mortar_at(c, g._aim_floor(c))

func mortar_at(c: Character, p: Vector3) -> bool:
	if p == Vector3.INF or not g._world_ray(p + Vector3.UP * 40.0, p + Vector3.UP * 0.5).is_empty() or g.map.is_roofed(int(p.x / GameMap.CELL), int(p.z / GameMap.CELL)):
		g.tell("那里有遮挡，炮弹打不进去", c)
		return false
	g.say_radio(c, "请求炮火，%s" % g.brain[1]._place(p).strip_edges())
	for i in 6:
		var a := randf() * TAU
		rounds.append([3.0 + i * 0.35, p + Vector3(cos(a), 0, sin(a)) * sqrt(randf()) * 4.5, c])
	return true

func _drone(c: Character) -> bool:
	var ids := []
	for e in g.team_chars(0):
		if e.global_position.distance_to(c.global_position) < 60.0:
			ids.append(e.cid)
			g.spotted[e] = g.clock + 10.0
			if e == g.chief:
				g.chief_known = true
	if ids.is_empty():                       # 白飞一趟不算次数
		g.tell("附近没有敌人，无人机先收回来了")
		return false
	g.xs.scan(ids, 10.0)
	g.tell("附近有 %d 个敌人" % ids.size())
	return true

func _decoy(c: Character) -> bool:
	var p := g._aim_floor(c)
	if p == Vector3.INF:
		g.tell("那里放不了", c)
		return false
	decoys.append({pos = p, t = DECOY_T, by = c, next = 0.6})
	g.things.append(["decoy", p, 0.0, 0])
	g.brain[0].lure(p, DECOY_T)
	return true

func _charge(c: Character) -> bool:
	var p := g._aim_floor(c)
	if p == Vector3.INF or p.distance_to(c.global_position) > 3.5:
		p = g.floor_at(c.global_position + Vector3.UP * 0.3)
	charges.append({pos = p, by = c})
	g.things.append(["charge", p, c.yaw, c.cid])
	Sfx.at("nade_bounce", p, 12.0, -4.0)
	g.tell("放好了，再按一次 [%s] 引爆" % Settings.key("tool_charge") if c == g.player else "放好了，再按一次引爆", c)
	return true

## 自己放的，或者放的人已经倒下
func _mine(q: Dictionary, c: Character) -> bool:
	return q.by == c or not q.by.alive

func _blow(c: Character) -> void:
	c.set_meta("tool_charge", g.clock + 0.4)
	for q: Dictionary in charges.duplicate():
		if _mine(q, c):
			charges.erase(q)
			_drop("charge", q.pos)
			g.blast(q.pos, c, 260.0, 8.0)

func _drop(kind: String, p: Vector3) -> void:
	for t: Array in g.things.duplicate():
		if t[0] == kind and t[1] == p:
			g.things.erase(t)

## 标出看得见的敌人：队员里有人能打到才算
func _sync(c: Character) -> bool:
	if g.team_chars(1).all(func(b: Character) -> bool: return b.is_player):
		g.tell("身边没有能同时开枪的队员", c)
		return false
	var l := []
	for e in g.team_chars(0):
		var d := (e.chest_pos() - c.eye()).normalized().dot(c.aim_dir())
		if d > 0.5 and (g.visible_between(c.eye(), e.chest_pos()) or not _shooter(e, []).is_empty()):
			l.append([d - c.global_position.distance_to(e.global_position) * 0.004, e])
	if l.is_empty():
		g.tell("没看到敌人，靠近一点再标", c)
		return false
	l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	marks = l.slice(0, 3).map(func(q: Array) -> Character: return q[1])
	mark_by = c
	mark_t = SYNC_T
	g.xs.scan(marks.map(func(e: Character) -> int: return e.cid), SYNC_T)
	g.say_radio(c, "各瞄一个，等我开枪")
	return true

## 能打到这个敌人的机器人队员
func _shooter(e: Character, busy: Array) -> Array:
	var out := []
	for b in g.team_chars(1):
		if not b.is_player and not b in busy and b.global_position.distance_to(e.global_position) < 55.0 and b.weapons.any(func(w: Weapons.Inst) -> bool: return w and w.id != "knife" and w.ammo > 0) and g.visible_between(b.eye(), e.chest_pos()):
			out.append(b)
	return out

func syncing() -> bool:
	return mark_t > 0.0

## 有人开枪了：标着的敌人同时挨枪
func shot(by: Character) -> void:
	if mark_t <= 0.0 or by.team != 1:
		return
	mark_t = 0.0
	var busy := []
	for e: Character in marks:
		if not e.alive:
			continue
		var l := _shooter(e, busy)
		if l.is_empty():
			continue
		var b: Character = l[0]
		busy.append(b)
		if b.inst() == null or b.cur == "knife":
			b.select_best(true)
		var to: Vector3 = e.chest_pos() - b.eye()
		b.yaw = atan2(-to.x, -to.z)
		b.cmd.yaw = b.yaw
		b.inst().ammo = maxi(0, b.inst().ammo - 1)
		b._show_fire(b.cur)
		Sfx.at(Weapons.d(b.cur).snd, b.eye(), 40.0 if g.hushed(b) else 130.0, -13.0 if g.hushed(b) else 2.0)
		g._fx("tracer", [b.model.muzzle_world(), e.chest_pos()])
		g.damage(e, b, 400, b.cur, 0, to.normalized())
	marks.clear()
	g.xs.scan([], 0.0)

func tick(dt: float) -> void:
	for r: Array in rounds.duplicate():
		r[0] -= dt
		if r[0] <= 0.0:
			rounds.erase(r)
			g.blast(r[1], r[2])
	mark_t = maxf(0.0, mark_t - dt)
	for d: Dictionary in decoys.duplicate():
		d.t -= dt
		d.next -= dt
		if d.next <= 0.0:
			d.next = [0.1, 0.1, 0.1, 0.9].pick_random()
			Sfx.at(Weapons.d("k47").snd, d.pos + Vector3.UP * 0.5, 90.0, -3.0, 0.03)
		if d.t <= 0.0:
			decoys.erase(d)
			_drop("decoy", d.pos)
	if g.people().is_empty() and not g.chars.any(func(c: Character) -> bool: return c.team == 1 and c.is_player):
		_auto(dt)

## 没有真人时（自动测试）机器人自己用，免得难度测不准
func _auto(dt: float) -> void:
	_auto_t -= dt
	var l := g.team_chars(1)
	if _auto_t > 0.0 or l.is_empty():
		return
	_auto_t = 2.0
	var c: Character = l[0]
	if left.get("drone", 0) > 0 and g.secs > 12.0 and g.team_chars(0).any(func(e: Character) -> bool: return e.global_position.distance_to(c.global_position) < 50.0) and randf() < 0.3:
		use(c, Expedition.TOOLS.find("drone"))
		return
	if left.get("mortar", 0) > 0:
		for r: Dictionary in g.brain[1].info:
			if r.c.alive and c.global_position.distance_to(r.pos) > 14.0 and g.team_chars(0).filter(func(e: Character) -> bool: return e.global_position.distance_to(r.pos) < 6.0).size() >= 2 and mortar_at(c, g.floor_at(r.pos)):
				left.mortar -= 1
				return
