class_name Game
extends Node3D
## 比赛规则：回合、经济、炸药包、伤害结算。

enum State { IDLE, FREEZE, LIVE, POST, OVER }

signal killed(info: Dictionary)
signal banner(title: String, sub: String, team: int)
signal notice(text: String)
signal round_began()
signal match_over(winner_group: int)
signal bomb_event(kind: String)
signal damaged(v: Character, a: Character, amount: int, head: bool)
signal dealt(amount: int, head: bool, kill: bool)   # 本机玩家打中了敌人
signal died(report: Dictionary)                       # 本机玩家阵亡，见 death_report
signal radio(who: Character, text: String)
signal revived(c: Character)                          # 远征：倒下的人被救起
signal lost(m: Dictionary)                            # 远征：有人没了

const PLANT_TIME := 3.2
const BOMB_TIME := 40.0
const ROUND_TIME := 115.0
const FREEZE_TIME := 10.0
const BUY_TIME := 20.0
const POST_TIME := 5.5
const MAX_MONEY := 16000
const NAMES := ["老沙", "青松", "石头", "阿飞", "铁锤", "小北", "长风", "黑子", "大鹏", "秋刀", "白狼", "山雀", "陈皮", "快刀", "夜航", "老六"]
const TEAM_NAMES := ["赤砂武装", "蓝盾特勤"]
const TEAM_COLORS := [Color(0.93, 0.62, 0.28), Color(0.42, 0.68, 0.98)]

var film := false                # 正在放录像，没有哪个角色是“自己”
var map: GameMap
var map_id := ""
var fx: Effects
var chars: Array[Character] = []
var player: Character
var state := State.IDLE
var time_left := 0.0
var buy_left := 0.0
var round_no := 0
var score := [0, 0]            # 按 group
var loss_streak := [1, 1]
var first_to := 13             # 先赢几回合；前一回合数打完换边
var target := 13               # 加时会提高
var next_swap := 12
var difficulty := 1
var swapped := false
var bomb := {}                 # {state:"dropped/planted", node, pos, t, beep}
var items: Array = []          # {inst, node, pos}
var smokes: Array = []         # {pos, born, end}
var fires: Array = []          # {uid, pos, pts, born, end, by, id}
var brain := [TeamBrain.new(), TeamBrain.new()]
var practice := false          # 训练场：无限资金弹药，靶子会重生
var dm := false                # 死亡竞赛：限时，阵亡后马上重生，武器自选
var dm_points: Array[Vector3] = []
var mirror := false            # 联机加入者：规则由房主计算，这里只负责显示与预测
var intro := false             # 新手试玩：短局、简单机器人，不计入生涯
var exped := false             # 小队远征，见 ExpGame
var xs: ExpState               # 远征的现状，联机时每台机器都有
var foes: ExpFoes              # 远征的特殊敌人，只有房主有
var tact: ExpTactics           # 远征的敌人怎么找掩体、压制、绕侧，只有房主有
var war := false               # 大战役，见 WarGame
var net := false               # 联机对局：不能暂停，玩家用自己的名字
var fill := true               # 空位由机器人补上
var _uid := 0
var spotted := {}              # Character -> 截止时间，用于雷达
var clock := 0.0
var _tick := 0
var _mvp_reason := ""
var _mvp: Character
var _defuser: Character
var history: Array = []        # 每回合 {winner_team, reason}
var stats := {plants = 0, defuses = 0, explosions = 0, shots = 0, hits = 0, heads = 0}

## 训练场：玩家一方只有自己，对面是靶子
func start_practice(player_team: int, count: int) -> void:
	practice = true
	for i in count + 1:
		var c := Character.new()
		c.game = self
		c.team = player_team if i == 0 else 1 - player_team
		c.set_meta("group", c.team)
		c.bot_index = maxi(i - 1, 0)
		if i == 0:
			c.is_player = true
			c.display_name = "你"
			player = c
		else:
			c.display_name = "靶子 %d" % i
			var d := Dummy.new()
			d.c = c
			d.game = self
			c.controller = d
			c.add_child(d)
		add_child(c)
		chars.append(c)
	for t in 2:
		brain[t].game = self
		brain[t].team = t
	round_no = 1
	state = State.LIVE
	time_left = 0.0
	player.reset_gear()
	player.money = MAX_MONEY
	player.spawn(map.spawns(player_team)[0], map.spawn_yaw(player_team))
	player.give("k47" if player_team == 0 else "r4")
	for c in chars:
		if c != player:
			c.controller.respawn()
	round_began.emit()

func can_take_over(p: Character, b: Character) -> bool:
	return not p.alive and b != null and b.alive and not b.is_player and b.team == p.team and state == State.LIVE and not free_buy()

## 玩家阵亡后接管一名还活着的机器人队友
func take_over(p: Character, b: Character) -> bool:
	if not can_take_over(p, b):
		return false
	var rk := p.round_kills
	var keep := p.damage_from.duplicate()
	var hk := p.hits_from.duplicate()
	p.spawn(b.global_position, b.yaw)
	p.round_kills = rk
	p.damage_from = keep
	p.damage_from.merge(b.damage_from)
	p.hits_from = hk
	p.hits_from.merge(b.hits_from)
	p.pitch = b.pitch
	p.crouch = b.crouch
	p.hp = b.hp
	p.armor = b.armor
	p.helmet = b.helmet
	p.kit = b.kit
	p.has_bomb = b.has_bomb
	p.weapons = b.weapons
	p.nades = b.nades.duplicate()
	p.select(b.cur, true)
	b.weapons = [null, null, null]
	b.nades.clear()
	b.has_bomb = false
	b.armor = 0
	b.helmet = false
	b.kit = false
	b.alive = false
	b.set_alive_collision(false)
	b.model.die(Vector3.BACK, 0.0)
	b.global_position = Vector3(0, -60, 0)
	b.reset_physics_interpolation()
	brain[p.team].plan.erase(b)
	if Net.host:
		Net.host.ev(["gone", b.cid])
	tell("你接管了 %s" % b.display_name, p)
	return true

func setup(m: GameMap) -> void:
	map = m
	for b: Dictionary in map.breaches:          # 同一张图重新开打，墙都补回去
		b.open = false
		b.node.mend()
	fx = Effects.new()
	add_child(fx)

## 开局前设定赛制
func set_length(n: int) -> void:
	first_to = n
	target = n
	next_swap = n - 1

func start_match(player_team: int, per_team: int, diff: int, with_player := true, dm_minutes := 0.0) -> void:
	dm = dm_minutes > 0.0
	difficulty = diff
	names.shuffle()
	for g in 2:
		for i in per_team:
			var c := _new_char(g, i)
			if with_player and g == player_team and i == 0:
				c.is_player = true
				c.display_name = "你"
				player = c
			else:
				_make_bot(c)
	_begin(dm_minutes)

## 新手试玩：和队友一起进攻，第一回合钱够买步枪、准备时间长一些
func start_intro() -> void:
	intro = true
	set_length(3)
	start_match(0, 5, 0)
	for c in chars:
		c.money = 4500 if c.team == 0 else 1500
	time_left = 22.0
	buy_left = time_left + BUY_TIME

func _begin(dm_minutes: float) -> void:
	for t in 2:
		brain[t].game = self
		brain[t].team = t
	if dm:
		_start_dm(dm_minutes)
	else:
		_start_round()

var names := NAMES.duplicate()

func _new_char(g: int, i: int) -> Character:
	var c := Character.new()
	c.game = self
	c.team = g if not swapped else 1 - g
	c.set_meta("group", g)
	c.bot_index = i
	c.cid = chars.size()
	add_child(c)
	chars.append(c)
	return c

