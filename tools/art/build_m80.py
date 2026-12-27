"""M80 机枪：在 K47 的网格上加长枪管、散热套、两脚架、提把，把弹匣换成弹箱；贴图由 K47 的改：木头换成黑色聚合物，弹箱刷橄榄绿漆。法线贴图共用。
用法: python build_m80.py 武器目录      （只要 numpy pillow，不用 bpy）
读 k47.glb，写 m80.glb、m80_col.jpg、m80_orm.jpg 与 icon_m80.png。枪口朝 -Z，单位米。"""
import json, math, struct, sys
import numpy as np
from PIL import Image, ImageDraw

D = sys.argv[1].rstrip("/") + "/"
raw = open(D + "k47.glb", "rb").read()
n = struct.unpack("<I", raw[12:16])[0]
J = json.loads(raw[20:20 + n]); B = raw[28 + n:]

def acc(i):
    a = J["accessors"][i]; v = J["bufferViews"][a["bufferView"]]
    w = {"VEC3": 3, "VEC2": 2, "VEC4": 4, "SCALAR": 1}[a["type"]]
    t = np.float32 if a["componentType"] == 5126 else np.uint16
    return np.frombuffer(B, t, a["count"] * w, v["byteOffset"] + a.get("byteOffset", 0)).reshape(-1, w).copy()

def mesh(i):
    p = J["meshes"][i]["primitives"][0]; q = p["attributes"]
    return [acc(q["POSITION"]), acc(q["NORMAL"]), acc(q["TEXCOORD_0"]), acc(q["TANGENT"]), acc(p["indices"]).ravel().astype(np.uint32)]

STEEL = (0.348, 0.56, 0.034, 0.36)      # 贴图上一长条，重画成素钢
PAINT = (0.531, 0.42, 0.030, 0.36)      # 另一长条，重画成橄榄绿漆
WORN = (0.11, 0.315, 0.26, 0.06)        # 磨花的钢
BRASS = (0.09, 0.64, 0.05, 0.12)        # 胶木那块当铜色
class Part:
    def __init__(s): s.v = [[], [], [], [], []]; s.n = 0
    def quad(s, pts, nor, uv, smooth=None):
        """四个角（逆时针），uv 给一块贴图；smooth 为各角法线"""
        pts = np.array(pts, float); t = pts[1] - pts[0]; t /= np.linalg.norm(t) + 1e-9
        u, v, w, h = uv
        lw = min(np.linalg.norm(pts[1] - pts[0]) / 0.6, 1.0); lh = min(np.linalg.norm(pts[2] - pts[1]) / 0.6, 1.0)
        c = [(u, v), (u + w * lw, v), (u + w * lw, v + h * lh), (u, v + h * lh)]
        for k in range(4):
            s.v[0].append(pts[k]); s.v[1].append(smooth[k] if smooth is not None else nor); s.v[2].append(c[k]); s.v[3].append([*t, 1.0])
        s.v[4] += [s.n, s.n + 1, s.n + 2, s.n, s.n + 2, s.n + 3]; s.n += 4
    def prism(s, prof, a, b, uv, smooth=False):
        """把截面（x,y 逆时针）从 a 拉到 b。a、b 是 (x, y, z)，方向任意；两头可以缩放"""
        a, sa = (np.array(a[:3], float), a[3] if len(a) > 3 else 1.0); b, sb = (np.array(b[:3], float), b[3] if len(b) > 3 else 1.0)
        d = b - a; d /= np.linalg.norm(d)
        up = np.array([0, 1, 0]) if abs(d[1]) < 0.9 else np.array([0, 0, 1])
        x = np.cross(up, d); x /= np.linalg.norm(x); y = np.cross(d, x)
        m = len(prof)
        P = lambda o, k, z: o + x * prof[k % m][0] * z + y * prof[k % m][1] * z
        N = lambda k: (lambda q: q / np.linalg.norm(q))(x * prof[k % m][0] + y * prof[k % m][1])
        for k in range(m):
            q = [P(a, k, sa), P(a, k + 1, sa), P(b, k + 1, sb), P(b, k, sb)]
            nor = np.cross(q[1] - q[0], q[3] - q[0]); nor /= np.linalg.norm(nor) + 1e-9
            if nor @ (P(a, k, 1) + P(a, k + 1, 1) - 2 * a) < 0: q = [q[1], q[0], q[3], q[2]]; nor = -nor; ks = [k + 1, k, k, k + 1]
            else: ks = [k, k + 1, k + 1, k]
            s.quad(q, nor, uv, [N(i) for i in ks] if smooth else None)
        for o, z, sg in ((a, sa, -1), (b, sb, 1)):          # 两头封口
            for k in range(1, m - 1, 2):
                q = [P(o, 0, z), P(o, k, z), P(o, k + 1, z), P(o, min(k + 2, m), z)]
                if np.cross(q[1] - q[0], q[2] - q[0]) @ (d * sg) < 0: q = [q[0], q[3], q[2], q[1]]
                s.quad(q, d * sg, uv)
    def box(s, lo, hi, uv, c=0.004):
        lo, hi = np.array(lo, float), np.array(hi, float); w, h = (hi - lo)[:2] / 2; o = (lo + hi) / 2
        s.prism([(-w + c, -h), (w - c, -h), (w, -h + c), (w, h - c), (w - c, h), (-w + c, h), (-w, h - c), (-w, -h + c)], (o[0], o[1], lo[2]), (o[0], o[1], hi[2]), uv)
    def tube(s, a, b, r, uv, m=12):
        s.prism([(math.cos(i * math.tau / m), math.sin(i * math.tau / m)) for i in range(m)], (*a, r), (*b, r if not isinstance(r, tuple) else r), uv, True)
    def cone(s, a, b, r0, r1, uv, m=12):
        s.prism([(math.cos(i * math.tau / m), math.sin(i * math.tau / m)) for i in range(m)], (*a, r0), (*b, r1), uv, True)
    def out(s): return [np.array(s.v[0], np.float32), np.array(s.v[1], np.float32), np.array(s.v[2], np.float32), np.array(s.v[3], np.float32), np.array(s.v[4], np.uint32)]

