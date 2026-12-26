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
var _die_axis := Vector3.RIGHT
var _die_yaw := 0.0
var _die_side := 1.0
var _flinch := 0.0
var _flinch_side := 1.0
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
func on_hurt(_group := 1, _dir := Vector3.ZERO) -> void:
	_flinch = 1.0
	_flinch_side = 1.0 if randf() < 0.5 else -1.0

## 盾牌挡下一枪：往后一顿
func on_block(_dir := Vector3.ZERO) -> void:
	_kick = 0.6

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
	_flinch = maxf(0.0, _flinch - dt * 5.0)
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
	var hips := Vector3(sin(_phase + 0.6) * 0.018 * run, hip_h, lerpf(0.0, 0.09, cr) + 0.05 * run)
	var blade := (0.0 if small else -0.42) * (1.0 - 0.45 * run)         # 持长枪时侧身
	var hip_yaw := _move_yaw + blade * 0.5 * (1.0 - walk) + cos(_phase) * 0.12 * run
	var rp := Basis(Vector3.UP, hip_yaw) * Basis(Vector3.BACK, sin(_phase + 0.6) * 0.045 * run) * Basis(Vector3.RIGHT, -0.10 * run - 0.18 * cr)
	# 胸口：前倾、侧身、呼吸
	var p := c.pitch
	var lean := -0.07 - 0.10 * run - 0.16 * cr + p * 0.20 + _flinch * 0.12 + sin(_breath * 1.7) * 0.008 - (0.45 if busy else 0.0) + _kick * 0.025
	var rc := Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, blade - cos(_phase) * 0.05 * run + _flinch * _flinch_side * 0.10)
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
		var fy := Basis(Vector3.UP, _move_yaw - side * lerpf(0.26, 0.06, run))
		var off := Basis(Vector3.UP, _move_yaw) * Vector3(side * lerpf(0.135, 0.085, run), 0, -(fwd + idle))
		var ankle := Vector3(0, _ankle + lift + sin(pitch_foot) * 0.11 * (1.0 if pitch_foot > 0.0 else 0.0), hips.z * 0.5) + off
		_leg(i, ankle, fy * Basis(Vector3.RIGHT, -pitch_foot), fy * Vector3(side * (0.12 + 0.25 * kneel), -0.15 * kneel, -1))
	# 头始终看向瞄准方向，持长枪时贴腮
	var rh := Basis(Vector3.RIGHT, p * 0.92 - _flinch * 0.18 - (0.35 if busy else 0.0)) * Basis(Vector3.UP, _flinch * _flinch_side * 0.2) * Basis(Vector3.BACK, 0.0 if small or busy else -0.13)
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
	off.z += _kick * 0.040
	var gp := p + _kick * 0.05
	var gr := 0.0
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

func die(dir: Vector3, yaw: float, _grp := 1, _id := "", _vel := Vector3.ZERO) -> void:
	_die_yaw = yaw
	var d := dir
	d.y = 0
	if d.length() < 0.05:
		d = Basis(Vector3.UP, yaw) * Vector3.BACK
	_die_axis = Vector3.UP.cross(d.normalized()).normalized()
	_die_side = 1.0 if randf() < 0.5 else -1.0
	if gun:
		gun.visible = false
	pack_bomb.visible = false
	if kit:
		kit.drop()
	for k in 2:
		rig.fingers(k, HumanRig.FLAT[0], HumanRig.FLAT[1])

## 把倒地后的手脚压到地面高度
func _ground(p: Vector3, ld: Vector3) -> Vector3:
	return p + ld * (0.105 - p.dot(ld))

func animate_dead(t: float) -> void:
	if t > 1.4:
		return
	# 先膝盖一软，再整个人倒下，落地轻弹
	var k := clampf(t / 0.62, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)
	var buckle := sin(clampf(t / 0.5, 0.0, 1.0) * PI)
	var bounce := sin(clampf((t - 0.60) / 0.22, 0.0, 1.0) * PI) * 0.05
	basis = Basis(_die_axis, e * (PI / 2 - 0.03) - bounce) * Basis(Vector3.UP, _die_yaw)
	position.y = 0.155 * e
	var s := _die_side
	var hips := Vector3(0, _stand - 0.16 * buckle, 0.05 * buckle)
	var rc := Basis(Vector3.RIGHT, 0.10 * e - 0.25 * buckle) * Basis(Vector3.UP, 0.28 * e * s) * Basis(Vector3.BACK, 0.12 * e * s)
	_torso(hips, Basis(Vector3.UP, 0.10 * e * s), rc)
	var rh := rc * Basis(Vector3.UP, 0.65 * e * s) * Basis(Vector3.RIGHT, 0.18 * e)
	rig.face("neck_01", Basis(rc.get_rotation_quaternion().slerp(rh.get_rotation_quaternion(), 0.5)))
	rig.face("head", rh)
	var ld := Basis(Vector3.UP, -_die_yaw) * Vector3.UP.cross(_die_axis) * -1.0      # 模型空间里朝向地面的方向
	for i in 2:
		var q := 1.0 if i == 0 else -1.0
		var bent := 0.26 if q == s else 0.05                  # 一条腿蜷起
		var fy := Basis(Vector3.UP, -q * (0.25 + 0.35 * e))
		var foot := Vector3(q * (0.12 + 0.10 * e), _ankle + bent * e, -0.02 - bent * 0.35 * e)
		var knee := (fy * Vector3(q * 0.35, 0, -1)).lerp(Vector3(q, 0, 0) - ld * 0.6, e)
		_leg(i, foot.lerp(_ground(foot, ld), e), fy * Basis(Vector3.RIGHT, -0.6 * e), knee)
		var sh := _shoulder(i)
		var hand := sh + Vector3(q * lerpf(0.10, 0.38, e), lerpf(-0.30, 0.08 if q == s else -0.30, e), lerpf(-0.34, 0.0, e))
		hand = hand.lerp(_ground(hand, ld), e)
		var r := rig.hand_turn(i, Vector3(q * 0.8, -0.2, -0.3), Vector3(0, -0.2, 1 if e > 0.5 else -1))
		rig.arm(i, sh, hand, r, Vector3(q, -0.5, 0.05) + ld * 0.5 * e)
