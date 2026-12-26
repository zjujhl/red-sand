class_name TeamBrain
extends RefCounted
## 队伍层面的战术：T 选点、集结、推进、转点；CT 分防、回防、指派拆包。

var game: Game
var team := 0
var site := 0
var go := false
var plan := {}          # Character -> {route, zone, spot}
var staged := {}
var contact := [0.0, 0.0, 0.0]   # 各区最近敌情热度
var defuser: Character
var fetcher: Character
var live_t := 0.0
var _wait := 0.0
var _think := 0.0
var _last_site := -1
var _rotated := false
var _rot_t := 0.0       # 上次转点的时刻：被假动作骗走后还能再转回来
var _probe := false       # 开局先分散控图，再集合
var _down := 0
var steps := {}         # 听到的脚步/枪声来源 {pos, t}
var order := {}         # 玩家指令 {kind:"follow/site/hold", t}
var info := []          # 敌人最近位置 {c, pos, t}
var escort: Character   # 真人带包：机器人跟着他，由他决定打哪边
var _escort_from := Vector3.INF
var _escort_t := 0.0
var _solo := false      # 带包的真人没动，或下过别的指令：不再自动跟随
var phase := ""         # 炸药包安放后，防守方："rally" 集结 / "go" 一起进点 / "save" 保枪
var _phase_t := 0.0
var rally := {}         # 回防时各自的等待位置：从自己来的方向，包点里看不见的最后一处
var fall := [-99.0, -99.0]   # 防守方：某个点顶不住，先退到外面等人，直到这个时刻
var post := {}          # 炸药包安放后，进攻方各自的守位
var defuse_heard := -99.0   # 进攻方听到有人在拆
var _say_q := []        # 待说的话 {t, c, text, dead}
var _said := {}         # 类别 -> 上次说的时间
var _last_say := -99.0
var _bomb_seen := false

func new_round() -> void:
	go = false
	staged.clear()
	plan.clear()
	contact = [0.0, 0.0, 0.0]
	defuser = null
	fetcher = null
	live_t = 0.0
	_rotated = false
	_rot_t = 0.0
	info.clear()
	steps.clear()
	order = {}
	_probe = false
	_down = 0
	escort = null
	_solo = false
	phase = ""
	post = {}
	rally.clear()
	fall = [-99.0, -99.0]
	defuse_heard = -99.0
	_say_q.clear()
	_said.clear()
	_last_say = -99.0
	_bomb_seen = false
	_wait = randf_range(30.0, 58.0)
	var tempo := randf()
	if tempo < 0.10:
		_wait = 0.0          # 快攻
	elif tempo < 0.28:
		_wait = randf_range(14.0, 26.0)
	if team == 0:
		site = randi() % 2
		if site == _last_site and randf() < 0.45:
			site = 1 - site
		_last_site = site
		_assign_t()
	else:
		_assign_ct()
	_brief()

## 计划变了：让机器人马上重新找路
func _kick(c: Character, restart := false) -> void:
	var b := c.controller as Bot
	if b:
		if restart:
			b.route_i = 0
		b.force_move()

func _bots() -> Array[Character]:
	return game.team_chars(team).filter(func(c: Character) -> bool: return not c.is_player)

func _assign_t() -> void:
	var routes := game.map.routes(site)
	var other := game.map.routes(1 - site)
	var main := randi() % routes.size()
	var i := 0
	for c in _bots():
		var r: Array
		if c.has_bomb or i < 2:
			r = routes[main]
		elif i == 4 and randf() < 0.3:
			r = other.pick_random()   # 牵制
		else:
			r = routes[(main + (1 if randf() < 0.55 else 0)) % routes.size()]
		var z := site if not r in other else 1 - site
		plan[c] = {route = r, zone = z, stage = stage_point(r, z)}
		i += 1
	# 慢打：开局有两人先去另一侧探路、制造动静，之后再归队
	if _wait > 24.0 and randf() < 0.65:
		_probe = true
		var k := 0
		for c in _bots():
			if c.has_bomb or k >= 2:
				continue
			k += 1
			var r: Array = other.pick_random()
			plan[c] = {route = r, zone = 1 - site, stage = stage_point(r, 1 - site), probe = true}

