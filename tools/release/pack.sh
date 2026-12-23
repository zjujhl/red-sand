#!/bin/sh
# 导出 Windows 版并打包，生成 build/RedSand-<版本>-windows.zip、-index.json.gz（增量更新索引）与 build/RedSand-Setup.exe / .zip。
# 需要：Godot 4.6.1 及导出模板、Go、binutils-mingw-w64-x86-64、zip。
set -eu
cd "$(dirname "$0")/../.."
v=$(sh tools/release/version.sh)
d=build/RedSand
mkdir -p "$d"
rm -f "$d/RedSand.exe" "build/RedSand-$v-windows.zip" "build/RedSand-$v-index.json.gz" build/RedSand-Setup.exe build/RedSand-Setup.zip
godot --headless --path . --export-release Windows "$d/RedSand.exe"
[ "$(stat -c %s "$d/RedSand.exe")" -gt 300000000 ] || { echo "导出的程序太小，资源没有打进去"; exit 1; }
cp CREDITS.md assets/CREDITS_maps.md "$d/"
cp assets/fonts/OFL.txt "$d/字体许可OFL.txt"
sed "s/@VERSION@/$v/" tools/release/使用说明.txt > "$d/使用说明.txt"
{
	godot --headless --no-header --path . --script tools/release/licenses.gd 2>/dev/null
	echo; echo "==== Go（安装程序） ===="; echo; cat "$(go env GOROOT)/LICENSE"
	echo; echo "==== golang.org/x/sys（安装程序） ===="; echo
	(cd tools/installer && go mod download && cat "$(go list -m -f '{{.Dir}}' golang.org/x/sys)/LICENSE")
} > "$d/第三方许可.txt"
grep -q "Juan Linietsky" "$d/第三方许可.txt" && grep -q "FreeType" "$d/第三方许可.txt" && grep -q "The Go Authors" "$d/第三方许可.txt"
tools/installer/build.sh
cp build/RedSand-Setup.exe "$d/更新或卸载.exe"
# 发布包是普通 zip，另有一份索引，安装程序据此只下载有变化的部分
(cd tools/installer && go run ./cmd/pack "../../build/RedSand-$v-windows.zip" "../../build/RedSand-$v-index.json.gz" ../../build/RedSand \
	CREDITS.md CREDITS_maps.md RedSand.exe 使用说明.txt 第三方许可.txt 字体许可OFL.txt 更新或卸载.exe)
python3 -c "
import zipfile
with zipfile.ZipFile('build/RedSand-Setup.zip', 'w', zipfile.ZIP_DEFLATED) as z:
    z.write('build/RedSand-Setup.exe', 'RedSand-Setup.exe')
    z.write('build/RedSand/第三方许可.txt', '第三方许可.txt')"
ls -l build/RedSand-*
