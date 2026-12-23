class_name GameMap
extends Node3D
## 原创地图「赤砂镇」。布局以 2m 格子描述（x 向东，z 向南），几何、碰撞与导航全部由代码生成。

const W := 40
const H := 44
const CELL := 2.0
const ROOF_Y := 3.3

## 开凿矩形：[x, z, w, h, 有顶, 铺石]
const CARVE := [
	[14, 2, 12, 6, 0, 1],   # CT 出生
	[26, 3, 3, 3, 0, 1],    # CT→A
	[11, 3, 3, 3, 0, 1],    # CT→B
	[28, 2, 10, 12, 0, 1],  # A 区
	[2, 2, 10, 11, 0, 1],   # B 区
	[18, 8, 4, 2, 0, 1],    # CT→中路
	[18, 10, 3, 1, 0, 1],   # 中路大门
	[16, 11, 8, 12, 0, 1],  # 中路
	[18, 23, 4, 12, 0, 0],  # 下中路
	[17, 27, 6, 6, 0, 0],   # 下中路加宽
	[13, 35, 14, 7, 0, 0],  # T 出生
	[27, 37, 11, 4, 0, 0],  # T→长道
	[34, 34, 2, 3, 0, 0],   # 长道门
	[33, 14, 5, 20, 0, 0],  # A 大道
	[30, 24, 3, 5, 0, 0],   # 大道凹室
	[24, 16, 7, 3, 0, 1],   # A 小道
	[28, 14, 3, 2, 0, 1],
	[3, 37, 10, 3, 0, 0],   # T→B
	[3, 22, 4, 15, 1, 1],   # B 隧道
	[3, 13, 3, 9, 0, 0],    # B 小巷
	[7, 25, 4, 5, 1, 1],    # 暗室
	[11, 27, 7, 2, 1, 1],   # 暗室→下中路
	[8, 17, 8, 3, 1, 1],    # 中路→B
	[8, 13, 3, 4, 0, 1],
]
## 实心回填（打断视线的小楼）
const FILL := [[19, 30, 2, 2]]
## 高台：[x, z, w, h, 高度]
const PLATFORMS := [
	[27, 16, 4, 3, 1.4], [28, 14, 3, 2, 1.4],
	[32, 3, 5, 5, 1.2], [2, 2, 3, 2, 1.2],
]
## 坡道：[x, z, w, h, 上坡朝向(0北 1东 2南 3西), 高度]
const RAMPS := [
	[24, 16, 3, 3, 1, 1.4], [28, 12, 3, 2, 2, 1.4],
	[33, 8, 2, 2, 0, 1.2], [30, 5, 2, 2, 1, 1.2], [5, 2, 2, 2, 3, 1.2],
]
## 拱梁：[x, z, w, h, 底高, 顶高]
const LINTELS := [
	[27, 3, 0.8, 3, 3.7, 5.2], [12, 3, 0.8, 3, 3.7, 5.2],
	[18, 10, 3, 0.8, 3.0, 5.6], [34, 35, 2, 0.8, 3.0, 5.4],
	[27, 37, 0.8, 4, 3.9, 5.4], [24, 16, 0.6, 3, 4.6, 6.0],
	[3, 13, 3, 0.6, 3.0, 4.8], [8, 13, 3, 0.6, 3.4, 5.0],
	[18, 34, 4, 0.7, 3.8, 5.4],
]
const SITE_RECT := [Rect2(62, 5, 13, 15), Rect2(4.5, 7, 13.5, 11.5)]
const AREAS := [
	["CT出生点", 14, 2, 12, 6], ["A连接道", 26, 3, 2, 3], ["B连接道", 12, 3, 2, 3],
	["A区", 28, 2, 10, 12], ["B区", 2, 2, 10, 11], ["中门", 18, 8, 4, 3],
	["中路", 16, 11, 8, 12], ["T出生点", 13, 35, 14, 7], ["下中路", 17, 23, 6, 12],
	["A大道入口", 27, 34, 11, 7], ["A大道", 30, 14, 8, 20], ["A小道", 24, 14, 7, 5],
	["B外围", 3, 37, 10, 3], ["B小巷", 3, 13, 3, 9], ["B隧道", 3, 22, 4, 15],
	["暗室", 7, 25, 11, 5], ["B中连接", 8, 13, 8, 7],
]

const PLASTERS := [
	Color(0.77, 0.65, 0.49), Color(0.82, 0.74, 0.60), Color(0.72, 0.56, 0.41),
	Color(0.85, 0.80, 0.71), Color(0.69, 0.49, 0.36), Color(0.78, 0.70, 0.57), Color(0.74, 0.71, 0.63),
]
const PAINTS := [Color(0.16, 0.38, 0.44), Color(0.20, 0.42, 0.34), Color(0.45, 0.20, 0.14), Color(0.22, 0.32, 0.50)]
const WOOD := Color(0.50, 0.33, 0.19)
const CRATE_GREEN := Color(0.33, 0.35, 0.21)
const WOOD_DARK := Color(0.30, 0.19, 0.11)
const STONE := Color(0.66, 0.57, 0.46)
const SAND := Color(0.66, 0.49, 0.32)

const SIGN_RED := Color(0.60, 0.11, 0.07)
const SIGN_BLUE := Color(0.08, 0.24, 0.44)
## [文字, 位置, 朝向 yaw, 字高(米), 颜色, 是否喷在地面]
const SIGNS := [
	["A", Vector3(68.6, 4.0, 4.0), 0.0, 2.6, SIGN_RED, false],
	["B", Vector3(4.0, 3.6, 17.0), PI / 2, 2.6, SIGN_BLUE, false],
	["B", Vector3(14.0, 3.6, 4.0), 0.0, 2.2, SIGN_BLUE, false],
	["A", Vector3(67.6, 1.2, 14.0), 0.0, 2.6, SIGN_RED, true],
	["B", Vector3(13.4, 0, 14.6), 0.0, 3.2, SIGN_BLUE, true],
	["← A", Vector3(48.0, 3.0, 30.0), -PI / 2, 0.9, SIGN_RED, false],
	["B →", Vector3(32.0, 3.0, 31.6), PI / 2, 0.9, SIGN_BLUE, false],
	["← A", Vector3(66.0, 2.6, 82.0), PI, 1.0, SIGN_RED, false],
	["B →", Vector3(20.0, 2.6, 80.0), PI, 1.0, SIGN_BLUE, false],
	["A", Vector3(76.0, 3.0, 44.0), -PI / 2, 1.4, SIGN_RED, false],
	["B", Vector3(6.0, 2.2, 52.0), PI / 2, 1.1, SIGN_BLUE, false],
]

var environment: Environment
var sun: DirectionalLight3D
var nav_region: NavigationRegion3D

var _floor := PackedByteArray()
var _paved := PackedByteArray()
var _block := PackedInt32Array()
var _blocks: Array[Dictionary] = []
var _batch: MeshKit.Batch
var _stone_body: StaticBody3D
var _nav_src := NavigationMeshSourceGeometryData3D.new()
var _prop_rects: Array = []
var _lamps: Array[OmniLight3D] = []
var _batch_nodes: Array[Array] = []
var _surf_mats: Array[ShaderMaterial] = []
var _noise_tex: ImageTexture
var _rng := RandomNumberGenerator.new()


# ───────────────────────── 查询接口 ─────────────────────────

func is_floor(cx: int, cz: int) -> bool:
	return cx >= 0 and cz >= 0 and cx < W and cz < H and _floor[cz * W + cx] > 0


func is_roofed(cx: int, cz: int) -> bool:
	return cx >= 0 and cz >= 0 and cx < W and cz < H and _floor[cz * W + cx] == 2


func floor_height(p: Vector3) -> float:
	var x := p.x / CELL
	var z := p.z / CELL
	var y := 0.0
	for r: Array in PLATFORMS:
		if x >= r[0] and x <= r[0] + r[2] and z >= r[1] and z <= r[1] + r[3]:
			y = maxf(y, r[4])
	for r: Array in RAMPS:
		if x >= r[0] and x <= r[0] + r[2] and z >= r[1] and z <= r[1] + r[3]:
			var t := 0.0
			match int(r[4]):
				0: t = (r[1] + r[3] - z) / r[3]
				1: t = (x - r[0]) / r[2]
				2: t = (z - r[1]) / r[3]
				3: t = (r[0] + r[2] - x) / r[2]
			y = maxf(y, r[5] * t)
	return y


func spawns(team: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for z: float in ([38.4, 39.9] if team == 0 else [3.1, 4.7]):
		for i in 5:
			out.append(_c((16.4 if team == 0 else 16.2) + i * 1.9, z))
	return out


func spawn_yaw(team: int) -> float:
	return 0.0 if team == 0 else PI


func site_at(p: Vector3) -> int:
	for i in 2:
		if (SITE_RECT[i] as Rect2).has_point(Vector2(p.x, p.z)) and is_floor(int(p.x / CELL), int(p.z / CELL)):
			return i
	return -1


func site_center(i: int) -> Vector3:
	return _c(34.3, 5.6) if i == 0 else _c(5.6, 7.9)


func plant_spots(i: int) -> Array[Vector3]:
	var l: Array = [[34.3, 5.6], [35.6, 4.0], [33.0, 6.9], [36.2, 9.2], [32.0, 9.0]] if i == 0 \
		else [[5.6, 7.9], [3.2, 7.4], [7.9, 6.2], [6.2, 4.9], [3.2, 5.0]]
	return _path(l)


func in_buy_zone(p: Vector3, team: int) -> bool:
	var r := Rect2(26, 70, 28, 14) if team == 0 else Rect2(28, 4, 24, 12)
	return r.has_point(Vector2(p.x, p.z))


func routes(site: int) -> Array:
	if site == 0:
		return [
			_path([[26.5, 38.6], [35.0, 38.0], [35.0, 34.5], [34.6, 29.0], [35.4, 21.5], [35.0, 15.0], [34.6, 12.3]]),
			_path([[21.6, 34.0], [21.8, 30.5], [20.0, 25.0], [21.0, 19.0], [25.0, 17.5], [29.3, 17.5], [29.4, 14.0], [29.4, 11.2]]),
		]
	return [
		_path([[12.0, 38.5], [5.0, 38.0], [5.0, 31.0], [5.2, 23.5], [4.5, 17.0], [4.5, 11.5]]),
		_path([[18.4, 34.0], [18.2, 30.5], [20.0, 25.0], [18.0, 19.5], [12.0, 18.5], [9.4, 16.0], [9.4, 11.8]]),
		_path([[18.4, 34.0], [18.2, 29.0], [12.5, 28.0], [8.6, 27.0], [5.4, 24.0], [4.5, 17.0], [4.5, 11.5]]),
	]


## zone: 0=A 1=B 2=中路
func hold_spots(zone: int) -> Array:
	var l: Array
	match zone:
		0: l = [
			[36.3, 4.0, 35.0, 14.5], [32.6, 3.6, 29.5, 13.0], [30.0, 3.2, 29.5, 13.0], [34.9, 9.9, 34.6, 15.5],
			[31.6, 10.8, 29.5, 13.5], [33.0, 7.4, 34.6, 14.5], [30.4, 8.6, 29.5, 13.0],
		]
		1: l = [
			[2.8, 2.8, 4.5, 13.0], [8.6, 3.0, 9.4, 13.0], [10.9, 7.4, 4.5, 12.6], [2.7, 9.6, 9.4, 13.0],
			[7.6, 3.4, 4.5, 13.0], [10.9, 4.0, 9.4, 13.0], [11.0, 10.8, 8.9, 13.4],
		]
		_: l = [
			[19.5, 8.7, 19.5, 20.0], [16.6, 13.4, 20.0, 24.0], [23.2, 14.2, 20.0, 24.0], [17.0, 20.9, 20.0, 25.0],
			[28.4, 17.0, 23.5, 17.5], [14.5, 18.5, 18.0, 18.5], [23.2, 21.4, 20.6, 24.0],
		]
	return l.map(func(a: Array) -> Dictionary:
		return {pos = _c(a[0], a[1]), look = _c(a[2], a[3]) + Vector3.UP * 1.5})


func area_name(p: Vector3) -> String:
	var x := p.x / CELL
	var z := p.z / CELL
	for a: Array in AREAS:
		if x >= a[1] and x < a[1] + a[3] and z >= a[2] and z < a[2] + a[4]:
			return a[0]
	return ""


func radar_texture() -> ImageTexture:
	var img := Image.create(W * 8, H * 8, false, Image.FORMAT_RGBA8)
	for cz in H:
		for cx in W:
			if not is_floor(cx, cz):
				continue
			var c := Color(0.80, 0.74, 0.64, 0.62)
			if is_roofed(cx, cz):
				c = Color(0.55, 0.52, 0.48, 0.62)
			elif floor_height(Vector3(cx + 0.5, 0, cz + 0.5) * CELL) > 0.3:
				c = Color(0.92, 0.86, 0.75, 0.68)
			var s := site_at(Vector3(cx + 0.5, 0, cz + 0.5) * CELL)
			if s >= 0:
				c = c.lerp(Color(0.92, 0.36, 0.22, 0.72) if s == 0 else Color(0.26, 0.56, 0.92, 0.72), 0.55)
			img.fill_rect(Rect2i(cx * 8, cz * 8, 8, 8), c)
	for r: Array in _prop_rects:
		var ce: Vector3 = r[0]
		var sz: Vector3 = r[1] * 4.0
		var rot := absf(sin(r[2]))
		var wx := maxf(lerpf(sz.x, sz.z, rot), 2.0)
		var wz := maxf(lerpf(sz.z, sz.x, rot), 2.0)
		img.fill_rect(Rect2i(int(ce.x * 4.0 - wx * 0.5), int(ce.z * 4.0 - wz * 0.5), int(wx), int(wz)), Color(0.32, 0.25, 0.18, 0.8))
	var line := Color(1.0, 0.97, 0.9, 0.95)
	for cz in H:
		for cx in W:
			if not is_floor(cx, cz):
				continue
			if not is_floor(cx - 1, cz): img.fill_rect(Rect2i(cx * 8, cz * 8, 1, 8), line)
			if not is_floor(cx + 1, cz): img.fill_rect(Rect2i(cx * 8 + 7, cz * 8, 1, 8), line)
			if not is_floor(cx, cz - 1): img.fill_rect(Rect2i(cx * 8, cz * 8, 8, 1), line)
			if not is_floor(cx, cz + 1): img.fill_rect(Rect2i(cx * 8, cz * 8 + 7, 8, 1), line)
	return ImageTexture.create_from_image(img)


## 0 低 / 1 中 / 2 高
func apply_quality(q: int) -> void:
	# 级联范围按 40m 内角色阴影清晰来分配；关闭 PCSS（角直径 0），避免采样噪点抖动
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = [38.0, 50.0, 75.0][q]
	sun.directional_shadow_split_1 = [0.26, 0.13, 0.10][q]
	sun.directional_shadow_split_2 = 0.28
	sun.directional_shadow_split_3 = 0.55
	sun.directional_shadow_blend_splits = q >= 1
	sun.shadow_bias = [0.06, 0.04, 0.03][q]
	sun.shadow_normal_bias = [1.6, 1.2, 1.0][q]
	RenderingServer.directional_shadow_atlas_set_size([3072, 4096, 4096][q], q == 0)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][q])
	environment.ssao_enabled = q >= 1
	environment.glow_enabled = q >= 1
	environment.volumetric_fog_enabled = q >= 2
	for l in _lamps:
		l.shadow_enabled = q >= 2
	for m in _surf_mats:
		m.set_shader_parameter("bump", q >= 1)
	_set_range(MeshKit.Batch.DETAIL, [48.0, 72.0, 0.0][q])
	_set_range(MeshKit.Batch.MICRO, [16.0, 26.0, 40.0][q])