func _make_bot(c: Character) -> void:
	c.is_player = false
	c.peer = 0
	c.view = 0.0
	c.ping = 0
	c.display_name = names.pop_back() if not names.is_empty() else "机器人 %d" % (c.cid + 1)
	var b := Bot.new()
	b.setup(c, self, difficulty)
	c.controller = b
	c.add_child(b)
	if Net.host:
		Net.host.ev(Net.host.char_info(c))

# ---------- 联机：真人进出 ----------

## roster: [{peer, name, team}]，team 为开局阵营
func start_net(roster: Array, per_team: int, diff: int, dm_minutes: float, with_bots: bool) -> void:
	net = true
	dm = dm_minutes > 0.0
	difficulty = diff
	fill = with_bots
	names.shuffle()
	var sides := [0, 1].map(func(g: int) -> Array: return roster.filter(func(r: Dictionary) -> bool: return r.team == g))
	# 补机器人时双方人数相同；不补时空的一方也至少放一个，否则回合会立刻结束
	var least := maxi(per_team, maxi(sides[0].size(), sides[1].size())) if with_bots else 1
	for g in 2:
		var humans: Array = sides[g]
		for i in maxi(humans.size(), least):
			var c := _new_char(g, i)
			if i < humans.size():
				_make_human(c, humans[i].peer, humans[i].name)
			else:
				_make_bot(c)
	_begin(dm_minutes)

func _make_human(c: Character, peer: int, who: String) -> void:
	if c.controller:
		c.controller.queue_free()
		c.controller = null
		names.append(c.display_name)
		brain[c.team].plan.erase(c)
	c.is_player = true
	c.peer = peer
	c.display_name = who
	if peer == 1:
		player = c
	else:
		var n := NetControl.new()
		n.c = c
		c.controller = n
		c.add_child(n)
	if Net.host:
		Net.host.ev(Net.host.char_info(c))

func by_peer(peer: int) -> Character:
	for c in chars:
		if c.peer == peer:
			return c
	return null

## 中途加入：掉线的人回到原位 seat；其他人接替人少一方的机器人，尽量不占别人留着的位置 kept；没有机器人时新增一人，下回合上场
func join(peer: int, who: String, seat := -1, kept := []) -> Character:
	if seat >= 0:
		_make_human(chars[seat], peer, who)
		chars[seat].epoch += 1
		return chars[seat]
	var humans := [0, 0]
	for c in chars:
		if c.is_player:
			humans[c.team] += 1
	var order := [0, 1] if humans[0] < humans[1] or humans[0] == humans[1] and randf() < 0.5 else [1, 0]
	for pass_: Array in [[true, true], [false, true], [true, false], [false, false]]:      # [要活着的, 避开留着的位置]
		for t: int in order:
			for c in chars:
				if c.team == t and not c.is_player and c.alive == pass_[0] and not (pass_[1] and c.cid in kept) and (humans[t] <= humans[1 - t] or team_chars(1 - t, false).all(func(o: Character) -> bool: return o.is_player)):
					_make_human(c, peer, who)
					c.epoch += 1
					return c
	var side: int = order[0]
	if team_chars(side, false).size() >= 5:
		side = 1 - side
	if team_chars(side, false).size() >= 5:
		return null
	var c := _new_char(side if not swapped else 1 - side, team_chars(side, false).size())
	_make_human(c, peer, who)
	c.reset_gear()
	if dm:
		_dm_spawn(c)
	else:
		c.death_t = 9.0
		c.global_position = map.spawns(side)[0] + Vector3.DOWN * 60.0
	return c

## 离开：由机器人接替，双方人数不变
func leave(peer: int) -> void:
	var c := by_peer(peer)
	if c == null:
		return
	c.controller.queue_free()
	c.controller = null
	_make_bot(c)
	c.cmd = Cmd.new()
	c.epoch += 1
	if not dm:
		var b: TeamBrain = brain[c.team]
		var r := [map.site_center(b.site)]
		b.plan[c] = {route = r, zone = b.site, spot = {}, stage = b.stage_point(map.routes(b.site)[0], b.site)}
	if c.alive:
		c.controller.on_spawn()

## 给玩家的提示：to 指定某人，team 指定一方，都不给则所有人可见
func tell(text: String, to: Character = null, team := -1) -> void:
	if player and (to == null or to == player) and (team < 0 or player.team == team):
		notice.emit(text)
	if Net.host:
		for c in chars:
			if c.peer > 1 and (to == null or to == c) and (team < 0 or c.team == team):
				Net.host.ev(["notice", text], c.peer)

## 画面特效：本机播放，做房主时也发给其他人
func _fx(kind: String, args: Array, others := []) -> void:
	fx.callv(kind, args)
	if Net.host:
		Net.host.ev(["fx", kind, others if not others.is_empty() else args])

## 武器随便拿：训练场与死亡竞赛
func free_buy() -> bool:
	return practice or dm

# ---------- 死亡竞赛 ----------

const DM_RESPAWN := 2.0
const DM_PROTECT := 2.5

func _start_dm(minutes: float) -> void:
	round_no = 1
	state = State.LIVE
	time_left = minutes * 60.0
	_dm_points()
	if Net.host:
		Net.host.ev(["round", target])
	for c in chars:
		_dm_spawn(c)
	round_began.emit()
	Sfx.ui("round_start", -8.0)

## 重生与游走用的落点：守位、路线、出生点，贴到导航网格并剔除站不下人的
func _dm_points() -> void:
	var all: Array[Vector3] = []
	for z in 3:
		for s: Dictionary in map.hold_spots(z):
			all.append(s.pos)
			all.append((s.look as Vector3) * Vector3(1, 0, 1))
	for t in 2:
		all.append_array(map.spawns(t))
		for r: Array in map.routes(t):
			all.append_array(r)
	var nav := get_world_3d().navigation_map
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.7
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1 | 16
	dm_points.clear()
	for a in all:
		var p := NavigationServer3D.map_get_closest_point(nav, a)
		p.y = map.floor_height(p)
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 1.0)
		if not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			continue
		if dm_points.all(func(o: Vector3) -> bool: return o.distance_to(p) > 2.5):
			dm_points.append(p)

## 选离敌人远、敌人看不见的落点
func dm_spot(c: Character) -> Vector3:
	var best := dm_points[0]
	var bs := -INF
	for p in dm_points:
		var near := 60.0
		var sc := randf() * 6.0
		for o in chars:
			if o == c or not o.alive:
				continue
			var d := o.global_position.distance_to(p)
			if o.team == c.team:
				if d < 2.0:
					sc -= 20.0
				continue
			near = minf(near, d)
			if d < 55.0 and _clear(o.eye(), p + Vector3.UP * 1.4):
				sc -= 14.0
		sc += minf(near, 32.0)
		if c.death_t > 0.0 and p.distance_to(c.global_position) < 12.0:
			sc -= 8.0
		if sc > bs:
			bs = sc
			best = p
	return best

## 朝视野最开阔的方向
func _open_yaw(p: Vector3) -> float:
	var best := 0.0
	var bd := -1.0
	for i in 12:
		var y := TAU * i / 12.0
		var a := p + Vector3.UP * 1.5
		var h := _world_ray(a, a + Vector3(-sin(y), 0, -cos(y)) * 40.0)
		var d: float = 40.0 if h.is_empty() else a.distance_to(h.position)
		d += randf() * 4.0
		if d > bd:
			bd = d
			best = y
	return best

