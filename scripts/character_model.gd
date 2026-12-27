class_name CharacterModel
extends Node3D
## 写实士兵：带骨骼的网格（assets/characters），姿势全部由代码驱动。
## 双腿与双臂用 IK，枪始终指向真实瞄准方向，手指按武器握持。

const LOOKS := [["t0", "t1", "t2"], ["c1", "c2", "c0"]]
const SOLE := 0.033            # 绑定姿势里鞋底低于原点的高度

var rig: HumanRig
var mesh: MeshInstance3D
var gun_mount := Node3D.new()
var gun: WeaponModel
var pack_bomb: WeaponModel
var kit: FoeKit                  # 特殊敌人身上的东西
var _body: Node3D
var _phase := 0.0
var _move_yaw := 0.0
var _kick := 0.0
var _reload := 0.0
var _reload_len := 1.0
var _fall: DeathAnim
var _flinch := 0.0               # 中弹后的抖动，1 -> 0
var _hurt := 1                   # 中弹部位
var _push := Vector3.ZERO        # 子弹方向（自身坐标，水平）
var _twist := 1.0
var _block := 0.0
var _breath := randf() * 10.0
var _stand := 0.9
var _ankle := 0.08

func build(team: int, variant: int) -> void:
	var a := HumanRig.load_model(LOOKS[team][variant % 3])
	_body = a[0]
	rig = a[1]
	mesh = a[2]
	_body.position.y = SOLE
	mesh.ignore_occlusion_culling = true    # 遮挡剔除有一帧延迟，敌人不能晚出现
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	mesh.extra_cull_margin = 0.6
	mesh.lod_bias = 1.6
	add_child(_body)
	_body.add_child(gun_mount)
	_stand = rig.at("thigh_r").y - 0.022
	_ankle = rig.at("foot_r").y
	# 背上的炸药包
	pack_bomb = WeaponModel.create("bomb")
	pack_bomb.visible = false
	_body.add_child(pack_bomb)

func wear(what: String) -> void:
	if kit:
		kit.queue_free()
		kit = null
	if what != "":
		kit = FoeKit.new()
		_body.add_child(kit)
		kit.setup(what)

func set_weapon(id: String) -> void:
	if gun:
		gun.queue_free()
	gun = WeaponModel.create(id)
	gun_mount.add_child(gun)
	_reload = 0.0
	var f := WeaponModel.curls(id)
	for k in 2:
		rig.fingers(k, f[k][0], f[k][1])

func on_fire() -> void:
	_kick = 1.0

## 中弹：group 0 头 1 胸 2 腹 3 腿，dir 为子弹方向（世界坐标）
func on_hurt(group := 1, dir := Vector3.ZERO) -> void:
	_flinch = 1.0
	_hurt = group
	_push = Basis(Vector3.UP, -global_rotation.y) * (dir * Vector3(1, 0, 1)) if dir != Vector3.ZERO else Vector3.BACK
	_push = _push.normalized() if _push.length() > 0.1 else Vector3.BACK
	_twist = signf(_push.x) if absf(_push.x) > 0.25 else (1.0 if randf() < 0.5 else -1.0)      # 正面来的随机一侧肩膀

## 盾牌挡下一枪：往后一顿
func on_block(_dir := Vector3.ZERO) -> void:
	_block = 1.0

func play_reload(t: float) -> void:
	_reload = t
	_reload_len = t

func muzzle_world() -> Vector3:
	return gun.global_transform * gun.muzzle if gun else global_position

func revive() -> void:
	if kit:
		kit.pick_up()
	transform = Transform3D.IDENTITY
	if gun:
		gun.visible = true
	_kick = 0.0
	_flinch = 0.0
	_block = 0.0
	_fall = null

## 骨盆到胸口平滑过渡
func _torso(pelvis: Vector3, rp: Basis, rc: Basis) -> void:
	var hip: Vector3 = (rig.at("thigh_r") + rig.at("thigh_l")) * 0.5
	rig.put("pelvis", Transform3D(rp * rig.rest[rig.ix["pelvis"]].basis, pelvis + rp * (rig.at("pelvis") - hip)))
	var q0 := rp.get_rotation_quaternion()
	var q1 := rc.get_rotation_quaternion()
	rig.face("spine_01", Basis(q0.slerp(q1, 0.35)))
	rig.face("spine_02", Basis(q0.slerp(q1, 0.70)))
	rig.face("spine_03", rc)
	rig.face("clavicle_r", rc)
	rig.face("clavicle_l", rc)

