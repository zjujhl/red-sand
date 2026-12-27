class_name NetGame
extends Game
## 加入者机器上的对局：显示房主发来的状态，本地预测自己的移动与射击。

const FX := ["impact", "tracer", "muzzle", "blood", "helmet_spark", "explosion", "flash_burst", "light", "shield_spark"]

var _snaps: Array = []           # 按时刻排序的快照 [tick, 角色数组]
var _new := {}                   # 尚未处理的最新快照头
var _events: Array = []          # [tick, 事件数组]
var view := 0.0                  # 画面对应的房主时刻
var _local := 0
var _off := 0.0                  # 房主时刻 - 本地时刻
var _dev := 1.0
var _synced := false
var _base := 0                   # 进场时刻；更早的快照属于上一局
var _hist: Array = []            # [Cmd, 执行后的状态]
var _seq := 0
var _ack := 0
var _a: Array = []
var _b: Array = []
var _k := 0.0
var last_rx := 0                 # 最近一次收到快照的本机毫秒
var fixes := 0                   # 预测被纠正的次数（测试用）
var fix_max := 0.0
var fix_why := {}                # 首个不一致的状态序号 -> 次数
var steps := 0

func _init() -> void:
	mirror = true
	net = true

func start(d: Dictionary) -> void:
	dm = d.dm
	_base = d.tick
	swapped = d.swapped
	round_no = d.round_no
	state = d.state
	score = d.score
	first_to = d.first_to
	target = d.target
	last_rx = Time.get_ticks_msec()
	if not d.exp.is_empty():
		exped = true
		xs = ExpState.new(self)
	for t in 2:
		brain[t].game = self
		brain[t].team = t
	for i: Array in d.chars:
		_event(i)
	player = chars[d.me]
	player.puppet = false
	player.loadout = d.loadout
	for s: Array in d.scores + d.items + d.history + [d.bomb]:
		_event(s)
	for s: Array in d.smokes:
		_event(["smoke", s[0], s[1]])
		smokes[-1].born = -9.0
	for f: Array in d.fires:
		_event(["burn"] + f)
	for i: int in d.open:
		map.breaches[i].open = true
		map.breaches[i].node.blow(map.breaches[i].pos + map.breaches[i].normal, true)
	if xs:
		_event(["exp", d.exp])
		for i: int in d.scans:           # 断线前标出来的敌人还标着
			xs.scans[i] = clock + d.scans[i]

# ---------- 接收 ----------

func on_events(b: PackedByteArray) -> void:
	var m: Variant = bytes_to_var(b.slice(1))
	if not m is Array or m.size() != 3:
		return
	for e: Array in m[1]:
		if e[0] == "char":
			_event(e)
	for e: Array in m[2]:
		_event(e)
	if m[1].is_empty():
		return
	_events.append([m[0], m[1]])
	for e: Array in m[1]:               # 自己倒下不等插值延迟
		if e[0] == "kill" and e[1] == player.cid and player.alive:
			player.die(e[7], e[8], e[3])

func on_snapshot(b: PackedByteArray) -> void:
	var s := StreamPeerBuffer.new()
	s.data_array = b
	s.seek(1)
	var tk := s.get_u32()
	if tk <= _base:
		return
	last_rx = Time.get_ticks_msec()
	var o := float(tk - _local)
	if not _synced:
		_synced = true
		_off = o
		view = tk - 3.0
	var e := o - _off
	_off += e * 0.05
	_dev = lerpf(_dev, absf(e), 0.05)
	var h := {tick = tk, state = s.get_u8(), time_left = s.get_float(), buy_left = s.get_float(), round_no = s.get_u16(), score = [s.get_u16(), s.get_u16()], swapped = s.get_u8() > 0, bomb_t = s.get_float(), ack = s.get_u32(), money = s.get_32()}
	if s.get_u8() > 0:
		var a := PackedFloat32Array()
		a.resize(Character.STATE_SIZE)
		for i in Character.STATE_SIZE:
			a[i] = s.get_float()
		h.own = a
	var list := read_chars(s)
	var at := _snaps.size()
	while at > 0 and _snaps[at - 1][0] >= tk:
		at -= 1
	if at < _snaps.size() and _snaps[at][0] == tk:
		return
	_snaps.insert(at, [tk, list])
	if _snaps.size() > 96:
		_snaps.pop_front()
	if _new.is_empty() or tk > _new.tick:
		h.list = list
		_new = h

