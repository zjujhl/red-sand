"""把下载的 CC0/CC-BY 枪械素材整理成游戏用模型。
用法: python build_weapons.py 素材目录 输出目录 武器id...   （需要 pip install bpy pillow numpy）
输出 <id>.glb（节点 body/mag/slide，枪口朝 -Z，原点在握把顶部，单位米）
     <id>_col.png <id>_orm.png(AO/粗糙/金属) <id>_nrm.png
"""
import bpy, sys, os, math, re, tempfile, zlib
import numpy as np
from mathutils import Vector, Matrix
from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
TMP = tempfile.mkdtemp()

# ---------- 载入 ----------
def load(p):
    p = os.path.join(SRC, p)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if p.endswith(".blend"): bpy.ops.wm.open_mainfile(filepath=p, load_ui=False, use_scripts=False)
    elif p.lower().endswith(".fbx"): bpy.ops.import_scene.fbx(filepath=p)
    elif p.endswith(".obj"): bpy.ops.wm.obj_import(filepath=p)
    else: bpy.ops.import_scene.gltf(filepath=p)
    return p

def bake_objs(keep):
    """取世界坐标下的最终网格，去掉修改器和骨架"""
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    out = []
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH"]:
        if not keep(o): continue
        ev = o.evaluated_get(dg)
        me = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
        me.transform(o.matrix_world)
        if o.matrix_world.determinant() < 0: me.flip_normals()
        n = bpy.data.objects.new("x_" + o.name, me)
        n["src"] = o.name
        out.append(n)
    for o in list(bpy.data.objects):
        if o not in out: bpy.data.objects.remove(o)
    for n in out: bpy.context.scene.collection.objects.link(n)
    return out

def select(objs, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = active or objs[0]

def join(objs, name):
    select(objs)
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name; o.data.name = name
    return o

def split_loose(o):
    select([o])
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=1e-6, use_sharp_edge_from_normals=True)
    bpy.ops.mesh.separate(type="LOOSE"); bpy.ops.object.mode_set(mode="OBJECT")
    return list(bpy.context.selected_objects)

def bbox(objs):
    a = np.concatenate([np.array([v.co[:] for v in o.data.vertices]) for o in objs])
    return Vector(a.min(0)), Vector(a.max(0))

def xf(objs, m):
    for o in objs: o.data.transform(m)

# ---------- 贴图 ----------
def pil(img):
    p = os.path.join(TMP, "%08x.png" % zlib.crc32(img.name.encode()))
    if not os.path.exists(p):
        w, h = img.size
        a = np.empty(w * h * 4, np.float32); img.pixels.foreach_get(a)
        Image.fromarray((np.clip(a.reshape(h, w, 4)[::-1], 0, 1) * 255 + .5).astype(np.uint8)).save(p, compress_level=1)
    return Image.open(p)

def trace(sock):
    """从输入口往回找贴图，返回 (PIL图, 通道) 或 None"""
    ch = None
    for _ in range(8):
        if not sock or not sock.is_linked: return None
        l = sock.links[0]; n = l.from_node
        if n.type == "TEX_IMAGE":
            return (pil(n.image), ch) if n.image and n.image.size[0] else None
        if n.type in ("SEPARATE_COLOR", "SEPRGB"): ch = {"Red": 0, "R": 0, "Green": 1, "G": 1, "Blue": 2, "B": 2}[l.from_socket.name]
        nxt = [i for i in n.inputs if i.is_linked]
        pref = [i for i in nxt if i.name in ("Color", "Color1", "A", "Image", "Normal")]
        if not nxt: return None
        sock = (pref or nxt)[0]
    return None