func _dm_spawn(c: Character) -> void:
	var p := dm_spot(c)
	c.reset_gear()
	if not c.is_player:
		c.loadout = ["", ""]
		var r := randf()
		c.loadout[0] = "" if r < 0.14 else ("k47" if r < 0.36 else ("r4" if r < 0.58 else ("v10" if r < 0.68 else ("c9" if r < 0.80 else ("s12" if r < 0.90 else "n96")))))
		if c.loadout[0] == "":
			c.loadout[1] = ["g9", "u45", "hawk"].pick_random()
	elif c.loadout[0] == "" and c.loadout[1] == "":
		c.loadout[0] = "k47" if c.team == 0 else "r4"
	for s in 2:
		if c.loadout[s] != "":
			c.weapons[s] = Weapons.Inst.new(c.loadout[s])
	c.armor = 100
	c.helmet = true
	c.money = 0
	c.spawn(p, _open_yaw(p))
	c.spawn_protect = DM_PROTECT

func _dm_tick(dt: float) -> void:
	time_left -= dt
	if time_left <= 0.0:
		time_left = 0.0
		state = State.OVER
		for c in chars:
			c.velocity = Vector3.ZERO
		match_over.emit(group(ranking()[0]))
		return
	for c in chars:
		if not c.alive and c.death_t >= DM_RESPAWN:
			_dm_spawn(c)
	if _tick % 8 == 0:
		_smoke_fire_tick()

## 按击杀、死亡、伤害排名
func ranking() -> Array[Character]:
	var l := chars.duplicate()
	l.sort_custom(func(a: Character, b: Character) -> bool:
		if a.kills != b.kills:
			return a.kills > b.kills
		if a.deaths != b.deaths:
			return a.deaths < b.deaths
		return a.rec.dmg > b.rec.dmg)
	return l

func group(c: Character) -> int:
	return c.get_meta("group")

func side_score(team: int) -> int:
	return score[team if not swapped else 1 - team]

func is_frozen() -> bool:
	return state == State.FREEZE or dm and state == State.OVER

func team_chars(t: int, only_alive := true) -> Array[Character]:
	var out: Array[Character] = []
	for c in chars:
		if c.team == t and not c.bound and (c.alive or not only_alive):
			out.append(c)
	return out

func alive_count(t: int) -> int:
	var n := 0
	for c in chars:
		if c.team == t and c.alive and not c.bound:
			n += 1
	return n

# ---------- 回合 ----------

func _start_round() -> void:
	if round_no == next_swap:
		_swap_sides()
	round_no += 1
	state = State.FREEZE
	time_left = FREEZE_TIME
	buy_left = FREEZE_TIME + BUY_TIME
	_mvp = null
	_mvp_reason = ""
	_sweep()
	if Net.host:
		Net.host.ev(["round", target])
	for t in 2:
		var sp := map.spawns(t)
		sp.shuffle()
		var i := 0
		for c in team_chars(t, false):
			if not c.alive:
				c.reset_gear()
			c.has_bomb = false
			c.spawn(sp[i % sp.size()], map.spawn_yaw(t))
			i += 1
	var ts := team_chars(0)
	if not ts.is_empty():
		ts.pick_random().has_bomb = true
	for t in 2:
		brain[t].new_round()
	round_began.emit()
	for c in ts:
		if c.has_bomb and c.is_player:
			tell("你携带着炸药包，前往 A 或 B 包点安放", c)

## 清理上一回合留在场上的东西
func _sweep() -> void:
	for it: Dictionary in items:
		it.node.queue_free()
	items.clear()
	_clear_bomb()
	smokes.clear()
	fires.clear()
	_burn.clear()
	spotted.clear()
	fx.clear()
	for n in get_children():
		if n is Nade:
			n.queue_free()

func _swap_sides() -> void:
	swapped = not swapped
	var ot := round_no >= 2 * (first_to - 1)
	next_swap = round_no + 3 if ot else 9999   # 加时每 3 回合换边
	loss_streak = [1, 1]
	for c in chars:
		c.set_team(1 - c.team)
		c.money = 10000 if ot else 800
		c.reset_gear()
		c.alive = false
	tell("攻守互换")

func _end_round(win_team: int, reason: String) -> void:
	if state != State.LIVE:
		return
	state = State.POST
	time_left = POST_TIME
	var wg := win_team if not swapped else 1 - win_team
	score[wg] += 1
	history.append({team = win_team, group = wg, reason = reason, round = round_no, kills = player.round_kills if player else 0, died = player != null and not player.alive, by = chars.map(func(c: Character) -> int: return c.round_kills)})
	if Net.host:
		Net.host.ev(hist_info(history[-1]))
	for c in chars:
		c.rec.multi[mini(c.round_kills, 5)] += 1
	var win_money := 3500 if reason in ["bomb", "defuse"] else 3250
	loss_streak[1 - wg] = mini(loss_streak[1 - wg] + 1, 5)
	loss_streak[wg] = maxi(loss_streak[wg] - 1, 0)
	var lose_money := loss_bonus(1 - wg)
	for c in chars:
		if c.team == win_team:
			add_money(c, win_money)
		elif reason == "time" and c.team == 0 and c.alive:
			pass  # T 方存活却没下包，不给钱
		else:
			add_money(c, lose_money + (800 if c.team == 0 and bomb.get("state", "") in ["planted", "defused"] else 0))
	if _mvp == null or _mvp.team != win_team:
		for c in chars:
			if c.team == win_team and (_mvp == null or _mvp.team != win_team or c.round_kills > _mvp.round_kills):
				_mvp = c
		_mvp_reason = "击杀 %d 人" % _mvp.round_kills if _mvp else ""
	if _mvp:
		_mvp.mvps += 1
	var why: String = {"bomb": "炸药包已引爆", "defuse": "炸药包已拆除", "elim": "敌方全灭", "time": "时间耗尽"}[reason]
	var sub := why
	if _mvp:
		sub += "   MVP  %s · %s" % [_mvp.display_name, _mvp_reason]
	banner.emit("%s 获胜" % TEAM_NAMES[win_team], sub, win_team)
	if Net.host:
		Net.host.ev(["banner", "%s 获胜" % TEAM_NAMES[win_team], sub, win_team])
	if player:
		Sfx.ui("round_win" if player.team == win_team else "round_lose", -4.0)
	# 平在赛点（如 12:12）进入加时；新手试玩是短局，2:2 就一回合定胜负
	if not intro and score[0] == target - 1 and score[1] == target - 1:
		target += 3
		next_swap = round_no

func hist_info(h: Dictionary) -> Array:
	return ["hist", h.team, h.group, h.reason, h.round, h.by]

## 连败奖励：1400 起，每多输一局加 500，封顶 3400
func loss_bonus(g: int) -> int:
	return 1400 + 500 * clampi(loss_streak[g] - 1, 0, 4)

func add_money(c: Character, n: int) -> void:
	c.money = clampi(c.money + n, 0, MAX_MONEY)

func _physics_process(dt: float) -> void:
	if state == State.IDLE or state == State.OVER:
		return
	clock += dt
	_burn_tick()
	_tick += 1
	if practice:
		_practice_tick()
		return
	if _tick % 8 == 0:
		_sight()
	if dm:
		_dm_tick(dt)
		return
	time_left -= dt
	buy_left -= dt
	match state:
		State.FREEZE:
			if time_left <= 0.0:
				state = State.LIVE
				time_left = ROUND_TIME
				Sfx.ui("round_start", -8.0)
		State.LIVE:
			if bomb.get("state", "") != "planted" and time_left <= 0.0:
				_end_round(1, "time")
			else:
				_check_elim()
		State.POST:
			if time_left <= 0.0:
				if maxi(score[0], score[1]) >= target:
					state = State.OVER
					match_over.emit(0 if score[0] > score[1] else 1)
					return
				_start_round()
				return
	_bomb_tick(dt)
	if _tick % 8 == 0:
		_items_tick()
		_smoke_fire_tick()
	for t in 2:
		brain[t].tick(dt)

