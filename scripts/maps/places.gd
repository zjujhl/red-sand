class_name Places
extends RefCounted
## 大镇子的五处要地：电台、军火库、俘虏营、配电房、指挥部。
## 每处分三份：一直在的、平时的（p.on）、做完以后的（p.off），后两份换着显示。碰撞只有一份，不随样子变。
## 尺寸以正中那件东西为准：局部 x 是长边，+z 是正面。

const IRON := Color(0.20, 0.17, 0.15, 0.7)
const STEEL := Color(0.34, 0.36, 0.37, 0.35)
const RED := Color(0.52, 0.06, 0.04, 0.35)
const WHITE := Color(0.70, 0.69, 0.65, 0.35)
const OLIVE := Color(0.17, 0.19, 0.11)
const SOOT := Color(0.050, 0.044, 0.040, 0.75)
const FLAG := [Color(0.10, 0.16, 0.10), Color(0.60, 0.42, 0.13)]      # 敌军的旗：墨绿底，当中一道土黄
const CONCRETE := Color(0.42, 0.40, 0.37, 0.0)
const CLIP := 16                    # 只挡人，不挡子弹和视线


static func build(m: GameMap) -> void:
	for p: Dictionary in m.places:
		var c: Vector2 = p.core.get_center()
		var o := m._c(c.x / GameMap.CELL, c.y / GameMap.CELL)
		var b := Basis(Vector3.UP, p.yaw)
		p.on = Node3D.new()
		p.off = Node3D.new()
		p.off.visible = false
		m.add_child(p.on)
		m.add_child(p.off)
		match p.k:
			"radio": _radio(m, p, o, b)
			"armory": _armory(m, p, o, b)
			"jail": _jail(m, p, o, b)
			"power": _power(m, p, o, b)
			"hq": _hq(m, p, o, b)


static func off(m: GameMap, k: String) -> void:
	for p: Dictionary in m.places:
		if p.k == k:
			p.on.visible = false
			p.off.visible = true


static func reset(m: GameMap) -> void:
	for p: Dictionary in m.places:
		p.on.visible = true
		p.off.visible = false


# ───────────────────────── 小工具 ─────────────────────────

## draw 里画的东西单独成网格，挂在 to 下面
static func _into(m: GameMap, to: Node3D, draw: Callable) -> void:
	var all := m._batch
	m._batch = MeshKit.Batch.new()
	m._batch.lean = true
	m._batch._mats = all._mats
	m._batch.uv_keys = all.uv_keys
	m._batch.nodes = all.nodes              # 小物件照样按画质、距离隐藏
	draw.call()
	m._batch.flush(to)
	m._batch = all


## 挡人的一整块：里头的空隙不让进
static func _clip(m: GameMap, o: Vector3, b: Basis, size: Vector3) -> void:
	m._col_box(m._body("metal", CLIP), o + Vector3.UP * size.y * 0.5, m._abs_size(b, size))


## o、b 局部坐标里的一块实心
static func _solid(m: GameMap, mat: String, o: Vector3, b: Basis, at: Vector3, size: Vector3) -> void:
	m._prop_col(mat, o + b * at, m._abs_size(b, size))


