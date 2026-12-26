extends "res://scripts/maps/frost.gd"
## 由种子生成的雪岭镇子。布局来自 TownPlan；木屋、积雪、岩壁、冷杉沿用霜岭镇，木色与窗板按种子搭配。

## 和 Towns.LOOKS.snow.suits 的名字一一对应。walls 木墙，shuts 窗板，lime 灰墙颜色，lime_k 灰墙占几成，
## cliffs 几面靠着岩壁，top 地标尖顶的颜色
const SUITS := [
	{walls = WALLS, shuts = SHUTS, lime = LIME, lime_k = 0.25, cliffs = 2, top = Color(0.13, 0.25, 0.22, 0.25)},
	{walls = [Color(0.18, 0.115, 0.07, 0.4), Color(0.14, 0.09, 0.06, 0.4)], shuts = [Color(0.05, 0.17, 0.10), Color(0.06, 0.20, 0.13)], lime = Color(0.74, 0.71, 0.66, 0.3), lime_k = 1.0, cliffs = 1, top = Color(0.30, 0.06, 0.045, 0.2)},
	{walls = [Color(0.36, 0.062, 0.042, 0.25), Color(0.31, 0.05, 0.036, 0.4), Color(0.40, 0.085, 0.05, 0.3)], shuts = [Color(0.62, 0.60, 0.55), Color(0.05, 0.06, 0.07)], lime = LIME, lime_k = 0.0, cliffs = 1, top = Color(0.05, 0.055, 0.06, 0.3)},
	{walls = [Color(0.10, 0.20, 0.30, 0.3), Color(0.50, 0.31, 0.075, 0.3), Color(0.33, 0.07, 0.05, 0.3), Color(0.11, 0.25, 0.17, 0.3), Color(0.42, 0.40, 0.37, 0.3)], shuts = [Color(0.62, 0.60, 0.55), Color(0.07, 0.10, 0.14)], lime = LIME, lime_k = 0.12, cliffs = 0, top = Color(0.07, 0.16, 0.28, 0.2)},
	{walls = [Color(0.21, 0.20, 0.19, 0.6), Color(0.26, 0.245, 0.225, 0.6), Color(0.17, 0.165, 0.16, 0.6)], shuts = [Color(0.07, 0.12, 0.19), Color(0.10, 0.09, 0.08)], lime = Color(0.34, 0.33, 0.31, 0.6), lime_k = 0.55, cliffs = 3, top = Color(0.10, 0.11, 0.13, 0.3)},
	{walls = [Color(0.46, 0.29, 0.14, 0.2), Color(0.52, 0.35, 0.18, 0.2), Color(0.40, 0.24, 0.11, 0.2)], shuts = [Color(0.27, 0.055, 0.04), Color(0.07, 0.16, 0.11)], lime = LIME, lime_k = 0.12, cliffs = 1, top = Color(0.32, 0.17, 0.07, 0.3)},
]
const HALL_TOP := 5.2         # 能进的屋子，楼上还有一层

var _suit: Dictionary
var _time := ""


func _init(id: String) -> void:
	super()
	plan = TownPlan.new()
	plan.build(Towns.seed_of(id))
	map_id = id
	Towns.fit(self, plan)
	var s := Towns.seed_of(id)
	build_seed = s * 31 + 5
	outside_seed = s * 17 + 211
	_suit = SUITS[Towns.suit_of(id)]
	_time = Towns.time_of(id)
	walls = _suit.walls
	shuts = _suit.shuts
	lime_col = _suit.lime
	lime_k = _suit.lime_k
	plasters = [STONE_G]
	cap_col = STONE_G * 1.4
	sun_az = build_seed % 24 * TAU / 24
	zones = []
	for i: int in _suit.cliffs:
		zones.append([[ROCK, 0, 0, gw, 2], [ROCK, gw - 2, 0, 2, gh], [ROCK, 0, gh - 2, gw, 2], [ROCK, 0, 0, 2, gh]][(s + i) % 4])
	rooms = []
	for r: Array in carve:
		if r[4]:
			var use := "way"
			for h: Array in plan.halls:
				if h[0] == r[0] and h[1] == r[1]:
					use = "hall"
			for d: Array in plan.doors:
				if d[0] == r[0] and d[1] == r[1]:
					use = "door"
			rooms.append([r[0], r[1], r[2], r[3], DOOR_Y, use])
	breach_look = ["drystone", Color(0.34, 0.27, 0.21)]
	gi_ready = false
	gi_floor = 0.05
	gi_ground = Color(0.66, 0.70, 0.76)
	gi_paved = Color(0.52, 0.54, 0.57)
	gi_top = Color(0.70, 0.74, 0.80, 1.0)
	gi_flat = Color(0.46, 0.52, 0.64)


