class_name Effects
extends Node3D
## 所有短时特效：一个 MultiMesh 软粒子系统、弹孔、曳光、枪口焰、弹壳、烟雾云。

const MAXP := 900
const MARKS := 220
const TRACERS := 28

var _mm: MultiMesh
var _p: Array = []            # [pos, vel, size, grow, life, maxlife, color, drag, grav, rot, vrot, seed, emis, kind]
var _marks: MultiMesh
var _mark_i := 0
var _tracers: Array = []      # [node, from, dir, len, t]
var _tr_i := 0
var _flash_nodes: Array = []
var _fi := 0
var _lights: Array = []
var _li := 0
var _shells: Array = []
var _si := 0
var shake := 0.0
var noise: NoiseTexture2D
var quality := 1
var _smoke_nodes: Array = []
var _fires := {}               # uid -> {node, mm, pts, t, life, out, lights, scorch, snd}

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	quality = Settings.quality
	noise = NoiseTexture2D.new()
	noise.width = 128
	noise.height = 128
	noise.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	fn.fractal_octaves = 4
	noise.noise = fn
	_mm = _make_mm(MAXP, _particle_mat(0.35))
	# 弹孔
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _hole_tex()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.render_priority = 1
	q.material = mat
	_marks = MultiMesh.new()
	_marks.transform_format = MultiMesh.TRANSFORM_3D
	_marks.use_colors = true
	_marks.mesh = q
	_marks.instance_count = MARKS
	for i in MARKS:
		_marks.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _marks
	mi.custom_aabb = AABB(Vector3(-50, -60, -50), Vector3(200, 120, 200))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# 曳光
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color(1.0, 0.82, 0.45, 0.7)
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var tb := BoxMesh.new()
	tb.size = Vector3(0.012, 0.012, 1.0)
	tb.material = tm
	for i in TRACERS:
		var n := MeshInstance3D.new()
		n.mesh = tb
		n.visible = false
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)
		_tracers.append([n, Vector3.ZERO, Vector3.FORWARD, 0.0, 9.0])
	for i in 6:
		var l := OmniLight3D.new()
		l.visible = false
		l.shadow_enabled = false
		add_child(l)
		_lights.append([l, 0.0, 1.0, 1.0])
	# 弹壳
	var sm := MeshKit.cylinder(0.004, 0.0045, 0.028, 6)
	var smat := MeshKit.mat(Color(0.80, 0.58, 0.24), 0.3, 0.85)
	for i in 24:
		var n := MeshInstance3D.new()
		n.mesh = sm
		n.material_override = smat
		n.visible = false
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)
		_shells.append([n, Vector3.ZERO, Vector3.ZERO, 9.0, 0.0])

func _particle_mat(soft: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/particle.gdshader")
	m.set_shader_parameter("noise_tex", noise)
	m.set_shader_parameter("soft", soft)
	return m

func _make_mm(n: int, mat: Material) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	q.material = mat
	mm.mesh = q
	mm.instance_count = n
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-50, -20, -50), Vector3(200, 80, 200))
	add_child(mi)
	return mm

func _hole_tex() -> ImageTexture:
	var im := Image.create(32, 32, true, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var r := Vector2(x - 15.5, y - 15.5).length() / 15.5
			var j := 0.08 * sin(atan2(y - 15.5, x - 15.5) * 7.0)
			var core := smoothstep(0.42 + j, 0.30 + j, r)
			var ring := smoothstep(1.0, 0.4, r + j) * 0.45
			var v := lerpf(0.35, 0.03, core)
			im.set_pixel(x, y, Color(v, v, v, maxf(core, ring)))
	im.generate_mipmaps()
	return ImageTexture.create_from_image(im)

func clear() -> void:
	_p.clear()
	for i in MARKS:
		_marks.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -50, 0)))
	for s: Array in _smoke_nodes:
		s[0].queue_free()
	_smoke_nodes.clear()
	for f: Dictionary in _fires.values():
		f.node.queue_free()
	_fires.clear()
	for s: Array in _shells:
		s[0].visible = false
	shake = 0.0

