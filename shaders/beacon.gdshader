shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled, blend_add, fog_disabled;
// 塔顶的航标灯：一明一灭的光晕，离得再远也看得见
uniform vec3 col = vec3(1.0, 0.06, 0.03);
uniform float size = 1.5;
uniform float steady = 0.0;          // 1 为常亮
varying float on;

void vertex() {
	vec4 c = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	c.xy += VERTEX.xy * size * (1.0 + max(-c.z, 0.0) * 0.018);
	VERTEX = c.xyz;
	on = max(steady, 0.12 + 0.88 * smoothstep(0.1, 0.6, sin(TIME * 2.6)));
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float g = pow(max(1.0 - r, 0.0), 3.0) + 1.6 * smoothstep(0.16, 0.05, r);
	ALBEDO = mix(col, vec3(1.0), smoothstep(0.12, 0.0, r) * 0.6) * g * on;
}
