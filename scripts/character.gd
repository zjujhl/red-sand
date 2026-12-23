class_name Character
extends CharacterBody3D
## 角色：移动、装备、射击、受伤。操作来自 controller.think()。

const U := 0.0254
const GRAVITY := 800.0 * U
const JUMP_V := 301.99 * U
const FRICTION := 5.2
const ACCEL := 5.6
const STOP_SPEED := 80.0 * U
const AIR_ACCEL := 12.0
const AIR_CAP := 30.0 * U
const STAND_H := 1.83
const CROUCH_H := 1.38
const EYE_STAND := 1.63
const EYE_CROUCH := 1.18
const KNIFE_RANGE := 1.75

signal fired(id: String)
signal weapon_changed(id: String)
signal reload_started(id: String, t: float)
signal knife_swung(heavy: bool)
signal hurt(amount: int, from: Vector3)

var game: Game
var controller: Node
var cmd := Cmd.new()
var team := 0
var display_name := ""
var is_player := false
var bot_index := 0

var hp := 100
var armor := 0
var helmet := false
var kit := false
var money := 800
var kills := 0
var deaths := 0
var assists := 0
var mvps := 0
var alive := false
var round_kills := 0
var damage_from := {}      # Character -> 本回合受到其伤害，用于助攻

var weapons: Array = [null, null, null]   # PRIMARY SECONDARY KNIFE
var nades: Array[String] = []
var has_bomb := false
var cur := "knife"
var last_cur := "knife"
var zoom := 0
var _rezoom := 0

var yaw := 0.0
var pitch := 0.0
var crouch := 0.0
var on_ground := true
var next_fire := 0.0
var reload_t := 0.0
var draw_t := 0.0
var shots := 0.0
var spread_acc := 0.0
var recoil := Vector2.ZERO        # 度，子弹偏移
var tag := 1.0                    # 中弹减速
var blind_t := 0.0
var blind_total := 0.1
var plant_t := 0.0
var defuse_t := 0.0
var nade_ready := false
var _nade_weak := false
var _fire_latch := false
var _fire2_latch := false
var _jump_latch := false
var _since_shot := 9.0
var _step := 0.0
var _step_i := 0
var spawn_protect := 0.0          # 死亡竞赛重生后的短暂无敌
var loadout := ["", ""]           # 死亡竞赛自选武器：主武器、手枪
var rec := Stats.new()            # 整场数据
var _shot_hit := false            # 本次击发是否已计入命中（霰弹、穿透只算一次）
var _shot_head := false
var death_t := 0.0

var shape := CapsuleShape3D.new()
var col := CollisionShape3D.new()
var model: CharacterModel

func _ready() -> void:
	shape.radius = 0.35
	shape.height = STAND_H
	col.shape = shape
	col.position.y = STAND_H * 0.5
	add_child(col)
	floor_max_angle = deg_to_rad(48)
	floor_snap_length = 0.3
	floor_stop_on_slope = true
	max_slides = 5
	set_team(team)
	set_alive_collision(false)

func set_team(t: int) -> void:
	team = t
	if model:
		model.queue_free()
	model = CharacterModel.new()
	add_child(model)
	model.build(team, bot_index)

func set_alive_collision(on: bool) -> void:
	col.disabled = not on
	collision_layer = (2 if team == 0 else 4) if on else 0
	# 不与队友碰撞，避免机器人在门口互相卡死
	collision_mask = 1 | 16 | (4 if team == 0 else 2)

# ---------- 装备 ----------

func reset_gear() -> void:
	weapons = [null, Weapons.Inst.new(Weapons.default_pistol(team)), Weapons.Inst.new("knife")]
	nades.clear()
	armor = 0
	helmet = false
	kit = false
	has_bomb = false

func spawn(pos: Vector3, y: float) -> void:
	alive = true
	hp = 100
	velocity = Vector3.ZERO
	global_position = pos
	yaw = y
	pitch = 0.0
	crouch = 0.0
	death_t = 0.0
	blind_t = 0.0
	plant_t = 0.0
	defuse_t = 0.0
	shots = 0.0
	recoil = Vector2.ZERO
	spread_acc = 0.0
	tag = 1.0
	round_kills = 0
	damage_from.clear()
	if weapons[2] == null:
		reset_gear()
	for w: Weapons.Inst in weapons:
		if w and w.id != "knife":
			w.ammo = w.data().mag
			w.reserve = w.data().reserve
	set_alive_collision(true)
	model.revive()
	select_best(true)
	reset_physics_interpolation()
	if controller and controller.has_method("on_spawn"):
		controller.on_spawn()

