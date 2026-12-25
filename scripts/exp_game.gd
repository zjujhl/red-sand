class_name ExpGame
extends Game
## 远征的一关：小队（team 1）对一整个据点（team 0）。没有回合、没有钱，死了的队员不会回来。

signal revived(c: Character)
signal lost(m: Dictionary)

const FOES := ["刀疤", "麻子", "土狼", "独眼", "瘸子", "山猫", "蝎子", "黄牙", "铁头", "烂泥", "老鸦", "花斑", "骆驼", "胡狼", "钉子", "火药", "生铁", "沙蛇", "断指", "秃鹫"]
const POOL := 14                 # 同时在场的敌人上限
const PREP := 6.0
const RAID_TIME := 300.0
const FUSE := 200.0
const LEAVE_TIME := 110.0        # 拆完后撤离点最多等多久
const EXIT_R := 5.0
const CAP_R := 6.0
const CAP_TIME := 14.0
const SAVE_TIME := 3.0
const DOWN_TIME := 25.0
const TOUGH := [0.42, 0.55, 0.65]      # 小队受到的伤害

var run: Expedition
var kind := "raid"
var zone := 0                    # 目标在哪个包点
var point := Vector3.ZERO
var lead: Character              # 队长：真人；自动测试里是机器人
var mems := {}                   # Character -> 队员资料
var roster: Array = []           # 出发时的队员 [[角色, 资料]]
var body := {}                   # 队长倒下后正在用哪名队员的身子
var chief: Character
var chief_known := false
var alarm := -1.0                # 被发现多久了，负数表示还没有
var phase := 0                   # 拆弹关：0 去拆 1 撤离
var bomb_at := Vector3.ZERO
var exit_pos := Vector3.ZERO
var exit_t := 8.0
var wave := 0                    # 死守：第几波
var waves: Array = []
var next_wave := 12.0
var cap := 0.0                   # 死守：敌人占住据点多久
var downed: Array = []           # 还能救回来的人 {c, mem, pos, yaw, t, k, info, gear}
var scans := {}                  # 无人机标出的敌人 Character -> 截止时刻
var scan_t := 5.0
var shells := 0                  # 迫击炮还能叫几次
var _rounds: Array = []          # 飞在路上的炮弹 [剩余秒数, 落点]
var _more := 0.0                 # 下一批增援
var _queue := 0                  # 等着进场的人数
var _queue_t := 0.0
var _heal_t := 0.0
var _saved := {}                 # 这一关已经救过的人
var secs := 0.0
var win := false
var why := ""
var dead_now: Array = []         # 这一关没了的队员名字

func _init() -> void:
	exped = true

# ---------- 开局 ----------

func start_run(r: Expedition, human := true) -> void:
	run = r
	kind = r.kind()
	difficulty = r.diff
	brain = [ExpBrain.new(), ExpBrain.new()]
	for t in 2:
		brain[t].game = self
		brain[t].eg = self
		brain[t].team = t
	round_no = r.stage + 1
	zone = randi() % 2
	point = map.site_center(zone)
	_dm_points()
	shells = 2 if r.has("mortar") else 0
	# 小队
	lead = _new_char(1, 0)
	if human:
		lead.is_player = true
		player = lead
	else:
		_make_bot(lead)
		lead.controller.lvl = 1
	lead.display_name = "你" if human else "队长"
	_gear(lead, r.gun, ["flash", "he", "smoke"])
	var i := 1
	for m: Dictionary in r.alive():
		var c := _new_char(1, i)
		_make_bot(c)
		c.display_name = m.name
		c.controller.lvl = clampi(1 + m.rank + (1 if m.role == "assault" else 0), 1, 2)
		var ro: Dictionary = Expedition.ROLES[m.role]
		_gear(c, ro.gun, ro.nades)
		c.kit = m.role == "engineer"
		mems[c] = m
		roster.append([c, m])
		i += 1
	# 敌人先全部备好，之后只是一批批上场，打起来不会卡一下
	names = FOES.duplicate()
	names.shuffle()
	for k in POOL:
		var c := _new_char(0, k)
		_make_bot(c)
		_bench(c)
	_place_squad()
	brain[0].new_round()
	brain[1].new_round()
	match kind:
		"raid":
			_setup_raid()
		"hold":
			_setup_hold()
		"bomb":
			_setup_bomb()
	brain[1]._brief()
	state = State.FREEZE
	time_left = PREP
	buy_left = 0.0
	round_began.emit()

