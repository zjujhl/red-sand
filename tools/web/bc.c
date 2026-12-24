// 浏览器里把解码后的图片重新压成显卡直接能用的 BC1 / BC4 / BC5 / BC7 格式，并生成多级缩小图。
// 编译：见 tools/web/build_bc.sh
#include <stdint.h>
#include <wasm_simd128.h>
#define EXPORT(n) __attribute__((export_name(n)))
typedef uint8_t u8; typedef uint32_t u32; typedef uint64_t u64;

extern u8 __heap_base;
static u32 top;
EXPORT("reset") void reset(void) { top = ((u32)&__heap_base + 15) & ~15u; }
EXPORT("alloc") u32 alloc(u32 n) {
	u32 p = top;
	top = (top + n + 15) & ~15u;
	u32 have = __builtin_wasm_memory_size(0) << 16;
	if (top > have && __builtin_wasm_memory_grow(0, (top - have + 65535) >> 16) == (unsigned long)-1) return 0;
	return p;
}

static inline int clampi(int v, int a, int b) { return v < a ? a : v > b ? b : v; }

// ---- 缩小一半（与引擎相同的方框平均）；normal 时按三维向量平均再归一 ----
EXPORT("half") void half(const u8 *s, int w, int h, u8 *d, int normal) {
	int nw = w > 1 ? w >> 1 : 1, nh = h > 1 ? h >> 1 : 1, dx = w > 1 ? 4 : 0, dy = h > 1 ? w * 4 : 0;
	for (int y = 0; y < nh; y++) {
		const u8 *a = s + (h > 1 ? y * 2 : 0) * w * 4;
		for (int x = 0; x < nw; x++, a += dx * 2, d += 4) {
			const u8 *b = a + dx, *c = a + dy, *e = c + dx;
			if (normal) {
				float X = 0, Y = 0, Z = 0;
				const u8 *q[4] = { a, b, c, e };
				for (int i = 0; i < 4; i++) {
					float nx = q[i][0] / 127.5f - 1, ny = q[i][1] / 127.5f - 1, nz = 1 - nx * nx - ny * ny;
					X += nx; Y += ny; Z += nz > 0 ? sqrtf(nz) : 0;
				}
				float l = X * X + Y * Y + Z * Z; l = l > 1e-8f ? 1 / sqrtf(l) : 0;
				d[0] = (u8)clampi((int)((X * l + 1) * 127.5f + 0.5f), 0, 255);
				d[1] = (u8)clampi((int)((Y * l + 1) * 127.5f + 0.5f), 0, 255);
				d[2] = d[3] = 255;
			} else for (int i = 0; i < 4; i++) d[i] = (u8)((a[i] + b[i] + c[i] + e[i] + 2) >> 2);
		}
	}
}

static inline void fetch(const u8 *s, int w, int h, int bx, int by, u8 *o) {
	if (bx + 4 <= w && by + 4 <= h) {
		for (int y = 0; y < 4; y++) wasm_v128_store(o + y * 16, wasm_v128_load(s + ((by + y) * w + bx) * 4));
		return;
	}
	for (int y = 0; y < 4; y++) for (int x = 0; x < 4; x++) {
		int px = bx + x, py = by + y;
		px = px < w ? px : px % w; py = py < h ? py : py % h;
		memcpy(o + (y * 4 + x) * 4, s + (py * w + px) * 4, 4);
	}
}