func _set_range(lod: int, dist: float) -> void:
	for mi: MeshInstance3D in _batch_nodes[lod]:
		mi.visibility_range_end = dist


# ───────────────────────── 构建 ─────────────────────────

func build(quality: int) -> void:
	_rng.seed = 7177
	_carve()
	_batch = MeshKit.Batch.new()
	_setup_materials()
	_stone_body = _body("stone")
	_build_ground()
	_build_walls()
	_build_occluder()
	_build_heights()
	_build_buttresses()
	_build_lintels()
	_build_props()
	_build_dressing()
	_build_outside()
	_build_signs()
	_batch.flush(self)
	_batch_nodes = _batch.nodes
	_build_light()
	_bake_nav()
	apply_quality(quality)


func _c(x: float, z: float) -> Vector3:
	var p := Vector3(x * CELL, 0, z * CELL)
	p.y = floor_height(p)
	return p


func _path(l: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for c: Array in l:
		out.append(_c(c[0], c[1]))
	return out


func _carve() -> void:
	_floor.resize(W * H)
	_floor.fill(0)
	_paved.resize(W * H)
	_paved.fill(0)
	for r: Array in CARVE:
		for z in range(r[1], r[1] + r[3]):
			for x in range(r[0], r[0] + r[2]):
				var i: int = z * W + x
				if _floor[i] != 1:
					_floor[i] = 2 if r[4] else 1
				_paved[i] = maxi(_paved[i], r[5])
	for r: Array in FILL:
		for z in range(r[1], r[1] + r[3]):
			for x in range(r[0], r[0] + r[2]):
				_floor[z * W + x] = 0


func _setup_materials() -> void:
	var fn := FastNoiseLite.new()
	fn.seed = 11
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.022
	fn.fractal_octaves = 5
	var img := fn.get_seamless_image(256, 256)
	img.generate_mipmaps()
	_noise_tex = ImageTexture.create_from_image(img)
	var oi := Image.create(W, H, false, Image.FORMAT_RG8)
	for z in H:
		for x in W:
			oi.set_pixel(x, z, Color(1.0 if is_floor(x, z) else 0.0, 1.0 if is_roofed(x, z) else 0.0, 0))
	oi.resize(W * 8, H * 8, Image.INTERPOLATE_BILINEAR)
	var open_tex := ImageTexture.create_from_image(oi)
	var sh: Shader = load("res://shaders/world.gdshader")
	var defs := {
		plaster = [0, 0.95, 0.0], ground = [1, 0.95, 0.0], wood = [2, 0.82, 0.0],
		paint = [3, 0.75, 0.0], metal = [4, 0.55, 0.45],
	}
	for k: String in defs:
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("kind", defs[k][0])
		m.set_shader_parameter("rough", defs[k][1])
		m.set_shader_parameter("metal", defs[k][2])
		m.set_shader_parameter("noise_tex", _noise_tex)
		m.set_shader_parameter("open_tex", open_tex)
		_batch.material(k, m)
		_surf_mats.append(m)
	var glow := StandardMaterial3D.new()
	glow.vertex_color_use_as_albedo = true
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.74, 0.42)
	glow.emission_energy_multiplier = 3.0
	_batch.material("glow", glow)
	var leaf := StandardMaterial3D.new()
	leaf.vertex_color_use_as_albedo = true
	leaf.roughness = 0.7
	leaf.backlight_enabled = true
	leaf.backlight = Color(0.25, 0.32, 0.08)
	_batch.material("leaf", leaf)


# ── 碰撞工具 ──

func _body(mat: String, layer := 1) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	b.set_meta("mat", mat)
	add_child(b)
	return b


func _shape(body: StaticBody3D, shape: Shape3D, xf: Transform3D, nav_mesh: Mesh = null) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	body.add_child(cs)
	if nav_mesh:
		_nav_src.add_faces(nav_mesh.get_faces(), xf)


func _col_box(body: StaticBody3D, center: Vector3, size: Vector3, yaw := 0.0) -> void:
	var s := BoxShape3D.new()
	s.size = size
	_shape(body, s, Transform3D(Basis(Vector3.UP, yaw), center), MeshKit.bevel_box(size, 0.0))


## 独立道具碰撞体；同时登记到雷达。
func _prop_col(mat: String, center: Vector3, size: Vector3, yaw := 0.0) -> void:
	_col_box(_body(mat), center, size, yaw)
	_prop_rects.append([center, size, yaw])


func _prop_cyl(mat: String, center: Vector3, r: float, h: float) -> void:
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	_shape(_body(mat), s, Transform3D(Basis.IDENTITY, center), MeshKit.cylinder(r, r, h, 10))
	_prop_rects.append([center, Vector3(r * 2, h, r * 2), 0.0])


## 贪心合并相同取值的格子。pred(x,z)->int，<0 跳过。
func _greedy(pred: Callable, max_len := 99) -> Array:
	var used := PackedByteArray()
	used.resize(W * H)
	var out := []
	for z in H:
		for x in W:
			if used[z * W + x]:
				continue
			var k: int = pred.call(x, z)
			if k < 0:
				continue
			var w := 1
			while x + w < W and w < max_len and not used[z * W + x + w] and pred.call(x + w, z) == k:
				w += 1
			var h := 1
			while z + h < H and h < max_len:
				var ok := true
				for i in w:
					if used[(z + h) * W + x + i] or pred.call(x + i, z + h) != k:
						ok = false
						break
				if not ok:
					break
				h += 1
			for j in h:
				for i in w:
					used[(z + j) * W + x + i] = 1
			out.append([x, z, w, h, k])
	return out


# ── 地面、墙体、高差 ──

func _build_ground() -> void:
	var b := _body("sand")
	var s := BoxShape3D.new()
	s.size = Vector3(W * CELL, 1, H * CELL)
	_shape(b, s, Transform3D(Basis.IDENTITY, Vector3(W, -0.5, H)))
	for r: Array in _greedy(func(x: int, z: int) -> int: return _paved[z * W + x] if is_floor(x, z) else -1):
		var size := Vector3(r[2] * CELL, 0.0, r[3] * CELL)
		var o := Vector3(r[0] * CELL, 0, r[1] * CELL)
		var quad := MeshKit.convex([PackedVector3Array([Vector3.ZERO, Vector3(size.x, 0, 0), size, Vector3(0, 0, size.z)])], Vector3.DOWN)
		var col := SAND
		col.a = float(r[4])
		_batch.add("ground", quad, Transform3D(Basis.IDENTITY, o), col)
		_nav_src.add_faces(quad.get_faces(), Transform3D(Basis.IDENTITY, o))


func _build_walls() -> void:
	_block.resize(W * H)
	_block.fill(-1)
	var air := _body("stone", 16)
	var rects := _greedy(func(x: int, z: int) -> int: return -1 if is_floor(x, z) else 0, 6)
	rects.append_array(_greedy(func(x: int, z: int) -> int: return 1 if is_roofed(x, z) else -1, 6))
	for i in rects.size():
		var r: Array = rects[i]
		var roofed: bool = r[4] == 1
		var edge: bool = r[0] == 0 or r[1] == 0 or r[0] + r[2] == W or r[1] + r[3] == H
		var y: float = [5.4, 6.1, 6.9, 7.6][_rng.randi() % 4] + (0.9 if edge else 0.0) + i * 0.003
		if roofed:
			y = 5.0 + _rng.randf() * 0.5 + i * 0.003
		var tint: Color = PLASTERS[_rng.randi() % PLASTERS.size()]
		tint.a = _rng.randf_range(0.55, 1.0)
		var bot := ROOF_Y if roofed else 0.0
		var size := Vector3(r[2] * CELL, y - bot, r[3] * CELL)
		var ctr := Vector3((r[0] + r[2] * 0.5) * CELL, (y + bot) * 0.5, (r[1] + r[3] * 0.5) * CELL)
		_col_box(_stone_body, ctr, size)
		var a := BoxShape3D.new()
		a.size = Vector3(size.x, 12, size.z)
		_shape(air, a, Transform3D(Basis.IDENTITY, Vector3(ctr.x, y + 6.0, ctr.z)))
		_batch.box("plaster", ctr, size, tint)
		# 檐口：两级线脚
		var trim := tint.lerp(STONE, 0.55)
		trim.a = 0.0
		_batch.box("plaster", Vector3(ctr.x, y + 0.06, ctr.z), Vector3(size.x + 0.28, 0.2, size.z + 0.28), trim, 0.03)
		_batch.box("plaster", Vector3(ctr.x, y - 0.12, ctr.z), Vector3(size.x + 0.14, 0.16, size.z + 0.14), trim * Color(0.9, 0.9, 0.9), 0.02)
		_blocks.append({x = r[0], z = r[1], w = r[2], h = r[3], y = y, tint = tint, roofed = roofed})
		if not roofed:
			for z in range(r[1], r[1] + r[3]):
				for x in range(r[0], r[0] + r[2]):
					_block[z * W + x] = i
	for b: Dictionary in _blocks:
		if not b.roofed:
			for side in 4:
				_dress_side(b, side)
	for r: Array in _greedy(func(x: int, z: int) -> int: return 1 if is_roofed(x, z) else -1):
		_dress_tunnel(r)


