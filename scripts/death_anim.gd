class_name DeathAnim
extends RefCounted
## 倒下的动作。倒下那一刻由中弹部位、武器、方向和跑动选一种倒法，用短射线看好四周地形，定下躺倒的姿势；
## 之后每帧只在“起始姿势”和“最终姿势”之间按一张系数表过渡，没有物理模拟。
## 坐标都在骨架空间（跟着人物朝向，原点在脚下），F 为身体倒向（头的方向）。

const LEN := 1.5
const HIP := 0.13                 # 躺平时胯部中心离地
const ARM := 0.50
const LEGS := 0.86

## 每行：时刻, 胯转, 胸转, 头转, 胯高(1 站立 0 躺平), 平移, 脚, 抬脚, 手, 抬手, 弯腰, 头甩, 手捂腹
const BACK := [                   # 胸口中弹：被推得后仰，仰面摔倒
	[0.00, .00, .00, .0, 1.00, .00, .0, .00, .0, .00, .00, .00, .0],
	[0.09, .04, .16, .0, .98, .12, .0, .00, .0, .06, -.10, -.25, .0],
	[0.32, .42, .52, .1, .66, .62, .2, .10, .4, .16, .10, -.20, .0],
	[0.54, .92, .84, .4, .04, .96, .7, .22, .8, .26, .18, .00, .0],
	[0.70, 1.02, 1.03, 1.1, .00, 1.0, .95, .08, 1.0, .06, -.02, .10, .0],
	[0.84, .99, .98, .9, .02, 1.0, 1.0, .03, 1.0, .03, .03, .00, .0],
	[1.10, 1.0, 1.0, 1.0, .00, 1.0, 1.0, .00, 1.0, .00, .00, .00, .0]]
const DROP := [                   # 爆头：头一甩，双膝一软直直塌下去，再倒
	[0.00, .00, .00, .0, 1.00, .00, .0, .00, .0, .00, .00, .00, .0],
	[0.06, .00, .04, .0, .99, .02, .0, .00, .0, -.04, .00, .55, .0],
	[0.30, .10, .10, .3, .50, .20, .0, .00, .2, -.20, .22, .45, .0],
	[0.42, .30, .26, .5, .26, .45, .1, .00, .4, -.10, .30, .25, .0],
	[0.64, .92, .90, .8, .02, .95, .7, .04, .9, .08, .10, .00, .0],
	[0.76, 1.02, 1.03, 1.1, .00, 1.0, .95, .03, 1.0, .02, -.02, .00, .0],
	[1.00, 1.0, 1.0, 1.0, .00, 1.0, 1.0, .00, 1.0, .00, .00, .00, .0]]
const FOLD := [                   # 腹部、腿：弯腰跪下，慢慢歪倒
	[0.00, .00, .00, .0, 1.00, .00, .0, .00, .0, .00, .00, .00, .0],
	[0.14, .00, .02, .0, .90, .04, .0, .00, .0, .00, .42, .15, .6],
	[0.42, .06, .08, .1, .50, .18, .0, .00, .1, .00, .62, .10, 1.],
	[0.62, .16, .20, .3, .40, .30, .1, .00, .2, .00, .60, .05, 1.],
	[0.92, .85, .82, .7, .07, .90, .7, .04, .8, .06, .28, .00, .5],
	[1.06, 1.02, 1.02, 1.1, .00, 1.0, .95, .03, 1.0, .02, .00, .00, .0],
	[1.35, 1.0, 1.0, 1.0, .00, 1.0, 1.0, .00, 1.0, .00, .00, .00, .0]]
const TRIP := [                   # 跑动中：顺着冲劲往前扑
	[0.00, .00, .00, .0, 1.00, .00, .0, .00, .0, .00, .00, .00, .0],
	[0.10, .14, .20, .0, .86, .22, .0, .05, .2, .04, .25, .20, .0],
	[0.28, .55, .66, .2, .46, .55, .2, .20, .7, .16, .22, -.10, .0],
	[0.44, .98, .98, .5, .05, .78, .55, .42, .95, .05, -.06, -.25, .0],
	[0.60, 1.04, 1.02, .9, .00, .92, .85, .26, 1.0, .02, -.08, -.05, .0],
	[0.78, 1.0, 1.0, 1.0, .01, .99, 1.0, .05, 1.0, .02, .00, .00, .0],
	[1.05, 1.0, 1.0, 1.0, .00, 1.0, 1.0, .00, 1.0, .00, .00, .00, .0]]
