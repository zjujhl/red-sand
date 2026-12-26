extends GameMap
## 由种子生成的沙漠镇子。布局来自 TownPlan；材质、门窗、线脚、远景沿用赤砂小镇，墙色按种子搭配。

## 每座镇子一身打扮，和 Towns.LOOKS.sand.suits 的名字一一对应。
## walls 墙色，paint 门窗漆色，scans 墙面材质，look 剥落程度等，crown 屋顶花样，top 地标尖顶的颜色
const SUITS := [
	{walls = [Color(0.77, 0.65, 0.49), Color(0.82, 0.74, 0.60), Color(0.72, 0.56, 0.41), Color(0.85, 0.80, 0.71), Color(0.69, 0.49, 0.36)], paint = [Color(0.16, 0.38, 0.44), Color(0.20, 0.42, 0.34), Color(0.45, 0.20, 0.14)],
		look = {tint_k = 0.76, age_k = 0.95}, crown = "", top = Color(0.10, 0.34, 0.33, 0.2), ground = Color(0.66, 0.49, 0.32)},
	{walls = [Color(0.93, 0.92, 0.89), Color(0.90, 0.89, 0.86), Color(0.95, 0.94, 0.92)], paint = [Color(0.07, 0.22, 0.52), Color(0.10, 0.32, 0.60), Color(0.08, 0.26, 0.46)],
		look = {tint_k = 0.84, age_k = 0.22}, crown = "domes", top = Color(0.06, 0.20, 0.48, 0.1), ground = Color(0.72, 0.60, 0.45)},
	{walls = [Color(0.62, 0.38, 0.23), Color(0.68, 0.43, 0.27), Color(0.57, 0.34, 0.21)], paint = [Color(0.36, 0.20, 0.10), Color(0.30, 0.17, 0.09), Color(0.13, 0.30, 0.26)],
		scans = ["mudbrick", "mudbrick", "mudbrick"], look = {tint_k = 0.80, age_k = 0.35}, crown = "merlons", top = Color(0.30, 0.17, 0.09, 0.4), ground = Color(0.60, 0.39, 0.24)},
	{walls = [Color(0.80, 0.50, 0.40), Color(0.84, 0.58, 0.47), Color(0.76, 0.45, 0.36), Color(0.88, 0.70, 0.58)], paint = [Color(0.12, 0.34, 0.28), Color(0.18, 0.42, 0.34), Color(0.38, 0.20, 0.12)],
		look = {tint_k = 0.78, age_k = 0.40}, crown = "scallops", top = Color(0.12, 0.36, 0.28, 0.2), ground = Color(0.68, 0.48, 0.34)},
	{walls = [Color(0.60, 0.36, 0.25), Color(0.66, 0.42, 0.29), Color(0.52, 0.31, 0.22)], paint = [Color(0.10, 0.28, 0.18), Color(0.14, 0.22, 0.30), Color(0.66, 0.58, 0.42)],
		scans = ["brick_old", "brick_old", "mudbrick"], look = {tint_k = 0.92, age_k = 0.45}, crown = "", top = Color(0.34, 0.10, 0.07, 0.3), ground = Color(0.58, 0.45, 0.32)},
	{walls = [Color(0.30, 0.56, 0.58), Color(0.86, 0.62, 0.26), Color(0.80, 0.42, 0.34), Color(0.90, 0.84, 0.70), Color(0.50, 0.62, 0.42), Color(0.58, 0.46, 0.62)], paint = [Color(0.55, 0.16, 0.10), Color(0.92, 0.86, 0.72), Color(0.10, 0.28, 0.42)],
		look = {tint_k = 0.78, age_k = 0.55}, crown = "bays", top = Color(0.60, 0.40, 0.08, 0.1), ground = Color(0.66, 0.50, 0.34)},
]
const CLOTH := [Color(0.62, 0.20, 0.12), Color(0.16, 0.34, 0.42), Color(0.74, 0.54, 0.22), Color(0.82, 0.74, 0.60), Color(0.30, 0.40, 0.24)]

var _suit: Dictionary
var _time := ""


