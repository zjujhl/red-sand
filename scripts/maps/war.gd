extends "res://scripts/maps/gen.gd"
## 大战役的战场。街区和沙漠镇子一个样；南边是翻耕过的田、两道战壕和进攻方的营地，布局见 WarPlan。

const EARTH := Color(0.40, 0.28, 0.18)
const MUD := Color(0.56, 0.43, 0.30)

var _mud: StaticBody3D


func _init(id: String) -> void:
	super(id)
	ambience_name = "amb_town"


func war() -> WarPlan:
	return plan as WarPlan


## 田野那一段：从这一排格子往南
func _wild(z: float) -> bool:
	return z >= WarPlan.TOWN


func floor_height(p: Vector3) -> float:
	var x := int(p.x / CELL)
	var z := int(p.z / CELL)
	if x < 0 or z < 0 or x >= gw or z >= gh:
		return 0.0
	var l := plan._lev[z * gw + x]
	if l < 255:
		return l * 0.1
	var fx := p.x / CELL
	var fz := p.z / CELL
	for r: Array in ramps:
		if fx >= r[0] and fx <= r[0] + r[2] and fz >= r[1] and fz <= r[1] + r[3]:
			match int(r[4]):
				0: return r[5] * (r[1] + r[3] - fz) / r[3]
				1: return r[5] * (fx - r[0]) / r[2]
				2: return r[5] * (fz - r[1]) / r[3]
				3: return r[5] * (r[0] + r[2] - fx) / r[2]
	return 0.0


# ───────────────────────── 边上 ─────────────────────────

## 田野四周不盖楼，围一道土墙
func _no_house(_x: int, z: int) -> bool:
	return _wild(z)


func _open_side(p: Vector2) -> bool:
	return p.y > WarPlan.TOWN * CELL - 6.0


func _build_walls() -> void:
	super._build_walls()
	var S := size_m()
	var top := 3.7
	var air := _body("stone", 16)
	var z0 := WarPlan.TOWN * CELL
	var g := RandomNumberGenerator.new()
	g.seed = build_seed + 9
	for q: Array in [[Vector3(3.6, 0, (z0 + S.y) * 0.5), S.y - z0, PI / 2], [Vector3(S.x - 3.6, 0, (z0 + S.y) * 0.5), S.y - z0, -PI / 2], [Vector3(S.x * 0.5, 0, S.y - 3.6), S.x, PI]]:
		var bs := Basis(Vector3.UP, q[2])
		_col_box(_stone_body, q[0] + Vector3(0, top * 0.5, 0) + bs * Vector3(0, 0, -0.2), Vector3(q[1], top, 0.8), q[2])
		_col_box(air, q[0] + Vector3(0, 10, 0) + bs * Vector3(0, 0, -0.2), Vector3(q[1], 20, 0.8), q[2])
		var n := int(q[1] / 3.2)
		for i in n:                          # 一段段夯土墙，高矮不齐
			var w: float = q[1] / n
			var h := top - g.randf_range(0.0, 0.55)
			var c := Color(MUD * g.randf_range(0.88, 1.08), g.randf_range(0.6, 1.0))
			_part("plaster", q[0], bs, Vector3((i + 0.5) * w - q[1] * 0.5, h * 0.5, 0), Vector3(w + 0.02, h, 0.5), c, 0.03)
			_part("plaster", q[0], bs, Vector3((i + 0.5) * w - q[1] * 0.5, h + 0.02, 0), Vector3(w * 0.98, 0.16, 0.62), Color(STONE * 0.9, 0.0), 0.04)
			if i % 3 == 0:
				_part("plaster", q[0], bs, Vector3(i * w - q[1] * 0.5, top * 0.5, 0.05), Vector3(0.6, top + 0.1, 0.72), Color(MUD * 0.95, 0.4), 0.04)
	# 墙外一排棕榈，只当远景
	for i in 26:
		var u := g.randf()
		var p := Vector3(-g.randf_range(2, 16), 0, lerpf(z0 + 6, S.y, u)) if i % 3 == 0 else (Vector3(S.x + g.randf_range(2, 16), 0, lerpf(z0 + 6, S.y, u)) if i % 3 == 1 else Vector3(S.x * u, 0, S.y + g.randf_range(3, 14)))
		_palm(p, g.randf_range(6.0, 9.5), false)


