class_name WarBrain
extends TeamBrain
## 大战役里一边的指挥官：六个班各派去哪块阵地、守还是攻、什么时候一起上。
## 机器人每次来问 task(c)。蓝方一班由玩家带着，玩家不在或叫了自由行动时才归这里管。


class Squad:
	var id := 0
	var name := ""
	var kind := ""
	var men: Array[Character] = []
	var sec := 0                      # 要去的阵地
	var via := 0                      # 从哪块自己的阵地出发
	var k := "hold"                   # hold 守 / attack 攻 / cover 掩护别人进攻
	var going := false                # 进攻：人齐了，上
	var t := 0.0                      # 这个命令什么时候下的
	var go_t := 0.0
	var seen := Vector3.INF           # 最近看到敌人在哪
	var seen_t := -99.0


var war: WarGame
var squads: Array[Squad] = []
var goal := -1                    # 正在打哪块
var _goal_t := 0.0
var _tired := {}                  # 打了很久没拿下的阵地 -> 歇到什么时候
var _lost := {}                   # 丢掉的阵地 -> 什么时候丢的
var _plan_t := 0.0
var _back_t := 0.0                # 下一次反扑最早什么时候
var _where := {}                  # 人 -> {sec, k, s} 占着的位置
var _say_t := -99.0


func add_squad(i: int, n: String, kind: String) -> void:
	var q := Squad.new()
	q.id = i
	q.name = n
	q.kind = kind
	squads.append(q)


func new_round() -> void:
	live_t = 99.0                     # 一开始就拿着枪
	order = {}


func _s(i: int) -> WarGame.Sector:
	return war.sectors[i]


## 开战时站在哪里
func deploy() -> void:
	if team == WarGame.BLUE:
		for q in squads:
			q.sec = WarGame.CAMP
			q.via = WarGame.CAMP
	else:
		for i in squads.size():       # 三道战壕各一个半班，后面街口留人
			squads[i].sec = [7, 9, 8, 8, 5, 5][i]
			squads[i].via = squads[i].sec
	for q in squads:
		var s := _s(q.sec)
		var l := s.open.duplicate()
		l.shuffle()
		if team == WarGame.BLUE:      # 一班的人站在一起，离旗最近
			var c := s.pos + Vector3((q.id - 2.5) * 11.0, 0, 0)
			l.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.pos.distance_to(c) < b.pos.distance_to(c))
		var i := 0
		for c in q.men:
			var p: Vector3 = l[i % l.size()].pos
			if team == WarGame.RED:
				var t := _claim(c, q.sec, "hold")
				if not t.is_empty():
					p = t.pos
			war.enlist(c, p, p + (Vector3.BACK if team == WarGame.RED else Vector3.FORWARD) * 20.0)
			i += 1
	_plan()


func _led(q: Squad) -> bool:
	return q.id == 0 and war.player != null and war.player.team == team and war.player.alive and order.get("kind", "follow") != "free"


## 玩家下的命令
func lead(who: Character, kind: String, at: Vector3) -> void:
	var l: Array[Character] = []
	for c in squads[0].men:
		if c != who and c.alive:
			l.append(c)
	if l.is_empty():
		return
	order = {kind = kind, who = who, pos = at, at = {}, yaw = {}, until = war.clock + 12.0}
	var i := 0
	for c in l:
		leave_spot(c)
		c.controller.force_move()
		if kind == "hold":
			order.at[c] = c.global_position
			order.yaw[c] = c.yaw
		elif kind == "go":            # 各自在那附近找地方架枪，没有就围一圈
			var a := i * TAU / l.size()
			order.at[c] = _near_post(at, 9.0, order.at.values().map(func(p: Vector3) -> Vector3: return p), who.global_position)
			if order.at[c] == Vector3.INF:
				order.at[c] = NavigationServer3D.map_get_closest_point(war.get_world_3d().navigation_map, at + Vector3(cos(a), 0, sin(a)) * 2.4)
			order.yaw[c] = atan2(-(at - who.global_position).x, -(at - who.global_position).z)
		i += 1
	var o := _nearest(l, who.global_position)
	war.say_radio(o, {"follow": ["收到，跟上你", "来了"], "go": ["收到，马上过去", "明白，出发"], "fire": ["压制！压制！", "火力掩护！"], "hold": ["原地守住", "收到，架好了"], "free": ["明白，自由行动"]}[kind].pick_random())
	Voice.mate(o, "go" if kind == "go" else "roger")