const BLAST := [                  # 爆炸：整个人被掀起来，落地再弹一下
	[0.00, .00, .00, .0, 1.00, .00, .0, .00, .0, .00, .00, .00, .0],
	[0.14, .25, .30, .0, 1.20, .30, .3, .22, .3, .25, .25, -.30, .0],
	[0.34, .70, .72, .2, 1.18, .60, .8, .55, .7, .55, -.10, -.30, .0],
	[0.62, 1.10, 1.02, .6, .05, .92, 1.0, .40, .9, .45, -.15, .10, .0],
	[0.74, 1.02, 1.05, 1.1, .12, .96, 1.0, .16, 1.0, .14, .05, .10, .0],
	[0.90, .98, .99, .9, .00, 1.0, 1.0, .10, 1.0, .08, .00, .00, .0],
	[1.02, 1.0, 1.0, 1.0, .03, 1.0, 1.0, .02, 1.0, .02, .00, .00, .0],
	[1.40, 1.0, 1.0, 1.0, .00, 1.0, 1.0, .00, 1.0, .00, .00, .00, .0]]
const SLUMP := [                  # 背后就是墙：撞上去，顺着墙滑坐下来
	[0.00, .00, .00, .0, 1.00, .00, .0, .00, .0, .00, .00, .00, .0],
	[0.12, .30, .60, .0, .97, .85, .0, .00, .0, .12, -.10, -.30, .0],
	[0.26, .40, .80, .1, .88, 1.0, .1, .00, .2, .02, .05, .15, .0],
	[0.62, .85, .95, .6, .22, 1.0, .7, .03, .7, .00, .10, .10, .0],
	[0.78, 1.0, 1.0, .9, .00, 1.0, .95, .03, 1.0, .05, .08, .05, .0],
	[1.20, 1.0, 1.0, 1.0, .00, 1.0, 1.0, .00, 1.0, .00, .00, .00, .0]]

var rig: HumanRig
var table: Array
var done := false
var rays := 0
var _space: PhysicsDirectSpaceState3D
var _to_world: Transform3D
var _rng := RandomNumberGenerator.new()
var _snap := Vector3.RIGHT                   # 头往哪边甩：转轴
var _q0: Array[Quaternion] = []              # 起始：胯、胸、头（相对胸）、右手、左手、右脚、左脚
var _q1: Array[Quaternion] = []              # 最终
var _p0: PackedVector3Array = []             # 起始：胯、手（胸的坐标系里相对肩）、脚、膝向、肘向
var _p1: PackedVector3Array = []
var _low: PackedFloat32Array = []            # 手脚处的地面高度
var _pt := PhysicsPointQueryParameters3D.new()
var _base := 0.0                             # 身下的地面
var _mid := Vector3.ZERO                     # 骨架里 胯骨 -> 两髋中点

