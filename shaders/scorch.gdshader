shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;
// 地面焦痕与余烬。INSTANCE_CUSTOM = (种子, 焦痕浓度, 燃烧强度, -)
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
varying vec3 cust;

void vertex() {
	cust = INSTANCE_CUSTOM.xyz;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float n = texture(noise_tex, UV * 0.6 + cust.x).r;
	float n2 = texture(noise_tex, UV * 2.3 - cust.x * 1.3 + vec2(TIME * 0.05, 0.0)).r;
	float a = smoothstep(1.0, 0.25, r + (n - 0.5) * 0.7) * cust.y;
	ALBEDO = vec3(0.012, 0.010, 0.009);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	float hot = smoothstep(0.52, 0.78, n2) * smoothstep(0.9, 0.2, r) * cust.z;
	EMISSION = vec3(1.0, 0.20, 0.02) * hot * 2.4;
	ALPHA = clamp(a * 0.62, 0.0, 1.0);
}
