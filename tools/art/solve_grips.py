"""求解双手握姿：把武器做成有符号距离场，用最小二乘让指腹、掌心贴住表面且不穿模。
用法: python solve_grips.py [武器...]        结果合并写入 scripts/grips.gd
未知量是掌心位置和朝向、每节手指的弯曲、手指张开角、拇指四个角。双手持枪时先解右手，再把右手当作障碍解左手。
"""
import json, os, re, struct, sys, math, time
import numpy as np
import bpy
from mathutils.bvhtree import BVHTree
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
unit = lambda v: v / max(np.linalg.norm(v), 1e-9)

# ---------- glb ----------
CT = {5120: "i1", 5121: "u1", 5122: "i2", 5123: "u2", 5125: "u4", 5126: "f4"}; NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
def glb(p):
    b = open(os.path.join(ROOT, p), "rb").read(); n = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20 + n]); d = b[28 + n:]
    def acc(i):
        a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; t = np.dtype(CT[a["componentType"]]); c = NC[a["type"]]
        x = np.ndarray((a["count"], c), t, d, v.get("byteOffset", 0) + a.get("byteOffset", 0), (v.get("byteStride", 0) or t.itemsize * c, t.itemsize)).copy()
        return x / np.iinfo(t).max if a.get("normalized") else x
    return j, acc
def weapon(g, parts=None):
    j, acc = glb(f"assets/weapons/{g}.glb"); V, F, n = [], [], 0
    for nd in j["nodes"]:
        if "mesh" not in nd or (parts and nd["name"].split("_")[0].rstrip("0123456789") not in parts): continue
        for pr in j["meshes"][nd["mesh"]]["primitives"]:
            v = acc(pr["attributes"]["POSITION"]) + np.array(nd.get("translation", [0, 0, 0])); V.append(v); F.append(acc(pr["indices"]).reshape(-1, 3).astype(int) + n); n += len(v)
    return np.concatenate(V), np.concatenate(F)