def tex_of(mat):
    out = {}
    if not mat or not mat.node_tree: return out
    b = [n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"]
    if not b: return out
    b = b[0]
    for k, s in (("col", "Base Color"), ("rough", "Roughness"), ("metal", "Metallic"), ("nrm", "Normal")):
        out[k] = trace(b.inputs[s])
        if k != "nrm": out[k + "_v"] = b.inputs[s].default_value if k != "col" else tuple(b.inputs[s].default_value)[:3]
    return out

def srgb(c):
    return tuple(int(255 * (12.92 * x if x < .0031308 else 1.055 * x ** (1 / 2.4) - .055)) for x in c)

def tile(t, size):
    def one(k, default):
        v = t.get(k)
        if v is None: return None
        im, ch = v
        im = im.convert("RGBA")
        im = im.split()[ch if ch is not None else 0] if k in ("rough", "metal", "ao") else im.convert("RGB")
        return im.resize((size, size), Image.LANCZOS)
    col = one("col", 0) or Image.new("RGB", (size, size), srgb(t.get("col_v", (.1, .1, .1))))
    ro = one("rough", 0) or Image.new("L", (size, size), int(255 * t.get("rough_v", .5)))
    me = one("metal", 0) or Image.new("L", (size, size), int(255 * t.get("metal_v", 0)))
    ao = one("ao", 0) or Image.new("L", (size, size), 255)
    nr = one("nrm", 0) or Image.new("RGB", (size, size), (128, 128, 255))
    if t.get("tint"): col = Image.fromarray(np.clip(np.asarray(col, np.float32) * np.array(t["tint"]), 0, 255).astype(np.uint8))
    return col, Image.merge("RGB", (ao, ro, me)), nr

def atlas(objs, texs, size):
    """把多个材质合并进一张图集，texs: 材质名 -> 贴图表"""
    names = []
    for o in objs:
        for m in o.data.materials:
            n = m.name if m else ""
            if n not in names: names.append(n)
        if not o.data.materials and "" not in names: names.append("")
    n = len(names); gx = 1 if n == 1 else (2 if n <= 4 else 3); gy = math.ceil(n / gx)
    s = size // gx if n > 1 else size
    big = [Image.new("RGB", (gx * s, gy * s)) for _ in range(3)]
    for i, k in enumerate(names):
        x, y = i % gx, i // gx
        for b, im in zip(big, tile(texs(k), s)): b.paste(im, (x * s, y * s))
    for o in objs:
        me = o.data; uv = me.uv_layers.active.data
        for f in me.polygons:
            m = me.materials[f.material_index] if len(me.materials) else None
            i = names.index(m.name if m else ""); x, y = i % gx, i // gx
            cu = sum(uv[l].uv[0] for l in f.loop_indices) / f.loop_total; cv = sum(uv[l].uv[1] for l in f.loop_indices) / f.loop_total
            for l in f.loop_indices:
                u, v = uv[l].uv; u -= math.floor(cu); v -= math.floor(cv)
                uv[l].uv = ((x + u) / gx, 1 - (y + 1 - v) / gy)
    return big

# ---------- 程序化材质烘焙（给没有贴图的模型） ----------
def smart_mat(name, col, metal, rough, wear=(.42, .42, .42), wear_amt=1.0, grain=0.0, scale=1.0, src=None):
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; N, L = nt.nodes, nt.links; N.clear()
    def node(t, **k):
        n = N.new(t)
        for a, b in k.items(): setattr(n, a, b)
        return n
    def math_(op, a, b=None, c=False):
        n = node("ShaderNodeMath", operation=op, use_clamp=c)
        for i, v in enumerate((a, b)):
            if v is None: continue
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: L.new(v, n.inputs[i])
        return n.outputs[0]
    def mix(f, a, b):
        n = node("ShaderNodeMix", data_type="RGBA"); n.inputs[0].default_value = 0
        L.new(f, n.inputs[0]) if not isinstance(f, (int, float)) else setattr(n.inputs[0], "default_value", f)
        for i, v in ((6, a), (7, b)):
            if isinstance(v, tuple): n.inputs[i].default_value = (*v, 1)
            else: L.new(v, n.inputs[i])
        return n.outputs[2]
    tc = node("ShaderNodeTexCoord").outputs["Object"]
    def noise(s, d=6, stretch=None):
        n = node("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = s * scale; n.inputs["Detail"].default_value = d
        v = tc
        if stretch:
            mp = node("ShaderNodeMapping"); mp.inputs["Scale"].default_value = stretch; L.new(tc, mp.inputs[0]); v = mp.outputs[0]
        L.new(v, n.inputs["Vector"]); return n.outputs[0]
    geo = node("ShaderNodeNewGeometry")
    bev = node("ShaderNodeBevel", samples=6); bev.inputs["Radius"].default_value = .0022
    dot = node("ShaderNodeVectorMath", operation="DOT_PRODUCT"); L.new(bev.outputs[0], dot.inputs[0]); L.new(geo.outputs["Normal"], dot.inputs[1])
    edge = math_("MULTIPLY", math_("SUBTRACT", 1.0, dot.outputs["Value"]), 9.0, True)
    n1 = noise(95); n2 = noise(420, 4); n3 = noise(18)
    worn = math_("MULTIPLY", edge, math_("MULTIPLY", math_("SUBTRACT", n1, .36), 3.4 * wear_amt, True), True)
    ao = node("ShaderNodeAmbientOcclusion", samples=6); ao.inputs["Distance"].default_value = .02
    base = col
    if src:   # 用原贴图里的颜色区分木头和金属
        uvn = node("ShaderNodeUVMap", uv_map=src[1]); ti = node("ShaderNodeTexImage", image=src[0]); L.new(uvn.outputs[0], ti.inputs[0])
        hsv = node("ShaderNodeSeparateColor", mode="HSV"); L.new(ti.outputs[0], hsv.inputs[0])
        wood = math_("GREATER_THAN", hsv.outputs[1], .45)
    if grain or src:
        w = node("ShaderNodeTexWave", wave_type="RINGS", rings_direction="Y"); w.inputs["Scale"].default_value = 26 * scale; w.inputs["Distortion"].default_value = 5.5; w.inputs["Detail"].default_value = 4; w.inputs["Detail Scale"].default_value = 2
        mp = node("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (1, .10, 1); L.new(tc, mp.inputs[0]); L.new(mp.outputs[0], w.inputs["Vector"])
        fine = noise(260, 5, (1, .05, 1))
        g = math_("ADD", math_("MULTIPLY", w.outputs[1], .55), math_("MULTIPLY", fine, .55))
        woodc = mix(g, (.035, .013, .005), (.21, .085, .030))
    var = mix(n3, tuple(c * .72 for c in col), tuple(min(1, c * 1.30) for c in col))
    if grain: base, metal_s, rough_s = woodc, 0.0, math_("ADD", .30, math_("MULTIPLY", n1, .30))
    else: base, metal_s, rough_s = var, metal, math_("ADD", rough - .16, math_("MULTIPLY", n1, .20)); rough_s = math_("ADD", rough_s, math_("MULTIPLY", n2, .12))
    if src:
        base = mix(wood, base, woodc); metal_s = math_("MULTIPLY", metal, math_("SUBTRACT", 1.0, wood)); worn = math_("MULTIPLY", worn, math_("SUBTRACT", 1.0, math_("MULTIPLY", wood, .8)))
    dirt = math_("MULTIPLY", math_("SUBTRACT", 1.0, ao.outputs[1]), .75, True)
    c = mix(worn, base, wear if not grain else (.33, .17, .08)); c = mix(dirt, c, tuple(x * .35 for x in col) if not grain else (.02, .009, .005))
    orm = node("ShaderNodeCombineColor"); L.new(ao.outputs[1], orm.inputs[0])
    r = math_("SUBTRACT", rough_s, math_("MULTIPLY", worn, .14), True); L.new(r, orm.inputs[1])
    mv = metal_s if not isinstance(metal_s, (int, float)) else None
    mm = math_("MAXIMUM", mv if mv is not None else float(metal_s), math_("MULTIPLY", worn, 0.0 if (grain or metal < .05 and wear_amt < .6) else .95)); L.new(mm, orm.inputs[2])
    bump = node("ShaderNodeBump"); bump.inputs["Strength"].default_value = .10 if not grain else .16; bump.inputs["Distance"].default_value = .0006
    L.new(n2 if not (grain or src) else (g if grain else n2), bump.inputs["Height"]); L.new(bev.outputs[0], bump.inputs["Normal"])
    em = node("ShaderNodeEmission", name="EM"); di = node("ShaderNodeBsdfDiffuse", name="DI"); L.new(bump.outputs[0], di.inputs["Normal"])
    node("ShaderNodeOutputMaterial", name="OUT")
    m["c"] = 1; m["_c"] = c.node.name; m["_ci"] = list(c.node.outputs).index(c); m["_o"] = orm.name
    t = node("ShaderNodeTexImage", name="TARGET")
    return m

def bake(objs, size, name):
    """所有物体展到同一张 UV 上再烘焙"""
    for o in objs:
        me = o.data; l = me.uv_layers.new(name="bake"); me.uv_layers.active = l; l.active_render = True
    select(objs); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=.004, rotate_method="AXIS_ALIGNED"); bpy.ops.object.mode_set(mode="OBJECT")
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 5; sc.cycles.use_denoising = False
    mats = {m for o in objs for m in o.data.materials}; res = []
    for kind in ("c", "o", "n"):
        img = bpy.data.images.new("b" + kind, size, size); img.colorspace_settings.name = "sRGB" if kind == "c" else "Non-Color"
        for m in mats:
            N, L = m.node_tree.nodes, m.node_tree.links
            N["TARGET"].image = img; N.active = N["TARGET"]
            for lk in list(N["OUT"].inputs[0].links) + list(N["EM"].inputs[0].links): L.remove(lk)
            if kind == "n": L.new(N["DI"].outputs[0], N["OUT"].inputs[0])
            else:
                L.new(N[m["_c"]].outputs[m["_ci"]] if kind == "c" else N[m["_o"]].outputs[0], N["EM"].inputs[0]); L.new(N["EM"].outputs[0], N["OUT"].inputs[0])
        select(objs); bpy.ops.object.bake(type="NORMAL" if kind == "n" else "EMIT", margin=8, use_clear=True)
        res.append(pil(img).convert("RGB"))
    for o in objs:
        for l in [l for l in o.data.uv_layers if l.name != "bake"]: o.data.uv_layers.remove(l)
    return res

# ---------- 输出 ----------
def export(wid, groups, maps, smooth=None):
    os.makedirs(OUT, exist_ok=True)
    mat = bpy.data.materials.new("m")
    done = []
    for g, objs in groups.items():
        if not objs: continue
        for o in objs:
            while len(o.data.uv_layers) > 1: o.data.uv_layers.remove(o.data.uv_layers[-1] if o.data.uv_layers[0].active else o.data.uv_layers[0])
            o.data.uv_layers[0].name = "UVMap"; o.data.materials.clear(); o.data.materials.append(mat)
            for f in o.data.polygons: f.material_index = 0
        o = join(objs, g)
        select([o]); o.modifiers.new("t", "TRIANGULATE").keep_custom_normals = True; bpy.ops.object.modifier_apply(modifier="t")
        if smooth:
            select([o]); bpy.ops.object.shade_smooth_by_angle(angle=math.radians(smooth))
        done.append(o)
        lo, hi = bbox([o]); print(wid, g, "tris", sum(len(f.vertices) - 2 for f in o.data.polygons), "lo", [round(x, 3) for x in (lo.x, lo.z, -hi.y)], "hi", [round(x, 3) for x in (hi.x, hi.z, -lo.y)])
    select(done)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, wid + ".glb"), export_format="GLB", use_selection=True, export_materials="NONE", export_tangents=True, export_yup=True, export_animations=False)
    for im, k in zip(maps, ("col", "orm", "nrm")): im.save(os.path.join(OUT, f"{wid}_{k}.png"))

