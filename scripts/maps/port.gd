extends GameMap
## 原创地图「北辰港」：清晨海雾中的货运码头。
## 北侧 CT（调度楼前）、南侧 T（卡车场）；东岸 A 点在龙门吊下，西侧 B 点在仓库内，中路是铁路站台。

const EDGE_X := 78.0          # 岸边线
const SEA_Y := -1.5
const HALL_Y := 6.4           # 仓库、厂房净高
const DOOR_Y := 3.2           # 门洞净高

const CONCRETE := Color(0.44, 0.45, 0.45, 0.7)
const ASPHALT := Color(0.155, 0.165, 0.175)
const STEEL := Color(0.24, 0.27, 0.29, 0.5)
const DARK := Color(0.055, 0.06, 0.065, 0.0)
const YELLOW := Color(0.66, 0.45, 0.06, 0.35)
const HAZARD := Color(0.72, 0.50, 0.07, 0.25)
const CRANE_RED := Color(0.56, 0.12, 0.06, 0.55)
const WARM := Color(1.0, 0.62, 0.28)
const COLD := Color(0.74, 0.86, 1.0)

const BOX_COLORS := [
	Color(0.075, 0.17, 0.29), Color(0.38, 0.105, 0.065), Color(0.08, 0.26, 0.26), Color(0.34, 0.36, 0.37),
	Color(0.55, 0.21, 0.05), Color(0.10, 0.22, 0.13), Color(0.52, 0.54, 0.53), Color(0.46, 0.33, 0.07),
]
const BRICKS := [Color(0.27, 0.115, 0.075), Color(0.225, 0.10, 0.075), Color(0.29, 0.145, 0.095)]
const SHEDS := [Color(0.27, 0.35, 0.40, 0.8), Color(0.22, 0.34, 0.35, 0.8), Color(0.37, 0.39, 0.39, 0.8)]

enum { WATER, STACK, SHED, BRICK, OFFICE, FENCE }

## 非地面格的外观分区 [类型, x, z, w, h]，先匹配先用，其余为砖楼
const ZONES := [
	[WATER, 39, 0, 1, 42],
	[STACK, 33, 15, 4, 3], [STACK, 35, 21, 4, 3],
	[STACK, 18, 26, 15, 8], [STACK, 24, 16, 3, 8], [STACK, 29, 13, 4, 7], [STACK, 29, 22, 4, 4],
	[STACK, 33, 39, 6, 3],
	[SHED, 0, 0, 15, 17], [SHED, 28, 0, 11, 13],
	[OFFICE, 15, 0, 13, 8], [OFFICE, 21, 8, 8, 6],
]

## 有顶区域净高 [x, z, w, h, y]
const ROOFS := [
	[2, 6, 11, 9, HALL_Y], [2, 22, 11, 9, HALL_Y],
	[9, 5, 2, 1, DOOR_Y], [8, 15, 2, 2, DOOR_Y], [4, 20, 2, 2, DOOR_Y], [13, 24, 2, 2, DOOR_Y], [13, 12, 2, 2, DOOR_Y],
]

var _water_mat: ShaderMaterial
var _stack_h := {}


func _init() -> void:
	gw = 40
	gh = 42
	ambience_name = "amb_port"
	ground_col = ASPHALT
	plinth_col = CONCRETE
	carve = [
		[15, 34, 13, 6, 0, 0], [28, 35, 5, 3, 0, 1], [33, 13, 6, 26, 0, 1], [29, 3, 10, 10, 0, 1], [26, 3, 3, 3, 0, 1],
		[14, 2, 12, 6, 0, 0], [15, 28, 3, 6, 0, 0], [15, 20, 8, 8, 0, 0], [19, 10, 5, 10, 0, 0], [15, 8, 6, 3, 0, 0],
		[24, 14, 4, 2, 0, 1], [26, 8, 2, 6, 0, 1], [28, 8, 1, 2, 0, 1],
		[23, 24, 5, 2, 0, 1], [27, 20, 2, 6, 0, 1], [29, 20, 4, 2, 0, 1],
		[17, 14, 2, 2, 0, 1], [15, 12, 2, 4, 0, 1], [13, 12, 2, 2, 1, 1],
		[9, 3, 5, 2, 0, 0], [9, 5, 2, 1, 1, 1], [2, 6, 11, 9, 1, 1], [8, 15, 2, 2, 1, 1],
		[2, 17, 8, 3, 0, 0], [4, 20, 2, 2, 1, 1], [2, 22, 11, 9, 1, 1], [13, 24, 2, 2, 1, 1],
		[9, 31, 3, 4, 0, 0], [9, 35, 6, 3, 0, 0],
	]
	fill = [[33, 15, 4, 3], [35, 21, 4, 3]]
	platforms = [[22, 12, 2, 6, 1.1], [2, 6, 3, 3, 1.2]]
	ramps = [[22, 18, 2, 2, 0, 1.1], [22, 10, 2, 2, 2, 1.1], [24, 14, 2, 2, 3, 1.1], [5, 6, 2, 2, 3, 1.2]]
	lintels = []
	buttresses = []
	site_rects = [Rect2(61, 9, 12, 12), Rect2(8, 16, 12, 11)]
	areas = [
		["A 包点·龙门吊", 29, 3, 10, 10], ["关口", 26, 3, 3, 3], ["A 通道", 24, 8, 5, 8],
		["泊位", 33, 13, 6, 8], ["码头", 33, 21, 6, 18], ["码头入口", 28, 34, 5, 5],
		["堆场通道", 23, 20, 10, 6], ["CT 出生点·调度楼", 14, 2, 12, 6], ["中路北口", 15, 8, 6, 3],
		["站台", 22, 10, 2, 10], ["中路", 19, 10, 4, 10], ["铁路货场", 15, 20, 8, 8], ["中路南口", 15, 28, 3, 6],
		["B 通道", 13, 12, 6, 4], ["B 后门", 9, 3, 5, 3], ["B 包点·仓库", 2, 6, 11, 9], ["B 南门", 8, 15, 2, 2],
		["后院", 2, 17, 8, 3], ["厂房", 2, 20, 13, 11], ["西巷", 9, 31, 6, 7], ["T 出生点·卡车场", 15, 34, 13, 6],
	]
	spawn_pts = [
		[[17.2, 36.7], [19.1, 36.7], [21.0, 36.7], [22.9, 36.7], [24.8, 36.7], [17.2, 38.4], [19.1, 38.4], [21.0, 38.4], [22.9, 38.4], [24.8, 38.4]],
		[[15.6, 3.2], [17.5, 3.2], [19.4, 3.2], [21.3, 3.2], [23.2, 3.2], [15.6, 4.9], [17.5, 4.9], [19.4, 4.9], [21.3, 4.9], [23.2, 4.9]],
	]
	buy_rects = [Rect2(30, 68, 26, 12), Rect2(28, 4, 24, 12)]
	site_centers = [[33.4, 7.4], [7.0, 10.8]]
	plant_pts = [
		[[33.4, 7.4], [35.4, 6.0], [31.7, 9.6], [35.6, 9.3], [31.6, 5.4]],
		[[7.0, 10.8], [9.3, 9.0], [5.0, 12.9], [9.2, 12.6], [5.4, 9.4]],
	]
	route_pts = [
		[
			[[27.4, 36.4], [32.0, 36.4], [35.3, 31.6], [36.6, 27.3], [34.0, 22.5], [35.4, 19.0], [37.9, 17.6], [37.6, 13.4], [35.6, 10.4]],
			[[16.5, 33.0], [16.5, 28.5], [17.2, 23.5], [20.0, 18.9], [23.0, 18.8], [23.0, 15.2], [25.2, 15.0], [26.9, 12.6], [27.0, 9.1], [29.8, 9.0]],
			[[16.5, 33.0], [16.5, 28.5], [18.0, 26.5], [24.5, 25.0], [27.9, 23.6], [28.4, 21.0], [33.6, 20.4], [37.9, 17.6], [37.6, 13.4], [35.6, 10.4]],
		], [
			[[14.0, 36.5], [10.6, 35.6], [10.4, 31.6], [8.0, 27.5], [5.0, 23.0], [5.0, 20.0], [8.8, 18.0], [9.0, 15.0], [8.4, 13.2]],
			[[16.5, 33.0], [16.5, 28.5], [17.2, 23.0], [20.0, 18.0], [18.2, 15.0], [16.0, 14.4], [15.4, 13.0], [13.0, 13.0], [11.2, 12.8]],
			[[16.5, 33.0], [16.5, 28.5], [15.8, 25.0], [12.6, 25.0], [8.0, 25.2], [5.0, 23.0], [5.0, 20.0], [8.8, 18.0], [9.0, 15.0], [8.4, 13.2]],
		],
	]
	hold_pts = [
		[
			[31.3, 4.3, 29.2, 9.0], [38.5, 8.0, 37.3, 13.6], [35.9, 9.2, 37.6, 13.4], [31.2, 6.2, 29.2, 9.0],
			[35.8, 8.0, 37.7, 13.8], [30.6, 9.9, 29.2, 8.8], [33.6, 8.6, 29.3, 9.0],
		], [
			[3.0, 7.2, 8.8, 14.6], [9.9, 7.9, 9.2, 14.8], [3.0, 13.8, 12.6, 13.0], [6.4, 8.8, 12.6, 12.8],
			[11.9, 12.0, 9.2, 14.8], [6.2, 13.6, 12.6, 13.0], [9.8, 7.0, 12.7, 12.6],
		], [
			[16.0, 9.0, 20.5, 11.5], [23.2, 13.0, 20.0, 19.4], [19.6, 11.2, 20.0, 19.6], [15.6, 14.6, 18.8, 15.0],
			[23.4, 16.2, 20.0, 19.8], [27.2, 14.6, 23.0, 15.0], [20.4, 9.0, 20.4, 12.0],
		],
	]
	var white := Color(0.66, 0.68, 0.66)
	var wh := Color(0.74, 0.76, 0.74)
	signs = [
		["A", Vector3(58.06, 3.0, 25.0), PI / 2, 2.0, SIGN_RED, false],
		["B", Vector3(15.0, 4.15, 12.12), 0.0, 1.5, SIGN_BLUE, false],
		["A", Vector3(66.0, 0, 15.0), 0.0, 2.6, SIGN_RED, true],
		["B", Vector3(13.4, 0, 21.4), 0.0, 2.6, SIGN_BLUE, true],
		["A →", Vector3(48.4, 3.05, 25.9), -PI / 2, 0.9, SIGN_RED, false],
		["← B", Vector3(38.0, 3.1, 33.4), PI / 2, 0.9, SIGN_BLUE, false],
		["北辰港", Vector3(38.0, 5.75, 4.06), 0.0, 1.2, Color(0.16, 0.26, 0.33), false],
		["调度楼", Vector3(47.94, 5.8, 15.9), 0.0, 0.7, Color(0.16, 0.26, 0.33), false],
		["2 号仓库", Vector3(22.0, 5.2, 10.0), 0.0, 0.8, white, false],
		["厂房", Vector3(30.06, 4.35, 49.0), PI / 2, 0.7, white, false],
		["北辰航运", Vector3(81.5, 3.0, 32.0), -PI / 2, 2.2, wh, false],
		["海 望", Vector3(81.5, 3.6, 57.0), -PI / 2, 1.5, wh, false],
		["限速 15", Vector3(70.0, 0, 66.0), 0.0, 1.3, white, true],
		["泊位 3", Vector3(75.2, 0, 38.0), -PI / 2, 1.3, HAZARD, true],
	]


func menu_orbit() -> Dictionary:
	return {center = Vector3(68, 4.8, 16), radius = 7.5, height = 2.4}      # 龙门吊下低空环绕


func _ground_rect() -> Rect2:
	return Rect2(0, 0, EDGE_X, gh * CELL)


func _zone(x: int, z: int) -> int:
	for r: Array in ZONES:
		if x >= r[1] and z >= r[2] and x < r[1] + r[3] and z < r[2] + r[4]:
			return r[0]
	return BRICK


func _roof_y(x: int, z: int) -> float:
	for r: Array in ROOFS:
		if x >= r[0] and z >= r[1] and x < r[0] + r[2] and z < r[1] + r[3]:
			return r[4]
	return DOOR_Y


# ───────────────────────── 材质与灯光 ─────────────────────────