## 软件遮挡剔除用的合并遮挡体：墙体内缩 0.12m，宁可少剔除也不误剔除。
func _build_occluder() -> void:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var add := func(lo: Vector3, hi: Vector3) -> void:
		var o := verts.size()
		for i in 8:
			verts.append(Vector3(hi.x if i & 1 else lo.x, hi.y if i & 2 else lo.y, hi.z if i & 4 else lo.z))
		for q: Array in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 2, 6, 4], [1, 5, 7, 3], [2, 3, 7, 6], [0, 4, 5, 1]]:
			for k: int in [0, 1, 2, 0, 2, 3]:
				idx.append(o + q[k])
	# 与画面分块无关：用未限长的大矩形，减少遮挡体三角面
	for r: Array in _greedy(func(x: int, z: int) -> int: return -1 if is_floor(x, z) else 0):
		add.call(Vector3(r[0] * CELL + 0.12, 0.0, r[1] * CELL + 0.12), Vector3((r[0] + r[2]) * CELL - 0.12, 5.2, (r[1] + r[3]) * CELL - 0.12))
	for r: Array in _greedy(func(x: int, z: int) -> int: return 1 if is_roofed(x, z) else -1):
		add.call(Vector3(r[0] * CELL, ROOF_Y + 0.1, r[1] * CELL), Vector3((r[0] + r[2]) * CELL, 4.9, (r[1] + r[3]) * CELL))
	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts, idx)
	var oi := OccluderInstance3D.new()
	oi.occluder = occ
	add_child(oi)


const SIDE_DIR := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const SIDE_YAW := [PI, PI / 2, 0.0, -PI / 2]   # 局部 +z 指向墙外


## 沿建筑一侧找出连续的临空段，并放置墙裙、窗、门、雨棚、木梁。
func _dress_side(b: Dictionary, side: int) -> void:
	var d: Vector2i = SIDE_DIR[side]
	var horizontal := d.x == 0
	var n: int = b.w if horizontal else b.h
	var start := -1
	var kind := -1
	for i in n + 1:
		var k := -1
		if i < n:
			var cx: int = b.x + i if horizontal else (b.x + b.w if d.x > 0 else b.x - 1)
			var cz: int = b.z + i if not horizontal else (b.z + b.h if d.y > 0 else b.z - 1)
			if is_roofed(cx, cz):
				k = 1
			elif is_floor(cx, cz):
				k = 0
		if k != kind:
			if kind >= 0:
				_dress_run(b, side, start, i - start, kind == 1)
			start = i
			kind = k


func _dress_run(b: Dictionary, side: int, s: int, n: int, roofed: bool) -> void:
	var d: Vector2i = SIDE_DIR[side]
	var len := n * CELL
	var mid := s + n * 0.5
	var p: Vector3
	if d.x == 0:
		p = Vector3((b.x + mid) * CELL, 0, (b.z + (b.h if d.y > 0 else 0)) * CELL)
	else:
		p = Vector3((b.x + (b.w if d.x > 0 else 0)) * CELL, 0, (b.z + mid) * CELL)
	var out := Vector3(d.x, 0, d.y)
	var bs := Basis(Vector3.UP, SIDE_YAW[side])
	var ends := [floor_height(p + out * 0.2 + bs.x * (len * 0.5 - 0.1)), floor_height(p + out * 0.2 - bs.x * (len * 0.5 - 0.1))]
	var level: bool = absf(ends[0] - ends[1]) < 0.05
	var base: float = maxf(ends[0], ends[1])
	var stone := STONE.lerp(b.tint, 0.25)
	stone.a = 0.0
	# 墙裙
	if level:
		_batch.box("plaster", p + Vector3(0, base + 0.21, 0), _abs_size(bs, Vector3(len, 0.42, 0.16)), stone, 0.03)
		_batch.box("plaster", p + Vector3(0, base + 0.44, 0), _abs_size(bs, Vector3(len, 0.05, 0.2)), stone * Color(1.1, 1.1, 1.1, 0), 0.0)
	if roofed:
		# 木立柱遮住相邻房屋的刷色分界，并与顶梁呼应
		for sx: float in [-1.0, 1.0]:
			_part("wood", p, bs, Vector3(sx * len * 0.5, ROOF_Y * 0.5, 0.05), Vector3(0.24, ROOF_Y, 0.16), WOOD_DARK * 1.2, 0.02)
			_part("plaster", p, bs, Vector3(sx * len * 0.5, 0.2, 0.07), Vector3(0.36, 0.4, 0.24), Color(STONE, 0.0), 0.03)
		return
	# 腰线
	if b.y > 6.0 and not SIGNS.any(func(g: Array) -> bool: return not g[5] and g[3] > 1.2 and Vector2(g[1].x - p.x, g[1].z - p.z).length() < len * 0.5 + 1.0 and absf((g[1] - p).dot(out)) < 0.5):
		_batch.box("plaster", p + Vector3(0, 4.05 + base * 0.3, 0), _abs_size(bs, Vector3(len, 0.14, 0.12)), stone, 0.02)
	# 伸出的木梁头
	if _rng.randf() < 0.6:
		var k := int(len / 1.1)
		for i in k:
			var t := (i + 0.5) / k - 0.5
			_batch.add("wood", MeshKit.cylinder(0.085, 0.085, 0.6, 7), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), p + bs.x * t * len + Vector3(0, b.y - 0.62, 0) + out * 0.1), WOOD_DARK)
	# 转角石
	# 门窗
	var slots := maxi(1, n / 2)
	var shut: Color = PAINTS[(b.x * 7 + b.z * 3) % PAINTS.size()]
	if level and not roofed and _rng.randf() < 0.4:
		# 彩色墙裙：同一面墙刷半截漆，剥落由材质完成
		var dado: Color = [Color(0.40, 0.55, 0.53), Color(0.78, 0.62, 0.36), Color(0.88, 0.83, 0.72), Color(0.62, 0.34, 0.24)][_rng.randi() % 4]
		_batch.box("plaster", p + Vector3(0, base + 0.92, 0), _abs_size(bs, Vector3(len, 0.98, 0.03)), dado)
	for i in slots:
		var t := (i + 0.5) / slots - 0.5
		var q := p + bs.x * t * len
		if [Vector2(32, 43.2), Vector2(48, 24.4), Vector2(36, 51.5)].any(func(g: Vector2) -> bool: return g.distance_to(Vector2(q.x, q.z)) < 1.9):
			continue
		if SIGNS.any(func(g: Array) -> bool: return not g[5] and Vector2(g[1].x - q.x, g[1].z - q.z).length() < 1.2 + g[3] * 0.9):
			continue
		if BUTTRESS.any(func(g: Array) -> bool: return Vector2(g[0] * CELL - q.x, g[1] * CELL - q.z).length() < 1.6):
			continue
		if n < 2:
			if _rng.randf() < 0.35:
				_window(q + Vector3(0, base + 2.7, 0), bs, 0.7, 0.9, shut, false)
			continue
		var roll := _rng.randf()
		if roll < 0.24 and level and base < 0.1:
			_door(q + Vector3(0, base, 0), bs, shut)
			if _rng.randf() < 0.6:
				_awning(q + Vector3(0, base + 2.95, 0), bs, 2.1, _rng.randi() % 3)
			if b.y > 6.6:
				_window(q + Vector3(0, 5.2, 0), bs, 0.9, 1.05, shut, true)
		elif roll < 0.72:
			_window(q + Vector3(0, base + 2.55, 0), bs, 1.0, 1.25, shut, true)
			if _rng.randf() < 0.25:
				_awning(q + Vector3(0, base + 3.45, 0), bs, 1.7, _rng.randi() % 3)
			if b.y > 6.6:
				_window(q + Vector3(0, 5.2, 0), bs, 0.9, 1.05, shut, _rng.randf() < 0.6)
		elif b.y > 6.6:
			_window(q + Vector3(0, 5.2, 0), bs, 0.9, 1.05, shut, true)
		if roll > 0.85:
			_ac_unit(q + bs.x * 0.7 + Vector3(0, base + 3.1, 0), bs)
	if n >= 3 and _rng.randf() < 0.5:
		_wall_lamp(p + bs.x * (len * 0.5 - 0.6) + Vector3(0, base + 2.7, 0), bs)
	# 落水管
	if n >= 2 and _rng.randf() < 0.45:
		var px := p + bs.x * (-len * 0.5 + 0.28) + out * 0.09
		_batch.add("metal", MeshKit.cylinder(0.05, 0.05, b.y - base, 7), Transform3D(Basis.IDENTITY, px + Vector3(0, (b.y + base) * 0.5, 0)), Color(0.42, 0.36, 0.30))
		for h: float in [1.0, 2.8, 4.6]:
			_batch.box("metal", px + Vector3(0, base + h, 0) - out * 0.03, _abs_size(bs, Vector3(0.16, 0.05, 0.12)), Color(0.3, 0.27, 0.24))


## 轴对齐旋转下的尺寸（避免为四个朝向各生成一份网格）。
func _abs_size(bs: Basis, s: Vector3) -> Vector3:
	return (bs * s).abs()


func _part(key: String, o: Vector3, bs: Basis, at: Vector3, size: Vector3, col: Color, bevel := 0.0, rot := Basis.IDENTITY) -> void:
	_batch.add(key, MeshKit.bevel_box(size, bevel), Transform3D(bs * rot, o + bs * at), col)


func _window(o: Vector3, bs: Basis, w: float, h: float, shut: Color, shutters: bool) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	_part("paint", o, bs, Vector3(0, 0, 0.0), Vector3(w, h, 0.06), Color(0.07, 0.09, 0.11))
	for sx: float in [-1.0, 1.0]:
		_part("wood", o, bs, Vector3(sx * (w * 0.5 + 0.03), 0, 0.04), Vector3(0.09, h + 0.18, 0.12), WOOD_DARK * 1.2, 0.012)
	_part("wood", o, bs, Vector3(0, 0, 0.03), Vector3(0.05, h, 0.06), WOOD_DARK * 1.3)
	_part("wood", o, bs, Vector3(0, h * 0.12, 0.03), Vector3(w, 0.05, 0.06), WOOD_DARK * 1.3)
	var st := Color(STONE, 0.0)
	_part("plaster", o, bs, Vector3(0, h * 0.5 + 0.13, 0.05), Vector3(w + 0.36, 0.18, 0.18), st, 0.025)
	_part("plaster", o, bs, Vector3(0, -h * 0.5 - 0.08, 0.09), Vector3(w + 0.3, 0.12, 0.28), st, 0.025)
	if shutters:
		for sx: float in [-1.0, 1.0]:
			var ang := _rng.randf_range(0.05, 0.5) * sx
			var rot := Basis(Vector3.UP, ang)
			var hinge := Vector3(sx * (w * 0.5 + 0.08), 0, 0.1)
			var cx := rot * Vector3(sx * w * 0.25, 0, 0)
			_part("paint", o, bs, hinge + cx, Vector3(w * 0.48, h, 0.035), shut, 0.006, rot)
			for k in 6:
				_part("paint", o, bs, hinge + cx + rot * Vector3(0, (k - 2.5) * h * 0.145, 0.022), Vector3(w * 0.36, h * 0.10, 0.012), shut * 1.22, 0.0, rot * Basis(Vector3.RIGHT, 0.12))
	else:
		for k in 4:
			_part("metal", o, bs, Vector3((k - 1.5) * w * 0.25, 0, 0.1), Vector3(0.022, h + 0.06, 0.022), Color(0.16, 0.14, 0.13))
		for k in 2:
			_part("metal", o, bs, Vector3(0, (k - 0.5) * h * 0.55, 0.1), Vector3(w + 0.08, 0.022, 0.022), Color(0.16, 0.14, 0.13))
	_batch.lod = MeshKit.Batch.SOLID


func _door(o: Vector3, bs: Basis, col: Color) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	var st := Color(STONE, 0.0)
	var w := 1.15
	var h := 2.05
	_batch.add("paint", MeshKit.half_disc(w * 0.5, 0.1, 14), Transform3D(bs, o + bs * Vector3(0, h, 0.02)), Color(0.08, 0.09, 0.10))
	for k in 5:
		var a := PI * (k + 0.5) / 5.0
		_part("wood", o, bs, Vector3(cos(a) * w * 0.24, h + sin(a) * w * 0.24, 0.08), Vector3(w * 0.46, 0.035, 0.03), col * 0.9, 0.0, Basis(Vector3.BACK, a))
	for k in 9:
		var a := PI * (k + 0.5) / 9.0
		var r := w * 0.5 + 0.13
		_part("plaster", o, bs, Vector3(cos(a) * r, h + sin(a) * r, 0.05), Vector3(0.27 if k != 4 else 0.36, r * PI / 9.0 - 0.012, 0.15 if k != 4 else 0.2), st * (0.94 + 0.05 * (k % 3)), 0.02, Basis(Vector3.BACK, a))
	_part("wood", o, bs, Vector3(0, h + 0.02, 0.07), Vector3(w, 0.09, 0.09), col * 0.8, 0.01)
	for sx: float in [-1.0, 1.0]:
		for k in 5:
			_part("plaster", o, bs, Vector3(sx * (w * 0.5 + 0.11), 0.2 + k * 0.41, 0.045), Vector3(0.24 if k % 2 else 0.30, 0.40, 0.14), st, 0.02)
	for k in 5:
		_part("wood", o, bs, Vector3((k - 2) * w * 0.2, h * 0.5, 0.055), Vector3(w * 0.19, h, 0.06), col * (0.88 + 0.08 * (k % 3)), 0.008)
	for y: float in [0.4, 1.15, 1.85]:
		_part("metal", o, bs, Vector3(0, y, 0.095), Vector3(w * 0.96, 0.07, 0.02), Color(0.17, 0.15, 0.14))
	_part("metal", o, bs, Vector3(w * 0.36, 1.02, 0.12), Vector3(0.05, 0.16, 0.05), Color(0.55, 0.42, 0.2), 0.01)
	_part("plaster", o, bs, Vector3(0, 0.04, 0.16), Vector3(w + 0.5, 0.08, 0.34), st, 0.02)
	_batch.lod = MeshKit.Batch.SOLID


