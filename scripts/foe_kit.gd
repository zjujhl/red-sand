class_name FoeKit
extends Node3D
## 特殊敌人身上的东西：天线背包、猎手的兜帽、盾牌、指挥官的重甲。跟着骨骼走，一眼认得出是谁。

const STEEL := Color(0.24, 0.26, 0.28)
const SHIELD_W := 0.62            # 盾的宽，与命中判定一致（Character.shield_hit）

var id := ""
var chest := Node3D.new()        # 跟着胸口
var head := Node3D.new()         # 跟着头
var hand := Node3D.new()         # 盾：跟着身体，换弹时放到一边
var plates: Array[Node3D] = []   # 屠夫的重甲，打到一半会掉
var _down := 0.0

func setup(what: String) -> void:
	id = what
	for n: Node3D in [chest, head, hand]:
		add_child(n)
	match id:
		"radio":
			_box(chest, Vector3(0.30, 0.40, 0.17), Vector3(0, 0.0, 0.235), Color(0.17, 0.20, 0.12))
			_box(chest, Vector3(0.24, 0.10, 0.18), Vector3(0, 0.16, 0.24), Color(0.09, 0.10, 0.08))
			_box(chest, Vector3(0.05, 0.03, 0.02), Vector3(0.07, 0.17, 0.335), Color(0.2, 1.0, 0.35), 2.0)
			_rod(chest, 0.012, 1.15, Vector3(-0.11, 0.76, 0.25), Color(0.05, 0.05, 0.05))
			_rod(chest, 0.028, 0.10, Vector3(-0.11, 0.24, 0.25), Color(0.05, 0.05, 0.05))
			_box(chest, Vector3(0.10, 0.07, 0.004), Vector3(-0.055, 1.28, 0.25), Color(0.85, 0.32, 0.08))      # 天线顶上的小旗，掩体后面也露得出来
		"hunter":
			_cape(chest, Color(0.20, 0.21, 0.13))
			_hood(head, Color(0.22, 0.23, 0.15))
		"ying":
			_cape(chest, Color(0.10, 0.10, 0.12))
			_hood(head, Color(0.12, 0.12, 0.14))
			_box(chest, Vector3(0.30, 0.05, 0.02), Vector3(0, 0.12, -0.17), Color(0.62, 0.10, 0.06))
		"shield":
			var s := _box(hand, Vector3(SHIELD_W, 1.44, 0.035), Vector3.ZERO, STEEL)
			s.material_override.roughness = 0.45
			for x: float in [-1.0, 1.0]:
				_box(hand, Vector3(0.03, 1.46, 0.055), Vector3(x * SHIELD_W * 0.5, 0, 0), Color(0.05, 0.05, 0.05))
			for y: float in [-1.0, 1.0]:
				_box(hand, Vector3(SHIELD_W + 0.03, 0.03, 0.055), Vector3(0, y * 0.72, 0), Color(0.05, 0.05, 0.05))
			_box(hand, Vector3(0.44, 0.15, 0.05), Vector3(0, 0.56, -0.004), Color(0.05, 0.09, 0.11)).material_override.roughness = 0.12      # 观察窗
			_box(hand, Vector3(0.24, 0.24, 0.05), Vector3(0.10, 0.31, -0.004), Color(0.03, 0.03, 0.03))      # 射击口
			_box(hand, Vector3(SHIELD_W - 0.04, 0.10, 0.045), Vector3(0, -0.10, -0.002), Color(0.72, 0.22, 0.05))      # 橙色横条，远处一眼看见
		"tu":
			for q: Array in [[Vector3(0.46, 0.36, 0.10), Vector3(0, -0.01, -0.215)], [Vector3(0.36, 0.20, 0.08), Vector3(0, -0.27, -0.20)], [Vector3(0.40, 0.44, 0.09), Vector3(0, -0.04, 0.115)], [Vector3(0.30, 0.13, 0.20), Vector3(0, 0.20, -0.11)]]:
				var p := _box(chest, q[0], q[1], Color(0.11, 0.10, 0.10))
				p.material_override.metallic = 0.5
				p.material_override.roughness = 0.55
				plates.append(p)
			for x: float in [-0.12, 0.0, 0.12]:
				plates.append(_box(chest, Vector3(0.05, 0.30, 0.02), Vector3(x, -0.01, -0.262), Color(0.45, 0.07, 0.04)))
			for q: Array in [[Vector3(0.27, 0.27, 0.31), Vector3(0, 0.045, 0.012)], [Vector3(0.225, 0.25, 0.27), Vector3(0, -0.055, -0.022)]]:       # 整个包住的钢盔，只留一条缝
				_egg(head, q[0], q[1], Color(0.17, 0.16, 0.16))
			_box(head, Vector3(0.17, 0.034, 0.05), Vector3(0, -0.01, -0.135), Color(0.01, 0.01, 0.01)).material_override.roughness = 0.2
			_box(head, Vector3(0.20, 0.018, 0.05), Vector3(0, 0.018, -0.132), Color(0.10, 0.10, 0.10))
			for x: float in [-1.0, 1.0]:
				plates.append(_egg(chest, Vector3(0.21, 0.19, 0.25), Vector3(x * 0.215, 0.165, 0.01), Color(0.11, 0.10, 0.10)))

