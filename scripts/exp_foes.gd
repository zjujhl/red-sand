class_name ExpFoes
extends RefCounted
## 特殊敌人怎么打：通讯兵呼叫增援，猎手瞄准后开一枪就换地方，盾兵顶着盾往前压；还有两名指挥官。

const CALL_T := 8.0
const AIM_T := {"hunter": 1.8, "ying": 1.35}      # 激光亮多久才开枪
const HALF := 0.5                                  # 指挥官剩一半血时变招

var g: ExpGame
var st := {}                     # Character -> 各自的状态
var radio: Character
var had_radio := false
var calling := -1.0              # 已经喊了几秒，负数表示没在喊
var _cd := 0.0                   # 过多久能再喊
var _beep := 0.0
var _told := {}                  # 已经提醒过的种类
var boss := ""                   # 这一关的指挥官
var second := false              # 指挥官已经变招
var bare := false                # 重甲没了
var tally := {calls = 0, came = 0, shots = 0, met = -1.0, fell = -1.0}      # 统计，自动测试看难度用

func _init(game: ExpGame) -> void:
	g = game

# ---------- 上场 ----------

func setup() -> void:
	if g.kind == "hold":                     # 死守：跟着每一波来
		return
	for id: String in g.run.now.get("foes", []):
		var l := g.team_chars(0).filter(func(c: Character) -> bool: return c != g.chief and c.special == "" and c.cur != "n96")
		if l.is_empty():
			return
		l.shuffle()
		var c: Character = l[0]
		match id:
			"hunter":                        # 视野最长的位置
				c = _best(l, func(o: Character) -> float: return _sight(o))
			"radio", "shield":               # 守在目标附近
				c = _best(l, func(o: Character) -> float: return -o.global_position.distance_to(g.point) + randf() * 8.0)
		make(c, id)

func _best(l: Array, f: Callable) -> Character:
	var best: Character = l[0]
	var bs := -INF
	for c: Character in l:
		var s: float = f.call(c)
		if s > bs:
			bs = s
			best = c
	return best

func _sight(c: Character) -> float:
	var j: Dictionary = g.brain[0].jobs.get(c, {})
	var look: Vector3 = j.spot.look if j.has("spot") else c.eye() + Basis(Vector3.UP, c.yaw) * Vector3(0, 0, -9)
	var d := (look - c.eye()).normalized() * 60.0
	var h := g._world_ray(c.eye(), c.eye() + d)
	return 60.0 if h.is_empty() else c.eye().distance_to(h.position)

## 死守：这一波里有谁
func wave(l: Array, n: int) -> void:
	var who: Array = g.run.now.get("foes", [])
	if who.is_empty() or l.is_empty() or n == 0:
		return
	make(l[-1], who[n % who.size()])
	if (n >= 3 or g.run.hard(2)) and l.size() > 3:
		make(l[-2], who[(n + 1) % who.size()])

func make(c: Character, id: String) -> void:
	st[c] = {aim = 0.0, move = Vector3.INF, until = 0.0, shot = false}
	c.set_special(id)
	c.reset_gear()
	c.armor = 100
	c.helmet = true
	match id:
		"radio":
			radio = c
			had_radio = true
			c.weapons[0] = Weapons.Inst.new("v10")
			c.helmet = false
		"hunter":
			c.weapons[0] = Weapons.Inst.new("n96")
			c.helmet = false
		"tu":
			boss = id
			c.weapons[0] = Weapons.Inst.new("s12")
			c.weapons[0].reserve = 64
			c.hp = 250                       # 血量联机时按一个字节发
			bare = "armor" in g.run.cuts
		"ying":
			boss = id
			c.weapons[0] = Weapons.Inst.new("n96")
			c.hp = 200
			if "armor" in g.run.cuts:
				c.armor = 0
				c.helmet = false
	c.select_best(true)
	c.display_name = Expedition.BOSSES[id].name if Expedition.BOSSES.has(id) else Expedition.FOES[id].name
	c.controller.lvl = maxi(c.controller.lvl, 1 if id in ["hunter", "tu", "ying"] and g.difficulty > 0 else 0)
	g._tell_name(c)

