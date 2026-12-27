class_name Bot
extends Node
## 机器人：感知 -> 决策 -> 瞄准/移动，只通过 Cmd 操作角色，不作弊读墙后位置。

# 简单 / 普通 / 困难
const REACT := [0.62, 0.38, 0.23]
const AIM_ERR := [5.0, 3.2, 1.7]       # 初始瞄准误差（度）
const AIM_MIN := [1.45, 0.78, 0.36]     # 收敛后的误差
const AIM_K := [6.0, 9.5, 14.0]
const TURN := [320.0, 520.0, 800.0]
const RECOIL := [0.25, 0.62, 0.88]      # 压枪能力
const HEAD := [0.12, 0.38, 0.65]
const FOV := [0.42, 0.28, 0.17]         # 视野夹角余弦
const HEAR := [0.6, 0.85, 1.0]

var c: Character
var game: Game
var brain: TeamBrain
var lvl := 1
var rng := RandomNumberGenerator.new()

var target: Character
var vis := {}                # Character -> 持续可见秒数
var vis_part := {}           # Character -> 是否看得到头
var last_seen := Vector3.INF
var last_seen_t := -99.0
var last_enemy: Character
var safe_pos := Vector3.ZERO
var _sense := 0.0
var _err := Vector2.ZERO
var _err_goal := Vector2.ZERO
var _err_t := 0.0
var _on_target := 0.0
var _aim_head := false
var _burst := 0
var _burst_pause := 0.0
var _strafe := 0.0
var _strafe_t := 0.0
var _spray_crouch := false

var goal := Vector3.INF
var path := PackedVector3Array()
var pi := 0
var _path_t := 0.0
var _stuck_t := 0.0
var _stuck_pos := Vector3.ZERO
var _unstick := 0.0
var _unstick_dir := Vector2.ZERO
var arrived := false

var route_i := 0
var staging := false
var noise_pos := Vector3.INF
var noise_t := -99.0
var threat_t := -99.0
var _hold_until := 0.0
var _scan := 0.0
var _scan_t := 0.0
var _chase := false
var _buy_t := 0.0
var _bought := false
var job := {}                # 投掷任务
var _nade_cd := 0.0
var _plant_spot := Vector3.INF
var _guard := {}
var sense_gap := 0.1         # 隔多久看一次周围
var shaky := 1.0             # 被压制时瞄不准
var late := Vector3.INF      # 远征：落在后面了，要赶去的地方
var _cmd: Cmd

func setup(ch: Character, g: Game, diff: int) -> void:
	c = ch
	game = g
	lvl = clampi(diff, 0, 2)
	rng.randomize()

func on_spawn() -> void:
	brain = game.brain[c.team]
	_cmd = c.cmd
	_cmd.yaw = c.yaw
	_cmd.pitch = 0.0
	target = null
	vis.clear()
	vis_part.clear()
	last_seen = Vector3.INF
	last_seen_t = -99.0
	noise_t = -99.0
	threat_t = -99.0
	goal = Vector3.INF
	path = PackedVector3Array()
	route_i = 0
	staging = false
	job = {}
	_guard = {}
	_plant_spot = Vector3.INF
	_buy_t = rng.randf_range(0.6, 5.0)
	_bought = false
	_nade_cd = rng.randf_range(4.0, 12.0)
	safe_pos = c.global_position
	arrived = false
	_roam = Vector3.INF

# ---------- 外部事件 ----------

func on_noise(pos: Vector3, src: Character) -> void:
	if c.global_position.distance_to(pos) > 60.0 * HEAR[lvl]:
		return
	# 听声只有大致方位
	var d := c.global_position.distance_to(pos)
	noise_pos = pos + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * d * 0.08
	noise_t = game.clock
	brain.heard(noise_pos, src)
	if last_enemy == null:
		last_enemy = src

## 真人队友看见了敌人
func on_told(pos: Vector3) -> void:
	if target == null and game.clock - noise_t > 1.0:
		noise_pos = pos
		noise_t = game.clock

func on_threat(pos: Vector3, src: Character) -> void:
	noise_pos = pos
	noise_t = game.clock + 0.6
	threat_t = game.clock + 2.0
	if target == null:
		last_enemy = src
		job = {}

func force_move() -> void:
	goal = Vector3.INF
	_hold_until = 0.0

# ---------- 主循环 ----------

func think(dt: float) -> void:
	_cmd = c.cmd
	_cmd.move = Vector2.ZERO
	_cmd.jump = false
	_cmd.crouch = false
	_cmd.walk = false
	_cmd.fire = false
	_cmd.fire2 = false
	_cmd.reload = false
	_cmd.use = false
	if game.dm and game.state == Game.State.OVER:
		return
	if game.is_frozen():
		_buy_t -= dt
		if _buy_t <= 0.0 and not _bought:
			_bought = true
			_buy()
		if c.cur != "knife" and not game.exped:
			c.select("knife")
		return
	_sense -= dt
	if _sense <= 0.0:
		_sense = sense_gap
		_perceive(sense_gap)
	_nade_cd -= dt
	if c.blind_t > 0.5:
		_blinded(dt)
		_flee_fire()
		return
	if c.special != "" and game.foes.think(self, dt):
		_flee_fire()
		return
	if game.exped and c.team == 0 and game.tact.think(self, dt):
		_flee_fire()
		return
	late = brain.catch_up(c) if game.exped else Vector3.INF
	if not job.is_empty() and target == null:
		_do_nade(dt)
		return
	if target:
		job = {}
		_fight(dt)
		if game.exped and brain.hushed_up(c):        # 还没被发现：只瞄着，等队长先开枪
			_cmd.fire = false
			_cmd.move = Vector2.ZERO
			_nade_cd = maxf(_nade_cd, 1.0)
		if late != Vector3.INF:                      # 边打边跟上
			_go(late, dt, 1.0)
	else:
		_on_target = 0.0
		_err_t = 0.0
		_err = Vector2(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6)) * AIM_ERR[lvl]
		safe_pos = c.global_position
		_objective(dt)
		_idle_weapon()
	if late != Vector3.INF:                          # 赶路时不静步、不蹲、不开镜
		_cmd.walk = false
		_cmd.crouch = false
		_cmd.fire2 = c.zoom > 0 and game._tick % 6 < 3
	_flee_fire()