## 真人看见的敌人：标到雷达上，也告诉队友
func _sight() -> void:
	for c in chars:
		if not c.alive or not c.is_player or c.blind_t > 0.6:
			continue
		var d := c.aim_dir()
		for e in chars:
			if e.alive and e.team != c.team and d.dot((e.chest_pos() - c.eye()).normalized()) > 0.62 and visible_between(c.eye(), e.chest_pos()):
				mark_spotted(e)
				if dm or state != State.LIVE:
					continue
				brain[c.team].report(e, c)
				for o in chars:        # 附近的机器人跟着留意那边
					if o.alive and o.team == c.team and o.controller is Bot and o.global_position.distance_to(c.global_position) < 20.0:
						o.controller.on_told(e.global_position)

func _practice_tick() -> void:
	if not player.alive:
		player.spawn(map.spawns(player.team)[0], map.spawn_yaw(player.team))
		player.give("k47" if player.team == 0 else "r4")
	player.money = MAX_MONEY
	if _tick % 8 == 0:
		_items_tick()
		_smoke_fire_tick()

func _check_elim() -> void:
	var t := alive_count(0)
	var ct := alive_count(1)
	if ct == 0:
		_end_round(0, "elim")
	elif t == 0 and bomb.get("state", "") != "planted":
		_end_round(1, "elim")

# ---------- 炸药包 ----------

func _clear_bomb() -> void:
	if Net.host and not bomb.is_empty():
		Net.host.ev(["bomb", ""])
	if bomb.has("node") and is_instance_valid(bomb.node):
		bomb.node.queue_free()
	bomb = {}

func _bomb_node(pos: Vector3, yaw: float) -> Node3D:
	var n := WeaponModel.create("bomb")
	add_child(n)
	n.global_position = pos
	n.rotation.y = yaw
	n.reset_physics_interpolation()
	return n

func floor_at(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 12.0, 1)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	return h.position if not h.is_empty() else Vector3(p.x, 0, p.z)

func drop_bomb(c: Character) -> void:
	var p := floor_at(c.global_position + c.aim_dir() * Vector3(1, 0, 1) * (0.9 if c.alive else 0.2))
	_clear_bomb()
	bomb = {state = "dropped", node = _bomb_node(p + Vector3.UP * 0.035, c.yaw), pos = p, t = 0.8}
	_bomb_sync()
	bomb_event.emit("dropped")
	tell("炸药包掉落", null, 0)

func _bomb_sync() -> void:
	if Net.host:
		Net.host.ev(bomb_info())

## 联机时描述炸药包现状
func bomb_info() -> Array:
	return ["bomb", bomb.state, bomb.pos, bomb.node.rotation.y, bomb.t, bomb.get("site", 0)] if not bomb.is_empty() else ["bomb", ""]

func can_plant(c: Character) -> bool:
	return state == State.LIVE and c.has_bomb and map.site_at(c.global_position) >= 0

func plant(c: Character) -> void:
	var sk := Net.unskip()
	var p := floor_at(c.global_position)
	_clear_bomb()
	bomb = {state = "planted", node = _bomb_node(p + Vector3.UP * 0.035, c.yaw), pos = p, t = BOMB_TIME, beep = 0.0, site = map.site_at(p)}
	stats.plants += 1
	c.rec.plants += 1
	add_money(c, 300)
	_mvp = c
	_mvp_reason = "安放炸药包"
	_bomb_sync()
	Sfx.at("bomb_planted", p, 60.0)
	brain[0].post = {}
	brain[1].phase = ""
	bomb_event.emit("planted")
	tell("炸药包已安放在 %s 点" % ["A", "B"][bomb.site])
	Net.skip = sk

func can_defuse(c: Character) -> bool:
	if bomb.get("state", "") != "planted" or state != State.LIVE:
		return false
	return c.eye().distance_to(bomb.pos) < 2.4 and Vector2(c.global_position.x - bomb.pos.x, c.global_position.z - bomb.pos.z).length() < 1.5 and (not c.is_player or c.aim_dir().dot((bomb.pos - c.eye()).normalized()) > 0.72)

func defused(c: Character) -> void:
	var sk := Net.unskip()
	bomb.state = "defused"
	_bomb_sync()
	stats.defuses += 1
	c.rec.defuses += 1
	add_money(c, 300)
	_mvp = c
	_mvp_reason = "拆除炸药包"
	Sfx.at("bomb_defused", bomb.pos, 60.0)
	bomb_event.emit("defused")
	_end_round(1, "defuse")
	Net.skip = sk

func _bomb_tick(dt: float) -> void:
	match bomb.get("state", ""):
		"dropped":
			bomb.t -= dt
			if bomb.t > 0.0 or state == State.POST:
				return
			for c in chars:
				# 带包的人倒在箱子上时，站在箱子边也要捡得到
				if c.alive and c.team == 0 and Vector2(c.global_position.x - bomb.pos.x, c.global_position.z - bomb.pos.z).length() < 1.5 and absf(c.global_position.y - bomb.pos.y) < 2.0 and _clear(c.eye(), bomb.pos + Vector3.UP * 0.35):
					_clear_bomb()
					c.has_bomb = true
					Sfx.at("pickup", c.global_position, 12.0)
					if c.is_player:
						tell("你捡起了炸药包", c)
					return
		"planted":
			bomb.t -= dt
			bomb.beep -= dt
			if bomb.beep <= 0.0:
				bomb.beep = lerpf(0.14, 1.0, clampf(bomb.t / BOMB_TIME, 0.0, 1.0))
				Sfx.at("bomb_beep", bomb.pos, 45.0, 0.0, 0.0)
				_fx("light", [bomb.pos + Vector3.UP * 0.25, Color(1, 0.1, 0.05), 1.2, 2.5, 0.12])
			if bomb.t <= 0.0:
				_explode_bomb()

func _explode_bomb() -> void:
	bomb.state = "exploded"
	bomb.node.visible = false
	_bomb_sync()
	stats.explosions += 1
	_fx("explosion", [bomb.pos + Vector3.UP * 0.5, true])
	Sfx.at("bomb_explode", bomb.pos, 260.0, 8.0, 0.0)
	bomb_event.emit("exploded")
	_end_round(0, "bomb")
	for c in chars:
		if c.alive:
			var d := c.global_position.distance_to(bomb.pos)
			if d < 26.0:
				var k := 1.0 - d / 26.0
				damage(c, null, int(500.0 * k * k), "bomb", 3, (c.chest_pos() - bomb.pos).normalized())
	_shake(bomb.pos, 60.0, 1.6)

func _shake(pos: Vector3, r: float, amt: float) -> void:
	if Net.host:
		Net.host.ev(["shake", pos, r, amt])
	if player:
		var cam := get_viewport().get_camera_3d()
		if cam:
			fx.shake = maxf(fx.shake, amt * clampf(1.0 - cam.global_position.distance_to(pos) / r, 0.0, 1.0))

# ---------- 购买 ----------

func can_buy(c: Character) -> bool:
	if exped:
		return false
	if free_buy():
		return c.alive and state == State.LIVE
	return c.alive and state in [State.FREEZE, State.LIVE] and buy_left > 0.0 and map.in_buy_zone(c.global_position, c.team)

func price_of(c: Character, id: String) -> int:
	if dm:
		return 0
	if id == "helmet":
		if c.armor >= 100 and not c.helmet:
			return 350
		return 1000
	if Weapons.GEAR.has(id):
		return Weapons.GEAR[id].price
	return Weapons.d(id).price

