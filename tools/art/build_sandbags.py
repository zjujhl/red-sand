"""沙袋：布料模拟（充压、压扁）得到真实褶皱，再降面并把法线、AO 烘到一张图集。
用法: python build_sandbags.py sim 输出目录 序号     （0-3 横放长袋，4-5 竖放扎口袋；可并行）
      python build_sandbags.py bake 输出目录 模型目录  （合成 sandbag_{n,o}.jpg 与 sandbag0-5.glb）"""
import bpy, sys, os, math, time
import numpy as np
from mathutils import noise, Vector
mode, OUT = sys.argv[1], sys.argv[2]; os.makedirs(OUT, exist_ok=True)

# 每袋：袋长、袋宽（平铺，米）、成品长宽高、扎口
SPEC = [(.70, .55, .592, .472, .262, 0), (.72, .56, .586, .478, .258, 0), (.69, .55, .594, .468, .264, 0), (.71, .54, .588, .474, .260, 0),
        (.53, .37, .455, .300, .262, 1), (.52, .38, .450, .296, .260, 1)]
STEP = float(os.environ.get('STEP', .0085)); K = 10.0      # 布料求解在放大十倍的尺度上更稳


def flat(L, W, tied, seed):
    """两层布：上、下网格在四边缝合；两端留 2 厘米缝边。uv 即布面坐标（米），上下两层分列。"""
    nu, nv = int(L / STEP), int(W / STEP)
    V, UV, F, FUV = [], [], [], []
    idx = {}
    def vid(i, j, s):
        k = (i, j, 0) if i in (0, nu) or j in (0, nv) else (i, j, s)
        if k not in idx:
            x, y = (i / nu - .5) * L, (j / nv - .5) * W
            edge = min(i, nu - i) * min(j, nv - j)
            z = (0 if edge == 0 else (.012 if s == 0 else -.012))
            z += .004 * noise.noise(Vector((x * 9, y * 9, seed * 7.3 + s * 3))) if edge else 0
            idx[k] = len(V); V.append((x, y, z))
        return idx[k]
    for s in (0, 1):
        for i in range(nu):
            for j in range(nv):
                q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                if s: q = q[::-1]
                F.append([vid(a, b, s) for a, b in q])
                FUV.append([((a / nu) * L, (b / nv) * W + s * W) for a, b in q])
    # 缝边：沿两端（和一条长边）外伸的单层布条
    skirt = []
    def strip(line, out):
        prev = None
        for vi, (u, v) in line:
            p = Vector(V[vi]); a = []
            for k in (1, 2):
                q = p + Vector(out) * (.0095 * k)
                V.append(tuple(q)); a.append((len(V) - 1, (u + out[0] * .0095 * k, v + out[1] * .0095 * k)))
            cur = [(vi, (u, v))] + a
            if prev:
                for k in range(2):
                    f = [prev[k], cur[k], cur[k + 1], prev[k + 1]]
                    F.append([x[0] for x in f]); FUV.append([x[1] for x in f]); skirt.append(len(F) - 1)
            prev = cur
    ends = (0, nu) if not tied else (nu,)
    for i in ends:
        strip([(vid(i, j, 0), (i / nu * L, j / nv * W)) for j in range(nv + 1)], (1 if i else -1, 0, 0))
    return V, F, FUV, skirt, nu, nv, idx


