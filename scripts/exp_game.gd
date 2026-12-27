class_name ExpGame
extends Game
## 远征的一关：小队（team 1）对一整个据点（team 0）。没有回合、没有钱，死了的队员不会回来。

const FOES := ["刀疤", "麻子", "土狼", "独眼", "瘸子", "山猫", "蝎子", "黄牙", "铁头", "烂泥", "老鸦", "花斑", "骆驼", "胡狼", "钉子", "火药", "生铁", "沙蛇", "断指", "秃鹫"]
const POOL := 14                 # 同时在场的敌人上限
const PREP := 6.0
const RAID_TIME := 300.0
const FUSE := 200.0
const LEAVE_TIME := 110.0        # 拆完后撤离点最多等多久
const EXIT_R := 5.0
const GATE_R := 15.0               # 死守：离据点这么远算“口子”
const CAP_R := 6.0
const CAP_TIME := 14.0
const SAVE_TIME := 3.0
const SAVE_R := 1.9
const PARTY := 4                 # 联机最多几名真人
const DOWN_TIME := 25.0
const PICK := 40                 # 命令编号从这里起是挑强化
const HURT_HP := 75              # 带伤的人最多这么多血
const TOUGH := [0.42, 0.51, 0.55]      # 小队受到的伤害

var run: Expedition
var kind := "raid"
var zone := 0                    # 目标在哪个包点
var point := Vector3.ZERO
var lead: Character              # 队长：单机是玩家，联机是房主；自动测试里是机器人
var mems := {}                   # Character -> 他现在是谁（队长、队员或补充兵的资料）。接管之后换成那名队员的
var roster: Array = []           # 出发时的所有人 [[角色, 资料]]
var chief: Character
var chief_known := false
var alarm := -1.0                # 被发现多久了，负数表示还没有
var phase := 0                   # 拆弹关：0 去拆 1 撤离
var bomb_at := Vector3.ZERO
var exit_pos := Vector3.ZERO
var exit_t := 8.0
var leaving := false
var wave := 0                    # 死守：第几波
var waves: Array = []
var next_wave := SETUP
var doors: Array = []            # 死守：下一波在哪些地方集合
var ways: Array = []             # 死守：下一波从哪几个口子进来
var gates: Array = []            # 死守：据点所有的口子 {at, name, from, used}
const SETUP := 25.0              # 第一波之前的布置时间
var last_t := 0.0                # 最后一波打了多久
const LAST_CALL := 60.0
var cap := 0.0                   # 死守：敌人占住据点多久
var downed: Array = []           # 还能救回来的人 {c, mem, pos, yaw, t, k, info, gear}
var gear: ExpGear                # 主动道具
var start := Vector3.ZERO        # 小队从哪进来
var job: ExpJobs                 # 伏击、搜刮、营救、指挥部
var nt: ExpTown                  # 一镇一夜
var things: Array = []           # 摆在地上、大家都看得见的东西 [种类, 位置, 朝向, 状态]
var loud_t := -99.0              # 小队最近一次暴露自己的时刻
var intel := ""
var _more := 0.0                 # 下一批增援
var _queue := 0                  # 等着进场的人数
var _queue_t := 0.0
var _from := Vector3.INF         # 正在进场的这一组从哪来
var _heal_t := 0.0
var _rings: Array = []
var secs := 0.0
var win := false
var why := ""
var dead_now: Array = []         # 这一关没了的队员名字

func _init() -> void:
	exped = true

# ---------- 开局 ----------

## 单机。human 为 false 时全是机器人（自动测试）
func start_run(r: Expedition, human := true) -> void:
	r.humans = 1
	r.cards = []
	if human:                               # 打到一半退出，下次从这一关开头接着打
		r.save(false)
	_begin_run(r, [{peer = 0, name = "你", m = r.captain}] if human else [])

## 联机：party 是 [{peer, name, token, slot}]，第一个是房主
func start_party(r: Expedition, party: Array) -> void:
	net = true
	r.humans = party.size()
	var here := party.map(func(p: Dictionary) -> String: return p.token)
	for m: Dictionary in r.members + r.recruits:
		m.by = ""
	var l := []
	for p: Dictionary in party:
		var m: Dictionary = r.captain if p.peer == 1 else r.seat(p.token, p.name, here, int(p.get("slot", 0)) - 1)
		m.by = p.name
		r.equip(m, p.get("gun", ""), p.get("spec", ""))
		l.append({peer = p.peer, name = p.name, m = m})
	r.cards = []
	r.save(true)
	_begin_run(r, l)

func _begin_run(r: Expedition, party: Array) -> void:
	run = r
	if r.daily != "":                       # 每日远征：包点、出发点、敌人站位也都一样
		seed(hash("%s %d" % [r.daily, r.stage]))
	xs = ExpState.new(self)
	kind = r.kind()
	difficulty = r.diff
	r.cards = []
	intel = r.now.intel
	gear = ExpGear.new(self)
	job = ExpJobs.new(self)
	if kind == "town":
		nt = ExpTown.new(self)
	foes = ExpFoes.new(self)
	tact = ExpTactics.new(self)
	brain = [ExpBrain.new(), ExpBrain.new()]
	for t in 2:
		brain[t].game = self
		brain[t].eg = self
		brain[t].team = t
	round_no = r.stage + 1
	zone = randi() % 2
	point = map.site_center(zone)
	_dm_points()
	# 小队：队长、还活着的队员、补充兵
	var fell: bool = not r.captain.alive       # 联机时队长上一关没救回来，这一关只有基本的枪
	r.captain.alive = true
	var squad := [r.captain] + r.alive()
	for q: Dictionary in party:
		if q.m.role == "recruit":
			squad.append(q.m)
	for m: Dictionary in squad:
		var at: int = Expedition.look(m.name) if m.role != "lead" else 0      # 长相跟着名字走
		while roster.any(func(q: Array) -> bool: return q[0].bot_index == at):
			at += 3
		var c := _new_char(1, at)
		var ro: Dictionary = Expedition.ROLES["recruit" if fell and m.role == "lead" else m.role]
		var by := party.filter(func(q: Dictionary) -> bool: return is_same(q.m, m))
		if by.is_empty():
			_make_bot(c)
			_bot_is(c, m)
		elif by[0].peer > 0:
			_make_human(c, by[0].peer, by[0].name)
		else:
			c.is_player = true
			c.display_name = by[0].name
			player = c
		var real: bool = not by.is_empty() or m.role == "lead"
		if not by.is_empty():
			souls[c.cid] = m
		var bag: Array = ro.nades
		if real and m.role != "recruit" and not (fell and m.role == "lead"):
			bag = Expedition.KIT + (["he", "inc"] if Expedition.spec(m) == "engineer" else [])
		_gear(c, m.gun if real and m.gun != "" and ro.name != "补充兵" else ro.gun, bag + (["he"] if r.stock else []) + (["inc", "inc"] if owns(c, "fire") else []))
		if owns(c, "fire"):
			c.set_meta("fire_set", true)
		c.kit = Expedition.spec(m) == "engineer"
		m.saved = false
		mems[c] = m
		roster.append([c, m])
	lead = roster[0][0]
	gear.fill()
	# 敌人先全部备好，之后只是一批批上场，打起来不会卡一下
	names = FOES.duplicate()
	names.shuffle()
	for k in POOL:
		var c := _new_char(0, k)
		_make_bot(c)
		_bench(c)
	_place_squad()
	_hush()
	brain[0].new_round()
	brain[1].new_round()
	match kind:
		"raid":
			_setup_raid()
		"hold":
			_setup_hold()
		"bomb":
			_setup_bomb()
		"town":
			nt.setup()
		_:
			job.setup()
	if kind != "town":
		foes.setup()
	if intel == "snipe":                     # 几名敌人换成狙击枪，守得远远的
		var l := team_chars(0).filter(func(c: Character) -> bool: return c != chief and c.special == "" and brain[0].jobs[c].k == ("patrol" if kind == "ambush" else "guard"))
		for c in l.slice(0, _n(2)):
			_snipe(c)
	for c in team_chars(1):
		if mems.has(c) and mems[c].hurt:
			c.hp = HURT_HP
	if r.daily != "":
		randomize()
	brain[1]._brief()
	state = State.FREEZE
	time_left = PREP
	buy_left = 0.0
	xs.pull(self)
	xs.draw_rings()
	xs.draw_things()
	round_began.emit()