func inst() -> Weapons.Inst:
	var s: int = Weapons.d(cur).slot
	return weapons[s] if s <= 2 else null

func has_item(id: String) -> bool:
	if id == "bomb":
		return has_bomb
	if id in Weapons.NADES:
		return id in nades
	var w: Weapons.Inst = weapons[Weapons.d(id).slot]
	return w != null and w.id == id

func select(id: String, force := false) -> void:
	if not has_item(id) or (id == cur and not force):
		return
	if plant_t > 0.0:
		plant_t = 0.0
	if id != cur:
		last_cur = cur
	cur = id
	zoom = 0
	_rezoom = 0
	reload_t = 0.0
	nade_ready = false
	shots = 0.0
	draw_t = Weapons.d(id).draw
	next_fire = maxf(next_fire, 0.0)
	_fire_latch = true
	model.set_weapon(id)
	weapon_changed.emit(id)
	if is_player or not force:
		Sfx.at("draw", eye(), 8.0, -8.0)

func select_best(force := false) -> void:
	for s in [0, 1, 2]:
		if weapons[s]:
			select(weapons[s].id, force)
			return

func select_slot(s: int) -> void:
	if s <= 2:
		if weapons[s]:
			select(weapons[s].id)
	elif s == 3:
		if nades.is_empty():
			return
		var uniq: Array[String] = []
		for n: String in Weapons.NADES:
			if n in nades:
				uniq.append(n)
		var i := uniq.find(cur)
		select(uniq[(i + 1) % uniq.size()])
	elif s == 4 and has_bomb:
		select("bomb")

func cycle(dir: int) -> void:
	var all: Array[String] = []
	for w: Weapons.Inst in weapons:
		if w:
			all.append(w.id)
	for n: String in Weapons.NADES:
		if n in nades:
			all.append(n)
	if has_bomb:
		all.append("bomb")
	var i := all.find(cur)
	select(all[posmod(i + dir, all.size())])

func give(id: String) -> void:
	if id in Weapons.NADES:
		nades.append(id)
		return
	var s: int = Weapons.d(id).slot
	if weapons[s] and alive and not game.free_buy():
		game.drop_weapon(self, weapons[s])
	weapons[s] = Weapons.Inst.new(id)
	select(id, true)

func take_inst(w: Weapons.Inst) -> void:
	weapons[w.data().slot] = w
	select(w.id, true)

func drop_current() -> void:
	if cur == "bomb":
		has_bomb = false
		game.drop_bomb(self)
		select_best(true)
		return
	var w := inst()
	if w == null or w.id == "knife" or game.dm:
		return
	weapons[w.data().slot] = null
	game.drop_weapon(self, w)
	select_best(true)

# ---------- 每帧 ----------

func eye() -> Vector3:
	return global_position + Vector3(0, lerpf(EYE_STAND, EYE_CROUCH, crouch), 0)

func eye_height() -> float:
	return lerpf(EYE_STAND, EYE_CROUCH, crouch)

func head_pos() -> Vector3:
	# 与 CharacterModel 的头骨位置一致（tests/hitbox.tscn 会核对）
	var p := clampf(pitch, -0.9, 0.9)
	return global_position + Vector3(0, lerpf(1.70, 1.225, crouch) + 0.07 * p, 0) + Basis(Vector3.UP, yaw) * Vector3(0, 0, -0.11 + 0.20 * p)

func chest_pos() -> Vector3:
	return global_position + Vector3(0, lerpf(1.25, 0.85, crouch), 0)

func aim_dir() -> Vector3:
	return Basis.from_euler(Vector3(pitch, yaw, 0)) * Vector3.FORWARD

func max_speed() -> float:
	var w := Weapons.d(cur)
	var s: float = w.speed
	if zoom > 0:
		s = w.get("speed_zoom", s)
	return s * U

func _physics_process(dt: float) -> void:
	if not alive:
		death_t += dt
		model.animate_dead(death_t)
		return
	if controller:
		controller.think(dt)
	yaw = cmd.yaw
	pitch = clampf(cmd.pitch, -1.55, 1.55)
	blind_t = maxf(0.0, blind_t - dt)
	tag = minf(1.0, tag + dt * 1.6)
	spawn_protect = maxf(0.0, spawn_protect - dt)
	var frozen := game.is_frozen() or plant_t > 0.0 or defuse_t > 0.0
	_move(dt, frozen)
	_weapon_tick(dt, game.is_frozen())
	_defuse_tick(dt)
	model.animate(self, dt)