func _assign_ct() -> void:
	var zones := [0, 1, 2, 0, 1, 2, 0, 1, 0, 1]
	if randf() < 0.6:
		var x := randi() % 2      # 三人重防一个点
		zones = [x, 1 - x, x, 1 - x, x, 2, 2, 0, 1, 0]
	var i := 0
	# 真人玩家占一个位置，机器人补其他点
	for c in _bots():
		plan[c] = {zone = zones[i % zones.size()], spot = {}}
		i += 1

static var _stage_cache := {}

## 进攻集结点：沿路线走到最后一个“所有守位都看不见”的位置
func stage_point(route: Array, z: int) -> Vector3:
	var key := "%d/%s" % [z, str(route)]
	if _stage_cache.has(key):
		return _stage_cache[key]
	var nav := game.get_world_3d().navigation_map
	var pts := PackedVector3Array()
	var from: Vector3 = game.map.spawns(0)[0]
	for r: Vector3 in route:
		var seg := NavigationServer3D.map_get_path(nav, from, r, true)
		for i in range(1, seg.size()):
			var n := maxi(1, int(seg[i - 1].distance_to(seg[i]) / 1.5))
			for k in n:
				pts.append(seg[i - 1].lerp(seg[i], float(k + 1) / n))
		from = r
	var spots := game.map.hold_spots(z)
	var best := route[0] as Vector3
	for p in pts:
		var seen := false
		for s: Dictionary in spots:
			if game._clear(p + Vector3.UP * 1.5, s.pos + Vector3.UP * 1.5):
				seen = true
				break
		if seen and p.distance_to(game.map.site_center(z)) < 42.0:
			break
		if not seen:
			best = p
	_stage_cache[key] = best
	return best

func free_spot(zone: int, near := Vector3.INF) -> Dictionary:
	var used := []
	for c: Character in plan:
		if plan[c].has("spot") and not plan[c].spot.is_empty() and is_instance_valid(c) and c.alive:
			used.append(plan[c].spot.pos)
	var spots := game.map.hold_spots(zone).filter(func(s: Dictionary) -> bool: return not s.pos in used)
	if spots.is_empty():
		spots = game.map.hold_spots(zone)
	if near != Vector3.INF:
		spots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.pos.distance_to(near) < b.pos.distance_to(near))
		return spots[randi() % mini(3, spots.size())]
	# 对战统计里吃亏的守位只在别处站满时才用
	var weak := game.map.weak_spots(zone)
	var good := spots.filter(func(s: Dictionary) -> bool: return not weak.has(s.pos))
	return (spots if good.is_empty() else good).pick_random()

func report(e: Character, by: Character = null) -> void:
	_call_out(e, by)
	for r: Dictionary in info:
		if r.c == e:
			r.pos = e.global_position
			r.t = game.clock
			return
	info.append({c = e, pos = e.global_position, t = game.clock})

## 队员听到动静：按大致位置累计，用于提前回防
func heard(p: Vector3, src: Character) -> void:
	if team == 1 and game.state == Game.State.LIVE:
		steps[src] = {pos = p, t = game.clock}

## 有人开始拆包的声音：24 米内的进攻方能听见
func on_defuse(by: Character) -> void:
	if _bots().any(func(c: Character) -> bool: return c.global_position.distance_to(by.global_position) < 24.0):
		defuse_heard = game.clock

func zone_of(p: Vector3) -> int:
	var da := p.distance_to(game.map.site_center(0))
	var db := p.distance_to(game.map.site_center(1))
	if minf(da, db) > 30.0:
		return 2
	return 0 if da < db else 1

func on_ally_down(c: Character) -> void:
	_down += 1
	# 倒下前看见了对手：最后报一声
	if not c.is_player and c.controller is Bot and c.controller.last_enemy and c.controller.last_enemy.alive and game.clock - c.controller.last_seen_t < 1.5:
		_later(c, "down", "我倒了，%s有人" % _place(c.controller.last_seen).strip_edges(true, false), 0.25, 7.0, true)
	# 丢人后不一定立刻冲：时间充裕时稳住阵型
	if team == 0 and (_down >= 3 or live_t > _wait * 0.8 or randf() < (0.35 if _down >= 2 else 0.12)):
		go = true
		_regroup()