func _setup_materials() -> void:
	gi_gain = 1.1
	map_id = "port"
	prop_dust = Color(0.20, 0.20, 0.19)
	prop_dust_k = 0.25
	_shared_textures(23, func(x: int, z: int) -> bool: return _zone(x, z) == WATER)
	_scan("brick", 10, ["brick"], 0.82)
	_scan("ground", 11, ["asphalt", "floor"], 0.8)
	_scan("wood", 2, ["wood"], 0.7)
	_scan("paint", 4, ["metal", "rust"], 0.6, 0.0, {age_k = 0.0})
	_scan("metal", 4, ["metal", "rust"], 0.42, 0.35)
	_scan("corr", 13, ["container", "rust"], 0.5, 0.15, {nrm_k = 1.1})
	_scan("shed", 13, ["shed", "rust"], 0.55, 0.15)
	_scan("shutter", 13, ["shutter", "rust"], 0.55, 0.2)
	_scan("plaster", 12, ["concrete"], 0.78)
	_scan("glass", 14, ["metal"], 0.14)
	_scan("hazard", 15, ["metal"], 0.55)
	_scan("cloth", 5, ["linen"], 0.95)
	_scan("bark", 6, ["bark"], 0.9)
	_emitter("glow", WARM, 3.2)
	_emitter("cold", COLD, 1.1)
	_led_material(1.6)
	_leaf_material(Color(0.2, 0.28, 0.1))
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://shaders/water.gdshader")
	_water_mat.set_shader_parameter("noise_tex", _noise_tex)


func _build_light() -> void:
	super._build_light()
	sun.rotation = Vector3(deg_to_rad(-37.2), deg_to_rad(62), 0)
	sun.light_color = Color(1.0, 0.90, 0.80)
	sun.light_energy = 1.9
	environment.sky.sky_material = _sky_material("port", 4.0, 237.2, 0.62, Color(0.96, 1.0, 1.03), Color(0.30, 0.33, 0.35), Color(0.62, 0.68, 0.72), 0.5, Vector3(2.4, 2.0, 1.6))
	environment.ambient_light_color = Color(0.62, 0.72, 0.82)
	environment.ambient_light_sky_contribution = 0.5
	environment.ambient_light_energy = 0.66
	environment.tonemap_exposure = 1.05
	environment.tonemap_agx_contrast = 1.5
	environment.fog_light_color = Color(0.62, 0.68, 0.72)
	environment.fog_density = 0.0052
	environment.fog_sky_affect = 0.25
	environment.fog_aerial_perspective = 0.35
	environment.volumetric_fog_density = 0.004
	environment.volumetric_fog_albedo = Color(0.9, 0.95, 1.0)
	_grade([Color(0.0, 0.008, 0.02), Color(0.20, 0.225, 0.245), Color(0.49, 0.505, 0.508), Color(0.775, 0.775, 0.755), Color(1.0, 0.99, 0.965)])
	environment.adjustment_contrast = 1.10
	environment.adjustment_saturation = 1.05


## 灯具：发光体之外的实际照明，中远距离淡出。shadow 只在高画质生效，留给包点室内少数几盏。
func _omni(p: Vector3, energy := 2.2, reach := 11.0, col := WARM, shadow := false) -> void:
	var l := OmniLight3D.new()
	l.position = p
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.1
	l.light_volumetric_fog_energy = 1.2
	l.distance_fade_enabled = true
	l.distance_fade_begin = 55.0
	add_child(l)
	if shadow:
		_lamps.append(l)


# ───────────────────────── 墙体 ─────────────────────────

func _build_ground() -> void:
	super._build_ground()
	# 海面之下的承接面：手雷掉进海里不会无限下坠
	var s := BoxShape3D.new()
	s.size = Vector3(60, 1, 240)
	_shape(_body("sand"), s, Transform3D(Basis.IDENTITY, Vector3(EDGE_X + 30.0, SEA_Y - 0.6, 40)))


func _build_walls() -> void:
	_block.resize(gw * gh)
	_block.fill(-1)
	var air := _body("stone", 16)
	var steel := _body("metal")
	var wall := func(x0: float, z0: float, w: float, h: float, y: float) -> void:
		var a := BoxShape3D.new()
		a.size = Vector3(w * CELL, 14, h * CELL)
		_shape(air, a, Transform3D(Basis.IDENTITY, Vector3((x0 + w * 0.5) * CELL, y + 7.0, (z0 + h * 0.5) * CELL)))
	for r: Array in _greedy(func(x: int, z: int) -> int: return -1 if is_floor(x, z) else _zone(x, z), 8):
		var kind: int = r[4]
		if kind == WATER:
			wall.call(r[0], r[1], r[2], r[3], 0.0)
			continue
		if kind == STACK:
			_stack(r, steel)
			wall.call(r[0], r[1], r[2], r[3], 4.9)
			continue
		var edge: bool = r[0] == 0 or r[1] == 0 or r[1] + r[3] == gh
		var y: float = {SHED: 7.7, BRICK: 7.0, OFFICE: 6.6}[kind] + (0.5 if edge else 0.0) + _blocks.size() * 0.003
		if kind == BRICK:
			y += [0.0, 0.8, 1.6][_rng.randi() % 3]
		var tint: Color = CONCRETE
		var key := "plaster"
		if kind == SHED:
			key = "shed"
			tint = SHEDS[0 if r[0] < 20 else 1]
		elif kind == BRICK:
			key = "brick"
			tint = BRICKS[_rng.randi() % BRICKS.size()]
			tint.a = _rng.randf_range(0.4, 1.0)
		else:
			tint = Color(0.50, 0.53, 0.53, 0.8)
		var size := Vector3(r[2] * CELL, y, r[3] * CELL)
		var ctr := Vector3((r[0] + r[2] * 0.5) * CELL, y * 0.5, (r[1] + r[3] * 0.5) * CELL)
		_col_box(steel if kind == SHED else _stone_body, ctr, size)
		wall.call(r[0], r[1], r[2], r[3], y)
		_batch.box(key, ctr, size, tint)
		_cap(ctr, size, y, kind)
		_blocks.append({x = r[0], z = r[1], w = r[2], h = r[3], y = y, tint = tint, kind = kind})
		for z in range(r[1], r[1] + r[3]):
			for x in range(r[0], r[0] + r[2]):
				_block[z * gw + x] = _blocks.size() - 1
	for r: Array in ROOFS:
		_roof(r, air)
	for b: Dictionary in _blocks:
		for side in 4:
			_dress_side(b, side)


## 檐口压顶
func _cap(ctr: Vector3, size: Vector3, y: float, kind: int) -> void:
	if kind == SHED:
		_batch.box("metal", Vector3(ctr.x, y, ctr.z), Vector3(size.x + 0.16, 0.22, size.z + 0.16), Color(0.16, 0.19, 0.21, 0.4))
	else:
		_batch.box("plaster", Vector3(ctr.x, y + 0.06, ctr.z), Vector3(size.x + 0.3, 0.24, size.z + 0.3), CONCRETE * Color(0.9, 0.9, 0.9), 0.02)
		_batch.box("brick" if kind == BRICK else "plaster", Vector3(ctr.x, y - 0.2, ctr.z), Vector3(size.x + 0.14, 0.22, size.z + 0.14), Color(0.30, 0.14, 0.10, 0.4) if kind == BRICK else CONCRETE)


## 屋顶板：大厅带桁架、天窗与高棚灯；门洞只做过梁。
func _roof(r: Array, air: StaticBody3D) -> void:
	var y: float = r[4]
	var hall := y > 5.0
	var top := 7.75 if hall else 7.5
	var size := Vector3(r[2] * CELL, top - y, r[3] * CELL)
	var ctr := Vector3((r[0] + r[2] * 0.5) * CELL, (top + y) * 0.5, (r[1] + r[3] * 0.5) * CELL)
	var kind := _zone(r[0], r[1])
	_col_box(_stone_body, ctr, size)
	var a := BoxShape3D.new()
	a.size = Vector3(size.x, 14, size.z)
	_shape(air, a, Transform3D(Basis.IDENTITY, Vector3(ctr.x, top + 7.0, ctr.z)))
	if not hall:
		var tint: Color = SHEDS[0] if kind == SHED else BRICKS[0]
		_batch.box("shed" if kind == SHED else "brick", ctr, size, tint)
		_cap(ctr, size, top, kind)
		_batch.box("plaster", Vector3(ctr.x, y + 0.02, ctr.z), Vector3(size.x, 0.06, size.z), CONCRETE * Color(0.8, 0.8, 0.8))
		var along_x: bool = is_floor(r[0] - 1, r[1]) and is_floor(r[0] + r[2], r[1])
		for f: float in [-1.0, 1.0]:
			# 门洞混凝土过梁与黄黑警示条
			var off := Vector3(f * (size.x * 0.5 + 0.02), 0, 0) if along_x else Vector3(0, 0, f * (size.z * 0.5 + 0.02))
			var c := Vector3(ctr.x, y + 0.24, ctr.z) + off
			var s := Vector3(0.16, 0.48, size.z + 0.5) if along_x else Vector3(size.x + 0.5, 0.48, 0.16)
			_batch.box("plaster", c, s, CONCRETE, 0.02)
			for sd: float in [-1.0, 1.0]:
				var e := Vector3(0, -y * 0.5 - 0.24, sd * (size.z * 0.5 - 0.02)) if along_x else Vector3(sd * (size.x * 0.5 - 0.02), -y * 0.5 - 0.24, 0)
				_batch.box("hazard", c + e, Vector3(0.22, y, 0.14) if along_x else Vector3(0.14, y, 0.22), HAZARD, 0.02)
		_lamp_box(Vector3(ctr.x, y - 0.06, ctr.z))
		_omni(Vector3(ctr.x, y - 0.5, ctr.z), 1.5, 7.0)
		return
	var roof_col := Color(0.20, 0.24, 0.26, 0.5)
	_batch.box("shed", ctr, size, roof_col)
	# 山墙式屋面
	var hx := size.x * 0.5 + 0.4
	var hz := size.z * 0.5 + 0.4
	var p := [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz), Vector3(-hx, 1.9, 0), Vector3(hx, 1.9, 0)]
	_batch.add("shed", MeshKit.convex([
		PackedVector3Array([p[0], p[1], p[5], p[4]]), PackedVector3Array([p[3], p[2], p[5], p[4]]),
		PackedVector3Array([p[0], p[3], p[4]]), PackedVector3Array([p[1], p[2], p[5]]),
	], Vector3(0, 0.6, 0)), Transform3D(Basis.IDENTITY, Vector3(ctr.x, top + 0.1, ctr.z)), SHEDS[0] * Color(0.8, 0.8, 0.8))
	# 桁架与檩条
	var n := int(size.z / 4.0)
	for i in n + 1:
		var z := ctr.z - size.z * 0.5 + 0.2 + i * (size.z - 0.4) / n
		_batch.lod = MeshKit.Batch.SOLID
		_batch.box("metal", Vector3(ctr.x, y - 0.12, z), Vector3(size.x, 0.2, 0.2), STEEL)
		_batch.box("metal", Vector3(ctr.x, y - 0.85, z), Vector3(size.x, 0.12, 0.14), STEEL)
		_batch.lod = MeshKit.Batch.DETAIL
		var m := int(size.x / 2.0)
		for k in m:
			var x0 := ctr.x - size.x * 0.5 + k * size.x / m
			var x1 := x0 + size.x / m
			var up := k % 2 == 0
			_strut("metal", Vector3(x0, y - (0.85 if up else 0.15), z), Vector3(x1, y - (0.15 if up else 0.85), z), 0.035, STEEL)
	_batch.lod = MeshKit.Batch.SOLID
	# 采光带
	for f: float in [-0.25, 0.25]:
		_batch.box("cold", Vector3(ctr.x + f * size.x, y - 0.01, ctr.z), Vector3(1.1, 0.03, size.z - 1.0), Color(0.55, 0.62, 0.68))
	for f: Vector2 in [Vector2(-0.25, -0.25), Vector2(0.25, -0.25), Vector2(-0.25, 0.25), Vector2(0.25, 0.25)]:
		var c := Vector3(ctr.x + f.x * size.x * 0.96, y - 1.25, ctr.z + f.y * size.z)
		_model("lamp_hang", _at(c, Basis.IDENTITY, Vector3(0, 1.2, 0), Vector3(1.35, 1.0, 1.35), c.x), Color(1, 1, 1, 0), true)
		_omni(c - Vector3(0, 0.35, 0), 2.4, 12.0, Color(1.0, 0.80, 0.56), r[1] < 20)


