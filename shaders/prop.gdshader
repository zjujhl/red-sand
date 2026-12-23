shader_type spatial;
// 扫描道具：贴图 + 实例调色 + 烘焙间接光 + 落灰。实例颜色 rgb 为目标底色，a 为改色程度（0 保留原贴图）。
#include "res://shaders/gi.gdshaderinc"
uniform sampler2D alb_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D nrm_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic; // R=AO G=粗糙 B=金属
uniform sampler2D emi_tex : source_color, hint_default_black, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 emission : source_color = vec3(1.0);
uniform float emission_k = 0.0;
uniform bool emi_flat = false;
uniform float mean_lum = 0.3;
uniform float uv_scale = 1.0;
uniform float nrm_k = 1.0;
uniform vec3 dust : source_color = vec3(0.66, 0.58, 0.46);
uniform float dust_k = 0.4;
uniform bool orh_layout = false;     // 地表材质的 *_o 图：B 是高度而不是金属度
uniform bool leafy = false;
uniform bool snowy = false;           // 雪天：朝上的面积雪，屋内除外
uniform sampler2D open_tex : repeat_disable, filter_linear;
uniform vec2 map_size = vec2(80.0);
varying vec3 wpos;
varying vec3 wnrm;
varying flat vec4 tint;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	tint = COLOR;
}

void fragment() {
	vec2 uv = UV * uv_scale;
	vec3 c = texture(alb_tex, uv).rgb;
	vec3 o = texture(orm_tex, uv).rgb;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(c * mix(vec3(1.0), tint.rgb, step(tint.a, 0.001)), tint.rgb * clamp(l / mean_lum, 0.0, 2.2), tint.a);
	vec3 gn = normalize(wnrm);
	float n1 = texture(noise_tex, wpos.xz * 0.6 + wpos.y * 0.31).r;
	float d = dust_k * (smoothstep(0.35, 0.95, gn.y) * smoothstep(0.30, 0.62, n1) + 0.7 * (1.0 - smoothstep(0.0, 0.35, wpos.y + (n1 - 0.5) * 0.5)) * step(-0.2, gn.y));
	if (snowy) {
		float up = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
		d = smoothstep(0.35, 0.75, up + (n1 - 0.5) * 0.5) * dust_k * (wpos.y < 7.0 ? 1.0 - smoothstep(0.35, 1.0, texture(open_tex, wpos.xz / map_size).g) : 1.0);
	}
	c = mix(c, dust, clamp(d, 0.0, snowy ? 0.96 : 0.85));
	c *= 0.86 + 0.28 * n1;
	NORMAL_MAP = texture(nrm_tex, uv).rgb;
	NORMAL_MAP_DEPTH = nrm_k;
	float so;
	IRRADIANCE = gi(wpos, gn, gn, so);
	ALBEDO = c;
	AO = o.r;
	METALLIC = orh_layout ? 0.0 : o.b * (1.0 - d) * so * 0.8;
	ROUGHNESS = mix(clamp(o.g, 0.12, 1.0), 0.95, clamp(d, 0.0, 1.0));
	SPECULAR = 0.45 * so;
	if (leafy) BACKLIGHT = c * 0.7;
	EMISSION = emission * emission_k * (emi_flat ? vec3(0.5 + 0.5 * l / mean_lum) : texture(emi_tex, uv).rgb);
}
