#!/bin/sh
# 并行跑多场机器人模拟并汇总。用法: [MAP=port] tests/sims.sh 输出目录 回合数 "难度 种子" ...
out=$1; r=$2; shift 2; mkdir -p "$out"; rm -f "$out"/sim_*.log; cd "$(dirname "$0")/.."
for a in "$@"; do set -- $a
  timeout -s INT ${T:-110} godot --headless --fixed-fps 64 --path . res://tests/sim.tscn -- rounds=$r diff=$1 seed=$2 map=${MAP:-town} > "$out/sim_$1_$2.log" 2>&1 &
done; wait
grep -hE "ERROR|!!" "$out"/sim_*.log | sort | uniq -c | head
grep -hE "^== (rounds|stats|卡)" "$out"/sim_*.log
python3 tests/kills.py "$out"/sim_*.log
grep -h "^R" "$out"/sim_*.log | awk -F'|' '{split($3,a,"s"); s+=a[1]; n++} END{print "平均回合时长", s/n, "秒, 共", n, "回合"}'
grep -h "^FIRE" "$out"/sim_*.log | cut -d, -f2 | sort | uniq -c | awk '{printf "%s %s 次  ", $2, $1} END{print ""}'
grep -h "^烧伤" "$out"/sim_*.log | tr "\n" " "; echo
