shader_type spatial;
// 世界坐标投影的程序化材质。COLOR.rgb = 底色；COLOR.a 对地面表示铺石程度，对墙面表示旧化程度。
// kind: 0 石膏墙  1 地面  2 木头  3 布料/涂装  4 金属
uniform int kind = 0;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D open_tex : repeat_disable, filter_linear; // R: 0=墙内 1=开阔；G: 1=有顶
uniform vec2 map_size = vec2(80.0, 88.0);
uniform float rough = 0.9;
uniform float metal = 0.0;
uniform bool bump = true;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float n(vec2 p) { return texture(noise_tex, p).r; }

// 返回 (到砖缝距离 0..1, 砖块随机值)。px 为像素在 uv 空间的宽度，用来把砖缝过滤到不闪烁。
vec2 brick(vec2 p, vec2 size, float gap, float px) {
	vec2 q = p / size;
	float row = floor(q.y);
	q.x += mod(row, 2.0) * 0.5;
	vec2 id = floor(q);
	vec2 f = fract(q);
	vec2 e = min(f, 1.0 - f) * size;
	float soft = max(gap * 0.5, px);
	float d = smoothstep(gap * 0.75 - soft * 0.6, gap * 0.75 + soft * 0.9, min(e.x, e.y));
	d = mix(d, 1.0, clamp(px / (gap * 4.0) - 0.25, 0.0, 0.7));
	return vec2(d, fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453));
}

float peel(vec2 uv, float y, float age) {
	float low = 1.0 - smoothstep(0.2, 2.2, y);
	return smoothstep(0.60, 0.66, n(uv * 0.045) * 0.55 + n(uv * 0.21 + 0.37) * 0.45 + low * 0.10) * age;
}

// 微表面高度（米），在 uv 空间求差分得到法线，避免屏幕导数的块状锯齿。
float height(vec2 uv, float y, float age, bool side, float px) {
	float n2 = n(uv * 0.21 + 0.37);
	float n3 = n(uv * 0.93 + 0.11);
	if (kind == 0) {
		float h = n2 * 0.010 + n3 * 0.004;
		if (side && age > 0.01) {
			vec2 b = brick(uv, vec2(0.44, 0.17), 0.018, px);
			h = mix(h, -0.02 + b.x * 0.012, peel(uv, y, age));
		}
		return h;
	}
	if (kind == 1) {
		float n1 = n(uv * 0.045);
		float ripple = sin((uv.x * 0.8 + uv.y * 0.35 + n1 * 5.0) * 9.0) * smoothstep(0.42, 0.6, n1);
		float sand = n2 * 0.02 + n3 * 0.010 + n(uv * 3.7) * 0.004 + ripple * 0.0025;
		if (age < 0.01) return sand;
		vec2 b = brick(uv, vec2(1.18, 0.78), 0.03, px);
		float cover = smoothstep(0.50, 0.66, n1 * 0.55 + n2 * 0.45);
		return mix(sand, b.x * 0.012 + n3 * 0.003, age * (1.0 - cover * 0.9));
	}
	return 0.0;
}

