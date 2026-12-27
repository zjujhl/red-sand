class_name TownKit
extends RefCounted
## 沙漠、雪岭两套外观共用的部分：石阶、能上的屋顶、街道上空、屋里的家具


## 坡道铺成石阶（走起来仍是坡）
static func steps(m: GameMap, col: Color) -> void:
	for r: Array in m.ramps:
		var up: Vector2i = GameMap.SIDE_DIR[r[4]]
		var bs := Basis(Vector3.UP, GameMap.SIDE_YAW[r[4]])        # 局部 +z 朝上坡
		var run: float = (r[3] if up.x == 0 else r[2]) * GameMap.CELL
		var wide: float = (r[2] if up.x == 0 else r[3]) * GameMap.CELL
		var o := Vector3(r[0] + r[2] * 0.5, 0, r[1] + r[3] * 0.5) * GameMap.CELL
		var n := roundi(r[5] / 0.17)
		for i in n:
			var h: float = r[5] * (i + 1) / n
			m._part("plaster", o, bs, Vector3(0, h - 0.10, (i + 0.5) * run / n - run * 0.5), Vector3(wide - 0.02, 0.21, run / n + 0.03), Color(col * (0.90 + 0.05 * (i * 7 % 4)), 0.0), 0.02)


## 能上的屋顶：四面墙装成小楼，边上一圈矮墙。face(墙脚, 朝向, 墙色, 楼高, 这一段放什么 0 无 1 门 2 窗, 编号)
static func lofts(m: GameMap, face: Callable) -> void:
	const HIGH := 2.6
	for r: Array in m.plan.roofs:
		var o := Vector3(r[0] + r[2] * 0.5, 0, r[1] + r[3] * 0.5) * GameMap.CELL
		var tint: Color = m.plasters[int(r[0] + r[1]) % m.plasters.size()]
		for side in 4:
			var d: Vector2i = GameMap.SIDE_DIR[side]
			var bs := Basis(Vector3.UP, GameMap.SIDE_YAW[side])
			var n: int = r[2] if d.x == 0 else r[3]
			var half: float = (r[3] if d.x == 0 else r[2]) * GameMap.CELL * 0.5
			for i in n:
				var q := o + bs.x * (i + 0.5 - n * 0.5) * GameMap.CELL + bs.z * half
				if m.floor_height(q - bs.z * 0.3) < HIGH - 0.05:
					continue                       # 楼梯这一侧
				m._prop_col("stone", q + Vector3(0, HIGH + 0.24, 0) + bs.z * 0.1, m._abs_size(bs, Vector3(GameMap.CELL, 0.5, 0.2)))
				face.call(q, bs, tint, HIGH, 1 if i == n / 2 and n > 2 else (2 if n <= 2 or i % 2 == 0 else 0), side)


## 沿着每条街找能拉线的地方：两头都有墙。put(一头, 另一头, 街的走向, 街宽)
static func overhead(m: GameMap, g: RandomNumberGenerator, put: Callable) -> void:
	for c: Array in m.carve:
		if c[4] or mini(c[2], c[3]) < 2 or maxi(c[2], c[3]) < 3 or mini(c[2], c[3]) > 12:
			continue
		var x: bool = c[2] <= c[3]                  # 横跨窄的一边
		var wide: float = mini(c[2], c[3]) * GameMap.CELL
		var o := Vector3(c[0], 0, c[1]) * GameMap.CELL
		var n: int = maxi(1, maxi(c[2], c[3]) / 4)
		for k in n:
			var t: float = (g.randf_range(0.1, 0.9) + k) * maxi(c[2], c[3]) * GameMap.CELL / n
			var a := o + (Vector3(0, 0, t) if x else Vector3(t, 0, 0))
			var b := o + (Vector3(wide, 0, t + 0.8) if x else Vector3(t + 0.8, 0, wide))
			if walled(m, a, b):
				a.y = m.floor_height(a) + 5.0
				b.y = m.floor_height(b) + 5.1
				put.call(a, b, Vector3.BACK if x else Vector3.RIGHT, wide)


## a、b 外侧都紧挨着墙
static func walled(m: GameMap, a: Vector3, b: Vector3) -> bool:
	var d := (Vector3.RIGHT if absf(b.x - a.x) > absf(b.z - a.z) else Vector3.BACK) * 0.5
	return not m.is_floor(floori((a.x - d.x) / GameMap.CELL), floori((a.z - d.z) / GameMap.CELL)) and not m.is_floor(floori((b.x + d.x) / GameMap.CELL), floori((b.z + d.z) / GameMap.CELL))


