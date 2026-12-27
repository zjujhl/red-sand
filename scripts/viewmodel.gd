class_name ViewModel
extends Node3D
## 第一人称武器与手臂：持枪位置、换弹、后坐、晃动动画。

# 每把武器的持枪位置（相机空间）
const HOLD := {
	"k47": Vector3(0.128, -0.172, -0.395), "r4": Vector3(0.124, -0.182, -0.385), "v10": Vector3(0.095, -0.125, -0.470), "c9": Vector3(0.112, -0.158, -0.420), "m80": Vector3(0.132, -0.182, -0.385),
	"n96": Vector3(0.140, -0.200, -0.420), "s12": Vector3(0.142, -0.192, -0.405), "g9": Vector3(0.080, -0.098, -0.500), "u45": Vector3(0.080, -0.102, -0.490),
	"hawk": Vector3(0.084, -0.106, -0.500), "knife": Vector3(0.165, -0.135, -0.400), "he": Vector3(0.140, -0.130, -0.380),
	"flash": Vector3(0.140, -0.130, -0.380), "smoke": Vector3(0.140, -0.130, -0.380), "molly": Vector3(0.150, -0.200, -0.430), "inc": Vector3(0.140, -0.130, -0.380), "bomb": Vector3(0.0, -0.205, -0.440),
}

var gun: WeaponModel
var id := ""
var team := 0
var root := Node3D.new()
var gun_node := Node3D.new()
var arms := Node3D.new()
var rig: HumanRig
var _fingers := []
var _mix := [0.0, 0.0]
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
var _shell_k := 0.0
var _pump := -1.0
var shell := MeshInstance3D.new()
var _bob_t := 0.0
var _sway := Vector2.ZERO
var _land := 0.0
var _was_ground := true
var _side_flip := 1.0
var light := SpotLight3D.new()
var _sun_k := 1.0
var flame: MultiMeshInstance3D
var _flame_light: OmniLight3D

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(root)
	root.add_child(gun_node)
	add_child(arms)
	var hull := CylinderMesh.new()
	hull.top_radius = 0.0098
	hull.bottom_radius = 0.0098
	hull.height = 0.058
	hull.radial_segments = 16
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.42, 0.035, 0.025)
	red.roughness = 0.45
	WeaponModel.make_fp(red)
	shell.mesh = hull
	shell.material_override = red
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0105
	cm.bottom_radius = 0.0112
	cm.height = 0.013
	cm.radial_segments = 16
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.72, 0.52, 0.22)
	brass.metallic = 0.9
	brass.roughness = 0.35
	WeaponModel.make_fp(brass)
	cap.mesh = cm
	cap.material_override = brass
	cap.position.y = -0.034
	shell.add_child(cap)
	for m: MeshInstance3D in [shell, cap]:
		m.layers = WeaponModel.FP_LAYER
	shell.rotation.x = -PI / 2
	shell.visible = false
	root.add_child(shell)

const SHOULDER := [Vector3(0.200, -0.290, 0.100), Vector3(-0.175, -0.300, 0.040)]

func build_arms(t: int) -> void:
	team = t
	for ch in arms.get_children():
		ch.free()
	var a := HumanRig.load_model("arms_t" if t == 0 else "arms_c", WeaponModel.make_fp)
	rig = a[1]
	var m: MeshInstance3D = a[2]
	m.layers = WeaponModel.FP_LAYER
	m.ignore_occlusion_culling = true
	m.lod_bias = 8.0
	m.custom_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	arms.add_child(a[0])
	for b in ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_r", "clavicle_l"]:
		rig.bend(b)
	if id != "":
		_grip()

func _grip() -> void:
	_fingers = WeaponModel.curls(id)
	for k in 2:
		rig.fingers(k, _fingers[k][0], _fingers[k][1])

## 手指从默认握姿过渡到另一套（换弹、拉栓、按键盘），t 为 0..1
func _pose(k: int, g: Array, t: float) -> void:
	if t == 0.0 and _mix[k] == 0.0:
		return
	_mix[k] = t
	var f: Array = HumanRig.mix(_fingers[k], g, t) if t > 0.0 else _fingers[k]
	rig.fingers(k, f[0], f[1])

## 掌心 p、掌骨方向 f、掌心朝向 n 都在武器空间
func _hand(k: int, p: Vector3, f: Vector3, n: Vector3, drop := Vector3.ZERO) -> void:
	var x := root.transform
	var r := rig.hand_turn(k, x.basis * f, x.basis * n)
	var s := 1.0 if k == 0 else -1.0
	# 手枪举得靠前，前臂从下方伸上来才不挡视线
	if WeaponModel.GUNS[id].has("pistol") or WeaponModel.GUNS[id].has("two_hand"):
		drop += Vector3(0.06 * s, -0.27, -0.06)
	rig.arm(k, SHOULDER[k] + drop, rig.wrist(k, x * p + (drop if drop.y < -0.3 else Vector3.ZERO), r), r, Vector3(0.8 * s, -1.0, 0.15), 1.0)

