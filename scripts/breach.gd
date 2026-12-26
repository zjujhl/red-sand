class_name Breach
extends Node3D
## 封死的门洞：遥控炸药、迫击炮、手雷能炸开。碎块全在一个网格里，飞散由顶点着色器算，
## 所以联机时只要传“第几处开了、炸点在哪”。原点在门洞地面正中，局部 z 是穿墙的方向。

const WIDE := 2.0
const HIGH := 2.7
const THICK := 0.26
const FLIGHT := 3.0               # 碎块几秒后都躺下了

var opened := false
var _body: StaticBody3D
var _link: NavigationLink3D
var _mat: ShaderMaterial
var _t := -1.0


func setup(m: GameMap, o: Vector3, yaw: float, scan: String, tint: Color, s: int) -> void:
	position = o
	rotation.y = yaw
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/breach.gdshader")
	_mat.set_shader_parameter("alb", load("res://assets/maps/mat/%s_a.jpg" % scan))
	_mat.set_shader_parameter("nrm", load("res://assets/maps/mat/%s_n.jpg" % scan))
	_mat.set_shader_parameter("size", GameMap.SCANS[scan][0])
	_mat.set_shader_parameter("mean", GameMap.SCANS[scan][1])
	_mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	if tint.get_luminance() > 0.45:          # 浅墙上白漆看不清，换红漆
		_mat.set_shader_parameter("paint", Color(0.66, 0.16, 0.09))
	_mat.set_shader_parameter("noise_tex", m._noise_tex)
	m._gi_params(_mat)
	var panel := MeshInstance3D.new()
	panel.mesh = _shards(s)
	panel.custom_aabb = AABB(Vector3(-6, 0, -6), Vector3(12, 5, 12))
	panel.material_override = _mat
	add_child(panel)
	_body = m._body("stone")
	m._col_box(_body, o + Vector3.UP * HIGH * 0.5, Vector3(WIDE, HIGH, THICK), yaw)
	_link = NavigationLink3D.new()
	_link.enabled = false
	_link.start_position = Vector3(0, 0.05, -0.85)
	_link.end_position = Vector3(0, 0.05, 0.85)
	add_child(_link)
	set_process(false)


## 炸开。at 是炸点；now 表示中途加入，直接看到炸完的样子
func blow(at: Vector3, now := false) -> void:
	opened = true
	var p := to_local(at)
	_mat.set_shader_parameter("hit", Vector3(clampf(p.x, -1.0, 1.0), clampf(p.y, 0.3, 2.0), 0.0))
	_mat.set_shader_parameter("push", -1.0 if p.z > 0.0 else 1.0)
	_t = FLIGHT if now else 0.001
	_mat.set_shader_parameter("t", _t)
	set_process(not now)
	_body.collision_layer = 0
	_link.enabled = true


## 重开一局时补回去
func mend() -> void:
	opened = false
	_mat.set_shader_parameter("t", 0.0)
	set_process(false)
	_body.collision_layer = 1
	_link.enabled = false


func _process(dt: float) -> void:
	_t += dt
	_mat.set_shader_parameter("t", _t)
	if _t > FLIGHT:
		set_process(false)


## 把墙板切成参差的碎块。CUSTOM0 = 碎块中心 xy、随机数、是不是正反面
static func _shards(s: int) -> ArrayMesh:
	const NX := 9
	const NY := 12
	var g := RandomNumberGenerator.new()
	g.seed = s
	var grid := {}
	for j in NY + 1:
		for i in NX + 1:
			var p := Vector2((float(i) / NX - 0.5) * WIDE, float(j) / NY * HIGH)
			if i > 0 and i < NX:
				p.x += g.randf_range(-0.42, 0.42) * WIDE / NX
			if j > 0 and j < NY:
				p.y += g.randf_range(-0.42, 0.42) * HIGH / NY
			grid[Vector2i(i, j)] = p
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	for j in NY:
		for i in NX:
			var q := [grid[Vector2i(i, j)], grid[Vector2i(i + 1, j)], grid[Vector2i(i + 1, j + 1)], grid[Vector2i(i, j + 1)]]
			var cuts := [[0, 1, 2, 3]]
			if g.randf() < 0.45:
				cuts = [[0, 1, 2], [0, 2, 3]] if g.randf() < 0.5 else [[0, 1, 3], [1, 2, 3]]
			for cut: Array in cuts:
				var poly := PackedVector2Array(cut.map(func(k: int) -> Vector2: return q[k]))
				var c := Vector2.ZERO
				for p in poly:
					c += p / poly.size()
				var id := g.randf()
				var n := poly.size()
				for side: float in [1.0, -1.0]:
					st.set_normal(Vector3(0, 0, side))
					st.set_custom(0, Color(c.x, c.y, id, 1.0))
					for k in range(1, n - 1):
						for v: int in ([0, k + 1, k] if side > 0.0 else [0, k, k + 1]):
							st.add_vertex(Vector3(poly[v].x, poly[v].y, side * THICK * 0.5))
				st.set_custom(0, Color(c.x, c.y, id, 0.0))
				for k in n:
					var a := poly[k]
					var b := poly[(k + 1) % n]
					var e := (b - a).normalized()
					st.set_normal(Vector3(e.y, -e.x, 0))
					var h := THICK * 0.5
					for v: Vector3 in [Vector3(a.x, a.y, h), Vector3(b.x, b.y, h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, -h)]:
						st.add_vertex(v)
	return st.commit()