func _awning(o: Vector3, bs: Basis, w: float, style: int) -> void:
	var ca: Color = [Color(0.66, 0.20, 0.13), Color(0.18, 0.38, 0.44), Color(0.74, 0.50, 0.16)][style]
	var cb := Color(0.87, 0.80, 0.67)
	var rot := Basis(Vector3.RIGHT, 0.42)
	var k := int(w / 0.3)
	for i in k:
		var x := (i - (k - 1) * 0.5) * w / k
		var c := ca if i % 2 == 0 else cb
		_part("paint", o, bs, Vector3(x, 0, 0.55), Vector3(w / k, 0.025, 1.15), c, 0.0, rot)
		_part("paint", o, bs, Vector3(x, -0.33, 1.075), Vector3(w / k - 0.02, 0.2, 0.02), c)
	for sx: float in [-1.0, 1.0]:
		_part("metal", o, bs, Vector3(sx * w * 0.48, -0.35, 0.52), Vector3(0.03, 0.03, 1.1), Color(0.2, 0.18, 0.17), 0.0, Basis(Vector3.RIGHT, 0.12))


func _ac_unit(o: Vector3, bs: Basis) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	_part("metal", o, bs, Vector3(0, 0, 0.24), Vector3(0.8, 0.55, 0.32), Color(0.70, 0.67, 0.60), 0.03)
	_batch.add("paint", MeshKit.cylinder(0.2, 0.2, 0.02, 14), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(-0.12, 0, 0.405)), Color(0.12, 0.12, 0.12))
	for i in 4:
		_part("metal", o, bs, Vector3(-0.12, (i - 1.5) * 0.09, 0.42), Vector3(0.38, 0.015, 0.012), Color(0.55, 0.53, 0.48))
	for sx: float in [-0.3, 0.3]:
		_part("metal", o, bs, Vector3(sx, -0.31, 0.2), Vector3(0.04, 0.04, 0.42), Color(0.25, 0.22, 0.2))
	_batch.lod = MeshKit.Batch.SOLID


func _wall_lamp(o: Vector3, bs: Basis) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	_part("metal", o, bs, Vector3(0, 0, 0.05), Vector3(0.12, 0.26, 0.06), Color(0.15, 0.13, 0.12), 0.015)
	_part("metal", o, bs, Vector3(0, 0.1, 0.22), Vector3(0.035, 0.035, 0.34), Color(0.15, 0.13, 0.12))
	_batch.add("metal", MeshKit.cylinder(0.05, 0.15, 0.1, 8), Transform3D(bs, o + bs * Vector3(0, 0.05, 0.38)), Color(0.15, 0.13, 0.12))
	_batch.add("glow", MeshKit.cylinder(0.075, 0.06, 0.14, 8), Transform3D(bs, o + bs * Vector3(0, -0.06, 0.38)), Color(1.0, 0.85, 0.6))
	_batch.lod = MeshKit.Batch.SOLID


## 有顶通道：木梁与吊灯；室内环境光由 world.gdshader 按“有顶”遮罩压低。
func _dress_tunnel(r: Array) -> void:
	var sx: float = r[2] * CELL
	var sz: float = r[3] * CELL
	var o := Vector3(r[0] * CELL, 0, r[1] * CELL)
	var along_x := sx > sz
	var L := sx if along_x else sz
	_batch.box("wood", o + Vector3(sx * 0.5, ROOF_Y - 0.015, sz * 0.5), Vector3(sx, 0.05, sz), WOOD * 0.72)
	var k := int(L / 1.6)
	for i in k:
		var t := (i + 0.5) * L / k
		var c := o + (Vector3(t, 0, sz * 0.5) if along_x else Vector3(sx * 0.5, 0, t)) + Vector3(0, ROOF_Y - 0.1, 0)
		_batch.box("wood", c, Vector3(0.2, 0.22, sz) if along_x else Vector3(sx, 0.22, 0.2), WOOD_DARK * 1.15, 0.02)
	var m := maxi(1, int(round(L / 9.0)))
	for i in m:
		var t := (i + 0.5) * L / m
		var c := o + (Vector3(t, 0, sz * 0.5) if along_x else Vector3(sx * 0.5, 0, t)) + Vector3(0, ROOF_Y - 0.75, 0)
		_batch.add("metal", MeshKit.cylinder(0.012, 0.012, 0.55, 5), Transform3D(Basis.IDENTITY, c + Vector3(0, 0.42, 0)), Color(0.1, 0.1, 0.1))
		_batch.add("metal", MeshKit.cylinder(0.05, 0.24, 0.16, 12), Transform3D(Basis.IDENTITY, c + Vector3(0, 0.1, 0)), Color(0.20, 0.30, 0.27))
		_batch.add("glow", MeshKit.cylinder(0.07, 0.09, 0.1, 10), Transform3D(Basis.IDENTITY, c), Color(1.0, 0.85, 0.6))
		var l := OmniLight3D.new()
		l.position = c - Vector3(0, 0.12, 0)
		l.light_color = Color(1.0, 0.72, 0.42)
		l.light_energy = 1.35
		l.omni_range = 9.0
		l.omni_attenuation = 1.2
		l.light_volumetric_fog_energy = 0.6
		l.distance_fade_enabled = true
		l.distance_fade_begin = 45.0
		add_child(l)
		_lamps.append(l)


## 扶壁：打断长直墙面，兼作侧身掩体。[x, z, 朝向(0北 1东 2南 3西), 高]
const BUTTRESS := [
	[38, 27.0, 3, 4.6], [38, 22.6, 3, 4.6], [33, 20.6, 1, 4.4], [33, 30.6, 1, 4.4],
	[16, 18.2, 1, 0.0], [24, 14.6, 3, 4.4], [3, 20.4, 1, 4.2], [6, 15.4, 3, 4.2],
	[13, 38.6, 1, 4.6], [27, 36.2, 3, 4.6], [12, 6.4, 3, 4.6], [2, 10.8, 1, 4.6],
	[38, 8.0, 3, 4.6], [28, 10.6, 1, 4.6], [16.0, 2, 2, 4.8], [22.4, 2, 2, 4.8],
]


func _build_buttresses() -> void:
	for r: Array in BUTTRESS:
		var hh: float = r[3]
		if hh <= 0.0:
			continue
		var bs := Basis(Vector3.UP, SIDE_YAW[r[2]])
		var o := Vector3(r[0] * CELL, 0, r[1] * CELL)
		var col := Color(PLASTERS[int(r[1]) % PLASTERS.size()], 0.9)
		var st := Color(STONE, 0.0)
		_col_box(_stone_body, o + bs * Vector3(0, hh * 0.5, 0.26), Vector3(0.95, hh, 0.52), SIDE_YAW[r[2]])
		_part("plaster", o, bs, Vector3(0, hh * 0.5, 0.2), Vector3(0.9, hh, 0.44), col, 0.03)
		_part("plaster", o, bs, Vector3(0, 0.5, 0.26), Vector3(1.0, 1.0, 0.54), st * 0.95, 0.04)
		_part("plaster", o, bs, Vector3(0, 1.04, 0.24), Vector3(1.06, 0.1, 0.56), st * 1.08, 0.025)
		_part("plaster", o, bs, Vector3(0, hh + 0.04, 0.16), Vector3(1.04, 0.14, 0.56), st, 0.03, Basis(Vector3.RIGHT, 0.45))


func _build_heights() -> void:
	for r: Array in PLATFORMS:
		var y: float = r[4]
		var size := Vector3(r[2] * CELL, y, r[3] * CELL)
		var ctr := Vector3((r[0] + r[2] * 0.5) * CELL, y * 0.5, (r[1] + r[3] * 0.5) * CELL)
		_col_box(_stone_body, ctr, size)
		_batch.box("plaster", ctr, size, Color(0.70, 0.56, 0.42, 1.0))
		var top := MeshKit.convex([PackedVector3Array([Vector3.ZERO, Vector3(size.x, 0, 0), Vector3(size.x, 0, size.z), Vector3(0, 0, size.z)])], Vector3.DOWN)
		_batch.add("ground", top, Transform3D(Basis.IDENTITY, Vector3(r[0] * CELL, y + 0.004, r[1] * CELL)), Color(SAND, 1.0))
		# 压顶石
		for side in 4:
			var d: Vector2i = SIDE_DIR[side]
			var n: int = r[2] if d.x == 0 else r[3]
			for i in n:
				var c := Vector3(r[0] + (i + 0.5 if d.x == 0 else (r[2] if d.x > 0 else 0)), 0, r[1] + (i + 0.5 if d.y == 0 else (r[3] if d.y > 0 else 0))) * CELL
				var probe := c + Vector3(d.x, 0, d.y) * 0.3
				if is_floor(int(probe.x / CELL), int(probe.z / CELL)) and floor_height(probe) < y - 0.6 * y:
					var s := Vector3(CELL, 0.16, 0.22) if d.x == 0 else Vector3(0.22, 0.16, CELL)
					_batch.box("plaster", c + Vector3(0, y - 0.07, 0), s, Color(STONE, 0.0), 0.02)
	for r: Array in RAMPS:
		var sx: float = r[2] * CELL
		var sz: float = r[3] * CELL
		var y: float = r[5]
		var o := Vector3(r[0] * CELL, 0, r[1] * CELL)
		var pts := [Vector3(0, 0, 0), Vector3(sx, 0, 0), Vector3(sx, 0, sz), Vector3(0, 0, sz)]
		var tops := []
		for p: Vector3 in pts:
			var inner := Vector3(clampf(p.x, 0.001, sx - 0.001), 0, clampf(p.z, 0.001, sz - 0.001))
			var t := 0.0
			match int(r[4]):
				0: t = 1.0 - inner.z / sz
				1: t = inner.x / sx
				2: t = inner.z / sz
				3: t = 1.0 - inner.x / sx
			tops.append(p + Vector3(0, y * t, 0))
		var hull := PackedVector3Array(pts)
		hull.append_array(PackedVector3Array(tops))
		var cv := ConvexPolygonShape3D.new()
		cv.points = hull
		var ctr := Vector3(sx * 0.5, y * 0.2, sz * 0.5)
		var top_mesh := MeshKit.convex([PackedVector3Array(tops)], Vector3(sx * 0.5, -5, sz * 0.5))
		var faces := []
		for i in 4:
			var j := (i + 1) % 4
			var ha: float = tops[i].y
			var hb: float = tops[j].y
			if ha > 0.01 and hb > 0.01:
				faces.append(PackedVector3Array([pts[i], pts[j], tops[j], tops[i]]))
			elif ha > 0.01:
				faces.append(PackedVector3Array([pts[i], pts[j], tops[i]]))
			elif hb > 0.01:
				faces.append(PackedVector3Array([pts[i], pts[j], tops[j]]))
		var xf := Transform3D(Basis.IDENTITY, o)
		_shape(_stone_body, cv, xf, top_mesh)
		_batch.add("ground", top_mesh, Transform3D(Basis.IDENTITY, o + Vector3(0, 0.004, 0)), Color(SAND, 1.0))
		_batch.add("plaster", MeshKit.convex(faces, ctr), xf, Color(0.70, 0.56, 0.42, 1.0))