func _init(id: String) -> void:
	plan = TownPlan.new()
	plan.build(Towns.seed_of(id))
	map_id = id
	Towns.fit(self, plan)
	var s := Towns.seed_of(id)
	build_seed = s * 31 + 5
	outside_seed = s * 17 + 211
	_suit = SUITS[Towns.suit_of(id)]
	_time = Towns.time_of(id)
	plasters = _suit.walls
	paints = _suit.paint
	wall_scans = _suit.get("scans", wall_scans)
	wall_look = _suit.look
	far_peel = 0.8 * _suit.look.age_k
	ground_col = _suit.ground
	gi_ground = ground_col * 0.68
	bare = []
	gi_ready = false
	gi_floor = 0.05
	edge_palms = []


func _build_light() -> void:
	super._build_light()
	Daylight.apply(self, "sand", _time, build_seed % 24 * TAU / 24)


# ───────────────────────── 房屋 ─────────────────────────

func _build_walls() -> void:
	super._build_walls()
	for b: Dictionary in _blocks:
		if not b.roofed:
			_crown(b)
	if plan.tower:
		var t: Array = plan.tower
		var col: Color = plasters[build_seed % plasters.size()]
		Landmarks.build(self, Towns.mark_of(map_id), Vector3(t[0] + t[2] * 0.5, 0, t[1] + t[3] * 0.5) * CELL, t[2] * CELL, "plaster", Color(col, 0.6), Color(STONE, 0.0), _suit.top)


## 屋檐的花样：寨墙垛口、花瓣边、白圆顶、挑出来的木窗
func _crown(b: Dictionary) -> void:
	var c := Vector3((b.x + b.w * 0.5) * CELL, b.y, (b.z + b.h * 0.5) * CELL)
	var tint := Color(b.tint, 0.0 if _suit.crown == "scallops" else 0.4)
	if _suit.crown == "domes":
		if mini(b.w, b.h) >= 2 and _rng.randf() < 0.55:
			var r := minf(mini(b.w, b.h) * CELL * 0.40, 2.6)
			_batch.add("plaster", MeshKit.cylinder(r * 1.04, r * 1.04, 0.7, 20), Transform3D(Basis.IDENTITY, c + Vector3(0, 0.35, 0)), tint)
			var l := PackedVector2Array()
			for i in 9:
				l.append(Vector2(cos(i / 8.0 * PI / 2), sin(i / 8.0 * PI / 2)) * r)
			_batch.add("plaster", MeshKit.lathe(l, 24), Transform3D(Basis.IDENTITY, c + Vector3(0, 0.7, 0)), _suit.top if _rng.randf() < 0.3 else tint)
		return
	for side in 4:
		var d: Vector2i = SIDE_DIR[side]
		var bs := Basis(Vector3.UP, SIDE_YAW[side])
		var n: int = b.w if d.x == 0 else b.h
		var half: float = (b.h if d.x == 0 else b.w) * CELL * 0.5
		for i in n:
			var q := c + bs.x * (i + 0.5 - n * 0.5) * CELL + bs.z * half
			var o := q + bs.z * 0.5
			if not is_floor(int(o.x / CELL), int(o.z / CELL)) or is_roofed(int(o.x / CELL), int(o.z / CELL)):
				continue
			match _suit.crown:
				"merlons":
					for k in 2:
						var at := Vector3((k - 0.5) * 1.0, 0.42, -0.16)
						_part("plaster", q, bs, at, Vector3(0.62, 0.62, 0.34), tint)
						_part("plaster", q, bs, at + Vector3(0, 0.44, 0), Vector3(0.36, 0.30, 0.34), tint)
				"scallops":
					for k in 3:
						_batch.add("plaster", MeshKit.half_disc(0.31, 0.22, 10), Transform3D(bs, q + bs * Vector3((k - 1) * 0.667, 0.14, -0.08)), tint * Color(1.12, 1.12, 1.12))
				"bays":
					if i % 2 == 0 and b.y > 6.0 and _rng.randf() < 0.42:
						_bay(q - Vector3(0, b.y, 0), bs)


