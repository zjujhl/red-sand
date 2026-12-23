"""远景建筑构件：两张地图可玩区外的房屋、宣礼塔、岸吊、仓库、筒仓、货轮等，全部由本脚本生成。
用法: python build_skyline.py assets/maps/models [名称前缀]    （需要 bpy 提供的 mathutils 与 numpy）
输出 sky_*.glb，每个一张网格：COLOR.rgb 部件底色，COLOR.a = 材质编号/15，UV = (环境遮蔽, 随机数)。
坐标：米，y 向上，+z 为朝向地图的正面；背面与看不到的底层从简。拼装与摆放见 map.gd 的 _skyline()。"""
import sys, os, json, struct, math
import bpy, numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

WALL, WALL2, STONE, PAINT, METAL, GLASS, TILE, LAMP, EARTH, SHEET = range(10)      # WALL/WALL2 乘整栋色调，SHEET 用第二层贴图但保持自身底色
pi = math.pi


IMP = """[remap]

importer="scene"
type="PackedScene"

[params]

meshes/ensure_tangents=false
meshes/generate_lods=false
meshes/create_shadow_meshes=false
meshes/light_baking=0
meshes/force_disable_compression=true
"""


class Kit:
    def __init__(s, seed=0):
        s.v, s.n, s.c, s.m, s.r, s.f = [], [], [], [], [], []
        s.x = [Matrix.Identity(4)]
        s.rng = np.random.default_rng(seed)

    # ── 变换栈 ──
    def push(s, at=(0, 0, 0), yaw=0.0, rot=None):
        m = Matrix.Translation(at) @ (Matrix.Rotation(yaw, 4, "Y") if rot is None else rot.to_4x4())
        s.x.append(s.x[-1] @ m); return s
    def pop(s): s.x.pop()
    def __enter__(s): return s
    def __exit__(s, *a): s.pop()

    # ── 图元 ──
    def poly(s, ps, col, m, normals=None, rnd=None):
        X = s.x[-1]; q = [X @ Vector(p) for p in ps]
        if normals is None:
            n = Vector((0, 0, 0))
            for i in range(1, len(q) - 1): n += (q[i] - q[0]).cross(q[i + 1] - q[0])
            if n.length < 1e-9: return
            n.normalize(); ns = [n] * len(q)
        else:
            R = X.to_3x3(); ns = [(R @ Vector(a)).normalized() for a in normals]
        b = len(s.v); r = s.rng.random() if rnd is None else rnd
        s.v += [tuple(p) for p in q]; s.n += [tuple(a) for a in ns]
        s.c += [tuple(col)] * len(q); s.m += [m] * len(q); s.r += [r] * len(q)
        for i in range(1, len(q) - 1): s.f.append((b, b + i, b + i + 1))

    def box(s, c, d, col, m, skip="", yaw=0.0):
        """中心 c、尺寸 d；skip 里的面不生成（x X y Y z Z = 负/正方向）"""
        if yaw:
            with s.push(c, yaw): s.box((0, 0, 0), d, col, m, skip)
            return
        x0, y0, z0 = (c[i] - d[i] / 2 for i in range(3)); x1, y1, z1 = (c[i] + d[i] / 2 for i in range(3))
        F = {"x": [(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], "X": [(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)],
             "y": [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], "Y": [(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)],
             "z": [(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], "Z": [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]}
        for k, q in F.items():
            if k not in skip: s.poly(q, col, m)

    def lathe(s, prof, n, col, m, at=(0, 0, 0), a0=0.0, a1=2 * pi, sharp=0.6, cols=None):
        """旋转体。prof = [(半径, 高)...] 自下而上；相邻段转角大于 sharp 时断开法线"""
        seg = [(math.atan2(prof[i][0] - prof[i + 1][0], prof[i + 1][1] - prof[i][1]) if prof[i] != prof[i + 1] else 0) for i in range(len(prof) - 1)]
        for i in range(len(prof) - 1):
            (r0, y0), (r1, y1) = prof[i], prof[i + 1]
            if abs(r0 - r1) + abs(y0 - y1) < 1e-6: continue
            t0 = t1 = seg[i]
            if i > 0 and abs(seg[i - 1] - seg[i]) < sharp: t0 = (seg[i] + seg[i - 1]) / 2
            if i < len(seg) - 1 and abs(seg[i + 1] - seg[i]) < sharp: t1 = (seg[i] + seg[i + 1]) / 2
            cc = cols[i] if cols else col
            for k in range(n):
                a, b = a0 + (a1 - a0) * k / n, a0 + (a1 - a0) * (k + 1) / n
                d0, d1 = (math.sin(a), math.cos(a)), (math.sin(b), math.cos(b))
                P = lambda d, r, y: (at[0] + d[0] * r, at[1] + y, at[2] + d[1] * r)
                N = lambda d, t: (d[0] * math.cos(t), math.sin(t), d[1] * math.cos(t))
                ps = [P(d0, r0, y0), P(d1, r0, y0), P(d1, r1, y1), P(d0, r1, y1)]; ns = [N(d0, t0), N(d1, t0), N(d1, t1), N(d0, t1)]
                if r1 < 1e-5: ps, ns = ps[:3], ns[:3]
                elif r0 < 1e-5: ps, ns = [ps[0], ps[2], ps[3]], [ns[0], ns[2], ns[3]]
                s.poly(ps, cc, m, ns, rnd=.5)

    def cyl(s, at, r, h, col, m, n=10, r1=None, cap=True):
        r1 = r if r1 is None else r1
        p = [(r, 0), (r1, h)] + ([(0, h)] if cap else [])
        s.lathe(p, n, col, m, at)

    def strut(s, a, b, r, col, m, n=4, cap=False):
        a, b = Vector(a), Vector(b); d = b - a
        if d.length < 1e-6: return
        q = d.to_track_quat("Y", "Z").to_matrix()
        with s.push(a, rot=q): s.lathe([(r, 0), (r, d.length)] + ([(0, d.length)] if cap else []), n, col, m, a0=pi / 4, a1=pi / 4 + 2 * pi, sharp=.1 if n <= 4 else .6)

    def beam(s, a, b, w, h, col, m):
        """矩形截面杆（w 水平、h 竖直）"""
        a, b = Vector(a), Vector(b); d = b - a; L = d.length; d = d / L
        side = d.cross(Vector((0, 1, 0))); side = side.normalized() if side.length > 1e-4 else Vector((1, 0, 0)); up = side.cross(d)
        rot = Matrix((side, up, -d)).transposed()
        with s.push(tuple((a + b) / 2), rot=rot): s.box((0, 0, 0), (w, h, L), col, m)

    def truss(s, a, b, w, h, bays, r, col, m, tri=False):
        """空间桁架：从 a 到 b，四弦（tri 时三弦）+ 斜腹杆"""
        a, b = Vector(a), Vector(b); d = (b - a).normalized()
        side = d.cross(Vector((0, 1, 0)))
        if side.length < 1e-3: side = Vector((1, 0, 0))
        side.normalize(); up = side.cross(d)
        ch = [side * -w / 2 - up * h / 2, side * w / 2 - up * h / 2] + ([up * h / 2] if tri else [side * w / 2 + up * h / 2, side * -w / 2 + up * h / 2])
        k = len(ch)
        for c in ch: s.strut(a + c, b + c, r * 1.5, col, m)
        for i in range(bays):
            p, q = a.lerp(b, i / bays), a.lerp(b, (i + 1) / bays)
            for j in range(k):
                c0, c1 = ch[j], ch[(j + 1) % k]
                if (i + j) % 2: c0, c1 = c1, c0
                s.strut(p + c0, q + c1, r * .8, col, m, 3)
            if i % 2 == 0:
                for j in range(k): s.strut(p + ch[j], p + ch[(j + 1) % k], r * .8, col, m, 3)

    # ── 带洞墙面 ──
    def wall(s, W, y0, y1, holes, col, m, depth=.22, reveal=None, rm=None):
        """当前坐标系 z=0 平面、x∈[-W/2,W/2]，朝 +z。holes = [(x0,y0,x1,y1,拱?)]"""
        xs = sorted({-W / 2, W / 2} | {round(v, 4) for h in holes for v in (h[0], h[2])}); ys = sorted({y0, y1} | {round(v, 4) for h in holes for v in (h[1], h[3])})
        rc = reveal or tuple(c * .92 for c in col); rm = m if rm is None else rm
        for i in range(len(xs) - 1):
            for j in range(len(ys) - 1):
                cx, cy = (xs[i] + xs[i + 1]) / 2, (ys[j] + ys[j + 1]) / 2
                if any(h[0] < cx < h[2] and h[1] < cy < h[3] for h in holes): continue
                s.poly([(xs[i], ys[j], 0), (xs[i + 1], ys[j], 0), (xs[i + 1], ys[j + 1], 0), (xs[i], ys[j + 1], 0)], col, m, rnd=.5)
        for h in holes:
            a, b, c, d = h[:4]; D = -(h[5] if len(h) > 5 else depth)
            s.poly([(a, b, 0), (c, b, 0), (c, b, D), (a, b, D)], rc, rm)
            arch = len(h) > 4 and h[4]
            if arch:
                r = (c - a) / 2; rise = r * (arch if arch is not True else 1.0); sp = d - rise; n = 6
                pt = [((a + c) / 2 - math.cos(pi * k / n) * r, sp + math.sin(pi * k / n) * rise) for k in range(n + 1)]
                for k in range(n):
                    p, q = pt[k], pt[k + 1]
                    s.poly([(p[0], p[1], 0), (q[0], q[1], 0), (q[0], d, 0), (p[0], d, 0)] if 0 < k < n - 1 else ([(q[0], q[1], 0), (q[0], d, 0), (p[0], d, 0), (p[0], p[1], 0)]), col, m, rnd=.5)
                    s.poly([(p[0], p[1], 0), (p[0], p[1], D), (q[0], q[1], D), (q[0], q[1], 0)], rc, rm)
            else:
                sp = d; s.poly([(a, d, D), (c, d, D), (c, d, 0), (a, d, 0)], rc, rm)
            s.poly([(a, b, D), (a, sp, D), (a, sp, 0), (a, b, 0)], rc, rm)
            s.poly([(c, b, 0), (c, sp, 0), (c, sp, D), (c, b, D)], rc, rm)

    def pane(s, a, b, c, d, z, col, fr, nx=1, ny=1, w=.05, border=True):
        """玻璃 + 窗棂"""
        s.poly([(a, b, z), (c, b, z), (c, d, z), (a, d, z)], col, GLASS)
        z += .03
        bar = lambda x0, y0, x1, y1: s.poly([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], fr, PAINT)
        if border:
            bar(a, b, a + w, d); bar(c - w, b, c, d); bar(a, d - w, c, d); bar(a, b, c, b + w)
        for i in range(1, nx + 1):
            if nx > 0 and i <= nx - 1 + (nx == 1) * 0: x = a + (c - a) * i / nx; bar(x - w / 2, b, x + w / 2, d)
        for i in range(1, ny): y = b + (d - b) * i / ny; bar(a, y - w / 2, c, y + w / 2)

    # ── 输出 ──
    def save(s, path, ground=True, dist=6.0, rays=36):
        V = np.array(s.v, np.float64); N = np.array(s.n); F = np.array(s.f, np.int64)
        P = V.tolist(); T = [tuple(f) for f in F.tolist()]
        if ground:
            e = 400; k = len(P); P += [(-e, 0, -e), (e, 0, -e), (e, 0, e), (-e, 0, e)]; T += [(k, k + 2, k + 1), (k, k + 3, k + 2)]
        bvh = BVHTree.FromPolygons(P, T, all_triangles=True)
        i = np.arange(rays) + .5; ph = 2 * pi * i * .61803398875; r = np.sqrt(i / rays); L = np.stack([r * np.cos(ph), r * np.sin(ph), np.sqrt(1 - r * r)], 1)
        cen = np.zeros_like(V); cnt = np.zeros(len(V))
        for k in range(3):
            for j in range(3): np.add.at(cen, F[:, k], V[F[:, j]])
            np.add.at(cnt, F[:, k], 3)
        cen /= cnt[:, None]; ao = np.ones(len(V)); cache = {}
        for k in range(len(V)):
            key = tuple(np.round(np.concatenate([V[k], N[k], cen[k]]), 2))
            if key in cache: ao[k] = cache[key]; continue
            n = N[k]; t = np.cross(n, (0, 1, 0) if abs(n[1]) < .9 else (1, 0, 0)); t /= np.linalg.norm(t); b = np.cross(n, t)
            to = cen[k] - V[k]; ln = np.linalg.norm(to); o = V[k] + n * .02 + (to / ln * min(.6, ln * .3) if ln > 1e-6 else 0); O = Vector(o); occ = 0
            for d in (L @ np.stack([t, b, n])).tolist():
                h = bvh.ray_cast(O, d, dist)
                if h[0] is not None: occ += (1 - h[3] / dist) ** .7
            ao[k] = cache[key] = 1 - occ / rays
        C = np.zeros((len(V), 4)); C[:, :3] = np.clip(s.c, 0, 1); C[:, 3] = np.array(s.m) / 15
        C = np.round(C * 255).astype(np.uint8); U = np.round(np.stack([np.clip(ao, 0, 1), s.r], 1) * 65535).astype(np.uint16)
        bufs = [V.astype(np.float32), N.astype(np.float32), C, U, F.astype(np.uint32).reshape(-1)]
        views, acc, blob = [], [], b""
        for a, (ct, ty, nm, tg) in zip(bufs, [(5126, "VEC3", 0, 34962), (5126, "VEC3", 0, 34962), (5121, "VEC4", 1, 34962), (5123, "VEC2", 1, 34962), (5125, "SCALAR", 0, 34963)]):
            d = a.tobytes(); views.append(dict(buffer=0, byteOffset=len(blob), byteLength=len(d), target=tg)); blob += d + b"\0" * (-len(d) % 4)
            q = dict(bufferView=len(views) - 1, componentType=ct, count=len(a), type=ty)
            if nm: q["normalized"] = True
            acc.append(q)
        acc[0]["min"], acc[0]["max"] = bufs[0].min(0).tolist(), bufs[0].max(0).tolist()
        name = os.path.basename(path)[:-4]
        J = dict(asset=dict(version="2.0", generator="build_skyline.py"), scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name=name)],
                 meshes=[dict(name=name, primitives=[dict(attributes=dict(POSITION=0, NORMAL=1, COLOR_0=2, TEXCOORD_0=3), indices=4, material=0)])],
                 materials=[dict(name="skyline")], accessors=acc, bufferViews=views, buffers=[dict(byteLength=len(blob))])
        j = json.dumps(J, separators=(",", ":")).encode(); j += b" " * (-len(j) % 4)
        open(path, "wb").write(struct.pack("<III", 0x46546C67, 2, 28 + len(j) + len(blob)) + struct.pack("<II", len(j), 0x4E4F534A) + j + struct.pack("<II", len(blob), 0x004E4942) + blob)
        if not os.path.exists(path + ".import"): open(path + ".import", "w").write(IMP)
        print("%-22s %6d 三角 %6d 顶点 %5d KB  ao %.2f" % (name, len(F), len(V), os.path.getsize(path) // 1024, ao.mean()), flush=True)


# ───────────────────────── 小镇 ─────────────────────────

W0 = (1.0, 1.0, 1.0)                     # 墙面底色由摆放时的色调决定
ST = (.62, .54, .44); STL = (.70, .62, .51); WD = (.26, .165, .095); WDL = (.40, .28, .18); IRON = (.10, .09, .085)
SHUT = [(.13, .33, .38), (.17, .36, .29), (.38, .17, .11), (.18, .27, .43), (.34, .24, .15), (.46, .43, .36)]
CLOTH = [(.52, .15, .10), (.14, .30, .36), (.62, .42, .13), (.66, .62, .53), (.30, .34, .22)]
GL = (.05, .065, .08)


def townwin(k, x, y, w, h, kind, sh, lo=False):
    """在 wall() 开好的洞上装窗；洞 = (x±w/2, y..y+h)"""
    a, c, b, d = x - w / 2, x + w / 2, y, y + h
    if kind == "arch":
        k.pane(a, b, c, d, -.2, GL, WD, 2, 3 if not lo else 1, .06, not lo)
    elif kind == "vent":
        k.poly([(a, b, -.2), (c, b, -.2), (c, d, -.2), (a, d, -.2)], (.03, .03, .03), GLASS)
        for i in range(1, 3): k.poly([(a, b + h * i / 3 - .03, -.05), (c, b + h * i / 3 - .03, -.05), (c, b + h * i / 3 + .03, -.05), (a, b + h * i / 3 + .03, -.05)], ST, STONE)
    elif kind == "shut":      # 百叶关着
        for sx in (0, 1):
            p, q = a + sx * w / 2 + .02, a + (sx + 1) * w / 2 - .02
            k.poly([(p, b, -.1), (q, b, -.1), (q, d, -.1), (p, d, -.1)], sh, PAINT)
            if not lo:
                for i in range(5): u = b + h * (i + .5) / 5; k.poly([(p + .06, u - h * .07, -.085), (q - .06, u - h * .07, -.085), (q - .06, u + h * .06, -.06), (p + .06, u + h * .06, -.06)], tuple(t * 1.25 for t in sh), PAINT)
        k.poly([(a, b, -.16), (c, b, -.16), (c, d, -.16), (a, d, -.16)], (.02, .02, .02), GLASS)
    else:
        k.pane(a, b, c, d, -.18, GL, WD, 2, 2, .06, not lo)
        if kind == "open":
            for sx in (-1, 1):
                ww = w * .48; cx = x + sx * (w / 2 + ww / 2 + .02)
                if lo: k.poly([(cx - ww / 2, b, .04), (cx + ww / 2, b, .04), (cx + ww / 2, d, .04), (cx - ww / 2, d, .04)], sh, PAINT)
                else:
                    k.box((cx, y + h / 2, .035), (ww, h, .05), sh, PAINT, "z")
                    for i in range(4): u = b + h * (i + .5) / 4; k.poly([(cx - ww * .38, u - h * .09, .062), (cx + ww * .38, u - h * .09, .062), (cx + ww * .38, u + h * .08, .085), (cx - ww * .38, u + h * .08, .085)], tuple(t * 1.25 for t in sh), PAINT)
        elif kind == "grille" and not lo:
            for i in range(4): u = a + w * (i + .5) / 4; k.poly([(u - .015, b, .02), (u + .015, b, .02), (u + .015, d, .02), (u - .015, d, .02)], IRON, METAL)
            for i in range(3): u = b + h * (i + .5) / 3; k.poly([(a, u - .015, .02), (c, u - .015, .02), (c, u + .015, .02), (a, u + .015, .02)], IRON, METAL)
    if kind != "vent":
        k.box((x, b - .06, .05), (w + .24, .12, .2), STL, STONE, "z")
        if not lo and kind != "arch": k.box((x, d + .09, .02), (w + .3, .18, .1), ST, STONE, "z")


def balcony(k, x, y, w, dep, style, sh):
    """阳台：0 铁栏杆 1 实心栏板 2 木格凸窗"""
    if style == 2:
        h = 2.3; z = dep
        for i in range(3): k.beam((x + (i - 1) * w * .4, y - .75, .02), (x + (i - 1) * w * .4, y - .1, z * .85), .1, .12, WD, PAINT)
        k.box((x, y - .06, z / 2), (w + .16, .14, z + .08), WD, PAINT, "z")
        k.box((x, y + .45, z / 2), (w, .9, z), WDL, PAINT, "zyY")
        k.box((x, y + h, z / 2), (w + .24, .12, z + .16), WD, PAINT, "z")
        k.box((x, y + .92, z / 2), (w + .06, .08, z + .04), WD, PAINT, "z")
        inner = (.035, .03, .025)
        k.box((x, y + 1.6, z / 2 - .06), (w - .14, 1.3, z), inner, PAINT, "zyY")
        n = max(5, int(w / .16))
        for i in range(n + 1): u = x - w / 2 + w * i / n; k.poly([(u - .025, y + .95, z), (u + .025, y + .95, z), (u + .025, y + h - .05, z), (u - .025, y + h - .05, z)], WD if i % 3 else WDL, PAINT)
        for i in range(1, 7): u = y + .95 + 1.3 * i / 7; k.poly([(x - w / 2, u - .02, z + .01), (x + w / 2, u - .02, z + .01), (x + w / 2, u + .02, z + .01), (x - w / 2, u + .02, z + .01)], WDL, PAINT)
        for sx in (-1, 1):
            for i in range(4):
                u = z * (i + .5) / 4; p = [(x + sx * w / 2, y + .95, u - .025), (x + sx * w / 2, y + .95, u + .025), (x + sx * w / 2, y + h - .05, u + .025), (x + sx * w / 2, y + h - .05, u - .025)]
                k.poly(p[::-1] if sx > 0 else p, WD, PAINT)
        return
    k.box((x, y - .08, dep / 2), (w, .16, dep), STL, STONE, "z")
    for sx in (-1, 1): k.box((x + sx * w * .36, y - .3, dep * .28), (.16, .3, dep * .56), ST, STONE, "zY")
    if style == 1:
        k.box((x, y + .45, dep - .06), (w, .9, .12), W0, WALL, "y"); k.box((x, y + .93, dep - .06), (w + .06, .07, .2), STL, STONE)
        for sx in (-1, 1): k.box((x + sx * (w / 2 - .06), y + .45, dep / 2), (.12, .9, dep), W0, WALL, "yzZ")
    else:
        for z0, z1, x0, x1 in ((dep - .05, dep - .05, x - w / 2 + .04, x + w / 2 - .04), (.02, dep - .05, x - w / 2 + .04, x - w / 2 + .04), (.02, dep - .05, x + w / 2 - .04, x + w / 2 - .04)):
            for u in (.12, .95): k.strut((x0, y + u, z0), (x1, y + u, z1), .025, IRON, METAL)
            L = math.hypot(x1 - x0, z1 - z0); n = max(2, int(L / .2))
            for i in range(n + 1): t = i / n; k.strut((x0 + (x1 - x0) * t, y, z0 + (z1 - z0) * t), (x0 + (x1 - x0) * t, y + .95, z0 + (z1 - z0) * t), .012, IRON, METAL, 3)


def parapet(k, x0, x1, z0, z1, y, h, style, sides="xXzZ"):
    """女儿墙：0 平压顶 1 城齿 2 镂空砖 3 高低错落"""
    t = .22; E = {"Z": ((x0 + x1) / 2, z1 - t / 2, x1 - x0, 0), "z": ((x0 + x1) / 2, z0 + t / 2, x1 - x0, 0), "X": (x1 - t / 2, (z0 + z1) / 2, z1 - z0 - 2 * t, 1), "x": (x0 + t / 2, (z0 + z1) / 2, z1 - z0 - 2 * t, 1)}
    for sd in sides:
        cx, cz, L, al = E[sd]; S = lambda l, th: (th, l) if al else (l, th)
        def bx(u, yy, l, hh, th, col, m, skip="y"):
            d = S(l, th); k.box((cx + (0 if al else u), yy, cz + (u if al else 0)), (d[0], hh, d[1]), col, m, skip)
        if style == 2:
            bx(0, y + .12, L, .24, t, W0, WALL); n = max(2, int(L / .5))
            for i in range(n): bx((i + .5) * L / n - L / 2, y + .24 + (h - .4) / 2, .12, h - .4, t * .8, STL, STONE, "yY")
            bx(0, y + .24 + (h - .4) / 2, L, .05, t * .7, STL, STONE); bx(0, y + h - .1, L + .02, .14, t + .1, STL, STONE, "")
        elif style == 1:
            bx(0, y + h * .3, L, h * .6, t, W0, WALL); n = max(3, int(L / getattr(k, 'merlon', .8)))
            for i in range(n):
                u = (i + .5) * L / n - L / 2; bx(u, y + h * .75, L / n * .58, h * .3, t, W0, WALL); bx(u, y + h * .95, L / n * .3, h * .16, t, W0, WALL)
        else:
            hh = h * (1.0 if style == 0 or sd in "Zx" else .55)
            bx(0, y + hh / 2, L, hh, t, W0, WALL); bx(0, y + hh + .04, L + .04, .09, t + .1, STL, STONE, "")


def roofstuff(k, x0, x1, z0, z1, y, n, lo=False):
    """屋顶杂物：水箱、天线、锅盖、空调、晾衣绳、凉棚、楼梯间；彼此留出间距"""
    R = k.rng; used = []
    kinds = list(R.permutation(["tank", "tank", "dish", "ant", "ac", "line", "perg", "room", "tank2", "dish", "sky", "junk"]))
    for kd in kinds:
        if len(used) >= n: break
        rad = {"room": 1.9, "perg": 1.7, "line": 1.5}.get(kd, .8)
        if x1 - x0 < rad * 2 + .6 or z1 - z0 < rad * 2 + .6: continue
        for _ in range(8):
            x, z = R.uniform(x0 + rad + .2, x1 - rad - .2), R.uniform(z0 + rad + .2, z1 - rad - .2)
            if all(math.hypot(x - a, z - b) > rad + c for a, b, c in used): break
        else: continue
        used.append((x, z, rad)); yaw = R.integers(4) * pi / 2 + R.uniform(-.1, .1)
        with k.push((x, y, z), yaw):
            if kd == "tank":
                h = R.uniform(.9, 1.5)
                for a in (-.42, .42):
                    for b in (-.42, .42): k.strut((a, 0, b), (a, h, b), .035, IRON, METAL)
                    k.strut((a, .1, -.42), (a, h, .42), .02, IRON, METAL, 3)
                k.box((0, h, 0), (1.05, .06, 1.05), IRON, METAL)
                c = [(.05, .055, .06), (.50, .51, .50), (.45, .47, .50), (.12, .22, .34)][R.integers(4)]
                k.lathe([(.5, 0), (.52, .05), (.5, .3), (.52, .34), (.5, .6), (.52, .64), (.5, .9), (.34, 1.08), (.18, 1.12), (.18, 1.2), (0, 1.2)], 8 if lo else 12, c, METAL, (0, h + .03, 0), sharp=.9)
            elif kd == "tank2":
                for a in (-.6, .6): k.box((a, .25, 0), (.14, .5, .8), ST, STONE, "y")
                with k.push((-.85, 1.0, 0), rot=Matrix.Rotation(-pi / 2, 3, "Z")): k.lathe([(0, 0), (.4, .04), (.5, .14), (.5, 1.56), (.4, 1.66), (0, 1.7)], 10, (.52, .53, .52), METAL)
            elif kd == "dish":
                k.strut((0, 0, 0), (0, .9, 0), .03, IRON, METAL)
                with k.push((0, 1.0, 0), rot=Matrix.Rotation(.95, 3, "X")):
                    k.lathe([(0, 0), (.25, .03), (.42, .1), (.52, .17)], 10, (.55, .55, .53), METAL); k.lathe([(.52, .17), (.42, .11), (.25, .05), (0, .02)][::1], 10, (.45, .45, .43), METAL)
                    k.strut((0, 0, 0), (0, .55, 0), .012, IRON, METAL, 3); k.box((0, .55, 0), (.08, .1, .08), IRON, METAL)
            elif kd == "ant":
                h = R.uniform(2.4, 4.2); k.strut((0, 0, 0), (0, h, 0), .025, IRON, METAL)
                for i in range(5): k.strut((-.5 + i * .06, h - .1 - i * .02, i * .22 - .4), (.5 - i * .06, h - .1 - i * .02, i * .22 - .4), .01, (.3, .3, .3), METAL, 3)
                k.strut((0, h - .13, -.45), (0, h - .13, .5), .012, (.3, .3, .3), METAL, 3)
            elif kd == "ac":
                for i in range(1 + R.integers(2)):
                    k.box((i * 1.0, .42, 0), (.85, .62, .34), (.52, .51, .47), METAL); k.box((i * 1.0, .06, 0), (.7, .12, .3), IRON, METAL)
                    k.poly([(i - .36, .18, .175), (i + .16, .18, .175), (i + .16, .66, .175), (i - .36, .66, .175)], (.06, .06, .06), PAINT)
            elif kd == "line":
                for a in (-1.4, 1.4): k.strut((a, 0, 0), (a, 1.8, 0), .03, IRON, METAL)
                k.strut((-1.4, 1.75, 0), (1.4, 1.75, 0), .008, IRON, METAL, 3)
                u = -1.25
                while u < 1.0:
                    w, h = R.uniform(.3, .75), R.uniform(.5, 1.15); c = CLOTH[R.integers(5)]; sw = R.uniform(-.12, .12)
                    q = [(u, 1.75 - h, sw), (u + w, 1.75 - h, sw * .6), (u + w, 1.74, 0), (u, 1.74, 0)]; k.poly(q, c, PAINT); k.poly(q[::-1], c, PAINT); u += w + R.uniform(.05, .3)
            elif kd == "perg":
                for a in (-1.4, 1.4):
                    for b in (-1.1, 1.1): k.strut((a, 0, b), (a, 2.2, b), .05, WD, PAINT)
                    k.beam((a, 2.24, -1.4), (a, 2.24, 1.4), .09, .12, WD, PAINT)
                c = CLOTH[R.integers(5)]
                if R.random() < .6:
                    for i in range(4):
                        a, b = -1.5 + i * .75, -.75 + i * .75; ya, yb = 2.32 - .10 * (i % 2), 2.32 - .10 * ((i + 1) % 2)
                        q = [(a, ya, 1.3), (b, yb, 1.3), (b, yb, -1.3), (a, ya, -1.3)]; k.poly(q, c, PAINT); k.poly(q[::-1], c, PAINT)
                else:
                    for i in range(9): k.beam((-1.6, 2.33, -1.2 + i * .3), (1.6, 2.33, -1.2 + i * .3), .06, .05, WDL, PAINT)
            elif kd == "room":
                w, d, h = 2.4, 2.6, 2.35
                for a, l, off in ((0, w, d / 2), (pi / 2, d, w / 2), (pi, w, d / 2), (-pi / 2, d, w / 2)):
                    with k.push((math.sin(a) * off, 0, math.cos(a) * off), a):
                        ho = [(-.45, 0, .45, 1.95)] if a == 0 else []
                        k.wall(l, 0, h, ho, W0, WALL, .15)
                        if ho: k.poly([(-.45, 0, -.12), (.45, 0, -.12), (.45, 1.95, -.12), (-.45, 1.95, -.12)], SHUT[R.integers(5)], PAINT)
                k.box((0, h + .06, 0), (w + .3, .14, d + .3), STL, STONE)
            elif kd == "sky":
                k.box((0, .2, 0), (1.3, .4, 1.3), W0, WALL, "yY"); k.lathe([(.9, 0), (0, .5)], 4, GL, GLASS, (0, .4, 0), a0=pi / 4, a1=pi / 4 + 2 * pi, sharp=0)
            else:
                k.box((0, .25, 0), (.9, .5, .6), WDL, PAINT, yaw=.3); k.box((.2, .08, .7), (1.8, .06, .25), WD, PAINT, yaw=.5); k.box((-.6, .5, .3), (.35, .35, 1.0), (.35, .16, .1), PAINT)


def volume(k, x0, x1, z0, z1, y0, floors, o, base=0, roof=True):
    """一个体块：四面开窗、檐口、女儿墙。o: 样式参数"""
    R = k.rng; fh = o.get("fh", 3.1); y1 = y0 + floors * fh; W, D = x1 - x0, z1 - z0; lo = o.get("lo", False)
    par = o.get("par", 0); ph = o.get("ph", .9)
    for a, l, cx, cz, sd in ((0, W, (x0 + x1) / 2, z1, "Z"), (pi / 2, D, x1, (z0 + z1) / 2, "X"), (-pi / 2, D, x0, (z0 + z1) / 2, "x"), (pi, W, (x0 + x1) / 2, z0, "z")):
        front = sd == "Z"; back = sd == "z"
        with k.push((cx, 0, cz), a):
            bay = o.get("bay", 2.9); n = max(1, int(l / bay)); holes, dress = [], []
            for i in range(n):
                x = (i + .5) * l / n - l / 2; colk = R.random()
                for f in range(floors):
                    if back or y0 + f * fh < o.get("vis", 3.0): continue
                    if colk < (.12 if front else .45) or R.random() < .1: continue
                    y = y0 + f * fh + .95; w, h = o["w"], o["h"]; kd = o["kinds"][R.integers(len(o["kinds"]))]
                    if not front and kd in ("balc", "mash"): kd = "open"
                    top = f == floors - 1
                    if kd == "log" and not (top and front): kd = "open"
                    if kd == "log":
                        ww = l / n * .78; holes.append((x - ww / 2, y - .9, x + ww / 2, y + 1.55, .8, 1.3)); dress.append((x, y - .9, ww, 2.45, kd)); continue
                    if kd == "vent": w, h = .55, .55; y += .7
                    if kd in ("balc", "mash"): h = 2.05; y -= .85; w = max(w, 1.0)
                    if kd == "arch": h = max(h, 1.6); y -= .1
                    holes.append((x - w / 2, y, x + w / 2, y + h, kd == "arch")); dress.append((x, y, w, h, kd))
            k.wall(l, y0, y1, holes, W0, WALL)
            sh = o["shut"]
            for x, y, w, h, kd in dress:
                if kd == "log":
                    k.poly([(x - w / 2, y, -1.3), (x + w / 2, y, -1.3), (x + w / 2, y + h, -1.3), (x - w / 2, y + h, -1.3)], (.55, .48, .40), PAINT)
                    k.poly([(x - .45, y, -1.27), (x + .45, y, -1.27), (x + .45, y + 1.9, -1.27), (x - .45, y + 1.9, -1.27)], sh, PAINT)
                    k.box((x, y + .42, -.06), (w, .84, .12), W0, WALL, "yz"); k.box((x, y + .87, -.06), (w, .08, .22), STL, STONE)
                elif kd in ("balc", "mash"):
                    if kd == "balc":
                        k.pane(x - w / 2, y, x + w / 2, y + h, -.18, GL, sh, 2, 3, .08); balcony(k, x, y, w + 1.0, .95, R.integers(2), sh)
                        if R.random() < .35:
                            c = CLOTH[R.integers(5)]
                            for q in ([(x - .9, y + 2.35, 0), (x - .9, y + 2.0, 1.15), (x + .9, y + 2.0, 1.15), (x + .9, y + 2.35, 0)],): k.poly(q, c, PAINT); k.poly(q[::-1], c, PAINT)
                    else: balcony(k, x, y + .1, 1.7, .75, 2, sh)
                else: townwin(k, x, y, w, h, "open" if kd == "open" else kd, sh, lo or not front)
                if not lo and front and kd in ("open", "shut") and R.random() < .22:
                    k.box((x + w * .5 + .75, y + .1, .2), (.8, .55, .32), (.52, .50, .46), METAL); k.poly([(x + w * .5 + .4, y - .1, .365), (x + w * .5 + .9, y - .1, .365), (x + w * .5 + .9, y + .3, .365), (x + w * .5 + .4, y + .3, .365)], (.06, .06, .06), PAINT)
            if not back:
                for f in range(1, floors):      # 腰线
                    if o.get("band", 1) and y0 + f * fh > 3 and (f % 2 == 1 or o["band"] == 2): k.box((0, y0 + f * fh + .02, .04), (l + .08, .13, .08), ST, STONE, "z")
                if o.get("viga") and l > 3:
                    m = int(l / .95)
                    for i in range(m): k.strut(((i + .5) * l / m - l / 2, y1 - .45, -.05), ((i + .5) * l / m - l / 2, y1 - .45, .42), .075, WD, PAINT, 5, True)
                if not lo and R.random() < .7:
                    x = (l / 2 - .3) * R.choice([-1, 1]); k.strut((x, max(y0, 2.5), .08), (x, y1 - .1, .08), .05, (.34, .31, .27), METAL, 5)
    if roof:
        k.box(((x0 + x1) / 2, y1 + .04, (z0 + z1) / 2), (W + .28, .16, D + .28), STL, STONE)
        parapet(k, x0, x1, z0, z1, y1 + .1, ph, par)
        k.poly([(x0, y1 + .14, z1), (x1, y1 + .14, z1), (x1, y1 + .14, z0), (x0, y1 + .14, z0)], (.52, .44, .34), EARTH)
    return y1 + .14


def opts(R, lo=False, **kw):
    K = [["open", "open", "shut", "grille"], ["arch", "arch", "vent"], ["open", "balc", "shut"], ["shut", "mash", "open", "grille"], ["open", "log", "arch"], ["grille", "vent", "shut", "balc"]][R.integers(6)]
    o = dict(kinds=K, shut=SHUT[R.integers(6)], w=R.uniform(.85, 1.1), h=R.uniform(1.25, 1.5), par=int(R.integers(4)), ph=R.uniform(.7, 1.15), viga=R.random() < .4, band=int(R.integers(3)), bay=R.uniform(2.5, 3.3), fh=R.uniform(3.0, 3.3), lo=lo)
    o.update(kw); return o


def town_house(seed, W, D, plan, lo=False, **kw):
    """plan: 自下而上的退台 [(层数, x0, x1, z0, z1)]，比例坐标 0..1"""
    k = Kit(seed); R = k.rng; o = opts(R, lo, **kw); y = 0
    for i, (fl, a, b, c, d) in enumerate(plan):
        x0, x1, z0, z1 = (a - .5) * W, (b - .5) * W, (c - .5) * D, (d - .5) * D
        if i:      # 上层体块让开下层女儿墙
            e = .27; lx0, lx1, lz0, lz1 = last; x0, x1, z0, z1 = max(x0, lx0 + e), min(x1, lx1 - e), max(z0, lz0 + e), min(z1, lz1 - e)
        last = (x0, x1, z0, z1); yy = volume(k, x0, x1, z0, z1, y, fl, o)
        nxt = plan[i + 1] if i + 1 < len(plan) else None
        if nxt:      # 露台：摆在上层体块之外最宽的一侧
            X0, X1, Z0, Z1 = (nxt[1] - .5) * W, (nxt[2] - .5) * W, (nxt[3] - .5) * D, (nxt[4] - .5) * D
            opt = [(x0, X0, z0, z1), (X1, x1, z0, z1), (x0, x1, Z1, z1)]; r = max(opt, key=lambda q: min(q[1] - q[0], q[3] - q[2]))
            if min(r[1] - r[0], r[3] - r[2]) > 1.8: roofstuff(k, r[0] + .3, r[1] - .3, r[2] + .3, r[3] - .3, yy, 1 if lo else 3, lo)
        else: roofstuff(k, x0 + .3, x1 - .3, z0 + .3, z1 - .3, yy, 2 if lo else 5, lo)
        y = yy - .04 if nxt else yy
        o = dict(o, par=(o["par"] + 1) % 4 if R.random() < .4 else o["par"], viga=False if R.random() < .5 else o["viga"])
    return k


def town_frame(seed):
    """停工的混凝土框架楼：底下两层砌好，上面露着柱子、砖墙与钢筋"""
    k = Kit(seed); R = k.rng; W, D, fh = 12.0, 9.0, 3.1; CON = (.46, .43, .39)
    o = opts(R, kinds=["open", "shut", "grille"], band=0, viga=False)
    volume(k, -W / 2, W / 2, -D / 2, D / 2, 0, 2, o, roof=False)
    for f in range(2, 5):
        y = f * fh; k.box((0, y + .1, 0), (W + .5, .24, D + .5), CON, STONE)
        if f == 4:
            for i in range(5):
                for j in range(4):
                    x, z = -W / 2 + .2 + i * (W - .4) / 4, -D / 2 + .2 + j * (D - .4) / 3; hh = R.uniform(.2, .8); k.box((x, y + .2 + hh / 2, z), (.32, hh, .32), CON, STONE, "y")
                    for a in (-.1, .1):
                        for b in (-.1, .1): k.strut((x + a, y + .2 + hh, z + b), (x + a * R.uniform(.6, 2), y + 1.2 + hh * R.uniform(.7, 1.2), z + b * 1.5), .012, (.22, .10, .05), METAL, 3)
            roofstuff(k, -W / 2 + .5, W / 2 - .5, -D / 2 + .5, D / 2 - .5, y + .22, 4); break
        for i in range(5):
            for j in range(4): k.box((-W / 2 + .2 + i * (W - .4) / 4, y + fh / 2 + .1, -D / 2 + .2 + j * (D - .4) / 3), (.32, fh, .32), CON, STONE, "yY")
        for i in range(4):      # 部分开间已砌红砖
            for sd in (0, 1, 2):
                if (i == 3 and sd) or R.random() < .45: continue
                a = [0, pi / 2, -pi / 2][sd]; L = W if sd == 0 else D; n = 4 if sd == 0 else 3; off = D / 2 - .2 if sd == 0 else W / 2 - .2; w = (L - .4) / n
                with k.push((math.sin(a) * off, 0, math.cos(a) * off), a):
                    x = -L / 2 + .2 + (i + .5) * w; h = fh - .25 if R.random() < .6 else R.uniform(.8, 1.8)
                    with k.push((x, 0, 0)):
                        k.wall(w - .32, y + .2, y + .2 + h, [(-.55, y + 1.05, .55, y + 2.3)] if h > 2.5 else [], (.26, .12, .075), SHEET, .16)
                        k.poly([(w / 2 - .16, y + .2, -.14), (-w / 2 + .16, y + .2, -.14), (-w / 2 + .16, y + .2 + h, -.14), (w / 2 - .16, y + .2 + h, -.14)], (.26, .12, .075), SHEET)
                        if h < 2.5: k.box((0, y + .2 + h, -.07), (w - .32, .02, .14), (.26, .12, .075), SHEET)
    return k


TILES = (.055, .30, .33)


def onion(k, at, r, col, n=20, m=TILE, tall=1.0, ribs=False):
    p = [(r * .93, 0), (r * 1.0, r * .12 * tall)]
    for i in range(1, 9): t = i / 8; a = t * pi / 2; p.append((r * math.cos(a) ** (.92) * (1.0 if i < 8 else 0), r * (.12 + 1.02 * math.sin(a) + .16 * t ** 5) * tall))
    p[-1] = (0, r * 1.32 * tall); k.lathe(p, n, col, m, at, sharp=1.2)
    y = at[1] + r * 1.30 * tall; g = (.62, .42, .13)
    k.lathe([(.05 * r + .03, 0), (.10 * r + .03, .10 * r), (.03, .2 * r), (.07 * r, .3 * r), (.02, .4 * r), (.02, .62 * r)], 6, g, METAL, (at[0], y, at[2]))
    with k.push((at[0], y + .78 * r, at[2])):      # 新月
        for i in range(8):
            a, b = [math.radians(-55 + 290 * j / 8 - 90 + 35) for j in (i, i + 1)]; q = .16 * r + .05
            k.strut((math.cos(a) * q, math.sin(a) * q, 0), (math.cos(b) * q, math.sin(b) * q, 0), .02 * r + .012, g, METAL, 3)


def drumwin(k, at, r, y0, y1, n, col, m, w=.5, frac=.72):
    """带拱窗的鼓座"""
    side = 2 * r * math.tan(pi / n)
    for i in range(n):
        a = 2 * pi * (i + .5) / n
        with k.push((at[0] + math.sin(a) * r, at[1], at[2] + math.cos(a) * r), a):
            h = y1 - y0; b = y0 + h * .14
            k.wall(side, y0, y1, [(-w / 2, b, w / 2, b + h * frac, True)], col, m, .2)
            k.poly([(-w / 2, b, -.18), (w / 2, b, -.18), (w / 2, b + h * frac, -.18), (-w / 2, b + h * frac, -.18)], GL, GLASS)


def corbel(k, at, r, y, h, n, grow, col, m=STONE):
    """层层外挑的蜂窝托座"""
    st = 4
    for s_ in range(st):
        r0, r1 = r + grow * s_ / st, r + grow * (s_ + 1) / st; yy = y + h * s_ / st
        k.lathe([(r0, yy), (r1, yy + h / st * .6), (r1, yy + h / st)], n, tuple(c * (.86 + .14 * (s_ % 2)) for c in col), m, at, a0=(s_ % 2) * pi / n, a1=(s_ % 2) * pi / n + 2 * pi, sharp=.05)


def minaret_round(k, at, H, r):
    """细长圆塔：八角基座、两层挑台、尖顶"""
    x, z = at[0], at[2]; S8 = dict(a0=pi / 8, a1=pi / 8 + 2 * pi)
    k.lathe([(r * 1.45, 0), (r * 1.45, H * .20), (r * 1.55, H * .205), (r * 1.55, H * .215), (r * 1.05, H * .27)], 8, STL, STONE, at, sharp=.05, **S8)
    y = H * .27
    for lv, (yt, rr) in enumerate(((H * .55, r), (H * .76, r * .88), (H * .88, r * .74))):
        k.lathe([(rr, y), (rr * .97, yt)], 16, STL, STONE, at)
        for q in range(3): k.lathe([(rr * 1.0 + .06, y + (yt - y) * (.25 + .25 * q)), (rr + .06, y + (yt - y) * (.25 + .25 * q) + .22)], 16, TILES, TILE, at)
        for i in range(4):
            a = pi / 4 + i * pi / 2 + lv * .5; yy = y + (yt - y) * .55
            with k.push((x + math.sin(a) * rr * .99, yy, z + math.cos(a) * rr * .99), a): k.poly([(-.14, 0, .02), (.14, 0, .02), (.14, .9, .02), (-.14, .9, .02)], GL, GLASS)
        if lv < 2:
            corbel(k, (x, 0, z), rr * .97, yt - 1.0, 1.0, 16, .75, STL); R0 = rr * .97 + .75
            k.lathe([(R0 + .08, yt), (R0 + .08, yt + .14), (0, yt + .14)], 16, STL, STONE, (x, 0, z), sharp=.05)
            for i in range(16):
                a, b = 2 * pi * i / 16, 2 * pi * (i + 1) / 16; p, q = (x + math.sin(a) * R0, 0, z + math.cos(a) * R0), (x + math.sin(b) * R0, 0, z + math.cos(b) * R0)
                k.box((p[0], yt + .62, p[2]), (.12, 1.0, .12), STL, STONE, "y", yaw=a)
                u = Vector(q) - Vector(p); k.box(((p[0] + q[0]) / 2, yt + .55, (p[2] + q[2]) / 2), (u.length, .7, .05), (.52, .46, .38), STONE, "y", yaw=(a + b) / 2)
            k.lathe([(R0 + .05, yt + 1.05), (R0 + .05, yt + 1.15), (R0 - .1, yt + 1.15)], 16, STL, STONE, (x, 0, z), sharp=.05)
        y = yt
    y = H * .88; k.lathe([(r * .95, y), (r * .95, y + .2), (r * .82, y + .25)], 16, STL, STONE, (x, 0, z), sharp=.05)
    k.lathe([(r * .86, y + .25), (r * .55, y + H * .055), (r * .18, y + H * .11), (0, y + H * .125)], 16, (.16, .19, .20), METAL, (x, 0, z))
    k.lathe([(.05, 0), (.14, .15), (.04, .35), (.1, .5), (.03, .7), (.02, 1.3)], 6, (.62, .42, .13), METAL, (x, y + H * .122, z))


def minaret_square(seed, H=26.0, w=5.0):
    """北非式方塔：收分塔身、盲拱花格、双联窗、城齿与小灯亭"""
    k = Kit(seed); y = 0
    for lv, (yt, ww) in enumerate(((H * .42, w), (H * .72, w * .985))):
        for i in range(4):
            with k.push((math.sin(i * pi / 2) * ww / 2, 0, math.cos(i * pi / 2) * ww / 2), i * pi / 2):
                hh = yt - y; ho = [(-ww * .17, y + hh * .55, ww * .17, y + hh * .86, True, .35)] if lv == 0 else [(-ww * .30, y + hh * .46, -ww * .05, y + hh * .84, True, .5), (ww * .05, y + hh * .46, ww * .30, y + hh * .84, True, .5)]
                k.wall(ww, y, yt, ho, W0, WALL, .35)
                for h in ho:
                    k.poly([(h[0], h[1], -.33), (h[2], h[1], -.33), (h[2], h[3], -.33), (h[0], h[3], -.33)], (.03, .03, .03), GLASS)
                    k.box(((h[0] + h[2]) / 2, h[1] - .08, .06), (h[2] - h[0] + .3, .16, .24), STL, STONE, "z")
                if lv == 0:      # 菱形花格
                    a0, b0 = y + hh * .16, y + hh * .48; nx, ny = 4, 4; cw, ch = ww * .7 / nx, (b0 - a0) / ny
                    k.poly([(-ww * .36, a0 - .1, .015), (ww * .36, a0 - .1, .015), (ww * .36, b0 + .1, .015), (-ww * .36, b0 + .1, .015)], TILES, TILE)
                    for i_ in range(nx):
                        for j in range(ny):
                            cx, cy = -ww * .35 + (i_ + .5) * cw, a0 + (j + .5) * ch
                            for sx in (-1, 1): k.beam((cx - sx * cw / 2, cy - ch / 2, .06), (cx + sx * cw / 2, cy + ch / 2, .06), .1, .1, STL, STONE)
                    for sx in (-1, 1): k.box((sx * ww * .37, (a0 + b0) / 2, .05), (.16, b0 - a0 + .4, .12), STL, STONE, "z")
                    for yy in (a0 - .15, b0 + .15): k.box((0, yy, .05), (ww * .78, .16, .12), STL, STONE, "z")
                else: k.box((0, y + hh * .90, .03), (ww + .02, hh * .06, .06), TILES, TILE, "z")
                for sx in (-1, 1): k.box((sx * (ww / 2 - .22), (y + yt) / 2, .04), (.44, hh, .08), STL, STONE, "zyY")
        k.box((0, yt + .1, 0), (ww + .5, .3, ww + .5), STL, STONE); k.box((0, yt - .18, 0), (ww + .26, .24, ww + .26), ST, STONE); y = yt + .2
    parapet(k, -w / 2 - .1, w / 2 + .1, -w / 2 - .1, w / 2 + .1, y, 1.5, 1)
    ww = w * .52; yt = H * .93
    for i in range(4):
        with k.push((math.sin(i * pi / 2) * ww / 2, 0, math.cos(i * pi / 2) * ww / 2), i * pi / 2):
            k.wall(ww, y, yt, [(-ww * .24, y + 1.2, ww * .24, yt - .9, True, .3)], W0, WALL)
            k.poly([(-ww * .24, y + 1.2, -.28), (ww * .24, y + 1.2, -.28), (ww * .24, yt - .9, -.28), (-ww * .24, yt - .9, -.28)], (.03, .03, .03), GLASS)
            k.box((0, yt - .35, .02), (ww + .04, .4, .05), TILES, TILE, "z")
    k.box((0, yt + .08, 0), (ww + .4, .2, ww + .4), STL, STONE); parapet(k, -ww / 2, ww / 2, -ww / 2, ww / 2, yt + .15, .8, 1)
    onion(k, (0, yt + .2, 0), ww * .40, TILES, 16)
    return k


def mosque(seed):
    k = Kit(seed); W, D, h = 24.0, 20.0, 7.5
    for a, l, off in ((0, W, D / 2), (pi / 2, D, W / 2), (-pi / 2, D, W / 2), (pi, W, D / 2)):
        with k.push((math.sin(a) * off, 0, math.cos(a) * off), a):
            n = int(l / 3.0); ho = [((i + .5) * l / n - l / 2 - .65, 2.6, (i + .5) * l / n - l / 2 + .65, 5.7, True, .4) for i in range(n)] if a != pi else []
            k.wall(l, 0, h, ho, W0, WALL)
            for q in ho:
                k.pane(q[0], q[1], q[2], q[3], -.36, GL, STL, 2, 4, .08, False); c = (q[0] + q[2]) / 2
                for t in range(7):
                    b0, b1 = pi * t / 7, pi * (t + 1) / 7; r = .8
                    k.beam((c + math.cos(b0) * r, 5.05 + math.sin(b0) * r, .05), (c + math.cos(b1) * r, 5.05 + math.sin(b1) * r, .05), .12, .2, STL if t % 2 else (.44, .22, .15), STONE)
            for i in range(n + 1): k.box((i * l / n - l / 2, h / 2, .1), (.5, h, .22), STL, STONE, "zyY")
            k.box((0, 6.35, .06), (l, .5, .1), TILES, TILE, "z")
    k.box((0, h + .1, 0), (W + .7, .3, D + .7), STL, STONE); parapet(k, -W / 2, W / 2, -D / 2, D / 2, h + .2, 1.3, 1)
    # 主穹顶：方座、八角过渡、鼓座
    k.box((0, h + 1.4, -1), (13, 2.8, 13), W0, WALL, "y"); k.box((0, h + 2.9, -1), (13.5, .3, 13.5), STL, STONE); parapet(k, -6.6, 6.6, -7.6, 5.6, h + 3.0, .8, 1)
    drumwin(k, (0, 0, -1), 5.5, h + 3.0, h + 6.2, 16, STL, STONE, .8)
    k.lathe([(5.62, h + 6.2), (6.0, h + 6.4), (6.0, h + 6.65), (5.4, h + 6.7)], 32, STL, STONE, (0, 0, -1), sharp=.05); k.lathe([(5.72, h + 5.75), (5.72, h + 6.1)], 16, TILES, TILE, (0, 0, -1), sharp=.05)
    onion(k, (0, h + 6.65, -1), 5.4, TILES, 32)
    for sx in (-1, 1):
        for sz in (-1, 1):
            p = (sx * 9.2, 0, sz * 7.0 + (0 if sz > 0 else 0)); k.box((p[0], h + .6, p[2]), (4.2, 1.2, 4.2), W0, WALL, "y")
            drumwin(k, p, 1.8, h + 1.2, h + 2.8, 8, STL, STONE, .5); k.lathe([(1.95, h + 2.8), (2.15, h + 2.9), (2.15, h + 3.05), (1.8, h + 3.1)], 16, STL, STONE, p, sharp=.05); onion(k, (p[0], h + 3.05, p[2]), 1.85, TILES, 16)
    minaret_round(k, (-W / 2 - 2.6, 0, D / 2 - 1.5), 34.0, 1.7)
    return k


def small_dome(seed):
    """带圆顶的陵墓/浴室：矮方体、鼓座、灰泥穹顶"""
    k = Kit(seed); o = opts(k.rng, kinds=["arch", "vent"], par=1, viga=False, band=0, fh=3.4)
    y = volume(k, -5, 5, -5, 5, 0, 2, o); drumwin(k, (0, 0, 0), 3.4, y, y + 2.0, 12, W0, WALL, .55); k.lathe([(3.55, 0), (3.75, .12), (3.75, .3), (3.35, .35)], 24, STL, STONE, (0, y + 2, 0), sharp=.05)
    onion(k, (0, y + 2.3, 0), 3.35, (.66, .57, .45), 24, STONE, .92); return k


def kasbah(seed):
    """山顶要塞：收分城墙、角楼、内城"""
    k = Kit(seed); k.merlon = 1.5
    def tower(x, z, w, h):
        b = w * 1.18; q = [(-1, 1), (1, 1), (1, -1), (-1, -1)]
        with k.push((x, 0, z)):
            for i in range(4):
                (a, c), (d, e) = q[i], q[(i + 1) % 4]
                k.poly([(a * b / 2, 0, c * b / 2), (d * b / 2, 0, e * b / 2), (d * w / 2, h, e * w / 2), (a * w / 2, h, c * w / 2)], W0, WALL)
                with k.push((math.sin(i * pi / 2) * w * .52, h * .72, math.cos(i * pi / 2) * w * .52), i * pi / 2):
                    for sx in (-.22, .22): k.poly([(sx * w - .22, 0, .02), (sx * w + .22, 0, .02), (sx * w + .22, 1.3, .02), (sx * w - .22, 1.3, .02)], (.03, .03, .03), GLASS)
                    k.box((0, h * .12, 0), (w * .9, .3, .2), ST, STONE, "z")
            k.box((0, h + .1, 0), (w + .5, .3, w + .5), STL, STONE); parapet(k, -w / 2, w / 2, -w / 2, w / 2, h + .2, 1.4, 1)
    def curtain(a, b, h, t=1.6):
        a, b = Vector((a[0], 0, a[1])), Vector((b[0], 0, b[1])); L = (b - a).length; c = (a + b) / 2; yaw = math.atan2(-(b - a).z, (b - a).x)
        with k.push(tuple(c), yaw): k.box((0, h / 2, 0), (L, h, t), W0, WALL, "y"); parapet(k, -L / 2, L / 2, -t / 2, t / 2, h, 1.2, 1, "Zz")
    P = [(-26, 10), (-9, 14), (9, 14), (26, 8), (24, -12), (-22, -12)]
    for i, p in enumerate(P): tower(p[0], p[1], 6.0 + (i % 2) * 1.2, 11 + (i * 5) % 4); curtain(p, P[(i + 1) % 6], 7.5)
    o = opts(k.rng, kinds=["arch", "vent"], par=1, viga=True, band=0, lo=True); volume(k, -12, 4, -8, 3, 0, 4, o); volume(k, 4, 13, -7, 4, 0, 5, dict(o, kinds=["vent"])); volume(k, -7, 0, -7, 0, 12.4, 2, o); tower(-14, -5, 6.5, 19)
    onion(k, (8.5, 16.0, -1.5), 2.6, (.66, .57, .45), 16, STONE); return k


def radio_mast(seed, H=34.0):
    k = Kit(seed); n = 9; w0, w1 = 3.0, .7
    for i in range(n):
        y0, y1 = H * i / n, H * (i + 1) / n; a, b = w0 + (w1 - w0) * i / n, w0 + (w1 - w0) * (i + 1) / n; c = (.50, .09, .06) if i % 2 else (.62, .62, .60); q = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        for j in range(4):
            p, r = q[j], q[(j + 1) % 4]; k.strut((p[0] * a / 2, y0, p[1] * a / 2), (p[0] * b / 2, y1, p[1] * b / 2), .07, c, METAL)
            k.strut((p[0] * a / 2, y0, p[1] * a / 2), (r[0] * b / 2, y1, r[1] * b / 2), .035, c, METAL, 3); k.strut((r[0] * a / 2, y0, r[1] * a / 2), (p[0] * b / 2, y1, p[1] * b / 2), .035, c, METAL, 3); k.strut((p[0] * b / 2, y1, p[1] * b / 2), (r[0] * b / 2, y1, r[1] * b / 2), .035, c, METAL, 3)
    k.strut((0, H, 0), (0, H + 5, 0), .05, (.6, .6, .58), METAL)
    for y, a in ((H * .8, .4), (H * .86, 2.4), (H * .72, 4.2)):
        with k.push((math.sin(a) * .9, y, math.cos(a) * .9), a, ):
            with k.push(rot=Matrix.Rotation(pi / 2, 3, "X")): k.lathe([(0, .0), (.6, .1), (.75, .35), (0, .4)], 12, (.6, .6, .58), METAL)
    return k


def palm(seed):
    k = Kit(seed); R = k.rng; h = 8.5; lean = R.uniform(-.09, .09, 2); q = Vector((0, 0, 0)); n = 7
    for i in range(n):
        t = (i + 1) / n; p = Vector((lean[0] * h * t * t, h * t, lean[1] * h * t * t)); r = .24 - .09 * t
        d = p - q
        with k.push(q, rot=d.to_track_quat("Y", "Z").to_matrix()): k.lathe([(r * .92, 0), (r * 1.12, d.length)], 7, (.32, .25, .17) if i % 2 else (.27, .20, .14), PAINT)
        q = p
    for j in range(17):
        yaw = 2 * pi * j / 17 + R.uniform(-.2, .2); ang = R.uniform(-.2, 1.0) if j % 2 else R.uniform(-.8, .1); L = R.uniform(2.3, 3.0); g = R.uniform(.8, 1.25); c = (.13 * g, .18 * g, .055 * g) if j != 5 else (.32, .24, .11)
        with k.push(q, yaw):
            p = Vector((0, 0, 0)); sg = 8
            for i in range(sg):
                nx = p + Vector((0, math.sin(ang), math.cos(ang))) * (L / sg); ang -= .14 + .05 * i
                t0, t1 = i / sg, (i + 1) / sg; wd = lambda t: .10 + .55 * math.sin(pi * min(1, t * .92 + .06)) ** .8
                for sx in (-1, 1):      # 每段一排细叶
                    for u in (0.0, .34, .67):
                        t = t0 + (t1 - t0) * u; a = p.lerp(nx, u); b = p.lerp(nx, u + .15); w = wd(t); tip = a + Vector((sx * w, -w * .42, .25 + .15 * t)); tri = [a, b, tip] if sx < 0 else [b, a, tip]
                        k.poly(tri, c, PAINT); k.poly(tri[::-1], tuple(x * .75 for x in c), PAINT)
                p = nx
    return k


def town():
    H = town_house
    yield "town_a", H(11, 12, 9, [(3, 0, 1, 0, 1), (1, 0, .55, 0, .8)], kinds=["open", "shut", "balc"], par=0, viga=True)
    yield "town_b", H(23, 9.5, 9, [(4, 0, 1, 0, 1), (1, .35, 1, 0, .7)], kinds=["mash", "shut", "open", "grille"], par=1)
    yield "town_c", H(35, 14, 10, [(2, 0, 1, 0, 1), (1, .3, 1, 0, 1), (1, .3, .7, 0, .7)], kinds=["arch", "vent", "arch", "open"], par=3, viga=True)
    yield "town_d", H(47, 11, 10, [(5, 0, 1, 0, 1)], kinds=["balc", "balc", "open", "shut"], par=2, band=2, viga=False)
    yield "town_e", H(59, 13, 9, [(3, 0, 1, 0, 1), (1, .1, .9, 0, .75)], kinds=["log", "arch", "open"], par=2, viga=False)
    yield "town_f", H(61, 8, 8, [(3, 0, 1, 0, 1), (2, 0, .62, 0, .8)], kinds=["grille", "open", "mash"], par=3)
    yield "town_g", town_frame(5)
    yield "town_lo0", H(71, 11, 9, [(3, 0, 1, 0, 1), (1, .4, 1, 0, .8)], True, kinds=["open", "vent", "shut"], par=0, vis=0)
    yield "town_lo1", H(73, 9, 9, [(2, 0, 1, 0, 1), (1, 0, .6, 0, 1)], True, kinds=["arch", "vent"], par=1, vis=0)
    yield "town_lo2", H(79, 13, 9, [(2, 0, 1, 0, 1), (1, .25, .8, 0, .8)], True, kinds=["open", "shut", "grille"], par=3, viga=True, vis=0)
    yield "town_lo3", H(83, 8, 8, [(4, 0, 1, 0, 1)], True, kinds=["shut", "vent", "open"], par=0, vis=0)
    yield "town_mosque", mosque(3)
    yield "town_minaret", minaret_square(4)
    yield "town_dome", small_dome(9)
    yield "town_kasbah", kasbah(6)
    yield "town_mast", radio_mast(8)
    yield "town_palm0", palm(1)
    yield "town_palm1", palm(2)


# ───────────────────────── 港口 ─────────────────────────

BRK = (1.0, 1.0, 1.0); CONC = (.40, .41, .40); CONL = (.50, .51, .50); STEEL_ = (.20, .23, .25); GLP = (.055, .075, .085); FRAME = (.24, .27, .27); DOORC = [(.10, .22, .22), (.30, .10, .06), (.16, .20, .24), (.34, .30, .12)]
BOXC = [(.075, .17, .29), (.38, .105, .065), (.08, .26, .26), (.34, .36, .37), (.55, .21, .05), (.10, .22, .13), (.46, .48, .47), (.46, .33, .07)]
WHITE = (.55, .57, .56); YEL = (.60, .42, .06)


def facade4(k, W, D, y0, y1, fn, col, m, **kw):
    """四面墙；fn(边, 墙长) -> (洞列表, 装饰回调)"""
    for a, l, off, sd in ((0, W, D / 2, "Z"), (pi / 2, D, W / 2, "X"), (-pi / 2, D, W / 2, "x"), (pi, W, D / 2, "z")):
        with k.push((math.sin(a) * off, 0, math.cos(a) * off), a):
            ho, cb = fn(sd, l); k.wall(l, y0, y1, ho, col, m, **kw)
            if cb: cb()


def gable(k, W, D, y, rise, col, m, over=.4, vents=True):
    """沿 x 方向屋脊的双坡屋面，带采光带与气楼"""
    hw, hd = W / 2 + over, D / 2 + over; t = .14
    for s_ in (1, -1):
        q = [(-hw * s_, y, hd * s_), (hw * s_, y, hd * s_), (hw * s_, y + rise, 0), (-hw * s_, y + rise, 0)]; k.poly(q, col, m)
        k.poly([(hw * s_, y - t, hd * s_), (hw * s_, y, hd * s_), (-hw * s_, y, hd * s_), (-hw * s_, y - t, hd * s_)], STEEL_, METAL)
        n = max(2, int(W / 8))
        for i in range(n):
            x = (i + .5) * W / n - W / 2; f = lambda t_, o=.05: (y + rise * t_ + o, hd * (1 - t_) * s_)
            a, b = f(.25), f(.75); p = [(x - .5 * s_, a[0], a[1]), (x + .5 * s_, a[0], a[1]), (x + .5 * s_, b[0], b[1]), (x - .5 * s_, b[0], b[1])]; k.poly(p, (.30, .34, .35), PAINT)
    for sx in (-1, 1):
        x = sx * W / 2; q = [(x, y, D / 2), (x, y + rise * D / 2 / hd, 0), (x, y, -D / 2)]; k.poly(q[::-1] if sx > 0 else q, col, m)
        for s_ in (1, -1): k.beam((sx * hw, y - .02, hd * s_), (sx * hw, y + rise, 0), .08, .24, STEEL_, METAL)
    if vents:
        k.box((0, y + rise + .25, 0), (W * .72, .7, 1.5), col, m, "yY")
        for s_ in (1, -1):
            k.poly([(-W * .37 * s_, y + rise + .55, 1.0 * s_), (W * .37 * s_, y + rise + .55, 1.0 * s_), (W * .37 * s_, y + rise + .95, 0), (-W * .37 * s_, y + rise + .95, 0)], col, m)
            for i in range(3): k.box((0, y + rise + .1 + i * .18, .77 * s_), (W * .7, .06, .06), STEEL_, METAL)


def warehouse(seed, W=36.0, D=18.0, H=8.0, doors=4):
    """波纹板仓库：高窗带、卷帘门、雨棚、落水管"""
    k = Kit(seed); R = k.rng
    def fn(sd, l):
        ho, dr = [], []
        if sd != "z":
            n = int(l / 4)
            for i in range(n):
                x = (i + .5) * l / n - l / 2; ho.append((x - 1.5, H - 2.3, x + 1.5, H - 1.0, False, .16))
            if sd == "Z":
                for i in range(doors): x = (i + .5) * l / doors - l / 2; dr.append(x)
        def cb():
            for h in ho: k.pane(h[0], h[1], h[2], h[3], -.12, GLP, FRAME, 4, 1, .07)
            for x in dr:
                c = DOORC[R.integers(4)]
                k.poly([(x - 1.9, .0, .03), (x + 1.9, .0, .03), (x + 1.9, 4.4, .03), (x - 1.9, 4.4, .03)], c, PAINT)
                for i in range(9): k.box((x, .3 + i * .5, .05), (3.8, .05, .05), tuple(v * .7 for v in c), PAINT, "z")
                for sx in (-1, 1): k.box((x + sx * 2.05, 2.3, .08), (.28, 4.6, .2), STEEL_, METAL, "z")
                k.box((x, 4.75, .5), (4.8, .16, 1.1), STEEL_, METAL, "z"); k.strut((x - 2.2, 5.5, .02), (x - 2.2, 4.8, 1.0), .03, STEEL_, METAL, 3); k.strut((x + 2.2, 5.5, .02), (x + 2.2, 4.8, 1.0), .03, STEEL_, METAL, 3)
            if sd != "z":
                k.box((0, .5, .05), (l + .1, 1.0, .12), CONC, STONE, "z")
                n = int(l / 9)
                for i in range(n + 1): k.strut((i * (l - .6) / n - l / 2 + .3, 0, .14), (i * (l - .6) / n - l / 2 + .3, H, .14), .08, STEEL_, METAL, 5)
        return ho, cb
    facade4(k, W, D, 0, H, fn, W0, WALL2); gable(k, W, D, H, D * .17, W0, WALL2)
    for i in range(3):
        x = R.uniform(-W * .4, W * .4); z = D * .28; y = H + D * .17 * (1 - z / (D / 2 + .4)); k.cyl((x, y - .3, z), .28, 1.2, (.42, .43, .42), METAL, 10); k.lathe([(.5, 1.0), (.1, 1.4), (0, 1.42)], 10, (.38, .39, .38), METAL, (x, y - .3, z))
    return k


def sawtooth(seed, W=36.0, D=22.0, H=7.0):
    """锯齿屋顶的砖厂房"""
    k = Kit(seed); n = 6; w = W / n
    def fn(sd, l):
        m_ = int(l / 4.0); ho = [((i + .5) * l / m_ - l / 2 - 1.25, 2.2, (i + .5) * l / m_ - l / 2 + 1.25, 5.6, .25) for i in range(m_)] if sd != "z" else []
        def cb():
            for h in ho:
                k.pane(h[0], h[1], h[2], h[3], -.2, GLP, FRAME, 4, 5, .06); k.box(((h[0] + h[2]) / 2, h[1] - .08, .06), (2.8, .16, .2), CONL, STONE, "z")
            for i in range(m_ + 1): k.box((i * l / m_ - l / 2, H / 2, .1), (.6, H, .24), BRK, WALL, "zyY")
            k.box((0, H - .35, .1), (l + .2, .5, .26), CONC, STONE, "z"); k.box((0, .5, .08), (l + .1, 1.0, .2), CONC, STONE, "z")
        return ho, cb
    facade4(k, W, D, 0, H, fn, BRK, WALL)
    for i in range(n):
        x0, x1 = -W / 2 + i * w, -W / 2 + (i + 1) * w; h = 3.0
        k.poly([(x0, H, D / 2 + .2), (x1, H, D / 2 + .2), (x1, H + h, D / 2 + .2)], BRK, WALL); k.poly([(x0, H, -D / 2), (x1, H + h, -D / 2), (x1, H, -D / 2)], BRK, WALL)
        k.poly([(x0, H, D / 2 + .3), (x1, H + h, D / 2 + .3), (x1, H + h, -D / 2 - .2), (x0, H, -D / 2 - .2)], (.55, .58, .60), SHEET)
        k.beam((x0, H + .05, D / 2 + .3), (x1, H + h + .05, D / 2 + .3), .22, .2, CONC, STONE)
        with k.push((x1, 0, 0), pi / 2): k.wall(D, H, H + h, [(-D / 2 + .5, H + .5, D / 2 - .5, H + h - .3, False, .12)], CONC, STONE); k.pane(-D / 2 + .5, H + .5, D / 2 - .5, H + h - .3, -.1, GLP, FRAME, 14, 3, .07)
    for i in (1, 3): k.cyl((-W / 2 + i * w + 2.0, H, -D * .2), .45, 5.5, (.33, .34, .33), METAL, 12); k.lathe([(.7, 0), (.1, .5), (0, .5)], 12, (.3, .3, .3), METAL, (-W / 2 + i * w + 2.0, H + 5.6, -D * .2))
    return k


def millwin(k, x, y, w, h, nx, ny):
    k.pane(x - w / 2, y, x + w / 2, y + h, -.22, GLP, FRAME, nx, ny, .06); k.box((x, y - .07, .05), (w + .24, .14, .2), CONL, STONE, "z")


def mill(seed, W=22.0, D=14.0, fl=5, bay=3.4, tank=True):
    """多层砖砌仓储楼：扶壁柱、弧拱大窗、檐口线脚、屋顶水塔、消防梯"""
    k = Kit(seed); R = k.rng; fh = 3.7; H = fl * fh + .6
    def fn(sd, l):
        n = max(2, int(l / bay)); ho = [((i + .5) * l / n - l / 2 - 1.0, .9 + f * fh, (i + .5) * l / n - l / 2 + 1.0, 3.25 + f * fh, .28) for i in range(n) for f in range(1, fl) if R.random() > .06] if sd != "z" else []
        def cb():
            for h in ho: millwin(k, (h[0] + h[2]) / 2, h[1], 2.0, 2.35, 3, 4)
            for i in range(n + 1): k.box((min(max(i * l / n - l / 2, -l / 2 + .3), l / 2 - .3), H / 2, .1), (.6, H, .22), BRK, WALL, "zyY")
            for yy, hh, zz in ((H - .25, .3, .34), (H - .6, .2, .26), (fh - .1, .25, .2)): k.box((0, yy, zz / 2), (l + zz, hh, zz), CONL if yy > fh else CONC, STONE, "z")
            m_ = int(l / .7)
            if sd != "z":
                for i in range(m_): k.box(((i + .5) * l / m_ - l / 2, H - .85, .12), (.26, .3, .24), BRK, WALL, "zY")
            if sd == "Z":      # 消防梯
                x = -l / 2 + l / n * 1.5
                for f in range(1, fl):
                    y = .7 + f * fh; k.box((x, y, .65), (3.0, .06, 1.1), IRON, METAL, "z")
                    for u in (.5, 1.0): k.strut((x - 1.5, y + u, 1.2), (x + 1.5, y + u, 1.2), .02, IRON, METAL, 3)
                    for i in range(7): k.strut((x - 1.5 + i * .5, y, 1.2), (x - 1.5 + i * .5, y + 1.0, 1.2), .015, IRON, METAL, 3)
                    if f < fl - 1:
                        for zz in (.6, 1.1): k.beam((x - 1.2, y, zz), (x + 1.2, y + fh, zz), .05, .16, IRON, METAL)
                        for i in range(9): k.box((x - 1.2 + (i + .5) * 2.4 / 9, y + (i + .5) * fh / 9, .85), (.26, .04, .5), IRON, METAL)
        return ho, cb
    facade4(k, W, D, 0, H, fn, BRK, WALL)
    k.box((0, H + .35, 0), (W, .7, D), BRK, WALL, "y"); k.box((0, H + .75, 0), (W + .3, .14, D + .3), CONL, STONE)
    k.box((W * .28, H + 2.2, -D * .1), (4.2, 3.0, 4.6), BRK, WALL, "y"); k.box((W * .28, H + 3.75, -D * .1), (4.6, .2, 5.0), CONL, STONE)
    if tank:      # 木桶水塔
        x, z = -W * .24, 0; q = [(-1.3, -1.3), (1.3, -1.3), (1.3, 1.3), (-1.3, 1.3)]
        for i in range(4):
            a, b = q[i], q[(i + 1) % 4]; k.strut((x + a[0] * 1.15, H + .8, z + a[1] * 1.15), (x + a[0], H + 4.6, z + a[1]), .09, IRON, METAL)
            k.strut((x + a[0] * 1.15, H + .9, z + a[1] * 1.15), (x + b[0], H + 4.5, z + b[1]), .03, IRON, METAL, 3); k.strut((x + b[0] * 1.15, H + .9, z + b[1] * 1.15), (x + a[0], H + 4.5, z + a[1]), .03, IRON, METAL, 3); k.strut((x + a[0] * 1.08, H + 2.7, z + a[1] * 1.08), (x + b[0] * 1.08, H + 2.7, z + b[1] * 1.08), .05, IRON, METAL, 3)
        k.box((x, H + 4.65, z), (3.4, .16, 3.4), (.2, .15, .1), PAINT); k.lathe([(1.75, 0), (1.62, 3.4)], 18, (.21, .155, .11), PAINT, (x, H + 4.7, z)); k.lathe([(1.95, 3.35), (.9, 4.3), (0, 4.75)], 18, (.17, .18, .18), METAL, (x, H + 4.7, z), sharp=.5)
        for i in range(4): k.lathe([(1.76 - i * .035, .25 + i * .9), (1.76 - i * .035, .35 + i * .9)], 18, IRON, METAL, (x, H + 4.7, z))
    roofstuff_port(k, -W / 2 + 1, W / 2 - 1, -D / 2 + 1, D / 2 - 1, H + .7, 3, [(W * .28, -D * .1, 3.4), (-W * .24, 0, 2.6)]); return k


def roofstuff_port(k, x0, x1, z0, z1, y, n, used):
    R = k.rng; used = list(used)
    for i in range(n * 6):
        if n <= 0: break
        x, z = R.uniform(x0 + .8, x1 - .8), R.uniform(z0 + .8, z1 - .8)
        if any(math.hypot(x - a, z - b) < c + 1.0 for a, b, c in used): continue
        used.append((x, z, 1.1)); n -= 1; t = R.integers(4)
        if t == 0:
            k.box((x, y + .7, z), (2.0, 1.3, 1.3), (.44, .45, .44), METAL); k.cyl((x, y + 1.35, z), .42, .18, (.12, .12, .12), METAL, 10)
            for u in (-.7, .7): k.box((x + u, y + .06, z), (.1, .12, 1.4), IRON, METAL)
        elif t == 1:
            k.cyl((x, y, z), .3, 1.5, (.42, .43, .42), METAL, 10); k.lathe([(.55, 1.4), (.1, 1.85), (0, 1.86)], 10, (.38, .39, .38), METAL, (x, y, z))
        elif t == 2:
            k.strut((x, y, z), (x, y + 4.5, z), .04, IRON, METAL)
            for u in range(4): k.strut((x - .6 + u * .1, y + 4.2 - u * .25, z), (x + .6 - u * .1, y + 4.2 - u * .25, z), .015, IRON, METAL, 3)
        else:
            k.box((x, y + .25, z), (1.6, .5, 1.6), CONC, STONE, "y"); k.lathe([(1.0, 0), (0, .5)], 4, GLP, GLASS, (x, y + .5, z), a0=pi / 4, a1=pi / 4 + 2 * pi, sharp=0)


def office(seed, W=20.0, D=12.0, fl=7):
    """混凝土办公楼：横向带窗、遮阳板、出挑楼梯间、天线"""
    k = Kit(seed); R = k.rng; fh = 3.4; H = fl * fh
    def fn(sd, l):
        ho = [(-l / 2 + .6, f * fh + 1.0, l / 2 - .6, f * fh + 2.7, False, .3) for f in range(1, fl)] if sd != "z" else []
        def cb():
            for h in ho:
                n = max(2, int((h[2] - h[0]) / 1.5)); w = (h[2] - h[0]) / n
                for i in range(n): k.poly([(h[0] + i * w, h[1], -.28), (h[0] + (i + 1) * w, h[1], -.28), (h[0] + (i + 1) * w, h[3], -.28), (h[0] + i * w, h[3], -.28)], GLP, GLASS)
                for i in range(1, n): k.box((h[0] + i * w, (h[1] + h[3]) / 2, -.2), (.09 if i % 3 else .3, h[3] - h[1], .16 if i % 3 else .4), FRAME if i % 3 else CONL, PAINT if i % 3 else STONE, "zyY")
                k.box((0, h[3] + .12, .3), (l, .1, .6), CONL, STONE, "z"); k.box((0, h[1] - .05, .05), (l, .1, .16), CONL, STONE, "z")
        return ho, cb
    facade4(k, W, D, 0, H, fn, CONL, STONE)
    parapet(k, -W / 2, W / 2, -D / 2, D / 2, H, .0, 0, "") ; k.box((0, H + .4, 0), (W + .2, .8, D + .2), CONL, STONE, "y"); k.box((0, H + .84, 0), (W + .5, .12, D + .5), CONC, STONE)
    k.box((W / 2 - 3.2, H + 2.4, -1.5), (5.5, 3.4, 6), CONL, STONE, "y"); k.box((W / 2 - 3.2, H + 4.2, -1.5), (6.0, .25, 6.5), CONC, STONE)
    k.truss((W / 2 - 3.2, H + 4.3, -1.5), (W / 2 - 3.2, H + 15, -1.5), .7, .7, 9, .04, (.5, .12, .08), METAL)
    for y in (H + 9, H + 12): k.box((W / 2 - 3.2, y, -1.0), (1.5, .9, .2), WHITE, PAINT)
    roofstuff_port(k, -W / 2 + 1, W / 2 - 6.5, -D / 2 + 1, D / 2 - 1, H + .85, 5, []); return k


def silos(seed, n=6, r=3.9, H=27.0):
    """筒仓群：双排筒体、仓顶廊道、提升塔、斜皮带廊"""
    k = Kit(seed)
    for i in range(n):
        for j in (-1, 1):
            p = ((i - (n - 1) / 2) * r * 2.02, 0, j * r * 1.01); k.lathe([(r, 0), (r, H)], 20 if j > 0 else 12, CONL, STONE, p)
            if j > 0:
                for q in range(1, 5): k.lathe([(r + .05, H * q / 5), (r + .05, H * q / 5 + .18)], 20, CONC, STONE, p)
    W = n * r * 2.02; k.box((0, H + .3, 0), (W + .6, .6, r * 4.1), CONC, STONE)
    def rail(x0, x1, z, y):
        for u in (.55, 1.1): k.strut((x0, y + u, z), (x1, y + u, z), .035, YEL, METAL, 3)
        for i in range(int((x1 - x0) / 2) + 1): x = x0 + i * 2; k.strut((x, y, z), (x, y + 1.1, z), .03, YEL, METAL, 3)
    rail(-W / 2, W / 2, r * 2.0, H + .6)
    with k.push((0, H + .6, 0)):
        def fn(sd, l):
            m_ = int(l / 2.6); ho = [((i + .5) * l / m_ - l / 2 - .7, 1.3, (i + .5) * l / m_ - l / 2 + .7, 2.5, False, .15) for i in range(m_)] if sd != "z" else []
            return ho, lambda: [k.pane(h[0], h[1], h[2], h[3], -.12, GLP, FRAME, 2, 2, .06) for h in ho]
        facade4(k, W * .94, 5.0, 0, 3.6, fn, (.75, .8, .82), SHEET); gable(k, W * .94, 5.0, 3.6, 1.0, (.6, .64, .66), SHEET, .25, False)
    x = W / 2 + 3.2; HT = H + 11      # 提升塔
    with k.push((x, 0, 0)):
        def fn2(sd, l):
            ho = [(c - .7, y, c + .7, y + 1.8, False, .2) for y in np.arange(5, HT - 4, 5.2) for c in (-l * .22, l * .22)] if sd != "z" else []
            return ho, lambda: [k.pane(h[0], h[1], h[2], h[3], -.15, GLP, FRAME, 2, 3, .06) for h in ho]
        facade4(k, 6.4, 8.0, 0, HT, fn2, CONL, STONE); k.box((0, HT + .2, 0), (6.9, .5, 8.5), CONC, STONE); k.box((0, HT + 1.6, 0), (3.4, 2.4, 4), (.7, .75, .78), SHEET, "y")
        k.truss((0, HT + 2.8, 0), (0, HT + 10, 0), .5, .5, 6, .035, (.5, .12, .08), METAL); k.lathe([(.2, 0), (.2, .4), (0, .45)], 8, (1.0, .12, .06), LAMP, (0, HT + 10, 0))
    a, b = Vector((-W / 2 + 2, H + 3.2, 2.2)), Vector((-W / 2 - 34, 7, 16))      # 皮带廊
    k.beam(a, b, 2.4, 2.4, (.62, .67, .70), SHEET)
    for t in (.3, .62, .92):
        p = a.lerp(b, t)
        for s_ in (-1.4, 1.4): k.strut((p.x + s_, 0, p.z), (p.x + s_ * .5, p.y - 1.2, p.z), .16, STEEL_, METAL)
        for u in range(int(p.y / 4)): k.strut((p.x - 1.3, u * 4, p.z), (p.x + 1.3, u * 4 + 4, p.z), .06, STEEL_, METAL, 3); k.strut((p.x + 1.3, u * 4, p.z), (p.x - 1.3, u * 4 + 4, p.z), .06, STEEL_, METAL, 3)
    return k


def chimney(seed, H=42.0):
    k = Kit(seed); k.box((0, 2, 0), (6.2, 4, 6.2), BRK, WALL, "y"); k.box((0, 4.1, 0), (6.6, .3, 6.6), CONC, STONE)
    R = lambda y: 2.5 - 1.15 * y / H
    cuts = [4.2, 14, 24, 32, 34.2, 36.4, 38.6, 40.8, H]
    for i in range(len(cuts) - 1):
        a, b = cuts[i], cuts[i + 1]; top = a >= 32; c = ((.50, .09, .06) if i % 2 else (.60, .60, .58)) if top else BRK
        k.lathe([(R(a), a), (R(b), b)], 20, c, PAINT if top else WALL)
        k.lathe([(R(b) + .07, b - .16), (R(b) + .07, b + .06)], 20, IRON, METAL)
    k.lathe([(R(H) + .28, H - .4), (R(H) + .28, H), (R(H) - .25, H), (R(H) - .25, H - 1)], 20, CONC, STONE, sharp=.05)
    for y in (24, 36.4):
        r = R(y) + .95; k.lathe([(R(y), y), (r, y), (r, y + .1), (R(y), y + .1)], 16, IRON, METAL, sharp=.05)
        for u in (.55, 1.1): k.lathe([(r, y + u), (r, y + u + .05)], 16, IRON, METAL)
        for i in range(12): a = 2 * pi * i / 12; k.strut((math.sin(a) * r, y, math.cos(a) * r), (math.sin(a) * r, y + 1.1, math.cos(a) * r), .03, IRON, METAL, 3)
        for i in range(4): a = 2 * pi * i / 4; k.box((math.sin(a) * r, y + 1.3, math.cos(a) * r), (.22, .3, .22), (1.0, .10, .05), LAMP)
    for sx in (-.25, .25): k.strut((sx, 4, R(4) + .25), (sx, H, R(H) + .25), .03, IRON, METAL, 3)
    for i in range(60): y = 4.5 + i * (H - 5) / 60; k.box((0, y, R(y) + .25), (.5, .03, .03), IRON, METAL)
    return k


def tanks(seed):
    """油罐区：三座立式罐（盘梯、护栏）、球罐、管廊"""
    k = Kit(seed)
    for x, z, r, h, c in ((-15, 0, 7.5, 11, WHITE), (2, -2, 6.2, 13.5, (.50, .52, .50)), (-6, -15, 7.0, 10, WHITE)):
        k.lathe([(r, 0), (r, h), (r + .12, h), (r + .12, h + .15), (r - .2, h + .15), (0, h + r * .13)], 32, c, METAL, (x, 0, z), sharp=.3)
        for q in range(1, 5): k.lathe([(r + .03, h * q / 5), (r + .03, h * q / 5 + .07)], 32, tuple(v * .8 for v in c), METAL, (x, 0, z))
        n = 26
        for i in range(n):
            a, b = -.6 + 2.2 * i / n, -.6 + 2.2 * (i + 1) / n; y, y2 = h * i / n, h * (i + 1) / n; P = lambda a_, r_, y_: (x + math.sin(a_) * r_, y_, z + math.cos(a_) * r_)
            k.strut(P(a, r + .9, y), P(b, r + .9, y2), .06, YEL, METAL, 3); k.strut(P(a, r + .9, y + 1), P(b, r + .9, y2 + 1), .03, YEL, METAL, 3); k.strut(P(a, r, y + .1), P(a, r + .9, y + .1), .06, STEEL_, METAL, 3)
            if i % 2 == 0: k.strut(P(a, r + .9, y), P(a, r + .9, y + 1), .025, YEL, METAL, 3)
        for i in range(28):
            a, b = 2 * pi * i / 28, 2 * pi * (i + 1) / 28; k.strut((x + math.sin(a) * r, h + .15, z + math.cos(a) * r), (x + math.sin(a) * r, h + 1.2, z + math.cos(a) * r), .025, YEL, METAL, 3); k.strut((x + math.sin(a) * r, h + 1.2, z + math.cos(a) * r), (x + math.sin(b) * r, h + 1.2, z + math.cos(b) * r), .03, YEL, METAL, 3)
    r = 5.6; y = 8.2; p = [(r * math.cos(t), r * math.sin(t)) for t in np.linspace(-pi / 2, pi / 2, 15)]; p[0] = (0, -r); p[-1] = (0, r); k.lathe(p, 28, WHITE, METAL, (17, y, -3), sharp=1)
    for i in range(10):
        a = 2 * pi * i / 10; b = 2 * pi * (i + 1) / 10; q = (17 + math.sin(a) * r, -3 + math.cos(a) * r); q2 = (17 + math.sin(b) * r, -3 + math.cos(b) * r); k.strut((q[0], 0, q[1]), (q[0], y, q[1]), .22, WHITE, METAL, 8); k.strut((q[0], .4, q[1]), (q2[0], y - .5, q2[1]), .05, STEEL_, METAL, 3); k.strut((q2[0], .4, q2[1]), (q[0], y - .5, q[1]), .05, STEEL_, METAL, 3)
    k.strut((17, y + r, -3), (17, y + r + 1.5, -3), .1, YEL, METAL)
    for i in range(8):      # 管廊
        x = -26 + i * 7.5; [k.strut((x, 0, z), (x, 6.2, z), .14, STEEL_, METAL) for z in (8.5, 11.5)]; k.box((x, 6.1, 10), (.25, .25, 3.6), STEEL_, METAL); k.box((x, 4.7, 10), (.2, .2, 3.4), STEEL_, METAL)
    for j, (z, y, r_, c) in enumerate(((8.8, 6.45, .22, WHITE), (9.5, 6.4, .16, (.45, .33, .08)), (10.2, 6.5, .28, (.42, .44, .44)), (11.0, 6.4, .16, (.12, .28, .32)), (9.2, 5.0, .2, (.42, .44, .44)), (10.4, 5.0, .24, (.5, .2, .1)))): k.strut((-27, y, z), (27, y, z), r_, c, METAL, 8)
    return k


def sts_crane(seed, up=False, c=(.13, .22, .30)):
    """岸边集装箱起重机：x 正向为海侧。门架、联系梁、梯形架、桁架大臂、机房、司机室、拉杆"""
    k = Kit(seed); G, B, H = 18.0, 15.0, 29.0; lt = tuple(min(1, v * 1.25 + .05) for v in c); W_ = WHITE
    for x in (0, G):
        for z in (-B / 2, B / 2):
            s_ = 1 if z > 0 else -1; k.beam((x, 2.2, z), (x, H, z * .92), 1.25, 1.25, c, METAL)
            k.box((x, 1.7, z), (1.3, .9, 5.4), c, METAL)
            for j in (-1.8, 1.8):
                k.box((x, .85, z + j), (1.0, .8, 2.6), lt, METAL)
                for q in (-.8, .8): k.box((x, .35, z + j + q), (.35, .7, .7), IRON, METAL)
            if x == 0: [k.box((x - .75, 3 + i * .5, z), (.05, .05, .5), YEL, METAL) for i in range(0, 50, 2)]
        k.box((x, 6.0, 0), (1.1, 1.5, B), c, METAL); k.box((x, H, 0), (1.3, 1.7, B * .92 + 1.2), c, METAL)
        k.strut((x, 6.5, -B / 2), (x, H - 1, 0), .28, c, METAL, 6); k.strut((x, 6.5, B / 2), (x, H - 1, 0), .28, c, METAL, 6)
    for z in (-B * .47, B * .47):
        k.box((G / 2, 12.5, z), (G, 1.3, .9), c, METAL); k.strut((0, 13, z), (G, H - 1, z), .3, c, METAL, 6)
        for u in (.6, 1.1): k.strut((0, 13.15 + u, z), (G, 13.15 + u, z), .03, YEL, METAL, 3)
    # 之字梯
    for i in range(6): y = 2 + i * 4.4; k.beam((-1.4, y, -B / 2 + (0 if i % 2 else 3.6)), (-1.4, y + 4.4, -B / 2 + (3.6 if i % 2 else 0)), .8, .12, STEEL_, METAL); k.box((-1.4, y + 4.4, -B / 2 + (3.9 if i % 2 else -.3)), (1.0, .08, .9), STEEL_, METAL)
    y = H + 1.6; zz = (-2.6, 2.6)
    def girder(x0, x1, y0=y, y1=y):
        for z in zz: k.truss((x0, y0 + .4, z), (x1, y1 + .4, z), 1.0, 2.2, max(4, int(math.hypot(x1 - x0, y1 - y0) / 2.8)), .10, c, METAL)
        n = int(math.hypot(x1 - x0, y1 - y0) / 7)
        for i in range(n + 1): t = i / n; k.strut((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t + 1.4, zz[0]), (x0 + (x1 - x0) * t, y0 + (y1 - y0) * t + 1.4, zz[1]), .12, c, METAL)
    girder(-15, G + 1)
    if up: hx, hy = G + 1 + 44 * math.cos(math.radians(80)), y + 44 * math.sin(math.radians(80)); girder(G + 1, hx, y, hy)
    else: hx, hy = G + 45, y; girder(G + 1, hx)
    AP = (G - 1.5, H + 21)      # 梯形架顶
    for s_ in (-1, 1):
        k.beam((G, H, s_ * 4.6), (AP[0], AP[1], s_ * 1.6), .8, .8, c, METAL); k.strut((0, H, s_ * 4.6), (AP[0], AP[1], s_ * 1.6), .3, c, METAL, 6); k.strut((-13, y + 1.6, s_ * 2.6), (AP[0], AP[1], s_ * 1.6), .14, lt, METAL)
        if not up:
            for f in (.45, .93): k.strut((AP[0], AP[1], s_ * 1.6), (G + 1 + 44 * f, y + 1.6, s_ * 2.6), .13, lt, METAL)
        else: k.strut((AP[0], AP[1], s_ * 1.6), ((G + 1) + (hx - G - 1) * .5, y + (hy - y) * .5, s_ * 2.6), .13, lt, METAL)
    for yy in (H + 8, H + 15, H + 21): t = (yy - H) / 21; k.box((G - 1.5 * t, yy, 0), (.7, .7, 9.2 - 6 * t), c, METAL)
    k.lathe([(.25, 0), (.25, .5), (0, .55)], 8, (1.0, .10, .05), LAMP, (AP[0], AP[1] + .5, 0))
    with k.push((-7, y + 1.7, 0)):      # 机房
        def fn(sd, l): ho = [(-l * .3 + i * l * .3 - .5, 1.6, -l * .3 + i * l * .3 + .5, 2.5, False, .1) for i in range(3)] if sd in "Zz" else []; return ho, lambda: [k.pane(h[0], h[1], h[2], h[3], -.08, GLP, FRAME, 2, 1, .06) for h in ho]
        facade4(k, 11, 6.6, 0, 4.0, fn, (.9, .95, .96), SHEET); k.box((0, 4.1, 0), (11.5, .2, 7.1), STEEL_, METAL); [k.cyl((x, 4.2, 0), .5, .6, (.4, .4, .4), METAL, 10) for x in (-3, 0, 3)]
    x = 10.0 if up else 30.0      # 小车与司机室、吊具
    k.box((x, y - .9, 0), (4.6, .8, 6.4), IRON, METAL); k.box((x + 3.2, y - 2.6, 1.2), (2.2, 2.6, 2.4), W_, PAINT); k.box((x + 3.25, y - 2.9, 1.2), (2.16, 1.4, 2.44), GLP, GLASS)
    yy = 22 if up else 17
    for a in (-1.6, 1.6):
        for b in (-1.8, 1.8): k.strut((x + a * .6, y - 1.2, b), (x + a * .6, yy, b), .035, IRON, METAL, 3)
    k.box((x, yy, 0), (2.5, .5, 6.2), YEL, METAL)
    if not up: boxunit(k, (x, yy - 1.6, 0), pi / 2, BOXC[4])
    for xx in np.arange(-12, G + (0 if up else 42), 7.5):
        for z in zz: k.box((xx, y - .9, z * 1.25), (.5, .15, .3), (1.0, .86, .62), LAMP)
    return k


def boxunit(k, c, yaw, col, L=6.06):
    if getattr(k, 'coarse', False): k.box(c, (2.4, 2.5, L - .12), col, SHEET, 'y'); return
    with k.push(c, yaw):
        k.box((0, 0, 0), (L - .1, 2.5, 2.36), col, SHEET, "y"); d = tuple(v * .72 for v in col)
        for sx in (-1, 1):
            for sz in (-1, 1): k.box((sx * (L / 2 - .08), 0, sz * 1.14), (.17, 2.59, .17), d, METAL, "yY")
        for sz in (-1, 1): k.box((0, 1.24, sz * 1.16), (L, .13, .13), d, METAL); k.box((0, -1.22, sz * 1.16), (L, .16, .13), d, METAL)


def boxes(seed, nx=5, nz=3, hmax=5, gap=.35):
    """重箱堆场一垛：高低不齐，箱门朝外"""
    k = Kit(seed); R = k.rng
    for i in range(nx):
        for j in range(nz):
            h = int(np.clip(round(hmax * (.55 + .45 * math.sin(i * 1.3 + seed)) + R.integers(-1, 2)), 1, hmax))
            for q in range(h):
                if j < nz - 1 and q < h - 1 and R.random() < .75 and 0 < i < nx - 1 and q > 0: continue
                boxunit(k, ((i - (nx - 1) / 2) * (6.06 + gap) + R.uniform(-.05, .05), 1.3 + q * 2.6, ((nz - 1) / 2 - (nz - 1 - j)) * 2.55 + R.uniform(-.04, .04)), 0, BOXC[R.integers(8)])
    return k


def rtg(seed):
    """轮胎吊，跨在箱垛上"""
    k = boxes(seed, 3, 5, 4); W, H, B = 20.0, 19.0, 8.0; c = (.56, .40, .06)
    with k.push((0, 0, 0), pi / 2):
        for x in (-W / 2, W / 2):
            for z in (-B / 2, B / 2):
                k.box((x, H / 2 + .8, z), (.8, H - 1.6, .7), c, METAL)
                for u in (-.8, .8): k.push((x - .2, .8, z + u), rot=Matrix.Rotation(-pi / 2, 3, "Z")); k.lathe([(0, 0), (.8, 0), (.8, .45), (0, .45)], 12, IRON, PAINT); k.pop()
            k.box((x, 1.9, 0), (.8, .8, B + 2.6), c, METAL); k.box((x, H, 0), (.8, .8, B), c, METAL)
        for z in (-B / 2 + .6, B / 2 - .6):
            k.box((0, H + .7, z), (W + 1.5, 1.4, .7), c, METAL)
            for i in range(11): k.strut((-W / 2 + i * W / 10, H + 1.4, z), (-W / 2 + i * W / 10, H + 2.5, z), .03, YEL, METAL, 3)
            k.strut((-W / 2, H + 2.5, z), (W / 2, H + 2.5, z), .035, YEL, METAL, 3)
        k.box((3, H + 2.2, 0), (4, 2.0, 4.6), WHITE, PAINT); k.box((-1.5, H - 1.2, 1.5), (1.8, 2.0, 2.0), WHITE, PAINT); k.box((-1.52, H - 1.4, 1.5), (1.86, 1.1, 2.06), GLP, GLASS); k.box((-W / 2 - .2, 3.4, 0), (1.6, 2.2, 3.4), WHITE, PAINT)
    return k


def tower_block(seed, W=17.0, D=14.0, fl=16):
    """远处城区的板楼、塔楼（隔雾只看轮廓与窗格）"""
    k = Kit(seed); R = k.rng; fh = 3.1; H = fl * fh; col = [(.42, .43, .42), (.46, .42, .37), (.36, .39, .41)][seed % 3]
    def fn(sd, l):
        if sd == "z": return [], None
        def cb():
            n = int(l / 3.2)
            for f in range(1, fl):
                y = f * fh
                k.poly([(-l / 2 + .5, y + .9, .02), (l / 2 - .5, y + .9, .02), (l / 2 - .5, y + 2.5, .02), (-l / 2 + .5, y + 2.5, .02)], tuple(v * .32 for v in col), PAINT)
                k.box((0, y + .02, .12), (l, .35, .24), tuple(v * 1.08 for v in col), PAINT, "z")
                for i in range(n):
                    if R.random() < .5: x = (i + .5) * l / n - l / 2; k.poly([(x - .8, y + 1.0, .04), (x + .8, y + 1.0, .04), (x + .8, y + 2.4, .04), (x - .8, y + 2.4, .04)], GLP, GLASS)
            for i in range(n + 1): k.box((min(max(i * l / n - l / 2, -l / 2 + .2), l / 2 - .2), H / 2, .14), (.4, H, .28), col, PAINT, "zyY")
        return [], cb
    facade4(k, W, D, 0, H, fn, col, PAINT); k.box((0, H + .5, 0), (W + .3, 1.0, D + .3), col, PAINT, "y"); k.box((W * .15, H + 2.5, 0), (W * .4, 3.2, D * .5), col, PAINT, "y")
    k.cyl((-W * .25, H + 1, 0), 1.6, 2.4, tuple(v * .8 for v in col), PAINT, 12); k.strut((W * .2, H + 4, 0), (W * .2, H + 13, 0), .12, STEEL_, METAL); k.box((W * .2, H + 13, 0), (.5, .5, .5), (1.0, .10, .05), LAMP); return k


def lighthouse(seed):
    k = Kit(seed); k.lathe([(4.2, -3), (4.0, 1.6), (3.6, 1.8), (0, 1.8)], 16, CONC, STONE, sharp=.3); R = lambda y: 2.35 - .85 * (y - 1.8) / 16
    for i in range(5): a, b = 1.8 + i * 3.2, 1.8 + (i + 1) * 3.2; k.lathe([(R(a), a), (R(b), b)], 24, (.50, .07, .05) if i % 2 else (.62, .63, .61), PAINT)
    k.lathe([(1.5, 17.6), (2.4, 18.1), (2.4, 18.3), (0, 18.3)], 24, CONL, STONE, sharp=.3)
    for i in range(16): a = 2 * pi * i / 16; k.strut((math.sin(a) * 2.3, 18.3, math.cos(a) * 2.3), (math.sin(a) * 2.3, 19.4, math.cos(a) * 2.3), .03, IRON, METAL, 3)
    for u in (18.85, 19.4): k.lathe([(2.3, u), (2.3, u + .06)], 24, IRON, METAL)
    k.lathe([(1.25, 18.3), (1.25, 19.0)], 12, (.50, .07, .05), PAINT); k.lathe([(1.2, 19.0), (1.2, 21.0)], 12, GLP, GLASS); k.lathe([(.5, 19.4), (.5, 20.6), (0, 20.7)], 10, (1.0, .85, .55), LAMP)
    for i in range(12): a = 2 * pi * i / 12; k.strut((math.sin(a) * 1.23, 19, math.cos(a) * 1.23), (math.sin(a) * 1.23, 21, math.cos(a) * 1.23), .04, IRON, METAL, 3)
    k.lathe([(1.5, 21.0), (1.2, 21.5), (.5, 22.1), (.15, 22.3), (.15, 22.7), (0, 22.75)], 16, (.50, .07, .05), PAINT); k.strut((0, 22.7, 0), (0, 24.5, 0), .04, IRON, METAL, 3)
    for y in (4, 8, 12): k.poly([(-.3, y, R(y) + .02), (.3, y, R(y) + .02), (.3, y + 1.0, R(y + 1) + .02), (-.3, y + 1.0, R(y + 1) + .02)], GLP, GLASS)
    return k


def hull(k, L, B, top, draft, col, boot, xs, bow=16.0, flat=.08, name=False):
    """船壳：船头朝 -z。站面剖线放样，艏外飘、艉切；xs=海侧/岸侧两舷都生成"""
    def half(z, y):      # 半宽
        t = (z + L / 2) / bow; f = (y + draft) / (top + draft)
        if t >= 1:
            u = (L / 2 - z) / 9.0; return B / 2 * (1 if u > .4 else .92 + .08 * (u / .4) ** .5)
        fl = .55 + .9 * f; w = max(0, (t + (f - .55) * .35)) if t < 1 else 1
        return B / 2 * min(1, max(0, w) ** (.95 / fl)) if w > 0 else 0
    ys = [-draft, -.3, .85, .95, top * .45, top * .8, top]; zs = [-L / 2 - 5.5 + bow * v for v in (0, .10, .2, .32, .45, .6, .78, .95, 1.2, 1.36)]; zs = [z for z in zs if z < -L / 2 + bow * 1.0] + [-L / 2 + bow] + list(np.linspace(-L / 2 + bow, L / 2 - 4, 8)[1:]) + [L / 2 - 1.5, L / 2]
    for s_ in (1, -1):
        for i in range(len(zs) - 1):
            for j in range(len(ys) - 1):
                y0, y1 = ys[j], ys[j + 1]; sh = lambda z, y: y + (max(0, 1 - (z + L / 2) / bow) ** 1.6 * 2.4 if y >= top * .45 else 0) * (y - top * .45) / (top * .55 + 1e-6)
                P = lambda z, y: (s_ * half(z, y), sh(z, y), z); q = [P(zs[i], y0), P(zs[i + 1], y0), P(zs[i + 1], y1), P(zs[i], y1)]
                if abs(q[0][0]) + abs(q[1][0]) + abs(q[2][0]) + abs(q[3][0]) < 1e-3: continue
                if s_ > 0: q = q[::-1]
                c = boot if y1 <= .86 else (WHITE if j == 2 else col); k.poly(q, c, METAL)
        zz = [z for z in zs]
        for i in range(len(zz) - 1):      # 舷墙内侧与甲板
            a, b = half(zz[i], top), half(zz[i + 1], top); q = [(0, top - .02, zz[i]), (s_ * a, top - .02, zz[i]), (s_ * b, top - .02, zz[i + 1]), (0, top - .02, zz[i + 1])]
            k.poly(q[::-1] if s_ > 0 else q, (.22, .10, .07), PAINT)
    w = half(L / 2, top); k.poly([(-w, -draft, L / 2), (w, -draft, L / 2), (w, top, L / 2), (-w, top, L / 2)], col, METAL)
    return half


def deckhouse(k, z, W, D, fl, y, wing=True, lit=.5):
    """尾楼：逐层窗、外走廊、桥翼、桅杆、烟囱、救生艇"""
    R = k.rng; fh = 2.75
    with k.push((0, y, z)):
        def fn(sd, l):
            n = int(l / 1.9); ho = [((i + .5) * l / n - l / 2 - .38, f * fh + 1.15, (i + .5) * l / n - l / 2 + .38, f * fh + 2.05, False, .08) for f in range(fl) for i in range(n) if R.random() > .12]
            return ho, lambda: [(k.poly([(h[0], h[1], -.07), (h[2], h[1], -.07), (h[2], h[3], -.07), (h[0], h[3], -.07)], GLP, GLASS), k.box(((h[0] + h[2]) / 2, h[3] + .06, .04), (.9, .06, .1), WHITE, METAL, "z")) for h in ho]
        facade4(k, W, D, 0, fl * fh, fn, WHITE, METAL)
        for f in range(1, fl + 1):
            yy = f * fh; k.box((0, yy, 0), (W + 1.9, .1, D + 1.9), (.36, .39, .39), METAL); w, d = W / 2 + .9, D / 2 + .9
            for sx in (-1, 1):
                for u in (.5, 1.0): k.strut((sx * w, yy + u, -d), (sx * w, yy + u, d), .025, WHITE, METAL, 3); k.strut((-w, yy + u, sx * d), (w, yy + u, sx * d), .025, WHITE, METAL, 3)
                for i in range(int(2 * d / 1.6) + 1): k.strut((sx * w, yy, -d + i * 1.6), (sx * w, yy + 1.0, -d + i * 1.6), .022, WHITE, METAL, 3)
                for i in range(int(2 * w / 1.6) + 1): k.strut((-w + i * 1.6, yy, sx * d), (-w + i * 1.6, yy + 1.0, sx * d), .022, WHITE, METAL, 3)
            if f <= fl - 1: k.beam((-2.4 if f % 2 else 1.6, yy - fh, D / 2 + .55), (1.6 if f % 2 else -2.4, yy, D / 2 + .55), .7, .12, STEEL_, METAL)
        H = fl * fh + .1; w = B_ = W + (5.0 if wing else 0)
        with k.push((0, H, -.6)):      # 驾驶台
            def fb(sd, l):
                if sd == "Z": return [], None
                L2 = l if sd != "z" else W; n = max(2, int(L2 / 1.3)); ho = [((i + .06) * L2 / n - L2 / 2, 1.05, (i + .94) * L2 / n - L2 / 2, 2.15, False, .12) for i in range(n)]
                return ho, lambda: [k.poly([(h[0], h[1], -.1), (h[2], h[1], -.1), (h[2], h[3], -.1), (h[0], h[3], -.1)], GLP, GLASS) for h in ho]
            facade4(k, W + .6, D * .62, 0, 2.75, fb, WHITE, METAL); k.box((0, 2.85, 0), (W + 1.4, .2, D * .62 + .8), (.42, .45, .45), METAL)
            if wing:
                for sx in (-1, 1):
                    k.box((sx * (W / 2 + 1.6), .1, -D * .12), (3.2, .2, 2.6), WHITE, METAL); k.box((sx * (W / 2 + 3.1), .7, -D * .12), (.1, 1.1, 2.6), WHITE, METAL)
                    for z_ in (-1, 1): k.box((sx * (W / 2 + 1.6), .7, -D * .12 + z_ * 1.3), (3.2, 1.1, .08), WHITE, METAL)
                    k.strut((sx * (W / 2), -2.2, -D * .12), (sx * (W / 2 + 2.6), 0, -D * .12), .1, WHITE, METAL)
            k.truss((0, 2.9, 0), (0, 10.5, 0), 1.2, 1.2, 6, .06, WHITE, METAL)
            for yy, l in ((6.0, 3.6), (8.0, 2.6), (9.6, 1.6)): k.box((0, yy, -.3), (l, .14, .35), WHITE, METAL)
            k.box((0, 6.5, -.9), (2.6, .18, .22), WHITE, PAINT); k.box((0, 8.4, -.9), (1.8, .16, .2), WHITE, PAINT); k.lathe([(0, 0), (.5, .1), (.62, .55), (.45, 1.0), (0, 1.15)], 12, WHITE, PAINT, (W * .32, 2.95, 0)); k.strut((0, 10.5, 0), (0, 13, 0), .05, WHITE, METAL, 3); k.box((0, 10.6, 0), (.3, .3, .3), (1.0, .9, .7), LAMP)
        z2 = D / 2 + 2.6; hh = fl * fh * .92; c = (.50, .19, .05)      # 烟囱
        k.lathe([(2.1, 0), (1.9, hh + 1.2)], 4, c, PAINT, (0, 0, z2), a0=pi / 4, a1=pi / 4 + 2 * pi, sharp=.05); k.box((0, hh - .6, z2), (2.8, 1.1, 2.8), WHITE, PAINT, "yY"); k.box((0, hh + 1.2, z2), (2.9, .2, 2.9), IRON, METAL)
        for a in (-.6, 0, .6): k.cyl((a, hh + 1.2, z2 + .1), .2, 1.2, IRON, METAL, 8)
        for sx in (-1, 1):      # 救生艇
            x = sx * (W / 2 + 1.5); yb = 2 * fh + 1.5; pr = [(0, -2.4), (.5, -2.1), (.8, -1.3), (.85, 0), (.8, 1.3), (.5, 2.1), (0, 2.4)]
            with k.push((x, yb, .5), rot=Matrix.Rotation(pi / 2, 3, "X")): k.lathe(pr, 10, (.62, .20, .03), PAINT, sharp=1.5)
            for d in (-1.4, 1.4): k.strut((sx * W / 2, yb - 1.2, .5 + d), (x, yb + 1.6, .5 + d), .1, WHITE, METAL); k.strut((x, yb + 1.6, .5 + d), (x, yb + .5, .5 + d), .03, IRON, METAL, 3)


def deckboxes(k, z0, rows, W, y, hs, L=6.06):
    R = k.rng; n = int(W / 2.5)
    for r in range(rows):
        z = z0 + r * (L + 1.3); k.box((0, y + .45, z), (W, .9, L + .3), (.26, .13, .09), METAL, "y")
        for i in range(n):
            h = max(0, hs[r % len(hs)] - (1 if R.random() < .3 else 0) - (1 if i in (0, n - 1) and R.random() < .3 else 0)); vis = i in (0, n - 1)
            for q in range(h):
                if not vis and q < h - 1 and 0 < r < rows - 1 and R.random() < .9: continue
                boxunit(k, ((i - (n - 1) / 2) * 2.5, y + .95 + 1.3 + q * 2.6, z), pi / 2, BOXC[R.integers(8)], L)
        for sx in (-1, 1):      # 绑扎桥
            k.strut((sx * W * .49, y, z + L / 2 + .65), (sx * W * .49, y + 6, z + L / 2 + .65), .12, STEEL_, METAL)
        for u in (.9, 3.5, 6.0): k.box((0, y + u, z + L / 2 + .65), (W, .12, .7), STEEL_, METAL)


def ship_berth(seed):
    """靠在泊位上的集装箱船：平行中体与 port.gd 的碰撞盒一致（宽 16、长 74、水面到舷顶）"""
    k = Kit(seed); L, B, top = 90.0, 16.0, 6.7; half = hull(k, L, B, top, 2.0, (.045, .085, .14), (.30, .06, .045), None, 16.0)
    # 原点：船体中点、水线
    for s_ in (-1, 1):
        x = s_ * (B / 2 - .1)
        for u in (.5, 1.0): k.strut((x, top + u, -L / 2 + 16), (x, top + u, L / 2 - 4), .03, WHITE, METAL, 3)
        for i in range(36): k.strut((x, top, -L / 2 + 16 + i * 1.94), (x, top + 1.0, -L / 2 + 16 + i * 1.94), .028, WHITE, METAL, 3)
        for i in range(12): z = -L / 2 + 18 + i * 6; k.box((s_ * (B / 2 + .03), 3.2, z), (.06, 6.4, .05), (.035, .07, .12), METAL)      # 分段焊缝
        for i in range(9): z = -L / 2 + 20 + i * 7; k.box((s_ * (B / 2 + .02), top - 1.0, z), (.04, .28, .5), IRON, PAINT)            # 排水口
        for i in range(8): k.box((s_ * (B / 2 + .02), .7 + i * .4, L / 2 - 12), (.04, .16, .3), WHITE, PAINT)                        # 水尺
        k.box((s_ * 4.6, 4.6, -L / 2 + 3.0), (.5, 1.4, .9), IRON, METAL)                                                              # 锚
    for s_ in (-1, 1):      # 列板焊缝：两道横缝，竖缝加密
        for y in (2.1, 4.4): k.box((s_ * (B / 2 + .012), y, 6), (.024, .035, L - 24), (.035, .07, .12), METAL)
        for i in range(23): k.box((s_ * (B / 2 + .012), 3.8, -L / 2 + 18 + i * 3), (.024, 5.6, .03), (.035, .07, .12), METAL)
    # 船艉：导缆孔、舵杆、栏杆、水尺
    for x in (-5.4, -3.6, 3.6, 5.4): k.box((x, top - .75, L / 2 + .02), (1.1, .6, .06), IRON, PAINT); k.box((x, top - .75, L / 2 + .05), (1.3, .08, .1), STEEL_, METAL); k.box((x, top - 1.08, L / 2 + .05), (1.3, .08, .1), STEEL_, METAL)
    for u in (.5, 1.0): k.strut((-7.4, top + u, L / 2 - .1), (7.4, top + u, L / 2 - .1), .03, WHITE, METAL, 3)
    for i in range(9): k.strut((-7.4 + i * 1.85, top, L / 2 - .1), (-7.4 + i * 1.85, top + 1.0, L / 2 - .1), .028, WHITE, METAL, 3)
    for i in range(8): k.box((.9, .7 + i * .4, L / 2 + .02), (.3, .16, .04), WHITE, PAINT)
    for y in (2.1, 4.4): k.box((0, y, L / 2 + .012), (14.4, .035, .024), (.035, .07, .12), METAL)
    for x in (-4.8, -2.4, 2.4, 4.8): k.box((x, 3.6, L / 2 + .012), (.03, 5.4, .024), (.035, .07, .12), METAL)
    k.box((0, .1, L / 2 + .7), (.45, 2.6, 1.6), (.30, .06, .045), METAL)
    for x in (-3.4, 3.4): k.cyl((x, top, L / 2 - 2.4), .55, .8, (.16, .30, .22), METAL, 10); k.box((x, top + .5, L / 2 - 3.4), (1.5, 1.0, 1.0), (.16, .30, .22), METAL)
    k.box((0, top + .7, -L / 2 + 13), (12, 1.4, .3), WHITE, METAL); k.truss((0, top, -L / 2 + 9), (0, top + 11, -L / 2 + 9), .6, .6, 7, .05, WHITE, METAL)
    for x in (-2.5, 2.5): k.box((x, top + .6, -L / 2 + 8), (1.6, 1.2, 1.6), (.16, .30, .22), METAL)
    deckboxes(k, -L / 2 + 19.5, 3, 15.0, top, [3, 2, 1]); deckboxes(k, -L / 2 + 47.5, 3, 15.0, top, [2, 3, 3])
    deckhouse(k, L / 2 - 14.5, 13.0, 8.5, 4, top); return k


def ship_far(seed):
    """外海锚泊的大型集装箱船"""
    k = Kit(seed); k.coarse = True; L, B, top = 150.0, 24.0, 10.0; hull(k, L, B, top, 1.0, (.24, .06, .045), (.10, .10, .10), None, 24.0)
    deckboxes(k, -L / 2 + 28, 7, 22.5, top, [4, 5, 5, 4]); deckboxes(k, L / 2 - 22, 2, 22.5, top, [4, 3]); deckhouse(k, L / 2 - 36, 16, 9, 7, top); return k


def tug(seed):
    k = Kit(seed); hull(k, 24.0, 8.0, 2.2, 1.0, (.05, .10, .09), (.28, .07, .05), None, 7.0)
    k.box((0, 3.5, -1), (5, 2.6, 8), WHITE, METAL, "y"); k.box((0, 6.0, -2), (4, 2.4, 4.2), WHITE, METAL, "y"); k.box((0, 6.4, -2), (4.06, .9, 4.26), GLP, GLASS); k.box((0, 7.3, -2), (4.6, .15, 4.8), (.5, .19, .05), PAINT)
    for sx in (-1.4, 1.4): k.cyl((sx, 4.8, 3), .5, 2.6, (.5, .19, .05), PAINT, 10)
    k.truss((0, 7.3, -1.5), (0, 13, -1.5), .5, .5, 6, .04, WHITE, METAL); k.box((0, 11.5, -1.5), (1.8, .12, .3), WHITE, PAINT)
    for i in range(9): a = pi * i / 8; k.cyl((math.cos(a) * 3.6, 1.2, -9.5 - math.sin(a) * 2.6), .35, .9, IRON, PAINT, 8)
    return k


def mast_light(seed):
    k = Kit(seed); k.lathe([(.38, 0), (.16, 26)], 10, (.42, .44, .44), METAL); k.lathe([(1.1, 26), (1.1, 26.15)], 12, STEEL_, METAL); k.lathe([(1.1, 26.9), (1.1, 27.0)], 12, STEEL_, METAL)
    for i in range(8): a = 2 * pi * i / 8; k.box((math.sin(a) * 1.25, 26.0, math.cos(a) * 1.25), (.55, .4, .3), IRON, METAL, yaw=a); k.box((math.sin(a) * 1.42, 25.9, math.cos(a) * 1.42), (.42, .28, .04), (1.0, .84, .60), LAMP, yaw=a)
    return k


def pylon(seed, H=38.0):
    k = Kit(seed); n = 8; w0, w1 = 6.5, 1.3; q = [(-1, -1), (1, -1), (1, 1), (-1, 1)]; c = (.36, .38, .38)
    for i in range(n):
        y0, y1 = H * i / n, H * (i + 1) / n; f = lambda y: w0 + (w1 - w0) * min(1, (y / H) ** .75); a, b = f(y0), f(y1)
        for j in range(4):
            p, r = q[j], q[(j + 1) % 4]; A = lambda p_, w, y: (p_[0] * w / 2, y, p_[1] * w / 2)
            k.strut(A(p, a, y0), A(p, b, y1), .10, c, METAL); k.strut(A(p, a, y0), A(r, b, y1), .05, c, METAL, 3); k.strut(A(r, a, y0), A(p, b, y1), .05, c, METAL, 3)
    for y, l in ((H * .70, 7.5), (H * .82, 6.2), (H * .94, 4.8)):
        for sx in (-1, 1):
            k.strut((0, y, .5), (sx * l, y, 0), .07, c, METAL, 3); k.strut((0, y, -.5), (sx * l, y, 0), .07, c, METAL, 3); k.strut((0, y + 1.6, 0), (sx * l, y, 0), .06, c, METAL, 3); k.strut((sx * l, y, 0), (sx * l, y - 1.8, 0), .08, (.3, .16, .1), METAL, 4)
    k.strut((0, H, 0), (0, H + 3, 0), .08, c, METAL, 4); return k


def turbine(seed):
    k = Kit(seed); H = 62.0; c = (.60, .62, .62); k.lathe([(1.9, 0), (1.1, H)], 14, c, PAINT); k.box((0, H + .8, -.6), (2.4, 2.4, 6), c, PAINT); k.lathe([(1.2, 0), (0, 1.6)], 10, c, PAINT, (0, 0, 0)) if False else None
    for i in range(3):
        a = seed * .7 + 2 * pi * i / 3; d = Vector((math.sin(a), math.cos(a), 0)); s_ = Vector((d.y, -d.x, 0)); o = Vector((0, H + .8, 2.8)); p = [o + d * 1.0 - s_ * .5, o + d * 1.0 + s_ * .5, o + d * 8 + s_ * 1.5, o + d * 34 + s_ * .15, o + d * 34 - s_ * .1, o + d * 8 - s_ * .5]
        k.poly(p, c, PAINT); k.poly(p[::-1], c, PAINT)
    return k


def port():
    yield "port_shed0", warehouse(3)
    yield "port_shed1", warehouse(5, 26.0, 15.0, 6.6, 3)
    yield "port_saw", sawtooth(7)
    yield "port_mill0", mill(11)
    yield "port_mill1", mill(13, 15.0, 12.0, 4, 3.6, False)
    yield "port_mill2", mill(17, 28.0, 13.0, 3, 3.5, False)
    yield "port_office", office(19)
    yield "port_silo", silos(23)
    yield "port_stack", chimney(29)
    yield "port_tanks", tanks(31)
    yield "port_crane0", sts_crane(37, False)
    yield "port_crane1", sts_crane(41, True, (.46, .10, .055))
    yield "port_boxes0", boxes(2)
    yield "port_boxes1", boxes(6, 4, 4, 4)
    yield "port_rtg", rtg(9)
    for i in range(3): yield "port_block%d" % i, tower_block(i, [17., 26., 14.][i], [14., 12., 14.][i], [17, 11, 23][i])
    yield "port_light", lighthouse(1)
    yield "port_ship", ship_berth(43)
    yield "port_ship_far", ship_far(47)
    yield "port_tug", tug(49)
    yield "port_mast", mast_light(1)
    yield "port_pylon", pylon(1)
    yield "port_turbine", turbine(1)


if __name__ == "__main__":
    out = sys.argv[1]; pre = sys.argv[2] if len(sys.argv) > 2 else ""; os.makedirs(out, exist_ok=True)
    for gen in (town, port):
        for name, k in gen():
            if name.startswith(pre): k.save(f"{out}/sky_{name}.glb", ground=True)
