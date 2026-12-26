extends GameMap
## 原创地图「霜岭镇」：夕阳斜照的雪山小镇。
## 西侧 T（停车场）、东侧 CT（缆车站）；北面 A 点在教堂前的石台，南面 B 点在锯木厂内，中路是高低两层的老街。

const HALL_Y := 6.2           # 锯木厂净高
const BARN_Y := 4.4           # 谷仓净高
const DOOR_Y := 3.1           # 门洞、木廊净高

const SNOW := Color(0.80, 0.835, 0.885, 0.0)
const STONE_G := Color(0.255, 0.25, 0.245, 0.25)
const TIMBER := Color(0.20, 0.125, 0.075, 0.3)
const BEAM := Color(0.155, 0.098, 0.06)
const FRESH := Color(0.52, 0.37, 0.22)       # 新锯的木料
const LIME := Color(0.60, 0.57, 0.52, 0.5)   # 白灰墙
const IRON := Color(0.075, 0.078, 0.085, 0.3)
const WARM := Color(1.0, 0.60, 0.27)
const WALLS := [Color(0.215, 0.13, 0.075, 0.3), Color(0.165, 0.105, 0.068, 0.5), Color(0.25, 0.165, 0.10, 0.6), Color(0.14, 0.095, 0.07, 0.2)]
const SHUTS := [Color(0.27, 0.055, 0.04), Color(0.06, 0.16, 0.11), Color(0.07, 0.13, 0.22), Color(0.30, 0.19, 0.07)]
const CABIN := [Color(0.50, 0.055, 0.035, 0.0), Color(0.60, 0.40, 0.06, 0.0)]

enum { CHALET, ROCK, CHURCH, MILL, STATION }

## 非地面格的外观分区 [类型, x, z, w, h]，先匹配先用，其余为木屋
var zones := [
	[CHURCH, 27, 2, 6, 3], [STATION, 40, 14, 2, 11],
	[MILL, 23, 27, 14, 13],
	[ROCK, 0, 0, 2, 40], [ROCK, 0, 0, 17, 5], [ROCK, 0, 36, 24, 4], [ROCK, 39, 24, 3, 16], [ROCK, 0, 26, 4, 14], [ROCK, 38, 0, 4, 10],
]

## 有顶区域净高 [x, z, w, h, y]，后面再有一项是说它在厂房大屋顶下面
var rooms := [[25, 29, 11, 9, HALL_Y, true], [12, 31, 6, 6, BARN_Y], [15, 6, 2, 2, DOOR_Y], [23, 30, 2, 2, DOOR_Y, true], [23, 35, 2, 2, DOOR_Y, true], [33, 27, 2, 2, DOOR_Y, true]]

## 每座镇子可以换自己的木墙色、窗板色，以及白灰墙占多少
var walls := WALLS
var shuts := SHUTS
var lime_col := LIME
var lime_k := 0.45
var sun_az := deg_to_rad(-60)

## 冷杉贴图对应的宽、高、枝条起点（米），见 tools/art/build_frost.py
const FIRS := [[7.18, 18.94, 5.78], [6.38, 14.06, 3.95], [5.54, 8.84, 0.47], [4.55, 7.78, 0.36]]

var _firs := {}
var _cabins: Array[Node3D] = []
var _cable := PackedVector3Array()
var _ns := FastNoiseLite.new()


func _init() -> void:
	map_id = "frost"
	gw = 42
	gh = 40
	snowy = true
	ambience_name = "amb_frost"
	ground_col = SNOW
	plinth_col = STONE_G
	carve = [
		[2, 17, 7, 9, 0, 1], [3, 9, 3, 8, 0, 0], [3, 5, 12, 4, 0, 0], [15, 6, 2, 2, 1, 1], [17, 3, 6, 6, 0, 1],
		[23, 2, 12, 11, 0, 1], [35, 8, 3, 3, 0, 0], [36, 11, 3, 4, 0, 0], [34, 15, 6, 9, 0, 1],
		[9, 21, 5, 3, 0, 1], [14, 17, 12, 8, 0, 1], [26, 16, 4, 3, 0, 1], [30, 17, 4, 3, 0, 1],
		[18, 9, 3, 8, 0, 1], [26, 13, 2, 3, 0, 1],
		[20, 25, 3, 3, 0, 0], [18, 28, 5, 10, 0, 0],
		[4, 26, 3, 6, 0, 0], [4, 32, 8, 4, 0, 0], [12, 31, 6, 6, 1, 1],
		[23, 30, 2, 2, 1, 1], [23, 35, 2, 2, 1, 1], [25, 29, 11, 9, 1, 1], [33, 27, 2, 2, 1, 1], [33, 24, 4, 3, 0, 0],
	]
	fill = [[27, 2, 6, 3]]
	platforms = [[16, 17, 8, 3, 1.2], [27, 5, 6, 3, 0.9], [32, 34, 4, 4, 1.1]]
	ramps = [[14, 17, 2, 3, 1, 1.2], [24, 17, 2, 3, 3, 1.2], [18, 14, 3, 3, 2, 1.2], [25, 5, 2, 3, 1, 0.9], [29, 8, 2, 2, 0, 0.9], [30, 35, 2, 2, 1, 1.1]]
	lintels = []
	buttresses = []
	site_rects = [Rect2(50, 10, 18, 14), Rect2(54, 60, 14, 13)]
	areas = [
		["T 出生点·停车场", 2, 17, 7, 9], ["林间小路", 3, 9, 3, 8], ["木屋巷", 3, 5, 12, 4], ["木廊", 15, 6, 2, 2], ["集市", 17, 3, 6, 6],
		["A 包点·教堂", 23, 2, 12, 11], ["钟楼巷", 35, 8, 4, 7], ["CT 出生点·缆车站", 34, 15, 6, 9],
		["中路西口", 9, 21, 5, 3], ["石台", 14, 17, 12, 3], ["中路", 14, 20, 12, 5], ["中路东口", 26, 16, 8, 4],
		["石阶巷", 18, 9, 3, 8], ["教堂后巷", 26, 13, 2, 3], ["水车巷", 20, 25, 3, 3], ["原木场", 18, 28, 7, 10],
		["南坡", 4, 26, 8, 10], ["谷仓", 12, 31, 6, 6], ["B 包点·锯木厂", 25, 29, 11, 9], ["B 后门", 33, 24, 4, 5],
	]
	spawn_pts = [
		[[5.3, 18.2], [5.3, 19.8], [5.3, 21.4], [5.3, 23.0], [5.3, 24.6], [3.4, 18.2], [3.4, 19.8], [3.4, 21.4], [3.4, 23.0], [3.4, 24.6]],
		[[36.6, 16.2], [36.6, 17.8], [36.6, 19.4], [36.6, 21.0], [36.6, 22.6], [38.5, 16.2], [38.5, 17.8], [38.5, 19.4], [38.5, 21.0], [38.5, 22.6]],
	]
	spawn_yaws = [-PI / 2, PI / 2]
	buy_rects = [Rect2(4, 34, 14, 18), Rect2(68, 30, 12, 18)]
	site_centers = [[30.0, 6.4], [30.0, 33.0]]
	plant_pts = [
		[[30.0, 6.4], [27.8, 9.6], [32.6, 9.8], [33.6, 7.2], [30.2, 11.3]],
		[[30.0, 33.0], [28.2, 31.6], [32.2, 31.8], [28.6, 35.4], [30.4, 34.6]],
	]
	route_pts = [
		[
			[[4.5, 15.0], [4.5, 7.5], [10.0, 7.0], [16.0, 7.0], [20.0, 6.0], [24.0, 9.4], [28.0, 9.6]],
			[[9.0, 22.4], [13.4, 22.4], [14.6, 18.5], [19.5, 18.5], [19.5, 12.0], [20.0, 7.6], [24.0, 6.4], [28.2, 6.6]],
			[[9.0, 22.4], [16.0, 22.4], [24.6, 21.4], [25.6, 18.4], [27.0, 17.0], [27.0, 13.4], [28.4, 10.6]],
		], [
			[[5.5, 27.0], [5.5, 33.5], [12.0, 33.6], [17.6, 33.6], [20.4, 35.8], [24.0, 36.0], [27.4, 35.4]],
			[[9.0, 22.4], [16.0, 22.6], [21.4, 24.4], [21.4, 27.6], [21.4, 31.0], [24.0, 31.0], [27.4, 31.6]],
			[[5.5, 27.0], [5.5, 33.5], [12.0, 33.6], [17.6, 33.6], [20.4, 31.2], [24.0, 31.0], [27.4, 31.6]],
		],
	]
	weak_pts = [[0, 4], [3], []]
	hold_pts = [
		[
			[34.0, 6.8, 24.0, 8.8], [31.6, 5.6, 23.4, 7.6], [34.3, 11.8, 24.0, 8.0], [32.4, 7.1, 24.0, 7.0],
			[36.0, 9.2, 24.0, 8.4], [35.4, 7.6, 24.0, 7.4], [32.2, 11.6, 27.2, 12.8],
		], [
			[35.2, 30.4, 25.0, 31.0], [34.6, 35.6, 25.0, 36.0], [26.0, 33.4, 24.6, 31.0], [28.6, 37.2, 25.0, 36.0],
			[31.7, 29.8, 25.0, 31.0], [34.1, 32.9, 25.0, 31.0], [31.8, 34.2, 25.0, 36.0],
		], [
			[29.4, 17.0, 24.0, 18.6], [25.0, 23.8, 14.0, 22.4], [23.2, 17.8, 14.4, 18.6], [31.9, 17.5, 26.0, 18.4],
			[32.8, 18.6, 26.0, 17.4], [27.0, 14.0, 27.0, 17.6],
		],
	]
	var white := Color(0.80, 0.78, 0.72)
	signs = [
		["A", Vector3(45.94, 3.2, 9.0), 0.0, 1.7, SIGN_RED, false],
		["B", Vector3(47.9, 3.7, 63.5), -PI / 2, 1.5, SIGN_BLUE, false],
		["A", Vector3(48.0, 0, 21.0), PI / 2, 2.4, SIGN_RED, true],
		["B", Vector3(41.0, 0, 66.0), PI / 2, 2.4, SIGN_BLUE, true],
		["霜岭锯木厂", Vector3(47.9, 5.2, 65.0), -PI / 2, 0.95, white, false],
		["缆 车 站", Vector3(79.8, 5.1, 39.0), -PI / 2, 1.1, white, false],
	]


func menu_orbit() -> Dictionary:
	return {center = Vector3(57, 4.4, 17), radius = 8.4, height = 2.6}      # 教堂广场上空


func _zone(x: int, z: int) -> int:
	for r: Array in zones:
		if x >= r[1] and z >= r[2] and x < r[1] + r[3] and z < r[2] + r[4]:
			return r[0]
	return CHALET


func _roof_y(x: int, z: int) -> float:
	for r: Array in rooms:
		if x >= r[0] and z >= r[1] and x < r[0] + r[2] and z < r[1] + r[3]:
			return r[4]
	return DOOR_Y


# ───────────────────────── 材质与灯光 ─────────────────────────

func _setup_materials() -> void:
	gi_gain = 1.0
	gi_glow = 8.0
	prop_dust = Color(0.90, 0.92, 0.945)
	_ns.seed = 31
	_ns.frequency = 0.11
	_ns.fractal_octaves = 3
	_shared_textures(37, func(_x: int, _z: int) -> bool: return false)
	_scan("ground", 18, ["snow", "cobble"], 0.88)
	_scan("snow", 18, ["snow", "cobble"], 0.88)
	_scan("plaster", 17, ["drystone"], 0.95, 0.0, {chroma = 0.25})      # 毛石墙、平台侧面
	_scan("lime", 17, ["plaster"], 0.95, 0.0, {chroma = 0.5})
	_scan("siding", 17, ["planks"], 0.9, 0.0, {chroma = 0.45})          # 竖拼木墙
	_scan("boards", 17, ["boards"], 0.9, 0.0, {chroma = 0.45})          # 横拼木墙、地板
	_scan("studded", 17, ["studded"], 0.9, 0.0, {chroma = 0.6})
	_scan("rock", 17, ["rockface"], 0.95, 0.0, {chroma = 0.35})
	_scan("wood", 2, ["wood"], 0.8)
	_scan("paint", 3, ["wood"], 0.7)
	_scan("metal", 4, ["metal", "rust"], 0.5, 0.3)
	_scan("cloth", 5, ["linen"], 0.95)
	_scan("bark", 6, ["bark"], 0.9)
	_scan("glass", 14, ["metal"], 0.12)
	_far_mat = _scan("far", 20, ["planks", "drystone", "snow"], 0.95, 0.0, {haze_col = Vector3(0.50, 0.57, 0.70), haze_k = Vector3(0.0016, 60.0, 0.45), far_sky = Vector3(0.42, 0.54, 0.78), far_bounce = Vector3(0.36, 0.38, 0.46)})
	_emitter("glow", Color(1.0, 0.66, 0.32), 3.4)
	_led_material(1.6)
	var ice := StandardMaterial3D.new()
	ice.albedo_color = Color(0.62, 0.74, 0.84)
	ice.roughness = 0.08
	ice.metallic_specular = 0.8
	_batch.material("ice", ice)


func _build_light() -> void:
	super._build_light()
	sun.rotation = Vector3(deg_to_rad(-23.0), sun_az, 0)
	sun.light_color = Color(1.0, 0.72, 0.44)
	sun.light_energy = 3.4
	environment.sky.sky_material = _sky_material("frost", 6.0, 215.9, 0.62, Color(0.94, 0.98, 1.10), Color(0.42, 0.46, 0.56), Color(0.80, 0.62, 0.50), 0.25, Vector3(26, 17, 8))
	environment.ambient_light_color = Color(0.52, 0.64, 0.92)
	environment.ambient_light_sky_contribution = 0.6
	environment.ambient_light_energy = 0.6
	environment.tonemap_exposure = 0.82
	environment.tonemap_agx_contrast = 1.45
	environment.fog_light_color = Color(0.66, 0.62, 0.68)
	environment.fog_density = 0.0016
	environment.fog_sky_affect = 0.0
	environment.fog_aerial_perspective = 0.3
	environment.volumetric_fog_density = 0.004
	environment.volumetric_fog_albedo = Color(1.0, 0.95, 0.9)
	environment.volumetric_fog_anisotropy = 0.65
	_grade([Color(0.0, 0.010, 0.030), Color(0.222, 0.240, 0.272), Color(0.495, 0.500, 0.505), Color(0.775, 0.755, 0.725), Color(1.0, 0.985, 0.95)])
	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 1.10
	_snowfall()