func _shoulder(k: int) -> Vector3:
	return rig.pose[rig.clavicle[k]] * rig.local[rig.limbs[k].a].origin

func _leg(k: int, ankle: Vector3, foot: Basis, knee: Vector3) -> void:
	var m := rig.limbs[2 + k]
	var end := rig.limb(2 + k, rig.pose[rig.par[m.a]] * rig.local[m.a].origin, ankle, knee)
	rig.set_pose(m.c, Transform3D(foot * m.rc, end))

func animate(c: Character, dt: float) -> void:
	rotation = Vector3(0, c.yaw, 0)
	var v := Basis(Vector3.UP, -c.yaw) * Vector3(c.velocity.x, 0, c.velocity.z)
	var sp := v.length()
	var cr := c.crouch
	_kick = maxf(0.0, _kick - dt * 9.0)
	_flinch = maxf(0.0, _flinch - dt * 3.4)
	_block = maxf(0.0, _block - dt * 5.0)
	# 中弹：约 0.04 秒推到头，再缓缓回来。命中盒不动，所以幅度以头部偏离几厘米为限
	var hit := 1.35 * smoothstep(1.0, 0.86, _flinch) * _flinch * _flinch if _flinch > 0.0 else 0.0
	var jolt := 1.2 * smoothstep(1.0, 0.85, _block) * _block if _block > 0.0 else 0.0
	var on_head := hit if _hurt == 0 else 0.0
	var on_chest := hit if _hurt == 1 else 0.0
	var on_gut := hit if _hurt == 2 else 0.0
	var on_leg := hit if _hurt == 3 else 0.0
	var axis := Vector3.UP.cross(_push)
	_reload = maxf(0.0, _reload - dt)
	_breath += dt
	# 下身朝移动方向转，后退时反向迈步
	var want := 0.0
	var back := false
	if sp > 0.4:
		want = atan2(-v.x, -v.z)
		if absf(want) > PI * 0.6:
			back = true
			want = wrapf(want + PI, -PI, PI)
		want = clampf(want, -1.0, 1.0)
	_move_yaw = lerp_angle(_move_yaw, want, 1.0 - exp(-dt * 10.0))
	var stride := lerpf(1.15, 2.5, clampf(sp / 6.0, 0.0, 1.0)) * lerpf(1.0, 0.75, cr)
	_phase += dt * sp / stride * TAU * (-1.0 if back else 1.0)
	var run := clampf(sp / 5.8, 0.0, 1.0)
	var walk := clampf(sp / 0.8, 0.0, 1.0)
	var w: Dictionary = WeaponModel.GUNS[c.cur]
	var small: bool = w.has("pistol") or w.has("two_hand")
	var busy := c.plant_t > 0.0 or c.defuse_t > 0.0
	# 骨盆：起伏、左右换重心、随步伐扭转
	var bob := absf(sin(_phase)) * 0.045 * run
	var hip_h := lerpf(_stand, _stand - 0.455, cr) - 0.035 * run + bob
	var hips := Vector3(sin(_phase + 0.6) * 0.018 * run, hip_h - 0.075 * on_leg - 0.03 * on_gut, lerpf(0.0, 0.09, cr) + 0.05 * run + 0.08 * jolt)
	hips += _push * (0.05 * on_gut + 0.025 * on_chest)
	var blade := (0.0 if small else -0.42) * (1.0 - 0.45 * run)         # 持长枪时侧身
	var hip_yaw := _move_yaw + blade * 0.5 * (1.0 - walk) + cos(_phase) * 0.12 * run
	var rp := Basis(Vector3.UP, hip_yaw) * Basis(Vector3.BACK, sin(_phase + 0.6) * 0.045 * run) * Basis(Vector3.RIGHT, -0.10 * run - 0.18 * cr)
	# 胸口：前倾、侧身、呼吸
	var p := c.pitch
	var lean := -0.07 - 0.10 * run - 0.16 * cr + p * 0.20 + sin(_breath * 1.7) * 0.008 - (0.45 if busy else 0.0) + _kick * 0.025 + jolt * 0.12 - on_gut * 0.17 - on_leg * 0.06
	var rc := Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, blade - cos(_phase) * 0.05 * run)
	if hit > 0.0:
		rc = Basis(axis, 0.17 * on_chest + 0.05 * on_head) * Basis(Vector3.UP, _twist * (0.42 * on_chest + 0.15 * on_gut)) * Basis(Vector3.BACK, _twist * 0.10 * on_leg) * rc
	_torso(hips, rp, rc)
	# 双腿
	var air := not c.on_ground
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var ph := _phase + PI * i
		var amp := stride * 0.21 * run
		var fwd := cos(ph) * amp
		var lift := maxf(0.0, sin(ph)) * (0.05 + 0.18 * run) * walk
		var pitch_foot := 0.55 * maxf(0.0, -cos(ph + 0.5)) * run + 0.28 * maxf(0.0, cos(ph)) * run * (1.0 if sin(ph) > 0.0 else 0.35) * -1.0
		# 静止站姿：左脚在前，双脚外开
		var idle := (-0.13 if i == 0 else 0.13) * (1.0 - run)
		if cr > 0.0:
			idle = lerpf(idle, -0.16 if i == 0 else 0.24, cr * (1.0 - run))
		if air:
			fwd = 0.18 if i == 0 else -0.06
			lift = 0.18 if i == 0 else 0.09
			pitch_foot = 0.35
		var kneel := cr * (1.0 - walk) if i == 0 else 0.0                   # 蹲下时右膝着地
		pitch_foot += 0.75 * kneel
		kneel = maxf(kneel, 0.6 * on_leg * (1.0 if side == _twist else 0.0))
		var fy := Basis(Vector3.UP, _move_yaw - side * lerpf(0.26, 0.06, run))
		var off := Basis(Vector3.UP, _move_yaw) * Vector3(side * lerpf(0.135, 0.085, run), 0, -(fwd + idle))
		var ankle := Vector3(0, _ankle + lift + sin(pitch_foot) * 0.11 * (1.0 if pitch_foot > 0.0 else 0.0), hips.z * 0.5) + off
		_leg(i, ankle, fy * Basis(Vector3.RIGHT, -pitch_foot), fy * Vector3(side * (0.12 + 0.25 * kneel), -0.15 * kneel, -1))
	# 头始终看向瞄准方向，持长枪时贴腮
	var rh := Basis(Vector3.RIGHT, p * 0.92 - 0.16 * on_gut - 0.05 * on_leg - (0.35 if busy else 0.0)) * Basis(Vector3.BACK, 0.0 if small or busy else -0.13)
	if hit > 0.0:                        # 头：爆头顺着子弹猛甩；打胸口时头留在后面
		rh = Basis(axis, 0.55 * on_head - 0.16 * on_chest) * Basis(Vector3.UP, _twist * (0.35 * on_head - 0.10 * on_chest)) * rh
	rig.face("neck_01", Basis(rc.get_rotation_quaternion().slerp(rh.get_rotation_quaternion(), 0.55)))
	rig.face("head", rh)
	# 枪：绕肩部中心俯仰
	var pivot := (_shoulder(0) + _shoulder(1)) * 0.5
	var off := Vector3(0.088, 0.035, -0.300)
	if small:
		off = Vector3(0.012, 0.070, -0.520)
	if w.has("fist"):
		off = Vector3(0.185, -0.060, -0.360)
	if w.has("bomb"):
		off = Vector3(0.0, -0.24, -0.33)
	off.y += sin(_breath * 1.7) * 0.003 - bob * 0.35 * run
	off.z += _kick * 0.040 + jolt * 0.06
	if hit > 0.0:                        # 枪跟着肩膀一晃
		off += Basis(Vector3.RIGHT, -p) * (_push * 0.05 * on_chest + Vector3(0, -0.05 * on_gut - 0.03 * on_leg - 0.02 * on_head, 0))
	var gp := p + _kick * 0.05 + jolt * 0.05 + 0.16 * on_chest - 0.18 * on_gut
	var gr := _twist * (0.10 * on_chest + 0.05 * on_head)
	var arc := 0.0
	if _reload > 0.0:
		arc = sin(clampf(1.0 - _reload / _reload_len, 0, 1) * PI)
		gp -= 0.10 * arc
		gr = 0.32 * arc
		off += Vector3(0.0, -0.05, 0.03) * arc
	var gx := Transform3D(Basis(Vector3.RIGHT, gp) * Basis(Vector3.BACK, gr), pivot + Basis(Vector3.RIGHT, p) * off)
	gun_mount.transform = gx
	var h := WeaponModel.hands(c.cur)
	_hand(0, gx, h[0][0], h[0][1], h[0][2])
	var lp: Vector3 = h[1][0]
	var lf: Vector3 = h[1][1]
	var ln: Vector3 = h[1][2]
	if arc > 0.0 and w.has("mag_at"):
		var t := 1.0 - _reload / _reload_len
		var reach := smoothstep(0.05, 0.18, t) * (1.0 - smoothstep(0.72, 0.88, t))
		var pull := smoothstep(0.18, 0.32, t) * (1.0 - smoothstep(0.45, 0.62, t))
		var m: Array = Grips.D[c.cur].get("m", [w.mag_at, lf, ln])
		lp = lp.lerp(w.mag_at if c.cur == "s12" else m[0], reach) + Vector3(-0.06, -0.22, 0.10) * pull
		lf = lf.lerp(m[1], reach)
		ln = ln.lerp(m[2], reach)
		if gun and gun.mag:
			gun.mag.visible = pull < 0.9
	elif gun and gun.mag:
		gun.mag.visible = true
	_hand(1, gx, lp, lf, ln)
	if gun and gun.visible == c.bound:
		gun.visible = not c.bound
	if c.bound:                      # 双手绑在背后
		var hip: Vector3 = rig.pose[rig.ix["pelvis"]].origin
		for i in 2:
			var q := 1.0 if i == 0 else -1.0
			rig.arm(i, _shoulder(i), hip + rc * Vector3(q * 0.045, 0.10 + q * 0.02, 0.235), rig.hand_turn(i, rc * Vector3(-q * 0.7, -0.7, 0.05), rc * Vector3(0, 0, 1)), rc * Vector3(q * 0.9, -0.2, 0.7))
	if kit:
		kit.follow(rig, c, dt)
	pack_bomb.visible = c.has_bomb and c.cur != "bomb"
	if pack_bomb.visible:
		var sx := rig.pose[rig.ix["spine_03"]].origin
		pack_bomb.transform = Transform3D(rc * Basis.from_euler(Vector3(PI / 2, 0, PI / 2)), sx + rc * Vector3(0, -0.04, 0.215))

