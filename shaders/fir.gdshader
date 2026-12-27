shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;
// 冷杉切片：4 张竖片 + 12 张水平片。正对的片子最清楚，侧对的渐隐，避免看出是纸片。
#include "res://shaders/gi.gdshaderinc"
uniform sampler2D tex : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 sky_col = vec3(0.35, 0.45, 0.65);
uniform vec3 haze_col = vec3(0.6);
uniform float dim_k = 1.0;            // 天黑时天光和雾一起暗下来
uniform vec3 haze_k = vec3(0.0022, 35.0, 0.6);
varying vec3 wpos;
varying vec3 axis_n;
varying float dim;
varying float face;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 pn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 o = MODEL_MATRIX[3].xyz;
	axis_n = normalize(vec3(wpos.x - o.x, 0.9 + 0.12 * (wpos.y - o.y), wpos.z - o.z));      // 按树冠外形取法线，明暗连续
	dim = COLOR.r;
	face = abs(dot(normalize(CAMERA_POSITION_WORLD - (o + vec3(0.0, NORMAL.y > 0.5 ? wpos.y - o.y : 4.0, 0.0))), pn));
}

void fragment() {
	vec4 t = texture(tex, UV);
	ALPHA = t.a * smoothstep(0.10, 0.34, face);
	ALPHA_SCISSOR_THRESHOLD = 0.34;
	float up = smoothstep(0.25, 0.6, t.g);
	ALBEDO = t.rgb * dim;
	NORMAL = normalize((VIEW_MATRIX * vec4(axis_n, 0.0)).xyz);
	BACKLIGHT = t.rgb * 0.35;
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	float so;
	vec4 g = gi(vec3(wpos.x, min(wpos.y, 9.0), wpos.z), vec3(0.0), axis_n, so);
	IRRADIANCE = vec4(mix(sky_col * dim_k * (0.65 + 0.35 * axis_n.y), g.rgb, g.a * step(wpos.y, 11.0)), 1.0);
	float d = distance(wpos, CAMERA_POSITION_WORLD);
	FOG = vec4(haze_col * dim_k, min(1.0 - exp(-max(d - haze_k.y, 0.0) * haze_k.x), haze_k.z));
}
