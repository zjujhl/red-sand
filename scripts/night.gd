class_name Night
extends Node3D
## 夜间行动：把白天的地图调成月夜，再给人配手电。只改灯光和天空，地图本身不变。
## 谁的手电开着由 Character.lamp 决定（联机时跟着状态走）；别人的手电只有离得最近的几支真的照亮东西，其余只画一个光点。

const GI := 0.055                # 烘焙的日光剩下多少
const MOON := Color(0.50, 0.66, 1.0)
const LIGHTS := 3                # 同时最多几支别人的手电真的发光
const REACH := 45.0

var pc: PlayerControl
var game: Game
var _mine: SpotLight3D
var _others: Array[SpotLight3D] = []
var _glow := {}                  # 角色 -> 光点
var _tex: GradientTexture2D

func start(g: Game, p: PlayerControl) -> void:
	game = g
	pc = p
	fall(g.map)
	pc.vm.light.light_color = MOON
	pc.vm.light.set_meta("e", 0.9)
	pc.vm.fill.light_color = Color(0.5, 0.64, 1.0)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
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

func _process(_dt: float) -> void:
	if game == null or not is_instance_valid(pc):
		return
	_mine.visible = pc.c.alive and pc.c.lamp and pc.cam.current
	_mine.shadow_enabled = Settings.quality >= 2        # 光源就在眼睛旁边，影子几乎看不见，画质低就省掉
	var most := clampi(Settings.quality + (0 if Web.on else 1), 1, LIGHTS)
	var eye := pc.cam.global_position
	var l: Array[Character] = []
	for c in game.chars:
		var on := c.lamp and c.alive and c.visible and c != pc.c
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

const FAR := {far_sky = Vector3(0.022, 0.033, 0.056), far_bounce = Vector3(0.009, 0.011, 0.018), haze_col = Vector3(0.010, 0.016, 0.030)}
const SKY := {gain = 0.022, tint = Vector3(0.55, 0.75, 1.25), ground = Vector3(0.006, 0.008, 0.013), haze = Vector3(0.014, 0.021, 0.038), sun_disc = Vector3(1.6, 1.8, 2.2)}

static func fall(m: GameMap) -> void:
	if m.has_meta("day"):
		return
	var e := m.environment
	var sky: ShaderMaterial = e.sky.sky_material
	var day := {sun = [m.sun.light_color, m.sun.light_energy], env = {}, far = {}, sky = {}}
	for k in ["ambient_light_color", "ambient_light_energy", "fog_light_color", "volumetric_fog_ambient_inject", "volumetric_fog_density", "tonemap_exposure", "adjustment_saturation"]:
		day.env[k] = e.get(k)
	for k: String in FAR:
		day.far[k] = m._far_mat.get_shader_parameter(k)
		m._far_mat.set_shader_parameter(k, FAR[k])
	for k: String in SKY:
		day.sky[k] = sky.get_shader_parameter(k)
		sky.set_shader_parameter(k, SKY[k])
	m.set_meta("day", day)
	for x: ShaderMaterial in m._gi_mats:
		x.set_shader_parameter("gi_gain", m.gi_gain * GI)
		x.set_shader_parameter("gi_floor", minf(m.gi_floor, 0.07) * 0.35)      # 新镇子的暗处留一点底光；手工图本来就是 0
	m.sun.light_color = MOON
	m.sun.light_energy = 0.21
	e.ambient_light_color = Color(0.25, 0.36, 0.62)
	e.ambient_light_energy = 0.12
	e.fog_light_color = Color(0.010, 0.016, 0.030)
	e.volumetric_fog_ambient_inject = 0.0
	e.tonemap_exposure *= 2.2
	e.adjustment_saturation = 0.92

static func rise(m: GameMap) -> void:
	if not m.has_meta("day"):
		return
	var day: Dictionary = m.get_meta("day")
	m.remove_meta("day")
	var sky: ShaderMaterial = m.environment.sky.sky_material
	for k: String in day.env:
		m.environment.set(k, day.env[k])
	for k: String in day.far:
		m._far_mat.set_shader_parameter(k, day.far[k])
	for k: String in day.sky:
		sky.set_shader_parameter(k, day.sky[k])
	for x: ShaderMaterial in m._gi_mats:
		x.set_shader_parameter("gi_gain", m.gi_gain)
		x.set_shader_parameter("gi_floor", m.gi_floor)
	m.sun.light_color = day.sun[0]
	m.sun.light_energy = day.sun[1]