func menu_orbit() -> Dictionary:
	return {center = site_center(0) + Vector3.UP * 4.0, radius = 8.0, height = 2.4}


func _build_light() -> void:
	super._build_light()
	Daylight.apply(self, "snow", _time, sun_az)
	for t in find_children("Fir_*", "MultiMeshInstance3D", false, false):       # 林子的远处颜色跟着时辰走
		var m: ShaderMaterial = (t as MultiMeshInstance3D).material_override
		for k: Array in [["haze_col", "haze_col"], ["haze_k", "haze_k"], ["sky_col", "far_sky"]]:
			m.set_shader_parameter(k[0], _far_mat.get_shader_parameter(k[1]))


# ───────────────────────── 房屋 ─────────────────────────

func _big_roofs() -> void:
	if plan.tower:
		var t: Array = plan.tower
		var o := Vector3(t[0] + t[2] * 0.5, 0, t[1] + t[3] * 0.5) * CELL
		Landmarks.build(self, Towns.mark_of(map_id), o, t[2] * CELL, "lime", lime_col if lime_k > 0.0 else LIME, STONE_G * 1.4, _suit.top)


## 过道顶上是小木廊；屋子和屋门上面还有一层楼
func _roof(r: Array, lid: Callable) -> void:
	if r[5] == "way":
		super._roof(r.slice(0, 5), lid)
		return
	var y: float = r[4]
	var size := Vector3(r[2] * CELL, HALL_TOP - y, r[3] * CELL)
	var c := Vector3(r[0] + r[2] * 0.5, 0, r[1] + r[3] * 0.5) * CELL
	var tint: Color = walls[(r[0] + r[1]) % walls.size()]
	_col_box(_body("wood"), c + Vector3.UP * (HALL_TOP + y) * 0.5, size)
	lid.call(r[0], r[1], r[2], r[3], HALL_TOP)
	_batch.box("boards", c + Vector3.UP * (HALL_TOP + y) * 0.5, size + Vector3(0.04, 0, 0.04), tint)
	_batch.box("boards", c + Vector3.UP * (y - 0.02), Vector3(size.x, 0.05, size.z), TIMBER)
	gi_lids.append([r[0], r[1], r[2], r[3], y, HALL_TOP])
	if r[5] == "door":
		_pillow(Transform3D(Basis.IDENTITY, c + Vector3.UP * HALL_TOP), size.x + 0.3, size.z + 0.3, 0.3)
	else:
		_gable(c.x, c.z, size.x, size.z, HALL_TOP, tint)
		var ax := size.x > size.z
		var n := int(maxf(size.x, size.z) / 1.6)
		for i in n:                              # 天花板的梁
			var t := (i + 0.5) / n - 0.5
			_batch.box("wood", c + Vector3(t * size.x if ax else 0.0, y - 0.10, 0.0 if ax else t * size.z), Vector3(0.18, 0.2, size.z) if ax else Vector3(size.x, 0.2, 0.18), BEAM * 1.25, 0.02)
	for side in 4:                               # 朝街的一面
		var d: Vector2i = SIDE_DIR[side]
		var bs := Basis(Vector3.UP, SIDE_YAW[side])
		var n: int = r[2] if d.x == 0 else r[3]
		var half := (size.z if d.x == 0 else size.x) * 0.5
		for i in n:
			var q := c + bs.x * (i + 0.5 - n * 0.5) * CELL + bs.z * half
			var o := q + bs.z * 0.5
			var x := int(o.x / CELL)
			var z := int(o.z / CELL)
			if not is_floor(x, z) or is_roofed(x, z):
				continue
			_part("wood", q, bs, Vector3(0, y + 0.06, 0.05), Vector3(CELL, 0.26, 0.2), BEAM * 1.35, 0.02)
			if r[5] == "door":                   # 门框和门头灯
				for sx: float in [-1.0, 1.0]:
					_part("wood", q, bs, Vector3(sx * 0.9, y * 0.5, 0.02), Vector3(0.2, y, 0.24), BEAM * 1.35, 0.015)
				_wall_lantern(q + bs * Vector3(1.05, 2.1, 0.0), bs)
			elif i % 2 == 0:
				_pane_window(q + Vector3.UP * 4.25 + bs.z * 0.02, bs, 0.86, 0.95, true, shuts[i % shuts.size()])