func _lamp_box(p: Vector3) -> void:
	_model("lamp_wall", Transform3D(Basis(Vector3.RIGHT, PI / 2).scaled_local(Vector3.ONE * 1.15), p + Vector3(0, 0.05, 0)), Color(1, 1, 1, 0), true)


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
	var head := p + out * 0.3
	if roofed:
		var ry := _roof_y(int(head.x / CELL), int(head.z / CELL))
		if ry < 5.0:
			_part("hazard", p, bs, Vector3(0, 0.5, 0.03), Vector3(len, 0.10, 0.06), HAZARD)
			return
		# 大厅内壁：混凝土勒脚、钢柱、横檩、管线
		_part("plaster", p, bs, Vector3(0, 0.55, 0.04), Vector3(len, 1.1, 0.10), CONCRETE * Color(0.92, 0.92, 0.92), 0.02)
		_part("metal", p, bs, Vector3(0, 3.3, 0.05), Vector3(len, 0.16, 0.10), STEEL)
		_part("metal", p, bs, Vector3(0, 5.0, 0.05), Vector3(len, 0.16, 0.10), STEEL)
		var m := maxi(1, int(len / 4.0))
		for i in m + 1:
			var x := -len * 0.5 + 0.16 + i * (len - 0.32) / m
			_part("metal", p, bs, Vector3(x, ry * 0.5, 0.12), Vector3(0.08, ry, 0.24), STEEL)
			_part("metal", p, bs, Vector3(x, ry * 0.5, 0.24), Vector3(0.26, ry, 0.04), STEEL)
			_part("hazard", p, bs, Vector3(x, 0.75, 0.255), Vector3(0.27, 1.5, 0.05), HAZARD)
		if len > 5.0:
			_batch.lod = MeshKit.Batch.DETAIL
			for k in 2:
				_batch.add("metal", MeshKit.cylinder(0.05 - k * 0.012, 0.05 - k * 0.012, len, 8), Transform3D(bs * Basis(Vector3.BACK, PI / 2), p + out * 0.2 + Vector3(0, 3.9 + k * 0.2, 0)), [Color(0.45, 0.10, 0.06, 0.4), STEEL][k])
			_model("utility", _at(p, bs, Vector3(len * 0.22, 1.2, 0.13), Vector3(1.15, 0.95, 0.5)), Color(1, 1, 1, 0), true)
			_batch.lod = MeshKit.Batch.SOLID
		return
	match int(b.kind):
		SHED: _face_shed(p, bs, len, b)
		BRICK: _face_brick(p, bs, len, b)
		_: _face_office(p, bs, len, b)


## 与标牌重叠时不放门窗
func _sign_near(q: Vector3, r: float) -> bool:
	return signs.any(func(g: Array) -> bool: return not g[5] and Vector2(g[1].x - q.x, g[1].z - q.z).length() < r + g[3] * 1.2)


func _face_shed(p: Vector3, bs: Basis, len: float, b: Dictionary) -> void:
	_part("plaster", p, bs, Vector3(0, 0.45, 0.05), Vector3(len + 0.2, 0.9, 0.12), CONCRETE, 0.02)
	_part("metal", p, bs, Vector3(0, 0.93, 0.06), Vector3(len, 0.06, 0.16), STEEL)
	_part("metal", p, bs, Vector3(0, 4.35, 0.02), Vector3(len, 0.12, 0.08), b.tint * Color(0.7, 0.7, 0.7))
	var n := maxi(1, int(len / 4.0))
	for i in n:
		var x := (i + 0.5) * len / n - len * 0.5
		var q := p + bs.x * x
		var w := minf(len / n - 0.7, 3.2)
		if _sign_near(q, 1.6):
			continue
		if w > 2.6 and (i + int(b.x) + int(b.z)) % 2 == 0:
			_roller(q, bs, w)
		else:
			_part("cold", q, bs, Vector3(0, 5.75, 0.01), Vector3(w + 0.3, 0.9, 0.04), Color(0.20, 0.25, 0.28))
			_batch.lod = MeshKit.Batch.DETAIL
			for k in 5:
				_part("metal", q, bs, Vector3((k - 2) * (w + 0.3) * 0.25, 5.75, 0.03), Vector3(0.05, 1.0, 0.06), STEEL)
			_batch.lod = MeshKit.Batch.SOLID
	if len > 3.0:
		_flood(p + bs.x * (len * 0.5 - 0.7) + Vector3(0, 4.9, 0), bs)
		_pipe(p + bs.x * (-len * 0.5 + 0.3), bs, b.y)


## 卷帘门
func _roller(q: Vector3, bs: Basis, w: float) -> void:
	var h := 3.5
	_part("shutter", q, bs, Vector3(0, h * 0.5, 0.08), Vector3(w, h, 0.05), Color(0.34, 0.37, 0.38, 0.7))
	_part("metal", q, bs, Vector3(0, h + 0.18, 0.12), Vector3(w + 0.4, 0.42, 0.28), Color(0.20, 0.23, 0.25, 0.5), 0.03)
	for sx: float in [-1.0, 1.0]:
		_part("hazard", q, bs, Vector3(sx * (w * 0.5 + 0.08), h * 0.5, 0.10), Vector3(0.16, h, 0.14), HAZARD, 0.02)
	_part("paint", q, bs, Vector3(0, 0.06, 0.12), Vector3(w, 0.12, 0.06), DARK)


func _face_brick(p: Vector3, bs: Basis, len: float, b: Dictionary) -> void:
	_part("plaster", p, bs, Vector3(0, 0.3, 0.05), Vector3(len + 0.2, 0.6, 0.14), CONCRETE, 0.02)
	_part("plaster", p, bs, Vector3(0, 4.75, 0.02), Vector3(len, 0.18, 0.12), CONCRETE, 0.02)
	var n := maxi(1, int(len / 3.6))
	for i in n + 1:
		var x := -len * 0.5 + 0.2 + i * (len - 0.4) / n   # 端柱略出墙角，避免共面闪烁
		_part("brick", p, bs, Vector3(x, (b.y - 0.3) * 0.5, 0.04), Vector3(0.5, b.y - 0.3, 0.14), b.tint * Color(0.92, 0.92, 0.92))
	for i in n:
		var q := p + bs.x * ((i + 0.5) * len / n - len * 0.5)
		if _sign_near(q, 1.4) or len / n < 1.8:
			continue
		var w := minf(len / n - 1.3, 1.9)
		if (i * 3 + int(b.x) + int(b.z) * 2) % 5 == 0:
			_steel_door(q, bs)
		else:
			_factory_window(q + Vector3(0, 2.75, 0), bs, w, 2.1, _rng.randf() < 0.22)
		if b.y > 7.4:
			_factory_window(q + Vector3(0, 6.0, 0), bs, w, 1.4, false)
	if len > 3.0:
		_pipe(p + bs.x * (len * 0.5 - 0.62), bs, b.y)
		if _rng.randf() < 0.55:
			_flood(p + bs.x * (-len * 0.5 + 0.9) + Vector3(0, 4.3, 0), bs)


func _factory_window(o: Vector3, bs: Basis, w: float, h: float, lit: bool) -> void:
	_part("glass", o, bs, Vector3(0, 0, 0.0), Vector3(w, h, 0.05), Color(0.05, 0.065, 0.07, 1.0 if lit else 0.0))
	_part("plaster", o, bs, Vector3(0, -h * 0.5 - 0.07, 0.06), Vector3(w + 0.3, 0.14, 0.2), CONCRETE, 0.02)
	_part("plaster", o, bs, Vector3(0, h * 0.5 + 0.12, 0.03), Vector3(w + 0.4, 0.24, 0.12), CONCRETE, 0.02)
	_batch.lod = MeshKit.Batch.DETAIL
	var m := 4
	for i in m + 1:
		_part("metal", o, bs, Vector3((float(i) / m - 0.5) * w, 0, 0.03), Vector3(0.045, h, 0.05), Color(0.13, 0.17, 0.17, 0.8))
	var k := maxi(3, int(h / 0.42))
	for i in k + 1:
		_part("metal", o, bs, Vector3(0, (float(i) / k - 0.5) * h, 0.03), Vector3(w, 0.04, 0.045), Color(0.13, 0.17, 0.17, 0.8))
	_batch.lod = MeshKit.Batch.SOLID


func _steel_door(q: Vector3, bs: Basis) -> void:
	_part("plaster", q, bs, Vector3(0, 1.25, 0.03), Vector3(1.9, 2.5, 0.1), CONCRETE, 0.02)
	for sx: float in [-0.41, 0.41]:
		_part("metal", q, bs, Vector3(sx, 1.1, 0.12), Vector3(0.79, 2.15, 0.08), Color(0.09, 0.20, 0.22, 0.8), 0.01)
	_batch.lod = MeshKit.Batch.DETAIL
	for sx: float in [-0.08, 0.08]:
		_part("metal", q, bs, Vector3(sx, 1.05, 0.19), Vector3(0.03, 0.3, 0.05), Color(0.5, 0.5, 0.48, 0.2))
	_part("metal", q, bs, Vector3(0, 2.62, 0.4), Vector3(2.1, 0.06, 0.85), STEEL)
	_batch.lod = MeshKit.Batch.SOLID


func _face_office(p: Vector3, bs: Basis, len: float, b: Dictionary) -> void:
	_part("plaster", p, bs, Vector3(0, 0.45, 0.04), Vector3(len + 0.2, 0.9, 0.12), Color(0.17, 0.27, 0.33, 0.8), 0.02)
	_part("plaster", p, bs, Vector3(0, 3.55, 0.05), Vector3(len, 0.22, 0.16), CONCRETE, 0.02)
	var n := maxi(1, int(len / 2.4))
	for i in n:
		var q := p + bs.x * ((i + 0.5) * len / n - len * 0.5)
		if _sign_near(q, 1.2) or len / n < 1.8:
			continue
		for y: float in [2.25, 4.95]:
			if y < 3.0 and (i + int(b.z)) % 4 == 1:
				_steel_door(q, bs)
				continue
			var o := q + Vector3(0, y, 0)
			var lit := _rng.randf() < 0.3
			_part("glass", o, bs, Vector3(0, 0, 0.0), Vector3(1.7, 1.25, 0.05), Color(0.05, 0.065, 0.075, 1.0 if lit else 0.0))
			_part("metal", o, bs, Vector3(0, -0.68, 0.05), Vector3(1.86, 0.08, 0.16), STEEL)
			_batch.lod = MeshKit.Batch.DETAIL
			for x: float in [-0.85, 0.0, 0.85]:
				_part("metal", o, bs, Vector3(x, 0, 0.03), Vector3(0.06, 1.3, 0.06), Color(0.62, 0.64, 0.63, 0.1))
			for h: float in [-0.62, 0.3, 0.62]:
				_part("metal", o, bs, Vector3(0, h, 0.03), Vector3(1.76, 0.06, 0.06), Color(0.62, 0.64, 0.63, 0.1))
			_batch.lod = MeshKit.Batch.SOLID
		if _rng.randf() < 0.3:
			_ac_unit(q + bs.x * 0.2 + Vector3(0, 3.95, 0), bs)
	if len > 5.0:
		_flood(p + bs.x * (len * 0.5 - 0.5) + Vector3(0, 4.0, 0), bs)
	_pipe(p + bs.x * (-len * 0.5 + 0.2), bs, b.y)


func _pipe(q: Vector3, bs: Basis, h: float) -> void:
	_batch.add("metal", MeshKit.cylinder(0.06, 0.06, h, 8), Transform3D(Basis.IDENTITY, q + bs.z * 0.16 + Vector3(0, h * 0.5, 0)), Color(0.16, 0.20, 0.21, 0.7))
	_batch.lod = MeshKit.Batch.DETAIL
	for y: float in [1.2, 3.4, 5.6]:
		_part("metal", q, bs, Vector3(0, y, 0.12), Vector3(0.18, 0.06, 0.18), STEEL)
	_batch.lod = MeshKit.Batch.SOLID


## 壁装橙色泛光灯（只发光；实际照明由 _omni 单独布置，控制灯数）
func _flood(q: Vector3, bs: Basis) -> void:
	_model("lamp_flood", _at(q, bs, Vector3(0, 0.05, 0.02), Vector3.ONE * 1.35), Color(1, 1, 1, 0), true)