func _near_post(at: Vector3, r: float, used: Array, from: Vector3) -> Vector3:
	var best := Vector3.INF
	var bs := INF
	var z := war.area_at(at)
	if z == 255:
		return best
	for k in 2:
		for s: Dictionary in _s(z).posts[k]:
			var d: float = s.pos.distance_to(at)
			if d < r and (s.look - s.pos).dot(at - from) > 0.0 and d < bs and not used.any(func(p: Vector3) -> bool: return p.distance_to(s.pos) < 1.6):
				bs = d
				best = s.pos
	return best


# ---------- 听到的、看到的 ----------

func report(e: Character, by: Character = null) -> void:
	if by == null or by.squad < 0:
		return
	var q := squads[by.squad]
	q.seen = e.global_position
	if q.id == 0 and war.player and war.player.team == team and war.clock - q.seen_t > 14.0 and not by.is_player and by.global_position.distance_to(war.player.global_position) < 45.0:
		var z := war.area_at(e.global_position)
		var d := e.global_position - war.player.global_position
		_later(by, "see", "%s有人，%d 米" % [_s(z).name if z < 255 else _dir(d), roundi(d.length() / 5.0) * 5], 0.1, 9.0)
	q.seen_t = war.clock


static func _dir(d: Vector3) -> String:
	return ["北边", "东北", "东边", "东南", "南边", "西南", "西边", "西北"][posmod(roundi(atan2(d.x, -d.z) / (TAU / 8.0)), 8)]


func heard(_p: Vector3, _src: Character) -> void:
	pass


func on_defuse(_by: Character) -> void:
	pass


func on_ally_down(c: Character) -> void:
	if c.squad == 0 and war.player and war.player.team == team and war.player.alive and c != war.player:
		var l: Array[Character] = []
		for o in squads[0].men:
			if o.alive and not o.is_player:
				l.append(o)
		if not l.is_empty():
			_later(_nearest(l, c.global_position), "lost", "%s倒了！" % c.display_name, 0.8, 7.0)


func on_enemy_down(by: Character) -> void:
	if by and by.squad == 0 and not by.is_player and randf() < 0.3:
		_later(by, "kill", ["放倒一个", "解决了", "倒了一个"].pick_random(), 0.4, 12.0)


func _aloud(c: Character, kind: String, text: String) -> void:
	if war.player and c.team == war.player.team:
		Voice.mate(c, kind, text)


func on_flip(s: WarGame.Sector, t: int) -> void:
	if t != team:
		if war.clock > _back_t:       # 隔一阵才反扑一次，不是丢一块抢一块
			_lost[s.id] = war.clock
			_back_t = war.clock + 100.0
	else:
		_lost.erase(s.id)
	_tired.erase(s.id)
	if s.id == goal:
		goal = -1
	for q in squads:
		if q.sec == s.id:
			for c in q.men:
				leave_spot(c)
			if t == team:                 # 刚拿下的先守一会儿
				q.k = "hold"
				q.t = war.clock + 15.0
				q.going = false
	_plan_t = 0.0


# ---------- 指挥 ----------

func tick(dt: float) -> void:
	_speak()
	_plan_t -= dt
	if _plan_t <= 0.0:
		_plan_t = 3.0
		_plan()
	if order.get("kind", "") == "fire" and war.clock > order.until:
		order = {kind = "follow", who = order.who}


func up(q: Squad) -> int:
	var n := 0
	for c in q.men:
		if c.alive:
			n += 1
	return n


