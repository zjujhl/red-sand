class_name WeaponModel
extends Node3D
## 武器模型：扫描级网格 + PBR 贴图（assets/weapons，由 tools/art 生成）。枪口朝 -Z，原点在握把附近。

# muzzle 枪口；grip 右手掌心所在的握把中心；fore 左手托的位置；mag 换弹时左手抓的位置；rack 套筒/拉机柄行程
const GUNS := {
	"k47": {muzzle = Vector3(0, 0.069, -0.675), grip = Vector3(0, -0.026, 0.016), fore = Vector3(0, 0.046, -0.320), mag_at = Vector3(0, -0.055, -0.190), len = 0.97},
	"r4": {muzzle = Vector3(0, 0.042, -0.700), grip = Vector3(0, -0.050, 0.056), fore = Vector3(0, 0.012, -0.235), mag_at = Vector3(0, -0.085, -0.095), len = 0.98, rack = 0.055, charge = Vector3(0, 0.063, 0.071), silencer = Vector3(0, 0.042, -0.540)},
	"v10": {muzzle = Vector3(0, 0.032, -0.172), grip = Vector3(0, -0.050, 0.014), fore = Vector3(0, -0.050, 0.004), mag_at = Vector3(0, -0.175, 0.008), len = 0.30, two_hand = true},
	"c9": {muzzle = Vector3(0, 0.037, -0.236), grip = Vector3(0, -0.040, 0.012), fore = Vector3(0, 0.017, -0.126), mag_at = Vector3(0, -0.095, 0.069), len = 0.53, rack = 0.045, lift = 0.095},
	"s12": {muzzle = Vector3(0, 0.036, -0.745), grip = Vector3(0, -0.026, 0.062), fore = Vector3(0, -0.022, -0.405), mag_at = Vector3(0, -0.012, -0.160), len = 1.02, straight = true, rack = 0.072},
	"n96": {muzzle = Vector3(0, 0.067, -0.955), grip = Vector3(0, -0.022, 0.080), fore = Vector3(0, 0.026, -0.330), mag_at = Vector3(0, -0.025, -0.160), len = 1.23, straight = true, bolt = Vector3(0, 0.067, 0), knob = Vector3(0.0268, 0.0447, -0.1345), rack = 0.085},
	"g9": {muzzle = Vector3(0, 0.027, -0.166), grip = Vector3(0, -0.052, 0.024), fore = Vector3(0, -0.054, 0.010), mag_at = Vector3(0, -0.085, 0.0), len = 0.22, pistol = true, rack = 0.036},
	"u45": {muzzle = Vector3(0, 0.030, -0.315), grip = Vector3(0, -0.055, 0.032), fore = Vector3(0, -0.058, 0.018), mag_at = Vector3(0, -0.095, 0.03), len = 0.37, pistol = true, rack = 0.036, silencer = Vector3(0, 0.030, -0.152)},
	"hawk": {muzzle = Vector3(0, 0.033, -0.208), grip = Vector3(0, -0.060, 0.020), fore = Vector3(0, -0.062, 0.006), mag_at = Vector3(0, -0.10, 0.005), len = 0.27, pistol = true, rack = 0.040},
	"m80": {muzzle = Vector3(0, 0.069, -0.840), grip = Vector3(0, -0.026, 0.016), fore = Vector3(0, 0.046, -0.320), mag_at = Vector3(0, -0.075, -0.180), len = 1.13, like = "k47"},
	"knife": {muzzle = Vector3(0, 0.005, -0.235), grip = Vector3(0, 0.004, 0.0), fore = Vector3.ZERO, len = 0.30, pistol = true, fist = true},
	"he": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.015, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true},
	"flash": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.010, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true},
	"smoke": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.015, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true},
	"molly": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.012, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true, wick = Vector3(0.0, 0.168, 0.022)},
	"inc": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.012, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true},
	"bomb": {muzzle = Vector3.ZERO, grip = Vector3(0.122, -0.02, 0.0), fore = Vector3(-0.122, -0.02, 0.0), len = 0.3, bomb = true},
}

const FP_FOV := 58.0
const FP_LAYER := 2      # 第一人称模型单独一层，由专用灯照亮
const DIR := "res://assets/weapons/"

static var _cache := {}

var id := ""
var muzzle := Vector3.ZERO
var mag: MeshInstance3D
var hidden_mag := Vector3.ZERO          # 非零：弹匣平时不可见
var slide: MeshInstance3D

static func material(k: String, fp: bool) -> StandardMaterial3D:
	var key := k + str(fp)
	if not _cache.has(key):
		var m := HumanRig.pbr(DIR + k, DIR + String(GUNS.get(k, {}).get("like", k)))        # 有的枪借用另一把的法线贴图
		if fp:
			make_fp(m)
		_cache[key] = m
	return _cache[key]

## 第一人称材质：压缩深度避免枪插进墙里，并固定视角
static func make_fp(m: BaseMaterial3D) -> void:
	m.use_z_clip_scale = true
	m.z_clip_scale = 0.12
	m.use_fov_override = true
	m.fov_override = FP_FOV

