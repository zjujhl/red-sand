"""用 MakeHuman（CC0 人体 + CC0/CC-BY 服装）拼出带骨骼的士兵，并烘焙成一套贴图。
用法: python build_character.py 素材目录 输出目录 名称...   名称: t0 t1 t2 c0 c1 c2 arms_t arms_c
输出 <名称>.glb（带 53 根骨骼）和 _col/_orm/_nrm 贴图。脚底在原点，面朝 -Z，单位米。
"""
import bpy, sys, os, gzip, json, math, tempfile
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
MH = os.path.join(SRC, "mh"); BASE = os.path.join(MH, "base")
SIZE = int(os.environ.get("SIZE", "2048")); SAMPLES = int(os.environ.get("SAMPLES", "3"))
HEIGHT = 1.79       # 光头身高

INDEX = {}
for r, _, fs in os.walk(MH):
    for f in fs: INDEX.setdefault(f, os.path.join(r, f))
def F(n): return INDEX[n]

def read_obj(p):
    v, vt, fs, g, cur = [], [], [], {}, None
    for l in open(p, errors="ignore"):
        t = l.split()
        if not t: continue
        if t[0] == "v": v.append([float(x) for x in t[1:4]])
        elif t[0] == "vt": vt.append([float(x) for x in t[1:3]])
        elif t[0] == "g": cur = " ".join(t[1:])
        elif t[0] == "f":
            c = [q.split("/") for q in t[1:]]
            fs.append(([int(q[0]) - 1 for q in c], [int(q[1]) - 1 if len(q) > 1 and q[1] else 0 for q in c], cur))
    return np.array(v, float), np.array(vt or [[0, 0]], float), fs

# ---------- 人体 ----------
bv, bvt, bfaces = read_obj(os.path.join(BASE, "base.obj"))
def target(name, w):
    for l in gzip.open(os.path.join(BASE, name + ".target.gz"), "rt"):
        t = l.split()
        if len(t) == 4 and t[0][0] != "#": bv[int(t[0])] += w * np.array([float(x) for x in t[1:]])
target("caucasian-male-young", 1.0)
target("universal-male-young-averagemuscle-averageweight", .5)
target("universal-male-young-maxmuscle-averageweight", .5)
nbody = max(max(f[0]) for f in bfaces if f[2] == "body") + 1
gmin, gmax = bv[:nbody, 1].min(), bv[:nbody, 1].max()
K = HEIGHT / (gmax - gmin)
def world(p):     # MakeHuman(y 上, z 前) -> Blender(z 上, y 前)
    p = np.asarray(p, float); return np.stack([-p[..., 0] * K, p[..., 2] * K, (p[..., 1] - gmin) * K], -1)

groups = {}
for f in bfaces: groups.setdefault(f[2], set()).update(f[0])
rig = json.load(open(os.path.join(BASE, "rig.game_engine.json"))); rig = rig.get("bones", rig)
wj = json.load(open(os.path.join(BASE, "weights.game_engine.json")))["weights"]
BN = list(rig); W = np.zeros((len(bv), len(BN)))
for i, b in enumerate(BN):
    for vi, w in wj.get(b, []): W[vi, i] = w
def joint(d):
    if d["strategy"] == "CUBE": ids = sorted(groups[d["cube_name"]])
    elif d["strategy"] == "VERTEX": ids = [d["vertex_index"]]
    else: ids = d["vertex_indices"]
    return world(bv[ids].mean(0))

def fit(clo):
    """按 .mhclo 把衣服贴到人体上，返回顶点、权重"""
    sc = [1, 1, 1]; rows = []; on = False
    for l in open(clo, errors="ignore"):
        t = l.split()
        if not t or t[0][0] == "#": continue
        if t[0] in ("x_scale", "y_scale", "z_scale"):
            a = "xyz".index(t[0][0]); sc[a] = abs(bv[int(t[1])][a] - bv[int(t[2])][a]) / float(t[3])
        elif t[0] == "verts": on = True
        elif on:
            if t[0].lstrip("-").isdigit(): rows.append([float(x) for x in t])
            else: on = False
    P = np.zeros((len(rows), 3)); Q = np.zeros((len(rows), len(BN)))
    for i, r in enumerate(rows):
        if len(r) == 1: P[i] = bv[int(r[0])]; Q[i] = W[int(r[0])]
        else:
            ids = [int(x) for x in r[:3]]; w = np.array(r[3:6]); P[i] = w @ bv[ids] + np.array(r[6:9]) * sc
            w = np.clip(w, 0, None); w /= max(w.sum(), 1e-6); Q[i] = w @ W[ids]
    return P, Q