func _give(q: Squad, k: String, sec: int, via := -1) -> void:
	if q.k == k and q.sec == sec and (via < 0 or q.via == via):
		return
	if q.sec != sec or q.k != k:
		for c in q.men:
			leave_spot(c)
	q.k = k
	q.sec = sec
	q.via = via if via >= 0 else sec
	q.t = war.clock
	q.going = false


func _plan() -> void:
	var front: Array[WarGame.Sector] = []
	var aims: Array[WarGame.Sector] = []
	for s in war.sectors:
		if s.own == team and war.is_front(s):
			front.append(s)
		elif war.can_take(s, team):
			aims.append(s)
	var free: Array[Squad] = []
	for q in squads:
		if not _led(q):
			free.append(q)
	if free.is_empty() or front.is_empty():
		return
	if team == WarGame.BLUE:
		_plan_attack(front, aims, free)
	else:
		_plan_defend(front, aims, free)
	for q in free:
		_step(q)


## 进攻方：一处主攻、一处牵制；有阵地被反扑就派一个班回去
func _plan_attack(front: Array[WarGame.Sector], aims: Array[WarGame.Sector], free: Array[Squad]) -> void:
	if goal >= 0 and (not war.can_take(_s(goal), team) or war.clock - _goal_t > 110.0 and _s(goal).cap < 0.2):
		if war.can_take(_s(goal), team):
			_tired[goal] = war.clock + 70.0      # 啃不动，换一边
		goal = -1
	if goal < 0:
		goal = _pick(aims)
		_goal_t = war.clock
		if goal >= 0 and war.player and war.player.team == team and war.clock > 6.0:
			war._news("主攻方向：%s" % _s(goal).name, team)
	var rest := free.duplicate()
	for s in front:                       # 被反扑的
		if s.cap > 0.05 or s.n[1 - team] > 1:
			var q := _closest(rest, s.pos, ["eng", "assault", "scout"])
			if q and rest.size() > 2:
				_give(q, "hold", s.id)
				rest.erase(q)
	if goal < 0:
		for q: Squad in rest:
			_give(q, "hold", front[q.id % front.size()].id)
		return
	var from := front.filter(func(s: WarGame.Sector) -> bool: return goal in s.adj)
	from.sort_custom(func(a: WarGame.Sector, b: WarGame.Sector) -> bool: return a.lane == _s(goal).lane and b.lane != _s(goal).lane)
	var second := -1
	for s in aims:
		if s.id != goal and s.id != WarGame.HQ and (second < 0 or _weight(s) > _weight(_s(second))):
			second = s.id
	for q: Squad in rest:
		if q.k == "hold" and q.t > war.clock:      # 刚拿下的地方还得站稳
			continue
		match q.kind:
			"mg", "scout":
				_give(q, "cover", goal, from[0].id)
			"eng":
				if second >= 0:
					_give(q, "attack", second, _side(front, second))
				else:
					_give(q, "attack", goal, from[from.size() - 1].id)
			_:
				_give(q, "attack", goal, from[(1 if q.id == 5 else 0) % from.size()].id)


func _side(front: Array[WarGame.Sector], to: int) -> int:
	for s in front:
		if to in s.adj and s.lane == _s(to).lane:
			return s.id
	for s in front:
		if to in s.adj:
			return s.id
	return front[0].id


## 一块阵地值不值得打：守的人少、同一路上已经站稳、快占下来了
func _weight(s: WarGame.Sector) -> float:
	return -float(s.near[1 - team]) + s.cap * 12.0 - (30.0 if _tired.get(s.id, 0.0) > war.clock else 0.0) + (4.0 if s.id == WarGame.HQ else 0.0) - s.row * 1.5


func _pick(aims: Array[WarGame.Sector]) -> int:
	var best := -1
	var bs := -INF
	for s in aims:
		var v := _weight(s) + randf() * 6.0
		if v > bs:
			bs = v
			best = s.id
	return best


