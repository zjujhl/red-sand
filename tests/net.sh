#!/bin/bash
# 用法：tests/net.sh rules|dm|exp|late|rejoin 加入人数 [lag=50 jit=20 loss=0.03 secs=40 map=port …]
cd "$(dirname "$0")/.."
kind=$1; n=$2; shift 2
export NETLOG=${NETLOG:-$(mktemp -d)}; mkdir -p "$NETLOG"
run() { HOME="$NETLOG/h$2" XDG_DATA_HOME="$NETLOG/h$2" timeout ${LIMIT:-100} godot --headless --path . tests/net.tscn -- role=$1 id=$2 n=$n kind=$kind "${@:3}" > "$NETLOG/$1$2.log" 2>&1; }
# PROXY="延迟 抖动 丢包率"：加入者经由真实 UDP 弱网代理连接（房主须占用默认端口，因此同一时间只能跑一组）
if [ -n "$PROXY" ]; then
	python3 tests/udp_proxy.py 25680 24680 $PROXY ${LIMIT:-100} > "$NETLOG/proxy.txt" 2>&1 & px=$!
	set -- "$@" via=25680
fi
run host 0 "$@" & h=$!
for i in $(seq 1 $n); do sleep 0.7; run client $i "$@" & c="$c $!"; done
wait $h $c
[ -n "$px" ] && kill $px 2>/dev/null
grep -hE "FAIL|ERROR|失败|^玩家|^延迟|^屏幕|^房主|^纠正" "$NETLOG"/*.log
[ $kind = dm ] && python3 tests/net_cmp.py "$NETLOG"
grep -qE "FAIL|SCRIPT ERROR" "$NETLOG"/*.log && exit 1
# 每一端都要走到最后（over 会故意让房主崩溃，不算）
[ $kind = over ] || [ $(cat "$NETLOG"/*.log | grep -cE "^net (host|client).*失败 0$") -gt $n ]