# ───────────────────────── 台地与战壕 ─────────────────────────

func _build_heights() -> void:
	var all_p := platforms
	var all_r := ramps
	platforms = all_p.filter(func(r: Array) -> bool: return not _wild(r[1]))
	ramps = all_r.filter(func(r: Array) -> bool: return not _wild(r[1]))
	super._build_heights()
	_mud = _body("sand")
	for r: Array in all_p:
		if _wild(r[1]):
			_col_box(_mud, Vector3((r[0] + r[2] * 0.5) * CELL, r[4] * 0.5, (r[1] + r[3] * 0.5) * CELL), Vector3(r[2] * CELL, r[4], r[3] * CELL))
	_soil()
	var was := [_stone_body, plinth_col, height_pave]
	_stone_body = _mud
	plinth_col = Color(EARTH, 1.0)
	height_pave = 0.0
	platforms = []
	ramps = all_r.filter(func(r: Array) -> bool: return _wild(r[1]))
	_build_ramps()
	_stone_body = was[0]
	plinth_col = was[1]
	height_pave = was[2]
	platforms = all_p
	ramps = all_r
	_revet()


func _at_cell(x: int, z: int) -> int:
	return plan._lev[z * gw + x] if is_floor(x, z) else -1


## 台地的地面：一块块不同颜色的田。相同颜色的格子合成大块
func _soil() -> void:
	var tone := func(x: int, z: int) -> int:
		if _at_cell(x, z) != WarPlan.HIGH or not _wild(z):
			return -1
		var f := (z + build_seed % 5) / 9          # 田一垄垄错开
		return posmod((x + f * 5) / 13 * 2 + f * 3 + build_seed, 5)
	var cols := [Color(0.61, 0.46, 0.29), Color(0.55, 0.41, 0.26), Color(0.63, 0.49, 0.31), Color(0.52, 0.385, 0.245), Color(0.58, 0.46, 0.28)]
	for r: Array in _greedy(tone, 14):
		var size := Vector3(r[2] * CELL, 0.0, r[3] * CELL)
		var quad := MeshKit.convex([PackedVector3Array([Vector3.ZERO, Vector3(size.x, 0, 0), size, Vector3(0, 0, size.z)])], Vector3.DOWN)
		_batch.add("ground", quad, Transform3D(Basis.IDENTITY, Vector3(r[0] * CELL, WarPlan.HIGH * 0.1 + 0.004, r[1] * CELL)), Color(cols[r[4]], 0.0))


## 战壕两壁：木板护墙、立柱，壕沿一溜压实的土；壕底铺木板
func _revet() -> void:
	var g := RandomNumberGenerator.new()
	g.seed = build_seed + 31
	var high := WarPlan.HIGH * 0.1
	for c: Array in war().trench:
		var o := Vector3((c[0] + 0.5) * CELL, 0, (c[1] + 0.5) * CELL)
		_batch.lod = MeshKit.Batch.DETAIL
		var ew: bool = _at_cell(c[0] - 1, c[1]) == 0 or _at_cell(c[0] + 1, c[1]) == 0
		for k in 5:
			_part("wood", o, Basis(Vector3.UP, 0.0 if ew else PI / 2), Vector3((k - 2) * 0.4, 0.03, g.randf_range(-0.06, 0.06)), Vector3(0.34, 0.05, 1.3), WOOD_DARK * g.randf_range(1.0, 1.35), 0.008)
		_batch.lod = MeshKit.Batch.SOLID
		for side in 4:
			var d: Vector2i = SIDE_DIR[side]
			if _at_cell(c[0] + d.x, c[1] + d.y) != WarPlan.HIGH:
				continue
			var bs := Basis(Vector3.UP, SIDE_YAW[side])
			_part("plaster", o, bs, Vector3(0, high * 0.5, 0.985), Vector3(CELL + 0.02, high, 0.05), Color(EARTH, 1.0))
			for k in 3:
				_part("wood", o, bs, Vector3(g.randf_range(-0.02, 0.02), 0.2 + k * 0.37, 0.93), Vector3(CELL, 0.33, 0.05), WOOD * g.randf_range(0.62, 0.9), 0.008, Basis(Vector3.BACK, g.randf_range(-0.012, 0.012)))
			for sx: float in [-0.98, 0.0]:
				_part("wood", o, bs, Vector3(sx, high * 0.5 + 0.02, 0.88), Vector3(0.1, high + 0.04, 0.1), WOOD_DARK * 1.2, 0.01)
			_part("ground", o, bs, Vector3(0, high + 0.02, 1.32), Vector3(CELL + 0.1, 0.12, 0.62), Color(EARTH * 1.25, 0.0), 0.05)


