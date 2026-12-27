class_name ExpBrain
extends TeamBrain
## 远征里的两边：team 1 是玩家的小队，team 0 是据点里的敌人。
## 不走“集结、进点、回防”那一套；机器人每帧来问 task(c) 该做什么。

var eg: ExpGame
var jobs := {}               # 敌人 Character -> {k = guard/patrol/hunt/rush, ...}
var seen_pos := Vector3.INF  # 敌人最后知道的小队位置
var seen_t := -99.0
var alert := {}              # 刚发现小队、还没来得及喊人的敌人 {c, t}
var rescuer: Character
var _search: Array = []      # 小队自己找头目时要看的地方
var _spots := {}             # 死守时各自的位置
var _fight := false
var _hands := {}             # 队员 -> [换弹剩余时间, 手雷数]
var _quiet_t := 0.0          # 多久没看到敌人

func new_round() -> void:
	super()
	_say_q.clear()
	_late.clear()
	live_t = 99.0            # 一开始就拿着枪
	order = {kind = "follow"} if team == 1 and not eg.people().is_empty() and eg.kind != "hold" else {}

func _place(p: Vector3) -> String:
	return super(p) if game.map.area_name(p).contains("包点") else Expedition.place(super(p) if not game.map.area_name(p).contains("出生点") else game.map.area_name(p))

func _brief() -> void:
	if team == 1:
		var c := _talker()
		_later(c, "brief", {"raid": "头目不在 A 就在 B，你说先看哪边", "hold": "守住这里，各自找好位置", "bomb": "包在 %s 点，拆完马上走" % "AB"[eg.zone], "ambush": "去路上等着，等你开第一枪", "loot": "三箱东西，拿一箱就能走", "rescue": "人关在 %s 点，悄悄靠过去" % "AB"[eg.zone], "hq": "最后一仗，先找到" + Expedition.BOSSES[eg.run.boss].name, "town": "天黑前先摸进去。先打哪处，你说了算"}[eg.kind], 1.5, 5.0)

## 小队的机器人是不是该忍着不开枪：有真人带队、还没暴露、没人叫过自由行动
func hushed_up(c: Character) -> bool:
	if team != 1 or eg.kind == "hold" or order.get("kind", "") == "free" or eg.people().is_empty():
		return false
	if eg.gear.syncing():
		return game.clock - eg.loud_t > 4.0
	return eg.alarm < 0.0 and game.clock - eg.loud_t > 6.0 and eg.brain[0].alert.is_empty()

## 小队自己拿主意：没有真人带队，或者队长叫了自由行动。这时任务也自己去做
func on_own() -> bool:
	return eg.people().is_empty() or order.get("kind", "free") == "free"

var _late := {}              # 落在后面、正在赶路的队员

## 落在后面的队员该赶去哪：打着也得边打边走，看见敌人不动手时也不能站在原地。不用赶路则为 INF
func catch_up(c: Character) -> Vector3:
	if team != 1 or eg.state != Game.State.LIVE or defuser == c or rescuer == c:
		return Vector3.INF
	var here := c.global_position
	if eg.leaving:                             # 正在倒数，不上车就留下了
		return eg.exit_spot(c) if here.distance_to(eg.exit_pos) > ExpGame.EXIT_R - 1.0 else Vector3.INF
	if _lead(c) == null:
		return Vector3.INF
	var t := _squad_task(c)
	var hush := hushed_up(c)
	var p: Vector3 = t.who.global_position if t.k == "follow" else t.spot.pos if t.k == "hold" and (hush or eg.phase == 1) else here
	var d := here.distance_to(p)
	var far := (6.0 if hush else 14.0) if t.k == "follow" else 1.5
	_late[c] = d > far or _late.get(c, false) and d > far * 0.6
	return p if _late[c] else Vector3.INF

## 有真人带着的队员不自己跑去追人
func leashed(c: Character) -> bool:
	return team == 1 and _lead(c) != null and order.get("kind", "") != "free"

## 诱饵：把附近的守军引过去看看，过一会儿再回来
func lure(p: Vector3, secs: float) -> void:
	var l := _bots().filter(func(c: Character) -> bool: return c != eg.chief and jobs.get(c, {}).get("k", "") in ["guard", "patrol", "hunt"] and not jobs[c].get("stay", false) and c.global_position.distance_to(p) < 50.0)
	l.sort_custom(func(a: Character, b: Character) -> bool: return a.global_position.distance_to(p) < b.global_position.distance_to(p))
	for c: Character in l.slice(0, 4):
		jobs[c] = {k = "lure", pos = NavigationServer3D.map_get_closest_point(game.get_world_3d().navigation_map, p), until = game.clock + secs + 4.0, back = jobs[c]}
		_kick(c)