func _perceive(step: float) -> void:
	var eye := c.eye()
	var ad := c.aim_dir()
	var best: Character = null
	var bs := INF
	# 静止架枪反应快，跑动中反应慢：这就是防守方的先手优势
	var mv := Vector2(c.velocity.x, c.velocity.z).length()
	var react: float = REACT[lvl] * lerpf(0.52, 1.3, clampf(mv / 3.2, 0.0, 1.0))
	for e in game.chars:
		if not e.alive or e.team == c.team or e.bound:
			vis.erase(e)
			continue
		var seen := false
		var to := e.head_pos() - eye
		var d := to.length()
		var cosv: float = FOV[lvl]
		if e == target:
			cosv = -0.2
		if c.blind_t <= 0.5 and d < game.sight(e) and (to / d).dot(ad) > cosv:
			var hv := game.visible_between(eye, e.head_pos())
			vis_part[e] = hv
			seen = hv or game.visible_between(eye, e.chest_pos())
		if seen:
			var was: float = vis.get(e, 0.0)
			# 边缘视野与远距离反应更慢
			var rate := 1.0 if (to / d).dot(ad) > 0.8 else 0.65
			if d > 40.0:
				rate *= 0.8
			vis[e] = was + step * rate
			var cosd := (to / d).dot(ad)   # 正对预瞄方向时反应更快
			if vis[e] >= react * game.shy(e) * (0.45 if game.clock - last_seen_t < 3.0 else (0.75 if cosd > 0.96 else 1.0)):
				brain.report(e, c)
				game.mark_spotted(e)
				var s := d - (14.0 if e == target else 0.0) - (8.0 if e.defuse_t > 0.0 or e.plant_t > 0.0 else (12.0 if e.special == "radio" else 0.0))
				if s < bs:
					bs = s
					best = e
		else:
			vis.erase(e)
	if best != target:
		if best:
			_aim_head = rng.randf() < HEAD[lvl]
			_err = Vector2(rng.randf_range(-1, 1), rng.randf_range(-0.7, 0.7)) * AIM_ERR[lvl]
			_err_goal = _err
			_burst = 0
			_on_target = 0.0
			_strafe_t = 0.0
			_spray_crouch = rng.randf() < 0.35
		else:
			_chase = rng.randf() < (0.7 if game.dm else (0.5 if c.team == 0 else 0.18)) and c.hp > (25 if game.dm else 45)
		target = best
	if target:
		last_seen = target.global_position
		last_seen_t = game.clock
		last_enemy = target

# ---------- 瞄准 ----------

func _aim_at(p: Vector3, dt: float, k: float, comp := 0.0) -> float:
	var to := p - c.eye()
	var ty := atan2(-to.x, -to.z)
	var tp := atan2(to.y, Vector2(to.x, to.z).length())
	ty += deg_to_rad(_err.x + c.recoil.x * comp)
	tp += deg_to_rad(_err.y - c.recoil.y * comp)
	return _turn(ty, tp, dt, k)

func _turn(ty: float, tp: float, dt: float, k: float) -> float:
	var dy := wrapf(ty - _cmd.yaw, -PI, PI)
	var dp := tp - _cmd.pitch
	var mx := deg_to_rad(TURN[lvl]) * dt
	var f := 1.0 - exp(-dt * k)
	_cmd.yaw = wrapf(_cmd.yaw + clampf(dy * f, -mx, mx), -PI, PI)
	_cmd.pitch = clampf(_cmd.pitch + clampf(dp * f, -mx, mx), -1.4, 1.4)
	return rad_to_deg(sqrt(dy * dy + dp * dp))

func _look_soft(p: Vector3, dt: float, k := 6.0) -> void:
	_err = Vector2.ZERO
	_aim_at(p, dt, k)

# ---------- 战斗 ----------