// 主轴端点：协方差的主方向
static void axis(const float p[16][3], float *a, float *b) {
	float m[3] = { 0, 0, 0 }, c[6] = { 0, 0, 0, 0, 0, 0 };
	for (int i = 0; i < 16; i++) for (int k = 0; k < 3; k++) m[k] += p[i][k];
	for (int k = 0; k < 3; k++) m[k] *= 1 / 16.f;
	for (int i = 0; i < 16; i++) {
		float r = p[i][0] - m[0], g = p[i][1] - m[1], u = p[i][2] - m[2];
		c[0] += r * r; c[1] += r * g; c[2] += r * u; c[3] += g * g; c[4] += g * u; c[5] += u * u;
	}
	float v[3] = { 0.9f, 1.0f, 0.7f };
	for (int k = 0; k < 5; k++) {
		float x = v[0] * c[0] + v[1] * c[1] + v[2] * c[2], y = v[0] * c[1] + v[1] * c[3] + v[2] * c[4], z = v[0] * c[2] + v[1] * c[4] + v[2] * c[5];
		float t = fabsf(x) > fabsf(y) ? fabsf(x) : fabsf(y); t = t > fabsf(z) ? t : fabsf(z);
		if (t < 1e-6f) break;
		t = 1 / t; v[0] = x * t; v[1] = y * t; v[2] = z * t;
	}
	float l = v[0] * v[0] + v[1] * v[1] + v[2] * v[2]; l = l > 0 ? 1 / l : 0;
	float lo = 1e9f, hi = -1e9f;
	for (int i = 0; i < 16; i++) {
		float t = ((p[i][0] - m[0]) * v[0] + (p[i][1] - m[1]) * v[1] + (p[i][2] - m[2]) * v[2]) * l;
		if (t < lo) lo = t;
		if (t > hi) hi = t;
	}
	for (int k = 0; k < 3; k++) { a[k] = m[k] + v[k] * hi; b[k] = m[k] + v[k] * lo; }
}

static inline u32 to565(const float *c) {
	int r = clampi((int)(c[0] * (31 / 255.f) + .5f), 0, 31), g = clampi((int)(c[1] * (63 / 255.f) + .5f), 0, 63), b = clampi((int)(c[2] * (31 / 255.f) + .5f), 0, 31);
	return r << 11 | g << 5 | b;
}
static inline void from565(u32 v, float *c) {
	int r = v >> 11, g = v >> 5 & 63, b = v & 31;
	c[0] = r << 3 | r >> 2; c[1] = g << 2 | g >> 4; c[2] = b << 3 | b >> 2;
}

static float bc1_pick(const float p[16][3], u32 *c0, u32 *c1, u32 *bits) {
	if (*c0 < *c1) { u32 t = *c0; *c0 = *c1; *c1 = t; }
	float a[3], b[3];
	from565(*c0, a); from565(*c1, b);
	float d[3] = { a[0] - b[0], a[1] - b[1], a[2] - b[2] }, l = d[0] * d[0] + d[1] * d[1] + d[2] * d[2];
	float inv = l > 0 ? 3 / l : 0, err = 0;
	u32 o = 0;
	static const u8 map[4] = { 1, 3, 2, 0 };
	for (int i = 0; i < 16; i++) {
		float t = ((p[i][0] - b[0]) * d[0] + (p[i][1] - b[1]) * d[1] + (p[i][2] - b[2]) * d[2]) * inv;
		int k = clampi((int)(t + .5f), 0, 3);
		float f = k / 3.f, e0 = b[0] + d[0] * f - p[i][0], e1 = b[1] + d[1] * f - p[i][1], e2 = b[2] + d[2] * f - p[i][2];
		err += e0 * e0 + e1 * e1 + e2 * e2;
		o |= (u32)map[k] << (i * 2);
	}
	*bits = *c0 == *c1 ? 0 : o;
	return err;
}

// 索引已定时，最小二乘求更好的端点
static int refit(const float p[16][3], const float *w, float *a, float *b) {
	float aa = 0, bb = 0, ab = 0, x[3] = { 0, 0, 0 }, y[3] = { 0, 0, 0 };
	for (int i = 0; i < 16; i++) {
		float f = w[i], g = 1 - f;
		aa += f * f; bb += g * g; ab += f * g;
		for (int k = 0; k < 3; k++) { x[k] += f * p[i][k]; y[k] += g * p[i][k]; }
	}
	float det = aa * bb - ab * ab;
	if (fabsf(det) < 1e-4f) return 0;
	det = 1 / det;
	for (int k = 0; k < 3; k++) { a[k] = (x[k] * bb - y[k] * ab) * det; b[k] = (y[k] * aa - x[k] * ab) * det; }
	return 1;
}

