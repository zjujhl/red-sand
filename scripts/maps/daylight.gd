class_name Daylight
extends RefCounted
## 新镇子的时辰：太阳高低与颜色、天空照片、薄雾、调色。在地图自己的 _build_light 之后套上。

## sun = [仰角, 颜色, 亮度]；sky = [照片, 照片里太阳的方位, 亮度, 颜色, 地面颜色, 雾带颜色, 雾带强度, 日轮]
const SET := {
	sand = {
		noon = {},
		dusk = {
			sun = [19.0, Color(1.0, 0.56, 0.27), 3.9], sky = ["dusk", 214.8, 0.62, Color(1.10, 0.90, 0.86), Color(0.40, 0.27, 0.20), Color(0.95, 0.56, 0.32), 0.62, Vector3(26, 13, 5)],
			env = {ambient_light_color = Color(0.74, 0.62, 0.70), ambient_light_energy = 0.55, tonemap_exposure = 0.98, fog_light_color = Color(0.78, 0.52, 0.38), fog_density = 0.0022, volumetric_fog_density = 0.006, volumetric_fog_albedo = Color(1.0, 0.84, 0.66), volumetric_fog_anisotropy = 0.65},
			far = {haze_col = Vector3(0.56, 0.36, 0.26), far_sky = Vector3(0.42, 0.38, 0.44), far_bounce = Vector3(0.50, 0.32, 0.22)},
			grade = [Color(0.010, 0.006, 0.026), Color(0.246, 0.236, 0.270), Color(0.515, 0.488, 0.478), Color(0.780, 0.735, 0.690), Color(1.0, 0.965, 0.90)],
		},
		dawn = {
			sun = [27.0, Color(1.0, 0.79, 0.60), 2.7], sky = ["dawn", 230.1, 0.92, Color(0.98, 0.97, 1.02), Color(0.36, 0.30, 0.28), Color(0.80, 0.70, 0.66), 0.72, Vector3(20, 15, 10)],
			env = {ambient_light_color = Color(0.72, 0.70, 0.80), ambient_light_energy = 0.62, tonemap_exposure = 0.92, fog_light_color = Color(0.70, 0.64, 0.64), fog_density = 0.0068, volumetric_fog_density = 0.013, volumetric_fog_albedo = Color(1.0, 0.93, 0.88), volumetric_fog_anisotropy = 0.6},
			far = {haze_col = Vector3(0.52, 0.47, 0.47), haze_k = Vector3(0.0085, 18.0, 0.90), far_sky = Vector3(0.46, 0.47, 0.56), far_bounce = Vector3(0.44, 0.36, 0.30)},
			grade = [Color(0.010, 0.012, 0.028), Color(0.246, 0.250, 0.272), Color(0.505, 0.496, 0.498), Color(0.765, 0.742, 0.728), Color(0.99, 0.97, 0.945)],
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
			sun = [16.0, Color(1.0, 0.66, 0.58), 2.6], sky = ["dawn", 230.1, 0.80, Color(1.06, 0.92, 1.08), Color(0.44, 0.44, 0.56), Color(0.88, 0.70, 0.74), 0.70, Vector3(20, 12, 10)],
			env = {ambient_light_color = Color(0.62, 0.64, 0.90), tonemap_exposure = 0.92, fog_light_color = Color(0.72, 0.66, 0.76), fog_density = 0.0060, volumetric_fog_density = 0.011, volumetric_fog_albedo = Color(1.0, 0.92, 0.94)},
			far = {haze_col = Vector3(0.58, 0.54, 0.64), haze_k = Vector3(0.0040, 40.0, 0.70), far_sky = Vector3(0.44, 0.48, 0.70), far_bounce = Vector3(0.40, 0.37, 0.46)},
			grade = [Color(0.006, 0.010, 0.034), Color(0.232, 0.238, 0.278), Color(0.500, 0.494, 0.512), Color(0.770, 0.748, 0.742), Color(1.0, 0.98, 0.965)],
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