# ---------- 每个人自己的本事 ----------

var souls := {}                  # 角色编号 -> 真人自己的资料。接管别人的身体，本事还是自己的

func perks_of(c: Character) -> Array:
	return souls[c.cid].perks if c.is_player and souls.has(c.cid) else run.perks

func owns(c: Character, p: String) -> bool:
	return c.team == 1 and p in perks_of(c)

## 某种打法凑够几样了
func set_n(c: Character, style: String) -> int:
	return Expedition.style_n(perks_of(c), style) if c.team == 1 else 0

func spec_of(c: Character) -> String:
	if c.is_player and souls.has(c.cid):
		return Expedition.spec(souls[c.cid])
	return Expedition.spec(mems[c]) if mems.has(c) else ""

## 神枪手：准星压住敌人半秒就标出来
var _eyed := {}
func _spot(dt: float) -> void:
	for c in people():
		if spec_of(c) != "sniper":
			continue
		var hit: Character = null
		for e in team_chars(0):
			var to := e.chest_pos() - c.eye()
			if xs.scanned(e) < 1.0 and to.length() < 90.0 and to.normalized().dot(c.aim_dir()) > cos(atan(0.6 / maxf(to.length(), 1.0)) + 0.008) and visible_between(c.eye(), e.chest_pos()):
				hit = e
				break
		var was: Array = _eyed.get(c.cid, [null, 0.0])
		_eyed[c.cid] = [hit, was[1] + dt if hit and was[0] == hit else 0.0]
		if hit and _eyed[c.cid][1] >= 0.5:
			_eyed.erase(c.cid)
			xs.scan([hit.cid], 6.0)

## 夜里只看得清近处；枪口的火光、打着的手电老远就看得见
func sight(e: Character) -> float:
	if hush and e.team == 1:
		return 18.0
	if clock - e.flash_t < 1.5:
		return 95.0
	var k := murk()
	return lerpf(95.0, 45.0 if e.lamp else (24.0 if e.crouch < 0.5 else 17.0), k) * (0.75 if nt and nt.black and not e.lamp else 1.0)

## 有多黑：0 白天 1 深夜
func murk() -> float:
	return nt.dark if nt else float(intel == "night")

## 敌人打着手电巡逻，猎手和拿狙击枪的不开；机器人队员不开
func _lamps() -> void:
	for c in chars:
		if c.controller is Bot:
			c.cmd.lamp = murk() > 0.45 and c.team == 0 and c.special not in ["hunter", "ying"] and c.cur != "n96" and not c.bound

## 潜入凑两样：敌人反应慢
func shy(e: Character) -> float:
	return (1.6 if alarm < 0.0 else 1.2) if set_n(e, "sneak") >= 2 else 1.0

## 机器人扮演这名队员
func _bot_is(c: Character, m: Dictionary) -> void:
	c.display_name = m.name
	c.controller.lvl = clampi(1 + m.rank + (1 if m.role == "assault" else 0), 1, 2) if m.role not in ["lead", "recruit"] else 1

# ---------- 联机：中途进出 ----------

## 回来的人接回原来的角色；新来的人接一名机器人队员；没有机器人就先观战，下一关以补充兵上场
func join(peer: int, who: String, seat := -1, kept := []) -> Character:
	var token := Net.token(peer)
	var c: Character = chars[seat] if seat >= 0 and chars[seat].team == 1 else null
	var at_end := state == State.OVER
	if c == null and not at_end:
		var free: Array = team_chars(1).filter(func(b: Character) -> bool: return not b.is_player and mems.has(b))
		free.sort_custom(func(a: Character, b: Character) -> bool: return int(_right(a, token)) * 2 - int(a.cid in kept) > int(_right(b, token)) * 2 - int(b.cid in kept))
		c = free[0] if not free.is_empty() else null
	if c == null:
		c = _new_char(1, team_chars(1, false).size())
		c.reset_gear()
		c.alive = false
		c.death_t = 9.0
		c.set_alive_collision(false)
		c.global_position = map.spawns(0)[0] + Vector3.DOWN * 60.0
	elif mems.has(c) and mems[c].role not in ["lead", "recruit"]:
		if mems[c].who == "" or not Net.has_token(mems[c].who):
			mems[c].who = token
		mems[c].by = who if mems[c].who == token else mems[c].by
	var was := c.display_name
	var own := run.person(token)
	if own.is_empty() and mems.has(c):
		own = mems[c]
	if not own.is_empty():
		own.by = who
		if own.perks.is_empty():
			own.perks = run.perks.duplicate()
		souls[c.cid] = own
	else:                                  # 没有空位，先看着：下一关以补充兵上场
		souls.erase(c.cid)
	_make_human(c, peer, who)
	gear.hand(c)
	names.erase(was)
	c.epoch += 1
	return c

func _right(c: Character, token: String) -> bool:
	return token != "" and mems[c].who == token

