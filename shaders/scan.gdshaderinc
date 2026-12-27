// 扫描材质总表：同一份代码按 KIND 编译成不同材质（见 map.gd 的 _scan_mat）。
// 贴图约定：*_a 反照率，*_n 法线（GL），*_o = AO / 粗糙度 / 高度。
// COLOR.rgb = 底色（按扫描图均值归一后相乘）；COLOR.a 含义随 KIND。
// KIND: 0 灰泥(a=旧化, 0=石料)  1 沙地/石板(a=铺石)  2 木  3 漆木  4 金属(a=锈)  5 布  6 树皮
//       20 远景建筑（COLOR.a = 部件材质编号/15，UV = 遮蔽与随机数，CUSTOM0 = 整栋色调）
//       10 红砖(a=风化)  11 湿柏油(a=混凝土板)  12 混凝土(a=污渍)  13 瓦楞/卷帘(a=锈)  14 玻璃(a>.5 亮灯)  15 警示漆
//       17 按世界坐标平铺的木板墙/石墙/岩面(a=风化)  18 雪地(a=露出石板路的程度)
// SNOW：朝上的面积雪（雪天地图），屋内除外。
#if KIND == 14
uniform float win_k = 1.0;            // 亮着的窗；停电时为 0
#endif
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D open_tex : repeat_disable, filter_linear; // R: 0=墙内 1=开阔；G: 1=有顶
uniform vec2 map_size = vec2(80.0, 88.0);
uniform sampler2D a_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D a_nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D a_orh : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 a_mean = vec3(0.5);
uniform float a_size = 2.0;
#if KIND == 0 || KIND == 1 || KIND == 4 || KIND == 11 || KIND == 13 || KIND == 18 || KIND == 20
uniform sampler2D b_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D b_nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D b_orh : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 b_mean = vec3(0.5);
uniform float b_size = 2.0;
#endif
#if KIND == 0 || KIND == 1 || KIND == 20
uniform sampler2D c_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D c_nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D c_orh : hint_default_white, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 c_mean = vec3(0.5);
uniform float c_size = 2.0;
#endif
uniform float rough = 0.9;
uniform float metal = 0.0;
uniform float nrm_k = 1.0;
uniform float age_k = 1.0;
uniform float tint_k = 1.0;
uniform bool bump = true;
uniform float chroma = 0.6;
uniform float crisp = 1.7;     // 灰泥墙面贴图的反差
#ifdef SNOW
uniform sampler2D snow_nrm : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
const vec3 SNOW_COL = vec3(0.76, 0.80, 0.86);
#endif
#include "res://shaders/gi.gdshaderinc"

varying vec3 wpos;
varying vec3 wnrm;
#if KIND == 20
varying flat vec4 whole;
uniform vec3 haze_col = vec3(0.5, 0.56, 0.62);
uniform vec3 haze_k = vec3(0.0045, 30.0, 0.85);   // 浓度、起始距离、上限
uniform float peel = 0.0;                         // 灰泥剥落露砖的程度
uniform float lit_k = 0.0;                        // 亮灯窗比例
uniform vec3 far_sky = vec3(0.50, 0.60, 0.74);      // 场地外没有烘焙光照，用半球光近似
uniform vec3 far_bounce = vec3(0.62, 0.47, 0.33);
uniform vec2 far_rust = vec2(0.0);                // 波纹板锈蚀
#endif