func _hand(k: int, gx: Transform3D, p: Vector3, f: Vector3, n: Vector3) -> void:
	var r := rig.hand_turn(k, gx.basis * f, gx.basis * n)
	var s := 1.0 if k == 0 else -1.0
	rig.arm(k, _shoulder(k), rig.wrist(k, gx * p, r), r, Vector3((0.75 if k == 0 else 0.45) * s, -1.0, 0.12))

## dir 子弹方向，grp 中弹部位，id 武器，vel 倒下时的速度：共同决定怎么倒
func die(dir: Vector3, yaw: float, grp := 1, id := "", vel := Vector3.ZERO) -> void:
	if gun:
		gun.visible = false
	pack_bomb.visible = false
	if kit:
		kit.drop()
	for k in 2:
		rig.fingers(k, HumanRig.FLAT[0], HumanRig.FLAT[1])
	rotation = Vector3(0, yaw, 0)
	_fall = DeathAnim.new()
	var at := global_transform * _body.transform if is_inside_tree() else Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
	var space := get_world_3d().direct_space_state if is_inside_tree() and at.origin.y > -40.0 else null     # 藏在地底的不用看地形
	_fall.start(rig, at, space, dir, grp, id, vel, hash(dir))

func animate_dead(t: float) -> void:
	if _fall:
		var moving := not _fall.done
		_fall.step(t)
		if kit and moving:
			kit.cling(rig)