# ───────────────────────── 集装箱 ─────────────────────────

## 把一块格子区域铺成集装箱堆；四周没有通道的箱体只画外壳。
func _stack(r: Array, body: StaticBody3D) -> void:
	var sx: float = r[2] * CELL
	var sz: float = r[3] * CELL
	var along_x := sx > sz or (is_equal_approx(sx, sz) and (int(r[0]) + int(r[1])) % 2 == 0)
	var L := sx if along_x else sz
	var W2 := sz if along_x else sx
	var nl := maxi(1, int(round(L / 6.0)))
	var nw := maxi(1, int(round(W2 / 2.45)))
	var o := Vector3(r[0] * CELL, 0, r[1] * CELL)
	for i in nl:
		for j in nw:
			var u := (i + 0.5) * L / nl
			var v := (j + 0.5) * W2 / nw
			var c := o + (Vector3(u, 0, v) if along_x else Vector3(v, 0, u))
			var levels := 2 + _rng.randi() % 2
			var near := false
			for k: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
				var q := c + Vector3(k.x * (L / nl if along_x else W2 / nw), 0, k.y * (W2 / nw if along_x else L / nl)) * 0.62
				near = near or is_floor(int(floorf(q.x / CELL)), int(floorf(q.z / CELL)))
			if not near:
				levels = 3
			_col_box(body, c + Vector3(0, levels * 1.25, 0), Vector3(L / nl, levels * 2.5, W2 / nw) if along_x else Vector3(W2 / nw, levels * 2.5, L / nl))
			for y in levels:
				_box_unit(c + Vector3(0, y * 2.5, 0), 0.0 if along_x else PI / 2, Vector3(L / nl - 0.05, 2.46, W2 / nw - 0.07), _box_color(), near)


func _box_color() -> Color:
	var c: Color = BOX_COLORS[_rng.randi() % BOX_COLORS.size()]
	c = c * _rng.randf_range(0.85, 1.15)
	c.a = _rng.randf_range(0.35, 1.0)
	return c


## 单个集装箱外观，o 为底面中心，长边沿局部 x。
func _box_unit(o: Vector3, yaw: float, s: Vector3, col: Color, full := true, opened := false) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var c := o + Vector3(0, s.y * 0.5, 0)
	if not opened:
		_part("corr", c, bs, Vector3.ZERO, s - Vector3(0.10, 0.08, 0.10), col)
	if not full:
		return
	var fr := col * Color(0.78, 0.78, 0.78)
	for a: float in [-1.0, 1.0]:
		for b: float in [-1.0, 1.0]:
			_part("metal", c, bs, Vector3(a * (s.x * 0.5 - 0.06), 0, b * (s.z * 0.5 - 0.06)), Vector3(0.12, s.y, 0.12), fr)
			_part("metal", c, bs, Vector3(0, a * (s.y * 0.5 - 0.06), b * (s.z * 0.5 - 0.05)), Vector3(s.x, 0.12, 0.10), fr)
			_part("metal", c, bs, Vector3(b * (s.x * 0.5 - 0.05), a * (s.y * 0.5 - 0.06), 0), Vector3(0.10, 0.12, s.z), fr)
	_batch.lod = MeshKit.Batch.DETAIL
	for a: float in [-1.0, 1.0]:
		for b: float in [-1.0, 1.0]:
			for y: float in [-1.0, 1.0]:
				_part("metal", c, bs, Vector3(a * (s.x * 0.5 - 0.085), y * (s.y * 0.5 - 0.06), b * (s.z * 0.5 - 0.085)), Vector3(0.18, 0.125, 0.18), fr * Color(0.6, 0.6, 0.6))
	# 箱门端：锁杆、把手、铭牌
	if not opened:
		var e := s.x * 0.5
		_part("metal", c, bs, Vector3(e - 0.035, 0, 0), Vector3(0.03, s.y - 0.2, s.z - 0.2), col)
		_part("paint", c, bs, Vector3(e - 0.018, 0, 0), Vector3(0.01, s.y - 0.2, 0.03), DARK)
		for z: float in [-0.36, -0.13, 0.13, 0.36]:
			_part("metal", c, bs, Vector3(e, 0, z * s.z), Vector3(0.035, s.y - 0.16, 0.035), Color(0.42, 0.43, 0.42, 0.6))
			_part("metal", c, bs, Vector3(e + 0.015, -0.22, z * s.z + 0.12), Vector3(0.025, 0.04, 0.28), Color(0.42, 0.43, 0.42, 0.6))
		_part("paint", c, bs, Vector3(e - 0.012, 0.72, 0.25 * s.z), Vector3(0.012, 0.42, 0.5), Color(0.62, 0.64, 0.62))
		_part("paint", c, bs, Vector3(e - 0.012, 0.2, -0.25 * s.z), Vector3(0.012, 0.24, 0.24), HAZARD)
	_batch.lod = MeshKit.Batch.SOLID


## 可独立摆放的集装箱（自带碰撞），坐标为格。
func _cargo(x: float, z: float, yaw: float, ci: int, lift := 0.0, long := 6.0) -> void:
	var o := _c(x, z) + Vector3(0, lift, 0)
	var col: Color = BOX_COLORS[ci]
	col.a = 0.8
	_prop_col("metal", o + Vector3(0, 1.25, 0), Vector3(long, 2.5, 2.44), yaw)
	_box_unit(o, yaw, Vector3(long, 2.5, 2.44), col)


## 两端敞开、可穿行的集装箱
func _open_cargo(x: float, z: float, yaw: float, ci: int) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var col: Color = BOX_COLORS[ci]
	col.a = 0.9
	var b := _body("metal")
	for f: float in [-1.0, 1.0]:
		_col_box(b, o + bs * Vector3(0, 1.3, f * 1.24), Vector3(6.0, 2.6, 0.08), yaw)
		_part("corr", o, bs, Vector3(0, 1.3, f * 1.24), Vector3(5.9, 2.5, 0.07), col)
		_prop_rects.append([o + bs * Vector3(0, 1.3, f * 1.24), Vector3(6.0, 2.6, 0.2), yaw])
	_col_box(b, o + Vector3(0, 2.62, 0), Vector3(6.0, 0.1, 2.56), yaw)
	_part("corr", o, bs, Vector3(0, 2.6, 0), Vector3(5.9, 0.06, 2.5), col)
	_part("wood", o, bs, Vector3(0, 0.012, 0), Vector3(5.9, 0.024, 2.4), Color(0.26, 0.19, 0.12))
	_box_unit(o, yaw, Vector3(6.0, 2.66, 2.56), col, true, true)
	for sx: float in [-1.0, 1.0]:
		for f: float in [-1.0, 1.0]:
			_part("corr", o, bs, Vector3(sx * 3.02, 1.3, f * 1.95), Vector3(0.06, 2.4, 1.2), col * Color(0.9, 0.9, 0.9), 0.0, Basis(Vector3.UP, sx * f * 0.28))
			_col_box(b, o + bs * Vector3(sx * 3.02, 1.3, f * 1.95), Vector3(0.08, 2.4, 1.2), yaw + sx * f * 0.28)


# ───────────────────────── 道具 ─────────────────────────

func _jersey(x: float, z: float, yaw: float, painted := false) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("stone", o + Vector3(0, 0.5, 0), Vector3(2.4, 1.0, 0.5), yaw)
	_model("barrier", _at(o, bs, Vector3.ZERO, Vector3.ONE, PI if int(x + z) % 2 else 0.0), Color(1, 1, 1, 0) if painted else Color(CONCRETE, 0.8))


func _bollard(p: Vector3) -> void:
	_prop_cyl("metal", p + Vector3(0, 0.3, 0), 0.24, 0.6)
	_batch.add("metal", MeshKit.cylinder(0.17, 0.24, 0.45, 14), Transform3D(Basis.IDENTITY, p + Vector3(0, 0.225, 0)), Color(0.09, 0.10, 0.11, 0.8))
	_batch.add("metal", MeshKit.cylinder(0.25, 0.27, 0.16, 14), Transform3D(Basis.IDENTITY, p + Vector3(0, 0.52, 0)), HAZARD)


func _pallets(x: float, z: float, n: int, yaw: float, loaded := false) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var h := n * 0.15
	if loaded:
		_prop_col("wood", o + Vector3(0, h * 0.5 + 0.5, 0), Vector3(1.2, h + 1.0, 1.0), yaw)
	else:
		_prop_col("wood", o + Vector3(0, h * 0.5, 0), Vector3(1.2, h, 1.0), yaw)
	for k in n:
		var tw := bs * Basis(Vector3.UP, 0.05 * ((k * 7) % 3 - 1))
		for i in 3:
			_part("wood", o, tw, Vector3(0, k * 0.15 + 0.045, (i - 1) * 0.43), Vector3(1.2, 0.09, 0.1), Color(0.33, 0.25, 0.16))
		for i in 5:
			_part("wood", o, tw, Vector3((i - 2) * 0.265, k * 0.15 + 0.12, 0), Vector3(0.14, 0.024, 1.0), Color(0.42, 0.33, 0.22) * (0.85 + 0.1 * ((i + k) % 3)))
	if loaded:
		var p := o + Vector3(0, h, 0)
		match int(x * 3.0 + z * 5.0) % 4:
			0:   # 发电机
				_model("generator", _at(p, bs, Vector3.ZERO, Vector3(1.36, 1.5, 1.5)))
			1:   # 塑料周转箱
				for i in 4:
					for y in 2:
						_model("tote", _at(p, bs, Vector3(((i % 2) - 0.5) * 0.56, y * 0.48, ((i / 2) - 0.5) * 0.46), Vector3(0.70, 1.15, 1.18) if false else Vector3(0.98, 1.15, 0.86), PI / 2), [Color(1, 1, 1, 0), Color(0.12, 0.13, 0.14, 0.9)][(i + y) % 2])
			_:   # 纸箱
				for i in 4:
					for y in 2:
						_model("carton", _at(p, bs, Vector3(((i % 2) - 0.5) * 0.56, y * 0.49, ((i / 2) - 0.5) * 0.46), Vector3(1.16, 1.45, 1.04), (PI / 2) + (PI if (i + y) % 2 else 0.0) + 0.03 * ((i * 3 + y) % 3 - 1)), Color(0.86, 0.86, 0.86, 0) if (i + y) % 3 else Color(0.7, 0.68, 0.66, 0))
				_batch.lod = MeshKit.Batch.DETAIL
				for f: float in [-0.3, 0.3]:
					_part("paint", p, bs, Vector3(f, 0.5, 0), Vector3(0.03, 1.0, 0.95), Color(0.05, 0.10, 0.16))
				_batch.lod = MeshKit.Batch.SOLID