static func read_chars(s: StreamPeerBuffer) -> Array:
	var list := []
	for i in s.get_u8():
		var f := s.get_u8()
		var ep := s.get_u8()
		var hp := s.get_u8()
		var ar := s.get_u8()
		var pos := Vector3(s.get_float(), s.get_float(), s.get_float())
		var vel := Vector3(s.get_float(), s.get_float(), s.get_float())
		list.append([f, ep, hp, ar, pos, vel, s.get_16() / 10000.0, s.get_16() / 10000.0, s.get_16() / 10000.0, s.get_u8(), s.get_u8(), s.get_u8(), s.get_u8()])
	return list

# ---------- 每帧 ----------

func _physics_process(dt: float) -> void:
	_local += 1
	clock += dt
	if not _synced:
		return
	# 画面时刻：落后最新状态少许，网络越抖留得越多
	var want := _local + _off - clampf(1.5 + _dev * 3.0, 2.0, 14.0)
	view += 1.0
	var err := want - view
	if absf(err) > 20.0:
		view = want
	else:
		view += clampf(err * 0.08, -0.25, 0.25)
	while not _events.is_empty() and _events[0][0] <= view:
		for e: Array in _events.pop_front()[1]:
			_event(e)
	while _snaps.size() > 2 and _snaps[1][0] <= view:
		_snaps.pop_front()
	_a = _snaps[0]
	_b = _snaps[1] if _snaps.size() > 1 else _a
	_k = (view - _a[0]) / float(_b[0] - _a[0]) if _b[0] > _a[0] else maxf(view - _a[0], 0.0)
	time_left -= dt
	buy_left -= dt
	if not _new.is_empty() and _new.get("done") == null:
		_new.done = true
		_header(_new)
	if _tick % 8 == 0:
		_smoke_fire_tick()
	_tick += 1
	if xs:
		xs.tick(dt)
		xs.draw_lasers()

func _header(h: Dictionary) -> void:
	if h.state != state:
		if state == State.FREEZE and h.state == State.LIVE:
			Sfx.ui("round_start", -8.0)
		if h.state != State.OVER:        # 结算由事件触发
			state = h.state
	time_left = h.time_left
	buy_left = h.buy_left
	round_no = h.round_no
	score = h.score
	swapped = h.swapped
	if not bomb.is_empty():
		bomb.t = h.bomb_t
	for i in mini(h.list.size(), chars.size()):
		if h.list[i][0] & 32:
			spotted[chars[i]] = clock + 0.3
	var c := player
	c.money = h.money
	if c.cid >= h.list.size():
		return
	var s: Array = h.list[c.cid]
	c.hp = s[2]
	c.armor = s[3]
	c.helmet = s[0] & 4
	c.kit = s[0] & 8
	if not h.has("own"):
		if c.alive and s[1] == c.epoch:
			c.die(Vector3.ZERO)
		_hist.clear()
		return
	if s[1] != c.epoch:                  # 重生、接管队友、中途进场
		c.epoch = s[1]
		if c.team != s[11]:              # 换边随重生生效
			c.set_team(s[11])
		c.yaw = s[6]
		c.pitch = s[7]
		c.unpack_state(h.own)
		c.appear()
		_ack = _seq
		_hist.clear()
		_show_weapon()
		if c.controller:
			c.controller.on_spawn()
			c.controller.look = Vector2(c.yaw, c.pitch)
		return
	if not c.alive:
		return
	_reconcile(c, h)