func puff(pos: Vector3, vel: Vector3, size: float, grow: float, life: float, col: Color, drag := 2.0, grav := 0.0, emis := 0.0, kind := 0.0) -> void:
	if _p.size() >= MAXP:
		_p.pop_front()
	_p.append([pos, vel, size, grow, life, life, col, drag, grav, randf() * TAU, randf_range(-1.2, 1.2), randf(), emis, kind])

func light(pos: Vector3, col: Color, energy: float, rng: float, t: float) -> void:
	var l: Array = _lights[_li]
	_li = (_li + 1) % _lights.size()
	var o: OmniLight3D = l[0]
	o.position = pos
	o.light_color = col
	o.omni_range = rng
	o.light_energy = energy
	o.visible = true
	l[1] = t
	l[2] = t
	l[3] = energy

func impact(pos: Vector3, n: Vector3, mat: String, dir: Vector3) -> void:
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	var b := Basis.looking_at(-n, up).rotated(n, randf() * TAU)
	var s := randf_range(0.075, 0.10) * (0.8 if mat == "metal" else 1.0)
	_marks.set_instance_transform(_mark_i, Transform3D(b.scaled_local(Vector3.ONE * s), pos + n * 0.004))
	var tint := {"wood": Color(0.9, 0.65, 0.42), "metal": Color(0.6, 0.62, 0.66), "sand": Color(0.8, 0.7, 0.52), "snow": Color(0.93, 0.95, 1.0)}.get(mat, Color(0.85, 0.78, 0.66)) as Color
	_marks.set_instance_color(_mark_i, tint)
	_mark_i = (_mark_i + 1) % MARKS
	var refl := dir.bounce(n)
	if mat == "metal":
		for i in 6:
			puff(pos + n * 0.02, (refl + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.7) * randf_range(2, 6), 0.012, 0, randf_range(0.1, 0.25), Color(1, 0.75, 0.35), 1.0, 9.0, 1.0, 1.0)
	else:
		var c := tint * Color(1, 1, 1, 0.55)
		for i in 3:
			puff(pos + n * 0.05, n * randf_range(0.6, 2.2) + Vector3(randf_range(-0.4, 0.4), randf_range(0, 0.5), randf_range(-0.4, 0.4)), 0.06, randf_range(0.35, 0.6), randf_range(0.35, 0.7), c, 4.0, 0.4)
		for i in 4:
			puff(pos + n * 0.02, (n + Vector3(randf_range(-1, 1), randf_range(0, 1), randf_range(-1, 1)) * 0.6) * randf_range(1.2, 3.2), randf_range(0.008, 0.018), 0, randf_range(0.3, 0.5), tint * Color(0.6, 0.6, 0.6), 0.5, 12.0, 0.0, 1.0)

func blood(pos: Vector3, dir: Vector3, amount: float) -> void:
	for i in int(3 + amount * 5):
		puff(pos, dir * randf_range(0.5, 2.6) + Vector3(randf_range(-0.7, 0.7), randf_range(-0.2, 0.9), randf_range(-0.7, 0.7)), 0.05, 0.28, randf_range(0.25, 0.5), Color(0.38, 0.03, 0.025, 0.6), 3.0, 3.0)

func helmet_spark(pos: Vector3, dir: Vector3) -> void:
	for i in 9:
		puff(pos, (-dir + Vector3(randf_range(-1, 1), randf_range(-0.5, 1), randf_range(-1, 1))) * randf_range(1.5, 4.5), 0.012, 0, randf_range(0.1, 0.25), Color(1, 0.8, 0.45), 1.0, 8.0, 1.0, 1.0)

