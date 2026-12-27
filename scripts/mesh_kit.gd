class_name MeshKit
extends RefCounted
## 程序化低多边形网格工具：倒角盒、柱体、材质缓存，以及按材质合批的 Batch。

static var _mesh_cache := {}
static var _mat_cache := {}


static func mat(color: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var key := "%s|%.3f|%.3f" % [color.to_html(), rough, metal]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_cache[key] = m
	return m


## 倒角盒，中心在原点。
static func bevel_box(size: Vector3, bevel := 0.02) -> ArrayMesh:
	var key := "b%.4v|%.4f" % [size, bevel]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.95)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for s: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = s
			var quad := PackedVector3Array()
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var p := Vector3.ZERO
				p[axis] = s * h[axis]
				p[u] = c.x * (h[u] - b)
				p[v] = c.y * (h[v] - b)
				quad.append(p)
			_poly(verts, norms, quad, n)
	if b > 0.0:
		# 12 条棱
		for axis in 3:
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			for su: float in [-1.0, 1.0]:
				for sv: float in [-1.0, 1.0]:
					var n := Vector3.ZERO
					n[u] = su
					n[v] = sv
					var quad := PackedVector3Array()
					for k: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]:
						var p := Vector3.ZERO
						p[axis] = k.x * (h[axis] - b)
						p[u] = su * (h[u] - (b if k.y > 0.5 else 0.0))
						p[v] = sv * (h[v] - (0.0 if k.y > 0.5 else b))
						quad.append(p)
					_poly(verts, norms, quad, n.normalized())
		# 8 个角
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var s := Vector3(sx, sy, sz)
					var tri := PackedVector3Array()
					for a in 3:
						var p := Vector3.ZERO
						for k in 3:
							p[k] = s[k] * (h[k] - (0.0 if k == a else b))
						tri.append(p)
					_poly(verts, norms, tri, s.normalized())
	var m := _commit(verts, norms)
	m.set_meta("box", size - Vector3.ONE * b)
	_mesh_cache[key] = m
	return m


## 沿 Y 轴的柱/锥台，中心在原点。
static func cylinder(r_top: float, r_bot: float, h: float, sides := 10) -> ArrayMesh:
	var key := "c%.4f|%.4f|%.4f|%d" % [r_top, r_bot, h, sides]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var top := PackedVector3Array()
	var bot := PackedVector3Array()
	for i in sides:
		var a := TAU * (i + 0.5) / sides
		var d := Vector3(cos(a), 0, sin(a))
		top.append(d * r_top + Vector3.UP * h * 0.5)
		bot.append(d * r_bot + Vector3.DOWN * h * 0.5)
	var slope := (r_bot - r_top) / maxf(h, 0.0001)
	for i in sides:
		var j := (i + 1) % sides
		var am := TAU * (i + 1.0) / sides
		var n := Vector3(cos(am), slope, sin(am)).normalized()
		if r_top <= 0.0001:
			_poly(verts, norms, PackedVector3Array([bot[i], bot[j], top[i]]), n)
		elif r_bot <= 0.0001:
			_poly(verts, norms, PackedVector3Array([bot[i], top[j], top[i]]), n)
		else:
			_poly(verts, norms, PackedVector3Array([bot[i], bot[j], top[j], top[i]]), n)
	if r_top > 0.0001:
		_poly(verts, norms, top, Vector3.UP)
	if r_bot > 0.0001:
		_poly(verts, norms, bot, Vector3.DOWN)
	var m := _commit(verts, norms)
	if sides < 7 and h > 0.3:
		m.set_meta("pole", [r_top, r_bot, h])
	_mesh_cache[key] = m
	return m


## 任意凸多边形面表：faces 为 Array[PackedVector3Array]，法线自动朝外（相对 center）。
static func convex(faces: Array, center := Vector3.ZERO) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for f: PackedVector3Array in faces:
		var n := (f[1] - f[0]).cross(f[2] - f[0]).normalized()
		if n.dot(f[0] - center) < 0.0:
			n = -n
		_poly(verts, norms, f, n)
	return _commit(verts, norms)


## 半圆板（门楣），圆心在原点，向 +y 隆起，厚度沿 z。
static func half_disc(r: float, depth: float, sides := 12) -> ArrayMesh:
	var key := "h%.4f|%.4f|%d" % [r, depth, sides]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for f: float in [-1.0, 1.0]:
		var ring := PackedVector3Array()
		for i in sides + 1:
			var a := PI * i / sides
			ring.append(Vector3(cos(a) * r, sin(a) * r, f * depth * 0.5))
		_poly(verts, norms, ring, Vector3(0, 0, f))
	for i in sides:
		var a0 := PI * i / sides
		var a1 := PI * (i + 1) / sides
		var p0 := Vector3(cos(a0) * r, sin(a0) * r, 0)
		var p1 := Vector3(cos(a1) * r, sin(a1) * r, 0)
		var d := Vector3(0, 0, depth * 0.5)
		_poly(verts, norms, PackedVector3Array([p0 - d, p1 - d, p1 + d, p0 + d]), (p0 + p1).normalized())
	var m := _commit(verts, norms)
	_mesh_cache[key] = m
	return m