class Part: pass
def cloth(name, clo, obj, mat, texel=1.0, grow=0.0, ratio=1.0, keep=None, z=0):
    p = Part(); p.name = name; p.mat = mat; p.texel = texel; p.ratio = ratio
    P, p.w = fit(F(clo)); v, p.uv, p.f = read_obj(F(obj)); assert len(v) == len(P), (name, len(v), len(P))
    p.v = world(P)
    if grow or z:
        n = normals(p); p.v = p.v + n * grow; p.v[:, 2] += z
    if keep: p.f = [f for f in p.f if keep(p.v[f[0]].mean(0))]
    return p
def normals(p):
    n = np.zeros_like(p.v)
    for f in p.f:
        a, b, c = p.v[f[0][0]], p.v[f[0][1]], p.v[f[0][2]]; m = np.cross(b - a, c - a)
        for i in f[0]: n[i] += m
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
def body(name, mat, keep, group="body", texel=1.0):
    p = Part(); p.name = name; p.mat = mat; p.texel = texel; p.ratio = 1.0
    p.v = world(bv); p.uv = bvt; p.w = W; p.f = [f for f in bfaces if f[2] in (group if isinstance(group, tuple) else (group,)) and keep(p.v[f[0]].mean(0))]
    return p

def tuck(inner, outer, gap=.006, reach=.06, where=None, axis=None):
    """把里层顶点压到外层下面，避免穿模；完全被盖住的面随后删除。axis(v) 给出身体轴心，沿径向推"""
    n = normals(inner); t = BVHTree.FromPolygons([Vector(v) for v in outer.v], [f[0] for f in outer.f])
    used = {i for f in inner.f for i in f[0]}; hid = set()
    for i in used:
        v, d = Vector(inner.v[i]), Vector(n[i])
        if where and not where(v): continue
        if axis:
            c = axis(v); d = Vector((v.x - c[0], v.y - c[1], 0)); L = d.length
            if L < .01: continue
            d /= L; o = Vector((c[0], c[1], v.z)); first = t.ray_cast(o, d, L + reach)
            if first[0] is None: continue
            # 外层里壁处的半径
            if L > first[3] - gap: v = o + d * (first[3] - gap); inner.v[i] = v
            hid.add(i); continue
        h = t.ray_cast(v + d * .002, -d, reach)
        if h[0] is not None: v = h[0] - d * gap; inner.v[i] = v
        o = t.ray_cast(v, d, reach)
        if o[0] is not None: hid.add(i)
    return hid
def leg_axis(v):
    s = "l" if v.x < 0 else "r"
    if (joint(rig["calf_" + s]["head"])[0] < 0) != (v.x < 0): s = "r" if s == "l" else "l"
    a, b = joint(rig["calf_" + s]["head"]), joint(rig["calf_" + s]["tail"]); t = (v.z - a[2]) / (b[2] - a[2]); return (a + (b - a) * t)[:2]
def torso_axis(v): return (0.0, joint(rig["spine_02"]["head"])[1])
def cull(p, hid):
    """只删除自身和相邻点都被盖住的面，保留边缘一圈"""
    hid = {i for i in hid if not (abs(p.v[i][0]) > .085 and 1.18 < p.v[i][2] < 1.50)}
    edge = {i for f in p.f if not all(j in hid for j in f[0]) for i in f[0]}
    p.f = [f for f in p.f if not all(j in hid and j not in edge for j in f[0])]