## 子弹打在盾牌上：一簇往回弹的火星和一点碎屑
func shield_spark(pos: Vector3, dir: Vector3) -> void:
	for i in 12:
		var v := (-dir + Vector3(randf_range(-1, 1), randf_range(-0.6, 1.0), randf_range(-1, 1)) * 0.9) * randf_range(2.0, 6.5)
		puff(pos, v, randf_range(0.008, 0.015), 0, randf_range(0.10, 0.28), Color(1, 0.82, 0.48), 1.5, 9.0, 1.0, 1.0)
	puff(pos - dir * 0.03, -dir * 0.6, 0.05, 0.5, 0.05, Color(1.0, 0.86, 0.6, 0.9), 0.0, 0.0, 1.0)
	puff(pos - dir * 0.05, -dir * 0.8, 0.05, 0.4, 0.35, Color(0.55, 0.55, 0.57, 0.30), 3.0, -0.2)
	light(pos - dir * 0.15, Color(1.0, 0.8, 0.5), 0.8, 3.0, 0.05)

func tracer(from: Vector3, to: Vector3) -> void:
	var l := from.distance_to(to)
	if l < 4.0:
		return
	var t: Array = _tracers[_tr_i]
	_tr_i = (_tr_i + 1) % TRACERS
	t[1] = from
	t[2] = (to - from) / l
	t[3] = l
	t[4] = 0.0

func muzzle(pos: Vector3, dir: Vector3, size: float, suppressed: bool) -> void:
	if suppressed:
		puff(pos + dir * 0.05, dir * 1.2, 0.05, 0.4, 0.22, Color(0.75, 0.73, 0.7, 0.22), 5.0, -0.3)
		return
	puff(pos + dir * 0.06, dir * 2.0, 0.085 * size, 0.6, 0.045, Color(1.0, 0.70, 0.30, 0.95), 0.0, 0.0, 0.9)
	puff(pos + dir * 0.15, dir * 3.0, 0.05 * size, 0.5, 0.04, Color(1.0, 0.85, 0.55, 0.95), 0.0, 0.0, 1.0)
	puff(pos + dir * 0.12, dir * 1.5 + Vector3(0, 0.3, 0), 0.05, 0.5, 0.35, Color(0.72, 0.69, 0.64, 0.16), 4.0, -0.3)
	light(pos + dir * 0.2, Color(1.0, 0.72, 0.38), 1.6 * size, 5.0, 0.05)

func shell(pos: Vector3, vel: Vector3, scale_ := 1.0) -> void:
	var s: Array = _shells[_si]
	_si = (_si + 1) % _shells.size()
	s[0].visible = true
	s[0].position = pos
	s[0].scale = Vector3.ONE * scale_
	s[1] = vel
	s[2] = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
	s[3] = 0.0
	s[4] = pos.y - 1.55

func explosion(pos: Vector3, big: bool) -> void:
	var k := 3.0 if big else 1.0
	light(pos + Vector3.UP * 0.8, Color(1.0, 0.65, 0.3), 6.0 * k, 14.0 * k, 0.35 * (2.0 if big else 1.0))
	for i in int(20 * (2.0 if big else 1.0)):
		var d := Vector3(randf_range(-1, 1), randf_range(-0.1, 1.2), randf_range(-1, 1)).normalized()
		puff(pos + d * 0.3 * k, d * randf_range(3, 9) * k, 0.4 * k, 2.4 * k, randf_range(0.16, 0.34) * k, Color(1.0, randf_range(0.30, 0.55), 0.10, 0.92), 6.0, -1.0, 0.22)
	for i in int(22 * (2.0 if big else 1.0)):
		var d := Vector3(randf_range(-1, 1), randf_range(0.0, 1.0), randf_range(-1, 1)).normalized()
		var g := randf_range(0.16, 0.36)
		puff(pos + d * 0.4 * k, d * randf_range(1.5, 5.5) * k, 0.55 * k, 1.1 * k, randf_range(1.2, 2.8) * k * 0.7, Color(g, g * 0.92, g * 0.84, 0.62), 3.2, -0.5)
	for i in 26:
		var d := Vector3(randf_range(-1, 1), randf_range(0.2, 1.3), randf_range(-1, 1)).normalized()
		puff(pos, d * randf_range(6, 16), 0.022, 0, randf_range(0.4, 0.9), Color(1, 0.7, 0.3) if i % 2 else Color(0.25, 0.2, 0.15), 1.0, 14.0, 0.8 if i % 2 else 0.0, 1.0)