## 灯具照明，中远距离淡出。shadow 只在高画质生效，留给少数几盏。
func _omni(p: Vector3, energy := 1.6, reach := 8.0, col := WARM, shadow := false) -> void:
	var l := OmniLight3D.new()
	l.position = p
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.1
	l.light_volumetric_fog_energy = 1.2
	l.distance_fade_enabled = true
	l.distance_fade_begin = 50.0
	add_child(l)
	if shadow:
		_lamps.append(l)


func _snowfall() -> void:
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/snowfall.gdshader")
	m.set_shader_parameter("open_tex", _open_tex)
	m.set_shader_parameter("map_size", size_m())
	q.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = 2600
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	mm.custom_aabb = AABB(Vector3(-400, -50, -400), Vector3(900, 200, 900))
	var mi := MultiMeshInstance3D.new()
	mi.name = "Snowfall"
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func apply_quality(q: int) -> void:
	super.apply_quality(q)
	var s: MultiMeshInstance3D = get_node_or_null("Snowfall")
	if s:
		s.multimesh.visible_instance_count = [700, 1500, 2600][q]


# ───────────────────────── 曲面 ─────────────────────────

## 由顶点网格生成平滑曲面。行与列的方向须使 (行进 × 列进) 指向外侧。
func _sheet(g: Array[PackedVector3Array]) -> ArrayMesh:
	var nr := g.size()
	var nc := g[0].size()
	var nn: Array[PackedVector3Array] = []
	for i in nr:
		var row := PackedVector3Array()
		for j in nc:
			var a := g[mini(i + 1, nr - 1)][j] - g[maxi(i - 1, 0)][j]
			var b := g[i][mini(j + 1, nc - 1)] - g[i][maxi(j - 1, 0)]
			row.append(a.cross(b).normalized())
		nn.append(row)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	for i in nr - 1:
		for j in nc - 1:
			for k: Vector2i in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0)]:
				v.append(g[i + k.x][j + k.y])
				n.append(nn[i + k.x][j + k.y])
	return MeshKit._commit(v, n)


func _stops(w: float, soft_a: bool, soft_b: bool, step: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if soft_a:
		out.append_array([-w * 0.5, -w * 0.5 - 0.02, -w * 0.5 + 0.10])
	else:
		out.append(-w * 0.5)
	var a := -w * 0.5 + (0.32 if soft_a else 0.0)
	var b := w * 0.5 - (0.32 if soft_b else 0.0)
	var n := maxi(1, int(round((b - a) / step)))
	for i in range(0 if soft_a else 1, n + (1 if soft_b else 0)):
		out.append(lerpf(a, b, float(i) / n))
	if soft_b:
		out.append_array([w * 0.5 - 0.10, w * 0.5 + 0.02, w * 0.5])
	else:
		out.append(w * 0.5)
	return out


## 一床积雪：xf 原点为底面中心，局部 y 朝上；soft 依次为 -x、+x、-z、+z 边是否收圆。
func _pillow(xf: Transform3D, w: float, d: float, t: float, soft := [true, true, true, true], step := 1.0, rough := 0.35) -> void:
	if w < 0.3 or d < 0.3:
		return
	var step2 := minf(step, minf(w, d) * 0.4)
	var xs := _stops(w, soft[0], soft[1], step2)
	var zs := _stops(d, soft[2], soft[3], step2)
	var edge := func(v: float, half: float, sa: bool, sb: bool) -> float:
		var e := INF
		if sa: e = minf(e, v + half)
		if sb: e = minf(e, half - v)
		return e
	var g: Array[PackedVector3Array] = []
	for z in zs:
		var row := PackedVector3Array()
		for x in xs:
			var e := minf(edge.call(x, w * 0.5, soft[0], soft[1]), edge.call(z, d * 0.5, soft[2], soft[3]))
			var p := xf * Vector3(x, 0, z)
			var h := t * (1.0 + rough * (_ns.get_noise_3d(p.x * 3.0, p.y, p.z * 3.0) * 1.6))
			if e < 0.0: h *= 0.42
			elif e < 0.001: h = 0.0
			elif e < 0.2: h *= 0.80
			row.append(Vector3(x, h, z))
		g.append(row)
	_batch.add("snow", _sheet(g), xf, SNOW)


## 墙根的雪堆：断面为缓坡，长度方向起伏。p 为墙脚中点，bs.z 朝外。
func _drift(p: Vector3, bs: Basis, len: float, wide := 0.7, tall := 0.38) -> void:
	var n := maxi(2, int(len / 0.7))
	var g: Array[PackedVector3Array] = []
	for k in 5:
		var row := PackedVector3Array()
		for i in n + 1:
			var x := (float(i) / n - 0.5) * len
			var q := p + bs.x * x
			var m := 0.45 + 1.1 * absf(_ns.get_noise_2d(q.x * 2.2 + q.z * 0.7, q.z * 2.2 - q.x * 0.6)) + 0.25 * _ns.get_noise_2d(q.x * 9.0, q.z * 9.0)
			m *= minf(1.0, 0.25 + minf(i, n - i) * 0.4)
			var f: float = [0.0, 0.18, 0.45, 0.75, 1.0][k]
			row.append(Vector3(x, tall * m * [1.0, 0.86, 0.45, 0.12, -0.01][k], 0.02 + f * wide * (0.6 + 0.4 * m)))
		g.append(row)
	_batch.add("snow", _sheet(g), Transform3D(bs, p), SNOW)


func _icicles(a: Vector3, b: Vector3, dens := 2.2) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	var n := int(a.distance_to(b) * dens)
	for i in n:
		var h := absf(_rng.randfn(0.0, 0.22)) + 0.05
		if _rng.randf() < 0.35:
			continue
		h = snappedf(minf(h, 0.65), 0.05)
		_batch.add("ice", MeshKit.cylinder(0.022, 0.002, h, 5), Transform3D(Basis.IDENTITY, a.lerp(b, (i + _rng.randf()) / n) - Vector3(0, h * 0.5, 0)), Color.WHITE)
	_batch.lod = MeshKit.Batch.SOLID


# ───────────────────────── 墙体 ─────────────────────────

func _build_walls() -> void:
	_block.resize(gw * gh)
	_block.fill(-1)
	var air := _body("stone", 16)
	var wood := _body("wood")
	var lid := func(x0: float, z0: float, w: float, h: float, y: float) -> void:
		var a := BoxShape3D.new()
		a.size = Vector3(w * CELL, 14, h * CELL)
		_shape(air, a, Transform3D(Basis.IDENTITY, Vector3((x0 + w * 0.5) * CELL, y + 7.0, (z0 + h * 0.5) * CELL)))
	for r: Array in _greedy(func(x: int, z: int) -> int: return -1 if is_floor(x, z) else _zone(x, z), 6):
		var kind: int = r[4]
		var y: float = [4.9, 5.4, 5.9][_rng.randi() % 3]
		match kind:
			ROCK: y = [5.6, 6.4, 7.2][_rng.randi() % 3]
			CHURCH: y = 7.6
			MILL: y = 7.2
			STATION: y = 6.4
		y += _blocks.size() * 0.003
		var tint: Color = walls[_rng.randi() % walls.size()]
		var size := Vector3(r[2] * CELL, y, r[3] * CELL)
		var ctr := Vector3((r[0] + r[2] * 0.5) * CELL, y * 0.5, (r[1] + r[3] * 0.5) * CELL)
		_col_box(_stone_body if kind in [ROCK, CHURCH] else wood, ctr, size)
		lid.call(r[0], r[1], r[2], r[3], y)
		var b := {x = r[0], z = r[1], w = r[2], h = r[3], y = y, tint = tint, kind = kind, lime = _rng.randf() < lime_k, shut = _rng.randi() % shuts.size()}
		_blocks.append(b)
		for z in range(r[1], r[1] + r[3]):
			for x in range(r[0], r[0] + r[2]):
				_block[z * gw + x] = _blocks.size() - 1
		match kind:
			ROCK:
				_batch.box("rock", ctr - Vector3(0, 0.3, 0), size - Vector3(1.5, 0.6, 1.5), Color(0.17, 0.165, 0.16, 0.3))
				_pillow(Transform3D(Basis.IDENTITY, Vector3(ctr.x, y - 0.55, ctr.z)), size.x + 0.3, size.z + 0.3, 0.75, [true, true, true, true], 1.3, 0.8)
			CHURCH:
				_batch.box("lime", ctr, size, LIME)
			MILL:
				_batch.box("siding", ctr, size, Color(0.19, 0.125, 0.08, 0.6))
			STATION:
				_batch.box("lime", ctr, size, LIME)
				_batch.box("boards", Vector3(ctr.x, 5.2, ctr.z), Vector3(size.x + 0.1, 2.4, size.z + 0.02), WALLS[0])
			_:
				var cut := 2.75 if b.lime else 1.05
				b.cut = cut
				_batch.box("lime" if b.lime else "plaster", Vector3(ctr.x, cut * 0.5, ctr.z), Vector3(size.x, cut, size.z), lime_col if b.lime else STONE_G)
				_batch.box("siding" if int(r[0]) % 2 else "boards", Vector3(ctr.x, (cut + y) * 0.5, ctr.z), Vector3(size.x + 0.10, y - cut, size.z + 0.10), tint)
				_gable(ctr.x, ctr.z, size.x, size.z, y, tint)
	for r: Array in rooms:
		_roof(r, lid)
	_big_roofs()
	for b: Dictionary in _blocks:
		for side in 4:
			_dress_side(b, side)


## 锯木厂大屋顶、教堂中殿与缆车站
func _big_roofs() -> void:
	_gable(60.0, 66.6, 28.6, 25.2, 7.25, Color(0.19, 0.125, 0.08, 0.6), true, 0.40)
	_gable(58.0, 7.0, 8.0, 6.0, 7.65, LIME, false, 0.95, "lime")
	_gable(82.0, 39.0, 4.0, 22.0, 6.45, WALLS[0], false, 0.5)
	_steeple()


## 双坡屋顶：木檐板、椽头、厚雪、冰凌。along_x 指定屋脊方向，缺省取长边。
func _gable(cx: float, cz: float, sx: float, sz: float, y: float, tint: Color, along_x = null, pitch := 0.0, wall := "siding") -> void:
	var ax: bool = sx >= sz if along_x == null else along_x
	var L := sx if ax else sz
	var half := (sz if ax else sx) * 0.5
	var k: float = pitch if pitch > 0.0 else minf(0.78, 3.6 / half)
	var bs := Basis.IDENTITY if ax else Basis(Vector3.UP, PI / 2)       # 局部 x 沿屋脊，z 为坡向
	var o := Vector3(cx, y, cz)
	var rise := half * k
	# 山墙
	_batch.add(wall, MeshKit.convex([
		PackedVector3Array([Vector3(-L * 0.5, 0, -half), Vector3(-L * 0.5, 0, half), Vector3(-L * 0.5, rise, 0)]),
		PackedVector3Array([Vector3(L * 0.5, 0, -half), Vector3(L * 0.5, 0, half), Vector3(L * 0.5, rise, 0)]),
	], Vector3(0, rise * 0.3, 0)), Transform3D(bs, o), tint)
	var eave := 0.75
	var over := 0.6
	var ang := atan(k)
	var sl := (half + eave) / cos(ang)
	for f: float in [-1.0, 1.0]:
		# 坡面局部系：x 沿屋脊，z 由屋脊指向檐口，y 朝外
		var tb := bs * Basis(Vector3.RIGHT, f * ang) if f > 0.0 else bs * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, ang)
		var mid := o + Vector3(0, rise + 0.10, 0) + tb.z * sl * 0.5
		_batch.box("wood", mid, Vector3(L + over * 2.0, 0.14, sl), BEAM * 1.1, 0.0, tb)
		_pillow(Transform3D(tb, mid + tb.y * 0.05), L + over * 2.0 + 0.12, sl + 0.14, 0.34, [true, true, false, true], 1.7, 0.4)
		_batch.lod = MeshKit.Batch.DETAIL
		var n := int(L / 0.95)
		for i in n + 1:
			_batch.box("wood", mid + tb.x * ((float(i) / n - 0.5) * (L + 0.6)) + tb.z * (sl * 0.5 - 0.42) - tb.y * 0.14, Vector3(0.12, 0.16, 0.9), BEAM * 0.9, 0.0, tb)
		_batch.lod = MeshKit.Batch.SOLID
		for e: float in [-1.0, 1.0]:      # 封檐板
			_batch.box("wood", mid + tb.x * e * (L * 0.5 + over) - tb.y * 0.04, Vector3(0.07, 0.30, sl + 0.04), BEAM * 1.5, 0.0, tb)
		var ec := mid + tb.z * (sl * 0.5) - tb.y * 0.05
		_icicles(ec - tb.x * (L * 0.5 + over), ec + tb.x * (L * 0.5 + over))
	_pillow(Transform3D(bs, o + Vector3(0, rise + 0.36, 0)), L + over * 2.0 + 0.1, 0.9, 0.16, [true, true, true, true], 1.7, 0.3)


func _chimney(x: float, z: float, y: float, h := 2.2) -> void:
	_batch.box("plaster", Vector3(x, y + h * 0.5, z), Vector3(0.95, h, 0.8), STONE_G * 1.1)
	_batch.box("plaster", Vector3(x, y + h, z), Vector3(1.15, 0.16, 1.0), STONE_G, 0.02)
	_batch.add("metal", MeshKit.cylinder(0.16, 0.18, 0.5, 10), Transform3D(Basis.IDENTITY, Vector3(x, y + h + 0.3, z)), IRON)
	_pillow(Transform3D(Basis.IDENTITY, Vector3(x, y + h + 0.06, z)), 1.15, 1.0, 0.24)