func _egg(to: Node3D, size: Vector3, at: Vector3, col: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var e := SphereMesh.new()
	e.radius = 0.5
	e.height = 1.0
	e.radial_segments = 20
	e.rings = 10
	m.mesh = e
	_mat(m, col)
	m.material_override.roughness = 0.45
	m.scale = size
	m.position = at
	to.add_child(m)
	return m

func _box(to: Node3D, size: Vector3, at: Vector3, col: Color, glow := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = MeshKit.bevel_box(size, minf(size.x, minf(size.y, size.z)) * 0.25)
	_mat(m, col, glow)
	m.position = at
	to.add_child(m)
	return m

func _mat(m: MeshInstance3D, col: Color, glow := 0.0) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.8
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = glow
	m.material_override = mat
	m.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC

func _rod(to: Node3D, r: float, l: float, at: Vector3, col: Color) -> void:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r * 0.6
	c.bottom_radius = r
	c.height = l
	c.radial_segments = 8
	m.mesh = c
	_mat(m, col)
	m.position = at
	to.add_child(m)

## 披肩：从肩膀到腰的一圈布，下摆参差
func _cape(to: Node3D, col: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 22
	var rows := [[0.092, 0.098, 0.36], [0.115, 0.10, 0.275], [0.245, 0.135, 0.20], [0.285, 0.165, 0.02], [0.275, 0.185, -0.24]]      # 半宽、半深、高；最上一圈是领子，低头、倒下时脖子那里不露缝
	var at := func(r: int, i: int) -> Vector3:
		var a := lerpf(0.42, TAU - 0.42, float(i) / n) - PI * 0.5       # 前面敞开一条
		var q: Array = rows[r]
		var hang := (0.07 * absf(sin(i * 2.3)) if r == rows.size() - 1 else 0.0)
		return Vector3(cos(a) * q[0], q[2] - hang, sin(a) * q[1] + 0.02)
	for r in rows.size() - 1:
		for i in n:
			for p: Array in [[r, i], [r + 1, i], [r + 1, i + 1], [r, i], [r + 1, i + 1], [r, i + 1]]:
				st.add_vertex(at.call(p[0], p[1]))
	st.generate_normals()
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	_mat(m, col)
	m.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override.roughness = 1.0
	to.add_child(m)

func _hood(to: Node3D, col: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var at := func(r: int, i: int) -> Vector3:
		var a := lerpf(0.75, TAU - 0.75, i / 18.0) - PI * 0.5
		var h := r / 6.0
		var w := sqrt(maxf(0.0, 1.0 - pow(maxf(0.0, h - 0.25) / 0.78, 2.0)))
		return Vector3(cos(a) * 0.142 * w, lerpf(-0.17, 0.185, h), sin(a) * 0.165 * w + 0.012)
	for r in 6:
		for i in 18:
			for p: Array in [[r, i], [r + 1, i], [r + 1, i + 1], [r, i], [r + 1, i + 1], [r, i + 1]]:
				st.add_vertex(at.call(p[0], p[1]))
	st.generate_normals()
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	_mat(m, col)
	m.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override.roughness = 1.0
	to.add_child(m)

## 贴在胸口和头上。倒下的过程里也要每帧叫，不然会留在半空
func cling(rig: HumanRig) -> void:
	var b := rig.pose[rig.ix["spine_03"]]
	var turn: Basis = b.basis * rig.rest[rig.ix["spine_03"]].basis.inverse()
	chest.transform = Transform3D(turn, b.origin + turn * Vector3(0, 0.02, 0))
	var h := rig.pose[rig.ix["head"]]
	var ht: Basis = h.basis * rig.rest[rig.ix["head"]].basis.inverse()
	head.transform = Transform3D(ht, h.origin + ht * Vector3(0, 0.03, -0.01))

## 活着时每帧跟着骨骼。c 的 shield_up() 决定盾举着还是放到一边
func follow(rig: HumanRig, c: Character, dt: float) -> void:
	cling(rig)
	if id == "shield":
		_down = move_toward(_down, 0.0 if c.shield_up() else 1.0, dt * 5.0)
		var mid := lerpf((Character.SHIELD_Y.x + Character.SHIELD_Y.y) * 0.5, 0.80, c.crouch)
		hand.transform = Transform3D(Basis(Vector3.UP, _down * 1.25), Vector3(-0.02 - _down * 0.38, mid - _down * 0.14, -Character.SHIELD_Z + _down * 0.30))
		var s := rig.pose[rig.clavicle[1]] * rig.local[rig.limbs[1].a].origin
		var r := rig.hand_turn(1, Vector3(0.9, 0.3, -0.2), Vector3(0, 0, -1))
		rig.arm(1, s, hand.transform * Vector3(-0.02, 0.06, 0.13), r, Vector3(-0.8, -0.9, 0.2))

## 倒下时盾牌掉在一边，其余的还穿在身上
func drop() -> void:
	hand.visible = false

func shed() -> void:
	for p in plates:
		p.visible = false

func pick_up() -> void:
	hand.visible = true
	_down = 0.0
	for p in plates:
		p.visible = true
