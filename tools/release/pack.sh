#!/bin/sh
# 导出 Windows 版并打包，生成 build/RedSand-<版本>-windows.zip 与 build/RedSand-Setup.exe / .zip。
# 需要：Godot 4.6.1 及导出模板、Go、binutils-mingw-w64-x86-64、zip。
set -eu
cd "$(dirname "$0")/../.."
v=$(sh tools/release/version.sh)
d=build/RedSand
mkdir -p "$d"
rm -f "$d/RedSand.exe" "build/RedSand-$v-windows.zip" build/RedSand-Setup.exe build/RedSand-Setup.zip
godot --headless --path . --export-release Windows "$d/RedSand.exe"
[ "$(stat -c %s "$d/RedSand.exe")" -gt 300000000 ] || { echo "导出的程序太小，资源没有打进去"; exit 1; }
cp CREDITS.md assets/CREDITS_maps.md "$d/"
cp assets/fonts/OFL.txt "$d/字体许可OFL.txt"
sed "s/@VERSION@/$v/" tools/release/使用说明.txt > "$d/使用说明.txt"
python3 - "$v" <<'P'
import sys, zipfile
v = sys.argv[1]
with zipfile.ZipFile(f'build/RedSand-{v}-windows.zip', 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for f in ['CREDITS.md', 'CREDITS_maps.md', 'RedSand.exe', '使用说明.txt', '字体许可OFL.txt']:
        z.write('build/RedSand/' + f, 'RedSand/' + f)
P
tools/installer/build.sh
python3 -c "
import zipfile
with zipfile.ZipFile('build/RedSand-Setup.zip', 'w', zipfile.ZIP_DEFLATED) as z: z.write('build/RedSand-Setup.exe', 'RedSand-Setup.exe')"
ls -l build/RedSand-*
