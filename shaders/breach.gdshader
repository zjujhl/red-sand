shader_type spatial;
// 能炸开的墙（scripts/breach.gd）：没炸时是补砌的砖面，带裂缝和喷漆记号；t 大于 0 后各碎块自己飞出去、落地躺平。
#include "res://shaders/gi.gdshaderinc"
uniform sampler2D alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 mean = vec3(0.5);
uniform vec3 tint = vec3(0.4, 0.2, 0.12);
uniform float size = 3.0;
uniform vec3 paint : source_color = vec3(0.90, 0.89, 0.86);      // 记号的漆
uniform float t = 0.0;
uniform vec3 hit = vec3(0.0, 1.2, 0.0);
uniform float push = 1.0;
varying vec3 lp;
varying vec3 ln;
varying float face;
varying vec3 wp;
varying vec3 wn;

vec3 rnd(float s) { return fract(sin(vec3(s * 91.7, s * 47.3, s * 13.1) * 78.233) * 43758.5); }

mat3 rot(vec3 a, float x) {
	float c = cos(x), s = sin(x), k = 1.0 - c;
	return mat3(vec3(c + a.x * a.x * k, a.y * a.x * k + a.z * s, a.z * a.x * k - a.y * s),
		vec3(a.x * a.y * k - a.z * s, c + a.y * a.y * k, a.z * a.y * k + a.x * s),
		vec3(a.x * a.z * k + a.y * s, a.y * a.z * k - a.x * s, c + a.z * a.z * k));
}

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
	face = CUSTOM0.w;
	vec3 c = vec3(CUSTOM0.xy, 0.0);
	vec3 r = rnd(CUSTOM0.z);
	// 边上留一圈参差的断口，其余飞出去
	bool keep = abs(c.x) > 0.80 + r.y * 0.16 || c.y > 2.38 + r.z * 0.2;
	if (t > 0.0 && !keep) {
		vec3 d = c - hit;
		float near = 1.0 / (0.35 + dot(d, d));
		vec3 v = vec3(d.x * 1.6 + (r.x - 0.5) * 1.6, r.y * 1.8 + d.y * 0.6, push * (1.5 + 3.6 * near * (0.4 + r.z)));
		float lie = 0.05 + r.z * 0.10;
		float land = (v.y + sqrt(v.y * v.y + 19.6 * max(c.y - lie, 0.0))) / 9.8;
		float fly = min(t, land);
		float after = max(t - land, 0.0);
		vec3 p = c + v * fly - vec3(0.0, 4.9 * fly * fly, 0.0);
		p.xz += v.xz * 0.16 * (1.0 - exp(-after * 6.0));
		vec3 ax = normalize(r - 0.5);
		mat3 spin = rot(ax, fly * (4.0 + r.x * 9.0));
		mat3 flat_ = rot(vec3(0.0, 1.0, 0.0), r.x * 6.28) * rot(vec3(1.0, 0.0, 0.0), 1.5708 + (r.y - 0.5) * 0.5);
		float down = smoothstep(0.0, 0.12, after);
		VERTEX = p + mix(spin * (VERTEX - c), flat_ * (VERTEX - c), down);
		NORMAL = normalize(mix(spin * NORMAL, flat_ * NORMAL, down) + 1e-4);
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec2 uv = abs(ln.z) > 0.5 ? lp.xy : (abs(ln.x) > abs(ln.y) ? lp.zy : lp.xz);
	vec2 q = vec2(uv.x, -uv.y) / size;
	float n1 = texture(noise_tex, uv * 0.21).r;
	float n2 = texture(noise_tex, uv * 0.9 + 0.3).r;
	vec3 s = texture(alb, q).rgb / mean;
	vec3 col = tint * mix(vec3(1.0), s, 0.85) * (0.75 + 0.5 * n1);
	float dark = 0.0;
	if (face > 0.5) {
		// 从中间往外爬的裂缝
		vec2 w = uv + (vec2(n2, texture(noise_tex, uv.yx * 0.9).r) - 0.5) * 0.22;
		vec2 m = w - vec2(0.05, 1.25);
		float arm = abs(fract(atan(m.y, m.x) * 7.0 / 6.2832 + 0.35 * n1) - 0.5) / 7.0 * 6.2832 * length(m);
		dark = (1.0 - smoothstep(0.010, 0.026, arm)) * smoothstep(1.35, 0.5, length(m));
		// 喷漆记号：圆圈里打叉
		vec2 k = uv - vec2(0.0, 1.45);
		float ring = abs(length(k) - 0.46);
		float cross_ = length(k) < 0.42 ? min(abs(k.x + k.y), abs(k.x - k.y)) * 0.7071 : 1.0;
		float mark = 1.0 - smoothstep(0.030, 0.040, min(ring, cross_));
		mark *= smoothstep(0.26, 0.40, n2 * 0.6 + dot(s, vec3(0.33)) * 0.25);
		col = mix(col, paint, mark * 0.9);
		col *= 1.0 - 0.9 * dark;
	}
	vec3 nn = texture(nrm, q).rgb;
	ALBEDO = clamp(col, vec3(0.0), vec3(0.9));
	ROUGHNESS = 0.95;
	SPECULAR = 0.3;
	AO = 0.72 + 0.28 * smoothstep(0.0, 0.25, min(1.0 - abs(lp.x), lp.y));
	AO_LIGHT_AFFECT = 0.6;
	vec3 g = normalize(wn);
	vec2 b = (nn.xy * 2.0 - 1.0) * 0.8 * face;
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), g) + 1e-4);
	vec3 bent = normalize(g + side * b.x + vec3(0.0, 1.0, 0.0) * b.y);
	NORMAL = normalize((VIEW_MATRIX * vec4(bent, 0.0)).xyz);
	float so;
	IRRADIANCE = gi(wp, g, bent, so);
}