func _bench(c: Character) -> void:
	c.alive = false
	c.death_t = 99.0
	c.set_alive_collision(false)
	c.global_position = Vector3(0, -60, 0)
	c.reset_physics_interpolation()
	c.visible = false                      # 没上场的不画也不算
	c.process_mode = Node.PROCESS_MODE_DISABLED

func _gear(c: Character, gun: String, nades: Array) -> void:
	c.reset_gear()
	if gun != "":
		c.weapons[0] = Weapons.Inst.new(gun)
	for n: String in nades:
		c.nades.append(n)
	c.armor = 100
	c.helmet = true

func _place_squad() -> void:
	var sp: Array[Vector3] = map.spawns(0)
	var y := map.spawn_yaw(0)
	if kind == "hold":
		sp = map.plant_spots(zone)
		sp.append_array(map.spawns(1))
	var i := 0
	for c in team_chars(1, false):
		c.spawn(sp[i % sp.size()], y)
		i += 1

## 数量按难度增减
func _n(x: float) -> int:
	return maxi(1, roundi(x * [0.75, 1.0, 1.2][difficulty]))

func _setup_raid() -> void:
	var from: Vector3 = map.spawns(0)[0]
	var spots := map.hold_spots(zone)
	# 头目躲在深处：离得远，而且别处很难远远看见他
	var hide := {}
	for s: Dictionary in spots:
		var n := 0
		for p in dm_points:
			n += int(p.distance_to(s.pos) > 18.0 and _clear(p + Vector3.UP * 1.6, s.pos + Vector3.UP * 1.5))
		hide[s.pos] = _way(from, s.pos) - n * 4.0 + randf() * 8.0
	spots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return hide[a.pos] > hide[b.pos])
	chief = _foe(spots[0].pos, {k = "guard", spot = spots[0], stay = true}, 2)
	chief.display_name = "头目"
	chief.controller.lvl = difficulty
	chief.hp = 150
	_guards(zone, _n(3), [spots[0].pos])
	_guards(1 - zone, _n(2), [])
	_patrols(_n(2))

func _setup_bomb() -> void:
	var at := floor_at(map.plant_spots(zone).pick_random())
	bomb = {state = "planted", node = _bomb_node(at + Vector3.UP * 0.035, randf() * TAU), pos = at, t = FUSE, beep = 0.0, site = zone}
	bomb_at = at
	point = at
	exit_pos = map.spawns(1)[0]
	if _way(at, exit_pos) < 30.0:
		exit_pos = map.spawns(0)[0]
	_guards(zone, _n(4), [])
	_patrols(_n(2))

func _setup_hold() -> void:
	_ring(point, CAP_R, UiKit.ACC)
	waves = [_n(3), _n(3), _n(4), _n(5)]

## 地上的圈：据点、撤离点的范围
func _ring(at: Vector3, r: float, col: Color) -> void:
	var m := MeshInstance3D.new()
	var t := CylinderMesh.new()
	t.top_radius = r
	t.bottom_radius = r
	t.height = 0.08
	t.cap_top = false
	t.cap_bottom = false
	t.radial_segments = 48
	t.rings = 0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(col, 0.55)
	t.material = mat
	m.mesh = t
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	m.global_position = floor_at(at) + Vector3.UP * 0.05

func _guards(z: int, n: int, used: Array) -> void:
	var spots := map.hold_spots(z).filter(func(s: Dictionary) -> bool: return not s.pos in used)
	spots.shuffle()
	for i in mini(n, spots.size()):
		_foe(spots[i].pos, {k = "guard", spot = spots[i], stay = i == 0})

## 两人一组在中路来回走
func _patrols(n: int) -> void:
	var spots := map.hold_spots(2) + map.hold_spots(1 - zone)
	spots = spots.filter(func(s: Dictionary) -> bool: return team_chars(1).all(func(c: Character) -> bool: return s.pos.distance_to(c.global_position) > 30.0))
	if spots.is_empty():
		return
	var pts := []
	for i in n:
		if i % 2 == 0:
			spots.shuffle()
			pts = spots.slice(0, 4).map(func(s: Dictionary) -> Vector3: return s.pos)
		_foe(pts[0] + Vector3(randf_range(-0.8, 0.8), 0, randf_range(-0.8, 0.8)), {k = "patrol", pts = pts, i = 1 % pts.size()})