func _build_lintels() -> void:
	for r: Array in LINTELS:
		var size := Vector3(r[2] * CELL, r[5] - r[4], r[3] * CELL)
		var ctr := Vector3((r[0] + r[2] * 0.5) * CELL, (r[4] + r[5]) * 0.5, (r[1] + r[3] * 0.5) * CELL)
		_col_box(_stone_body, ctr, size)
		var t: Color = PLASTERS[(int(r[0]) + int(r[1])) % PLASTERS.size()]
		t.a = 0.8
		_batch.box("plaster", ctr, size, t)
		_batch.box("plaster", ctr + Vector3(0, size.y * 0.5 + 0.06, 0), Vector3(size.x + 0.2, 0.18, size.z + 0.2), Color(STONE, 0), 0.03)
		# 拱脚：两侧斜撑，做出拱形轮廓；拱沿用楔石
		var x_span := size.x > size.z
		var span := size.x if x_span else size.z
		var depth := size.z if x_span else size.x
		var bs := Basis.IDENTITY if x_span else Basis(Vector3.UP, PI / 2)
		var o := Vector3(ctr.x, r[4], ctr.z)
		var rise := minf(0.85, span * 0.24)
		_batch.add("plaster", MeshKit.arch(span, rise, depth - 0.01, 18), Transform3D(bs, o), t)
		var stones := maxi(9, int(span / 0.34) | 1)
		for face: float in [-1.0, 1.0]:
			for k in stones:
				var a := PI * (k + 0.5) / stones
				var at := Vector2(-cos(a) * span * 0.5, (sin(a) - 1.0) * rise)
				var nr := Vector2(-cos(a) * rise, sin(a) * span * 0.5).normalized()
				var a2 := PI * (k + 1.0) / stones
				var a1 := PI * k / stones
				var seg := Vector2((cos(a2) - cos(a1)) * span * 0.5, (sin(a2) - sin(a1)) * rise).length()
				var key := k == stones / 2
				var c := at + nr * (0.2 if key else 0.16)
				if absf(c.x) > span * 0.5 - 0.05:
					continue
				_part("plaster", o, bs, Vector3(c.x, c.y, face * depth * 0.5), Vector3(seg - 0.02, 0.44 if key else 0.32, 0.16 if key else 0.1), Color(STONE * (0.9 + 0.09 * (k % 3)), 0), 0.02, Basis(Vector3.BACK, -atan2(nr.x, nr.y)))


# ── 道具 ──

func _crate(x: float, z: float, s: float, yaw := 0.0, lift := 0.0, col := WOOD) -> void:
	var o := _c(x, z) + Vector3(0, lift, 0)
	var c := o + Vector3(0, s * 0.5, 0)
	_prop_col("wood", c, Vector3(s, s, s), yaw)
	var bs := Basis(Vector3.UP, yaw)
	_part("wood", c, bs, Vector3.ZERO, Vector3.ONE * (s - 0.08), col * 0.75)
	_batch.lod = MeshKit.Batch.DETAIL
	var f := s * 0.11
	for a in 4:
		var rb := bs * Basis(Vector3.UP, a * PI / 2)
		var z0 := s * 0.5 - 0.03
		var n := 4
		for k in n:
			_part("wood", c, rb, Vector3((k - (n - 1) * 0.5) * (s - 0.06) / n, 0, z0 - 0.025), Vector3((s - 0.06) / n - 0.015, s - 0.1, 0.04), col * (0.70 + 0.12 * ((k * 5 + a) % 3)))
		for sy: float in [-1.0, 1.0]:
			_part("wood", c, rb, Vector3(0, sy * (s - f) * 0.5, z0), Vector3(s, f, 0.07), col * 1.28, 0.012)
		_part("wood", c, rb, Vector3((s - f) * 0.5, 0, z0 - 0.002), Vector3(f, s - f * 2.0, 0.065), col * 1.2, 0.012)
		_part("wood", c, rb, Vector3(-(s - f) * 0.5, 0, z0 - 0.002), Vector3(f, s - f * 2.0, 0.065), col * 1.2, 0.012)
		_part("wood", c, rb, Vector3(0, 0, z0 - 0.008), Vector3(f * 0.9, (s - f * 2.0) * 1.32, 0.05), col * 1.1, 0.0, Basis(Vector3.BACK, PI / 4 if a % 2 else -PI / 4))
	for k in 5:
		_part("wood", c, bs, Vector3((k - 2) * s * 0.196, s * 0.5 - 0.02, 0), Vector3(s * 0.188, 0.04, s - 0.02), col * (0.88 + 0.12 * (k % 3)))
	for sx: float in [-1.0, 1.0]:
		_part("wood", c, bs, Vector3(sx * s * 0.36, s * 0.5 + 0.004, 0), Vector3(f, 0.03, s), col * 1.25, 0.01)
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				_part("metal", c, bs, Vector3(sx, sy, sz) * (s * 0.5 - 0.035), Vector3.ONE * 0.11, Color(0.26, 0.23, 0.21), 0.0)
	_batch.lod = MeshKit.Batch.SOLID


func _barrel(x: float, z: float, col := Color(0.24, 0.40, 0.42), tipped := false) -> void:
	var o := _c(x, z)
	var r := 0.31
	var h := 0.92
	var bs := Basis(Vector3.UP, x * 7.0 + z)
	var c := o + Vector3(0, h * 0.5, 0)
	if tipped:
		bs = bs * Basis(Vector3.RIGHT, PI / 2)
		c = o + Vector3(0, r, 0)
	_prop_cyl("metal", o + Vector3(0, h * 0.5, 0), r, h) if not tipped else _prop_col("metal", c, Vector3(0.62, 0.62, 0.92), x * 7.0 + z)
	_batch.add("metal", MeshKit.cylinder(r - 0.015, r - 0.015, h, 16), Transform3D(bs, c), col)
	for y: float in [-0.44, -0.15, 0.15, 0.44]:
		_batch.add("metal", MeshKit.cylinder(r + 0.006, r + 0.006, 0.04, 16), Transform3D(bs, c + bs.y * y), col * 1.15)
	_batch.add("metal", MeshKit.cylinder(r - 0.05, r - 0.05, 0.01, 16), Transform3D(bs, c + bs.y * (h * 0.5 + 0.003)), col * 0.7)
	_batch.add("metal", MeshKit.cylinder(0.035, 0.035, 0.03, 8), Transform3D(bs, c + bs * Vector3(0.17, h * 0.5 + 0.012, 0)), Color(0.5, 0.45, 0.35))


func _sandbags(x: float, z: float, yaw: float, n := 4, rows := 4) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var w := 0.56
	var hh := 0.235
	_prop_col("sand", o + Vector3(0, rows * hh * 0.5, 0), Vector3(n * w, rows * hh, 0.46), yaw)
	for r in rows:
		var shift := 0.25 if r % 2 else -0.0
		for i in n:
			var px := (i - (n - 1) * 0.5 + (shift if i < n - 1 or r % 2 == 0 else 0.0)) * w
			var tone := 0.88 + 0.07 * ((i * 3 + r * 5) % 4)
			_part("paint", o, bs, Vector3(px, (r + 0.5) * hh, 0.02 * ((i + r) % 3 - 1)), Vector3(w + 0.03, hh + 0.02, 0.44), Color(0.62, 0.52, 0.36) * tone, 0.085, Basis(Vector3.UP, 0.06 * ((i * 7 + r) % 3 - 1)))


func _container(x: float, z: float, yaw: float, col: Color) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var s := Vector3(5.6, 2.45, 2.3)
	var c := o + Vector3(0, s.y * 0.5 + 0.08, 0)
	_prop_col("metal", c, s, yaw)
	_part("metal", c, bs, Vector3.ZERO, s - Vector3(0.12, 0.1, 0.12), col * 0.85)
	for face: float in [-1.0, 1.0]:
		for i in 18:
			_part("metal", c, bs, Vector3((i - 8.5) * 0.295, 0, face * (s.z * 0.5 - 0.035)), Vector3(0.15, s.y - 0.24, 0.07), col, 0.02)
		for sy: float in [-1.0, 1.0]:
			_part("metal", c, bs, Vector3(0, sy * (s.y * 0.5 - 0.07), face * (s.z * 0.5 - 0.05)), Vector3(s.x, 0.14, 0.1), col * 0.75, 0.01)
			_part("metal", c, bs, Vector3(sy * (s.x * 0.5 - 0.06), 0, face * (s.z * 0.5 - 0.06)), Vector3(0.12, s.y, 0.12), col * 0.75, 0.01)
	for sx: float in [-1.0, 1.0]:
		for k in 2:
			_part("metal", c, bs, Vector3(sx * (s.x * 0.5 - 0.05), 0, (k - 0.5) * 1.02), Vector3(0.06, s.y - 0.3, 0.98), col * 0.95, 0.015)
			for q: float in [-0.25, 0.25]:
				_part("metal", c, bs, Vector3(sx * (s.x * 0.5 + 0.0), 0, (k - 0.5) * 1.02 + q), Vector3(0.035, s.y - 0.2, 0.035), Color(0.55, 0.52, 0.47))


func _truck(x: float, z: float, yaw: float, col: Color) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("metal", o + Vector3(0, 0.72, 0), Vector3(1.8, 0.95, 4.5), yaw)
	_col_box(_body("metal"), o + bs * Vector3(0, 1.5, -0.35), Vector3(1.6, 0.7, 1.6), yaw)
	col.a = 0.3
	var dark := Color(0.10, 0.10, 0.11, 0)
	_part("metal", o, bs, Vector3(0, 0.52, 0), Vector3(1.6, 0.24, 4.3), dark, 0.03)
	_part("metal", o, bs, Vector3(0, 0.85, -1.62), Vector3(1.74, 0.5, 1.2), col, 0.1)           # 机盖
	_part("metal", o, bs, Vector3(0, 0.88, -0.35), Vector3(1.78, 0.62, 1.6), col, 0.06)          # 驾驶舱下
	_part("metal", o, bs, Vector3(0, 1.80, -0.28), Vector3(1.5, 0.09, 1.25), col, 0.04)          # 顶
	_part("paint", o, bs, Vector3(0, 1.48, -0.3), Vector3(1.46, 0.6, 1.3), Color(0.10, 0.14, 0.16), 0.08)
	for sx: float in [-1.0, 1.0]:
		_part("metal", o, bs, Vector3(sx * 0.72, 1.48, -0.94), Vector3(0.07, 0.72, 0.07), col, 0.0, Basis(Vector3.RIGHT, 0.32))
		_part("metal", o, bs, Vector3(sx * 0.73, 1.48, -0.25), Vector3(0.06, 0.64, 0.08), col)
		_part("metal", o, bs, Vector3(sx * 0.73, 1.48, 0.34), Vector3(0.06, 0.64, 0.08), col)
		_part("metal", o, bs, Vector3(sx * 0.86, 0.95, 1.35), Vector3(0.07, 0.5, 1.75), col, 0.02)
		_part("metal", o, bs, Vector3(sx * 0.98, 1.28, -0.85), Vector3(0.18, 0.14, 0.05), dark, 0.02)
		_part("glow", o, bs, Vector3(sx * 0.62, 0.88, -2.225), Vector3(0.26, 0.16, 0.03), Color(0.85, 0.82, 0.7) * 0.25)
		_part("paint", o, bs, Vector3(sx * 0.74, 0.86, 2.24), Vector3(0.14, 0.22, 0.03), Color(0.5, 0.06, 0.04))
		for wz: float in [-1.45, 1.4]:
			var wx := Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + bs * Vector3(sx * 0.78, 0.36, wz))
			_batch.add("paint", MeshKit.cylinder(0.36, 0.36, 0.26, 16), wx, Color(0.07, 0.07, 0.07))
			_batch.add("metal", MeshKit.cylinder(0.19, 0.19, 0.28, 10), wx, Color(0.45, 0.42, 0.38))
			_part("metal", o, bs, Vector3(sx * 0.84, 0.80, wz), Vector3(0.2, 0.07, 0.98), dark, 0.025)
			for q: float in [-1.0, 1.0]:
				_part("metal", o, bs, Vector3(sx * 0.84, 0.66, wz + q * 0.47), Vector3(0.2, 0.26, 0.07), dark, 0.02, Basis(Vector3.RIGHT, q * -0.4))
	_part("metal", o, bs, Vector3(0, 0.72, 1.35), Vector3(1.66, 0.06, 1.75), dark)
	_part("metal", o, bs, Vector3(0, 0.95, 2.22), Vector3(1.76, 0.5, 0.06), col * 0.95, 0.02)
	_part("metal", o, bs, Vector3(0, 0.62, -2.24), Vector3(1.7, 0.18, 0.12), Color(0.35, 0.33, 0.30), 0.03)
	for i in 5:
		_part("metal", o, bs, Vector3(0, 0.76 + i * 0.055, -2.23), Vector3(0.9, 0.025, 0.03), dark)
	_part("wood", o, bs, Vector3(-0.35, 0.98, 1.0), Vector3(0.7, 0.45, 0.6), WOOD, 0.02)
	_part("paint", o, bs, Vector3(0.35, 0.92, 1.6), Vector3(0.75, 0.3, 0.8), Color(0.62, 0.52, 0.36), 0.12)