## 探路的人回到主攻方向
func _regroup() -> void:
	if not _probe:
		return
	_probe = false
	for c in _bots():
		if plan.get(c, {}).has("probe"):
			var r: Array = game.map.routes(site).pick_random()
			plan[c] = {route = [game.map.site_center(site)], zone = site, stage = stage_point(r, site)}
			staged.erase(c)
			if c.controller == null:
				continue
			_kick(c, true)

# ---------- 玩家指令 ----------

const REPLIES := {"follow": ["收到，跟上你", "跟着你走", "来了"], "site": ["收到，马上过去", "明白", "出发"], "hold": ["原地守住", "收到，架好了"], "free": ["明白，自由行动"]}

func command(who: Character, kind: String, z := -1) -> void:
	var bots := _bots()
	if bots.is_empty():
		return
	escort = null
	_solo = true
	order = {} if kind in ["free", "site"] else {kind = kind, at = {}, yaw = {}, t = game.clock, who = who}
	if kind == "hold":
		for c in bots:
			order.at[c] = c.global_position
			order.yaw[c] = c.yaw
	elif kind == "site":
		site = z
		if team == 0:
			_probe = false
			go = false
			staged.clear()
			_wait = minf(_wait, live_t + 9.0)
			_replan(bots)
		else:
			_rotated = true
			_rot_t = INF        # 真人下的指令，不自己改回去
			var kept := false
			for c in bots:
				if not kept and bots.size() > 2 and plan.get(c, {}).get("zone", 2) == 1 - z:
					kept = true
					continue
				plan[c] = {zone = z, spot = {}}
				_kick(c)
	var say: Character = bots.pick_random()
	if who:
		for c in bots:
			if c.global_position.distance_to(who.global_position) < say.global_position.distance_to(who.global_position):
				say = c
	_last_say = game.clock
	game.say_radio(say, REPLIES[kind].pick_random())

## 所有人从当前位置出发，改去现在的目标点
func _replan(bots: Array[Character]) -> void:
	for c in bots:
		# 选最近的集结点
		var best := Vector3.INF
		for r: Array in game.map.routes(site):
			var s := stage_point(r, site)
			if best == Vector3.INF or s.distance_to(c.global_position) < best.distance_to(c.global_position):
				best = s
		plan[c] = {route = [game.map.site_center(site)], zone = site, stage = best}
		_kick(c, true)

func on_staged(c: Character) -> void:
	staged[c] = true

func tick(dt: float) -> void:
	_speak()
	if game.state != Game.State.LIVE:
		return
	live_t += dt
	_think -= dt
	if _think > 0.0:
		return
	_think = 0.35
	info = info.filter(func(r: Dictionary) -> bool: return game.clock - r.t < 9.0 and is_instance_valid(r.c) and r.c.alive)
	if team == 0:
		_tick_t()
	else:
		_tick_ct()

func _tick_t() -> void:
	var bots := _bots()
	var st: String = game.bomb.get("state", "")
	if st == "dropped":
		if fetcher == null or not fetcher.alive or fetcher.is_player:
			fetcher = _nearest(bots, game.bomb.pos)
			_later(fetcher, "fetch", "包掉在%s，我去捡" % _place(game.bomb.pos), 0.6, 12.0)
	else:
		fetcher = null
	if escort == null and not go and not _solo and st == "":
		for c in game.team_chars(0):
			if c.is_player and c.has_bomb:          # 半路捡到包的真人也由他带队
				escort = c
				_escort_from = Vector3.INF
				_escort_t = 0.0
				_later(_talker(), "lead", "包在%s手上，我们跟着走" % c.display_name, 0.6, 20.0)
	if escort:
		_tick_escort(bots, st)
	if st == "planted":
		_tick_post(bots)
		return
	if go:
		# 残局转点：进攻方人数吃亏且时间够，换另一个点
		if not _rotated and st == "" and game.time_left > 55.0 and game.alive_count(0) <= 3 and game.alive_count(0) < game.alive_count(1):
			_rotated = true
			if randf() < 0.35:
				site = 1 - site
				_later(_talker(), "go", "这边打不动，转 %s 点" % "AB"[site], 0.3, 6.0)
				for c in bots:
					plan[c] = {route = [game.map.site_center(site)], zone = site}
		return
	if _probe and live_t > _wait * 0.55:
		_regroup()
	var n := 0
	for c in bots:
		if staged.has(c):
			n += 1
	if (n >= ceili(bots.size() * 0.7) and live_t > _wait) or live_t > 70.0 or game.time_left < 40.0:
		go = true
		if not escort:
			_later(_talker(), "go", ["一起进 %s 点", "走，冲 %s 点", "进 %s 点，跟上"].pick_random() % "AB"[site], 0.1, 6.0)
		_regroup()