def place(objs, turn, length, muzzle, top):
    """turn: 绕竖轴旋转角度；length: 实际总长；原点取在距枪口 muzzle、距最高点 top 的位置"""
    xf(objs, Matrix.Rotation(math.radians(turn), 4, "Z"))
    lo, hi = bbox(objs); s = length / (hi.y - lo.y)
    c = Vector(((lo.x + hi.x) / 2, hi.y - muzzle / s, hi.z - top / s))
    xf(objs, Matrix.Scale(s, 4) @ Matrix.Translation(-c))

def files(prefix, kinds):
    d = {k: (Image.open(os.path.join(SRC, prefix + v)), None) for k, v in kinds.items()}
    return lambda _n: d

def mats_tex(_=None):
    return lambda n: tex_of(bpy.data.materials.get(n))

# ---------- 各武器 ----------
def k47():
    load("oga/akm54.blend"); o = bake_objs(lambda o: True)[0]; T = tex_of(o.data.materials[0])
    ao = [i for i in bpy.data.images if "AmbientOcclusion" in i.name]
    if ao: T["ao"] = (pil(ao[0]), None)
    ps = split_loose(o); mag = [p for p in ps if bbox([p])[0].z < -.2]
    slide = [p for p in ps if abs(bbox([p])[1].x - .036) < .003]
    slide = []       # 枪机与机匣盖连成一体，不单独活动
    xf(ps, Matrix.Translation((0, .185, .072)))
    m = atlas(ps, lambda n: T, 2048)
    export("k47", {"body": [p for p in ps if p not in mag + slide], "mag": mag}, m)