## space 可以为空（没有地图时按平地处理）
func start(r: HumanRig, body: Transform3D, space: PhysicsDirectSpaceState3D, dir: Vector3, grp: int, id: String, vel: Vector3, sd: int) -> void:
	rig = r
	_space = space
	_pt.collision_mask = 1
	_to_world = body
	_rng.seed = sd
	done = false
	rays = 0
	_mid = (rig.at("thigh_r") + rig.at("thigh_l")) * 0.5
	_grab()
	var d := _flat(dir)
	var v := _flat(vel)
	var blast := id in ["he", "bomb"] or id == "mortar"
	if d == Vector3.ZERO:
		d = Vector3(_rng.randf_range(-0.6, 0.6), 0, 1).normalized()
	_snap = Vector3.UP.cross(d)
	var way := d
	var want := 0.30
	if blast:
		table = BLAST
		want = 0.46
	elif Vector2(vel.x, vel.z).length() > 3.2 and grp != 0:
		table = TRIP
		way = (v * 1.6 + d * 0.5).normalized() if v * 1.6 + d * 0.5 != Vector3.ZERO else v
		want = 0.46
	elif grp == 0:
		table = DROP
		want = 0.16
		way = d.rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
		if _rng.randf() < 0.35:                 # 失去知觉，往前栽
			way = Vector3(_rng.randf_range(-0.5, 0.5), 0, -1).normalized()
	elif grp >= 2:
		table = FOLD
		want = 0.18
		way = Vector3(_rng.randf_range(0.5, 1.0) * (1.0 if _rng.randf() < 0.5 else -1.0), 0, -_rng.randf_range(0.1, 0.9)).normalized()
		if grp == 3:
			way = (way + d * 0.5).normalized()
	else:
		table = BACK
		way = d.rotated(Vector3.UP, _rng.randf_range(-0.35, 0.35))
	# 背朝着倒的方向、身后不远就是墙：坐倒在墙边
	if table in [BACK, DROP, BLAST] and way.z > 0.75:
		var w := _wall(Vector3(0, 0.75, 0), way * 0.95)
		var w2 := _wall(Vector3(0, 0.25, 0), way * 0.95)
		if w < 0.70 and absf(w - w2) < 0.12 and absf(_floor(way * minf(w - 0.2, 0.4)) - _floor(Vector3.ZERO)) < 0.12:
			var mid := Vector3(0, 0.45, 0) + way * minf(w - 0.28, 0.46)
			var s := way.cross(Vector3.UP) * 0.6
			if _wall(mid, s) > 0.55 and _wall(mid, -s) > 0.55:      # 两边也得放得下胳膊
				table = SLUMP
				_sit(way, w)
				return
	_lie(_choose(way), want)

func _flat(w: Vector3) -> Vector3:
	var l := _to_world.basis.inverse() * w
	l.y = 0.0
	return l.normalized() if l.length() > 0.05 else Vector3.ZERO

# ---------- 地形 ----------

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	if _space == null:
		return {}
	rays += 1
	return _space.intersect_ray(PhysicsRayQueryParameters3D.create(_to_world * a, _to_world * b, 1))

## 沿 to 方向多远碰到墙；没有则为 to 的长度以外
func _wall(from: Vector3, to: Vector3) -> float:
	var h := _ray(from, from + to)
	return 9.0 if h.is_empty() else (_to_world.affine_inverse() * (h.position as Vector3)).distance_to(from)

## 脚下地面的高度（骨架空间）
func _floor(p: Vector3, top := 0.62) -> float:
	if _space == null:
		return -CharacterModel.SOLE
	var h := _ray(Vector3(p.x, top, p.z), Vector3(p.x, -3.5, p.z))
	return -CharacterModel.SOLE if h.is_empty() else (_to_world.affine_inverse() * (h.position as Vector3)).y

## 在想倒的方向附近，挑一个躺得下的方向
func _choose(way: Vector3) -> Vector3:
	var best := way
	var least := 99.0
	var h0 := _floor(Vector3.ZERO)
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	for a: float in [0.0, 0.45, -0.45, 0.9, -0.9, 1.4, -1.4, 2.0, -2.0, 2.6, -2.6]:
		var f := way.rotated(Vector3.UP, a * side)
		var s := f.cross(Vector3.UP) * 0.20
		var cost := absf(a) * 0.35
		for q: float in [-1.0, 1.0]:
			cost += 3.0 * maxf(0.0, 1.30 - _wall(Vector3(0, h0 + 0.30, 0) + s * q, f * 1.3))
		cost += 1.5 * maxf(0.0, 0.70 - _wall(Vector3(0, h0 + 0.30, 0), f * -0.7))
		if cost < least:
			for x: float in [0.55, 1.05, -0.5]:
				var dh := _floor(f * x) - h0
				cost += 2.2 * maxf(0.0, absf(dh) - 0.12)
		if cost < least:
			least = cost
			best = f
			if cost < 0.12 + absf(a) * 0.36:
				break
	return best

# ---------- 起始姿势 ----------