func leave(peer: int) -> void:
	var c := by_peer(peer)
	if c == null:
		return
	if c.controller:
		c.controller.queue_free()
		c.controller = null
	var m: Dictionary = mems.get(c, {name = "补充兵", role = "recruit", rank = 0})
	names.append(m.name)
	_make_bot(c)
	c.cmd = Cmd.new()
	c.epoch += 1
	m.by = ""
	_bot_is(c, m)
	if Net.host:
		Net.host.ev(Net.host.char_info(c))
	if c.alive:
		c.controller.on_spawn()

## 活着的真人
func people() -> Array[Character]:
	var out: Array[Character] = []
	for c in chars:
		if c.team == 1 and c.is_player and c.alive:
			out.append(c)
	return out

func call_name(c: Character) -> String:
	return "队长" if not net and c == lead else c.display_name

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
	var sp: Array = []
	var y := map.spawn_yaw(0)
	if kind == "hold":
		sp = map.plant_spots(zone)
		sp.append_array(map.spawns(1))
	elif kind == "town":                     # 离指挥部最远的几处随便挑；接着打就从刚做完的那处出发
		var hq: Vector3 = floor_at(map.places.filter(func(p: Dictionary) -> bool: return p.k == "hq")[0].at)
		var was: String = run.now.get("town", {}).get("at", "")
		if was != "":
			sp = _around(NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, map.places.filter(func(p: Dictionary) -> bool: return p.k == was)[0].at))
		else:
			var l := ways_in().duplicate()
			l.sort_custom(func(a: Vector3, b: Vector3) -> bool: return _way(a, hq) > _way(b, hq))
			sp = _around(l.slice(0, 2).pick_random())
		var seg := NavigationServer3D.map_get_path(get_world_3d().navigation_map, sp[0], hq, true)
		if seg.size() > 1:
			y = atan2(sp[0].x - seg[1].x, sp[0].z - seg[1].z)
	else:
		var l := ways_in().filter(func(p: Vector3) -> bool: return _way(p, point) > 24.0 and (kind != "ambush" or _way(p, map.spawns(1)[0]) > 45.0))
		sp = _around(l.pick_random() if not l.is_empty() else map.spawns(0)[0])
		var seg := NavigationServer3D.map_get_path(get_world_3d().navigation_map, sp[0], point, true)
		var to: Vector3 = (seg[mini(1, seg.size() - 1)] if seg.size() > 1 else point) - sp[0]
		if to.length() > 0.5:
			y = atan2(-to.x, -to.z)
	start = sp[0]
	var i := 0
	for c in team_chars(1, false):
		c.spawn(sp[i % sp.size()], y)
		i += 1

## 小队还在出发的地方、一枪没开：远处的敌人不会注意到，巡逻的走到跟前才会
var hush := false
var _eyes: Array = []            # 出发时能从哪些地方往外看：每个人站的位置，加上往目标走的头几步
func _hush() -> void:
	hush = kind != "hold"
	_eyes = team_chars(1).map(func(c: Character) -> Vector3: return c.global_position)
	var seg := NavigationServer3D.map_get_path(get_world_3d().navigation_map, start, point, true)
	var l := 0.0
	for i in range(1, seg.size()):
		var d := seg[i].distance_to(seg[i - 1])
		if l + d >= 7.0:
			_eyes.append(seg[i - 1].lerp(seg[i], (7.0 - l) / d))
			break
		l += d

func _hush_tick() -> void:
	hush = hush and alarm < 0.0 and not team_chars(1).any(func(c: Character) -> bool: return c.global_position.distance_to(start) > 7.0 or clock - c.flash_t < 0.5)

## 出发的地方看不见这里
func dark(p: Vector3) -> bool:
	return not _eyes.any(func(e: Vector3) -> bool: return _clear(e + Vector3.UP * 1.65, p + Vector3.UP * 1.5) or _clear(e + Vector3.UP * 1.65, p + Vector3.UP * 0.9))

## 开局站人的位置：出发的地方看不见的排在前面，已经站了人的排在最后
func _posts(z: int) -> Array:
	var l := map.hold_spots(z)
	l.shuffle()
	var out := [[], [], []]
	for s: Dictionary in l:
		var full := team_chars(0).any(func(c: Character) -> bool: return c.global_position.distance_to(s.pos) < 1.2)
		out[2 if full else 0 if dark(s.pos) else 1].append(s)
	for s: Dictionary in out[1]:             # 这处会被一眼看见：换到旁边的暗处
		for p in dm_points:
			if p.distance_to(s.pos) < 14.0 and dark(p) and out[0].all(func(o: Dictionary) -> bool: return o.pos.distance_to(p) > 3.0):
				s.pos = p
				out[0].append(s)
				break
	out[1] = out[1].filter(func(s: Dictionary) -> bool: return not s in out[0])
	return out[0] + out[1] + out[2]

## 小队能从哪几处进来：离两个包点都不近，守军站的地方看不见，彼此隔得远。第一处总是原来的出发点
static var _ins := {}
func ways_in() -> Array:
	if _ins.has(map_id):
		return _ins[map_id]
	if not map.start_pts.is_empty():         # 新镇子排布局时就挑好了
		_ins[map_id] = map.starts()
		return _ins[map_id]
	var posts := map.hold_spots(0) + map.hold_spots(1) + map.hold_spots(2)
	var out: Array = [floor_at(map.spawns(0)[0])]
	var l := []
	for p in dm_points:
		if posts.any(func(s: Dictionary) -> bool: return s.pos.distance_to(p) < 20.0 or s.pos.distance_to(p) < 95.0 and _clear(p + Vector3.UP * 1.6, s.pos + Vector3.UP * 1.5)):
			continue
		if minf(_way(p, map.site_center(0)), _way(p, map.site_center(1))) < 26.0 or _around(p).size() < 5:
			continue
		l.append(p)
	while out.size() < 3 and not l.is_empty():
		var far := func(p: Vector3) -> float: return out.map(func(o: Vector3) -> float: return _way(p, o)).min()
		var best: Vector3 = l[0]
		for p: Vector3 in l:
			if far.call(p) > far.call(best):
				best = p
		if far.call(best) < 16.0:
			break
		out.append(best)
		l.erase(best)
	_ins[map_id] = out
	return out

## 一处周围站得下五个人的位置
func _around(p: Vector3) -> Array:
	var out := [p]
	var nav := get_world_3d().navigation_map
	for r: float in [1.3, 2.2]:
		for i in 8:
			var q := NavigationServer3D.map_get_closest_point(nav, p + Vector3(cos(i * TAU / 8), 0, sin(i * TAU / 8)) * r)
			q.y = map.floor_height(q)
			if out.size() < 6 and absf(q.y - p.y) < 0.6 and _clear(p + Vector3.UP, q + Vector3.UP) and out.all(func(o: Vector3) -> bool: return o.distance_to(q) > 1.0):
				out.append(q)
	return out

