class_name HumanRig
extends RefCounted
## 直接驱动人体骨骼：两段 IK、手掌朝向、手指握持。所有坐标都在骨架空间，面朝 -Z。

const SIDE := ["r", "l"]                # 0 右 1 左
const FINGERS := ["index", "middle", "ring", "pinky"]

var sk: Skeleton3D
var ix := {}
var par := PackedInt32Array()
var rest: Array[Transform3D] = []       # 绑定姿势（骨架空间）
var local: Array[Transform3D] = []
var pose: Array[Transform3D] = []
var hf: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]     # 掌骨方向
var hn: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]     # 掌心朝向
var hq: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]   # 手掌坐标系的逆
# 每帧要用的骨骼序号与绑定姿势常量，提前算好
var limbs: Array[Limb] = [null, null, null, null]         # 右臂 左臂 右腿 左腿
var clavicle := PackedInt32Array([-1, -1])
var digits: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]   # 四指各三节，再加拇指三节

class Limb:
	var a: int
	var b: int
	var c: int
	var l1: float
	var l2: float
	var fa: Basis           # 上段：参考系的逆 × 绑定朝向
	var fb: Basis           # 下段：参考系的逆
	var rb: Basis           # 下段绑定朝向
	var rc: Basis           # 末端绑定朝向
	var dir: Vector3        # 下段方向

func setup(s: Skeleton3D) -> void:
	sk = s
	for i in sk.get_bone_count():
		ix[sk.get_bone_name(i)] = i
		par.append(sk.get_bone_parent(i))
		rest.append(sk.get_bone_global_rest(i))
		local.append(sk.get_bone_rest(i))
		pose.append(rest[i])
	for k in 2:
		var h := at("hand_" + SIDE[k])
		var f := (at("middle_01_" + SIDE[k]) - h).normalized()
		var across := at("index_01_" + SIDE[k]) - at("pinky_01_" + SIDE[k])
		var n := f.cross(across).normalized()
		# 自然下垂时掌心朝向身体
		if n.dot(Vector3(-h.x, 0, 0)) < 0.0:
			n = -n
		hf[k] = f
		hn[k] = n
		hq[k] = _frame(f, n).transposed()
		clavicle[k] = ix.get("clavicle_" + SIDE[k], -1)
		for g: String in FINGERS + ["thumb"]:
			for j in 3:
				digits[k].append(ix["%s_0%d_%s" % [g, j + 1, SIDE[k]]])
		limbs[k] = _limb("upperarm_", "lowerarm_", "hand_", SIDE[k], Vector3(0, 0, 1))
		if ix.has("thigh_r"):
			limbs[2 + k] = _limb("thigh_", "calf_", "foot_", SIDE[k], Vector3(0, 0, -1))

func _limb(a: String, b: String, c: String, s: String, pole0: Vector3) -> Limb:
	var l := Limb.new()
	l.a = ix[a + s]
	l.b = ix[b + s]
	l.c = ix[c + s]
	var d := rest[l.b].origin - rest[l.a].origin
	l.dir = rest[l.c].origin - rest[l.b].origin
	l.l1 = d.length()
	l.l2 = l.dir.length()
	l.fa = _frame(d, pole0).transposed() * rest[l.a].basis
	l.fb = _frame(l.dir, pole0).transposed()
	l.rb = rest[l.b].basis
	l.rc = rest[l.c].basis
	return l

func at(b: String) -> Vector3:
	return rest[ix[b]].origin

func put(b: String, x: Transform3D) -> void:
	set_pose(ix[b], x)

func set_pose(i: int, x: Transform3D) -> void:
	pose[i] = x
	sk.set_bone_pose(i, pose[par[i]].inverse() * x if par[i] >= 0 else x)

## 保持相对父骨骼的绑定姿势，并追加一个骨架空间旋转
func bend(b: String, r := Basis.IDENTITY) -> void:
	var i: int = ix[b]
	var x := pose[par[i]] * local[i]
	x.basis = r * x.basis
	put(b, x)

## 只改朝向（骨架空间旋转 r 作用在绑定姿势上），位置跟随父骨骼
func face(b: String, r: Basis) -> void:
	var i: int = ix[b]
	set_pose(i, Transform3D(r * rest[i].basis, (pose[par[i]] * local[i]).origin))

static func _frame(d: Vector3, p: Vector3) -> Basis:
	d = d.normalized()
	var y := p - d * p.dot(d)
	if y.length_squared() < 1e-6:
		y = d.cross(Vector3.RIGHT if absf(d.x) < 0.8 else Vector3.UP)
	y = y.normalized()
	return Basis(d, y, d.cross(y))

## 把 (方向 d0, 参考 p0) 转到 (d1, p1) 的旋转
static func turn(d0: Vector3, p0: Vector3, d1: Vector3, p1: Vector3) -> Basis:
	return _frame(d1, p1) * _frame(d0, p0).transposed()