func _forklift(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("metal", o + bs * Vector3(0, 0.62, 0.35), Vector3(1.2, 1.1, 2.2), yaw)
	_col_box(_body("metal"), o + bs * Vector3(0, 1.1, -0.95), Vector3(0.9, 2.2, 0.2), yaw)
	var grey := Color(0.10, 0.105, 0.11, 0.35)
	var steel := Color(0.22, 0.225, 0.23, 0.6)
	# 车架、踏板、侧裙与配重
	_part("metal", o, bs, Vector3(0, 0.36, 0.35), Vector3(0.74, 0.34, 2.1), grey, 0.03)
	_part("metal", o, bs, Vector3(0, 0.46, 0.32), Vector3(1.12, 0.10, 0.72), grey, 0.02)
	_part("metal", o, bs, Vector3(0, 0.80, 0.68), Vector3(0.98, 0.52, 0.86), YELLOW, 0.09)
	_part("metal", o, bs, Vector3(0, 0.72, 1.24), Vector3(1.10, 0.62, 0.42), YELLOW * Color(0.92, 0.92, 0.92), 0.13)
	_part("metal", o, bs, Vector3(0, 1.10, 1.14), Vector3(0.96, 0.20, 0.52), grey, 0.07)
	_part("metal", o, bs, Vector3(0, 0.78, -0.36), Vector3(0.98, 0.50, 0.22), YELLOW, 0.06, Basis(Vector3.RIGHT, 0.22))
	# 座椅
	_part("cloth", o, bs, Vector3(0, 1.13, 0.50), Vector3(0.50, 0.13, 0.48), Color(0.035, 0.036, 0.04), 0.05)
	_part("cloth", o, bs, Vector3(0, 1.40, 0.76), Vector3(0.48, 0.50, 0.11), Color(0.035, 0.036, 0.04), 0.05, Basis(Vector3.RIGHT, 0.16))
	for sx: float in [-1.0, 1.0]:
		# 护顶立柱
		_part("metal", o, bs, Vector3(sx * 0.49, 1.60, -0.33), Vector3(0.06, 1.24, 0.07), grey, 0.012, Basis(Vector3.RIGHT, 0.14))
		_part("metal", o, bs, Vector3(sx * 0.49, 1.68, 1.02), Vector3(0.06, 1.08, 0.07), grey, 0.012)
		_part("metal", o, bs, Vector3(sx * 0.50, 2.20, 0.38), Vector3(0.06, 0.07, 1.42), grey, 0.012)
		# 门架：外槽、内槽、油缸、货叉
		_part("metal", o, bs, Vector3(sx * 0.37, 1.13, -0.90), Vector3(0.09, 2.14, 0.15), grey, 0.012)
		_part("metal", o, bs, Vector3(sx * 0.27, 1.16, -0.95), Vector3(0.07, 2.02, 0.10), steel, 0.008)
		_batch.add("metal", MeshKit.cylinder(0.035, 0.035, 1.5, 10), Transform3D(bs, o + bs * Vector3(sx * 0.16, 0.98, -0.88)), Color(0.42, 0.43, 0.43, 0.1))
		_part("metal", o, bs, Vector3(sx * 0.28, 0.36, -1.03), Vector3(0.12, 0.62, 0.05), steel, 0.008)
		_part("metal", o, bs, Vector3(sx * 0.28, 0.075, -1.56), Vector3(0.12, 0.045, 1.10), steel, 0.012)
		# 轮胎、轮毂、挡泥板
		for w: Array in [[-0.42, 0.32], [1.0, 0.26]]:
			var axle := Transform3D(bs * Basis(Vector3.BACK, PI / 2), o + bs * Vector3(sx * 0.50, w[1], w[0]))
			_batch.add("paint", MeshKit.cylinder(w[1], w[1], 0.19, 22), axle, Color(0.022, 0.022, 0.024))
			_batch.add("paint", MeshKit.cylinder(w[1] * 0.93, w[1] * 0.93, 0.225, 22), axle, Color(0.03, 0.03, 0.032))
			_batch.add("metal", MeshKit.cylinder(w[1] * 0.56, w[1] * 0.56, 0.232, 16), axle, YELLOW * Color(0.8, 0.8, 0.8))
			_batch.add("metal", MeshKit.cylinder(w[1] * 0.40, w[1] * 0.40, 0.236, 16), axle, grey)
			_batch.add("metal", MeshKit.cylinder(w[1] * 0.17, w[1] * 0.17, 0.26, 10), axle, steel)
		_part("metal", o, bs, Vector3(sx * 0.50, 0.70, -0.42), Vector3(0.20, 0.05, 0.62), YELLOW, 0.02)
		_part("metal", o, bs, Vector3(sx * 0.50, 0.57, 0.98), Vector3(0.20, 0.05, 0.50), YELLOW * Color(0.92, 0.92, 0.92), 0.02)
	for i in 6:
		_part("metal", o, bs, Vector3(0, 2.22, -0.24 + i * 0.25), Vector3(0.98, 0.045, 0.05), grey, 0.008)
	for y: float in [0.32, 0.62]:
		_part("metal", o, bs, Vector3(0, y, -0.99), Vector3(0.90, 0.09, 0.05), steel, 0.01)
	_part("metal", o, bs, Vector3(0, 2.14, -0.90), Vector3(0.80, 0.09, 0.12), grey, 0.012)
	_batch.lod = MeshKit.Batch.DETAIL
	# 方向盘、操纵杆、仪表台
	_part("paint", o, bs, Vector3(0, 1.08, -0.30), Vector3(0.60, 0.16, 0.16), Color(0.035, 0.036, 0.04), 0.03)
	var tilt := Basis(Vector3.RIGHT, 0.75)
	_batch.add("paint", MeshKit.cylinder(0.02, 0.02, 0.34, 8), Transform3D(bs * tilt, o + bs * Vector3(0, 1.20, -0.14)), Color(0.03, 0.03, 0.03))
	for i in 10:
		var a := TAU * i / 10.0
		_batch.add("paint", MeshKit.cylinder(0.014, 0.014, 0.12, 6), Transform3D(bs * tilt * Basis(Vector3.UP, -a) * Basis(Vector3.RIGHT, PI / 2), o + bs * (Vector3(0, 1.32, -0.03) + tilt * (Vector3(cos(a), 0, sin(a)) * 0.17))), Color(0.02, 0.02, 0.02))
	for i in 3:
		_batch.add("metal", MeshKit.cylinder(0.009, 0.009, 0.24, 6), Transform3D(bs, o + bs * Vector3(0.18 + i * 0.05, 1.24, -0.26)), steel)
	# 散热格栅、后灯、前灯、警示灯
	for i in 5:
		_part("paint", o, bs, Vector3(0, 0.62 + i * 0.065, 1.455), Vector3(0.52, 0.03, 0.02), Color(0.02, 0.02, 0.022))
	for sx: float in [-1.0, 1.0]:
		_part("led", o, bs, Vector3(sx * 0.42, 0.92, 1.45), Vector3(0.09, 0.06, 0.02), Color(0.7, 0.06, 0.03), 0.01)
		_part("paint", o, bs, Vector3(sx * 0.42, 1.98, -0.42), Vector3(0.14, 0.14, 0.08), Color(0.03, 0.03, 0.03), 0.03)
		_part("led", o, bs, Vector3(sx * 0.42, 1.98, -0.465), Vector3(0.10, 0.10, 0.01), Color(0.75, 0.72, 0.62))
		_part("paint", o, bs, Vector3(sx * 0.494, 0.86, 0.68), Vector3(0.004, 0.10, 0.62), Color(0.03, 0.03, 0.03))
	_part("led", o, bs, Vector3(0, 2.31, 0.9), Vector3(0.11, 0.12, 0.11), Color(1.0, 0.5, 0.1), 0.03)
	_batch.lod = MeshKit.Batch.SOLID


## 货架：三层，放满货箱，可作 2.6m 高的整面掩体
func _rack(x: float, z: float, yaw: float, bays := 2) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var L := bays * 2.0
	_prop_col("metal", o + Vector3(0, 1.75, 0), Vector3(L, 3.5, 1.0), yaw)
	for i in bays + 1:
		for f: float in [-1.0, 1.0]:
			_part("metal", o, bs, Vector3(-L * 0.5 + i * 2.0, 1.85, f * 0.46), Vector3(0.09, 3.7, 0.08), Color(0.08, 0.19, 0.34, 0.5))
	for k in 3:
		var y := 0.12 + k * 1.22
		for f: float in [-1.0, 1.0]:
			_part("metal", o, bs, Vector3(0, y, f * 0.47), Vector3(L, 0.12, 0.05), Color(0.62, 0.26, 0.05, 0.4))
		_part("wood", o, bs, Vector3(0, y + 0.04, 0), Vector3(L, 0.04, 0.9), Color(0.30, 0.24, 0.17))
		for i in bays * 2:
			var at := Vector3(-L * 0.5 + 0.5 + i, y + 0.06, 0)
			var pick := (i * 3 + k * 5 + int(x)) % 6
			if pick == 0 and k < 2:
				_model("toolchest", _at(o, bs, at + Vector3(0, 0, 0.05), Vector3.ONE * 1.25, 0.1))
				continue
			if pick == 3:
				for q in 2:
					_model("tote", _at(o, bs, at + Vector3(0, q * 0.42, 0), Vector3(1.6, 1.0, 1.32), PI / 2), Color(1, 1, 1, 0) if q else Color(0.13, 0.14, 0.15, 0.9))
				continue
			if pick == 4 and k == 0:
				for q in 5:
					_model("jerrycan", _at(o, bs, at + Vector3((q - 2) * 0.19, 0, 0.12 * (q % 2)), Vector3.ONE * 1.1, PI / 2 + 0.1 * q))
				continue
			var h: float = [0.92, 0.74, 1.0, 0.62][(i * 3 + k * 5 + int(x)) % 4]
			var tone: float = [0.95, 0.80, 0.68][(i + k * 3 + int(z)) % 3]
			_model("carton", _at(o, bs, at, Vector3(1.62, h / 0.34, 2.24) if i % 2 else Vector3(2.25, h / 0.34, 1.62), PI / 2 if i % 2 == 0 and false else 0.0), Color(tone, tone, tone, 0))


## 铁路棚车，长边沿 z，坐标为格
func _boxcar(x: float, z: float, col: Color) -> void:
	var o := Vector3(x * CELL, 0, z * CELL)
	_prop_col("metal", o + Vector3(0, 2.3, 0), Vector3(2.7, 2.8, 10.0))
	_part("shed", o, Basis.IDENTITY, Vector3(0, 2.3, 0), Vector3(2.6, 2.6, 9.9), col)
	_part("metal", o, Basis.IDENTITY, Vector3(0, 0.93, 0), Vector3(2.7, 0.24, 10.1), DARK)
	_part("metal", o, Basis.IDENTITY, Vector3(0, 3.66, 0), Vector3(2.76, 0.16, 10.1), col * Color(0.7, 0.7, 0.7), 0.05)
	_part("metal", o, Basis.IDENTITY, Vector3(0, 3.78, 0), Vector3(1.7, 0.12, 9.9), col * Color(0.6, 0.6, 0.6), 0.04)
	for sx: float in [-1.0, 1.0]:
		_part("metal", o, Basis.IDENTITY, Vector3(sx * 1.35, 2.2, 0), Vector3(0.10, 2.5, 2.4), col * Color(0.85, 0.85, 0.85), 0.02)
		_part("metal", o, Basis.IDENTITY, Vector3(sx * 1.4, 3.42, 0.6), Vector3(0.10, 0.10, 4.6), DARK)
		_part("metal", o, Basis.IDENTITY, Vector3(sx * 1.41, 2.0, 1.0), Vector3(0.05, 0.5, 0.06), Color(0.45, 0.45, 0.42, 0.5))
		for k in 5:
			if k != 2:
				_part("metal", o, Basis.IDENTITY, Vector3(sx * 1.32, 2.3, (k - 2) * 2.2), Vector3(0.09, 2.6, 0.12), col * Color(0.8, 0.8, 0.8))
	for bz: float in [-3.4, 3.4]:
		_col_box(_body("metal"), o + Vector3(0, 0.45, bz), Vector3(2.0, 0.9, 2.3))
		_part("metal", o, Basis.IDENTITY, Vector3(0, 0.62, bz), Vector3(2.1, 0.3, 1.5), DARK, 0.03)
		for sx: float in [-1.0, 1.0]:
			_part("metal", o, Basis.IDENTITY, Vector3(sx * 0.98, 0.5, bz), Vector3(0.14, 0.28, 2.3), Color(0.12, 0.10, 0.09, 0.9), 0.03)
			for wz: float in [-0.8, 0.8]:
				_batch.add("metal", MeshKit.cylinder(0.42, 0.42, 0.12, 18), Transform3D(Basis(Vector3.BACK, PI / 2), o + Vector3(sx * 0.76, 0.46, bz + wz)), Color(0.13, 0.12, 0.12, 1.0))
	for e: float in [-1.0, 1.0]:
		_part("metal", o, Basis.IDENTITY, Vector3(0, 0.95, e * 5.25), Vector3(0.22, 0.24, 0.5), DARK, 0.03)
		for sx: float in [-1.0, 1.0]:
			_batch.add("metal", MeshKit.cylinder(0.2, 0.2, 0.08, 12), Transform3D(Basis(Vector3.RIGHT, PI / 2), o + Vector3(sx * 0.8, 1.05, e * 5.4)), DARK)
			_strut("metal", o + Vector3(sx * 0.8, 1.05, e * 5.0), o + Vector3(sx * 0.8, 1.05, e * 5.38), 0.07, DARK)


## 嵌在地面里的铁轨（仅视觉），沿 z
func _rails(x: float, z0: float, z1: float) -> void:
	var mid := (z0 + z1) * 0.5
	var L := z1 - z0
	_batch.box("paint", Vector3(x, 0.004, mid), Vector3(2.5, 0.012, L), Color(0.085, 0.08, 0.075))
	for sx: float in [-0.76, 0.76]:
		_batch.box("metal", Vector3(x + sx, 0.02, mid), Vector3(0.07, 0.05, L), Color(0.40, 0.38, 0.36, 0.35))
		_batch.box("metal", Vector3(x + sx, 0.008, mid), Vector3(0.17, 0.02, L), Color(0.16, 0.10, 0.07, 1.0))
	_batch.lod = MeshKit.Batch.DETAIL
	for i in int(L / 0.62):
		_batch.box("wood", Vector3(x, 0.008, z0 + 0.3 + i * 0.62), Vector3(2.3, 0.02, 0.24), Color(0.15, 0.12, 0.095))
	_batch.lod = MeshKit.Batch.SOLID


func _mast(x: float, z: float, h: float, toward: Vector3, energy := 3.2) -> void:
	var o := _c(x, z)
	_prop_cyl("metal", o + Vector3(0, 1.5, 0), 0.16, 3.0)
	_batch.add("metal", MeshKit.cylinder(0.08, 0.15, h, 10), Transform3D(Basis.IDENTITY, o + Vector3(0, h * 0.5, 0)), Color(0.30, 0.33, 0.34, 0.4))
	_batch.box("plaster", o + Vector3(0, 0.2, 0), Vector3(0.6, 0.4, 0.6), CONCRETE, 0.04)
	var d := (toward - o) * Vector3(1, 0, 1)
	var bs := Basis(Vector3.UP, atan2(d.x, d.z))
	_part("metal", o, bs, Vector3(0, h, 0.1), Vector3(1.7, 0.08, 0.08), DARK)
	for sx: float in [-0.62, 0.0, 0.62]:
		_part("metal", o, bs, Vector3(sx, h - 0.12, 0.26), Vector3(0.46, 0.34, 0.14), DARK, 0.02, Basis(Vector3.RIGHT, 0.7))
		_part("glow", o, bs, Vector3(sx, h - 0.17, 0.33), Vector3(0.38, 0.27, 0.03), Color(1.0, 0.84, 0.62), 0.0, Basis(Vector3.RIGHT, 0.7))
	_omni(o + Vector3(0, h - 0.6, 0) + d.normalized() * 1.2, energy, 16.0)


func _reel(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	_prop_col("wood", o + Vector3(0, 0.75, 0), Vector3(1.3, 1.5, 1.0), yaw)
	for f: float in [-1.0, 1.0]:
		_batch.add("wood", MeshKit.cylinder(0.75, 0.75, 0.08, 20), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(0, 0.75, f * 0.45)), Color(0.40, 0.31, 0.20))
		_batch.add("metal", MeshKit.cylinder(0.12, 0.12, 0.1, 10), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(0, 0.75, f * 0.46)), STEEL)
	_batch.add("paint", MeshKit.cylinder(0.56, 0.56, 0.82, 20), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + Vector3(0, 0.75, 0)), Color(0.05, 0.055, 0.06))