## 数量按难度增减
func _n(x: float) -> int:
	return maxi(1, roundi((x + (1 if intel == "crowd" and x >= 2.0 else 0)) * [0.75, 1.0, 1.0][difficulty] * [1.0, 1.0, 1.0, 1.15, 1.3][clampi(run.humans, 0, 4)]))

func _setup_raid() -> void:
	var from := start
	var spots := _posts(zone)
	# 头目躲在深处：离得远，而且别处很难远远看见他
	var hide := {}
	for s: Dictionary in spots:
		var n := 0
		for p in dm_points:
			n += int(p.distance_to(s.pos) > 18.0 and _clear(p + Vector3.UP * 1.6, s.pos + Vector3.UP * 1.5))
		hide[s.pos] = _way(from, s.pos) - n * 4.0 - (0.0 if dark(s.pos) else 99.0)
	spots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return hide[a.pos] > hide[b.pos])
	spots = spots.slice(0, 5)                # 藏得最好的几处里随便挑，不然每次都在老地方
	spots.shuffle()
	chief = _foe(spots[0].pos, {k = "guard", spot = spots[0], stay = true}, 2)
	chief.display_name = "头目"
	chief.controller.lvl = difficulty
	chief.hp = 150
	_tell_name(chief)
	_guards(zone, _n(3), [spots[0].pos])
	_guards(1 - zone, _n(2), [])
	_patrols(_n(2))

func _setup_bomb() -> void:
	var at := floor_at(map.plant_spots(zone).pick_random())
	bomb = {state = "planted", node = _bomb_node(at + Vector3.UP * 0.035, randf() * TAU), pos = at, t = FUSE, beep = 0.0, site = zone}
	bomb_at = at
	point = at
	set_exit([at])
	_guards(zone, _n(4), [])
	_patrols(_n(2))

## 撤离点：离这些地方都别太近
func set_exit(from: Array) -> void:
	var near := func(e: Vector3) -> float: return from.map(func(p: Vector3) -> float: return _way(p, e)).min()
	var ends := (ways_in() + [map.spawns(1)[0]]).filter(func(e: Vector3) -> bool: return kind == "hold" or e.distance_to(start) > 15.0)      # 不回到出发的地方
	var ok := ends.filter(func(e: Vector3) -> bool: return near.call(e) >= 30.0)
	if ok.is_empty():                        # 都不够远就挑最远的
		ends.sort_custom(func(a: Vector3, b: Vector3) -> bool: return near.call(a) > near.call(b))
		ok = ends.slice(0, 1) if not ends.is_empty() else [start]
	exit_pos = ok.pick_random()

func _snipe(c: Character) -> void:
	c.weapons[0] = Weapons.Inst.new("n96")
	c.select("n96", true)

func _setup_hold() -> void:
	_ring(point, CAP_R, UiKit.ACC)
	waves = [_n(3), _n(3), _n(4), _n(5)] if run.heat() < 1.0 else [_n(3), _n(4), _n(4), _n(5)]
	_find_gates()

## 从全图各处走到据点，看最后都从哪几个口子进来
func _find_gates() -> void:
	gates = []
	var nav := get_world_3d().navigation_map
	for p in dm_points:
		var seg := NavigationServer3D.map_get_path(nav, p, point, true)
		var l := 0.0
		var at := Vector3.INF
		var far := []                         # 口子再往外一点的地方，用来起名字
		for i in range(seg.size() - 1, 0, -1):
			var d := seg[i].distance_to(seg[i - 1])
			var t := 1.0
			while t <= d:
				var q := seg[i].lerp(seg[i - 1], t / d)
				if at == Vector3.INF and l + t >= GATE_R:
					at = q
				if l + t >= GATE_R:
					far.append(q)
				t += 1.0
			l += d
		if l < 30.0:
			continue
		var g := {}
		for o: Dictionary in gates:
			if o.at.distance_to(at) < 6.0:
				g = o
		if g.is_empty():
			g = {at = at, from = [], used = randf() * 0.5, far = far}
			gates.append(g)
		g.from.append(p)
	gates = gates.filter(func(o: Dictionary) -> bool: return o.from.size() > 2)
	var names_ := []
	for o: Dictionary in gates:
		o.name = ""
		for q: Vector3 in o.far:
			var n: String = brain[1]._place(q).strip_edges()
			if n != "附近" and n != "AB"[zone] + " 点" and not n in names_:
				o.name = n
				names_.append(n)
				break
		o.erase("far")

## 下一波走哪几个口子：最近没用过的优先。头一波一路，中间两路，最后一波从所有口子来
func _plan_wave() -> void:
	doors = []
	ways = []
	var l := gates.duplicate()
	l.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.used < b.used)
	var eyes := team_chars(1)
	for o: Dictionary in l.slice(0, 1 if wave == 0 or wave == 1 and l.size() < 3 else (3 if wave == waves.size() - 1 else 2)):
		var best := Vector3.INF
		var bs := INF
		o.from.shuffle()
		for p: Vector3 in o.from.slice(0, 14):
			if eyes.any(func(c: Character) -> bool: return c.global_position.distance_to(p) < 20.0 or _clear(c.eye(), p + Vector3.UP * 1.5)):
				continue
			var s := _way(p, point) + randf() * 25.0
			if s < bs:
				bs = s
				best = p
		if best != Vector3.INF:
			doors.append(best)
			ways.append(o.at)
			o.used += 1.0 + randf() * 0.3
	if doors.is_empty():
		doors = [_entry(point)]
		ways = [doors[0]]
	var at := []
	for i in ways.size():
		var o: Array = gates.filter(func(q: Dictionary) -> bool: return q.at == ways[i])
		var n: String = o[0].name if not o.is_empty() else brain[1]._place(doors[i]).strip_edges()
		if n != "" and not n in at:
			at.append(n)
	var who := "最后一波" if wave == waves.size() - 1 else "下一波"
	if at.is_empty():
		tell("%s要来了，看红色标记" % who)
	else:
		tell("%s%s从%s来" % [who, ["", "", "分两路，", "分三路，"][ways.size()], "、".join(at)])
	brain[1].face(ways)

func _ring(at: Vector3, r: float, col: Color) -> void:
	_rings.append([at, r, col])

func _tell_name(c: Character) -> void:
	if Net.host:
		Net.host.ev(Net.host.char_info(c))

func _guards(z: int, n: int, used: Array) -> void:
	var spots := _posts(z).filter(func(s: Dictionary) -> bool: return not s.pos in used)
	for i in mini(n, spots.size()):
		_foe(spots[i].pos, {k = "guard", spot = spots[i], stay = i == 0})

