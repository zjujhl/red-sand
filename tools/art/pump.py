"""把霰弹枪的护木拆成可前后滑动的 slide 节点，并补一段露出来的弹仓管。用法: python pump.py 输入.glb 输出.glb"""
import json, struct, sys
import numpy as np

KIND = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}

def split(src, dst):
    b = open(src, "rb").read(); l = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20 + l]); o = 28 + l
    if len(j["meshes"]) > 1:
        return "已拆分过"
    def acc(i):
        a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; k = WIDTH[a["type"]]
        return np.frombuffer(b, KIND[a["componentType"]], a["count"] * k, o + v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, k).copy()
    pr = j["meshes"][0]["primitives"][0]; A = {k: acc(i) for k, i in pr["attributes"].items()}; F = acc(pr["indices"]).reshape(-1, 3).astype(np.int64); P = A["POSITION"]
    # 按位置焊接后求连通块
    _, inv = np.unique(np.round(P, 5), axis=0, return_inverse=True); inv = inv.ravel(); par = np.arange(inv.max() + 1)
    def root(x):
        while par[x] != x: par[x] = par[par[x]]; x = par[x]
        return x
    for t in inv[F]:
        a = root(t[0])
        for q in t[1:]: par[root(q)] = a
    comp = np.array([root(i) for i in range(len(par))])[inv]
    def piece(z0, z1):
        for c in np.unique(comp):
            z = P[comp == c, 2]
            if abs(z.min() - z0) < .004 and abs(z.max() - z1) < .004: return comp == c
        raise SystemExit("找不到部件 %s" % ((z0, z1),))
    fore, barrel = piece(-.475, -.252), piece(-.745, -.253)
    def take(mask, fn=lambda p: p):
        idx = np.full(len(P), -1); idx[mask] = np.arange(mask.sum()); d = {k: v[mask].copy() for k, v in A.items()}
        d["POSITION"] = fn(d["POSITION"]).astype(np.float32)
        return d, idx[F[mask[F[:, 0]]]]
    def shorten(p):                       # 护木缩短，给后拉留出行程；宽度略收，后拉时不与机匣侧面重叠
        p = p.copy(); p[:, 2] = -.474 + (p[:, 2] + .475) * (.142 / .223); return p
    def tube(p):                          # 弹仓管：复用枪管的网格与贴图坐标
        p = p.copy(); c = np.array([0, .032]); p[:, :2] = (p[:, :2] - c) * .80 + np.array([0, -.002]); p[:, 2] = -.484 + (p[:, 2] + .745) * (.240 / .492); return p
    body, bf = take(~fore); tb, tf = take(barrel, tube)
    tf = tf + len(body["POSITION"]); body = {k: np.concatenate([body[k], tb[k]]) for k in body}; bf = np.concatenate([bf, tf]); sl, sf = take(fore, shorten)
    out = bytearray(); views, accs, meshes = [], [], []
    def put(a, typ, comp_t, target, mm=False):
        while len(out) % 4: out.append(0)
        views.append(dict(buffer=0, byteOffset=len(out), byteLength=a.nbytes, target=target)); out.extend(a.tobytes())
        d = dict(bufferView=len(views) - 1, componentType=comp_t, count=len(a) if typ != "SCALAR" else a.size, type=typ)
        if mm: d["min"], d["max"] = a.min(0).tolist(), a.max(0).tolist()
        accs.append(d); return len(accs) - 1
    for name, d, f in (("body", body, bf), ("slide", sl, sf)):
        at = {k: put(v.astype(np.float32), {2: "VEC2", 3: "VEC3", 4: "VEC4"}[v.shape[1]], 5126, 34962, k == "POSITION") for k, v in d.items()}
        meshes.append(dict(name=name, primitives=[dict(attributes=at, indices=put(f.astype(np.uint32).ravel(), "SCALAR", 5125, 34963))]))
    g = dict(asset=j["asset"], scene=0, scenes=[dict(nodes=[0, 1])], nodes=[dict(name=m["name"], mesh=i) for i, m in enumerate(meshes)], meshes=meshes, accessors=accs, bufferViews=views, buffers=[dict(byteLength=len(out))])
    s = json.dumps(g, separators=(",", ":")).encode(); s += b" " * (-len(s) % 4); out += b"\0" * (-len(out) % 4)
    open(dst, "wb").write(struct.pack("<III", 0x46546C67, 2, 28 + len(s) + len(out)) + struct.pack("<II", len(s), 0x4E4F534A) + s + struct.pack("<II", len(out), 0x004E4942) + bytes(out))
    return "护木 %d 面，机身 %d 面" % (len(sf), len(bf))

if __name__ == "__main__":
    print(split(sys.argv[1], sys.argv[2]))