## 屋里的墙板盖住外墙的颜色
func _face_inside(p: Vector3, bs: Basis, len: float, ry: float) -> void:
	super._face_inside(p + bs.z * 0.05, bs, len, ry)


## 大白天窗里不点灯
func _pane_window(o: Vector3, bs: Basis, w: float, h: float, lit: bool, shut: Color, shutters := true) -> void:
	super._pane_window(o, bs, w, h, lit and _time != "noon", shut, shutters)


func _build_heights() -> void:
	super._build_heights()
	TownKit.steps(self, STONE_G * 1.5)
	TownKit.lofts(self, func(q: Vector3, bs: Basis, _tint: Color, high: float, what: int, k: int) -> void:
		_part("boards", q, bs, Vector3(0, high * 0.5, 0.0), Vector3(CELL, high, 0.04), walls[k % walls.size()])
		_part("plaster", q, bs, Vector3(0, 0.35, 0.02), Vector3(CELL, 0.7, 0.08), STONE_G)
		_part("boards", q, bs, Vector3(0, high + 0.2, 0.1), Vector3(CELL, 0.44, 0.16), TIMBER * 1.3)
		_part("wood", q, bs, Vector3(0, high + 0.43, 0.1), Vector3(CELL, 0.1, 0.24), BEAM * 1.5, 0.01)
		_pillow(Transform3D(bs, q + bs * Vector3(0, high + 0.47, 0.1)), CELL, 0.30, 0.10, [false, false, true, true], 0.7)
		if what == 1:
			_plank_door(q, bs, shuts[k % shuts.size()])
		elif what == 2:
			_pane_window(q + Vector3(0, 1.5, 0.02), bs, 0.8, 0.9, k % 2 == 0, shuts[k % shuts.size()]))


func _build_lintels() -> void:
	super._build_lintels()
	for r: Array in lintels:
		_pillow(Transform3D(Basis.IDENTITY, Vector3(r[0] + r[2] * 0.5, 0, r[1] + r[3] * 0.5) * CELL + Vector3.UP * (r[5] + 0.12)), r[2] * CELL + 0.2, r[3] * CELL + 0.2, 0.26)


# ───────────────────────── 掩体与摆设 ─────────────────────────

func _build_props() -> void:
	for c: Array in plan.covers:
		_thing(c[0], (c[1] + c[3] * 0.5) / CELL, (c[2] + c[4] * 0.5) / CELL, c[5] * PI / 2, c[6])