## 两人一组在中路来回走
func _patrols(n: int) -> void:
	var spots := _posts(2) + _posts(1 - zone)
	spots = spots.filter(func(s: Dictionary) -> bool: return team_chars(1).all(func(c: Character) -> bool: return s.pos.distance_to(c.global_position) > 30.0))
	if spots.is_empty():
		return
	var pts := []
	for i in n:
		if i % 2 == 0:
			var a: Dictionary = spots[(i / 2) % spots.size()]
			var more := spots.filter(func(s: Dictionary) -> bool: return s != a)
			more.shuffle()
			pts = [a.pos] + more.slice(0, 3).map(func(s: Dictionary) -> Vector3: return s.pos)
		_foe(pts[0] + Vector3(randf_range(-0.8, 0.8), 0, randf_range(-0.8, 0.8)), {k = "patrol", pts = pts, i = 1 % pts.size()})

## 让一个替补上场。tier 越高装备越好
func _foe(pos: Vector3, todo: Dictionary, tier := -1) -> Character:
	for c in chars:
		if c.team != 0 or c.alive or c.death_t < 5.0 or c == chief:
			continue
		if names.is_empty():
			names = FOES.duplicate()
			names.shuffle()
		c.display_name = names.pop_back()
		tact.drop(c)
		c.visible = true
		c.process_mode = Node.PROCESS_MODE_INHERIT
		c.set_special("")
		c.reset_gear()
		var r := randf() + run.heat() * 0.05 + (difficulty - 1) * 0.1
		if tier >= 2 or r > 0.62:
			c.weapons[0] = Weapons.Inst.new("k47")
		elif r > 0.50:
			c.weapons[0] = Weapons.Inst.new("s12")
		elif r > 0.22:
			c.weapons[0] = Weapons.Inst.new("v10")
		if tier >= 2 or intel == "armor" or run.hard(1) or randf() < 0.25 + 0.15 * run.heat():
			c.armor = 100
			c.helmet = tier >= 2 or intel == "armor" or run.hard(1) or randf() < 0.4
		if randf() < (1.0 if intel == "nades" else 0.3):
			c.nades.append(["he", "flash", "molly"].pick_random())
		c.controller.lvl = [0, 0 if randf() < 0.5 - run.heat() * 0.1 else 1, [0, 1, 1, 1, 1, 2, 2][clampi(int(randf() * 6.0 + run.heat() * 0.6), 0, 6)]][difficulty]
		var nav := get_world_3d().navigation_map
		var p := NavigationServer3D.map_get_closest_point(nav, pos)
		brain[0].jobs[c] = todo
		var look: Vector3 = todo.spot.look if todo.has("spot") else point
		var to := look - p
		c.spawn(Vector3(p.x, map.floor_height(p), p.z), atan2(-to.x, -to.z))
		if intel == "snipe" and kind == "hold" and randf() < 0.25:
			_snipe(c)
		_tell_name(c)
		return c
	return null

func _way(a: Vector3, b: Vector3) -> float:
	var seg := NavigationServer3D.map_get_path(get_world_3d().navigation_map, a, b, true)
	var l := 0.0
	for i in range(1, seg.size()):
		l += seg[i - 1].distance_to(seg[i])
	return l if seg.size() > 1 else 999.0

## 增援从哪冒出来：小队看不见、走过来也不太近的地方
var _came: Array = []            # 最近几批增援冒出来的地方，新的一批离它们远一点
func _entry(at: Vector3, near := 32.0) -> Vector3:
	var eyes := team_chars(1)
	var l := []
	var some := dm_points.duplicate()
	some.shuffle()
	for p: Vector3 in some.slice(0, 32):       # 挑一部分来算，免得卡一下
		if eyes.any(func(c: Character) -> bool: return c.global_position.distance_to(p) < 20.0 or _clear(c.eye(), p + Vector3.UP * 1.5)):
			continue
		var d := _way(p, at)
		if d >= near and d < 900.0:
			l.append([d, p])
	if l.is_empty():
		return map.spawns(0)[0] if at.distance_to(map.spawns(0)[0]) > at.distance_to(map.spawns(1)[0]) else map.spawns(1)[0]
	var least: float = l.map(func(q: Array) -> float: return q[0]).min()
	var best := Vector3.INF
	var bs := -INF
	for q: Array in l:
		if q[0] > least + 28.0:               # 太远的赶不过来
			continue
		var s := randf() * 14.0
		for o: Vector3 in _came:
			s -= maxf(0.0, 26.0 - o.distance_to(q[1]))
		if s > bs:
			bs = s
			best = q[1]
	_came.append(best)
	if _came.size() > 2:
		_came.pop_front()
	return best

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
		_lamps()
	time_left -= dt
	_hush_tick()
	match state:
		State.FREEZE:
			if time_left <= 0.0:
				state = State.LIVE
				time_left = {"raid": RAID_TIME, "hold": 0.0, "bomb": FUSE}.get(kind, 0.0) if kind in ["raid", "hold", "bomb"] else (nt.time() if nt else job.time())
				Sfx.ui("round_start", -8.0)
		State.LIVE:
			secs += dt
			_live(dt)
		State.POST:
			if time_left <= 0.0:
				state = State.OVER
				xs.pull(self)
				xs.sync()
				run.finish(win, why, secs, _team_kills(), dead_now, maxi(1, job.got))
				match_over.emit(1 if win else 0)
				return
	if state == State.LIVE:
		_bomb_tick(dt)
	for t in 2:
		brain[t].tick(dt)
	xs.pull(self)
	xs.draw_rings()
	xs.draw_things()
	xs.draw_lasers()
	if _tick % 8 == 0:
		xs.sync()

func _team_kills() -> int:
	var n := 0
	for c in team_chars(1, false):
		n += c.kills
	return n

func _live(dt: float) -> void:
	_care(dt)
	_spot(dt)
	if state != State.LIVE:
		return
	gear.tick(dt)
	foes.tick(dt)
	if alarm >= 0.0:
		alarm += dt
	if _queue > 0:
		_queue_t -= dt
		if _queue_t <= 0.0:
			_queue_t = 0.5
			if _queue % 2 == 1 or _from == Vector3.INF:      # 两人一组从同一处来，下一组换个方向
				_from = _entry(_target())
			if _foe(_from + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)), {k = "hunt", at = Vector3.INF}):
				_queue -= 1
	match kind:
		"raid":
			_raid(dt)
		"hold":
			_hold_tick(dt)
		"bomb":
			_leave(dt)
		"town":
			job._use(dt)
			if state == State.LIVE:
				nt.tick(dt)
		_:
			job.tick(dt)
	if state == State.LIVE and alive_count(1) == 0:
		_finish(false, "全队覆没")