func _fight(dt: float) -> void:
	var e := target
	var d := c.eye().distance_to(e.head_pos())
	_err_t -= dt
	if _err_t <= 0.0:
		_err_t = rng.randf_range(0.16, 0.36)
		var amp: float = lerpf(AIM_ERR[lvl], AIM_MIN[lvl], clampf(_on_target / 0.9, 0.0, 1.0))
		amp *= clampf(1.2 - d / 70.0, 0.45, 1.3)
		var mv := Vector2(e.velocity.x, e.velocity.z).length()
		amp *= (1.0 + mv * 0.09) * shaky
		_err_goal = Vector2(rng.randfn(0, 0.6), rng.randfn(0, 0.45)) * amp
	_err = _err.lerp(_err_goal, 1.0 - exp(-dt * 9.0))
	_on_target += dt
	var p := e.chest_pos() + Vector3(0, 0.08, 0)
	if vis_part.get(e, false) and (_aim_head or not game.visible_between(c.eye(), e.chest_pos()) or c.cur == "hawk" and lvl > 0):
		p = e.head_pos()
	if c.cur == "n96":
		p = e.chest_pos()
	elif e.special == "shield" and e.shield_hit(c.eye(), e.chest_pos()) != Vector3.INF:       # 盾挡着：打下面露出来的脚
		p = e.global_position + Vector3.UP * 0.17
	p += e.velocity * 0.03
	# 误差已含在瞄准里，这里取不含误差的偏差决定是否开火
	var off := _aim_at(p, dt, AIM_K[lvl], RECOIL[lvl])
	var tol: float = rad_to_deg(atan(0.30 / maxf(d, 0.5))) + 0.35 + AIM_MIN[lvl] * 0.8
	if c.cur == "s12":
		tol += 1.2

	var w := Weapons.d(c.cur)
	var it := c.inst()
	# 武器选择
	if int(w.slot) >= Weapons.Slot.KNIFE:
		c.select_best()
		if c.cur == "knife":
			_knife_rush(e, d)
		return
	if it.ammo == 0 or c.reload_t > 0.0 and not (w.has("shell") and it.ammo > 1):
		if c.weapons[1] and int(w.slot) == 0 and c.weapons[1].ammo > 0 and d < 16.0 and c.reload_t > 0.9:
			c.select(c.weapons[1].id)
		elif it.ammo == 0 and it.reserve == 0:
			for s in [0, 1]:
				if c.weapons[s] and c.weapons[s].ammo + c.weapons[s].reserve > 0:
					c.select(c.weapons[s].id)
					return
			c.select("knife")
		else:
			if game.exped and c.team == 0 and c.reload_t <= 0.0:
				Voice.say(c, "reload", 26.0)
			_cmd.reload = true
			_retreat(e)
		return
	var sniper := c.cur == "n96"
	if sniper and c.zoom == 0 and d > 9.0 and c.next_fire <= 0.0:
		_cmd.fire2 = game._tick % 6 < 3
	elif w.has("zoom") and (c.zoom == 0) == (d > 17.0) and game._tick % 40 < 3:       # 远处开镜，近处关镜
		_cmd.fire2 = true
	# 走位
	var close := d < 7.5
	_strafe_t -= dt
	if _strafe_t <= 0.0:
		if _strafe != 0.0 and not close:
			_strafe = 0.0
			_strafe_t = rng.randf_range(0.45, 0.95)
			_burst = _burst_len(d)
		else:
			_strafe = -1.0 if rng.randf() < 0.5 else 1.0
			_strafe_t = rng.randf_range(0.22, 0.5) if not close else rng.randf_range(0.3, 0.7)
			if lvl == 0 and rng.randf() < 0.5:
				_strafe = 0.0
	if sniper:
		_strafe = 0.0 if c.next_fire < 0.35 else _strafe
	if c.plant_t <= 0.0:
		_cmd.move = Vector2(_strafe, 0.0)
		if close and w.auto:
			_cmd.move.y = 0.25
		if _strafe != 0.0 and not _can_step(_strafe):
			_strafe = -_strafe
			_cmd.move.x = 0.0
	_cmd.crouch = _spray_crouch and _strafe == 0.0 and d > 9.0 and c.shots > 3.0 and lvl > 0
	# 开火节奏
	_burst_pause -= dt
	var sp := Vector2(c.velocity.x, c.velocity.z).length()
	var steady: bool = sp < c.max_speed() * 0.40 or close or (w.spread[2] < 2.0 and d < 14.0)
	if off < tol and steady and _burst_pause <= 0.0:
		if sniper and (c.zoom == 0 and d > 9.0):
			return
		if w.auto:
			_cmd.fire = true
			if c.shots >= _burst_len(d):
				_burst_pause = rng.randf_range(0.22, 0.45) if d > 12.0 else 0.0
		elif c.next_fire <= 0.0:
			_cmd.fire = not c._fire_latch
			if _cmd.fire:
				var gap := 0.05 if d < 10.0 else (0.16 if d < 22.0 else 0.3)
				if c.cur == "hawk":
					gap += 0.25
				_burst_pause = gap * rng.randf_range(0.7, 1.5) * [1.8, 1.2, 1.0][lvl]

func _burst_len(d: float) -> int:
	if d < 9.0:
		return 30
	if d < 18.0:
		return rng.randi_range(6, 11)
	if d < 32.0:
		return rng.randi_range(3, 6)
	return rng.randi_range(2, 3)

func _knife_rush(e: Character, d: float) -> void:
	var to := (e.global_position - c.global_position)
	_move_dir(to)
	if d < 2.0:
		_cmd.fire = true

func _can_step(side: float) -> bool:
	var dir := Basis(Vector3.UP, c.yaw) * Vector3(side, 0, 0)
	var q := PhysicsRayQueryParameters3D.create(c.global_position + Vector3.UP * 0.7, c.global_position + Vector3.UP * 0.7 + dir * 0.9, 1)
	return c.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _retreat(e: Character) -> void:
	var to := safe_pos - c.global_position
	to.y = 0
	if to.length() < 0.7:
		to = c.global_position - e.global_position
	_move_dir(to)

func _blinded(dt: float) -> void:
	var to := safe_pos - c.global_position
	to.y = 0
	if to.length() > 0.6:
		_move_dir(to)
	else:
		_cmd.crouch = true
	# 凭记忆朝最后方向扫射
	if game.clock - last_seen_t < 1.2 and lvl > 0 and c.inst() and int(Weapons.d(c.cur).slot) < 2:
		_cmd.fire = rng.randf() < 0.7
	_cmd.yaw += sin(game.clock * 3.0) * dt * 0.6