## 挑出墙外的木格窗
func _bay(q: Vector3, bs: Basis) -> void:
	var col: Color = paints[_rng.randi() % paints.size()] if _rng.randf() < 0.5 else WOOD * 0.9
	_part("paint", q, bs, Vector3(0, 5.15, 0.36), Vector3(1.9, 1.75, 0.72), col, 0.01)
	_part("wood", q, bs, Vector3(0, 4.22, 0.38), Vector3(2.05, 0.14, 0.84), WOOD_DARK, 0.02)
	_part("wood", q, bs, Vector3(0, 6.08, 0.42), Vector3(2.15, 0.10, 0.98), WOOD_DARK, 0.02, Basis(Vector3.RIGHT, 0.12))
	for sx: float in [-0.8, 0.8]:
		_part("wood", q, bs, Vector3(sx, 3.95, 0.3), Vector3(0.12, 0.62, 0.12), WOOD_DARK, 0.01, Basis(Vector3.RIGHT, 0.75))
	_batch.lod = MeshKit.Batch.DETAIL
	for k in 3:
		var x := (k - 1) * 0.6
		_part("glow" if _lit(q + Vector3(x, 0, 0)) else "paint", q, bs, Vector3(x, 5.2, 0.725), Vector3(0.5, 1.2, 0.02), Color(1.0, 0.62, 0.30) * 0.5 if _lit(q + Vector3(x, 0, 0)) else Color(0.05, 0.05, 0.06))
		for j in 4:
			_part("wood", q, bs, Vector3(x + (j - 1.5) * 0.125, 5.2, 0.745), Vector3(0.025, 1.2, 0.02), WOOD_DARK * 1.4)
			_part("wood", q, bs, Vector3(x, 4.78 + j * 0.28, 0.75), Vector3(0.5, 0.025, 0.02), WOOD_DARK * 1.4)
	_batch.lod = MeshKit.Batch.SOLID


## 天色暗的时辰，一部分窗里点着灯
func _lit(p: Vector3) -> bool:
	return _time != "noon" and posmod(int(p.x * 7.0) * 31 + int(p.z * 7.0) * 17 + int(p.y), 10) < (4 if _time == "dusk" else 2)


func _window(o: Vector3, bs: Basis, w: float, h: float, shut: Color, shutters: bool) -> void:
	super._window(o, bs, w, h, shut, shutters)
	if _lit(o):
		_batch.lod = MeshKit.Batch.DETAIL
		_part("glow", o, bs, Vector3(0, 0, 0.032), Vector3(w - 0.04, h - 0.04, 0.004), Color(1.0, 0.60, 0.28) * 0.45)
		_batch.lod = MeshKit.Batch.SOLID


func _wall_lamp(o: Vector3, bs: Basis) -> void:
	super._wall_lamp(o, bs)
	if _time == "noon":
		return
	var l := OmniLight3D.new()
	l.position = o + bs.z * 0.5
	l.light_color = Color(1.0, 0.70, 0.40)
	l.light_energy = 1.6 if _time == "dusk" else 0.8
	l.omni_range = 7.5
	l.omni_attenuation = 1.3
	l.distance_fade_enabled = true
	l.distance_fade_begin = 40.0
	add_child(l)