## 返回 {body, mag, slide} 网格
static func meshes(k: String) -> Dictionary:
	var key := "mesh/" + k
	if not _cache.has(key):
		var d := {}
		var s: Node = load(DIR + k + ".glb").instantiate()
		for n: MeshInstance3D in s.find_children("*", "MeshInstance3D", true, false):
			d[String(n.name).get_slice("_", 0).rstrip("0123456789")] = n.mesh
		s.free()
		_cache[key] = d
	return _cache[key]

static func create(gid: String, fp := false) -> WeaponModel:
	var n := WeaponModel.new()
	n.id = gid
	var g: Dictionary = GUNS[gid]
	n.muzzle = g.muzzle
	var m := meshes(gid)
	for k: String in m:
		var mi := n._add(m[k], material(gid, fp), fp)
		if k == "mag":
			n.mag = mi
		elif k == "slide":
			n.slide = mi
	if gid == "u45" and fp:                 # 模型没有单独的弹匣：借 G9 的，平时藏在握把里，换弹时才显示
		n.mag = n._add(meshes("g9").mag, material("g9", fp), fp)
		n.hidden_mag = Vector3(0, -0.009, 0.036)
		n.mag.position = n.hidden_mag
		n.mag.visible = false
	if g.has("wick") and not fp:
		var fl := wick(0.16)
		fl.position = g.wick
		n.add_child(fl)
	if g.has("silencer"):
		for k: Mesh in meshes("silencer").values():
			n._add(k, material("silencer", fp), fp).position = g.silencer
	return n

static var _wick_mat: ShaderMaterial

## 燃烧瓶布条上的小火苗
static func wick(size: float) -> MultiMeshInstance3D:
	if _wick_mat == null:
		_wick_mat = ShaderMaterial.new()
		_wick_mat.shader = load("res://shaders/fire.gdshader")
		_wick_mat.set_shader_parameter("soft", 0.02)
		_wick_mat.set_shader_parameter("near_fade", 0.0)
		var nt := NoiseTexture2D.new()
		nt.width = 128
		nt.height = 128
		nt.seamless = true
		var fn := FastNoiseLite.new()
		fn.frequency = 0.03
		fn.fractal_octaves = 4
		nt.noise = fn
		_wick_mat.set_shader_parameter("noise_tex", nt)
	var q := QuadMesh.new()
	q.center_offset = Vector3(0, 0.5, 0)
	q.material = _wick_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = 3
	for i in 3:
		var h := size * [1.0, 0.75, 0.6][i] as float
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(h * 0.72, h, 1)), Vector3([0.0, 0.10, -0.08][i] * size, -0.15 * size, [0.0, 0.06, 0.10][i] * size)))
		mm.set_instance_custom_data(i, Color(i * 0.37, 1, 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.ignore_occlusion_culling = true
	mi.custom_aabb = AABB(Vector3.ONE * -size * 2.0, Vector3.ONE * size * 4.0)
	return mi

func _add(m: Mesh, mat: Material, fp: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.ignore_occlusion_culling = true
	mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	if fp:
		mi.layers = FP_LAYER
		mi.lod_bias = 8.0
	add_child(mi)
	return mi

## 套筒后坐或枪机动作。k 0..1；turn 0..1 仅用于旋转后拉枪机
func rack(k: float, turn := 0.0) -> void:
	if slide == null:
		return
	var g: Dictionary = GUNS[id]
	var x := Transform3D(Basis.IDENTITY, Vector3(0, 0, float(g.get("rack", 0.0)) * k))
	if g.has("bolt"):
		var b := Basis(Vector3.BACK, deg_to_rad(62.0) * turn)
		x = Transform3D(b, g.bolt - b * g.bolt) .translated(Vector3(0, 0, float(g.rack) * k))
	slide.transform = x

## 双手握持：[掌心位置, 掌骨方向, 掌心朝向] x2（右、左），均在武器空间。左手空着时给一个垂在旁边的位置
static func hands(gid: String) -> Array:
	var d: Dictionary = Grips.D[gid]
	return [d.r.slice(0, 3), d.l.slice(0, 3) if d.has("l") else [Vector3(-0.30, -0.12, -0.02), Vector3(0.35, 0.25, -1), Vector3(0.6, -0.8, 0)]]

## 双手手指：[四指弯曲, 拇指] x2
static func curls(gid: String) -> Array:
	var d: Dictionary = Grips.D[gid]
	return [d.r.slice(3), d.l.slice(3) if d.has("l") else HumanRig.FLAT]

## 在 CanvasItem 上画侧面剪影；枪口朝左。rect 内等比适配。
static func draw_icon(ci: CanvasItem, gid: String, rect: Rect2, color: Color) -> void:
	if not GUNS.has(gid):
		return
	var key := "icon/" + gid
	if not _cache.has(key):                 # 必须持有引用，否则画之前纹理就被释放
		_cache[key] = load(DIR + "icon_%s.png" % gid)
	var t: Texture2D = _cache[key]
	var s := t.get_size()
	var k := minf(rect.size.x / s.x, rect.size.y / s.y)
	ci.draw_texture_rect(t, Rect2(rect.position + (rect.size - s * k) * 0.5, s * k), false, color)
