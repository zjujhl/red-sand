class_name Landmarks
extends RefCounted
## 新镇子正中的地标：立在一块实心房屋上，从街上抬头就能看见，也用来给附近的街取名。

const NAMES := {minaret = "宣礼塔", clock = "钟楼", tank = "水塔", wind = "风塔", dome = "圆顶", steeple = "教堂", watch = "瞭望塔", mill = "风车"}
const FOR := {sand = ["minaret", "clock", "tank", "wind", "dome"], snow = ["steeple", "clock", "tank", "watch", "mill"]}

const DARK := Color(0.03, 0.03, 0.035, 0.0)
const BRASS := Color(0.45, 0.32, 0.08, 0.0)


## o 是占地中心（地面），w 是占地边长（米）。wall 是墙面材质名，col 墙色，trim 石料色，top 尖顶漆色
static func build(m: GameMap, kind: String, o: Vector3, w: float, wall: String, col: Color, trim: Color, top: Color) -> void:
	match kind:
		"minaret":
			_minaret(m, o, minf(w, 4.6), wall, col, trim, top)
		"clock", "steeple":
			_clock(m, o, minf(w, 4.6), wall, col, trim, top, 9.0 if kind == "steeple" else 4.2)
		"tank":
			_tank(m, o, top)
		"wind":
			_wind(m, o, minf(w, 5.0), wall, col, trim)
		"dome":
			_dome(m, o, w, wall, col, trim, top)
		"watch":
			_watch(m, o, trim)
		"mill":
			_mill(m, o, wall, col, trim)


static func _put(m: GameMap, key: String, mesh: ArrayMesh, p: Vector3, col: Color, bs := Basis.IDENTITY) -> void:
	m._batch.add(key, mesh, Transform3D(bs, p), col)


## 金顶针
static func _finial(m: GameMap, p: Vector3) -> void:
	_put(m, "metal", MeshKit.lathe(PackedVector2Array([Vector2(0.05, 0), Vector2(0.20, 0.18), Vector2(0.05, 0.38), Vector2(0.13, 0.52), Vector2(0.04, 0.68), Vector2(0.0, 1.5)]), 10), p, BRASS)


## 葱头顶：r 为底半径
static func _onion(m: GameMap, p: Vector3, r: float, h: float, col: Color, key := "metal") -> void:
	var l := PackedVector2Array()
	for i in 13:
		var t := i / 12.0
		l.append(Vector2(r * (0.86 + 0.30 * sin(minf(t * 2.4, 1.0) * PI)) * sqrt(maxf(1.0 - pow(t, 1.7), 0.0)), h * t))
	_put(m, key, MeshKit.lathe(l, 24), p, col)
	_finial(m, p + Vector3.UP * (h - 0.1))


## 圆拱窗洞：深色的底加一圈石边
static func _arch(m: GameMap, q: Vector3, bs: Basis, at: Vector3, w: float, h: float, trim: Color) -> void:
	m._part("paint", q, bs, at + Vector3(0, 0, -0.02), Vector3(w, h, 0.12), DARK)
	_put(m, "plaster", MeshKit.half_disc(w * 0.5 + 0.14, 0.16, 14), q + bs * (at + Vector3(0, h * 0.5, 0.02)), trim, bs)
	_put(m, "paint", MeshKit.half_disc(w * 0.5, 0.20, 14), q + bs * (at + Vector3(0, h * 0.5, 0.02)), DARK, bs)
	for sx: float in [-1.0, 1.0]:
		m._part("plaster", q, bs, at + Vector3(sx * (w * 0.5 + 0.07), 0, 0.03), Vector3(0.14, h, 0.16), trim, 0.01)


