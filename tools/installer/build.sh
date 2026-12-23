#!/bin/sh
# 生成 build/RedSand-Setup.exe。需要 Go 和 binutils-mingw-w64-x86-64（windres）。
# 测试时可另传 -ldflags 内容，例如: build.sh /tmp/t.exe "-X main.apiBase=http://127.0.0.1:8000"
set -e
cd "$(dirname "$0")"
out=${1:-../../build/RedSand-Setup.exe}
x86_64-w64-mingw32-windres --preprocessor=cpp -O coff -o rsrc_windows_amd64.syso setup.rc
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -buildvcs=false -ldflags "-s -w -H windowsgui $2" -o "$out" .
ls -l "$out"