func _grab() -> void:
	var px := rig.pose[rig.ix["pelvis"]]
	var pb := _turned("pelvis")
	var cb := _turned("spine_03")
	_q0 = [pb, cb, cb.inverse() * _turned("head")]
	_p0 = [px.origin - pb * (rig.at("pelvis") - _mid)]
	for k in 2:
		var m := rig.limbs[k]
		_q0.append(Quaternion((rig.pose[m.c].basis * m.rc.inverse()).orthonormalized()))
		_p0.append(cb.inverse() * (rig.pose[m.c].origin - _shoulder(k)))
	for k in 2:
		var m := rig.limbs[2 + k]
		_q0.append(Quaternion((rig.pose[m.c].basis * m.rc.inverse()).orthonormalized()))
		_p0.append(rig.pose[m.c].origin)
	for q: int in [2, 3, 0, 1]:                 # 膝、肘朝哪边弯
		var m := rig.limbs[q]
		var a := rig.pose[m.a].origin
		var ax := (rig.pose[m.c].origin - a).normalized()
		var o := rig.pose[m.b].origin - a
		o -= ax * o.dot(ax)
		_p0.append(o.normalized() if o.length() > 0.01 else Vector3(0, -0.3, -1 if q > 1 else 1).normalized())

func _turned(b: String) -> Quaternion:
	var i: int = rig.ix[b]
	return Quaternion((rig.pose[i].basis * rig.rest[i].basis.inverse()).orthonormalized())

func _shoulder(k: int) -> Vector3:
	return rig.pose[rig.clavicle[k]] * rig.local[rig.limbs[k].a].origin

# ---------- 最终姿势 ----------

## 身体沿 f 躺平：front 为身体正面朝哪（绕 f 的角度，0 朝上，PI 朝下）
func _frame(f: Vector3, front: float) -> Basis:
	var z := -(Vector3.UP - f * f.dot(Vector3.UP)).normalized().rotated(f, front)
	return Basis(f.cross(z), f, z)