Y = 0.069                                # 枪管中心的高度
p = Part()
p.tube((0, Y, -0.455), (0, Y, -0.640), 0.0185, WORN)                       # 散热套
for i in range(7):                                                        # 一圈圈散热片
    z = -0.468 - i * 0.026
    p.tube((0, Y, z), (0, Y, z - 0.009), 0.0225, STEEL)
p.tube((0, Y, -0.64), (0, Y, -0.800), 0.0112, STEEL)                       # 重枪管
p.cone((0, Y, -0.792), (0, Y, -0.842), 0.0125, 0.0185, STEEL)              # 喇叭口消焰器
p.box((-0.013, Y - 0.030, -0.665), (0.013, Y - 0.008, -0.632), STEEL)     # 两脚架座
for sx in (-1, 1):
    p.tube((sx * 0.010, Y - 0.024, -0.648), (sx * 0.066, Y - 0.168, -0.735), 0.0058, STEEL, 8)
    p.tube((sx * 0.040, Y - 0.101, -0.6945), (sx * 0.0662, Y - 0.1684, -0.7352), 0.0078, WORN, 8)
    p.box((sx * 0.066 - 0.014, Y - 0.176, -0.752), (sx * 0.066 + 0.014, Y - 0.166, -0.716), STEEL, 0.002)
p.tube((-0.012, Y + 0.018, -0.470), (-0.026, Y + 0.075, -0.452), 0.0048, STEEL, 8)      # 提把，歪向一侧
p.tube((-0.026, Y + 0.075, -0.462), (-0.026, Y + 0.075, -0.318), 0.0098, WORN, 10)
p.box((-0.021, 0.098, -0.345), (0.022, 0.121, -0.115), WORN, 0.006)      # 加高的机匣盖
p.box((-0.024, 0.062, -0.232), (-0.014, 0.090, -0.150), STEEL, 0.002)     # 进弹口
ex = p.out()

q = Part()                               # 弹箱
q.box((-0.044, -0.148, -0.262), (0.040, -0.030, -0.118), PAINT, 0.008)
q.box((-0.046, -0.046, -0.265), (0.042, -0.034, -0.115), PAINT, 0.004)     # 盖沿
for z in (-0.232, -0.190, -0.148):       # 冲压的竖棱
    q.box((-0.0475, -0.135, z - 0.006), (0.0435, -0.056, z + 0.006), PAINT, 0.003)
q.box((-0.016, -0.034, -0.215), (0.016, 0.045, -0.165), PAINT, 0.004)     # 接到枪上的颈
for i in range(9):                       # 弹链从箱口绕到进弹口
    t = i / 8.0
    x = -0.036 - 0.013 * math.sin(t * math.pi); y = -0.034 + 0.108 * t
    q.tube((x, y, -0.214), (x, y, -0.172), 0.0052, BRASS, 8)
    q.cone((x, y, -0.214), (x, y, -0.232), 0.0044, 0.0008, BRASS, 8)
box = q.out()

b = mesh(0)
keep = ~((b[0][:, 2] < -0.60) & (np.hypot(b[0][:, 0], b[0][:, 1] - Y) < 0.016))    # 原来的枪口装置裹进新枪管里，去掉
tri = b[4].reshape(-1, 3); b[4] = tri[keep[tri].all(1)].ravel()
body = [np.concatenate([b[k], ex[k]]) for k in range(4)] + [np.concatenate([b[4], ex[4] + len(b[0])])]