## 防守方：哪里压力大往哪里派，留一两个班反扑刚丢的地方
func _plan_defend(front: Array[WarGame.Sector], aims: Array[WarGame.Sector], free: Array[Squad]) -> void:
	var rest := free.duplicate()
	var back := -1
	for s in aims:
		var t: float = war.clock - _lost.get(s.id, -999.0)
		if t > 12.0 and t < 80.0 and s.near[1 - team] < 22 and (back < 0 or _lost[s.id] > _lost[back]):
			back = s.id
	if back >= 0 and front.size() < 5:
		for i in 2:
			var q := _closest(rest, _s(back).pos, ["assault", "eng"])
			if q:
				_give(q, "attack", back, _side(front, back))
				rest.erase(q)
	var need := {}
	for s in front:
		need[s.id] = 1.0 + s.near[1 - team] * 0.22 + s.cap * 4.0 + (1.0 if s.id == WarGame.HQ else 0.0)
	var got := {}
	rest.sort_custom(func(a: Squad, b: Squad) -> bool: return (a.k == "hold" and need.has(a.sec)) and not (b.k == "hold" and need.has(b.sec)))
	for q: Squad in rest:
		var best := front[0].id
		var bs := -INF
		for s in front:
			var v: float = need[s.id] / (1.0 + got.get(s.id, 0)) - _mid(q).distance_to(s.pos) * 0.008 + (0.55 if q.sec == s.id and q.k == "hold" else 0.0)
			if v > bs:
				bs = v
				best = s.id
		got[best] = got.get(best, 0) + 1
		_give(q, "hold", best)


func _mid(q: Squad) -> Vector3:
	var p := Vector3.ZERO
	var n := 0
	for c in q.men:
		if c.alive:
			p += c.global_position
			n += 1
	return p / n if n > 0 else _s(q.sec).pos


func _closest(l: Array, p: Vector3, kinds: Array) -> Squad:
	var best: Squad = null
	var bs := INF
	for q: Squad in l:
		var v := _mid(q).distance_to(p) + kinds.find(q.kind) * 12.0
		if q.kind in kinds and up(q) > 2 and v < bs:
			bs = v
			best = q
	return best


## 进攻的班：先在出发的阵地集合，人差不多了一起上；打剩没几个就退回来等援兵
func _step(q: Squad) -> void:
	if q.k != "attack":
		return
	var n := up(q)
	if not q.going:
		var near := 0
		var at := _s(q.via)
		for c in q.men:
			if c.alive and (c.global_position.distance_to(at.pos) < 30.0 or war.area_at(c.global_position) in [q.via, q.sec]):
				near += 1
		var wait := war.clock - q.t
		if near >= maxi(3, ceili(q.men.size() * 0.7)) and wait > 8.0 or near >= 3 and wait > 36.0:
			q.going = true
			q.go_t = war.clock
			_screen(q)
	elif n <= ceili(q.men.size() * 0.3) and _s(q.sec).cap < 0.3 and war.clock - q.go_t > 10.0:
		q.going = false
		q.t = war.clock


## 冲锋前先往半路上扔两颗烟
func _screen(q: Squad) -> void:
	if q.id % 2 == 0 and q.id != 0:
		return
	var n := 0
	for c in q.men:
		var b := c.controller as WarBot
		if n < 2 and c.alive and b and b.target == null and b.job.is_empty():
			var to := _s(q.sec).pos - c.global_position
			if to.length() < 20.0:
				continue
			if not "smoke" in c.nades:
				c.nades.append("smoke")
			if b._try_nade(["smoke"], c.global_position + to.limit_length(24.0) + to.cross(Vector3.UP).normalized() * (4.0 if n else -4.0)):
				n += 1


# ---------- 每个人 ----------

func leave_spot(c: Character) -> void:
	if _where.has(c):
		var w: Dictionary = _where[c]
		if w.s.by == c:
			w.s.by = null
		_where.erase(c)