## 指挥官比别人耐打得多。血量联机时按一个字节发，所以多出来的都算在减伤里。
## 屠夫：正面有重甲，从背后打疼得多；甲碎了以后就没有前后之分
func scale(v: Character, id: String, dir: Vector3, grp: int) -> float:
	if v != g.chief or boss == "" or id in ["bomb", "fall"]:
		return 1.0
	if id in ["he", "inc", "molly", "knife"]:
		return 0.375 if g.run.hard(5) else 0.5
	var k := 0.28
	if boss == "tu":
		k = 0.27
	k *= 0.75 if g.run.hard(5) else 1.0
	if g.nt:                                         # 一镇一夜：什么都没拔掉就去找他，更难打
		k *= 0.62 + 0.095 * g.nt.n_done()
	if boss == "tu":
		if not bare and (Basis(Vector3.UP, v.yaw) * Vector3.FORWARD).dot(dir) < 0.2:
			k *= 0.56
	return k * (0.45 if grp == 0 else 1.0)          # 爆头照样划算，但不会一两枪就倒

func hurt(v: Character) -> void:
	if v == g.chief and boss != "" and tally.met < 0.0:
		tally.met = g.clock
	if v == radio and calling > 0.0:
		calling = maxf(0.0, calling - 1.2)

## 小队第一次看见某种特殊敌人：喊一声该怎么打
func seen(e: Character, by: Character) -> void:
	if e.special == "" or _told.has(e.special) or Expedition.BOSSES.has(e.special):
		return
	_told[e.special] = true
	var b: ExpBrain = g.brain[1]
	b._later(by if by and not by.is_player else b._talker(), "special", {"radio": "通讯兵！别让他叫人", "hunter": "有猎手，小心红色激光", "shield": "盾兵！打他的脚，或者绕过去"}[e.special], 0.2, 6.0, true)

# ---------- 每帧 ----------

func tick(dt: float) -> void:
	_cd -= dt
	if boss != "" and g.chief and not g.chief.alive and tally.fell < 0.0:
		tally.fell = g.clock
	if had_radio and radio and not (radio.alive and radio.special == "radio"):
		radio = null
		calling = -1.0
		if g.phase == 0:
			g.tell("通讯兵倒了，敌人叫不来增援了")
			Sfx.ui("round_start", -14.0)
	if calling >= 0.0 and radio:
		if g.phase == 1:
			calling = -1.0
			return
		if radio.blind_t <= 0.5:
			calling += dt
		_beep -= dt
		if _beep <= 0.0:
			_beep = 1.6
			Sfx.at("radio_call", radio.head_pos(), 45.0, 0.0)
		if fmod(calling, 3.4) < dt:
			Voice.say(radio, "call", 45.0)
		if calling >= CALL_T:
			calling = -1.0
			tally.came += 1
			_cd = 34.0 * (0.55 if g.intel == "fast" else 1.0) * (0.65 if g.run.hard(4) else 1.0)
			g._queue += g._n(3.0)
			g.tell("通讯兵叫来了增援")
			Voice.say(radio, "called", 45.0)
	if g.chief and boss != "" and not second and g.chief.alive and boss_k() < HALF:
		_turn_second()

func boss_k() -> float:
	return clampf(g.chief.hp / (250.0 if boss == "tu" else 200.0), 0.0, 1.0) if g.chief and g.chief.alive else 0.0