## 有顶区域的楼板与梁架
func _roof(r: Array, lid: Callable) -> void:
	var y: float = r[4]
	var hall := y > 4.0
	var under: bool = r.size() > 5
	var top := 7.2 if under else y + 0.5
	var size := Vector3(r[2] * CELL, top - y, r[3] * CELL)
	var ctr := Vector3((r[0] + r[2] * 0.5) * CELL, (top + y) * 0.5, (r[1] + r[3] * 0.5) * CELL)
	_col_box(_body("wood"), ctr, size)
	lid.call(r[0], r[1], r[2], r[3], top)
	_batch.box("boards", ctr, size, Color(0.15, 0.10, 0.068, 0.3))
	gi_lids.append([r[0], r[1], r[2], r[3], y, top])
	if not under:      # 谷仓、木廊各有自己的屋顶；厂房门洞在大屋顶下
		_gable(ctr.x, ctr.z, size.x + (0.6 if hall else 0.0), size.z + (0.0 if hall else 1.6), top, TIMBER, hall, 0.55 if hall else 0.75)
	if not hall:
		var along_x: bool = is_floor(r[0] - 1, r[1]) and is_floor(r[0] + r[2], r[1])
		for f: float in [-1.0, 1.0]:
			var ob := Basis(Vector3.UP, PI / 2 * f) if along_x else Basis(Vector3.UP, 0.0 if f > 0.0 else PI)
			var c := Vector3(ctr.x, 0, ctr.z) + ob.z * ((size.x if along_x else size.z) * 0.5 + 0.03)
			var w := size.z if along_x else size.x
			_part("wood", c, ob, Vector3(0, y + 0.12, 0), Vector3(w + 0.7, 0.34, 0.26), BEAM * 1.3, 0.02)
			for sx: float in [-1.0, 1.0]:
				_part("wood", c, ob, Vector3(sx * (w * 0.5 + 0.02), y * 0.5, 0), Vector3(0.28, y, 0.26), BEAM * 1.3, 0.02)
				_part("wood", c, ob, Vector3(sx * (w * 0.5 - 0.42), y - 0.42, 0), Vector3(0.14, 1.15, 0.14), BEAM * 1.2, 0.01, Basis(Vector3.BACK, sx * -0.8))
		_lantern(Vector3(ctr.x, y - 0.02, ctr.z))
		_omni(Vector3(ctr.x, y - 0.55, ctr.z), 1.5, 7.0)
		return
	# 梁架
	var L := size.x
	var n := int(size.z / 4.0)
	for i in n + 1:
		var z := ctr.z - size.z * 0.5 + 0.2 + i * (size.z - 0.4) / n
		_batch.box("wood", Vector3(ctr.x, y - 0.16, z), Vector3(L, 0.32, 0.26), BEAM * 1.25, 0.02)
		if y > 5.0:
			_batch.box("wood", Vector3(ctr.x, y - 1.25, z), Vector3(L, 0.22, 0.20), BEAM * 1.25, 0.02)
			for k in int(L / 2.0):
				var x0 := ctr.x - L * 0.5 + k * 2.0
				var up := k % 2 == 0
				_beam(Vector3(x0, y - (1.2 if up else 0.2), z), Vector3(x0 + 2.0, y - (0.2 if up else 1.2), z), 0.13)
	for i in int(L / 1.1):
		_batch.box("wood", Vector3(ctr.x - L * 0.5 + 0.55 + i * 1.1, y - 0.03, ctr.z), Vector3(0.12, 0.14, size.z), BEAM)


func _beam(a: Vector3, b: Vector3, t: float, col := BEAM * 1.25) -> void:
	var d := b - a
	var y := d.normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).normalized()
	_batch.add("wood", MeshKit.bevel_box(Vector3(t, snappedf(d.length(), 0.01), t), 0.0), Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5), col)


func _lantern(p: Vector3, lit := true) -> void:
	_strut("metal", p, p - Vector3(0, 0.25, 0), 0.008, IRON)
	_model("lantern", Transform3D(Basis.IDENTITY, p - Vector3(0, 0.76, 0)), Color(1, 1, 1, 0), true)


## 教堂钟楼：白墙塔身、钟窗、铜绿尖顶
func _steeple() -> void:
	var c := Vector3(64.0, 0, 7.0)
	var W2 := 4.4
	_batch.box("lime", c + Vector3(0, 8.0, 0), Vector3(W2, 16.0, W2), LIME)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			for i in 20:      # 隅石
				var w := 0.62 if i % 2 else 0.42
				_batch.box("plaster", c + Vector3(sx * (W2 * 0.5 - w * 0.5 + 0.05), 0.4 + i * 0.8, sz * (W2 * 0.5 - (1.04 - w) * 0.5 + 0.05)), Vector3(w, 0.74, 1.04 - w), STONE_G * 1.35, 0.02)
	for y: float in [7.9, 11.6, 16.0]:
		_batch.box("plaster", c + Vector3(0, y, 0), Vector3(W2 + 0.45, 0.28, W2 + 0.45), STONE_G * 1.3, 0.05)
		_pillow(Transform3D(Basis.IDENTITY, c + Vector3(0, y + 0.13, 0)), W2 + 0.5, W2 + 0.5, 0.12, [true, true, true, true], 1.2)
	for side in 4:
		var bs := Basis(Vector3.UP, side * PI / 2)
		var q := c + bs.z * W2 * 0.5
		for sx: float in [-0.75, 0.75]:      # 钟窗
			_part("glass", q, bs, Vector3(sx, 13.7, -0.02), Vector3(0.95, 2.4, 0.12), Color(0.02, 0.02, 0.025, 0.0))
			_batch.add("plaster", MeshKit.half_disc(0.62, 0.16, 14), Transform3D(bs, q + bs * Vector3(sx, 14.9, 0.02)), STONE_G * 1.4)
			_batch.add("glass", MeshKit.half_disc(0.475, 0.20, 14), Transform3D(bs, q + bs * Vector3(sx, 14.9, 0.02)), Color(0.02, 0.02, 0.025, 0.0))
			for k in 7:
				_part("wood", q, bs, Vector3(sx, 12.7 + k * 0.34, 0.03), Vector3(0.95, 0.05, 0.22), BEAM * 1.4, 0.0, Basis(Vector3.RIGHT, 0.6))
		# 钟面
		_batch.add("lime", MeshKit.cylinder(0.95, 0.95, 0.10, 28), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), q + bs * Vector3(0, 9.8, 0.04)), Color(0.72, 0.69, 0.62, 0.0))
		_batch.lod = MeshKit.Batch.DETAIL
		for k in 12:
			var a := k * TAU / 12.0
			_part("metal", q, bs, Vector3(sin(a) * 0.76, 9.8 + cos(a) * 0.76, 0.10), Vector3(0.05, 0.18, 0.02), IRON, 0.0, Basis(Vector3.BACK, -a))
		_part("metal", q, bs, Vector3(0.17, 9.95, 0.115), Vector3(0.05, 0.46, 0.02), IRON, 0.0, Basis(Vector3.BACK, -0.85))
		_part("metal", q, bs, Vector3(-0.26, 9.98, 0.125), Vector3(0.035, 0.66, 0.02), IRON, 0.0, Basis(Vector3.BACK, 0.97))
		_batch.lod = MeshKit.Batch.SOLID
	# 尖顶：八角锥，北坡留雪
	var H := 9.5
	var r0 := 3.0
	var ring := []
	var ring2 := []
	for i in 8:
		var a := (i + 0.5) * TAU / 8.0
		ring.append(Vector3(sin(a) * r0, 0, cos(a) * r0))
		ring2.append(Vector3(sin(a) * r0 * 0.60, H * 0.26, cos(a) * r0 * 0.60))
	var lower := []
	var upper := []
	for i in 8:
		var j := (i + 1) % 8
		lower.append(PackedVector3Array([ring[i], ring[j], ring2[j], ring2[i]]))
		upper.append(PackedVector3Array([ring2[i], ring2[j], Vector3(0, H, 0)]))
	var green := Color(0.13, 0.25, 0.22, 0.25)
	_batch.add("metal", MeshKit.convex(lower, Vector3(0, 1, 0)), Transform3D(Basis.IDENTITY, c + Vector3(0, 16.1, 0)), green)
	_batch.add("metal", MeshKit.convex(upper, Vector3(0, 3, 0)), Transform3D(Basis.IDENTITY, c + Vector3(0, 16.1, 0)), green)
	_strut("metal", c + Vector3(0, 25.4, 0), c + Vector3(0, 27.6, 0), 0.05, Color(0.45, 0.32, 0.08, 0.0))
	_batch.box("metal", c + Vector3(0, 26.9, 0), Vector3(0.9, 0.09, 0.09), Color(0.45, 0.32, 0.08, 0.0))
	_batch.add("metal", MeshKit.cylinder(0.02, 0.22, 0.4, 12), Transform3D(Basis.IDENTITY, c + Vector3(0, 25.6, 0)), Color(0.45, 0.32, 0.08, 0.0))


func _build_ground() -> void:
	super._build_ground()
	# 屋内木地板：脚步与弹着按木头算
	var b := _body("wood")
	for r: Array in rooms:
		var size := Vector3(r[2] * CELL, 0.1, r[3] * CELL)
		var c := Vector3((r[0] + r[2] * 0.5) * CELL, -0.04, (r[1] + r[3] * 0.5) * CELL)
		_col_box(b, c, size)
		_batch.box("boards", c + Vector3(0, 0.002, 0), size, Color(0.42, 0.33, 0.24, 0.5))


func _occluder_boxes() -> Array:
	var out := []
	for r: Array in _greedy(func(x: int, z: int) -> int: return -1 if is_floor(x, z) else (1 if _zone(x, z) == ROCK else 0)):
		var k := 0.8 if r[4] == 1 else 0.12
		out.append([Vector3(r[0] * CELL + k, 0.0, r[1] * CELL + k), Vector3((r[0] + r[2]) * CELL - k, 4.6, (r[1] + r[3]) * CELL - k)])
	for r: Array in rooms:
		out.append([Vector3(r[0] * CELL, r[4] + 0.05, r[1] * CELL), Vector3((r[0] + r[2]) * CELL, r[4] + 0.45, (r[1] + r[3]) * CELL)])
	return out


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
	if roofed:
		var head := p + out * 0.3
		_face_inside(p, bs, len, _roof_y(int(head.x / CELL), int(head.z / CELL)))
		return
	match int(b.kind):
		ROCK: _face_rock(p, bs, len, b.y)
		CHURCH: _face_church(p, bs, len, side)
		MILL: _face_mill(p, bs, len)
		STATION: _face_station(p, bs, len)
		_: _face_chalet(p, bs, len, b)
	_drift(p + out * (-0.3 if b.kind == ROCK else 0.0), bs, len, 0.95 if b.kind == ROCK else 0.65)


## 屋内墙面：木板、立柱、横档
func _face_inside(p: Vector3, bs: Basis, len: float, ry: float) -> void:
	_part("boards", p, bs, Vector3(0, ry * 0.5, 0.02), Vector3(len, ry, 0.05), Color(0.24, 0.16, 0.10, 0.4))
	_part("plaster", p, bs, Vector3(0, 0.35, 0.06), Vector3(len, 0.7, 0.10), STONE_G)
	if ry < 4.0:
		return
	var m := maxi(1, int(len / 4.0))
	for i in m + 1:
		var x := -len * 0.5 + 0.16 + i * (len - 0.32) / m
		_part("wood", p, bs, Vector3(x, ry * 0.5, 0.16), Vector3(0.28, ry, 0.26), BEAM * 1.4, 0.02)
	_part("wood", p, bs, Vector3(0, 2.7, 0.10), Vector3(len, 0.18, 0.12), BEAM * 1.3)
	if ry > 5.0:
		_part("wood", p, bs, Vector3(0, 4.6, 0.10), Vector3(len, 0.18, 0.12), BEAM * 1.3)
		for i in m:       # 高窗
			var q := p + bs.x * (-len * 0.5 + (i + 0.5) * len / m)
			_part("glow", q, bs, Vector3(0, 3.65, 0.05), Vector3(1.5, 0.95, 0.03), Color(0.62, 0.72, 0.95))
			_batch.lod = MeshKit.Batch.DETAIL
			for k in 4:
				_part("wood", q, bs, Vector3((k - 1.5) * 0.5, 3.65, 0.08), Vector3(0.06, 1.0, 0.05), BEAM)
			_part("wood", q, bs, Vector3(0, 3.65, 0.08), Vector3(1.6, 0.05, 0.05), BEAM)
			_batch.lod = MeshKit.Batch.SOLID


func _sign_near(q: Vector3, r: float) -> bool:
	return signs.any(func(g: Array) -> bool: return not g[5] and Vector2(g[1].x - q.x, g[1].z - q.z).length() < r + g[3] * 1.2)


## 岩壁：向墙内凹凸起伏，两端收平以免相邻面之间露缝
func _face_rock(p: Vector3, bs: Basis, len: float, h: float) -> void:
	var n := int(len / 0.5)
	var m := 11
	var g: Array[PackedVector3Array] = []
	for j in m + 1:
		var row := PackedVector3Array()
		for i in n + 1:
			var x := (float(i) / n - 0.5) * len
			var y := h * float(j) / m
			var q := p + bs.x * x
			var e := minf(1.0, minf(i, n - i) / 2.0)
			var u := q.x + q.z
			var a := 0.5 + 0.9 * _ns.get_noise_2d(u * 2.0, y * 3.4) + 0.35 * _ns.get_noise_2d(u * 7.0, y * 9.0)
			# 层状台阶
			a = lerpf(a, snappedf(a, 0.25), 0.55)
			row.append(Vector3(x, y - 0.05, -0.72 * clampf(a, 0.0, 1.0) * e - 0.30 * pow(float(j) / m, 2.0) * e))
		g.append(row)
	var flip: Array[PackedVector3Array] = []
	for j in m + 1:
		flip.append(g[m - j])
	_batch.add("rock", _sheet(flip), Transform3D(bs, p), Color(0.185, 0.18, 0.175, 0.4))


