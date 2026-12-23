"""比较加入者屏幕上的角色位置与房主同一时刻的真实位置。"""
import sys, glob, math
d = sys.argv[1]
H = {}
for l in open(d + "/host.txt"):
    t, c, a, x, y, z = l.split()
    H[int(t), int(c)] = (int(a), float(x), float(y), float(z))
for f in sorted(glob.glob(d + "/client*.txt")):
    e = []
    for l in open(f):
        v, c, a, x, y, z = l.split()
        if a == "0":
            continue
        v = float(v); t = math.floor(v); k = v - t
        p, q = H.get((t, int(c))), H.get((t + 1, int(c)))
        if not p or not q or not p[0] or not q[0]:
            continue
        r = [p[i] + (q[i] - p[i]) * k for i in (1, 2, 3)]
        e.append(math.dist(r, (float(x), float(y), float(z))))
    e.sort()
    print("%s 样本 %d 中位误差 %.3f 米 99%% %.3f 最大 %.3f" % (f.split("/")[-1], len(e), e[len(e)//2], e[int(len(e)*.99)], e[-1]) if e else f + " 无样本")
