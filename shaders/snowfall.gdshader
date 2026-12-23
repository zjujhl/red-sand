shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// 飘雪：固定数量的雪片绕着镜头循环，位置全由着色器算出，不占用 CPU。
uniform sampler2D open_tex : repeat_disable, filter_linear;
uniform vec2 map_size = vec2(84.0, 80.0);
uniform vec3 box = vec3(26.0, 12.0, 26.0);
uniform vec3 wind = vec3(0.7, -1.15, 0.35);
uniform vec3 lit : source_color = vec3(1.0, 0.93, 0.85);
uniform float roof_y = 6.8;
varying float fade;

void vertex() {
	vec3 seed = INSTANCE_CUSTOM.xyz;
	float w = INSTANCE_CUSTOM.w;
	vec3 p = seed * box + wind * TIME * (0.7 + 0.6 * w);
	p += vec3(sin(TIME * (0.6 + w) + w * 40.0), 0.0, cos(TIME * (0.5 + seed.x) + w * 23.0)) * 0.35;
	vec3 c = CAMERA_POSITION_WORLD + vec3(0.0, 1.5, 0.0);
	p = mod(p - c + box * 0.5, box) + c - box * 0.5;
	float d = distance(p, CAMERA_POSITION_WORLD);
	vec3 e = (p - c) / (box * 0.5);
	fade = smoothstep(0.8, 2.2, d) * (1.0 - smoothstep(0.75, 1.0, max(abs(e.x), max(abs(e.y), abs(e.z)))));
	bool inside = p.y < roof_y && textureLod(open_tex, p.xz / map_size, 0.0).g > 0.4;
	float s = inside ? 0.0 : mix(0.006, 0.015, w * w) * (1.0 + d * 0.035);
	vec3 r = INV_VIEW_MATRIX[0].xyz;
	vec3 u = INV_VIEW_MATRIX[1].xyz;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p + (r * VERTEX.x + u * VERTEX.y) * s * 2.0, 1.0);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	ALBEDO = lit;
	ALPHA = (1.0 - smoothstep(0.35, 1.0, d)) * 0.75 * fade;
}