void fragment() {
	vec3 a = abs(wnrm);
	vec2 uv;
	vec3 ax_u;
	vec3 ax_v;
	bool side = a.y < 0.6;
	if (!side) { uv = wpos.xz; ax_u = vec3(1, 0, 0); ax_v = vec3(0, 0, 1); }
	else if (a.x > a.z) { uv = wpos.zy; ax_u = vec3(0, 0, 1); ax_v = vec3(0, 1, 0); }
	else { uv = wpos.xy; ax_u = vec3(1, 0, 0); ax_v = vec3(0, 1, 0); }
	vec2 fw = fwidth(uv);
	float px = max(fw.x, fw.y);

	float n1 = n(uv * 0.045);
	float n2 = n(uv * 0.21 + 0.37);
	float n3 = n(uv * 0.93 + 0.11);
	vec3 col = COLOR.rgb;
	float r = rough;

	if (kind == 0) {
		col *= 0.86 + 0.28 * n1;
		col *= 0.94 + 0.12 * n3;
		if (side) {
			float m = peel(uv, wpos.y, COLOR.a);
			vec2 b = brick(uv, vec2(0.44, 0.17), 0.018, px);
			vec3 bc = mix(vec3(0.42, 0.33, 0.25), mix(vec3(0.56, 0.31, 0.20), vec3(0.68, 0.43, 0.28), b.y), b.x);
			col = mix(col, bc * (0.8 + 0.4 * n3), m);
			// 雨痕与底部污渍
			float streak = n(vec2(uv.x * 0.31, uv.y * 0.028)) * 0.7 + n2 * 0.3;
			col *= 1.0 - 0.16 * smoothstep(0.55, 0.80, streak) * smoothstep(0.35, 0.65, n1);
			float grime = 1.0 - smoothstep(0.0, 1.3, wpos.y + (n2 - 0.5) * 1.2);
			col = mix(col, col * vec3(0.62, 0.53, 0.45), grime * 0.75);
		}
	} else if (kind == 1) {
		float open = texture(open_tex, wpos.xz / map_size).r;
		if (wpos.x < 0.0 || wpos.z < 0.0 || wpos.x > map_size.x || wpos.z > map_size.y) open = 1.0;
		float wall = 1.0 - smoothstep(0.50, 0.92, open + (n2 - 0.5) * 0.25);
		float grit = n(uv * 3.7);
		vec3 sand = mix(col * vec3(0.72, 0.66, 0.60), col * 1.08, smoothstep(0.30, 0.66, n1 * 0.65 + n2 * 0.35));
		sand *= (0.88 + 0.24 * n3) * (0.86 + 0.28 * grit);
		sand *= 1.0 - 0.30 * wall;
		vec2 b = brick(uv, vec2(1.18, 0.78), 0.03, px);
		vec3 stone = mix(vec3(0.50, 0.41, 0.31), vec3(0.62, 0.51, 0.38), b.y) * (0.82 + 0.36 * n2) * (0.92 + 0.16 * grit);
		stone = mix(vec3(0.33, 0.26, 0.19), stone, b.x) * (1.0 - 0.28 * wall);
		float cover = smoothstep(0.50, 0.66, n1 * 0.55 + n2 * 0.45 + wall * 0.22);
		col = mix(sand, stone, COLOR.a * (1.0 - cover * 0.9));
	} else if (kind == 2) {
		vec2 g = vec2(uv.x * 1.6, uv.y * 0.12);
		float grain = n(g) * 0.6 + n(g * 3.1) * 0.4;
		col *= 0.72 + 0.56 * grain;
	} else if (kind == 3) {
		col *= 0.88 + 0.24 * n2;
	} else {
		float rust = smoothstep(0.60, 0.72, n1 * 0.5 + n2 * 0.5) * COLOR.a;
		col = mix(col * (0.9 + 0.2 * n3), vec3(0.34, 0.17, 0.09), rust * 0.8);
		r = mix(rough, 0.95, rust);
		METALLIC = metal * (1.0 - rust);
	}

	float near = 1.0 - smoothstep(10.0, 28.0, length(VERTEX));
	if (bump && kind < 2 && near > 0.0) {
		float e = max(0.008, px);
		float h0 = height(uv, wpos.y, COLOR.a, side, px);
		float hu = height(uv + vec2(e, 0.0), wpos.y, COLOR.a, side, px);
		float hv = height(uv + vec2(0.0, e), wpos.y, COLOR.a, side, px);
		vec3 g = (ax_u * (hu - h0) + ax_v * (hv - h0)) / e;
		vec3 wn = normalize(wnrm);
		g -= wn * dot(g, wn);
		NORMAL = normalize((VIEW_MATRIX * vec4(normalize(wn - clamp(g, vec3(-0.8), vec3(0.8)) * near), 0.0)).xyz);
	}

	if (wpos.y < 3.6 && wpos.x > 0.0 && wpos.z > 0.0 && wpos.x < map_size.x && wpos.z < map_size.y) {
		float roofed = texture(open_tex, (wpos.xz + wnrm.xz * 0.9) / map_size).g;
		AO = 1.0 - 0.38 * smoothstep(0.35, 1.0, roofed);
	}
	ALBEDO = col;
	ROUGHNESS = r;
	SPECULAR = 0.25;
}
