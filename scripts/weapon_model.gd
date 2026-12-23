class_name WeaponModel
extends Node3D
## 武器模型：扫描级网格 + PBR 贴图（assets/weapons，由 tools/art 生成）。枪口朝 -Z，原点在握把附近。

# muzzle 枪口；grip 右手掌心所在的握把中心；fore 左手托的位置；mag 换弹时左手抓的位置；rack 套筒/拉机柄行程
const GUNS := {
	"k47": {muzzle = Vector3(0, 0.069, -0.675), grip = Vector3(0, -0.026, 0.016), fore = Vector3(0, 0.046, -0.320), mag_at = Vector3(0, -0.055, -0.190), len = 0.97},
	"r4": {muzzle = Vector3(0, 0.042, -0.700), grip = Vector3(0, -0.050, 0.056), fore = Vector3(0, 0.012, -0.235), mag_at = Vector3(0, -0.085, -0.095), len = 0.98, rack = 0.055, silencer = Vector3(0, 0.042, -0.540)},
	"v10": {muzzle = Vector3(0, 0.032, -0.172), grip = Vector3(0, -0.050, 0.014), fore = Vector3(0, -0.050, 0.004), mag_at = Vector3(0, -0.175, 0.008), len = 0.30, two_hand = true},
	"s12": {muzzle = Vector3(0, 0.036, -0.745), grip = Vector3(0, -0.026, 0.062), fore = Vector3(0, -0.022, -0.405), mag_at = Vector3(0, -0.012, -0.160), len = 1.02, straight = true, rack = 0.072},
	"n96": {muzzle = Vector3(0, 0.067, -0.955), grip = Vector3(0, -0.022, 0.080), fore = Vector3(0, 0.026, -0.330), mag_at = Vector3(0, -0.025, -0.160), len = 1.23, straight = true, bolt = Vector3(0, 0.067, 0), rack = 0.085},
	"g9": {muzzle = Vector3(0, 0.027, -0.166), grip = Vector3(0, -0.052, 0.024), fore = Vector3(0, -0.054, 0.010), mag_at = Vector3(0, -0.085, 0.0), len = 0.22, pistol = true, rack = 0.036},
	"u45": {muzzle = Vector3(0, 0.030, -0.315), grip = Vector3(0, -0.055, 0.032), fore = Vector3(0, -0.058, 0.018), mag_at = Vector3(0, -0.095, 0.03), len = 0.37, pistol = true, rack = 0.036, silencer = Vector3(0, 0.030, -0.152)},
	"hawk": {muzzle = Vector3(0, 0.033, -0.208), grip = Vector3(0, -0.060, 0.020), fore = Vector3(0, -0.062, 0.006), mag_at = Vector3(0, -0.10, 0.005), len = 0.27, pistol = true, rack = 0.040},
	"knife": {muzzle = Vector3(0, 0.005, -0.235), grip = Vector3(0, 0.004, 0.0), fore = Vector3.ZERO, len = 0.30, pistol = true, fist = true},
	"he": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.015, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true},
	"flash": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.010, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true},
	"smoke": {muzzle = Vector3.ZERO, grip = Vector3(0, -0.015, 0), fore = Vector3.ZERO, len = 0.14, pistol = true, nade = true, fist = true},
	"bomb": {muzzle = Vector3.ZERO, grip = Vector3(0.122, -0.02, 0.0), fore = Vector3(-0.122, -0.02, 0.0), len = 0.3, bomb = true},
}

const FP_FOV := 58.0
const FP_LAYER := 2      # 第一人称模型单独一层，由专用灯照亮
const DIR := "res://assets/weapons/"

static var _cache := {}

var id := ""
var muzzle := Vector3.ZERO
var mag: MeshInstance3D
var slide: MeshInstance3D

static func material(k: String, fp: bool) -> StandardMaterial3D:
	var key := k + str(fp)
	if not _cache.has(key):
		var m := HumanRig.pbr(DIR + k)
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
	m.disable_receive_shadows = true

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
	if g.has("silencer"):
		for k: Mesh in meshes("silencer").values():
			n._add(k, material("silencer", fp), fp).position = g.silencer
	return n

func _add(m: Mesh, mat: Material, fp: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.ignore_occlusion_culling = true
	mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	if fp:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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

## 双手握持：[掌心位置, 掌骨方向, 掌心朝向] x2（右、左），均在武器空间
static func hands(gid: String) -> Array:
	var g: Dictionary = GUNS[gid]
	if g.has("bomb"):
		return [[g.grip, Vector3(-0.25, 0.05, -1), Vector3(-1, 0.25, 0.1)], [g.fore, Vector3(0.25, 0.05, -1), Vector3(1, 0.25, 0.1)]]
	if g.has("fist"):
		return [[g.grip, Vector3(-0.55, 0.30, -0.80), Vector3(-0.75, 0.0, -0.5)], [Vector3(-0.30, -0.12, -0.02), Vector3(0.35, 0.25, -1), Vector3(0.6, -0.8, 0)]]
	var r := [g.grip, Vector3(-0.10, -0.28, -1), Vector3(-1, 0.05, -0.10)]
	if g.has("straight"):
		r = [g.grip, Vector3(-0.22, -0.62, -0.75), Vector3(-1, 0.30, 0.05)]
	if g.has("pistol") or g.has("two_hand"):
		return [r, [g.fore + Vector3(-0.020, -0.012, -0.020), Vector3(0.30, -0.42, -1), Vector3(1, 0.10, 0.25)]]
	return [r, [g.fore, Vector3(0.80, 0.16, -0.58), Vector3(0.10, 1, 0.12)]]

static func curls(gid: String) -> Array:
	var g: Dictionary = GUNS[gid]
	if g.has("bomb"):
		return [HumanRig.FLAT, HumanRig.FLAT]
	if g.has("fist"):
		return [HumanRig.FIST, HumanRig.FLAT]
	if g.has("pistol") or g.has("two_hand"):
		return [HumanRig.GRIP, HumanRig.WRAP]
	return [HumanRig.GRIP, HumanRig.FORE]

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
