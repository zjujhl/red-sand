class_name Daylight
extends RefCounted
## 新镇子的时辰：太阳高低与颜色、天空照片、薄雾、调色。在地图自己的 _build_light 之后套上。

## sun = [仰角, 颜色, 亮度]；sky = [照片, 照片里太阳的方位, 亮度, 颜色, 地面颜色, 雾带颜色, 雾带强度, 日轮]
const SET := {
	sand = {
		noon = {},
		dusk = {
			sun = [19.0, Color(1.0, 0.70, 0.45), 3.7], sky = ["dusk", 214.8, 0.60, Color(0.98, 0.94, 0.98), Color(0.36, 0.30, 0.26), Color(0.82, 0.62, 0.48), 0.32, Vector3(26, 15, 7)],
			env = {ambient_light_color = Color(0.62, 0.66, 0.80), ambient_light_energy = 0.58, tonemap_exposure = 0.96, fog_light_color = Color(0.68, 0.56, 0.50), fog_density = 0.0012, volumetric_fog_density = 0.003, volumetric_fog_albedo = Color(1.0, 0.92, 0.82), volumetric_fog_anisotropy = 0.5, adjustment_saturation = 0.92},
			far = {haze_col = Vector3(0.50, 0.40, 0.36), far_sky = Vector3(0.42, 0.38, 0.44), far_bounce = Vector3(0.50, 0.32, 0.22)},
			grade = [Color(0.004, 0.010, 0.026), Color(0.236, 0.246, 0.272), Color(0.504, 0.496, 0.490), Color(0.772, 0.746, 0.715), Color(0.995, 0.972, 0.93)],
		},
		dawn = {
			sun = [27.0, Color(1.0, 0.86, 0.72), 2.8], sky = ["dawn", 230.1, 0.92, Color(0.98, 0.97, 1.02), Color(0.36, 0.30, 0.28), Color(0.72, 0.70, 0.70), 0.42, Vector3(20, 16, 12)],
			env = {ambient_light_color = Color(0.72, 0.70, 0.80), ambient_light_energy = 0.62, tonemap_exposure = 0.92, fog_light_color = Color(0.64, 0.64, 0.68), fog_density = 0.0036, volumetric_fog_density = 0.0065, volumetric_fog_albedo = Color(0.98, 0.96, 0.94), volumetric_fog_anisotropy = 0.5, adjustment_saturation = 0.95},
			far = {haze_col = Vector3(0.52, 0.47, 0.47), haze_k = Vector3(0.0085, 18.0, 0.90), far_sky = Vector3(0.46, 0.47, 0.56), far_bounce = Vector3(0.44, 0.36, 0.30)},
			grade = [Color(0.006, 0.012, 0.026), Color(0.238, 0.248, 0.268), Color(0.500, 0.498, 0.500), Color(0.765, 0.748, 0.732), Color(0.99, 0.975, 0.95)],
		},
	},
	snow = {
		noon = {
			sun = [40.0, Color(1.0, 0.93, 0.82), 2.7], sky = ["dawn", 230.1, 1.05, Color(0.80, 0.94, 1.24), Color(0.50, 0.55, 0.64), Color(0.66, 0.74, 0.86), 0.55, Vector3(24, 22, 19)],
			env = {ambient_light_color = Color(0.62, 0.74, 0.96), tonemap_exposure = 0.70, fog_light_color = Color(0.64, 0.72, 0.84), fog_density = 0.0022, volumetric_fog_density = 0.002},
			far = {haze_col = Vector3(0.52, 0.62, 0.76), far_sky = Vector3(0.50, 0.62, 0.84), far_bounce = Vector3(0.46, 0.50, 0.58)},
			grade = [Color(0.0, 0.010, 0.026), Color(0.222, 0.242, 0.268), Color(0.495, 0.505, 0.512), Color(0.770, 0.768, 0.755), Color(0.99, 0.99, 0.975)],
		},
		dusk = {},
		dawn = {
			sun = [17.0, Color(1.0, 0.74, 0.62), 3.0], sky = ["dawn", 230.1, 0.90, Color(0.96, 0.98, 1.08), Color(0.46, 0.49, 0.56), Color(0.82, 0.74, 0.76), 0.42, Vector3(20, 14, 12)],
			env = {ambient_light_color = Color(0.62, 0.72, 0.90), tonemap_exposure = 1.12, fog_light_color = Color(0.68, 0.69, 0.76), fog_density = 0.0032, volumetric_fog_density = 0.0055, volumetric_fog_albedo = Color(1.0, 0.95, 0.96), adjustment_saturation = 1.0},
			far = {haze_col = Vector3(0.55, 0.57, 0.65), haze_k = Vector3(0.0040, 40.0, 0.70), far_sky = Vector3(0.44, 0.48, 0.70), far_bounce = Vector3(0.40, 0.37, 0.46)},
			grade = [Color(0.002, 0.012, 0.030), Color(0.226, 0.242, 0.270), Color(0.496, 0.500, 0.508), Color(0.772, 0.756, 0.738), Color(1.0, 0.985, 0.965)],
		},
	},
}


## az 是太阳从哪边来（弧度），每座镇子不同
static func apply(m: GameMap, look: String, time: String, az: float) -> void:
	var s: Dictionary = SET[look][time]
	var sky: ShaderMaterial = m.environment.sky.sky_material
	if s.has("sun"):
		m.sun.rotation = Vector3(deg_to_rad(-s.sun[0]), az, 0)
		m.sun.light_color = s.sun[1]
		m.sun.light_energy = s.sun[2]
		var k: Array = s.sky
		m.environment.sky.sky_material = m._sky_material(k[0], 6.0, k[1], k[2], k[3], k[4], k[5], k[6], k[7])
	else:
		var d := az - m.sun.rotation.y          # 天空跟着太阳一起转
		m.sun.rotation.y = az
		sky.set_shader_parameter("yaw", sky.get_shader_parameter("yaw") + d / TAU)
	for k: String in s.get("env", {}):
		m.environment.set(k, s.env[k])
	for k: String in s.get("far", {}):
		m._far_mat.set_shader_parameter(k, s.far[k])
	if s.has("grade"):
		m._grade(s.grade)