func set_weapon(w: String) -> void:
	id = w
	if gun:
		gun.queue_free()
	gun = WeaponModel.create(w, true)
	gun_node.add_child(gun)
	_mix = [0.0, 0.0]
	if rig:
		_grip()
	_t_draw = 0.0
	_draw_len = Weapons.d(w).draw
	_reload = -1.0
	_swing = -1.0
	_bolt = -1.0
	_pump = -1.0
	_kick = 0.0
	_slide = 0.0

func on_fire(w: String) -> void:
	if w in Weapons.NADES:
		_swing = 0.0
		return
	var heavy: float = {"n96": 2.4, "s12": 2.6, "hawk": 2.2, "k47": 1.25, "r4": 1.0, "v10": 0.75, "c9": 0.85, "m80": 1.1}.get(w, 1.0)
	_kick_v += 9.0 * heavy
	_kick_side = randf_range(-1, 1) * heavy
	_slide = 1.0
	if w == "n96":
		_bolt = 0.0
	elif w == "s12":
		_pump = 0.0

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

const LIGHT_DIST := 5.0
var fill := OmniLight3D.new()

## 第一人称专用灯：放在太阳方向上的窄聚光灯，只照手和枪，手和枪之间有自己的高精度阴影；站在阴影里时变暗
func setup_light(sun: DirectionalLight3D) -> void:
	sun.light_cull_mask &= ~WeaponModel.FP_LAYER
	light.light_cull_mask = WeaponModel.FP_LAYER
	light.light_color = sun.light_color
	sun.shadow_caster_mask &= ~WeaponModel.FP_LAYER
	light.shadow_caster_mask = WeaponModel.FP_LAYER
	light.spot_range = 24.0
	light.spot_attenuation = 0.0            # 不随距离衰减，等效平行光
	light.spot_angle = 9.0
	light.spot_angle_attenuation = 0.01
	light.shadow_enabled = true
	light.shadow_bias = 0.01
	light.shadow_normal_bias = 0.25
	light.shadow_blur = 0.6
	light.light_size = 0.0
	light.top_level = true
	light.set_meta("e", sun.light_energy)
	add_child(light)
	light.global_basis = sun.global_basis
	# 很弱的环境补光，背光面的枪和手套也看得出形状
	fill.light_cull_mask = WeaponModel.FP_LAYER
	fill.light_color = Color(0.80, 0.88, 1.0)
	fill.light_energy = 0.22
	fill.omni_range = 4.0
	fill.omni_attenuation = 0.0
	fill.light_specular = 0.6
	fill.shadow_enabled = false
	fill.position = Vector3(-0.55, 0.55, 0.35)
	add_child(fill)

func update_light(eye: Vector3, dt: float) -> void:
	var to_sun := light.global_basis.z
	light.global_position = eye - global_basis.z * 0.42 + to_sun * LIGHT_DIST
	var q := PhysicsRayQueryParameters3D.create(eye, eye + to_sun * 60.0, 1)
	var lit := get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	_sun_k = lerpf(_sun_k, 1.0 if lit else 0.10, 1.0 - exp(-dt * 9.0))
	light.light_energy = float(light.get_meta("e", 1.0)) * _sun_k
	fill.light_energy = lerpf(0.12, 0.22, _sun_k)

static func _ease(x: float) -> float:
	x = clampf(x, 0, 1)
	return x * x * (3.0 - 2.0 * x)