func _lie(f: Vector3, want: float) -> void:
	var r := _rng
	# 倒下时正面自然转到哪
	var fr := Quaternion(Vector3.UP, f) * Vector3.FORWARD if f.dot(Vector3.UP) > -0.99 else Vector3.UP
	var roll := Vector3.UP.signed_angle_to(fr, f)
	var a := absf(roll)
	var s := signf(roll) if a > 0.05 and a < 3.09 else (1.0 if r.randf() < 0.5 else -1.0)
	var pose := 0                               # 0 仰 1 俯 2 侧
	if a > 2.1:
		pose = 1
	elif a > 0.9:
		pose = 2 if r.randf() < 0.55 else (1 if a > 1.5 else 0)
	elif table == FOLD:
		pose = 2
	if table == BLAST and r.randf() < 0.4:
		pose = 1 - mini(pose, 1)
	elif pose != 2 and table != TRIP and r.randf() < 0.22:
		pose = 2
	var hip_roll: float = s * [r.randf_range(0.0, 0.35), PI - r.randf_range(0.0, 0.35), r.randf_range(1.15, 1.75)][pose]
	var chest_roll: float = hip_roll + r.randf_range(-0.30, 0.30)
	if pose == 2:                               # 侧躺时胸口往前或往后歪一点
		chest_roll = hip_roll + s * r.randf_range(-0.45, 0.45)
	# 头那边有墙就少往前送，甚至往回缩
	var h0 := _floor(Vector3.ZERO)
	var room := _wall(Vector3(0, h0 + 0.22, 0), f * 1.5)
	var shift := clampf(minf(want, room - 0.98), -0.46, 0.46)
	var back := _wall(Vector3(0, h0 + 0.22, 0), f * -0.6)
	shift = maxf(shift, minf(0.22 - back, 0.46))
	var at := f * shift
	var side := f.cross(Vector3.UP)
	at.y = maxf(_floor(at - f * 0.1), _floor(at + f * 0.12))
	_base = minf(at.y, h0)
	# 躯干贴着地面的坡度；台阶按最高的那一级
	var slope := -0.42
	for x: float in [0.28, 0.50, 0.78]:
		slope = maxf(slope, (_floor(at + f * x, at.y + 0.7) - at.y) / x)
	slope = minf(slope, 0.75)
	var y := (f + Vector3.UP * slope).normalized()
	var thick: float = [HIP, HIP + 0.01, 0.175][pose]
	var pb := _frame(y, hip_roll)
	var cb := _frame(y, chest_roll)
	cb = Basis(cb.x, r.randf_range(-0.04, 0.10) if pose == 2 else 0.0) * cb
	_p1.resize(9)
	_p1[0] = at + Vector3.UP * thick
	# 头：俯卧时脸扭向一边，其余往一边歪
	var turn := r.randf_range(0.35, 1.0) * (1.0 if r.randf() < 0.5 else -1.0)
	var hq := Quaternion(Vector3.UP, turn) * Quaternion(Vector3.RIGHT, r.randf_range(-0.10, 0.12))
	if pose == 1:
		turn = signf(turn) * r.randf_range(0.95, 1.2)
		hq = Quaternion(Vector3.UP, turn) * Quaternion(Vector3.RIGHT, 0.10)
	elif pose == 2:                             # 枕在地上：往贴地的那一侧歪
		hq = Quaternion(Vector3.BACK, 0.30 * signf(cb.x.y)) * Quaternion(Vector3.UP, r.randf_range(-0.3, 0.3)) * Quaternion(Vector3.RIGHT, -0.12)
	_q1 = [Quaternion(pb.orthonormalized()), Quaternion(cb.orthonormalized()), hq]
	_torso(_p1[0], _q1[0], _q1[1])
	var face := (-pb.z * Vector3(1, 0, 1)).normalized() if pose == 2 else Vector3.ZERO      # 侧躺时正面朝向的水平方向
	_low.resize(4)
	var wide := r.randi() % 4
	var bent := r.randi() % 4
	for k in 2:
		var q := 1.0 if k == 0 else -1.0
		var out := (cb.x * q * Vector3(1, 0, 1)).normalized() if pose != 2 else face
		var sh := _shoulder(k)
		var lower := cb.x.y * q < 0.0           # 侧躺时压在下面的那只手
		var o: Vector2                            # 沿头的方向、往外
		var lift := 0.035
		var style := (wide + k * (1 + r.randi() % 2)) % 4
		if pose == 2:
			o = [Vector2(0.30, 0.34), Vector2(-0.05, 0.46), Vector2(0.18, 0.42), Vector2(-0.20, 0.34)][style] if lower else [Vector2(-0.15, 0.38), Vector2(-0.38, 0.12), Vector2(0.10, 0.40), Vector2(-0.30, 0.28)][style]
		elif pose == 0:
			o = [Vector2(0.22, 0.40), Vector2(-0.40, 0.20), Vector2(-0.12, 0.45), Vector2(0.42, 0.18)][style]
			if style == 1 and r.randf() < 0.45 and table != BLAST:
				o = Vector2(-0.36, -0.14)            # 手搭在肚子上
				lift = 0.26
		else:
			o = [Vector2(0.30, 0.26), Vector2(-0.42, 0.14), Vector2(0.10, 0.40), Vector2(0.46, 0.10)][style]
			if table == TRIP and k == wide % 2:
				o = Vector2(0.47, 0.08)
		var p := sh + f * (o.x + r.randf_range(-0.05, 0.05)) + out * (o.y + r.randf_range(-0.04, 0.04))
		p = _reach(sh, p, ARM)
		_low[k] = _floor(p, sh.y + 0.45) + 0.035
		p.y = _low[k] + lift - 0.035
		if p.y < sh.y - 0.35:                    # 悬在边上：垂下去
			p.y = sh.y - 0.35
		p = sh + (p - sh).limit_length(ARM)
		var fix := _clear(k, sh, p, (out * 0.8 - f * 0.6 + Vector3.UP * 0.25) if o.x > -0.3 else (out + Vector3.UP * 0.12), out)
		p = fix[0]
		_p1[7 + k] = fix[1]
		_p1[1 + k] = p - sh
		var up := Vector3.UP if pose == 0 and lift < 0.1 else Vector3.DOWN
		_q1.append(Quaternion(rig.hand_turn(k, ((p - sh) * Vector3(1, 0.3, 1)).normalized() + out * 0.2, up + out * -0.25).orthonormalized()))
	for k in 2:
		var q := 1.0 if k == 0 else -1.0
		var out := (pb.x * q * Vector3(1, 0, 1)).normalized() if pose != 2 else face
		var hip := _p1[0] + pb.x * 0.112 * q
		var style := (bent + k * (1 + r.randi() % 3)) % 4
		var o: Vector2
		var pole := out + Vector3.UP * 0.15
		var lift := 0.045
		if pose == 2:
			o = [Vector2(0.52, 0.10), Vector2(0.70, 0.12), Vector2(0.40, 0.20), Vector2(0.78, 0.0)][style]
			lift = 0.045 if pb.x.y * q < 0.0 else 0.10
		else:
			o = [Vector2(0.83, 0.05), Vector2(0.58, 0.05), Vector2(0.80, 0.20), Vector2(0.45, -0.04)][style]
			if table == DROP and style in [0, 2]:       # 塌下去的人腿是蜷着的
				o = Vector2(0.50, 0.12)
			if pose == 0 and style == 3 and table != BLAST:
				pole = Vector3.UP + out * 0.5               # 一条腿支着
		var p := hip - f * (o.x + r.randf_range(-0.04, 0.04)) + out * (o.y + r.randf_range(-0.03, 0.05))
		p = _reach(hip, p, LEGS, 0.22)
		_low[2 + k] = _floor(p, hip.y + 0.45) + 0.05
		p.y = _low[2 + k] + lift - 0.05 + 0.02
		if p.y < hip.y - 0.55:
			p.y = hip.y - 0.55
		p = hip + (p - hip).limit_length(LEGS)
		var fix := _clear(2 + k, hip, p, pole.normalized(), out)
		p = fix[0]
		pole = fix[1]
		_p1[3 + k] = p
		_p1[5 + k] = pole.normalized()
		var fb := pb
		if pole.y > 0.6 and pose == 0:
			fb = Basis(Vector3.UP.cross(f), Vector3.UP, f) * Basis(Vector3.UP, -q * 0.3)     # 脚掌踩着地
			_p1[3 + k].y += 0.02
		elif pose == 1:
			fb = pb * Basis(Vector3.UP, -q * r.randf_range(0.2, 0.9)) * Basis(Vector3.RIGHT, -1.15)
		elif pose == 0:
			fb = pb * Basis(Vector3.UP, -q * r.randf_range(0.5, 1.1)) * Basis(Vector3.RIGHT, -0.55)
		else:
			fb = pb * Basis(Vector3.RIGHT, -0.6)
		_q1.append(Quaternion(fb.orthonormalized()))

