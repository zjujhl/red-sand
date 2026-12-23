#!/bin/sh
# 用法: tests/shots.sh 输出目录 场景集...   （并行渲染）
out=$1; shift; mkdir -p "$out"; cd "$(dirname "$0")/.."
for s in "$@"; do
  timeout -s INT ${T:-75} xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver vulkan --audio-driver Dummy --fixed-fps 20 --path . --resolution ${RES:-1600x900} res://tests/shots.tscn -- --windowed out="$out" set=$s map=${MAP:-town} > "$out/$s.log" 2>&1 &
done
wait
for s in "$@"; do echo "== $s"; grep -E "shot|ERROR|at:" "$out/$s.log" | sort | uniq -c | sort -rn | head -14; done