## 宣礼塔：方座、八角身、两层挑台、葱头顶
static func _minaret(m: GameMap, o: Vector3, w: float, wall: String, col: Color, trim: Color, top: Color) -> void:
	m._batch.box(wall, o + Vector3(0, 5.5, 0), Vector3(w, 11.0, w), col)
	m._batch.box("plaster", o + Vector3(0, 11.05, 0), Vector3(w + 0.4, 0.3, w + 0.4), trim, 0.05)
	for i in 4:
		var bs := Basis(Vector3.UP, i * PI / 2)
		_arch(m, o + bs.z * w * 0.5, bs, Vector3(0, 9.3, 0), 1.1, 1.7, trim)
	var r := w * 0.36
	_put(m, wall, MeshKit.cylinder(r * 0.94, r, 7.0, 8), o + Vector3(0, 14.6, 0), col)
	for y: float in [18.2, 22.6]:
		var rr := r * (1.0 if y < 20.0 else 0.72)
		_put(m, "plaster", MeshKit.lathe(PackedVector2Array([Vector2(rr * 0.9, -1.0), Vector2(rr * 1.15, -0.55), Vector2(rr * 1.5, -0.12), Vector2(rr * 1.55, 0.0), Vector2(rr * 1.55, 0.14), Vector2(0, 0.14)]), 16), o + Vector3(0, y, 0), trim)
		for k in 16:
			var a := TAU * k / 16.0
			m._batch.box("wood", o + Vector3(cos(a) * rr * 1.46, y + 0.55, sin(a) * rr * 1.46), Vector3(0.07, 0.85, 0.07), GameMap.WOOD_DARK)
		_put(m, "wood", MeshKit.lathe(PackedVector2Array([Vector2(rr * 1.42, 0), Vector2(rr * 1.52, 0), Vector2(rr * 1.52, 0.08), Vector2(rr * 1.42, 0.08), Vector2(rr * 1.42, 0)]), 16), o + Vector3(0, y + 0.95, 0), GameMap.WOOD_DARK)
	_put(m, wall, MeshKit.cylinder(r * 0.66, r * 0.70, 4.2, 8), o + Vector3(0, 20.4, 0), col)
	for k in 8:
		var a := TAU * k / 8.0
		_put(m, "plaster", MeshKit.cylinder(0.09, 0.09, 1.9, 8), o + Vector3(cos(a) * r * 0.52, 23.6, sin(a) * r * 0.52), trim)
	_put(m, "plaster", MeshKit.cylinder(r * 0.74, r * 0.66, 0.25, 16), o + Vector3(0, 24.65, 0), trim)
	_onion(m, o + Vector3(0, 24.7, 0), r * 0.62, 2.4, top)


## 钟楼：四面钟、钟窗、坡顶；尖顶高就是教堂
static func _clock(m: GameMap, o: Vector3, w: float, wall: String, col: Color, trim: Color, top: Color, spire: float) -> void:
	m._batch.box(wall, o + Vector3(0, 8.0, 0), Vector3(w, 16.0, w), col)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			for i in 20:
				var a := 0.62 if i % 2 else 0.42
				m._batch.box("plaster", o + Vector3(sx * (w * 0.5 - a * 0.5 + 0.05), 0.4 + i * 0.8, sz * (w * 0.5 - (1.04 - a) * 0.5 + 0.05)), Vector3(a, 0.74, 1.04 - a), trim, 0.02)
	for y: float in [8.0, 11.7, 16.0]:
		m._batch.box("plaster", o + Vector3(0, y, 0), Vector3(w + 0.45, 0.28, w + 0.45), trim, 0.05)
	for side in 4:
		var bs := Basis(Vector3.UP, side * PI / 2)
		var q := o + bs.z * w * 0.5
		for sx: float in [-0.21, 0.21]:
			_arch(m, q, bs, Vector3(sx * w * 0.8, 13.6, 0), 0.9, 2.2, trim)
		_put(m, "plaster", MeshKit.cylinder(1.08, 1.08, 0.10, 28), q + bs * Vector3(0, 9.85, 0.03), trim, bs * Basis(Vector3.RIGHT, PI / 2))
		_put(m, "paint", MeshKit.cylinder(0.94, 0.94, 0.10, 28), q + bs * Vector3(0, 9.85, 0.06), Color(0.80, 0.77, 0.68), bs * Basis(Vector3.RIGHT, PI / 2))
		for k in 12:
			var a := k * TAU / 12.0
			m._part("metal", q, bs, Vector3(sin(a) * 0.76, 9.85 + cos(a) * 0.76, 0.12), Vector3(0.05, 0.18, 0.02), DARK, 0.0, Basis(Vector3.BACK, -a))
		m._part("metal", q, bs, Vector3(0.17, 10.0, 0.135), Vector3(0.05, 0.46, 0.02), DARK, 0.0, Basis(Vector3.BACK, -0.85))
		m._part("metal", q, bs, Vector3(-0.26, 10.03, 0.145), Vector3(0.035, 0.66, 0.02), DARK, 0.0, Basis(Vector3.BACK, 0.97))
	var r := w * 0.5 + 0.35
	var ring := PackedVector3Array()
	for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		ring.append(Vector3(k.x * r, 0, k.y * r))
	var faces := []
	for i in 4:
		faces.append(PackedVector3Array([ring[i], ring[(i + 1) % 4], Vector3(0, spire, 0)]))
	_put(m, "metal", MeshKit.convex(faces, Vector3.UP * 0.5), o + Vector3(0, 16.1, 0), top)
	_finial(m, o + Vector3(0, 16.0 + spire, 0))