func _move(dt: float, frozen: bool) -> void:
	# 蹲伏
	var want := 1.0 if cmd.crouch else 0.0
	if want < crouch and not _can_stand():
		want = crouch
	if want != crouch:
		crouch = move_toward(crouch, want, dt * 6.5)
		shape.height = lerpf(STAND_H, CROUCH_H, crouch)
		col.position.y = shape.height * 0.5
	on_ground = is_on_floor()
	var wish := Basis(Vector3.UP, yaw) * Vector3(cmd.move.x, 0, -cmd.move.y)
	wish = wish.limit_length(1.0)
	var ms := max_speed()
	if crouch > 0.5:
		ms *= 0.34
	elif cmd.walk:
		ms *= 0.52
	ms *= tag
	if frozen:
		ms = 0.0
	var hv := Vector3(velocity.x, 0, velocity.z)
	if on_ground:
		var sp := hv.length()
		if sp > 0.0:
			var ctl := maxf(sp, STOP_SPEED)
			hv *= maxf(0.0, sp - ctl * FRICTION * dt) / sp
		var ws := wish.length() * ms
		if ws > 0.001:
			var dir := wish.normalized()
			var add := ws - hv.dot(dir)
			if add > 0.0:
				hv += dir * minf(add, ACCEL * maxf(ws, 3.0) * dt)
		velocity.y = 0.0
		if cmd.jump and not _jump_latch and not frozen:
			velocity.y = JUMP_V
			Sfx.at("jump", global_position, 12.0, -10.0)
	else:
		var ws2 := wish.length() * ms
		if ws2 > 0.001:
			var dir2 := wish.normalized()
			var add2 := minf(ws2, AIR_CAP) - hv.dot(dir2)
			if add2 > 0.0:
				hv += dir2 * minf(add2, AIR_ACCEL * ws2 * dt)
	_jump_latch = cmd.jump
	velocity.x = hv.x
	velocity.z = hv.z
	velocity.y -= GRAVITY * dt
	var vy := velocity.y
	move_and_slide()
	if is_on_floor() and not on_ground and vy < -3.0:
		Sfx.at("land", global_position, 18.0, -4.0)
		game.noise(global_position, 16.0, self)
		if vy < -13.5:
			game.damage(self, null, int((-vy - 13.5) * 9.0), "fall", 3, Vector3.DOWN)
	# 脚步
	var spd := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and spd > 0.3:
		_step += spd * dt
		if _step > (2.05 if spd > 4.0 else 1.5):
			_step = 0.0
			_step_i += 1
			if spd > 135.0 * U:
				Sfx.at("step%d" % (_step_i % 4 + 1), global_position, 26.0, -3.0 if not is_player else -9.0, 0.08)
				game.noise(global_position, 20.0, self)

func _can_stand() -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.6, 0), global_position + Vector3(0, STAND_H + 0.04, 0), 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _weapon_tick(dt: float, frozen: bool) -> void:
	var w := Weapons.d(cur)
	next_fire -= dt
	draw_t = maxf(0.0, draw_t - dt)
	_since_shot += dt
	# 后坐力与散布恢复
	if w.has("kick"):
		if _since_shot > 60.0 / w.rpm * 1.25:
			shots = maxf(0.0, shots - dt * maxf(shots, 2.0) * 5.5)
		var pat := Weapons.pattern(cur)
		var i := clampi(int(shots), 0, pat.size() - 2)
		var target := pat[i].lerp(pat[i + 1], clampf(shots - i, 0.0, 1.0))
		recoil = recoil.lerp(target, 1.0 - exp(-dt * 28.0))
		spread_acc *= exp(-dt * 2.6 / float(w.spread[5]))
	else:
		recoil = recoil.lerp(Vector2.ZERO, 1.0 - exp(-dt * 10.0))
		spread_acc = 0.0
	# 换弹
	if reload_t > 0.0:
		var was := reload_t
		reload_t -= dt
		var total: float = w.reload
		if was > total * 0.35 and reload_t <= total * 0.35:
			Sfx.at("reload_in", eye(), 16.0, -4.0)
		if reload_t <= 0.0:
			var it := inst()
			var n: int = mini(w.mag - it.ammo, it.reserve)
			if w.has("shell"):              # 逐发装填，可随时开火打断
				n = mini(n, 1)
			it.ammo += n
			it.reserve -= n
			if w.has("shell") and it.ammo < w.mag and it.reserve > 0 and not (cmd.fire and not frozen):
				reload_t = w.reload
				model.play_reload(reload_t)
				reload_started.emit(it.id, reload_t)
			else:
				Sfx.at("bolt", eye(), 16.0, -5.0)
	if _rezoom > 0 and next_fire <= 0.05:
		zoom = _rezoom
		_rezoom = 0
	if cmd.reload:
		start_reload()
	var fire := cmd.fire and not frozen
	var fire2 := cmd.fire2
	if not cmd.fire:
		_fire_latch = false
	var press2 := fire2 and not _fire2_latch
	_fire2_latch = fire2
	match int(w.slot):
		Weapons.Slot.KNIFE:
			if (fire or fire2) and not frozen and next_fire <= 0.0 and draw_t <= 0.0:
				_knife(fire2 and not fire)
		Weapons.Slot.NADE:
			_nade_tick(fire, fire2 and not frozen)
		Weapons.Slot.BOMB:
			_plant_tick(dt, fire)
		_:
			if press2 and w.has("zoom") and draw_t <= 0.0 and reload_t <= 0.0 and next_fire <= 0.0:
				zoom = (zoom + 1) % 3
				if is_player:
					Sfx.ui("ui_click", -14.0)
			if fire and reload_t > 0.0 and w.has("shell") and inst().ammo > 0 and not _fire_latch:
				reload_t = 0.0
			if fire and next_fire <= 0.0 and draw_t <= 0.0 and reload_t <= 0.0 and (w.auto or not _fire_latch):
				_shoot(w)
	if cmd.fire:
		_fire_latch = true