func _pane_window(o: Vector3, bs: Basis, w: float, h: float, lit: bool, shut: Color, shutters := true) -> void:
	var white := Color(0.46, 0.44, 0.40)
	_part("glass", o, bs, Vector3(0, 0, 0.0), Vector3(w, h, 0.05), Color(0.05, 0.06, 0.075, 1.0 if lit else 0.0))
	for sy: float in [-1.0, 1.0]:
		_part("paint", o, bs, Vector3(0, sy * (h * 0.5 + 0.03), 0.05), Vector3(w + 0.24, 0.12, 0.12), white)
	for sx: float in [-1.0, 1.0]:
		_part("paint", o, bs, Vector3(sx * (w * 0.5 + 0.03), 0, 0.05), Vector3(0.12, h, 0.12), white)
	_part("paint", o, bs, Vector3(0, -h * 0.5 - 0.10, 0.14), Vector3(w + 0.36, 0.07, 0.30), white)
	_batch.lod = MeshKit.Batch.DETAIL
	_part("paint", o, bs, Vector3(0, 0, 0.04), Vector3(0.06, h, 0.06), white)
	for k in 2:
		_part("paint", o, bs, Vector3(0, (k - 0.5) * h * 0.34, 0.035), Vector3(w, 0.035, 0.04), white)
	_pillow(Transform3D(bs, o + bs * Vector3(0, -h * 0.5 - 0.07, 0.15)), w + 0.3, 0.3, 0.09, [true, true, true, true], 0.4)
	if shutters:
		for sx: float in [-1.0, 1.0]:
			var c := o + bs * Vector3(sx * (w * 0.5 + 0.12 + w * 0.25), 0, 0.09)
			_part("paint", c, bs, Vector3.ZERO, Vector3(w * 0.5, h + 0.12, 0.045), shut)
			for k: float in [-0.32, 0.32]:
				_part("paint", c, bs, Vector3(0, k * h, 0.03), Vector3(w * 0.46, 0.09, 0.03), shut * 0.8)
	_batch.lod = MeshKit.Batch.SOLID


func _plank_door(o: Vector3, bs: Basis, col: Color) -> void:
	_part("wood", o, bs, Vector3(0, 1.1, 0.05), Vector3(1.05, 2.2, 0.08), col * 0.8)
	for sx: float in [-1.0, 1.0]:
		_part("wood", o, bs, Vector3(sx * 0.62, 1.15, 0.09), Vector3(0.18, 2.3, 0.18), BEAM * 1.6, 0.015)
	_part("wood", o, bs, Vector3(0, 2.36, 0.10), Vector3(1.6, 0.2, 0.2), BEAM * 1.6, 0.015)
	_part("plaster", o, bs, Vector3(0, 0.07, 0.25), Vector3(1.5, 0.14, 0.5), STONE_G * 1.2, 0.02)
	_batch.lod = MeshKit.Batch.DETAIL
	for k in 5:
		_part("wood", o, bs, Vector3((k - 2) * 0.205, 1.1, 0.10), Vector3(0.19, 2.14, 0.03), col * (0.85 + 0.1 * (k % 3)), 0.006)
	for y: float in [0.5, 1.7]:
		_part("metal", o, bs, Vector3(-0.1, y, 0.125), Vector3(0.8, 0.07, 0.015), IRON)
	_part("metal", o, bs, Vector3(0.40, 1.05, 0.14), Vector3(0.04, 0.16, 0.05), IRON)
	_batch.lod = MeshKit.Batch.SOLID


func _face_chalet(p: Vector3, bs: Basis, len: float, b: Dictionary) -> void:
	var cut: float = b.cut
	var shut: Color = shuts[b.shut]
	# 角柱、层间梁
	for sx: float in [-1.0, 1.0]:
		_part("wood", p, bs, Vector3(sx * (len * 0.5 - 0.12), (cut + b.y) * 0.5, 0.05), Vector3(0.26, b.y - cut, 0.16), BEAM * 1.35, 0.015)
	_part("wood", p, bs, Vector3(0, cut, 0.08), Vector3(len + 0.12, 0.24, 0.22), BEAM * 1.35, 0.02)
	if not b.lime:
		_part("plaster", p, bs, Vector3(0, cut * 0.5, 0.05), Vector3(len + 0.1, cut, 0.12), STONE_G)
	_part("wood", p, bs, Vector3(0, b.y - 0.14, 0.08), Vector3(len + 0.12, 0.24, 0.18), BEAM * 1.2, 0.02)
	if b.lime:      # 半木构斜撑
		_part("plaster", p, bs, Vector3(0, 0.28, 0.05), Vector3(len + 0.1, 0.56, 0.14), STONE_G)
	var n := maxi(1, int(len / 2.7))
	var balcony := len >= 7.0 and _rng.randf() < 0.55
	for i in n:
		var q := p + bs.x * ((i + 0.5) * len / n - len * 0.5)
		if len / n < 1.7:
			continue
		var pick := (i * 3 + int(b.x) + int(b.z) * 2) % 5
		if not _sign_near(q, 1.2):
			if pick == 0:
				_plank_door(q, bs, shut * 1.3 if b.lime else Color(0.26, 0.17, 0.10))
				if _rng.randf() < 0.7:
					_wall_lantern(q + bs * Vector3(0.95, 2.05, 0.0), bs)
			else:
				_pane_window(q + Vector3(0, 1.72, 0) + bs.z * (0.0 if b.lime or cut > 1.5 else 0.06), bs, 0.92, 1.12, _rng.randf() < 0.40, shut)
		var y2 := cut + 0.95 if b.lime else 4.0
		if b.y - y2 > 0.85:
			_pane_window(q + Vector3(0, minf(y2 + 0.25, b.y - 0.95), 0) + bs.z * 0.06, bs, 0.86, 0.95, _rng.randf() < 0.55, shut, not balcony)
	if balcony:
		var w := len * 0.62
		var y0 := 3.05
		_col_box(_body("wood"), p + bs * Vector3(0, y0 + 0.4, 0.5), Vector3(w, 0.95, 1.0), bs.get_euler().y)
		_part("wood", p, bs, Vector3(0, y0, 0.5), Vector3(w, 0.12, 1.0), BEAM * 1.5)
		_part("wood", p, bs, Vector3(0, y0 + 0.92, 0.96), Vector3(w + 0.1, 0.09, 0.12), BEAM * 1.7, 0.01)
		_pillow(Transform3D(bs, p + bs * Vector3(0, y0 + 0.96, 0.96)), w + 0.1, 0.32, 0.12, [true, true, true, true], 0.5)
		_pillow(Transform3D(bs, p + bs * Vector3(0, y0 + 0.05, 0.5)), w - 0.1, 0.85, 0.10, [true, true, true, true], 0.8)
		for sx: float in [-1.0, 0.0, 1.0]:
			_beam(p + bs * Vector3(sx * (w * 0.5 - 0.1), y0 - 0.95, 0.06), p + bs * Vector3(sx * (w * 0.5 - 0.1), y0 - 0.05, 0.85), 0.13)
		_batch.lod = MeshKit.Batch.DETAIL
		var m := int(w / 0.17)
		for i in m:
			_part("wood", p, bs, Vector3((i + 0.5) * w / m - w * 0.5, y0 + 0.48, 0.95), Vector3(0.12, 0.78, 0.03), BEAM * (1.5 + 0.25 * (i % 2)))
		_batch.lod = MeshKit.Batch.SOLID


func _wall_lantern(q: Vector3, bs: Basis) -> void:
	_batch.lod = MeshKit.Batch.DETAIL
	_part("metal", q, bs, Vector3(0, 0.42, 0.18), Vector3(0.03, 0.03, 0.36), IRON)
	_part("metal", q, bs, Vector3(0, 0.34, 0.03), Vector3(0.08, 0.30, 0.03), IRON)
	_batch.lod = MeshKit.Batch.SOLID
	_model("lantern", _at(q, bs, Vector3(0, -0.12, 0.30)), Color(1, 1, 1, 0), true)


func _face_church(p: Vector3, bs: Basis, len: float, side: int) -> void:
	_part("plaster", p, bs, Vector3(0, 0.55, 0.06), Vector3(len + 0.2, 1.1, 0.16), STONE_G * 1.2, 0.03)
	_part("plaster", p, bs, Vector3(0, 7.45, 0.06), Vector3(len + 0.1, 0.24, 0.2), STONE_G * 1.4, 0.03)
	if side != 2:
		for sx: float in [-0.25, 0.25]:
			_arch_window(p + bs * Vector3(sx * len, 3.9, 0), bs, 0.9, 2.4, true)
		return
	# 正门：台阶上的双扇木门、石券、两侧彩窗与玫瑰窗；塔身（右侧 4 米）另开小门
	var o := p + bs.x * -2.0
	_batch.add("plaster", MeshKit.half_disc(1.55, 0.36, 22), Transform3D(bs, o + bs * Vector3(0, 2.7 + 0.9, 0.05)), STONE_G * 1.5)
	_part("plaster", o, bs, Vector3(0, 0.9 + 1.35, 0.05), Vector3(3.1, 2.7, 0.36), STONE_G * 1.5)
	_batch.add("studded", MeshKit.half_disc(1.15, 0.44, 22), Transform3D(bs, o + bs * Vector3(0, 2.7 + 0.9, 0.05)), Color(0.20, 0.115, 0.06, 0.2))
	_part("studded", o, bs, Vector3(0, 0.9 + 1.35, 0.05), Vector3(2.3, 2.7, 0.44), Color(0.20, 0.115, 0.06, 0.2))
	_batch.lod = MeshKit.Batch.DETAIL
	_part("metal", o, bs, Vector3(0, 0.9 + 1.7, 0.28), Vector3(0.03, 3.5, 0.02), Color(0.02, 0.02, 0.02, 0.0))
	for sx: float in [-1.0, 1.0]:
		for y: float in [1.5, 2.6, 3.5]:
			_part("metal", o, bs, Vector3(sx * 0.58, y, 0.285), Vector3(0.95, 0.09, 0.02), IRON)
		_part("metal", o, bs, Vector3(sx * 0.12, 2.0, 0.31), Vector3(0.05, 0.24, 0.05), Color(0.45, 0.32, 0.08, 0.0))
	_batch.lod = MeshKit.Batch.SOLID
	for sx: float in [-2.75, 2.45]:
		_arch_window(o + bs * Vector3(sx, 3.9, 0), bs, 0.85, 2.4, true)
	_batch.add("plaster", MeshKit.cylinder(1.05, 1.05, 0.22, 28), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(0, 6.45, 0.04)), STONE_G * 1.5)
	_batch.add("glow", MeshKit.cylinder(0.82, 0.82, 0.26, 28), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(0, 6.45, 0.04)), Color(0.55, 0.30, 0.16))
	for k in 4:
		_part("plaster", o, bs, Vector3(0, 6.45, 0.18), Vector3(0.07, 1.64, 0.05), STONE_G * 1.4, 0.0, Basis(Vector3.BACK, k * PI / 4))
	_wall_lantern(o + bs * Vector3(-1.95, 2.9, 0.1), bs)
	_wall_lantern(o + bs * Vector3(1.75, 2.9, 0.1), bs)
	_omni(o + bs * Vector3(0, 3.2, 1.3), 2.2, 8.0, WARM, true)


func _arch_window(o: Vector3, bs: Basis, w: float, h: float, lit: bool) -> void:
	_part("plaster", o, bs, Vector3(0, 0, 0.02), Vector3(w + 0.36, h, 0.16), STONE_G * 1.5)
	_batch.add("plaster", MeshKit.half_disc(w * 0.5 + 0.18, 0.16, 16), Transform3D(bs, o + bs * Vector3(0, h * 0.5, 0.02)), STONE_G * 1.5)
	var col := Color(0.46, 0.24, 0.13)
	_part("glow", o, bs, Vector3(0, 0, 0.03), Vector3(w, h - 0.2, 0.18), col)
	_batch.add("glow", MeshKit.half_disc(w * 0.5, 0.18, 16), Transform3D(bs, o + bs * Vector3(0, h * 0.5 - 0.1, 0.03)), col)
	_batch.lod = MeshKit.Batch.DETAIL
	_part("metal", o, bs, Vector3(0, 0.15, 0.13), Vector3(0.04, h + 0.4, 0.02), IRON)
	for k in 6:
		_part("metal", o, bs, Vector3(0, (k - 2.5) * h / 6.0, 0.13), Vector3(w, 0.03, 0.02), IRON)
	_batch.lod = MeshKit.Batch.SOLID


func _face_mill(p: Vector3, bs: Basis, len: float) -> void:
	_part("plaster", p, bs, Vector3(0, 0.55, 0.05), Vector3(len + 0.1, 1.1, 0.14), STONE_G)
	_part("wood", p, bs, Vector3(0, 3.35, 0.06), Vector3(len + 0.1, 0.24, 0.16), BEAM * 1.3, 0.02)
	var n := maxi(1, int(len / 3.4))
	for i in n + 1:
		_part("wood", p, bs, Vector3(-len * 0.5 + 0.14 + i * (len - 0.28) / n, 4.1, 0.05), Vector3(0.28, 6.0, 0.16), BEAM * 1.3, 0.02)
	for i in n:
		var q := p + bs.x * ((i + 0.5) * len / n - len * 0.5)
		if len / n < 1.9 or _sign_near(q, 1.5):
			continue
		_pane_window(q + Vector3(0, 4.75, 0), bs, 1.3, 1.2, true, BEAM, false)
		if (i + int(b_hash(p))) % 3 == 0:
			_pane_window(q + Vector3(0, 2.1, 0), bs, 1.2, 1.2, false, SHUTS[1])


func b_hash(p: Vector3) -> int:
	return absi(int(p.x * 3.0 + p.z * 5.0))