# ---------- 材质 ----------
def mat(name, img=None, nrm=None, tint=(1, 1, 1), color=None, camo=None, rough=.85, fabric="Fabric030", fscale=7.0, fstr=.5, nstr=1.0, spec=None, gray=0.0, sat=1.0, dirt=.5, metal=0.0, skin=False, bright=1.0):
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
    def mx(f, a, b, blend="MIX"):
        n = nd("ShaderNodeMix", data_type="RGBA", blend_type=blend)
        if isinstance(f, (int, float)): n.inputs[0].default_value = f
        else: L.new(f, n.inputs[0])
        for i, x in ((6, a), (7, b)):
            if isinstance(x, (tuple, list)): n.inputs[i].default_value = (*x[:3], 1)
            else: L.new(x, n.inputs[i])
        return n.outputs[2]
    uv = nd("ShaderNodeUVMap", uv_map="src").outputs[0]; tc = nd("ShaderNodeTexCoord").outputs["Object"]
    def tex(p, data=False, vec=uv, box=False):
        im = bpy.data.images.load(p, check_existing=True)
        if data: im.colorspace_settings.name = "Non-Color"
        n = nd("ShaderNodeTexImage", image=im)
        if box: n.projection = "BOX"; n.projection_blend = .25
        L.new(vec, n.inputs[0]); return n
    def noise(s, d=5):
        n = nd("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = s; n.inputs["Detail"].default_value = d; L.new(tc, n.inputs["Vector"]); return n.outputs[0]
    if color: c = mx(0.0, color, color)
    else: c = tex(F(img)).outputs[0]
    if sat != 1.0 or bright != 1.0:
        h = nd("ShaderNodeHueSaturation"); h.inputs["Saturation"].default_value = sat; h.inputs["Value"].default_value = bright; L.new(c, h.inputs["Color"]); c = h.outputs[0]
    if camo:       # 四色迷彩：两层噪声阈值叠加
        c = mx(0.0, camo[0], camo[0])
        for i, (s, th) in enumerate(((9, .53), (13, .56), (21, .60))):
            mp = nd("ShaderNodeMapping"); mp.inputs["Location"].default_value = (i * 3.1, i * 1.7, 0); mp.inputs["Scale"].default_value = (1, 1, 1.9); L.new(tc, mp.inputs[0])
            n = nd("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = s; n.inputs["Detail"].default_value = 2.5; L.new(mp.outputs[0], n.inputs["Vector"])
            c = mx(ma("MULTIPLY", ma("SUBTRACT", n.outputs[0], th), 40.0, True), c, camo[i + 1])
    if tint != (1, 1, 1): c = mx(1.0, c, tint, "MULTIPLY")
    height = None
    if fabric:
        mp = nd("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (fscale,) * 3; L.new(tc, mp.inputs[0])
        d = os.path.join(SRC, "acg", fabric, fabric + "_1K-JPG_")
        fc = tex(d + "Color.jpg", True, mp.outputs[0], True).outputs[0]; height = tex(d + "Displacement.jpg", True, mp.outputs[0], True).outputs[0]
        b = nd("ShaderNodeRGBToBW"); L.new(fc, b.inputs[0]); mean = float(np.asarray(Image.open(d + "Color.jpg").convert("L").resize((64, 64)), float).mean() / 255)
        k = ma("ADD", ma("MULTIPLY", ma("SUBTRACT", b.outputs[0], mean), .9 / mean), 1.0)
        kk = nd("ShaderNodeCombineColor"); [L.new(k, kk.inputs[i]) for i in range(3)]; c = mx(1.0, c, kk.outputs[0], "MULTIPLY")
    ao = nd("ShaderNodeAmbientOcclusion", samples=4); ao.inputs["Distance"].default_value = .06 if not skin else .03
    n1, n2 = noise(6), noise(34)
    fade = ma("ADD", .80, ma("MULTIPLY", n1, .42)); ff = nd("ShaderNodeCombineColor"); [L.new(fade, ff.inputs[i]) for i in range(3)]
    if not skin:
        c = mx(1.0, c, ff.outputs[0], "MULTIPLY")
        sz = nd("ShaderNodeSeparateXYZ"); L.new(tc, sz.inputs[0])
        low = ma("MULTIPLY", ma("SUBTRACT", .55, sz.outputs[2]), 1.5, True)            # 小腿以下沾沙土
        c = mx(ma("MULTIPLY", ma("MULTIPLY", low, n2, True), dirt), c, (.30, .22, .14))
        sep = nd("ShaderNodeSeparateColor"); L.new(c, sep.inputs[0])
    dark = ma("MULTIPLY", ma("SUBTRACT", 1.0, ao.outputs[1]), .55 if not skin else .4, True); c = mx(dark, c, (.012, .010, .009))
    r = ma("ADD", rough - .06, ma("MULTIPLY", n2, .12))
    if spec: s = nd("ShaderNodeRGBToBW"); L.new(tex(F(spec), True).outputs[0], s.inputs[0]); r = ma("SUBTRACT", r, ma("MULTIPLY", s.outputs[0], .45), True)
    o = nd("ShaderNodeCombineColor", name="ORM"); L.new(ao.outputs[1], o.inputs[0]); L.new(r, o.inputs[1]); o.inputs[2].default_value = metal
    nn = None
    if nrm: x = nd("ShaderNodeNormalMap", uv_map="src"); x.inputs["Strength"].default_value = nstr; L.new(tex(F(nrm), True).outputs[0], x.inputs["Color"]); nn = x.outputs[0]
    bu = nd("ShaderNodeBump"); bu.inputs["Strength"].default_value = fstr; bu.inputs["Distance"].default_value = .0012
    L.new(height if height else n2, bu.inputs["Height"])
    if nn: L.new(nn, bu.inputs["Normal"])
    di = nd("ShaderNodeBsdfDiffuse", name="DI"); L.new(bu.outputs[0], di.inputs["Normal"])
    nd("ShaderNodeEmission", name="EM"); nd("ShaderNodeOutputMaterial", name="OUT"); nd("ShaderNodeTexImage", name="TARGET")
    rr = nd("NodeReroute", name="COL"); L.new(c, rr.inputs[0])
    return m

def build_mesh(p):
    used = sorted({i for f in p.f for i in f[0]}); ix = {a: b for b, a in enumerate(used)}
    me = bpy.data.meshes.new(p.name); me.from_pydata([tuple(p.v[i]) for i in used], [], [[ix[i] for i in f[0]] for f in p.f])
    uv = me.uv_layers.new(name="src").data; k = 0
    for f in p.f:
        for t in f[1]: uv[k].uv = p.uv[t]; k += 1
    o = bpy.data.objects.new(p.name, me); bpy.context.scene.collection.objects.link(o); me.materials.append(p.mat)
    for f in me.polygons: f.use_smooth = True
    if getattr(p, "auto", False):
        sel(o); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=math.radians(62), island_margin=.01); bpy.ops.object.mode_set(mode="OBJECT")
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
    for b, n in enumerate(BN):
        col = p.w[used, b]; nz = np.nonzero(col > .004)[0]
        if len(nz):
            g = o.vertex_groups.new(name=n)
            for i in nz: g.add([int(i)], float(col[i]), "REPLACE")
    sel(o)
    if getattr(p, "auto", False): bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.normals_make_consistent(inside=False); bpy.ops.object.mode_set(mode="OBJECT")
    if p.ratio > 1:
        d = o.modifiers.new("d", "SUBSURF"); d.levels = 1; bpy.ops.object.modifier_apply(modifier="d")
    if p.ratio < 1:
        d = o.modifiers.new("d", "DECIMATE"); d.ratio = p.ratio; d.use_collapse_triangulate = True; bpy.ops.object.modifier_apply(modifier="d")
    print("  ", p.name, "tris", sum(len(f.vertices) - 2 for f in me.polygons))
    return o
def sel(*objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

def finish(name, parts):
    objs = []; parts = parts + [p.extra for p in parts if hasattr(p, "extra")]
    for pi, p in enumerate(parts):
        o = build_mesh(p); me = o.data; l = me.uv_layers.new(name="UVMap"); me.uv_layers.active = l
        # 统一贴图密度：按表面积与 UV 面积之比缩放
        a3 = sum(f.area for f in me.polygons); a2 = 0
        for f in me.polygons:
            q = [l.data[i].uv for i in f.loop_indices]; a2 += abs(sum(q[i].x * q[i - 1].y - q[i - 1].x * q[i].y for i in range(len(q)))) / 2
        s = math.sqrt(a3 / max(a2, 1e-9)) * p.texel
        for d in l.data: d.uv = (d.uv.x * s + pi * 50, d.uv.y * s)     # 各部件先错开，避免被当成同一块
        objs.append(o)
    sel(*objs); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, scale=True, margin=.0025, merge_overlap=True, shape_method="CONCAVE"); bpy.ops.object.mode_set(mode="OBJECT")
    sel(*objs); bpy.ops.object.join(); o = bpy.context.view_layer.objects.active; o.name = o.data.name = "body"
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = False
    o.data.uv_layers.active = o.data.uv_layers["UVMap"]; o.data.uv_layers["UVMap"].active_render = True
    os.makedirs(OUT, exist_ok=True)
    for kind, src in (("col", "COL"), ("orm", "ORM"), ("nrm", None)):
        im = bpy.data.images.new(kind, SIZE, SIZE); im.colorspace_settings.name = "sRGB" if kind == "col" else "Non-Color"
        for m in o.data.materials:
            N, L = m.node_tree.nodes, m.node_tree.links; N["TARGET"].image = im; N.active = N["TARGET"]
            for l in list(N["OUT"].inputs[0].links) + list(N["EM"].inputs[0].links): L.remove(l)
            if src: L.new(N[src].outputs[0], N["EM"].inputs[0]); L.new(N["EM"].outputs[0], N["OUT"].inputs[0])
            else: L.new(N["DI"].outputs[0], N["OUT"].inputs[0])
        sel(o); bpy.ops.object.bake(type="EMIT" if src else "NORMAL", margin=8, use_clear=True)
        a = np.empty(SIZE * SIZE * 4, np.float32); im.pixels.foreach_get(a)
        Image.fromarray((np.clip(a.reshape(SIZE, SIZE, 4)[::-1, :, :3], 0, 1) * 255 + .5).astype(np.uint8)).save(os.path.join(OUT, f"{name}_{kind}.png"))
    o.data.uv_layers.remove(o.data.uv_layers["src"]); o.data.materials.clear(); o.data.materials.append(bpy.data.materials.new("m"))
    for f in o.data.polygons: f.material_index = 0
    # 骨架
    ad = bpy.data.armatures.new("rig"); ao = bpy.data.objects.new("rig", ad); sc.collection.objects.link(ao); sel(ao); bpy.ops.object.mode_set(mode="EDIT")
    for b in BN: e = ad.edit_bones.new(b); e.head = joint(rig[b]["head"]); e.tail = joint(rig[b]["tail"])
    for b in BN:
        if rig[b]["parent"]: ad.edit_bones[b].parent = ad.edit_bones[rig[b]["parent"]]
    bpy.ops.object.mode_set(mode="OBJECT")
    sel(o); bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4); bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
    t = o.modifiers.new("t", "TRIANGULATE"); bpy.ops.object.modifier_apply(modifier="t")
    o.parent = ao; mo = o.modifiers.new("rig", "ARMATURE"); mo.object = ao
    print(name, "tris", len(o.data.polygons), "z", [round(x, 3) for x in (min(v.co.z for v in o.data.vertices), max(v.co.z for v in o.data.vertices))])
    sel(ao, o)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", use_selection=True, export_materials="NONE", export_tangents=True, export_yup=True, export_animations=False, export_skins=True)

# ---------- 搭配 ----------
bpy.ops.wm.read_factory_settings(use_empty=True)
TAN = [(.235, .170, .095), (.155, .110, .058), (.310, .240, .145), (.085, .060, .034)]
OLV = [(.120, .115, .062), (.070, .070, .036), (.185, .165, .098), (.035, .034, .022)]
NIGHT = [(.050,.068,.110),(.026,.036,.062),(.088,.110,.155),(.014,.018,.030)]
PLAIN = [(.030,.040,.064)] * 4
NAVY = (.030, .044, .080)

def face(skin="skin_young_caucasian_male.jpg", tint=(1, 1, 1), low=1.45):
    INDEX.setdefault(skin, os.path.join(SRC, "ara/package/assets/textures", skin))
    s = mat("skin", img=skin, tint=tint, rough=.55, fabric=None, fstr=.12, skin=True)
    parts = [body("head", s, lambda c: c[2] > low and abs(c[0]) < .135, texel=1.5)]; parts[0].ratio = .55
    e = mat("eye", img="brown_eye.png" if "brown_eye.png" in INDEX else None, color=None if "brown_eye.png" in INDEX else (.5, .46, .42), rough=.12, fabric=None, fstr=0, skin=True)
    if "low-poly.mhclo" in INDEX: parts.append(cloth("eyes", "low-poly.mhclo", "low-poly.obj", e))
    return parts
def vest(tint, sat=1.0, bright=1.0):
    return cloth("vest", "mindfront_tactical_vest_male.mhclo", "tactical_vest_male.obj", mat("vest", "Tactical_Vest.png", "Tactical_Vest_NRM.png", tint=tint, sat=sat, bright=bright, rough=.88, fscale=9, fstr=.35, dirt=.3), 1.25, grow=.010, ratio=.17)
def boots(tint=(1, 1, 1), bright=1.0, dirt=.9):
    return cloth("boots", "mindfront_shoes_biker_boots_male.mhclo", "shoes_biker_boots_male.obj", mat("boots", "Shoes_Biker_Boots.png", "Shoes_Biker_Boots_NRM.png", tint=tint, bright=bright, rough=.62, fabric="Leather037", fscale=6, fstr=.3, spec="Shoes_Biker_Boots_SPEC.png", dirt=dirt), .8, grow=.004, ratio=.32)
def pants(dirt=.5, **k):      # 取连体服下半身，褶皱更真实
    return drop_zip(cloth("pants", "elvs_male_coveralls_1.mhclo", "elvs_male_mechanics_coverall1a.obj", mat("pants", nrm="normals.png", dirt=dirt, **k), 1.0, grow=.002, ratio=.34, keep=lambda c: c[2] < 1.06 and abs(c[0]) < .30))
def jacket(**k):
    return cloth("jacket", "elvs_emt_uniform_jacket_male.mhclo", "rescueteam_jacket_male.obj", mat("jacket", color=(.2, .2, .2), **k), 1.0, ratio=.27)
def coverall(dirt=.12, **k):
    return drop_zip(cloth("coverall", "elvs_male_coveralls_1.mhclo", "elvs_male_mechanics_coverall1a.obj", mat("coverall", nrm="normals.png", dirt=dirt, **k), 1.0, grow=.002, ratio=.32))
def front(v, f):             # 正面零件统一朝前（+Y），否则会被背面剔除成一条缝
    q = v[list(f[0])]; n = np.cross(q[1] - q[0], q[2] - q[0])
    return f if n[1] >= 0 else (list(f[0])[::-1], list(f[1])[::-1], *f[2:])
def drop_zip(p):            # 去掉胸口中线上的拉链小零件
    par = {}
    def fd(x):
        while par.setdefault(x, x) != x: par[x] = par[par[x]]; x = par[x]
        return x
    for f in p.f:
        for i in f[0][1:]: par[fd(i)] = fd(f[0][0])
    g = {}
    for f in p.f: g.setdefault(fd(f[0][0]), []).append(f)
    zp = [f for q in g.values() if len(q) < 1500 and max(np.abs(p.v[f[0]][:, 0]).max() for f in q) < .06 for f in q]; ids = set(map(id, zp))
    p.f = [f for f in p.f if id(f) not in ids]
    if zp:      # 拉链原来的 UV 不能用，单独展开并涂成深色
        z = Part(); z.name = "zip"; z.v, z.uv, z.w, z.f = p.v, p.uv, p.w, [front(p.v, f) for f in zp]; z.ratio = 1.0; z.texel = .6
        z.mat = mat("zip", color=(.03, .03, .032), rough=.6, fabric=None, fstr=.1, dirt=0); p.extra = z
    return p
def gloves(pal=(.030, .030, .033), texel=1.0):
    return cloth("gloves", "toigo_gloves_short.mhclo", "gloves_hand.obj", mat("gloves", color=pal, rough=.72, fabric="Leather037", fscale=7, fstr=.6, dirt=0), texel, grow=.0016)
def hat(name, clo, obj, img, nrm, texel=1.2, ratio=1.0, z=0, grow=0, **k):
    return cloth(name, clo, obj, mat(name, img, nrm, **k), texel, ratio=ratio, z=z, grow=grow)
def bandana(tint=(1, 1, 1), sat=1.0, bright=1.0):
    return hat("bandana", "culturalibre_bandana_mask.mhclo", "bandana_mask.obj", "bandana.jpg", "bandana_normal.png", tint=tint, sat=sat, bright=bright, rough=.92, fscale=9, grow=.003)
def hard(name, m, chunks, texel=1.0):
    """由若干 (顶点, 面) 拼成、只跟随头部骨骼的硬件"""
    p = Part(); p.name = name; p.mat = m; p.texel = texel; p.ratio = 1.0; p.auto = True; p.uv = np.zeros((1, 2)); vs, p.f, n = [], [], 0
    for v, f in chunks: vs.append(np.asarray(v, float)); p.f += [([i + n for i in q], [0] * len(q), None) for q in f]; n += len(v)
    p.v = np.concatenate(vs); p.w = np.zeros((n, len(BN))); p.w[:, BN.index("head")] = 1; return p
def box(size, pos, rot=(0, 0, 0), bev=.003, cyl=False):
    from mathutils import Matrix, Euler
    if cyl: bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=.5, depth=1)
    else: bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.object; o.data.transform(Matrix.LocRotScale(None, None, Vector(size)))
    b = o.modifiers.new("b", "BEVEL"); b.width = bev; b.segments = 2; b.limit_method = "ANGLE"; bpy.ops.object.modifier_apply(modifier="b")
    M = Matrix.Translation(pos) @ Euler(rot).to_matrix().to_4x4()
    r = ([tuple(M @ v.co) for v in o.data.vertices], [list(f.vertices) for f in o.data.polygons]); bpy.data.objects.remove(o); return r