## 没有门窗的墙面：毯子、铺面、招牌板、砌死的窗、壁龛、梯子、晾着的布，轮着来
func _blank(q: Vector3, bs: Basis, level: bool) -> void:
	var col: Color = CLOTH[_rng.randi() % CLOTH.size()]
	_batch.lod = MeshKit.Batch.DETAIL
	match _rng.randi() % 7:
		0:                                          # 挂毯
			_strut("wood", q + bs * Vector3(-0.95, 3.15, 0.09), q + bs * Vector3(0.95, 3.15, 0.09), 0.025, WOOD_DARK)
			_part("cloth", q, bs, Vector3(0, 2.15, 0.07), Vector3(1.6, 1.95, 0.03), col)
			for k in 3:
				_part("cloth", q, bs, Vector3(0, 1.5 + k * 0.65, 0.09), Vector3(1.6, 0.16, 0.015), CLOTH[(k + 3) % 5])
				_part("cloth", q, bs, Vector3(0, 1.5 + k * 0.65, 0.092), Vector3(0.26, 0.26, 0.015), CLOTH[(k + 1) % 5], 0.0, Basis(Vector3.BACK, PI / 4))
		1:                                          # 关着的铺面
			if level:
				for k in 7:
					_part("wood", q, bs, Vector3((k - 3) * 0.35, 1.2, 0.05), Vector3(0.335, 2.4, 0.07), WOOD * (0.78 + 0.09 * (k * 3 % 4)), 0.006)
				_part("wood", q, bs, Vector3(0, 2.5, 0.07), Vector3(2.7, 0.16, 0.16), WOOD_DARK, 0.01)
				_part("wood", q, bs, Vector3(0, 1.25, 0.10), Vector3(2.5, 0.10, 0.05), WOOD_DARK)
				_part("paint", q, bs, Vector3(0, 2.95, 0.07), Vector3(2.3, 0.62, 0.05), col, 0.01)
				_awning(q + Vector3(0, 3.35, 0), bs, 2.6, _rng.randi() % 3)
		2:                                          # 褪色的漆画招牌
			_part("paint", q, bs, Vector3(0, 2.7, 0.05), Vector3(2.0, 1.1, 0.05), Color(0.82, 0.76, 0.62), 0.01)
			_part("paint", q, bs, Vector3(0, 2.7, 0.08), Vector3(1.8, 0.9, 0.02), col)
			_batch.add("paint", MeshKit.cylinder(0.3, 0.3, 0.03, 18), Transform3D(bs * Basis(Vector3.RIGHT, PI / 2), q + bs * Vector3(-0.5, 2.7, 0.10)), Color(0.86, 0.78, 0.56))
			for k in 3:
				_part("paint", q, bs, Vector3(0.38, 2.94 - k * 0.24, 0.095), Vector3(0.8 - k * 0.16, 0.09, 0.02), Color(0.86, 0.80, 0.66))
		3:                                          # 砖砌死的窗
			_part("plaster", q, bs, Vector3(0, 2.45, 0.02), Vector3(1.05, 1.25, 0.05), Color(0.50, 0.30, 0.20, 0.0))
			for j in 6:
				for k in 4:
					_part("plaster", q, bs, Vector3((k - 1.5) * 0.26 + (0.06 if j % 2 else -0.06), 1.95 + j * 0.2, 0.05), Vector3(0.24, 0.17, 0.05), Color(0.58, 0.34, 0.23, 0.0) * (0.84 + 0.07 * ((j * 5 + k * 3) % 5)), 0.01)
			_part("plaster", q, bs, Vector3(0, 3.18, 0.06), Vector3(1.4, 0.18, 0.18), Color(STONE, 0.0), 0.025)
		4:                                          # 供水龛
			if level:
				_batch.add("plaster", MeshKit.half_disc(0.78, 0.18, 14), Transform3D(bs, q + bs * Vector3(0, 1.75, 0.03)), Color(STONE, 0.0))
				_part("plaster", q, bs, Vector3(0, 0.95, 0.03), Vector3(1.56, 1.6, 0.18), Color(STONE, 0.0), 0.02)
				_batch.add("plaster", MeshKit.half_disc(0.6, 0.2, 14), Transform3D(bs, q + bs * Vector3(0, 1.75, 0.035)), _suit.top * 0.9)
				_part("plaster", q, bs, Vector3(0, 1.3, 0.035), Vector3(1.2, 0.9, 0.2), _suit.top * 0.9)
				_part("plaster", q, bs, Vector3(0, 0.62, 0.22), Vector3(1.5, 0.22, 0.42), Color(STONE, 0.0), 0.03)
		5:                                          # 靠墙的长梯和一捆竿子
			for sx: float in [-0.24, 0.24]:
				_part("wood", q, bs, Vector3(sx, 1.95, 0.32), Vector3(0.07, 4.0, 0.06), WOOD, 0.008, Basis(Vector3.RIGHT, -0.13))
			for k in 10:
				_part("wood", q, bs, Vector3(0, 0.32 + k * 0.37, 0.54 - k * 0.048), Vector3(0.48, 0.05, 0.05), WOOD * 0.9)
		6:                                          # 晾在墙上的布
			_strut("wood", q + bs * Vector3(-1.3, 3.3, 0.24), q + bs * Vector3(1.3, 3.3, 0.24), 0.02, WOOD_DARK)
			for sx: float in [-1.25, 1.25]:
				_strut("wood", q + bs * Vector3(sx, 3.3, 0.0), q + bs * Vector3(sx, 3.3, 0.28), 0.025, WOOD_DARK)
			for k in 4:
				var h := _rng.randf_range(0.7, 1.4)
				_part("cloth", q, bs, Vector3((k - 1.5) * 0.62, 3.29 - h * 0.5, 0.24), Vector3(0.52, h, 0.015), CLOTH[(k + _rng.randi()) % 5], 0.0, Basis(Vector3.RIGHT, _rng.randf_range(-0.05, 0.05)))
	_batch.lod = MeshKit.Batch.SOLID