func _assign_t() -> void:
	pass

func _assign_ct() -> void:
	pass

func tick(dt: float) -> void:
	_speak()
	if game.state != Game.State.LIVE:
		return
	live_t += dt
	_quiet_t += dt
	_think -= dt
	if _think > 0.0:
		return
	_think = 0.3
	info = info.filter(func(r: Dictionary) -> bool: return game.clock - r.t < 9.0 and is_instance_valid(r.c) and r.c.alive)
	if info.any(func(r: Dictionary) -> bool: return game.clock - r.t < 1.0):
		_quiet_t = 0.0
	if team == 1:
		_tick_squad()
	else:
		_tick_foes()

func report(e: Character, by: Character = null) -> void:
	super(e, by)
	if team == 1:
		eg.foes.seen(e, by)
		if e == eg.chief and not eg.chief_known:
			eg.chief_known = true
			_later(by if by and not by.is_player else _talker(), "chief", "看到%s了，在%s" % [eg.chief.display_name, _place(e.global_position)], 0.2, 30.0)
		return
	if by and game.clock - seen_t > 8.0:
		Voice.say(by, "spot")
	seen_pos = e.global_position
	seen_t = game.clock
	if eg.alarm < 0.0 and by and not alert.has(by):
		alert[by] = game.clock + (4.0 if eg.intel == "calm" else 1.6)            # 来得及在他喊人之前打倒他

func heard(p: Vector3, _src: Character) -> void:
	if team == 0:
		seen_pos = p
		seen_t = game.clock

func on_defuse(_by: Character) -> void:
	seen_pos = game.bomb.get("pos", seen_pos)
	seen_t = game.clock

func on_ally_down(c: Character) -> void:
	if team == 0:
		alert.erase(c)
		return
	if not c.is_player and c.controller is Bot and c.controller.last_enemy and c.controller.last_enemy.alive and game.clock - c.controller.last_seen_t < 1.5:
		_later(c, "down", "我倒了，%s有人" % _place(c.controller.last_seen).strip_edges(true, false), 0.25, 3.0, true)
	var o := _talker()
	if o and o != c:
		_later(o, "lost" + c.display_name, "%s倒了！" % (eg.call_name(c) + ("" if eg.call_name(c) == "队长" else " ")) + ("快去救人" if eg.can_save(c) else ""), 1.0, 1.0)

func on_enemy_down(by: Character) -> void:
	if team == 1 and by and not by.is_player and randf() < 0.3:
		_later(by, "kill", ["放倒一个", "解决了", "倒了一个"].pick_random(), 0.4, 9.0)

func command(who: Character, kind: String, _z := -1) -> void:
	var bots := _bots()
	if bots.is_empty():
		return
	order = {kind = kind, who = who, at = {}, yaw = {}}
	if kind == "hold":
		for c in bots:
			order.at[c] = c.global_position
			order.yaw[c] = c.yaw
	for c in bots:
		_kick(c)
	_reply(bots, who, kind)

## 去准星指着的地方守着
func command_go(who: Character, p: Vector3) -> void:
	var bots := _bots()
	if bots.is_empty():
		return
	order = {kind = "go", who = who, at = {}, look = p + (p - who.global_position) * Vector3(1, 0, 1).normalized() + Vector3.UP * 1.5}
	var nav := game.get_world_3d().navigation_map
	var i := 0
	for c in bots:
		var a := i * TAU / bots.size()
		order.at[c] = NavigationServer3D.map_get_closest_point(nav, p + Vector3(cos(a), 0, sin(a)) * (1.3 if bots.size() > 1 else 0.0))
		i += 1
		_kick(c)
	_reply(bots, who, "site")

func _reply(bots: Array[Character], who: Character, kind: String) -> void:
	_last_say = game.clock
	var c := _nearest(bots, who.global_position)
	game.say_radio(c, REPLIES[kind].pick_random())
	Voice.mate(c, "go" if kind == "site" else "roger")

func _aloud(c: Character, kind: String, text: String) -> void:
	if team == 1:
		Voice.mate(c, "see" if kind.begins_with("see") or kind == "special" else "lost" if kind.begins_with("lost") else kind, text)

