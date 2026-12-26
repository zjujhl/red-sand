shader_type canvas_item;
render_mode unshaded, blend_disabled;
// 现场算间接光（scripts/gi_live.gd）。每个像素是一个采样点的一种颜色：r 平均亮度，gba 三个方向的偏向（L0 + L1）。
// 横向三段依次是红、绿、蓝；纵向先高度后南北。
uniform sampler2D hgt : filter_nearest, repeat_disable;     // r 实心高度 g 顶板底 b 顶板顶
uniform sampler2D alb : filter_nearest, repeat_disable;
uniform sampler2D prev : filter_linear, repeat_disable;
uniform sampler2D sky_tex : repeat_enable, filter_linear;
uniform vec3 dims = vec3(80.0, 12.0, 88.0);       // 采样点个数
uniform float bounce = 0.0;
uniform float cap; uniform float gain; uniform float yaw; uniform vec3 tint; uniform vec3 ground; uniform vec3 haze; uniform float haze_k;
uniform vec3 sun_dir; uniform vec3 sun_col;
uniform int rays = 64;
uniform vec4 top = vec4(0.0);      // 楼顶的颜色（积雪）；a 为 0 时和墙一样
const float S = 0.5;       // 高度图一格的米数

vec3 sky(vec3 d) {
	if (d.y < -0.01) return ground * 0.6;
	vec2 uv = vec2(atan(d.x, -d.z) / TAU + yaw, acos(clamp(max(d.y, 0.004), -1.0, 1.0)) / PI);
	vec3 c = textureLod(sky_tex, uv, 0.0).rgb;
	c = c * c * cap * gain * tint;
	return mix(c, haze, haze_k * (1.0 - smoothstep(0.0, 0.22, d.y)));
}
// 返回 t，<0 没打中；n 为法线
float march(vec3 o, vec3 d, float far, out vec3 n, out ivec2 hc) {
	ivec2 sz = textureSize(hgt, 0);
	ivec2 c = ivec2(floor(o.xz / S));
	vec2 dd = vec2(abs(d.x) < 1e-5 ? 1e-5 : d.x, abs(d.z) < 1e-5 ? 1e-5 : d.z);
	vec2 inv = 1.0 / dd;
	ivec2 st = ivec2(sign(dd));
	vec2 nx = ((vec2(c) + max(vec2(st), 0.0)) * S - o.xz) * inv;
	vec2 dt = abs(S * inv);
	float t = 0.0; vec3 side = vec3(0.0, 1.0, 0.0);
	n = vec3(0.0); hc = c;
	for (int i = 0; i < 200; i++) {
		if (c.x < 0 || c.y < 0 || c.x >= sz.x || c.y >= sz.y) return -1.0;
		float t1 = min(min(nx.x, nx.y), far);
		vec4 h = texelFetch(hgt, c, 0);
		float a = o.y + d.y * t; float b = o.y + d.y * t1;
		if (a < h.r) { n = side; hc = c; return max(t, 1e-3); }
		if (b < h.r) { n = vec3(0.0, 1.0, 0.0); hc = c; return (h.r - o.y) / d.y; }
		if (h.b > 0.0) {
			if (a > h.g && a < h.b) { n = side; hc = c; return max(t, 1e-3); }
			if (a <= h.g && b > h.g) { n = vec3(0.0, -1.0, 0.0); hc = c; return (h.g - o.y) / d.y; }
			if (a >= h.b && b < h.b) { n = vec3(0.0, 1.0, 0.0); hc = c; return (h.b - o.y) / d.y; }
		}
		if (t1 >= far || (a > 9.6 && d.y > 0.0)) return -1.0;
		t = t1;
		if (nx.x < nx.y) { nx.x += dt.x; c.x += st.x; side = vec3(-float(st.x), 0.0, 0.0); }
		else { nx.y += dt.y; c.y += st.y; side = vec3(0.0, 0.0, -float(st.y)); }
	}
	return -1.0;
}
vec4 cell(ivec3 p, int col) {
	p = clamp(p, ivec3(0), ivec3(dims) - 1);
	return texelFetch(prev, ivec2(p.x + col * int(dims.x), p.z * int(dims.y) + p.y), 0);
}
float irr(vec3 p, vec3 n, int col) {
	vec3 q = (p + n * 0.55) * vec3(1.0, 1.25, 1.0) - 0.5;
	ivec3 b = ivec3(floor(q)); vec3 f = q - vec3(b);
	vec4 s = vec4(0.0);
	for (int i = 0; i < 8; i++) {
		ivec3 o = ivec3(i & 1, (i >> 1) & 1, (i >> 2) & 1);
		vec3 w = mix(1.0 - f, f, vec3(o));
		s += cell(b + o, col) * w.x * w.y * w.z;
	}
	return max(s.x + dot(s.yzw, n), s.x * 0.12);
}
bool solid(vec3 p) {
	vec4 h = texelFetch(hgt, clamp(ivec2(floor(p.xz / S)), ivec2(0), textureSize(hgt, 0) - 1), 0);
	return p.y < h.r + 0.02 || (h.b > 0.0 && p.y > h.g - 0.02 && p.y < h.b + 0.02);
}
void fragment() {
	ivec2 px = ivec2(FRAGCOORD.xy);
	int col = px.x / int(dims.x);
	vec3 sel = vec3(col == 0 ? 1.0 : 0.0, col == 1 ? 1.0 : 0.0, col == 2 ? 1.0 : 0.0);
	ivec3 id = ivec3(px.x % int(dims.x), px.y % int(dims.y), px.y / int(dims.y));
	vec3 p = (vec3(id) + 0.5) * vec3(1.0, 0.8, 1.0);
	if (solid(p)) {                        // 埋在墙里的点取最近的空处
		float best = 99.0; vec3 q = p;
		for (int x = -2; x <= 2; x++) for (int z = -2; z <= 2; z++) for (int y = 0; y <= 1; y++) {
			vec3 o = vec3(float(x), float(y) * 0.8, float(z));
			float l = dot(o, o) + float(y);
			if (l < best && l > 0.0 && !solid(p + o)) { best = l; q = p + o; }
		}
		p = q;
	}
	vec4 acc = vec4(0.0);
	if (!solid(p)) {
		float r0 = fract(sin(dot(vec3(id), vec3(12.99, 78.23, 37.72))) * 43758.5) * TAU;
		for (int i = 0; i < rays; i++) {
			float k = (float(i) + 0.5) / float(rays);
			float cy = 1.0 - 2.0 * k; float sy = sqrt(1.0 - cy * cy); float a = 10.1664 * (float(i) + 0.5) + r0;
			vec3 d = vec3(cos(a) * sy, cy, sin(a) * sy);
			vec3 n; ivec2 hc; float L;
			float t = march(p, d, 200.0, n, hc);
			if (t < 0.0) L = dot(sky(d), sel);
			else {
				vec3 h = p + d * t + n * 0.03;
				vec3 ac = texelFetch(alb, hc, 0).rgb;
				if (n.y > 0.5 && h.y > 4.0) ac = mix(ac, top.rgb, top.a);
				float al = dot(ac, sel);
				float e = 0.0; float cs = dot(n, sun_dir);
				vec3 n2; ivec2 c2;
				if (cs > 0.0 && march(h, sun_dir, 200.0, n2, c2) < 0.0) e = cs * dot(sun_col, sel);
				if (bounce > 0.0) e += irr(h, n, col);
				L = al * e;
			}
			acc += vec4(L, 2.0 * L * d) / float(rays);
		}
	}
	COLOR = acc;
}