func _face_station(p: Vector3, bs: Basis, len: float) -> void:
	_part("plaster", p, bs, Vector3(0, 0.5, 0.05), Vector3(len + 0.1, 1.0, 0.14), STONE_G)
	var n := maxi(1, int(len / 3.6))
	for i in n:
		var q := p + bs.x * ((i + 0.5) * len / n - len * 0.5)
		# 落地候车窗与木柱
		_part("glass", q, bs, Vector3(0, 2.15, 0.0), Vector3(2.7, 2.3, 0.06), Color(0.05, 0.06, 0.075, 1.0 if i % 3 != 1 else 0.0))
		for sx: float in [-1.35, -0.45, 0.45, 1.35]:
			_part("paint", q, bs, Vector3(sx, 2.15, 0.05), Vector3(0.10, 2.4, 0.12), SHUTS[1])
		for y: float in [1.0, 2.5, 3.3]:
			_part("paint", q, bs, Vector3(0, y, 0.05), Vector3(2.8, 0.10, 0.12), SHUTS[1])
	# 站前雨棚
	_part("wood", p, bs, Vector3(0, 3.85, 0.95), Vector3(len, 0.12, 1.9), BEAM * 1.4, 0.0, Basis(Vector3.RIGHT, 0.12))
	_pillow(Transform3D(bs * Basis(Vector3.RIGHT, 0.12), p + bs * Vector3(0, 3.9, 0.95)), len + 0.1, 1.95, 0.28, [true, true, false, true], 0.9)
	_icicles(p + bs * Vector3(-len * 0.5, 3.68, 1.9), p + bs * Vector3(len * 0.5, 3.68, 1.9), 3.0)
	for i in 4:
		_beam(p + bs * Vector3((i / 3.0 - 0.5) * (len - 0.4), 2.9, 0.08), p + bs * Vector3((i / 3.0 - 0.5) * (len - 0.4), 3.7, 1.5), 0.14)


# ───────────────────────── 道具 ─────────────────────────

## 原木垛：下宽上窄，两端露出年轮
func _logs(x: float, z: float, yaw: float, len := 3.6, rows := 3, r := 0.24) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(x * 91.0 + z * 57.0)
	var base := rows + 1
	for k in rows:
		var n := base - k
		_prop_col("wood", o + Vector3(0, (k + 0.5) * r * 1.74 + 0.02, 0), Vector3(len, r * 1.76, n * r * 2.0), yaw)
		for i in n:
			var dx := rng.randf_range(-0.10, 0.10)
			var rr := r * rng.randf_range(0.90, 1.0)
			var c := o + bs * Vector3(dx, r + k * r * 1.72, (i - (n - 1) * 0.5) * r * 2.0)
			var xf := Transform3D(bs * Basis(Vector3.BACK, PI / 2) * Basis(Vector3.UP, rng.randf() * TAU), c)
			_batch.add("bark", MeshKit.cylinder(rr, rr, snappedf(len, 0.1), 12), xf, Color(0.21, 0.145, 0.10) * rng.randf_range(0.8, 1.15))
			_batch.add("wood", MeshKit.cylinder(rr * 0.86, rr * 0.86, snappedf(len, 0.1) + 0.012, 12), xf, FRESH * rng.randf_range(0.8, 1.1))
	if not is_roofed(int(x), int(z)):
		_pillow(Transform3D(bs, o + Vector3(0, (rows - 0.5) * r * 1.72 + r * 1.2, 0)), len + 0.06, (base - rows + 1) * r * 2.0 + 0.1, 0.17, [true, true, true, true], 0.6)


## 劈柴垛：木架里码放的劈柴
func _firewood(x: float, z: float, yaw: float, len := 2.4, h := 1.25) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(x * 31.0 + z * 77.0)
	_prop_col("wood", o + Vector3(0, h * 0.5, 0), Vector3(len, h, 0.72), yaw)
	_part("wood", o, bs, Vector3(0, h * 0.5, 0), Vector3(len - 0.12, h - 0.1, 0.5), Color(0.09, 0.06, 0.04))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-0.26, 0.26]:
			_part("wood", o, bs, Vector3(sx * (len * 0.5 - 0.05), h * 0.5 + 0.06, sz), Vector3(0.10, h + 0.12, 0.10), BEAM * 1.5)
	_batch.lod = MeshKit.Batch.DETAIL
	var y := 0.09
	while y < h - 0.02:
		var u := -len * 0.5 + 0.16 + rng.randf() * 0.06
		while u < len * 0.5 - 0.12:
			var r: float = [0.065, 0.075, 0.085][rng.randi() % 3]
			var xf := Transform3D(bs * Basis(Vector3.RIGHT, PI / 2) * Basis(Vector3.UP, rng.randf() * TAU), o + bs * Vector3(u, y + rng.randf_range(-0.012, 0.012), rng.randf_range(-0.03, 0.03)))
			_batch.add("wood", MeshKit.cylinder(r, r, 0.64, [3, 4, 5][rng.randi() % 3]), xf, FRESH * rng.randf_range(0.50, 1.0))
			u += r * 1.75
		y += 0.125
	_batch.lod = MeshKit.Batch.SOLID
	if not is_roofed(int(x), int(z)):
		_part("boards", o, bs, Vector3(0, h + 0.09, 0), Vector3(len + 0.2, 0.05, 0.95), TIMBER, 0.0, Basis(Vector3.RIGHT, 0.10))
		_pillow(Transform3D(bs * Basis(Vector3.RIGHT, 0.10), o + Vector3(0, h + 0.10, 0)), len + 0.24, 1.0, 0.2, [true, true, true, true], 0.6)


## 铲雪堆成的矮墙，可作半身掩体
func _bank(x: float, z: float, yaw: float, len := 3.0, h := 1.1) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("snow", o + Vector3(0, h * 0.46, 0), Vector3(len - 0.2, h * 0.92, 0.7), yaw)
	var n := int(len / 0.22)
	var g: Array[PackedVector3Array] = []
	for k in 13:
		var a := PI * k / 12.0
		var row := PackedVector3Array()
		for i in n + 1:
			var u := (float(i) / n - 0.5) * 2.0
			var e := sqrt(maxf(0.0, 1.0 - pow(absf(u), 5.0)))
			var q := o + bs.x * u * len * 0.5
			var m := 1.0 + 0.42 * _ns.get_noise_3d(q.x * 4.0 + k * 0.9, a * 4.0, q.z * 4.0) + 0.16 * _ns.get_noise_3d(q.x * 13.0, k * 3.0, q.z * 13.0)
			row.append(Vector3(u * len * 0.52, h * pow(maxf(sin(a), 0.0), 0.7) * e * m - 0.02, -cos(a) * (0.62 * m) * (0.45 + 0.55 * e)))
		g.append(row)
	_batch.add("snow", _sheet(g), Transform3D(bs, o), SNOW)


func _cask(x: float, z: float, s := 1.25, tipped := false) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, x * 5.0 + z * 3.0)
	if tipped:
		_prop_col("wood", o + Vector3(0, 0.36 * s, 0), Vector3(0.74 * s, 0.72 * s, 0.87 * s), x * 5.0 + z * 3.0)
		_model("winebarrel", Transform3D((bs * Basis(Vector3.RIGHT, PI / 2)).scaled_local(Vector3.ONE * s), o + bs * Vector3(0, 0.37, -0.435) * s))
		return
	_prop_cyl("wood", o + Vector3(0, 0.435 * s, 0), 0.36 * s, 0.87 * s)
	_model("winebarrel", Transform3D(bs.scaled_local(Vector3.ONE * s), o))
	if not is_roofed(int(x), int(z)):
		_pillow(Transform3D(bs, o + Vector3(0, 0.80 * s, 0)), 0.60 * s, 0.60 * s, 0.17, [true, true, true, true], 0.2)


func _boulder(x: float, z: float, s: float, yaw := 0.0) -> void:
	var o := _c(x, z)
	_prop_col("stone", o + Vector3(0, 0.46 * s, 0), Vector3(1.05 * s, 0.92 * s, 1.55 * s), yaw)
	_model("boulder", Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3.ONE * s), o - Vector3(0, 0.04 * s, 0)), Color(0.24, 0.235, 0.23, 0.55))


func _box_wood(x: float, z: float, s: float, yaw := 0.0, lift := 0.0) -> void:
	_crate(x, z, s, yaw, lift, [Color(0.36, 0.25, 0.15), Color(0.29, 0.20, 0.12), Color(0.24, 0.19, 0.13)][int(x * 3.0 + z) % 3])
	if lift == 0.0 and not is_roofed(int(x), int(z)) and s > 1.0:
		_pillow(Transform3D(Basis(Vector3.UP, yaw), _c(x, z) + Vector3(0, s, 0)), s - 0.02, s - 0.02, 0.13, [true, true, true, true], 0.35)


## 拉木料的马拉雪橇
func _sleigh(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("wood", o + Vector3(0, 0.55, 0), Vector3(2.7, 1.1, 1.1), yaw)
	var red := Color(0.30, 0.055, 0.035)
	for sz: float in [-1.0, 1.0]:
		_part("metal", o, bs, Vector3(-0.1, 0.05, sz * 0.48), Vector3(2.7, 0.06, 0.07), IRON)
		_beam(o + bs * Vector3(1.22, 0.05, sz * 0.48), o + bs * Vector3(1.62, 0.34, sz * 0.48), 0.07, BEAM * 1.6)
		_beam(o + bs * Vector3(1.62, 0.32, sz * 0.48), o + bs * Vector3(1.50, 0.70, sz * 0.48), 0.07, BEAM * 1.6)
		for u: float in [-1.0, 0.0, 0.95]:
			_part("wood", o, bs, Vector3(u, 0.24, sz * 0.46), Vector3(0.09, 0.40, 0.09), BEAM * 1.6)
		for k in 3:
			_part("paint", o, bs, Vector3(-0.05, 0.62 + k * 0.19, sz * (0.50 + k * 0.03)), Vector3(2.35, 0.17, 0.04), red, 0.01, Basis(Vector3.RIGHT, sz * 0.12))
	for sx: float in [-1.0, 1.0]:
		_part("paint", o, bs, Vector3(sx * 1.18, 0.78, 0), Vector3(0.05, 0.62, 1.0), red)
	_part("boards", o, bs, Vector3(0, 0.46, 0), Vector3(2.4, 0.07, 1.0), TIMBER * 1.3)
	for i in 4:
		_model("sandbag%d" % (i % 4), _at(o, bs, Vector3(-0.75 + i * 0.5, 0.74 + 0.1 * (i % 2), 0.0), Vector3(1.15, 1.6, 1.5), PI / 2 + 0.2 * i), Color(0.33, 0.28, 0.20, 0.4))
	_pillow(Transform3D(bs, o + bs * Vector3(0, 0.90, 0)), 2.2, 0.9, 0.2, [true, true, true, true], 0.5, 0.8)


## 圣诞集市的木屋摊：前台敞开，彩灯檐口
func _hut(x: float, z: float, yaw: float, cloth: Color, goods := 0) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)       # +z 为柜台一侧
	var w := 2.6
	var d := 1.7
	_prop_col("wood", o + Vector3(0, 0.55, 0), Vector3(w, 1.1, d), yaw)
	_col_box(_body("wood"), o + bs * Vector3(0, 1.4, -d * 0.5 + 0.05), Vector3(w, 2.6, 0.12), yaw)
	_col_box(_body("wood"), o + bs * Vector3(0, 2.75, 0), Vector3(w + 0.4, 0.5, d + 0.5), yaw)
	_part("boards", o, bs, Vector3(0, 0.52, 0), Vector3(w, 1.04, d), TIMBER * 1.25)
	_part("wood", o, bs, Vector3(0, 1.08, d * 0.5 - 0.10), Vector3(w + 0.16, 0.07, 0.62), FRESH * 0.75, 0.01)
	_part("boards", o, bs, Vector3(0, 1.75, -d * 0.5 + 0.04), Vector3(w, 1.5, 0.08), TIMBER * 1.25)
	for sx: float in [-1.0, 1.0]:
		_part("boards", o, bs, Vector3(sx * (w * 0.5 - 0.04), 1.75, -0.35), Vector3(0.08, 1.5, d - 0.7), TIMBER * 1.2)
		_col_box(_body("wood"), o + bs * Vector3(sx * (w * 0.5 - 0.04), 1.75, -0.35), Vector3(0.1, 1.5, d - 0.7), yaw)
		_part("wood", o, bs, Vector3(sx * (w * 0.5 - 0.06), 1.8, d * 0.5 - 0.08), Vector3(0.12, 1.5, 0.12), BEAM * 1.6)
	# 小双坡顶
	var ang := 0.55
	for f: float in [-1.0, 1.0]:
		var tb := bs * Basis(Vector3.RIGHT, ang) if f > 0.0 else bs * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, ang)
		var sl := (d * 0.5 + 0.42) / cos(ang)
		var m := o + Vector3(0, 3.12, 0) + tb.z * sl * 0.5
		_batch.box("wood", m, Vector3(w + 0.5, 0.06, sl), BEAM * 1.4, 0.0, tb)
		_pillow(Transform3D(tb, m + tb.y * 0.02), w + 0.54, sl + 0.06, 0.2, [true, true, false, true], 0.7)
		if f > 0.0:
			for i in 9:     # 布檐与灯泡
				_batch.box("cloth", m + tb.x * ((i - 4) * (w + 0.4) / 9.0) + tb.z * (sl * 0.5 - 0.02) - Vector3(0, 0.15, 0), Vector3((w + 0.4) / 9.0 - 0.01, 0.26, 0.02), cloth if i % 2 else Color(0.62, 0.60, 0.55), 0.0, bs)
				_batch.add("glow", MeshKit.cylinder(0.035, 0.03, 0.07, 8), Transform3D(Basis.IDENTITY, m + tb.x * ((i - 4) * (w + 0.4) / 9.0) + tb.z * (sl * 0.5 + 0.04) - Vector3(0, 0.05, 0)), Color(1.0, 0.8, 0.5))
	for sx: float in [-1.0, 1.0]:
		_batch.add("boards", MeshKit.convex([PackedVector3Array([Vector3(0, 0, -d * 0.5), Vector3(0, 0, d * 0.5), Vector3(0, 0.55, 0)])], Vector3(-sx, 0, 0)), Transform3D(bs, o + bs * Vector3(sx * w * 0.5, 2.5, 0)), TIMBER * 1.2)
	_lantern(o + bs * Vector3(0.7, 2.62, 0.3))
	_omni(o + bs * Vector3(0, 1.9, 0.7), 1.3, 5.5)
	_batch.lod = MeshKit.Batch.DETAIL
	for i in 5:
		var at := Vector3(-1.0 + i * 0.5, 1.115, d * 0.5 - 0.12)
		if (i + goods) % 3 == 0:
			_model("woodpail", _at(o, bs, at, Vector3.ONE * 0.6), Color(1, 1, 1, 0), true)
		elif (i + goods) % 3 == 1:
			_model("lantern", _at(o, bs, at, Vector3.ONE * 0.8), Color(1, 1, 1, 0), true)
		else:
			_model("basket", _at(o, bs, at, Vector3.ONE * 0.8), Color(1, 1, 1, 0), true)
	_batch.lod = MeshKit.Batch.SOLID