def r4():
    load("oga/x_m4a1_0/M4A1/M4A1.fbx"); ps = bake_objs(lambda o: True)
    place(ps, 0, .84, .555, .108)
    m = atlas(ps, files("oga/x_m4a1_0/M4A1/M4A1_", dict(col="Base_Color.png", rough="Roughness.png", metal="Metallic.png", nrm="Normal.png")), 2048)
    g = lambda *k: [p for p in ps if p["src"] in k]
    mag, sl = g("Magazine"), g("Charging_Handle")
    export("r4", {"body": [p for p in ps if p not in mag + sl], "mag": mag, "slide": sl}, m)

def n96():
    load("ph/bolt_action_rifle_7_62/bolt_action_rifle_7_62.gltf"); ps = bake_objs(lambda o: "bullet" not in o.name)
    place(ps, 90, 1.231, .955, .112)
    m = atlas(ps, mats_tex(), 4096); sl = [p for p in ps if "_bolt_" in p["src"]]
    m = [x.crop((0, 0, x.width, x.height)) for x in m]
    export("n96", {"body": [p for p in ps if p not in sl], "slide": sl}, m)

def g9():
    load("ph/service_pistol/service_pistol.gltf")
    ps = bake_objs(lambda o: o.name.endswith("_b") and "magazine" not in o.name or o.name.endswith("magazine_loaded"))
    mag = [p for p in ps if "magazine" in p["src"]]; body = [p for p in ps if p not in mag]
    for p in ps: print(p["src"], [tuple(round(x, 3) for x in v) for v in bbox([p])])
    lo, hi = bbox(body); ml, mh = bbox(mag)
    # 弹匣原本摆在枪旁边，移回握把里
    xf(mag, Matrix.Translation((lo.x + .042 - ml.x, (lo.y + hi.y) / 2 - (ml.y + mh.y) / 2, lo.z + .001 - ml.z)))
    place(ps, 90, .216, .166, .040)
    sl = [p for p in ps if "slide" in p["src"]]
    export("g9", {"body": [p for p in body if p not in sl], "mag": mag, "slide": sl}, atlas(ps, mats_tex(), 2048))

