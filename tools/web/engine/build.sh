#!/bin/bash
# 编译网页版用的引擎：build.sh 工作目录 [输出目录，默认 web/engine]
# 需要 git、python3、curl；下载 Godot 源码与 Emscripten，4 核机器约 30 分钟。平时不用跑：成品已放在 web/engine/。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mkdir -p "$1" && cd "$1" && pwd)
out=$(mkdir -p "${2:-$here/../../../web/engine}" && cd "${2:-$here/../../../web/engine}" && pwd)
V=4.6.1 EM=4.0.20
cd "$work"
[ -d venv ] || { python3 -m venv venv; venv/bin/pip -q install scons==4.11.1; }
[ -d emsdk ] || git clone -q --depth 1 https://github.com/emscripten-core/emsdk
(cd emsdk && ./emsdk install $EM && ./emsdk activate $EM) > emsdk.log
if [ ! -d godot ]; then
	git clone -q --depth 1 -b $V-stable https://github.com/godotengine/godot
	(cd godot && git apply "$here/engine.patch")
fi
source emsdk/emsdk_env.sh > /dev/null 2>&1
off=""
for m in astcenc basis_universal betsy bmp camera csg cvtt dds etcpak fbx glslang gltf godot_physics_2d godot_physics_3d gridmap interactive_music jsonrpc ktx lightmapper_rd mobile_vr mp3 msdfgen navigation_2d objectdb_profiler ogg openxr raycast theora tinyexr upnp vhacd vorbis webxr xatlas_unwrap zip; do off="$off module_${m}_enabled=no"; done
(cd godot && ../venv/bin/scons platform=web target=template_release threads=no optimize=speed lto=thin wasm_simd=yes production=yes debug_symbols=no \
	disable_physics_2d=yes disable_navigation_2d=yes disable_xr=yes minizip=no $off -j"$(nproc)")
rm -rf t && mkdir t && python3 -c "import zipfile; zipfile.ZipFile('godot/bin/godot.web.template_release.wasm32.nothreads.zip').extractall('t')"
cp t/godot.js "$out/red-sand.js"
gzip -9 -n -c t/godot.wasm > "$out/red-sand.wasm.gz"
ls -l "$out"
