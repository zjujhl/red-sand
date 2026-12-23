# 霜岭镇素材：把 Poly Haven（CC0）的贴图、天空、道具和冷杉整理成游戏用的格式。
# 用法（带 bpy、numpy、PIL 的 python）：build_frost.py 素材目录 tex|sky|props|trees [名称…]
import sys, os, json
import numpy as np
from PIL import Image
SRC, WHAT = sys.argv[1:3]; ONLY = sys.argv[3:]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../assets/maps")
lin = lambda a: np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4)
srgb = lambda a: np.where(a <= .0031308, a * 12.92, 1.055 * np.maximum(a, 0) ** (1 / 2.4) - .055)
rd = lambda p, n, m="RGB": np.asarray(Image.open(p).convert(m).resize((n, n), Image.LANCZOS)).astype(np.float32) / 255
def wr(a, p, q=90): Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(p, quality=q)

if WHAT == "tex":
    # 名称 -> (来源, 边长, 实际米数)
    T = dict(snow=("snow_02", 1024, 2.0), cobble=("cobblestone_floor_04", 2048, 1.5), planks=("weathered_planks", 1024, 2.0),
             boards=("dark_wooden_planks", 1024, 2.0), drystone=("stacked_stone_wall", 2048, 2.0), rockface=("rock_face_04", 2048, 2.0), studded=("medieval_wood", 1024, 2.0))
    for k, (s, n, m) in T.items():
        a = rd(f"{SRC}/tex/{s}/diff.jpg", n)
        if k == "cobble":       # 去掉缝里的青苔绿
            g = np.clip((a[..., 1] - np.maximum(a[..., 0], a[..., 2])) * 14 + .1, 0, 1)[..., None]; a = a * (1 - g) + a.mean(-1, keepdims=True) * np.array([.62, .58, .54]) * g
        wr(a, f"{OUT}/mat/{k}_a.jpg"); wr(rd(f"{SRC}/tex/{s}/nor.jpg", n), f"{OUT}/mat/{k}_n.jpg")
        wr(np.stack([rd(f"{SRC}/tex/{s}/{c}.jpg", n, "L") for c in ("ao", "rough", "disp")], -1), f"{OUT}/mat/{k}_o.jpg")
        print(f"\t{k} = [{m * 1.3:.1f}, Vector3({', '.join('%.4f' % x for x in lin(a).reshape(-1, 3).mean(0))})],")