## 一件掩体或家具：中心在 (x, z) 格，正面朝 yaw，n 决定花样。占地和沙漠镇子的一样大
func _thing(k: String, x: float, z: float, yaw: float, n: int) -> void:
	var side := Basis(Vector3.UP, yaw).x / CELL
	var tilt := (n % 11 - 5) * 0.012
	match k:
		"crates":
			_box_wood(x - side.x * 0.66, z - side.z * 0.66, 1.3, yaw + tilt)
			if n % 5 == 0:
				_cask(x + side.x * 0.7, z + side.z * 0.7, 1.3)
			else:
				_box_wood(x + side.x * 0.66, z + side.z * 0.66, 1.2, yaw - tilt * 2)
				_box_wood(x - side.x * 0.5, z - side.z * 0.5, 1.1, yaw + 0.25, 1.3)
		"ruin":
			_firewood(x, z, yaw, 2.9, 2.0)
		"low":
			match n % 3:
				0: _parapet(x, z, yaw, 2.9)
				1: _bank(x, z, yaw, 3.0, 1.15)
				2: _firewood(x, z, yaw, 2.7, 1.2)
		"bags":
			_bank(x, z, yaw, 2.2, 1.1)
		"car":
			_truck(x, z, yaw, [Color(0.09, 0.16, 0.24), Color(0.33, 0.06, 0.04), Color(0.10, 0.20, 0.13), Color(0.42, 0.40, 0.36)][n % 4])
		"box":
			_logs(x, z, yaw, 5.2, 4, 0.28)
		"stall":
			_hut(x, z, yaw, [Color(0.42, 0.07, 0.05), Color(0.08, 0.22, 0.13), Color(0.10, 0.17, 0.32)][n % 3], n % 3)
		"barrel":
			_cask(x, z, 1.2)
		"tree":
			_prop_cyl("wood", _c(x, z) + Vector3(0, 2.0, 0), 0.2, 4.0)
			_fir(1, _c(x, z), 0.80 + n % 20 * 0.01, n, true)
		"well":
			if n % 2:
				_fountain(x, z)
			else:
				_xmas(x, z)
		"pile":
			match n % 3:
				0: _planks(x, z, yaw, 7, 2.6)
				1: _sleigh(x, z, yaw)
				2: _boulder(x, z, 1.35, yaw + PI / 2)
		"pots":
			if n % 2 and not is_roofed(int(x), int(z)):
				_lamp_post(x, z, yaw)
			else:
				_cask(x, z, 1.05)
		_:
			TownKit.furniture(self, k, x, z, yaw, n, shuts[n % shuts.size()])


func _build_dressing() -> void:
	var g := RandomNumberGenerator.new()
	g.seed = build_seed
	TownKit.overhead(self, g, func(a: Vector3, b: Vector3, _along: Vector3, wide: float) -> void:
		var down := Vector3(0, 0.45, 0)              # 房檐比沙漠的低
		if g.randf() < 0.6:
			_wire(a - down, b - down, true)
		elif wide <= 9.0:
			_flags(a - down, b - down, g.randi()))
	for h: Array in plan.halls:
		var c := Vector3((h[0] + h[2] * 0.5) * CELL, 0.012, (h[1] + h[3] * 0.5) * CELL)
		_rug(c, g.randf_range(-0.2, 0.2) + (PI / 2 if h[2] > h[3] else 0.0), true, g.randi() % 3)
		_pendant(c + Vector3.UP * (DOOR_Y - 0.62), 2.4, 8.5, false)
	_chimneys(12)
	_rock_firs(build_seed)


## 横跨街面的一串小三角旗
func _flags(a: Vector3, b: Vector3, n: int) -> void:
	_wire(a, b, false)
	_batch.lod = MeshKit.Batch.DETAIL
	var k := int(a.distance_to(b) / 0.42)
	var bs := Basis(Vector3.UP, atan2(a.z - b.z, b.x - a.x))
	var tri := MeshKit.convex([PackedVector3Array([Vector3(-0.15, 0, 0), Vector3(0.15, 0, 0), Vector3(0, -0.36, 0)])], Vector3.FORWARD)
	var back := MeshKit.convex([PackedVector3Array([Vector3(-0.15, 0, 0), Vector3(0.15, 0, 0), Vector3(0, -0.36, 0)])], Vector3.BACK)
	for i in range(1, k):
		var t := float(i) / k
		var p := a.lerp(b, t) - Vector3(0, a.distance_to(b) * 0.24 * t * (1.0 - t), 0)
		var col: Color = [Color(0.45, 0.06, 0.04), Color(0.66, 0.63, 0.56), Color(0.08, 0.20, 0.34), Color(0.52, 0.33, 0.06)][(i + n) % 4]
		_batch.add("cloth", tri, Transform3D(bs, p), col)
		_batch.add("cloth", back, Transform3D(bs, p), col)
	_batch.lod = MeshKit.Batch.SOLID


## 新镇子没有缆车
func _cableway(_ground: Callable) -> void:
	pass
