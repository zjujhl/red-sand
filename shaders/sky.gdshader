shader_type sky;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 top_color : source_color = vec3(0.16, 0.36, 0.66);
uniform vec3 mid_color : source_color = vec3(0.42, 0.62, 0.82);
uniform vec3 horizon_color : source_color = vec3(0.90, 0.78, 0.62);
uniform vec3 ground_color : source_color = vec3(0.52, 0.42, 0.31);

void sky() {
	float y = EYEDIR.y;
	vec3 col = mix(mid_color, top_color, smoothstep(0.12, 0.75, y));
	col = mix(horizon_color, col, smoothstep(-0.02, 0.26, y));
	col = mix(ground_color, col, smoothstep(-0.06, 0.0, y));
	if (y > 0.02) {
		vec2 uv = EYEDIR.xz / (y + 0.18) * 0.10;
		float c = textureLod(noise_tex, uv, 0.0).r * 0.6 + textureLod(noise_tex, uv * 2.7 + 0.3, 0.0).r * 0.28 + textureLod(noise_tex, uv * 7.0, 0.0).r * 0.12;
		c = smoothstep(0.52, 0.74, c) * smoothstep(0.03, 0.22, y);
		col = mix(col, vec3(1.0, 0.95, 0.88), c * 0.75);
	}
	if (LIGHT0_ENABLED) {
		float s = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		col += vec3(1.0, 0.82, 0.55) * (pow(s, 1800.0) * 6.0 + pow(s, 60.0) * 0.25 + pow(s, 8.0) * 0.12);
	}
	COLOR = col;
}
