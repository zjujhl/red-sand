class_name ViewModel
extends Node3D
## 第一人称武器与手臂：持枪位置、换弹、后坐、晃动动画。

# 每把武器的持枪位置（相机空间）
const HOLD := {
	"k47": Vector3(0.128, -0.172, -0.395), "r4": Vector3(0.124, -0.182, -0.385), "v10": Vector3(0.125, -0.158, -0.420),
	"n96": Vector3(0.140, -0.200, -0.420), "g9": Vector3(0.092, -0.108, -0.450), "u45": Vector3(0.092, -0.110, -0.440),
	"hawk": Vector3(0.095, -0.115, -0.450), "knife": Vector3(0.165, -0.135, -0.400), "he": Vector3(0.140, -0.130, -0.380),
	"flash": Vector3(0.140, -0.130, -0.380), "smoke": Vector3(0.140, -0.130, -0.380), "bomb": Vector3(0.0, -0.205, -0.440),
}

var gun: WeaponModel
var id := ""
var team := 0
var root := Node3D.new()
var gun_node := Node3D.new()
var arm_r := Node3D.new()
var arm_l := Node3D.new()
var _t_draw := 1.0
var _draw_len := 0.6
var _reload := -1.0
var _reload_len := 1.0
var _kick := 0.0
var _kick_v := 0.0
var _kick_side := 0.0
var _slide := 0.0
var _swing := -1.0
var _swing_heavy := false
var _bolt := -1.0
var _bob_t := 0.0
var _sway := Vector2.ZERO
var _land := 0.0
var _was_ground := true
var _side_flip := 1.0
var light := DirectionalLight3D.new()
var _sun_k := 1.0

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(root)
	root.add_child(gun_node)
	root.add_child(arm_r)
	root.add_child(arm_l)