## 坡道铺成石阶（走起来仍是坡）；能上的屋顶刷成小楼，边上一圈矮墙
func _build_heights() -> void:
	super._build_heights()
	for r: Array in ramps:
		var up: Vector2i = SIDE_DIR[r[4]]
		var bs := Basis(Vector3.UP, SIDE_YAW[r[4]])        # 局部 +z 朝上坡
		var run: float = (r[3] if up.x == 0 else r[2]) * CELL
		var wide: float = (r[2] if up.x == 0 else r[3]) * CELL
		var o := Vector3(r[0] + r[2] * 0.5, 0, r[1] + r[3] * 0.5) * CELL
		var n := roundi(r[5] / 0.17)
		for i in n:
			var h: float = r[5] * (i + 1) / n
			_part("plaster", o, bs, Vector3(0, h - 0.10, (i + 0.5) * run / n - run * 0.5), Vector3(wide - 0.02, 0.21, run / n + 0.03), Color(STONE * (0.90 + 0.05 * (i * 7 % 4)), 0.0), 0.02)
	for r: Array in plan.roofs:
		var high := 2.6
		var o := Vector3(r[0] + r[2] * 0.5, 0, r[1] + r[3] * 0.5) * CELL
		var tint: Color = plasters[int(r[0] + r[1]) % plasters.size()]
		for side in 4:
			var d: Vector2i = SIDE_DIR[side]
			var bs := Basis(Vector3.UP, SIDE_YAW[side])
			var n: int = r[2] if d.x == 0 else r[3]
			var half: float = (r[3] if d.x == 0 else r[2]) * CELL * 0.5
			for i in n:
				var q := o + bs.x * (i + 0.5 - n * 0.5) * CELL + bs.z * half
				var here := floor_height(q - bs.z * 0.3)
				if here < high - 0.05:
					continue                       # 楼梯这一侧
				_part("plaster", q, bs, Vector3(0, high * 0.5, 0.0), Vector3(CELL, high, 0.04), Color(tint, 0.7))
				_part("plaster", q, bs, Vector3(0, high + 0.2, 0.1), Vector3(CELL, 0.44, 0.2), Color(tint, 0.5))
				_part("plaster", q, bs, Vector3(0, high + 0.45, 0.1), Vector3(CELL + 0.04, 0.08, 0.28), Color(STONE, 0.0), 0.02)
				_prop_col("stone", q + Vector3(0, high + 0.24, 0) + bs.z * 0.1, _abs_size(bs, Vector3(CELL, 0.5, 0.2)))
				if i == n / 2 and n > 2:
					_door(q, bs, paints[side % paints.size()])
				elif n <= 2 or i % 2 == 0:
					_window(q + Vector3(0, 1.5, 0.0), bs, 0.8, 0.9, paints[side % paints.size()], true)


# ───────────────────────── 掩体与摆设 ─────────────────────────

func _build_props() -> void:
	for c: Array in plan.covers:
		_thing(c[0], (c[1] + c[3] * 0.5) / CELL, (c[2] + c[4] * 0.5) / CELL, c[5] * PI / 2, c[6])