# ---------- 手 ----------
class Hand:
    F = ("index", "middle", "ring", "pinky", "thumb")
    def __init__(s, k):
        j, acc = glb("assets/characters/arms_t.glb"); sk = j["skins"][0]; nm = [j["nodes"][i]["name"] for i in sk["joints"]]; ib = acc(sk["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
        s.J = {n: np.linalg.inv(m)[:3, 3] for n, m in zip(nm, ib)}; s.k = k; e = s.e = "rl"[k]
        V, N, F, W = [], [], [], []; n = 0
        for m in j["meshes"]:
            for pr in m["primitives"]:
                a = pr["attributes"]; v = acc(a["POSITION"]); w = np.zeros((len(v), len(nm))); q = acc(a["WEIGHTS_0"]).astype(float); ji = acc(a["JOINTS_0"])
                for c in range(4): np.add.at(w, (np.arange(len(v)), ji[:, c]), q[:, c])
                V.append(v); N.append(acc(a["NORMAL"])); W.append(w); F.append(acc(pr["indices"]).reshape(-1, 3).astype(int) + n); n += len(v)
        V, N, W, F = map(np.concatenate, (V, N, W, F)); s.bones = ["hand_" + e] + [f"{f}_0{i}_{e}" for f in s.F for i in (1, 2, 3)]
        col = [nm.index(b) for b in s.bones]; ok = W[:, col].sum(1) > .55; fk = ok[F].all(1); ids = np.unique(F[fk]); mp = -np.ones(len(V), int); mp[ids] = np.arange(len(ids))
        s.V, s.N, s.W, s.FA = V[ids], N[ids], W[ids][:, col], mp[F[fk]]; s.W /= s.W.sum(1, keepdims=True)
        J = lambda b: s.J[b + "_" + e]; h = J("hand"); s.h = h; s.hf = unit(J("middle_01") - h); n_ = unit(np.cross(s.hf, J("index_01") - J("pinky_01"))); s.hn = -n_ if n_ @ np.array([-h[0], 0, 0]) < 0 else n_
        s.ax = unit(np.cross(s.hf, s.hn)); s.tax = unit(np.cross(unit(J("thumb_03") - J("thumb_01")), s.hn)); s.sg = 1.0 if k == 0 else -1.0
        s.lu = np.linalg.norm(s.J["upperarm_" + e] - s.J["lowerarm_" + e]); s.lf = np.linalg.norm(s.J["lowerarm_" + e] - h)
        # 采样点：均匀抽 520 个；另取每节指腹与掌心作为接触点
        rng = np.random.RandomState(1); near = np.nonzero((s.V - h) @ s.hf > -.03)[0]; pick = [near[0]]; d = np.full(len(near), 9.)
        for _ in range(519): d = np.minimum(d, np.linalg.norm(s.V[near] - s.V[pick[-1]], axis=1)); pick.append(near[d.argmax()])
        s.S = np.array(pick); s.pad = []; s.pn = []
        def nearest(o, dr, bone):
            r = s.V - o; t = r @ dr; q = np.linalg.norm(r - t[:, None] * dr, axis=1) + (t < 0) * 1 + (s.W[:, bone] < .3) * 1; return int(q.argmin())
        for fi, f in enumerate(s.F):
            c = [J(f + "_01"), J(f + "_02"), J(f + "_03")]; g = np.array([v for v, w in zip(s.V, s.W) if w[1 + fi * 3 + 2] > .9]); ax = unit(c[2] - c[1]); tip = c[2] + ax * ((g - c[2]) @ ax).max(); c.append(tip)
            for i in range(3):
                a, b = c[i], c[i + 1]; d = unit(b - a); pn = s.hn if f != "thumb" else unit(unit((J("index_02") - c[2]) - d * ((J("index_02") - c[2]) @ d)) * .75 + s.hn * .5); pn = unit(pn - d * (pn @ d)); s.pad.append(nearest(a + (b - a) * (.52 if i < 2 else .50), pn, 1 + fi * 3 + i)); s.pn.append(pn)
        ac = unit(np.cross(s.hn, s.hf)); ac = ac if ac @ (J("index_01") - h) > 0 else -ac; s.ac = ac
        for u, v in ((.030, -.020), (.030, .020), (.055, -.018), (.055, .018), (.082, -.026), (.084, .0), (.082, .024)): s.pad.append(nearest(h + s.hf * u + ac * v, s.hn, 0)); s.pn.append(s.hn)
        s.pad.append(int(np.linalg.norm(s.V - (J("thumb_02") * .5 + J("index_01") * .5 - s.hf * .004), axis=1).argmin())); s.pn.append(s.hf)      # 虎口，序号 22
        s.pad = np.array(s.pad); s.pn = np.array(s.pn); s.P = np.concatenate([s.S, s.pad])
    @staticmethod
    def rot(a, t):
        c, s_ = math.cos(t), math.sin(t); x, y, z = a; C = 1 - c
        return np.array([[c + x * x * C, x * y * C - z * s_, x * z * C + y * s_], [y * x * C + z * s_, c + y * y * C, y * z * C - x * s_], [z * x * C - y * s_, z * y * C + x * s_, c + z * z * C]])
    def base(s, f, n):                        # 与 HumanRig.turn 一致
        def fr(d, p): d = unit(d); y = unit(p - d * (p @ d)); return np.stack([d, y, np.cross(d, y)], 1)
        return fr(np.array(f, float), np.array(n, float)) @ fr(s.hf, s.hn).T
    def bones_at(s, q, R0):
        """q: 掌心位置3 旋转向量3 弯曲12 张开4 拇指4"""
        a = np.linalg.norm(q[3:6]); R = (s.rot(q[3:6] / a, a) if a > 1e-9 else np.eye(3)) @ R0; w = q[:3] - R @ s.hf * .078 - R @ s.hn * .030; M = [(R, w - R @ s.h)]; rad = math.radians
        for fi, f in enumerate(s.F):
            pr = M[0]
            for i in range(3):
                if fi < 4: r = s.rot(s.ax, rad(q[6 + fi * 3 + i])); r = s.rot(s.hn, rad(q[18 + fi])) @ r if i == 0 else r
                elif i == 0: r = s.rot(s.hf, rad(q[22]) * s.sg) @ s.rot(s.hn, rad(q[23]) * s.sg)
                else: r = s.rot(s.tax, rad(q[23 + i]))
                c = s.J[f"{f}_0{i + 1}_{s.e}"]; pr = (pr[0] @ r, pr[0] @ (c - r @ c) + pr[1]); M.append(pr)
        return R, w, M
    def points(s, q, R0, idx):
        R, w, M = s.bones_at(q, R0); V, W = s.V[idx], s.W[idx]; X = np.zeros_like(V, float)
        for b, (r, t) in enumerate(M): X += W[:, b:b + 1] * (V @ r.T + t)
        return X, R, w, M

# ---------- 距离场 ----------
class Field:
    def __init__(s, meshes, c, half=.135, h=.0036):
        n = int(2 * half / h) + 1; s.o = np.array(c) - half; s.h = h; s.n = n; g = np.stack(np.meshgrid(*[np.arange(n)] * 3, indexing="ij"), -1).reshape(-1, 3) * h + s.o; D = np.full(len(g), .06)
        for V, F in meshes:
            lo, hi = s.o - .03, s.o + 2 * half + .03; T = V[F]; F = F[((T.max(1) > lo) & (T.min(1) < hi)).all(1)]
            if not len(F): continue
            t = BVHTree.FromPolygons(V.tolist(), F.tolist()); ok = ((g > V[F].reshape(-1, 3).min(0) - .035) & (g < V[F].reshape(-1, 3).max(0) + .035)).all(1)
            for i in np.nonzero(ok)[0]:
                p, nn, _, d = t.find_nearest(g[i], .05)
                if p is not None: D[i] = min(D[i], d if (g[i][0] - p[0]) * nn[0] + (g[i][1] - p[1]) * nn[1] + (g[i][2] - p[2]) * nn[2] >= 0 else -min(d, .02))
        s.D = D.reshape(n, n, n)
    def __call__(s, X):
        u = np.clip((X - s.o) / s.h, 0, s.n - 1.001); i = u.astype(int); f = u - i; r = 0
        for a in (0, 1):
            for b in (0, 1):
                for c in (0, 1): r = r + s.D[i[:, 0] + a, i[:, 1] + b, i[:, 2] + c] * (f[:, 0] if a else 1 - f[:, 0]) * (f[:, 1] if b else 1 - f[:, 1]) * (f[:, 2] if c else 1 - f[:, 2])
        return r

LO = np.array([-12, 0, 0] * 4 + [-9, -6, -9, -14] + [-25, -35, -15, -10], float); HI = np.array([88, 104, 68] * 4 + [9, 6, 9, 14] + [70, 45, 60, 75], float)
LO[18 - 6 + 0:18 - 6 + 4] = [-10, -6, -10, -14]
def solve(hand, field, p, f, n, curl, thumb, contact, goals=(), elbow=None, move=1.0, soft=.0012, iters=70, wc=1.0, starts=6, seed=0):
    """contact: 22 个接触点的权重（指腹 5x3 + 掌心 7）。goals: [(接触点序号, 目标位置, 指腹应朝向或 None, 权重)]"""
    best = None; rng = np.random.RandomState(seed)
    for i in range(starts):                   # 多起点，避免卡在局部最优
        dp, a, b = (np.zeros(3),) * 3 if i == 0 else (rng.uniform(-.012, .012, 3) * move, rng.uniform(-.16, .16, 3) * move, rng.uniform(-.16, .16, 3) * move)
        sc = 1.0 if i % 2 == 0 else .62; g = _solve(hand, field, p, f, n, curl, thumb, contact, goals, elbow, move, soft, iters, wc, p + dp, unit(np.array(f)) + a, unit(np.array(n)) + b, np.array(curl) * sc)
        if best is None or g["cost"] < best["cost"]: best = g
    print("    " + best["msg"]); return best
def _solve(hand, field, p, f, n, curl, thumb, contact, goals, elbow, move, soft, iters, wc, p1, f1, n1, curl1):
    R0 = hand.base(f, n); q = np.concatenate([p, [0, 0, 0], np.ravel(curl).astype(float), [0, 0, 0, 0], thumb]); q0 = q.copy(); nS = len(hand.S); contact = np.append(contact, 0) * wc
    scale = np.concatenate([[.01] * 3, [.15] * 3, [12.] * 16, [12.] * 4])
    def res(q):
        X, R, w, M = hand.points(q, R0, hand.P); d = field(X); r = [np.minimum(d[:nS] + soft, 0) * 420, np.minimum(d[nS:] + soft * 1.5, 0) * 500]
        c = d[nS:] + soft * .8; r.append(contact * 60 * c / np.sqrt(1 + (c / .018) ** 2))
        a = q[6:]; r.append(np.minimum(a - LO, 0) * .3); r.append(np.maximum(a - HI, 0) * .3); cu = q[6:18].reshape(4, 3); r.append((cu[:, 2] - .55 * cu[:, 1]) * .014); r.append((cu[1:] - cu[:-1])[:, :2].ravel() * .020 * (0 if hand.k == 0 else 1)); r.append((cu[2:] - cu[1:-1])[:, :2].ravel() * .018)
        r.append((q - q0)[6:18] * .0025); r.append(q[18:22] * .02); r.append((q - q0)[22:] * .008); r.append((q - q0)[:3] * 14 / move); r.append((q - q0)[3:6] * .55 / move)
        for i, t, face, wt in goals:
            r.append((X[nS + i] - t) * 130 * wt)
            if face is not None: b = 1 + i; r.append((M[b][0] @ hand.pn[i] - face) * .35 * wt)
        if elbow is not None:                 # 手腕别折得太厉害
            sh, pole = elbow; to = w - sh; L = np.linalg.norm(to); D = min(L, hand.lu + hand.lf - .004); nn = to / L; x = (hand.lu ** 2 - hand.lf ** 2 + D * D) / (2 * D); hh = math.sqrt(max(hand.lu ** 2 - x * x, 0)); sh2 = w - nn * D; el = sh2 + nn * x + unit(pole - nn * (pole @ nn)) * hh
            fd = unit(w - el); c = np.clip(fd @ (R @ hand.hf), -1, 1); ang = math.acos(c); r.append([max(ang - .45, 0) * 1.6, ang * .12])
        return np.concatenate([np.atleast_1d(x) for x in r])
    q[:3] = p1; Rd = hand.base(f1, n1) @ R0.T; an = math.acos(np.clip((np.trace(Rd) - 1) / 2, -1, 1)); q[3:6] = 0 if an < 1e-6 else np.array([Rd[2, 1] - Rd[1, 2], Rd[0, 2] - Rd[2, 0], Rd[1, 0] - Rd[0, 1]]) / (2 * math.sin(an)) * an; q[6:18] = np.ravel(curl1)
    lam = 1e-2; r = res(q); c = r @ r
    for it in range(iters):
        Jm = np.stack([(res(q + e) - r) / 1e-3 for e in np.diag(scale) * 1e-3], 1); A = Jm.T @ Jm; g = Jm.T @ r; ok = False
        for _ in range(10):
            st = -np.linalg.solve(A + lam * (np.diag(np.diag(A)) + 1e-4 * np.eye(len(q))), g) * scale; r2 = res(q + st)
            if r2 @ r2 < c: ok = True; break
            lam *= 4
        if not ok: break
        q = q + st; dc = c - r2 @ r2; r, c = r2, r2 @ r2; lam = max(lam * .3, 1e-6)
        if dc < c * 1e-4: break
    X, R, w, M = hand.points(q, R0, hand.P); d = field(X); q[6:] = np.clip(q[6:], LO - 2, HI + 2)
    msg = ("代价 %.2f  迭代 %d  最深穿入 %.1f mm  指腹间隙(mm) %s | 掌 %s" % (c, it + 1, -min(d.min(), 0) * 1000, (d[nS:nS + 15] * 1000).round().astype(int).reshape(5, 3).tolist(), (d[nS + 15:] * 1000).round().astype(int).tolist()))
    return dict(cost=c, msg=msg, p=q[:3], f=R @ hand.hf, n=R @ hand.hn, curl=q[6:18].reshape(4, 3), spread=q[18:22], thumb=q[22:26], q=q, R0=R0)

def posed(hand, g):
    X, *_ = hand.points(g["q"], g["R0"], np.arange(len(hand.V))); return X, hand.FA

# ---------- 任务 ----------
GRIP = ([[18, 22, 12], [62, 68, 34], [66, 70, 36], [70, 72, 38]], [10, 10, 20, 15]); FORE = ([[40, 44, 24], [44, 48, 26], [48, 50, 28], [52, 52, 30]], [10, 0, 5, 5])
FIST = ([[70, 74, 40], [72, 76, 42], [74, 78, 44], [76, 80, 46]], [35, 0, 25, 20]); WRAP = ([[52, 56, 30], [54, 58, 32], [56, 60, 32], [58, 62, 34]], [5, 0, 5, 5]); PINCH = ([[45, 35, 15], [48, 38, 18], [62, 62, 34], [68, 68, 38]], [25, 0, 15, 10])
# 各接触点权重：食 中 无 小 拇 各三节，掌心七点
WEB = {"k47": (.018, .024), "r4": (-.004, .060), "n96": (.033, .035), "s12": (.017, .035), "v10": (-.020, .046), "c9": (-.004, .010), "g9": (-.008, .029), "u45": (-.016, .034), "hawk": (-.012, .028)}
def cw(i, m, r, p, t, palm): return np.concatenate([np.ravel([i, m, r, p, t]), np.full(7, palm) if np.isscalar(palm) else palm])
V3 = lambda *a: np.array(a, float); BACK = V3(0, 0, 1)
TRIG = {"k47": (.020, -.057), "r4": (-.024, -.007), "n96": (.001, -.071), "s12": (-.018, -.076), "v10": (-.019, -.032), "c9": (.000, -.060), "g9": (-.015, -.055), "u45": (-.016, -.037), "hawk": (-.012, -.048)}
def consts():
    s = open(os.path.join(ROOT, "scripts/weapon_model.gd")).read(); v = open(os.path.join(ROOT, "scripts/viewmodel.gd")).read(); G = {}
    for m in re.finditer(r'^\t"(\w+)": \{(.*)\},?$', s, re.M): G[m[1]] = {k: V3(*map(float, x.split(","))) for k, x in re.findall(r"(\w+) = Vector3\(([^)]*)\)", m[2])}
    H = {m[1]: V3(*map(float, m[2].split(","))) for m in re.finditer(r'"(\w+)": Vector3\(([^)]*)\)', v[v.index("const HOLD"):v.index("var gun:")])}; return G, H
SHOULDER = [V3(.200, -.290, .100), V3(-.175, -.300, .040)]

def cyl(r, h, n=20):
    """沿 z 的圆柱（霰弹）"""
    a = np.arange(n) * 2 * math.pi / n; V = np.concatenate([np.stack([r * np.cos(a), r * np.sin(a), 0 * a + z], 1) for z in (-h / 2, h / 2)] + [[[0, 0, -h / 2], [0, 0, h / 2]]]); F = []
    for i in range(n): b = (i + 1) % n; F += [[i, b, b + n], [i, b + n, i + n], [2 * n, b, i], [2 * n + 1, i + n, b + n]]
    return V, np.array(F)
PALM = [.6, .8, .6, .8, .5, .7, .5]; ALL = lambda t=.8, p=PALM: cw([.7, .9, .9], [.7, 1, 1], [.7, 1, 1], [.6, .9, .9], [0, t * .7, t], p)
EXTRA = {}                                    # 预览时额外画的物体
def run(g, G, H, R, L):
    w = G[g]; out = {}; pist = g in ("g9", "u45", "hawk", "v10"); nade = g in ("he", "flash", "smoke", "molly", "inc"); mesh = weapon(g); rifle = g in ("k47", "r4", "n96", "s12", "c9"); EXTRA.clear()
    def elbow(k):
        s = 1 if k == 0 else -1; sh = SHOULDER[k] + (V3(.06 * s, -.27, -.06) if pist or nade or g == "knife" else 0) - H[g]; return sh, V3(.8 * s, -1, .15)
    if g in TRIG:
        ty, tz = TRIG[g]; st = g in ("s12", "n96"); c = V3(.010, w["grip"][1] + .004, tz + .100) if st else w["grip"] + V3(.008, 0, .006)
        d = V3(-.20, -.42, -.88) if st else V3(-.10, -.20, -1); th = [40, 10, 30, 25] if st else GRIP[1]
        out["r"] = solve(R, Field([mesh], c), c, d, V3(-1, .30 if st else .05, -.10), GRIP[0], th, cw([.3, 0, 0], [.7, 1, 1], [.7, 1, 1], [.6, .9, .9], [0, .6, 1.], [.5, .8, .5, .8, .5, .7, .5]), goals=[(2, V3(.001, ty, tz), None, 1.0), (22, V3(.004, *WEB[g]), None, .55)] + ([(14, V3(-.022, -.030, -.004), None, .5)] if g == "v10" else []), elbow=elbow(0), starts=10)
    if pist:
        c = w["fore"] + V3(-.028, -.006, -.026)
        out["l"] = solve(L, Field([mesh, posed(R, out["r"])], c), c, V3(.42, -.50, -.85), V3(1, .10, .35), *WRAP, cw([.6, 1, 1], [.6, 1, 1], [.6, 1, 1], [.6, 1, 1], [0, .6, 1.], [.6, .6, .5, .6, .4, .5, .4]), elbow=elbow(1), move=1.3, starts=10)
    if rifle:
        c = w["fore"] + V3(-.008, 0, 0); X, _ = mesh; q = X[np.abs(X[:, 2] - c[2] + .03) < .05]; th = V3(q[:, 0].min(), np.median(q[:, 1]) if g != "s12" else -.002, c[2] - .040)      # 拇指沿护木左侧朝前
        out["l"] = solve(L, Field([mesh], c), c, V3(.62, .30, -.75), V3(.30, .92, .20), *FORE, ALL(), elbow=elbow(1), move=1.5, starts=12, goals=[(14, th, None, .45)])
    if g in ("k47", "r4", "v10", "c9"):             # 从左侧攥住弹匣下半截
        c = dict(k47=V3(-.006, -.095, -.215), r4=V3(-.006, -.105, -.100), v10=V3(-.006, -.175, .008), c9=V3(-.006, -.100, .066))[g]
        out["m"] = solve(L, Field([mesh], c), c, V3(.35, .30, -.88), V3(.95, .10, .30), *FORE, ALL(), elbow=elbow(1), move=1.5, starts=10)
    if g in ("n96", "g9", "u45", "hawk"):     # 掌心托住弹匣底
        b = weapon(g, ["mag"])[0] if g in ("g9", "hawk") else None; y = -.024 if g == "n96" else (b[:, 1].min() if b is not None else -.095); z = -.158 if g == "n96" else (b[b[:, 1] < y + .01][:, 2].mean() if b is not None else .042)
        c = V3(-.004, y + .012, z + .005)
        out["m"] = solve(L, Field([mesh], c), c, V3(.50, .15, -.85), V3(.10, 1, .10), [[24, 30, 16], [28, 34, 18], [32, 38, 20], [36, 42, 22]], [15, 0, 10, 10], cw([0, 0, .3], [0, 0, .3], [0, 0, .3], [0, 0, .3], [0, 0, .5], [.6, .8, 1, 1, .8, 1, .8]), elbow=elbow(1), starts=8)
    if g == "s12":                            # 三指捏住霰弹，弹头朝前；坐标以弹为原点
        EXTRA["m"] = cyl(.0098, .072); f = Field([EXTRA["m"]], V3(0, -.02, .03)); sh, pole = elbow(1)
        out["m"] = solve(L, f, V3(-.012, -.030, .055), V3(.45, .40, -.80), V3(.25, .95, .10), *PINCH, cw([0, .3, 1], [0, .3, 1], [0, 0, 0], [0, 0, 0], [0, .3, 1], 0), elbow=(sh - V3(-.03, -.05, -.17), pole), goals=[(2, V3(.0098, .001, -.004), None, .5), (5, V3(.006, -.0085, .008), None, .4), (14, V3(-.0098, .002, .006), None, .5)], move=1.6, starts=10)
    if g == "n96":                            # 拇指食指捏住枪机柄（枪机已旋起、后拉一半时求解，数据相对柄头）
        V, F = weapon(g, ["slide"]); b = V3(0, .067, 0); r = Hand.rot(V3(0, 0, 1), math.radians(62)); k0 = V[V[:, 0] > V[:, 0].max() - .012].mean(0); V2 = (V - b) @ r.T + b + V3(0, 0, .042); k1 = r @ (k0 - b) + b + V3(0, 0, .042); print("    枪机柄头", k0.round(4), "->", k1.round(4))
        out["b"] = o = solve(R, Field([weapon(g, ["body"]), (V2, F)], k1), k1 + V3(.02, -.01, .055), V3(-.35, .10, -.92), V3(-.85, -.45, .10), *PINCH, cw([0, .5, 1], [0, .3, .8], [0, 0, 0], [0, 0, 0], [0, .3, 1], 0), elbow=elbow(0), goals=[(2, k1 + V3(.004, .004, -.009), None, .5), (14, k1 + V3(-.002, 0, .010), None, .5)], move=1.8, starts=10); o["rel"] = k1
    if g == "r4":                             # 左手食中指勾住拉机柄左翼，拇指抵在后面；数据相对拉机柄
        V, F = weapon(g, ["slide"]); k1 = V3(0, .063, .071); d = V3(0, 0, .03)
        out["k"] = o = solve(L, Field([weapon(g, ["body"]), (V + d, F)], k1 + d + V3(-.03, .02, 0)), k1 + d + V3(-.052, .022, .040), V3(.72, -.10, -.68), V3(.35, -.90, -.20), *PINCH, cw([0, .4, 1], [0, .3, 1], [0, 0, 0], [0, 0, 0], [0, .3, 1], 0), elbow=elbow(1), goals=[(2, k1 + d + V3(-.013, 0, -.006), None, .6), (14, k1 + d + V3(-.015, .001, .007), None, .6)], move=1.8, starts=12); o["rel"] = k1 + d
    if g == "knife":
        out["r"] = solve(R, Field([mesh], w["grip"]), V3(.006, .002, .034), V3(-.62, .60, -.42), V3(-.72, -.66, .10), *FIST, ALL(1.5, [.6, 1, 1, 1, .8, 1, .8]), elbow=elbow(0), move=2., starts=14, goals=[(14, V3(-.006, .016, .004), None, .5), (2, V3(-.004, -.011, .010), None, .5), (5, V3(-.002, -.011, .030), None, .4), (1, V3(-.013, .002, .008), None, .3)])
    if nade:
        out["r"] = solve(R, Field([mesh], w["grip"]), w["grip"] + V3(.018, 0, .008), V3(-.35, .25, -.88), V3(-.92, -.10, -.35), [[50, 45, 24], [52, 46, 24], [54, 48, 26], [58, 52, 28]], [40, 0, 20, 15], ALL(1., [.6, 1, 1, 1, .8, 1, .8]), elbow=elbow(0), move=2., starts=12)
    if g == "bomb":
        for k, h, e in ((0, R, 1), (1, L, -1)):
            c = V3(.118 * e, -.030, .035); out["rl"[k]] = solve(h, Field([mesh], c), c, V3(-.18 * e, .02, -1), V3(-.80 * e, .60, 0), [[25, 40, 20], [28, 42, 22], [30, 44, 24], [34, 46, 26]], [25, 0, 15, 10], ALL(), elbow=elbow(k), move=1.6, starts=10)
        c = V3(.02, .050, .02); X = Field([mesh], c)
        out["b"] = solve(R, X, V3(.045, .085, .060), V3(-.25, -.40, -.88), V3(-.15, -.90, .35), [[22, 24, 12], [62, 70, 38], [66, 74, 40], [70, 76, 42]], [40, 0, 30, 25], cw(0, 0, 0, 0, 0, 0) if False else np.zeros(22), elbow=elbow(0), goals=[(2, V3(.0, mesh[0][np.hypot(mesh[0][:, 0], mesh[0][:, 2] + .01) < .03][:, 1].max(), -.01), None, 1.)], move=1.5)
    return out
def fmt(o):
    v = lambda a, n=4: "Vector3(" + ", ".join(f"{x:.{n}f}" for x in a) + ")"
    return "[%s, %s, %s, %s, %s]" % (v(o["p"] - o.get("rel", 0)), v(o["f"]), v(o["n"]), str([[round(float(x), 1) for x in c] + ([round(float(o["spread"][i]), 1)]) for i, c in enumerate(o["curl"])]), str([round(float(x), 1) for x in o["thumb"]]))
def preview(g, o, hold, R, L, d):
    """点云渲染：左、右、下、第一人称四个视角"""
    from PIL import Image
    if set(o) & {"m", "b", "k"} and "_" not in g:
        for k in [k for k in o if k in "mbk"]: preview(g + "_" + k, {k: o[k]}, hold, R, L, d)
        o = {k: x for k, x in o.items() if k in "rl"}
    if g in ("k47", "r4", "n96", "s12", "c9"): preview(g + "_l", {"l": o["l"]}, hold, R, L, d); o = {"r": o["r"]}
    tag, g = g, g.split("_")[0]
    Ms = [(*(EXTRA["m"] if tag == "s12_m" else weapon(g)), (150, 150, 160))]; rng = np.random.RandomState(0)
    for k, x in o.items(): Ms.append((*posed(R if k[0] in "rb" else L, x), (225, 160, 90) if k[0] in "rb" else (120, 190, 120)))
    P, C, N = [], [], []
    for V, F, c in Ms:
        T = V[F]; n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); A = np.linalg.norm(n, axis=1); i = rng.choice(len(F), 500000, p=A / A.sum()); a, b = np.sqrt(rng.rand(500000)), rng.rand(500000)
        P.append((1 - a)[:, None] * T[i, 0] + (a * (1 - b))[:, None] * T[i, 1] + (a * b)[:, None] * T[i, 2]); N.append(n[i] / A[i][:, None]); C.append(np.tile(c, (500000, 1)))
    P, N, C = map(np.concatenate, (P, N, C)); c0 = np.mean([x["p"] for x in o.values()], 0); ims = []
    for nm, view, up in (("l", V3(-1, .1, .1), V3(0, 1, 0)), ("r", V3(1, .1, .1), V3(0, 1, 0)), ("b", V3(-.5, -.8, .3), V3(0, 1, 0)), ("fp", None, V3(0, 1, 0))):
        S_ = 560
        if view is not None:
            z = unit(view); x = unit(np.cross(up, z)); y = np.cross(z, x); Q = P - c0; u, v, dep = Q @ x, Q @ y, Q @ z; k = S_ / .34; px, py = (S_ / 2 + u * k).astype(int), (S_ / 2 - v * k).astype(int)
        else:
            x, y, z = np.eye(3); Q = P + hold; f_ = S_ / 2 / math.tan(math.radians(29)) * 1.5; px, py, dep = (S_ * .32 + Q[:, 0] / -Q[:, 2] * f_).astype(int), (S_ * .15 - Q[:, 1] / -Q[:, 2] * f_).astype(int), Q[:, 2]
        ok = (px >= 0) & (px < S_) & (py >= 0) & (py < S_) & ((dep < -.05) | (view is not None)); o_ = np.argsort(dep[ok]); im = np.full((S_, S_, 3), 40, np.uint8); l = unit(x * -.4 + y * .7 + z * .6); im[py[ok][o_], px[ok][o_]] = (C[ok] * (.35 + .65 * np.abs(N[ok] @ l))[:, None])[o_]; ims.append(im)
    Image.fromarray(np.concatenate(ims, 1)).save(os.path.join(d, f"pv_{tag}.png"))

if __name__ == "__main__":
    G, H = consts(); R, L = Hand(0), Hand(1); names = sys.argv[1:] or list(H); res = {}

    def job(g):
        t = time.time(); print(g); o = run(g, G, H, R, L)
        if os.environ.get("PREVIEW"): preview(g, o, H[g], R, L, os.environ["PREVIEW"])
        print("   %s %.1f s" % (g, time.time() - t), flush=True); return {k: fmt(x) for k, x in o.items()}
    import multiprocessing as mp
    with mp.get_context("fork").Pool(4) as pool: res = dict(zip(names, pool.map(job, names, 1)))
    if not os.environ.get("PREVIEW"):         # 写回数据文件；没重算的武器保留原值
        q = os.path.join(ROOT, "scripts/grips.gd"); old = dict(re.findall(r'^\t"(\w+)": (\{.*\}),$', open(q).read(), re.M)) if os.path.exists(q) else {}
        for g, x in res.items(): old[g] = "{" + ", ".join(f"{k} = {v}" for k, v in x.items()) + "}"
        open(q, "w").write("class_name Grips\nextends RefCounted\n## 双手握姿，由 tools/art/solve_grips.py 求出，不要手改。每项：[掌心位置, 掌骨方向, 掌心朝向, 四指弯曲(各三节 + 张开), 拇指]，武器空间。\n## r 右手 l 左手 m 左手拿弹匣（s12 为捏霰弹，相对弹） b 右手拉枪机（相对柄头）或按炸弹键盘 k 左手拉机柄（相对柄）\n\nconst D := {\n" + "".join(f'\t"{g}": {old[g]},\n' for g in H if g in old) + "}\n")