## 厂房机床：底座、立柱、主轴箱与控制柜
func _machine(x: float, z: float, yaw: float) -> void:
	var o := _c(x, z)
	var bs := Basis(Vector3.UP, yaw)
	var g := Color(0.15, 0.27, 0.25, 0.6)
	var g2 := g * Color(0.72, 0.72, 0.72)
	var steel := Color(0.36, 0.37, 0.37, 0.25)
	var dark := Color(0.05, 0.052, 0.055, 0.3)
	_prop_col("metal", o + Vector3(0, 0.55, 0), Vector3(3.4, 1.1, 1.3), yaw)
	_col_box(_body("metal"), o + bs * Vector3(-1.1, 1.3, 0), Vector3(1.1, 2.6, 1.3), yaw)
	# 底座与接油盘
	_part("metal", o, bs, Vector3(0, 0.09, 0), Vector3(3.4, 0.18, 1.3), g2, 0.03)
	_part("metal", o, bs, Vector3(0.2, 0.36, 0), Vector3(2.7, 0.42, 1.02), g, 0.06)
	_part("metal", o, bs, Vector3(0.48, 0.60, 0), Vector3(2.4, 0.08, 1.22), g2, 0.02)
	# 床鞍、工作台
	_part("metal", o, bs, Vector3(0.30, 0.73, 0), Vector3(1.0, 0.20, 1.0), g, 0.03)
	_part("metal", o, bs, Vector3(0.45, 0.93, 0), Vector3(2.4, 0.20, 0.74), steel, 0.02)
	# 立柱：主体、滑轨、顶盖
	_part("metal", o, bs, Vector3(-1.16, 1.30, 0), Vector3(0.92, 2.42, 1.10), g, 0.07)
	_part("metal", o, bs, Vector3(-1.16, 2.52, 0), Vector3(0.98, 0.12, 1.16), g2, 0.04)
	for f: float in [-1.0, 1.0]:
		_part("metal", o, bs, Vector3(-0.65, 1.62, f * 0.24), Vector3(0.12, 1.66, 0.14), steel, 0.01)
	# 主轴头、电机、主轴
	_part("metal", o, bs, Vector3(-0.22, 2.02, 0), Vector3(0.86, 0.66, 0.66), g, 0.09)
	_batch.add("metal", MeshKit.cylinder(0.19, 0.19, 0.26, 18), Transform3D(bs, o + bs * Vector3(-0.08, 2.44, 0)), dark)
	_batch.add("metal", MeshKit.cylinder(0.17, 0.15, 0.24, 18), Transform3D(bs, o + bs * Vector3(-0.08, 1.60, 0)), g2)
	_batch.add("metal", MeshKit.cylinder(0.10, 0.07, 0.22, 16), Transform3D(bs, o + bs * Vector3(-0.08, 1.39, 0)), steel)
	_batch.add("metal", MeshKit.cylinder(0.022, 0.022, 0.20, 10), Transform3D(bs, o + bs * Vector3(-0.08, 1.19, 0)), steel)
	_batch.lod = MeshKit.Batch.DETAIL
	# 虎钳和工件
	_part("metal", o, bs, Vector3(-0.05, 1.07, 0), Vector3(0.42, 0.08, 0.26), dark, 0.01)
	for q: float in [-0.15, 0.12]:
		_part("metal", o, bs, Vector3(q, 1.14, 0), Vector3(0.08, 0.12, 0.24), steel, 0.01)
	_part("metal", o, bs, Vector3(-0.02, 1.16, 0), Vector3(0.18, 0.08, 0.14), Color(0.42, 0.42, 0.42, 0.0), 0.005)
	for f: float in [-1.0, 1.0]:
		# 台面 T 形槽、手轮
		_part("paint", o, bs, Vector3(0.45, 1.032, f * 0.2), Vector3(2.38, 0.005, 0.035), Color(0.02, 0.02, 0.02))
		_batch.add("metal", MeshKit.cylinder(0.12, 0.12, 0.03, 18), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(0.55, 0.75, f * 0.56)), steel)
		_batch.add("metal", MeshKit.cylinder(0.085, 0.085, 0.034, 18), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(0.55, 0.75, f * 0.56)), dark)
		_batch.add("paint", MeshKit.cylinder(0.014, 0.014, 0.08, 8), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), o + bs * Vector3(0.63, 0.79, f * 0.60)), Color(0.35, 0.03, 0.02))
		# 电柜门、铰链、散热槽、铭牌
		_part("metal", o, bs, Vector3(-1.16, 1.10, f * 0.555), Vector3(0.70, 1.20, 0.03), g * Color(1.12, 1.12, 1.12), 0.012)
		_part("paint", o, bs, Vector3(-0.88, 1.12, f * 0.578), Vector3(0.03, 0.16, 0.02), Color(0.03, 0.03, 0.03), 0.006)
		for i in 6:
			_part("paint", o, bs, Vector3(-1.20, 0.66 + i * 0.05, f * 0.572), Vector3(0.40, 0.018, 0.008), Color(0.015, 0.016, 0.016))
		_part("paint", o, bs, Vector3(-1.16, 1.52, f * 0.572), Vector3(0.26, 0.10, 0.006), Color(0.45, 0.42, 0.34))
		# 操作面板：屏、按钮、急停
		_part("metal", o, bs, Vector3(-1.12, 2.06, f * 0.575), Vector3(0.62, 0.50, 0.08), dark, 0.02)
		_part("led", o, bs, Vector3(-1.22, 2.13, f * 0.618), Vector3(0.32, 0.22, 0.006), Color(0.05, 0.17, 0.16))
		for i in 8:
			_part("paint", o, bs, Vector3(-1.34 + (i % 4) * 0.08, 1.93 - (i / 4) * 0.06, f * 0.62), Vector3(0.035, 0.03, 0.012), [Color(0.4, 0.4, 0.38), Color(0.05, 0.25, 0.08), Color(0.45, 0.30, 0.02)][i % 3], 0.004)
		_batch.add("paint", MeshKit.cylinder(0.032, 0.026, 0.035, 12), Transform3D(bs * Basis(Vector3.RIGHT, f * PI / 2), o + bs * Vector3(-0.90, 1.93, f * 0.628)), Color(0.55, 0.02, 0.01))
		_part("paint", o, bs, Vector3(0.4, 0.13, f * 0.652), Vector3(1.6, 0.07, 0.004), HAZARD)
		# 底座螺栓
		for bx: float in [-1.6, 0.0, 1.6]:
			_batch.add("metal", MeshKit.cylinder(0.026, 0.026, 0.03, 6), Transform3D(bs, o + bs * Vector3(bx, 0.19, f * 0.59)), steel)
	# 冷却管与三色灯
	_batch.add("paint", MeshKit.cylinder(0.014, 0.014, 0.52, 8), Transform3D(bs * Basis(Vector3.BACK, 0.35), o + bs * Vector3(0.10, 1.42, 0.16)), Color(0.55, 0.28, 0.03))
	_batch.add("paint", MeshKit.cylinder(0.012, 0.012, 0.20, 8), Transform3D(bs, o + bs * Vector3(-1.45, 2.66, 0.4)), Color(0.05, 0.05, 0.05))
	for i in 3:
		_batch.add("led", MeshKit.cylinder(0.034, 0.034, 0.055, 12), Transform3D(bs, o + bs * Vector3(-1.45, 2.78 + i * 0.06, 0.4)), [Color(0.03, 0.6, 0.12), Color(0.16, 0.10, 0.01), Color(0.14, 0.01, 0.01)][i])
	_batch.lod = MeshKit.Batch.SOLID


