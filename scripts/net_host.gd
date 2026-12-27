class_name NetHost
extends Node
## 房主：在每个物理帧末尾把状态快照和事件发给其他人，并保留历史姿势用于延迟补偿。

const KEEP := 48                # 保留的历史帧数
const CHAR_SIZE := 38
const NOW := ["fx", "snd", "flinch", "block", "kill", "shake"]    # 自己造成的这些结果立刻播放，不等插值延迟

var game: Game
var live := {}                  # 已进场的玩家 peer -> true
var _pending: Array[int] = []
var _queue: Array = []          # [事件, 跳过谁, 谁造成的]
var _direct := {}               # peer -> 只给他的事件
var _poses := {}                # cid -> Array of [tick, epoch, pos, yaw, pitch, crouch]
var seats := {}                # 身份 -> [角色编号, 当时的钱]：掉线的人回来时接回自己的位置
var winner := -1               # 已结束时的胜方
var rec: Recorder               # 录像，不录则为空
var _sc := {}                   # cid -> 上次发送的计分数据

func _ready() -> void:
	process_physics_priority = 1000
	game.match_over.connect(_on_over)

# ---------- 事件 ----------

func ev(e: Array, to := 0) -> void:
	if rec and to == 0:
		rec.event(e)
	if live.is_empty():
		return
	if to != 0:
		if live.has(to):
			_direct.get_or_add(to, []).append(e)
		return
	_queue.append([e, Net.skip, Net.driving])

func on_spawn(c: Character) -> void:
	_poses.erase(c.cid)

func char_info(c: Character) -> Array:
	return ["char", c.cid, game.group(c), c.team, c.bot_index, c.display_name, c.is_player, c.peer, c.special]

func score_info(c: Character) -> Array:
	return ["sc", c.cid, c.kills, c.deaths, c.assists, c.mvps, c.money, c.rec.dmg, c.rec.shots, c.rec.hits, c.ping]

func _scores() -> void:
	for c in game.chars:
		if c.is_player:
			c.ping = Net.player(c.peer).get("ping", 0)
		var s := score_info(c)
		if _sc.get(c.cid) != s:
			_sc[c.cid] = s
			ev(s)

func _on_over(who: int) -> void:
	winner = who
	if rec:
		var b := rec.packed()
		for peer: int in live:
			if not b.is_empty():
				Net._post(["clip", b], peer)
	_scores()
	for c in game.chars:
		if c.peer > 1:
			ev(["rec", rec_dump(c.rec)], c.peer)
	ev(["over", who])

static func rec_dump(r: Stats) -> Dictionary:
	return {shots = r.shots, hits = r.hits, heads = r.heads, dmg = r.dmg, head_kills = r.head_kills, plants = r.plants, defuses = r.defuses, multi = r.multi, best_streak = r.best_streak, longest = r.longest, guns = r.guns}

# ---------- 来自加入者 ----------

func on_loaded(peer: int) -> void:
	if live.has(peer) or peer in _pending:
		return
	var p := Net.player(peer)
	if game.by_peer(peer) == null:
		var c := game.join(peer, p.name, seat_of(Net._tokens.get(peer, "")), seats.values().map(func(x: Array) -> int: return x[0]))
		if c == null:
			return
		var kept: Array = seats.get(Net._tokens.get(peer, ""), [])
		if not kept.is_empty() and kept[0] == c.cid:
			c.money = maxi(c.money, kept[1])       # 接替的机器人花掉的不算他的
		seats.erase(Net._tokens.get(peer, ""))
		p.team = game.group(c)
		Net.push_lobby()
	_pending.append(peer)

## 掉线前的位置；已被别的真人占用则为 -1
func seat_of(token: String) -> int:
	var cid: int = seats.get(token, [-1])[0]
	return cid if token != "" and cid >= 0 and not game.chars[cid].is_player else -1

func on_leave(peer: int, token := "") -> void:
	var c := game.by_peer(peer)
	if c and token != "":
		seats[token] = [c.cid, c.money]
	live.erase(peer)
	_pending.erase(peer)
	_direct.erase(peer)
	game.leave(peer)

func on_cmds(peer: int, b: PackedByteArray) -> void:
	var c := game.by_peer(peer)
	if c == null or not c.controller is NetControl or b.size() < 2 or b.size() != 2 + b[1] * Cmd.SIZE:
		return
	var s := StreamPeerBuffer.new()
	s.data_array = b
	s.seek(2)
	var list: Array[Cmd] = []
	for i in b[1]:
		list.append(Cmd.read(s))
	c.controller.push(list)

func on_request(peer: int, m: Array) -> void:
	var c := game.by_peer(peer)
	if c == null or not live.has(peer) or game.state == Game.State.OVER:
		return
	match m[0]:
		"buy":
			if Net._is(m, [TYPE_STRING]) and (Weapons.DATA.has(m[1]) or Weapons.GEAR.has(m[1])) and m[1] not in ["knife", "bomb"]:
				game.buy(c, m[1])
		"drop":
			if Net._is(m, [TYPE_STRING]) and c.cur == m[1]:
				game.drop_held(c)
		"take":
			if Net._is(m, [TYPE_INT]) and c.alive and not game.dm:
				for it: Dictionary in game.items:
					if it.uid == m[1] and it.t < game.clock and c.global_position.distance_to(it.pos) < 2.2:
						game.take_item(c, it)
						break
		"takeover":
			if Net._is(m, [TYPE_INT]) and m[1] >= 0 and m[1] < game.chars.size() and c.death_t > 0.5:
				game.take_over(c, game.chars[m[1]])
		"order":
			if Net._is(m, [TYPE_INT]) and m[1] >= 0 and (m[1] < Game.ORDERS.size() or game.exped and (m[1] >= 10 and m[1] < 10 + Expedition.TOOLS.size() or m[1] >= ExpGame.PICK and m[1] < ExpGame.PICK + 3)):
				game.order(c, m[1])