static func _fp_mat(color: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	WeaponModel.make_fp(m)
	return m

func build_arms(t: int) -> void:
	team = t
	var sleeve := _fp_mat(Color(0.38, 0.30, 0.19) if t == 0 else Color(0.14, 0.19, 0.28), 0.95)
	var cuff := _fp_mat(Color(0.24, 0.19, 0.12) if t == 0 else Color(0.07, 0.09, 0.13), 0.9)
	var glove := _fp_mat(Color(0.23, 0.18, 0.125) if t == 0 else Color(0.11, 0.12, 0.14), 0.75)
	var pad := _fp_mat(Color(0.62, 0.17, 0.09) if t == 0 else Color(0.16, 0.36, 0.66), 0.7)
	for arm: Node3D in [arm_r, arm_l]:
		for ch in arm.get_children():
			ch.free()
		var s := 1.0 if arm == arm_r else -1.0
		# 手位于原点，前臂沿 +Z 向后延伸
		_part(arm, MeshKit.bevel_box(Vector3(0.050, 0.078, 0.080), 0.016), Vector3(0.008 * s, -0.004, 0.018), glove)
		_part(arm, MeshKit.bevel_box(Vector3(0.012, 0.050, 0.046), 0.005), Vector3(0.036 * s, 0.004, 0.016), pad)
		for f in 4:
			var y := 0.026 - f * 0.0185
			_part(arm, MeshKit.bevel_box(Vector3(0.034, 0.0165, 0.040), 0.006), Vector3(0.002 * s, y, -0.036), glove, Vector3(0, 0.25 * s, 0))
			_part(arm, MeshKit.bevel_box(Vector3(0.036, 0.0160, 0.020), 0.006), Vector3(-0.024 * s, y, -0.048), glove, Vector3(0, 0.9 * s, 0))
		_part(arm, MeshKit.bevel_box(Vector3(0.020, 0.022, 0.060), 0.007), Vector3(-0.018 * s, 0.038, -0.004), glove, Vector3(0.15, 0.35 * s, 0))
		_part(arm, MeshKit.cylinder(0.033, 0.037, 0.045, 12), Vector3(0.008 * s, -0.004, 0.078), glove, Vector3(PI / 2, 0, 0))
		_part(arm, MeshKit.cylinder(0.041, 0.043, 0.030, 12), Vector3(0.008 * s, -0.004, 0.108), cuff, Vector3(PI / 2, 0, 0))
		_part(arm, MeshKit.cylinder(0.041, 0.062, 0.42, 12), Vector3(0.008 * s, -0.004, 0.325), sleeve, Vector3(PI / 2, 0, 0))

func _part(p: Node3D, m: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = WeaponModel.FP_LAYER
	p.add_child(mi)

func set_weapon(w: String) -> void:
	id = w
	if gun:
		gun.queue_free()
	gun = WeaponModel.create(w, true)
	gun_node.add_child(gun)
	_t_draw = 0.0
	_draw_len = Weapons.d(w).draw
	_reload = -1.0
	_swing = -1.0
	_bolt = -1.0
	_kick = 0.0
	_slide = 0.0

func on_fire(w: String) -> void:
	if w in Weapons.NADES:
		_swing = 0.0
		return
	var heavy: float = {"n96": 2.4, "hawk": 2.2, "k47": 1.25, "r4": 1.0, "v10": 0.75}.get(w, 1.0)
	_kick_v += 9.0 * heavy
	_kick_side = randf_range(-1, 1) * heavy
	_slide = 1.0
	if w == "n96":
		_bolt = 0.0

func on_knife(heavy: bool) -> void:
	_swing = 0.0
	_swing_heavy = heavy
	_side_flip = -_side_flip

func on_reload(t: float) -> void:
	_reload = 0.0
	_reload_len = t

func add_sway(rel: Vector2) -> void:
	_sway += rel * 0.00022
	_sway = _sway.limit_length(0.045)

func muzzle_local() -> Vector3:
	return root.transform * gun_node.transform * gun.muzzle if gun else Vector3(0, 0, -0.5)

## 跟随太阳方向的专用灯；站在阴影里时变暗
func setup_light(sun: DirectionalLight3D) -> void:
	sun.light_cull_mask &= ~WeaponModel.FP_LAYER
	light.light_cull_mask = WeaponModel.FP_LAYER
	light.light_color = sun.light_color
	light.shadow_enabled = false
	light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	light.top_level = true
	light.set_meta("e", sun.light_energy)
	add_child(light)
	light.global_basis = sun.global_basis

func update_light(eye: Vector3, dt: float) -> void:
	var to_sun := light.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(eye, eye + to_sun * 60.0, 1)
	var lit := get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	_sun_k = lerpf(_sun_k, 1.0 if lit else 0.10, 1.0 - exp(-dt * 9.0))
	light.light_energy = float(light.get_meta("e", 1.0)) * _sun_k

static func _ease(x: float) -> float:
	x = clampf(x, 0, 1)
	return x * x * (3.0 - 2.0 * x)

func update(c: Character, dt: float) -> void:
	if gun == null:
		return
	var w: Dictionary = WeaponModel.GUNS[id]
	var pistol: bool = w.get("pistol", false)
	var hold: Vector3 = HOLD[id]
	var pos := hold
	var rot := Vector3.ZERO
	# 抬枪
	_t_draw = minf(1.0, _t_draw + dt / maxf(_draw_len, 0.1))
	var dr := 1.0 - _ease(_t_draw)
	pos += Vector3(0.05, -0.24, 0.06) * dr
	rot += Vector3(-0.75, 0.35, 0.25) * dr
	# 弹簧后坐
	_kick_v += (-_kick * 260.0 - _kick_v * 24.0) * dt
	_kick += _kick_v * dt
	pos.z += _kick * 0.085
	pos.y += _kick * 0.010
	rot.x += _kick * (0.16 if pistol else 0.055)
	rot.z += _kick * _kick_side * 0.05
	# 走动晃动
	var sp := Vector2(c.velocity.x, c.velocity.z).length()
	var run := clampf(sp / 5.5, 0, 1) if c.on_ground else 0.0
	_bob_t += dt * (3.0 + sp * 1.35)
	pos.x += sin(_bob_t) * 0.0075 * run
	pos.y += -absf(cos(_bob_t)) * 0.0085 * run + sin(Time.get_ticks_msec() * 0.0014) * 0.0012
	rot.z += sin(_bob_t) * 0.012 * run
	pos.z += 0.012 * run
	pos.y -= c.crouch * 0.008
	if c.on_ground and not _was_ground:
		_land = 1.0
	_was_ground = c.on_ground
	_land = maxf(0.0, _land - dt * 5.0)
	pos.y -= sin(_land * PI) * 0.018
	if not c.on_ground:
		pos.y += clampf(-c.velocity.y * 0.004, -0.02, 0.025)
	# 鼠标惯性
	_sway = _sway.lerp(Vector2.ZERO, 1.0 - exp(-dt * 9.0))
	pos.x -= _sway.x * 0.55
	pos.y += _sway.y * 0.55
	rot.y += _sway.x * 1.4
	rot.x += _sway.y * 1.1
	# 左手默认位置
	var left := w.fore + Vector3(-0.012, -0.030, 0.0) as Vector3
	var left_rot := Vector3(0.55, -0.42, 0.75)
	if pistol:
		left = Vector3(-0.026, -0.040, -0.004)
		left_rot = Vector3(0.42, -0.62, 0.25)
	var mag_off := Vector3.ZERO
	var mag_vis := true
	# 换弹：侧倾 -> 拔匣 -> 插匣 -> 拉栓
	if _reload >= 0.0:
		_reload += dt / _reload_len
		if _reload >= 1.0 or c.reload_t <= 0.0:
			_reload = -1.0
		else:
			var r := _reload
			var tilt := _ease(r / 0.14) * (1.0 - _ease((r - 0.86) / 0.14))
			rot += Vector3(0.20, 0.16, -0.42 if not pistol else -0.30) * tilt
			pos += Vector3(-0.015, 0.035, 0.02) * tilt
			var mag_pos: Vector3 = (Vector3(0, -0.10, -0.14) if not pistol else Vector3(0, -0.10, 0.02))
			if id == "v10":
				mag_pos = Vector3(0, -0.17, 0.02)
			var out := _ease((r - 0.16) / 0.14)
			var back := _ease((r - 0.46) / 0.18)
			var dn := out * (1.0 - back)
			mag_off = Vector3(-0.03, -0.30, 0.06) * dn
			mag_vis = dn < 0.97
			var reach := _ease((r - 0.06) / 0.10) * (1.0 - _ease((r - 0.70) / 0.14))
			left = left.lerp(mag_pos + Vector3(-0.02, -0.03, 0.02) + mag_off, reach)
			if r > 0.62 and r < 0.70:
				pos.y += 0.012 * sin((r - 0.62) / 0.08 * PI)
			var pull := sin(clampf((r - 0.80) / 0.12, 0, 1) * PI)
			_slide = maxf(_slide, pull)
			pos.z += pull * 0.018
			rot.x += pull * 0.05
	# 拉栓
	if _bolt >= 0.0:
		_bolt += dt / 1.15
		if _bolt >= 1.0:
			_bolt = -1.0
		else:
			var b := sin(clampf((_bolt - 0.25) / 0.6, 0, 1) * PI)
			rot += Vector3(0.05, 0.10, -0.28) * b
			pos += Vector3(0.0, -0.012, 0.035) * b
	var right := Vector3(0.0, -0.040, 0.030)
	var right_rot := Vector3(0.40, 0.30, -0.10)
	# 刀与投掷
	if id == "knife":
		rot += Vector3(0.30, 0.35, -0.25)
		if _swing >= 0.0:
			_swing += dt / (0.62 if _swing_heavy else 0.36)
			if _swing >= 1.0:
				_swing = -1.0
			else:
				var s := sin(_ease(minf(_swing * 1.5, 1.0)) * PI)
				if _swing_heavy:
					pos += Vector3(-0.09, 0.03, -0.19) * s
					rot += Vector3(-0.25, 0.2, 0.3) * s
				else:
					pos += Vector3(-0.17 * _ease(_swing * 2.0) * (1.0 - _ease(_swing * 2.0 - 1.0)) , 0.03 * _side_flip * s, -0.12 * s)
					rot += Vector3(0.2 * _side_flip, 1.1, 0.9 * _side_flip) * s
	elif w.get("nade", false):
		if c.nade_ready:
			pos += Vector3(0.03, 0.05, 0.10)
			rot += Vector3(0.5, 0, 0)
		if _swing >= 0.0:
			_swing += dt / 0.25
			var s := sin(clampf(_swing, 0, 1) * PI)
			pos += Vector3(-0.06, 0.05, -0.22) * s
			if _swing >= 1.0:
				_swing = -1.0
	elif w.has("bomb"):
		if c.plant_t > 0.0:
			pos += Vector3(0, -0.02 + 0.004 * sin(c.plant_t * 14.0), 0.02)
			rot.x += 0.45
			right = Vector3(0.09, 0.055 + 0.018 * absf(sin(c.plant_t * 7.0)), 0.05)
			right_rot = Vector3(-0.5, 0.3, 0)
		else:
			right = Vector3(0.135, 0.0, 0.03)
			rot.x += 0.3
		left = Vector3(-0.135, 0.0, 0.03)
	root.position = pos
	root.rotation = rot
	# 可动部件
	_slide = maxf(0.0, _slide - dt * 11.0) if _reload < 0.0 or _reload > 0.92 else _slide * 0.8
	if gun.slide:
		var locked := c.inst() != null and c.inst().ammo == 0 and (_reload < 0.0 or _reload < 0.8)
		gun.slide.position.z = 0.038 * (1.0 if locked else _slide)
	if gun.mag:
		gun.mag.position = mag_off
		gun.mag.visible = mag_vis
	arm_r.position = right
	arm_r.rotation = right_rot
	arm_l.visible = not (id == "knife" or w.get("nade", false))
	arm_l.position = left
	arm_l.rotation = left_rot
	gun.visible = not (w.get("nade", false) and _swing > 0.4)