func update(c: Character, dt: float) -> void:
	if gun == null:
		return
	var w: Dictionary = WeaponModel.GUNS[id]
	var pistol: bool = w.has("pistol")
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
	# 双手默认握持
	var h := WeaponModel.hands(id)
	var right: Vector3 = h[0][0]
	var rf: Vector3 = h[0][1]
	var left: Vector3 = h[1][0]
	var lf: Vector3 = h[1][1]
	var ln: Vector3 = h[1][2]
	var rn: Vector3 = h[0][2]
	var alt: Dictionary = Grips.D[id]
	var alt_l: Array = alt.m.slice(3) if alt.has("m") else []
	var held := false
	var bolt := -1.0                        # 拉栓进度，-1 为没有在拉
	var alt_r: Array = alt.b.slice(3) if alt.has("b") else []
	var alt_t := [0.0, 0.0]                 # 双手离开默认握姿的程度
	var turn := 0.0
	var mag_off := Vector3.ZERO
	var mag_vis := true
	# 霰弹枪：枪身侧倾，左手一发一发往弹仓里塞
	var shells: bool = id == "s12"
	_shell_k = move_toward(_shell_k, 1.0 if shells and _reload >= 0.0 else 0.0, dt * 6.0)
	if _shell_k > 0.0:
		var sk := _ease(_shell_k)
		rot += Vector3(0.16, 0.10, -0.78) * sk
		pos += Vector3(-0.015, 0.060, 0.02) * sk
		# 从下方取弹 -> 对准装弹口 -> 向前推入 -> 手落回去
		var r := clampf(_reload, 0.0, 1.0)
		var at: Vector3 = w.mag_at + Vector3(0, -0.022, 0.060)
		at += Vector3(-0.055, -0.150, 0.070) * (1.0 - _ease(r / 0.34) if r < 0.52 else _ease((r - 0.54) / 0.40))
		at += Vector3(0, 0.020, -0.062) * _ease((r - 0.34) / 0.16) * (1.0 - _ease((r - 0.56) / 0.20))
		shell.position = at
		left = left.lerp(at + alt.m[0], sk)
		lf = lf.lerp(alt.m[1], sk)
		ln = ln.lerp(alt.m[2], sk)
		alt_t[1] = sk
	shell.visible = shells and _reload >= 0.0 and _shell_k > 0.6 and _reload < 0.50
	# 打完一枪：后拉护木抛壳，停一下，再前推上膛
	var pk := 0.0
	if _pump >= 0.0:
		_pump += dt / 0.55
		if _pump >= 1.0 or not shells or _reload >= 0.0:
			_pump = -1.0
		else:
			pk = _ease((_pump - 0.24) / 0.20) * (1.0 - _ease((_pump - 0.58) / 0.22))
			left.z += float(w.rack) * pk
			# 后拉时枪身略抬、略外翻，前推时压回来
			rot += Vector3(0.050, 0.050, 0.16) * pk
			pos += Vector3(0.004, 0.010, 0.020) * pk
			pos.z -= 0.012 * sin(clampf((_pump - 0.62) / 0.26, 0.0, 1.0) * PI)
	if shells and _reload >= 0.0:
		_reload += dt / _reload_len
		if _reload >= 1.0 or c.reload_t <= 0.0:
			_reload = -1.0
	# 换弹：侧倾 -> 拔匣 -> 插匣 -> 拉栓
	elif _reload >= 0.0:
		_reload += dt / _reload_len
		if _reload >= 1.0 or c.reload_t <= 0.0:
			_reload = -1.0
		else:
			var r := _reload
			var tilt := _ease(r / 0.14) * (1.0 - _ease((r - 0.86) / 0.14))
			rot += Vector3(0.20, 0.16, -0.42 if not pistol else -0.30) * tilt
			pos += Vector3(-0.015, 0.035, 0.02) * tilt
			# 旧弹匣甩下去，新弹匣从左下方送上来，只有交接一瞬间离开画面
			var out := _ease((r - 0.15) / 0.17)
			var back := _ease((r - 0.35) / 0.25)
			var dn := out * (1.0 - back)
			mag_off = Vector3(-0.055 * (dn if r < 0.36 else sin(dn * PI * 0.5)), -0.25, 0.04) * dn
			mag_vis = dn < 0.985
			var lift: float = w.get("lift", 0.075 if w.has("two_hand") else (0.045 if pistol else 0.030))
			pos += Vector3(0.012, lift, 0.0) * _ease((r - 0.12) / 0.14) * (1.0 - _ease((r - 0.62) / 0.16))
			var reach := _ease((r - 0.06) / 0.10) * (1.0 - _ease((r - 0.70) / 0.14))
			# 手从枪身外侧绕过去，不从枪里穿过
			left = left.lerp(alt.m[0] + mag_off, reach) + Vector3(-0.035, -0.030, 0.0) * sin(reach * PI)
			lf = lf.lerp(alt.m[1], reach)
			ln = ln.lerp(alt.m[2], reach)
			alt_t[1] = reach
			if r > 0.62 and r < 0.70:
				pos.y += 0.012 * sin((r - 0.62) / 0.08 * PI)
			var pull := sin(clampf((r - 0.80) / 0.12, 0, 1) * PI)
			if w.has("bolt"):               # 栓动步枪：插好弹匣后右手推拉一次枪机
				pull = 0.0
				if r > 0.70:
					bolt = lerpf(0.06, 1.0, (r - 0.70) / 0.30)
			_slide = maxf(_slide, pull)
			pos.z += pull * 0.018
			rot.x += pull * 0.05
			if w.has("charge"):
				var go := _ease((r - 0.71) / 0.09) * (1.0 - _ease((r - 0.90) / 0.09))
				if go > 0.0:
					_slide = pull
					held = true
					pos += Vector3(0.0, -0.065, -0.140) * go      # 枪往前下方送，手不挡视线
					left = left.lerp(w.charge + Vector3(0, 0, float(w.rack) * pull) + alt.k[0], go) + Vector3(-0.040, 0.0, 0.0) * sin(go * PI)
					lf = lf.lerp(alt.k[1], go)
					ln = ln.lerp(alt.k[2], go)
					alt_l = HumanRig.mix(alt_l, alt.k.slice(3), go)
					alt_t[1] = maxf(reach, go)
	# 拉栓
	if _bolt >= 0.0:
		_bolt += dt / 1.15
		if _bolt >= 1.0:
			_bolt = -1.0
		bolt = _bolt
	if bolt >= 0.0:
		var b := sin(clampf((bolt - 0.25) / 0.6, 0, 1) * PI)
		rot += Vector3(0.05, 0.10, -0.28) * b * (1.0 if _reload < 0.0 else 0.3)
		pos += Vector3(0.0, -0.012, 0.035) * b
		# 右手离开握把去拉枪机
		turn = _ease((bolt - 0.18) / 0.14) * (1.0 - _ease((bolt - 0.72) / 0.14))
		_slide = _ease((bolt - 0.32) / 0.16) * (1.0 - _ease((bolt - 0.54) / 0.18))
		var knob: Vector3 = Basis(Vector3.BACK, deg_to_rad(62.0) * turn) * (w.knob - w.bolt) + w.bolt + Vector3(0, 0, float(w.rack) * _slide)
		var go := _ease((bolt - 0.06) / 0.12) * (1.0 - _ease((bolt - 0.84) / 0.14))
		right = right.lerp(knob + alt.b[0], go) + Vector3(0.030, 0.010, 0.010) * sin(go * PI)
		rf = rf.lerp(alt.b[1], go)
		rn = rn.lerp(alt.b[2], go)
		alt_t[0] = go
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
			pos += Vector3(0, 0.035 + 0.004 * sin(c.plant_t * 14.0), 0.02)
			rot.x += 0.45
			right = alt.b[0] + Vector3(0.022 * sin(floorf(c.plant_t * 7.0 / PI) * 2.4), 0.014 * absf(sin(c.plant_t * 7.0)), 0.014 * cos(floorf(c.plant_t * 7.0 / PI) * 3.7))
			rf = alt.b[1]
			rn = alt.b[2]
			alt_t[0] = 1.0
		else:
			rot.x += 0.3
	root.position = pos
	root.rotation = rot
	# 可动部件
	if bolt < 0.0 and not held:             # 手拉着时由手决定位置，松开才弹回
		_slide = maxf(0.0, _slide - dt * 11.0) if _reload < 0.0 or _reload > 0.92 else _slide * 0.8
	if gun.slide:
		if shells:
			gun.rack(pk)
		var locked: bool = pistol and c.inst() != null and c.inst().ammo == 0 and (_reload < 0.0 or _reload < 0.8)
		if not shells:
			gun.rack(1.0 if locked else (_slide if pistol or _reload >= 0.0 or bolt >= 0.0 else 0.0), turn)
	if gun.mag:
		gun.mag.position = mag_off + gun.hidden_mag
		gun.mag.visible = mag_vis and (gun.hidden_mag == Vector3.ZERO or mag_off != Vector3.ZERO)
	_pose(0, alt_r, alt_t[0])
	_pose(1, alt_l, alt_t[1])
	_hand(0, right, rf, rn)
	var free_hand: bool = id == "knife" or w.get("nade", false)
	_hand(1, left, lf, ln, Vector3(0, -0.6, 0.2) if free_hand else Vector3.ZERO)
	gun.visible = not (w.get("nade", false) and _swing > 0.4)
	_wick(w)