# ---------- 延迟补偿 ----------

## 目标在 view 时刻的姿势；没有记录时返回空数组（用当前姿势）
func pose(c: Character, view: float) -> Array:
	var l: Array = _poses.get(c.cid, [])
	if l.is_empty() or view >= l[-1][0]:
		return []
	if view <= l[0][0]:
		return l[0].slice(2)
	var i := l.size() - 1
	while l[i][0] > view:
		i -= 1
	var a: Array = l[i]
	var b: Array = l[i + 1]
	var k: float = (view - a[0]) / (b[0] - a[0])
	return [(a[2] as Vector3).lerp(b[2], k), lerp_angle(a[3], b[3], k), lerpf(a[4], b[4], k), lerpf(a[5], b[5], k)]

# ---------- 每帧发送 ----------

func _physics_process(_dt: float) -> void:
	for c in game.chars:
		if c.alive:
			var l: Array = _poses.get_or_add(c.cid, [])
			l.append([Net.tick, c.epoch, c.global_position, c.yaw, c.pitch, c.crouch])
			if l.size() > KEEP:
				l.pop_front()
	if Net.tick % 16 == 0:
		_scores()
	for peer: int in live:
		_send_events(peer)
	_queue.clear()
	_direct.clear()
	for peer in _pending:
		Net._post(["init", full_state(peer)], peer)
		live[peer] = true
	_pending.clear()
	if live.is_empty():
		if rec and rec.wants():
			rec.tick(_encode_chars())
		return
	var body := _encode_chars()
	if rec and rec.wants():
		rec.tick(body)
	for peer: int in live:
		_send_snapshot(peer, body)

func _send_events(peer: int) -> void:
	var late := []
	var now: Array = _direct.get(peer, [])
	for q: Array in _queue:
		if q[1] == peer:
			continue
		if q[2] == peer and q[0][0] in NOW:
			now.append(q[0])
		else:
			late.append(q[0])
	if late.is_empty() and now.is_empty():
		return
	var b := PackedByteArray([3])
	b.append_array(var_to_bytes([Net.tick, late, now]))
	Net.post_raw(b, peer, true)

func _encode_chars() -> PackedByteArray:
	var s := StreamPeerBuffer.new()
	s.put_u8(game.chars.size())
	for c in game.chars:
		s.put_u8(int(c.alive) | int(c.grounded) << 1 | int(c.helmet) << 2 | int(c.kit) << 3 | int(c.has_bomb) << 4 | int(game.spotted.get(c, 0.0) > game.clock) << 5 | int(c.plant_t > 0.0) << 6 | int(c.defuse_t > 0.0) << 7)
		s.put_u8(c.epoch & 255)
		s.put_u8(clampi(c.hp, 0, 255))
		s.put_u8(clampi(c.armor, 0, 255))
		var p := c.global_position
		s.put_float(p.x)
		s.put_float(p.y)
		s.put_float(p.z)
		s.put_float(c.velocity.x)
		s.put_float(c.velocity.y)
		s.put_float(c.velocity.z)
		s.put_16(roundi(wrapf(c.yaw, -PI, PI) * 10000.0))
		s.put_16(roundi(c.pitch * 10000.0))
		s.put_16(roundi(c.crouch * 10000.0))
		s.put_u8(Weapons.IDS.find(c.cur))
		s.put_u8(Weapons.IDS.find(c.weapons[0].id) if c.weapons[0] else 255)
		s.put_u8(c.team)
		s.put_u8(int(c.lamp))
	return s.data_array

func _send_snapshot(peer: int, body: PackedByteArray) -> void:
	var c := game.by_peer(peer)
	if c == null:
		return
	var s := StreamPeerBuffer.new()
	s.put_u8(2)
	s.put_u32(Net.tick)
	s.put_u8(game.state)
	s.put_float(game.time_left)
	s.put_float(game.buy_left)
	s.put_u16(game.round_no)
	s.put_u16(game.score[0])
	s.put_u16(game.score[1])
	s.put_u8(int(game.swapped))
	s.put_float(game.bomb.get("t", 0.0))
	s.put_u32(c.controller.ack if c.controller is NetControl else 0)
	s.put_32(c.money)
	s.put_u8(int(c.alive))
	if c.alive:
		for f in c.pack_state():
			s.put_float(f)
	s.put_data(body)
	Net.post_raw(s.data_array, peer, false)

## 新进场者需要的全部现状
func full_state(peer: int) -> Dictionary:
	var me := game.by_peer(peer)
	return {tick = Net.tick, me = me.cid if me else 0, dm = game.dm, map = game.map_id, swapped = game.swapped, round_no = game.round_no, state = game.state, winner = winner, score = game.score, first_to = game.first_to, target = game.target,
		chars = game.chars.map(char_info), scores = game.chars.map(score_info), items = game.items.map(game.item_info), bomb = game.bomb_info(),
		smokes = game.smokes.map(func(x: Dictionary) -> Array: return [x.pos - Vector3.UP * 1.3, x.end - game.clock]),
		fires = game.fires.map(func(x: Dictionary) -> Array: return [x.uid, x.id, x.pts, x.end - game.clock, x.by.cid if is_instance_valid(x.by) else 0, game.clock - x.born]),
		open = range(game.map.breaches.size()).filter(func(i: int) -> bool: return game.map.breaches[i].open),
		exp = game.xs.pack() if game.xs else [], scans = game.xs.scan_left() if game.xs else {},
		history = game.history.map(game.hist_info), loadout = me.loadout if me else ["", ""]}