static func _lamp(to: Node3D, p: Vector3, col: Color, energy: float, reach: float, own := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = p
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.2
	l.distance_fade_enabled = true
	l.distance_fade_begin = 55.0
	if own:
		l.set_meta("own_power", true)
	to.add_child(l)
	return l


## 朝下照的探照灯，带灯罩
static func _flood(m: GameMap, to: Node3D, p: Vector3, look: Vector3, energy: float) -> void:
	var l := SpotLight3D.new()
	to.add_child(l)
	l.look_at_from_position(p, look)
	l.light_color = Color(1.0, 0.90, 0.72)
	l.light_energy = energy
	l.spot_range = 20.0
	l.spot_angle = 48.0
	l.spot_attenuation = 1.0
	l.distance_fade_enabled = true
	l.distance_fade_begin = 60.0
	var b := l.basis
	m._part("metal", p, b, Vector3(0, 0, 0.10), Vector3(0.42, 0.32, 0.18), IRON, 0.03)
	m._part("glow", p, b, Vector3(0, 0, 0.0), Vector3(0.34, 0.24, 0.03), Color(1.0, 0.92, 0.78) * 0.9)


## n 个面片，位置全由着色器按时间算
static func _quads(to: Node3D, p: Vector3, shader: String, n: int, box: AABB, params := {}) -> void:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 2.0
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/%s.gdshader" % shader)
	for k: String in params:
		mat.set_shader_parameter(k, params[k])
	q.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = n
	for i in n:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_custom_data(i, Color(fmod(i * 0.37, 1.0) * 9.0, 1.0, 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = p
	mi.custom_aabb = box
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(mi)


static func _smoke(m: GameMap, to: Node3D, p: Vector3, high: float, size: float, tint := Vector3(0.05, 0.047, 0.045), hot := Vector3.ZERO) -> void:
	_quads(to, p, "plume", 16, AABB(Vector3(-4, -2, -4), Vector3(14, high + 6, 12)), {noise_tex = m._noise_tex, high = high, size = size, tint = tint, hot = hot})


## 一小堆火：几条火舌和一盏自己的灯
static func _fire(m: GameMap, to: Node3D, p: Vector3, s: float) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.6)
	q.center_offset = Vector3(0, 0.75, 0)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/fire.gdshader")
	mat.set_shader_parameter("noise_tex", m._noise_tex)
	q.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = 5
	for i in 5:
		var a := i * 2.4
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * s * (0.7 + 0.12 * (i * 3 % 5))), Vector3(cos(a), 0, sin(a)) * 0.35 * s))
		mm.set_instance_custom_data(i, Color(i * 1.73 + 0.4, 0.75 + 0.05 * i, 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = p
	mi.custom_aabb = AABB(Vector3(-1, -0.5, -1) * 2.0 * s, Vector3(2, 2, 2) * 2.0 * s)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(mi)
	_lamp(to, p + Vector3.UP * 0.9, Color(1.0, 0.46, 0.14), 1.6 * s, 7.0, true)


static func _beacon(to: Node3D, p: Vector3, size: float, col := Vector3(1.0, 0.06, 0.03), steady := 0.0) -> void:
	_quads(to, p, "beacon", 1, AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0), {size = size, col = col, steady = steady})
	if steady > 0.0:                    # 常亮的是探照灯，用的是镇上的电
		to.get_child(-1).set_meta("mains", true)


## 熏黑的一片地，里头还有余烬
static func _scorch(m: GameMap, to: Node3D, o: Vector3, r: float, ember: float) -> void:
	var q := PlaneMesh.new()
	q.size = Vector2.ONE * r * 2.0
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/scorch.gdshader")
	mat.set_shader_parameter("noise_tex", m._noise_tex)
	q.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = 2
	for i in 2:
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, i * 1.3).scaled_local(Vector3.ONE * (1.0 - i * 0.35)), Vector3(i * 0.4, 0.02 + i * 0.01, 0)))
		mm.set_instance_custom_data(i, Color(0.31 + i * 0.4, 1.35, ember * i, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = o
	to.add_child(mi)


## 蛇腹形铁丝网，从 a 到 b
static func _coil(m: GameMap, a: Vector3, b: Vector3, r := 0.26) -> void:
	var d := b - a
	var x := d.normalized()
	var y := Vector3.UP
	var z := x.cross(y)
	var turns := maxi(2, roundi(d.length() / 0.30))
	var prev := a + y * r
	m._batch.lod = MeshKit.Batch.DETAIL
	for i in range(1, turns * 8 + 1):
		var t := float(i) / (turns * 8)
		var q := a + d * t + (y * cos(t * turns * TAU) + z * sin(t * turns * TAU)) * r
		var e := q - prev
		m._batch.box("metal", (prev + q) * 0.5, Vector3(0.016, 0.016, snappedf(e.length(), 0.02) + 0.01), Color(0.42, 0.42, 0.43, 0.3), 0.0, Basis.looking_at(e))
		prev = q
	m._batch.lod = MeshKit.Batch.SOLID


## 四条腿的桁架，画在 xf 里：从 y0 到 y1，半宽按总高 h 从 w0 收到 w1。红白相间
static func _lattice(m: GameMap, xf: Transform3D, y0: float, y1: float, h: float, w0: float, w1: float, step: float, paint: Array) -> void:
	var at := func(k: int, y: float) -> Vector3:
		var w := lerpf(w0, w1, y / h)
		return xf * Vector3(w if k % 4 in [0, 3] else -w, y, w if k % 4 in [0, 1] else -w)
	var n := maxi(1, roundi((y1 - y0) / step))
	for i in n:
		var a := lerpf(y0, y1, float(i) / n)
		var b := lerpf(y0, y1, float(i + 1) / n)
		var col: Color = paint[int((a + b) * 0.5 / 3.2) % paint.size()]
		for k in 4:
			m._strut("metal", at.call(k, a), at.call(k, b), 0.065, col)
			m._strut("metal", at.call(k, b), at.call(k + 1, b), 0.035, col)
			m._strut("metal", at.call(k, a), at.call(k + 1, b), 0.028, col)
			m._strut("metal", at.call(k + 1, a), at.call(k, b), 0.028, col)


## 朝 xf 的 +z 开口的抛物面天线
static func _dish(m: GameMap, p: Vector3, b: Basis, r: float, col := WHITE) -> void:
	var l := PackedVector2Array()
	for i in 7:
		l.append(Vector2(r * i / 6.0, 0.28 * r * pow(i / 6.0, 2.0)))
	for i in 7:
		l.append(Vector2(r * (6 - i) / 6.0, 0.28 * r * pow((6 - i) / 6.0, 2.0) - 0.03))
	var up := b * Basis(Vector3.RIGHT, PI / 2)
	m._batch.add("metal", MeshKit.lathe(l, 20), Transform3D(up, p), col)
	m._strut("metal", p, p + b.z * r * 0.75, 0.02, IRON)
	m._part("metal", p, b, Vector3(0, 0, r * 0.78), Vector3(0.12, 0.12, 0.16), IRON, 0.02)


# ───────────────────────── 电台 ─────────────────────────

const MAST := 25.0

static func _radio(m: GameMap, p: Dictionary, o: Vector3, b: Basis) -> void:
	_clip(m, o, b, Vector3(3.8, 4.0, 3.8))
	_solid(m, "stone", o, b, Vector3(0, 0.45, 0), Vector3(3.7, 0.9, 3.7))
	_solid(m, "metal", o, b, Vector3(-0.55, 1.75, 1.15), Vector3(1.5, 1.7, 0.75))
	m._part("plaster", o, b, Vector3(0, 0.42, 0), Vector3(3.7, 0.84, 3.7), CONCRETE, 0.05)
	m._part("plaster", o, b, Vector3(0, 0.87, 0), Vector3(3.82, 0.10, 3.82), CONCRETE * 0.85, 0.03)
	for sx: float in [-1.45, 1.45]:
		for sz: float in [-1.45, 1.45]:
			m._part("plaster", o, b, Vector3(sx, 1.0, sz), Vector3(0.62, 0.26, 0.62), CONCRETE * 0.9, 0.03)
	# 设备柜，正对动手的地方
	for i in 2:
		m._part("paint", o, b, Vector3(-0.92 + i * 0.75, 1.75, 1.13), Vector3(0.72, 1.62, 0.66), Color(0.20, 0.25, 0.22) * (1.0 + i * 0.15), 0.02)
		m._part("metal", o, b, Vector3(-0.92 + i * 0.75, 2.15, 1.47), Vector3(0.56, 0.44, 0.02), Color(0.05, 0.05, 0.05, 0.1))
		for j in 5:
			m._part("metal", o, b, Vector3(-0.92 + i * 0.75, 1.15 + j * 0.07, 1.47), Vector3(0.5, 0.02, 0.02), IRON)
	m._part("metal", o, b, Vector3(-0.55, 2.62, 1.13), Vector3(1.66, 0.06, 0.86), STEEL, 0.01, Basis(Vector3.RIGHT, 0.08))
	_into(m, p.on, func() -> void:
		var xf := Transform3D(b, o + Vector3.UP * 1.1)
		_lattice(m, xf, 0.0, MAST, MAST, 1.45, 0.32, 1.9, [RED, WHITE])
		m._part("metal", o, b, Vector3(0, 20.4, 0), Vector3(1.9, 0.08, 1.9), IRON)
		for k in 4:                               # 工作台的护栏
			var d := Basis(Vector3.UP, k * PI / 2)
			m._strut("metal", o + b * (d * Vector3(-0.95, 21.4, 0.95)), o + b * (d * Vector3(0.95, 21.4, 0.95)), 0.025, IRON)
			m._strut("metal", o + b * (d * Vector3(0.95, 20.4, 0.95)), o + b * (d * Vector3(0.95, 21.4, 0.95)), 0.025, IRON)
		m._strut("metal", o + Vector3.UP * 26.0, o + Vector3.UP * 31.0, 0.05, WHITE)
		for i in 3:
			var y := 27.4 + i * 1.2
			m._strut("metal", o + b * Vector3(-0.9 + i * 0.2, y, 0), o + b * Vector3(0.9 - i * 0.2, y, 0), 0.025, WHITE)
		_dish(m, o + b * Vector3(0.55, 16.5, 0.75), b * Basis(Vector3.UP, 0.5), 0.85)
		_dish(m, o + b * Vector3(-0.85, 18.6, -0.3), b * Basis(Vector3.UP, -1.9), 0.65)
		_strut_ladder(m, xf, MAST - 5.8)
		for q: Vector3 in [Vector3(-1.05, 2.27, 1.485), Vector3(-0.85, 2.27, 1.485), Vector3(-0.3, 2.05, 1.485), Vector3(-0.05, 2.2, 1.485)]:
			m._part("glow", o, b, q, Vector3(0.05, 0.05, 0.02), Color(0.2, 1.0, 0.35) * 0.8)
		m._part("glow", o, b, Vector3(-0.17, 2.3, 1.482), Vector3(0.34, 0.12, 0.012), Color(1.0, 0.72, 0.3) * 0.35))
	_beacon(p.on, o + Vector3.UP * 31.15, 1.5)
	_beacon(p.on, o + b * Vector3(0.9, 21.7, 0.9), 0.9)
	_beacon(p.on, o + b * Vector3(-0.9, 21.7, -0.9), 0.9)
	_lamp(p.on, o + b * Vector3(-0.5, 3.0, 2.0), Color(1.0, 0.82, 0.58), 1.6, 9.0)
	_lamp(p.on, o + Vector3.UP * 9.0, Color(1.0, 0.10, 0.06), 1.2, 13.0, true)
	# 塔从六米高处折断，上半截搭在旁边的屋顶上，底下照样能走
	var to := _roof_way(m, o)
	_into(m, p.off, func() -> void:
		var xf := Transform3D(b, o + Vector3.UP * 1.1)
		_lattice(m, xf, 0.0, 5.7, MAST, 1.45, 0.32, 1.9, [RED, WHITE])
		var d := Vector3(cos(to), 0.0, sin(to))
		var lie := Basis(d.cross(Vector3.UP), d * 0.995 + Vector3.UP * 0.10, Vector3.UP).orthonormalized()
		var root := o + Vector3.UP * 7.5 + d * 0.9
		_lattice(m, Transform3D(lie, root - lie.y * 5.7), 5.7, MAST, MAST, 1.45, 0.32, 1.9, [RED, WHITE])
		m._strut("metal", root + lie.y * 19.3, root + lie.y * 22.0 - Vector3.UP * 0.7, 0.05, WHITE)
		_dish(m, root + lie.y * 9.6 + lie.z * 0.6, lie, 0.85)
		for k in 4:                               # 断口处扯弯的角钢
			var q := o + b * Vector3([1.1, -1.1, -1.1, 1.1][k], 6.8, [1.1, 1.1, -1.1, -1.1][k])
			m._strut("metal", q, q + (d + Vector3.UP * (0.5 - k * 0.2)).normalized() * 0.9, 0.06, RED)
		for i in 5:
			m._strut("metal", o + b * Vector3(-1.2 + i * 0.5, 0.98, -0.6 + 0.3 * (i % 3)), o + b * Vector3(-0.6 + i * 0.4, 1.12, 0.3 - 0.4 * (i % 2)), 0.035, IRON)
		_soot_box(m, o, b, Vector3(-0.55, 1.75, 1.13), Vector3(1.52, 1.66, 0.70)))
	_smoke(m, p.off, o + b * Vector3(-0.5, 2.5, 1.0), 9.0, 1.5)
	_quads(p.off, o + b * Vector3(-0.2, 2.3, 1.5), "sparks", 26, AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0))


## 塔身背后的爬梯
static func _strut_ladder(m: GameMap, xf: Transform3D, h: float) -> void:
	m._batch.lod = MeshKit.Batch.DETAIL
	for i in int(h / 0.5):
		var y := i * 0.5
		var w := -lerpf(1.45, 0.32, y / MAST) - 0.05
		m._strut("metal", xf * Vector3(-0.2, y, w), xf * Vector3(0.2, y, w), 0.014, IRON)
	for sx: float in [-0.2, 0.2]:
		m._strut("metal", xf * Vector3(sx, 0, -1.5), xf * Vector3(sx, h, -lerpf(1.45, 0.32, h / MAST) - 0.05), 0.018, IRON)
	m._batch.lod = MeshKit.Batch.SOLID


## 哪个方向近处没多远就是屋顶：倒下的塔有地方搭
static func _roof_way(m: GameMap, o: Vector3) -> float:
	var best := 0.0
	var most := -INF
	for k in 24:
		var a := k * TAU / 24
		var s := 0.0
		for d in range(3, 24):
			var q := o + Vector3(cos(a), 0, sin(a)) * d
			if q.x < 1 or q.z < 1 or q.x > m.gw * 2 - 1 or q.z > m.gh * 2 - 1:
				s += 0.4
			else:
				s += 0.0 if m.is_floor(int(q.x / 2), int(q.z / 2)) else (1.5 if d > 7 and d < 20 else 1.0)
		if s > most:
			most = s
			best = a
	return best


## 比原物大一圈的黑壳：烧过了
static func _soot_box(m: GameMap, o: Vector3, b: Basis, at: Vector3, size: Vector3) -> void:
	m._part("metal", o, b, at, size + Vector3.ONE * 0.05, SOOT, 0.02)


# ───────────────────────── 军火库 ─────────────────────────

static func _armory(m: GameMap, p: Dictionary, o: Vector3, b: Basis) -> void:
	_clip(m, o, b, Vector3(5.9, 3.0, 3.9))
	_solid(m, "wood", o, b, Vector3(-1.45, 1.05, 0.1), Vector3(2.5, 2.1, 2.5))
	_solid(m, "wood", o, b, Vector3(1.45, 0.6, 0.35), Vector3(2.4, 1.2, 2.2))
	for sx: float in [-2.85, 2.85]:              # 网架和铁丝网的桩子
		for sz: float in [-1.85, 0.0, 1.85]:
			if sz != 0.0:
				_solid(m, "metal", o, b, Vector3(sx, 1.75, sz), Vector3(0.12, 3.5, 0.12))
				m._part("metal", o, b, Vector3(sx, 1.75, sz), Vector3(0.10, 3.5, 0.10), IRON)
			else:
				m._part("metal", o, b, Vector3(sx, 0.85, sz), Vector3(0.07, 1.7, 0.07), IRON)
	m._part("metal", o, b, Vector3(0, 0.85, -1.85), Vector3(0.07, 1.7, 0.07), IRON)
	for y: float in [0.4, 0.8, 1.2, 1.6]:
		for q: Array in [[Vector3(-2.85, y, -1.85), Vector3(2.85, y, -1.85)], [Vector3(-2.85, y, -1.85), Vector3(-2.85, y, 1.85)], [Vector3(2.85, y, -1.85), Vector3(2.85, y, 1.85)]]:
			m._strut("metal", o + b * q[0], o + b * q[1], 0.008, Color(0.4, 0.4, 0.4, 0.4))
	_coil(m, o + b * Vector3(-2.85, 1.72, -1.85), o + b * Vector3(2.85, 1.72, -1.85))
	_coil(m, o + b * Vector3(-2.85, 1.72, -1.85), o + b * Vector3(-2.85, 1.72, 1.85))
	_coil(m, o + b * Vector3(2.85, 1.72, -1.85), o + b * Vector3(2.85, 1.72, 1.85))
	_into(m, p.on, func() -> void:
		for r in 5:                                # 左边码得高，右边码得矮
			for i in 2:
				for j in 5:
					_ammo(m, o, b * Basis(Vector3.UP, 0.02 * ((r * 3 + j) % 3 - 1)), Vector3(-2.06 + i * 1.24, 0.21 + r * 0.41, -0.87 + j * 0.49), r + i * 2 + j)
		for r in 2:
			for i in 2:
				for j in 4:
					_ammo(m, o, b, Vector3(0.84 + i * 1.24, 0.21 + r * 0.41, -0.42 + j * 0.49), r * 2 + i + j)
		for i in 7:                                # 立着的炮弹
			for j in 2:
				_shell(m, o + b * Vector3(0.5 + i * 0.30, 0.82, 0.15 + j * 0.34), 0.42)
		for i in 3:                                # 靠着的火箭弹
			var q := o + b * Vector3(1.0 + i * 0.4, 0.86, 1.2)
			m._strut("metal", q, q + b * Vector3(0.05, 0.12, -1.5), 0.075, OLIVE)
		# 伪装网：两块不同颜色叠着，四角拉在桩子上
		m._sail([o + b * Vector3(-3.1, 3.55, -2.05), o + b * Vector3(3.1, 3.45, -2.05), o + b * Vector3(3.1, 3.55, 2.15), o + b * Vector3(-3.1, 3.45, 2.15)], Color(0.24, 0.24, 0.13))
		m._sail([o + b * Vector3(-2.2, 3.78, -1.5), o + b * Vector3(1.6, 3.72, -2.3), o + b * Vector3(2.4, 3.8, 1.3), o + b * Vector3(-1.4, 3.7, 1.9)], Color(0.34, 0.29, 0.18))
		m._strut("wood", o + b * Vector3(0.15, 3.3, 0.1), o + b * Vector3(0.15, 3.0, 0.1), 0.012, GameMap.WOOD_DARK)
		m._part("metal", o, b, Vector3(0.15, 2.95, 0.1), Vector3(0.34, 0.10, 0.34), OLIVE, 0.03)
		m._part("glow", o, b, Vector3(0.15, 2.88, 0.1), Vector3(0.18, 0.05, 0.18), Color(1.0, 0.85, 0.6))
		_hazard(m, o, b, Vector3(0.0, 2.62, 1.88), true))
	_lamp(p.on, o + b * Vector3(0.15, 2.6, 0.5), Color(1.0, 0.80, 0.52), 2.4, 10.0)
	_into(m, p.off, func() -> void:
		var g := RandomNumberGenerator.new()
		g.seed = 41
		for i in 74:                               # 烧焦的箱板堆成两座小丘
			var left := i % 3 > 0
			var a := g.randf() * TAU
			var d := sqrt(g.randf())
			var at := Vector3((-1.45 if left else 1.45) + cos(a) * d * 1.15, 0, 0.15 + sin(a) * d * 1.1)
			at.y = (1.75 if left else 0.95) * (1.0 - d * d * 0.75) * g.randf_range(0.55, 1.0)
			m._part("wood", o, b, at, Vector3(g.randf_range(0.5, 1.3), g.randf_range(0.03, 0.09), g.randf_range(0.12, 0.42)), Color(0.05, 0.042, 0.036) * g.randf_range(0.6, 1.8), 0.0, Basis.from_euler(Vector3(g.randf_range(-0.7, 0.7), g.randf() * TAU, g.randf_range(-0.5, 0.5))))
		for s: Array in [[-1.45, 1.3, 1.5], [1.45, 0.7, 1.15]]:
			m._batch.add("plaster", MeshKit.lathe(PackedVector2Array([Vector2(s[2], 0), Vector2(s[2] * 0.8, s[1] * 0.45), Vector2(s[2] * 0.45, s[1] * 0.85), Vector2(0, s[1])]), 11), Transform3D(b, o + b * Vector3(s[0], 0, 0.15)), Color(0.045, 0.040, 0.036, 0.0))
		for i in 12:
			_shell(m, o + b * Vector3(g.randf_range(-2.4, 2.4), 0.10, g.randf_range(1.3, 1.8)), 0.42, Basis.from_euler(Vector3(PI / 2, g.randf() * TAU, 0)))
		for i in 3:                                # 没烧完的网，挂在桩子上
			var q := Vector3([-2.7, 2.75, -2.6][i], 2.7, [1.8, -1.6, -1.7][i])
			for j in 5:
				m._part("cloth", o, b, q + Vector3((j - 2) * 0.12, -0.12 * (j % 3), 0.02 * j), Vector3(0.16, 1.1 - 0.16 * j, 0.015), Color(0.05, 0.05, 0.035), 0.0, Basis(Vector3.BACK, 0.1 * (j - 2))))
	_smoke(m, p.off, o + b * Vector3(-0.8, 1.2, 0), 17.0, 3.6, Vector3(0.045, 0.040, 0.038), Vector3(0.55, 0.16, 0.03))
	_scorch(m, p.off, o, 4.6, 0.8)
	_fire(m, p.off, o + b * Vector3(-1.4, 1.15, 0.5), 1.15)
	_fire(m, p.off, o + b * Vector3(1.5, 0.55, 0.6), 0.8)


## 弹药箱：木箱、铁扣、绳把手
static func _ammo(m: GameMap, o: Vector3, b: Basis, at: Vector3, n: int) -> void:
	var col := OLIVE * (0.85 + 0.12 * (n % 4))
	m._part("wood", o, b, at, Vector3(1.16, 0.37, 0.44), col, 0.012)
	m._batch.lod = MeshKit.Batch.DETAIL
	m._part("wood", o, b, at + Vector3(0, 0.17, 0), Vector3(1.19, 0.035, 0.47), col * 0.8)
	for sx: float in [-0.38, 0.38]:
		m._part("metal", o, b, at + Vector3(sx, 0.02, 0.0), Vector3(0.05, 0.38, 0.465), IRON)
	if n % 2:
		m._part("paint", o, b, at + Vector3(0, -0.02, 0.223), Vector3(0.42, 0.10, 0.006), Color(0.62, 0.52, 0.16))
	m._batch.lod = MeshKit.Batch.SOLID


static func _shell(m: GameMap, p: Vector3, h: float, b := Basis.IDENTITY) -> void:
	m._batch.lod = MeshKit.Batch.DETAIL
	m._batch.add("metal", MeshKit.lathe(PackedVector2Array([Vector2(0.085, 0), Vector2(0.085, h * 0.62), Vector2(0.078, h * 0.64), Vector2(0.07, h * 0.80), Vector2(0.03, h), Vector2(0.0, h * 1.02)]), 8), Transform3D(b, p), Color(0.50, 0.36, 0.12, 0.1))
	m._batch.lod = MeshKit.Batch.SOLID


## 黄底黑边的危险牌；bomb 画爆炸，不然画闪电
static func _hazard(m: GameMap, o: Vector3, b: Basis, at: Vector3, bomb: bool) -> void:
	m._part("paint", o, b, at, Vector3(0.86, 0.62, 0.03), Color(0.05, 0.05, 0.05), 0.01)
	m._part("paint", o, b, at + Vector3(0, 0, 0.018), Vector3(0.78, 0.54, 0.01), Color(0.78, 0.52, 0.04))
	if bomb:
		for k in 4:
			m._part("paint", o, b, at + Vector3(0, 0, 0.026), Vector3(0.42, 0.05, 0.008), Color(0.05, 0.04, 0.03), 0.0, Basis(Vector3.BACK, k * PI / 4))
	else:
		for k in 3:
			m._part("paint", o, b, at + Vector3([0.05, 0.0, -0.05][k], 0.14 - k * 0.14, 0.026), Vector3(0.06 if k != 1 else 0.17, 0.17 if k != 1 else 0.05, 0.008), Color(0.05, 0.04, 0.03), 0.0, Basis(Vector3.BACK, -0.35 if k != 1 else 0.0))


# ───────────────────────── 俘虏营 ─────────────────────────

static func _jail(m: GameMap, p: Dictionary, o: Vector3, b: Basis) -> void:
	const L := -2.9                      # 铁笼从这里到 R，右边是岗楼
	const R := 1.0
	const Z := 1.9
	const H := 2.6
	_clip(m, o, b, Vector3(5.9, 3.0, 3.9))
	m._part("plaster", o, b, Vector3(-0.95, 0.05, 0), Vector3(4.0, 0.12, 3.9), CONCRETE * 0.8, 0.02)
	var post := func(x: float, z: float) -> void:
		_solid(m, "metal", o, b, Vector3(x, H * 0.5, z), Vector3(0.14, H, 0.14))
		m._part("metal", o, b, Vector3(x, H * 0.5, z), Vector3(0.12, H, 0.12), IRON)
	for x: float in [L, -0.95, R]:
		for z: float in [-Z, Z]:
			post.call(x, z)
	for y: float in [0.16, 1.32, H]:
		for z: float in [-Z, Z]:
			if z < 0 or y > 2.0:
				m._part("metal", o, b, Vector3((L + R) * 0.5, y, z), Vector3(R - L, 0.07, 0.06), IRON)
			else:
				m._part("metal", o, b, Vector3((L - 0.95) * 0.5, y, z), Vector3(-0.95 - L, 0.07, 0.06), IRON)
		for x: float in [L, R]:
			m._part("metal", o, b, Vector3(x, y, 0), Vector3(0.06, 0.07, Z * 2), IRON)
	var bar := func(x: float, z: float) -> void:
		m._part("metal", o, b, Vector3(x, H * 0.5, z), Vector3(0.028, H, 0.028), STEEL)
	for i in 26:
		bar.call(L + (i + 0.5) * (R - L) / 26, -Z)
	for i in 13:
		bar.call(L + (i + 0.5) * (-0.95 - L) / 13, Z)
	for i in 25:
		bar.call(L, -Z + (i + 0.5) * Z * 2 / 25)
		bar.call(R, -Z + (i + 0.5) * Z * 2 / 25)
	for i in 10:                                   # 半边铁皮顶，顶上一圈铁丝网
		m._part("metal", o, b, Vector3(L + 0.2 + i * 0.4, H + 0.10 + 0.02 * (i % 2), -0.95), Vector3(0.42, 0.03, 2.05), Color(0.30, 0.27, 0.25, 0.9), 0.0, Basis(Vector3.RIGHT, 0.04))
	_coil(m, o + b * Vector3(L, H + 0.06, Z), o + b * Vector3(R, H + 0.06, Z))
	_coil(m, o + b * Vector3(L, H + 0.06, Z), o + b * Vector3(L, H + 0.06, 0.1))
	_coil(m, o + b * Vector3(R, H + 0.06, Z), o + b * Vector3(R, H + 0.06, 0.1))
	m._part("wood", o, b, Vector3(-2.0, 0.42, -1.5), Vector3(1.5, 0.06, 0.4), GameMap.WOOD * 0.8, 0.01)
	for sx: float in [-2.6, -1.4]:
		m._part("wood", o, b, Vector3(sx, 0.25, -1.5), Vector3(0.07, 0.34, 0.34), GameMap.WOOD_DARK)
	m._part("cloth", o, b, Vector3(0.2, 0.15, -1.2), Vector3(0.8, 0.06, 1.2), Color(0.38, 0.33, 0.24), 0.02)
	m._batch.add("metal", MeshKit.lathe(PackedVector2Array([Vector2(0.0, 0.02), Vector2(0.12, 0.02), Vector2(0.16, 0.30), Vector2(0.14, 0.30), Vector2(0.10, 0.05), Vector2(0.0, 0.05)]), 12), Transform3D(b, o + b * Vector3(0.7, 0.1, 0.9)), STEEL)
	# 岗楼
	for sx: float in [1.3, 2.75]:
		for sz: float in [-0.95, 0.5]:
			_solid(m, "wood", o, b, Vector3(sx, 1.4, sz), Vector3(0.18, 2.8, 0.18))
			m._part("wood", o, b, Vector3(sx, 3.0, sz), Vector3(0.17, 6.0, 0.17), GameMap.WOOD_DARK * 1.3, 0.015)
	for y: float in [2.7, 4.6]:
		for k in 4:
			var q: Array = [[Vector3(1.3, y, 0.5), Vector3(2.75, y, 0.5)], [Vector3(1.3, y, -0.95), Vector3(2.75, y, -0.95)], [Vector3(1.3, y, -0.95), Vector3(1.3, y, 0.5)], [Vector3(2.75, y, -0.95), Vector3(2.75, y, 0.5)]][k]
			m._strut("wood", o + b * q[0], o + b * q[1], 0.05, GameMap.WOOD_DARK * 1.2)
			m._strut("wood", o + b * q[0], o + b * (q[1] + Vector3.UP * 1.3), 0.035, GameMap.WOOD_DARK)
	m._part("wood", o, b, Vector3(2.02, 6.0, -0.22), Vector3(2.3, 0.12, 2.3), GameMap.WOOD * 0.8, 0.02)
	for k in 4:
		var d := b * Basis(Vector3.UP, k * PI / 2)
		var c := o + b * Vector3(2.02, 6.0, -0.22)
		for j in 4:
			m._part("wood", c, d, Vector3(0, 0.22 + j * 0.24, 1.10), Vector3(2.24, 0.22, 0.05), GameMap.WOOD * (0.65 + 0.08 * ((j + k) % 3)), 0.008)
		m._part("wood", c, d, Vector3(1.05, 1.2, 1.05), Vector3(0.12, 2.4, 0.12), GameMap.WOOD_DARK * 1.2, 0.01)
		m._part("metal", c, d, Vector3(0, 2.62, 0.62), Vector3(2.9, 0.05, 1.50), Color(0.30, 0.25, 0.21, 0.9), 0.0, Basis(Vector3.RIGHT, 0.42))
	var gate := func(open: bool) -> void:       # 门：平时锁着，做完以后敞开
		var hinge := Vector3(R - 0.12, 0, Z)
		var d := Basis(Vector3.UP, 1.9 if open else 0.0)
		var w: float = R - 0.12 + 0.95 - 0.08
		for x: float in [0.0, 0.5, 1.0]:
			m._part("metal", o, b, hinge + d * Vector3(-0.04 - w * x, 1.28, 0), Vector3(0.06, 2.36, 0.06), Color(0.30, 0.10, 0.05, 0.6), 0.0, d)
		for y: float in [0.14, 1.28, 2.42]:
			m._part("metal", o, b, hinge + d * Vector3(-0.04 - w * 0.5, y, 0), Vector3(w, 0.06, 0.05), Color(0.30, 0.10, 0.05, 0.6), 0.0, d)
		for i in 13:
			m._part("metal", o, b, hinge + d * Vector3(-0.04 - w * (i + 0.5) / 13, 1.28, 0), Vector3(0.026, 2.3, 0.026), STEEL, 0.0, d)
		if not open:
			m._part("metal", o, b, hinge + Vector3(0.02 - w, 1.2, 0.07), Vector3(0.16, 0.20, 0.08), Color(0.45, 0.36, 0.12, 0.2), 0.02)
			for i in 5:
				m._part("metal", o, b, hinge + Vector3(-0.06 - w + 0.05 * (i % 2), 1.30 - i * 0.05, 0.06), Vector3(0.07, 0.03, 0.04), IRON, 0.008)
	_into(m, p.on, func() -> void:
		gate.call(false)
		_flood(m, p.on, o + b * Vector3(1.6, 7.3, 1.05), o + b * Vector3(-0.8, 0.0, 4.0), 5.0)
		m._part("metal", o, b, Vector3(-0.95, 2.45, 0), Vector3(0.30, 0.08, 0.30), OLIVE, 0.02)
		m._part("glow", o, b, Vector3(-0.95, 2.39, 0), Vector3(0.16, 0.05, 0.16), Color(1.0, 0.9, 0.7)))
	_lamp(p.on, o + b * Vector3(-0.95, 2.2, 0), Color(1.0, 0.88, 0.66), 1.5, 7.0)
	_beacon(p.on, o + b * Vector3(1.6, 7.3, 1.1), 0.7, Vector3(0.9, 0.75, 0.5), 1.0)
	_into(m, p.off, func() -> void:
		gate.call(true)
		for i in 7:                                # 扯断的链子掉在门口
			m._part("metal", o, b, Vector3(-0.7 + i * 0.09, 0.14, 1.55 + 0.05 * (i * 3 % 4)), Vector3(0.09, 0.03, 0.05), IRON, 0.008, Basis(Vector3.UP, i * 0.9))
		m._part("metal", o, b, Vector3(-0.2, 0.16, 1.45), Vector3(0.20, 0.08, 0.16), Color(0.45, 0.36, 0.12, 0.2), 0.02)
		_flood(m, p.off, o + b * Vector3(1.6, 7.3, 1.05), o + b * Vector3(-0.8, 0.0, 4.0), 2.0))
	p.pen = [o + b * Vector3(-2.0, 0.12, 0.3), o + b * Vector3(-0.3, 0.12, -0.2)]      # 俘虏站的地方


# ───────────────────────── 配电房 ─────────────────────────

static func _power(m: GameMap, p: Dictionary, o: Vector3, b: Basis) -> void:
	_clip(m, o, b, Vector3(5.9, 3.2, 3.9))
	m._part("plaster", o, b, Vector3(0, 0.10, 0), Vector3(5.9, 0.22, 3.9), CONCRETE * 0.9, 0.03)
	for sx: float in [-1.75, 1.75]:
		_solid(m, "metal", o, b, Vector3(sx, 1.25, -0.1), Vector3(1.9, 2.1, 1.5))
	_solid(m, "metal", o, b, Vector3(0, 1.1, 1.35), Vector3(1.3, 1.8, 0.6))
	# 门形架，三根横线从这里出去
	for sx: float in [-2.7, 2.7]:
		_solid(m, "metal", o, b, Vector3(sx, 1.6, -1.55), Vector3(0.36, 3.2, 0.36))
		_lattice(m, Transform3D(b, o + b * Vector3(sx, 0.2, -1.55)), 0.0, 11.0, 11.0, 0.24, 0.16, 1.1, [STEEL])
	for y: float in [8.4, 10.8]:
		for z: float in [-1.40, -1.70]:
			m._strut("metal", o + b * Vector3(-3.7, y, z), o + b * Vector3(3.7, y, z), 0.05, STEEL)
		for i in 9:
			m._strut("metal", o + b * Vector3(-3.6 + i * 0.8, y, -1.40 if i % 2 else -1.70), o + b * Vector3(-2.8 + i * 0.8, y, -1.70 if i % 2 else -1.40), 0.022, STEEL)
	for x: float in [-3.3, -1.6, 0.0, 1.6, 3.3]:
		_insulator(m, o + b * Vector3(x, 8.3, -1.55), -1.0)
	var draw := func(burnt: bool) -> void:
		var col := SOOT if burnt else Color(0.27, 0.31, 0.29, 0.35)
		for sx: float in [-1.75, 1.75]:
			var c := Vector3(sx, 0, -0.1)
			m._part("metal", o, b, c + Vector3(0, 1.20, 0), Vector3(1.25, 1.75, 1.0), col, 0.04)
			m._part("metal", o, b, c + Vector3(0, 2.12, 0), Vector3(1.40, 0.12, 1.15), col * 0.8, 0.02)
			for i in 9:                          # 散热片
				for sz: float in [-1.0, 1.0]:
					m._part("metal", o, b, c + Vector3((i - 4) * 0.13, 1.15, sz * 0.63), Vector3(0.03, 1.4, 0.24), col * 1.1)
			for sz: float in [-0.35, 0.0, 0.35]:  # 高压套管
				if not burnt or sz != 0.0:
					_insulator(m, o + b * (c + Vector3(0.35 if sx < 0 else -0.35, 2.18, sz)), 1.0, burnt)
			m._batch.add("metal", MeshKit.cylinder(0.24, 0.24, 1.15, 16), Transform3D(b * Basis(Vector3.BACK, PI / 2), o + b * (c + Vector3(0, 2.62, -0.30))), col * 0.95)
			for e: float in [-0.35, 0.35]:
				m._part("metal", o, b, c + Vector3(e, 2.28, -0.30), Vector3(0.06, 0.30, 0.2), IRON)
		m._part("paint", o, b, Vector3(0, 1.12, 1.35), Vector3(1.3, 1.8, 0.58), Color(0.03, 0.03, 0.03) if burnt else Color(0.24, 0.30, 0.30), 0.02)
		for i in 2:
			m._part("paint", o, b, Vector3(-0.32 + i * 0.64, 1.12, 1.65), Vector3(0.60, 1.66, 0.03), Color(0.035, 0.033, 0.03) if burnt else Color(0.30, 0.37, 0.36), 0.01, Basis(Vector3.UP, (0.35 if i else -0.22) if burnt else 0.0))
			m._part("metal", o, b, Vector3(-0.08 + i * 0.16, 1.15, 1.68), Vector3(0.03, 0.2, 0.05), IRON)
	var wires := func(to: Array) -> void:
		for q: Array in to:
			m._wire(q[0], q[1], false)
	# 引下线：横担到变压器；出线：横担到远处的屋顶
	var drops := []
	for i in 3:
		drops.append([o + b * Vector3(-3.3 + i * 0.85, 7.7, -1.55), o + b * Vector3(-1.4, 2.8, -0.45 + i * 0.35)])
		drops.append([o + b * Vector3(3.3 - i * 0.85, 7.7, -1.55), o + b * Vector3(1.4, 2.8, -0.45 + i * 0.35)])
	var away := []
	for q: Vector3 in _roofs(m, o, 3):
		for i in 3:
			away.append([o + b * Vector3((i - 1) * 1.6, 10.8, -1.55), q + Vector3(0, 0, (i - 1) * 0.5)])
		m._strut("wood", q - Vector3.UP * 3.0, q + Vector3.UP * 0.2, 0.09, GameMap.WOOD_DARK * 1.2)
		m._batch.box("wood", q - Vector3.UP * 0.1, Vector3(0.12, 0.12, 1.4), GameMap.WOOD_DARK * 1.2)
	wires.call(away)
	_into(m, p.on, func() -> void:
		draw.call(false)
		wires.call(drops)
		_hazard(m, o, b, Vector3(-0.32, 1.45, 1.67), false)
		for i in 3:
			m._part("glow", o, b, Vector3(0.22 + i * 0.1, 1.72, 1.67), Vector3(0.05, 0.05, 0.02), [Color(0.2, 1.0, 0.3), Color(1.0, 0.7, 0.2), Color(1.0, 0.1, 0.05)][i] * 0.8)
		_flood(m, p.on, o + b * Vector3(2.7, 7.4, -1.1), o + b * Vector3(0.6, 0.0, 3.5), 6.0)
		_flood(m, p.on, o + b * Vector3(-2.7, 7.4, -1.1), o + b * Vector3(-4.5, 0.0, 2.0), 4.0))
	_into(m, p.off, func() -> void:
		draw.call(true)
		wires.call(drops.slice(0, 3))
		for i in 3:                                # 断线垂到地上
			var a: Vector3 = drops[i * 2 + 1][0]
			var e := o + b * Vector3(1.9 - i * 0.7, 0.28, 1.6 + 0.12 * i)
			m._strut("paint", a, a.lerp(e, 0.6) - Vector3.UP * 0.7, 0.012, SOOT)
			m._strut("paint", a.lerp(e, 0.6) - Vector3.UP * 0.7, e, 0.012, SOOT))
	_scorch(m, p.off, o + b * Vector3(0, 0, 2.4), 2.6, 0.0)
	_smoke(m, p.off, o + b * Vector3(1.7, 2.3, -0.1), 12.0, 2.0)
	_quads(p.off, o + b * Vector3(1.2, 2.5, 0.2), "sparks", 40, AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0))
	_quads(p.off, o + b * Vector3(0.1, 1.5, 1.8), "sparks", 24, AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0))