def hawk():
    load("oga/x_de/Export/Desert Eagle Export.blend"); ps = bake_objs(lambda o: o.name != "Bullets")
    P = "oga/x_de/Export/Textures/Desert Eagle 6_"
    tx = {k: files(P + k, dict(col="_BaseColor.png", rough="_Roughness.png", metal="_Metallic.png"))(0) for k in ("Barrel", "Frame", "Grip", "Magazine", "Slide", "Accessories")}
    nm = {n.name: tex_of(n).get("nrm") for n in bpy.data.materials}
    for k in tx: tx[k]["nrm"] = nm.get(k)
    print({k: bool(v.get("nrm")) for k, v in tx.items()})
    place(ps, 180, .272, .208, .058)
    m = atlas(ps, lambda n: tx.get(n.split(".")[0], tx["Frame"]), 3072)
    g = lambda *k: [p for p in ps if p["src"] in k]
    sl = g("Slide", "Safety", "Safety Screw", "Ironsights Back", "Bolt"); mag = g("Magazine")
    export("hawk", {"body": [p for p in ps if p not in sl + mag], "mag": mag, "slide": sl}, m)

def u45():
    d = "mh/eq2/clothes/jaldmic_m1911a1/"; load(d + "colt_m1911a1.obj"); o = bake_objs(lambda o: True)[0]
    img = bpy.data.images.load(os.path.join(SRC, d + "colt_m1911a1.png")); old = o.data.uv_layers[0].name
    ps = split_loose(o); a = np.concatenate([np.array([v.co[:] for v in p.data.vertices]) for p in ps[:1] + ps[1:]])
    P = lambda p: np.array([v.co[:] for v in p.data.vertices])
    def slim(p):
        q = P(p); d = np.linalg.svd(q - q.mean(0))[1]; return d[0] / d[1] if len(q) > 60 else 0
    tube = P(max(ps, key=slim)); c = tube.mean(0); ax = np.linalg.svd(tube - c)[2][0]      # 枪管 = 最细长的部件
    g = a.mean(0) - c; ax = -ax if ax.dot(g) > 0 else ax                                  # 枪管在前，重心在后下方
    up = -(g - ax * g.dot(ax)); up /= np.linalg.norm(up)
    r = np.cross(ax, up); M = Matrix(((*r, 0), (*ax, 0), (*up, 0), (0, 0, 0, 1)))
    if M.determinant() < 0: print("镜像!")
    xf(ps, M); place(ps, 0, .216, .160, .042)
    m = smart_mat("steel", (.055, .058, .064), .92, .42, src=(img, old))
    for p in ps: p.data.materials.clear(); p.data.materials.append(m)
    for p in ps: print(len(p.data.vertices), [tuple(round(x, 3) for x in v) for v in bbox([p])])
    sl = [p for p in ps if bbox([p])[0].z > .004]
    maps = bake(ps, 2048, "u45")
    export("u45", {"body": [p for p in ps if p not in sl], "slide": sl}, maps, 40)

def v10():
    load("oga/uzi.blend"); ps = bake_objs(lambda o: o.name in ("Body", "Mag"))
    place(ps, -90, .300, .172, .088)
    mag = [p for p in ps if p["src"] == "Mag"]; body = split_loose([p for p in ps if p["src"] == "Body"][0])
    st = smart_mat("steel", (.030, .031, .034), .85, .46); po = smart_mat("poly", (.022, .022, .024), .0, .62, (.10, .10, .10), .5)
    for p in body:
        lo, hi = bbox([p]); p.data.materials.clear(); p.data.materials.append(po if lo.z < -.09 and hi.z < .03 else st)
    for p in mag: p.data.materials.clear(); p.data.materials.append(st)
    ps = body + mag; maps = bake(ps, 2048, "v10")
    export("v10", {"body": body, "mag": mag}, maps, 35)