func _tick_ct() -> void:
	var bots := _bots()
	var st: String = game.bomb.get("state", "")
	if st == "planted":
		_tick_retake(bots)
		return
	if st == "dropped" and not _bomb_seen:
		for c in bots:
			var to: Vector3 = game.bomb.pos + Vector3.UP * 0.3 - c.eye()
			if to.length() < 40.0 and to.normalized().dot(c.aim_dir()) > 0.4 and game.visible_between(c.eye(), game.bomb.pos + Vector3.UP * 0.3):
				_bomb_seen = true
				_later(c, "bomb", "包掉在%s，看住它" % _place(game.bomb.pos), 0.5, 10.0)
				break
	elif st == "":
		_bomb_seen = false
	# 点里人少、对面人多：别一个个送，退到包点外等队友
	for z in 2:
		var foes := info.filter(func(r: Dictionary) -> bool: return game.clock - r.t < 4.0 and zone_of(r.pos) == z).size()
		if foes < 3:
			continue
		var mine := game.team_chars(1).filter(func(c: Character) -> bool: return c.global_position.distance_to(game.map.site_center(z)) < 22.0)
		if mine.size() <= 2 and mine.size() < game.alive_count(1) and foes > mine.size():
			if game.clock > fall[z]:
				rally.clear()
				_later(mine[0] if not mine.is_empty() else _talker(), "fall", "%s 点人太多，先退，等人齐" % "AB"[z], 0.3, 12.0)
			fall[z] = game.clock + 5.0
	# 敌情驱动的回防
	var heat := [0.0, 0.0, 0.0]
	for r: Dictionary in info:
		var w := 2 if r.c.has_bomb else 1
		heat[zone_of(r.pos)] += w
	for src: Character in steps:
		if game.clock - steps[src].t < 6.0 and src.alive and not info.any(func(r: Dictionary) -> bool: return r.c == src):
			heat[zone_of(steps[src].pos)] += 0.67
	for z in 2:
		if heat[z] >= 1.3 and heat[z] > heat[1 - z] and (not _rotated or live_t - _rot_t > 10.0 and heat[z] >= 2.0 and bots.any(func(c: Character) -> bool: return plan[c].zone == 1 - z)):
			_rotated = true
			_rot_t = live_t
			var mover: Character
			var kept := false      # 另一个点只留一人
			for c in bots:
				if plan[c].zone == 1 - z and not kept and heat[z] < 4.0:
					kept = true
				elif plan[c].zone != z:
					plan[c] = {zone = z, spot = {}}
					_kick(c)
					mover = c
			_later(mover, "rotate", "%s 点有动静，我过去" % "AB"[z], 0.7, 10.0)

# ---------- 安放之后 ----------

