"""把合格的种子写进 scripts/maps/seeds.gd。用法：list.py 种子文件（一行一个） [指纹] [big]，big 是大镇子的名单"""
import os
import re
import sys

big = "big" in sys.argv
args = [x for x in sys.argv[1:] if x != "big"]
name, mark = ("BIG", "BIG_STAMP") if big else ("LIST", "STAMP")
path = os.path.join(os.path.dirname(__file__), "../../scripts/maps/seeds.gd")
seeds = sorted({int(x) for x in open(args[0]).read().split()})
rows = "".join("\t" + ", ".join(map(str, seeds[i:i + 20])) + ",\n" for i in range(0, len(seeds), 20))
text = open(path).read()
text = re.sub(r"const %s: Array\[int\] = \[.*?\]\n" % name, "const %s: Array[int] = [\n%s]\n" % (name, rows), text, flags=re.S)
if len(args) > 1:
    text = re.sub(r"const %s := \d+" % mark, "const %s := %s" % (mark, args[1]), text)
open(path, "w").write(text)
print(len(seeds), "个种子")