## 换弹、扔雷时随口喊一声，不占无线电
func _shout(bots: Array[Character]) -> void:
	for c in bots:
		var was: Array = _hands.get(c, [0.0, 0])
		var now := [c.reload_t, c.nades.size()]
		_hands[c] = now
		if c.alive and _quiet_t < 3.0 and now[0] > was[0]:
			Voice.mate(c, "reload")
		elif c.alive and now[1] < was[1]:
			Voice.mate(c, "nade")

# ---------- 小队 ----------

func _tick_squad() -> void:
	var bots := _bots()
	_shout(bots)
	if _quiet_t < 1.0:
		_fight = true
	elif _fight and _quiet_t > 7.0 and eg.kind != "hold":          # 打完安静下来
		_fight = false
		_later(_talker(), "clear", "这边安全了", 0.1, 40.0)
	# 救人
	rescuer = null
	for d: Dictionary in eg.downed:
		if bots.is_empty():
			break
		if d.t > 12.0 and eg.people().any(func(h: Character) -> bool: return h.global_position.distance_to(d.pos) < 3.0):     # 真人就在旁边，先让他来；快不行了就不等了
			continue
		var c: Character = bots.reduce(func(x: Character, y: Character) -> Character: return x if x.global_position.distance_to(d.pos) <= y.global_position.distance_to(d.pos) else y)
		var dist := c.global_position.distance_to(d.pos)
		if _quiet_t > 1.5 or dist < 7.0 or d.t < 10.0:
			rescuer = c
			_later(c, "save", "我去救 %s" % eg.call_name(d.c), 0.3, 12.0)
			break
	# 拆弹：队长到了附近、周围安静下来，带拆弹器的人自己上
	var was := defuser
	defuser = rescuer
	if game.bomb.get("state", "") == "planted" and defuser == null and not bots.is_empty():
		var l := eg.people()
		var near: bool = _nearest(bots if on_own() else l, game.bomb.pos).global_position.distance_to(game.bomb.pos) < 14.0
		var busy := l.any(func(h: Character) -> bool: return h.defuse_t > 0.0)
		if near and not busy and (_quiet_t > 3.0 or was != null and was.alive and was.defuse_t > 0.0 or game.bomb.t < 25.0):
			defuser = was if was and was.alive and was.defuse_t > 0.0 else _nearest(bots, game.bomb.pos)
			_later(defuser, "defuse", "我来拆，掩护我", 0.2, 12.0)
	# 自己拿主意时，自己去开箱、解绳子、装炸药、拉电闸
	if defuser == null and on_own() and not bots.is_empty() and not eg.job.uses.is_empty() and _quiet_t > 1.0 and not (eg.kind == "loot" and eg.job.got >= 2):
		var u := _next_use(bots[0])
		if bots[0].global_position.distance_to(u.pos) < 14.0:
			defuser = u.by if u.by in bots else _nearest(bots, u.pos)
			if eg.people().any(func(h: Character) -> bool: return h.cmd.use and h.global_position.distance_to(u.pos) < ExpGame.SAVE_R):       # 真人已经在动手了
				defuser = null
			else:
				_later(defuser, "use", {"安放炸药": "我来装炸药，掩护我", "拉掉电闸": "我来拉闸，掩护我", "打开补给箱": "我来开箱"}.get(u.text, "我来松绑，掩护我"), 0.2, 12.0)
	if eg.kind in ["raid", "hq"] and not eg.chief_known and _search.is_empty():
		var first := randi() % 2
		for z: int in [first, 1 - first]:
			_search.append(game.map.site_center(z))
			var l := game.map.hold_spots(z)
			l.shuffle()
			for s: Dictionary in l.slice(0, 4):
				_search.append(s.pos)

## 带队的真人：谁下的命令就听谁的；他倒了，或还没人下过命令，就跟最近的那位。没有真人则为空
func _lead(c: Character) -> Character:
	var l := eg.people()
	if l.is_empty():
		return null
	var w: Variant = order.get("who")
	if is_instance_valid(w) and w in l:
		return w
	return eg.player if eg.player in l else _nearest(l, c.global_position)

func task(c: Character) -> Dictionary:
	return _squad_task(c) if team == 1 else _foe_task(c)

func _next_use(c: Character) -> Dictionary:
	var best: Dictionary = eg.job.uses[0]
	for u: Dictionary in eg.job.uses:
		if u.pos.distance_to(c.global_position) < best.pos.distance_to(c.global_position):
			best = u
	return best