## 防守方：先在包点视线外会合，再一起进；一人拆，其他人掩护；人数差太多就保枪
func _tick_retake(bots: Array[Character]) -> void:
	var b: Dictionary = game.bomb
	_phase_t += 0.35
	if phase == "":
		phase = "rally"
		_phase_t = 0.0
		rally.clear()
	if defuser == null or not defuser.alive or defuser.is_player:
		defuser = _nearest(bots, b.pos)
	if defuser == null or phase == "save":
		return
	var humans := game.team_chars(1).filter(func(c: Character) -> bool: return c.is_player)
	var left := bots.size() + humans.size()
	# 有真人在场就陪他打到底
	if humans.is_empty() and game.difficulty > 0 and defuser.defuse_t <= 0.0:
		var gap := game.alive_count(0) - left
		if (gap >= 3 or gap >= 2 and left == 1) and b.t < 37.0 and not bots.any(func(c: Character) -> bool: return c.controller is Bot and c.controller.target != null):
			phase = "save"
			_later(defuser, "save", "人不够，保枪", 0.3, 4.0)
			return
	if phase == "rally":
		var near := 0
		var far := 0.0
		for c in bots:
			if c.global_position.distance_to(wait_spot(c, b.site)) < 4.0 or c.global_position.distance_to(b.pos) < 12.0:
				near += 1
			far = maxf(far, rally[c].distance_to(b.pos))
		var must := defuser.defuse_need() + far * 1.35 / 4.6 + 7.0
		if near >= left - humans.size() or b.t < must or humans.any(func(c: Character) -> bool: return c.global_position.distance_to(b.pos) < 13.0):
			phase = "go"
			_phase_t = 0.0
			for c in bots:
				_kick(c)
			_later(defuser, "in", "一起进，我来拆" if left > 1 else "我来拆", 0.1, 4.0)
		elif left > 1:
			_later(defuser, "phase", "包在 %s 点，等齐了一起进" % "AB"[b.site], 0.8, 30.0)
	elif defuser.defuse_t > 0.0 and left > 1:
		_later(defuser, "defuse", "正在拆，掩护我", 0.1, 12.0)

## 进攻方：两人看住炸药包，其他人堵防守方来路
func _tick_post(bots: Array[Character]) -> void:
	var b: Dictionary = game.bomb
	if post.is_empty():
		_later(_nearest(bots, b.pos), "phase", ["包下好了，守住", "守住 %s 点，别让他们拆" % "AB"[b.site]].pick_random(), 0.5, 30.0)
	for c in bots:
		if post.has(c):
			continue
		var watch := post.values().filter(func(s: Dictionary) -> bool: return s.watch).size() < 2
		var used := post.values().map(func(s: Dictionary) -> Vector3: return s.pos)
		var best := {}
		var bs := INF
		for s: Dictionary in game.map.hold_spots(b.site):
			if s.pos in used:
				continue
			var sees := game._clear(s.pos + Vector3.UP * 1.5, b.pos + Vector3.UP * 0.35)
			var d: float = s.pos.distance_to(b.pos)
			var v: float = s.pos.distance_to(c.global_position) + randf() * 6.0 + (0.0 if sees == watch else 14.0) + (10.0 if d < 3.5 else 0.0)
			if v < bs:
				bs = v
				best = s
		if not best.is_empty():
			post[c] = {pos = best.pos, look = approach_look(b.site, best.pos), watch = watch, bomb = game._clear(best.pos + Vector3.UP * 1.5, b.pos + Vector3.UP * 0.35)}

static var _way_cache := {}

## 防守方出生点到包点的路，每 1.5 米一点
func _ct_way(z: int) -> PackedVector3Array:
	var key := "%s/%d" % [game.map.get_instance_id(), z]
	if _way_cache.has(key):
		return _way_cache[key]
	var seg := NavigationServer3D.map_get_path(game.get_world_3d().navigation_map, game.map.spawns(1)[2], game.map.site_center(z), true)
	var pts := PackedVector3Array()
	for i in range(1, seg.size()):
		var n := maxi(1, int(seg[i - 1].distance_to(seg[i]) / 1.5))
		for k in n:
			pts.append(seg[i - 1].lerp(seg[i], float(k + 1) / n))
	_way_cache[key] = pts
	return pts

## 退守或回防时站哪：第一次问到时按当时的位置定下
func wait_spot(c: Character, z: int) -> Vector3:
	if not rally.has(c):
		var inside: bool = c.global_position.distance_to(game.map.site_center(z)) < 22.0
		rally[c] = _last_cover(game.map.spawns(1)[c.bot_index % 5] if inside else c.global_position, z)
	return rally[c]