func _palm(p: Vector3, h: float, solid := true) -> void:
	var lean := Vector3(_rng.randf_range(-0.12, 0.12), 0, _rng.randf_range(-0.12, 0.12))
	var n := 9
	var q := p
	for i in n:
		var t := float(i) / n
		var nxt := p + Vector3(0, h * (i + 1) / n, 0) + lean * h * (t + 0.11) * (t + 0.11)
		var dir := (nxt - q).normalized()
		var side := dir.cross(Vector3.BACK).normalized()
		var bs := Basis(side, dir, side.cross(dir))
		var r := lerpf(0.21, 0.13, t)
		_batch.add("wood", MeshKit.cylinder(r * 1.12, r * 0.9, h / n + 0.02, 9), Transform3D(bs, (q + nxt) * 0.5), Color(0.44, 0.33, 0.22) * (0.92 + 0.12 * (i % 2)))
		q = nxt
	if solid:
		_prop_cyl("wood", p + Vector3(0, 2, 0), 0.24, 4.0)
	for k in 13:
		var yaw := TAU * k / 13.0 + _rng.randf_range(-0.15, 0.15)
		var pitch := _rng.randf_range(0.15, 0.75) if k % 2 else _rng.randf_range(-0.25, 0.2)
		_frond(q, yaw, pitch, _rng.randf_range(2.0, 2.7))
	for k in 5:
		var a := TAU * k / 5.0
		_batch.add("paint", MeshKit.cylinder(0.07, 0.09, 0.17, 6), Transform3D(Basis.IDENTITY, q + Vector3(cos(a) * 0.17, -0.14, sin(a) * 0.17)), Color(0.42, 0.24, 0.10))


## 一片羽状叶：中脉分段下垂，两侧为 V 形叶面，边缘锯齿。
func _frond(o: Vector3, yaw: float, pitch: float, length: float) -> void:
	var fwd := Basis(Vector3.UP, yaw)
	var segs := 7
	var pts: Array[Vector3] = [Vector3.ZERO]
	var ang := pitch
	for i in segs:
		pts.append(pts[i] + Vector3(0, sin(ang), -cos(ang)) * length / segs)
		ang -= 0.17 + 0.05 * i
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in segs:
		var t := (i + 0.5) / segs
		var w := 0.42 * sin(PI * pow(t, 0.7) * 0.94) + 0.05
		var a := pts[i]
		var b := pts[i + 1]
		var tip := b + (b - a) * 0.55
		for sx: float in [-1.0, 1.0]:
			var e := Vector3(sx * w, -w * 0.45, 0)
			for tri: Array in [[a, b, tip * 0.5 + b * 0.5 + e], [a, tip * 0.4 + b * 0.6 + e, a * 0.6 + b * 0.4 + e * 0.75]]:
				var nn: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
				if nn.y < 0:
					nn = -nn
				MeshKit._poly(verts, norms, PackedVector3Array(tri), nn)
				MeshKit._poly(verts, norms, PackedVector3Array(tri), -nn)
	_batch.add("leaf", MeshKit._commit(verts, norms), Transform3D(fwd, o), Color(0.25, 0.36, 0.13) * _rng.randf_range(0.8, 1.2))


func _pot(x: float, z: float, s := 1.0) -> void:
	var o := _c(x, z)
	_prop_cyl("stone", o + Vector3(0, 0.3 * s, 0), 0.3 * s, 0.6 * s)
	_batch.add("paint", MeshKit.cylinder(0.33 * s, 0.22 * s, 0.55 * s, 12), Transform3D(Basis.IDENTITY, o + Vector3(0, 0.275 * s, 0)), Color(0.62, 0.32, 0.18))
	_batch.add("paint", MeshKit.cylinder(0.37 * s, 0.37 * s, 0.09 * s, 12), Transform3D(Basis.IDENTITY, o + Vector3(0, 0.56 * s, 0)), Color(0.68, 0.36, 0.21))
	for k in 9:
		_frond(o + Vector3(0, 0.58 * s, 0), TAU * k / 9.0 + x, 0.7 + 0.5 * (k % 3), 0.75 * s)


func _well(x: float, z: float) -> void:
	var o := _c(x, z)
	_prop_cyl("stone", o + Vector3(0, 0.45, 0), 1.15, 0.9)
	for r in 3:
		for k in 14:
			var a := TAU * (k + 0.5 * (r % 2)) / 14.0
			_part("plaster", o, Basis(Vector3.UP, -a), Vector3(1.0, 0.14 + r * 0.27, 0), Vector3(0.3, 0.26, 0.46), Color(STONE * (0.84 + 0.09 * ((k * 3 + r) % 4)), 0.0), 0.03)
	for k in 14:
		var a := TAU * k / 14.0
		_part("plaster", o, Basis(Vector3.UP, -a), Vector3(1.0, 0.86, 0), Vector3(0.42, 0.1, 0.5), Color(STONE * 1.08, 0.0), 0.025)
	_batch.add("paint", MeshKit.cylinder(0.88, 0.88, 0.04, 16), Transform3D(Basis.IDENTITY, o + Vector3(0, 0.35, 0)), Color(0.04, 0.07, 0.08))
	for sx: float in [-1.0, 1.0]:
		_part("wood", o, Basis.IDENTITY, Vector3(sx * 1.02, 1.5, 0), Vector3(0.14, 1.5, 0.14), WOOD, 0.015)
		_part("wood", o, Basis.IDENTITY, Vector3(0, 2.5, sx * 0.42), Vector3(2.7, 0.06, 1.05), WOOD * 0.85, 0.01, Basis(Vector3.RIGHT, sx * 0.55))
	_batch.add("wood", MeshKit.cylinder(0.07, 0.07, 2.2, 8), Transform3D(Basis(Vector3.BACK, PI / 2), o + Vector3(0, 1.95, 0)), WOOD_DARK)
	_batch.add("paint", MeshKit.cylinder(0.012, 0.012, 0.6, 5), Transform3D(Basis.IDENTITY, o + Vector3(0.1, 1.62, 0)), Color(0.5, 0.4, 0.25))
	_batch.add("wood", MeshKit.cylinder(0.17, 0.13, 0.26, 10), Transform3D(Basis.IDENTITY, o + Vector3(0.1, 1.22, 0)), WOOD * 1.1)