def simulate(n):
    L, W, fx, fy, fz, tied = SPEC[n]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    V, F, FUV, skirt, nu, nv, idx = flat(L, W, tied, n)
    me = bpy.data.meshes.new("bag"); me.from_pydata([[c * K for c in v] for v in V], [], F); me.update()
    uv = me.uv_layers.new(name="uv").data
    k = 0
    for f in FUV:
        for c in f: uv[k].uv = c; k += 1
    ob = bpy.data.objects.new("bag", me); sc.collection.objects.link(ob)
    pin = ob.vertex_groups.new(name="pin")
    if tied:
        # 袋口收拢：以平铺为静止形状，初始形状把一端捏成细颈，端头散开
        ob.shape_key_add(name="rest"); key = ob.shape_key_add(name="tie"); key.value = 1.0
        neck, tail = .10, .045
        for (i, j, s), vi in idx.items():
            x = i / nu * L
            t = (j / nv - .5) * W
            if x < neck:
                a = math.pi * (j / nv); sg = 1 if s == 0 else -1
                r = .016 if x > tail else .016 + (tail - x) * .55
                w = max(0, 1 - max(x - tail, 0) / (neck - tail)) ** .8
                rr = r * (1 + .35 * math.sin(j * 1.9 + s))
                tgt = Vector((x - L / 2 + .03, -math.cos(a) * rr, sg * math.sin(a) * rr + .0))
                p = Vector(V[vi]); key.data[vi].co = p.lerp(tgt, w) * K
            if tail - .008 <= x <= tail + .012: pin.add([vi], 1.0, "REPLACE")
        ob.data.shape_keys.key_blocks["tie"].value = 1.0
    def coll(name, size, loc):
        bpy.ops.mesh.primitive_cube_add(size=1, location=[c * K for c in loc]); o = bpy.context.object; o.scale = [c * K for c in size]; o.name = name
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        m = o.modifiers.new("c", "COLLISION"); o.collision.thickness_outer = .02; o.collision.cloth_friction = 12
        return o
    coll("floor", (2, 2, .2), (0, 0, -.16 - .1))
    top = coll("top", (2, 2, .2), (0, 0, .30))
    end = 84; rng = np.random.default_rng(n)
    top.rotation_euler = (rng.uniform(-.05, .05), rng.uniform(-.04, .04), 0)
    top.location.z = .32 * K; top.keyframe_insert("location", frame=1); top.keyframe_insert("location", frame=24)
    top.location.z = (-.16 + fz * .97 + .1) * K; top.keyframe_insert("location", frame=62)
    # 两端被邻袋顶住：布长大于成品长，多出来的布挤成褶
    for sg in ((1, -1) if not tied else (1,)):
        o = coll("end%d" % sg, (.2, 2, 1), (sg * (L / 2 + .14), 0, 0)); o.rotation_euler = (0, rng.uniform(-.06, .06), rng.uniform(-.05, .05))
        o.keyframe_insert("location", frame=1); o.keyframe_insert("location", frame=26)
        o.location.x = sg * (fx / 2 - .012 + .1) * K; o.keyframe_insert("location", frame=66)
    for sg in (1, -1):      # 前后（竖袋为左右）轻轻夹住，把四角的耳朵收进去
        o = coll("side%d" % sg, (2, .2, 1), (0, sg * (W / 2 + .13), 0)); o.rotation_euler = (rng.uniform(-.05, .05), 0, rng.uniform(-.03, .03))
        o.keyframe_insert("location", frame=1); o.keyframe_insert("location", frame=26)
        o.location.y = sg * (fy / 2 + .1) * K; o.keyframe_insert("location", frame=60)
    bpy.context.view_layer.objects.active = ob
    m = ob.modifiers.new("cloth", "CLOTH"); s = m.settings; cs = m.collision_settings
    s.quality = 7; s.mass = .06; s.air_damping = 2; s.effector_weights.gravity = .25
    s.tension_stiffness = 45; s.compression_stiffness = 30; s.shear_stiffness = 6; s.bending_stiffness = float(os.environ.get('BE', .02))
    s.tension_damping = s.compression_damping = 8
    s.use_pressure = True; s.uniform_pressure_force = float(os.environ.get('PR', 7)); s.pressure_factor = 1
    s.keyframe_insert('uniform_pressure_force', frame=40); s.uniform_pressure_force *= float(os.environ.get('PD', .35)); s.keyframe_insert('uniform_pressure_force', frame=70)
    s.use_pressure_volume = False
    if tied: s.vertex_group_mass = "pin"; s.pin_stiffness = 1.0; s.use_dynamic_mesh = False; s.rest_shape_key = ob.data.shape_keys.key_blocks["rest"]
    cs.use_self_collision = True; cs.self_distance_min = .02; cs.distance_min = .02; cs.collision_quality = 3
    m.point_cache.frame_start = 1; m.point_cache.frame_end = end
    sc.frame_start, sc.frame_end = 1, end
    t = time.time()
    for f in range(1, end + 1):
        sc.frame_set(f)
        if f % 13 == 0:
            e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()); c = np.array([v.co for v in e.data.vertices]) / K; print(n, f, "%.0fs" % (time.time() - t), c.min(0).round(3), c.max(0).round(3), flush=True)
    e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()); P = np.array([v.co for v in e.data.vertices]) / K
    np.savez(f"{OUT}/bag{n}.npz", P=P, F=np.array(F), UV=np.array(FUV), skirt=np.array(skirt), grid=np.array([nu, nv]))