## 剩一半血：踉跄一下，换一种打法
func _turn_second() -> void:
	second = true
	var c := g.chief
	Voice.say(c, "boss_" + boss, 60.0)
	st[c].stun = g.clock + 1.3
	if boss == "tu":
		bare = true
		Sfx.at("shield_drop", c.global_position, 50.0)
		g.tell("屠夫的甲碎了，他急了")
	else:
		var p := c.global_position
		g.smokes.append({pos = p + Vector3.UP * 1.3, born = g.clock, end = g.clock + 12.0})
		g.fx.smoke_cloud(p, 12.0)
		if Net.host:
			Net.host.ev(["smoke", p, 12.0])
		Sfx.at("smoke_pop", p, 50.0)
		g.tell("老鹰放了烟，正在换地方")
		_move_off(c)
	g._queue += maxi(0, 2 - g.run.cuts.count("guards"))

## 正被激光照着的人：[[猎手, 目标]]
func lasers() -> Array:
	var out := []
	for c: Character in st:
		if c.alive and AIM_T.has(c.special) and st[c].aim > 0.0:
			var t: Character = c.controller.target if c.controller else null
			out.append([c.cid, t.cid if t else -1])
	return out

## 机器人自己拿主意之前先问这里。返回真表示这一帧已经安排好了
func think(b: Bot, dt: float) -> bool:
	var c := b.c
	if not st.has(c):
		return false
	var s: Dictionary = st[c]
	if s.get("stun", 0.0) > g.clock and boss == "tu":
		b._cmd.crouch = true
		return true
	match c.special:
		"radio":
			return _radio(b, s, dt)
		"hunter", "ying":
			return _hunter(b, s, dt)
		"shield":
			return _shield(b, dt)
		"tu":
			return _butcher(b, dt)
	return false

func _radio(b: Bot, s: Dictionary, dt: float) -> bool:
	if calling >= 0.0:
		b._cmd.crouch = true
		return true
	if g.alarm < 0.0 or g.phase == 1 or _cd > 0.0 or g.state != Game.State.LIVE:
		return false
	if s.move == Vector3.INF:                # 先找个小队看不见的地方
		s.move = _hide(b.c)
		s.until = g.clock + 5.0
	if b._go(s.move, dt, 1.0) or g.clock > s.until:
		s.move = Vector3.INF
		calling = 0.0
		tally.calls += 1
		_beep = 0.0
		g.tell("通讯兵在呼叫增援，先打掉他")
	else:
		b._look_ahead(dt)
	return true

func _hide(c: Character) -> Vector3:
	var at: Vector3 = g.brain[0].seen_pos
	var best := c.global_position
	var bs := INF
	for z in 3:
		for q: Dictionary in g.map.hold_spots(z):
			var d: float = q.pos.distance_to(c.global_position)
			if d < 4.0 or d > 22.0:
				continue
			var v := d + randf() * 6.0
			if at != Vector3.INF:
				v += 25.0 * float(g._clear(at + Vector3.UP * 1.6, q.pos + Vector3.UP * 1.3)) + maxf(0.0, 16.0 - at.distance_to(q.pos)) * 2.0
			if v < bs:
				bs = v
				best = q.pos
	return best