func _stall(x: float, z: float, yaw: float, style: int) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("wood", o + Vector3(0, 0.46, 0), Vector3(2.5, 0.92, 0.95), yaw)
	for k in 6:
		_part("wood", o, bs, Vector3((k - 2.5) * 0.42, 0.46, 0.45), Vector3(0.4, 0.86, 0.04), WOOD * (0.85 + 0.08 * (k % 3)))
	_part("wood", o, bs, Vector3(0, 0.9, 0), Vector3(2.6, 0.06, 1.05), WOOD * 1.1, 0.01)
	_part("wood", o, bs, Vector3(0, 0.45, -0.1), Vector3(2.4, 0.84, 0.7), WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_part("wood", o, bs, Vector3(sx * 1.25, 1.2, sz * 0.5), Vector3(0.08, 2.4 - sz * 0.18, 0.08), WOOD_DARK * 1.2)
	var ca: Color = [Color(0.66, 0.20, 0.13), Color(0.18, 0.38, 0.44), Color(0.74, 0.50, 0.16)][style]
	for k in 9:
		var c := ca if k % 2 == 0 else Color(0.87, 0.80, 0.67)
		_part("paint", o, bs, Vector3((k - 4) * 0.32, 2.42, 0.05), Vector3(0.32, 0.03, 1.6), c, 0.0, Basis(Vector3.RIGHT, 0.17))
		_part("paint", o, bs, Vector3((k - 4) * 0.32, 2.18, 0.84), Vector3(0.3, 0.22, 0.02), c)
	for k in 3:
		var bx := (k - 1) * 0.78
		_part("wood", o, bs, Vector3(bx, 1.0, 0.05), Vector3(0.66, 0.16, 0.72), WOOD * 1.25, 0.01, Basis(Vector3.RIGHT, 0.2))
		var fc: Color = [Color(0.80, 0.38, 0.08), Color(0.62, 0.12, 0.08), Color(0.48, 0.52, 0.12)][k]
		for i in 12:
			_part("paint", o, bs, Vector3(bx + (i % 4 - 1.5) * 0.145, 1.09 + 0.035 * (i % 2), 0.05 + (i / 4 - 1) * 0.18), Vector3.ONE * 0.13, fc * (0.88 + 0.1 * (i % 3)), 0.045)


## 双扇木门的单扇：position 为门扇中心。
func _door_leaf(center: Vector3, w: float, h: float, yaw: float, col: Color) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var c := center + Vector3(0, h * 0.5, 0)
	_prop_col("wood", c, Vector3(w, h, 0.12), yaw)
	var n := int(round(w / 0.24))
	for k in n:
		_part("wood", c, bs, Vector3((k - (n - 1) * 0.5) * w / n, 0, 0), Vector3(w / n - 0.012, h, 0.08), col * (0.85 + 0.09 * ((k * 5) % 3)), 0.008)
	for f: float in [-1.0, 1.0]:
		for y: float in [-0.38, 0.0, 0.38]:
			_part("metal", c, bs, Vector3(0, y * h, f * 0.055), Vector3(w * 0.97, 0.11, 0.025), Color(0.2, 0.17, 0.15), 0.004)
			for k in 4:
				_part("metal", c, bs, Vector3((k - 1.5) * w * 0.26, y * h, f * 0.07), Vector3.ONE * 0.035, Color(0.4, 0.34, 0.28), 0.01)


func _build_props() -> void:
	# 中门、长道门、B 门
	_door_leaf(Vector3(37.0, 0, 20.7), 2.0, 2.95, 0.0, PAINTS[1] * 1.1)
	_door_leaf(Vector3(41.0, 0, 20.7), 2.0, 2.95, 0.0, PAINTS[1] * 1.1)
	_door_leaf(Vector3(68.45, 0, 70.9), 1.5, 2.95, 1.05, WOOD * 1.1)
	_door_leaf(Vector3(71.3, 0, 70.4), 1.35, 2.95, 0.0, WOOD * 1.1)
	_door_leaf(Vector3(7.0, 0, 26.6), 1.9, 2.95, 0.0, PAINTS[0])
	_door_leaf(Vector3(11.2, 0, 26.2), 1.7, 2.95, 1.2, PAINTS[0])
	# A 区
	_crate(34.95, 6.1, 1.25, 0.06)
	_crate(35.65, 6.05, 1.25, -0.04, 0.0, CRATE_GREEN)
	_crate(35.3, 6.08, 1.1, 0.25, 1.25)
	_crate(32.6, 5.0, 1.25, 0.1)
	_crate(29.0, 8.4, 1.3, 0.1)
	_crate(29.0, 9.2, 1.3, -0.05)
	_crate(29.02, 8.8, 1.1, 0.3, 1.3, CRATE_GREEN)
	_container(36.55, 11.55, PI / 2, Color(0.55, 0.22, 0.14))
	_barrel(31.6, 2.35)
	_barrel(31.95, 2.6, Color(0.62, 0.30, 0.14))
	_barrel(32.5, 10.1, Color(0.62, 0.30, 0.14))
	_sandbags(32.8, 12.3, 0.0, 4, 4)
	_crate(37.45, 2.6, 1.1, 0.0)
	# B 区
	_crate(4.6, 6.4, 1.3, 0.05)
	_crate(5.25, 6.35, 1.3, -0.06, 0.0, CRATE_GREEN)
	_crate(4.9, 6.38, 1.1, 0.2, 1.3)
	_crate(8.9, 8.9, 1.3, 0.12)
	_crate(9.5, 9.3, 1.1, 0.5, 0.0, CRATE_GREEN)
	_crate(2.6, 11.7, 1.3, 0.0)
	_sandbags(8.0, 4.4, 0.0, 4, 4)
	_sandbags(6.6, 10.4, 0.1, 4, 4)
	_barrel(11.6, 9.3, Color(0.62, 0.30, 0.14))
	_barrel(11.55, 9.7)
	_barrel(2.35, 6.4)
	# CT
	_truck(23.6, 6.6, PI / 2 + 0.12, Color(0.23, 0.30, 0.38))
	_crate(14.7, 6.9, 1.3, 0.1)
	_crate(14.6, 6.25, 1.0, 0.3)
	_sandbags(18.8, 7.6, 0.0, 4, 4)
	_crate(21.5, 8.5, 1.2, 0.0)
	# 中路
	_well(20.1, 15.6)
	_stall(17.0, 17.6 - 1.6, PI / 2, 0)
	_stall(22.6, 12.4, -0.0, 2)
	_crate(16.55, 11.6, 1.2, 0.1)
	_crate(22.9, 20.3, 1.3, 0.08)
	_crate(23.5, 20.3, 1.3, -0.03)
	_crate(23.45, 20.25, 1.1, 0.2, 1.3, CRATE_GREEN)
	_barrel(16.4, 21.9)
	_barrel(16.75, 22.2, Color(0.62, 0.30, 0.14))
	_crate(18.75, 24.3, 1.3, 0.05)
	_crate(18.8, 24.3, 1.15, -0.2, 1.3)
	_crate(18.45, 24.95, 1.1, 0.12, 0.0, CRATE_GREEN)
	_sandbags(17.6, 22.0, 0.0, 3, 4)
	_crate(22.4, 27.6, 1.25, 0.12)
	_barrel(17.35, 31.6)
	# T
	_truck(15.2, 36.9, 0.35, Color(0.60, 0.46, 0.28))
	_crate(25.9, 36.0, 1.3, 0.1)
	_crate(25.3, 35.6, 1.0, 0.4)
	_crate(25.95, 35.95, 1.0, 0.5, 1.3, CRATE_GREEN)
	_barrel(13.5, 41.4)
	_barrel(13.9, 41.5, Color(0.62, 0.30, 0.14))
	_stall(22.5, 41.3, PI, 1)
	_palm(_c(26.2, 41.2), 6.5)
	# A 大道
	_crate(36.6, 30.6, 1.3, 0.05)
	_crate(37.3, 30.7, 1.3, -0.08)
	_truck(33.95, 24.6, 0.08, Color(0.34, 0.40, 0.30))
	_crate(30.6, 27.9, 1.3, 0.1)
	_crate(37.3, 19.4, 1.3, 0.0)
	_crate(37.3, 18.75, 1.3, 0.05, 0.0, CRATE_GREEN)
	_barrel(33.4, 17.0)
	_barrel(33.45, 17.4, Color(0.62, 0.30, 0.14))
	_barrel(33.8, 17.15, Color(0.24, 0.40, 0.42), false)
	_palm(_c(30.6, 24.6), 7.0)
	_crate(37.3, 38.0, 1.3, 0.1)
	_sandbags(31.0, 40.4, 0.0, 4, 3)
	# 小道
	_crate(27.45, 18.45, 1.1, 0.05)
	_barrel(30.55, 16.4)
	# B 线
	_crate(6.4, 30.4, 1.2, 0.05)
	_crate(3.45, 25.3, 1.2, 0.0)
	_barrel(6.6, 23.0)
	_crate(3.4, 18.2, 1.1, 0.1)
	_crate(9.9, 25.6, 1.2, 0.15)
	_barrel(7.4, 29.5, Color(0.62, 0.30, 0.14))
	_crate(8.4, 19.4, 1.1, 0.0)
	_barrel(15.6, 17.4)
	_crate(3.6, 39.4, 1.3, 0.1)
	_crate(10.4, 14.0, 1.1, 0.08)


func _build_dressing() -> void:
	for p: Array in [[14.45, 2.4, 1.0], [25.5, 2.45, 1.0], [23.6, 11.4, 1.1], [16.4, 14.5, 0.9], [22.7, 35.5, 1.0], [11.6, 2.4, 1.0], [28.4, 2.4, 1.0], [37.6, 14.5, 1.0], [10.6, 16.6, 0.8]]:
		_pot(p[0], p[1], p[2])
	# 电线与灯串：[x0,z0,y0, x1,z1,y1, 灯]
	for w: Array in [
		[16, 13, 5.2, 24, 15, 5.4, 1], [16, 20, 5.3, 24, 19, 5.0, 1], [18, 25, 5.0, 22, 26, 5.2, 0],
		[33, 20, 5.2, 38, 22, 5.6, 0], [33, 28, 5.0, 38, 27, 5.4, 0], [13, 36, 5.2, 21, 35, 5.0, 1],
		[14, 5, 5.2, 20, 8, 5.1, 0], [28, 6, 5.0, 38, 2, 5.6, 1], [2, 8, 5.2, 12, 10, 5.0, 1],
		[27, 38, 5.0, 34, 41, 5.2, 0], [3, 15, 4.8, 6, 16, 4.9, 0], [16, 17, 6.0, 33, 20, 6.4, 0],
	]:
		_wire(Vector3(w[0] * CELL, w[2], w[1] * CELL), Vector3(w[3] * CELL, w[5], w[4] * CELL), w[6] == 1)
	# 晾衣绳
	_laundry(Vector3(6, 4.0, 33.4), Vector3(12, 4.0, 34.2))
	_laundry(Vector3(36, 4.6, 51.0), Vector3(44, 4.7, 49.4))
	# 遮阳布
	_sail([Vector3(32, 5.0, 23.0), Vector3(40.5, 4.6, 22.2), Vector3(39, 4.9, 28.5), Vector3(32, 4.6, 29.0)], Color(0.78, 0.36, 0.18))
	_sail([Vector3(41, 4.8, 36.0), Vector3(48, 5.0, 34.5), Vector3(48, 4.6, 42.0), Vector3(42, 4.7, 41.0)], Color(0.86, 0.76, 0.58))
	_sail([Vector3(36, 4.7, 70.5), Vector3(28, 5.0, 71.0), Vector3(28, 4.7, 77.0), Vector3(35, 4.9, 76.0)], Color(0.22, 0.42, 0.44))
	_sail([Vector3(66, 5.0, 49.0), Vector3(60, 4.8, 48.2), Vector3(60, 4.6, 56.0), Vector3(66, 4.8, 57.5)], Color(0.84, 0.62, 0.28))
	_sail([Vector3(4, 5.1, 9.0), Vector3(4, 4.8, 15.0), Vector3(10, 4.7, 14.5), Vector3(9.5, 5.0, 8.5)], Color(0.70, 0.28, 0.17))
	# 地毯与挂毯
	for r: Array in [
		[Vector3(35.6, 0.012, 33.8), 0.1, true, 0], [Vector3(45.6, 0.012, 27.2), 1.5, true, 1], [Vector3(45.2, 0.012, 80.0), 0.05, true, 2],
		[Vector3(32.03, 2.0, 43.2), PI / 2, false, 1], [Vector3(47.97, 2.0, 24.4), -PI / 2, false, 0], [Vector3(36.03, 2.0, 51.5), PI / 2, false, 2],
	]:
		_rug(r[0], r[1], r[2], r[3])
	_batch.lod = MeshKit.Batch.MICRO
	# 墙根杂草
	for i in 900:
		var x := _rng.randf_range(2, W - 2)
		var z := _rng.randf_range(2, H - 2)
		if not is_floor(int(x), int(z)) or is_roofed(int(x), int(z)):
			continue
		var gap := 9.0
		for d: Vector2i in SIDE_DIR:
			if not is_floor(int(x) + d.x, int(z) + d.y):
				gap = minf(gap, (ceilf(x) - x if d.x > 0 else (x - floorf(x) if d.x < 0 else (ceilf(z) - z if d.y > 0 else z - floorf(z)))))
		if gap > 0.16 or gap < 0.07:
			continue
		var q := _c(x, z)
		var hgt := _rng.randf_range(0.14, 0.42)
		var tone := Color(0.42, 0.44, 0.17).lerp(Color(0.60, 0.50, 0.24), _rng.randf())
		for k in 7:
			var a := _rng.randf() * TAU
			var tip := Vector3(cos(a) * hgt * 0.55, hgt * _rng.randf_range(0.6, 1.0), sin(a) * hgt * 0.55)
			var w := Vector3(-sin(a), 0, cos(a)) * 0.018
			var vs := PackedVector3Array()
			var ns := PackedVector3Array()
			var nn := (tip.cross(w)).normalized()
			MeshKit._poly(vs, ns, PackedVector3Array([-w, w, tip]), nn)
			MeshKit._poly(vs, ns, PackedVector3Array([-w, w, tip]), -nn)
			ns.fill(Vector3(nn.x * 0.3, 1, nn.z * 0.3).normalized())
			_batch.add("leaf", MeshKit._commit(vs, ns), Transform3D(Basis.IDENTITY, q), tone * _rng.randf_range(0.8, 1.15))
	# 碎石散布
	for i in 420:
		var x := _rng.randf_range(2, W - 2)
		var z := _rng.randf_range(2, H - 2)
		if not is_floor(int(x), int(z)):
			continue
		# 靠墙更密
		var fx: float = x - floorf(x)
		var edge := not is_floor(int(x) + (1 if fx > 0.5 else -1), int(z))
		if not edge and _rng.randf() < 0.65:
			continue
		var s := _rng.randf_range(0.03, 0.11)
		var q := _c(x, z)
		_batch.box("plaster", q + Vector3(0, s * 0.25, 0), Vector3(s * 1.5, s, s * 1.1).snappedf(0.02), Color(STONE * _rng.randf_range(0.75, 1.05), 0), 0.012, Basis(Vector3(_rng.randf(), 1, _rng.randf()).normalized(), _rng.randf() * TAU))
	_batch.lod = MeshKit.Batch.SOLID


func _rug(p: Vector3, yaw: float, flat: bool, style: int) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	var bs := Basis(Vector3.UP, yaw)
	if flat:
		bs = bs * Basis(Vector3.RIGHT, -PI / 2)
	var main: Color = [Color(0.50, 0.11, 0.09), Color(0.12, 0.24, 0.36), Color(0.55, 0.32, 0.10)][style]
	var alt: Color = [Color(0.84, 0.68, 0.42), Color(0.80, 0.42, 0.20), Color(0.24, 0.12, 0.10)][style]
	var s := Vector2(1.5, 2.3)
	_part("paint", p, bs, Vector3.ZERO, Vector3(s.x, s.y, 0.02), main)
	_part("paint", p, bs, Vector3(0, 0, 0.004), Vector3(s.x - 0.16, s.y - 0.16, 0.02), alt)
	_part("paint", p, bs, Vector3(0, 0, 0.008), Vector3(s.x - 0.24, s.y - 0.24, 0.02), main * 0.85)
	for i in 5:
		for k in 2:
			var d := 0.3 - 0.13 * k
			_part("paint", p, bs, Vector3(0, (i - 2) * 0.4, 0.012 + 0.004 * k), Vector3(d, d, 0.02), alt if k == 0 else main, 0.0, Basis(Vector3.BACK, PI / 4))
		for sx: float in [-1.0, 1.0]:
			_part("paint", p, bs, Vector3(sx * 0.42, (i - 2) * 0.4, 0.012), Vector3(0.12, 0.12, 0.02), alt * 0.9, 0.0, Basis(Vector3.BACK, PI / 4))
	for i in 12:
		for sy: float in [-1.0, 1.0]:
			_part("paint", p, bs, Vector3((i - 5.5) * 0.12, sy * (s.y * 0.5 + 0.05), 0), Vector3(0.03, 0.12, 0.012), alt)
	_batch.lod = MeshKit.Batch.SOLID


func _wire(a: Vector3, b: Vector3, bulbs: bool) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	var n := 14
	var sag := a.distance_to(b) * 0.06
	var prev := a
	for i in range(1, n + 1):
		var t := float(i) / n
		var p := a.lerp(b, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0)
		_strut("paint", prev, p, 0.012, Color(0.06, 0.055, 0.05))
		if bulbs and i < n and i % 2 == 0:
			_batch.add("paint", MeshKit.cylinder(0.025, 0.035, 0.07, 6), Transform3D(Basis.IDENTITY, p - Vector3(0, 0.05, 0)), Color(0.1, 0.1, 0.1))
			_batch.add("glow", MeshKit.cylinder(0.045, 0.035, 0.09, 8), Transform3D(Basis.IDENTITY, p - Vector3(0, 0.13, 0)), Color(1.0, 0.85, 0.6))
		prev = p
	_batch.lod = MeshKit.Batch.SOLID


func _strut(key: String, a: Vector3, b: Vector3, r: float, col: Color) -> void:
	var d := b - a
	var y := d.normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).normalized()
	_batch.add(key, MeshKit.cylinder(r, r, snappedf(d.length(), 0.01) + 0.01, 5), Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5), col)


func _laundry(a: Vector3, b: Vector3) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	_wire(a, b, false)
	var cols := [Color(0.82, 0.78, 0.70), Color(0.30, 0.42, 0.55), Color(0.70, 0.30, 0.20), Color(0.76, 0.62, 0.34), Color(0.36, 0.44, 0.34)]
	var d := b - a
	var yaw := atan2(-d.z, d.x)
	var n := int(d.length() / 0.85)
	for i in n:
		var t := (i + 0.7) / (n + 0.4)
		var p := a.lerp(b, t) - Vector3(0, d.length() * 0.06 * 4.0 * t * (1.0 - t), 0)
		var hh := 0.65 + 0.25 * (i % 3)
		_batch.box("paint", p - Vector3(0, hh * 0.5, 0), Vector3(0.6, hh, 0.02), cols[i % cols.size()], 0.0, Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, 0.08 * (i % 3 - 1)))
	_batch.lod = MeshKit.Batch.SOLID