## 现在不能买的原因；能买则为空串
func buy_error(c: Character, id: String) -> String:
	if not can_buy(c):
		return "不在购买时间或购买区"
	if dm:                      # 换枪立即生效，并作为之后重生的装备
		if Weapons.GEAR.has(id) or id in Weapons.NADES:
			return "死亡竞赛不提供"
		if c.has_item(id):
			return "已拥有"
		return ""
	match id:
		"kevlar":
			if c.armor >= 100:
				return "已有护甲"
		"helmet":
			if c.armor >= 100 and c.helmet:
				return "已有护甲"
		"kit":
			if c.team != 1:
				return "仅防守方可用"
			if c.kit:
				return "已有拆弹器"
		_:
			var w := Weapons.d(id)
			if w.team >= 0 and w.team != c.team and not practice:
				return "本方不可购买"
			if id in Weapons.NADES:
				if c.nades.count(id) >= w.max or c.nades.size() >= 4:
					return "携带数量已满"
			elif c.has_item(id):
				return "已拥有"
	return "资金不足" if c.money < price_of(c, id) else ""

## 返回空串表示成功，否则为失败原因
func buy(c: Character, id: String) -> String:
	var why := buy_error(c, id)
	if why != "":
		return why
	if dm:
		c.loadout[Weapons.d(id).slot] = id
		c.give(id)
		return ""
	c.money -= price_of(c, id)
	match id:
		"kevlar":
			c.armor = 100
		"helmet":
			c.armor = 100
			c.helmet = true
		"kit":
			c.kit = true
		_:
			c.give(id)
	return ""

# ---------- 掉落物 ----------

func drop_weapon(c: Character, w: Weapons.Inst) -> void:
	var p := floor_at(c.global_position + c.aim_dir() * Vector3(1, 0, 1) * (1.1 if c.alive else 0.35))
	var n := _item_node(w.id, p, randf() * TAU)
	_uid += 1
	items.append({inst = w, node = n, pos = p, t = clock + 0.7, uid = _uid})
	if Net.host:
		Net.host.ev(item_info(items[-1]))
	if items.size() > 24:
		_remove_item(items[0])

func _item_node(id: String, p: Vector3, yaw: float) -> Node3D:
	var n := WeaponModel.create(id)
	add_child(n)
	n.global_position = p + Vector3.UP * 0.045
	n.rotation = Vector3(0, yaw, PI / 2)
	n.reset_physics_interpolation()
	return n

func item_info(it: Dictionary) -> Array:
	return ["item", it.uid, Weapons.IDS.find(it.inst.id), it.pos, it.node.rotation.y]

func _remove_item(it: Dictionary) -> void:
	items.erase(it)
	it.node.queue_free()
	if Net.host:
		Net.host.ev(["item_gone", it.uid])

func nearest_item(c: Character) -> Dictionary:
	var best := {}
	var bd := 1.7
	for it: Dictionary in items:
		var d := c.global_position.distance_to(it.pos)
		if d < bd and it.t < clock:
			bd = d
			best = it
	return best

func take_item(c: Character, it: Dictionary) -> void:
	var s: int = it.inst.data().slot
	var old: Weapons.Inst = c.weapons[s]
	_remove_item(it)
	c.take_inst(it.inst)
	if old:
		drop_weapon(c, old)
	Sfx.at("pickup", c.global_position, 12.0)

func _items_tick() -> void:
	for c in chars:
		if not c.alive or state == State.POST and not c.is_player:
			continue
		var it := nearest_item(c)
		if it.is_empty() or c.global_position.distance_to(it.pos) > 1.1:
			continue
		var s: int = it.inst.data().slot
		var own: Weapons.Inst = c.weapons[s]
		if own == null:
			take_item(c, it)
		elif not c.is_player and it.inst.data().price > own.data().price and it.inst.ammo > 3 and it.inst.id != "n96" and c.reload_t <= 0.0:
			take_item(c, it)

# ---------- 伤害 ----------

func _world_ray(a: Vector3, b: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1))

func fire_bullet(sh: Character, from: Vector3, dir: Vector3, id: String, extra := false) -> void:
	if Sfx.muted:              # 联机回滚重算：画面已经播过
		return
	var w := Weapons.d(id)
	if not extra and not mirror:
		stats.shots += 1
		sh.rec.on_shot(id)
		sh._shot_hit = false
		sh._shot_head = false
	var dmg := float(w.dmg)
	var pen: float = w.wall
	var start := from
	var traveled := 0.0
	var walls := 0
	var final := from + dir * 140.0
	var hit_chars := []
	var blocked := false
	var line := _in_line(sh, from, dir)
	for seg in 4:
		var far := start + dir * (140.0 - traveled)
		var h := _world_ray(start, far)
		var end: Vector3 = far if h.is_empty() else h.position
		var hits := []
		for c in line:
			if not mirror and c.alive and c != sh and c.team != sh.team and not c in hit_chars:
				var r := c.ray_hit(start, end, _seen(c, sh))
				if not r.is_empty():
					r.c = c
					hits.append(r)
		hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
		for r: Dictionary in hits:
			var c: Character = r.c
			hit_chars.append(c)
			var up := c.shield_hit(start, end, _seen(c, sh)) if c.special == "shield" and id != "n96" else Vector3.INF
			if up != Vector3.INF:                  # 打在盾上：子弹到此为止。N96 打得穿
				_shield_feedback(c, up, dir)
				final = up
				blocked = true
				break
			var dist: float = traveled + start.distance_to(r.pos)
			var dd: float = dmg * pow(w.range, dist / 12.7) * [4.0, 1.0, 1.25, 0.75][r.group]
			stats.hits += 1
			if r.group == 0:
				stats.heads += 1
			if not sh._shot_hit:
				sh._shot_hit = true
				sh.rec.on_hit(id)
			if r.group == 0 and not sh._shot_head:
				sh._shot_head = true
				sh.rec.on_head(id)
			_hit_feedback(sh, c, r, dir)
			damage(c, sh, int(dd), id, r.group, dir, walls > 0)
			dmg *= 0.55
		if h.is_empty() or blocked:
			break
		final = end
		var mat := str(h.collider.get_meta("mat", "stone"))
		_fx("impact", [end, h.normal, mat, dir])
		if seg == 0 or randf() < 0.5:
			Sfx.at("impact_wood" if mat == "wood" else "impact_stone", end, 22.0, -6.0, 0.12)
			if mat != "wood" and randf() < 0.14:
				Sfx.at("ricochet", end, 28.0, -8.0, 0.15)
		traveled += start.distance_to(end)
		var k: float = {"wood": 1.6, "metal": 0.45, "stone": 0.55}.get(mat, 0.5)
		var reach := pen * k
		if reach < 0.06:
			break
		var back := _world_ray(end + dir * reach, end)
		if back.is_empty():
			break
		var thick: float = end.distance_to(back.position)
		pen -= thick / k
		dmg *= 0.82 * (1.0 - 0.45 * thick / reach)
		walls += 1
		_fx("impact", [back.position, back.normal, mat, dir])
		start = back.position + dir * 0.01
		traveled += thick
	var supp := id == "r4" or id == "u45"
	var gunpoint := sh.model.muzzle_world()    # 别人看到的枪口；自己用第一人称枪口
	var mz := gunpoint
	if sh.is_local() and sh.controller and sh.controller.has_method("muzzle_world"):
		mz = sh.controller.muzzle_world()
	if extra:                  # 霰弹的其余弹丸：只画少量曳光
		if randf() < 0.35:
			_fx("tracer", [mz, final], [gunpoint, final])
		return
	var big: float = {"n96": 1.7, "s12": 1.6, "hawk": 1.3, "k47": 1.15}.get(id, 0.9)
	_fx("muzzle", [mz, dir, big, supp], [gunpoint, dir, big, supp])
	if not supp or randf() < 0.4:
		_fx("tracer", [mz, final], [gunpoint, final])
	if mirror:
		return
	if not supp and not hushed(sh):
		sh.flash_t = clock
	# 子弹掠过：机器人警觉，玩家听到呼啸
	for c in line:
		if c.alive and c.team != sh.team and not c in hit_chars:
			var near := Geometry3D.get_closest_point_to_segment(c.eye(), from, final)
			if near.distance_to(c.eye()) < 1.6 and near.distance_to(from) > 2.0:
				_near_miss(c, id)
				if c.is_local():
					Sfx.play("whiz", near, 12.0, -2.0, 0.1)
				elif c.is_player and Net.host:
					Net.host.ev(["snd", "whiz", near, 12.0, -2.0, 0.1], c.peer)
				elif c.controller:
					c.controller.on_threat(sh.global_position, sh)