func _idle_weapon() -> void:
	if c.plant_t > 0.0 or c.cur == "bomb":
		return
	if int(Weapons.d(c.cur).slot) >= Weapons.Slot.KNIFE and game.clock - noise_t < 6.0:
		c.select_best()
	# 开局持刀赶路，接近交战区就换枪
	elif c.cur == "knife" and brain.live_t > 4.5 + c.bot_index * 0.4:
		c.select_best()
	var it := c.inst()
	if it and it.id != "knife" and game.clock - last_seen_t > 1.2:
		if it.ammo < it.data().mag * 0.6 and it.reserve > 0:
			_cmd.reload = true
	if c.weapons[0] and c.weapons[0].ammo + c.weapons[0].reserve == 0 and c.weapons[1] and c.cur == c.weapons[0].id:
		c.select(c.weapons[1].id)

# ---------- 移动 ----------

func _move_dir(dir: Vector3) -> void:
	dir.y = 0
	if dir.length() < 0.01:
		return
	var l := Basis(Vector3.UP, -_cmd.yaw) * dir.normalized()
	_cmd.move = Vector2(l.x, -l.z)

## 找一条去 p 的路
func _find(p: Vector3) -> void:
	goal = p
	_path_t = rng.randf_range(2.5, 4.0)
	path = NavigationServer3D.map_get_path(c.get_world_3d().navigation_map, c.global_position, p, true)
	pi = 1 if path.size() > 1 else 0

## 走路时要让开的人
func _beside() -> Array[Character]:
	return game.chars

func _go(p: Vector3, dt: float, tol := 0.7) -> bool:
	_path_t -= dt
	if goal == Vector3.INF or goal.distance_to(p) > 0.8 or _path_t <= 0.0 or path.is_empty():
		_find(p)
	var here := c.global_position
	var flat := Vector2(here.x - p.x, here.z - p.z).length()
	if flat < tol:
		return true
	if path.is_empty():
		return false
	while pi < path.size() - 1 and Vector2(here.x - path[pi].x, here.z - path[pi].z).length() < 0.55:
		pi += 1
	var wp := path[mini(pi, path.size() - 1)]
	var dir := wp - here
	dir.y = 0
	if pi >= path.size() - 1 and dir.length() < 0.25:
		return true
	# 与队友保持间距
	for o in _beside():
		if o != c and o.alive and o.team == c.team:
			var s := here - o.global_position
			s.y = 0
			var l := s.length()
			if l < 1.1 and l > 0.01:
				dir = dir.normalized() + s / l * (1.1 - l) * 0.7
	if _fire_ahead(dir):
		_stuck_t = 0.0
		_path_t = minf(_path_t, 0.8)
		return false
	_move_dir(dir)
	# 卡住处理
	_stuck_t += dt
	if _stuck_t > 0.7:
		if here.distance_to(_stuck_pos) < 0.45 and c.max_speed() > 1.0:
			_unstick = 0.45
			_unstick_dir = Vector2(rng.randf_range(-1, 1), rng.randf_range(-0.3, 1.0)).normalized()
			_path_t = 0.0
		_stuck_pos = here
		_stuck_t = 0.0
	if _unstick > 0.0:
		_unstick -= dt
		_cmd.move = _unstick_dir
		_cmd.jump = _unstick > 0.3
	return false

func _look_ahead(dt: float) -> void:
	# 优先看声源，其次看前方路口
	if game.clock - noise_t < 1.6 and noise_pos != Vector3.INF and c.global_position.distance_to(noise_pos) < 35.0:
		_look_soft(noise_pos + Vector3.UP * 1.5, dt, 7.0)
		return
	if path.size() < 2:
		return
	var acc := 0.0
	var prev := c.global_position
	var look := path[path.size() - 1]
	for i in range(pi, path.size()):
		acc += prev.distance_to(path[i])
		prev = path[i]
		if acc > 6.0:
			look = path[i]
			break
	if Vector2(look.x - c.global_position.x, look.z - c.global_position.z).length() > 1.2:
		_look_soft(look + Vector3.UP * 1.55, dt, 5.0)

# ---------- 躲火 ----------

const FIRE_NEAR := 1.15            # 离火舌这么近就算危险
var _fire_dir := Vector3.ZERO
var _fire_t := 0.0

## 站在火里或贴着火：放下手头的事，朝最近的安全处跑
func _flee_fire() -> void:
	if game.fires.is_empty():
		return
	var here := c.global_position
	var d := game.fire_dist(here, c)
	if d > 0.95:
		_fire_t = 0.0
		return
	# 只差一点就能拆完或安放完时硬扛
	if c.defuse_t > 0.0 and (c.defuse_need() - c.defuse_t) * 40.0 < c.hp - 5 or c.plant_t > 0.0 and (Game.PLANT_TIME - c.plant_t) * 40.0 < c.hp - 25:
		return
	if game.clock > _fire_t:
		_fire_t = game.clock + 0.35
		var nav := c.get_world_3d().navigation_map
		var best := INF
		for i in 12:
			var dir := Vector3(sin(i * TAU / 12.0), 0, cos(i * TAU / 12.0))
			for r: float in [1.6, 2.8, 4.2]:
				var p := here + dir * r
				var q := NavigationServer3D.map_get_closest_point(nav, p)
				if Vector2(q.x - p.x, q.z - p.z).length() > 0.35 or absf(q.y - here.y) > 1.5 or game.fire_dist(q, c) < 1.5:
					continue
				var s := r + rng.randf() * 0.3
				if target:              # 尽量不往敌人脸上跑
					s += dir.dot((target.global_position - here).normalized()) * 0.8
				if s < best and game._clear(here + Vector3.UP * 0.6, q + Vector3.UP * 0.6):
					best = s
					_fire_dir = dir
				break
		if best == INF:             # 四周都被挡住：沿寻路绕出去
			for i in 12:
				var q := NavigationServer3D.map_get_closest_point(nav, here + Vector3(sin(i * TAU / 12.0), 0, cos(i * TAU / 12.0)) * 5.5)
				if game.fire_dist(q, c) < 1.2:
					continue
				var way := NavigationServer3D.map_get_path(nav, here, q, true)
				var l := 0.0
				for k in range(1, way.size()):
					l += way[k - 1].distance_to(way[k])
				for k in range(1, way.size()):
					if l < best and way[k].distance_to(here) > 0.4:
						best = l
						_fire_dir = way[k] - here
						break
	_cmd.crouch = false
	_cmd.walk = false
	_cmd.use = false
	if c.cur == "bomb":
		_cmd.fire = false
	_move_dir(_fire_dir)