## 让一个替补上场。tier 越高装备越好
func _foe(pos: Vector3, job: Dictionary, tier := -1) -> Character:
	for c in chars:
		if c.team != 0 or c.alive or c.death_t < 5.0 or c == chief:
			continue
		if names.is_empty():
			names = FOES.duplicate()
			names.shuffle()
		c.display_name = names.pop_back()
		c.visible = true
		c.process_mode = Node.PROCESS_MODE_INHERIT
		c.reset_gear()
		var r := randf() + run.stage * 0.05 + (difficulty - 1) * 0.1
		if tier >= 2 or r > 0.62:
			c.weapons[0] = Weapons.Inst.new("k47")
		elif r > 0.50:
			c.weapons[0] = Weapons.Inst.new("s12")
		elif r > 0.22:
			c.weapons[0] = Weapons.Inst.new("v10")
		if tier >= 2 or randf() < 0.25 + 0.15 * run.stage:
			c.armor = 100
			c.helmet = tier >= 2 or randf() < 0.4
		if randf() < 0.3:
			c.nades.append(["he", "flash", "molly"].pick_random())
		c.controller.lvl = [0, 0 if randf() < 0.65 else 1, 1 if randf() < 0.75 else 2][difficulty]
		var nav := get_world_3d().navigation_map
		var p := NavigationServer3D.map_get_closest_point(nav, pos)
		brain[0].jobs[c] = job
		var look: Vector3 = job.spot.look if job.has("spot") else point
		var to := look - p
		c.spawn(Vector3(p.x, map.floor_height(p), p.z), atan2(-to.x, -to.z))
		return c
	return null

func _way(a: Vector3, b: Vector3) -> float:
	var seg := NavigationServer3D.map_get_path(get_world_3d().navigation_map, a, b, true)
	var l := 0.0
	for i in range(1, seg.size()):
		l += seg[i - 1].distance_to(seg[i])
	return l if seg.size() > 1 else 999.0

## 增援从哪冒出来：小队看不见、走过来也不太近的地方
func _entry(at: Vector3, near := 32.0) -> Vector3:
	var eyes := team_chars(1)
	var best := Vector3.INF
	var bs := INF
	for i in 24:
		var p: Vector3 = dm_points.pick_random()
		if eyes.any(func(c: Character) -> bool: return c.global_position.distance_to(p) < 20.0 or _clear(c.eye(), p + Vector3.UP * 1.5)):
			continue
		var d := _way(p, at)
		if d < near:
			continue
		var s := d + randf() * 14.0
		if s < bs:
			bs = s
			best = p
	return best if best != Vector3.INF else map.spawns(0)[0] if at.distance_to(map.spawns(0)[0]) > at.distance_to(map.spawns(1)[0]) else map.spawns(1)[0]

func alive_foes() -> int:
	return alive_count(0)

# ---------- 每帧 ----------

func _physics_process(dt: float) -> void:
	if state == State.IDLE or state == State.OVER:
		return
	clock += dt
	_tick += 1
	_burn_tick()
	if _tick % 8 == 0:
		_sight()
		_items_tick()
		_smoke_fire_tick()
	time_left -= dt
	match state:
		State.FREEZE:
			if time_left <= 0.0:
				state = State.LIVE
				time_left = {"raid": RAID_TIME, "hold": 0.0, "bomb": FUSE}[kind]
				Sfx.ui("round_start", -8.0)
		State.LIVE:
			secs += dt
			_live(dt)
		State.POST:
			if time_left <= 0.0:
				state = State.OVER
				run.finish(win, why, secs, _team_kills(), dead_now)
				match_over.emit(1 if win else 0)
				return
	if state == State.LIVE:
		_bomb_tick(dt)
	for t in 2:
		brain[t].tick(dt)

func _team_kills() -> int:
	var n := 0
	for c in team_chars(1, false):
		n += c.kills
	return n