static void bc1_block(const u8 *px, u8 *out) {
	float p[16][3], a[3], b[3];
	for (int i = 0; i < 16; i++) for (int k = 0; k < 3; k++) p[i][k] = px[i * 4 + k];
	axis(p, a, b);
	for (int k = 0; k < 3; k++) { float in = (a[k] - b[k]) * (1 / 32.f); a[k] -= in; b[k] += in; }
	u32 c0 = to565(a), c1 = to565(b), bits, best;
	float e = bc1_pick(p, &c0, &c1, &bits);
	best = bits;
	for (int it = 0; it < 2 && e > 48; it++) {
		static const float wt[4] = { 1, 0, 2 / 3.f, 1 / 3.f };
		float w[16];
		for (int i = 0; i < 16; i++) w[i] = wt[best >> (i * 2) & 3];
		if (!refit(p, w, a, b)) break;
		u32 d0 = to565(a), d1 = to565(b), nb;
		float n = bc1_pick(p, &d0, &d1, &nb);
		if (n >= e) break;
		e = n; c0 = d0; c1 = d1; best = nb;
	}
	u32 c = c0 | c1 << 16;
	memcpy(out, &c, 4); memcpy(out + 4, &best, 4);
}

static void bc4_block(const u8 *px, int ch, u8 *out) {
	int lo = 255, hi = 0, v[16];
	for (int i = 0; i < 16; i++) { v[i] = px[i * 4 + ch]; if (v[i] < lo) lo = v[i]; if (v[i] > hi) hi = v[i]; }
	if (hi == lo) { out[0] = hi; out[1] = lo; memset(out + 2, 0, 6); return; }
	int a = hi, b = lo;
	if (hi - lo > 14) {                                       // 稍微内缩通常误差更小
		int in = (hi - lo) >> 5, e0 = 0, e1 = 0;
		for (int i = 0; i < 16; i++) {
			int k0 = ((v[i] - lo) * 14 + (hi - lo)) / (2 * (hi - lo)), r0 = lo + (k0 * (hi - lo) + 3) / 7;
			int A = hi - in, B = lo + in, t = clampi(v[i], B, A), k1 = ((t - B) * 14 + (A - B)) / (2 * (A - B)), r1 = B + (k1 * (A - B) + 3) / 7;
			e0 += (r0 - v[i]) * (r0 - v[i]); e1 += (r1 - v[i]) * (r1 - v[i]);
		}
		if (e1 < e0) { a = hi - in; b = lo + in; }
	}
	u64 bits = 0;
	int d = a - b;
	for (int i = 0; i < 16; i++) {
		int k = ((clampi(v[i], b, a) - b) * 14 + d) / (2 * d);
		u64 ix = k == 7 ? 0 : k == 0 ? 1 : 8 - k;
		bits |= ix << (i * 3);
	}
	out[0] = a; out[1] = b;
	for (int i = 0; i < 6; i++) out[2 + i] = bits >> (i * 8);
}

