#!/bin/sh
# 输出 project.godot 里的版本号
sed -n 's/^config\/version="\([0-9.]*\)"$/\1/p' "$(dirname "$0")/../../project.godot" | grep .