## 靠墙坐着：f 指向墙，w 为墙有多远
func _sit(f: Vector3, w: float) -> void:
	var r := _rng
	var at := f * clampf(w - 0.27, -0.2, 0.46)
	at.y = _floor(at)
	_base = at.y
	var fwd := -f
	var tilt := r.randf_range(0.14, 0.26)                 # 上身往后靠多少
	var sag := r.randf_range(-0.22, 0.22)                 # 往一边歪
	var base := Basis(fwd.cross(Vector3.UP), Vector3.UP, f)
	_p1.resize(9)
	_p1[0] = at + Vector3.UP * 0.15
	var cb := Basis(f, sag) * Basis(base.x, tilt) * base
	var pb := Basis(f, sag * 0.4) * Basis(base.x, tilt + 0.25) * base
	_q1 = [Quaternion(pb.orthonormalized()), Quaternion(cb.orthonormalized()),
		Quaternion(Vector3.UP, r.randf_range(-0.5, 0.5)) * Quaternion(Vector3.RIGHT, -r.randf_range(0.45, 0.7)) * Quaternion(Vector3.BACK, -sag * 1.4)]
	_torso(_p1[0], _q1[0], _q1[1])
	_low.resize(4)
	var up_leg := r.randi() % 3
	for k in 2:
		var q := 1.0 if k == 0 else -1.0
		var out := base.x * q
		var sh := _shoulder(k)
		var p := sh + out * r.randf_range(0.10, 0.22) + fwd * r.randf_range(0.02, 0.28)
		_low[k] = _floor(p) + 0.035
		p.y = maxf(_low[k], sh.y - 0.48)
		p = sh + (p - sh).limit_length(ARM)
		var fix := _clear(k, sh, p, (out * 0.9 - f * 0.25).normalized(), out)
		p = fix[0]
		_p1[7 + k] = fix[1]
		_p1[1 + k] = p - sh
		_q1.append(Quaternion(rig.hand_turn(k, (fwd * 0.8 + out * 0.5 + Vector3.DOWN * 0.25).normalized(), Vector3.UP if r.randf() < 0.5 else -out).orthonormalized()))
	for k in 2:
		var q := 1.0 if k == 0 else -1.0
		var out := base.x * q
		var hip := _p1[0] + out * 0.11
		var knee := k == up_leg
		var p := _reach(hip, hip + fwd * (r.randf_range(0.42, 0.55) if knee else r.randf_range(0.76, 0.84)) + out * r.randf_range(0.02, 0.2), LEGS)
		_low[2 + k] = _floor(p) + 0.05
		p.y = maxf(_low[2 + k] + (0.03 if knee else 0.01), hip.y - 0.6)
		var fix := _clear(2 + k, hip, hip + (p - hip).limit_length(LEGS), Vector3.UP + out * (0.35 if knee else 0.7), out)
		_p1[3 + k] = fix[0]
		_p1[5 + k] = fix[1]
		_q1.append(Quaternion((base * Basis(Vector3.UP, -q * r.randf_range(0.1, 0.5)) * Basis(Vector3.RIGHT, 0.0 if knee else 0.95)).orthonormalized()))

