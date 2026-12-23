shader_type sky;
// 实拍天空（等距柱状投影）。贴图存 sqrt(亮度/cap)；太阳圆盘已截断，由这里按方向光补画。
uniform sampler2D sky_tex : repeat_enable, filter_linear;
uniform float cap = 6.0;
uniform float gain = 1.0;
uniform float yaw = 0.0;             // 把照片里的太阳转到方向光的方位
uniform vec3 tint = vec3(1.0);
uniform vec3 ground = vec3(0.3);
uniform vec3 haze = vec3(0.6);
uniform float haze_k = 0.0;          // 地平线雾带强度
uniform vec3 sun_disc = vec3(20.0, 17.0, 13.0);

void sky() {
	float y = EYEDIR.y;
	vec2 uv = vec2(atan(EYEDIR.x, -EYEDIR.z) / TAU + yaw, acos(clamp(max(y, 0.004), -1.0, 1.0)) / PI);
	vec3 c = textureLod(sky_tex, uv, 0.0).rgb;
	vec3 col = c * c * cap * gain * tint;
	col = mix(col, haze, haze_k * (1.0 - smoothstep(0.0, 0.22, y)));
	col = mix(ground, col, smoothstep(-0.05, 0.0, y));
	if (LIGHT0_ENABLED && !AT_CUBEMAP_PASS) {
		float s = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		col += sun_disc * (smoothstep(0.99994, 0.99998, s) + pow(s, 1500.0) * 0.10 + pow(s, 120.0) * 0.012);
	}
	COLOR = col;
}