void vertex() {
#if KIND == 20
	whole = CUSTOM0;
#endif
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

float n(vec2 p) { return texture(noise_tex, p).r; }
vec2 xy(vec4 t) { return t.xy * 2.0 - 1.0; }
float lum(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// 锈蚀：低频决定哪一片生锈，高频决定锈点；返回 (锈点, 周围的锈水染色)。
vec2 corrode(vec2 uv, bool side, float n1, float n2, float n3, float age, float h) {
	float zone = smoothstep(0.42, 0.66, n1 * 0.45 + n2 * 0.55);
	float fine = n3 * 0.36 + n(uv * 2.9 + 0.61) * 0.36 + n(uv * 7.3 + 0.23) * 0.28 + (0.5 - h) * 0.05;
	float th = mix(0.80, 0.605, zone * age);
	float pit = smoothstep(th - 0.012, th + 0.028, fine);
	float stain = smoothstep(th - 0.10, th + 0.02, fine) * 0.42;
	if (side) {
		float run = smoothstep(0.55, 0.76, n(vec2(uv.x * 1.9, uv.y * 0.045)) * 0.5 + n(vec2(uv.x * 6.3, uv.y * 0.11)) * 0.5);
		stain = max(stain, run * zone * 0.55);
	}
	return clamp(vec2(pit, stain) * min(age * 1.6, 1.0), 0.0, 1.0);
}

// 打散重复：低频噪声选两个随机偏移，按亮度差做软过渡。sel 由调用方算一次，各贴图共用。
struct Tile { vec2 u0; vec2 u1; float k; vec2 dx; vec2 dy; };
Tile tile(vec2 p, float s, float sel) {
	Tile t;
	vec2 q = vec2(p.x, -p.y) / s;
	float i = sel * 9.0;
	float l = floor(i);
	float f = i - l;
	t.u0 = q + sin(vec2(3.7, 7.3) * l) * 3.0;
	t.u1 = q + sin(vec2(3.7, 7.3) * (l + 1.0)) * 3.0;
	t.k = smoothstep(0.25, 0.75, f);
	t.dx = dFdx(q);
	t.dy = dFdy(q);
	return t;
}
#define TEX(s, t) mix(textureGrad(s, t.u0, t.dx, t.dy), textureGrad(s, t.u1, t.dx, t.dy), t.k)

void fragment() {
	vec3 wn = normalize(wnrm);
	vec3 a = abs(wn);
	vec2 uv;
	vec3 ax_u;
	vec3 ax_v;
	bool side = a.y < 0.6;
	if (!side) { uv = wpos.xz; ax_u = vec3(1, 0, 0); ax_v = vec3(0, 0, 1); }
	else if (a.x > a.z) { uv = wpos.zy; ax_u = vec3(0, 0, 1); ax_v = vec3(0, 1, 0); }
	else { uv = wpos.xy; ax_u = vec3(1, 0, 0); ax_v = vec3(0, 1, 0); }
#ifdef USE_UV
	uv = UV;
	{	// 由导数恢复切线：木纹沿构件长边走
		vec3 px = dFdx(wpos);
		vec3 py = dFdy(wpos);
		vec2 ux = dFdx(uv);
		vec2 uy = dFdy(uv);
		vec3 c1 = cross(py, wn);
		vec3 c2 = cross(wn, px);
		ax_u = c1 * ux.x + c2 * uy.x;
		ax_v = c1 * ux.y + c2 * uy.y;
		float m = inversesqrt(max(max(dot(ax_u, ax_u), dot(ax_v, ax_v)), 1e-20));
		ax_u *= m;
		ax_v *= m;
		if (dot(cross(px, py), wn) < 0.0) { ax_u = -ax_u; ax_v = -ax_v; }
	}
#endif
	vec2 fw = fwidth(uv);
	float px = max(fw.x, fw.y);
	float n1 = n(uv * 0.045);
	float n2 = n(uv * 0.21 + 0.37);
	float n3 = n(uv * 0.93 + 0.11);
	vec3 tint = COLOR.rgb * tint_k;
	float age = COLOR.a * age_k;
	vec3 col = tint;
	float r = rough;
	float ao = 1.0;
	float spec = 0.35;
	float metallic = metal;
	vec2 nm = vec2(0.0);
	float occ_spec = 1.0;
	bool in_map = wpos.x > 0.0 && wpos.z > 0.0 && wpos.x < map_size.x && wpos.z < map_size.y;
	float roofed = 0.0;
	if (wpos.y < 7.05 && in_map) roofed = smoothstep(0.35, 1.0, texture(open_tex, (wpos.xz + wn.xz * 0.9) / map_size).g);

#if KIND == 0
	if (age < 0.01) {
		// 石料：檐口、墙裙、门窗套
		vec2 q = vec2(uv.x, -uv.y) / c_size;
		vec3 s = texture(c_alb, q).rgb / c_mean;
		vec3 o = texture(c_orh, q).rgb;
		col = tint * mix(vec3(lum(s)), s, 0.6) * (0.84 + 0.32 * n2);
		col *= 1.0 - 0.25 * smoothstep(0.52, 0.75, n3);
		nm = xy(texture(c_nrm, q));
		ao = o.r;
		r = mix(0.75, 1.0, o.g);
		float dirt = 1.0 - smoothstep(0.0, 0.7, wpos.y + (n2 - 0.5) * 0.8);
		col *= mix(vec3(1.0), vec3(0.66, 0.58, 0.50), dirt * 0.8);
	} else {
		Tile t = tile(uv, a_size, n(uv * 0.031 + 0.17));
		vec3 s = TEX(a_alb, t).rgb / a_mean;
		vec3 o = TEX(a_orh, t).rgb;
		col = tint * pow(s, vec3(crisp));
		// 褪色与补灰：大片明度、色相漂移
		col *= 0.84 + 0.32 * n1;
		col = mix(col, vec3(lum(col)) * vec3(1.10, 1.02, 0.90), 0.35 * smoothstep(0.45, 0.70, n2));
		col *= 0.93 + 0.14 * n3;
		nm = xy(TEX(a_nrm, t)) * 1.25;
		nm += xy(texture(a_nrm, vec2(uv.x, -uv.y) / 0.83)) * 0.7;           // 近看的抹灰颗粒
		col *= 0.90 + 0.10 * lum(texture(a_alb, vec2(uv.y, uv.x) / 0.61).rgb / a_mean) + 0.10 * (n(uv * 7.3) - 0.5);
		ao = o.r;
		r = mix(0.72, 0.98, o.g + 0.35);
		if (side) {
			float low = 1.0 - smoothstep(0.2, 2.2, wpos.y);
			float raw = n1 * 0.52 + n2 * 0.40 + n3 * 0.08 + low * 0.070 - 0.028 - (1.0 - age) * 0.22;
			vec2 qb = vec2(uv.x, -uv.y) / b_size;
			vec3 ob = texture(b_orh, qb).rgb;
			float edge = raw + (o.b - 0.5) * 0.035 + (n(uv * 3.7) - 0.5) * 0.05;
			float w = max(0.0035, px * 0.04);
			float m = smoothstep(0.600 - w, 0.600 + w, edge);        // 露砖
			float scratch = smoothstep(0.575, 0.592, edge) * (1.0 - m); // 剥落边缘：只剩底灰
			col = mix(col, vec3(0.50, 0.42, 0.33) * (0.75 + 0.5 * n3), scratch * 0.8);
			if (m > 0.0) {
				vec3 bc = texture(b_alb, qb).rgb;
				bc = mix(vec3(lum(bc)) * vec3(1.25, 1.0, 0.78), bc, 0.62) * 0.92;
				bc *= 0.75 + 0.5 * n2;
				float lip = 1.0 - smoothstep(0.600, 0.622, edge);   // 灰层在砖面上的接触阴影
				bc *= 1.0 - 0.42 * lip;
				col = mix(col, bc, m);
				nm = mix(nm, xy(texture(b_nrm, qb)) * 1.1, m);
				ao = mix(ao, ob.r, m);
				r = mix(r, 0.95, m);
			}
			if (bump) {
				// 灰层厚度：对剥落遮罩求差分得到边缘法线
				float e = max(0.012, px);
				float ru = n((uv + vec2(e, 0.0)) * 0.21 + 0.37) * 0.40 + n((uv + vec2(e, 0.0)) * 0.93 + 0.11) * 0.08 - n2 * 0.40 - n3 * 0.08;
				float rv = n((uv + vec2(0.0, e)) * 0.21 + 0.37) * 0.40 + n((uv + vec2(0.0, e)) * 0.93 + 0.11) * 0.08 - n2 * 0.40 - n3 * 0.08;
				float band = smoothstep(0.588, 0.598, edge) * (1.0 - smoothstep(0.602, 0.614, edge)) * (1.0 - smoothstep(0.01, 0.03, px));
				nm += normalize(vec2(ru, rv) + 1e-5) * band * 0.75;
			}
			// 雨痕、墙脚返潮与沙土
			float streak = n(vec2(uv.x * 0.31, uv.y * 0.028)) * 0.62 + n(vec2(uv.x * 1.3, uv.y * 0.05)) * 0.38;
			col *= 1.0 - 0.26 * smoothstep(0.52, 0.76, streak) * smoothstep(0.32, 0.62, n1);
			float grime = 1.0 - smoothstep(0.0, 1.35, wpos.y + (n2 - 0.5) * 1.5 + (n3 - 0.5) * 0.5);
			col = mix(col, col * vec3(0.60, 0.50, 0.41), grime * 0.72);
			float dust = 1.0 - smoothstep(0.0, 0.28, wpos.y + (n3 - 0.5) * 0.35);
			col = mix(col, vec3(0.40, 0.31, 0.205), dust * 0.55);
		} else {
			col = mix(col, vec3(0.40, 0.31, 0.21), 0.45 * smoothstep(0.4, 0.62, n2));   // 屋面积沙
		}
	}
#elif KIND == 1
	float open = in_map ? texture(open_tex, wpos.xz / map_size).r : 1.0;
	float wall = 1.0 - smoothstep(0.50, 0.92, open + (n2 - 0.5) * 0.25);
	float sel = n(uv * 0.037 + 0.61);
	Tile t = tile(uv, a_size, sel);
	vec3 oa = TEX(a_orh, t).rgb;
	vec3 sand = TEX(a_alb, t).rgb / a_mean;
	sand = tint * pow(sand, vec3(1.35));
	vec2 na = xy(TEX(a_nrm, t));
	// 压实的砾土：墙边与人流踩过的地方
	Tile tc = tile(uv, c_size, sel);
	vec3 oc = TEX(c_orh, tc).rgb;
	float gk = smoothstep(-0.12, 0.12, (n1 * 0.6 + n2 * 0.4 - 0.50) + wall * 0.18 + (oc.b - oa.b) * 0.16);
	vec3 grav = TEX(c_alb, tc).rgb;
	grav = mix(vec3(lum(grav)) * vec3(1.18, 1.0, 0.78), grav, 0.45) * 1.05;
	col = mix(sand, grav, gk * 0.85);
	nm = mix(na, xy(TEX(c_nrm, tc)), gk) * 1.3;
	ao = mix(oa.r, oc.r, gk);
	float height = mix(oa.b, oc.b, gk);
	col *= (0.80 + 0.40 * n1) * (0.90 + 0.20 * n3);
	r = 0.95;
	if (age > 0.01) {
		vec2 qb = vec2(uv.x, -uv.y) / b_size;
		vec3 ob = texture(b_orh, qb).rgb;
		vec3 st = texture(b_alb, qb).rgb / b_mean;
		vec2 id = floor(qb * vec2(3.0, 4.0));
		st = vec3(0.355, 0.275, 0.200) * mix(vec3(lum(st)), st, 0.7) * (0.74 + 0.52 * n2);
		// 沙先填石缝，再漫过石面
		float fill = n1 * 0.50 + n2 * 0.36 + n3 * 0.14 + wall * 0.14;
		float cover = smoothstep(-0.05, 0.05, fill * 1.65 - 0.66 - ob.b * 0.62 + (height - 0.5) * 0.10);
		cover = max(cover, 1.0 - age);
		col = mix(st, col, cover);
		nm = mix(xy(texture(b_nrm, qb)) * 1.25, nm, cover);
		ao = mix(ob.r, ao, cover);
		r = mix(mix(0.62, 0.9, ob.g), r, cover);
		spec = mix(0.45, 0.3, cover);
	}
	col *= 1.0 - 0.16 * wall;
#elif KIND == 2 || KIND == 3
	vec2 q = uv / a_size;
	vec3 s = texture(a_alb, q).rgb / a_mean;
	vec3 o = texture(a_orh, q).rgb;
	nm = xy(texture(a_nrm, q)) * 1.1;
	ao = o.r;
	float wn2 = n(wpos.xz * 0.31 + wpos.y * 0.23);
	#if KIND == 2
	col = tint * pow(mix(vec3(lum(s)), s, 0.55), vec3(0.85)) * (0.80 + 0.40 * wn2);
	col = mix(col, vec3(lum(col)) * vec3(1.08, 1.0, 0.91), 0.48);   // 日晒发灰
	r = mix(0.62, 0.95, o.g);
	#else
	// 漆层随木纹开裂脱落，露出灰木
	float chip = n(uv * vec2(0.9, 0.30) + 0.3) * 0.55 + wn2 * 0.25 + (1.0 - o.b) * 0.24;
	float m = smoothstep(0.575, 0.605, chip);
	vec3 bare = vec3(0.27, 0.215, 0.165) * s;
	col = tint * mix(1.0, lum(s), 0.42) * (0.82 + 0.36 * wn2);
	col = mix(col, bare, m * 0.9);
	nm *= mix(0.55, 1.0, m);
	r = mix(0.58, 0.92, m);
	#endif
	col = mix(col, col * vec3(0.72, 0.64, 0.55), 0.6 * (1.0 - smoothstep(0.0, 0.6, wpos.y)));
#elif KIND == 4
	vec2 q = vec2(uv.x, -uv.y) / a_size;
	vec3 s = texture(a_alb, q).rgb / a_mean;
	vec3 o = texture(a_orh, q).rgb;
	nm = xy(texture(a_nrm, q)) * 0.8;
	col = tint * mix(1.0, lum(s), 0.55) * (0.82 + 0.36 * n2);
	vec2 qb = vec2(uv.x, -uv.y) / b_size;
	vec2 cr = corrode(uv, side, n1, n2, n3, age, o.b);
	float rust = cr.x;
	vec3 ru = texture(b_alb, qb).rgb * 1.3;
	col = mix(col, col * vec3(0.62, 0.44, 0.32) + ru * 0.16, cr.y);
	col = mix(col, ru, rust);
	nm = mix(nm, xy(texture(b_nrm, qb)), rust);
	r = mix(clamp(rough + (o.g - 0.5) * 0.5, 0.2, 1.0), 0.92, rust);
	metallic = metal * (1.0 - rust);
	spec = 0.5;
#elif KIND == 5
	vec2 q = uv / a_size;
	vec3 s = texture(a_alb, q).rgb / a_mean;
	vec3 o = texture(a_orh, q).rgb;
	nm = xy(texture(a_nrm, q)) * 1.2;
	ao = o.r;
	col = tint * mix(vec3(1.0), vec3(lum(s)), 0.9) * (0.80 + 0.40 * n2);
	col = mix(col, vec3(lum(col)) * vec3(1.12, 1.02, 0.88), 0.18 + 0.25 * smoothstep(0.45, 0.65, n1));   // 褪色积灰
	r = 0.95;
	spec = 0.2;
	BACKLIGHT = mix(vec3(lum(col)), col, 0.7) * 0.40;
#elif KIND == 6
	vec2 q = uv / a_size;
	vec3 s = texture(a_alb, q).rgb / a_mean;
	vec3 o = texture(a_orh, q).rgb;
	nm = xy(texture(a_nrm, q)) * 1.4;
	ao = o.r;
	col = tint * s * (0.8 + 0.4 * n2);
#elif KIND == 10
	vec2 q = vec2(uv.x, -uv.y) / a_size;
	vec3 s = texture(a_alb, q).rgb;
	vec3 o = texture(a_orh, q).rgb;
	nm = xy(texture(a_nrm, q)) * 1.2;
	ao = o.r;
	s = mix(vec3(lum(s)) * vec3(1.12, 0.98, 0.88), s, 0.62);     // 扫描砖偏艳，压回旧砖色
	col = s * mix(vec3(1.0), tint / vec3(lum(tint)), 0.35) * mix(0.95, 1.4, clamp(lum(tint) * 3.0, 0.0, 1.0));
	r = mix(0.7, 0.95, o.g);
	if (side) {
		col *= 0.72 + 0.56 * n1;
		float salt = smoothstep(0.53, 0.68, n1 * 0.5 + n2 * 0.35 + (o.b - 0.5) * 0.10 + n3 * 0.15) * age;
		col = mix(col, vec3(0.34, 0.33, 0.31) * (0.8 + 0.4 * n3), salt * 0.45);
		float streak = n(vec2(uv.x * 0.34, uv.y * 0.026)) * 0.62 + n(vec2(uv.x * 1.4, uv.y * 0.05)) * 0.38;
		col *= 1.0 - 0.45 * smoothstep(0.48, 0.74, streak);
		float damp = 1.0 - smoothstep(0.0, 1.5, wpos.y + (n2 - 0.5) * 1.6);
		col = mix(col, col * vec3(0.44, 0.50, 0.44), damp * 0.8);
		r = mix(r, 0.45, damp * 0.8);
	}
#elif KIND == 11
	float open = in_map ? texture(open_tex, wpos.xz / map_size).r : 1.0;
	float wall = 1.0 - smoothstep(0.50, 0.95, open + (n2 - 0.5) * 0.25);
	Tile t = tile(uv, a_size, n(uv * 0.037 + 0.61));
	vec3 o = TEX(a_orh, t).rgb;
	col = tint * pow(TEX(a_alb, t).rgb / a_mean, vec3(1.25)) * (0.72 + 0.56 * n2);
	nm = xy(TEX(a_nrm, t)) * 1.3;
	ao = o.r;
	r = mix(0.72, 0.95, o.g);
	if (age > 0.01) {
		Tile tb = tile(uv, b_size, n(uv * 0.029 + 0.13));
		vec3 ob = TEX(b_orh, tb).rgb;
		vec2 cell = uv / 3.0;
		vec2 f = abs(fract(cell) - 0.5) * 3.0;
		float seam = 1.5 - max(f.x, f.y);
		float jw = max(0.008, px);
		float joint = 1.0 - smoothstep(jw * 0.5, jw * 1.6, seam);
		joint *= clamp(0.008 / jw * 1.4, 0.10, 0.85) * (0.55 + 0.45 * n3);
		vec2 id = floor(cell);
		float h1 = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
		vec3 slab = vec3(0.245, 0.25, 0.245) * pow(TEX(b_alb, tb).rgb / b_mean, vec3(1.4)) * (0.84 + 0.24 * h1) * (0.68 + 0.60 * n2);
		slab = mix(slab, vec3(0.055, 0.053, 0.048), joint);
		col = mix(col, slab, age);
		nm = mix(nm, xy(TEX(b_nrm, tb)) * 1.3, age);
		ao = mix(ao, ob.r * (1.0 - joint * 0.7), age);
		r = mix(r, mix(0.5, 0.9, ob.g), age);
	}
	col *= 1.0 - 0.40 * smoothstep(0.60, 0.72, n(uv * 0.09 + 0.7));   // 油渍
	float wet = smoothstep(0.36, 0.60, n1 * 0.6 + n2 * 0.4 + wall * 0.14 + (0.5 - o.b) * 0.10) * (1.0 - roofed * 0.85);
	col *= mix(1.0, 0.56, wet);
	r = mix(r, 0.30, wet * 0.85);
	float p = smoothstep(0.535, 0.60, n(uv * 0.037 + 0.21) * 0.70 + n(uv * 0.16 + 0.53) * 0.26 + (0.5 - o.b) * 0.05 + 0.02) * (1.0 - roofed);
	// 薄水膜：少量金属度抬高掠射之外的天空倒影
	col = mix(col, col * 0.35 + vec3(0.30, 0.33, 0.35) * 0.45, p);
	r = mix(r, 0.04, smoothstep(0.35, 0.95, p));
	nm *= 1.0 - smoothstep(0.1, 0.8, p) * 0.985;
	ao = mix(ao, 1.0, p);
	metallic = 0.08 * wet + 0.50 * p;
	spec = mix(0.35, 0.6, max(wet * 0.6, p));
	col *= 1.0 - 0.22 * wall;
#elif KIND == 12
	Tile t = tile(uv, a_size, side ? n(vec2(uv.x * 0.04, 0.3)) : n(uv * 0.035));
	vec3 s = TEX(a_alb, t).rgb / a_mean;
	vec3 o = TEX(a_orh, t).rgb;
	col = tint * mix(vec3(lum(s)), s, 0.45) * (0.78 + 0.40 * n1);
	nm = xy(TEX(a_nrm, t)) * 1.2;
	ao = o.r;
	r = mix(0.65, 0.95, o.g);
	if (side) {
		// 模板拼缝
		vec2 f = abs(fract(uv / vec2(2.4, 1.25)) - 0.5) * vec2(2.4, 1.25);
		float seam = min(1.2 - f.x, 0.625 - f.y);
		float jw = max(0.009, px);
		col *= 1.0 - 0.45 * (1.0 - smoothstep(jw * 0.4, jw * 1.5, seam)) * clamp(0.009 / jw * 1.4, 0.2, 1.0);
		float streak = n(vec2(uv.x * 0.34, uv.y * 0.026)) * 0.62 + n(vec2(uv.x * 1.4, uv.y * 0.05)) * 0.38;
		col *= 1.0 - 0.46 * smoothstep(0.48, 0.75, streak) * age;
		float damp = 1.0 - smoothstep(0.0, 1.1, wpos.y + (n2 - 0.5) * 1.3);
		col = mix(col, col * vec3(0.50, 0.56, 0.50), damp * 0.7);
	}
#elif KIND == 13
	vec2 q = vec2(uv.x, -uv.y) / a_size;
	vec3 s = texture(a_alb, q).rgb / a_mean;
	vec3 o = texture(a_orh, q).rgb;
	nm = xy(texture(a_nrm, q)) * nrm_k;
	ao = o.r;
	col = tint * mix(1.0, lum(s), 0.85);
	col = mix(col * 0.80, mix(col, vec3(lum(col)), 0.25) * 1.15, smoothstep(0.35, 0.68, n1 * 0.6 + n2 * 0.4));
	col *= 0.84 + 0.30 * n3;
	if (side) {
		float streak = n(vec2(uv.x * 0.34, uv.y * 0.026)) * 0.7 + n2 * 0.3;
		col *= 1.0 - 0.34 * smoothstep(0.48, 0.78, streak);
	}
	vec2 cr = corrode(uv, side, n1, n2, n3, age, o.b);
	float foot = side ? (1.0 - smoothstep(0.0, 0.45, wpos.y + (n3 - 0.5) * 1.1 + (n2 - 0.5) * 0.8)) * age : 0.0;
	float rust = max(cr.x, foot * 0.75);
	vec3 ru = texture(b_alb, vec2(uv.x, -uv.y) / b_size).rgb * 1.3;
	col = mix(col, col * vec3(0.62, 0.44, 0.32) + ru * 0.16, cr.y);
	col = mix(col, ru * mix(0.7, 1.0, o.r), rust);
	r = mix(clamp(rough + (o.g - 0.6) * 0.5, 0.25, 1.0), 0.92, rust);
	metallic = metal * (1.0 - rust);
	spec = 0.5;
#elif KIND == 14
	// 每块小玻璃反光与透光略有不同
	vec2 id = floor(uv / vec2(0.47, 0.42));
	float h1 = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
	float lit = step(0.5, age);
	float grime = smoothstep(0.38, 0.75, n2 * 0.25 + n3 * 0.35 + n(uv * 3.1) * 0.40);
	col *= 0.6 + 0.8 * h1;
	col = mix(col, vec3(0.16, 0.155, 0.14), grime * 0.45);
	metallic = 0.32 * (0.6 + 0.8 * h1) * (1.0 - lit * 0.7) * (1.0 - grime * 0.8);
	r = clamp(rough + 0.45 * grime + 0.12 * h1, 0.05, 1.0);
	spec = 0.6;
	float room = smoothstep(0.36, 0.62, n(uv * 0.13 + 0.4));
	float shade = step(0.62, fract(sin(floor(uv.x / 0.95) * 91.7) * 437.5));   // 部分窗格拉着百叶
	float slat = mix(1.0, 0.80 + 0.20 * smoothstep(0.2, 0.45, abs(fract(uv.y / 0.07) - 0.5)), 1.0 - smoothstep(0.015, 0.04, px));
	vec3 warm = mix(vec3(0.56, 0.31, 0.13), vec3(0.80, 0.50, 0.24), room) * (0.55 + 0.45 * smoothstep(0.0, 0.42, fract(uv.y / 0.42)));
	EMISSION = win_k * lit * warm * mix(1.0, 0.62 * slat, shade) * (0.52 + 0.14 * h1) * (1.0 - grime * 0.45);
	nm = (vec2(h1, fract(h1 * 7.3)) - 0.5) * 0.05;
#elif KIND == 15
	float st = fract((uv.x + uv.y) / 0.36);
	float w = clamp(px / 0.36 * 1.5, 0.01, 0.5);
	float dark = smoothstep(0.5 - w, 0.5 + w, abs(st - 0.5) * 2.0);
	vec2 q = vec2(uv.x, -uv.y) / a_size;
	vec3 o = texture(a_orh, q).rgb;
	float wear = smoothstep(0.52, 0.62, n2 * 0.3 + n3 * 0.45 + n(uv * 2.3) * 0.25);
	col = mix(col, vec3(0.035), mix(dark, 0.5, clamp(px / 0.36 - 0.4, 0.0, 1.0)));
	col = mix(col * (0.75 + 0.4 * n3), vec3(0.17, 0.14, 0.12) * (0.7 + 0.6 * n3), wear * 0.85);
	nm = xy(texture(a_nrm, q)) * 0.8;
#elif KIND == 17
	vec2 q = vec2(uv.x, -uv.y) / a_size;
	vec3 s = texture(a_alb, q).rgb / a_mean;
	vec3 o = texture(a_orh, q).rgb;
	nm = xy(texture(a_nrm, q)) * 1.3;
	col = tint * mix(vec3(lum(s)), s, chroma) * (0.80 + 0.40 * n1) * (0.86 + 0.28 * n2);
	col = mix(col, vec3(lum(col)) * vec3(1.06, 1.0, 0.94) * 1.15, age * 0.7 * smoothstep(0.35, 0.65, n2));
	ao = o.r;
	r = mix(0.66, 0.97, o.g);
	if (side) {      // 雪水浸过的墙脚与竖向水痕
		float streak = n(vec2(uv.x * 0.31, uv.y * 0.028)) * 0.62 + n(vec2(uv.x * 1.3, uv.y * 0.05)) * 0.38;
		col *= 1.0 - 0.24 * smoothstep(0.52, 0.76, streak);
		float damp = 1.0 - smoothstep(0.0, 0.9, wpos.y + (n2 - 0.5) * 0.9);
		col *= 1.0 - 0.32 * damp;
		r = mix(r, 0.6, damp * 0.6);
	}
#elif KIND == 18
	float open = in_map ? texture(open_tex, wpos.xz / map_size).r : 1.0;
	float wall = 1.0 - smoothstep(0.50, 0.92, open + (n2 - 0.5) * 0.25);
	Tile t = tile(uv, a_size, n(uv * 0.037 + 0.61));
	vec3 oa = TEX(a_orh, t).rgb;
	vec3 sn = TEX(a_alb, t).rgb / a_mean;
	col = tint * mix(vec3(1.0), sn, 0.55);
	nm = xy(TEX(a_nrm, t)) * 1.1 + xy(texture(a_nrm, vec2(uv.y, uv.x) / 5.3 + 0.3)) * 0.9;
	// 踩实、发灰的雪：远离墙边、低频成片
	float tread = smoothstep(0.42, 0.60, n1 * 0.55 + n2 * 0.45 - wall * 0.25) * step(0.5, a.y) * step(0.004, COLOR.a);
	col = mix(col, col * vec3(0.74, 0.735, 0.74) * (0.85 + 0.3 * n3), tread * 0.8);
	nm += xy(texture(a_nrm, vec2(uv.x, -uv.y) / 0.9 + 0.17)) * tread * 1.4;
	r = mix(0.88, 0.62, tread);
	ao = mix(1.0, oa.r, 0.7);
	if (age > 0.01 && !side) {
		vec2 qb = vec2(uv.x, -uv.y) / b_size;
		vec3 ob = texture(b_orh, qb).rgb;
		vec3 st = texture(b_alb, qb).rgb / b_mean;
		st = vec3(0.215, 0.205, 0.200) * mix(vec3(lum(st)), st, 0.55) * (0.70 + 0.60 * n2);
		float fill = n1 * 0.50 + n2 * 0.36 + n3 * 0.14 + wall * 0.20;
		float hgt = fill * 1.75 - 0.70 - ob.b * 0.50;
		float cover = max(smoothstep(-0.07, 0.07, hgt + (oa.b - 0.5) * 0.10), 1.0 - age);
		float slush = smoothstep(-0.20, -0.02, hgt) * (1.0 - cover);       // 雪边化水发暗
		st *= 1.0 - 0.45 * slush;
		col = mix(st, col, cover);
		nm = mix(xy(texture(b_nrm, qb)) * 1.3, nm, cover);
		ao = mix(ob.r, ao, cover);
		r = mix(mix(0.42 + 0.35 * ob.g, 0.24, slush), r, cover);
		spec = mix(0.5, 0.3, cover);
	}
	// 雪晶闪点：只在近处
	vec2 g = floor(uv * 260.0);
	float hh = fract(sin(dot(g, vec2(12.9898, 78.233))) * 43758.5453);
	float gl = step(0.9965, hh) * smoothstep(0.45, 0.95, fract(hh * 913.7 + dot(VIEW, vec3(7.0, 9.0, 5.0)))) * (1.0 - smoothstep(0.001, 0.004, px));
	r = mix(r, 0.12, gl);
	spec = mix(spec, 1.0, gl);
	col *= 1.0 - 0.06 * wall;
#elif KIND == 20
	int id = int(COLOR.a * 15.0 + 0.5);
	float baked = UV.x;
	float rnd = UV.y;
	float glow = 0.0;
	tint = COLOR.rgb;
	float streak = side ? smoothstep(0.50, 0.76, n(vec2(uv.x * 0.31, uv.y * 0.028)) * 0.62 + n(vec2(uv.x * 1.3, uv.y * 0.05)) * 0.38) : 0.0;
	if (id == 0 || id == 1 || id == 9) {
		bool first = id == 0;
		vec2 q = vec2(uv.x, -uv.y) / (first ? a_size : b_size);
		vec3 s = first ? texture(a_alb, q).rgb / a_mean : texture(b_alb, q).rgb / b_mean;
		vec3 o = first ? texture(a_orh, q).rgb : texture(b_orh, q).rgb;
		nm = xy(first ? texture(a_nrm, q) : texture(b_nrm, q)) * 1.2;
		ao = o.r;
		r = mix(0.72, 0.98, o.g);
		col = tint * (id == 9 ? vec3(1.0) : whole.rgb) * tint_k * mix(vec3(lum(s)), s, 0.6);
		col *= (0.80 + 0.40 * n1) * (0.90 + 0.20 * n2);
		col *= 1.0 - 0.34 * streak * whole.a;
		if (first && peel > 0.0 && side) {
			vec2 qb = vec2(uv.x, -uv.y) / b_size;
			float edge = n1 * 0.50 + n2 * 0.42 + n3 * 0.08 - 0.030 + (whole.a - 0.5) * 0.07 + (n(uv * 3.7) - 0.5) * 0.05;
			float w = max(0.004, px * 0.04);
			float m = smoothstep(0.612 - w, 0.612 + w, edge) * peel;
			vec3 bc = texture(b_alb, qb).rgb;
			bc = mix(vec3(lum(bc)) * vec3(1.25, 1.0, 0.78), bc, 0.62) * (0.70 + 0.45 * n2);
			col = mix(col, vec3(0.44, 0.36, 0.28) * (0.75 + 0.5 * n3), smoothstep(0.590, 0.606, edge) * 0.55 * peel);
			col = mix(col, bc, m);
			nm = mix(nm, xy(texture(b_nrm, qb)), m);
		}
		if (!first && far_rust.x > 0.0) {
			vec2 cr = corrode(uv, side, n1, n2, n3, far_rust.x * whole.a, o.b);
			col = mix(col, vec3(0.17, 0.075, 0.035) * (0.7 + 0.6 * n3), max(cr.x, cr.y * 0.8));
			r = 0.7;
		}
	} else if (id == 2) {
		vec2 q = vec2(uv.x, -uv.y) / c_size;
		vec3 s = texture(c_alb, q).rgb / c_mean;
		vec3 o = texture(c_orh, q).rgb;
		nm = xy(texture(c_nrm, q));
		ao = o.r;
		r = mix(0.75, 0.98, o.g);
		col = tint * mix(vec3(lum(s)), s, 0.5) * (0.80 + 0.40 * n2) * (1.0 - 0.32 * streak);
	} else if (id == 4) {
		// 漆面：竖向雨痕、细碎的掉漆与锈点（边缘清晰），浅色漆只留少量锈
		float near = smoothstep(70.0, 20.0, distance(wpos, CAMERA_POSITION_WORLD));
		float f1 = n(uv * 1.9 + 0.61);
		float f2 = n(uv * 5.3 + 0.17);
		float chip = n3 * 0.30 + f1 * 0.38 + f2 * 0.32 + (n1 - 0.5) * 0.35 + streak * 0.03;
		float rust = smoothstep(0.640, mix(0.72, 0.660, near), chip);
		float run = streak * smoothstep(0.50, 0.68, n1) * 0.34;
		rust = max(rust * 0.85, run) * mix(1.0, 0.45, smoothstep(0.22, 0.42, lum(tint)));
		col = tint * (0.90 + 0.20 * n2) * (1.0 - 0.22 * streak) * mix(1.0, 0.90 + 0.20 * f2, near);
		col = mix(col, vec3(0.17, 0.075, 0.032) * (0.7 + 0.7 * f2), rust * step(0.08, lum(tint) + 0.03));
		metallic = 0.25 * (1.0 - rust);
		r = 0.6;
	} else if (id == 5) {
		// 窗：一部分拉着帘子，一部分亮灯，其余反天光
		float cur = step(rnd, 0.30);
		col = mix(tint * (0.6 + 0.8 * fract(rnd * 17.0)), mix(vec3(0.34, 0.31, 0.26), vec3(0.20, 0.24, 0.25), step(0.5, fract(rnd * 31.0))), cur * 0.75);
		metallic = 0.25 * (1.0 - cur);
		r = mix(0.10, 0.5, cur);
		spec = 0.6;
		glow = step(1.0 - lit_k, rnd);
	} else if (id == 6) {
		col = tint * (0.78 + 0.44 * n3) * (0.86 + 0.28 * step(0.5, fract(uv.y * 1.6)));
		r = 0.38;
		spec = 0.5;
	} else if (id == 7) {
		col = vec3(0.1);
		EMISSION = tint * 2.6;
	} else if (id == 8) {
		col = tint * (0.70 + 0.35 * n1 + 0.25 * n(uv * 0.011 + 0.4)) * (0.92 + 0.16 * n3);
		r = 0.97;
	} else {
		col = tint * (0.80 + 0.40 * n2);
		r = 0.8;
	}
	ao *= baked;
	col *= mix(0.62, 1.0, baked);
	if (glow > 0.0) EMISSION = mix(vec3(0.62, 0.36, 0.16), vec3(0.80, 0.56, 0.30), fract(rnd * 53.0)) * (0.35 + 0.5 * fract(rnd * 97.0)) * (0.6 + 0.6 * n3);
#endif

#if defined(SNOW) && KIND != 18 && KIND != 20
	{
		float cov = smoothstep(0.42, 0.75, wn.y);
		if (side) cov = smoothstep(0.52, 0.60, n2 * 0.55 + n3 * 0.25 + 0.42 - wpos.y * 1.5) * 0.9;     // 墙脚溅雪
		cov *= 1.0 - roofed;
		col = mix(col, SNOW_COL * (0.90 + 0.18 * n3), cov);
		nm = mix(nm, xy(texture(snow_nrm, uv / 1.9)) * 0.9, cov);
		r = mix(r, 0.88, cov);
		ao = mix(ao, 1.0, cov);
		metallic *= 1.0 - cov;
	#if KIND == 14
		EMISSION *= 1.0 - cov;
	#endif
	}
#endif
	if (bump) {
		vec3 tu = ax_u - wn * dot(ax_u, wn);
		vec3 tv = ax_v - wn * dot(ax_v, wn);
		float nz = sqrt(max(1.0 - dot(nm, nm), 0.12));
		vec3 nn = normalize(tu * nm.x + tv * nm.y + wn * nz);
		NORMAL = normalize((VIEW_MATRIX * vec4(nn, 0.0)).xyz);
		wn = nn;
	}
	float so;
	IRRADIANCE = gi(wpos, normalize(wnrm), wn, so);
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
#if KIND == 20
	IRRADIANCE = vec4(mix(mix(far_bounce, far_sky, 0.5 + 0.5 * wn.y), IRRADIANCE.rgb, IRRADIANCE.a), 1.0);
	AO_LIGHT_AFFECT = 0.45;
	// 大气透视：只作用于远景，场地内的雾不变
	float air = haze_k.z * (1.0 - exp(-haze_k.x * max(length(VERTEX) - haze_k.y, 0.0)));
	col *= 1.0 - air;
	EMISSION = EMISSION * (1.0 - air) + haze_col * air;
	spec *= 1.0 - air;
	metallic *= 1.0 - air;
#endif
	ALBEDO = clamp(col, vec3(0.0), vec3(0.9));
	ROUGHNESS = clamp(r, 0.03, 1.0);
	METALLIC = metallic * so;
	SPECULAR = spec * so;
}