func start_reload() -> void:
	var it := inst()
	if it == null or it.id == "knife" or reload_t > 0.0 or draw_t > 0.0 or next_fire > 0.0:
		return
	if it.ammo >= it.data().mag or it.reserve <= 0:
		return
	reload_t = it.data().reload
	zoom = 0
	_rezoom = 0
	shots = 0.0
	Sfx.at("reload_out", eye(), 16.0, -4.0)
	model.play_reload(reload_t)
	reload_started.emit(it.id, reload_t)

## 当前散布（度）
func spread() -> float:
	var w := Weapons.d(cur)
	if not w.has("spread"):
		return 0.0
	var s: Array = w.spread_zoom if zoom > 0 and w.has("spread_zoom") else w.spread
	var v := lerpf(s[0], s[1], crouch)
	var ms: float = w.speed * U
	var sp := Vector2(velocity.x, velocity.z).length()
	var mf := clampf((sp - ms * 0.3) / (ms * 0.62), 0.0, 1.0)
	v += float(s[2]) * mf
	if not on_ground:
		v += float(s[3])
	return v + spread_acc

func _shoot(w: Dictionary) -> void:
	var it := inst()
	if it.ammo <= 0:
		if not _fire_latch:
			Sfx.at("dry", eye(), 8.0, -6.0)
		next_fire = 0.2
		if it.reserve > 0:
			next_fire = 0.0
			start_reload()
		return
	it.ammo -= 1
	spawn_protect = 0.0
	next_fire = maxf(next_fire, -0.016) + 60.0 / w.rpm
	var sp := deg_to_rad(spread())
	var ang := randf() * TAU
	var rad := sqrt(randf()) * sp
	var pat := Weapons.pattern(cur)
	var rc := pat[clampi(int(shots), 0, pat.size() - 1)]
	var ap := pitch + deg_to_rad(rc.y) + sin(ang) * rad
	var ay := yaw - deg_to_rad(rc.x) + cos(ang) * rad
	shots += 1.0
	_since_shot = 0.0
	var s: Array = w.spread_zoom if zoom > 0 and w.has("spread_zoom") else w.spread
	spread_acc = minf(spread_acc + float(s[4]), float(s[4]) * 6.0)
	Sfx.at(w.snd, eye() + aim_dir() * 0.5, 130.0, 2.0 if not is_player else -3.0, 0.03)
	game.noise(global_position, 60.0, self)
	model.on_fire()
	fired.emit(cur)
	var n_p := int(w.get("pellets", 1))
	for k in n_p:
		var o := Vector2.ZERO
		if n_p > 1:                         # 弹丸：中心一粒，其余环形分布并带随机
			var a2 := TAU * k / (n_p - 1.0) + ang
			o = Vector2(cos(a2), sin(a2)) * deg_to_rad(float(w.cone)) * (sqrt(randf_range(0.15, 1.0)) if k > 0 else 0.0)
		game.fire_bullet(self, eye(), Basis.from_euler(Vector3(ap + o.y, ay + o.x, 0)) * Vector3.FORWARD, cur, k > 0)
	if game.dm or game.practice and is_player:
		it.reserve = w.reserve
	if zoom > 0:
		_rezoom = zoom
		zoom = 0
	if w.has("zoom") or w.has("shell"):
		Sfx.at("bolt", eye(), 14.0, -8.0)
	if it.ammo == 0 and it.reserve > 0:
		_auto_reload.call_deferred()