## 与房主对账：同一条命令之后的状态若不一致，就从房主的状态起重算之后的命令
func _reconcile(c: Character, h: Dictionary) -> void:
	if h.ack < _ack:
		return
	_ack = h.ack
	while not _hist.is_empty() and _hist[0][0].seq < h.ack:
		_hist.pop_front()
	if _hist.is_empty() or _hist[0][0].seq != h.ack:
		return
	var at := differ(_hist[0][1], h.own)
	if at < 0:
		return
	fixes += 1
	fix_why[at] = fix_why.get(at, 0) + 1
	fix_max = maxf(fix_max, Vector3(h.own[0], h.own[1], h.own[2]).distance_to(Vector3(_hist[0][1][0], _hist[0][1][1], _hist[0][1][2])))
	var was := c.global_position
	var keep := c.cmd
	var look := Vector2(c.yaw, c.pitch)
	c.unpack_state(h.own)
	_hist[0][1] = h.own
	Sfx.muted = true
	for i in range(1, _hist.size()):
		c.cmd = _hist[i][0]
		c.step(TICK_DT)
		_hist[i][1] = c.pack_state()
	Sfx.muted = false
	c.cmd = keep
	c.yaw = look.x
	c.pitch = look.y
	var d := was - c.global_position
	if d.length() < 2.0:                 # 小误差在几帧内平滑掉
		c.smooth += d
		c.smooth = c.smooth.limit_length(1.0)
	c.reset_physics_interpolation()
	_show_weapon()

const TICK_DT := 1.0 / 64.0

## 两份状态第一处不一致的序号，一致为 -1
static func differ(a: PackedFloat32Array, b: PackedFloat32Array) -> int:
	for i in Character.STATE_SIZE:
		var tol := 0.02
		if i < 3:
			tol = 0.01
		elif i < 6:
			tol = 0.05
		elif i in [10, 25]:              # 致盲总时长只影响显示；上次开火时刻有上限
			tol = 0.1
		if absf(a[i] - b[i]) > tol:
			return i
	return -1

func _show_weapon() -> void:
	var c := player
	if c.model.gun == null or c.model.gun.id != c.cur:
		c.model.set_weapon(c.cur)
	if c.controller and c.controller.vm_id != c.cur:
		c.weapon_changed.emit(c.cur)

func predict(c: Character, dt: float) -> void:
	_seq += 1
	steps += 1
	c.cmd.seq = _seq
	c.cmd.epoch = c.epoch
	c.cmd.view = maxf(view - 1.5, 0.0)   # 屏幕上的敌人还经过一帧物理插值
	c.cmd = c.cmd.wire()
	c.step(dt)
	_hist.append([c.cmd, c.pack_state()])
	c.cmd = c.cmd.wire()                 # 下一帧会就地改写，记录里的那份不能动
	if _hist.size() > 200:
		_hist.pop_front()
	# 连同尚未确认的命令一起发，丢一两个包也不影响
	var from := maxi(_hist.size() - 12, 0)
	while from < _hist.size() - 1 and _hist[from][0].seq <= _ack:
		from += 1
	var b := StreamPeerBuffer.new()
	b.put_u8(1)
	b.put_u8(_hist.size() - from)
	for i in range(from, _hist.size()):
		_hist[i][0].write(b)
	Net.post_raw(b.data_array, 1, false)