if mode == "sim": simulate(int(sys.argv[3]))


COLS, CELL = 3, 1024      # 图集 3 列 2 行；每格同一比例尺
PXM = 900.0               # 每米布料的像素
AT = 3072, 2048


def bake():
    """高模 -> 低模：法线、AO；另写缝线遮罩。图集 u = (列·CELL + (布 u+2cm)·PXM)/3072"""
    from PIL import Image
    from mathutils.bvhtree import BVHTree
    dst = sys.argv[3]; W, H = AT
    nrm = np.zeros((H, W, 3), np.float32); nrm[...] = (.5, .5, 1); ao = np.ones((H, W), np.float32); thr = np.zeros((H, W), np.float32); bun = np.zeros((H, W), np.float32)
    for n in range(6):
        z = np.load(f"{OUT}/bag{n}.npz"); L, Wd, fx, fy, fz, tied = SPEC[n]; P = z["P"].copy()
        lo, hi = P.min(0), P.max(0); c = (np.percentile(P, 2, 0) + np.percentile(P, 98, 0)) / 2; c[2] = (lo[2] + hi[2]) / 2
        P -= c; P[:, 2] *= fz / np.ptp(P[:, 2]); P[:, 0] *= fx / np.ptp(P[:, 0]); P[:, 1] *= fy / np.ptp(P[:, 1])
        UV = z["UV"].copy(); ox, oy = (n % COLS) * CELL, (n // COLS) * CELL
        # 上下两层布在 v 方向分列，中间留 24 像素；换算到图集（原点左下）
        half = UV[..., 1].mean(1) > Wd; UV[..., 1] += half[:, None] * .024
        sc_ = min(PXM, (CELL - 24) / (2 * Wd + .03), (CELL - 24) / (L + .05)); A = np.stack([(ox + 12 + (UV[..., 0] + .02) * sc_) / W, (oy + 12 + UV[..., 1] * sc_) / H], -1)
        bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
        def mk(name):
            me = bpy.data.meshes.new(name); me.from_pydata(P.tolist(), [], z["F"].tolist()); me.update(); l = me.uv_layers.new(name="uv").data; l.foreach_set("uv", A.reshape(-1).astype(np.float32)); me.shade_smooth()
            o = bpy.data.objects.new(name, me); sc.collection.objects.link(o); return o
        hi_, low = mk("hi"), mk(f"sandbag{n}")
        m = hi_.modifiers.new("s", "SMOOTH"); m.factor = .5; m.iterations = 2; s = hi_.modifiers.new("d", "SUBSURF"); s.levels = s.render_levels = 1
        # 低模：按布面网格抽稀（两端与边缘密、中间疏），顶点和 UV 都取自高模，布纹不会变形
        nu, nv = z["grid"]; pick = lambda k, st: sorted(set([0] + [int(v) for v in np.cumsum(st) if v < k / 2 - 2] + [k // 2] + [k - int(v) for v in np.cumsum(st) if v < k / 2 - 2] + [k]))
        cu, cv = pick(nu, [2, 3, 3, 3, 4, 5, 6, 8, 8, 8]), pick(nv, [2, 3, 4, 5, 6, 8, 8])
        Q = [z["F"][s_ * nu * nv + np.arange(nu)[:, None] * nv + np.arange(nv)[None]] for s_ in (0, 1)]; UQ = [A[s_ * nu * nv + np.arange(nu)[:, None] * nv + np.arange(nv)[None]] for s_ in (0, 1)]
        def node(s_, i, j):      # 面 (i,j) 的角点次序：上层 00,10,11,01；下层反序
            a, b = min(i, nu - 1), min(j, nv - 1); di, dj = i - a, j - b; k = {(0, 0): 0, (1, 0): 1, (1, 1): 2, (0, 1): 3}[(di, dj)]; k = 3 - k if s_ else k
            return int(Q[s_][a, b][k]), UQ[s_][a, b][k]
        faces, fuv = [], []
        for s_ in (0, 1):
            for i in range(len(cu) - 1):
                for j in range(len(cv) - 1):
                    q = [node(s_, cu[i], cv[j]), node(s_, cu[i + 1], cv[j]), node(s_, cu[i + 1], cv[j + 1]), node(s_, cu[i], cv[j + 1])]; q = q[::-1] if s_ else q; faces.append([v[0] for v in q]); fuv += [v[1] for v in q]
        ns = 2 * nu * nv      # 缝边：每端 nv 段、每段两片，抽成一片
        for e in range((len(z["F"]) - ns) // (2 * nv)):
            G = z["F"][ns + e * 2 * nv:ns + (e + 1) * 2 * nv].reshape(nv, 2, 4); GU = A[ns + e * 2 * nv:ns + (e + 1) * 2 * nv].reshape(nv, 2, 4, 2)
            for j in range(len(cv) - 1): p, r = cv[j], cv[j + 1] - 1; faces.append([int(G[p, 0, 0]), int(G[r, 0, 1]), int(G[r, 1, 2]), int(G[p, 1, 3])]); fuv += [GU[p, 0, 0], GU[r, 0, 1], GU[r, 1, 2], GU[p, 1, 3]]
        used = sorted({v for f_ in faces for v in f_}); re_ = {v: i for i, v in enumerate(used)}; nb = P[used]
        me = bpy.data.meshes.new(f"sandbag{n}"); me.from_pydata(nb.tolist(), [], [[re_[v] for v in f_] for f_ in faces]); me.uv_layers.new(name="uv").data.foreach_set("uv", np.array(fuv, np.float32).reshape(-1)); me.update(); me.shade_smooth()
        bpy.data.objects.remove(low); low = bpy.data.objects.new(f"sandbag{n}", me); sc.collection.objects.link(low)
        for o in sc.objects: o.select_set(o == low)
        # 邻袋与下方的袋子参与 AO
        if n < 4: ofs = [(.56, 0, 0), (-.56, 0, 0), (.28, 0, -.235), (-.28, 0, -.235)]
        else: ofs = [(0, .30, 0), (0, -.30, 0), (0, 0, -.235)]
        for q in ofs: o = bpy.data.objects.new("n", hi_.data); o.location = q; o.scale = (.97, .97, .97); sc.collection.objects.link(o)
        mat = bpy.data.materials.new("sandbag"); mat.use_nodes = True; low.data.materials.append(mat); im = bpy.data.images.new("t", CELL, CELL, float_buffer=True); nd = mat.node_tree.nodes.new("ShaderNodeTexImage"); nd.image = im; mat.node_tree.nodes.active = nd
        # 烘焙时把本格 UV 放大到整张
        l = low.data.uv_layers[0].data; uv = np.zeros(len(l) * 2, np.float32); l.foreach_get("uv", uv); uv = uv.reshape(-1, 2); cell = np.stack([(uv[:, 0] * W - ox) / CELL, (uv[:, 1] * H - oy) / CELL], 1); l.foreach_set("uv", cell.reshape(-1).astype(np.float32))
        for o in sc.objects: o.select_set(o in (hi_, low))
        bpy.context.view_layer.objects.active = low; sc.render.engine = "CYCLES"; sc.cycles.samples = 48; sc.render.bake.use_selected_to_active = True; sc.render.bake.cage_extrusion = .016; sc.render.bake.max_ray_distance = .036; sc.render.bake.margin = 10
        w = bpy.data.worlds.new("w"); sc.world = w; w.light_settings.distance = .25
        def get(kind):
            bpy.ops.object.bake(type=kind); a = np.array(im.pixels[:], np.float32).reshape(CELL, CELL, 4); return a[..., :3]
        x = slice(ox, ox + CELL); y = slice(oy, oy + CELL)
        a = get("NORMAL"); nrm[y, x] = a; a = get("AO"); ao[y, x] = np.where(a.sum(-1) > 0, a[..., 0], .6)
        # 缝线：缝边内侧两道针脚
        yy, xx = np.mgrid[0:CELL, 0:CELL]; u = (xx - 12) / sc_ - .02; v = (yy - 12) / sc_
        ends = [(L - .012, 1)] + ([] if tied else [(.012, 1)])
        for e, _ in ends:
            for off in (0, .011): stitch = (abs(u - e - (off if e < .1 else -off)) < .0016) & ((v % .012) < .0085); thr[y, x] = np.maximum(thr[y, x], stitch)
        if tied: bun[y, x] = np.clip((.125 - u) / .05, 0, 1)      # 收拢处布纹挤在一起，不再露孔眼
        l.foreach_set("uv", uv.reshape(-1))
        # 扎口绳
        if tied:
            zp = z["P"]; k = z["grid"]; import bmesh; bm = bmesh.new(); bm.from_mesh(low.data); uvl = bm.loops.layers.uv[0]
            # 布面网格逐列求半径，最细的一列就是扎口
            best = None
            for i in range(1, nu // 3):
                ring_ = P[np.unique(np.concatenate([Q[0][i].ravel(), Q[1][i].ravel()]))]; cc = ring_.mean(0); rad = np.percentile(np.hypot(ring_[:, 1] - cc[1], ring_[:, 2] - cc[2]), 85)
                if best is None or rad < best[0]: best = (rad, cc)
            rr = best[0] + .002; x0, cy, cz = best[1]; print("  扎口半径 %.3f x %.3f" % (rr, x0), flush=True)
            for t in range(3):
                ring = []
                for i in range(12):
                    an = 2 * math.pi * i / 12; ring.append([bm.verts.new((x0 + (t - 1) * .0085 + .0045 * math.cos(b) + .003 * math.sin(an + t), cy + math.sin(an) * (rr + .0045 * math.sin(b)), cz + math.cos(an) * (rr + .0045 * math.sin(b)))) for b in (0, math.pi / 2, math.pi, 3 * math.pi / 2)])
                for i in range(12):
                    for j in range(4):
                        f = bm.faces.new([ring[i][j], ring[i][(j + 1) % 4], ring[(i + 1) % 12][(j + 1) % 4], ring[(i + 1) % 12][j]]); f.smooth = True
                        for q, lp in enumerate(f.loops): lp[uvl].uv = ((ox + CELL - 10 + q % 2 * 4) / W, (oy + CELL - 10) / H)
            thr[oy + CELL - 20:oy + CELL, ox + CELL - 20:ox + CELL] = 1; nrm[oy + CELL - 20:oy + CELL, ox + CELL - 20:ox + CELL] = (.5, .5, 1); ao[oy + CELL - 20:oy + CELL, ox + CELL - 20:ox + CELL] = .8
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[-144:]); bm.to_mesh(low.data); bm.free()
        for o in sc.objects: o.select_set(o == low)
        # Blender Z 向上 -> glTF Y 向上由导出器处理；竖袋扎口朝 -x
        bpy.ops.export_scene.gltf(filepath=f"{dst}/sandbag{n}.glb", use_selection=True, export_apply=True, export_tangents=False, export_materials="EXPORT", export_image_format="NONE")
        print(n, "tri", sum(len(p.vertices) - 2 for p in low.data.polygons), "scale %.0f" % sc_, flush=True)
    f = lambda a: (np.clip(a, 0, 1)[::-1] * 255 + .5).astype(np.uint8)
    Image.fromarray(f(nrm)).resize((2304, 1536), Image.LANCZOS).save(f"{dst}/sandbag_n.jpg", quality=92, subsampling=0)
    Image.fromarray(f(np.stack([ao, thr, bun], -1))).resize((1536, 1024), Image.LANCZOS).save(f"{dst}/sandbag_o.jpg", quality=90, subsampling=0)
    for k in "no":
        p = f"{dst}/sandbag_{k}.jpg.import"
        if not os.path.exists(p): open(p, "w").write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=false\ncompress/normal_map=%d\nmipmaps/generate=true\nroughness/mode=0\ndetect_3d/compress_to=0\n' % (1 if k == "n" else 0))


if mode == "bake": bake()
