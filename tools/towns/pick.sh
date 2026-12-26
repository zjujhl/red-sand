#!/bin/sh
# 重挑新镇子的种子，写进 scripts/maps/seeds.gd。用法：tools/towns/pick.sh [到第几号，默认 50000] [几个进程，默认 2]
# 先只看格子筛一遍（每个约 60 毫秒，百里挑一），再把留下的按每种外观搭起来，用物理和寻路核对（每座一两秒）。
set -e
cd "$(dirname "$0")/../.."
to=${1:-50000}; n=${2:-2}; d=$(mktemp -d)
run() { godot --headless --path . res://tools/towns/pick.tscn -- "$@" > /dev/null; }
all() { ids=""; for i in $(seq 0 $((n - 1))); do "$1" "$i" & ids="$ids $!"; done; for p in $ids; do wait "$p"; done; }
scan() { run from=$((to * $1 / n + 1)) to=$((to * ($1 + 1) / n + 1)) out="$d/a$1"; }
check() { run check="$d/a$1" out="$d/b$1"; }
all scan
all check
cat "$d"/b* > "$d/all"
python3 tools/towns/list.py "$d/all"
stamp=$(godot --headless --path . res://tests/town.tscn -- part=plan | sed -n 's/.*布局指纹 \([0-9]*\).*/\1/p')
python3 tools/towns/list.py "$d/all" "$stamp"
rm -r "$d"
