class_name Night
extends Node3D
## 夜间行动：把白天的地图调成月夜，再给人配手电。只改灯光和天空，地图本身不变。
## 谁的手电开着由 Character.lamp 决定（联机时跟着状态走）；别人的手电只有离得最近的几支真的照亮东西，其余只画一个光点。

const GI := 0.055                # 烘焙的日光剩下多少
const MOON := Color(0.50, 0.66, 1.0)
const LIGHTS := 3                # 同时最多几支别人的手电真的发光
const REACH := 45.0

var pc: PlayerControl
var cam: Camera3D
var game: Game
var _mine: SpotLight3D
var _others: Array[SpotLight3D] = []
var _glow := {}                  # 角色 -> 光点
var _tex: GradientTexture2D
var _day := []                   # 手上灯光白天的样子
var _dark := -1.0
var _black := false
var _blink := 0.0

## p 为空就是放回放：没有自己的手，所有手电都算别人的，从 c 这台相机看
func start(g: Game, p: PlayerControl, c: Camera3D = null) -> void:
	game = g
	pc = p
	cam = c if c else p.cam
	if pc:
		_day = [pc.vm.light.light_color, pc.vm.light.get_meta("e"), pc.vm.fill.light_color]
	if g.map.places.is_empty():
		fall(g.map)
		_hands(1.0)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if pc:
		_mine = _torch(g.map)
		pc.cam.add_child(_mine)
		_mine.position = Vector3(0.18, -0.14, 0.0)
	for i in LIGHTS:
		var l := _torch(g.map)
		l.visible = false
		l.light_energy = 4.0
		l.spot_range = 24.0
		add_child(l)
		_others.append(l)
	_tex = GradientTexture2D.new()
	_tex.width = 64
	_tex.height = 64
	_tex.fill = GradientTexture2D.FILL_RADIAL
	_tex.fill_from = Vector2(0.5, 0.5)
	_tex.fill_to = Vector2(1.0, 0.5)
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.0, 0.10, 0.32, 1.0])
	gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 0.98, 0.9, 0.95), Color(1, 0.92, 0.75, 0.22), Color(1, 0.9, 0.7, 0)])
	_tex.gradient = gr

static func _torch(m: GameMap) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	l.light_color = Color(1.0, 0.95, 0.86)
	l.light_energy = 6.0
	l.spot_range = 42.0
	l.spot_attenuation = 1.0
	l.spot_angle = 24.0
	l.spot_angle_attenuation = 0.8
	l.light_cull_mask &= ~WeaponModel.FP_LAYER
	l.shadow_caster_mask &= ~WeaponModel.FP_LAYER
	l.shadow_enabled = true
	l.shadow_bias = 0.06
	l.light_volumetric_fog_energy = 0.7
	return l

## 第一人称的手和枪单独打光，跟着天色变
func _hands(k: float) -> void:
	if pc == null:
		return
	pc.vm.light.light_color = _mix([_day[0]] + SUN, k)
	pc.vm.light.set_meta("e", _mix([_day[1], 1.7, 1.0, 0.9], k))
	pc.vm.fill.light_color = _day[2].lerp(Color(0.5, 0.64, 1.0), k)


## 大镇子一夜里天慢慢黑下来，也可能停电；停电、来电时灯先闪两下
func _follow(dt: float) -> void:
	_dark = game.xs.dark if _dark < 0.0 else move_toward(_dark, game.xs.dark, dt * 0.06)
	dusk(game.map, _dark)
	_hands(_dark)
	if game.xs.black != _black:
		_black = game.xs.black
		_blink = 0.55
	_blink = maxf(_blink - dt, 0.0)
	power(game.map, not _black if _blink == 0.0 else fmod(_blink, 0.22) > 0.11)


