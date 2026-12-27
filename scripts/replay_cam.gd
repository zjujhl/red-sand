class_name ReplayCam
extends RefCounted
## 给一段录像挑镜头。规矩只有一条：镜头不许进墙，也不许隔着墙拍。
## 先跟在开枪的人身后（像自拍杆一样，后面有墙就贴近），临开枪切到倒下那人附近一处看得清两个人的地方；
## 找不到这样的地方就一直跟着。

const SOLID := 1 | 16
const BODY := 0.24               # 镜头当成这么大的球，四周留这点空
const ARMS := [Vector3(0.6, 0.22, 2.1), Vector3(-0.6, 0.22, 2.1), Vector3(0.45, 0.62, 1.5), Vector3(-0.45, 0.62, 1.5), Vector3(0.0, 0.5, 1.7)]      # 跟拍的几种站法：右肩、左肩、高一点近一点、正后方
const HIDE := 0.85               # 贴得比这还近就不画他，等于从他眼里看
const CUT := 26                  # 开枪前多久切镜头
const STAY := 80                 # 切过去之后这一处要一直看得见他这么久

var w: World3D
var snaps: Array = []            # [时刻, 所有角色]
var by := 0
var who := 0
var at := 0                      # 这一击的时刻
var from := 0
var to := 0
var fixed := Vector3.INF         # 切过去的机位；INF 是没找到
var tried := 0
var arm: Vector3 = ARMS[0]       # 这一段用哪种站法
var _arm: Array[float] = []      # 每 2 帧一个：自拍杆最长能伸多少
var _yaw: Array[float] = []
var _shape := SphereShape3D.new()

func _init(world: World3D, clip: Dictionary, list: Array) -> void:
	w = world
	snaps = list
	by = clip.by
	who = clip.who
	at = clip.at
	from = clip.from
	to = clip.to
	_shape.radius = BODY
	var most := -1.0
	var pick: Vector3 = ARMS[0]
	for o: Vector3 in ARMS:                  # 哪一边宽敞就站哪一边
		arm = o
		_track()
		var s := 0.0
		for k in _arm:
			s += minf(o.length() * k, 1.6)
		if s > most * 1.08:
			most = s
			pick = o
	arm = pick
	_track()
	fixed = _find()

# ---------- 录像里的人 ----------

func _span(t: float) -> Array:
	var lo := 0
	var hi := snaps.size() - 1
	while hi - lo > 1:
		var m := (lo + hi) / 2
		if snaps[m][0] <= t:
			lo = m
		else:
			hi = m
	var a: Array = snaps[lo]
	var b: Array = snaps[hi]
	return [a[1], b[1], clampf((t - a[0]) / maxf(b[0] - a[0], 1.0), 0.0, 1.0)]

func pos(cid: int, t: float) -> Vector3:
	var s := _span(t)
	if cid >= s[0].size() or cid >= s[1].size():
		return Vector3.INF
	var a: Vector3 = s[0][cid][4]
	var b: Vector3 = s[1][cid][4]
	return a.lerp(b, s[2]) if a.distance_to(b) < 4.0 else a

func head(cid: int, t: float) -> Vector3:
	var s := _span(t)
	return pos(cid, t) + Vector3.UP * lerpf(1.58, 1.08, s[0][cid][8] if cid < s[0].size() else 0.0)

func yaw(cid: int, t: float) -> float:
	var s := _span(t)
	return lerp_angle(s[0][cid][6], s[1][cid][6], s[2])

func alive(cid: int, t: float) -> bool:
	var s := _span(t)
	return cid < s[0].size() and s[0][cid][0] & 1

# ---------- 空间 ----------

func clear(a: Vector3, b: Vector3) -> bool:
	return w.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, SOLID)).is_empty()

## 从 a 往 b 推这个球，能走几成
func reach(a: Vector3, b: Vector3) -> float:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	q.collision_mask = SOLID
	q.transform.origin = a
	if not w.direct_space_state.intersect_shape(q, 1).is_empty():
		return 0.0
	q.motion = b - a
	return w.direct_space_state.cast_motion(q)[0]

func free_at(p: Vector3) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	q.collision_mask = SOLID
	q.transform.origin = p
	return w.direct_space_state.intersect_shape(q, 1).is_empty()

# ---------- 跟拍 ----------

func _track() -> void:
	_arm.clear()
	_yaw.clear()
	var n := (to - from) / 2 + 1
	var raw: Array[float] = []
	var y := yaw(by, from)
	for i in n:
		var t := from + i * 2.0
		if not alive(by, t) and i > 0:                # 他自己也倒了：镜头停在原处
			_yaw.append(y)
			raw.append(raw[-1])
			continue
		y = lerp_angle(y, yaw(by, minf(t + 10.0, to)), 0.14)
		_yaw.append(y)
		var h := head(by, t)
		raw.append(reach(h, h + _offset(y)))
	# 前后一小段里取最短的，再平均：不会突然贴近，也永远不会比那一刻能伸的更长
	var low: Array[float] = []
	for i in n:
		var m := 1.0
		for j in range(maxi(0, i - 10), mini(n, i + 11)):
			m = minf(m, raw[j])
		low.append(m)
	for i in n:
		var s := 0.0
		var c := 0
		for j in range(maxi(0, i - 10), mini(n, i + 11)):
			s += low[j]
			c += 1
		_arm.append(minf(s / c, raw[i]))

func _offset(y: float) -> Vector3:
	var b := Basis(Vector3.UP, y)
	return b * arm