## 铁架水塔：四条腿、斜撑、铆钉罐、梯子
static func _tank(m: GameMap, o: Vector3, top: Color) -> void:
	var iron := Color(0.20, 0.17, 0.15, 0.7)
	var foot := func(k: int, y: float) -> Vector3:
		var a := PI / 4 + k * PI / 2
		return o + Vector3(cos(a), 0, sin(a)) * lerpf(2.7, 1.9, y / 13.0) + Vector3.UP * y
	for k in 4:
		m._strut("metal", foot.call(k, 0.0), foot.call(k, 13.0), 0.13, iron)
		for y: float in [5.5, 8.0, 10.5]:
			m._strut("metal", foot.call(k, y), foot.call(k + 1, y), 0.06, iron)
			m._strut("metal", foot.call(k, y), foot.call(k + 1, y + 2.5), 0.035, iron)
			m._strut("metal", foot.call(k + 1, y), foot.call(k, y + 2.5), 0.035, iron)
	var body := Color(top, 0.55)
	_put(m, "metal", MeshKit.lathe(PackedVector2Array([Vector2(0.0, 11.4), Vector2(1.0, 11.7), Vector2(2.0, 12.4), Vector2(2.55, 13.2), Vector2(2.6, 13.4), Vector2(2.6, 17.4)]), 28), o, body)
	for y: float in [13.4, 14.7, 16.0, 17.3]:
		_put(m, "metal", MeshKit.cylinder(2.66, 2.66, 0.10, 28), o + Vector3.UP * y, body * 0.9)
	_put(m, "metal", MeshKit.lathe(PackedVector2Array([Vector2(2.95, 17.35), Vector2(1.6, 18.3), Vector2(0.35, 19.0), Vector2(0.0, 19.05)]), 28), o, Color(top * 0.75, 0.7))
	_finial(m, o + Vector3.UP * 18.9)
	_put(m, "metal", MeshKit.lathe(PackedVector2Array([Vector2(2.6, 13.0), Vector2(3.35, 13.0), Vector2(3.35, 13.1), Vector2(2.6, 13.1)]), 28), o, iron)
	for k in 20:
		var a := TAU * k / 20.0
		m._batch.box("metal", o + Vector3(cos(a) * 3.3, 13.55, sin(a) * 3.3), Vector3(0.05, 0.9, 0.05), iron)
	_put(m, "metal", MeshKit.lathe(PackedVector2Array([Vector2(3.27, 14.0), Vector2(3.33, 14.0), Vector2(3.33, 14.06), Vector2(3.27, 14.06), Vector2(3.27, 14.0)]), 28), o, iron)
	_put(m, "metal", MeshKit.cylinder(0.28, 0.28, 11.6, 12), o + Vector3.UP * 5.8, iron)
	for sx: float in [-0.25, 0.25]:
		m._strut("metal", o + Vector3(sx, 5.0, 2.9), o + Vector3(sx, 17.4, 2.75), 0.03, iron)
	for i in 34:
		m._batch.box("metal", o + Vector3(0, 5.2 + i * 0.36, 2.88 - i * 0.004), Vector3(0.5, 0.03, 0.03), iron)