## 拱腹填充：跨度沿 x，顶边 y=0，两端下垂 rise，中央收到 0。
static func arch(span: float, rise: float, depth: float, sides := 16) -> ArrayMesh:
	var key := "a%.4f|%.4f|%.4f|%d" % [span, rise, depth, sides]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var pts: Array[Vector2] = []
	for i in sides + 1:
		var a := PI * i / sides
		pts.append(Vector2(-cos(a) * span * 0.5, (sin(a) - 1.0) * rise - 0.004))
	for i in sides:
		var a := pts[i]
		var b := pts[i + 1]
		for f: float in [-1.0, 1.0]:
			var z := f * depth * 0.5
			_poly(verts, norms, PackedVector3Array([Vector3(a.x, a.y, z), Vector3(b.x, b.y, z), Vector3(b.x, 0, z), Vector3(a.x, 0, z)]), Vector3(0, 0, f))
		var t := b - a
		_poly(verts, norms, PackedVector3Array([Vector3(a.x, a.y, -depth * 0.5), Vector3(b.x, b.y, -depth * 0.5), Vector3(b.x, b.y, depth * 0.5), Vector3(a.x, a.y, depth * 0.5)]), Vector3(t.y, -t.x, 0).normalized())
	var m := _commit(verts, norms)
	_mesh_cache[key] = m
	return m


## 旋转体：profile 为 (半径, 高度)，自下而上；法线沿断面平滑。穹顶、尖顶、水罐都用它。
static func lathe(profile: PackedVector2Array, sides := 20) -> ArrayMesh:
	var key := "l%s|%d" % [profile, sides]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var ns := PackedVector2Array()
	for i in profile.size():
		var t := profile[mini(i + 1, profile.size() - 1)] - profile[maxi(i - 1, 0)]
		ns.append(Vector2(t.y, -t.x).normalized())
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in profile.size() - 1:
		for j in sides:
			for k: Vector2i in [Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)]:
				var a := TAU * (j + k.y) / sides
				var d := Vector3(cos(a), 0, sin(a))
				verts.append(d * profile[i + k.x].x + Vector3.UP * profile[i + k.x].y)
				norms.append((d * ns[i + k.x].x + Vector3.UP * ns[i + k.x].y).normalized())
	var m := _commit(verts, norms)
	_mesh_cache[key] = m
	return m


## 凸多边形扇形三角化；按 Godot 约定（正面顺时针）自动校正绕序。
static func _poly(verts: PackedVector3Array, norms: PackedVector3Array, p: PackedVector3Array, n: Vector3) -> void:
	var area := Vector3.ZERO
	for i in range(1, p.size() - 1):
		area += (p[i] - p[0]).cross(p[i + 1] - p[0])
	var flip := area.dot(n) > 0.0
	for i in range(1, p.size() - 1):
		verts.append(p[0])
		if flip:
			verts.append(p[i + 1])
			verts.append(p[i])
		else:
			verts.append(p[i])
			verts.append(p[i + 1])
		norms.append(n)
		norms.append(n)
		norms.append(n)


