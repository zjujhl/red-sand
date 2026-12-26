#!/bin/sh
# 生成网页版：build/web/（网址版）与 build/RedSand-版本号.html（单文件版）。
# 需要 godot、python3（numpy、Pillow）；素材须已导入。定制引擎在 web/engine/，来历见 tools/web/engine/README.md
set -eu
cd "$(dirname "$0")/../.."
v=$(sh tools/release/version.sh)
mkdir -p build
if [ -n "${LOOK:-}" ]; then            # 画质对比用：从 tests/look.tscn 启动，见 tools/web/look.js
	cp export_presets.cfg build/presets.bak; cp project.godot build/project.bak
	trap 'cp build/presets.bak export_presets.cfg; cp build/project.bak project.godot' EXIT
	sed -i '/^exclude_filter="tests/s#tests/\*,##' export_presets.cfg
	sed -i 's#^run/main_scene=.*#run/main_scene="res://tests/look.tscn"#' project.godot
fi
godot --headless --path . --export-pack Web build/web.pck > build/web-export.log 2>&1 || { tail -n 30 build/web-export.log; exit 1; }
godot --headless --path . res://tools/web/trace.tscn -- "$PWD/build/web-trace.json" > /dev/null
rm -rf build/web build/web-packs
python3 tools/web/pack.py build/web.pck build/web-trace.json build/web-packs
python3 tools/web/build.py web/engine build/web-packs "$v" build/web "build/RedSand-$v.html"
rm -rf build/web.pck build/web-packs
