"""把 build_*.py 的输出装进 assets/，顺带生成武器剪影图标。用法: python install.py 输入目录 assets子目录 [--icons]"""
import bpy, sys, os, glob, shutil
sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import pump
import numpy as np
from PIL import Image, ImageDraw
src, dst = sys.argv[1], sys.argv[2]; os.makedirs(dst, exist_ok=True)
IMP = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/normal_map=%d
mipmaps/generate=true
roughness/mode=0
detect_3d/compress_to=0
"""
def fix_seam(path):
    """裤子和连体服正中的门襟有一条朝里折的面，会被背面剔除成一条缝：翻过来"""
    import struct, json
    b = bytearray(open(path, "rb").read()); l = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20 + l]); o = 28 + l; n = 0
    def acc(i):
        a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        return np.frombuffer(b, {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[a["componentType"]], a["count"] * k, o + v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, k)
    for p in (p for m in j["meshes"] for p in m["primitives"]):
        V = acc(p["attributes"]["POSITION"]); N = acc(p["attributes"]["NORMAL"]); F = acc(p["indices"]).reshape(-1, 3)
        T = V[F]; c = T.mean(1); m = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); m /= np.maximum(np.linalg.norm(m, axis=1, keepdims=True), 1e-12)
        bad = (np.abs(T[:, :, 0]).max(1) < .035) & (c[:, 1] > .70) & (c[:, 1] < 1.45) & (c[:, 2] < -.05) & (m[:, 2] > .5)
        keep = set(F[~bad].ravel().tolist()); own = [i for i in set(F[bad].ravel().tolist()) if i not in keep]
        F[bad] = F[bad][:, ::-1]; N[own] *= -1; n += int(bad.sum())
    open(path, "wb").write(b); return n

for g in sorted(glob.glob(src + "/*.glb")):
    n = os.path.basename(g)[:-4]
    if not os.path.exists(f"{src}/{n}_nrm.png"): continue
    shutil.copy(g, dst)
    if "weapons" not in dst and n[0] in "tc" and n[1:].isdigit(): print(n, "门襟翻面", fix_seam(f"{dst}/{n}.glb"))
    if n == "s12": print(n, pump.split(g, f"{dst}/{n}.glb"))
    for k in ("col", "orm", "nrm"):
        im = Image.open(f"{src}/{n}_{k}.png").convert("RGB"); p = f"{dst}/{n}_{k}.jpg"
        im.save(p, quality=94 if k == "nrm" else 91, subsampling=0 if k != "col" else 2)
        if not os.path.exists(p + ".import"): open(p + ".import", "w").write(IMP % (1 if k == "nrm" else 0))
    if "--icons" in sys.argv:
        bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=g)
        T = []; V = []
        for o in bpy.context.scene.objects:
            if o.type != "MESH": continue
            v = np.array([(o.matrix_world @ x.co)[:] for x in o.data.vertices]); V.append(v)
            for f in o.data.polygons: T.append(v[list(f.vertices)])
        V = np.concatenate(V); y, z, x = V[:, 1], V[:, 2], V[:, 0]
        tip = V[y > y.max() - .012]
        print(n, "muzzle y=%.3f z=%.3f" % ((tip[:, 2].min() + tip[:, 2].max()) / 2, -y.max()), "len %.3f" % np.ptp(y), "| 截面 z:(y底,y顶,半宽)", " ".join("%.2f:(%.3f,%.3f,%.3f)" % (-c, z[m].min(), z[m].max(), np.abs(x[m]).max()) for c in np.arange(y.min() // .06 * .06, y.max(), .06) for m in [np.abs(y - c) < .03] if m.any()))
        w, h = np.ptp(y), np.ptp(z); S = 4; s = min(500 / w, 190 / h) * S if w > .4 else min(250 / w, 190 / h) * S
        W, H = int(w * s) + 6 * S, int(h * s) + 6 * S; im = Image.new("L", (W, H), 0); d = ImageDraw.Draw(im)
        for t in T: d.polygon([((y.max() - p[1]) * s + 3 * S, (z.max() - p[2]) * s + 3 * S) for p in t], fill=255)
        if n == "inc":      # 与烟雾弹外形相近，罐身镂空一朵火焰
            r = im.crop((0, im.height // 2, im.width, im.height)).getbbox(); b = (r[0], 0, r[2], im.height); cx, w = (b[0] + b[2]) / 2, (b[2] - b[0]) * .30; y1 = b[3] - (b[3] - b[1]) * .10; h = (b[3] - b[1]) * .42
            ImageDraw.Draw(im).polygon([(cx + x * w, y1 - y * h) for x, y in ((0, 0), (-.55, .06), (-.92, .28), (-.80, .52), (-.50, .66), (-.42, .46), (-.18, .72), (.02, 1), (.22, .78), (.50, .58), (.56, .40), (.72, .56), (.92, .34), (.62, .08))], fill=0)
        a = im.resize((W // S, H // S), Image.LANCZOS); o = Image.new("RGBA", a.size, (255, 255, 255, 0)); o.putalpha(a); o.save(f"{dst}/icon_{n}.png")
        if not os.path.exists(f"{dst}/icon_{n}.png.import"): open(f"{dst}/icon_{n}.png.import", "w").write((IMP % 0).replace("compress/mode=2", "compress/mode=0"))