## 从 a 伸到 p：不超过 most，碰到墙就收回来
func _reach(a: Vector3, p: Vector3, most: float, gap := 0.12) -> Vector3:
	var to := (p - a) * Vector3(1, 0, 1)
	to = to.limit_length(most * 0.98)
	var b := Vector3(a.x, a.y + 0.08, a.z)
	var n := to.normalized()
	var h := _wall(b, to + n * gap)
	if h < to.length() + gap:
		to = n * maxf(h - gap, 0.02)
	return a + to

## 手脚与肘膝都不能卡在实体里：先换弯曲的方向，都不行就把手脚往回收
func _clear(k: int, root: Vector3, end: Vector3, pole: Vector3, out: Vector3) -> Array:
	if _space == null:
		return [end, pole]
	var m := rig.limbs[k]
	var alts := [pole, pole + Vector3.UP, Vector3.UP + out * 0.3, Vector3.UP - out * 0.4, -pole + Vector3.UP * 0.6, -pole, out.cross(Vector3.UP) + Vector3.UP * 0.2, Vector3.UP.cross(out) + Vector3.UP * 0.2]
	for n in 5:
		var to := end - root
		var d := clampf(to.length(), 0.05, m.l1 + m.l2 - 0.002)
		var ax := to.normalized()
		if n == 4 or not _solid(end):
			var x := (m.l1 * m.l1 - m.l2 * m.l2 + d * d) / (2.0 * d)
			var h := sqrt(maxf(m.l1 * m.l1 - x * x, 0.0))
			for a: Vector3 in alts:
				var side := (a - ax * a.dot(ax)).normalized()
				var mid := root + ax * x + side * h
				if not _solid(mid) and not _solid(mid.lerp(end, 0.5)) and not _solid(mid.lerp(root, 0.4)):
					return [end, side]
		end = Vector3(lerpf(end.x, root.x, 0.28), end.y, lerpf(end.z, root.z, 0.28))
		end.y = maxf(end.y, _floor(end, root.y + 0.4) + 0.06)
	return [end, Vector3.UP]

func _solid(p: Vector3) -> bool:
	_pt.position = _to_world * p
	rays += 1
	return not _space.intersect_point(_pt, 1).is_empty()

# ---------- 每帧 ----------

func _torso(hips: Vector3, p: Quaternion, c: Quaternion) -> void:
	var rp := Basis(p)
	rig.put("pelvis", Transform3D(rp * rig.rest[rig.ix["pelvis"]].basis, hips + rp * (rig.at("pelvis") - _mid)))
	rig.face("spine_01", Basis(p.slerp(c, 0.35)))
	rig.face("spine_02", Basis(p.slerp(c, 0.70)))
	var rc := Basis(c)
	rig.face("spine_03", rc)
	rig.face("clavicle_r", rc)
	rig.face("clavicle_l", rc)

var _k: PackedFloat32Array = []

