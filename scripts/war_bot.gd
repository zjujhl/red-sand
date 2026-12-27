class_name WarBot
extends Bot
## 大战役里的一个兵。瞄准、走位沿用 Bot，另外会：被压制时趴下、找掩体、轮流冲锋、朝看不见人的地方压制。

const FAR_ERR := 2.2

var war: WarGame
var _cov := {}                    # 正用着的掩体
var _cov_t := 0.0
var _pin_t := 0.0                 # 被压得抬不起头，到这个时刻
var _spray_t := 0.0


func on_spawn() -> void:
	super()
	_cov = {}
	_pin_t = 0.0
	_nade_cd = rng.randf_range(6.0, 20.0)


func on_noise(pos: Vector3, _src: Character) -> void:
	if target == null and game.clock - noise_t > 0.8:
		var d := c.global_position.distance_to(pos)
		noise_pos = pos + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * d * 0.1
		noise_t = game.clock


func _find(p: Vector3) -> void:
	if war.paths <= 0:                # 这一拍轮不上
		_path_t = 0.0
		goal = Vector3.INF if path.is_empty() else goal
		return
	goal = p
	_path_t = rng.randf_range(7.0, 11.0)
	path = war.way(c.global_position, p)
	pi = 1 if path.size() > 1 else 0


func _beside() -> Array[Character]:
	return c.mates


func think(dt: float) -> void:
	sense_gap = 0.11 if c.stride == 1 else 0.22
	shaky = 1.0 + 1.5 * c.supp
	if target:                        # 离得越远越打不准：这么多枪，不然谁也冲不过去
		shaky *= FAR_ERR + clampf((c.global_position.distance_to(target.global_position) - 12.0) / 8.0, 0.0, 6.0)
		if target == war.player:
			shaky *= 0.6
	super(dt)


func _perceive(step: float) -> void:
	var eye := c.eye()
	var ad := c.aim_dir()
	var best: Character = null
	var bs := INF
	var mv := Vector2(c.velocity.x, c.velocity.z).length()
	var react: float = REACT[lvl] * lerpf(0.6, 1.4, clampf(mv / 3.2, 0.0, 1.0)) * (1.0 + 0.5 * c.supp)
	var now := {}
	var looked := 0
	for e in c.foes:
		if not e.alive:
			continue
		var to := e.head_pos() - eye
		var d := to.length()
		var cosd := (to / d).dot(ad)
		if cosd < (-0.2 if e == target else FOV[lvl]) or c.blind_t > 0.5:
			continue
		looked += 1
		if looked > 6 and e != target:       # 眼前的人多，只顾得上近的几个
			continue
		var hv := war.visible_between(eye, e.head_pos())
		if not hv and (d > 45.0 or not war.visible_between(eye, e.chest_pos())):
			continue
		vis_part[e] = hv
		var rate := (1.0 if cosd > 0.8 else 0.6) * (1.0 if d < 25.0 else (0.7 if d < 50.0 else 0.4))
		if e.crouch > 0.5 and d > 25.0:
			rate *= 0.6
		var t: float = vis.get(e, 0.0) + step * rate
		now[e] = t
		if t >= react * (0.45 if game.clock - last_seen_t < 3.0 else (0.75 if cosd > 0.96 else 1.0)):
			brain.report(e, c)
			if c.team == WarGame.BLUE:
				war.mark_spotted(e)
			var s := d - (14.0 if e == target else 0.0)
			if s < bs:
				bs = s
				best = e
	vis = now
	if best != target:
		if best:
			_aim_head = rng.randf() < HEAD[lvl] * 0.6
			_err = Vector2(rng.randf_range(-1, 1), rng.randf_range(-0.7, 0.7)) * AIM_ERR[lvl]
			_err_goal = _err
			_burst = 0
			_on_target = 0.0
			_strafe_t = 0.0
			_spray_crouch = rng.randf() < 0.5
		else:
			_chase = false
		target = best
	if target:
		last_seen = target.global_position
		last_seen_t = game.clock
		last_enemy = target