## 一串瓷裙；way 为 -1 时往下挂
static func _insulator(m: GameMap, p: Vector3, way: float, burnt := false) -> void:
	var l := PackedVector2Array([Vector2(0.0, 0.0)])
	for i in 5:
		l.append_array([Vector2(0.05, i * 0.11), Vector2(0.12, i * 0.11 + 0.03), Vector2(0.05, i * 0.11 + 0.08)])
	l.append(Vector2(0.0, 0.58))
	m._batch.add("paint", MeshKit.lathe(l, 8), Transform3D(Basis.IDENTITY if way > 0 else Basis(Vector3.RIGHT, PI), p), Color(0.03, 0.025, 0.02) if burnt else Color(0.27, 0.11, 0.06))


## 附近 n 处屋顶上能架线的地方，方向错开
static func _roofs(m: GameMap, o: Vector3, n: int) -> Array:
	var out := []
	for k in 16:
		var a := (k * 7 % 16) * TAU / 16
		for d: int in [13, 16, 19]:
			var q := o + Vector3(cos(a), 0, sin(a)) * d
			var x := int(q.x / 2)
			var z := int(q.z / 2)
			if x < 2 or z < 2 or x > m.gw - 3 or z > m.gh - 3 or m.is_floor(x, z) or m._block[z * m.gw + x] < 0:
				continue
			var y: float = m._blocks[m._block[z * m.gw + x]].y
			if out.all(func(e: Vector3) -> bool: return (e - o).normalized().dot((q - o).normalized()) < 0.4):
				out.append(Vector3(x * 2 + 1, y + 2.8, z * 2 + 1))
				break
		if out.size() == n:
			break
	return out


