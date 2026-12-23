"""汇总 sim 日志里的 KILL 行: python3 tests/kills.py 日志..."""
import sys
from collections import Counter
R = [l.strip().split(",")[1:] for f in sys.argv[1:] for l in open(f, encoding="utf8") if l.startswith("KILL")]
for t, n in ((0, "T 击杀"), (1, "CT 击杀")):
    k = [r for r in R if int(r[0]) == t]
    if not k: continue
    m = lambda i: sum(float(r[i]) for r in k) / len(k)
    print(f"{n}: {len(k)}  平均距离 {m(4):.0f}m 击杀者速度 {m(5):.1f} 死者速度 {m(6):.1f} 能打到死者的人数 {m(7):.1f} 死者发现敌人 {sum(r[8]=='true' for r in k)/len(k):.0%} 时间 {m(1):.0f}s")
    print("   死者位置", Counter(r[3] for r in k).most_common(7))
    print("   交火线", Counter(r[2]+"→"+r[3] for r in k).most_common(8))
    print("   武器", Counter(r[10] for r in k).most_common(8))