## 一件掩体或家具：中心在 (x, z) 格，正面朝 yaw，n 决定花样
func _thing(k: String, x: float, z: float, yaw: float, n: int) -> void:
	var b := Basis(Vector3.UP, yaw)
	var at := func(dx: float, dz: float) -> Vector2:
		var v := b * Vector3(dx, 0, dz) / CELL
		return Vector2(x + v.x, z + v.z)
	var tilt := (n % 11 - 5) * 0.012
	match k:
		"crates":
			var p: Vector2 = at.call(-0.66, 0.0)
			var q: Vector2 = at.call(0.66, 0.0)
			_crate(p.x, p.y, 1.3, yaw + tilt)
			_crate(q.x, q.y, 1.2, yaw - tilt * 2, 0.0, CRATE_GREEN)
			if n % 5 != 0:
				var t: Vector2 = at.call(-0.4 if n % 2 else 0.35, 0.0)
				_crate(t.x, t.y, 1.1, yaw + 0.25, 1.3, WOOD if n % 3 else CRATE_GREEN)
		"ruin":
			_broken_wall(x, z, yaw, 2.3, n)
		"low":
			_broken_wall(x, z, yaw, 1.1, n)
		"bags":
			_sandbags(x, z, yaw, 4, 4)
		"car":
			_truck(x, z, yaw, [Color(0.60, 0.46, 0.28), Color(0.23, 0.30, 0.38), Color(0.34, 0.40, 0.30), Color(0.55, 0.52, 0.46)][n % 4])
		"box":
			_container(x, z, yaw, [Color(0.37, 0.115, 0.06), Color(0.12, 0.25, 0.30), Color(0.42, 0.30, 0.10)][n % 3])
		"stall":
			_stall(x, z, yaw, n % 3)
		"barrel":
			_barrel(x, z, [Color(0.075, 0.17, 0.185), Color(0.62, 0.30, 0.14), Color(0.24, 0.40, 0.42)][n % 3])
		"tree":
			_palm(_c(x, z), 6.0 + n % 20 * 0.1)
		"well":
			_well(x, z)
		"pile":
			_bricks(x, z, yaw, n)
		"pots":
			_pot(x, z, 0.9 + n % 3 * 0.12)
		_:
			_furniture(k, x, z, yaw, n)


## 塌剩半截的土墙，顶上高低不齐
func _broken_wall(x: float, z: float, yaw: float, h: float, n: int) -> void:
	var o := _c(x, z)
	var b := Basis(Vector3.UP, yaw)
	var rng := RandomNumberGenerator.new()
	rng.seed = n
	var col: Color = plasters[n % plasters.size()]
	_prop_col("stone", o + Vector3.UP * h * 0.46, Vector3(3.0, h * 0.92, 0.46), yaw)
	for i in 6:
		var t := h * rng.randf_range(0.84, 1.04) * (0.8 if i in [0, 5] else 1.0)
		col.a = rng.randf_range(0.7, 1.0)
		_part("plaster", o, b, Vector3((i - 2.5) * 0.5, t * 0.5, 0), Vector3(0.505, t, 0.46), col, 0.03)
	_part("plaster", o, b, Vector3(0, 0.16, 0), Vector3(3.08, 0.32, 0.6), Color(STONE, 0.0), 0.04)
	for i in 5:                          # 掉在脚下的碎块
		var s := rng.randf_range(0.12, 0.26)
		_part("plaster", o, b, Vector3(rng.randf_range(-1.4, 1.4), s * 0.3, 0.42 if i % 2 else -0.42), Vector3(s * 1.4, s, s), Color(STONE * rng.randf_range(0.8, 1.0), 0.0), 0.03, Basis(Vector3.UP, rng.randf() * 3.0))


## 码好的土坯砖
func _bricks(x: float, z: float, yaw: float, n: int) -> void:
	var o := _c(x, z)
	var b := Basis(Vector3.UP, yaw)
	_prop_col("stone", o + Vector3(0, 0.55, 0), Vector3(2.5, 1.1, 1.4), yaw)
	_part("wood", o, b, Vector3(0, 0.06, 0), Vector3(2.6, 0.12, 1.5), WOOD_DARK, 0.01)
	var col := Color(0.62, 0.42, 0.28, 0.0)
	for r in 5:
		for i in 6:
			for j in 3:
				if r == 4 and (i * 3 + j * 5 + n) % 4 == 0:
					continue
				_part("plaster", o, b, Vector3((i - 2.5) * 0.415 + (0.03 if r % 2 else 0.0), 0.22 + r * 0.2, (j - 1) * 0.46), Vector3(0.39, 0.185, 0.44), col * (0.86 + 0.07 * ((i * 5 + j * 3 + r) % 4)), 0.015)