## 两段 IK（q 为 limbs 序号）。返回实际到达的末端位置
func limb(q: int, root: Vector3, target: Vector3, pole: Vector3, follow := Basis.IDENTITY, amount := 0.0) -> Vector3:
	var m := limbs[q]
	var l1 := m.l1
	var l2 := m.l2
	var to := target - root
	var d := clampf(to.length(), absf(l1 - l2) + 0.02, l1 + l2 - 0.002)
	var n := to.normalized()
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var side := (pole - n * pole.dot(n)).normalized()
	var mid := root + n * x + side * h
	var end := root + n * d
	set_pose(m.a, Transform3D(_frame(mid - root, side) * m.fa, root))
	var rb := _frame(end - mid, side) * m.fb
	if amount > 0.0:                        # 前臂跟着手腕扭转，袖子不会拧成麻花
		var rh := Basis(Quaternion((follow * m.dir).normalized(), (end - mid).normalized())) * follow
		rb = Basis(rb.get_rotation_quaternion().slerp(rh.get_rotation_quaternion(), amount))
	set_pose(m.b, Transform3D(rb * m.rb, mid))
	return end

## 手掌旋转：掌骨指向 f，掌心朝向 n
func hand_turn(k: int, f: Vector3, n: Vector3) -> Basis:
	return _frame(f, n) * hq[k]

## 手腕应放的位置：让掌心中央落在 p
func wrist(k: int, p: Vector3, r: Basis, depth := 0.030, along := 0.078) -> Vector3:
	return p - r * hf[k] * along - r * hn[k] * depth

func arm(k: int, shoulder: Vector3, wrist_pos: Vector3, r: Basis, pole: Vector3, twist := 0.7) -> void:
	var m := limbs[k]
	var reach := m.l1 + m.l2 - 0.004
	var to := wrist_pos - shoulder
	if to.length() > reach:                 # 够不到时肩膀前送
		shoulder = wrist_pos - to.normalized() * reach
	limb(k, shoulder, wrist_pos, pole, r, twist)
	set_pose(m.c, Transform3D(r * m.rc, wrist_pos))

## 手指握持。curl: 食指/中指/无名指/小指 各 3 节弯曲角（度），可带第 4 项张开角；thumb: [内收, 外展, 弯曲1, 弯曲2]
func fingers(k: int, curl: Array, thumb: Array) -> void:
	var s: String = SIDE[k]
	var ax := hf[k].cross(hn[k]).normalized()
	for f in 4:
		for j in 3:
			var i := digits[k][f * 3 + j]
			var r := Basis(ax, deg_to_rad(float(curl[f][j])))
			if j == 0 and curl[f].size() > 3:
				r = Basis(hn[k], deg_to_rad(float(curl[f][3]))) * r
			sk.set_bone_pose_rotation(i, (rest[par[i]].basis.inverse() * r * rest[i].basis).get_rotation_quaternion())
	var td := (at("thumb_03_" + s) - at("thumb_01_" + s)).normalized()
	var tax := td.cross(hn[k]).normalized()
	var rs := [Basis(hf[k], deg_to_rad(float(thumb[0])) * (1.0 if k == 0 else -1.0)) * Basis(hn[k], deg_to_rad(float(thumb[1])) * (1.0 if k == 0 else -1.0)), Basis(tax, deg_to_rad(float(thumb[2]))), Basis(tax, deg_to_rad(float(thumb[3])))]
	for j in 3:
		var i := digits[k][12 + j]
		sk.set_bone_pose_rotation(i, (rest[par[i]].basis.inverse() * rs[j] * rest[i].basis).get_rotation_quaternion())

## 两种手指姿势 [curl, thumb] 之间插值
static func mix(a: Array, b: Array, t: float) -> Array:
	if t <= 0.0:
		return a
	if t >= 1.0:
		return b
	var c := []
	for f in 4:
		var q := []
		for j in 4:
			q.append(lerpf(a[0][f][j] if j < a[0][f].size() else 0.0, b[0][f][j] if j < b[0][f].size() else 0.0, t))
		c.append(q)
	var h := []
	for j in 4:
		h.append(lerpf(a[1][j], b[1][j], t))
	return [c, h]

# ---------- 预设握姿 ----------
const FLAT := [[[14, 16, 10], [16, 18, 10], [18, 20, 12], [22, 22, 14]], [8, 0, 8, 8]]              # 闲着的手

static var _scenes := {}

## 载入带骨骼的角色网格并套上贴图材质
static func load_model(id: String, tune := Callable()) -> Array:
	var p := "res://assets/characters/%s" % id
	if not _scenes.has(id):
		_scenes[id] = [load(p + ".glb"), pbr(p)]
		if tune.is_valid():
			tune.call(_scenes[id][1])
	var root: Node3D = _scenes[id][0].instantiate()
	var s: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	var m: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	m.material_override = _scenes[id][1]
	var r := HumanRig.new()
	r.setup(s)
	return [root, r, m]

## 由 _col/_orm/_nrm 三张贴图生成材质；nrm 为借用别人的法线贴图
static func pbr(p: String, nrm := "") -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(p + "_col.jpg")
	var orm: Texture2D = load(p + "_orm.jpg")
	m.roughness_texture = orm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.metallic_texture = orm
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.metallic = 1.0
	m.ao_enabled = true
	m.ao_texture = orm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.normal_enabled = true
	m.normal_texture = load((p if nrm == "" else nrm) + "_nrm.jpg")
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if p.contains("characters") and not p.contains("arms"):
		# 暗处也要看得清敌人：轻微轮廓光 + 极弱自发光
		m.rim_enabled = true
		m.rim = 0.35
		m.rim_tint = 0.6
		m.emission_enabled = true
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		m.emission = Color.WHITE
		m.emission_texture = m.albedo_texture
		m.emission_energy_multiplier = 0.06
		m.albedo_color = Color(1.12, 1.12, 1.12)
	return m