# ───────────────────────── 指挥部 ─────────────────────────

## 楼本身是普通的房子，这里在楼顶和门脸上加东西
static func _hq(m: GameMap, p: Dictionary, o: Vector3, b: Basis) -> void:
	var g := Vector3(o.x, 0, o.z)
	var top: float = m._blocks[m._block[int(g.z / 2) * m.gw + int(g.x / 2)]].y
	var r := g + Vector3.UP * top
	var front := g + b.z * 3.0
	front.y = m.floor_height(front + b.z * 0.5)
	# 楼顶：一圈沙袋矮墙、天线、小棚
	for k in 4:
		var d := b * Basis(Vector3.UP, k * PI / 2)
		var half := 2.7 if k % 2 == 0 else 3.7
		var n := 7 if k % 2 == 0 else 5
		for j in 2:
			for i in n - j:
				m._part("cloth", r, d, Vector3((i - (n - j - 1) * 0.5) * 0.98, 0.26 + j * 0.24, half), Vector3(0.96, 0.25, 0.42), Color(0.40, 0.34, 0.24) * (0.85 + 0.08 * ((i * 3 + j + k) % 4)), 0.10)
	m._part("paint", r, b, Vector3(-1.9, 1.1, -0.9), Vector3(2.4, 2.2, 1.9), OLIVE * 1.3, 0.03)
	m._part("metal", r, b, Vector3(-1.9, 2.26, -0.9), Vector3(2.7, 0.10, 2.2), IRON, 0.02)
	for q: Array in [[0.2, -1.8, 6.5], [1.2, -2.0, 8.0], [2.9, -1.9, 5.5]]:       # 鞭状天线，拉着斜索
		var a := r + b * Vector3(q[0], 0, q[1])
		m._strut("metal", a, a + Vector3.UP * q[2], 0.035, STEEL)
		m._batch.lod = MeshKit.Batch.DETAIL
		for k in 3:
			m._strut("metal", a + Vector3.UP * q[2] * 0.7, a + Vector3(cos(k * TAU / 3), 0.0, sin(k * TAU / 3)) * 1.1, 0.008, IRON)
		m._batch.lod = MeshKit.Batch.SOLID
	_dish(m, r + b * Vector3(-1.9, 3.0, -0.8), b * Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, -0.5), 0.9, OLIVE * 1.6)
	m._strut("metal", r + b * Vector3(-1.9, 2.3, -0.8), r + b * Vector3(-1.9, 3.0, -0.8), 0.06, IRON)
	var pole := r + b * Vector3(2.4, 0, 1.6)
	m._strut("metal", pole, pole + Vector3.UP * 8.2, 0.06, WHITE)
	m._batch.add("metal", MeshKit.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.12, 0.1), Vector2(0, 0.24)]), 10), Transform3D(Basis.IDENTITY, pole + Vector3.UP * 8.2), Color(0.45, 0.32, 0.08, 0.0))
	# 门脸：迷彩布棚，两边垂着长旗
	for sx: float in [-3.6, 3.6]:
		m._strut("wood", front + b * Vector3(sx, 3.55, 0.1), front + b * Vector3(sx, 3.2, 1.7), 0.04, GameMap.WOOD_DARK)
	m._sail([front + b * Vector3(-3.6, 3.75, 0.08), front + b * Vector3(3.6, 3.75, 0.08), front + b * Vector3(3.6, 3.2, 1.7), front + b * Vector3(-3.6, 3.2, 1.7)], Color(0.22, 0.23, 0.13))
	_into(m, p.on, func() -> void:
		_flag(m, pole + Vector3.UP * 6.4, b, 2.9, 1.7)
		for sx: float in [-2.55, 2.55]:
			_banner(m, front + b * Vector3(sx, top - front.y - 0.35, 0.16), b, minf(top - front.y - 4.3, 2.4)))
	_into(m, p.on, func() -> void:
		_flood(m, p.on, front + b * Vector3(-3.3, 3.0, 0.5), front + b * Vector3(-1.5, 0.0, 5.0), 4.0)
		_flood(m, p.on, front + b * Vector3(3.3, 3.0, 0.5), front + b * Vector3(1.5, 0.0, 5.0), 4.0)
		for i in 3:
			m._part("glow", r, b, Vector3(-2.6 + i * 0.7, 1.35, 0.06), Vector3(0.45, 0.32, 0.03), Color(1.0, 0.74, 0.40) * 0.6))
	_lamp(p.on, front + b * Vector3(0, 2.7, 1.1), Color(1.0, 0.82, 0.55), 1.8, 8.0)
	_lamp(p.on, r + b * Vector3(1.2, 1.8, 1.2), Color(1.0, 0.76, 0.48), 1.6, 9.0)
	_beacon(p.on, r + b * Vector3(1.2, 8.2, -2.0), 0.7)
	_into(m, p.off, func() -> void:
		_flag(m, pole + Vector3.UP * 1.1, b, 1.5, 1.2, true)
		for i in 9:                                # 楼顶小棚塌了
			m._part("paint", r, b, Vector3(-2.9 + i * 0.25, 1.5 + 0.35 * (i % 3), -0.6 + 0.2 * (i % 4)), Vector3(0.5, 0.9, 0.05), SOOT * 1.6, 0.0, Basis.from_euler(Vector3(0.3 * i, 0.7 * i, 0.4))))
	_smoke(m, p.off, r + b * Vector3(-1.7, 1.6, -0.8), 15.0, 3.0, Vector3(0.05, 0.045, 0.042), Vector3(0.45, 0.13, 0.03))
	_fire(m, p.off, r + b * Vector3(-1.6, 2.2, -0.4), 1.2)