## 墙塌了：dir 一侧涌出一团灰
func rubble(o: Vector3, dir: Vector3, snowy: bool) -> void:
	var side := dir.cross(Vector3.UP)
	var col := Color(0.62, 0.61, 0.60, 0.5) if snowy else Color(0.60, 0.50, 0.40, 0.55)
	for i in 26:
		var p := o + side * randf_range(-0.9, 0.9) + Vector3.UP * randf_range(0.1, 2.5)
		puff(p, dir * randf_range(-0.8, 4.5) + Vector3(randf_range(-0.6, 0.6), randf_range(-0.2, 0.8), randf_range(-0.6, 0.6)), 0.5, randf_range(0.7, 1.3), randf_range(1.6, 3.6), col * Color(1, 1, 1, randf_range(0.6, 1.0)), 2.6, -0.1)
	for i in 30:
		puff(o + side * randf_range(-0.9, 0.9) + Vector3.UP * randf_range(0.4, 2.5), dir * randf_range(1.0, 8.0) + Vector3(randf_range(-1, 1), randf_range(0, 2.5), randf_range(-1, 1)), randf_range(0.015, 0.04), 0, randf_range(0.5, 1.1), col * Color(0.6, 0.55, 0.5, 2.0), 0.6, 12.0, 0.0, 1.0)

func flash_burst(pos: Vector3) -> void:
	light(pos, Color(0.95, 0.97, 1.0), 40.0, 26.0, 0.18)
	puff(pos, Vector3.ZERO, 0.8, 6.0, 0.12, Color(1, 1, 1, 1), 0.0, 0.0, 1.0)
	for i in 8:
		puff(pos, Vector3(randf_range(-1, 1), randf_range(0, 1), randf_range(-1, 1)) * 1.5, 0.25, 0.7, randf_range(0.8, 1.5), Color(0.85, 0.85, 0.87, 0.35), 3.0, -0.4)

## 烟雾弹云团，返回节点；由 Game 管理寿命
func smoke_cloud(pos: Vector3, life: float) -> void:
	var n: int = [34, 52, 72][quality]
	var mm := _make_mm(n, _particle_mat(0.8))
	var pts: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pos)
	for i in n:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1.0), rng.randf_range(-1, 1))
		d = d.limit_length(1.0)
		if d.length() < 0.35 and i % 3 != 0:
			d = d.normalized() * rng.randf_range(0.5, 0.95)
		var p := d * Vector3(3.0, 2.2, 3.0)
		p.y = maxf(p.y + 1.3, 0.35)
		pts.append([p, rng.randf_range(1.35, 1.95), rng.randf() * TAU, rng.randf(), rng.randf_range(0.60, 0.74)])
	mm.visible_instance_count = n
	_smoke_nodes.append([get_child(get_child_count() - 1), mm, pts, pos, 0.0, life])

# ---------- 地面火焰 ----------

static var _flame_mat: ShaderMaterial
static var _scorch_mat: ShaderMaterial