## 中路的石砌喷泉，已经冻住
func _fountain(x: float, z: float) -> void:
	var o := _c(x, z)
	_prop_cyl("stone", o + Vector3(0, 0.45, 0), 1.45, 0.9)
	_prop_cyl("stone", o + Vector3(0, 1.4, 0), 0.42, 2.8)
	for i in 12:
		var a := (i + 0.5) * TAU / 12.0
		var b := Basis(Vector3.UP, a)
		_batch.box("plaster", o + b * Vector3(0, 0.42, 1.30), Vector3(0.74, 0.84, 0.28), STONE_G * 1.25, 0.03, b)
		_batch.box("plaster", o + b * Vector3(0, 0.88, 1.30), Vector3(0.80, 0.12, 0.40), STONE_G * 1.45, 0.03, b)
	_batch.add("ice", MeshKit.cylinder(1.2, 1.2, 0.06, 24), Transform3D(Basis.IDENTITY, o + Vector3(0, 0.66, 0)), Color.WHITE)
	_batch.add("plaster", MeshKit.cylinder(0.26, 0.38, 1.5, 12), Transform3D(Basis.IDENTITY, o + Vector3(0, 1.3, 0)), STONE_G * 1.4)
	_batch.add("plaster", MeshKit.cylinder(0.78, 0.30, 0.34, 18), Transform3D(Basis.IDENTITY, o + Vector3(0, 2.1, 0)), STONE_G * 1.4)
	_batch.add("plaster", MeshKit.cylinder(0.08, 0.20, 0.7, 12), Transform3D(Basis.IDENTITY, o + Vector3(0, 2.6, 0)), STONE_G * 1.4)
	_pillow(Transform3D(Basis.IDENTITY, o + Vector3(0, 2.22, 0)), 1.15, 1.15, 0.24, [true, true, true, true], 0.3)
	for i in 22:
		var a := i * TAU / 22.0
		var h: float = [0.35, 0.6, 0.85, 0.5, 1.1][(i * 7) % 5]
		_batch.add("ice", MeshKit.cylinder(0.055, 0.012, h, 6), Transform3D(Basis.IDENTITY, o + Vector3(sin(a) * 0.74, 2.2 - h * 0.5, cos(a) * 0.74)), Color.WHITE)
	_pillow(Transform3D(Basis(Vector3.UP, 0.6), o + Vector3(0.75, 0.68, 0.5)), 1.0, 0.6, 0.22, [true, true, true, true], 0.3)


## 石砌矮护栏
func _parapet(x: float, z: float, yaw: float, len: float) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("stone", o + Vector3(0, 0.45, 0), Vector3(len, 0.9, 0.36), yaw)
	_part("plaster", o, bs, Vector3(0, 0.40, 0), Vector3(len - 0.04, 0.8, 0.30), STONE_G * 1.2)
	_part("plaster", o, bs, Vector3(0, 0.85, 0), Vector3(len, 0.12, 0.42), STONE_G * 1.4, 0.025)
	_pillow(Transform3D(bs, o + Vector3(0, 0.90, 0)), len, 0.42, 0.13, [true, true, true, true], 0.6)


## 锯木厂的带锯台：轨道、原木、锯架
func _sawbench(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("metal", o + Vector3(0, 0.55, 0), Vector3(5.4, 1.1, 1.0), yaw)
	_prop_col("metal", o + bs * Vector3(0.3, 1.35, 0.55), Vector3(1.0, 2.7, 0.9), yaw)
	var green := Color(0.075, 0.14, 0.115, 0.5)
	for sz: float in [-0.38, 0.38]:
		_part("metal", o, bs, Vector3(0, 0.40, sz), Vector3(5.4, 0.12, 0.10), IRON * 1.6)
		for i in 5:
			_part("wood", o, bs, Vector3(-2.5 + i * 1.25, 0.18, sz), Vector3(0.16, 0.36, 0.16), BEAM * 1.5)
	for i in 9:
		_batch.add("metal", MeshKit.cylinder(0.055, 0.055, 0.78, 10), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(-2.4 + i * 0.6, 0.47, 0)), Color(0.32, 0.32, 0.31, 0.3))
	# 锯到一半的原木：下半是方料，新锯面朝外
	_batch.add("bark", MeshKit.cylinder(0.31, 0.31, 3.6, 14), Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + bs * Vector3(-0.8, 0.83, 0)), Color(0.22, 0.15, 0.10))
	_batch.add("wood", MeshKit.cylinder(0.27, 0.27, 3.62, 14), Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + bs * Vector3(-0.8, 0.83, 0)), FRESH)
	_part("wood", o, bs, Vector3(1.8, 0.66, 0), Vector3(1.6, 0.26, 0.46), FRESH * 1.05, 0.01)
	# 锯架：上下带轮、护罩、立柱
	_part("metal", o, bs, Vector3(0.3, 0.45, 0.62), Vector3(1.0, 0.9, 0.62), green, 0.05)
	_part("metal", o, bs, Vector3(0.3, 1.45, 0.80), Vector3(0.5, 1.2, 0.30), green, 0.04)
	for y: float in [0.62, 2.2]:
		_batch.add("metal", MeshKit.cylinder(0.50, 0.50, 0.20, 26), Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + bs * Vector3(0.3, y, 0.42)), green * Color(1.25, 1.25, 1.25))
		_batch.add("metal", MeshKit.cylinder(0.12, 0.12, 0.26, 12), Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + bs * Vector3(0.3, y, 0.42)), Color(0.35, 0.34, 0.32, 0.2))
	_part("metal", o, bs, Vector3(0.3, 1.4, -0.07), Vector3(0.10, 1.3, 0.012), Color(0.52, 0.52, 0.50, 0.05))
	_part("metal", o, bs, Vector3(0.3, 2.55, 0.42), Vector3(0.34, 0.5, 1.1), green, 0.06)
	_batch.lod = MeshKit.Batch.DETAIL
	_part("led", o, bs, Vector3(0.83, 1.5, 0.75), Vector3(0.04, 0.05, 0.05), Color(0.8, 0.08, 0.04))
	_part("metal", o, bs, Vector3(0.82, 1.4, 0.80), Vector3(0.10, 0.42, 0.28), Color(0.30, 0.31, 0.30, 0.2), 0.02)
	# 锯末
	_batch.lod = MeshKit.Batch.SOLID
	_heap(o + bs * Vector3(0.4, 0, -0.95), 0.9, 0.30, FRESH * 1.1)


func _heap(o: Vector3, r: float, h: float, col: Color) -> void:
	var g: Array[PackedVector3Array] = []
	for k in 6:
		var row := PackedVector3Array()
		for i in 17:
			var a := i * TAU / 16.0
			var m := 1.0 + 0.25 * _ns.get_noise_3d(cos(a) * 9.0 + o.x, k * 2.0, sin(a) * 9.0 + o.z)
			row.append(Vector3(cos(a) * r * m * k / 5.0, h * pow(1.0 - k / 5.0, 1.4) - 0.01, sin(a) * r * m * k / 5.0))
		g.append(row)
	var f: Array[PackedVector3Array] = []
	for k in 6:
		f.append(g[5 - k])
	_batch.add("wood", _sheet(f), Transform3D(Basis.IDENTITY, o), col)


## 码放整齐的新木板
func _planks(x: float, z: float, yaw: float, layers := 7, len := 3.0) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var h := layers * 0.15 + 0.12
	_prop_col("wood", o + Vector3(0, h * 0.5, 0), Vector3(len, h, 1.15), yaw)
	for sx: float in [-0.35, 0.0, 0.35]:
		_part("wood", o, bs, Vector3(sx * len, 0.06, 0), Vector3(0.12, 0.12, 1.15), BEAM * 1.4)
	for k in layers:
		var y := 0.12 + k * 0.15
		for i in 5:
			_part("wood", o, bs, Vector3(0.02 * ((i * 3 + k) % 3 - 1), y + 0.05, (i - 2) * 0.23), Vector3(len, 0.10, 0.215), FRESH * (0.72 + 0.10 * ((i * 5 + k * 3) % 4)))
		if k < layers - 1:
			for sx: float in [-0.35, 0.0, 0.35]:
				_part("wood", o, bs, Vector3(sx * len, y + 0.125, 0), Vector3(0.05, 0.05, 1.1), BEAM * 1.6)
	if not is_roofed(int(x), int(z)):
		_pillow(Transform3D(bs, o + Vector3(0, h, 0)), len, 1.15, 0.16, [true, true, true, true], 0.7)


## 干草捆
func _bales(x: float, z: float, yaw: float, n := 2, rows := 2) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("sand", o + Vector3(0, rows * 0.24, 0), Vector3(n * 1.05, rows * 0.48, 0.55), yaw)
	for k in rows:
		for i in n - (k % 2 if n > 2 else 0):
			var c := Vector3((i - (n - 1) * 0.5) * 1.05 + (0.5 if k % 2 and n > 2 else 0.03 * k), 0.24 + k * 0.48, 0.02 * (k % 2))
			_part("cloth", o, bs, c, Vector3(1.02, 0.46, 0.53), Color(0.42, 0.34, 0.185) * (0.9 + 0.1 * ((i + k) % 3)), 0.05, Basis(Vector3.UP, 0.04 * ((i * 3 + k) % 3 - 1)))
			for sx: float in [-0.26, 0.26]:
				_part("paint", o, bs, c + Vector3(sx, 0, 0), Vector3(0.02, 0.475, 0.545), Color(0.16, 0.10, 0.05))


func _lamp_post(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	_prop_cyl("metal", o + Vector3(0, 1.6, 0), 0.10, 3.2)
	_model("streetlamp", Transform3D(Basis(Vector3.UP, yaw), o))
	_omni(o + Basis(Vector3.UP, yaw) * Vector3(0.28, 3.05, 0), 2.0, 9.5)


func _bench(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	_prop_col("wood", o + Vector3(0, 0.35, 0), Vector3(1.6, 0.7, 0.55), yaw)
	_model("bench", Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(1.38, 1.0, 1.1)), o))
	_pillow(Transform3D(Basis(Vector3.UP, yaw), o + Basis(Vector3.UP, yaw) * Vector3(0, 0.42, 0.05)), 1.4, 0.36, 0.13, [true, true, true, true], 0.4)


## 广场上的圣诞树：石砌树池、灯串、星星
func _xmas(x: float, z: float) -> void:
	var o := _c(x, z)
	_prop_cyl("stone", o + Vector3(0, 0.4, 0), 1.0, 0.8)
	_prop_cyl("wood", o + Vector3(0, 2.0, 0), 0.22, 4.0)
	for i in 8:
		var b := Basis(Vector3.UP, (i + 0.5) * TAU / 8.0)
		_batch.box("plaster", o + b * Vector3(0, 0.36, 0.86), Vector3(0.78, 0.72, 0.24), STONE_G * 1.3, 0.03, b)
		_batch.box("plaster", o + b * Vector3(0, 0.75, 0.86), Vector3(0.84, 0.10, 0.34), STONE_G * 1.5, 0.02, b)
	_pillow(Transform3D(Basis.IDENTITY, o + Vector3(0, 0.6, 0)), 1.5, 1.5, 0.22, [true, true, true, true], 0.4)
	_batch.add("bark", MeshKit.cylinder(0.09, 0.14, 1.6, 10), Transform3D(Basis.IDENTITY, o + Vector3(0, 1.3, 0)), Color(0.17, 0.12, 0.09))
	_fir(2, o + Vector3(0, 0.55, 0), 1.0, 0.4, true)
	_batch.lod = MeshKit.Batch.DETAIL
	var cols := [Color(1.0, 0.72, 0.36), Color(1.0, 0.16, 0.08), Color(1.0, 0.72, 0.36), Color(0.20, 0.75, 0.30), Color(1.0, 0.72, 0.36), Color(0.22, 0.42, 1.0)]
	for i in 96:
		var t := float(i) / 95.0
		var a := t * TAU * 6.5
		var r := lerpf(2.05, 0.12, pow(t, 0.8)) * (0.92 + 0.12 * sin(a * 3.0))
		_batch.box("led", o + Vector3(cos(a) * r, 2.0 + t * 6.7, sin(a) * r), Vector3.ONE * 0.06, cols[i % 6] * 1.3, 0.012)
	for k in 5:
		_batch.box("led", o + Vector3(0, 9.45, 0), Vector3(0.12, 0.72, 0.05), Color(1.0, 0.75, 0.3) * 1.6, 0.0, Basis(Vector3.BACK, k * TAU / 5.0))
	_batch.lod = MeshKit.Batch.SOLID
	_omni(o + Vector3(0, 2.6, 0), 1.6, 7.0, Color(1.0, 0.66, 0.36))