def write(path, parts):
    blob = b""; views = []; accs = []; meshes = []; nodes = []
    def put(a, tp, target):
        nonlocal blob
        blob += b"\0" * (-len(blob) % 4)
        views.append({"buffer": 0, "byteLength": a.nbytes, "byteOffset": len(blob), "target": target}); blob += a.tobytes()
        e = {"bufferView": len(views) - 1, "componentType": 5126 if a.dtype == np.float32 else 5123, "count": len(a) if a.ndim > 1 else a.size, "type": tp}
        if tp == "VEC3" and target == 34962: e["min"] = [float(x) for x in a.min(0)]; e["max"] = [float(x) for x in a.max(0)]
        accs.append(e); return len(accs) - 1
    for name, m in parts:
        at = {k: put(m[i].astype(np.float32), t, 34962) for i, (k, t) in enumerate((("POSITION", "VEC3"), ("NORMAL", "VEC3"), ("TEXCOORD_0", "VEC2"), ("TANGENT", "VEC4")))}
        meshes.append({"name": name, "primitives": [{"attributes": at, "indices": put(m[4].astype(np.uint16), "SCALAR", 34963)}]}); nodes.append({"mesh": len(meshes) - 1, "name": name})
    blob += b"\0" * (-len(blob) % 4)
    j = json.dumps({"asset": {"version": "2.0", "generator": "build_m80.py"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}], "nodes": nodes, "meshes": meshes, "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}).encode()
    j += b" " * (-len(j) % 4)
    open(path, "wb").write(struct.pack("<III", 0x46546C67, 2, 28 + len(j) + len(blob)) + struct.pack("<II", len(j), 0x4E4F534A) + j + struct.pack("<II", len(blob), 0x004E4942) + blob)

write(D + "m80.glb", [("body", body), ("mag", box)])

# 贴图
rng = np.random.default_rng(80)
SZ = 1024
def tex(name): return np.asarray(Image.open(D + name).convert("RGB").resize((SZ, SZ), Image.LANCZOS)).astype(float) / 255
col, orm = tex("k47_col.jpg"), tex("k47_orm.jpg")
def noise(h, w, k):
    a = rng.random((max(2, h // k), max(2, w // k)))
    return np.asarray(Image.fromarray((a * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)).astype(float) / 255
wood = np.clip((orm[..., 0] - orm[..., 2] - 0.35) * 5, 0, 1)[..., None]            # 不是金属的地方：木头和胶木
g = col.mean(2, keepdims=True)
grain = noise(SZ, SZ, 2)[..., None] * 0.02
col = col * (1 - wood) + wood * (0.10 + (g - g[wood > 0.5].mean()) * 0.35 + grain) * np.array([1.0, 1.0, 1.03])
orm[..., 1] = orm[..., 1] * (1 - wood[..., 0]) + wood[..., 0] * 0.62
def patch(r, base, rough, metal, wear):
    x0, y0, x1, y1 = [int(v * SZ) for v in (r[0] - .004, r[1] - .01, r[0] + r[2] + .004, r[1] + r[3] + .01)]
    h, w = y1 - y0, x1 - x0
    n = noise(h, w, 9) * .6 + noise(h, w, 2) * .4
    k = np.clip((noise(h, w, 14) * .5 + noise(h, w, 3) * .5 - (1 - wear)) * 6, 0, 1)
    for _ in range(int(w * h * wear / 260)):                  # 划痕
        a, l = rng.uniform(0, math.tau), rng.integers(4, 26)
        px, py = rng.integers(0, w), rng.integers(0, h)
        for t in range(l):
            X, Y_ = int(px + math.cos(a) * t), int(py + math.sin(a) * t)
            if 0 <= X < w and 0 <= Y_ < h: k[Y_, X] = max(k[Y_, X], .7)
    k = k[..., None]
    col[y0:y1, x0:x1] = (np.array(base) * (.82 + .36 * n[..., None])) * (1 - k) + np.array([.46, .45, .43]) * k
    orm[y0:y1, x0:x1] = np.stack([np.ones((h, w)), rough + .14 * n - .16 * k[..., 0], metal + (1 - metal) * k[..., 0]], 2)
patch(STEEL, (.235, .235, .245), .42, 1.0, .30)
patch(PAINT, (.245, .262, .165), .58, 0.0, .26)
bk = (slice(int(.60 * SZ), int(.80 * SZ)), slice(int(.05 * SZ), int(.17 * SZ)))      # 弹链：黄铜
col[bk] = np.array([.72, .54, .26]) * (.85 + .3 * noise(col[bk].shape[0], col[bk].shape[1], 3)[..., None]); orm[bk] = (1.0, .34, 1.0)
for a, nm in ((col, "col"), (orm, "orm")): Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(D + "m80_%s.jpg" % nm, quality=90)

# 剪影图标：和 K47 的一样大小比例，枪口朝左
ref = Image.open(D + "icon_k47.png")
P = np.concatenate([body[0][body[4]], box[0][box[4]]]).reshape(-1, 3, 3)
lo, hi = P.reshape(-1, 3).min(0), P.reshape(-1, 3).max(0)
W = 4 * ref.width; k = (W - 8) / (hi[2] - lo[2]); H = int((hi[1] - lo[1]) * k) + 8
im = Image.new("L", (W, H)); dr = ImageDraw.Draw(im)
for t in P: dr.polygon([(4 + (v[2] - lo[2]) * k, H - 4 - (v[1] - lo[1]) * k) for v in t], fill=255)
im = im.resize((W // 4, H // 4), Image.LANCZOS)
o = Image.new("RGBA", im.size, (255, 255, 255, 0)); o.putalpha(im); o.save(D + "icon_m80.png")
print("body", len(body[0]), "mag", len(box[0]), "tris", len(P), ref.mode, ref.size, o.size)