## 前面的路正在烧：停在火外等，返回真表示这一帧不要再往前走
func _fire_ahead(dir: Vector3) -> bool:
	if game.fires.is_empty() or dir.length() < 0.01:
		return false
	var here := c.global_position
	var now := game.fire_dist(here, c)
	if now > 4.0 or now < 0.95:
		return false
	var n := dir.normalized()
	return minf(game.fire_dist(here + n * 0.7, c), game.fire_dist(here + n * 1.4, c)) < minf(FIRE_NEAR, now)

func _travel(p: Vector3, dt: float, tol := 0.7) -> bool:
	var done := _go(p, dt, tol)
	if not done:
		_look_ahead(dt)
		# 接近敌情时静步
		if game.clock - noise_t < 2.0 and noise_pos.distance_to(c.global_position) < 18.0 and lvl > 0:
			_cmd.walk = true
	return done

func _hold(spot: Dictionary, dt: float) -> void:
	if not _travel(spot.pos, dt, 0.6):
		return
	_cmd.crouch = lvl > 0 and c.bot_index % 3 == 1 and game.clock - noise_t < 3.0
	_scan_t -= dt
	if _scan_t <= 0.0:
		_scan_t = rng.randf_range(1.0, 2.8)
		_scan = rng.randf_range(-0.28, 0.28)
	var look: Vector3 = spot.look
	# 只在声音很近、来自架枪方向附近、或正在挨打时才转头，不被墙后的动静骗走
	if game.clock - noise_t < 2.2:
		var nd := noise_pos - c.global_position
		var ld := look - c.global_position
		nd.y = 0
		ld.y = 0
		if nd.length() < 11.0 or game.clock < threat_t or nd.normalized().dot(ld.normalized()) > 0.75:
			look = noise_pos
	var to := look - c.global_position
	var a := atan2(-to.x, -to.z) + _scan
	_turn(a, atan2(look.y + 1.5 - c.eye().y, maxf(Vector2(to.x, to.z).length(), 1.0)), dt, 5.0)

# ---------- 目标 ----------

func _objective(dt: float) -> void:
	var st: String = game.bomb.get("state", "")
	# 追击/架枪最近失去视线的敌人
	var since := game.clock - last_seen_t
	var tied: bool = game.exped and brain.leashed(c)
	if since < 5.0 and last_seen != Vector3.INF and not (c.team == 1 and brain.defuser == c) and late == Vector3.INF:
		if since > 0.4 and _nade_cd <= 0.0 and not (tied and brain.hushed_up(c)) and _try_nade(_mix(["he", "flash", "molly", "inc"]), last_seen):
			return
		if _chase and since > 0.8 and not tied:
			if not _travel(last_seen, dt, 1.5):
				return
			last_seen_t = -99.0
		elif since < 2.6:
			_look_soft(last_seen + Vector3.UP * 1.45, dt, 9.0)
			return
	if game.exped:
		_obj_exp(dt)
		return
	if game.dm:
		_obj_dm(dt)
		return
	if game.state == Game.State.POST:
		_look_ahead(dt)
		return
	if st != "planted" and not (st == "dropped" and brain.fetcher == c) and _obey(dt):
		return
	if c.team == 0:
		_obj_t(st, dt)
	else:
		_obj_ct(st, dt)

## 执行玩家的“跟我来 / 原地防守”
func _obey(dt: float) -> bool:
	var o: Dictionary = brain.order
	if o.is_empty():
		return false
	if o.get("who") is Character and not o.who.alive:        # 下命令的人倒了，别在原地站到回合结束
		brain.order = {}
		return false
	if o.kind == "hold":
		if not o.at.has(c):
			return false
		var p: Vector3 = o.at[c]
		_hold({pos = p, look = p + Basis(Vector3.UP, o.yaw[c]) * Vector3(0, 1.5, -8)}, dt)
		return true
	var pl: Character = o.who
	if pl == null or not is_instance_valid(pl) or not pl.alive or pl.team != c.team:
		brain.order = {}
		return false
	if c.has_bomb and game.map.site_at(pl.global_position) >= 0:
		brain.site = game.map.site_at(pl.global_position)      # 玩家带进包点，让携包者下包
		brain.go = true
		brain.plan[c] = {route = [], zone = brain.site}
		return false
	_follow(pl, dt)
	return true