## 这颗子弹有可能打到、擦过的人
func _in_line(_sh: Character, _from: Vector3, _dir: Vector3) -> Array[Character]:
	return chars

## 子弹从身边擦过
func _near_miss(_c: Character, _id: String) -> void:
	pass

## 开枪者看到的目标姿势：联机玩家按其画面时刻回溯，其余取当前
func _seen(c: Character, by: Character) -> Array:
	return Net.host.pose(c, by.view) if Net.host and by.view > 0.0 else []

func _hit_feedback(_sh: Character, c: Character, r: Dictionary, dir: Vector3) -> void:
	var sk := Net.unskip()
	_flinch(c, r.group, dir)
	if r.group == 0:
		if c.helmet:
			_fx("helmet_spark", [r.pos, dir])
			Sfx.at("hit_helmet", r.pos, 70.0, 0.0)
		else:
			Sfx.at("hit_head", r.pos, 70.0, 0.0)
		_fx("blood", [r.pos, dir, 1.0])
	else:
		_fx("blood", [r.pos, dir, 0.4])
		Sfx.at("hit_flesh", r.pos, 24.0, -4.0)
	Net.skip = sk

func _shield_feedback(c: Character, at: Vector3, dir: Vector3) -> void:
	var sk := Net.unskip()
	c.model.on_block(dir)
	if Net.host:
		Net.host.ev(["block", c.cid, dir])
	_fx("shield_spark", [at, dir])
	Sfx.at("shield_hit%d" % randi_range(1, 3), at, 60.0, 0.0, 0.08)
	if c.controller:
		c.controller.noise_t = clock
	Net.skip = sk

## 中弹的反应：部位与方向压成一个小整数
func _flinch(c: Character, grp: int, dir: Vector3) -> void:
	c.model.on_hurt(grp, dir)
	if Net.host:
		Net.host.ev(["flinch", c.cid, grp | posmod(roundi(atan2(dir.x, dir.z) / TAU * 64.0), 64) << 2])

func knife_attack(c: Character, heavy: bool) -> void:
	if mirror:                 # 是否砍中由房主决定，结果随后就到
		return
	var sk := Net.unskip()
	var a := c.eye()
	var b := a + c.aim_dir() * Character.KNIFE_RANGE
	var h := _world_ray(a, b)
	if not h.is_empty():
		b = h.position
	var best: Character = null
	var bd := 9.0
	for e in chars:
		if e.alive and e.team != c.team:
			var pose := _seen(e, c)
			if pose.is_empty():
				pose = [e.global_position, e.yaw]
			var ax: Vector3 = pose[0] + Vector3(0, 0.5, 0)
			var p := Geometry3D.get_closest_points_between_segments(a, b, ax, ax + Vector3(0, 1.1, 0))
			if p[0].distance_to(p[1]) < 0.5 and a.distance_to(p[0]) < bd:
				bd = a.distance_to(p[0])
				best = e
	if best:
		var facing := Basis(Vector3.UP, best.yaw) * Vector3.FORWARD
		var to := (best.global_position - c.global_position).normalized()
		var behind := facing.dot(to) > 0.6
		if best.shield_up() and facing.dot(to) < -0.45:       # 刀砍在盾上
			_shield_feedback(best, best.chest_pos() - to * 0.45, to)
			Net.skip = sk
			return
		var dmg := (180 if behind else 65) if heavy else (90 if behind else 40)
		Sfx.at("knife_hit", best.chest_pos(), 20.0)
		_fx("blood", [best.chest_pos(), to, 0.8])
		damage(best, c, dmg, "knife", 1, to)
	elif not h.is_empty():
		Sfx.at("impact_stone", b, 14.0, -8.0)
		_fx("impact", [b, h.normal, str(h.collider.get_meta("mat", "stone")), c.aim_dir()])
	Net.skip = sk

func damage(v: Character, a: Character, dmg: int, id: String, grp: int, dir: Vector3, wallbang := false) -> void:
	if mirror or not v.alive or dmg <= 0 or state == State.OVER:
		return
	var sk := Net.unskip()
	_damage(v, a, dmg, id, grp, dir, wallbang)
	Net.skip = sk

func _damage(v: Character, a: Character, dmg: int, id: String, grp: int, dir: Vector3, wallbang: bool) -> void:
	if a and v.spawn_protect > 0.0:
		return
	var hpd := float(dmg)
	var pen: float = Weapons.DATA[id].get("pen", 0.6) if Weapons.DATA.has(id) else 1.0
	var covered := v.armor > 0 and (grp in [1, 2] or grp == 0 and v.helmet or id == "he")
	var burn: bool = Weapons.DATA.has(id) and Weapons.d(id).has("fire")
	if burn:
		covered = false           # 护甲挡不住火
	if covered and id != "fall" and id != "bomb":
		hpd = dmg * pen
		v.armor = maxi(0, v.armor - int((dmg - hpd) * 0.5 + 0.5))
	var real := mini(int(hpd), v.hp)
	v.hp -= int(hpd)
	if not burn:
		v.tag = minf(v.tag, 0.45 if not covered else 0.62)
	if a and a.team != v.team:
		v.damage_from[a] = v.damage_from.get(a, 0) + real
		a.rec.on_damage(id, real)
		var hf: Array = v.hits_from.get_or_add(a, [0, -1.0])
		if hf[1] != clock:
			hf[0] += 1
			hf[1] = clock
		if a == player:
			dealt.emit(real, grp == 0, v.hp <= 0)
		elif a.peer > 1 and Net.host:
			Net.host.ev(["dealt", real, grp == 0, v.hp <= 0], a.peer)
	var src := a.global_position if a and not burn else v.global_position - dir * 3.0
	v.hurt.emit(real, src)
	if v.peer > 1 and Net.host:
		Net.host.ev(["hurt", real, src], v.peer)
	if a:
		damaged.emit(v, a, int(hpd), grp == 0)
	if a and not burn and v.controller and v.controller.has_method("on_threat"):
		v.controller.on_threat(src, a)
	if v.hp <= 0:
		v.hp = 0
		v.hit_grp = grp
		_kill(v, a, id, grp == 0, wallbang, dir)