if WHAT == "sky":
    b = open(f"{SRC}/hdr/{ONLY[0]}.hdr", "rb").read(); i = b.index(b"\n\n") + 2; j = b.index(b"\n", i); h, w = [int(x) for x in b[i:j].split()[1::2]]; p = j + 1
    img = np.empty((h, w, 4), np.uint8)
    for y in range(h):
        assert b[p] == 2 and b[p + 1] == 2; p += 4
        for c in range(4):
            x = 0
            while x < w:
                n = b[p]; p += 1
                if n > 128: img[y, x:x + n - 128, c] = b[p]; p += 1; x += n - 128
                else: img[y, x:x + n, c] = np.frombuffer(b, np.uint8, n, p); p += n; x += n
    f = img[..., :3].astype(np.float32) * np.exp2(img[..., 3:].astype(np.float32) - 136)
    L = f.mean(-1); y, x = np.unravel_index(L.argmax(), L.shape); print("太阳方位", x / w * 360, "高度", 90 - y / h * 180, "峰值", L.max(), "上半均值", f[:h // 2].mean((0, 1)))
    cap = float(ONLY[1]); wr(np.sqrt(np.minimum(f / cap, 1)), f"{OUT}/sky/{ONLY[2]}.jpg", 90)

if WHAT == "props":
    import bpy
    # 名称 -> (来源, 目标面数, 贴图边长)
    P = dict(winebarrel=("wine_barrel_01", 1800, 512), bench=("painted_wooden_bench", 630, 512), streetlamp=("street_lamp_01", 3200, 512), stove=("barrel_stove", 2600, 512), handtruck=("hand_truck", 3200, 512),
             stump=("tree_stump_01", 1800, 1024), boulder=("boulder_01", 1500, 1024), axe=("wooden_axe", 500, 256), lantern=("wooden_lantern_01", 1500, 512),
             woodpail=("wooden_bucket_02", 900, 512), ladder=("wooden_ladder", 1600, 512))
    for k, (s, tris, n) in P.items():
        if ONLY and k not in ONLY: continue
        bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=f"{SRC}/mod/{s}/{s}.gltf")
        ob = [o for o in bpy.data.objects if o.type == "MESH"]
        for o in list(bpy.data.objects): o.select_set(o in ob)
        bpy.context.view_layer.objects.active = ob[0]
        if len(ob) > 1: bpy.ops.object.join()
        o = bpy.context.view_layer.objects.active; bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.remove_doubles(threshold=.0001); bpy.ops.object.mode_set(mode="OBJECT")
        tri = o.modifiers.new("t", "TRIANGULATE"); cnt = sum(len(f.vertices) - 2 for f in o.data.polygons)
        if cnt > tris: d = o.modifiers.new("d", "DECIMATE"); d.ratio = tris / cnt
        bpy.ops.object.convert(target="MESH"); o = bpy.context.view_layer.objects.active
        # 所有材质并成一个；玻璃与灯泡面改名为 *_glow
        names = [m.name for m in o.data.materials]; glow = [any(t in m for t in ("glass", "bulb")) for m in names]
        mats = [bpy.data.materials.new(k)] + ([bpy.data.materials.new(k + "_glow")] if any(glow) else [])
        ix = [int(glow[f.material_index]) for f in o.data.polygons]; o.data.materials.clear()
        for m in mats: o.data.materials.append(m)
        for f, i in zip(o.data.polygons, ix): f.material_index = i; f.use_smooth = True
        lo = min(v.co.z for v in o.data.vertices)
        for v in o.data.vertices: v.co.z -= lo
        o.name = k; bpy.ops.export_scene.gltf(filepath=f"{OUT}/models/{k}.glb", export_materials="EXPORT", export_image_format="NONE", export_yup=True, export_animations=False)
        t = f"{SRC}/mod/{s}/textures"; fs = sorted(os.listdir(t)); pick = lambda c: next(f"{t}/{f}" for f in fs if c in f and not any(g in f for g in ("glass", "bulb")))
        wr(rd(pick("diff"), n), f"{OUT}/models/{k}_a.jpg"); wr(rd(pick("nor_gl"), n), f"{OUT}/models/{k}_n.jpg"); wr(rd(pick("arm"), n), f"{OUT}/models/{k}_o.jpg")
        print(k, len(o.data.polygons), [round(x, 2) for x in o.dimensions], names)

if WHAT == "trees":
    # 冷杉切片：4 张过树干的竖片（各取半米厚）+ 12 张水平片，实例数百棵也很省；枝条上的积雪直接烘进颜色
    PX, LAYERS = 256, 12
    T = dict(fir0=("mod2/fir_tree_01", 0), fir1=("mod2/fir_tree_01", 1), fir2=("mod/fir_sapling_medium", 0), fir3=("mod/fir_sapling_medium", 1))
    rng = np.random.default_rng(3)
    for k, (s, mi) in T.items():
        if ONLY and k not in ONLY: continue
        nm = os.path.basename(s); d = json.load(open(f"{SRC}/{s}/{nm}.gltf")); B = np.memmap(f"{SRC}/{s}/{nm}.bin", np.uint8, "r")
        def acc(i):
            a = d["accessors"][i]; v = d["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0)
            c = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]; t = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]; st = v.get("byteStride", 0)
            if st and st != c * np.dtype(t).itemsize: return np.lib.stride_tricks.as_strided(B[o:].view(t) if False else np.frombuffer(B, t, a["count"] * st // np.dtype(t).itemsize, o), (a["count"], c), (st, np.dtype(t).itemsize))
            return np.frombuffer(B, t, a["count"] * c, o).reshape(-1, c)
        node = [n for n in d["nodes"] if "mesh" in n][mi]; P, C, W = [], [], []
        for pr in d["meshes"][node["mesh"]]["primitives"]:
            m = d["materials"][pr["material"]]; tex = m["pbrMetallicRoughness"].get("baseColorTexture"); wood = "twig" not in m["name"]
            im = lin(rd(f"{SRC}/{s}/" + d["images"][d["textures"][tex["index"]]["source"]]["uri"], 1024))
            v, uv, ix = acc(pr["attributes"]["POSITION"]), acc(pr["attributes"]["TEXCOORD_0"]), acc(pr["indices"]).reshape(-1, 3).astype(np.int64)
            a = v[ix]; ar = np.linalg.norm(np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0]), axis=-1) / 2
            n = np.maximum(1, np.minimum(60, ar / (.012 ** 2))).astype(int); f = np.repeat(np.arange(len(ix)), n)
            r = rng.random((len(f), 2)); r[r.sum(1) > 1] = 1 - r[r.sum(1) > 1]; w = np.stack([1 - r.sum(1), r[:, 0], r[:, 1]], -1)[..., None].astype(np.float32)
            p = (a[f] * w).sum(1); u = (uv[ix][f] * w).sum(1) % 1
            P.append(p.astype(np.float32)); C.append(im[(u[:, 1] * 1023).astype(int), (u[:, 0] * 1023).astype(int)].astype(np.float32)); W.append(np.full(len(p), wood))
        P, C, W = np.concatenate(P), np.concatenate(C), np.concatenate(W); H = P[:, 1].max() + .1; R = np.abs(P[:, [0, 2]]).max() + .05
        # 积雪：同一竖柱里最靠上的枝叶
        g = .09; key = (np.floor(P[:, 0] / g).astype(np.int64) + 200) * 1000 + np.floor(P[:, 2] / g).astype(np.int64) + 200
        lay = np.floor((P[:, 1] + .12 * np.sin(P[:, 0] * 3 + P[:, 2] * 2)) / .85).astype(np.int64); kk = key * 64 + lay + 2; top = np.full(kk.max() + 1, -9., np.float32) if kk.max() < 4e8 else None
        np.maximum.at(top, kk, P[:, 1]); dep = top[kk] - P[:, 1]; rad = np.hypot(P[:, 0], P[:, 2])
        tpr = 1 - P[:, 1] / H; cover = np.clip(.40 + .55 * rad / (R * np.clip(tpr, .12, 1)), 0, 1)
        snow = (dep < .11 * cover) & ~(W & (rad < .5)); C = np.where(snow[:, None], np.array([.74, .79, .86]), C * np.array([.62, .74, .72]))
        q = np.floor(P / .05).astype(np.int64) @ np.array([73856093, 19349663, 83492791]); C = C * (.62 + .76 * ((q * 2654435761 % 4294967296) / 4294967296.))[:, None] ** np.where(snow, .35, 1)[:, None]
        # 靠近树干处压暗，做出层次
        ao = np.clip(.38 + .75 * rad / (R * np.clip(tpr, .1, 1)), .35, 1) * np.where(snow, 1, np.clip(1.05 - dep * .9, .45, 1)); C = C * ao[:, None]
        atlas = np.zeros((1024, 2048, 4), np.float32)
        def splat(x, y, z, c, w, h):      # z 越大越靠前
            xi, yi = (x * w).astype(int), (y * h).astype(int); ok = (xi >= 0) & (xi < w) & (yi >= 0) & (yi < h); xi, yi, z, c = xi[ok], yi[ok], z[ok], c[ok]
            o = np.argsort(z, kind="stable"); im = np.zeros((h, w, 4), np.float32); im[yi[o], xi[o], :3] = c[o]; im[yi[o], xi[o], 3] = 1; return im
        for i in range(4):
            t = np.pi * i / 4; q = P[:, 0] * np.cos(t) + P[:, 2] * np.sin(t); e = -P[:, 0] * np.sin(t) + P[:, 2] * np.cos(t); m = np.abs(e) < .55
            im = splat(q[m] / (2 * R) + .5, 1 - P[m, 1] / H, -np.abs(e[m]) + rng.random(m.sum()) * .3, C[m], PX * 2, 2048); im = np.concatenate([im[..., :3] * im[..., 3:], im[..., 3:]], -1).reshape(1024, 2, PX, 2, 4).mean((1, 3)); atlas[:, i * PX:(i + 1) * PX] = im
        lo = P[~W][:, 1].min()
        for i in range(LAYERS):
            y0 = lo + (H - lo) * i / LAYERS; m = (P[:, 1] >= y0) & (P[:, 1] < y0 + (H - lo) / LAYERS)
            im = splat(P[m, 0] / (2 * R) + .5, P[m, 2] / (2 * R) + .5, P[m, 1], C[m], PX * 2, PX * 2); im = np.concatenate([im[..., :3] * im[..., 3:], im[..., 3:]], -1).reshape(PX, 2, PX, 2, 4).mean((1, 3))
            a, b = 1024 + i % 4 * PX, i // 4 * PX; atlas[b:b + PX, a:a + PX] = im
        # 透明处外扩颜色，避免缩小后出现黑边
        c, a = atlas[..., :3].copy(), atlas[..., 3:].copy(); wt = a.copy()
        for _ in range(40):
            hole = wt[..., 0] < .02
            if not hole.any(): break
            sc = sum(np.roll(c, s, x) for x in (0, 1) for s in (1, -1)); sw = sum(np.roll(wt, s, x) for x in (0, 1) for s in (1, -1)); c = np.where(hole[..., None], sc, c); wt = np.where(hole[..., None], sw, wt)
        c = srgb(c / np.maximum(wt, 1e-4)); out = np.concatenate([c, np.clip(a * 1.5, 0, 1)], -1)
        Image.fromarray((np.clip(out, 0, 1) * 255 + .5).astype(np.uint8)).save(f"{OUT}/models/{k}_a.png"); print(f"\t{k} = [{2 * R:.2f}, {H:.2f}, {lo:.2f}],", len(P), "雪", snow.mean().round(2))
