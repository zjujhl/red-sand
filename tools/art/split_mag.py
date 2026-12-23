"""把 n96 的弹匣从枪身网格里拆成单独的 mag 节点（弹匣在原网格里就是独立的几块）。用法: python split_mag.py assets/weapons/n96.glb"""
import json, struct, sys
import numpy as np
LO, HI = np.array([-.0165, -.0265, -.1985]), np.array([.0035, .0275, -.1175])
CT = {5120: "i1", 5121: "u1", 5122: "i2", 5123: "u2", 5125: "u4", 5126: "f4"}; NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
p = sys.argv[1]; b = open(p, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20 + n]); D = bytearray(b[28 + n:])
assert not any(x["name"].startswith("mag") for x in j["nodes"]), "已经拆过"
def rd(i):
    a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]; t = np.dtype(CT[a["componentType"]]); c = NC[a["type"]]; assert "byteStride" not in v
    return np.frombuffer(bytes(D), t, a["count"] * c, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, c).copy()
def wr(x, like):
    while len(D) % 4: D.append(0)
    a = j["accessors"][like]; v = dict(j["bufferViews"][a["bufferView"]]); v["byteOffset"] = len(D); v["byteLength"] = x.nbytes; D.extend(x.tobytes()); j["bufferViews"].append(v)
    q = {k: a[k] for k in ("componentType", "type", "normalized") if k in a}; q.update(bufferView=len(j["bufferViews"]) - 1, count=len(x))
    if "min" in a: q["min"], q["max"] = x.min(0).tolist(), x.max(0).tolist()
    j["accessors"].append(q); return len(j["accessors"]) - 1
nd = next(x for x in j["nodes"] if x["name"].startswith("body")); assert not {"translation", "rotation", "scale"} & set(nd)
pr = j["meshes"][nd["mesh"]]["primitives"]; assert len(pr) == 1; pr = pr[0]
V = rd(pr["attributes"]["POSITION"]); F = rd(pr["indices"]).reshape(-1, 3); inside = ((V > LO) & (V < HI)).all(1); m = inside[F].all(1); print("弹匣三角形", m.sum(), "枪身", (~m).sum())
def part(faces):
    ids = np.unique(faces); mp = np.zeros(len(V), int); mp[ids] = np.arange(len(ids)); q = dict(pr); q["attributes"] = {k: wr(rd(i)[ids], i) for k, i in pr["attributes"].items()}; q["indices"] = wr(mp[faces].astype(rd(pr["indices"]).dtype).reshape(-1, 1), pr["indices"]); return q
mag = part(F[m]); body = part(F[~m]); j["meshes"][nd["mesh"]]["primitives"] = [body]; j["meshes"].append({"name": "mag", "primitives": [mag]}); j["nodes"].append({"name": "mag", "mesh": len(j["meshes"]) - 1}); j["scenes"][0]["nodes"].append(len(j["nodes"]) - 1)
# 只保留还在用的数据
used = [i for i in range(len(j["accessors"])) if any(i == q["indices"] or i in q["attributes"].values() for M in j["meshes"] for q in M["primitives"])]
old = {i: (rd(i), j["accessors"][i]) for i in used}; views = {i: j["bufferViews"][j["accessors"][i]["bufferView"]] for i in used}; ND = bytearray(); NA, NV, mp = [], [], {}
for i, (x, a) in old.items():
    while len(ND) % 4: ND.append(0)
    v = dict(views[i]); v["byteOffset"] = len(ND); v["byteLength"] = x.nbytes; ND.extend(x.tobytes()); NV.append(v); a = dict(a); a.pop("byteOffset", 0); a["bufferView"] = len(NV) - 1; mp[i] = len(NA); NA.append(a)
for M in j["meshes"]:
    for q in M["primitives"]: q["indices"] = mp[q["indices"]]; q["attributes"] = {k: mp[i] for k, i in q["attributes"].items()}
assert "images" not in j; j["accessors"], j["bufferViews"] = NA, NV
while len(ND) % 4: ND.append(0)
j["buffers"] = [{"byteLength": len(ND)}]; s = json.dumps(j, separators=(",", ":")).encode(); s += b" " * (-len(s) % 4)
open(p, "wb").write(struct.pack("<III", 0x46546C67, 2, 28 + len(s) + len(ND)) + struct.pack("<II", len(s), 0x4E4F534A) + s + struct.pack("<II", len(ND), 0x004E4942) + bytes(ND))