func _kill(v: Character, a: Character, id: String, head: bool, wallbang: bool, dir: Vector3) -> void:
	v.deaths += 1
	v.rec.streak = 0
	var assist: Character = null
	for c: Character in v.damage_from:
		if c != a and v.damage_from[c] >= 41 and is_instance_valid(c):
			assist = c
			c.assists += 1
			break
	if a and a != v and a.team != v.team:
		a.kills += 1
		a.round_kills += 1
		a.rec.on_kill(id, head, a.global_position.distance_to(v.global_position))
		if dm:
			score[group(a)] += 1
		add_money(a, Weapons.DATA[id].get("reward", 300) if Weapons.DATA.has(id) else 300)
	if v == player or v.peer > 1:
		var rep := death_report(v, a, id, head, wallbang)
		if v == player:
			died.emit(rep)
		elif Net.host:
			Net.host.ev(["died", rep], v.peer)
	if v.has_bomb:
		v.has_bomb = false
		v.die(dir, v.hit_grp, id)
		drop_bomb(v)
	else:
		v.die(dir, v.hit_grp, id)
	var best: Weapons.Inst = v.weapons[0] if v.weapons[0] else v.weapons[1]
	if best and not free_buy():
		drop_weapon(v, best)
	v.weapons = [null, null, null]
	v.nades.clear()
	v.armor = 0
	v.helmet = false
	v.kit = false
	Sfx.at("death", v.global_position, 26.0, -3.0, 0.1)
	if Net.host:
		Net.host.ev(["kill", v.cid, a.cid if a else -1, id, head, wallbang, assist.cid if assist else -1, dir, v.hit_grp])
	killed.emit({victim = v, attacker = a, weapon = id, head = head, wall = wallbang, assist = assist})
	if not free_buy():
		brain[v.team].on_ally_down(v)
		if a and a.team != v.team:
			brain[a.team].on_enemy_down(a)

## 阵亡信息：被谁、用什么、多远打倒，以及与每个敌人的互相伤害 rows: [[cid, 你造成, 命中次数, 你受到, 命中次数]]
func death_report(v: Character, a: Character, id: String, head: bool, wallbang: bool) -> Dictionary:
	var rows := []
	for e in chars:
		if e.team == v.team:
			continue
		var gave: int = e.damage_from.get(v, 0)
		var took: int = v.damage_from.get(e, 0)
		if gave > 0 or took > 0 or e == a:
			rows.append([e.cid, gave, e.hits_from.get(v, [0])[0], took, v.hits_from.get(e, [0])[0]])
	rows.sort_custom(func(x: Array, y: Array) -> bool:
		if a and (x[0] == a.cid) != (y[0] == a.cid):
			return x[0] == a.cid
		return x[1] + x[3] > y[1] + y[3])
	var by := a if a and a != v else null
	return {by = by.cid if by else -1, w = id, head = head, wall = wallbang, own = a == v, dist = by.global_position.distance_to(v.global_position) if by else 0.0, hp = by.hp if by else 0, armor = by.armor if by else 0, rows = rows}

# ---------- 投掷物 ----------

func throw_nade(c: Character, id: String, pos: Vector3, vel: Vector3) -> void:
	if mirror:
		return
	var sk := Net.unskip()
	_uid += 1
	if Net.host:
		Net.host.ev(["nade", _uid, id, pos, vel, c.cid])
	Net.skip = sk
	_spawn_nade(c, id, pos, vel, _uid)

func _spawn_nade(c: Character, id: String, pos: Vector3, vel: Vector3, uid: int) -> void:
	var n := Nade.new()
	n.uid = uid
	n.id = id
	n.vel = vel
	n.thrower = c
	n.game = self
	add_child(n)
	n.global_position = pos
	n.reset_physics_interpolation()

func nade_pop(n: Nade) -> void:
	var p := n.global_position
	if Net.host:
		Net.host.ev(["nade_gone", n.uid])
	match n.id:
		"he":
			_fx("explosion", [p, false])
			Sfx.at("he_explode", p, 150.0, 5.0)
			_shake(p, 18.0, 0.7)
			noise(p, 45.0, n.thrower)
			breach_near(p, 2.6)
			for c in chars:
				if not c.alive or (c.team == n.thrower.team and c != n.thrower):
					continue
				var d := c.chest_pos().distance_to(p)
				if d < 9.0 and _clear(p + Vector3.UP * 0.1, c.chest_pos()):
					damage(c, n.thrower, int(98.0 * exp(-d * d / 18.0)), "he", 1, (c.chest_pos() - p).normalized())
		"flash":
			_fx("flash_burst", [p])
			Sfx.at("flash_explode", p, 110.0, 3.0)
			for c in chars:
				if not c.alive:
					continue
				var d := c.eye().distance_to(p)
				if d > 40.0 or not _clear(p, c.eye()) or smoke_blocks(p, c.eye()):
					continue
				var facing := c.aim_dir().dot((p - c.eye()).normalized())
				var k := clampf(1.15 - d / 42.0, 0.0, 1.0)
				var t := (4.6 if facing > 0.5 else (2.6 if facing > -0.1 else 0.8)) * k
				if c.team == n.thrower.team and c != n.thrower and not c.is_player:
					t *= 0.4   # 机器人队友会提前背闪
				if t > 0.2:
					c.blind(t)
		"smoke":
			var gp := floor_at(p)
			smokes.append({pos = gp + Vector3.UP * 1.3, born = clock, end = clock + 18.0})
			fx.smoke_cloud(gp, 18.0)
			if Net.host:
				Net.host.ev(["smoke", gp, 18.0])
			Sfx.at("smoke_pop", p, 50.0)
			for f: Dictionary in fires.duplicate():
				if _smothered(f.pos):
					put_out(f)
		"molly", "inc":
			Sfx.at("glass" if n.id == "molly" else "nade_bounce", p, 45.0, 2.0)
			noise(p, 28.0, n.thrower)
			var gp := floor_at(p)
			if p.y - gp.y > 2.5 or _smothered(gp):
				_fx("fizz", [p])
				Sfx.at("fire_out", p, 30.0)
				return
			Sfx.at("fire_start", p, 60.0, 3.0)
			start_fire(n.uid, n.id, spread_fire(gp, n.uid), FIRE_TIME, n.thrower)

# ---------- 火 ----------

const FIRE_TIME := 7.0
const FIRE_R := 3.3                # 火势蔓延半径
const FIRE_CELL := 0.86
const FIRE_DMG := 8                # 每次结算的最大伤害
const FIRE_STEP := 13              # 每隔多少帧烧一次（约 0.2 秒）

var _burn := {}                    # Character -> 连续身处火中的次数

## 从落点沿地面向外蔓延：遇墙停下，能上下台阶和坡道，不会翻墙
func spread_fire(gp: Vector3, uid: int) -> PackedVector3Array:
	var r := RandomNumberGenerator.new()
	r.seed = uid * 7919 + 17
	var out := PackedVector3Array([gp])
	var seen := {Vector2i.ZERO: true}
	var open: Array = [[Vector2i.ZERO, gp]]
	while not open.is_empty() and out.size() < 34:
		var o: Array = open.pop_front()
		for s: Vector2i in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var k: Vector2i = o[0] + s
			if seen.has(k):
				continue
			var off := Vector2(k.x * 0.5, k.y * 0.866) * FIRE_CELL
			if off.length() > FIRE_R:
				continue
			var from: Vector3 = o[1]
			var to := Vector3(gp.x + off.x + r.randf_range(-0.16, 0.16), from.y, gp.z + off.y + r.randf_range(-0.16, 0.16))
			if not _clear(from + Vector3.UP * 0.35, to + Vector3.UP * 0.35):
				continue
			var f := floor_at(to)
			if absf(f.y - from.y) > 0.75:
				continue
			seen[k] = true
			out.append(f)
			open.append([k, f])
	return out

func start_fire(uid: int, id: String, pts: PackedVector3Array, life: float, by: Character, born := clock) -> void:
	fires.append({uid = uid, id = id, pos = pts[0], pts = pts, born = born, end = clock + life, by = by})
	fx.fire(uid, pts, life, clock - born)
	if Net.host:
		Net.host.ev(["burn", uid, id, pts, life, by.cid, 0.0])