func puppet_tick(c: Character, dt: float) -> void:
	if _a.is_empty() or c.cid >= _a[1].size() or c.cid >= _b[1].size():
		return
	var a: Array = _a[1][c.cid]
	var b: Array = _b[1][c.cid]
	var u := a if _k < 1.0 else b
	c.lamp = u[12] > 0
	if exped:                            # 没上场的敌人停在地底，不画
		c.visible = c.alive or c.global_position.y > -40.0
	if u[1] != c.epoch and u[0] & 1:
		c.epoch = u[1]
		if c.team != u[11]:
			c.set_team(u[11])
		c.global_position = u[4]
		c.yaw = u[6]
		c.appear()
		_puppet_gear(c, u, true)
	if not c.alive:
		c.death_t += dt
		c.model.animate_dead(c.death_t)
		return
	if not u[0] & 1:
		if u[1] == c.epoch:
			c.die(Vector3.ZERO)
		return
	_puppet_gear(c, u, false)
	c.hp = u[2]
	c.armor = u[3]
	c.helmet = u[0] & 4
	c.kit = u[0] & 8
	c.has_bomb = u[0] & 16
	c.on_ground = u[0] & 2
	c.grounded = c.on_ground
	c.plant_t = c.plant_t + dt if u[0] & 64 else 0.0
	c.defuse_t = c.defuse_t + dt if u[0] & 128 else 0.0
	var k := clampf(_k, 0.0, 1.0)
	if a[1] != b[1] or not b[0] & 1 or (a[4] as Vector3).distance_to(b[4]) > 4.0:
		k = 0.0
		b = a
	c.velocity = (a[5] as Vector3).lerp(b[5], k)
	var p := (a[4] as Vector3).lerp(b[4], k)
	if _k > 1.0 or a == b and _k > 0.0:  # 迟到时按速度外推一小段
		var over: float = (_k - 1.0) * (_b[0] - _a[0]) if _b[0] > _a[0] else _k
		p += c.velocity * Vector3(1, 0, 1) * minf(over, 6.0) * dt
	c.global_position = p
	c.yaw = lerp_angle(a[6], b[6], k)
	c.pitch = lerpf(a[7], b[7], k)
	c.set_crouch(lerpf(a[8], b[8], k))
	c._animate(dt)

func _puppet_gear(c: Character, u: Array, force: bool) -> void:
	var id: String = Weapons.IDS[u[9]] if u[9] < Weapons.IDS.size() else "knife"
	var prim: String = Weapons.IDS[u[10]] if u[10] < Weapons.IDS.size() else ""
	if (c.weapons[0].id if c.weapons[0] else "") != prim:
		c.weapons[0] = Weapons.Inst.new(prim) if prim != "" else null
	if force or c.cur != id:
		c.cur = id
		c.model.set_weapon(id)

# ---------- 事件 ----------