## 远征：该做什么由 ExpBrain 说了算
func _obj_exp(dt: float) -> void:
	var t: Dictionary = brain.task(c)
	match t.k:
		"hold":
			_hold(t.spot, dt)
		"follow":
			_follow(t.who, dt)
		"use":
			if c.defuse_t > 0.0 or _travel(t.pos, dt, 1.0):
				_look_soft(t.pos, dt)
				_cmd.use = true
				_cmd.crouch = true
		"go":
			if _travel(t.pos, dt, t.get("tol", 1.5)):
				brain.reached(c)
			elif t.has("walk"):
				_cmd.walk = true

func _follow(pl: Character, dt: float) -> void:
	var a := pl.yaw + PI + (c.bot_index - 2) * 0.55
	var spot := pl.global_position + Vector3(-sin(a), 0, -cos(a)) * (2.4 + (c.bot_index % 2) * 1.3)
	if not game._clear(pl.global_position + Vector3.UP, spot + Vector3.UP):      # 背后是墙：别绕到墙那边去
		spot = pl.global_position
	var d := c.global_position.distance_to(pl.global_position)
	if d > 5.5 or Vector2(pl.velocity.x, pl.velocity.z).length() > 1.0:
		var nav := c.get_world_3d().navigation_map
		_travel(NavigationServer3D.map_get_closest_point(nav, spot), dt, 1.0)
	else:
		var y := pl.yaw + (c.bot_index - 2) * 0.7             # 停下后各看一个方向
		_look_soft(c.eye() + Vector3(-sin(y), 0, -cos(y)) * 8.0, dt, 4.0)

var _roam := Vector3.INF
var _roam_t := 0.0

## 死亡竞赛：在地图上游走，优先往最近的交火处靠
func _obj_dm(dt: float) -> void:
	_roam_t -= dt
	if _roam == Vector3.INF or _roam_t <= 0.0:
		_roam_t = rng.randf_range(9.0, 15.0)
		var heard := game.clock - noise_t < 4.0 and noise_pos != Vector3.INF
		var best := INF
		for i in 6:
			var p: Vector3 = game.dm_points[rng.randi() % game.dm_points.size()]
			var d := p.distance_to(c.global_position)
			var s := rng.randf() * 20.0 + (12.0 if d < 12.0 else 0.0)
			if heard:
				s += p.distance_to(noise_pos) * 0.6
			if s < best:
				best = s
				_roam = p
	if _travel(_roam, dt, 1.4):
		_roam = Vector3.INF
	_cmd.walk = false

func _obj_t(st: String, dt: float) -> void:
	if st == "planted":
		var s: Dictionary = brain.post.get(c, {})
		if s.is_empty():
			s = {pos = c.global_position, look = game.map.site_center(game.bomb.site) + Vector3.UP * 1.5, bomb = false}
		# 听到有人在拆：把火扔到炸药包上
		if _nade_cd <= 0.0 and "molly" in c.nades and target == null and lvl > 0 and game.chars.any(func(e: Character) -> bool: return e.alive and e.team == 1 and e.defuse_t > 0.4) and _try_nade(["molly"], game.bomb.pos):
			return
		if game.bomb.t < 6.0:
			# 快爆了，撤离
			var away: Vector3 = c.global_position - game.bomb.pos
			if away.length() < 26.0:
				_travel(game.map.routes(game.bomb.site)[0][0], dt)
				return
		if game.clock - brain.defuse_heard < 6.0 and c.global_position.distance_to(game.bomb.pos) < 26.0:
			# 有人在拆：看得见包的转枪过去，看不见的压上去
			var at: Vector3 = game.bomb.pos + Vector3.UP * 0.8
			if game._clear(c.eye(), at):
				_look_soft(at, dt, 9.0)
			else:
				_go(game.bomb.pos, dt, 3.0)
				_look_soft(at, dt, 7.0)
			return
		_hold(s, dt)
		return
	if brain.escort and st == "" and not (c.bot_index == 4 and game.team_chars(0).size() > 3):
		_follow(brain.escort, dt)
		return
	if st == "dropped" and brain.fetcher == c:
		_travel(game.bomb.pos, dt, 0.4)
		return
	var pl: Dictionary = brain.plan.get(c, {route = [game.map.site_center(brain.site)], zone = brain.site})
	var route: Array = pl.route
	if route_i < route.size():
		if not brain.go and pl.has("stage"):
			# 先到包点视线之外集结，等人齐再一起进
			var sp: Vector3 = pl.stage
			var ds := c.global_position.distance_to(sp)
			if ds < 5.0:
				brain.on_staged(c)
				staging = true
				if _nade_cd <= 0.0 and brain.staged.size() >= 2 and brain.live_t > brain._wait - 2.0:
					if _try_nade(["smoke", "molly", "flash"], _entry_target()):
						return
			elif ds < 16.0 and brain._wait > 0.0:
				_cmd.walk = true
			var off := Vector3(cos(c.bot_index * 2.4), 0, sin(c.bot_index * 2.4)) * 1.2
			_hold({pos = NavigationServer3D.map_get_closest_point(c.get_world_3d().navigation_map, sp + off), look = route[route.size() - 1]}, dt)
			if ds >= 16.0:
				_cmd.walk = false
			return
		if staging and _nade_cd <= 0.0 and _try_nade(["molly", "flash", "he"], _entry_target()):
			return
		if staging:
			# 从集结点直接压向包点入口
			staging = false
			route_i = route.size() - 1
		if _travel(route[route_i], dt, 2.2):
			route_i += 1
		return
	# 已进点
	if c.has_bomb:
		if _plant_spot == Vector3.INF or game.map.site_at(_plant_spot) != brain.site:
			_plant_spot = game.map.plant_spots(brain.site).pick_random()
		if c.plant_t > 0.0 or _travel(_plant_spot, dt, 0.7):
			if game.can_plant(c):
				c.select("bomb")
				_cmd.fire = c.draw_t <= 0.0
				_cmd.pitch = lerpf(_cmd.pitch, -0.5, 0.1)
			else:
				_plant_spot = Vector3.INF
		return
	if _guard.is_empty() or game.clock > _hold_until or brain.zone_of(_guard.pos) != brain.site:
		_guard = brain.free_spot(brain.site, c.global_position)
		_hold_until = game.clock + rng.randf_range(9.0, 18.0)
	_hold(_guard, dt)

