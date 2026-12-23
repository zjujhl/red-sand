class_name CharacterModel
extends Node3D
## 低多边形士兵。腿部用两段 IK，双手握枪，全部动作由代码驱动。

const L1 := 0.44
const L2 := 0.44

var hips := Node3D.new()
var upper := Node3D.new()
var head := Node3D.new()
var gun_mount := Node3D.new()
var legs: Array = []           # [thigh, shin, foot] x2
var arms: Array = []           # [upper_arm, forearm, hand] x2
var gun: WeaponModel
var pack_bomb: WeaponModel
var _phase := 0.0
var _move_yaw := 0.0
var _lean := Vector2.ZERO
var _kick := 0.0
var _reload := 0.0
var _reload_len := 1.0
var _die_basis := Basis.IDENTITY
var _die_yaw := 0.0
var _flinch := 0.0
var _parts: Array[MeshInstance3D] = []

func _m(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	mi.ignore_occlusion_culling = true    # 遮挡剔除有一帧延迟，敌人不能晚出现
	parent.add_child(mi)
	_parts.append(mi)
	return mi

func build(team: int, variant: int) -> void:
	var t := team == 0
	var cloth := MeshKit.mat([Color(0.56, 0.44, 0.28), Color(0.47, 0.43, 0.33), Color(0.60, 0.47, 0.30)][variant % 3] if t else [Color(0.22, 0.30, 0.44), Color(0.25, 0.33, 0.45), Color(0.20, 0.27, 0.40)][variant % 3], 0.95)
	var pants := MeshKit.mat(Color(0.40, 0.36, 0.27) if t else Color(0.17, 0.21, 0.30), 0.95)
	var vest := MeshKit.mat(Color(0.30, 0.25, 0.16) if t else Color(0.095, 0.12, 0.17), 0.85)
	var pouch := MeshKit.mat(Color(0.38, 0.32, 0.21) if t else Color(0.14, 0.17, 0.225), 0.9)
	var skin := MeshKit.mat([Color(0.72, 0.51, 0.37), Color(0.60, 0.41, 0.28), Color(0.78, 0.58, 0.44)][variant % 3], 0.65)
	var glove := MeshKit.mat(Color(0.21, 0.17, 0.13) if t else Color(0.10, 0.11, 0.125), 0.8)
	var boot := MeshKit.mat(Color(0.22, 0.155, 0.10) if t else Color(0.075, 0.08, 0.09), 0.7)
	var accent := MeshKit.mat(Color(0.52, 0.14, 0.09) if t else Color(0.18, 0.46, 0.86), 0.8)
	var gear := MeshKit.mat(Color(0.12, 0.12, 0.12), 0.5)
	var lens := MeshKit.mat(Color(0.75, 0.42, 0.10) if t else Color(0.12, 0.30, 0.45), 0.12, 0.7)

	add_child(hips)
	hips.position.y = 0.9
	_m(hips, MeshKit.bevel_box(Vector3(0.31, 0.19, 0.21), 0.05), Vector3(0, 0.03, 0), pants)
	_m(hips, MeshKit.bevel_box(Vector3(0.335, 0.055, 0.235), 0.015), Vector3(0, 0.115, 0), gear)
	_m(hips, MeshKit.bevel_box(Vector3(0.07, 0.17, 0.10), 0.015), Vector3(0.195, -0.05, 0.0), gear)
	for s: float in [-1.0, 1.0]:
		var thigh := Node3D.new()
		thigh.position = Vector3(0.095 * s, 0, 0)
		hips.add_child(thigh)
		_m(thigh, MeshKit.cylinder(0.092, 0.070, L1 + 0.05, 8), Vector3(0, -L1 * 0.5, 0), pants)
		var shin := Node3D.new()
		shin.position.y = -L1
		thigh.add_child(shin)
		_m(shin, MeshKit.cylinder(0.070, 0.050, L2, 8), Vector3(0, -L2 * 0.5, 0.004), pants)
		_m(shin, MeshKit.bevel_box(Vector3(0.11, 0.13, 0.055), 0.022), Vector3(0, 0.0, -0.058), vest)
		_m(shin, MeshKit.cylinder(0.063, 0.060, 0.15, 8), Vector3(0, -L2 + 0.07, 0.0), boot)
		var foot := Node3D.new()
		foot.position.y = -L2
		shin.add_child(foot)
		_m(foot, MeshKit.bevel_box(Vector3(0.100, 0.085, 0.265), 0.028), Vector3(0, 0.0, -0.055), boot)
		legs.append([thigh, shin, foot])

	add_child(upper)
	_m(upper, MeshKit.bevel_box(Vector3(0.315, 0.24, 0.205), 0.055), Vector3(0, 0.10, 0), cloth)
	_m(upper, MeshKit.bevel_box(Vector3(0.40, 0.31, 0.235), 0.075), Vector3(0, 0.335, 0), cloth)
	_m(upper, MeshKit.bevel_box(Vector3(0.345, 0.39, 0.290), 0.045), Vector3(0, 0.275, 0), vest)
	_m(upper, MeshKit.bevel_box(Vector3(0.27, 0.20, 0.03), 0.012), Vector3(0, 0.345, -0.152), pouch)
	for i in 3:
		_m(upper, MeshKit.bevel_box(Vector3(0.082, 0.125, 0.052), 0.012), Vector3(-0.092 + 0.092 * i, 0.165, -0.165), pouch)
	for s: float in [-1.0, 1.0]:
		_m(upper, MeshKit.bevel_box(Vector3(0.065, 0.045, 0.27), 0.015), Vector3(0.112 * s, 0.478, 0), vest)
	if t:
		_m(upper, MeshKit.bevel_box(Vector3(0.26, 0.30, 0.12), 0.04), Vector3(0, 0.27, 0.195), pouch)
	else:
		_m(upper, MeshKit.bevel_box(Vector3(0.25, 0.25, 0.085), 0.025), Vector3(0, 0.29, 0.18), pouch)
		_m(upper, MeshKit.bevel_box(Vector3(0.045, 0.12, 0.035), 0.008), Vector3(-0.13, 0.41, 0.16), gear)
		_m(upper, MeshKit.cylinder(0.005, 0.005, 0.17, 6), Vector3(-0.13, 0.55, 0.16), gear)
	_m(upper, MeshKit.cylinder(0.055, 0.066, 0.12, 8), Vector3(0, 0.52, 0), skin)

	upper.add_child(head)
	head.position = Vector3(0, 0.56, -0.01)
	_m(head, MeshKit.bevel_box(Vector3(0.165, 0.215, 0.190), 0.055), Vector3(0, 0.115, -0.008), skin)
	if t:
		match variant % 3:
			0:  # 头巾
				_m(head, MeshKit.bevel_box(Vector3(0.188, 0.105, 0.215), 0.045), Vector3(0, 0.185, 0.0), accent)
				_m(head, MeshKit.bevel_box(Vector3(0.180, 0.085, 0.205), 0.035), Vector3(0, 0.045, -0.006), accent)
				_m(head, MeshKit.bevel_box(Vector3(0.05, 0.12, 0.03), 0.012), Vector3(0.03, 0.10, 0.115), accent, Vector3(0.3, 0, 0.2))
			1:  # 面罩
				_m(head, MeshKit.bevel_box(Vector3(0.180, 0.130, 0.208), 0.045), Vector3(0, 0.175, 0.002), vest)
				_m(head, MeshKit.bevel_box(Vector3(0.178, 0.095, 0.204), 0.035), Vector3(0, 0.050, -0.005), vest)
				_m(head, MeshKit.bevel_box(Vector3(0.186, 0.025, 0.214), 0.008), Vector3(0, 0.165, 0.002), accent)
			2:  # 帽子+墨镜
				_m(head, MeshKit.bevel_box(Vector3(0.184, 0.080, 0.212), 0.035), Vector3(0, 0.205, 0.002), pouch)
				_m(head, MeshKit.bevel_box(Vector3(0.150, 0.014, 0.10), 0.006), Vector3(0, 0.178, -0.140), pouch, Vector3(-0.12, 0, 0))
				_m(head, MeshKit.bevel_box(Vector3(0.176, 0.080, 0.200), 0.035), Vector3(0, 0.040, 0.0), accent)
		if variant % 3 != 1:
			_m(head, MeshKit.bevel_box(Vector3(0.150, 0.034, 0.03), 0.010), Vector3(0, 0.130, -0.100), gear)
		else:
			_m(head, MeshKit.bevel_box(Vector3(0.140, 0.034, 0.02), 0.008), Vector3(0, 0.122, -0.098), lens)
	else:
		_m(head, MeshKit.bevel_box(Vector3(0.216, 0.125, 0.248), 0.055), Vector3(0, 0.205, 0.006), vest)
		_m(head, MeshKit.bevel_box(Vector3(0.222, 0.030, 0.256), 0.010), Vector3(0, 0.158, 0.006), pouch)
		for s: float in [-1.0, 1.0]:
			_m(head, MeshKit.bevel_box(Vector3(0.030, 0.085, 0.075), 0.012), Vector3(0.098 * s, 0.105, 0.012), gear)
		_m(head, MeshKit.bevel_box(Vector3(0.172, 0.052, 0.034), 0.014), Vector3(0, 0.128, -0.100), gear)
		_m(head, MeshKit.bevel_box(Vector3(0.152, 0.036, 0.012), 0.005), Vector3(0, 0.128, -0.1165), lens)
		_m(head, MeshKit.bevel_box(Vector3(0.174, 0.080, 0.200), 0.035), Vector3(0, 0.040, -0.004), cloth)
		_m(head, MeshKit.bevel_box(Vector3(0.05, 0.035, 0.03), 0.008), Vector3(0, 0.225, -0.122), gear)

	for s: float in [1.0, -1.0]:     # 右、左
		var ua := Node3D.new()
		ua.position = Vector3(0.215 * s, 0.415, 0.0)
		upper.add_child(ua)
		_m(ua, MeshKit.bevel_box(Vector3(0.125, 0.125, 0.135), 0.045), Vector3(0, 0, -0.012), cloth)
		_m(ua, MeshKit.cylinder(0.050, 0.062, 0.27, 8), Vector3(0, 0, -0.135), cloth, Vector3(-PI / 2, 0, 0))
		_m(ua, MeshKit.bevel_box(Vector3(0.118, 0.118, 0.045), 0.02), Vector3(0, 0, -0.08), accent)
		var fa := Node3D.new()
		upper.add_child(fa)
		_m(fa, MeshKit.cylinder(0.040, 0.050, 0.25, 8), Vector3(0, 0, -0.125), cloth, Vector3(-PI / 2, 0, 0))
		_m(fa, MeshKit.bevel_box(Vector3(0.090, 0.090, 0.05), 0.02), Vector3(0, 0, -0.01), vest)
		_m(fa, MeshKit.bevel_box(Vector3(0.068, 0.090, 0.105), 0.022), Vector3(0, 0, -0.27), glove)
		arms.append([ua, fa])
	upper.add_child(gun_mount)
	# 背上的炸药包
	pack_bomb = WeaponModel.create("bomb")
	pack_bomb.position = Vector3(0, 0.26, 0.285)
	pack_bomb.rotation = Vector3(PI / 2, 0, PI / 2)
	pack_bomb.visible = false
	upper.add_child(pack_bomb)
	for p in _parts:
		p.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC

func set_weapon(id: String) -> void:
	if gun:
		gun.queue_free()
	gun = WeaponModel.create(id)
	gun_mount.add_child(gun)
	_reload = 0.0

func on_fire() -> void:
	_kick = 1.0

func on_hurt() -> void:
	_flinch = 1.0

func play_reload(t: float) -> void:
	_reload = t
	_reload_len = t

func muzzle_world() -> Vector3:
	return gun.global_transform * gun.muzzle if gun else global_position

func revive() -> void:
	transform = Transform3D.IDENTITY
	if gun:
		gun.visible = true
	_kick = 0.0
	_flinch = 0.0

func _leg_ik(i: int, fwd: float, down: float, pitch_foot: float) -> void:
	var l: Array = legs[i]
	var d := clampf(sqrt(fwd * fwd + down * down), 0.15, L1 + L2 - 0.004)
	var a := atan2(fwd, down)
	var th := a + acos(clampf((L1 * L1 + d * d - L2 * L2) / (2.0 * L1 * d), -1, 1))
	var kn := -(PI - acos(clampf((L1 * L1 + L2 * L2 - d * d) / (2.0 * L1 * L2), -1, 1)))
	l[0].rotation = Vector3(th, 0, 0)
	l[1].rotation = Vector3(kn, 0, 0)
	l[2].rotation = Vector3(-(th + kn) + pitch_foot, 0, 0)

func _arm(i: int, hand: Vector3) -> void:
	# 肩 -> 肘 -> 手；肘部向外下方弯
	var sh: Vector3 = arms[i][0].position
	var s := 1.0 if i == 0 else -1.0
	var to := hand - sh
	var d := clampf(to.length(), 0.1, 0.545)
	var n := to.normalized()
	var a1 := 0.27
	var a2 := 0.285
	var x := (a1 * a1 - a2 * a2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(a1 * a1 - x * x, 0.0))
	var pole := Vector3(0.75 * s, -1.0, 0.15)
	pole = (pole - n * pole.dot(n)).normalized()
	var elbow := sh + n * x + pole * h
	arms[i][0].basis = _look(elbow - sh)
	arms[i][1].position = elbow
	arms[i][1].basis = _look(sh + n * d - elbow)

static func _look(v: Vector3) -> Basis:
	var u := Vector3.UP if absf(v.normalized().y) < 0.97 else Vector3.BACK
	return Basis.looking_at(v, u)

func animate(c: Character, dt: float) -> void:
	rotation = Vector3(0, c.yaw, 0)
	var v := Basis(Vector3.UP, -c.yaw) * Vector3(c.velocity.x, 0, c.velocity.z)
	var sp := v.length()
	var cr := c.crouch
	_kick = maxf(0.0, _kick - dt * 9.0)
	_flinch = maxf(0.0, _flinch - dt * 5.0)
	_reload = maxf(0.0, _reload - dt)
	# 下身朝移动方向转，后退时反向迈步
	var want := 0.0
	var back := false
	if sp > 0.4:
		want = atan2(-v.x, -v.z)
		if absf(want) > PI * 0.6:
			back = true
			want = wrapf(want + PI, -PI, PI)
		want = clampf(want, -1.1, 1.1)
	_move_yaw = lerp_angle(_move_yaw, want, 1.0 - exp(-dt * 10.0))
	var stride := lerpf(1.15, 2.5, clampf(sp / 6.0, 0.0, 1.0)) * lerpf(1.0, 0.75, cr)
	_phase += dt * sp / stride * TAU * (-1.0 if back else 1.0)
	var run := clampf(sp / 5.8, 0.0, 1.0)
	var bob := absf(sin(_phase)) * 0.045 * run
	var hip_h := lerpf(0.905, 0.52, cr) - 0.03 * run + bob
	hips.position = Vector3(0, hip_h, lerpf(0.0, 0.10, cr))
	hips.rotation = Vector3(0, _move_yaw, 0)
	var air := 0.0 if c.on_ground else 1.0
	for i in 2:
		var ph := _phase + PI * i
		var amp := stride * 0.21 * run
		var fwd := cos(ph) * amp
		var lift := maxf(0.0, sin(ph)) * (0.06 + 0.17 * run) * (1.0 if sp > 0.3 else 0.0)
		var pf := (0.45 * maxf(0.0, -cos(ph)) * run) if sp > 0.3 else 0.0
		# 静止站姿：双脚前后略分
		var idle := (0.10 if i == 0 else -0.13) * (1.0 - run)
		if cr > 0.0:
			idle = lerpf(idle, 0.26 if i == 0 else -0.10, cr * (1.0 - run))
		if air > 0.0:
			fwd = 0.16 if i == 0 else -0.05
			lift = 0.16 if i == 0 else 0.08
		_leg_ik(i, fwd + idle, hip_h - 0.05 - lift, -pf)
	# 上身
	var p := c.pitch
	upper.position = Vector3(0, hip_h + 0.10, hips.position.z)
	var lean_f := -0.10 * run - 0.20 * cr
	upper.rotation = Vector3(lean_f + p * 0.45 + _flinch * 0.10, 0, 0)
	head.rotation = Vector3(p * 0.40 - lean_f - _flinch * 0.15, 0, 0)
	# 枪：始终指向真实瞄准方向
	var w: Dictionary = WeaponModel.GUNS[c.cur]
	var pistol: bool = w.get("pistol", false)
	var pos := Vector3(0.055, 0.455, -0.40) if pistol else Vector3(0.105, 0.385, -0.215)
	if w.get("nade", false) or c.cur == "knife":
		pos = Vector3(0.20, 0.40, -0.30)
	if w.has("bomb"):
		pos = Vector3(0.0, 0.18, -0.33)
	pos.z += _kick * 0.045
	var gp := Vector3(p - upper.rotation.x, 0, 0)
	if _reload > 0.0:
		var r := sin(clampf(1.0 - _reload / _reload_len, 0, 1) * PI)
		gp.x -= 0.35 * r
		gp.z += 0.45 * r
	if c.plant_t > 0.0 or c.defuse_t > 0.0:
		upper.rotation.x -= 0.45
		gp.x += 0.45
	gun_mount.position = pos
	gun_mount.rotation = gp
	var gb := gun_mount.transform
	_arm(0, gb * Vector3(0, -0.03, 0.05))
	var fore: Vector3 = w.fore
	if w.get("nade", false) or c.cur == "knife":
		_arm(1, Vector3(-0.17, 0.22, -0.28))
	else:
		var lh := gb * (fore + Vector3(0, -0.035, 0.05))
		if _reload > 0.0:
			lh = lh.lerp(Vector3(-0.10, 0.12, -0.18), sin(clampf(1.0 - _reload / _reload_len, 0, 1) * PI))
		_arm(1, lh)
	pack_bomb.visible = c.has_bomb and c.cur != "bomb"

func die(dir: Vector3, yaw: float) -> void:
	_die_yaw = yaw
	var d := dir
	d.y = 0
	if d.length() < 0.05:
		d = Basis(Vector3.UP, yaw) * Vector3.BACK
	d = d.normalized()
	_die_basis = Basis(Vector3.UP.cross(d).normalized(), 1.0)
	if gun:
		gun.visible = false
	pack_bomb.visible = false

func animate_dead(t: float) -> void:
	if t > 1.2:
		return
	var k := clampf(t / 0.55, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)
	var ax := _die_basis.get_rotation_quaternion().get_axis()
	basis = Basis(ax, e * (PI / 2 - 0.06)) * Basis(Vector3.UP, _die_yaw)
	position.y = 0.13 * e + 0.02
	var hip_h := 0.88
	hips.position = Vector3(0, hip_h, 0)
	upper.position = Vector3(0, hip_h + 0.1, 0)
	upper.rotation = Vector3(0.12 * e, 0.10 * e, 0.12 * e)
	head.rotation = Vector3(0.2 * e, 0.5 * e, 0)
	_leg_ik(0, lerpf(0.1, 0.22, e), lerpf(0.82, 0.72, e), 0.3 * e)
	_leg_ik(1, lerpf(-0.1, -0.05, e), 0.84, 0.4 * e)
	_arm(0, Vector3(lerpf(0.12, 0.48, e), lerpf(0.35, 0.52, e), lerpf(-0.3, -0.12, e)))
	_arm(1, Vector3(lerpf(-0.1, -0.52, e), lerpf(0.35, 0.30, e), lerpf(-0.3, -0.10, e)))