## 屋里的家具；正面朝 yaw，背靠着墙
func _furniture(k: String, x: float, z: float, yaw: float, n: int) -> void:
	var o := _c(x, z)
	var b := Basis(Vector3.UP, yaw)
	match k:
		"shelf":
			_prop_col("wood", o + b * Vector3(0, 0.95, -0.25), Vector3(1.9, 1.9, 0.45), yaw)
			for sx: float in [-0.92, 0.92]:
				_part("wood", o, b, Vector3(sx, 0.95, -0.25), Vector3(0.06, 1.9, 0.44), WOOD_DARK * 1.3, 0.008)
			_part("wood", o, b, Vector3(0, 0.95, -0.46), Vector3(1.84, 1.88, 0.02), WOOD_DARK)
			for i in 4:
				var y := 0.12 + i * 0.56
				_part("wood", o, b, Vector3(0, y, -0.25), Vector3(1.84, 0.045, 0.44), WOOD * 0.95, 0.008)
				if i == 3:
					continue
				for j in 4:
					var q := Vector3((j - 1.5) * 0.44, y + 0.025, -0.24)
					match (n + i * 3 + j * 5) % 5:
						0: _model("jar", _at(o, b, q, Vector3.ONE * 0.62, j), Color(1, 1, 1, 0), true)
						1: _model("basket", _at(o, b, q, Vector3(1.0, 0.9, 1.0), j), Color(1.3, 1.2, 1.0, 0), true)
						2: _part("cloth", o, b, q + Vector3(0, 0.12, 0), Vector3(0.36, 0.24, 0.32), [Color(0.62, 0.22, 0.14), Color(0.18, 0.34, 0.44), Color(0.72, 0.56, 0.28)][(i + j) % 3], 0.03)
						3: _model("jar", _at(o, b, q, Vector3.ONE * 0.45, j + 1.0), Color(0.8, 0.7, 0.6, 0), true)
		"table":
			_prop_col("wood", o + Vector3(0, 0.39, 0), Vector3(1.7, 0.78, 0.8), yaw)
			_part("wood", o, b, Vector3(0, 0.76, 0), Vector3(1.8, 0.05, 0.86), WOOD * 1.05, 0.012)
			_part("wood", o, b, Vector3(0, 0.68, 0), Vector3(1.6, 0.1, 0.7), WOOD_DARK * 1.2)
			for sx: float in [-0.8, 0.8]:
				for sz: float in [-0.34, 0.34]:
					_part("wood", o, b, Vector3(sx, 0.36, sz), Vector3(0.08, 0.72, 0.08), WOOD_DARK * 1.3, 0.01)
			_model("jar", _at(o, b, Vector3(-0.5, 0.785, 0.05), Vector3.ONE * 0.45, n), Color(1, 1, 1, 0), true)
			_model("basket", _at(o, b, Vector3(0.45, 0.785, -0.05), Vector3(0.9, 0.7, 0.9), n), Color(1.3, 1.2, 1.0, 0), true)
			_part("cloth", o, b, Vector3(0, 0.79, 0), Vector3(0.7, 0.012, 0.88), paints[n % paints.size()] * 1.2)
		"bed":
			_prop_col("cloth", o + Vector3(0, 0.25, 0), Vector3(1.9, 0.5, 0.9), yaw)
			_part("wood", o, b, Vector3(0, 0.2, 0), Vector3(1.95, 0.14, 0.95), WOOD_DARK * 1.4, 0.01)
			for sx: float in [-0.9, 0.9]:
				for sz: float in [-0.42, 0.42]:
					_part("wood", o, b, Vector3(sx, 0.24, sz), Vector3(0.09, 0.48, 0.09), WOOD_DARK, 0.01)
			_part("cloth", o, b, Vector3(0, 0.36, 0), Vector3(1.86, 0.2, 0.88), Color(0.80, 0.74, 0.62), 0.05)
			_part("cloth", o, b, Vector3(0.25, 0.42, 0), Vector3(1.3, 0.14, 0.93), [Color(0.52, 0.16, 0.12), Color(0.16, 0.30, 0.40), Color(0.60, 0.42, 0.16)][n % 3], 0.05)
			_part("cloth", o, b, Vector3(-0.7, 0.5, 0), Vector3(0.36, 0.13, 0.62), Color(0.86, 0.82, 0.74), 0.05)
		"chest":
			_prop_col("wood", o + b * Vector3(0, 0.35, -0.1), Vector3(0.95, 0.7, 0.6), yaw)
			_part("wood", o, b, Vector3(0, 0.3, -0.1), Vector3(0.94, 0.56, 0.58), WOOD, 0.02)
			_part("wood", o, b, Vector3(0, 0.62, -0.1), Vector3(0.98, 0.14, 0.62), WOOD * 0.8, 0.03)
			for sx: float in [-0.34, 0.34]:
				_part("metal", o, b, Vector3(sx, 0.36, -0.1), Vector3(0.06, 0.7, 0.63), Color(0.30, 0.24, 0.16), 0.004)
			_part("metal", o, b, Vector3(0, 0.5, 0.2), Vector3(0.12, 0.14, 0.03), Color(0.5, 0.4, 0.2), 0.006)
		"jars":
			_prop_cyl("stone", o + Vector3(0, 0.4, 0), 0.42, 0.8)
			for i in 3:
				var a := TAU * i / 3.0 + n
				_model("jar", _at(o, b, Vector3(cos(a) * 0.22, 0, sin(a) * 0.22), Vector3.ONE * (1.5 - i * 0.25), a), Color(1.0 - i * 0.1, 0.95 - i * 0.12, 0.9 - i * 0.14, 0))