func _squad_task(c: Character) -> Dictionary:
	if defuser == c:
		if rescuer == c and not eg.downed.is_empty():
			return {k = "use", pos = eg.down_near(c).pos}
		if not eg.job.uses.is_empty():
			return {k = "use", pos = _next_use(c).pos}
		return {k = "use", pos = game.bomb.get("pos", c.global_position)}
	var lead := _lead(c)
	if eg.phase == 1 and not (eg.kind == "loot" and on_own() and eg.job.got < 2 and not eg.job.uses.is_empty()):       # 撤离
		if lead == null or order.get("kind", "") == "free" or lead.global_position.distance_to(eg.exit_pos) < 16.0:
			return {k = "hold", spot = {pos = eg.exit_spot(c), look = eg.bomb_at + Vector3.UP * 1.5}}
	var kind: String = order.get("kind", "free")
	if kind == "follow" and lead:
		return {k = "follow", who = lead}
	if kind in ["go", "hold"] and lead and order.at.has(c):
		var p: Vector3 = order.at[c]
		return {k = "hold", spot = {pos = p, look = order.look if kind == "go" else p + Basis(Vector3.UP, order.yaw[c]) * Vector3(0, 1.5, -8)}}
	if eg.kind == "hold":
		if not _spots.has(c):
			_spots[c] = _post(c)
		return {k = "hold", spot = _spots[c]}
	# 自己拿主意：最靠前的人往目标走，其他人跟着他
	var bots := _bots()
	if bots[0] != c:
		return {k = "follow", who = bots[0]}
	if eg.kind in ["loot", "rescue", "town"] and not eg.job.uses.is_empty() and (eg.phase == 0 or eg.kind == "loot" and lead):
		return {k = "go", pos = _next_use(c).pos, tol = 3.0}
	if eg.phase == 1:
		return {k = "go", pos = eg.exit_pos}
	if eg.kind == "ambush":
		# 惊动他之后他直奔终点：看得见就追，看不见就去终点堵
		if eg.alarm < 0.0:
			return {k = "go", pos = eg.point, tol = 5.0}
		return {k = "go", pos = eg.chief.global_position if eg.spotted.get(eg.chief, 0.0) > game.clock else eg.job.path[-1], tol = 4.0}
	if eg.kind == "bomb":
		return {k = "go", pos = game.bomb.pos, tol = 6.0} if game.bomb.has("pos") else {k = "go", pos = eg.exit_pos}
	if eg.nt:
		return {k = "go", pos = eg.nt.boss_pos(), tol = 3.0}
	if eg.chief_known and eg.chief.alive:
		return {k = "go", pos = eg.chief.global_position, tol = 3.0}
	if _search.is_empty():
		return {k = "go", pos = eg.point}
	return {k = "go", pos = _search[0], tol = 2.5}

func reached(c: Character) -> void:
	if team == 1:
		if not _search.is_empty() and c.global_position.distance_to(_search[0]) < 4.0:
			_search.pop_front()
		return
	var j: Dictionary = jobs.get(c, {})
	if j.get("k", "") == "march":
		j.i = mini(j.i + 1, j.pts.size() - 1)
	elif j.get("k", "") == "patrol":
		j.i = (j.i + 1) % j.pts.size()
	elif j.get("k", "") == "hunt":
		j.at = Vector3.INF

## 死守：在据点四周挑一个没人占、看得见来路的位置
func _post(c: Character) -> Dictionary:
	var used := _spots.values().map(func(s: Dictionary) -> Vector3: return s.pos)
	var best := {}
	var bs := INF
	for s: Dictionary in game.map.hold_spots(eg.zone):
		if s.pos in used:
			continue
		var v: float = s.pos.distance_to(eg.point) + randf() * 5.0
		if v < bs:
			bs = v
			best = s
	return best if not best.is_empty() else {pos = c.global_position, look = eg.point}

