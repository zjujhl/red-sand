#!/bin/bash
# 用法：tests/net.sh rules|dm 加入人数 [lag=50 jit=20 loss=0.03 secs=40 map=port …]
cd "$(dirname "$0")/.."
kind=$1; n=$2; shift 2
export NETLOG=${NETLOG:-$(mktemp -d)}
run() { HOME="$NETLOG/h$2" XDG_DATA_HOME="$NETLOG/h$2" timeout ${LIMIT:-100} godot --headless --path . tests/net.tscn -- role=$1 id=$2 n=$n kind=$kind "${@:3}" > "$NETLOG/$1$2.log" 2>&1; }
run host 0 "$@" & 
for i in $(seq 1 $n); do sleep 0.7; run client $i "$@" & done
wait
grep -hE "FAIL|ERROR|失败|^玩家|^延迟|^屏幕|^房主|^纠正" "$NETLOG"/*.log
[ $kind = dm ] && python3 tests/net_cmp.py "$NETLOG"
exit 0