## 一片火：每个着火点几条火舌（竖直朝向镜头的面片），地上一块焦痕与余烬，两盏跳动的灯
func fire(uid: int, pts: PackedVector3Array, life: float, age := 0.0) -> void:
	if _flame_mat == null:
		_flame_mat = ShaderMaterial.new()
		_flame_mat.shader = load("res://shaders/fire.gdshader")
		_scorch_mat = ShaderMaterial.new()
		_scorch_mat.shader = load("res://shaders/scorch.gdshader")
		_scorch_mat.render_priority = -1
	_flame_mat.set_shader_parameter("noise_tex", noise)
	_scorch_mat.set_shader_parameter("noise_tex", noise)
	var root := Node3D.new()
	add_child(root)
	root.global_position = pts[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = uid
	var per: int = [2, 3, 4][quality]
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.center_offset = Vector3(0, 0.5, 0)
	q.material = _flame_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = pts.size() * per
	var on: Array[float] = []
	for i in pts.size():
		var d := pts[i].distance_to(pts[0])
		for k in per:
			var o := Vector3(rng.randf_range(-0.42, 0.42), -0.04, rng.randf_range(-0.42, 0.42))
			var edge := 1.0 - 0.45 * clampf(d / 3.3, 0.0, 1.0)
			var h := rng.randf_range(0.85, 1.75) * edge * (1.0 if k < 2 else 0.6)
			mm.set_instance_transform(i * per + k, Transform3D(Basis.from_scale(Vector3(h * rng.randf_range(0.62, 0.85), h, 1.0)), pts[i] - pts[0] + o))
			on.append(d * 0.28 + rng.randf_range(0.0, 0.18))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-5, -2, -5), Vector3(10, 6, 10))
	root.add_child(mi)
	# 焦痕：贴着地面的小方片，台阶和坡道上各自贴合
	var sq := QuadMesh.new()
	sq.size = Vector2(1.9, 1.9)
	sq.orientation = PlaneMesh.FACE_Y
	sq.material = _scorch_mat
	var sm := MultiMesh.new()
	sm.transform_format = MultiMesh.TRANSFORM_3D
	sm.use_custom_data = true
	sm.mesh = sq
	sm.instance_count = pts.size()
	for i in pts.size():
		var n := _floor_normal(pts[i])
		var b := Basis(Quaternion(Vector3.UP, n)) * Basis(Vector3.UP, rng.randf() * TAU)
		sm.set_instance_transform(i, Transform3D(b, pts[i] - pts[0] + n * (0.012 + 0.0007 * i)))
	var si := MultiMeshInstance3D.new()
	si.multimesh = sm
	si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	si.custom_aabb = mi.custom_aabb
	root.add_child(si)
	var lights: Array[OmniLight3D] = []
	for i in (1 if quality == 0 else 2):
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.50, 0.17)
		l.omni_range = 9.0
		l.omni_attenuation = 1.3
		l.light_energy = 0.0
		l.shadow_enabled = i == 0 and quality == 2
		root.add_child(l)
		l.position = Vector3(0.0, 0.9, 0.0) if i == 0 else Vector3(rng.randf_range(-1.2, 1.2), 0.6, rng.randf_range(-1.2, 1.2))
		lights.append(l)
	_fires[uid] = {node = root, mm = mm, sm = sm, on = on, per = per, pts = pts, t = age, end = age + life, out = -1.0, lights = lights, snd = 0.0, puff = 0.0}
	if age < 0.5:
		for i in 14:
			var d := Vector3(randf_range(-1, 1), randf_range(0.2, 1.2), randf_range(-1, 1)).normalized()
			puff(pts[0] + Vector3.UP * 0.2, d * randf_range(2, 5), 0.25, 1.6, randf_range(0.2, 0.4), Color(1.0, randf_range(0.35, 0.55), 0.12, 0.85), 5.0, -1.5, 0.35)
	_fire_step(_fires[uid], 0.0)

func fire_out(uid: int) -> void:
	if _fires.has(uid) and _fires[uid].out < 0.0:
		_fires[uid].out = 0.0
		for p: Vector3 in _fires[uid].pts:
			puff(p + Vector3.UP * 0.3, Vector3(randf_range(-0.3, 0.3), randf_range(0.6, 1.4), randf_range(-0.3, 0.3)), 0.22, 0.6, randf_range(0.6, 1.3), Color(0.72, 0.71, 0.70, 0.20), 1.5, -0.3)