# ───────────────────────── 摆设 ─────────────────────────

func _thing(k: String, x: float, z: float, yaw: float, n: int) -> void:
	var o := _c(x, z)
	var b := Basis(Vector3.UP, yaw)
	match k:
		"tent":
			var wide := 3.6
			var long := 4.8
			var high := 2.5
			var col := Color(0.36, 0.36, 0.24) * (0.9 + 0.05 * (n % 4))
			_prop_col("cloth", o + Vector3(0, 0.62, 0), Vector3(wide * 0.94, 1.24, long), yaw)
			_prop_col("cloth", o + Vector3(0, 1.75, 0), Vector3(wide * 0.45, 1.1, long), yaw)
			var w := wide * 0.5
			var l := long * 0.5
			var faces := []
			var ridge := Vector3(0, high, 0)
			for s: float in [-1.0, 1.0]:
				faces.append(PackedVector3Array([Vector3(s * w, 0, -l), Vector3(s * w, 0, l), Vector3(s * w * 0.92, 0.7, l), Vector3(s * w * 0.92, 0.7, -l)]))
				faces.append(PackedVector3Array([Vector3(s * w * 0.92, 0.7, -l), Vector3(s * w * 0.92, 0.7, l), ridge + Vector3(0, 0, l), ridge + Vector3(0, 0, -l)]))
				faces.append(PackedVector3Array([Vector3(-w, 0, s * l), Vector3(w, 0, s * l), Vector3(w * 0.92, 0.7, s * l), ridge + Vector3(0, 0, s * l), Vector3(-w * 0.92, 0.7, s * l)]))
			_batch.add("cloth", MeshKit.convex(faces, Vector3(0, 0.8, 0)), Transform3D(b, o), col)
			_strut("wood", o + b * Vector3(0, high, -l - 0.25), o + b * Vector3(0, high, l + 0.25), 0.04, WOOD_DARK)
			for s: float in [-1.0, 1.0]:
				_part("cloth", o, b, Vector3(0, 0.85, s * (l + 0.012)), Vector3(0.9, 1.7, 0.02), col * 0.55)
				for t: float in [-1.0, 1.0]:
					_strut("wood", o + b * Vector3(t * w * 0.92, 0.7, s * l), o + b * Vector3(t * (w + 0.8), 0.02, s * (l + 0.1)), 0.012, Color(0.6, 0.52, 0.36))
		"hay":
			_prop_col("sand", o + Vector3(0, 0.6, 0), Vector3(1.4, 1.2, 1.3), yaw)
			var straw := Color(0.72, 0.57, 0.28) * (0.88 + 0.05 * (n % 5))
			_batch.add("cloth", MeshKit.cylinder(0.64, 0.64, 1.36, 18), Transform3D(b * Basis(Vector3.BACK, PI / 2), o + Vector3(0, 0.62, 0)), straw)
			for i in 3:
				_batch.add("cloth", MeshKit.cylinder(0.655, 0.655, 0.035, 18), Transform3D(b * Basis(Vector3.BACK, PI / 2), o + Vector3(0, 0.62, 0) + b * Vector3((i - 1) * 0.42, 0, 0)), straw * 0.55)
		"wreck":
			_truck(x, z, yaw, Color(0.10, 0.085, 0.075))
		"stump":
			_prop_cyl("wood", o + Vector3(0, 0.4, 0), 0.3, 0.8)
			_batch.add("bark", MeshKit.cylinder(0.24, 0.34, 0.8, 11), Transform3D(b, o + Vector3(0, 0.4, 0)), Color(0.30, 0.22, 0.15))
			_part("wood", o, b, Vector3(0.05, 0.86, 0), Vector3(0.1, 0.2, 0.16), Color(0.5, 0.38, 0.24), 0.02, Basis(Vector3.BACK, 0.4))
		_:
			super._thing(k, x, z, yaw, n)


