// LZMA 解压：引擎与模型数据比 gzip 小三成。输出一次写进整块内存，它本身就是字典。
// 输入为 .lzma（FORMAT_ALONE）：1 字节参数、4 字节字典大小、8 字节原长，后面是数据。编译见 build_bc.sh
// 本仓库自己写的，按公有领域的 LZMA 规范实现，没有搬用别人的代码
typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
#define EXPORT(n) __attribute__((export_name(n)))
extern u8 __heap_base;
static u32 top;

EXPORT("reset") void reset(void) { top = ((u32)&__heap_base + 15) & ~15u; }
EXPORT("alloc") u32 alloc(u32 n) {
	u32 at = top;
	top += (n + 15) & ~15u;
	u32 have = (u32)__builtin_wasm_memory_size(0) << 16;
	if (top > have && __builtin_wasm_memory_grow(0, (top - have + 65535) >> 16) == (unsigned long)-1) return 0;
	return at;
}

#define LITS 0x300
static u16 is_match[12][16], is_rep[12], is_rep0[12], is_rep1[12], is_rep2[12], rep0_long[12][16];
static u16 slot[4][64], special[128], align[16], lits[LITS << 4];
typedef struct { u16 choice, choice2, low[16][8], mid[16][8], high[256]; } Len;
static Len len_m, len_r;

static const u8 *in, *in_end;
static u32 range, code;
static int bad;

#define NORM if (range < (1u << 24)) { range <<= 8; code = code << 8 | (in < in_end ? *in++ : (bad = 1, 0)); }

static inline u32 bit(u16 *p) {
	NORM
	u32 v = *p, b = (range >> 11) * v;
	if (code < b) { range = b; *p = (u16)(v + ((2048 - v) >> 5)); return 0; }
	range -= b; code -= b; *p = (u16)(v - (v >> 5));
	return 1;
}
static inline u32 tree(u16 *p, int n) {
	u32 m = 1;
	for (int i = 0; i < n; i++) m = m << 1 | bit(p + m);
	return m - (1u << n);
}
static inline u32 rtree(u16 *p, int n) {
	u32 m = 1, s = 0;
	for (int i = 0; i < n; i++) { u32 b = bit(p + m); m = m << 1 | b; s |= b << i; }
	return s;
}
static u32 length(Len *l, u32 ps) {
	if (!bit(&l->choice)) return tree(l->low[ps] - 0, 3);
	if (!bit(&l->choice2)) return 8 + tree(l->mid[ps], 3);
	return 16 + tree(l->high, 8);
}
static void fill(void *p, u32 bytes) { u16 *a = p; for (u32 i = 0; i < bytes / 2; i++) a[i] = 1024; }

// 成功返回 0
EXPORT("unlzma") int unlzma(const u8 *src, u32 n, u8 *out, u32 size) {
	if (n < 18) return 1;
	u32 d = src[0], lc = d % 9, lp = d / 9 % 5, pb = d / 45;
	if (lc + lp > 4 || pb > 4) return 2;
	u32 lpm = (1u << lp) - 1, pbm = (1u << pb) - 1, st = 0, r0 = 0, r1 = 0, r2 = 0, r3 = 0, at = 0;
	fill(is_match, sizeof is_match); fill(is_rep, sizeof is_rep); fill(is_rep0, sizeof is_rep0); fill(is_rep1, sizeof is_rep1); fill(is_rep2, sizeof is_rep2);
	fill(rep0_long, sizeof rep0_long); fill(slot, sizeof slot); fill(special, sizeof special); fill(align, sizeof align);
	fill(lits, sizeof lits); fill(&len_m, sizeof len_m); fill(&len_r, sizeof len_r);
	in = src + 13; in_end = src + n; range = 0xFFFFFFFFu; code = 0; bad = 0;
	for (int i = 0; i < 5; i++) code = code << 8 | *in++;
	while (at < size) {
		if (bad) return 3;
		u32 ps = at & pbm, len;
		if (!bit(&is_match[st][ps])) {
			u16 *p = lits + LITS * (((at & lpm) << lc) + ((at ? out[at - 1] : 0) >> (8 - lc)));
			u32 s = 1;
			if (st >= 7) {
				u32 m = out[at - r0 - 1];
				do { u32 mb = m >> 7 & 1; m <<= 1; u32 b = bit(p + ((1 + mb) << 8) + s); s = s << 1 | b; if (mb != b) break; } while (s < 256);
			}
			while (s < 256) s = s << 1 | bit(p + s);
			out[at++] = (u8)s;
			st = st < 4 ? 0 : st < 10 ? st - 3 : st - 6;
			continue;
		}
		if (bit(&is_rep[st])) {
			if (!at) return 4;
			if (!bit(&is_rep0[st])) {
				if (!bit(&rep0_long[st][ps])) { st = st < 7 ? 9 : 11; if (r0 >= at) return 5; out[at] = out[at - r0 - 1]; at++; continue; }
			} else {
				u32 t;
				if (!bit(&is_rep1[st])) t = r1;
				else { if (!bit(&is_rep2[st])) t = r2; else { t = r3; r3 = r2; } r2 = r1; }
				r1 = r0; r0 = t;
			}
			len = length(&len_r, ps);
			st = st < 7 ? 8 : 11;
		} else {
			r3 = r2; r2 = r1; r1 = r0;
			len = length(&len_m, ps);
			st = st < 7 ? 7 : 10;
			u32 sl = tree(slot[len < 4 ? len : 3], 6);
			if (sl < 4) r0 = sl;
			else {
				int nb = (int)(sl >> 1) - 1;
				r0 = (2 | (sl & 1)) << nb;
				if (sl < 14) r0 += rtree(special + r0 - sl, nb);
				else {
					u32 v = 0;
					for (int i = 0; i < nb - 4; i++) { NORM range >>= 1; u32 t = code >= range; code -= range & (0u - t); v = v << 1 | t; }
					r0 += (v << 4) + rtree(align, 4);
				}
			}
			if (r0 == 0xFFFFFFFFu) return at == size ? 0 : 6;
		}
		len += 2;
		if (r0 >= at || len > size - at) return 7;
		const u8 *s = out + at - r0 - 1;
		u8 *o = out + at;
		at += len;
		while (len--) *o++ = *s++;
	}
	return bad ? 3 : 0;
}