## 被压制：趴下，挪到掩体后面，等火力过去
func _pinned(dt: float, foe: Vector3) -> bool:
	if c.supp > 0.62 and game.clock > _pin_t + 2.0 and c.global_position.distance_to(foe) > 9.0:
		_pin_t = game.clock + rng.randf_range(1.2, 2.6)
	if game.clock > _pin_t:
		return false
	_cover(foe, 5.0)
	if not _cov.is_empty() and c.global_position.distance_to(_cov.pos) > 0.7:
		_go(_cov.pos, dt, 0.5)
	_cmd.crouch = true
	_cmd.jump = false
	return true


func _cover(foe: Vector3, r: float) -> void:
	if game.clock > _cov_t:
		_cov_t = game.clock + rng.randf_range(1.5, 3.0)
		_cov = brain.cover_near(c, foe, r)


func _fight(dt: float) -> void:
	var e := target
	var d := c.global_position.distance_to(e.global_position)
	if _pinned(dt, e.global_position):
		_look_soft(e.chest_pos(), dt, 5.0)
		if d < 30.0 or c.supp < 0.5:         # 近处的还是要还手
			var mv := _cmd.move
			super._fight(dt)
			_cmd.move = mv
			_cmd.crouch = true
		return
	if _nade_cd <= 0.0 and d > 12.0 and d < 32.0 and c.stride < 4 and vis.size() > 1:
		if _try_nade(_mix(["he", "molly", "inc", "flash"]), e.global_position):
			return
	super._fight(dt)
	var led: bool = brain._led(brain.squads[c.squad])
	if led:
		var pl := war.player
		var kind: String = brain.order.get("kind", "follow")
		if kind == "follow" and c.global_position.distance_to(pl.global_position) > 13.0:      # 边打边跟上
			_go(_slot(pl), dt, 1.0)
			_cmd.crouch = false
			return
		if kind == "go" and brain.order.at.has(c) and c.global_position.distance_to(brain.order.at[c]) > 2.0:      # 边打边过去
			_go(brain.order.at[c], dt, 0.8)
			_cmd.crouch = false
			return
	elif d > 9.0 and brain.my_turn(c):
		var p: Vector3 = brain.task(c).spot.pos
		if c.global_position.distance_to(p) > 1.5:
			_go(p, dt, 1.0)
			_cmd.crouch = false
			if d > 26.0:
				_cmd.fire = false
			return
	if d > 14.0:                             # 有掩体就靠过去，没有就蹲下打
		_cover(e.global_position, 5.0)
		if not _cov.is_empty():
			if c.global_position.distance_to(_cov.pos) > 0.6:
				_go(_cov.pos, dt, 0.45)
			else:
				_cmd.move = Vector2.ZERO
			_cmd.crouch = c.reload_t > 0.0 or c.supp > 0.35 and _burst_pause > 0.0
		elif c.cur == "m80" or c.supp > 0.25:
			_cmd.move = Vector2.ZERO
			_cmd.crouch = war.visible_between(c.global_position + Vector3.UP * EYE_LOW, e.chest_pos())


const EYE_LOW := 1.18


func _burst_len(d: float) -> int:
	if c.cur == "m80":
		return rng.randi_range(9, 20)
	return super(d)


## 看不见人也朝那边打：压得他抬不起头
func _spray(p: Vector3, dt: float) -> bool:
	var it := c.inst()
	if it == null or int(Weapons.d(c.cur).slot) != 0:
		return false
	if it.ammo == 0 or c.reload_t > 0.0:
		_cmd.reload = true
		_cmd.crouch = true
		return true
	_err_t -= dt
	if _err_t <= 0.0:
		_err_t = 0.3
		_err_goal = Vector2(rng.randfn(0, 1.6), rng.randfn(0, 0.5))
	_err = _err.lerp(_err_goal, 1.0 - exp(-dt * 6.0))
	var at := p + Vector3.UP * 1.0
	var off := _aim_at(at, dt, 9.0, 0.8)
	_burst_pause -= dt
	if off < 5.0 and _burst_pause <= 0.0:
		_cmd.fire = Weapons.d(c.cur).auto or not c._fire_latch
		if c.shots >= (14.0 if c.cur == "m80" else 4.0):
			_burst_pause = rng.randf_range(0.4, 0.9)
	return true