## 敌人从哪来、往哪去，按谁的位置算：随便一名真人，没有就随便一名队员
func _target() -> Vector3:
	var l := people()
	if l.is_empty():
		l = team_chars(1)
	return l.pick_random().global_position if not l.is_empty() else point

func raise_alarm(p: Vector3) -> void:
	if state != State.LIVE or alarm >= 0.0:
		if alarm >= 0.0:
			brain[0].seen_pos = p
			brain[0].seen_t = clock
		return
	alarm = 0.0
	_more = 45.0
	brain[0].on_alarm(p)
	for c in team_chars(0):
		if c.global_position.distance_to(p) < 45.0 and Voice.say(c, "push"):
			break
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
	trickle(dt, 40.0, 2.0)

## 被发现之后，隔一阵来一批增援
func trickle(dt: float, gap: float, n: float) -> void:
	if alarm < 0.0 or foes.had_radio:         # 有通讯兵的关，增援全靠他喊
		return
	_more -= dt
	if _more <= 0.0:
		_more = gap * (0.55 if intel == "fast" else 1.0) * (0.65 if run.hard(4) else 1.0)
		_queue += _n(n)
		tell("敌人的增援到了")

func _hold_tick(dt: float) -> void:
	var foes := alive_foes()
	if wave > 0 and wave >= waves.size() and foes == 0:
		_finish(true, "据点守住了")
		return
	if wave >= waves.size():                  # 最后一波拖太久：先标出剩下的人，再不行就算他们撤了
		last_t += dt
		if last_t > LAST_CALL and last_t - dt <= LAST_CALL:
			tell("只剩 %d 个敌人，位置已标出" % foes)
		if last_t > LAST_CALL and fmod(last_t, 3.0) < dt:
			xs.scan(team_chars(0).map(func(c: Character) -> int: return c.cid), 3.5)
		if last_t > LAST_CALL * 2.5:
			_finish(true, "剩下的敌人撤走了")
			return
	if wave < waves.size():
		if wave > 0 and foes <= 1:
			next_wave = minf(next_wave, 14.0)
		next_wave -= dt
		if next_wave < 12.0 and doors.is_empty():
			_plan_wave()
		if next_wave <= 0.0:
			if doors.is_empty():
				_plan_wave()
			_send(waves[wave])
			doors = []
			wave += 1
			next_wave = 50.0
			tell("第 %d 波，共 %d 波" % [wave, waves.size()])
			for c in team_chars(1):              # 趁间隙补满子弹
				for w: Weapons.Inst in c.weapons:
					if w and w.id != "knife":
						w.reserve = w.data().reserve
				if mems.has(c):                    # 再补一颗用掉的投掷物
					for q: String in Expedition.ROLES[mems[c].role].nades:
						if not q in c.nades:
							c.nades.append(q)
							break
	if doors.is_empty() and not ways.is_empty() and (next_wave < 36.0 or last_t > 14.0):     # 人都压上来了，收起标记
		ways = []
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
	var spots: Array = map.plant_spots(zone)
	var came := []
	for i in n:
		var from: Vector3 = doors[i % doors.size()]
		var via := [ways[i % doors.size()]]
		var a := randf() * TAU
		var c := _foe(from + Vector3(cos(a), 0, sin(a)) * (0.6 + i * 0.25), {k = "rush", pos = spots[i % spots.size()], via = via})
		if c:
			came.append(c)
	foes.wave(came, wave)
	if not came.is_empty():
		Voice.say(came[0], "push", 60.0)
	raise_alarm(point)

func _leave(dt: float) -> void:
	if phase == 0:
		time_left = bomb.get("t", 0.0)
		trickle(dt, 40.0, 1.5)
		return
	pull_out(dt, 13.0, 3.0)

## 撤离：追兵一批批来，人够了就倒数
func pull_out(dt: float, gap: float, n: float) -> void:
	_more -= dt
	if _more <= 0.0 and time_left > 6.0:
		_more = gap * (0.7 if intel == "fast" else 1.0)
		if alive_foes() < 9:
			_queue += _n(n * (0.5 if kind in ["hq", "town"] and "chase" in run.cuts else 1.0))
	leaving = _enough()
	if leaving:
		exit_t -= dt
		if exit_t <= 0.0:
			_go_home()
			return
	if time_left <= 0.0 and not leaving:         # 已经在圈里倒数的，让他们走完
		_finish(false, "没赶上撤离")

## 能不能开始倒数：活着的真人到了一半以上；没有真人就看领头的机器人
func _enough() -> bool:
	var l := people()
	if l.is_empty():
		l = team_chars(1).slice(0, 1)
	var n := l.filter(func(c: Character) -> bool: return c.global_position.distance_to(exit_pos) < EXIT_R).size()
	if kind == "rescue":                     # 得带着救出来的人一起走
		var c := job.rescued()
		if c == null or not c.alive or c.global_position.distance_to(exit_pos) >= EXIT_R:
			return false
	return n > 0 and n * 2 >= l.size()

## 做完一处就像过了一关：伤口包好，子弹、投掷物、道具补满；倒下的真人也归队。more 时每人多两颗手雷
func supply(more: bool, by: Character) -> void:
	for d: Dictionary in downed.duplicate():     # 还躺着的人也抬起来
		downed.erase(d)
		_revive(d)
	for c in team_chars(1):
		c.hp = max_hp(c)
		if mems.has(c):
			mems[c].saved = false
			for q: String in Expedition.ROLES[mems[c].role].nades:
				if not q in c.nades:
					c.nades.append(q)
		for w: Weapons.Inst in c.weapons:
			if w and w.id != "knife":
				w.reserve = maxi(w.reserve, w.data().reserve)
		if more:
			c.nades.append_array(["he", "he"])
		c.set_meta("held_on", null)
		gear.bags.erase(c.cid)
	gear.fill()
	if not net:
		return
	for c in chars:                              # 没了的真人以补充兵归队，不用干等到最后
		if c.team != 1 or not c.is_player or c.alive or c.peer == 0:
			continue
		var m := run.captain if c.peer == 1 else run.seat(Net.token(c.peer), c.display_name, [])
		m.alive = true
		m.saved = false
		mems[c] = m
		if not roster.any(func(q: Array) -> bool: return is_same(q[1], m)):
			roster.append([c, m])
		souls[c.cid] = m
		_gear(c, m.gun if m.gun != "" else "v10", ["flash"])
		var at := _around(by.global_position if by and by.alive else team_chars(1)[0].global_position) if not team_chars(1).is_empty() else [start]
		c.spawn(at[c.cid % at.size()], 0.0)
		revived.emit(c)
		tell("你归队了", c)