def skull():
    h = world(bv[:nbody]); top = h[:, 2].max(); q = h[h[:, 2] > top - .11]; ze = world(bv[sorted(groups["helper-l-eye"])]).mean(0)
    return dict(top=top, cy=(q[:, 1].min() + q[:, 1].max()) / 2, a=np.abs(q[:, 0]).max(), b=(q[:, 1].max() - q[:, 1].min()) / 2, ze=ze[2], ye=ze[1])
def shell(k, off, rim, thick, nt=44, nv=15):
    c = .128; cz = k["top"] + off + .004 - c; A, B = k["a"] + off, k["b"] + off
    def ring(o):
        R = []
        for j in range(nv + 1):
            for i in range(nt):
                th = 2 * math.pi * i / nt; pm = math.acos(max(-1, min(1, (rim(math.cos(th)) - cz) / c))); ph = pm * j / nv
                s_ = math.sin(ph) ** .86 if ph < math.pi / 2 else 1 - .10 * (ph - math.pi / 2)
                R.append(((A - o) * s_ * math.sin(th), k["cy"] + (B - o) * s_ * math.cos(th), cz + (c - o) * math.cos(ph)))
        return R
    v = ring(0) + ring(thick); n = (nv + 1) * nt; f = []
    for j in range(nv):
        for i in range(nt):
            a, b = j * nt + i, j * nt + (i + 1) % nt; f.append([a, a + nt, b + nt, b]); f.append([n + b, n + b + nt, n + a + nt, n + a])
    for i in range(nt): a, b = nv * nt + i, nv * nt + (i + 1) % nt; f.append([a, n + a, n + b, b])
    return v, f
