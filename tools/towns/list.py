"""把合格的种子写进 scripts/maps/seeds.gd。用法：list.py 种子文件（一行一个） [指纹]"""
import os
import re
import sys

path = os.path.join(os.path.dirname(__file__), "../../scripts/maps/seeds.gd")
seeds = sorted({int(x) for x in open(sys.argv[1]).read().split()})
rows = "".join("\t" + ", ".join(map(str, seeds[i:i + 20])) + ",\n" for i in range(0, len(seeds), 20))
text = open(path).read()
text = text[:text.index("const LIST")] + "const LIST: Array[int] = [\n" + rows + "]\n"
if len(sys.argv) > 2:
    text = re.sub(r"const STAMP := \d+", "const STAMP := " + sys.argv[2], text)
open(path, "w").write(text)
print(len(seeds), "个种子")
