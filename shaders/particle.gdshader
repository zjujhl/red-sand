shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// 通用软粒子：COLOR=颜色, INSTANCE_CUSTOM = (旋转, 噪声种子, 自发光, 类型 0 烟团 1 圆点)
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float soft = 0.35;
varying vec4 cust;
varying float vz;

void vertex() {
	cust = INSTANCE_CUSTOM;
	float s = length(MODEL_MATRIX[0].xyz);
	float a = cust.x;
	vec2 p = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy * s;
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	c.xy += p;
	vz = c.z;
	POSITION = PROJECTION_MATRIX * c;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float n = texture(noise_tex, UV * 0.55 + vec2(cust.y, cust.y * 1.7)).r;
	float cloud = smoothstep(1.0, 0.25, r + (n - 0.5) * 0.9) * smoothstep(1.0, 0.8, r);
	float dot_a = smoothstep(1.0, 0.55, r);
	float a = mix(cloud, dot_a, cust.w);
	float d = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	d = d * 2.0 - 1.0;
#endif
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float sceneZ = v.z / v.w;
	a *= clamp((vz - sceneZ) / soft, 0.0, 1.0);
	a *= smoothstep(0.12, 0.6, -vz);
	float shade = mix(0.72 + 0.4 * n + 0.18 * (-q.y), 1.0, cust.w);
	ALBEDO = COLOR.rgb * shade * (1.0 + cust.z * 6.0);
	ALPHA = clamp(a * COLOR.a, 0.0, 1.0);
}