## 迎风展开的旗：用 FLAG 的颜色
static func _flag(m: GameMap, p: Vector3, b: Basis, w: float, h: float, limp := false) -> void:
	var n := 14
	for i in n:
		for j in 3:
			var t := (i + 0.5) / n
			var bend := sin(t * 7.0 + j * 0.25) * 0.20 * t
			var at := Vector3(t * w * (0.35 if limp else 1.0), (1 - j) * h / 3.0 - t * t * (0.9 if limp else 0.22), bend)
			m._part("cloth", p, b, at, Vector3(w * (0.35 if limp else 1.0) / n + 0.012, h / 3.0 + 0.004, 0.012), FLAG[int(j == 1)], 0.0, Basis(Vector3.UP, -cos(t * 7.0 + j * 0.25) * 0.55 * t) * Basis(Vector3.BACK, -0.12 * t))


static func _banner(m: GameMap, p: Vector3, b: Basis, h: float) -> void:
	m._strut("wood", p + b * Vector3(-0.62, 0, 0), p + b * Vector3(0.62, 0, 0), 0.03, GameMap.WOOD_DARK)
	for i in 3:
		m._part("cloth", p, b, Vector3((i - 1) * 0.37, -h * 0.5, 0), Vector3(0.375, h, 0.02), FLAG[int(i == 1)])
