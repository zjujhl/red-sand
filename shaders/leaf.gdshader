shader_type spatial;
render_mode cull_disabled;
// 叶片与杂草：双面、透光、顶点色变化。
#include "res://shaders/gi.gdshaderinc"
uniform vec3 back : source_color = vec3(0.25, 0.32, 0.08);
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment() {
	vec3 gn = normalize(wnrm) * (FRONT_FACING ? 1.0 : -1.0);
	gn = dot(gn, (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz) < 0.0 ? -gn : gn;
	NORMAL = normalize((VIEW_MATRIX * vec4(gn, 0.0)).xyz);
	float v = fract(sin(dot(floor(wpos.xz * 9.0), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 c = COLOR.rgb * (0.78 + 0.44 * v);
	c = mix(c, vec3(0.34, 0.26, 0.11), 0.35 * smoothstep(0.72, 1.0, v));
	float so;
	IRRADIANCE = gi(wpos, vec3(0.0, 1.0, 0.0), gn, so);
	ALBEDO = c;
	BACKLIGHT = c * 0.65 + back * 0.05;
	ROUGHNESS = 0.55;
	SPECULAR = 0.3 * so;
}