func _build_props() -> void:
	# ── A 包点·教堂广场 ──
	_bank(24.2, 9.2, PI / 2, 3.2, 1.15)
	_box_wood(28.1, 7.4, 1.2, 0.08)
	_box_wood(32.3, 5.7, 1.2, -0.1)
	_box_wood(32.35, 6.35, 1.0, 0.3)
	_cask(31.5, 9.8)
	_cask(31.95, 10.1)
	_cask(31.6, 10.4, 1.25, true)
	_sleigh(27.4, 11.1, 0.25)
	_firewood(34.6, 7.4, PI / 2, 2.6, 1.3)
	_parapet(27.9, 7.86, 0.0, 3.0)
	_parapet(32.1, 7.86, 0.0, 3.4)
	_bank(33.2, 11.9, 0.15, 2.8, 1.1)
	_box_wood(24.0, 2.7, 1.2, 0.0)
	_box_wood(34.4, 2.6, 1.2, 0.12)
	_lamp_post(26.6, 9.0, 0.0)
	_lamp_post(33.7, 9.4, PI)
	_bench(30.0, 12.68, PI)
	# ── 集市 ──
	_xmas(19.3, 4.9)
	_hut(21.9, 7.9, -PI / 2, Color(0.42, 0.07, 0.05), 0)
	_hut(21.6, 3.7, PI, Color(0.08, 0.22, 0.13), 1)
	_hut(17.75, 3.75, PI / 2, Color(0.42, 0.07, 0.05), 2)
	_cask(17.5, 8.6, 1.15)
	# ── 木屋巷与林间小路 ──
	_firewood(8.6, 5.3, 0.0, 3.0, 1.4)
	_sleigh(11.6, 7.8, -0.35)
	_cask(6.5, 8.6, 1.15)
	_cask(6.95, 8.65, 1.15)
	_boulder(3.6, 12.4, 1.25, 0.6)
	_logs(5.5, 10.0, PI / 2, 3.4, 3)
	_lamp_post(12.8, 5.3, -PI / 2)
	_lamp_post(3.35, 8.6, 0.0)
	# ── 中路 ──
	_fountain(19.6, 22.2)
	_parapet(17.4, 19.8, 0.0, 3.2)
	_parapet(22.2, 19.8, 0.0, 3.4)
	_box_wood(23.7, 21.0, 1.3, 0.1)
	_box_wood(23.75, 21.75, 1.1, 0.35)
	_firewood(15.6, 24.6, 0.0, 3.0, 1.3)
	_sleigh(16.2, 21.0, 1.25)
	_cask(22.6, 24.5)
	_cask(12.4, 21.4, 1.2)
	_bank(28.0, 18.5, 0.0, 2.6, 1.1)
	_box_wood(31.3, 17.5, 1.3, 0.05)
	_lamp_post(24.7, 24.6, PI)
	_lamp_post(14.4, 20.5, 0.0)
	_lamp_post(30.4, 19.7, PI / 2)
	_bench(21.0, 17.35, 0.0)
	# ── 石阶巷、教堂后巷、水车巷 ──
	_box_wood(20.55, 11.2, 1.2, 0.0)
	_cask(18.4, 12.6, 1.15)
	_firewood(26.4, 14.4, PI / 2, 2.0, 1.25)
	_cask(22.6, 26.6, 1.2)
	_lamp_post(18.35, 9.6, 0.0)
	# ── 原木场 ──
	_logs(19.0, 29.6, PI / 2, 4.2, 4)
	_logs(20.7, 33.4, 0.0, 3.2, 3)
	_planks(21.9, 28.5, 0.0, 7, 2.6)
	_planks(18.7, 37.3, 0.0, 6, 2.4)
	_box_wood(22.5, 33.0, 1.2, 0.1)
	_lamp_post(18.4, 32.6, 0.0)
	_sawhorse(21.6, 37.4, 0.3)
	# ── B 包点·锯木厂 ──
	_sawbench(29.9, 31.3, 0.0)
	_planks(26.6, 33.4, PI / 2, 8, 2.8)
	_planks(33.9, 31.6, 0.0, 7, 2.6)
	_planks(27.5, 37.35, 0.0, 6, 2.8)
	_logs(35.35, 35.8, PI / 2, 3.0, 2)
	_box_wood(32.7, 34.6, 1.1, 0.12)
	_box_wood(31.0, 34.35, 1.2, -0.08)
	_box_wood(30.75, 29.75, 1.25, 0.06)
	_box_wood(33.15, 32.85, 1.25, -0.1)
	_cask(25.5, 29.5, 1.2)
	_cask(35.5, 29.5, 1.2)
	_cask(35.5, 30.0, 1.2)
	_stove(25.7, 37.3)
	_model("handtruck", Transform3D(Basis(Vector3.UP, 1.1), _c(31.6, 29.45)))
	# ── 谷仓 ──
	_bales(13.0, 36.4, 0.0, 3, 3)
	_bales(16.9, 31.5, 0.0, 3, 2)
	_bales(15.0, 33.4, PI / 2, 2, 2)
	_box_wood(12.7, 31.7, 1.2, 0.1)
	_box_wood(16.5, 35.3, 1.3, 0.05)
	_box_wood(16.5, 35.3, 1.1, 0.3, 1.3)
	_cask(17.6, 36.5, 1.15)
	# ── 南坡 ──
	_boulder(4.6, 28.8, 1.35, 1.2)
	_logs(8.3, 32.5, 0.1, 3.2, 3)
	_boulder(10.6, 35.4, 1.1, 0.3)
	_firewood(6.6, 35.7, 0.0, 2.4, 1.25)
	_model("stump", Transform3D(Basis.IDENTITY, _c(4.6, 34.9)))
	_prop_cyl("wood", _c(4.6, 34.9) + Vector3(0, 0.25, 0), 0.45, 0.5)
	_model("axe", Transform3D(Basis(Vector3.BACK, 2.5), _c(4.6, 34.9) + Vector3(0.12, 0.98, 0)), Color(1, 1, 1, 0), true)
	_lamp_post(4.3, 26.6, 0.0)
	# ── T 出生点 ──
	_truck(8.05, 18.3, 0.0, Color(0.09, 0.16, 0.24))
	_truck(7.6, 25.3, PI / 2 + 0.06, Color(0.33, 0.06, 0.04))
	_bank(8.4, 24.5, 0.3, 2.0, 1.0)
	_lamp_post(2.4, 21.4, 0.0)
	# ── CT 侧 ──
	_bank(35.2, 13.4 + 1.9, 0.0, 2.2, 1.05)
	_cask(37.6, 8.5, 1.2)
	_cask(37.6, 9.0, 1.2)
	_box_wood(36.4, 12.6, 1.2, 0.06)
	_box_wood(36.4, 26.4, 1.2, 0.0)
	_bank(34.4, 24.7, 0.2, 2.4, 1.05)
	_bench(39.35, 19.4, -PI / 2)
	_bench(39.35, 22.6, -PI / 2)
	_lamp_post(34.5, 23.4, 0.0)
	_lamp_post(37.4, 15.4, PI / 2)


func _sawhorse(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("wood", o + Vector3(0, 0.45, 0), Vector3(1.7, 0.9, 0.6), yaw)
	for sx: float in [-0.6, 0.6]:
		_beam(o + bs * Vector3(sx, 0, -0.32), o + bs * Vector3(sx, 0.95, 0.22), 0.09, BEAM * 1.6)
		_beam(o + bs * Vector3(sx, 0, 0.32), o + bs * Vector3(sx, 0.95, -0.22), 0.09, BEAM * 1.6)
	_part("wood", o, bs, Vector3(0, 0.38, 0), Vector3(1.3, 0.08, 0.08), BEAM * 1.6)
	_batch.add("bark", MeshKit.cylinder(0.14, 0.14, 1.9, 12), Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + Vector3(0, 0.80, 0)), Color(0.21, 0.15, 0.10))
	_batch.add("wood", MeshKit.cylinder(0.12, 0.12, 1.91, 12), Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + Vector3(0, 0.80, 0)), FRESH)


func _stove(x: float, z: float) -> void:
	var o := _c(x, z)
	_prop_cyl("metal", o + Vector3(0, 0.5, 0), 0.34, 1.0)
	_model("stove", Transform3D(Basis(Vector3.UP, 2.4).scaled_local(Vector3.ONE * 1.15), o))
	_strut("metal", o + Vector3(0, 0.95, 0), o + Vector3(0, HALL_Y, 0), 0.08, IRON)
	_omni(o + Vector3(0.3, 0.8, -0.3), 1.2, 4.5, Color(1.0, 0.42, 0.14))


# ───────────────────────── 装饰 ─────────────────────────

func _build_dressing() -> void:
	# 灯串：中路、集市、木屋巷横跨街面
	for w: Array in [[14.0, 19.9, 26.0, 20.6, 5.0], [16.6, 25.0, 17.4, 17.0, 5.0], [23.4, 25.0, 23.0, 17.0, 5.0], [17.0, 7.2, 23.0, 3.4, 4.7], [17.0, 3.6, 23.0, 8.2, 4.7],
			[8.0, 5.0, 8.6, 9.0, 4.6], [12.4, 5.0, 12.0, 9.0, 4.6], [18.0, 11.0, 21.0, 11.6, 4.6], [23.0, 9.0, 27.6, 4.9, 5.2], [30.2, 17.0, 30.6, 20.0, 4.8]]:
		_wire(Vector3(w[0] * CELL, w[4], w[1] * CELL), Vector3(w[2] * CELL, w[4], w[3] * CELL), true)
	# 屋里的吊灯
	for p: Array in [[27.4, 30.8], [32.6, 30.8], [27.4, 35.4], [32.6, 35.4]]:
		_pendant(Vector3(p[0] * CELL, HALL_Y - 1.35, p[1] * CELL), 3.4, 12.5, true)
	for p: Array in [[13.6, 34.0], [16.4, 34.0]]:
		_pendant(Vector3(p[0] * CELL, BARN_Y - 0.4, p[1] * CELL), 2.6, 9.5, false)
	_chimneys(11)
	# 厂房装卸台铺木板
	_batch.box("boards", Vector3(68.0, 1.09, 72.0), Vector3(7.96, 0.05, 7.96), Color(0.42, 0.33, 0.24, 0.5))
	_batch.box("boards", Vector3(62.0, 0.55 + 0.012, 72.0), Vector3(Vector2(4.0, 1.1).length(), 0.03, 3.98), Color(0.42, 0.33, 0.24, 0.5), 0.0, Basis(Vector3.BACK, atan(1.1 / 4.0)))
	# 滑雪板、工具靠墙
	for a: Array in [[32.6, 17.0, 0.0], [14.5, 25.0, PI], [9.0, 24.6, -PI / 2]]:
		_skis(_c(a[0], a[1]), a[2])
	_model("ladder", Transform3D(Basis(Vector3.UP, PI / 2).scaled_local(Vector3.ONE * 1.6), _c(35.5, 34.2)), Color(1, 1, 1, 0))
	_rock_firs(404)


## 木屋顶上的烟囱，最多 most 根
func _chimneys(most: int) -> void:
	var n := 0
	for b: Dictionary in _blocks:
		if b.kind == CHALET and b.w >= 2 and b.h >= 2 and n < most and _rng.randf() < 0.7:
			n += 1
			var ax: bool = b.w >= b.h
			var half: float = (b.h if ax else b.w) * CELL * 0.5
			var k := minf(0.78, 3.6 / half)
			var u := _rng.randf_range(0.25, 0.75)
			_chimney((b.x + (u if ax else 0.36) * b.w) * CELL, (b.z + (0.36 if ax else u) * b.h) * CELL, b.y + half * k * 0.55, half * k * 0.45 + 1.3)


## 岩顶与墙后的冷杉
func _rock_firs(s: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	for b: Dictionary in _blocks:
		if b.kind != ROCK:
			continue
		for i in int(b.w * b.h * 0.24) + 1:
			var p := Vector3((b.x + rng.randf_range(0.25, 0.75) * b.w) * CELL, b.y - 0.5, (b.z + rng.randf_range(0.2, 0.8) * b.h) * CELL)
			if p.x > 74.0 and p.z > 24.0 and p.z < 54.0:
				continue
			_fir([3, 2, 1, 3][rng.randi() % 4], p, rng.randf_range(0.75, 1.1), rng.randf() * TAU, true)
		for i in int(b.w * b.h * 0.1):
			_model("boulder", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled_local(Vector3.ONE * rng.randf_range(0.6, 1.2)), Vector3((b.x + rng.randf() * b.w) * CELL, b.y - 0.1, (b.z + rng.randf() * b.h) * CELL)), Color(0.24, 0.235, 0.23, 0.55))


func _pendant(p: Vector3, energy: float, reach: float, shadow: bool) -> void:
	_strut("metal", p + Vector3(0, 0.3, 0), p + Vector3(0, 1.4, 0), 0.012, IRON)
	_batch.add("metal", MeshKit.cylinder(0.07, 0.34, 0.24, 20), Transform3D(Basis.IDENTITY, p + Vector3(0, 0.18, 0)), Color(0.06, 0.11, 0.09, 0.3))
	_batch.add("glow", MeshKit.cylinder(0.10, 0.07, 0.10, 12), Transform3D(Basis.IDENTITY, p + Vector3(0, 0.06, 0)), Color(1.0, 0.8, 0.5))
	_omni(p - Vector3(0, 0.15, 0), energy, reach, Color(1.0, 0.72, 0.42), shadow)


func _skis(o: Vector3, yaw: float) -> void:
	var bs := Basis(Vector3.UP, yaw)
	for i in 4:
		_part("paint", o, bs, Vector3(-0.35 + i * 0.22, 0.92, 0.14), Vector3(0.09, 1.84, 0.025), SHUTS[i / 2] * 1.4, 0.004, Basis(Vector3.RIGHT, -0.10) * Basis(Vector3.BACK, 0.03 * (i % 2)))


# ───────────────────────── 冷杉 ─────────────────────────