func put_out(f: Dictionary) -> void:
	fires.erase(f)
	fx.fire_out(f.uid)
	Sfx.at("fire_out", f.pos, 40.0)
	if Net.host:
		Net.host.ev(["burn_out", f.uid])

func _smothered(p: Vector3) -> bool:
	for s: Dictionary in smokes:
		if s.end > clock + 0.5 and Vector2(s.pos.x - p.x, s.pos.z - p.z).length() < 4.2 and absf(s.pos.y - 1.3 - p.y) < 2.5:
			return true
	return false

## 某处离火焰还有多远（米），没有火时为 INF。给出 who 时只算会烧伤他的火（队友放的火不伤自己人）
func fire_dist(p: Vector3, who: Character = null) -> float:
	var best := INF
	for f: Dictionary in fires:
		if who and not _burns(f, who):
			continue
		if absf(p.x - f.pos.x) > FIRE_R + 4.0 or absf(p.z - f.pos.z) > FIRE_R + 4.0:
			continue
		for q: Vector3 in f.pts:
			if absf(q.y - p.y) < 1.3:
				best = minf(best, Vector2(q.x - p.x, q.z - p.z).length())
	return best

func _burns(f: Dictionary, c: Character) -> bool:
	return c == f.by or not is_instance_valid(f.by) or c.team != f.by.team

func _smoke_fire_tick() -> void:
	smokes = smokes.filter(func(s: Dictionary) -> bool: return s.end > clock)
	fires = fires.filter(func(f: Dictionary) -> bool: return f.end > clock)

## 每 0.2 秒结算一次：刚踏进去较轻，约一秒后达到每秒 40 点
func _burn_tick() -> void:
	if _tick % FIRE_STEP != 0:
		return
	if fires.is_empty():
		_burn.clear()
		return
	for c in chars:
		if not c.alive:
			_burn.erase(c)
			continue
		var hit: Dictionary = {}
		for f: Dictionary in fires:
			if not _burns(f, c) or Vector2(c.global_position.x - f.pos.x, c.global_position.z - f.pos.z).length() > FIRE_R + 1.0:
				continue
			for q: Vector3 in f.pts:
				var d := Vector2(q.x - c.global_position.x, q.z - c.global_position.z).length()
				if d < 0.66 and c.global_position.y - q.y > -0.6 and c.global_position.y - q.y < 1.0 and clock - f.born > q.distance_to(f.pos) * 0.28:
					hit = f
					break
			if not hit.is_empty():
				break
		if hit.is_empty():
			_burn[c] = maxi(0, _burn.get(c, 0) - 1)
			continue
		_burn[c] = _burn.get(c, 0) + 1
		var dir: Vector3 = (c.global_position - hit.pos) * Vector3(1, 0, 1)
		Sfx.at("burn", c.chest_pos(), 16.0, -4.0)
		damage(c, hit.by if is_instance_valid(hit.by) else null, mini(FIRE_DMG, 3 + _burn[c]), hit.id, 3, dir.normalized() if dir.length() > 0.1 else Vector3.FORWARD)

func _clear(a: Vector3, b: Vector3) -> bool:
	return _world_ray(a, b).is_empty()

## 视线是否被烟雾遮挡
func smoke_blocks(a: Vector3, b: Vector3) -> bool:
	for s: Dictionary in smokes:
		if clock - s.born < 0.35:
			continue
		var p := Geometry3D.get_closest_point_to_segment(s.pos, a, b)
		var d := p.distance_to(s.pos)
		if d < 3.4 and 2.0 * sqrt(3.4 * 3.4 - d * d) > 1.8:
			return true
	return false

func in_smoke(p: Vector3) -> float:
	var v := 0.0
	for s: Dictionary in smokes:
		v = maxf(v, clampf((3.5 - p.distance_to(s.pos)) / 1.0, 0.0, 1.0) * clampf((clock - s.born) / 0.7, 0.0, 1.0) * clampf((s.end - clock) / 0.8 + 0.3, 0.0, 1.0))
	return v

func visible_between(a: Vector3, b: Vector3) -> bool:
	return not smoke_blocks(a, b) and _clear(a, b)

## 机器人最远能看清多远处的这个人
func sight(_e: Character) -> float:
	return 95.0

## 开枪声音是否被压低（远征的消音器）
func hushed(c: Character) -> bool:
	return xs != null and c.team == 1 and xs.owns(c, "quiet")

## 换子弹要花平时的几成时间（远征的专长和套装）
func reload_k(c: Character) -> float:
	return xs.reload_k(c) if xs != null else 1.0

## 敌人认出他要多花几倍时间
func shy(_c: Character) -> float:
	return 1.0

## 使用键现在另有用处，不去捡地上的枪
func use_taken(c: Character) -> bool:
	return can_defuse(c) or xs != null and not (xs.near_down(c.global_position).is_empty() and xs.near_use(c.global_position).is_empty())

## 炸开第 i 处封死的门洞；at 是炸点，碎块往另一侧飞。谁都可以调用，加入者的机器由房主通知
func breach(i: int, at: Vector3) -> void:
	if map.breaches[i].open:
		return
	if Net.host:
		Net.host.ev(["breach", i, at])
	var b: Dictionary = map.breaches[i]
	b.open = true
	b.node.blow(at)
	Sfx.play("wall_break", b.pos + Vector3.UP * 1.2, 120.0, 3.0)
	fx.rubble(b.pos, b.normal * (-1.0 if (at - b.pos).dot(b.normal) > 0.0 else 1.0), map.snowy)

## 在 p 爆炸：炸开 reach 米内、中间没有挡着的门洞
func breach_near(p: Vector3, reach: float) -> void:
	for i in map.breaches.size():
		var b: Dictionary = map.breaches[i]
		var o: Vector3 = b.pos + Vector3.UP * 1.2
		o += b.normal * (0.3 if (p - o).dot(b.normal) > 0.0 else -0.3)
		if not b.open and p.distance_to(o) < reach and _clear(p + Vector3.UP * 0.1, o):
			breach(i, p)

func radar_marks() -> Array:
	return xs.radar() if xs else []

func noise(pos: Vector3, radius: float, src: Character) -> void:
	if mirror:
		return
	for c in chars:
		if c.alive and c.team != src.team and c.controller and c.controller.has_method("on_noise"):
			if c.global_position.distance_to(pos) < radius:
				c.controller.on_noise(pos, src)

func mark_spotted(c: Character) -> void:
	spotted[c] = clock + 1.2

# ---------- 玩家请求（加入者在 NetGame 里改为发给房主） ----------

const ORDERS := [["follow", -1, "跟我来"], ["site", 0, "去 A 点"], ["site", 1, "去 B 点"], ["hold", -1, "原地防守"], ["free", -1, "自由行动"]]

func order(c: Character, i: int) -> void:
	if free_buy() or not c.alive or state not in [State.LIVE, State.FREEZE] or clock < c.get_meta("order_cd", 0.0) or team_chars(c.team).size() < 2:
		return
	c.set_meta("order_cd", clock + 0.8)
	say_radio(c, ORDERS[i][2])
	brain[c.team].command(c, ORDERS[i][0], ORDERS[i][1])

func say_radio(c: Character, text: String) -> void:
	radio.emit(c, text)
	if Net.host:
		for o in chars:
			if o.peer > 1 and o.team == c.team:
				Net.host.ev(["radio", c.cid, text], o.peer)

func drop_held(c: Character) -> void:
	if c.alive and not is_frozen():
		c.drop_current()

## 联机预测，仅 NetGame 使用
func predict(c: Character, dt: float) -> void:
	c.step(dt)

func puppet_tick(_c: Character, _dt: float) -> void:
	pass