// BC7 模式 6：单分区、16 级插值、端点 7 位加共享位，不透明
static const u8 W4[16] = { 0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64 };
static float bc7_pick(const float p[16][3], const float *a, const float *b, int *ea, int *eb, u8 *ix) {
	float A[3], B[3];
	for (int k = 0; k < 3; k++) {                             // 共享位固定为 1，保证不透明度恰为 255
		ea[k] = clampi((int)((a[k] - 1) * .5f + .5f), 0, 127); eb[k] = clampi((int)((b[k] - 1) * .5f + .5f), 0, 127);
		A[k] = ea[k] * 2 + 1; B[k] = eb[k] * 2 + 1;
	}
	float d[3] = { B[0] - A[0], B[1] - A[1], B[2] - A[2] }, l = d[0] * d[0] + d[1] * d[1] + d[2] * d[2], inv = l > 0 ? 15 / l : 0, err = 0;
	for (int i = 0; i < 16; i++) {
		float t = ((p[i][0] - A[0]) * d[0] + (p[i][1] - A[1]) * d[1] + (p[i][2] - A[2]) * d[2]) * inv;
		int k = clampi((int)(t + .5f), 0, 15);
		float f = W4[k] / 64.f, e0 = A[0] + d[0] * f - p[i][0], e1 = A[1] + d[1] * f - p[i][1], e2 = A[2] + d[2] * f - p[i][2];
		err += e0 * e0 + e1 * e1 + e2 * e2;
		ix[i] = k;
	}
	return err;
}
static inline void put(u64 *o, int *pos, u32 v, int n) {
	int p = *pos;
	o[p >> 6] |= (u64)v << (p & 63);
	if ((p & 63) + n > 64) o[1] |= (u64)v >> (64 - (p & 63));
	*pos = p + n;
}
static void bc7_block(const u8 *px, u8 *out) {
	float p[16][3], a[3], b[3];
	for (int i = 0; i < 16; i++) for (int k = 0; k < 3; k++) p[i][k] = px[i * 4 + k];
	axis(p, a, b);
	int ea[3], eb[3], na[3], nb[3];
	u8 ix[16], nx[16];
	float e = bc7_pick(p, a, b, ea, eb, ix);
	if (e > 6) {
		float w[16];
		for (int i = 0; i < 16; i++) w[i] = 1 - W4[ix[i]] / 64.f;
		if (refit(p, w, a, b) && bc7_pick(p, a, b, na, nb, nx) < e) { memcpy(ea, na, 12); memcpy(eb, nb, 12); memcpy(ix, nx, 16); }
	}
	if (ix[0] > 7) {
		for (int k = 0; k < 3; k++) { int t = ea[k]; ea[k] = eb[k]; eb[k] = t; }
		for (int i = 0; i < 16; i++) ix[i] = 15 - ix[i];
	}
	u64 o[2] = { 0, 0 };
	int pos = 0;
	put(o, &pos, 64, 7);
	for (int k = 0; k < 3; k++) { put(o, &pos, ea[k], 7); put(o, &pos, eb[k], 7); }
	put(o, &pos, 127, 7); put(o, &pos, 127, 7);
	put(o, &pos, 1, 1); put(o, &pos, 1, 1);
	put(o, &pos, ix[0], 3);
	for (int i = 1; i < 16; i++) put(o, &pos, ix[i], 4);
	memcpy(out, o, 16);
}

// kind: 1 = BC1, 5 = BC5（取红绿两通道）, 7 = BC7
EXPORT("encode") int encode(const u8 *s, int w, int h, u8 *d, int kind) {
	u8 px[64];
	u8 *o = d;
	for (int y = 0; y < h; y += 4) for (int x = 0; x < w; x += 4) {
		fetch(s, w, h, x, y, px);
		if (kind == 1) { bc1_block(px, o); o += 8; }
		else if (kind == 5) { bc4_block(px, 0, o); bc4_block(px, 1, o + 8); o += 16; }
		else { bc7_block(px, o); o += 16; }
	}
	return o - d;
}

// 灰度平面竖排的图 -> RGBA：planes 个通道依次在上、中、下
EXPORT("planes") void planes(const u8 *s, int w, int h, int n, u8 *d) {
	for (int i = 0; i < w * h; i++) {
		for (int k = 0; k < 3; k++) d[i * 4 + k] = k < n ? s[(i + k * w * h) * 4 + 1] : 255;
		d[i * 4 + 3] = 255;
	}
}