func _process(dt: float) -> void:
	if game == null or not is_instance_valid(cam):
		return
	if game.map.places:
		_follow(dt)
	if _mine:
		_mine.visible = pc.c.alive and pc.c.lamp and pc.cam.current
		_mine.shadow_enabled = Settings.quality >= 2    # 光源就在眼睛旁边，影子几乎看不见，画质低就省掉
	var most := clampi(Settings.quality + (0 if Web.on else 1), 1, LIGHTS)
	var eye := cam.global_position
	var l: Array[Character] = []
	for c in game.chars:
		var on := c.lamp and c.alive and c.visible and (pc == null or c != pc.c)
		if on:
			l.append(c)
		var s: Sprite3D = _glow.get(c)
		if on and s == null:
			s = _sprite()
			_glow[c] = s
		if s:
			s.visible = on
			if on:
				var at := _lens(c)
				s.global_position = at
				var k := maxf(c.aim_dir().dot((eye - at).normalized()), 0.0)     # 正对着你最晃眼
				s.modulate.a = 0.22 + 0.78 * k * k
				s.pixel_size = lerpf(0.004, 0.017, k * k * k) * (1.0 + minf(at.distance_to(eye), 50.0) * 0.03)
	l.sort_custom(func(a: Character, b: Character) -> bool: return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	for i in LIGHTS:
		var o := _others[i]
		o.visible = i < mini(most, l.size()) and l[i].global_position.distance_to(eye) < REACH
		if o.visible:
			o.global_position = _lens(l[i])
			o.basis = Basis.from_euler(Vector3(l[i].pitch, l[i].yaw, 0))

## 手电装在枪管旁边
func _lens(c: Character) -> Vector3:
	var p := c.get_global_transform_interpolated().origin + Vector3.UP * (c.eye().y - c.global_position.y - 0.20)
	return p + c.aim_dir() * 0.62 + Basis(Vector3.UP, c.yaw).x * 0.14

func _sprite() -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = _tex
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.shaded = false
	s.double_sided = true
	s.transparent = true
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(s)
	return s

# ---------- 天黑、天亮 ----------

## 四个关口：地图原来的样子、日落、入夜、深夜。中间按比例过渡，亮度差几十倍，所以在对数上取中
const AT := [0.0, 0.36, 0.68, 1.0]
const SUN := [Color(1.0, 0.54, 0.31), Color(0.66, 0.64, 0.90), MOON]
const ENV := {
	ambient_light_color = [Color(0.56, 0.48, 0.66), Color(0.34, 0.42, 0.70), Color(0.25, 0.36, 0.62)],
	ambient_light_energy = [0.36, 0.17, 0.12],
	fog_light_color = [Color(0.30, 0.19, 0.20), Color(0.040, 0.046, 0.078), Color(0.010, 0.016, 0.030)],
}
const FAR := {
	far_sky = [Vector3(0.20, 0.17, 0.27), Vector3(0.050, 0.064, 0.115), Vector3(0.022, 0.033, 0.056)],
	far_bounce = [Vector3(0.17, 0.10, 0.10), Vector3(0.024, 0.026, 0.042), Vector3(0.009, 0.011, 0.018)],
	haze_col = [Vector3(0.24, 0.155, 0.17), Vector3(0.034, 0.040, 0.070), Vector3(0.010, 0.016, 0.030)],
}
const SKY := {
	gain = [0.26, 0.060, 0.022],
	tint = [Vector3(0.92, 0.82, 1.08), Vector3(0.62, 0.76, 1.24), Vector3(0.55, 0.75, 1.25)],
	ground = [Vector3(0.12, 0.09, 0.10), Vector3(0.018, 0.020, 0.032), Vector3(0.006, 0.008, 0.013)],
	haze = [Vector3(0.42, 0.20, 0.17), Vector3(0.058, 0.056, 0.098), Vector3(0.014, 0.021, 0.038)],
	sun_disc = [Vector3(8.0, 2.8, 1.0), Vector3(0.8, 0.8, 1.0), Vector3(1.6, 1.8, 2.2)],
}
const STEP := 1.0 / 240                    # 天每变一次，反光用的天空就要重画，所以一小格一小格地变


static func fall(m: GameMap) -> void:
	if not m.has_meta("day"):
		_turn(m, 1.0)


## 天有多黑：0 是黄昏，1 是深夜（和 fall 一样）。只改灯光和天空，可以每帧调用
static func dusk(m: GameMap, k: float) -> void:
	k = snappedf(clampf(k, 0.0, 1.0), STEP)
	if not is_equal_approx(m.get_meta("dark", 0.0), k):
		_turn(m, k)
		m._far_mat.set_shader_parameter("lit_k", 0.0 if m.has_meta("black") else k * 0.2)        # 远处人家一盏盏亮起来


static func _turn(m: GameMap, k: float) -> void:
	var e := m.environment
	var sky: ShaderMaterial = e.sky.sky_material
	if not m.has_meta("day"):
		var was := {sun = [m.sun.light_color, m.sun.light_energy], env = {}, far = {lit_k = m._far_mat.get_shader_parameter("lit_k")}, sky = {}}
		for x: String in ENV.keys() + ["volumetric_fog_ambient_inject", "tonemap_exposure", "adjustment_saturation"]:
			was.env[x] = e.get(x)
		for x: String in FAR:
			was.far[x] = m._far_mat.get_shader_parameter(x)
		for x: String in SKY:
			was.sky[x] = sky.get_shader_parameter(x)
		m.set_meta("day", was)
	m.set_meta("dark", k)
	var day: Dictionary = m.get_meta("day")
	m.sun.light_color = _mix([day.sun[0]] + SUN, k)
	m.sun.light_energy = _mix([day.sun[1], 1.15, 0.27, 0.21], k)
	for x: String in ENV:
		e.set(x, _mix([day.env[x]] + ENV[x], k))
	e.volumetric_fog_ambient_inject = lerpf(day.env.volumetric_fog_ambient_inject, 0.0, k)
	e.tonemap_exposure = day.env.tonemap_exposure * _mix([1.0, 1.22, 1.85, 2.2], k)
	e.adjustment_saturation = lerpf(day.env.adjustment_saturation, 0.92, k)
	for x: String in FAR:
		m._far_mat.set_shader_parameter(x, _mix([day.far[x]] + FAR[x], k))
	for x: String in SKY:
		sky.set_shader_parameter(x, _mix([day.sky[x]] + SKY[x], k))
	for x: ShaderMaterial in m._gi_mats:
		x.set_shader_parameter("gi_gain", m.gi_gain * _mix([1.0, 0.40, 0.115, GI], k))
		x.set_shader_parameter("dim_k", _mix([1.0, 0.40, 0.115, GI], k))
		x.set_shader_parameter("gi_floor", lerpf(m.gi_floor, minf(m.gi_floor, 0.07) * 0.35, k))      # 新镇子的暗处留一点底光；手工图本来就是 0


## l 是四个关口上的数、颜色或向量
static func _mix(l: Array, k: float) -> Variant:
	var i := 0
	while i < 2 and k > AT[i + 1]:
		i += 1
	var t := inverse_lerp(AT[i], AT[i + 1], k)
	var a: Variant = l[i]
	var b: Variant = l[i + 1]
	if a is float:
		return exp(lerpf(log(a), log(b), t))
	for j in 3:
		a[j] = exp(lerpf(log(maxf(a[j], 1e-4)), log(maxf(b[j], 1e-4)), t))
	return a


## 全镇的灯和亮着的窗一起灭、一起亮，可以重复调用。电台塔顶的红灯自己有电
static func power(m: GameMap, on: bool) -> void:
	if on == not m.has_meta("black"):
		return
	if on:
		for x: Array in m.get_meta("black"):
			if is_instance_valid(x[0]):
				x[0].set(x[1], x[2])
		m.remove_meta("black")
		m._far_mat.set_shader_parameter("lit_k", m.get_meta("dark", 0.0) * 0.2)
		return
	var was := []                              # [东西, 属性, 原来的值]
	for l: Light3D in m.find_children("*", "Light3D", true, false):
		if l != m.sun and not l.has_meta("own_power"):
			was.append([l, "visible", l.visible])
			l.visible = false
	for q: Node3D in m.find_children("*", "MultiMeshInstance3D", true, false):
		if q.has_meta("mains"):
			was.append([q, "visible", q.visible])
			q.visible = false
	for x: Material in m._batch._mats.values() + m._model_mats.values():
		for k: String in ["emission_energy_multiplier", "shader_parameter/emission_k", "shader_parameter/k"]:
			var v: Variant = x.get(k)
			if v is float and v > 0.0 and not x.has_meta("own_power") and (not x is StandardMaterial3D or x.emission_enabled):
				was.append([x, k, v])
				x.set(k, 0.0)
	var panes: Material = m._batch._mats.get("glass")            # 亮着的玻璃窗
	if panes:
		was.append([panes, "shader_parameter/win_k", 1.0])
		panes.set("shader_parameter/win_k", 0.0)
	m.set_meta("black", was)
	m._far_mat.set_shader_parameter("lit_k", 0.0)


static func rise(m: GameMap) -> void:
	power(m, true)
	m.place_reset()
	if not m.has_meta("day"):
		return
	var day: Dictionary = m.get_meta("day")
	m.remove_meta("day")
	m.remove_meta("dark")
	var sky: ShaderMaterial = m.environment.sky.sky_material
	for k: String in day.env:
		m.environment.set(k, day.env[k])
	for k: String in day.far:
		m._far_mat.set_shader_parameter(k, day.far[k])
	for k: String in day.sky:
		sky.set_shader_parameter(k, day.sky[k])
	for x: ShaderMaterial in m._gi_mats:
		x.set_shader_parameter("gi_gain", m.gi_gain)
		x.set_shader_parameter("dim_k", 1.0)
		x.set_shader_parameter("gi_floor", m.gi_floor)
	m.sun.light_color = day.sun[0]
	m.sun.light_energy = day.sun[1]