## 跟拍时镜头在哪：[位置, 朝哪看, 要不要藏起他]
func chase(t: float) -> Array:
	var i := clampi(int((t - from) / 2.0), 0, _arm.size() - 1)
	var j := mini(i + 1, _arm.size() - 1)
	var f := clampf((t - from) / 2.0 - i, 0.0, 1.0)
	var y := lerp_angle(_yaw[i], _yaw[j], f)
	var h := head(by, t)
	var o := _offset(y)
	var k := minf(lerpf(_arm[i], _arm[j], f), reach(h, h + o))        # 真到了那一刻再量一次
	var p := h + o * k
	var look := h + Basis(Vector3.UP, y) * Vector3(arm.x * k, 0.0, -14.0)
	var v := head(who, minf(t, at)) if alive(who, minf(t, at - 1.0)) else Vector3.INF
	if v != Vector3.INF and t > at - 90 and (v - p).normalized().dot((look - p).normalized()) > 0.8:
		look = look.lerp(p + (v - p).normalized() * 14.0, clampf((t - at + 90) / 60.0, 0.0, 1.0) * 0.5)
	return [p, look, o.length() * k < HIDE]

# ---------- 切过去的那一处 ----------

func _find() -> Vector3:
	var v := head(who, at - 1)
	var a := head(by, at - 1)
	if v == Vector3.INF or a == Vector3.INF:
		return Vector3.INF
	var down := pos(who, minf(at + 40, to))
	var line := a - v
	line.y = 0.0
	line = line.normalized() if line.length() > 0.5 else Vector3.FORWARD
	var best := Vector3.INF
	var bs := 0.0
	var gap := v.distance_to(a)
	for r: float in [2.2, 3.2, 4.6]:
		for deg: float in range(0, 360, 20):
			for up: float in [-0.5, 0.15, 1.1]:
				var d := line.rotated(Vector3.UP, deg_to_rad(deg))
				var p := v + d * r + Vector3.UP * up
				var s := _score(p, v, a, down, gap)
				if s > bs:
					bs = s
					best = p
	return best

func _score(p: Vector3, v: Vector3, a: Vector3, down: Vector3, gap: float) -> float:
	tried += 1
	if not clear(v, p) or not free_at(p) or reach(v, p) < 0.99:
		return 0.0
	for t: float in [at - CUT, at - CUT / 2.0, at - 1.0]:          # 倒下之前一直看得见他
		if not clear(p, head(who, maxf(t, from)) - Vector3.UP * 0.3):
			return 0.0
	for t: float in range(at, mini(at + STAY, to), 16):             # 倒下之后也是
		if not clear(p, pos(who, t) + Vector3.UP * 0.35):
			return 0.0
	for t: float in [at - CUT, at - 1.0, at + 30.0, at + 60.0]:     # 别贴在谁脸上
		for c in snaps[0][1].size():
			if alive(c, minf(t, to)) and Vector2(p.x, p.z).distance_to(Vector2(pos(c, minf(t, to)).x, pos(c, minf(t, to)).z)) < 1.0:
				return 0.0
	var s := 10.0
	var dv := (v - p).normalized()
	var da := (a - p).normalized()
	if clear(p, a) and clear(p, head(by, at - CUT)):                 # 两个人都在画面里最好
		var deg := rad_to_deg(dv.angle_to(da))
		if deg < 62.0:
			s += 14.0 - absf(deg - 24.0) * 0.12
		s += 2.0 if p.distance_to(a) > 2.0 else -4.0
	s += 3.0 - absf(p.distance_to(v) - 3.2)                          # 远近合适
	s += 1.5 if clear(p, p + dv * 9.0) else 0.0                      # 他身后别马上是墙
	var side := dv.cross(Vector3.UP).normalized()                      # 眼前别横着箱子、栏杆挡掉半个画面
	var over := side.cross(dv)
	for o: Vector2 in [Vector2(0, -0.42), Vector2(-0.5, -0.3), Vector2(0.5, -0.3), Vector2(-0.6, 0.05), Vector2(0.6, 0.05)]:
		var d := (dv + side * o.x + over * o.y).normalized()
		if not clear(p, p + d * (1.3 if o.y > -0.4 else 1.0)):
			s -= 3.0
	if gap < 6.0:
		s += 2.0 * clampf(p.distance_to(a) / gap, 0.0, 1.5)
	return s

## 切过去以后朝哪看
func look_at(t: float) -> Vector3:
	var v := head(who, minf(t, at)) - Vector3.UP * 0.35
	if t > at:
		v = v.lerp(pos(who, minf(t, to)) + Vector3.UP * 0.45, clampf((t - at) / 40.0, 0.0, 1.0) * 0.8)
	var a := head(by, minf(t, to))
	var dv := (v - fixed).normalized()
	var da := (a - fixed).normalized()
	var ang := dv.angle_to(da)
	if ang < deg_to_rad(62.0):
		dv = dv.slerp(da, 0.38 * (1.0 - clampf((t - at) / 50.0, 0.0, 1.0) * 0.6)) if ang > 0.01 else dv
	return fixed + dv * 6.0

func cutting(t: float) -> bool:
	return fixed != Vector3.INF and t >= at - CUT

## 这一刻的镜头：[位置, 朝哪看, 要不要藏起开枪的人, 视野]
func shot(t: float) -> Array:
	if cutting(t):
		return [fixed, look_at(t), false, lerpf(64.0, 54.0, clampf((t - at + CUT) / 110.0, 0.0, 1.0))]
	var c := chase(t)
	return [c[0], c[1], c[2], 66.0]

## 放多快：这一击前后放慢
func speed(t: float) -> float:
	if t > at - 12 and t < at + 26:
		return 0.28
	if t >= at + 26:
		return lerpf(0.28, 1.0, clampf((t - at - 26) / 20.0, 0.0, 1.0))
	return 1.0