## 死守：知道从哪几路来了，每路都有人盯着。只在据点附近换位置，已经看得见的不动
func face(l: Array) -> void:
	var bots := _bots()
	var all := game.map.hold_spots(eg.zone).map(func(s: Dictionary) -> Vector3: return s.pos)
	var used := []
	for i in bots.size():
		var c := bots[i]
		var to: Vector3 = l[i % l.size()] + Vector3.UP * 1.4
		var at: Vector3 = _spots[c].pos if _spots.has(c) else c.global_position
		if at in used or not eg._clear(at + Vector3.UP * 1.6, to):
			var bs := INF
			for p: Vector3 in all:
				if not p in used and p.distance_to(at) < bs and eg._clear(p + Vector3.UP * 1.6, to):
					bs = p.distance_to(at)
					at = p
			if bs == INF:             # 哪都看不见那个口子：守原来的地方
				used.append(at)
				continue
		used.append(at)
		_spots[c] = {pos = at, look = to}

# ---------- 敌人 ----------

func _tick_foes() -> void:
	for c: Character in alert.keys():
		if not is_instance_valid(c) or not c.alive:
			alert.erase(c)
		elif game.clock > alert[c]:
			alert.clear()
			eg.raise_alarm(seen_pos)
			break

func on_alarm(p: Vector3) -> void:
	seen_pos = p
	seen_t = game.clock
	var n := 0
	for c in _bots():
		var j: Dictionary = jobs.get(c, {})
		if c == eg.chief or j.is_empty():
			continue
		# 巡逻的全部过来；守着的来一部分，其余留在原地
		if j.k == "lure":
			j = j.back
		if j.k == "escort" and c.bot_index % 2 == 0 or j.k == "patrol" or j.k == "guard" and not j.get("stay", false) and c.global_position.distance_to(p) < 60.0 and n < 2:
			if j.k == "guard":
				n += 1
			jobs[c] = {k = "hunt", at = Vector3.INF}
			_kick(c)

func _foe_task(c: Character) -> Dictionary:
	var j: Dictionary = jobs.get(c, {})
	match j.get("k", ""):
		"guard":
			return {k = "hold", spot = j.spot}
		"march":                             # 通讯员：一站一站走，暴露了就跑
			if not eg.job.gone:
				return {k = "hold", spot = {pos = j.pts[0], look = j.pts[1]}}
			return {k = "go", pos = j.pts[j.i], tol = 1.8, walk = true} if eg.alarm < 0.0 else {k = "go", pos = j.pts[j.i], tol = 1.8}
		"escort":
			if j.who.alive:
				return {k = "follow", who = j.who}
		"lure":
			if game.clock < j.until:
				return {k = "go", pos = j.pos, tol = 2.5}
			jobs[c] = j.back
			return _foe_task(c)
		"patrol":
			return {k = "go", pos = j.pts[j.i], tol = 1.5, walk = true}
		"rush":
			# 先各走各的路，再压到据点里
			if not j.via.is_empty():
				if c.global_position.distance_to(j.via[0]) < 4.0:
					j.via.pop_front()
				else:
					return {k = "go", pos = j.via[0], tol = 2.5}
			# 到了位却占不下来，说明据点里还藏着人：别干等，去搜
			var there := c.global_position.distance_to(j.pos) < 2.0
			if there and eg.cap <= 0.0:
				j.wait = j.get("wait", game.clock)
				if game.clock - j.wait > 5.0:
					j.k = "hunt"
			else:
				j.erase("wait")
			if j.k == "rush":
				return {k = "hold", spot = {pos = j.pos, look = eg.point + Vector3.UP * 1.5}} if there else {k = "go", pos = j.pos, tol = 1.0}
	if j.get("at", Vector3.INF) == Vector3.INF or game.clock > j.get("t", 0.0):
		j.at = _hunt_spot(c)
		j.t = game.clock + randf_range(5.0, 9.0)
		j.k = "hunt"
		jobs[c] = j
	return {k = "go", pos = j.at, tol = 1.5}

## 追兵：往最后知道的地方找；过久没消息就往小队大致的方向搜
func _hunt_spot(c: Character) -> Vector3:
	var at := seen_pos
	if eg.nt and at != Vector3.INF and game.clock - seen_t > 3.0:        # 一镇一夜：只在最后看见的地方一带搜，甩得掉
		at += Vector3(randf_range(-15, 15), 0, randf_range(-15, 15))
	elif at == Vector3.INF or game.clock - seen_t > 12.0:
		var l := game.team_chars(1)
		if l.is_empty():
			return c.global_position
		at = l.pick_random().global_position + Vector3(randf_range(-9, 9), 0, randf_range(-9, 9))
	elif game.clock - seen_t > 2.0:
		at += Vector3(randf_range(-5, 5), 0, randf_range(-5, 5))
	return NavigationServer3D.map_get_closest_point(game.get_world_3d().navigation_map, at)