func _live(dt: float) -> void:
	_care(dt)
	if state != State.LIVE:
		return
	if run.has("drone"):
		scan_t -= dt
		if scan_t <= 0.0:
			scan_t = 14.0
			_scan()
	for r: Array in _rounds.duplicate():
		r[0] -= dt
		if r[0] <= 0.0:
			_rounds.erase(r)
			_shell(r[1])
	if alarm >= 0.0:
		alarm += dt
	if _queue > 0:
		_queue_t -= dt
		if _queue_t <= 0.0:
			_queue_t = 0.5
			if _foe(_entry(_target()), {k = "hunt", at = Vector3.INF}):
				_queue -= 1
	match kind:
		"raid":
			_raid(dt)
		"hold":
			_hold_tick(dt)
		"bomb":
			_leave(dt)
	if state == State.LIVE and alive_count(1) == 0:
		_finish(false, "全队覆没")

func _target() -> Vector3:
	var l := team_chars(1)
	return lead.global_position if lead.alive else (l[0].global_position if not l.is_empty() else point)

func raise_alarm(p: Vector3) -> void:
	if state != State.LIVE or alarm >= 0.0:
		if alarm >= 0.0:
			brain[0].seen_pos = p
			brain[0].seen_t = clock
		return
	alarm = 0.0
	_more = 45.0
	brain[0].on_alarm(p)
	if kind != "hold" and phase == 0:
		tell("你们被发现了")
		Sfx.ui("round_start", -12.0)

func _raid(dt: float) -> void:
	if chief and not chief.alive:
		_finish(true, "头目已击毙")
		return
	if time_left <= 0.0:
		_finish(false, "头目跑了")
		return
	if alarm >= 0.0:
		_more -= dt
		if _more <= 0.0:
			_more = 40.0
			_queue += _n(2)
			tell("敌人的增援到了")

func _hold_tick(dt: float) -> void:
	var foes := alive_foes()
	if wave > 0 and wave >= waves.size() and foes == 0:
		_finish(true, "据点守住了")
		return
	if wave < waves.size():
		if wave > 0 and foes <= 1:
			next_wave = minf(next_wave, 14.0)
		next_wave -= dt
		if next_wave <= 0.0:
			_send(waves[wave])
			wave += 1
			next_wave = 50.0
			tell("第 %d 波，共 %d 波" % [wave, waves.size()])
			for c in team_chars(1):              # 趁间隙补满子弹
				for w: Weapons.Inst in c.weapons:
					if w and w.id != "knife":
						w.reserve = w.data().reserve
	time_left = next_wave if wave < waves.size() else 0.0
	# 据点里只剩敌人才算被占
	var inside := [0, 0]
	for c in chars:
		if c.alive and c.global_position.distance_to(point) < CAP_R:
			inside[c.team] += 1
	if inside[0] > 0 and inside[1] == 0:
		cap += dt
		if cap >= CAP_TIME:
			_finish(false, "据点被占了")
	else:
		cap = maxf(0.0, cap - dt * 0.5)

func _send(n: int) -> void:
	var doors := [_entry(point), _entry(point)]
	var spots: Array = map.plant_spots(zone)
	for i in n:
		var from: Vector3 = doors[i % 2]
		var via := []
		if i % 2 == 1:
			var r: Array = map.routes(zone).pick_random()
			var p: Vector3 = r[r.size() - 1] if r.size() < 2 else r[r.size() - 2]
			if _way(from, p) < _way(from, point) + 12.0:
				via.append(p)
		var a := randf() * TAU
		_foe(from + Vector3(cos(a), 0, sin(a)) * (0.6 + i * 0.25), {k = "rush", pos = spots[i % spots.size()], via = via})
	raise_alarm(point)

func _leave(dt: float) -> void:
	if phase == 0:
		time_left = bomb.get("t", 0.0)
		if alarm >= 0.0:
			_more -= dt
			if _more <= 0.0:
				_more = 40.0
				_queue += _n(1.5)
		return
	_more -= dt
	if _more <= 0.0 and time_left > 6.0:
		_more = 13.0
		if alive_foes() < 9:
			_queue += _n(3)
	var boss := lead if lead.alive else (null if team_chars(1).is_empty() else team_chars(1)[0])
	if boss and boss.global_position.distance_to(exit_pos) < EXIT_R:
		exit_t -= dt
		if exit_t <= 0.0:
			_go_home()
			return
	if time_left <= 0.0:
		_finish(false, "没赶上撤离")