func _obj_ct(st: String, dt: float) -> void:
	if st == "planted":
		var need := c.defuse_need()
		var bd := c.global_position.distance_to(game.bomb.pos)
		if game.bomb.t < need + maxf(0.0, bd - 1.2) / 5.5 - 0.3 and c.defuse_t <= 0.0:
			# 来不及了，保枪
			var sp: Vector3 = game.map.spawns(1)[c.bot_index % 5]
			if bd < 30.0:
				_travel(sp, dt)
			return
		if brain.phase == "save":
			_save(dt)
			return
		if brain.phase == "rally" and c.defuse_t <= 0.0 and not (bd < 12.0 and game._clear(c.eye(), game.bomb.pos + Vector3.UP * 0.4)):
			var rp: Vector3 = brain.wait_spot(c, game.bomb.site)
			var off := Vector3(cos(c.bot_index * 2.4), 0, sin(c.bot_index * 2.4)) * 0.8
			_hold({pos = NavigationServer3D.map_get_closest_point(c.get_world_3d().navigation_map, rp + off), look = game.map.site_center(game.bomb.site) + Vector3.UP * 1.5}, dt)
			return
		if brain.defuser == c:
			if bd > 9.0 and _nade_cd <= 0.0 and bd < 28.0 and _try_nade(["smoke", "flash"], game.bomb.pos):
				return
			# 时间够时让掩护的人先进去两秒
			if brain.phase == "go" and brain._phase_t < 2.0 and bd > 9.0 and game.bomb.t > need + bd / 4.0 + 6.0 and game.alive_count(1) > 1:
				_look_ahead(dt)
				return
			if c.defuse_t > 0.0 or _travel(game.bomb.pos, dt, 1.0):
				_look_soft(game.bomb.pos, dt)
				_cmd.use = true
				_cmd.crouch = true
			return
		if _guard.is_empty() or _guard.get("z", -1) != game.bomb.site or game.clock > _hold_until:
			_guard = brain.free_spot(game.bomb.site, c.global_position).duplicate()
			_guard.z = game.bomb.site
			_hold_until = game.clock + rng.randf_range(6.0, 12.0)
			# 回防时偶尔直接看包
			if rng.randf() < 0.5:
				_guard.look = game.bomb.pos
		# 进点前先往守位扔闪光和手雷
		if brain.phase == "go" and brain._phase_t < 2.5 and bd < 32.0 and bd > 10.0 and not c.nades.is_empty():
			if job.is_empty() and _try_nade(["flash", "he", "inc"], game.map.hold_spots(game.bomb.site).pick_random().pos):
				return
		if _nade_cd <= 0.0 and bd < 30.0 and bd > 10.0 and _try_nade(["flash", "he"], game.bomb.pos):
			return
		_hold(_guard, dt)
		return
	var pl: Dictionary = brain.plan.get(c, {})
	if pl.is_empty():
		pl = {zone = 2, spot = {}}
		brain.plan[c] = pl
	# 听到近处有脚步逼近自己守的方向：用燃烧弹封路，或者扔手雷、闪光
	if _nade_cd <= 0.0 and lvl > 0 and game.clock - noise_t < 1.2 and brain.live_t > 8.0 and not c.nades.is_empty():
		var nd := c.global_position.distance_to(noise_pos)
		if nd > 9.0 and nd < 24.0 and rng.randf() < 0.5:
			var ids := _mix(["he", "flash"])
			if game.fires.is_empty():
				ids.push_front("inc")
			if _try_nade(ids, noise_pos.lerp(c.global_position, 0.12)):
				return
		_nade_cd = 1.0
	if pl.zone < 2 and game.clock < brain.fall[pl.zone]:
		var z: int = pl.zone
		pl.spot = {}
		_hold({pos = brain.wait_spot(c, z), look = game.map.site_center(z) + Vector3.UP * 1.5}, dt)
		return
	if pl.get("spot", {}).is_empty() or game.clock > _hold_until:
		pl.spot = brain.free_spot(pl.zone)
		_hold_until = game.clock + rng.randf_range(16.0, 38.0)
	_hold(pl.spot, dt)

## 保枪：找离包点远、敌人不容易来的地方待着
func _save(dt: float) -> void:
	if _guard.get("save", false) == false:
		var best := {}
		var bs := -INF
		var spots: Array = game.map.hold_spots(1 - game.bomb.site) + game.map.hold_spots(2)
		for p: Vector3 in game.map.spawns(1):
			spots.append({pos = p, look = game.map.site_center(game.bomb.site) + Vector3.UP * 1.5})
		for s: Dictionary in spots:
			var v: float = minf(s.pos.distance_to(game.bomb.pos), 45.0) - s.pos.distance_to(c.global_position) * 0.4 + rng.randf() * 6.0
			if v > bs:
				bs = v
				best = s
		_guard = {pos = best.pos, look = best.look, save = true}
	_hold(_guard, dt)