## 从 from 走向包点，路上最后一个包点里看不见的位置
func _last_cover(from: Vector3, z: int) -> Vector3:
	var seg := NavigationServer3D.map_get_path(game.get_world_3d().navigation_map, from, game.map.site_center(z), true)
	var eyes := game.map.hold_spots(z).map(func(s: Dictionary) -> Vector3: return s.pos)
	eyes.append_array(game.map.plant_spots(z))
	var best := from
	for i in range(1, seg.size()):
		var n := maxi(1, int(seg[i - 1].distance_to(seg[i]) / 1.5))
		for k in n:
			var p := seg[i - 1].lerp(seg[i], float(k + 1) / n)
			if p.distance_to(game.map.site_center(z)) < 40.0 and eyes.any(func(e: Vector3) -> bool: return game._clear(p + Vector3.UP * 1.5, e + Vector3.UP * 1.5)):
				return best
			best = p
	return best

## 从某个守位看向防守方来路：能看见的最远一段
func approach_look(z: int, from: Vector3) -> Vector3:
	for p in _ct_way(z):
		if p.distance_to(from) < 34.0 and game._clear(from + Vector3.UP * 1.5, p + Vector3.UP * 1.4):
			return p + Vector3.UP * 1.5
	return game.map.site_center(z) + Vector3.UP * 1.5

# ---------- 护送带包的真人 ----------

func _tick_escort(bots: Array[Character], st: String) -> void:
	if not escort.alive or not escort.has_bomb or not escort.is_player:
		escort = null
		if st == "" or bots.is_empty():
			return
		# 包掉了：就近改打那一侧
		site = 0 if game.bomb.pos.distance_to(game.map.site_center(0)) < game.bomb.pos.distance_to(game.map.site_center(1)) else 1
		_replan(bots)
		return
	var p := escort.global_position
	if _escort_from == Vector3.INF or p.distance_to(_escort_from) >= 5.0:      # 从最近一次挪动算起
		_escort_from = p
		_escort_t = 0.0
	_escort_t += 0.35
	if _escort_t > 16.0:
		escort = null
		_solo = true
		_later(_talker(), "go", "那我们先去 %s 点" % "AB"[site], 0.2, 4.0)
		_replan(bots)
		return
	for z in 2:
		if _near_site(p, z):
			site = z
			escort = null
			_replan(bots)
			go = true
			_later(_talker(), "go", "进 %s 点，我们先上" % "AB"[z], 0.1, 4.0)
			return

## 走到包点跟前了没有：按要走的路算，隔着墙经过不算
func _near_site(p: Vector3, z: int) -> bool:
	if game.map.site_at(p) == z:
		return true
	if p.distance_to(game.map.site_center(z)) > ESCORT_NEAR:
		return false
	var seg := NavigationServer3D.map_get_path(game.get_world_3d().navigation_map, p, game.map.site_center(z), true)
	var l := 0.0
	for i in range(1, seg.size()):
		l += seg[i - 1].distance_to(seg[i])
	return seg.size() > 1 and l < ESCORT_NEAR

const ESCORT_NEAR := 22.0

# ---------- 报点 ----------

## 小地图上的名字太长，口头只说后半截或“A 点”
func _place(p: Vector3) -> String:
	var n := game.map.area_name(p)
	if n == "":
		return "附近"
	if n.begins_with("A 包点") or n == "A区":
		return " A 点"
	if n.begins_with("B 包点") or n == "B区":
		return " B 点"
	return n.get_slice("·", 1) if n.contains("·") else n

func _talker() -> Character:
	var b := _bots()
	return b.pick_random() if not b.is_empty() else null

## 过一会儿再说；同类的话隔 gap 秒才说第二次。dead：阵亡的人也能说完这句
func _later(c: Character, kind: String, text: String, wait := 0.5, gap := 8.0, dead := false) -> void:
	if c == null or c.is_player or game.clock - _said.get(kind, -99.0) < gap:
		return
	_said[kind] = game.clock
	_say_q.append({t = game.clock + wait, c = c, text = text, dead = dead, kind = kind})