def s12():
    load("oga/Benelli%20M1.blend"); ps = bake_objs(lambda o: True)
    place(ps, -90, 1.02, .745, .052)
    for p in ps: print(p["src"], [tuple(round(x, 3) for x in v) for v in bbox([p])])
    st = smart_mat("steel", (.028, .029, .032), .9, .40); po = smart_mat("poly", (.020, .020, .021), .0, .60, (.09, .09, .09), .5)
    for p in ps:
        select([p]); b = p.modifiers.new("b", "BEVEL"); b.width = .0016; b.segments = 2; b.limit_method = "ANGLE"; b.angle_limit = math.radians(38); bpy.ops.object.modifier_apply(modifier="b")
        p.data.materials.clear(); p.data.materials.append(po if p["src"] in ("Plane", "Plane.002") else st)
    maps = bake(ps, 2048, "s12"); export("s12", {"body": ps}, maps, 38)

def c9():
    """无托短冲锋枪。原贴图是高光/光泽流程，换算成金属/粗糙；枪管前段加长、弹匣缩短，让左手有处可握"""
    load("oga/x_smg/export/smg.obj"); ps = split_loose(bake_objs(lambda o: True)[0])
    Image.MAX_IMAGE_PIXELS = None; Z = 2048
    im = lambda k: np.asarray(Image.open(os.path.join(SRC, "oga/x_smg/" + k + ".tga")).convert("RGB").resize((Z, Z), Image.LANCZOS), np.float32) / 255
    lin = lambda a: np.where(a < .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4); inv = lambda a: np.where(a < .0031308, a * 12.92, 1.055 * np.clip(a, 1e-6, 1) ** (1 / 2.4) - .055)
    D, S, G, A = lin(im("D")), lin(im("S")), im("G")[..., 0], im("AO")[..., 0]; sm = S.max(2); dm = D.max(2)
    metal = np.clip((sm - .045) / .10, 0, 1) * np.clip(1.4 - dm * 6, 0, 1)
    col = D * (1 - metal[..., None]) + np.maximum(S * 1.15, D) * metal[..., None]; col = np.clip(col * 1.9 + .010, 0, .75)
    J = lambda a: Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    tx = dict(col=(J(inv(col)), None), rough=(J(np.clip(1 - G * .92, .12, .95)), None), metal=(J(metal), None), ao=(J(A), None), nrm=(J(im("N")), None))
    g = lambda *k: [p for p in ps if p["k"] in k]
    for p in ps:
        lo, hi = bbox([p]); near = lambda a, b: max(abs(lo.y - a), abs(hi.y - b)) < 2.5
        p["k"] = "mag" if near(202, 236) and lo.z < -200 or lo.z > -22 and hi.z < 4 and lo.y > 200 and hi.y < 236 and hi.x - lo.x < 12 else ("slide" if near(203, 322) or near(202, 324) or near(260, 279) and lo.z > 10 else "body")
        for v in p.data.vertices:
            if v.co.y < 32 and v.co.z < 24: v.co.y -= 55
            if p["k"] == "mag" and v.co.z < -90: v.co.z = -90 + (v.co.z + 90) * .60
    print({k: len(g(k)) for k in ("mag", "slide", "body")})
    xf(ps, Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Scale(.001, 4) @ Matrix.Translation((0, -150, 37)))
    export("c9", {"body": g("body"), "mag": g("mag"), "slide": g("slide")}, atlas(ps, lambda n: tx, Z))

def silencer():
    load("oga/uzi.blend"); ps = bake_objs(lambda o: o.name == "Cylinder"); place(ps, -90, .165, .165, 0)
    lo, hi = bbox(ps); xf(ps, Matrix.Diagonal((1.7, 1, 1.7, 1)) @ Matrix.Translation((0, 0, -(lo.z + hi.z) / 2)))
    st = smart_mat("steel", (.022, .022, .024), .5, .55)
    for p in ps: p.data.materials.clear(); p.data.materials.append(st)
    export("silencer", {"body": ps}, bake(ps, 1024, "s"), 35)