## 龙门吊：跨在 A 包点上方，前臂伸到货轮上空
func _gantry() -> void:
	var y := 15.0
	var xs := [61.0, 76.7]
	var zs := [9.4, 22.6]
	var red := CRANE_RED
	for x: float in xs:
		for z: float in zs:
			_prop_col("metal", Vector3(x, 0.55, z), Vector3(0.95, 1.1, 2.6))
			_col_box(_body("metal"), Vector3(x, 6.0, z), Vector3(0.8, 10.0, 0.8))
			_batch.box("metal", Vector3(x, 0.72, z), Vector3(0.9, 0.62, 2.5), red, 0.06)
			_batch.box("metal", Vector3(x, y * 0.5 + 0.5, z), Vector3(0.74, y - 1.0, 0.74), red, 0.04)
			_batch.box("metal", Vector3(x, 1.6, z), Vector3(1.0, 0.8, 1.0), red, 0.08)
			for k: float in [-0.8, 0.8]:
				_batch.add("metal", MeshKit.cylinder(0.28, 0.28, 0.3, 16), Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(x, 0.3, z + k)), DARK)
			for h: float in [-1.0, 1.0]:
				_batch.box("hazard", Vector3(x, 0.72, z + h * 1.255), Vector3(0.86, 0.5, 0.02), HAZARD)
			_batch.lod = MeshKit.Batch.DETAIL
			for k in 22:
				_batch.box("metal", Vector3(x - 0.45, 2.4 + k * 0.42, z), Vector3(0.04, 0.035, 0.4), YELLOW)
			_batch.lod = MeshKit.Batch.SOLID
		# 门腿联系梁与斜撑
		_batch.box("metal", Vector3(x, 9.6, 16.0), Vector3(0.6, 0.8, 13.2), red, 0.03)
		_batch.box("metal", Vector3(x, y, 16.0), Vector3(0.8, 1.0, 14.0), red, 0.03)
		_strut("metal", Vector3(x, 9.8, zs[0]), Vector3(x, y - 0.3, 16.0), 0.16, red)
		_strut("metal", Vector3(x, 9.8, zs[1]), Vector3(x, y - 0.3, 16.0), 0.16, red)
	for z: float in [13.2, 18.8]:
		_batch.box("metal", Vector3(80.0, y + 1.0, z), Vector3(50.0, 1.3, 0.6), red, 0.03)
		_batch.box("metal", Vector3(80.0, y + 2.3, z), Vector3(50.0, 0.05, 0.05), YELLOW)
		_batch.lod = MeshKit.Batch.DETAIL
		for k in 25:
			_batch.box("metal", Vector3(56.0 + k * 2.0, y + 1.98, z), Vector3(0.05, 0.65, 0.05), YELLOW)
		_batch.lod = MeshKit.Batch.SOLID
		_strut("metal", Vector3(76.7, y + 11.0, 16.0), Vector3(101.0, y + 1.7, z), 0.09, STEEL)
		_strut("metal", Vector3(76.7, y + 11.0, 16.0), Vector3(58.0, y + 1.7, z), 0.09, STEEL)
		_strut("metal", Vector3(76.7, y + 1.5, z), Vector3(76.7, y + 11.0, 16.0), 0.24, red)
	for x: float in [56.0, 104.0]:
		_batch.box("metal", Vector3(x, y + 1.0, 16.0), Vector3(0.6, 1.1, 6.2), red, 0.03)
	_batch.box("shed", Vector3(63.5, y + 3.1, 16.0), Vector3(7.0, 2.8, 4.6), Color(0.50, 0.53, 0.53, 0.5))
	# 小车、吊具与吊在船舱上空的箱子
	_batch.box("metal", Vector3(88.0, y + 0.2, 16.0), Vector3(3.0, 0.7, 5.0), DARK, 0.04)
	_batch.box("paint", Vector3(85.0, y - 1.3, 14.6), Vector3(1.6, 1.8, 1.8), Color(0.42, 0.46, 0.47), 0.05)
	_batch.box("paint", Vector3(84.18, y - 1.4, 14.6), Vector3(0.04, 1.1, 1.5), Color(0.05, 0.08, 0.10))
	for a: float in [-1.0, 1.0]:
		for b: float in [-1.0, 1.0]:
			_strut("metal", Vector3(88.0 + a * 0.9, y, 16.0 + b * 1.9), Vector3(88.0 + a * 0.9, 12.3, 16.0 + b * 1.9), 0.03, DARK)
	_batch.box("metal", Vector3(88.0, 12.2, 16.0), Vector3(2.4, 0.3, 6.0), YELLOW, 0.03)
	_box_unit(Vector3(88.0, 9.6, 16.0), PI / 2, Vector3(6.0, 2.46, 2.4), Color(0.55, 0.21, 0.05, 0.6))
	for z: float in [12.6, 19.4]:
		_batch.box("glow", Vector3(68.0, y + 0.2, z), Vector3(0.6, 0.12, 0.4), Color(1.0, 0.84, 0.62))
	_omni(Vector3(68.0, 9.0, 13.0), 3.6, 17.0)


func _wood_box(x: float, z: float, s: float, yaw := 0.0, lift := 0.0) -> void:
	_crate(x, z, s, yaw, lift, [Color(0.36, 0.28, 0.18), Color(0.30, 0.24, 0.16), Color(0.23, 0.27, 0.22)][int(x * 3.0 + z) % 3])


func _build_props() -> void:
	_gantry()
	# ── A 包点 ──
	_cargo(32.6, 11.2, 0.0, 0)
	_wood_box(34.5, 11.6, 1.2, 0.1)
	_wood_box(34.6, 6.9, 1.3, 0.0)
	_wood_box(34.65, 7.65, 1.2, 0.22)
	_wood_box(34.6, 6.9, 1.1, 0.3, 1.3)
	_pallets(32.2, 7.0, 5, 0.1, true)
	_pallets(32.2, 8.0, 2, -0.15, true)
	_forklift(36.0, 11.8, 0.7)
	_cargo(37.0, 7.2, PI / 2, 1)
	_jersey(29.9, 10.2, PI / 2, true)
	_barrel(29.45, 11.9, Color(0.08, 0.20, 0.32, 0.8))
	_barrel(29.45, 12.4, Color(0.42, 0.12, 0.06, 0.8))
	_wood_box(30.7, 3.7, 1.2, 0.05)
	_mast(29.4, 3.4, 8.5, Vector3(66, 0, 14), 3.4)
	# ── 码头 ──
	_pallets(33.5, 14.0, 4, 0.0, true)
	_wood_box(38.35, 19.7, 1.2, 0.0)
	_jersey(36.2, 19.6, 0.15, true)
	_cargo(34.55, 26.65, 0.0, 2)
	_reel(37.6, 25.0, 0.3)
	_reel(37.8, 26.0, 1.2)
	_forklift(36.6, 29.0, -2.2)
	_pallets(33.7, 30.4, 6, 0.1, true)
	_pallets(33.7, 31.2, 3, 0.0)
	_cargo(37.4, 33.4, PI / 2, 4)
	_jersey(33.8, 34.4, 0.0, true)
	_barrel(33.35, 24.4, Color(0.42, 0.12, 0.06, 0.8))
	_mast(33.4, 28.4, 9.0, Vector3(74, 0, 52))
	_mast(38.4, 20.4, 9.0, Vector3(70, 0, 38), 3.0)
	for i in 7:
		_bollard(Vector3(77.35, 0, 6.0 + i * 12.0))
	# ── 中路 ──
	_boxcar(20.3, 23.5, Color(0.30, 0.13, 0.085, 0.9))
	_wood_box(19.6, 16.6, 1.3, 0.05)
	_wood_box(19.55, 17.35, 1.1, 0.4)
	_pallets(21.3, 13.3, 5, 0.1, true)
	_wood_box(19.5, 12.0, 1.3, 0.0)
	_wood_box(22.4, 16.9, 1.1, 0.15)
	_barrel(23.6, 12.4, Color(0.08, 0.20, 0.32, 0.8))
	_barrel(23.6, 12.9, Color(0.30, 0.31, 0.31, 0.8))
	_jersey(17.6, 9.3, 0.2, true)
	_reel(15.7, 27.2, 0.8)
	_cargo(15.68, 21.55, PI / 2, 6)
	_wood_box(17.6, 25.6, 1.3, 0.2)
	_pallets(22.3, 27.2, 6, 0.0, true)
	_mast(18.6, 27.6, 8.5, Vector3(36, 0, 44))
	_mast(23.6, 10.4, 8.0, Vector3(40, 0, 32), 2.6)
	# ── 堆场通道 ──
	_barrel(28.55, 24.5, Color(0.42, 0.12, 0.06, 0.8))
	_barrel(28.5, 25.0, Color(0.08, 0.20, 0.32, 0.8))
	_pallets(29.6, 21.6, 4, 0.0)
	_wood_box(27.5, 9.0, 1.0, 0.1)
	# ── B 仓库 ──
	_rack(4.1, 11.3, PI / 2, 2)
	_rack(10.9, 10.6, PI / 2, 1)
	_rack(7.4, 8.0, 0.0, 1)
	_wood_box(7.9, 11.3, 1.3, 0.0)
	_wood_box(7.9, 10.6, 1.2, 0.15)
	_wood_box(7.9, 11.3, 1.1, 0.3, 1.3)
	_pallets(6.2, 12.0, 6, 0.1, true)
	_forklift(10.9, 13.9, 1.7)
	_pallets(5.4, 14.5, 3, 0.0, true)
	_barrel(12.6, 6.4, Color(0.08, 0.20, 0.32, 0.8))
	_barrel(12.1, 6.4, Color(0.08, 0.20, 0.32, 0.8))
	_wood_box(2.5, 6.5, 0.9, 0.1)
	_jersey(9.7, 11.0, 0.0, true)
	# ── 后院与厂房 ──
	_wood_box(6.7, 17.6, 1.3, 0.05)
	_barrel(2.4, 19.5, Color(0.30, 0.31, 0.31, 0.8))
	_barrel(2.9, 19.6, Color(0.42, 0.12, 0.06, 0.8))
	_cargo(3.6, 17.62, 0.0, 5)
	_machine(8.6, 24.6, PI / 2)
	_machine(4.4, 27.6, 0.0)
	_machine(10.4, 28.0, PI / 2)
	_wood_box(3.0, 24.8, 1.3, 0.0)
	_wood_box(6.9, 29.9, 1.2, 0.2)
	_pallets(7.0, 22.9, 6, 0.0, true)
	_reel(12.2, 22.8, 0.3)
	_pallets(11.6, 26.6, 4, 0.0, true)
	# ── 西巷、T 出生点 ──
	_wood_box(11.5, 33.0, 1.2, 0.0)
	_barrel(9.4, 37.4, Color(0.30, 0.31, 0.31, 0.8))
	_truck(26.6, 38.9, PI / 2, Color(0.10, 0.22, 0.30))
	_truck(15.9, 35.2, 0.0, Color(0.40, 0.42, 0.42))
	_cargo(23.6, 34.62, 0.0, 3)
	_open_cargo(30.4, 36.4, 0.0, 2)
	_mast(20.4, 34.5, 9.0, Vector3(42, 0, 76))
	# ── CT 出生点 ──
	_truck(24.9, 6.6, 0.0, Color(0.07, 0.16, 0.28))
	_jersey(21.9, 7.3, 0.0, true)
	_jersey(15.4, 7.2, PI / 2, true)
	_wood_box(14.7, 2.6, 1.2, 0.0)
	_mast(20.6, 7.5, 8.5, Vector3(40, 0, 6))
	_rails(40.6, 20.0, 55.9)


func _build_dressing() -> void:
	# 岸壁：压顶、黄线、橡胶护舷、缆绳
	var L := gh * CELL
	_batch.box("plaster", Vector3(EDGE_X - 0.35, 0.02, L * 0.5), Vector3(0.7, 0.05, L), CONCRETE * Color(1.1, 1.1, 1.1), 0.0)
	_col_box(_stone_body, Vector3(EDGE_X - 0.12, 0.12, L * 0.5), Vector3(0.24, 0.24, L))
	_batch.box("hazard", Vector3(EDGE_X - 0.12, 0.12, L * 0.5), Vector3(0.24, 0.24, L), HAZARD, 0.02)
	for i in 14:
		var z := 3.0 + i * 6.0
		for k in 2:
			_model("tyre", Transform3D(Basis(Vector3.UP, PI / 2).scaled_local(Vector3(1.7, 1.7, 2.4)), Vector3(EDGE_X + 0.2, -0.45 - k * 0.55, z + (k - 0.5) * 0.9)), Color(1, 1, 1, 0), true)
	for z: float in [18.0, 30.0, 54.0]:
		_wire(Vector3(77.35, 0.5, z), Vector3(82.4, 5.4, z + (6.0 if z > 20.0 else -9.0)), false)
	for z: float in [4.0, 42.0]:
		for k in 8:
			_batch.box("metal", Vector3(EDGE_X + 0.06, -0.1 - k * 0.3, z), Vector3(0.04, 0.04, 0.5), YELLOW)
	# 地面交通标线（非可走区不画）
	for i in 11:
		_mark(Vector3(70.0, 0, 48.0 + i * 2.4), Vector2(0.14, 1.3), Color(0.55, 0.56, 0.53))
	for i in 9:
		_mark(Vector3(34.0 + i * 2.0, 0, 70.4), Vector2(0.14, 3.6), Color(0.55, 0.56, 0.53))
	for i in 5:
		_mark(Vector3(29.6 + i * 0.9, 0, 15.4), Vector2(0.45, 1.8), Color(0.55, 0.56, 0.53))
	# 站台边缘黄线
	_batch.box("paint", Vector3(44.22, 1.112, 30.0), Vector3(0.24, 0.012, 12.0), HAZARD)
	# 电线与串灯，横跨中路和后院
	_wire(Vector3(38.0, 5.8, 22.0), Vector3(48.0, 5.6, 25.0), true)
	_wire(Vector3(30.0, 5.4, 43.0), Vector3(46.0, 5.0, 41.0), true)
	_wire(Vector3(4.0, 5.6, 37.0), Vector3(20.0, 5.4, 36.4), true)
	_omni(Vector3(12.0, 3.8, 37.0), 1.8, 10.0)
	_omni(Vector3(20.6, 3.8, 66.0), 2.0, 11.0)
	_omni(Vector3(52.8, 4.0, 19.0), 2.0, 11.0)
	_omni(Vector3(56.0, 4.2, 45.0), 2.0, 11.0)
	_omni(Vector3(22.0, 4.2, 8.0), 2.0, 10.0)
	_omni(Vector3(31.6, 4.0, 28.0), 1.8, 9.0)


