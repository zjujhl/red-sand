#!/bin/bash
# 重新烘焙间接光（改了太阳、天空、灯或材质底色之后运行）。
# 用法: PY=带有 bpy 和 numpy 的 python tools/gi/bake.sh town port frost
cd "$(dirname "$0")/../.."; PY=${PY:-python3}; export OUT=${OUT:-$(mktemp -d)}
for m in "$@"; do
  MAP=$m godot --headless --path . res://tools/gi/dump.tscn 2>&1 | grep -E "tris|ERROR"
  "$PY" tools/gi/bake.py "$OUT" "$m" 0 & "$PY" tools/gi/bake.py "$OUT" "$m" 1 & wait
  "$PY" tools/gi/solve.py "$OUT" "$m" "assets/maps/sky/$m.jpg" || exit 1
  read -r x z < <("$PY" -c "import json,sys; s=json.load(open(sys.argv[1]))['size']; print(int(s[0]),int(s[2]))" "$OUT/$m.json")
  godot --headless --path . res://tools/gi/pack.tscn -- "$m,$x,12,$z"
done