## 上车：圈里的人走，其他人留下
func _go_home() -> void:
	for d: Dictionary in downed.duplicate():
		_gone(d.mem, d.info)
	downed.clear()
	for c in team_chars(1):
		if c.global_position.distance_to(exit_pos) >= EXIT_R + 2.0 and mems.has(c):
			_gone(mems[c], {left = true})
	_finish(true, "撤离成功")

func exit_spot(c: Character) -> Vector3:
	var a := c.bot_index * 1.5
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, exit_pos + Vector3(cos(a), 0, sin(a)) * 2.2)

func _finish(w: bool, reason: String) -> void:
	if state != State.LIVE:
		return
	win = w
	why = reason
	state = State.POST
	time_left = 4.5
	for d: Dictionary in downed:
		if w:                    # 打赢了，倒下的人也能抬回来
			continue
		_gone(d.mem, d.info)
	downed.clear()
	banner.emit("任务完成" if w else "任务失败", reason, 1 if w else 0)
	Sfx.ui("round_win" if w else "round_lose", -4.0)

func _end_round(_win_team: int, reason: String) -> void:
	if reason == "bomb":
		_finish(false, "炸药包爆炸了")

func _check_elim() -> void:
	pass

func defused(c: Character) -> void:
	bomb.state = "defused"
	c.rec.defuses += 1
	Sfx.at("bomb_defused", bomb.pos, 60.0)
	bomb_event.emit("defused")
	phase = 1
	time_left = LEAVE_TIME
	_ring(exit_pos, EXIT_R, UiKit.GOOD)
	_more = 6.0
	raise_alarm(bomb.pos)
	brain[1].order = {kind = "follow"} if lead.is_player else {}
	brain[1].defuser = null
	brain[1]._later(brain[1]._talker(), "leave", "拆掉了，撤！去%s" % brain[1]._place(exit_pos), 0.4, 5.0)
	banner.emit("炸药包已拆除", "赶到撤离点", 1)

# ---------- 队员的生死 ----------

func _kill(v: Character, a: Character, id: String, head: bool, wallbang: bool, dir: Vector3) -> void:
	var gear := {}
	var info := {}
	if v.team == 1:
		gear = {weapons = v.weapons.duplicate(), nades = v.nades.duplicate(), armor = v.armor, helmet = v.helmet, kit = v.kit}
		info = {by = a.display_name if a and a != v else "", w = id, head = head, place = map.area_name(v.global_position), dist = a.global_position.distance_to(v.global_position) if a else 0.0}
	super(v, a, id, head, wallbang, dir)
	if v.team == 0:
		if a and a.team == 1:
			if mems.has(a):
				mems[a].kills += 1
			elif a == lead and body.is_empty():
				run.leader_kills += 1
			elif a == lead:
				body.kills += 1
			if a == lead and run.has("rush"):
				a.hp = mini(100, a.hp + 20)
				a.haste = 1.28
				a.set_meta("haste_t", clock + 4.0)
		return
	var mem: Dictionary = body if v == lead else mems.get(v, {})
	var key := v.display_name if v != lead else "lead"
	if run.has("revive") and not _saved.has(key) and state == State.LIVE:
		downed.append({c = v, mem = mem, pos = v.global_position, yaw = v.yaw, t = DOWN_TIME, k = 0.0, info = info, gear = gear, by = null})
		if v != player:
			tell("%s 倒下了，%d 秒内还能救" % [v.display_name, int(DOWN_TIME)])
	else:
		_gone(mem, info)

## 这名队员真的没了
func _gone(m: Dictionary, info: Dictionary) -> void:
	if m.is_empty() or not m.alive:
		return
	m.alive = false
	m.died = info.duplicate()
	m.died.stage = run.stage
	m.died.map = run.map_id()
	dead_now.append(m.name)
	lost.emit(m)

func can_save(c: Character) -> bool:
	return downed.any(func(d: Dictionary) -> bool: return d.c == c)

func down_near(c: Character) -> Dictionary:
	var best := {}
	var bd := INF
	for d: Dictionary in downed:
		var l: float = d.pos.distance_to(c.global_position)
		if l < bd:
			bd = l
			best = d
	return best