func _event(e: Array) -> void:
	match e[0]:
		"char":
			_on_char(e)
		"sc":
			var c := chars[e[1]]
			c.kills = e[2]
			c.deaths = e[3]
			c.assists = e[4]
			c.mvps = e[5]
			if c != player:
				c.money = e[6]
			c.rec.dmg = e[7]
			c.rec.shots = e[8]
			c.rec.hits = e[9]
			c.ping = e[10]
		"fx":
			if e[1] in FX:
				fx.callv(e[1], e[2])
		"snd":
			Sfx.play(e[1], e[2], e[3], e[4], e[5])
		"shake":
			_shake(e[1], e[2], e[3])
		"fire":
			if chars[e[1]].alive:
				chars[e[1]].model.on_fire()
		"reload":
			chars[e[1]].model.play_reload(e[2])
		"block":
			chars[e[1]].model.on_block(e[2])
		"flinch":
			chars[e[1]].model.on_hurt(e[2] & 3, Vector3.BACK.rotated(Vector3.UP, (e[2] >> 2) * TAU / 64.0))
		"hurt":
			player.hurt.emit(e[1], e[2])
		"dealt":
			dealt.emit(e[1], e[2], e[3])
		"died":
			died.emit(e[1])
		"kill":
			var v := chars[e[1]]
			if v.alive:
				v.die(e[7], e[8], e[3])
			killed.emit({victim = v, attacker = chars[e[2]] if e[2] >= 0 else null, weapon = e[3], head = e[4], wall = e[5], assist = chars[e[6]] if e[6] >= 0 else null})
		"gone":
			var v := chars[e[1]]
			v.alive = false
			v.death_t = 9.0
			v.set_alive_collision(false)
			v.model.die(Vector3.BACK, 0.0)
			v.global_position = Vector3(0, -60, 0)
			v.reset_physics_interpolation()
		"round":
			target = e[1]
			_sweep()
			round_began.emit()
			if dm:
				Sfx.ui("round_start", -8.0)
		"hist":
			history.append({team = e[1], group = e[2], reason = e[3], round = e[4], kills = e[5][player.cid] if player and player.cid < e[5].size() else 0, died = false})
		"banner":
			banner.emit(e[1], e[2], e[3])
			Sfx.ui("round_win" if player.team == e[3] else "round_lose", -4.0)
		"title":
			banner.emit(e[1], e[2], e[3])
		"exp":
			xs.unpack(e[1])
			xs.draw_rings()
			xs.draw_things()
		"scan":
			for i: int in e[1]:
				xs.scans[i] = clock + e[2]
			if not e[1].is_empty():
				Sfx.ui("ui_click", -10.0)
		"lost":
			lost.emit(e[1])
		"notice":
			notice.emit(e[1])
		"radio":
			radio.emit(chars[e[1]], e[2])
		"bomb":
			_clear_bomb()
			if e[1] != "":
				bomb = {state = e[1], node = _bomb_node(e[2] + Vector3.UP * 0.035, e[3]), pos = e[2], t = e[4], beep = 0.0, site = e[5]}
				bomb.node.visible = e[1] != "exploded"
			bomb_event.emit(e[1])
		"item":
			var it := {inst = Weapons.Inst.new(Weapons.IDS[e[2]]), node = null, pos = e[3], t = clock + 0.7, uid = e[1]}
			it.node = _item_node(it.inst.id, e[3], e[4])
			items.append(it)
		"item_gone":
			for it: Dictionary in items:
				if it.uid == e[1]:
					it.node.queue_free()
					items.erase(it)
					break
		"nade":
			_spawn_nade(chars[e[5]], e[2], e[3], e[4], e[1])
		"nade_gone":
			for n in get_children():
				if n is Nade and n.uid == e[1]:
					n.queue_free()
		"smoke":
			smokes.append({pos = e[1] + Vector3.UP * 1.3, born = clock, end = clock + e[2]})
			fx.smoke_cloud(e[1], e[2])
		"burn":
			start_fire(e[1], e[2], e[3], e[4], chars[e[5]], clock - e[6])
		"breach":
			breach(e[1], e[2])
		"burn_out":
			for f: Dictionary in fires.duplicate():
				if f.uid == e[1]:
					fires.erase(f)
					fx.fire_out(f.uid)
		"rec":
			for k: String in e[1]:
				player.rec.set(k, e[1][k])
		"over":
			state = State.OVER
			match_over.emit(e[1])

func _on_char(e: Array) -> void:
	var c: Character
	if e[1] < chars.size():
		c = chars[e[1]]
	else:
		c = _new_char(e[2], e[4])
		c.epoch = -1
		c.puppet = true
		c.death_t = 9.0
		c.weapons = [null, null, null]
		c.global_position = Vector3(0, -60, 0)
		c.reset_physics_interpolation()
	if c.team != e[3]:
		c.set_team(e[3])
	c.display_name = e[5]
	c.is_player = e[6]
	c.peer = e[7]
	c.set_special(e[8])

# ---------- 请求 ----------

func take_over(_p: Character, b: Character) -> bool:
	if can_take_over(_p, b):
		Net.send(["takeover", b.cid])
	return false

func buy(c: Character, id: String) -> String:
	var why := buy_error(c, id)
	if why == "":
		if dm:
			c.loadout[Weapons.d(id).slot] = id
		Net.send(["buy", id])
	return why

func drop_held(c: Character) -> void:
	if c.alive and not is_frozen():
		Net.send(["drop", c.cur])

func take_item(_c: Character, it: Dictionary) -> void:
	Net.send(["take", it.uid])

func order(_c: Character, i: int) -> void:
	Net.send(["order", i])

func plant(_c: Character) -> void:
	pass

func defused(_c: Character) -> void:
	pass