func _mark(p: Vector3, s: Vector2, col: Color) -> void:
	if is_floor(int(p.x / CELL), int(p.z / CELL)) and floor_height(p) < 0.01:
		_batch.box("paint", p + Vector3(0, 0.004, 0), Vector3(s.x, 0.008, s.y), col)


# ───────────────────────── 外景 ─────────────────────────

func _build_outside() -> void:
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(420, 640)
	sea.mesh = pm
	sea.material_override = _water_mat
	sea.position = Vector3(EDGE_X + 210.0, SEA_Y, 40)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)
	_batch.lod = MeshKit.Batch.FAR
	# 岸线外的陆地：绕地图四周铺开
	var L := gh * CELL
	_batch.box("plaster", Vector3(EDGE_X - 1.0, -2.5, 40), Vector3(1.96, 4.96, 300), CONCRETE * Color(0.6, 0.6, 0.6))
	for r: Rect2 in [Rect2(-150, -160, 226, 160), Rect2(-150, L, 226, 160), Rect2(-150, 0, 150, L)]:
		_batch.box("ground", Vector3(r.get_center().x, -0.3, r.get_center().y), Vector3(r.size.x, 0.56, r.size.y), Color(ASPHALT, 0.0))
	_ship()
	# 邻近泊位的岸吊剪影
	for z: float in [-46.0, -78.0, 122.0, 160.0]:
		var c := Color(0.16, 0.21, 0.25, 0.0) if z < 0 else Color(0.30, 0.16, 0.13, 0.0)
		for x: float in [60.0, 75.0]:
			for k: float in [-7.0, 7.0]:
				_batch.box("metal", Vector3(x, 12, z + k), Vector3(1.1, 24, 1.1), c)
			_batch.box("metal", Vector3(x, 24, z), Vector3(1.2, 1.4, 15), c)
		_batch.box("metal", Vector3(76, 26, z), Vector3(62, 1.6, 3.0), c)
		_batch.box("metal", Vector3(75, 34, z), Vector3(1.0, 16, 1.0), c)
		_strut("metal", Vector3(75, 42, z), Vector3(106, 27, z), 0.2, c)
		_strut("metal", Vector3(75, 42, z), Vector3(48, 27, z), 0.2, c)
	# 仓库群、筒仓、烟囱
	for i in 26:
		var a := i * 0.41 + 0.2
		var south := i % 2 == 0
		var x := -60.0 + (i / 2) * 9.5
		var z := (L + 22.0 + 14.0 * absf(sin(a * 5.0))) if south else (-24.0 - 16.0 * absf(sin(a * 3.0)))
		var h := 8.0 + 7.0 * absf(sin(a * 7.0))
		_batch.box(["shed", "brick", "shed"][i % 3], Vector3(x, h * 0.5, z), Vector3(9.0 + 5.0 * absf(cos(a)), h, 14.0), [Color(0.24, 0.31, 0.35, 0.5), Color(0.32, 0.16, 0.12, 0.5), Color(0.33, 0.35, 0.35, 0.5)][i % 3])
	for i in 9:
		var z := -20.0 + i * 15.0
		var h := 9.0 + 6.0 * absf(sin(i * 2.3))
		_batch.box(["brick", "shed"][i % 2], Vector3(-22.0 - 9.0 * absf(sin(i * 1.7)), h * 0.5, z), Vector3(14.0, h, 13.0), [Color(0.32, 0.16, 0.12, 0.5), Color(0.24, 0.31, 0.35, 0.5)][i % 2])
	for i in 5:
		_batch.add("plaster", MeshKit.cylinder(4.2, 4.2, 26.0, 20), Transform3D(Basis.IDENTITY, Vector3(-52.0, 13.0, 0.0 + i * 8.8)), Color(0.45, 0.47, 0.47, 0.6))
	_batch.box("plaster", Vector3(-52.0, 27.6, 17.6), Vector3(6.0, 3.6, 44.0), Color(0.36, 0.38, 0.38, 0.5))
	for p: Vector2 in [Vector2(-34, 74), Vector2(12, 128)]:
		_batch.add("brick", MeshKit.cylinder(1.3, 2.2, 38.0, 16), Transform3D(Basis.IDENTITY, Vector3(p.x, 19.0, p.y)), Color(0.36, 0.16, 0.11, 0.4))
		_batch.add("paint", MeshKit.cylinder(1.45, 1.5, 2.4, 16), Transform3D(Basis.IDENTITY, Vector3(p.x, 34.0, p.y)), Color(0.55, 0.55, 0.52))
	# 防波堤与灯塔
	_batch.box("plaster", Vector3(180, -1.0, 118), Vector3(150, 2.6, 6), Color(0.26, 0.27, 0.27, 0.5))
	_batch.add("paint", MeshKit.cylinder(1.5, 2.3, 15.0, 16), Transform3D(Basis.IDENTITY, Vector3(112, 7.5, 118)), Color(0.62, 0.63, 0.61))
	_batch.add("paint", MeshKit.cylinder(1.85, 2.0, 3.2, 16), Transform3D(Basis.IDENTITY, Vector3(112, 7.0, 118)), Color(0.52, 0.09, 0.06))
	_batch.add("glow", MeshKit.cylinder(0.9, 0.9, 1.6, 12), Transform3D(Basis.IDENTITY, Vector3(112, 15.9, 118)), Color(1.0, 0.9, 0.7))
	_batch.add("paint", MeshKit.cylinder(0.1, 1.4, 1.4, 12), Transform3D(Basis.IDENTITY, Vector3(112, 17.4, 118)), Color(0.52, 0.09, 0.06))
	_batch.lod = MeshKit.Batch.SOLID


## 靠泊的散货集装箱船：船头朝北，尾楼在南
func _ship() -> void:
	var hull := Color(0.045, 0.085, 0.14, 0.7)
	var x0 := 81.6
	var x1 := 97.6
	var xc := (x0 + x1) * 0.5
	var zs := -12.0
	var ze := 62.0
	var top := 5.2
	_col_box(_body("metal"), Vector3(xc, 1.5, 25.0), Vector3(x1 - x0, 9.0, 74.0))
	_batch.box("metal", Vector3(xc, 2.35, (zs + ze) * 0.5), Vector3(x1 - x0, 5.7, ze - zs), hull)
	_batch.box("metal", Vector3(xc, -1.0, (zs + ze) * 0.5), Vector3(x1 - x0 + 0.06, 1.1, ze - zs), Color(0.34, 0.07, 0.05, 0.8))
	_batch.box("paint", Vector3(xc, top - 0.55, (zs + ze) * 0.5), Vector3(x1 - x0 + 0.04, 0.16, ze - zs), Color(0.6, 0.62, 0.6))
	# 船艏
	var bow := func(y0: float, y1: float, reach0: float, reach1: float, col: Color) -> void:
		var a := [Vector3(x0, y0, zs), Vector3(x1, y0, zs), Vector3(xc, y0, zs - reach0)]
		var b := [Vector3(x0, y1, zs), Vector3(x1, y1, zs), Vector3(xc, y1, zs - reach1)]
		_batch.add("metal", MeshKit.convex([PackedVector3Array(b), PackedVector3Array([a[0], a[2], b[2], b[0]]), PackedVector3Array([a[1], a[2], b[2], b[1]])], Vector3(xc, (y0 + y1) * 0.5, zs - 2)), Transform3D.IDENTITY, col)
	bow.call(-1.6, 6.6, 11.0, 16.0, hull)
	# 舷墙与栏杆
	for x: float in [x0 + 0.1, x1 - 0.1]:
		_batch.box("metal", Vector3(x, top + 1.0, 25), Vector3(0.05, 0.06, 74), Color(0.6, 0.62, 0.6, 0.2))
		_batch.box("metal", Vector3(x, top + 0.5, 25), Vector3(0.04, 0.04, 74), Color(0.6, 0.62, 0.6, 0.2))
		for k in 37:
			_batch.box("metal", Vector3(x, top + 0.5, -11.0 + k * 2.0), Vector3(0.05, 1.0, 0.05), Color(0.6, 0.62, 0.6, 0.2))
	# 甲板箱
	for i in 6:
		var z := -5.0 + i * 7.6
		if i == 3:
			continue
		for j in 6:
			for y in 1 + (i * 5 + j * 3) % 3:
				_batch.box("corr", Vector3(x0 + 1.9 + j * 2.5, top + 0.4 + y * 2.5 + 1.25, z), Vector3(2.38, 2.42, 6.8), _box_color())
	# 尾楼
	var white := Color(0.50, 0.53, 0.52, 0.9)
	_batch.box("metal", Vector3(xc, top + 4.5, 50.0), Vector3(14.0, 9.0, 9.0), white)
	_batch.box("metal", Vector3(xc, top + 10.4, 49.4), Vector3(17.4, 2.8, 7.0), white)
	_batch.box("glass", Vector3(xc, top + 10.7, 49.4), Vector3(17.5, 1.0, 7.1), Color(0.05, 0.08, 0.10, 0.0))
	for y in 3:
		_batch.box("metal", Vector3(xc, top + 0.3 + y * 2.7 + 2.7, 50.0), Vector3(14.5, 0.10, 9.5), Color(0.42, 0.45, 0.45, 0.4))
		for k in 6:
			_batch.box("glass", Vector3(xc - 6.0 + k * 2.4, top + 1.8 + y * 2.7, 54.52), Vector3(0.9, 0.8, 0.05), Color(0.05, 0.08, 0.10, 1.0 if (y + k) % 4 == 1 else 0.0))
		for x: float in [xc - 7.2, xc + 7.2]:
			_batch.box("metal", Vector3(x, top + 4.0 + y * 2.7, 50.0), Vector3(0.04, 0.04, 9.4), white)
			_batch.box("metal", Vector3(x, top + 3.5 + y * 2.7, 50.0), Vector3(0.03, 0.03, 9.4), white)
	# 救生艇与外梯
	for x: float in [xc - 7.9, xc + 7.9]:
		_batch.box("paint", Vector3(x, top + 5.4, 52.0), Vector3(1.3, 1.2, 4.0), Color(0.62, 0.22, 0.04), 0.35)
		for z: float in [50.4, 53.6]:
			_batch.box("metal", Vector3(x * 0.96 + xc * 0.04, top + 6.4, z), Vector3(1.6, 0.12, 0.12), white)
	for y in 3:
		_strut("metal", Vector3(xc - 3.0, top + 0.3 + y * 2.7, 54.9), Vector3(xc + 1.0, top + 3.0 + y * 2.7, 54.9), 0.07, Color(0.35, 0.37, 0.37, 0.4))
	for y in 3:
		for k in 5:
			_batch.box("glow" if (y * 3 + k) % 4 == 0 else "paint", Vector3(xc - 7.02, top + 1.8 + y * 2.7, 46.6 + k * 1.7), Vector3(0.05, 0.8, 0.8), Color(0.5, 0.34, 0.18) if (y * 3 + k) % 4 == 0 else Color(0.05, 0.08, 0.10))
			_batch.box("paint", Vector3(xc - 6.0 + k * 3.0, top + 1.8 + y * 2.7, 45.48), Vector3(1.0, 0.8, 0.05), Color(0.05, 0.08, 0.10))
	_batch.box("paint", Vector3(xc, top + 14.0, 53.0), Vector3(4.0, 5.0, 3.4), Color(0.55, 0.21, 0.05))
	_batch.box("paint", Vector3(xc, top + 15.0, 53.0), Vector3(4.06, 1.0, 3.46), Color(0.06, 0.07, 0.08))
	_strut("metal", Vector3(xc, top + 11.8, 48.0), Vector3(xc, top + 20.0, 48.0), 0.14, white)
	_batch.box("metal", Vector3(xc, top + 17.0, 48.0), Vector3(3.4, 0.12, 0.3), white)
	_strut("metal", Vector3(xc, top, -10.0), Vector3(xc, top + 9.0, -10.0), 0.16, white)
