shader_type spatial;
render_mode blend_mix, depth_draw_never;
// 褪色喷漆：半透明盖在地面/墙面上，颗粒与成片磨损，雨水冲淡。
#include "res://shaders/gi.gdshaderinc"
uniform vec4 paint : source_color = vec4(1.0);
uniform float wear = 0.5;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
float n(vec2 p) { return texture(noise_tex, p).r; }
void fragment() {
	vec3 a = abs(wnrm);
	vec2 uv = a.y > 0.6 ? wpos.xz : (a.x > a.z ? wpos.zy : wpos.xy);
	float big = n(uv * 0.23 + 0.17) * 0.55 + n(uv * 0.71 + 0.4) * 0.45;
	float fine = n(uv * 3.1 + 0.3) * 0.45 + n(uv * 9.7) * 0.55;
	float w = big * 0.55 + fine * 0.45;                                   // 0.5 附近
	float worn = smoothstep(0.64 - wear * 0.20, 0.72 - wear * 0.13, w);     // 整块脱落
	float speck = smoothstep(0.54, 0.66, fine) * 0.45;                       // 露出底材颗粒
	vec3 c = paint.rgb * COLOR.rgb;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(vec3(l), c, 0.72) * (0.72 + 0.5 * n(uv * 0.9));                 // 日晒褪色
	float so;
	vec3 gn = normalize(wnrm);
	IRRADIANCE = gi(wpos, gn, gn, so);
	ALBEDO = c;
	ALPHA = clamp((0.86 - 0.16 * wear) * (1.0 - worn * 0.94) * (1.0 - speck), 0.0, 1.0);
	ROUGHNESS = 0.9;
	SPECULAR = 0.25 * so;
}