func _speak() -> void:
	if _say_q.is_empty() or game.clock - _last_say < 1.3:
		return
	for i in _say_q.size():
		var q: Dictionary = _say_q[i]
		if game.clock < q.t:
			continue
		_say_q.remove_at(i)
		if game.clock - q.t < 3.0 and is_instance_valid(q.c) and (q.c.alive or q.dead) and not q.c.is_player and q.c.team == team and game.state != Game.State.POST:
			_last_say = game.clock
			game.say_radio(q.c, q.text.strip_edges())
			_aloud(q.c, q.kind, q.text)
		return

## 说出声来；只有远征的小队用
func _aloud(_c: Character, _kind: String, _text: String) -> void:
	pass

## 队员看见了敌人：是新情况就报位置和人数
func _call_out(e: Character, by: Character) -> void:
	if by == null or by.is_player or game.dm or game.state != Game.State.LIVE:
		return
	for r: Dictionary in info:
		if r.c == e and game.clock - r.t < 6.0:
			return
	var at := _place(e.global_position)
	if game.clock - _said.get("see", -99.0) < 3.0:
		return
	var n := 1
	for o in game.chars:
		if o != e and o.alive and o.team != team and by.controller.vis.get(o, 0.0) > 0.05 and o.global_position.distance_to(e.global_position) < 14.0:
			n += 1
	_said["see"] = game.clock
	_later(by, "see" + at, "%s发现敌人" % at if n == 1 else "%s，%s个" % [at, ["两", "三", "四", "五"][mini(n, 5) - 2]], 0.35, 9.0)

## 打倒了敌人：人数少时报还剩几个
func on_enemy_down(by: Character) -> void:
	var n := game.alive_count(1 - team)
	if by == null or n == 0 or n > 2:
		return
	var c := by if not by.is_player else _talker()
	_later(c, "left%d" % n, "还剩最后一个" if n == 1 else "还剩两个", 0.7, 20.0)

const _NUM := ["没人", "一个人", "两个人", "三个人", "四个人", "五个人"]

## 开局布置
func _brief() -> void:
	var bots := _bots()
	if bots.is_empty():
		return
	var humans := game.team_chars(team).filter(func(c: Character) -> bool: return c.is_player)
	if team == 0:
		_escort_from = Vector3.INF
		var lead: Character = bots[0]
		for c in game.team_chars(0):
			if c.has_bomb:
				if c.is_player:
					escort = c
					_later(bots.pick_random(), "brief", "%s带包，打哪边听你的，我们跟着" % c.display_name if c.display_name == "你" else "%s 带包，我们跟着他" % c.display_name, 2.5, 5.0)
					return
				lead = c
		var s := "AB"[site]
		var t := "慢慢来，这把打 %s 点" % s
		if _wait <= 0.0:
			t = "快攻 %s 点，别停" % s
		elif _wait < 27.0:
			t = "打 %s 点，动作快" % s
		elif _probe:
			t = "先去 %s 点试探，主力打 %s 点" % ["AB"[1 - site], s]
		_later(lead, "brief", t, 2.5, 5.0)
		return
	var who := [[], [], []]
	for c in bots:
		who[plan[c].zone].append(c)
	if humans.is_empty():
		return
	var z := 0 if who[0].size() <= who[1].size() else 1
	_later(bots.pick_random(), "brief", "A 点%s，B 点%s，中路%s" % [_NUM[mini(who[0].size(), 5)], _NUM[mini(who[1].size(), 5)], _NUM[mini(who[2].size(), 5)]], 2.5, 5.0)
	if who[z].size() < 2:
		_later(who[z][0] if not who[z].is_empty() else bots[0], "brief2", "%s 点缺人，来帮忙" % "AB"[z], 4.5, 5.0)

func _nearest(cs: Array[Character], p: Vector3) -> Character:
	var best: Character = null
	var bd := INF
	for c in cs:
		var d := c.global_position.distance_to(p)
		if c.kit:
			d -= 12.0
		if d < bd:
			bd = d
			best = c
	return best