## near 为场内及贴边的树：投影并受烘焙光照
func _fir(kind: int, p: Vector3, s: float, yaw: float, near := false) -> void:
	var k := "%d|%d" % [kind, int(near)] if near else "%d|0|%d" % [kind, posmod(roundi(atan2(p.z - 40.0, p.x - 42.0) / TAU * 8.0), 8)]
	if not _firs.has(k):
		_firs[k] = [] as Array[Transform3D]
	_firs[k].append(Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3.ONE * s), p))


func _fir_mesh(kind: int, near: bool) -> ArrayMesh:
	var f: Array = FIRS[kind]
	var R: float = f[0] * 0.5
	var H: float = f[1]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var quad := func(q: Array, t: Array, nn: Vector3, dim: Array) -> void:
		for i: int in [0, 1, 2, 0, 2, 3]:
			v.append(q[i])
			uv.append(t[i])
			n.append(nn)
			c.append(Color(dim[i], 0, 0))
	for i in ([0, 1, 2, 3] if near else [0, 1, 3]):
		var a: float = PI * i / 4.0
		var d := Vector3(cos(a), 0, sin(a)) * R
		var u0: float = i / 8.0 + 0.001
		var u1: float = (i + 1) / 8.0 - 0.001
		quad.call([-d, d, d + Vector3(0, H, 0), -d + Vector3(0, H, 0)], [Vector2(u0, 1), Vector2(u1, 1), Vector2(u1, 0), Vector2(u0, 0)], Vector3(-sin(a), 0, cos(a)), [0.72, 0.72, 1.05, 1.05])
	for i in 12:
		if not near and i % 2:
			continue
		var y := lerpf(f[2], H, (i + 0.62) / 12.0)
		var u := 0.5 + (i % 4) / 8.0
		var w := (i / 4) / 4.0
		var dim := lerpf(0.75, 1.05, i / 11.0)
		quad.call([Vector3(-R, y, -R), Vector3(R, y, -R), Vector3(R, y, R), Vector3(-R, y, R)], [Vector2(u + 0.001, w + 0.002), Vector2(u + 0.124, w + 0.002), Vector2(u + 0.124, w + 0.248), Vector2(u + 0.001, w + 0.248)], Vector3.UP, [dim, dim, dim, dim])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _flush_firs() -> void:
	var mats := {}
	for k: String in _firs:
		var kind := int(k.get_slice("|", 0))
		var near := k.get_slice("|", 1) == "1"
		if not mats.has(kind):
			var m := ShaderMaterial.new()
			m.shader = load("res://shaders/fir.gdshader")
			m.set_shader_parameter("tex", load("res://assets/maps/models/fir%d_a.png" % kind))
			m.set_shader_parameter("haze_col", Vector3(0.50, 0.57, 0.70))
			m.set_shader_parameter("haze_k", Vector3(0.0016, 60.0, 0.45))
			m.set_shader_parameter("sky_col", Vector3(0.40, 0.52, 0.78))
			_gi_params(m)
			mats[kind] = m
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _fir_mesh(kind, near)
		mm.instance_count = _firs[k].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, _firs[k][i])
		var mi := MultiMeshInstance3D.new()
		mi.name = "Fir_" + k.replace("|", "_")
		mi.multimesh = mm
		mi.material_override = mats[kind]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_firs.clear()


# ───────────────────────── 远景 ─────────────────────────

func _build_outside() -> void:
	var ns := FastNoiseLite.new()
	ns.seed = 77 + outside_seed % 1000 - 210
	ns.frequency = 0.010
	ns.fractal_octaves = 4
	var rg := FastNoiseLite.new()
	rg.seed = 21 + outside_seed % 1000 - 210
	rg.frequency = 0.0040
	rg.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	rg.fractal_octaves = 5
	rg.fractal_gain = 0.42
	var mid := size_m() * 0.5
	var low_side := Vector2(-0.866, 0.5).rotated(deg_to_rad(-60) - sun_az)
	var ground := func(x: float, z: float) -> float:
		var d := _out_dist(x, z)
		var dir := Vector2(x - mid.x, z - mid.y).normalized()
		var low := smoothstep(0.30, 0.95, dir.dot(low_side))        # 夕阳方向的山口放低
		var h := smoothstep(3.0, 70.0, d) * (9.0 + 9.0 * ns.get_noise_2d(x, z)) * (1.0 - 0.5 * low)
		var r := clampf(rg.get_noise_2d(x, z) * 0.5 + 0.5, 0.0, 1.0)
		h += smoothstep(70.0, 270.0, d) * (18.0 + 150.0 * pow(r, 1.7)) * (1.0 - 0.72 * low)
		return h - 0.06
	var radii := [20.0, 45.0, 62.0, 70.0, 80.0]
	while radii[-1] < 338.0:
		radii.append(radii[-1] + 8.5)
	_terrain(radii, 192, ground,
		func(x: float, z: float, up: float) -> Color:
			var h: float = ground.call(x, z)
			var c := Color(0.70, 0.76, 0.86)
			var wood := smoothstep(-0.10, 0.06, ns.get_noise_2d(x * 2.6, z * 2.6) + 0.10) * smoothstep(120.0, 175.0, _out_dist(x, z)) * smoothstep(92.0, 58.0, h)
			c = c.lerp(Color(0.13, 0.17, 0.185), wood * 0.85)
			return c.lerp(Color(0.17, 0.165, 0.185), smoothstep(0.74, 0.60, up + 0.16 * ns.get_noise_2d(x * 9.0, z * 9.0))))
	_flush_sky(_far_mat)
	# 山坡上的人家
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150 + outside_seed % 1000 - 210
	var taken: Array[Vector3] = []
	_batch.lod = MeshKit.Batch.FAR
	for i in 260:
		if taken.size() >= 34:
			break
		var a := rng.randf() * TAU
		var p := mid + Vector2(cos(a), sin(a)) * rng.randf_range(52.0, 128.0)
		var d := _out_dist(p.x, p.y)
		if d < 9.0 or taken.any(func(q: Vector3) -> bool: return Vector2(q.x, q.z).distance_to(p) < q.y + 9.0):
			continue
		var w := rng.randf_range(8.0, 12.5)
		taken.append(Vector3(p.x, w * 0.6, p.y))
		_far_house(Vector3(p.x, ground.call(p.x, p.y) - 0.8, p.y), snappedf(PI * 0.5 - a, PI / 2) + rng.randf_range(-0.25, 0.25), w, rng.randf_range(6.5, 8.5), rng.randf_range(5.0, 7.0), walls[rng.randi() % 4 % walls.size()], rng)
	_batch.lod = MeshKit.Batch.SOLID
	# 冷杉林
	var put := 0
	for i in 9000:
		if put >= 1500:
			break
		var a := rng.randf() * TAU
		var rr := 48.0 + 175.0 * pow(rng.randf(), 0.85)
		var p := mid + Vector2(cos(a), sin(a)) * rr
		var d := _out_dist(p.x, p.y)
		if d < 2.5 or (d > 14.0 and ns.get_noise_2d(p.x * 2.6, p.y * 2.6) + 0.10 < rng.randf_range(-0.16, 0.10)):
			continue
		if taken.any(func(q: Vector3) -> bool: return Vector2(q.x, q.z).distance_to(p) < q.y + 2.0):
			continue
		if absf(p.y - _cable_z(p.x)) < 5.0 and p.x < 0.0:       # 索道下的林间通道
			continue
		put += 1
		_fir([0, 1, 1, 2][rng.randi() % 4], Vector3(p.x, ground.call(p.x, p.y) - 0.3, p.y), rng.randf_range(0.7, 1.12), rng.randf() * TAU)
	_flush_firs()
	_cableway(ground)


func _far_house(o: Vector3, yaw: float, w: float, d: float, h: float, tint: Color, rng: RandomNumberGenerator) -> void:
	var bs := Basis(Vector3.UP, yaw)
	_part("lime" if rng.randf() < 0.5 else "plaster", o, bs, Vector3(0, 1.4, 0), Vector3(w, 2.8, d), LIME * 0.95)
	_part("siding", o, bs, Vector3(0, (2.8 + h) * 0.5, 0), Vector3(w + 0.15, h - 2.8, d + 0.15), tint)
	var rise := d * 0.40
	_batch.add("siding", MeshKit.convex([
		PackedVector3Array([Vector3(-w * 0.5, 0, -d * 0.5), Vector3(-w * 0.5, 0, d * 0.5), Vector3(-w * 0.5, rise, 0)]),
		PackedVector3Array([Vector3(w * 0.5, 0, -d * 0.5), Vector3(w * 0.5, 0, d * 0.5), Vector3(w * 0.5, rise, 0)]),
	], Vector3(0, 0.5, 0)), Transform3D(bs, o + Vector3(0, h, 0)), tint)
	var ang := atan(0.80)
	var sl := (d * 0.5 + 0.9) / cos(ang)
	for f: float in [0.0, PI]:
		var tb := bs * Basis(Vector3.UP, f) * Basis(Vector3.RIGHT, ang)
		var m := o + Vector3(0, h + rise + 0.05, 0) + tb.z * sl * 0.5
		_batch.box("wood", m, Vector3(w + 1.4, 0.16, sl), BEAM, 0.0, tb)
		_pillow(Transform3D(tb, m + tb.y * 0.06), w + 1.5, sl + 0.1, 0.42, [true, true, false, true], 2.5)
	for side in 4:
		var b2 := bs * Basis(Vector3.UP, side * PI / 2)
		var half := d * 0.5 if side % 2 == 0 else w * 0.5
		var span := w if side % 2 == 0 else d
		var n := int(span / 2.8)
		for i in n:
			for y: float in [1.6, 4.1]:
				_part("glass", o, b2, Vector3((i + 0.5) * span / n - span * 0.5, y, half + 0.09), Vector3(1.0, 1.1, 0.06), Color(0.05, 0.06, 0.075, 1.0 if rng.randf() < 0.5 else 0.0))
	_part("plaster", o, bs, Vector3(w * 0.22, h + rise * 0.8, d * 0.14), Vector3(0.9, rise + 1.2, 0.8), STONE_G)


# ── 索道：从缆车站跨过老街，直上西面的雪山 ──

func _cable_z(x: float) -> float:
	return lerpf(36.0, 24.0, clampf((80.0 - x) / 280.0, 0.0, 1.0))


func _cableway(ground: Callable) -> void:
	var tops: Array[Vector3] = [Vector3(83.0, 11.5, _cable_z(83.0))]
	for x: float in [-22.0, -88.0, -150.0, -205.0]:
		var z := _cable_z(x)
		var g: float = ground.call(x, z)
		var top := g + 17.0
		tops.append(Vector3(x, top, z))
		_batch.lod = MeshKit.Batch.FAR
		_batch.add("metal", MeshKit.cylinder(0.32, 0.55, 18.0, 12), Transform3D(Basis.IDENTITY, Vector3(x, top - 9.0, z)), Color(0.24, 0.26, 0.27, 0.2))
		_batch.box("metal", Vector3(x, top - 0.1, z), Vector3(0.45, 0.4, 5.4), Color(0.24, 0.26, 0.27, 0.2))
	_batch.box("metal", Vector3(82.4, 9.7, _cable_z(83.0)), Vector3(1.0, 3.8, 5.0), Color(0.20, 0.22, 0.23, 0.3))
	for f: float in [-2.2, 2.2]:
		var line := PackedVector3Array()
		for i in tops.size() - 1:
			var a := tops[i] + Vector3(0, 0.1, f)
			var b := tops[i + 1] + Vector3(0, 0.1, f)
			var n := 24
			for k in n:
				var t := float(k) / n
				line.append(a.lerp(b, t) - Vector3(0, a.distance_to(b) * 0.10 * t * (1.0 - t), 0))
		line.append(tops[-1] + Vector3(0, 0.1, f))
		for i in line.size() - 1:
			_strut("metal", line[i], line[i + 1], 0.035, Color(0.05, 0.05, 0.055, 0.0))
		if f < 0.0:
			_cable = line
	_batch.lod = MeshKit.Batch.SOLID
	if DisplayServer.get_name() == "headless":
		return
	for i in 8:
		var c := _cabin(CABIN[i % 2])
		add_child(c)
		_cabins.append(c)
	_process(0.0)


func _cabin(col: Color) -> Node3D:
	var root := Node3D.new()
	var box := func(at: Vector3, size: Vector3, c: Color, rough: float, metal: float) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = MeshKit.bevel_box(size, minf(0.12, size[size.min_axis_index()] * 0.3))
		mi.material_override = MeshKit.mat(c, rough, metal)
		mi.position = at
		root.add_child(mi)
	box.call(Vector3(0, -3.75, 0), Vector3(2.3, 0.95, 1.8), col, 0.35, 0.2)
	box.call(Vector3(0, -2.35, 0), Vector3(2.35, 0.35, 1.85), col, 0.35, 0.2)
	box.call(Vector3(0, -2.9, 0), Vector3(2.16, 0.95, 1.66), Color(0.05, 0.065, 0.08), 0.08, 0.3)
	for sx: float in [-1.0, 0.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box.call(Vector3(sx * 1.08, -2.9, sz * 0.84), Vector3(0.10, 1.0, 0.08), col, 0.4, 0.2)
	box.call(Vector3(0, -2.12, 0), Vector3(2.4, 0.16, 1.9), Color(0.86, 0.89, 0.93), 0.9, 0.0)
	box.call(Vector3(0, -1.1, 0), Vector3(0.10, 2.1, 0.12), Color(0.16, 0.17, 0.18), 0.5, 0.4)
	box.call(Vector3(0, -0.05, 0), Vector3(0.9, 0.16, 0.16), Color(0.16, 0.17, 0.18), 0.5, 0.4)
	return root


func _process(_dt: float) -> void:
	if _cabins.is_empty():
		return
	var n := _cable.size() - 1
	var clock := Time.get_ticks_msec() * 0.001
	for i in _cabins.size():
		var t := fposmod(clock / 150.0 + float(i) / _cabins.size(), 1.0) * n
		var k := int(t)
		var p := _cable[k].lerp(_cable[mini(k + 1, n)], t - k)
		_cabins[i].position = p
		_cabins[i].rotation.z = sin(clock * 0.8 + i * 1.7) * 0.02
