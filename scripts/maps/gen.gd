extends GameMap
## 由种子生成的沙漠镇子。布局来自 TownPlan；材质、门窗、线脚、远景沿用赤砂小镇，墙色按种子搭配。

## 墙色搭配：[墙面, 门窗漆色]
const TONES := [
	[[Color(0.77, 0.65, 0.49), Color(0.82, 0.74, 0.60), Color(0.72, 0.56, 0.41), Color(0.85, 0.80, 0.71), Color(0.69, 0.49, 0.36)], [Color(0.16, 0.38, 0.44), Color(0.20, 0.42, 0.34), Color(0.45, 0.20, 0.14)]],
	[[Color(0.90, 0.88, 0.83), Color(0.86, 0.84, 0.80), Color(0.92, 0.90, 0.86), Color(0.80, 0.77, 0.71)], [Color(0.10, 0.26, 0.52), Color(0.14, 0.36, 0.60), Color(0.12, 0.30, 0.44)]],
	[[Color(0.70, 0.40, 0.27), Color(0.76, 0.48, 0.33), Color(0.64, 0.36, 0.26), Color(0.80, 0.56, 0.40)], [Color(0.13, 0.30, 0.26), Color(0.20, 0.42, 0.34), Color(0.36, 0.22, 0.12)]],
	[[Color(0.80, 0.68, 0.42), Color(0.86, 0.75, 0.50), Color(0.74, 0.60, 0.38), Color(0.88, 0.82, 0.66)], [Color(0.42, 0.14, 0.12), Color(0.50, 0.28, 0.12), Color(0.22, 0.32, 0.50)]],
]

var _tone := 0


func _init(id: String) -> void:
	plan = TownPlan.new()
	plan.build(Towns.seed_of(id))
	Towns.fit(self, plan)
	map_id = id
	var s := Towns.seed_of(id)
	build_seed = s * 31 + 5
	outside_seed = s * 17 + 211
	_tone = s / 12 % TONES.size()
	plasters = TONES[_tone][0]
	paints = TONES[_tone][1]
	bare = []
	edge_palms = []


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