def band(k, off, z, h, th, t0, t1, n=26, dz=0):
    """绕头的弧形带子：护目镜框、镜片、束带"""
    v, f = [], []
    for i in range(n + 1):
        t = t0 + (t1 - t0) * i / n; zz = z + dz * (1 - math.cos(t)) / 2
        for o, hh in ((0, h / 2), (0, -h / 2), (-th, -h / 2), (-th, h / 2)): v.append(((k["a"] + off + o) * math.sin(t), k["cy"] + (k["b"] + off + o) * math.cos(t), zz + hh))
    for i in range(n):
        for j in range(4): a, b = i * 4 + j, i * 4 + (j + 1) % 4; f.append([a, b, b + 4, a + 4])
    f.append([3, 2, 1, 0]); m = n * 4; f.append([m, m + 1, m + 2, m + 3]); return v, f
def tactical(cover, goggles="up", headset=True):
    k = skull(); ze = k["ze"]
    rim = lambda c: ze + .034 + (.018 * c * c if c > 0 else -.062 * (-c) ** 1.6)
    hel = hard("helmet", mat("helmet", color=(.1, .1, .1), camo=cover, rough=.86, fscale=8, fstr=.45, dirt=0), [shell(k, .026, rim, .009)], 1.2)
    blk = mat("hard", color=(.020, .021, .023), rough=.55, fabric=None, fstr=.25, dirt=0); lens = mat("lens", color=(.030, .022, .012), rough=.10, fabric=None, fstr=0, dirt=0, skin=True)
    A, B, cy = k["a"] + .026, k["b"] + .026, k["cy"]; ch = []
    for s in (-1, 1):
        ch += [box((.010, .120, .020), (s * (A + .001), cy - .004, ze + .062), (0, s * -.10, 0)), box((.007, .100, .006), (s * (A + .006), cy - .004, ze + .064), (0, s * -.10, 0), .001)]
        ch += [box((.012, .022, .026), (s * (A - .004), cy + .062, ze + .060), (0, 0, s * .35))]
    ch += [box((.036, .010, .044), (0, cy + B - .006, ze + .090), (.42, 0, 0)), box((.022, .010, .024), (0, cy + B - .001, ze + .092), (.42, 0, 0), .002), box((.060, .008, .050), (0, cy - B + .008, ze + .060), (.10, 0, 0))]
    if headset:
        for s in (-1, 1): ch += [box((.066, .078, .034), (s * (k["a"] + .020), cy - .006, ze - .006), (0, math.pi / 2, 0), .008, True), box((.014, .012, .06), (s * (k["a"] + .032), cy - .006, ze + .040), (0, 0, 0), .003)]
        ch += [box((.006, .075, .006), (-(k["a"] + .012), cy + .055, ze - .052), (-.35, 0, .25), .002), box((.016, .022, .014), (-(k["a"] - .012), cy + .093, ze - .068), (0, 0, .5), .004)]
    out = [hel]; gl = []
    if goggles:
        z, o = (ze + .002, .020) if goggles == "on" else (ze + .072, .036); w = .92
        ch += [band(k, o + .006, z + .027, .010, .016, -w, w), band(k, o + .006, z - .027, .010, .016, -w, w), band(k, o + .004, z, .030, .003, w, 2 * math.pi - w, 40, 0 if goggles == "on" else -.045)]
        for s in (-1, 1): ch.append(band(k, o + .007, z, .062, .017, s * w - .06, s * w + .06, 4))
        gl = [band(k, o + .002, z, .050, .003, -w, w)]
    out.append(hard("hard", blk, ch, .9))
    if gl: out.append(hard("lens", lens, gl, .8))
    return out
