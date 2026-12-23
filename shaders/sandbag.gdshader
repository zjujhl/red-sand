shader_type spatial;
render_mode cull_disabled;
// 麻布沙袋：烘焙的褶皱法线与遮蔽（图集）+ 按真实针脚尺寸平铺的麻布细节 + 缝线、色带、积沙。
// 实例颜色 rgb 为布料底色，a 为每袋随机数。
#include "res://shaders/gi.gdshaderinc"
uniform sampler2D nrm_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D mask_tex : hint_default_white, filter_linear_mipmap_anisotropic;   // R 遮蔽  G 缝线  B 收拢
uniform sampler2D weave_a : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D weave_n : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D weave_o : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 weave_mean = vec3(0.28, 0.20, 0.11);
uniform vec2 sheet = vec2(3.413, 2.276);     // 整张图集对应的布料尺寸（米）
uniform float weave_size = 0.36;
uniform vec3 dust = vec3(0.50, 0.42, 0.32);
varying vec3 wpos;
varying vec3 wnrm;
varying flat vec4 bag;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	bag = COLOR;
}

void fragment() {
	float rnd = bag.a;
	vec2 cloth = UV * sheet;
	vec2 q = cloth / weave_size + rnd * 7.0;
	vec3 m = texture(mask_tex, UV).rgb;
	vec3 wa = texture(weave_a, q).rgb;
	vec3 wo = texture(weave_o, q).rgb;
	vec2 wn = texture(weave_n, q).xy * 2.0 - 1.0;
	vec2 bn = texture(nrm_tex, UV).xy * 2.0 - 1.0;
	float lw = dot(wa, vec3(0.2126, 0.7152, 0.0722)) / dot(weave_mean, vec3(0.2126, 0.7152, 0.0722));
	float n1 = texture(noise_tex, wpos.xz * 0.7 + wpos.y * 0.43 + rnd).r;
	float n2 = texture(noise_tex, cloth * 1.7 + rnd * 3.0).r;
	float n3 = texture(noise_tex, cloth * 7.0 + rnd).r;
	// 经纬线与孔眼：线亮、孔暗
	float thread = mix(smoothstep(0.18, 0.62, wo.b), 0.62, m.b * 0.85);
	lw = mix(lw, 1.0, m.b * 0.8);
	wn *= 1.0 - 0.7 * m.b;
	vec3 c = bag.rgb * mix(vec3(lw), wa / weave_mean, 0.35 * (1.0 - m.b)) * mix(0.58, 1.12, thread);
	// 粗细不匀的纱：沿经、纬方向各有一组深浅条
	c *= 0.86 + 0.28 * mix(texture(noise_tex, vec2(cloth.x * 0.35, cloth.y * 9.0) + rnd).r, texture(noise_tex, vec2(cloth.x * 9.0, cloth.y * 0.35) + rnd).r, 0.5);
	// 部分袋子织有色带
	float cv = fract(UV.y * 2.0) * 1.138;
	float mid = min(abs(cv - 0.29), abs(cv - 0.85));
	float band = (1.0 - smoothstep(0.012, 0.015, abs(mid - 0.035))) * step(0.72, rnd);
	c = mix(c, vec3(0.10, 0.17, 0.24) * lw * mix(0.6, 1.1, thread), band * 0.62 * mix(0.45, 1.0, smoothstep(0.30, 0.55, n3)));
	// 水渍、磨白
	c *= 1.0 - 0.22 * smoothstep(0.52, 0.74, n2 * 0.7 + n3 * 0.3);
	c = mix(c, vec3(dot(c, vec3(0.33))) * vec3(1.35, 1.25, 1.08), 0.35 * smoothstep(0.52, 0.36, n2));
	c = mix(c, vec3(0.44, 0.39, 0.31), m.g * 0.85);
	vec3 gn = normalize(wnrm) * (FRONT_FACING ? 1.0 : -1.0);
	// 朝上的面和褶皱里积沙，贴地处返潮
	float d = 0.55 * smoothstep(0.45, 0.95, gn.y) * smoothstep(0.34, 0.60, n1 * 0.7 + n3 * 0.3);
	d = max(d, 0.40 * (1.0 - m.r) * smoothstep(0.1, 0.6, gn.y));
	c = mix(c, dust * (0.82 + 0.30 * thread), d);
	float low = 1.0 - smoothstep(0.02, 0.30, wpos.y + (n1 - 0.5) * 0.35);
	c = mix(c, c * vec3(0.62, 0.55, 0.47), low * 0.55);
	ALBEDO = c * mix(0.55, 1.0, m.r);
	vec2 k = bn + wn * 1.5 * (1.0 - 0.6 * d);
	NORMAL_MAP = vec3(clamp(k, vec2(-0.98), vec2(0.98)) * 0.5 + 0.5, 1.0);
	NORMAL_MAP_DEPTH = 1.25;
	float so;
	IRRADIANCE = gi(wpos, gn, gn, so);
	AO = m.r * mix(0.70, 1.0, wo.r);
	AO_LIGHT_AFFECT = 0.35;
	ROUGHNESS = 0.96;
	SPECULAR = 0.18 * so;
	RIM = 0.18;
	RIM_TINT = 0.8;
}