## 上车：圈里的人走，其他人留下
func _go_home() -> void:
	for d: Dictionary in downed.duplicate():
		_gone(d.mem, d.info)
	downed.clear()
	for c in team_chars(1):
		if c.global_position.distance_to(exit_pos) >= EXIT_R + 2.0 and mems.has(c):
			_gone(mems[c], {left = true})
	_finish(true, "撤离成功" if kind != "loot" else "带着 %d 箱补给撤离" % job.got)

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
		if w:                    # 打赢了，倒下的人也能抬回来，只是下一关带着伤
			d.mem.saved = true
			continue
		_gone(d.mem, d.info)
	downed.clear()
	banner.emit("任务完成" if w else "任务失败", reason, 1 if w else 0)
	Sfx.ui("round_win" if w else "round_lose", -4.0)
	if Net.host:
		Net.host.ev(["banner", "任务完成" if w else "任务失败", reason, 1 if w else 0])

func _end_round(_win_team: int, reason: String) -> void:
	if reason == "bomb":
		_finish(false, "炸药包爆炸了")

func _check_elim() -> void:
	pass

func defused(c: Character) -> void:
	var sk := Net.unskip()
	bomb.state = "defused"
	_bomb_sync()
	c.rec.defuses += 1
	Sfx.at("bomb_defused", bomb.pos, 60.0)
	bomb_event.emit("defused")
	_more = 6.0
	raise_alarm(bomb.pos)
	open_exit("炸药包已拆除", "赶到撤离点", LEAVE_TIME)
	Net.skip = sk

## 目标到手，撤离点开放
func open_exit(title: String, sub: String, secs_: float) -> void:
	phase = 1
	time_left = secs_
	_ring(exit_pos, EXIT_R, UiKit.GOOD)
	if kind != "loot":
		brain[1].order = {kind = "follow"} if chars.any(func(o: Character) -> bool: return o.team == 1 and o.is_player) else {}
	brain[1].defuser = null
	brain[1]._later(brain[1]._talker(), "leave", ("拿到一箱，想走就去%s" if kind == "loot" else {"bomb": "拆掉了", "hq": "他死了", "town": "他死了"}.get(kind, "人救到了") + "，撤！去%s") % brain[1]._place(exit_pos), 0.4, 5.0)
	banner.emit(title, sub, 1)
	if Net.host:
		Net.host.ev(["title", title, sub, 1])

# ---------- 队员的生死 ----------

func throw_nade(c: Character, id: String, pos: Vector3, vel: Vector3) -> void:
	super(c, id, pos, vel)
	if c.team == 0:
		Voice.say(c, "nade", 32.0)

func _kill(v: Character, a: Character, id: String, head: bool, wallbang: bool, dir: Vector3) -> void:
	var kept := {}
	var info := {}
	if v.team == 1 and set_n(v, "storm") >= 3 and not v.has_meta("held_on") and state == State.LIVE:
		v.set_meta("held_on", true)          # 强攻凑三样：每关撑住一次
		v.hp = 30
		v.spawn_protect = 0.8
		tell("撑住了，只剩 30 点生命", v)
		return
	if v.team == 1:
		kept = {weapons = v.weapons.duplicate(), nades = v.nades.duplicate(), armor = v.armor, helmet = v.helmet, kit = v.kit}
		info = {by = a.display_name if a and a != v else "", w = id, head = head, place = map.area_name(v.global_position), dist = a.global_position.distance_to(v.global_position) if a else 0.0}
	super(v, a, id, head, wallbang, dir)
	if v.team == 0:
		var near: Character = null                # 旁边的人喊一声
		for o in team_chars(0):
			if o != v and o.global_position.distance_to(v.global_position) < 18.0 and (near == null or o.global_position.distance_to(v.global_position) < near.global_position.distance_to(v.global_position)):
				near = o
		Voice.say(near, "down")
		if a and a.team == 1:
			if mems.has(a):
				mems[a].kills += 1
			if owns(a, "rush") and a.alive:          # 人倒下之后他扔的雷才炸死人，不算
				a.hp = mini(max_hp(a), a.hp + 20)
				a.haste = 1.28
				a.set_meta("haste_t", clock + 4.0)
		return
	var mem: Dictionary = mems.get(v, {})
	if not mem.is_empty() and not mem.saved and state == State.LIVE:
		downed.append({c = v, mem = mem, pos = v.global_position, yaw = v.yaw, t = run.down_time(), k = 0.0, info = info, gear = kept, by = null})
		for c in chars:
			if c.is_player and c != v:
				tell("%s 倒下了，%d 秒内还能救" % [call_name(v), int(run.down_time())], c)
	else:
		_gone(mem, info)

## 这名队员真的没了
func _gone(m: Dictionary, info: Dictionary) -> void:
	if is_same(m, run.captain) and not net:       # 单机的队长每关都会回来，但也得带着伤
		m.saved = true
		return
	if m.is_empty() or not m.alive:
		return
	m.alive = false
	m.died = info.duplicate()
	m.died.stage = run.stage
	m.died.map = run.map_id()
	m.died.night = kind == "town"
	if m.role not in ["lead", "recruit"]:
		dead_now.append(Expedition.label(m))
	lost.emit(m)
	if Net.host:
		Net.host.ev(["lost", {name = m.name, role = m.role, by = m.by, alive = false, died = m.died}])

func max_hp(c: Character) -> int:
	return HURT_HP if mems.has(c) and mems[c].hurt else 100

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
			if c.cmd.use and c.global_position.distance_to(d.pos) < SAVE_R and is_same(down_near(c), d) and not (c.is_player and can_defuse(c)):      # 对着炸药包就是拆弹，一次只做一件事
				d.by = c
		d.k = maxf(0.0, d.k + (dt * (2.0 if spec_of(d.by) == "medic" else 1.0) if d.by else -dt))
		if d.by:
			d.t += dt                    # 正在救就不会咽气
		if d.k >= SAVE_TIME:
			downed.erase(d)
			_revive(d)
		elif d.t <= 0.0:
			downed.erase(d)
			_gone(d.mem, d.info)
	for c in mems:
		if c.haste > 1.0 and clock > c.get_meta("haste_t", 0.0):
			c.haste = 1.0
	_heal_t -= dt
	if _heal_t > 0.0:
		return
	_heal_t = 0.25
	var medics: Array[Character] = []
	for c in mems:
		if c.alive and spec_of(c) == "medic":
			medics.append(c)
	for c in team_chars(1):
		var last: float = -99.0
		for h: Array in c.hits_from.values():
			last = maxf(last, h[1])
		if clock - last < 5.0 or c.hp >= max_hp(c):
			continue
		if medics.any(func(o: Character) -> bool: return o.global_position.distance_to(c.global_position) < 12.0):
			c.hp = mini(max_hp(c), c.hp + 2)
		elif c.hp < 70:                     # 自己包扎好不全
			c.hp += 1