func _objective(dt: float) -> void:
	var since := game.clock - last_seen_t
	if last_seen != Vector3.INF and _pinned(dt, last_seen):
		_look_soft(last_seen + Vector3.UP * 1.3, dt, 5.0)
		return
	if game.clock < threat_t and c.supp > 0.62 and noise_pos != Vector3.INF and _pinned(dt, noise_pos):
		_look_soft(noise_pos + Vector3.UP * 1.3, dt, 6.0)
		return
	var t: Dictionary = brain.task(c)
	if t.k == "fire":
		if game.clock > _spray_t:
			_spray_t = game.clock + 0.5
			_clear_shot = _reaches(t.at)
		if _clear_shot:
			_spray(t.at, dt)
		elif not _go(t.at, dt, 12.0):        # 打不着，往前挪几步
			_look_soft(t.at, dt, 6.0)
		return
	var rush: bool = brain.my_turn(c)
	if since < 6.0 and last_seen != Vector3.INF and not rush:
		if since > 0.5 and _nade_cd <= 0.0 and c.stride < 4 and _try_nade(_mix(["he", "molly", "inc", "smoke"]), last_seen):
			return
		var late: bool = t.k == "follow" and c.global_position.distance_to(t.who.global_position) > 9.0
		if not late:
			if since < (5.0 if c.cur == "m80" else 1.6) and c.cur != "n96" and c.reload_t <= 0.0:
				if game.clock > _spray_t:
					_spray_t = game.clock + 0.5
					_clear_shot = _reaches(last_seen)
				if _clear_shot and _spray(last_seen, dt):
					return
			if since < 2.4:
				_look_soft(last_seen + Vector3.UP * 1.4, dt, 8.0)
				return
	match t.k:
		"follow":
			_trail(t.who, dt)
		"go":
			if _go(t.spot.pos, dt, 0.9):
				_hold(t.spot, dt)
			else:
				_look_ahead(dt)
		"hold":
			var far := c.global_position.distance_to(t.spot.pos) > 14.0
			_hold(t.spot, dt)
			if far:
				_cmd.walk = false


var _clear_shot := false


func _reaches(p: Vector3) -> bool:
	var a := c.eye()
	var b := p + Vector3.UP * 1.0
	var h := war._world_ray(a, b)
	return h.is_empty() or a.distance_to(h.position) > a.distance_to(b) * 0.72


## 跟着班长：散开成两列，停下来各看一个方向
func _slot(pl: Character) -> Vector3:
	var i := c.bot_index - 1
	var side := -1.0 if i % 2 else 1.0
	var row := i / 2
	var y := pl.yaw
	var p := pl.global_position + Basis(Vector3.UP, y) * Vector3(side * (1.7 + row * 0.9), 0, 1.6 + row * 1.7)
	return p if war._clear(pl.global_position + Vector3.UP, p + Vector3.UP) else pl.global_position


var _slot_t := 0.0
var _slot_p := Vector3.INF

func _trail(pl: Character, dt: float) -> void:
	var d := c.global_position.distance_to(pl.global_position)
	var moving := Vector2(pl.velocity.x, pl.velocity.z).length() > 1.0
	if d > 7.5 or moving:
		if game.clock > _slot_t:
			_slot_t = game.clock + 0.4
			_slot_p = _slot(pl)
		_travel(_slot_p, dt, 0.9)
		_cmd.walk = false
	else:
		var y := pl.yaw + (c.bot_index - 4) * 0.55
		_look_soft(c.eye() + Vector3(-sin(y), 0, -cos(y)) * 8.0, dt, 4.0)
		_cmd.crouch = pl.crouch > 0.5