def gasmask():
    return hat("gasmask", "gredal_gas_mask.mhclo", os.path.basename(find("gredal_gas_mask", ".obj")), os.path.basename(find("gredal_gas_mask", ".png")), None, tint=(.16, .17, .19), sat=.3, rough=.45, fabric=None, fstr=.15, dirt=0, ratio=.6)
def find(d, ext): return [p for p in INDEX.values() if d in p and p.endswith(ext)][0]

def dress(name, parts):
    d = {p.name: p for p in parts}
    top = d.get("jacket") or d.get("coverall"); legs = d.get("pants") or d.get("coverall")
    if "bandana" in d:
        for h in ("beanie", "cap"):
            if h in d: cull(d["bandana"], tuck(d["bandana"], d[h], .003, .03))
    if "jacket" in d:        # 收窄外套下摆
        v = top.v; k = np.clip((1.02 - v[:, 2]) / .12, 0, 1)[:, None] * (np.abs(v[:, :1]) < .30); c = np.array([[0, torso_axis(0)[1]]]); v[:, :2] = v[:, :2] * (1 - .13 * k) + c * .13 * k
    if "vest" in d and top: cull(top, tuck(top, d["vest"], .010, .02, lambda v: v.z > .80 and abs(v.x) < .30, torso_axis))
    if "pants" in d and "jacket" in d: cull(d["pants"], tuck(d["pants"], d["jacket"], .006, .05, lambda v: v.z > .80, torso_axis))
    if legs and "boots" in d: cull(legs, tuck(legs, d["boots"], .005, .03, lambda v: v.z < .46, leg_axis))
    if "gloves" in d and top: cull(d["gloves"], tuck(d["gloves"], top, .003, .03))
    for h in ("helmet", "beanie", "cap", "bandana", "gasmask"):
        if h in d and "stubble" in d and h == "cap": tuck(d["stubble"], d[h], .003, .03)
        if h in d: cull(d["head"], tuck(d["head"], d[h], .003, .03, lambda v: v.z > 1.5))
    if "bandana" in d and "helmet" in d: tuck(d["bandana"], d["helmet"], .003, .03)
    if "head" in d and top: cull(d["head"], tuck(d["head"], top, .003, .04, lambda v: v.z < 1.56))
    finish(name, parts)