func _revive(d: Dictionary) -> void:
	var c: Character = d.c
	d.mem.saved = true
	c.haste = 1.0
	c.weapons = d.gear.weapons
	c.nades = d.gear.nades
	for it: Dictionary in items.duplicate():        # 倒下时掉在旁边的就是这把枪
		if it.inst in c.weapons:
			_remove_item(it)
	for i in 2:                                     # 已经被别人捡走：给他一把一样的，免得两个人共用弹药
		if c.weapons[i] and team_chars(1).any(func(o: Character) -> bool: return c.weapons[i] in o.weapons):
			var w := Weapons.Inst.new(c.weapons[i].id)
			w.ammo = c.weapons[i].ammo
			w.reserve = c.weapons[i].reserve
			c.weapons[i] = w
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
	brain[1]._later(c, "thanks", "谢了，兄弟", 0.8, 3.0)
	for o in chars:
		if o.is_player and o != c:
			tell("%s 被救回来了" % call_name(c), o)

## 接管一名机器人队员。自己如果还等着救，就换成那名机器人躺在那里：救起来仍是自己人
func take_over(p: Character, b: Character) -> bool:
	if not can_take_over(p, b):
		return false
	var m: Dictionary = mems.get(b, {})
	var own: Dictionary = mems.get(p, {})
	super(p, b)
	mems[p] = m
	mems.erase(b)
	brain[1]._spots.erase(b)
	for d: Dictionary in downed.duplicate():
		if d.c != p:
			continue
		if own.role in ["lead", "recruit"]:
			downed.erase(d)                    # 队长的伤等打完再治
			_gone(own, d.info)
		else:
			d.c = b
			mems[b] = own
			b.display_name = own.name
			_tell_name(b)
	return true

## 打完之后谁也不会再受伤
func c_is_freed(v: Character) -> bool:
	return kind == "rescue" and not v.is_player and mems.has(v) and is_same(mems[v], job.person)

func damage(v: Character, a: Character, dmg: int, id: String, grp: int, dir: Vector3, wallbang := false) -> void:
	if state == State.POST or state == State.FREEZE or v.bound:
		return
	if v.team == 1 and a and a.team == 0:       # 特勤的防护更好：以少打多，不至于一枪就没
		dmg = maxi(1, roundi(dmg * TOUGH[difficulty] * (0.78 + 0.07 * minf(run.step(), 4.0)) * (0.8 if owns(v, "armor") else 1.0) * (0.7 if c_is_freed(v) else 1.0)))
	if v.team == 1 and a and a.team == 0:
		loud_t = clock
	if v.special != "":
		dmg = maxi(1, roundi(dmg * foes.scale(v, id, dir, grp)))
		foes.hurt(v)
	if v.team == 0 and a and a.team == 1:
		if set_n(a, "sneak") >= 3 and v.controller is Bot and v.controller.target == null and alarm < 0.0:
			dmg *= 2
		if set_n(a, "trap") >= 3 and xs.scanned(v) > 0.0:
			dmg = roundi(dmg * 1.3)
	super(v, a, dmg, id, grp, dir, wallbang)

# ---------- 声音、强化、指令 ----------

func noise(pos: Vector3, radius: float, src: Character) -> void:
	var shot := radius >= 50.0
	var bang := radius >= 45.0              # 手雷响，消音器也压不住
	if shot and hushed(src):
		radius = 18.0
	if src.team == 1 and src.is_player and (shot or radius >= 28.0):       # 队长开枪、扔雷、放火都算动手
		loud_t = clock
	super(pos, radius, src)
	if shot and src == gear.mark_by:
		gear.shot(src)
	if bang and src.team == 1 and alarm < 0.0 and state == State.LIVE:
		for c in team_chars(0):
			if c.global_position.distance_to(pos) < radius * 0.9 and not brain[0].alert.has(c):
				brain[0].seen_pos = pos
				brain[0].seen_t = clock
				brain[0].alert[c] = clock + (1.2 if radius > 30.0 else 2.2) + (2.0 if intel == "calm" else 0.0)
				return

func can_buy(_c: Character) -> bool:
	return false

func order(c: Character, i: int) -> void:
	if not c.alive or state not in [State.LIVE, State.FREEZE]:
		return
	if i >= PICK:                          # 局内挑强化
		var m: Dictionary = souls.get(c.cid, run.captain if c == lead else {})
		if not m.is_empty() and i - PICK < m.offer.size():
			run.pick(m.offer[i - PICK], m)
			gear.more(c)
			if is_same(m, run.captain):       # 机器人队员跟队长一样
				for b in team_chars(1).filter(func(o: Character) -> bool: return not o.is_player):
					gear.more(b)
		return
	if i >= 10:                            # 道具自己记冷却，刚喊完话也能马上用
		gear.use(c, i - 10)
		return
	if clock < c.get_meta("order_cd", 0.0):
		return
	if i == 2:
		return
	c.set_meta("order_cd", clock + 0.6)
	if brain[1]._bots().is_empty():             # 只剩真人：喊给他们听
		if team_chars(1).size() < 2:
			tell("身边没有队员了", c)
			return
		var at := _aim_floor(c) if i == 1 else Vector3.ZERO
		if at != Vector3.INF:
			say_radio(c, "守住%s" % brain[1]._place(at).strip_edges() if i == 1 else ORDERS[i][2])
		return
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

## 炮弹、遥控炸药
func blast(p: Vector3, by: Character = null, power := 130.0, reach := 7.0) -> void:
	p = floor_at(p + Vector3.UP * 0.5)
	_fx("explosion", [p + Vector3.UP * 0.3, false])
	Sfx.at("he_explode", p, 180.0, 6.0)
	_shake(p, 26.0, 0.9)
	breach_near(p, reach * 0.5)
	for c in chars:
		if not c.alive:
			continue
		var d := c.chest_pos().distance_to(p + Vector3.UP * 0.5)
		if d < reach and _clear(p + Vector3.UP * 0.5, c.chest_pos()):
			var n := int(power * exp(-d * d / (reach * reach / 3.0)))
			if c.team == 1:                             # 自己人听见喊话会卧倒：会疼，但不会死
				n = mini(int(n * 0.45), c.hp - 1)
			if n > 0:
				damage(c, by if c.team == 0 else null, n, "he", 1, (c.chest_pos() - p).normalized())
	if alarm < 0.0:
		raise_alarm(p)

## 火攻：自己人不怕火
func _burns(f: Dictionary, c: Character) -> bool:
	return not c.bound and not owns(c, "fire") and super(f, c)

func can_take_over(p: Character, b: Character) -> bool:
	return not b.bound and super(p, b)