static func _commit(verts: PackedVector3Array, norms: PackedVector3Array) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## 合批器：同材质、同区块的网格并成一个 MeshInstance3D，颜色走顶点色。
## lod 决定阴影与可视距离：SOLID 投影；DETAIL 不投影、中距离淘汰；MICRO 不投影、近距离淘汰；FAR 远景，不投影。
class Batch:
	enum { SOLID, DETAIL, MICRO, FAR }
	const CHUNK := 16.0
	var lod := SOLID
	var nodes: Array[Array] = [[], [], [], []]
	var _mats := {}
	var _bins := {}
	var _arrays := {}
	## 需要 UV 的材质：键 -> true 为绕轴展开（树干），false 为按构件长边展开（木纹顺着木料走）
	var uv_keys := {}
	var _uvs := {}
	## 影子另用一份简单的网格：盒子不带倒角、细杆只有三面，一块地方所有材质合成一件。大图里影子占大半开销
	var lean := false
	var _shade := {}
	var _dark := {}

	func material(key: String, m: Material) -> void:
		_mats[key] = m

	func add(key: String, mesh: ArrayMesh, xf: Transform3D, color := Color.WHITE) -> void:
		var chunk := CHUNK * 4.0 if lod == FAR else CHUNK
		var bin := "%s|%d|%d|%d" % [key, lod, floori(xf.origin.x / chunk), floori(xf.origin.z / chunk)]
		if not _bins.has(bin):
			_bins[bin] = {key = key, lod = lod, v = PackedVector3Array(), n = PackedVector3Array(), c = PackedColorArray(), uv = PackedVector2Array()}
		if not _arrays.has(mesh):
			_arrays[mesh] = mesh.surface_get_arrays(0)
		var src: Array = _arrays[mesh]
		if lean and lod == SOLID and key != "leaf":
			var at := Vector2i(floori(xf.origin.x / chunk), floori(xf.origin.z / chunk))
			if not _shade.has(at):
				_shade[at] = PackedVector3Array()
			if key != "snow":                       # 雪都铺在别的东西上，影子一样
				_shade[at].append_array(xf * _simple(mesh, src))
		var b: Dictionary = _bins[bin]
		var v: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		b.v.append_array(xf * v)
		b.n.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (src[Mesh.ARRAY_NORMAL] as PackedVector3Array))
		var c := PackedColorArray()
		c.resize(v.size())
		c.fill(color)
		b.c.append_array(c)
		if uv_keys.has(key):
			if not _uvs.has(mesh):
				_uvs[mesh] = _unwrap(v, src[Mesh.ARRAY_NORMAL], uv_keys[key])
			# 每个构件取贴图的不同位置，避免相邻木板花纹相同
			var o := xf.origin * 7.31
			var off := Vector2(fposmod(o.x + o.y * 3.7 + o.z * 1.9, 5.0), fposmod(o.z * 2.3 - o.x + o.y, 5.0))
			b.uv.append_array(Transform2D(0.0, off) * (_uvs[mesh] as PackedVector2Array))

	## 以米为单位的展开：V 沿最长轴，U 沿面内另一方向。
	func _unwrap(v: PackedVector3Array, nn: PackedVector3Array, wrap: bool) -> PackedVector2Array:
		var out := PackedVector2Array()
		out.resize(v.size())
		if v.is_empty():
			return out
		var box := AABB(v[0], Vector3.ZERO)
		for p in v:
			box = box.expand(p)
		var g := 1 if wrap else box.size.max_axis_index()
		var x := (g + 1) % 3
		var z := (g + 2) % 3
		for i in v.size():
			var p := v[i]
			if wrap:
				out[i] = Vector2(atan2(p[x], p[z]) * 0.2, p[g])
				continue
			var a := nn[i].abs()
			if a[g] > maxf(a[x], a[z]):
				out[i] = Vector2(p[x], p[z])
			else:
				out[i] = Vector2(p[z] if a[x] > a[z] else p[x], p[g])
		if wrap:   # 跨过 ±π 的三角面接回去
			for i in range(0, v.size(), 3):
				var m := maxf(out[i].x, maxf(out[i + 1].x, out[i + 2].x))
				for k in 3:
					if m - out[i + k].x > PI * 0.2:
						out[i + k].x += TAU * 0.2
		return out

	func _simple(mesh: ArrayMesh, src: Array) -> PackedVector3Array:
		if not _dark.has(mesh):
			if mesh.has_meta("box"):
				_dark[mesh] = MeshKit.bevel_box(mesh.get_meta("box"), 0.0).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			elif mesh.has_meta("pole"):
				var p: Array = mesh.get_meta("pole")
				_dark[mesh] = (MeshKit.cylinder(p[0], p[1], p[2], 3).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).slice(0, 18)
			else:
				_dark[mesh] = src[Mesh.ARRAY_VERTEX]
		return _dark[mesh]

	func box(key: String, center: Vector3, size: Vector3, color := Color.WHITE, bevel := 0.0, basis := Basis.IDENTITY) -> void:
		add(key, MeshKit.bevel_box(size, bevel), Transform3D(basis, center), color)

	func flush(parent: Node3D) -> void:
		for bin: String in _bins:
			var b: Dictionary = _bins[bin]
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = b.v
			arr[Mesh.ARRAY_NORMAL] = b.n
			arr[Mesh.ARRAY_COLOR] = b.c
			if uv_keys.has(b.key):
				arr[Mesh.ARRAY_TEX_UV] = b.uv
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			m.surface_set_material(0, _mats[b.key])
			var mi := MeshInstance3D.new()
			mi.name = "Batch_" + bin.replace("|", "_")
			mi.mesh = m
			if b.lod != SOLID or lean and b.key != "leaf":
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mi)
			nodes[b.lod].append(mi)
		for at: Vector2i in _shade:
			if _shade[at].is_empty():
				continue
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = _shade[at]
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var mi := MeshInstance3D.new()
			mi.name = "Shade_%d_%d" % [at.x, at.y]
			mi.mesh = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			parent.add_child(mi)
		_shade.clear()
		_dark.clear()
		_bins.clear()
		_arrays.clear()
