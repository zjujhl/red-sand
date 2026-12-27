#!/bin/sh
# 发布前的全部测试，四项同时跑；每项用自己的存档目录，互不影响。有一项没过就返回失败并打印它的输出
cd "$(dirname "$0")/../.."
T=$(mktemp -d); export T
one() {
	n=$(echo "$*" | tr -c 'a-z0-9\n' _)
	s=$(date +%s)
	if [ "$1" = net ]; then shift; NETLOG="$T/$n" LIMIT=150 bash tests/net.sh "$@" > "$T/$n.log" 2>&1; else XDG_DATA_HOME="$T/$n" timeout 600 godot --headless --path . "$@" > "$T/$n.log" 2>&1; fi
	if [ $? = 0 ] && ! grep -q "SCRIPT ERROR" "$T/$n.log"; then       # 脚本出错会让测试半途停下，也算没过
		echo "通过 $(($(date +%s) - s)) 秒  $*"
	else
		echo "没有通过  $*"; cat "$T/$n.log"; [ -d "$T/$n" ] && tail -n 60 "$T/$n"/*.log; return 1
	fi
}
if [ $# -gt 0 ]; then one "$@"; exit; fi
xargs -P 4 -L 1 sh tools/release/test.sh <<'L'
--fixed-fps 64 res://tests/squad.tscn -- map=town
--fixed-fps 64 res://tests/squad.tscn -- map=port
--fixed-fps 64 res://tests/squad.tscn -- map=frost
--fixed-fps 64 res://tests/play.tscn
res://tests/unit.tscn -- map=town
res://tests/unit.tscn -- map=port
res://tests/unit.tscn -- map=frost
res://tests/exped.tscn -- flow
res://tests/exped.tscn -- flow=day
--fixed-fps 64 res://tests/exped.tscn -- part=rules
--fixed-fps 64 res://tests/exped.tscn -- part=party
--fixed-fps 64 res://tests/exped.tscn -- part=more
--fixed-fps 64 res://tests/exped.tscn -- part=led
--fixed-fps 64 res://tests/exped.tscn -- part=foes
--fixed-fps 64 res://tests/exped.tscn -- part=own
--fixed-fps 64 res://tests/exped.tscn -- part=day
--fixed-fps 64 res://tests/exped.tscn -- part=night
--fixed-fps 64 res://tests/exped.tscn -- part=tact
--fixed-fps 64 res://tests/exped.tscn -- part=big
--fixed-fps 64 res://tests/exped.tscn -- part=free only=town
--fixed-fps 64 res://tests/exped.tscn -- part=free only=five
--fixed-fps 64 res://tests/exped.tscn -- part=worn
--fixed-fps 64 res://tests/replay.tscn -- map=town n=10 secs=130
--fixed-fps 64 res://tests/replay.tscn -- map=frost n=10 secs=130 seed=7
--fixed-fps 64 res://tests/replay.tscn -- exp map=port kind=hold n=10 secs=120
--fixed-fps 64 res://tests/replay.tscn -- town n=10 secs=100
--fixed-fps 64 res://tests/exped.tscn -- part=start map=town
--fixed-fps 64 res://tests/exped.tscn -- part=start map=port
--fixed-fps 64 res://tests/exped.tscn -- part=start map=frost
--fixed-fps 64 res://tests/exped.tscn -- part=start map=g1-5305-sand
--fixed-fps 64 res://tests/exped.tscn -- part=start map=g1-30253-snow
--fixed-fps 64 res://tests/town.tscn -- part=plan
--fixed-fps 64 res://tests/town.tscn -- part=build
--fixed-fps 64 res://tests/town.tscn -- part=wall
--fixed-fps 64 res://tests/war.tscn -- part=rules map=w1-7-sand
--fixed-fps 64 res://tests/war.tscn -- part=rules map=w1-12-sand
--fixed-fps 64 res://tests/war.tscn -- part=rules map=w1-20-sand
--fixed-fps 64 res://tests/war.tscn -- part=rules map=w1-33-sand
--fixed-fps 64 res://tests/war.tscn -- part=play
--fixed-fps 64 res://tests/war.tscn -- part=long secs=110
--fixed-fps 64 res://tests/war.tscn -- part=lead
res://tests/ui.tscn
--fixed-fps 64 res://tests/hud.tscn
res://tests/guard.tscn
res://tests/audio.tscn
res://tests/hitbox.tscn
res://tests/bodies.tscn
res://tests/career.tscn
L
r=$?
# 联机：每组三个进程、按真实时间走，单独跑免得互相拖慢
xargs -P 2 -L 1 sh tools/release/test.sh <<'L' || r=1
net exp 2 part=1 tag=1 lag=40 jit=15 loss=0.02
net exp 2 part=2 tag=2 lag=40 jit=15 loss=0.02
net exp 2 part=4 tag=4 lag=40 jit=15 loss=0.02
net exp 2 part=5 tag=5 lag=40 jit=15 loss=0.02
L
rm -rf "$T"
exit $r