# ───────────────────────── 街上的零碎 ─────────────────────────

func _build_dressing() -> void:
	var g := RandomNumberGenerator.new()
	g.seed = build_seed
	# 街道上空：电线灯串、晾衣绳、遮阳布
	for c: Array in carve:
		if c[4] or mini(c[2], c[3]) < 2 or maxi(c[2], c[3]) < 3:
			continue
		var x: bool = c[2] <= c[3]                  # 横跨窄的一边
		var wide: float = mini(c[2], c[3]) * CELL
		var o := Vector3(c[0], 0, c[1]) * CELL
		var n: int = maxi(1, maxi(c[2], c[3]) / 4)
		for k in n:
			var t: float = (g.randf_range(0.1, 0.9) + k) * maxi(c[2], c[3]) * CELL / n
			var a := o + (Vector3(0, 0, t) if x else Vector3(t, 0, 0))
			var b := o + (Vector3(wide, 0, t + 0.8) if x else Vector3(t + 0.8, 0, wide))
			if not _walled(a, x, -1) or not _walled(b, x, 1):
				continue
			a.y = floor_height(a) + 5.0
			b.y = floor_height(b) + 5.1
			var q := g.randf()
			if q < 0.45:
				_wire(a, b, g.randf() < 0.65)
			elif q < 0.65 and wide <= 6.0:
				_laundry(a - Vector3(0, 0.9, 0), b - Vector3(0, 0.9, 0))
			elif wide <= 9.0:
				var s := Vector3(0, -0.3, 4.5) if x else Vector3(4.5, -0.3, 0)
				if _walled(a + s, x, -1) and _walled(b + s, x, 1):
					_sail([a, a + s, b + s, b], [Color(0.78, 0.36, 0.18), Color(0.86, 0.76, 0.58), Color(0.22, 0.42, 0.44), Color(0.84, 0.62, 0.28)][g.randi() % 4])
	for h: Array in plan.halls:                 # 屋里地上铺毯子
		_rug(Vector3((h[0] + h[2] * 0.5) * CELL, 0.012, (h[1] + h[3] * 0.5) * CELL), g.randf_range(-0.2, 0.2) + (PI / 2 if h[2] > h[3] else 0.0), true, g.randi() % 3)
	_litter()


## 这一点紧挨着的那一侧是墙
func _walled(p: Vector3, x: bool, s: int) -> bool:
	var q := p + (Vector3(s, 0, 0) if x else Vector3(0, 0, s)) * 0.5
	return not is_floor(int(q.x / CELL), int(q.z / CELL))


func menu_orbit() -> Dictionary:
	return {center = site_center(0) + Vector3.UP * 4.0, radius = 8.0, height = 2.4}