## 救人、回血、加速到时
func _care(dt: float) -> void:
	for d: Dictionary in downed.duplicate():
		d.t -= dt
		d.by = null
		for c in team_chars(1):
			if c.cmd.use and c.global_position.distance_to(d.pos) < 1.9 and down_near(c) == d:
				d.by = c
		d.k = maxf(0.0, d.k + (dt if d.by else -dt))
		if d.by:
			d.t += dt                    # 正在救就不会咽气
		if d.k >= SAVE_TIME:
			downed.erase(d)
			_revive(d)
		elif d.t <= 0.0:
			downed.erase(d)
			_gone(d.mem, d.info)
	if lead.haste > 1.0 and clock > lead.get_meta("haste_t", 0.0):
		lead.haste = 1.0
	_heal_t -= dt
	if _heal_t > 0.0:
		return
	_heal_t = 0.25
	var medic: Character = null
	for c in mems:
		if c.alive and mems[c].role == "medic":
			medic = c
	if lead.alive and body.get("role", "") == "medic":
		medic = lead
	for c in team_chars(1):
		var last: float = -99.0
		for h: Array in c.hits_from.values():
			last = maxf(last, h[1])
		if clock - last < 5.0 or c.hp >= 100:
			continue
		if medic and medic.global_position.distance_to(c.global_position) < 12.0:
			c.hp = mini(100, c.hp + 2)
		elif c.hp < 70:                     # 自己包扎好不全
			c.hp += 1

func _revive(d: Dictionary) -> void:
	var c: Character = d.c
	_saved[c.display_name if c != lead else "lead"] = true
	c.weapons = d.gear.weapons
	c.nades = d.gear.nades
	var ammo: Array = c.weapons.map(func(w: Weapons.Inst) -> int: return w.ammo + w.reserve if w and w.id != "knife" else 0)
	c.spawn(d.pos, d.yaw)
	for i in 3:                            # 救回来不等于补满子弹
		var w: Weapons.Inst = c.weapons[i]
		if w and w.id != "knife":
			w.ammo = clampi(ammo[i], mini(w.data().mag, 10), w.data().mag)
			w.reserve = maxi(ammo[i] - w.ammo, 0)
	c.hp = 45
	c.armor = d.gear.armor
	c.helmet = d.gear.helmet
	c.kit = d.gear.kit
	c.spawn_protect = 1.5
	Sfx.at("pickup", c.global_position, 14.0)
	revived.emit(c)
	if c != player:
		tell("%s 被救回来了" % c.display_name)

func take_over(p: Character, b: Character) -> bool:
	if not can_take_over(p, b):
		return false
	var m: Dictionary = mems.get(b, {})
	super(p, b)
	downed = downed.filter(func(d: Dictionary) -> bool: return d.c != p)      # 队长的伤等打完再治
	body = m
	mems.erase(b)
	brain[1]._spots.erase(b)
	return true

func use_taken(c: Character) -> bool:
	return super(c) or not downed.is_empty() and downed.any(func(d: Dictionary) -> bool: return d.pos.distance_to(c.global_position) < 1.9)

## 打完之后谁也不会再受伤
func damage(v: Character, a: Character, dmg: int, id: String, grp: int, dir: Vector3, wallbang := false) -> void:
	if state == State.POST or state == State.FREEZE:
		return
	if v.team == 1 and a and a.team == 0:       # 特勤的防护更好：以少打多，不至于一枪就没
		dmg = maxi(1, roundi(dmg * TOUGH[difficulty]))
	super(v, a, dmg, id, grp, dir, wallbang)

# ---------- 声音、强化、指令 ----------

func hushed(c: Character) -> bool:
	return c.team == 1 and run.has("quiet")

func noise(pos: Vector3, radius: float, src: Character) -> void:
	var shot := radius >= 50.0
	if shot and hushed(src):
		radius = 18.0
	super(pos, radius, src)
	if shot and src.team == 1 and alarm < 0.0 and state == State.LIVE:
		for c in team_chars(0):
			if c.global_position.distance_to(pos) < radius * 0.9 and not brain[0].alert.has(c):
				brain[0].seen_pos = pos
				brain[0].seen_t = clock
				brain[0].alert[c] = clock + (1.2 if radius > 30.0 else 2.2)
				return