## 燃烧瓶：布条火苗用普通投影画，按两种视场角之比换算到枪模对应的屏幕位置
func _wick(w: Dictionary) -> void:
	var on := w.has("wick") and gun.visible and is_visible_in_tree()
	if flame == null:
		if not on:
			return
		flame = WeaponModel.wick(0.085)
		add_child(flame)
		_flame_light = OmniLight3D.new()
		_flame_light.light_cull_mask = WeaponModel.FP_LAYER
		_flame_light.light_color = Color(1.0, 0.52, 0.18)
		_flame_light.omni_range = 0.7
		add_child(_flame_light)
	flame.visible = on
	_flame_light.visible = on
	if on:
		var p := root.transform * gun_node.transform * (w.wick as Vector3)
		_flame_light.position = p + Vector3(0, 0.04, 0.02)
		_flame_light.light_energy = 0.55 + 0.12 * sin(Time.get_ticks_msec() * 0.021) + 0.08 * sin(Time.get_ticks_msec() * 0.047)
		var k := tan(deg_to_rad(get_viewport().get_camera_3d().fov * 0.5)) / tan(deg_to_rad(WeaponModel.FP_FOV * 0.5))
		flame.position = Vector3(p.x * k, p.y * k, p.z)
		flame.scale = Vector3.ONE * k
