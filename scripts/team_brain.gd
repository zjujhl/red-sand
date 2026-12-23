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
var _probe := false       # 开局先分散控图，再集合
var _down := 0
var steps := {}         # 听到的脚步/枪声来源 {pos, t}
var order := {}         # 玩家指令 {kind:"follow/site/hold", t}
var info := []          # 敌人最近位置 {c, pos, t}

func new_round() -> void:
	go = false
	staged.clear()
	plan.clear()
	contact = [0.0, 0.0, 0.0]
	defuser = null
	fetcher = null
	live_t = 0.0
	_rotated = false
	info.clear()
	steps.clear()
	order = {}
	_probe = false
	_down = 0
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
	return spots.pick_random()

func report(e: Character) -> void:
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

func zone_of(p: Vector3) -> int:
	var da := p.distance_to(game.map.site_center(0))
	var db := p.distance_to(game.map.site_center(1))
	if minf(da, db) > 30.0:
		return 2
	return 0 if da < db else 1

func on_ally_down(_c: Character) -> void:
	_down += 1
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
			c.controller.route_i = 0
			c.controller.force_move()

# ---------- 玩家指令 ----------

const REPLIES := {"follow": ["收到，跟上你", "跟着你走", "来了"], "site": ["收到，马上过去", "明白", "出发"], "hold": ["原地守住", "收到，架好了"], "free": ["明白，自由行动"]}

func command(who: Character, kind: String, z := -1) -> void:
	var bots := _bots()
	if bots.is_empty():
		return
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
			for c in bots:
				# 从当前位置选最近的集结点
				var best := Vector3.INF
				for r: Array in game.map.routes(z):
					var s := stage_point(r, z)
					if best == Vector3.INF or s.distance_to(c.global_position) < best.distance_to(c.global_position):
						best = s
				plan[c] = {route = [game.map.site_center(z)], zone = z, stage = best}
				c.controller.route_i = 0
				c.controller.force_move()
		else:
			_rotated = true
			var kept := false
			for c in bots:
				if not kept and bots.size() > 2 and plan.get(c, {}).get("zone", 2) == 1 - z:
					kept = true
					continue
				plan[c] = {zone = z, spot = {}}
				c.controller.force_move()
	var say: Character = bots.pick_random()
	if who:
		for c in bots:
			if c.global_position.distance_to(who.global_position) < say.global_position.distance_to(who.global_position):
				say = c
	game.say_radio(say, REPLIES[kind].pick_random())

func on_staged(c: Character) -> void:
	staged[c] = true

func tick(dt: float) -> void:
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
	else:
		fetcher = null
	if go or st == "planted":
		# 残局转点：进攻方人数吃亏且时间够，换另一个点
		if not _rotated and st == "" and game.time_left > 55.0 and game.alive_count(0) <= 3 and game.alive_count(0) < game.alive_count(1):
			_rotated = true
			if randf() < 0.35:
				site = 1 - site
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
		_regroup()

func _tick_ct() -> void:
	var bots := _bots()
	if game.bomb.get("state", "") == "planted":
		if defuser == null or not defuser.alive:
			defuser = _nearest(bots, game.bomb.pos)
		return
	# 敌情驱动的回防
	var heat := [0.0, 0.0, 0.0]
	for r: Dictionary in info:
		var w := 2 if r.c.has_bomb else 1
		heat[zone_of(r.pos)] += w
	for src: Character in steps:
		if game.clock - steps[src].t < 6.0 and src.alive and not info.any(func(r: Dictionary) -> bool: return r.c == src):
			heat[zone_of(steps[src].pos)] += 0.67
	for z in 2:
		if heat[z] >= 1.3 and heat[z] > heat[1 - z] and not _rotated:
			_rotated = true
			var kept := false      # 另一个点只留一人
			for c in bots:
				if plan[c].zone == 1 - z and not kept and heat[z] < 4.0:
					kept = true
				elif plan[c].zone != z:
					plan[c] = {zone = z, spot = {}}
					c.controller.force_move()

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