## 风塔：方塔顶上一排排竖口，插着横木
static func _wind(m: GameMap, o: Vector3, w: float, wall: String, col: Color, trim: Color) -> void:
	m._batch.box(wall, o + Vector3(0, 7.5, 0), Vector3(w, 15.0, w), col)
	m._batch.box("plaster", o + Vector3(0, 9.6, 0), Vector3(w + 0.3, 0.24, w + 0.3), trim, 0.04)
	for side in 4:
		var bs := Basis(Vector3.UP, side * PI / 2)
		var q := o + bs.z * w * 0.5
		for k in 4:
			var x := (k - 1.5) * w * 0.22
			m._part("paint", q, bs, Vector3(x, 12.2, -0.02), Vector3(w * 0.13, 4.2, 0.1), DARK)
			m._part("plaster", q, bs, Vector3(x + w * 0.11, 12.2, 0.09), Vector3(w * 0.08, 4.5, 0.2), Color(col, 0.0))
		m._part("plaster", q, bs, Vector3(-w * 0.44, 12.2, 0.09), Vector3(w * 0.08, 4.5, 0.2), Color(col, 0.0))
		for y: float in [7.4, 10.4, 14.5]:
			for k in 5:
				_put(m, "wood", MeshKit.cylinder(0.075, 0.075, 1.3, 7), q + bs * Vector3((k - 2) * w * 0.21, y, 0.3), GameMap.WOOD_DARK, bs * Basis(Vector3.RIGHT, PI / 2))
	m._batch.box("plaster", o + Vector3(0, 15.1, 0), Vector3(w + 0.45, 0.35, w + 0.45), trim, 0.05)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_put(m, "plaster", MeshKit.cylinder(0.0, 0.32, 1.1, 4), o + Vector3(sx * w * 0.5, 15.8, sz * w * 0.5), trim)


## 大圆顶：八角鼓座加一圈小窗
static func _dome(m: GameMap, o: Vector3, w: float, wall: String, col: Color, trim: Color, top: Color) -> void:
	var r := w * 0.52
	m._batch.box(wall, o + Vector3(0, 5.0, 0), Vector3(w, 10.0, w), col)
	m._batch.box("plaster", o + Vector3(0, 10.0, 0), Vector3(w + 0.4, 0.3, w + 0.4), trim, 0.05)
	_put(m, wall, MeshKit.cylinder(r, r, 2.6, 16), o + Vector3(0, 11.3, 0), col)
	for k in 8:
		var bs := Basis(Vector3.UP, TAU * k / 8.0)
		_arch(m, o + bs.z * (r * 0.985), bs, Vector3(0, 11.0, 0), r * 0.26, 0.9, trim)
	_put(m, "plaster", MeshKit.cylinder(r * 1.07, r * 1.02, 0.3, 24), o + Vector3(0, 12.7, 0), trim)
	_onion(m, o + Vector3(0, 12.8, 0), r * 0.92, r * 1.45, top)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_put(m, wall, MeshKit.cylinder(0.42, 0.46, 3.0, 8), o + Vector3(sx * w * 0.45, 11.5, sz * w * 0.45), col)
			_onion(m, o + Vector3(sx * w * 0.45, 13.0, sz * w * 0.45), 0.44, 0.9, top)