func _hunter(b: Bot, s: Dictionary, dt: float) -> bool:
	var c := b.c
	var t := b.target
	var d := c.global_position.distance_to(t.global_position) if t else INF
	if s.move != Vector3.INF:
		if d < 8.0 or b._go(s.move, dt, 0.8) or g.clock > s.until:
			s.move = Vector3.INF
		else:
			b._look_ahead(dt)
			return true
	var w: Weapons.Inst = c.weapons[0]
	if d < 9.0 and c.weapons[1] and c.weapons[1].ammo > 0:       # 近身：换手枪
		s.aim = 0.0
		c.select(c.weapons[1].id)
		return false
	if w == null or w.ammo + w.reserve == 0:
		s.aim = 0.0
		return false
	if t == null:
		if s.aim > 0.0 and g.clock - b.last_seen_t < 1.1:        # 人刚躲进去：再盯一会儿
			return true
		s.aim = 0.0
		return false
	c.select(w.id)
	if s.shot:                               # 开过枪了：换地方
		s.shot = false
		s.aim = 0.0
		if c == g.chief:
			Voice.say(c, "boss_ying", 50.0)
		_move_off(c)
		return true
	if w.ammo == 0:
		b._cmd.reload = true
		b._retreat(t)
		return true
	if s.aim == 0.0 and c != g.chief:
		Voice.say(c, "laser")
	b._err_t -= dt
	if b._err_t <= 0.0:
		b._err_t = 0.3
		b._err_goal = Vector2(b.rng.randfn(0, 0.5), b.rng.randfn(0, 0.35)) * lerpf(1.6, 0.35, clampf(s.aim / AIM_T[c.special], 0.0, 1.0)) * [1.7, 1.0, 0.7][g.difficulty] * (1.0 + Vector2(t.velocity.x, t.velocity.z).length() * 0.22)
	b._err = b._err.lerp(b._err_goal, 1.0 - exp(-dt * 6.0))
	var off := b._aim_at(t.chest_pos(), dt, 7.0)
	if c.zoom == 0 and c.next_fire <= 0.0:
		b._cmd.fire2 = g._tick % 6 < 3
	if c.next_fire <= 0.0 and c.draw_t <= 0.0:
		s.aim += dt
	if s.aim >= AIM_T[c.special] and c.zoom > 0 and off < 0.8 + rad_to_deg(atan(0.3 / d)):
		b._cmd.fire = true
		s.shot = true
		tally.shots += 1
	return true

## 换一个射击位置，离人远、离原来的地方也远
func _move_off(c: Character) -> void:
	var l := []
	for z in 3:
		for q: Dictionary in g.map.hold_spots(z):
			var d: float = q.pos.distance_to(c.global_position)
			if d < 9.0 or d > 45.0 or g.team_chars(1).any(func(o: Character) -> bool: return o.global_position.distance_to(q.pos) < 12.0):
				continue
			l.append([d + randf() * 14.0, q])
	if l.is_empty():
		return
	l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var q: Dictionary = l[randi() % mini(3, l.size())][1]
	st[c].move = q.pos
	st[c].until = g.clock + 7.0
	st[c].aim = 0.0
	if g.alarm >= 0.0:
		g.brain[0].jobs[c] = {k = "guard", spot = q, stay = true}

## 顶着盾一步步往前压，换子弹时露出来
func _shield(b: Bot, dt: float) -> bool:
	var t := b.target
	if t == null:
		return false
	var d := b.c.global_position.distance_to(t.global_position)
	b._fight(dt)
	b._cmd.crouch = false
	if b.c.reload_t <= 0.0 and b.c.inst() and b.c.inst().ammo > 0:
		b._cmd.move = Vector2(0.0, 0.38 if d > 4.5 else 0.0)      # 慢到不影响准头
		if g._tick % 128 == b.c.cid % 128:
			Voice.say(b.c, "block")
	return true

func _butcher(b: Bot, dt: float) -> bool:
	var c := b.c
	var t := b.target
	if second:
		c.haste = 1.22
	if t:
		var d := c.global_position.distance_to(t.global_position)
		b._fight(dt)
		b._cmd.crouch = false
		if c.reload_t <= 0.0 or d > 9.0:
			b._cmd.move = Vector2(b._strafe * 0.35, 1.0 if d > 3.5 else 0.0)
		if d > 14.0:                             # 太远打不着，先冲过来
			b._cmd.fire = false
		if g._tick % 256 == 0:
			Voice.say(c, "boss_tu", 50.0)
		return true
	if g.alarm < 0.0:
		return false
	var at: Vector3 = g.brain[0].seen_pos          # 看不见人：朝最后知道的地方找过去
	if at == Vector3.INF or g.clock - g.brain[0].seen_t > 14.0:
		return false
	b._travel(at, dt, 2.0)
	b._cmd.walk = false
	return true