## 田里的东西：垄沟、麦茬、弹坑。没有碰撞，薄薄一层
func _build_dressing() -> void:
	super._build_dressing()
	var g := RandomNumberGenerator.new()
	g.seed = build_seed + 77
	var high := WarPlan.HIGH * 0.1
	var flat := func(x: float, z: float, r: float) -> bool:
		for d: Vector2 in [Vector2.ZERO, Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
			if _at_cell(int((x + d.x) / CELL), int((z + d.y) / CELL)) != WarPlan.HIGH:
				return false
		return true
	var S := size_m()
	var z0 := (WarPlan.TOWN + 7) * CELL
	_batch.lod = MeshKit.Batch.DETAIL
	for i in 26:                                  # 弹坑：一圈翻起来的土，当中发黑
		var x := g.randf_range(8, S.x - 8)
		var z := g.randf_range(z0 + 16, z0 + 56)
		var r := g.randf_range(0.9, 1.7)
		if not flat.call(x, z, r + 0.4):
			continue
		var l := PackedVector2Array([Vector2(r * 1.5, 0.0), Vector2(r * 1.15, 0.07), Vector2(r * 0.95, 0.10), Vector2(r * 0.72, 0.045), Vector2(r * 0.4, 0.02), Vector2(0.0, 0.015)])
		_batch.add("ground", MeshKit.lathe(l, 14), Transform3D(Basis(Vector3.UP, g.randf() * TAU).scaled(Vector3(1, 1, g.randf_range(0.85, 1.1))), Vector3(x, high, z)), Color(EARTH * 0.75, 0.0))
	for i in 90:                                  # 垄：几条并排的土埂
		var x := g.randf_range(8, S.x - 8)
		var z := g.randf_range(z0 + 2, S.y - 12)
		var turn_ := posmod(int(x / 26.0) * 7 + int(z / 18.0) * 5 + build_seed, 5) % 2 == 0
		var long := g.randf_range(4.0, 8.0)
		if not flat.call(x, z, long * 0.6):
			continue
		for k in 4:
			_part("ground", Vector3(x, high, z), Basis(Vector3.UP, PI / 2 if turn_ else 0.0), Vector3((k - 1.5) * 0.8, 0.02, g.randf_range(-0.4, 0.4)), Vector3(0.34, 0.09, long), Color(EARTH * g.randf_range(1.0, 1.25), 0.0), 0.03)
	_batch.lod = MeshKit.Batch.MICRO
	for i in 900:                                 # 麦茬和枯草
		var x := g.randf_range(6, S.x - 6)
		var z := g.randf_range(z0, S.y - 6)
		if not flat.call(x, z, 0.3):
			continue
		var tone := Color(0.60, 0.50, 0.24).lerp(Color(0.44, 0.45, 0.18), g.randf() * 0.7)
		var h := g.randf_range(0.18, 0.42)
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		for k in 7:
			var a := g.randf() * TAU
			var root := Vector3(g.randf_range(-0.3, 0.3), 0, g.randf_range(-0.3, 0.3))
			var tip := root + Vector3(cos(a) * h * 0.4, h * g.randf_range(0.7, 1.1), sin(a) * h * 0.4)
			var w := Vector3(-sin(a), 0, cos(a)) * 0.018
			MeshKit._poly(vs, ns, PackedVector3Array([root - w, root + w, tip]), (tip - root).cross(w).normalized())
		ns.fill(Vector3.UP)
		_batch.add("leaf", MeshKit._commit(vs, ns), Transform3D(Basis.IDENTITY, Vector3(x, high, z)), tone * g.randf_range(0.85, 1.15))
	_batch.lod = MeshKit.Batch.SOLID


func menu_orbit() -> Dictionary:
	return {center = site_center(1) + Vector3.UP * 5.0, radius = 10.0, height = 4.0}


## 第 i 块阵地的名字：场子叫什么就叫什么
func sector_name(i: int) -> String:
	if i >= 7:
		return ["西战壕", "中战壕", "东战壕", "营地"][i - 7]
	var s: Array = war().sectors[i]
	for a: Array in areas:
		if a.slice(1) == s.slice(4, 8):
			return a[0]
	return ""