## 木瞭望塔：四柱、斜撑、带顶的岗亭
static func _watch(m: GameMap, o: Vector3, trim: Color) -> void:
	var wood := Color(0.30, 0.20, 0.13, 0.3)
	var leg := func(k: int, y: float) -> Vector3:
		var a := PI / 4 + k * PI / 2
		return o + Vector3(cos(a), 0, sin(a)) * lerpf(2.8, 1.9, y / 12.5) + Vector3.UP * y
	for k in 4:
		m._strut("wood", leg.call(k, 0.0), leg.call(k, 15.4), 0.15, wood)
		for y: float in [4.6, 7.2, 9.8]:
			m._strut("wood", leg.call(k, y), leg.call(k + 1, y), 0.09, wood)
			m._strut("wood", leg.call(k, y), leg.call(k + 1, y + 2.6), 0.07, wood)
	m._batch.box("wood", o + Vector3(0, 12.5, 0), Vector3(4.6, 0.22, 4.6), wood)
	for side in 4:
		var bs := Basis(Vector3.UP, side * PI / 2)
		for k in 14:
			m._part("wood", o, bs, Vector3((k - 6.5) * 0.31, 13.1, 2.15), Vector3(0.29, 1.1, 0.06), wood * (0.85 + 0.08 * (k % 4)))
		m._part("wood", o, bs, Vector3(0, 13.7, 2.18), Vector3(4.4, 0.12, 0.16), wood * 1.2)
		for sx: float in [-1.0, 1.0]:
			m._part("wood", o, bs, Vector3(sx * 1.95, 14.4, 2.0), Vector3(0.16, 3.7, 0.16), wood)
	var ring := PackedVector3Array([Vector3(-2.9, 0, -2.9), Vector3(2.9, 0, -2.9), Vector3(2.9, 0, 2.9), Vector3(-2.9, 0, 2.9)])
	var faces := [ring]
	for i in 4:
		faces.append(PackedVector3Array([ring[i], ring[(i + 1) % 4], Vector3(0, 1.9, 0)]))
	_put(m, "wood", MeshKit.convex(faces, Vector3.UP * 0.5), o + Vector3(0, 16.1, 0), wood)
	m._strut("metal", o + Vector3(0, 17.9, 0), o + Vector3(0, 20.4, 0), 0.03, trim)


## 风车磨坊：圆石塔、木帽、四片帆架
static func _mill(m: GameMap, o: Vector3, wall: String, col: Color, trim: Color) -> void:
	_put(m, wall, MeshKit.cylinder(1.9, 2.75, 14.0, 20), o + Vector3(0, 7.0, 0), col)
	_put(m, "plaster", MeshKit.cylinder(2.1, 2.05, 0.35, 20), o + Vector3(0, 14.0, 0), trim)
	_put(m, "wood", MeshKit.lathe(PackedVector2Array([Vector2(2.35, 14.1), Vector2(1.9, 15.3), Vector2(0.9, 16.5), Vector2(0.0, 16.9)]), 20), o, Color(0.26, 0.17, 0.11))
	for k in 4:
		var b2 := Basis(Vector3.UP, k * PI / 2 + 0.6)
		_arch(m, o + b2.z * 2.18, b2, Vector3(0, 10.6, 0), 0.6, 0.9, trim)
	var bs := Basis(Vector3.UP, 0.6)
	var hub := o + Vector3(0, 14.9, 0) + bs.z * 2.9
	m._strut("wood", o + Vector3(0, 14.9, 0), hub + bs.z * 0.3, 0.16, GameMap.WOOD_DARK)
	for k in 4:
		var t := bs * Basis(Vector3.BACK, k * PI / 2 + 0.35)
		m._part("wood", hub, t, Vector3(0, 3.6, 0), Vector3(0.16, 7.2, 0.14), GameMap.WOOD_DARK * 1.3)
		for i in 9:
			m._part("wood", hub, t, Vector3(0.55, 1.6 + i * 0.66, 0.02), Vector3(1.2, 0.06, 0.05), GameMap.WOOD_DARK * 1.4)
		m._part("wood", hub, t, Vector3(1.12, 4.25, 0.02), Vector3(0.06, 5.5, 0.05), GameMap.WOOD_DARK * 1.4)
		m._part("cloth", hub, t, Vector3(0.62, 4.25, -0.02), Vector3(0.95, 5.2, 0.015), Color(0.62, 0.58, 0.50))