def stubble():        # 贴头皮的短发壳：帽檐以下的后脑和鬓角
    p = body("stubble", mat("stubble", color=(.030, .022, .016), rough=.85, fabric="Fabric030", fscale=14, fstr=1.0, dirt=0), lambda c: c[2] > skull()["ze"] - .028 - .02 * (c[1] < -.02) and c[1] < skull()["ye"] - .085)
    p.v = p.v + normals(p) * .0025; return p
def t0(): dress("t0", face() + [jacket(camo=TAN, rough=.9), pants(color=(.205, .160, .100), rough=.9), vest((.82, .70, .60), .6), boots((2.2, 1.45, .9)), gloves((.060, .045, .032)),
    hat("beanie", "mindfront_knitted_hat_01.mhclo", "knitted_hat_01.obj", "Knitted_Hat_01.png", "Knitted_Hat_01_NRM.png", tint=(.10, .085, .07), rough=.95, fabric=None, dirt=0), bandana()])
def t1(): dress("t1", face("skin_middleage_caucasian_male.jpg", (.88, .80, .74)) + [jacket(camo=OLV, rough=.9), pants(color=(.2, .2, .2), camo=OLV, rough=.9), vest((.78, .62, .52), .55), boots((1.7, 1.2, .8)), gloves((.035, .032, .028)),
    hat("cap", "mindfront_patrol_cap.mhclo", "patrol_cap.obj", "Patrol_Cap.png", "Patrol_Cap_NRM.png", tint=(1.25, 1.1, .85), rough=.92, dirt=0), stubble(), bandana(tint=(.25, .25, .22), sat=.2)])
