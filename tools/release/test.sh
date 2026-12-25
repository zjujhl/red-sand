#!/bin/sh
# 发布前的全部测试，四项同时跑；每项用自己的存档目录，互不影响。有一项没过就返回失败并打印它的输出
cd "$(dirname "$0")/../.."
T=$(mktemp -d); export T
one() {
	n=$(echo "$*" | tr -c 'a-z0-9\n' _)
	s=$(date +%s)
	if XDG_DATA_HOME="$T/$n" timeout 600 godot --headless --path . "$@" > "$T/$n.log" 2>&1; then
		echo "通过 $(($(date +%s) - s)) 秒  $*"
	else
		echo "没有通过  $*"; cat "$T/$n.log"; return 1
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
--fixed-fps 64 res://tests/exped.tscn
res://tests/ui.tscn
res://tests/guard.tscn
res://tests/audio.tscn
res://tests/career.tscn
L
r=$?
rm -rf "$T"
exit $r