def knife():
    load("oga/x_m9_knife/m9_knife.blend"); ps = bake_objs(lambda o: o.name == "M9-LP")
    T = lambda n: files("oga/x_m9_knife/Textures/" + n + "_", dict(col="albedo.png", rough="roughness.png", metal="metallic.png", nrm="nm.png", ao="ao.png"))(0)
    place(ps, 90, .300, .235, .045)
    export("knife", {"body": ps}, atlas(ps, lambda n: T("Handle" if n.startswith("Handle") else "Knife"), 2048))

def he():
    load("oga/x_mk2_grenade/mk2_grenade.glb"); ps = bake_objs(lambda o: True)
    lo, hi = bbox(ps); xf(ps, Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -(lo.z + hi.z) / 2)))
    export("he", {"body": ps}, atlas(ps, mats_tex(), 1024))

def can(wid, cx, col, band, h):
    load("oga/Grenades.obj"); ps = bake_objs(lambda o: max(o.dimensions) < 40)
    mid = lambda p: sum((bbox([p])[i].x for i in (0, 1))) / 2
    ps = [p for p in ps if abs(mid(p) - cx) < 1.0 and not p["src"].startswith("Sphere")]
    lo, hi = bbox(ps); s = h / (hi.z - lo.z)
    body = max(ps, key=lambda p: len(p.data.vertices) if p["src"].startswith("Cyl") else 0); bl, bh = bbox([body])
    xf(ps, Matrix.Scale(s, 4) @ Matrix.Translation((-(bl.x + bh.x) / 2, -(bl.y + bh.y) / 2, -(lo.z + hi.z) / 2)))
    paint = smart_mat("paint", col, .15, .52); st = smart_mat("st", (.25, .25, .24), .9, .42); bd = smart_mat("bd", band, .1, .5)
    for p in ps:
        if p["src"].startswith("Cyl") and len(p.data.vertices) > 1000:
            select([p]); d = p.modifiers.new("d", "DECIMATE"); d.ratio = .45; bpy.ops.object.modifier_apply(modifier="d")
        p.data.materials.clear(); body_ = p is body or p["src"].startswith("Cylinder.00") and len(p.data.vertices) > 300
        p.data.materials.append(paint if body_ else st)
        if body_:
            p.data.materials.append(bd); lo, hi = bbox([p])
            for f in p.data.polygons:
                t = (f.center.z - lo.z) / (hi.z - lo.z)
                if .70 < t < .80: f.material_index = 1
    export(wid, {"body": ps}, bake(ps, 1024, wid), 40)

def flash(): can("flash", 2.07, (.17, .18, .19), (.55, .56, .58), .135)
def smoke(): can("smoke", -2.2, (.075, .095, .070), (.42, .44, .42), .150)

def inc(): can("inc", -2.2, (.080, .078, .072), (.62, .17, .03), .145)