def t2(): dress("t2", face("skin_middleage_caucasian_male.jpg", (.80, .70, .62)) + [coverall(color=(.150, .118, .072), rough=.92), vest((.62, .54, .46), .6), boots((1.9, 1.3, .8)), gloves((.050, .040, .030)),
    hat("beanie", "mindfront_knitted_hat_01.mhclo", "knitted_hat_01.obj", "Knitted_Hat_01.png", "Knitted_Hat_01_NRM.png", tint=(.20, .045, .025), rough=.95, fabric=None, dirt=0), bandana(tint=(.10, .09, .08), sat=.1)])
def c0(): dress("c0", face() + [coverall(color=NAVY, rough=.88), vest((.30, .34, .42), .15), boots(bright=.8, dirt=.22), gloves()] + tactical(NIGHT, None) + [gasmask()])
def c1(): dress("c1", face() + [coverall(color=(.027, .039, .072), rough=.88), vest((.24, .28, .36), .15), boots(bright=.8, dirt=.22), gloves()] + tactical(PLAIN, 'on') + [bandana(tint=(.05, .06, .09), sat=.1, bright=1.4)])
def c2(): dress("c2", face("skin_young_african_male.jpg") + [jacket(camo=NIGHT, rough=.88), pants(color=(.030, .040, .064), rough=.88, dirt=.12), vest((.26, .30, .38), .15), boots(bright=.8, dirt=.22), gloves()] + tactical(NIGHT, 'up') + [bandana(tint=(.045, .05, .07), sat=.1, bright=1.4)])

ARM = [i for i, b in enumerate(BN) if any(x in b for x in ("upperarm", "lowerarm", "hand", "index", "middle", "ring", "pinky", "thumb"))]
def arms(name, top, glove):
    # 只留肘部附近以下，单独烘焙，供第一人称近看
    e = abs(joint(rig["lowerarm_r"]["head"])[0]); s = abs(joint(rig["upperarm_r"]["head"])[0])
    top.f = [f for f in top.f if np.abs(top.v[f[0]][:, 0]).min() > s + (e - s) * .45]; top.ratio = 4
    for p in (top, glove): w = np.zeros_like(p.w); w[:, ARM] = p.w[:, ARM]; p.w = w / np.maximum(w.sum(1, keepdims=True), 1e-6)
    for sd in ("l", "r"):                                        # 收窄袖子，近看不挡视线
        a, b = joint(rig["lowerarm_" + sd]["head"]), joint(rig["hand_" + sd]["head"]); d = b - a
        m = (top.v[:, 0] * a[0]) > 0; t = np.clip(((top.v - a) @ d) / (d @ d), -.6, 1.2)[:, None]; c = a + d * t
        k = .82 - .24 * np.clip(t, 0, 1); top.v[m] = (c + (top.v - c) * k)[m]
    cull(glove, tuck(glove, top, .003, .03)); finish(name, [top, glove])
def arms_t(): arms("arms_t", jacket(camo=TAN, rough=.9, dirt=0), gloves((.075, .055, .036), 1.6))
def arms_c(): arms("arms_c", jacket(camo=NIGHT, rough=.88, dirt=0), gloves((.030, .031, .035), 1.6))

for n in sys.argv[3:]:
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    globals()[n]()