func _scan() -> void:
	var n := 0
	for e in team_chars(0):
		if e.global_position.distance_to(_target()) < 50.0:
			scans[e] = clock + 4.0
			spotted[e] = clock + 4.0
			n += 1
			if e == chief:
				chief_known = true
	if n > 0 and player:
		Sfx.ui("ui_click", -10.0)

func can_buy(_c: Character) -> bool:
	return false

func order(c: Character, i: int) -> void:
	if not c.alive or state not in [State.LIVE, State.FREEZE] or clock < c.get_meta("order_cd", 0.0):
		return
	if i == 2:
		_call_mortar(c)
		return
	if brain[1]._bots().is_empty():
		return
	c.set_meta("order_cd", clock + 0.6)
	if i == 1:
		var p := _aim_floor(c)
		if p == Vector3.INF:
			tell("那里过不去", c)
			return
		say_radio(c, "守住%s" % brain[1]._place(p).strip_edges())
		brain[1].command_go(c, p)
		return
	say_radio(c, ORDERS[i][2])
	brain[1].command(c, ORDERS[i][0])

## 准星指着的地面；指着墙就取墙根
func _aim_floor(c: Character) -> Vector3:
	var h := _world_ray(c.eye(), c.eye() + c.aim_dir() * 70.0)
	if h.is_empty():
		return Vector3.INF
	var p := floor_at(h.position + h.normal * 0.5)
	var q := NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, p)
	return q if q.distance_to(p) < 3.5 else Vector3.INF

func _call_mortar(c: Character) -> void:
	if shells <= 0:
		tell("没有炮火支援" if not run.has("mortar") else "炮弹用完了", c)
		return
	if state != State.LIVE:
		return
	var p := _aim_floor(c)
	if p == Vector3.INF or not _world_ray(p + Vector3.UP * 40.0, p + Vector3.UP * 0.5).is_empty() or map.is_roofed(int(p.x / GameMap.CELL), int(p.z / GameMap.CELL)):
		tell("那里有遮挡，炮弹打不进去", c)
		return
	c.set_meta("order_cd", clock + 1.0)
	shells -= 1
	say_radio(c, "请求炮火，%s" % brain[1]._place(p).strip_edges())
	for i in 6:
		var a := randf() * TAU
		_rounds.append([3.0 + i * 0.35, p + Vector3(cos(a), 0, sin(a)) * sqrt(randf()) * 4.5])

func _shell(p: Vector3) -> void:
	p = floor_at(p + Vector3.UP * 0.5)
	_fx("explosion", [p + Vector3.UP * 0.3, false])
	Sfx.at("he_explode", p, 180.0, 6.0)
	_shake(p, 26.0, 0.9)
	for c in chars:
		if not c.alive:
			continue
		var d := c.chest_pos().distance_to(p + Vector3.UP * 0.5)
		if d < 7.0 and _clear(p + Vector3.UP * 0.5, c.chest_pos()):
			var k := 1.0 if c.team == 0 else 0.45       # 自己人听见喊话会卧倒
			damage(c, lead if c.team == 0 else null, int(130.0 * k * exp(-d * d / 16.0)), "he", 1, (c.chest_pos() - p).normalized())
	if alarm < 0.0:
		raise_alarm(p)

## 雷达上的标记 [位置, 字, 颜色]
func radar_marks() -> Array:
	var out := []
	match kind:
		"raid":
			if chief_known and chief and chief.alive and spotted.get(chief, 0.0) > clock:
				out.append([chief.global_position, "头目", UiKit.BAD])
			elif not chief_known:
				for z in 2:
					out.append([map.site_center(z), "AB"[z], UiKit.ACC])
			else:
				out.append([map.site_center(zone), "AB"[zone], UiKit.ACC])
		"hold":
			out.append([point, "守", UiKit.ACC])
		"bomb":
			if phase == 0:
				out.append([bomb.get("pos", point), "包", UiKit.ACC])
			else:
				out.append([exit_pos, "撤", UiKit.GOOD])
	for d: Dictionary in downed:
		out.append([d.pos, "救", UiKit.BAD])
	return out