## 四角悬挂、中部下垂的布篷（双面）。
func _sail(c: Array, col: Color) -> void:
	var n := 8
	var at := func(u: float, v: float) -> Vector3:
		var p: Vector3 = (c[0] as Vector3).lerp(c[1], u).lerp((c[3] as Vector3).lerp(c[2], u), v)
		p.y -= 0.75 * sin(PI * u) * sin(PI * v) + 0.12 * (sin(PI * u) + sin(PI * v))
		return p
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in n:
		for j in n:
			var a: Vector3 = at.call(float(i) / n, float(j) / n)
			var b: Vector3 = at.call(float(i + 1) / n, float(j) / n)
			var d: Vector3 = at.call(float(i + 1) / n, float(j + 1) / n)
			var e: Vector3 = at.call(float(i) / n, float(j + 1) / n)
			for tri: Array in [[a, b, d], [a, d, e]]:
				var nn: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
				if nn.y < 0:
					nn = -nn
				MeshKit._poly(verts, norms, PackedVector3Array(tri), nn)
				for q in 3:
					tri[q] -= Vector3(0, 0.012, 0)
				MeshKit._poly(verts, norms, PackedVector3Array(tri), -nn)
	_batch.add("paint", MeshKit._commit(verts, norms), Transform3D.IDENTITY, col)


## 地图外：沙地、错落的远景建筑、塔楼与棕榈。
func _build_outside() -> void:
	_batch.lod = MeshKit.Batch.FAR
	var g := MeshKit.convex([PackedVector3Array([Vector3(-260, 0, -260), Vector3(340, 0, -260), Vector3(340, 0, 340), Vector3(-260, 0, 340)])], Vector3(0, -5, 0))
	_batch.add("ground", g, Transform3D(Basis.IDENTITY, Vector3(0, -0.06, 0)), Color(SAND, 0.0))
	for i in 90:
		var a := TAU * i / 90.0 + _rng.randf() * 0.05
		var d := _rng.randf_range(60, 125)
		var p := Vector3(W + cos(a) * d, 0, H + sin(a) * d * 1.05)
		if p.x > -6 and p.x < W * CELL + 6 and p.z > -6 and p.z < H * CELL + 6:
			continue
		var s := Vector3(_rng.randf_range(7, 14), _rng.randf_range(5, 13), _rng.randf_range(7, 14))
		var tint: Color = PLASTERS[_rng.randi() % PLASTERS.size()]
		tint.a = 0.3
		var bs := Basis(Vector3.UP, _rng.randf_range(-0.25, 0.25))
		_batch.box("plaster", p + Vector3(0, s.y * 0.5, 0), s, tint, 0.0, bs)
		_batch.box("plaster", p + Vector3(0, s.y, 0), s * Vector3(1, 0, 1) + Vector3(0.5, 0.35, 0.5), Color(tint.lerp(STONE, 0.5), 0), 0.0, bs)
		for f in 4:
			var rb := bs * Basis(Vector3.UP, f * PI / 2)
			var half := s.z * 0.5 if f % 2 == 0 else s.x * 0.5
			var wid := s.x if f % 2 == 0 else s.z
			for fl in int(s.y / 3.0):
				for k in int(wid / 2.6):
					if _rng.randf() < 0.75:
						_part("paint", p, rb, Vector3((k + 0.5) * 2.6 - int(wid / 2.6) * 1.3, 1.9 + fl * 3.0, half), Vector3(0.9, 1.3, 0.12), Color(0.12, 0.12, 0.13))
		if i % 6 == 0:
			_batch.add("plaster", MeshKit.cylinder(1.3, 1.5, 3.0, 12), Transform3D(Basis.IDENTITY, p + Vector3(0, s.y + 1.5, 0)), Color(STONE, 0))
			_dome(p + Vector3(0, s.y + 3.0, 0), 1.7, Color(0.26, 0.48, 0.48))
	# 两座地标塔
	for t: Array in [[Vector3(98, 0, 20), 27.0], [Vector3(-16, 0, 60), 22.0]]:
		var p: Vector3 = t[0]
		var hh: float = t[1]
		_batch.box("plaster", p + Vector3(0, hh * 0.5, 0), Vector3(5, hh, 5), Color(0.82, 0.68, 0.50, 0.7))
		for k in 3:
			_batch.box("plaster", p + Vector3(0, hh * (0.4 + 0.3 * k), 0), Vector3(5.6, 0.5, 5.6), Color(STONE, 0), 0.05)
		for f in 4:
			_part("paint", p, Basis(Vector3.UP, f * PI / 2), Vector3(0, hh * 0.86, 2.5), Vector3(1.6, 2.6, 0.1), Color(0.09, 0.08, 0.08))
		_batch.add("plaster", MeshKit.cylinder(2.0, 2.2, 2.2, 14), Transform3D(Basis.IDENTITY, p + Vector3(0, hh + 1.2, 0)), Color(STONE, 0))
		_dome(p + Vector3(0, hh + 2.3, 0), 2.4, Color(0.24, 0.46, 0.48))
	# 屋顶杂物：女儿墙小屋、水箱、天线
	for b: Dictionary in _blocks:
		if b.roofed or b.w < 3 or b.h < 3 or _rng.randf() < 0.4:
			continue
		var p := Vector3((b.x + b.w * _rng.randf_range(0.3, 0.7)) * CELL, b.y, (b.z + b.h * _rng.randf_range(0.3, 0.7)) * CELL)
		match _rng.randi() % 3:
			0:
				_batch.box("plaster", p + Vector3(0, 1.1, 0), Vector3(3, 2.2, 2.6), Color(b.tint, 0.6))
				_batch.box("plaster", p + Vector3(0, 2.25, 0), Vector3(3.3, 0.18, 2.9), Color(STONE, 0), 0.03)
			1:
				_batch.add("metal", MeshKit.cylinder(0.75, 0.75, 1.5, 14), Transform3D(Basis.IDENTITY, p + Vector3(0, 1.5, 0)), Color(0.50, 0.46, 0.40))
				_batch.add("metal", MeshKit.cylinder(0.1, 0.8, 0.3, 14), Transform3D(Basis.IDENTITY, p + Vector3(0, 2.4, 0)), Color(0.42, 0.38, 0.33))
				for sx: float in [-0.5, 0.5]:
					for sz: float in [-0.5, 0.5]:
						_batch.box("metal", p + Vector3(sx, 0.4, sz), Vector3(0.09, 0.8, 0.09), Color(0.25, 0.22, 0.2))
			2:
				_strut("metal", p, p + Vector3(0, 3.2, 0), 0.035, Color(0.3, 0.28, 0.26))
				for k in 4:
					_batch.box("metal", p + Vector3(0, 2.2 + k * 0.28, 0), Vector3(1.3 - k * 0.2, 0.03, 0.03), Color(0.35, 0.33, 0.3))
	_batch.lod = MeshKit.Batch.SOLID   # 贴着场地的棕榈树要在街面上投影
	for p: Array in [[13, 1, 9], [27, 9, 9.5], [13, 9, 9.0], [31.6, 21, 9.5], [14, 23, 9.0], [27.5, 33, 9.5], [1, 25, 10], [39, 26, 10], [10, 34, 9], [24.5, 25, 10]]:
		_palm(Vector3(p[0] * CELL, 0, p[1] * CELL), p[2] + 1.5, false)
	_batch.lod = MeshKit.Batch.SOLID


func _dome(p: Vector3, r: float, col: Color) -> void:
	var prev_r := r
	var n := 6
	for i in n:
		var a := (i + 1.0) / n * PI / 2
		var nr := r * cos(a) if i < n - 1 else 0.0
		var y0 := r * 1.15 * sin(a - PI / 2 / n)
		var y1 := r * 1.15 * sin(a)
		_batch.add("paint", MeshKit.cylinder(nr, prev_r, y1 - y0, 16), Transform3D(Basis.IDENTITY, p + Vector3(0, (y0 + y1) * 0.5, 0)), col * (0.92 + 0.1 * (i % 2)))
		prev_r = nr
	_batch.add("metal", MeshKit.cylinder(0.0, 0.08, 1.2, 6), Transform3D(Basis.IDENTITY, p + Vector3(0, r * 1.15 + 0.5, 0)), Color(0.75, 0.55, 0.22))


func _build_signs() -> void:
	var red := SIGN_RED
	var blue := SIGN_BLUE
	for s: Array in SIGNS:
		var l := Label3D.new()
		l.text = s[0]
		l.font_size = 160
		l.pixel_size = s[3] / 130.0
		l.outline_size = 0
		l.modulate = Color(s[4], 0.86)
		l.shaded = true
		l.double_sided = false
		l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var p: Vector3 = s[1]
		if s[5]:
			l.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), p + Vector3(0, 0.02, 0))
		else:
			l.transform = Transform3D(Basis(Vector3.UP, s[2]), p + Basis(Vector3.UP, s[2]).z * 0.03)
		add_child(l)
	# 包点地面虚线框
	for i in 2:
		var r: Rect2 = SITE_RECT[i]
		var col := (red if i == 0 else blue).lerp(Color(0.85, 0.8, 0.7), 0.15)
		for side in 4:
			var h := side % 2 == 0
			var len := r.size.x if h else r.size.y
			var n := int(len / 1.0)
			for k in n:
				if k % 2:
					continue
				var t := (k + 0.5) * len / n
				var p := Vector3(r.position.x + (t if h else (r.size.x if side == 1 else 0.0)), 0, r.position.y + (t if not h else (r.size.y if side == 2 else 0.0)))
				if not is_floor(int(p.x / CELL), int(p.z / CELL)):
					continue
				var f0 := floor_height(p)
				if absf(floor_height(p + Vector3(0.3, 0, 0.3)) - floor_height(p - Vector3(0.3, 0, 0.3))) > 0.02:
					continue
				_batch.box("paint", p + Vector3(0, f0 + 0.003, 0), Vector3(len / n, 0.012, 0.13) if h else Vector3(0.13, 0.012, len / n), col)


func _build_light() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-44), deg_to_rad(-128), 0)
	sun.light_color = Color(1.0, 0.86, 0.68)
	sun.light_energy = 2.3
	sun.light_angular_distance = 0.4
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	environment = Environment.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/sky.gdshader")
	sm.set_shader_parameter("noise_tex", _noise_tex)
	var sky := Sky.new()
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_color = Color(0.80, 0.66, 0.52)
	environment.ambient_light_sky_contribution = 0.45
	environment.ambient_light_energy = 0.62
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.0
	environment.tonemap_agx_contrast = 1.45
	environment.ssao_radius = 1.4
	environment.ssao_intensity = 2.4
	environment.ssao_power = 1.6
	environment.ssao_light_affect = 0.12
	environment.glow_intensity = 0.5
	environment.glow_bloom = 0.02
	environment.glow_hdr_threshold = 1.2
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.86, 0.74, 0.60)
	environment.fog_density = 0.0022
	environment.fog_sky_affect = 0.0
	environment.fog_aerial_perspective = 0.4
	environment.volumetric_fog_density = 0.002
	environment.volumetric_fog_albedo = Color(1.0, 0.92, 0.8)
	environment.volumetric_fog_anisotropy = 0.5
	environment.volumetric_fog_length = 60.0
	environment.volumetric_fog_ambient_inject = 0.3
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.04
	environment.adjustment_saturation = 1.06
	var we := WorldEnvironment.new()
	we.environment = environment
	add_child(we)


func _bake_nav() -> void:
	var nm := NavigationMesh.new()
	nm.cell_size = 0.2
	nm.cell_height = 0.1
	nm.agent_radius = 0.4
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 45.0
	nm.region_min_size = 10.0
	nm.filter_baking_aabb = AABB(Vector3(0, -0.5, 0), Vector3(W * CELL, 4.0, H * CELL))
	NavigationServer3D.bake_from_source_geometry_data(nm, _nav_src)
	nav_region = NavigationRegion3D.new()
	nav_region.navigation_mesh = nm
	add_child(nav_region)
	if is_inside_tree():
		# 同步更新，建图后立即可寻路
		var map := get_world_3d().navigation_map
		NavigationServer3D.map_set_cell_size(map, nm.cell_size)
		NavigationServer3D.map_set_cell_height(map, nm.cell_height)
		NavigationServer3D.map_set_use_async_iterations(map, false)
		NavigationServer3D.region_set_use_async_iterations(nav_region.get_rid(), false)
		NavigationServer3D.map_force_update(map)
	_nav_src = NavigationMeshSourceGeometryData3D.new()