# ---------- 投掷物 ----------

func _mix(a: Array) -> Array:
	var b := a.duplicate()
	for i in range(b.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = b[i]
		b[i] = b[j]
		b[j] = t
	return b

## 进点前的投掷目标：手里有燃烧瓶时烧一个常见守位，否则往包点中心扔
func _entry_target() -> Vector3:
	if "molly" in c.nades and not "smoke" in c.nades:
		var near: Array = game.map.hold_spots(brain.site).filter(func(s: Dictionary) -> bool:
			var d: float = s.pos.distance_to(c.global_position)
			return d > 9.0 and d < 28.0)
		if not near.is_empty():
			return near[rng.randi() % near.size()].pos
	return game.map.site_center(brain.site)

func _try_nade(ids: Array, at: Vector3) -> bool:
	var id := ""
	for n: String in ids:
		if n in c.nades:
			id = n
			break
	if id == "" or lvl == 0 and rng.randf() < 0.6:
		_nade_cd = 6.0
		return false
	var d := c.global_position.distance_to(at)
	_nade_cd = rng.randf_range(3.0, 5.0)
	if d < 8.0 or d > 34.0:
		return false
	if Weapons.d(id).has("fire") and game._smothered(at):
		return false
	# 用真实物理预演若干仰角，选落点最近的
	var to := at - c.eye()
	var yaw := atan2(-to.x, -to.z)
	var space := c.get_world_3d().direct_space_state
	var best := 5.0
	var bp := 0.0
	var by := yaw
	for i in 9:
		var pitch := lerpf(-0.12, 0.95, i / 8.0)
		var yy := yaw + rng.randf_range(-0.05, 0.05)
		var dir := Basis.from_euler(Vector3(minf(pitch + 0.14 * cos(pitch), 1.5), yy, 0)) * Vector3.FORWARD
		var pos := c.eye() + Basis.from_euler(Vector3(pitch, yy, 0)) * Vector3.FORWARD * 0.25
		var v := dir * 18.5
		var tm := 0.0
		var fire: bool = Weapons.d(id).has("fire")
		while tm < (Nade.FUSE_AIR if fire else (1.6 if id != "smoke" else 3.4)):
			var r := Nade.step(space, pos, v, 0.05)
			pos = r[0]
			v = r[1]
			tm += 0.05
			if r[2] and (v.length() < 0.7 or fire and r[3].y > 0.7):
				break
		var e := pos.distance_to(at)
		if e < best:
			best = e
			bp = pitch
			by = yy
	if best >= 5.0:
		return false
	job = {id = id, yaw = by, pitch = bp, t = 0.0, held = false}
	_nade_cd = rng.randf_range(7.0, 14.0)
	return true

func _do_nade(dt: float) -> void:
	job.t += dt
	if not job.id in c.nades or job.t > 3.0:
		job = {}
		c.select_best()
		return
	c.select(job.id)
	var off := _turn(job.yaw, job.pitch, dt, 12.0)
	if c.draw_t > 0.0:
		return
	if not job.held:
		if off < 2.0:
			_cmd.fire = true
			job.held = c.nade_ready
	elif off < 0.6 and Vector2(c.velocity.x, c.velocity.z).length() < 0.4:
		_cmd.fire = false   # 松手投出
		job = {}
	else:
		_cmd.fire = true

# ---------- 购买 ----------

func _buy() -> void:
	var first := c.money <= 800
	var has_primary := c.weapons[0] != null
	var rifle := "k47" if c.team == 0 else "r4"
	var rp: int = Weapons.d(rifle).price
	if first:
		if rng.randf() < 0.6:
			game.buy(c, "kevlar")
		elif c.team == 1 and rng.randf() < 0.5:
			game.buy(c, "kit")
		else:
			game.buy(c, "flash")
			game.buy(c, "smoke")
		return
	if not has_primary:
		var snipers := 0
		for o in game.team_chars(c.team):
			if o.has_item("n96"):
				snipers += 1
		if snipers == 0 and c.money >= 5750 and rng.randf() < 0.35:
			game.buy(c, "n96")
		elif c.money >= 2500 and c.money < rp + 1600 and rng.randf() < 0.28:
			game.buy(c, "s12" if rng.randf() < 0.5 else "c9")       # 手头不宽裕时有人选霰弹枪或带镜冲锋枪，省下的钱买满装备
		elif c.money >= rp + 650:
			game.buy(c, rifle)
		else:
			# 买了这套之后，即便再输一局也买得起步枪才半起，否则存钱
			var next: int = c.money + game.loss_bonus(game.group(c))
			if c.money >= 2900 and next - 2900 >= rp + 650 and rng.randf() < 0.75:
				game.buy(c, "c9")
			elif c.money >= 2150 and next - 2150 >= rp + 650 and rng.randf() < 0.4:
				game.buy(c, "s12")
			elif c.money >= 1850 and next - 1850 >= rp + 650:
				game.buy(c, "v10")
			elif c.money >= 700 and next - 700 >= rp + 1000:
				game.buy(c, "hawk")
				return
			else:
				return
	if game.buy(c, "helmet") != "":
		game.buy(c, "kevlar")
	if c.team == 1 and c.money > 900 and (c.bot_index < 3 or c.money > 2500):
		game.buy(c, "kit")
	var pool := ["flash", "smoke", "he", "flash", "molly" if c.team == 0 else "inc"]
	pool.shuffle()
	for n: String in pool:
		if c.money > 600 + (Weapons.d(n).price if Weapons.d(n).has("fire") else 0) or has_primary:
			game.buy(c, n)
