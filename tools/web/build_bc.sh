#!/bin/sh
# 需要带 wasm 目标的 clang（Emscripten 自带）。用法：CLANG=…/clang sh tools/web/build_bc.sh
cd "$(dirname "$0")/../.." || exit 1
${CLANG:-clang} --target=wasm32 -O3 -ffast-math -msimd128 -mbulk-memory -nostdlib -fno-builtin-memcpy -fno-builtin-memset -Wl,--no-entry -Wl,--strip-all -Wl,--initial-memory=1048576 -Wl,-z,stack-size=65536 \
	-include tools/web/bc_libc.h -o web/src/bc.wasm tools/web/bc.c
# 引擎与模型数据的解压
${CLANG:-clang} --target=wasm32 -O3 -mbulk-memory -nostdlib -Wl,--no-entry -Wl,--strip-all -Wl,--initial-memory=1048576 -Wl,-z,stack-size=65536 -o web/src/lz.wasm tools/web/lz.c
