shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, blend_premul_alpha;
// 火舌：绕竖直轴朝向镜头的面片。INSTANCE_CUSTOM = (种子, 强度, -, -)
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float glow = 1.55;
uniform float soft = 0.22;
uniform float near_fade = 1.0;     // 手里拿着的小火苗离镜头很近，不做近处淡出
varying vec2 cust;
varying float vz;

void vertex() {
	cust = INSTANCE_CUSTOM.xy;
	vec3 o = MODEL_MATRIX[3].xyz;
	vec3 to = CAMERA_POSITION_WORLD - o;
	to.y = 0.0;
	to = normalize(to + vec3(0.0001, 0.0, 0.0));
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), to));
	// 从高处往下看时向后仰一点，不至于只剩一条线
	float tilt = clamp((CAMERA_POSITION_WORLD.y - o.y) / max(distance(CAMERA_POSITION_WORLD, o), 0.1), 0.0, 0.9);
	vec3 up = normalize(vec3(0.0, 1.0, 0.0) - to * tilt * 0.7);
	float k = 0.35 + 0.65 * cust.y;
	vec3 w = o + side * VERTEX.x * length(MODEL_MATRIX[0].xyz) * k + up * VERTEX.y * length(MODEL_MATRIX[1].xyz) * k;
	vec4 c = VIEW_MATRIX * vec4(w, 1.0);
	vz = c.z;
	POSITION = PROJECTION_MATRIX * c;
}

void fragment() {
	float s = cust.x;
	float t = TIME * (0.85 + 0.3 * fract(s * 7.13));
	float y = 1.0 - UV.y;
	float x = UV.x * 2.0 - 1.0;
	float n1 = texture(noise_tex, vec2(UV.x * 0.42 + s, UV.y * 0.55 + t * 0.62)).r - 0.5;
	float n2 = texture(noise_tex, vec2(UV.x * 0.95 - s * 1.7, UV.y * 1.05 + t * 1.15)).r - 0.5;
	x += (n1 * 1.25 + n2 * 0.45) * y;                      // 越往上越飘
	float body = 1.0 - smoothstep(0.0, mix(0.78, 0.10, pow(y, 0.8)), abs(x));
	float top = 1.0 - smoothstep(0.28, 0.98, y + n1 * 0.55 - n2 * 0.35);
	float f = body * top * (0.72 + n2 * 1.1) * smoothstep(0.0, 0.16, y + 0.03 - pow(UV.x * 2.0 - 1.0, 2.0) * 0.16) * 1.35;
	f = clamp(f, 0.0, 1.0) * cust.y;
	f *= smoothstep(1.0, 0.82, abs(UV.x * 2.0 - 1.0));
	float d = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	d = d * 2.0 - 1.0;
#endif
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	f *= clamp((vz - v.z / v.w) / soft, 0.0, 1.0) * mix(1.0, smoothstep(0.15, 0.7, -vz), near_fade);
	// 由外到内：暗红 -> 橙 -> 金黄
	vec3 col = mix(vec3(0.42, 0.022, 0.002), vec3(0.95, 0.135, 0.008), smoothstep(0.05, 0.40, f));
	col = mix(col, vec3(1.0, 0.34, 0.045), smoothstep(0.38, 0.74, f));
	col = mix(col, vec3(1.0, 0.62, 0.20), smoothstep(0.74, 1.0, f));
	float a = smoothstep(0.03, 0.40, f);
	ALBEDO = col * a * glow * (0.55 + 0.65 * f);
	ALPHA = a * 0.80;
}