## 单调三次插值：经过每一行、不冲过头
func _sample(t: float) -> void:
	var n := table.size()
	var i := 0
	while i < n - 2 and t > table[i + 1][0]:
		i += 1
	var a: Array = table[i]
	var b: Array = table[i + 1]
	var h: float = b[0] - a[0]
	var x := clampf((t - a[0]) / h, 0.0, 1.0)
	var x2 := x * x
	var x3 := x2 * x
	_k.resize(13)
	for j in range(1, 13):
		var s: float = (b[j] - a[j]) / h
		var m0 := 0.0
		var m1 := 0.0
		if i > 0:
			var q: float = (a[j] - table[i - 1][j]) / (a[0] - table[i - 1][0])
			m0 = 2.0 * q * s / (q + s) if q * s > 0.0 else 0.0
		if i < n - 2:
			var q: float = (table[i + 2][j] - b[j]) / (table[i + 2][0] - b[0])
			m1 = 2.0 * q * s / (q + s) if q * s > 0.0 else 0.0
		_k[j] = a[j] * (2 * x3 - 3 * x2 + 1) + m0 * h * (x3 - 2 * x2 + x) + b[j] * (3 * x2 - 2 * x3) + m1 * h * (x3 - x2)

func step(t: float) -> void:
	if done:
		return
	done = t >= LEN
	_sample(t)
	var k := _k
	var pq := _q0[0].slerp(_q1[0], k[1])
	var cq := _q0[1].slerp(_q1[1], k[2])
	cq = (Quaternion((cq * Vector3.RIGHT).normalized(), -k[10]) * cq).normalized()
	pq = (Quaternion((pq * Vector3.RIGHT).normalized(), -k[10] * 0.35) * pq).normalized()
	var hips := _p0[0].lerp(_p1[0], k[5])
	hips.y = lerpf(_p1[0].y, _p0[0].y, k[4])
	_torso(hips, pq, cq)
	var hq := cq * _q0[2].slerp(_q1[2], k[3])
	if k[11] != 0.0:
		hq = Quaternion(_snap, k[11]) * hq
	rig.face("neck_01", Basis(cq.slerp(hq.normalized(), 0.5)))
	rig.face("head", Basis(hq.normalized()))
	for i in 2:
		var m := rig.limbs[2 + i]
		var hip := rig.pose[rig.par[m.a]] * rig.local[m.a].origin
		var p := _p0[3 + i].lerp(_p1[3 + i], k[6])
		p.y = maxf(p.y + k[7] * (1.0 if i == 0 else 0.7), _low[2 + i] - 0.03)
		var pole := _p0[5 + i].slerp(_p1[5 + i], clampf(k[6], 0, 1)) if _p0[5 + i].dot(_p1[5 + i]) > -0.98 else _p1[5 + i]
		var end := rig.limb(2 + i, hip, p, pole)
		var sink := _base + 0.06 - rig.pose[m.b].origin.y
		if sink > 0.0 and t < 1.2:              # 跪下时膝盖不穿地：往外、往上撇
			end = rig.limb(2 + i, hip, p, pole + Vector3(0.25 if i == 0 else -0.25, sink * 8.0, 0))
		rig.set_pose(m.c, Transform3D(Basis(_q0[5 + i].slerp(_q1[5 + i], clampf(k[6], 0, 1))) * m.rc, end))
	var belly := hips + cq * Vector3(0, 0.16, -0.20)
	for i in 2:
		var sh := _shoulder(i)
		var o := (cq * _p0[1 + i]).lerp(_p1[1 + i], k[8]) + Vector3.UP * k[9] * (1.0 if i == 0 else 0.75)
		if k[12] > 0.0:
			o = o.lerp(belly + cq * Vector3(0.05 if i == 0 else -0.05, 0, 0) - sh, k[12])
		var p := sh + o.limit_length(ARM + 0.015)
		p.y = maxf(p.y, _low[i] - 0.02)
		var w := clampf(k[8], 0, 1)
		rig.arm(i, sh, sh + (p - sh).limit_length(ARM + 0.015), Basis(_q0[3 + i].slerp(_q1[3 + i], w)), _p0[7 + i].lerp(_p1[7 + i], w) + Vector3(0, 0.01, 0))