## 占一个位置。how：hold 朝敌人来的方向架枪；yard 待在场子里（占领、集合）
func _claim(c: Character, sec: int, how: String) -> Dictionary:
	var w: Dictionary = _where.get(c, {})
	if not w.is_empty() and w.sec == sec and w.how == how:
		return w.s
	leave_spot(c)
	var s := _s(sec)
	var me := c.global_position
	var best := {}
	var bs := INF
	var foe := _foe_dir(s)
	var lists := []
	if how == "fore":
		lists = [s.fore]
	elif how == "hold":
		lists = [s.posts[0 if foe.z < 0.0 else 1]]
	else:
		lists = [s.posts[0 if foe.z < 0.0 else 1], s.open]
	for l: Array in lists:
		for o: Dictionary in l:
			if o.by != null and o.by != c and is_instance_valid(o.by) and o.by.alive:
				continue
			if how == "yard" and not s.yard.has_point(Vector2(o.pos.x, o.pos.z)):
				continue
			var v: float = o.pos.distance_to(me) * 0.25 + randf() * 9.0 - (o.pos - s.pos).dot(foe) * (0.25 if how == "hold" else 0.0)
			if v < bs:
				bs = v
				best = o
		if not best.is_empty():
			break
	if best.is_empty():
		best = s.open.pick_random()
	best.by = c
	if not best.has("look"):
		best.look = best.pos + foe * 20.0 + Vector3.UP * 1.2
	_where[c] = {sec = sec, how = how, s = best}
	return best


## 敌人从哪个方向来
func _foe_dir(s: WarGame.Sector) -> Vector3:
	var d := Vector3.ZERO
	for i in s.adj:
		if _s(i).own != team:
			d += (_s(i).pos - s.pos).normalized()
	d.y = 0
	if d.length() < 0.2:
		d = Vector3.FORWARD if team == WarGame.BLUE else Vector3.BACK
	return d.normalized()


func task(c: Character) -> Dictionary:
	var q := squads[c.squad]
	if _led(q):
		return _led_task(c)
	if q.k == "hold":
		return {k = "hold", spot = _claim(c, q.sec, "hold"), run = true}
	if (q.k == "cover" or not q.going) and q.via == WarGame.CAMP and _s(q.sec).row == 3:      # 从营地出发：先进自己那道战壕
		return {k = "hold", spot = _claim(c, q.sec, "fore"), run = true}
	if q.k == "cover" or not q.going:
		return {k = "hold", spot = _claim(c, q.via, "hold"), run = true}
	return {k = "go", spot = _claim(c, q.sec, "yard"), run = true}


func _led_task(c: Character) -> Dictionary:
	var kind: String = order.get("kind", "follow")
	if kind in ["go", "hold"] and order.at.has(c):
		var p: Vector3 = order.at[c]
		return {k = "hold", spot = {pos = p, look = p + Basis(Vector3.UP, order.yaw[c]) * Vector3(0, 1.2, -12)}}
	if kind == "fire":
		return {k = "fire", at = order.pos}
	return {k = "follow", who = war.player}


## 正往前冲的人轮流动：一半人跑，一半人开枪
func my_turn(c: Character) -> bool:
	var q := squads[c.squad]
	return not _led(q) and q.k == "attack" and q.going and (int(war.clock / 3.5) + c.bot_index) % 2 == 0


## 离得近、朝着敌人的架枪位置
func cover_near(c: Character, foe: Vector3, r: float) -> Dictionary:
	var z := war.area_at(c.global_position)
	if z == 255:
		return {}
	var s := _s(z)
	var me := c.global_position
	var to := (foe - me).normalized()
	var best := {}
	var bs := r
	for o: Dictionary in s.posts[0 if to.z < 0.0 else 1]:
		var d: float = o.pos.distance_to(me)
		if d < bs and (o.by == null or o.by == c or not o.by.alive) and (o.look - o.pos).normalized().dot(to) > 0.5:
			bs = d
			best = o
	return best