## 没能烧起来：一团白汽
func fizz(pos: Vector3) -> void:
	for i in 8:
		puff(pos, Vector3(randf_range(-0.8, 0.8), randf_range(0.2, 1.2), randf_range(-0.8, 0.8)), 0.2, 0.8, randf_range(0.5, 1.0), Color(0.6, 0.58, 0.56, 0.45), 2.0, -0.3)

func _floor_normal(p: Vector3) -> Vector3:
	var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.3, p + Vector3.DOWN * 0.3, 1))
	return h.normal if not h.is_empty() and h.normal.y > 0.6 else Vector3.UP

const SCORCH_FADE := 6.0

## 返回 false 表示已彻底结束
func _fire_step(f: Dictionary, dt: float) -> bool:
	f.t += dt
	if f.out >= 0.0:
		f.out += dt
	var left: float = f.end - f.t
	var die := clampf(left / 0.9 + 0.12, 0.0, 1.0) if left > -0.2 else 0.0
	if f.out >= 0.0:
		die = minf(die, 1.0 - f.out / 0.35)
	die = maxf(die, 0.0)
	var over: float = maxf(-left, f.out)
	if over > SCORCH_FADE:
		return false
	for i in f.on.size():
		var grow := smoothstep(0.0, 0.45, f.t - f.on[i])
		f.mm.set_instance_custom_data(i, Color(float(i) * 0.3819, grow * die, 0, 0))
	var fade := 1.0 - smoothstep(SCORCH_FADE * 0.4, SCORCH_FADE, over)
	for i in f.pts.size():
		var grow := smoothstep(0.0, 0.7, f.t - f.on[i * f.per])
		f.sm.set_instance_custom_data(i, Color(float(i) * 0.217, grow * fade, die * grow, 0))
	for i in f.lights.size():
		var l: OmniLight3D = f.lights[i]
		var fl := 0.80 + 0.13 * sin(f.t * 11.3 + i * 2.1) + 0.10 * sin(f.t * 23.7 + i * 4.0) + 0.06 * sin(f.t * 41.0)
		l.light_energy = 2.6 * fl * die * smoothstep(0.0, 0.8, f.t)
		l.visible = l.light_energy > 0.01
	if die <= 0.0:
		return true
	f.snd -= dt
	if f.snd <= 0.0 and left > 0.6:
		f.snd = 1.5
		Sfx.play("fire_loop", f.node.global_position + Vector3.UP * 0.4, 38.0, -2.0, 0.06)
	f.puff -= dt
	if f.puff <= 0.0:
		f.puff = 0.045
		var p: Vector3 = f.pts[randi() % f.pts.size()]
		if randf() < 0.55:
			puff(p + Vector3(randf_range(-0.4, 0.4), 0.3, randf_range(-0.4, 0.4)), Vector3(randf_range(-0.5, 0.5), randf_range(1.6, 3.4), randf_range(-0.5, 0.5)), randf_range(0.007, 0.014), 0, randf_range(0.6, 1.3), Color(1.0, 0.55, 0.18), 0.6, -0.4, 1.0, 1.0)
		else:
			puff(p + Vector3(0, 1.0, 0), Vector3(randf_range(-0.3, 0.3), randf_range(1.0, 1.8), randf_range(-0.3, 0.3)), 0.28, 0.55, randf_range(1.2, 2.0), Color(0.10, 0.095, 0.09, 0.26), 0.8, -0.2)
	return true