def molly():
    """燃烧瓶：酒瓶截掉瓶塞，瓶口塞一条搭下来的布"""
    load("ph/wine_bottles_01/wine_bottles_01.gltf"); ps = bake_objs(lambda o: o.name.endswith("bordeaux")); o = ps[0]
    me = o.data; names = [m.name for m in me.materials]; print(names)
    import bmesh
    bm = bmesh.new(); bm.from_mesh(me)
    bad = [i for i, n in enumerate(names) if "wine_red" in n or "cork" in n]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in bad], context="FACES"); bm.to_mesh(me); bm.free()
    lo, hi = bbox(ps); s = .86; c = ((lo.x + hi.x) / 2, (lo.y + hi.y) / 2)
    xf(ps, Matrix.Scale(s, 4) @ Matrix.Translation((-c[0], -c[1], -lo.z - .115)))
    top = bbox(ps)[1].z; print("bottle top", top)
    # 布条：先从瓶口冒出一小截，再折下来贴着瓶颈垂着
    rng = np.random.RandomState(4); N, K = 34, 22
    P = [(0, 0, top - .022), (0, 0, top + .004), (.004, 0, top + .020), (.013, .001, top + .026), (.0225, .002, top + .014), (.0255, .003, top - .008), (.0275, .004, top - .032), (.031, .006, top - .058)]
    W = [.0070, .0082, .0115, .0135, .0150, .0165, .0185, .0200]; D = [.0070, .0078, .0072, .0052, .0040, .0034, .0030, .0024]
    t = np.linspace(0, len(P) - 1, N); idx = np.arange(len(P)); P = np.array([np.interp(t, idx, [p[i] for p in P]) for i in range(3)]).T
    for _ in range(2): P[1:-1] = (P[:-2] + 2 * P[1:-1] + P[2:]) / 4
    W = np.interp(t, idx, W); D = np.interp(t, idx, D); ph = rng.uniform(0, 6.28, 4); V, F, U = [], [], []
    for i in range(N):
        a = P[min(i + 1, N - 1)] - P[max(i - 1, 0)]; a /= np.linalg.norm(a); side = np.array([0, 1., 0]); nn = np.cross(a, side)
        for k in range(K):
            th = 2 * np.pi * k / K; q = i / N
            r = 1 + .16 * np.sin(5 * th + ph[0] + q * 3) + .10 * np.sin(9 * th + ph[1] - q * 6)
            fold = .0030 * np.sin(2.2 * np.cos(th) * 3 + ph[2] + q * 4) * min(1, q * 3)
            V.append(P[i] + side * np.cos(th) * W[i] * r + nn * (np.sin(th) * D[i] * r + fold)); U.append((k / K, q))
    for i in range(N - 1):
        for k in range(K): F.append((i * K + k, i * K + (k + 1) % K, (i + 1) * K + (k + 1) % K, (i + 1) * K + k))
    F.append(tuple(range(K))[::-1]); F.append(tuple((N - 1) * K + k for k in range(K)))
    m2 = bpy.data.meshes.new("rag"); m2.from_pydata([tuple(v) for v in V], [], F); uv = m2.uv_layers.new(name="UVMap")
    for f in m2.polygons:
        ks = [m2.loops[l].vertex_index % K for l in f.loop_indices]; wrap = max(ks) - min(ks) > K // 2
        for l, k in zip(f.loop_indices, ks):
            u, v = U[m2.loops[l].vertex_index]; uv.data[l].uv = ((u + (1 if wrap and k < K // 2 else 0)) * .92 + .02, v * .96 + .02)
    m2.materials.append(bpy.data.materials.new("rag")); m2.calc_loop_triangles(); rag = bpy.data.objects.new("rag", m2); rag["src"] = "rag"; bpy.context.scene.collection.objects.link(rag)
    select([rag]); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.normals_make_consistent(inside=False); bpy.ops.object.mode_set(mode="OBJECT"); bpy.ops.object.shade_smooth()
    z = 512; y, x = np.mgrid[0:z, 0:z]; wv = (np.sin(x * .9) * np.sin(y * .9)); n = rng.rand(16, 16); n = np.asarray(Image.fromarray((n * 255).astype(np.uint8)).resize((z, z), Image.BICUBIC), float) / 255
    burnt = np.clip((y / z - .55) * 2.6 + (n - .5) * .7, 0, 1)[::-1]      # 靠近瓶口的一头干净，垂下来的一头被熏黑
    base = np.array([.60, .54, .43])[None, None] * (.76 + .05 * wv[..., None] + .35 * (n[..., None] - .3)); base = base * (1 - burnt[..., None]) + np.array([.05, .042, .036]) * burnt[..., None]
    R = {"col": (Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8)), None), "rough_v": .93, "metal_v": 0}
    gx = np.gradient(wv * .18 + n * 6, axis=1); gy = np.gradient(wv * .18 + n * 6, axis=0); nr = np.dstack([-gx, gy, np.ones_like(gx) * 1.6]); nr /= np.linalg.norm(nr, axis=2, keepdims=True); R["nrm"] = (Image.fromarray(((nr * .5 + .5) * 255).astype(np.uint8)), None)
    # 玻璃按不透明处理：瓶里有油的部分深，液面以上浅一些
    def T(k):
        if k == "rag": return R
        if "glass" in k: return {"col_v": (.085, .030, .006), "rough_v": .06, "metal_v": 0}
        return tex_of(bpy.data.materials[k])
    ps = [o, rag]; xf(ps, Matrix.Rotation(math.radians(-90), 4, "Z"))      # 布条朝向持瓶人
    m = atlas(ps, T, 1024); export("molly", {"body": ps}, m)

def bomb():
    load("oga/x_plastic_0/plastic.obj"); ps = bake_objs(lambda o: True)
    lo, hi = bbox(ps); print("raw", lo, hi)
    d = "oga/x_plastic_0/"; sp = Image.open(os.path.join(SRC, d + "specular.tga")).convert("L")
    t = dict(col=(Image.open(os.path.join(SRC, d + "diffus.tga")), None), nrm=(Image.open(os.path.join(SRC, d + "normal.tga")), None), rough=(sp.point(lambda v: 235 - int(v * .62)), None), metal_v=0.0)
    s = .27 / max(hi - lo); xf(ps, Matrix.Scale(s, 4) @ Matrix.Translation(-(lo + hi) / 2))
    export("bomb", {"body": ps}, atlas(ps, lambda n: t, 1024))

for w in sys.argv[3:]: globals()[w]()