func _auto_reload() -> void:
	var id := cur
	await get_tree().create_timer(maxf(0.25, next_fire + 0.05), false, true).timeout
	if alive and cur == id and inst() and inst().ammo == 0:
		start_reload()

func _knife(heavy: bool) -> void:
	next_fire = 1.0 if heavy else 0.5
	spawn_protect = 0.0
	Sfx.at("knife_swing", eye(), 14.0, -4.0)
	model.on_fire()
	knife_swung.emit(heavy)
	game.knife_attack(self, heavy)

func _nade_tick(fire: bool, fire2: bool) -> void:
	if draw_t > 0.0:
		return
	if not nade_ready:
		if (fire or fire2) and not _fire_latch:
			nade_ready = true
			_nade_weak = fire2 and not fire
		return
	if not fire and not fire2:
		nade_ready = false
		var id := cur
		nades.erase(id)
		Sfx.at("nade_throw", eye(), 16.0, -4.0)
		var d := Basis.from_euler(Vector3(minf(pitch + 0.14 * cos(pitch), 1.5), yaw, 0)) * Vector3.FORWARD
		var v := d * (8.0 if _nade_weak else 18.5) + velocity * 1.1
		game.throw_nade(self, id, eye() + aim_dir() * 0.25, v)
		model.on_fire()
		fired.emit(id)
		if id in nades:
			select(id, true)
		else:
			select_best(true)

func _plant_tick(dt: float, fire: bool) -> void:
	if fire and is_on_floor() and draw_t <= 0.0 and game.can_plant(self):
		if plant_t <= 0.0:
			Sfx.at("bomb_plant_key", global_position, 22.0)
		var was := int(plant_t / 0.45)
		plant_t += dt
		if int(plant_t / 0.45) != was:
			Sfx.at("bomb_plant_key", global_position, 22.0, 0.0, 0.0)
		if plant_t >= Game.PLANT_TIME:
			plant_t = 0.0
			has_bomb = false
			game.plant(self)
			select_best(true)
	else:
		plant_t = 0.0

func defuse_need() -> float:
	return 5.0 if kit else 10.0

func _defuse_tick(dt: float) -> void:
	if cmd.use and team == 1 and is_on_floor() and game.can_defuse(self):
		if defuse_t <= 0.0:
			Sfx.at("defuse_start", global_position, 24.0)
			game.noise(global_position, 18.0, self)
		defuse_t += dt
		if defuse_t >= defuse_need():
			defuse_t = 0.0
			game.defused(self)
	else:
		defuse_t = 0.0

func blind(t: float) -> void:
	if t > blind_t:
		blind_t = t
		blind_total = t

func die(dir: Vector3) -> void:
	alive = false
	plant_t = 0.0
	defuse_t = 0.0
	zoom = 0
	death_t = 0.0
	velocity = Vector3.ZERO
	set_alive_collision.call_deferred(false)
	model.die(dir, yaw)

# ---------- 命中判定（解析几何，不依赖物理帧） ----------

## 返回 {t, group} 或空。group: 0 头 1 胸 2 腹 3 腿
func ray_hit(a: Vector3, b: Vector3) -> Dictionary:
	var gp := global_position
	var mid := gp + Vector3(0, 0.9, 0)
	var near := Geometry3D.get_closest_point_to_segment(mid, a, b)
	if near.distance_squared_to(mid) > 1.5:
		return {}
	var best := {}
	var len := a.distance_to(b)
	var h := head_pos()
	var parts := [
		[h, h + Vector3(0, 0.03, 0), 0.135, 0],
		[gp + Vector3(0, lerpf(1.2, 0.86, crouch), 0), gp + Vector3(0, lerpf(1.4, 1.02, crouch), 0), 0.235, 1],
		[gp + Vector3(0, lerpf(0.96, 0.62, crouch), 0), gp + Vector3(0, lerpf(1.08, 0.72, crouch), 0), 0.205, 2],
		[gp + Vector3(0, 0.12, 0), gp + Vector3(0, lerpf(0.82, 0.5, crouch), 0), 0.19, 3],
	]
	for p: Array in parts:
		var c := Geometry3D.get_closest_points_between_segments(a, b, p[0], p[1])
		var dd := c[0].distance_squared_to(c[1])
		var r: float = p[2]
		if dd < r * r:
			var t := (a.distance_to(c[0]) - sqrt(r * r - dd)) / len
			if best.is_empty() or t < best.t:
				best = {t = maxf(t, 0.0), group = p[3], pos = a.lerp(b, maxf(t, 0.0))}
	return best