func _process(dt: float) -> void:
	for uid: int in _fires.keys():
		if not _fire_step(_fires[uid], dt):
			_fires[uid].node.queue_free()
			_fires.erase(uid)
	shake = maxf(0.0, shake - dt * 1.6)
	# 粒子
	var i := 0
	while i < _p.size():
		var p: Array = _p[i]
		p[4] -= dt
		if p[4] <= 0.0:
			_p[i] = _p[-1]
			_p.pop_back()
			continue
		p[1] = p[1] * maxf(0.0, 1.0 - p[7] * dt)
		p[1].y -= p[8] * dt
		p[0] += p[1] * dt
		p[2] += p[3] * dt
		p[9] += p[10] * dt
		i += 1
	_mm.visible_instance_count = _p.size()
	for j in _p.size():
		var p: Array = _p[j]
		_mm.set_instance_transform(j, Transform3D(Basis.from_scale(Vector3.ONE * p[2]), p[0]))
		var c: Color = p[6]
		var f: float = p[4] / p[5]
		c.a *= minf(1.0, f * 1.8) if p[13] < 0.5 else 1.0
		_mm.set_instance_color(j, c)
		_mm.set_instance_custom_data(j, Color(p[9], p[11], p[12], p[13]))
	for t: Array in _tracers:
		if t[4] > 1.0:
			t[0].visible = false
			continue
		t[4] += dt
		var head: float = t[4] * 260.0
		var seg := minf(7.0, t[3])
		var tail := maxf(0.0, head - seg)
		head = minf(head, t[3])
		if tail >= t[3]:
			t[4] = 9.0
			t[0].visible = false
			continue
		var ln := maxf(head - tail, 0.05)
		var d: Vector3 = t[2]
		t[0].visible = true
		t[0].transform = Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.98 else Vector3.RIGHT).scaled_local(Vector3(1, 1, ln)), t[1] + d * (tail + ln * 0.5))
	for l: Array in _lights:
		if l[1] > 0.0:
			l[1] -= dt
			l[0].light_energy = l[3] * clampf(l[1] / l[2], 0, 1)
			if l[1] <= 0.0:
				l[0].visible = false
	for s: Array in _shells:
		if s[3] < 2.5 and s[0].visible:
			s[3] += dt
			if s[0].position.y > s[4] + 0.01:
				s[1].y -= 12.0 * dt
				s[0].position += s[1] * dt
				s[0].rotation += s[2] * dt
				if s[0].position.y <= s[4]:
					s[0].position.y = s[4] + 0.02
					s[1] = Vector3(s[1].x * 0.4, -s[1].y * 0.3, s[1].z * 0.4)
					if absf(s[1].y) < 0.4:
						s[0].position.y = s[4] + 0.005
			if s[3] >= 2.5:
				s[0].visible = false
	# 烟雾云
	var k := 0
	while k < _smoke_nodes.size():
		var s: Array = _smoke_nodes[k]
		s[4] += dt
		if s[4] > s[5] + 2.5:
			s[0].queue_free()
			_smoke_nodes.remove_at(k)
			continue
		var grow := 1.0 - pow(1.0 - clampf(s[4] / 0.9, 0, 1), 3.0)
		var fade := 1.0 - smoothstep(s[5] - 0.8, s[5] + 2.5, s[4])
		for j in s[2].size():
			var q: Array = s[2][j]
			var w := Vector3(sin(s[4] * 0.35 + q[2]), 0.4 * sin(s[4] * 0.27 + q[2] * 2.0), cos(s[4] * 0.31 + q[2])) * 0.16
			s[1].set_instance_transform(j, Transform3D(Basis.from_scale(Vector3.ONE * q[1] * (0.35 + 0.65 * grow)), s[3] + q[0] * grow + w))
			var g: float = q[4]
			s[1].set_instance_color(j, Color(g, g * 0.985, g * 0.96, 0.96 * fade))
			s[1].set_instance_custom_data(j, Color(q[2] + s[4] * 0.06 * (1 if j % 2 else -1), q[3], 0, 0))
		k += 1