## 屋里的家具；正面朝 yaw，背靠着墙。paint 是桌布的颜色
static func furniture(m: GameMap, k: String, x: float, z: float, yaw: float, n: int, paint: Color) -> void:
	var o := m._c(x, z)
	var b := Basis(Vector3.UP, yaw)
	match k:
		"shelf":
			m._prop_col("wood", o + b * Vector3(0, 0.95, -0.25), Vector3(1.9, 1.9, 0.45), yaw)
			for sx: float in [-0.92, 0.92]:
				m._part("wood", o, b, Vector3(sx, 0.95, -0.25), Vector3(0.06, 1.9, 0.44), GameMap.WOOD_DARK * 1.3, 0.008)
			m._part("wood", o, b, Vector3(0, 0.95, -0.46), Vector3(1.84, 1.88, 0.02), GameMap.WOOD_DARK)
			for i in 4:
				var y := 0.12 + i * 0.56
				m._part("wood", o, b, Vector3(0, y, -0.25), Vector3(1.84, 0.045, 0.44), GameMap.WOOD * 0.95, 0.008)
				if i == 3:
					continue
				for j in 4:
					var q := Vector3((j - 1.5) * 0.44, y + 0.025, -0.24)
					match (n + i * 3 + j * 5) % 5:
						0: m._model("jar", m._at(o, b, q, Vector3.ONE * 0.62, j), Color(1, 1, 1, 0), true)
						1: m._model("basket", m._at(o, b, q, Vector3(1.0, 0.9, 1.0), j), Color(1.3, 1.2, 1.0, 0), true)
						2: m._part("cloth", o, b, q + Vector3(0, 0.12, 0), Vector3(0.36, 0.24, 0.32), [Color(0.62, 0.22, 0.14), Color(0.18, 0.34, 0.44), Color(0.72, 0.56, 0.28)][(i + j) % 3], 0.03)
						3: m._model("jar", m._at(o, b, q, Vector3.ONE * 0.45, j + 1.0), Color(0.8, 0.7, 0.6, 0), true)
		"table":
			m._prop_col("wood", o + Vector3(0, 0.39, 0), Vector3(1.7, 0.78, 0.8), yaw)
			m._part("wood", o, b, Vector3(0, 0.76, 0), Vector3(1.8, 0.05, 0.86), GameMap.WOOD * 1.05, 0.012)
			m._part("wood", o, b, Vector3(0, 0.68, 0), Vector3(1.6, 0.1, 0.7), GameMap.WOOD_DARK * 1.2)
			for sx: float in [-0.8, 0.8]:
				for sz: float in [-0.34, 0.34]:
					m._part("wood", o, b, Vector3(sx, 0.36, sz), Vector3(0.08, 0.72, 0.08), GameMap.WOOD_DARK * 1.3, 0.01)
			m._model("jar", m._at(o, b, Vector3(-0.5, 0.785, 0.05), Vector3.ONE * 0.45, n), Color(1, 1, 1, 0), true)
			m._model("basket", m._at(o, b, Vector3(0.45, 0.785, -0.05), Vector3(0.9, 0.7, 0.9), n), Color(1.3, 1.2, 1.0, 0), true)
			m._part("cloth", o, b, Vector3(0, 0.79, 0), Vector3(0.7, 0.012, 0.88), paint * 1.2)
		"bed":
			m._prop_col("cloth", o + Vector3(0, 0.25, 0), Vector3(1.9, 0.5, 0.9), yaw)
			m._part("wood", o, b, Vector3(0, 0.2, 0), Vector3(1.95, 0.14, 0.95), GameMap.WOOD_DARK * 1.4, 0.01)
			for sx: float in [-0.9, 0.9]:
				for sz: float in [-0.42, 0.42]:
					m._part("wood", o, b, Vector3(sx, 0.24, sz), Vector3(0.09, 0.48, 0.09), GameMap.WOOD_DARK, 0.01)
			m._part("cloth", o, b, Vector3(0, 0.36, 0), Vector3(1.86, 0.2, 0.88), Color(0.80, 0.74, 0.62), 0.05)
			m._part("cloth", o, b, Vector3(0.25, 0.42, 0), Vector3(1.3, 0.14, 0.93), [Color(0.52, 0.16, 0.12), Color(0.16, 0.30, 0.40), Color(0.60, 0.42, 0.16)][n % 3], 0.05)
			m._part("cloth", o, b, Vector3(-0.7, 0.5, 0), Vector3(0.36, 0.13, 0.62), Color(0.86, 0.82, 0.74), 0.05)
		"chest":
			m._prop_col("wood", o + b * Vector3(0, 0.35, -0.1), Vector3(0.95, 0.7, 0.6), yaw)
			m._part("wood", o, b, Vector3(0, 0.3, -0.1), Vector3(0.94, 0.56, 0.58), GameMap.WOOD, 0.02)
			m._part("wood", o, b, Vector3(0, 0.62, -0.1), Vector3(0.98, 0.14, 0.62), GameMap.WOOD * 0.8, 0.03)
			for sx: float in [-0.34, 0.34]:
				m._part("metal", o, b, Vector3(sx, 0.36, -0.1), Vector3(0.06, 0.7, 0.63), Color(0.30, 0.24, 0.16), 0.004)
			m._part("metal", o, b, Vector3(0, 0.5, 0.2), Vector3(0.12, 0.14, 0.03), Color(0.5, 0.4, 0.2), 0.006)
		"jars":
			m._prop_cyl("stone", o + Vector3(0, 0.4, 0), 0.42, 0.8)
			for i in 3:
				var a := TAU * i / 3.0 + n
				m._model("jar", m._at(o, b, Vector3(cos(a) * 0.22, 0, sin(a) * 0.22), Vector3.ONE * (1.5 - i * 0.25), a), Color(1.0 - i * 0.1, 0.95 - i * 0.12, 0.9 - i * 0.14, 0))
