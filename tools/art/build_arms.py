"""第一人称手臂：战术手套（人体手部网格 + 护指、指节护板、缝线、腕带）和布料模拟的袖子。
用法: python build_arms.py 素材目录 输出目录 arms_t arms_c [--preview]
护具边缘不靠网格，而是把“到边缘的距离”存成顶点属性，在材质里取阈值，所以贴图里边缘是锐利的。
"""
import sys, os, math
ARGS = sys.argv[:]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.argv = ARGS[:3]
from build_character import *
from build_character import OUT, SRC
import build_character as BC
PREVIEW = "--preview" in ARGS
NAMES = [a for a in ARGS[3:] if a[0] != "-"]
FN = ("index", "middle", "ring", "pinky")
unit = lambda v: v / max(np.linalg.norm(v), 1e-9)
def ss(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

# ---------- 右手坐标（左手镜像 x 后套用同一套公式） ----------
J = lambda b: np.array(joint(rig[b])) if isinstance(b, str) and b in rig else None
def jh(b): return np.array(joint(rig[b + "_r"]["head"]))
def jt(b): return np.array(joint(rig[b + "_r"]["tail"]))
WR = jh("hand"); EL = jh("lowerarm"); UP = jh("upperarm")
HF = unit(jh("middle_01") - WR)
AC = jh("index_01") - jh("pinky_01")
HN = unit(np.cross(HF, AC));  HN = HN if HN[0] < 0 else -HN            # 掌心朝向（右手垂下时朝身体，-x）
AX = unit(AC - HF * (AC @ HF))                                       # 小指 -> 食指
AD = unit(WR - EL)                                                    # 肘 -> 腕
CH = {f: [jh(f + "_01"), jh(f + "_02"), jh(f + "_03"), jt(f + "_03")] for f in FN + ("thumb",)}

def fields(P, N, FW):
    """每个顶点的材质场。P 位置、N 平滑法线、FW 各手指权重和 (n,5)"""
    n = len(P); D = {}
    q = N @ HN; along = (P - WR) @ HF; pad = np.full(n, .02); jc = np.full(n, .05); fin = np.zeros(n)
    for k, f in enumerate(FN + ("thumb",)):
        c = CH[f]; m = FW[:, k] > .5
        if f == "thumb":
            d = unit(c[3] - c[1]); g = CH["index"][1] - c[2]; pal = unit(unit(g - d * (g @ d)) * .75 + HN * .5)
        best = np.full(n, 9.); sg = np.zeros(n, int); tt = np.zeros(n)
        for i in range(3):                      # 离哪一节最近
            a, b = c[i], c[i + 1]; e = b - a; t = np.clip(((P - a) @ e) / (e @ e), 0, 1); r = np.linalg.norm(P - a - t[:, None] * e, axis=1)
            w = r < best - 1e-9; best[w] = r[w]; sg[w] = i; tt[w] = t[w]
        L0 = 0
        for i in range(3):
            a, b = c[i], c[i + 1]; e = unit(b - a); L = np.linalg.norm(b - a); s = m & (sg == i)
            pn = pal if f == "thumb" else HN; pn = unit(pn - e * (pn @ e)); sd = np.cross(e, pn)
            v = P[s] - a; ax = v @ e; rv = v - ax[:, None] * e; r = np.linalg.norm(rv, axis=1)
            ang = np.arctan2(rv @ sd, -(rv @ pn)); qq = N[s] @ pn
            if f == "thumb":                    # 拇指根部与手掌平滑相接
                b_ = ss(.35, .95, FW[s, 4]) * (ss(.1, .8, ax / L) if i == 0 else 1); q[s] = q[s] * (1 - b_) + qq * b_
            else: q[s] = qq
            along[s] = ax + L0; fin[s] = 1
            jc[s] = np.minimum(np.abs(ax) if i > (1 if f == "thumb" else 0) else .05, np.abs(L - ax) if i < 2 and not (f == "thumb" and i == 0) else .05)
            if i < 2 and not (f == "thumb" and i == 0) or (f == "thumb" and i == 2 and False):
                hl, hw, cr = L * .5 - .0052, .0066 if f != "pinky" else .0055, .0028
                mid = L * .5 + (.004 if i == 0 and f != "thumb" else 0)
                if i == 0 and f != "thumb": hl -= .003
                x = np.abs(ax - mid) - hl + cr; y = np.abs(ang * r) - hw + cr
                sdf = np.hypot(np.maximum(x, 0), np.maximum(y, 0)) + np.minimum(np.maximum(x, y), 0) - cr
                pad[s] = np.minimum(pad[s], sdf)
            L0 += L
    # 指节护板：沿四个指根连线
    K = np.array([CH[f][0] for f in FN]); kx = (K - WR) @ AX; ky = (K - WR) @ HF; o = np.argsort(kx)
    x = (P - WR) @ AX; y = (P - WR) @ HF - np.interp(x, kx[o], ky[o])
    x0, x1 = kx.min() - .0075, kx.max() + .0070; cx, hx = (x0 + x1) / 2, (x1 - x0) / 2; cr = .006
    ax, ay = np.abs(x - cx) - hx + cr, np.abs(y + .006) - .0150 + cr
    knu = np.hypot(np.maximum(ax, 0), np.maximum(ay, 0)) + np.minimum(np.maximum(ax, ay), 0) - cr
    dors = -(N @ HN); knu = np.where((dors > .12) & (FW[:, 4] < .3), knu, .02)
    near = np.min(np.abs(x[:, None] - kx[None]), 1)
    D["knu"], D["knr"] = knu, near
    # 手背上的条形护垫（护板之后）
    xx = np.abs(np.abs(x - cx) - .0125) - .0072; yy = np.abs(y + .044) - .0165; cr = .003
    bk = np.hypot(np.maximum(xx + cr, 0), np.maximum(yy + cr, 0)) + np.minimum(np.maximum(xx, yy) + cr, 0) - cr
    D["bak"] = np.where((dors > .35) & (fin < .5), bk, .02)
    # 掌根加厚层
    h = (P - WR) @ HF; e1 = np.hypot((x - cx + .021) / .0165, (h - .030) / .030) - 1; e2 = np.hypot((x - cx - .018) / .020, (h - .030) / .026) - 1
    D["heel"] = np.where(N @ HN > .1, np.minimum(e1, e2) * .016, .02)
    s = (P - WR) @ AD; D["cuf"] = s
    D["pad"], D["q"], D["jc"], D["aln"], D["fin"] = pad, q, jc, along, fin
    a = P - WR - s[:, None] * AD; dd = unit(-HN - AD * (-HN @ AD)); sd = np.cross(AD, dd)
    D["arg"] = np.arctan2(a @ sd, a @ dd) * .032                       # 绕手腕的弧长
    return D

def glove_mesh():
    p = Part(); p.name = "gloves"; p.texel = 1.0; p.ratio = 1.0
    P = world(bv); keep = []
    for f in bfaces:
        if f[2] != "body": continue
        c = P[f[0]].mean(0)
        if abs(c[0]) < .40: continue
        q = c * [np.sign(c[0]), 1, 1]
        if (q - WR) @ AD > -.062: keep.append(f)
    p.v, p.uv, p.w, p.f = P, bvt, W, keep
    return p

def laplace(V, E, it, lam, w=None):
    V = V.copy(); deg = np.bincount(E.ravel(), minlength=len(V)).astype(float)
    for _ in range(it):
        S = np.zeros_like(V); np.add.at(S, E[:, 0], V[E[:, 1]]); np.add.at(S, E[:, 1], V[E[:, 0]])
        d = S / np.maximum(deg, 1)[:, None] - V; V += d * lam * (1 if w is None else w[:, None])
    return V

def mesh_arrays(o):
    me = o.data; V = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", V); V = V.reshape(-1, 3)
    E = np.empty(len(me.edges) * 2, int); me.edges.foreach_get("vertices", E); return V, E.reshape(-1, 2)
def vnormals(o):
    o.data.update(); N = np.empty(len(o.data.vertices) * 3); o.data.vertices.foreach_get("normal", N); return N.reshape(-1, 3)
def weights(o):
    g = {x.index: BN.index(x.name) for x in o.vertex_groups}; Q = np.zeros((len(o.data.vertices), len(BN)))
    for v in o.data.vertices:
        for e in v.groups: Q[v.index, g[e.group]] = e.weight
    return Q
def attr(o, name, a):
    x = o.data.attributes.new(name, "FLOAT", "POINT"); x.data.foreach_set("value", np.asarray(a, np.float32))

def sculpt(o):
    """细分后的手套：抹平指甲，垫出厚度，写入材质场"""
    V, E = mesh_arrays(o); Q = weights(o); sd = np.sign(V[:, 0]); mir = np.stack([sd, np.ones_like(sd), np.ones_like(sd)], 1)
    P = V * mir
    tip = np.zeros(len(P))
    for f in FN + ("thumb",):
        a, b = CH[f][2], CH[f][3]; e = b - a; t = ((P - a) @ e) / (e @ e); r = np.linalg.norm(P - a - np.clip(t, 0, 1.3)[:, None] * e, axis=1)
        tip = np.maximum(tip, ss(.15, .45, t) * (r < .018))
    N0 = vnormals(o); P0 = V.copy()
    V = laplace(V, E, 14, .5, tip); V = laplace(V, E, 3, .35)
    o.data.vertices.foreach_set("co", V.ravel()); N = vnormals(o)
    lost = np.maximum(((P0 - V) * N0).sum(1), 0); V = V + N * np.minimum(lost, .003)[:, None]      # 补回平滑损失的体积
    o.data.vertices.foreach_set("co", V.ravel()); N = vnormals(o)
    Ns = N.copy()
    for _ in range(5):
        S = Ns.copy(); np.add.at(S, E[:, 0], Ns[E[:, 1]]); np.add.at(S, E[:, 1], Ns[E[:, 0]]); Ns = S / np.maximum(np.linalg.norm(S, axis=1, keepdims=True), 1e-9)
    FW = np.stack([sum(Q[:, BN.index(f"{f}_0{i}_{s}")] for i in (1, 2, 3) for s in "lr") for f in FN + ("thumb",)], 1)
    D = fields(V * mir, Ns * mir, FW); s = D["cuf"]
    for _ in range(10):                          # 掌背分界线理顺
        S = np.zeros(len(V)); np.add.at(S, E[:, 0], D["q"][E[:, 1]]); np.add.at(S, E[:, 1], D["q"][E[:, 0]]); D["q"] = D["q"] * .5 + .5 * S / np.maximum(np.bincount(E.ravel(), minlength=len(V)), 1)
    soft = lambda x, w=.0016: 1 - ss(-w, w * .4, x)
    kn = soft(D["knu"], .003)
    h = .0013 + .0015 * soft(D["pad"]) + kn * (.0034 + .0030 * np.exp(-(D["knr"] / .0062) ** 2)) + .0013 * soft(D["bak"]) + .0006 * soft(D["heel"], .003)
    strap = ss(-.0315, -.0300, s) * (1 - ss(-.0095, -.0080, s)); hem = 1 - ss(-.0590, -.0570, s)
    h += .0016 * strap + .0015 * hem + .0030 * ss(-.028, -.050, s)
    h -= .0011 * np.exp(-(D["jc"] / .0022) ** 2) * (D["q"] > .1) * D["fin"]
    V = V + Ns * h[:, None]; V = laplace(V, E, 1, .2)
    o.data.vertices.foreach_set("co", V.ravel()); o.data.update()
    for k, a in D.items(): attr(o, k, a)

def glove_mat(back, palm, guard, thread, dust):
    m = bpy.data.materials.new("gloves"); m.use_nodes = True; nt = m.node_tree; N, L = nt.nodes, nt.links; N.clear()
    def nd(t, **k):
        n = N.new(t); [setattr(n, a, b) for a, b in k.items()]; return n
    def ma(op, a, b=None, c=None, clamp=False):
        n = nd("ShaderNodeMath", operation=op, use_clamp=clamp)
        for i, x in enumerate((a, b, c)):
            if x is None: continue
            if isinstance(x, (int, float)): n.inputs[i].default_value = x
            else: L.new(x, n.inputs[i])
        return n.outputs[0]
    def mix(f, a, b, blend="MIX", rgb=True):
        n = nd("ShaderNodeMix", data_type="RGBA" if rgb else "FLOAT", blend_type=blend) if rgb else nd("ShaderNodeMix", data_type="FLOAT")
        for i, x in zip((0, 6, 7) if rgb else (0, 2, 3), (f, a, b)):
            if isinstance(x, (tuple, list)): n.inputs[i].default_value = (*x[:3], 1)
            elif isinstance(x, (int, float)): n.inputs[i].default_value = x
            else: L.new(x, n.inputs[i])
        return n.outputs[2 if rgb else 0]
    def step(a, b, x):                          # 平滑阶梯，a<b 上升
        n = nd("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP"); L.new(x, n.inputs[0]); n.inputs[1].default_value = a; n.inputs[2].default_value = b; return n.outputs[0]
    inv = lambda x: ma("SUBTRACT", 1.0, x)
    A = {k: nd("ShaderNodeAttribute", attribute_name=k).outputs["Fac"] for k in ("knu", "knr", "bak", "heel", "cuf", "pad", "q", "jc", "aln", "fin", "arg")}
    tc = nd("ShaderNodeTexCoord").outputs["Object"]
    def tex(fab, scale):
        mp = nd("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (scale,) * 3; L.new(tc, mp.inputs[0]); d = os.path.join(SRC, "acg", fab, fab + "_1K-JPG_"); r = []
        for k in ("Color", "Displacement"):
            im = bpy.data.images.load(d + k + ".jpg", check_existing=True); im.colorspace_settings.name = "Non-Color"
            n = nd("ShaderNodeTexImage", image=im, projection="BOX", projection_blend=.25); L.new(mp.outputs[0], n.inputs[0]); r.append(n.outputs[0])
        mean = float(np.asarray(Image.open(d + "Color.jpg").convert("L").resize((64, 64)), float).mean() / 255)
        b = nd("ShaderNodeRGBToBW"); L.new(r[0], b.inputs[0]); return ma("DIVIDE", b.outputs[0], mean), r[1]
    def noise(s, d=4):
        n = nd("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = s; n.inputs["Detail"].default_value = d; L.new(tc, n.inputs["Vector"]); return n.outputs[0]
    def grey(x, k=1.0):
        x = ma("ADD", ma("MULTIPLY", ma("SUBTRACT", x, 1.0), k), 1.0); n = nd("ShaderNodeCombineColor"); [L.new(x, n.inputs[i]) for i in range(3)]; return n.outputs[0]
    fabC, fabH = tex("Fabric030", 13.0); leaC, leaH = tex("Leather026", 9.0); rubC, rubH = tex("Leather037", 12.0)
    n1, n2, n3 = noise(30), noise(160, 3), noise(9)
    # 区域
    isP = step(.02, .10, A["q"]); isPad = inv(step(-.0004, .0001, A["pad"])); isK = inv(step(-.0004, .0001, A["knu"])); isB = inv(step(-.0004, .0001, A["bak"])); isH = ma("MULTIPLY", inv(step(-.0004, .0002, A["heel"])), isP)
    s = A["cuf"]; isS = ma("MULTIPLY", step(-.0312, -.0306, s), inv(step(-.0090, -.0084, s))); isHem = inv(step(-.0585, -.0578, s))
    c = mix(0.0, back, back); c = mix(1.0, c, grey(fabC, .9), "MULTIPLY")
    pl = mix(1.0, mix(0.0, palm, palm), grey(leaC, .8), "MULTIPLY"); c = mix(isP, c, pl)
    c = mix(isH, c, mix(1.0, pl, (.78, .76, .74), "MULTIPLY"))
    soft = tuple(x * .62 for x in back); sp = mix(1.0, mix(0.0, soft, soft), grey(rubC, .7), "MULTIPLY"); c = mix(isPad, c, sp); c = mix(isB, c, sp)
    gd = mix(1.0, mix(0.0, guard, guard), grey(ma("ADD", .85, ma("MULTIPLY", n2, .3))), "MULTIPLY"); c = mix(isK, c, gd)
    st = mix(1.0, mix(0.0, soft, soft), grey(fabC, .8), "MULTIPLY"); c = mix(isS, c, st); c = mix(isHem, c, st)
    # 缝线：掌背交界、护具外沿、腕带边
    def line(x, at, w): return inv(step(0.0, w, ma("ABSOLUTE", ma("SUBTRACT", x, at))))
    dash = lambda t, per=.0030: step(.30, .42, ma("PINGPONG", ma("DIVIDE", t, per), 1.0))
    seam = ma("MULTIPLY", line(A["q"], .06, .055), step(-.004, .002, ma("ADD", s, .0)))
    # 护具周围：凹槽 + 一圈明线
    groove = 0.0; sew = 0.0
    for k, on in (("pad", 1), ("bak", 1), ("heel", isP)):
        g = line(A[k], .0004, .0007); t = line(A[k], -.0017, .00042)
        if on != 1: g, t = ma("MULTIPLY", g, on), ma("MULTIPLY", t, on)
        groove = ma("MAXIMUM", g, groove); sew = ma("MAXIMUM", t, sew)
    groove = ma("MAXIMUM", groove, line(A["knu"], .0004, .0009))
    sew = ma("MULTIPLY", sew, dash(ma("ADD", A["aln"], ma("MULTIPLY", A["arg"], .7))))
    for at in (-.0290, -.0108): sew = ma("MAXIMUM", sew, ma("MULTIPLY", line(s, at, .00042), dash(A["arg"])))
    ps = ma("MAXIMUM", line(A["q"], .20, .035), line(A["q"], -.08, .035)); ps = ma("MULTIPLY", ma("MULTIPLY", ps, dash(A["aln"])), ma("MULTIPLY", step(.0, .004, s), inv(isK))); sew = ma("MAXIMUM", sew, ma("MULTIPLY", ps, .8))
    edge = line(s, -.0308, .0008); edge = ma("MAXIMUM", edge, line(s, -.0087, .0008)); groove = ma("MAXIMUM", groove, edge)
    # 护板上的横向防滑棱
    rib = ma("MULTIPLY", isK, ma("MULTIPLY", step(.5, .8, ma("PINGPONG", ma("DIVIDE", A["knr"], .0032), 1.0)), step(.0058, .0072, A["knr"])))
    c = mix(ma("MULTIPLY", seam, .75), c, (.006, .005, .005)); c = mix(ma("MULTIPLY", groove, .7), c, (.006, .005, .005)); c = mix(sew, c, thread)
    # 魔术贴：腕带末端毛面
    vel = ma("MULTIPLY", isS, ma("MULTIPLY", step(.004, .0045, A["arg"]), inv(step(.030, .0305, A["arg"])))); c = mix(ma("MULTIPLY", vel, .6), c, tuple(x * .4 for x in back))
    # 磨损与灰
    wear = ma("MULTIPLY", ma("MAXIMUM", line(A["pad"], -.0006, .0009), line(A["knu"], -.0010, .0014)), step(.45, .70, n1)); c = mix(ma("MULTIPLY", wear, .35), c, tuple(min(1, x * 2.6 + .03) for x in back))
    c = mix(1.0, c, grey(ma("ADD", .86, ma("MULTIPLY", n3, .28))), "MULTIPLY")
    c = mix(ma("MULTIPLY", ma("MULTIPLY", step(.40, .80, n1), step(.35, .65, n3)), dust), c, (.34, .25, .155))
    ao = nd("ShaderNodeAmbientOcclusion", samples=8); ao.inputs["Distance"].default_value = .012
    c = mix(ma("MULTIPLY", inv(ao.outputs[1]), .75, clamp=True), c, (.004, .003, .003))
    # 粗糙度
    r = mix(isP, .90, ma("SUBTRACT", .80, ma("MULTIPLY", leaC, .06)), rgb=False); r = mix(ma("MAXIMUM", isPad, isB), r, .66, rgb=False); r = mix(isK, r, ma("ADD", .40, ma("MULTIPLY", n1, .16)), rgb=False); r = mix(sew, r, .8, rgb=False)
    r = ma("ADD", r, ma("MULTIPLY", ma("SUBTRACT", n1, .5), .12), clamp=True)
    # 起伏（单位：米）
    bend_ = ma("MULTIPLY", inv(step(.004, .009, A["jc"])), A["fin"]); wr = ma("MULTIPLY", ma("MULTIPLY", ma("SINE", ma("MULTIPLY", ma("ADD", A["jc"], ma("MULTIPLY", n1, .0016)), 2600.0)), bend_), .00022)
    H = ma("MULTIPLY", fabH, .00030); H = mix(isP, H, ma("MULTIPLY", leaH, .00022), rgb=False); H = ma("ADD", H, wr)
    crease = noise(75, 2); H = ma("ADD", H, ma("MULTIPLY", ma("ABSOLUTE", ma("SUBTRACT", crease, .5)), .0022))
    H = mix(ma("MAXIMUM", isPad, isB), H, ma("ADD", .0010, ma("MULTIPLY", rubH, .00018)), rgb=False)
    H = mix(isK, H, ma("ADD", .0016, ma("ADD", ma("MULTIPLY", rib, .0007), ma("MULTIPLY", n2, .00006))), rgb=False)
    H = mix(isS, H, ma("ADD", .0013, ma("MULTIPLY", fabH, .00040)), rgb=False); H = ma("ADD", H, ma("MULTIPLY", vel, ma("MULTIPLY", noise(900, 2), .0009)))
    H = ma("SUBTRACT", H, ma("MULTIPLY", seam, .0008)); H = ma("SUBTRACT", H, ma("MULTIPLY", groove, .0005)); H = ma("ADD", H, ma("MULTIPLY", sew, .00035))
    out(nt, nd, L, c, ao.outputs[1], r, H); return m

def out(nt, nd, L, c, ao, r, H, normal=None):
    o = nd("ShaderNodeCombineColor", name="ORM"); L.new(ao, o.inputs[0]); L.new(r, o.inputs[1])
    bu = nd("ShaderNodeBump"); bu.inputs["Strength"].default_value = 1.0; bu.inputs["Distance"].default_value = 1.0; L.new(H, bu.inputs["Height"])
    di = nd("ShaderNodeBsdfDiffuse", name="DI"); L.new(bu.outputs[0], di.inputs["Normal"])
    nd("ShaderNodeEmission", name="EM"); nd("ShaderNodeOutputMaterial", name="OUT"); nd("ShaderNodeTexImage", name="TARGET"); rr = nd("NodeReroute", name="COL"); L.new(c, rr.inputs[0])
    if PREVIEW:
        b = nd("ShaderNodeBsdfPrincipled", name="PV"); L.new(c, b.inputs["Base Color"]); L.new(r, b.inputs["Roughness"]); L.new(bu.outputs[0], b.inputs["Normal"]); L.new(b.outputs[0], nt.nodes["OUT"].inputs[0])

# ---------- 袖子：布料模拟 ----------
def sleeve_sim(L=.40, nt=40, ns=50, squeeze=1.20, seed=1, bend=8.0, tens=40.0, K=10.0):
    """直立的布管套在手臂上，两端向中间收，自然堆出褶子。返回 (ns+1, nt, 3)，z=0 在袖口"""
    rng = np.random.RandomState(seed); L0 = L * squeeze
    rad = lambda z: .0405 + (.0605 - .0405) * np.clip(z / L, 0, 1.2) ** .8
    v = []; f = []
    for j in range(ns + 1):
        z = L0 * j / ns; r = rad(z / squeeze) * 1.05
        for i in range(nt):
            t = 2 * math.pi * i / nt; v.append((r * math.cos(t), r * math.sin(t), z - (L0 - L) * .12 * 0))
    for j in range(ns):
        for i in range(nt): a, b = j * nt + i, j * nt + (i + 1) % nt; f.append((a, b, b + nt, a + nt))
    V = np.array(v); th = np.arctan2(V[:, 1], V[:, 0]); zz = V[:, 2] / L0      # 几道低频起伏作引子，其余交给模拟
    w_ = sum(rng.uniform(.5, 1) * np.sin(2 * math.pi * (rng.uniform(3, 9) * zz + rng.uniform(0, 1)) + rng.randint(-2, 3) * th) for _ in range(7)); V[:, :2] *= 1 + .012 * w_[:, None]
    V *= K; L, L0 = L * K, L0 * K
    me = bpy.data.meshes.new("cloth"); me.from_pydata(V.tolist(), [], f); o = bpy.data.objects.new("cloth", me); bpy.context.scene.collection.objects.link(o); sel(o)
    # 里面的手臂：比袖管细，略偏心，褶子一侧多一侧少
    bpy.ops.mesh.primitive_cone_add(vertices=48, radius1=.031 * K, radius2=.050 * K, depth=L + .30 * K, location=(.0015 * K, -.003 * K, L / 2)); arm = bpy.context.object
    arm.modifiers.new("c", "COLLISION"); arm.collision.thickness_outer = .002 * K; arm.collision.cloth_friction = 12
    o.shape_key_add(name="a"); k = o.shape_key_add(name="b"); end = np.array([z for z in np.linspace(0, 1, ns + 1) for _ in range(nt)])
    pin = o.vertex_groups.new(name="pin"); ring = np.repeat(np.arange(ns + 1), nt); hem = int(ns * .055)
    for i in np.nonzero((ring <= hem) | (ring >= ns - 3))[0]: pin.add([int(i)], 1.0, "REPLACE")
    for i in np.nonzero(ring >= ns - 3)[0]:
        c = V[i].copy(); a = math.radians(26); c[2] -= L0 - L; x, y = c[0], c[1]; c[0], c[1] = x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a); k.data[int(i)].co = c
    k.value = 0; k.keyframe_insert("value", frame=1); k.value = 1; k.keyframe_insert("value", frame=26)
    m = o.modifiers.new("cloth", "CLOTH"); st = m.settings; st.quality = 5; st.mass = .35; st.tension_stiffness = st.compression_stiffness = tens; st.shear_stiffness = tens * .4; st.bending_stiffness = bend; st.tension_damping = st.compression_damping = 12; st.bending_damping = 1.0; st.air_damping = 4
    st.vertex_group_mass = "pin"; st.effector_weights.gravity = .12
    m.collision_settings.use_self_collision = True; m.collision_settings.self_distance_min = .0025 * K; m.collision_settings.distance_min = .002 * K; m.collision_settings.collision_quality = 3
    sc = bpy.context.scene; sc.gravity = (3.0, -6.0, 0); m.point_cache.frame_end = 36
    for fr in range(1, 35): sc.frame_set(fr)
    d = o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh(); R = np.empty(len(d.vertices) * 3); d.vertices.foreach_get("co", R)
    bpy.data.objects.remove(o); bpy.data.objects.remove(arm); sc.frame_set(1)
    G = R.reshape(ns + 1, nt, 3) / K
    # 粗网格决定褶子大小，再插值加密成平滑曲面（Catmull-Rom，绕向周期）
    def up(A, k, wrap):
        n_ = len(A); t = np.arange(n_ * k if wrap else (n_ - 1) * k + 1) / k; i = np.floor(t).astype(int); i = i if wrap else np.minimum(i, n_ - 2); u = (t - i)[:, None, None]
        g = lambda j: A[j % n_] if wrap else A[np.clip(j, 0, n_ - 1)]
        # 均匀 B 样条：比穿过每个点的曲线更像布
        return ((1 - u) ** 3 * g(i - 1) + (3 * u ** 3 - 6 * u ** 2 + 4) * g(i) + (-3 * u ** 3 + 3 * u ** 2 + 3 * u + 1) * g(i + 1) + u ** 3 * g(i + 2)) / 6
    G = up(G, 4, False); G = up(G.transpose(1, 0, 2), 3, True).transpose(1, 0, 2)
    return G

SIM = {}
def sleeve_mesh(m, side, step_z=2, step_t=2, start=-.034):
    if "g" not in SIM:                          # 模拟一次要一两分钟，结果存下来
        c_ = os.path.join(OUT, "sleeve_sim.npy"); os.makedirs(OUT, exist_ok=True)
        if not os.path.exists(c_): np.save(c_, sleeve_sim())
        SIM["g"] = np.load(c_)
    G = SIM["g"]; ns, nt = G.shape[0] - 1, G.shape[1]
    # 手臂中线：手腕 -> 肘 -> 上臂，肘部倒圆
    pts = [WR + AD * .02, EL, UP]; cum = []; path = []
    n = 400; a, b = pts[0], pts[1]; d1, d2 = unit(EL - WR), unit(UP - EL); l1 = np.linalg.norm(EL - pts[0]); rr = .07
    for i in range(n + 1):
        s = (l1 + .30) * i / n
        if s < l1 - rr: q = pts[0] + d1 * s
        elif s > l1 + rr: q = EL + d2 * (s - l1)
        else: t = (s - l1 + rr) / (2 * rr); q = (1 - t) ** 2 * (EL - d1 * rr) + 2 * t * (1 - t) * EL + t * t * (EL + d2 * rr)
        path.append(q)
    path = np.array(path); T = np.gradient(path, axis=0); T /= np.linalg.norm(T, axis=1, keepdims=True); acc = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    e1 = unit(-HN - T[0] * (-HN @ T[0])); F1 = []
    for t in T: e1 = unit(e1 - t * (e1 @ t)); F1.append(e1)
    F1 = np.array(F1); F2 = np.cross(T, F1)
    off = .02 - start; jj = list(range(0, ns + 1, step_z)); ii = list(range(0, nt, step_t)); vs, ar, wa = [], [], []
    for j in jj:
        for i in ii:
            x, y, z = G[j, i]; s = z + off; k = np.interp(s, acc, np.arange(len(acc))); k0 = int(min(k, len(acc) - 2)); u = k - k0
            c, a_, b_ = [A_[k0] * (1 - u) + A_[k0 + 1] * u for A_ in (path, F1, F2)]
            vs.append(c + a_ * x + b_ * y); ar.append((j / ns, 2 * math.pi * i / nt)); wa.append(ss(l1 - .055, l1 + .055, s))
    p = Part(); p.name = "sleeve_" + side; p.mat = m; p.texel = 1.0; p.ratio = 1.0; V = np.array(vs); nn = len(ii); f = []; uv = []; w, h = .33, .40 * 1.2
    # 袖口向内翻一圈，看得到厚度
    J2 = len(jj); lip = []
    for i in range(nn):
        c = V[:nn].mean(0); q = V[i]; lip.append(q + unit(c - q) * .0035 + d1 * .0005)
    for i in range(nn): lip.append(V[i] + unit(V[:nn].mean(0) - V[i]) * .0045 + d1 * .020)
    base = len(V); V = np.concatenate([V, lip]); ar += [(0.0, a[1]) for a in ar[:nn]] * 1 + [(0.0, a[1]) for a in ar[:nn]]; wa += [0.0] * (2 * nn)
    U = lambda j, i: (i / nn * w, j / (J2 - 1) * h)
    def quad(q, t):
        k = len(uv); uv.extend(t); f.append((q, [k, k + 1, k + 2, k + 3], None))
    for j in range(J2 - 1):
        for i in range(nn):
            b = (i + 1) % nn; quad([j * nn + i, (j + 1) * nn + i, (j + 1) * nn + b, j * nn + b][::-1], [U(j, i), U(j + 1, i), U(j + 1, i + 1), U(j, i + 1)][::-1])
    for i in range(nn):
        b = (i + 1) % nn; y0 = -.004; y1 = -.026
        quad([base + i, i, b, base + b][::-1], [(i / nn * w, y0), (i / nn * w, 0), ((i + 1) / nn * w, 0), ((i + 1) / nn * w, y0)][::-1])
        quad([base + nn + i, base + i, base + b, base + nn + b][::-1], [(i / nn * w, y1), (i / nn * w, y0), ((i + 1) / nn * w, y0), ((i + 1) / nn * w, y1)][::-1])
    if side == "l": V = V * [-1, 1, 1]; f = [(q[::-1], t[::-1], g) for q, t, g in f]
    W_ = np.zeros((len(V), len(BN))); wa = np.array(wa); W_[:, BN.index("lowerarm_" + side)] = 1 - wa; W_[:, BN.index("upperarm_" + side)] = wa
    p.v, p.uv, p.w, p.f = V, np.array(uv), W_, f; p.ar = np.array(ar); return p

def sleeve_mat(name, colors, scale, dust, thread):
    """colors 一种颜色为纯色，四种为迷彩"""
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; N, L = nt.nodes, nt.links; N.clear()
    def nd(t, **k):
        n = N.new(t); [setattr(n, a, b) for a, b in k.items()]; return n
    def ma(op, a, b=None, clamp=False):
        n = nd("ShaderNodeMath", operation=op, use_clamp=clamp)
        for i, x in enumerate((a, b)):
            if x is None: continue
            if isinstance(x, (int, float)): n.inputs[i].default_value = x
            else: L.new(x, n.inputs[i])
        return n.outputs[0]
    def mix(f, a, b, blend="MIX"):
        n = nd("ShaderNodeMix", data_type="RGBA", blend_type=blend)
        for i, x in zip((0, 6, 7), (f, a, b)):
            if isinstance(x, (tuple, list)): n.inputs[i].default_value = (*x[:3], 1)
            elif isinstance(x, (int, float)): n.inputs[i].default_value = x
            else: L.new(x, n.inputs[i])
        return n.outputs[2]
    def step(a, b, x):
        n = nd("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP"); L.new(x, n.inputs[0]); n.inputs[1].default_value = a; n.inputs[2].default_value = b; return n.outputs[0]
    inv = lambda x: ma("SUBTRACT", 1.0, x)
    line = lambda x, at, w: inv(step(0.0, w, ma("ABSOLUTE", ma("SUBTRACT", x, at))))
    dash = lambda t, per=.0034: step(.30, .42, ma("PINGPONG", ma("DIVIDE", t, per), 1.0))
    uv = nd("ShaderNodeUVMap", uv_map="src").outputs[0]; sx = nd("ShaderNodeSeparateXYZ"); L.new(uv, sx.inputs[0]); U, V = sx.outputs[0], sx.outputs[1]      # 米
    tc = nd("ShaderNodeTexCoord").outputs["Object"]
    def noise(s, d=4, vec=tc):
        n = nd("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = s; n.inputs["Detail"].default_value = d; L.new(vec, n.inputs["Vector"]); return n.outputs[0]
    def grey(x, k=1.0):
        x = ma("ADD", ma("MULTIPLY", ma("SUBTRACT", x, 1.0), k), 1.0); n = nd("ShaderNodeCombineColor"); [L.new(x, n.inputs[i]) for i in range(3)]; return n.outputs[0]
    fab = "Fabric048" if len(colors) > 1 else "Fabric030"; d = os.path.join(SRC, "acg", fab, fab + "_1K-JPG_"); mp = nd("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (scale,) * 3; L.new(uv, mp.inputs[0]); im = []
    for k in ("Color", "Displacement"):
        g = bpy.data.images.load(d + k + ".jpg", check_existing=True); g.colorspace_settings.name = "Non-Color"; n = nd("ShaderNodeTexImage", image=g); L.new(mp.outputs[0], n.inputs[0]); im.append(n.outputs[0])
    mean = float(np.asarray(Image.open(d + "Color.jpg").convert("L").resize((64, 64)), float).mean() / 255); b = nd("ShaderNodeRGBToBW"); L.new(im[0], b.inputs[0]); fc = ma("DIVIDE", b.outputs[0], mean)
    c = mix(0.0, colors[0], colors[0])
    for i, col in enumerate(colors[1:]):
        sc_, th = ((16, .53), (24, .565), (38, .61))[i]; mm = nd("ShaderNodeMapping"); mm.inputs["Location"].default_value = (i * 3.1, i * 1.7, 0); mm.inputs["Scale"].default_value = (1, 1.7, 1); L.new(uv, mm.inputs[0])
        c = mix(ma("MULTIPLY", ma("SUBTRACT", noise(sc_, 2.5, mm.outputs[0]), th), 60.0, True), c, col)
    c = mix(1.0, c, grey(fc, .8), "MULTIPLY"); n1, n2 = noise(26), noise(9)
    c = mix(1.0, c, grey(ma("ADD", .82, ma("MULTIPLY", n2, .36))), "MULTIPLY")
    # 袖口折边的双线、搭扣、一条纵向缝
    groove = ma("MAXIMUM", line(V, .0205, .0009), line(U, .200, .0008)); sew = ma("MULTIPLY", ma("MAXIMUM", line(V, .0180, .00045), line(V, .0035, .00045)), dash(U)); sew = ma("MAXIMUM", sew, ma("MULTIPLY", ma("MAXIMUM", line(U, .1965, .00045), line(U, .2035, .00045)), dash(V)))
    tx = ma("SUBTRACT", ma("ABSOLUTE", ma("SUBTRACT", U, .052)), .024); ty = ma("SUBTRACT", ma("ABSOLUTE", ma("SUBTRACT", V, .0112)), .0078); tab = ma("MAXIMUM", tx, ty); isT = inv(step(-.0003, .0002, tab)); groove = ma("MAXIMUM", groove, line(tab, .0005, .0009)); sew = ma("MAXIMUM", ma("MULTIPLY", sew, inv(isT)), ma("MULTIPLY", line(tab, -.0018, .00045), dash(ma("ADD", U, V))))
    c = mix(ma("MULTIPLY", isT, .25), c, (.01, .01, .01)); c = mix(ma("MULTIPLY", groove, .7), c, (.006, .005, .005)); c = mix(sew, c, thread)
    ao = nd("ShaderNodeAmbientOcclusion", samples=8); ao.inputs["Distance"].default_value = .030
    ge = nd("ShaderNodeNewGeometry"); wear = step(.53, .62, ge.outputs["Pointiness"]); c = mix(ma("MULTIPLY", wear, .10), c, tuple(min(1, x * 1.9 + .03) for x in colors[0]))
    c = mix(ma("MULTIPLY", step(.45, .80, n1), dust), c, (.36, .27, .17))
    c = mix(ma("MULTIPLY", inv(ao.outputs[1]), .62, clamp=True), c, tuple(x * .10 for x in colors[0]))
    r = ma("ADD", .84, ma("MULTIPLY", n1, .12))
    H = ma("MULTIPLY", im[1], .00055); H = ma("ADD", H, ma("MULTIPLY", ma("ABSOLUTE", ma("SUBTRACT", noise(70, 3), .5)), .0007)); H = ma("ADD", H, ma("MULTIPLY", isT, .0016)); H = ma("ADD", H, ma("MULTIPLY", inv(step(.0198, .0206, V)), .0009)); H = ma("SUBTRACT", H, ma("MULTIPLY", groove, .0006)); H = ma("ADD", H, ma("MULTIPLY", sew, .0003))
    out(nt, nd, L, c, ao.outputs[1], r, H); return m

TAN = [(.235, .170, .095), (.155, .110, .058), (.310, .240, .145), (.085, .060, .034)]
NIGHT = [(.050, .068, .110), (.026, .036, .062), (.088, .110, .155), (.014, .018, .030)]
def arms(name, glove, sleeve):
    g = glove_mesh(); g.mat = glove; g.ratio = 2; g.texel = 1.7; g.post = sculpt
    w = np.zeros_like(g.w); w[:, BC.ARM] = g.w[:, BC.ARM]; g.w = w / np.maximum(w.sum(1, keepdims=True), 1e-6)
    parts = [g] + [sleeve_mesh(sleeve, s) for s in "rl"]
    for p in parts[1:]: p.texel = .8
    BC.finish(name, parts)
def arms_t(): arms("arms_t", glove_mat((.060, .046, .030), (.185, .130, .080), (.024, .024, .025), (.21, .16, .10), .22), sleeve_mat("sleeve", TAN, 7.0, .15, (.12, .09, .05)))
def arms_c(): arms("arms_c", glove_mat((.030, .031, .036), (.062, .062, .067), (.014, .015, .017), (.11, .11, .12), .05), sleeve_mat("sleeve", NIGHT, 7.0, .03, (.05, .06, .08)))

if __name__ == "__main__":
    for n in NAMES:
        bpy.ops.wm.read_factory_settings(use_empty=True); globals()[n]()
