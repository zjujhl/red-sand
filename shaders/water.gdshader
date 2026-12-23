shader_type spatial;
render_mode cull_back;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) {
	return texture(noise_tex, p * 0.045 + vec2(TIME * 0.006, TIME * 0.004)).r
		+ texture(noise_tex, p * 0.11 - vec2(TIME * 0.009, -TIME * 0.006)).r * 0.5
		+ texture(noise_tex, p * 0.31 + vec2(-TIME * 0.02, TIME * 0.013)).r * 0.16;
}
void fragment() {
	vec2 p = wpos.xz;
	float e = 0.12 + length(VERTEX) * 0.004;
	float h0 = h(p);
	vec2 g = vec2(h(p + vec2(e, 0.0)) - h0, h(p + vec2(0.0, e)) - h0) / e;
	g *= 0.55 / (1.0 + length(VERTEX) * 0.02);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(-g.x, 1.0, -g.y)), 0.0)).xyz);
	float foam = smoothstep(0.35, 0.0, wpos.x - 78.0 + (h0 - 0.8) * 0.8);
	ALBEDO = mix(vec3(0.035, 0.065, 0.07) + vec3(0.02, 0.035, 0.035) * smoothstep(0.7, 1.1, h0), vec3(0.45, 0.5, 0.5), foam * 0.5);
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
}
